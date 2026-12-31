extends TestCase
## Ball flight, bounce, roll and putting against published numbers and plain golf sense.

const START := Vector3(0, 0, 290)

## Published full-swing carries in metres. Driver to wedge: TrackMan PGA Tour averages. The other
## wedges: scratch golfers in Shot Scope's data, because no tour launch-monitor average is published.
const PUBLISHED_CARRY := {
	&"DR": 251.0, &"3W": 222.0, &"5W": 210.0, &"4H": 206.0, &"3I": 194.0, &"4I": 186.0, &"5I": 177.0, &"6I": 167.0, &"7I": 157.0, &"8I": 146.0,
	&"9I": 135.0, &"PW": 124.0, &"GW": 115.2, &"SW": 96.0, &"LW": 78.6,
}
## TrackMan again: peak height in metres and landing angle in degrees.
const PUBLISHED_SHAPE := { &"DR": [29.0, 38.0], &"5I": [28.0, 49.0], &"7I": [29.0, 50.0], &"9I": [27.0, 51.0], &"PW": [27.0, 52.0] }


## 600 x 600 m of one surface, tilted: `east` and `south` are the rise per metre.
func _ground(surface: int, east := 0.0, south := 0.0) -> CourseData:
	var c := CourseData.new()
	c.cols = 3
	c.rows = 3
	c.cell = 300.0
	c.origin = Vector2(-300, -300)
	for r in 3:
		for col in 3:
			c.heights.append((col - 1) * 300.0 * east + (r - 1) * 300.0 * south)
	c.s_cols = 600
	c.s_rows = 600
	c.surfaces.resize(360000)
	c.surfaces.fill(surface)
	c.prepare()
	return c


func _weather(wind := 0.0, from := 0.0) -> WeatherState:
	var w := WeatherState.new()
	w.temp_c = 25.0
	w.wind_ms = wind
	w.gust_ms = wind
	w.wind_from_deg = from
	return w


func _player(level := &"pro", difficulty := &"pro") -> PlayerInfo:
	var p := PlayerInfo.new()
	p.level = level
	p.difficulty = difficulty
	return p


func _swing(power := 1.0, face := 0.0, path := 0.0) -> SwingResult:
	var s := SwingResult.new()
	s.power = power
	s.face_deg = face
	s.path_deg = path
	return s


func _setup(club: StringName, curve := 0.0) -> ShotSetup:
	var s := ShotSetup.new()
	s.club_id = club
	s.curve = curve
	return s


func _hit(c: CourseData, club: StringName, weather: WeatherState, swing := _swing(), curve := 0.0, lie := Surface.TEE) -> ShotResult:
	return BallPhysics.simulate(c, START, BallPhysics.launch(swing, _setup(club, curve), lie, _player()), 0.0, weather)


func _putt(c: CourseData, speed: float, cup := Vector3.INF, aim := 0.0, start := Vector3.ZERO) -> ShotResult:
	var l := Launch.new()
	l.speed = speed
	return BallPhysics.simulate(c, start, l, aim, _weather(), cup)


func test_tour_carries_match_published_averages() -> void:
	var c := _ground(Surface.FAIRWAY)
	for id: StringName in PUBLISHED_CARRY:
		var shot := _hit(c, id, _weather())
		check_near(shot.carry_m, PUBLISHED_CARRY[id], PUBLISHED_CARRY[id] * 0.05, "%s carry" % id)
		if PUBLISHED_SHAPE.has(id):
			check_near(shot.apex_m, PUBLISHED_SHAPE[id][0], 6.5, "%s peak height" % id)
			var i := shot.times.bsearch(shot.landing_t)
			var fall := shot.points[i] - shot.points[i - 1]
			check_near(rad_to_deg(atan2(-fall.y, -fall.z)), PUBLISHED_SHAPE[id][1], 9.5, "%s landing angle" % id)


func test_shorter_clubs_go_shorter_at_every_level() -> void:
	var c := _ground(Surface.FAIRWAY)
	for level: StringName in BallPhysics.LEVEL_SPEED:
		var last := INF
		for id in Clubs.ORDER.slice(0, -1):
			var shot := BallPhysics.simulate(c, START, BallPhysics.launch(_swing(), _setup(id), Surface.TEE, _player(level)), 0.0, _weather())
			check(shot.carry_m < last - 0.5, "%s %s carries %.0f after %.0f" % [level, id, shot.carry_m, last])
			last = shot.carry_m


