class_name Caddie
## Suggestions and predictions for the shot about to be played.
## May take a while: the game calls these on a worker thread.
##
## How much it tells depends on difficulty. Easy: club, pace, and an aim that allows for wind and
## break. Normal: club and pace, aimed straight at the target. Pro: as if there were no wind or
## slope on the green, so reading them is up to the player.

const PUTT_PAST := 0.3               ## a good putt would stop this far behind the cup
const MAX_PUTT_OMEGA := BallPhysics.MAX_PUTT_SPEED / BallPhysics.PUTT_SPEED_PER_OMEGA
const PUTTER_RANGE := 20.0           ## from the fringe
const AIM_FAN := 12                  ## degrees either side of the hole line to consider
const AIM_STEP := 3
const SPREAD_DEG := 5.0              ## how far off line a usual shot may finish

## How many metres nearer the hole a shot must finish to be worth ending on this.
const TROUBLE := { Surface.OUT: 120.0, Surface.WATER: 90.0, Surface.WOODS: 40.0, Surface.BUNKER: 30.0, Surface.DEEP_ROUGH: 30.0, Surface.ROUGH: 10.0 }


## Best starting setup: club and aim (dog-legs aim along the hole line, not straight at the pin).
static func suggest(course: CourseData, hole: HoleData, ball: Vector3, lie: int, weather: WeatherState, player: PlayerInfo) -> ShotSetup:
	var pin := course.pin_position(hole)
	var distance := Heading.dist(ball, pin)
	var air := _known_weather(weather, player)
	var s := ShotSetup.new()
	s.aim_deg = Heading.between(ball, pin)
	if lie == Surface.GREEN or (lie == Surface.FRINGE and distance < PUTTER_RANGE and _smooth_way(course, ball, pin)):
		s.club_id = &"PT"
		if player.difficulty == &"easy":
			_aim_true(course, ball, lie, pin, s, air, player)
		return s

	# Shortest club that gets there with a full swing.
	var full := {}
	var bag := Clubs.bag(player)
	for i in range(bag.size() - 2, -1, -1):
		var id := bag[i]
		if id == &"DR" and lie != Surface.TEE:
			continue
		s.club_id = id
		var shot := _play(course, ball, lie, s, 1.0, air, player)
		full[id] = shot
		if _reach(shot, s.aim_deg) < distance * 1.02:
			continue
		if i == bag.size() - 2:
			s.club_id = _short_game_club(course, ball, lie, distance, s.aim_deg, air, player)
		if player.difficulty == &"easy":
			_aim_true(course, ball, lie, pin, s, air, player)
		var power := _power_to(course, ball, lie, s, _pin_reach(ball, pin, s), air, player)
		if not _spoiled(course, ball, _play(course, ball, lie, s, power, air, player)):
			return s
		s.aim_deg = Heading.between(ball, pin)
	if bag.size() == 1 or (bag == ([&"DR", &"PT"] as Array[StringName]) and lie != Surface.TEE):
		s.club_id = &"PT"
		return s
	return _best_advance(course, hole, ball, lie, full, s.aim_deg, air, player)


## The windless preview line for a full swing, and the swing strength that reaches the pin.
## For a putt the line is the putt that reaches the hole.
## Returns {preview: PackedVector3Array, carry_m: float, target_power: float}.
static func predict(course: CourseData, hole: HoleData, ball: Vector3, lie: int, setup: ShotSetup, weather: WeatherState, player: PlayerInfo) -> Dictionary:
	var pin := course.pin_position(hole)
	var distance := Heading.dist(ball, pin)
	var off_line := angle_difference(deg_to_rad(setup.aim_deg), deg_to_rad(Heading.between(ball, pin)))
	var air := _known_weather(weather, player)
	if Clubs.is_putter(setup.club_id):
		var omega: float
		var line: PackedVector3Array
		if player.difficulty == &"pro":
			omega = _flat_putt_omega(course, ball, setup.aim_deg, air, distance)
			line = _straight_line(course, ball, setup.aim_deg, distance)
		else:
			omega = _power_to(course, ball, lie, setup, distance + PUTT_PAST, air, player)
			line = _play(course, ball, lie, setup, omega, air, player).points
		return { preview = line, carry_m = distance, target_power = omega / SwingProfile.new().putt_omega }

	var shot := _play(course, ball, lie, setup, 1.0, _calm(weather), player)
	var power := 1.0
	# Aimed well away from the pin, the player is laying up or going round a corner: a full swing.
	if absf(off_line) < deg_to_rad(20.0):
		power = _power_to(course, ball, lie, setup, _pin_reach(ball, pin, setup), air, player)
		# Trees or water in the way of that swing: the full one, if it clears them.
		if _spoiled(course, ball, _play(course, ball, lie, setup, power, air, player)) and not _spoiled(course, ball, _play(course, ball, lie, setup, 1.0, air, player)):
			power = 1.0
	return { preview = shot.points, carry_m = shot.carry_m, target_power = power }