func test_roll_after_landing() -> void:
	var drive := _hit(_ground(Surface.FAIRWAY), &"DR", _weather())
	check_near(drive.total_m - drive.carry_m, 20.0, 10.0, "a drive runs out on the fairway")
	var soft := _weather()
	soft.firmness = 0.1
	var baked := _weather()
	baked.firmness = 1.0
	check(_hit(_ground(Surface.FAIRWAY), &"DR", soft).total_m < _hit(_ground(Surface.FAIRWAY), &"DR", baked).total_m - 8.0, "firm ground runs further")
	var green := _ground(Surface.GREEN)
	check_near(_hit(green, &"7I", _weather()).total_m - _hit(green, &"7I", _weather()).carry_m, 4.0, 4.0, "a 7 iron holds the green")
	var wedge := _hit(green, &"LW", _weather())
	check(wedge.total_m < wedge.carry_m, "a full lob wedge spins back")


func test_green_roll_matches_the_stimpmeter() -> void:
	var c := _ground(Surface.GREEN)
	for stimp: float in [7.0, 10.0, 13.0]:
		c.stimp = stimp
		check_near(_putt(c, 1.83).total_m / 0.3048, stimp, stimp * 0.05, "stimp %s" % stimp)


## Metres a stroke of `omega` rad/s rolls on a level, average green.
func _stroke(omega: float) -> float:
	var swing := SwingResult.new()
	swing.putt = true
	swing.omega = omega
	return _putt(_ground(Surface.GREEN), BallPhysics.launch(swing, _setup(&"PT"), Surface.GREEN, _player()).speed).total_m


func test_putting_power_can_be_judged() -> void:
	check_near(_stroke(SwingProfile.PUTT_OMEGA), 12.4, 1.0, "a 100% putt")
	check(_stroke(SwingTrack.PUTT.min_speed) > 0.6, "the lightest tap that counts still rolls: %.2f m" % _stroke(SwingTrack.PUTT.min_speed))
	# Easy strokes really measured on a phone: 2.5 to 4.8 rad/s.
	check(_stroke(2.5) < 5.5, "an easy stroke is a short putt: %.1f m" % _stroke(2.5))
	check(_stroke(4.8) < 11.0, "a firm one stays on the green: %.1f m" % _stroke(4.8))
	for omega: float in [1.0, 2.0, 4.0]:
		var gain := _stroke(omega * 2.0) / _stroke(omega)
		check(gain > 2.0 and gain < 3.0, "twice the stroke from %.0f rolls %.1f times as far" % [omega, gain])
	for speed: float in [0.5, 2.0, 9.0]:
		check_near(BallPhysics.putt_speed(BallPhysics.putt_omega(speed)), speed, 0.001, "stroke and speed match")


func test_putts_break_and_change_pace_with_the_slope() -> void:
	var flat := _putt(_ground(Surface.GREEN), 2.5)
	var left_high := _putt(_ground(Surface.GREEN, -0.02), 2.5)
	check(left_high.end.x > 0.3, "breaks downhill to the right: %.2f" % left_high.end.x)
	check(_putt(_ground(Surface.GREEN, 0.0, -0.02), 2.5).total_m < flat.total_m * 0.85, "uphill is slower")
	check(_putt(_ground(Surface.GREEN, 0.0, 0.02), 2.5).total_m > flat.total_m * 1.2, "downhill is faster")
	check(_putt(_ground(Surface.GREEN, 0.0, 0.3), 2.0).duration() < 60.0, "even an impossible slope lets the ball stop")


func test_cup() -> void:
	var c := _ground(Surface.GREEN)
	var cup := Vector3(0, 0, -3)
	var good := _putt(c, 1.9, cup)
	check(good.outcome == ShotResult.HOLED and good.end == cup and good.points[-1] == cup, "a good putt drops")
	check(good.hit_kinds == PackedStringArray(["cup"]), "with its sound")
	check(_putt(c, 1.6, cup).outcome == ShotResult.REST, "a weak one stays short")
	check(_putt(c, 5.0, cup).outcome == ShotResult.REST, "one rammed into the pole bounces out")
	check(_putt(c, 1.9, cup, 2.0).outcome == ShotResult.REST, "a wide one misses")
	var edge := rad_to_deg(atan(0.045 / 3.0))
	check(_putt(c, 1.86, cup, edge).outcome == ShotResult.HOLED, "a dying ball falls in at the edge")
	check(_putt(c, 2.4, cup, edge).outcome == ShotResult.REST, "a quick one lips out")
	check(_putt(c, 1.9, Vector3(280, 0, -283), 0.0, Vector3(280, 0, -280)).outcome == ShotResult.HOLED, "same far from the middle of the course")


func test_flag_stops_a_ball() -> void:
	var c := _ground(Surface.GREEN)
	var chip := BallPhysics.launch(_swing(0.4), _setup(&"PW"), Surface.FAIRWAY, _player())
	var free := BallPhysics.simulate(c, START, chip, 0.0, _weather())
	var i := free.times.bsearch(free.landing_t) - 1
	var pin := Vector3(free.points[i].x, 0, free.points[i].z)
	var hit := BallPhysics.simulate(c, START, chip, 0.0, _weather(), pin)
	check("flag" in hit.hit_kinds and Heading.dist(hit.end, pin) < 3.0, "drops near the pole: %.1f m" % Heading.dist(hit.end, pin))


func test_wind_and_air() -> void:
	var c := _ground(Surface.FAIRWAY)
	var calm := _hit(c, &"7I", _weather())
	check(_hit(c, &"7I", _weather(6.0, 0.0)).carry_m < calm.carry_m - 10.0, "headwind")
	check(_hit(c, &"7I", _weather(6.0, 180.0)).carry_m > calm.carry_m + 5.0, "tailwind")
	check(_hit(c, &"7I", _weather(6.0, 270.0)).landing.x > 8.0, "wind from the west pushes east")
	var cold := _weather()
	cold.temp_c = 2.0
	check(_hit(c, &"7I", cold).carry_m < calm.carry_m - 1.0, "cold air is thicker")
	c.altitude_m = 1600.0
	check(_hit(c, &"DR", _weather()).carry_m > _hit(_ground(Surface.FAIRWAY), &"DR", _weather()).carry_m + 5.0, "thin air flies further")


func test_direction_and_curve() -> void:
	var c := _ground(Surface.FAIRWAY)
	var open := _hit(c, &"DR", _weather(), _swing(1.0, 3.0, 0.0))
	check(open.end.x > 10.0, "open face goes right")
	check(_hit(c, &"DR", _weather(), _swing(1.0, 0.0, 4.0)).end.x < -5.0, "in-to-out with a square face draws")
	check(_hit(c, &"DR", _weather(), _swing(1.0, -3.0, 0.0)).end.x < -10.0, "closed face goes left")
	for id: StringName in [&"DR", &"5I", &"9I", &"LW"]:
		for curve: float in [-1.0, 1.0]:
			var shaped := _hit(c, id, _weather(), _swing(), curve)
			var middle := shaped.points[shaped.points.size() / 4]
			check(signf(middle.x) == -curve, "%s starts to the other side" % id)
			check_near(shaped.end.x, 0.0, shaped.total_m * 0.02, "%s shaped shot comes back to the line" % id)
	var high := _setup(&"7I")
	high.height = 1.0
	var low := _setup(&"7I")
	low.height = -1.0
	var up := BallPhysics.simulate(c, START, BallPhysics.launch(_swing(), high, Surface.TEE, _player()), 0.0, _weather())
	var down := BallPhysics.simulate(c, START, BallPhysics.launch(_swing(), low, Surface.TEE, _player()), 0.0, _weather())
	check(up.apex_m > down.apex_m + 8.0, "high and low shots")
	var side_hill := _ground(Surface.FAIRWAY, 0.1)
	check(_hit(side_hill, &"9I", _weather()).landing.x < -2.0, "ball above the feet goes left")