static func _known_weather(weather: WeatherState, player: PlayerInfo) -> WeatherState:
	return _calm(weather) if player.difficulty == &"pro" else weather


static func _calm(weather: WeatherState) -> WeatherState:
	var calm: WeatherState = WeatherState.new().from_dict(weather.to_dict())
	calm.wind_ms = 0.0
	calm.gust_ms = 0.0
	return calm


## A perfectly straight swing without luck. `power` is rad/s for the putter.
static func _play(course: CourseData, ball: Vector3, lie: int, setup: ShotSetup, power: float, weather: WeatherState, player: PlayerInfo) -> ShotResult:
	var swing := SwingResult.new()
	swing.putt = Clubs.is_putter(setup.club_id)
	swing.power = power if swing.putt else _usual(power, setup.club_id, player)
	swing.omega = power
	return BallPhysics.simulate(course, ball, BallPhysics.launch(swing, setup, lie, player), setup.aim_deg, weather, Vector3.INF, 0, true)


## The strength that gives the ball what this player's own swings do. `power` is on their meter: 1.0 is
## their usual full swing, which may be a bit short of the club's book distance. Most of that shortfall
## comes from swinging all out, so softer swings are taken more at their word.
static func _usual(power: float, club: StringName, player: PlayerInfo) -> float:
	var strength := power * lerpf(1.0, player.club_power.get(club, 1.0), clampf(power, 0.0, 1.0))
	# Beyond full, BallPhysics counts only half of the extra.
	return strength if strength <= 1.0 else 1.0 + (strength - 1.0) * 2.0


## Metres from start to finish, measured along the aim.
static func _reach(shot: ShotResult, aim_deg: float) -> float:
	return (shot.end - shot.points[0]).dot(Heading.to_dir(aim_deg))


## Swing strength (rad/s for the putter) that makes the ball stop `distance` along the aim, or the
## strongest swing if it can't get there.
static func _power_to(course: CourseData, ball: Vector3, lie: int, setup: ShotSetup, distance: float, weather: WeatherState, player: PlayerInfo) -> float:
	var putt := Clubs.is_putter(setup.club_id)
	var low := 0.0
	var low_reach := 0.0
	var high := 1.0
	if putt:
		# Start near the answer: a long putt at full speed takes far longer to work out.
		high = minf(_flat_putt_omega(course, ball, setup.aim_deg, weather, distance) * 1.5, MAX_PUTT_OMEGA)
	var high_reach := _reach(_play(course, ball, lie, setup, high, weather, player), setup.aim_deg)
	while putt and high_reach < distance and high < MAX_PUTT_OMEGA:
		low = high
		low_reach = high_reach
		high *= 1.5
		high_reach = _reach(_play(course, ball, lie, setup, high, weather, player), setup.aim_deg)
	if high_reach <= distance:
		return high
	var power := high
	for i in 10:
		# Aim between the two known swings, but never so close to one that the search stalls.
		power = lerpf(low, high, clampf(sqrt(inverse_lerp(low_reach, high_reach, distance)), 0.15, 0.85))
		var reach := _reach(_play(course, ball, lie, setup, power, weather, player), setup.aim_deg)
		if absf(reach - distance) < maxf(0.05, distance * 0.004):
			break
		if reach < distance:
			low = power
			low_reach = minf(reach, distance)
		else:
			high = power
			high_reach = reach
	return power


## As if the ground were level, but over the real surfaces.
static func _flat_putt_omega(course: CourseData, ball: Vector3, aim_deg: float, weather: WeatherState, distance: float) -> float:
	const PART := 0.1
	var green_drag := BallPhysics.green_drag(BallPhysics.green_speed(course, weather))
	var dir := Heading.to_dir(aim_deg)
	# Back from where the ball stops: how fast must it have been before each part?
	var speed := 0.0
	for i in range(ceili((distance + PUTT_PAST) / PART) - 1, -1, -1):
		var p := ball + dir * (minf(i * PART, distance) + PART * 0.5)
		speed = sqrt(speed * speed + 2.0 * PART * BallSim.roll_drag(course.surface_at(p.x, p.z), speed, BallPhysics.turf_firmness(weather), green_drag))
	return minf(speed / BallPhysics.PUTT_SPEED_PER_OMEGA, MAX_PUTT_OMEGA)