func test_lies_and_difficulty() -> void:
	var c := _ground(Surface.ROUGH)
	var carry := {}
	for lie: int in [Surface.FAIRWAY, Surface.ROUGH, Surface.DEEP_ROUGH, Surface.BUNKER]:
		carry[lie] = _hit(c, &"7I", _weather(), _swing(), 0.0, lie).carry_m
	check(carry[Surface.FAIRWAY] > carry[Surface.ROUGH] and carry[Surface.ROUGH] > carry[Surface.DEEP_ROUGH], "worse grass costs more: %s" % carry)
	check(carry[Surface.BUNKER] < carry[Surface.FAIRWAY] * 0.9, "sand costs distance")
	var bad := _swing(1.0, 8.0, -4.0)
	bad.strike = 0.5
	var last := 0.0
	for difficulty: StringName in [&"easy", &"normal", &"pro"]:
		var l := BallPhysics.launch(bad, _setup(&"DR"), Surface.TEE, _player(&"pro", difficulty))
		check(l.azimuth_deg > last, "%s punishes more: %.1f" % [difficulty, l.azimuth_deg])
		last = l.azimuth_deg
	var easy := _player(&"amateur", &"easy")
	check(BallPhysics.launch(_swing(0.5), _setup(&"7I"), Surface.TEE, easy).speed < BallPhysics.launch(_swing(1.0), _setup(&"7I"), Surface.TEE, easy).speed * 0.6, "power is never helped")


func test_water_and_out_of_bounds() -> void:
	var c := _ground(Surface.FAIRWAY)
	c.surfaces.fill(Surface.WATER)
	var wet := _hit(c, &"7I", _weather())
	check(wet.outcome == ShotResult.WATER and wet.hit_kinds[-1] == "splash" and wet.end_surface == Surface.WATER, "splash")
	check(_hit(_ground(Surface.OUT), &"7I", _weather()).outcome == ShotResult.OUT, "out of bounds")
	var off_map := BallPhysics.simulate(_ground(Surface.FAIRWAY), START, BallPhysics.launch(_swing(), _setup(&"DR"), Surface.TEE, _player()), 180.0, _weather())
	check(off_map.outcome == ShotResult.OUT, "off the edge of the map")


func test_trees() -> void:
	var c := _ground(Surface.FAIRWAY)
	for x in range(-20, 21, 4):
		for z in range(240, 272, 4):
			c.trees.append_array(PackedFloat32Array([x, z, 18.0, 4.0, 0]))
	c.prepare()
	var l := BallPhysics.launch(_swing(), _setup(&"DR"), Surface.TEE, _player())
	var stopped := 0
	for i in 20:
		var shot := BallPhysics.simulate(c, START, l, 0.0, _weather(), Vector3.INF, i)
		if "tree" in shot.hit_kinds and shot.total_m < 200.0:
			stopped += 1
	check(stopped >= 15, "a wood stops most low drives: %d of 20" % stopped)
	var predicted := BallPhysics.simulate(c, START, l, 0.0, _weather(), Vector3.INF, 1, true)
	check(predicted.hit_kinds.find("tree") == -1, "predictions leave out luck")
	check(BallSim.tree_part(c, 0, -20, 240, 2.0) == 2 and BallSim.tree_part(c, 0, -20, 240, 10.0) == 1 and BallSim.tree_part(c, 0, -20, 240, 18.5) == 0, "trunk, leaves, nothing")


func test_trunks() -> void:
	var c := _ground(Surface.WOODS)
	# Two overlapping trunks, bare for the first 9 m, right in front of the ball.
	c.trees = PackedFloat32Array([0, 250, 12.0, 2.0, 2, 0.1, 250.1, 12.0, 2.0, 2])
	c.prepare()
	var l := Launch.new()
	l.speed = 60.0
	l.launch_deg = 6.0
	for i in 30:
		var shot := BallPhysics.simulate(c, START, l, 0.0, _weather(), Vector3.INF, i)
		check("tree" in shot.hit_kinds and shot.end.z > 248.0 and shot.hit_kinds.size() < 60, "a fast ball never flies through a trunk")
	l.speed = 12.0
	l.launch_deg = 0.0
	var rolled := BallPhysics.simulate(c, Vector3(0, 0, 254), l, 0.0, _weather())
	check("tree" in rolled.hit_kinds and rolled.end.z > 250.0, "nor rolls through one")


func test_left_handers_are_mirrored() -> void:
	var left := _player()
	left.left_handed = true
	var s := _swing(1.0, 4.0, -1.0)
	s.omega = 2.0
	for club: StringName in [&"7I", &"PT"]:
		var a := BallPhysics.launch(s, _setup(club, 0.5), Surface.FAIRWAY, _player())
		var b := BallPhysics.launch(s, _setup(club, 0.5), Surface.FAIRWAY, left)
		check(a.azimuth_deg == -b.azimuth_deg and a.spin_axis_deg == -b.spin_axis_deg and a.azimuth_deg != 0.0, "%s mirrored" % club)


func test_broken_numbers_do_no_harm() -> void:
	var s := _swing(NAN, INF, NAN)
	s.omega = INF
	s.strike = NAN
	for club: StringName in [&"DR", &"PT"]:
		var shot := BallPhysics.simulate(_ground(Surface.GREEN), START, BallPhysics.launch(s, _setup(club), Surface.GREEN, _player()), 0.0, _weather())
		check(shot.end.is_finite() and shot.total_m < 100.0, "%s stays on the course" % club)


func test_bank_in_front_of_the_ball() -> void:
	var c := _ground(Surface.FAIRWAY)
	c.cell = 2.0
	c.cols = 301
	c.rows = 301
	c.heights.resize(301 * 301)
	for r in 301:
		for col in 301:
			c.heights[r * 301 + col] = clampf((290.0 - (-300.0 + r * 2.0)) * 0.5, 0.0, 2.0)
	var shot := BallPhysics.simulate(c, START, BallPhysics.launch(_swing(), _setup(&"3W"), Surface.FAIRWAY, _player(&"amateur")), 0.0, _weather())
	check(shot.apex_m > 6.0 and shot.duration() < 40.0, "glances off the bank and flies: %.1f m high" % shot.apex_m)


func test_shots_settle_on_rough_ground() -> void:
	var c := _ground(Surface.ROUGH)
	c.cell = 2.0
	c.cols = 301
	c.rows = 301
	c.heights.resize(301 * 301)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in c.heights.size():
		c.heights[i] = rng.randf_range(0.0, 1.5)
	var most := 0
	var longest := 0.0
	for i in 60:
		var from := c.ground(-150.0 + i * 5.0, 200.0)
		var shot := BallPhysics.simulate(c, from, BallPhysics.launch(_swing(0.3), _setup(&"DR"), Surface.ROUGH, _player()), 0.0, _weather())
		most = maxi(most, shot.points.size())
		longest = maxf(longest, shot.duration())
	check(most < 1000 and longest < 40.0, "no shot sticks in a hollow: up to %d points, %.0f s" % [most, longest])


func test_repeatable_and_well_formed() -> void:
	var c := DemoCourse.build()
	var w := _weather(5.0, 200.0)
	w.gust_ms = 11.0
	var start := c.tee_position(c.holes[0], 0)
	var l := BallPhysics.launch(_swing(1.0, 2.0, -2.0), _setup(&"DR"), Surface.TEE, _player())
	var a := BallPhysics.simulate(c, start, l, 5.0, w, Vector3.INF, 3)
	var b := BallPhysics.simulate(c, start, l, 5.0, w, Vector3.INF, 3)
	check(a.points == b.points and a.times == b.times, "same inputs, same shot")
	check(BallPhysics.simulate(c, start, l, 5.0, w, Vector3.INF, 4).end != a.end, "gusts differ between shots")
	check(a.points[0] == start and a.points[-1] == a.end and a.points.size() == a.times.size(), "starts and ends in the right place")
	var ordered := true
	var above := true
	for i in range(1, a.points.size()):
		ordered = ordered and a.times[i] > a.times[i - 1]
		above = above and a.points[i].y >= c.height_at(a.points[i].x, a.points[i].z) - 0.01
	check(ordered, "times go forward")
	check(above, "never under the ground")
	var still := BallPhysics.simulate(c, start, Launch.new(), 0.0, w)
	check(still.end.is_equal_approx(start) and still.outcome == ShotResult.REST, "no speed, no movement")


func test_a_full_shot_is_quick_to_compute() -> void:
	var c := DemoCourse.build()
	var l := BallPhysics.launch(_swing(), _setup(&"DR"), Surface.TEE, _player())
	var worst := 0
	for i in 20:
		var t := Time.get_ticks_usec()
		BallPhysics.simulate(c, c.tee_position(c.holes[0], 0), l, 10.0, WeatherState.new(), Vector3.INF, i)
		worst = maxi(worst, Time.get_ticks_usec() - t)
	print("     slowest full shot: %.1f ms" % (worst / 1000.0))
	check(worst < 50000, "under 50 ms: %.1f" % (worst / 1000.0))