## How far along the aim the ball must go to finish level with the pin.
static func _pin_reach(ball: Vector3, pin: Vector3, setup: ShotSetup) -> float:
	return (pin - ball).dot(Heading.to_dir(setup.aim_deg))


## Lost, wet or in the trees.
static func _spoiled(course: CourseData, ball: Vector3, shot: ShotResult) -> bool:
	return shot.outcome != ShotResult.REST or _leaves(course, shot.points, ball, 0.0) > 3.0


static func _straight_line(course: CourseData, ball: Vector3, aim_deg: float, distance: float) -> PackedVector3Array:
	var line := PackedVector3Array()
	var steps := maxi(2, ceili(distance / 0.5))
	for i in steps + 1:
		var p := ball + Heading.to_dir(aim_deg) * (distance * i / steps)
		line.append(course.ground(p.x, p.z))
	return line


## Turns the aim until wind or break brings the ball to the pin.
static func _aim_true(course: CourseData, ball: Vector3, lie: int, pin: Vector3, setup: ShotSetup, weather: WeatherState, player: PlayerInfo) -> void:
	var straight := Heading.between(ball, pin)
	var distance := Heading.dist(ball, pin)
	var putt := Clubs.is_putter(setup.club_id)
	var best_aim := setup.aim_deg
	var best_miss := INF
	for i in 8:
		var turned := cos(deg_to_rad(setup.aim_deg - straight))
		var power := _power_to(course, ball, lie, setup, distance * turned + (PUTT_PAST if putt else 0.0), weather, player)
		var shot := _play(course, ball, lie, setup, power, weather, player)
		# A putt has to be on line where it passes the hole, not where it would stop.
		var at := shot.end
		if putt:
			for j in range(1, shot.points.size()):
				var before := Heading.dist(ball, shot.points[j - 1])
				var after := Heading.dist(ball, shot.points[j])
				if after >= distance:
					at = shot.points[j - 1].lerp(shot.points[j], inverse_lerp(before, after, distance))
					break
		if Heading.dist(ball, at) < 0.1:
			break
		var miss := rad_to_deg(angle_difference(deg_to_rad(straight), deg_to_rad(Heading.between(ball, at))))
		# On bumpy ground a small turn can kick the ball elsewhere, so keep the best try, not the last.
		if absf(miss) < best_miss:
			best_miss = absf(miss)
			best_aim = setup.aim_deg
		if best_miss < 0.05:
			break
		setup.aim_deg = straight + clampf(setup.aim_deg - miss - straight, -45.0, 45.0)
	setup.aim_deg = fposmod(best_aim, 360.0)


static func _smooth_way(course: CourseData, from: Vector3, to: Vector3) -> bool:
	for i in 11:
		var p := from.lerp(to, i / 10.0)
		if not course.surface_at(p.x, p.z) in [Surface.GREEN, Surface.FRINGE, Surface.FAIRWAY]:
			return false
	return true


## Lands the ball on the green as early as possible and lets it roll: the lowest club that can.
static func _short_game_club(course: CourseData, ball: Vector3, lie: int, distance: float, aim_deg: float, weather: WeatherState, player: PlayerInfo) -> StringName:
	var s := ShotSetup.new()
	s.aim_deg = aim_deg
	var bag := Clubs.bag(player)
	for id: StringName in ([&"SW"] if lie == Surface.BUNKER else [&"PW", &"SW"]):
		if not id in bag:
			continue
		s.club_id = id
		var shot := _play(course, ball, lie, s, _power_to(course, ball, lie, s, distance, weather, player), weather, player)
		if course.surface_at(shot.landing.x, shot.landing.z) == Surface.GREEN and absf(_reach(shot, aim_deg) - distance) < maxf(1.0, distance * 0.08):
			return id
	return bag[-2]