func test_rain_and_snow_change_the_shot() -> void:
	var c := _ground(Surface.FAIRWAY)
	var rain := _weather()
	rain.rain_mm_h = 4.0
	var snow := _weather()
	snow.snow = true
	snow.rain_mm_h = 1.0
	var dry := _hit(c, &"DR", _weather())
	var wet := _hit(c, &"DR", rain)
	check(wet.launch.spin_rpm > dry.launch.spin_rpm * 1.1 and wet.carry_m < dry.carry_m - 4.0, "a wet driver spins more and carries less: %.0f, %.0f" % [wet.carry_m, dry.carry_m])
	check(wet.carry_m > dry.carry_m - 25.0, "but not wildly less")
	check(wet.total_m - wet.carry_m < dry.total_m - dry.carry_m, "wet turf runs less")
	check(_hit(c, &"LW", rain).launch.spin_rpm < _hit(c, &"LW", _weather()).launch.spin_rpm * 0.8, "a wet lob wedge loses spin")
	for level: StringName in [&"pro", &"junior"]:
		var launch := BallPhysics.launch(_swing(), _setup(&"9I"), Surface.TEE, _player(level))
		var change := BallPhysics.simulate(c, START, launch, 0.0, rain).launch.spin_rpm / launch.spin_rpm
		check_near(change, 1.0, 0.05, "a wet 9 iron keeps its spin for %s" % level)
	check(BallPhysics.green_speed(c, rain) < BallPhysics.green_speed(c, _weather()), "rain slows the greens")
	check(BallPhysics.green_speed(c, snow) < BallPhysics.green_speed(c, rain), "snow slows them more")
	check(_hit(c, &"DR", snow).total_m < dry.total_m - 10.0, "no run on snow")
	var l := BallPhysics.launch(_swing(), _setup(&"DR"), Surface.TEE, _player())
	var spin := l.spin_rpm
	BallPhysics.simulate(c, START, l, 0.0, rain)
	check(l.spin_rpm == spin, "the caller's launch is left alone")


func test_conditions_say_what_the_ball_does() -> void:
	var w := _weather(8.0)
	var e := Conditions.effects(w, 0.0, _player())
	check(e.into < -10.0 and e.with > 5.0, "wind: %s" % e)
	check(e.air > 0.0 and e.rain == 0.0, "warm and dry")
	w.temp_c = 2.0
	w.rain_mm_h = 5.0
	w.firmness = 0.1
	e = Conditions.effects(w, 0.0, _player())
	check(e.air < -3.0 and e.rain < -4.0 and e.ground < -3.0, "cold, wet and soft: %s" % e)
	check(Conditions.effects(w, 2000.0, _player()).air > e.air + 5.0, "mountain air")


func test_every_club_is_complete() -> void:
	for id in Clubs.ORDER:
		check(Clubs.NAMES.has(id) and (Clubs.TOUR.has(id) or Clubs.is_putter(id)), "%s has a name and numbers" % id)
		check(ResourceLoader.exists("res://assets/items/club_%s.glb" % Clubs.family(id)), "%s has a model" % id)
	check(Clubs.USUAL.size() == Clubs.MOST, "the standard bag is full")


func test_bag() -> void:
	var p := PlayerInfo.new()
	check(Clubs.bag(p) == Clubs.USUAL, "nothing chosen: the standard bag")
	p.bag = PackedStringArray(["PT", "7I", "7W", "nonsense", "7I", "3I"])
	check(Clubs.bag(p) == ([&"7W", &"3I", &"7I", &"PT"] as Array[StringName]), "known clubs, once, in order: %s" % [Clubs.bag(p)])
	check(Clubs.next(&"7W", 1, Clubs.bag(p)) == &"3I" and Clubs.next(&"PT", 1, Clubs.bag(p)) == &"PT", "steps through the bag")
	check(Clubs.next(&"7W", -1, Clubs.bag(p)) == &"7W", "stops at the longest")
	p.bag = PackedStringArray(["7W"])
	check(Clubs.bag(p) == ([&"7W", &"PT"] as Array[StringName]), "a putter is always there")
	p.bag = PackedStringArray(["PT"])
	check(Clubs.bag(p) == ([&"PT"] as Array[StringName]), "a putter alone still plays")
	p.bag = PackedStringArray(Clubs.ORDER)
	check(Clubs.bag(p).size() == Clubs.MOST and &"PT" in Clubs.bag(p), "never more than %d" % Clubs.MOST)
	var saved := PlayerInfo.new().from_dict(bytes_to_var(var_to_bytes(p.to_dict()))) as PlayerInfo
	check(saved.bag == p.bag, "a bag survives saving and sending")