## The pin is out of reach or behind trees: the full shot that leaves the easiest next one.
## `full` holds a full swing of each club along `aim_deg`; turning those is close enough here.
static func _best_advance(course: CourseData, hole: HoleData, ball: Vector3, lie: int, full: Dictionary, aim_deg: float, weather: WeatherState, player: PlayerInfo) -> ShotSetup:
	var options: Array[Dictionary] = []
	for id in Clubs.bag(player):
		if id == &"PT" or (id == &"DR" and lie != Surface.TEE):
			continue
		var s := ShotSetup.new()
		s.club_id = id
		s.aim_deg = aim_deg
		var shot: ShotResult = full[id] if full.has(id) else _play(course, ball, lie, s, 1.0, weather, player)
		# Only easy allows for the wind pushing the ball sideways.
		var drift := 0.0
		if player.difficulty != &"easy":
			drift = rad_to_deg(angle_difference(deg_to_rad(aim_deg), deg_to_rad(Heading.between(ball, shot.end))))
		var along := Heading.between(ball, _line_point(hole.line, ball, shot.total_m))
		for offset in range(-AIM_FAN, AIM_FAN + 1, AIM_STEP):
			var turn := along + offset - aim_deg
			var cost := _leaves(course, shot.points, ball, turn - drift) * 6.0 + absf(offset) * 0.2
			for spread: Array in [[0.0, 0.5], [-SPREAD_DEG, 0.25], [SPREAD_DEG, 0.25]]:
				cost += _finish_cost(course, hole, ball, shot, turn - drift + spread[0]) * spread[1]
			options.append({ cost = cost, club = id, aim = fposmod(aim_deg + turn, 360.0) })
	options.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.cost < b.cost)
	# Turning a shot is a guess: the ground differs. Take the best one that really stays dry.
	var best := ShotSetup.new()
	for option in options.slice(0, 20):
		best.club_id = option.club
		best.aim_deg = option.aim
		if not _spoiled(course, ball, _play(course, ball, lie, best, 1.0, weather, player)):
			return best
	best.club_id = options[0].club
	best.aim_deg = options[0].aim
	return best


## Metres still to go after this shot turned by `turn` degrees, plus the trouble it finds.
static func _finish_cost(course: CourseData, hole: HoleData, ball: Vector3, shot: ShotResult, turn: float) -> float:
	var end := _turned(shot.end, ball, turn)
	var landing := _turned(shot.landing, ball, turn)
	var trouble: float = TROUBLE.get(course.surface_at(end.x, end.z), 0.0)
	if course.surface_at(landing.x, landing.z) in [Surface.WATER, Surface.BUNKER, Surface.OUT]:
		trouble = maxf(trouble, TROUBLE[course.surface_at(landing.x, landing.z)])
	# A little further on matters too: nobody stops right at the water's edge on purpose.
	var wet := shot.outcome == ShotResult.WATER
	var beyond := end + (end - ball).normalized() * (3.0 if wet else 8.0)
	trouble = maxf(trouble, TROUBLE.get(course.surface_at(beyond.x, beyond.z), 0.0) * (1.0 if wet else 0.5))
	return _to_go(hole.line, end) + trouble


static func _turned(p: Vector3, ball: Vector3, turn: float) -> Vector3:
	return ball + (p - ball).rotated(Vector3.UP, -deg_to_rad(turn))


## Metres of tree the flight passes through, turned by `turn` degrees.
static func _leaves(course: CourseData, points: PackedVector3Array, ball: Vector3, turn: float) -> float:
	var metres := 0.0
	var last := _turned(points[0], ball, turn)
	for point in points:
		var p := _turned(point, ball, turn)
		var step := p.distance_to(last)
		if step < 2.0:
			continue
		last = p
		var height := p.y - course.height_at(p.x, p.z)
		for i in course.trees_near(p.x, p.z):
			if BallSim.tree_part(course, i, p.x, p.z, height):
				metres += step
				break
	return metres


## Metres to the end of the hole line, plus the way back to the line.
static func _to_go(line: PackedVector2Array, p: Vector3) -> float:
	var at := Vector2(p.x, p.z)
	var off := INF
	var rest := 0.0
	for i in line.size() - 1:
		var near := Geometry2D.get_closest_point_to_segment(at, line[i], line[i + 1])
		if near.distance_to(at) <= off:
			off = near.distance_to(at)
			rest = near.distance_to(line[i + 1])
		else:
			rest += line[i].distance_to(line[i + 1])
	return off + rest


## The first place on the hole line, from the ball on, that is `distance` away from the ball.
static func _line_point(line: PackedVector2Array, ball: Vector3, distance: float) -> Vector3:
	const PART := 5.0
	var at := Vector2(ball.x, ball.z)
	var off := INF
	var segment := 0
	var place := line[0]
	for i in line.size() - 1:
		var near := Geometry2D.get_closest_point_to_segment(at, line[i], line[i + 1])
		if near.distance_to(at) < off:
			off = near.distance_to(at)
			segment = i
			place = near
	while place.distance_to(at) < distance:
		if place.distance_to(line[segment + 1]) > PART:
			place = place.move_toward(line[segment + 1], PART)
		elif segment + 2 < line.size():
			segment += 1
			place = line[segment]
		else:
			place = line[-1]
			break
	return Vector3(place.x, ball.y, place.y)
