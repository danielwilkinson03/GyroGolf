extends TestCase


func _player(difficulty: StringName) -> PlayerInfo:
	var p := PlayerInfo.new()
	p.difficulty = difficulty
	return p


func _weather(wind := 0.0) -> WeatherState:
	var w := WeatherState.new()
	w.wind_ms = wind
	w.gust_ms = wind
	return w


## Swings exactly as the caddie says.
func _follow(c: CourseData, h: HoleData, ball: Vector3, lie: int, w: WeatherState, p: PlayerInfo, serial: int) -> ShotResult:
	var setup := Caddie.suggest(c, h, ball, lie, w, p)
	var advice := Caddie.predict(c, h, ball, lie, setup, w, p)
	check(advice.preview.size() > 1 and is_finite(advice.target_power) and advice.target_power > 0.0, "complete advice")
	var s := SwingResult.new()
	s.putt = Clubs.is_putter(setup.club_id)
	s.power = advice.target_power
	s.omega = advice.target_power * SwingProfile.new().putt_omega
	return BallPhysics.simulate(c, ball, BallPhysics.launch(s, setup, lie, p), setup.aim_deg, w, c.pin_position(h), serial)


func test_following_the_advice_plays_every_hole() -> void:
	var c := DemoCourse.build()
	for difficulty: StringName in [&"easy", &"normal", &"pro"]:
		for wind: float in [0.0, 6.0]:
			for h in c.holes:
				var ball := c.tee_position(h, 0)
				var lie: int = Surface.TEE
				var strokes := 0
				var holed := false
				while strokes < h.par + 5 and not holed:
					strokes += 1
					var shot := _follow(c, h, ball, lie, _weather(wind), _player(difficulty), strokes)
					holed = shot.outcome == ShotResult.HOLED
					if shot.outcome == ShotResult.REST:
						ball = shot.end
						lie = shot.end_surface
				check(holed, "%s, wind %d, hole %d finished in %d strokes" % [difficulty, wind, h.number, strokes])


func test_dog_leg_aims_down_the_fairway() -> void:
	var c := DemoCourse.build()
	var h := c.holes[2]
	var s := Caddie.suggest(c, h, c.tee_position(h, 0), Surface.TEE, _weather(), _player(&"normal"))
	var down := Heading.between(c.tee_position(h, 0), c.ground(h.line[1].x, h.line[1].y))
	check(s.club_id in [&"DR", &"3W"], "long club: %s" % s.club_id)
	check(absf(rad_to_deg(angle_difference(deg_to_rad(s.aim_deg), deg_to_rad(down)))) < 15.0, "aims down the hole line, not at the pin")


func test_full_swings_only_reach_so_far() -> void:
	var c := DemoCourse.build()
	var h := c.holes[0]
	var tee := c.tee_position(h, 0)
	var s := ShotSetup.new()
	s.aim_deg = Heading.between(tee, c.pin_position(h))
	check(Caddie.predict(c, h, tee, Surface.TEE, s, _weather(), _player(&"normal")).target_power == 1.0, "out of reach means a full swing")


func test_easy_allows_for_wind_and_break_and_pro_does_not() -> void:
	var c := DemoCourse.build()
	var h := c.holes[1]
	var pin := c.pin_position(h)
	var tee := c.tee_position(h, 0)
	var cross := _weather(7.0)
	cross.wind_from_deg = Heading.between(tee, pin) - 90.0
	var calm_aim := Caddie.suggest(c, h, tee, Surface.TEE, _weather(), _player(&"easy")).aim_deg
	var wind_aim := Caddie.suggest(c, h, tee, Surface.TEE, cross, _player(&"easy")).aim_deg
	var turned := rad_to_deg(angle_difference(deg_to_rad(calm_aim), deg_to_rad(wind_aim)))
	check(turned < -2.0, "easy aims into the wind: %.1f" % turned)
	var pro := Caddie.suggest(c, h, tee, Surface.TEE, cross, _player(&"pro"))
	check_near(pro.aim_deg, Heading.between(tee, pin), 0.01, "pro is left to read it")


func test_easy_putts_follow_the_read_into_the_hole() -> void:
	# A green that falls 3% to the east.
	var c := CourseData.new()
	c.cols = 2
	c.rows = 2
	c.cell = 100.0
	c.heights = PackedFloat32Array([3, 0, 3, 0])
	c.s_cols = 1
	c.s_rows = 1
	c.s_cell = 100.0
	c.surfaces = PackedByteArray([Surface.GREEN])
	c.prepare()
	var h := HoleData.new()
	h.pin = Vector2(50, 50)
	h.line = PackedVector2Array([Vector2(10, 50), h.pin])
	for metres: float in [1.0, 3.0, 8.0]:
		for i in 8:
			var ball := c.pin_position(h) + Heading.to_dir(i * 45.0) * metres
			ball.y = c.height_at(ball.x, ball.z)
			check(_follow(c, h, ball, Surface.GREEN, _weather(), _player(&"easy"), i).outcome == ShotResult.HOLED, "%s m from %d degrees" % [metres, i * 45])


## 100 x 600 m of flat fairway, playing north from z = 290 to a pin `metres` away.
func _range(metres: float) -> Array:
	var c := CourseData.new()
	c.cols = 2
	c.rows = 2
	c.cell = 600.0
	c.origin = Vector2(-300, -300)
	c.heights.resize(4)
	c.s_cols = 600
	c.s_rows = 600
	c.surfaces.resize(360000)
	c.surfaces.fill(Surface.FAIRWAY)
	c.prepare()
	var h := HoleData.new()
	h.pin = Vector2(0, 290 - metres)
	h.line = PackedVector2Array([Vector2(0, 290), h.pin])
	c.holes.append(h)
	return [c, h]


func _paint(c: CourseData, surface: int, near: float, far: float) -> void:
	for z in range(int(590 - far), int(590 - near)):
		for x in 600:
			c.surfaces[z * 600 + x] = surface


func test_never_advises_a_splash() -> void:
	var ball := Vector3(0, 0, 290)
	for metres in range(150, 260, 6):
		for pond: Array in [[metres - 45, metres - 8], [155, 192]]:
			if pond[1] > metres - 5:
				continue
			var made := _range(metres)
			_paint(made[0], Surface.WATER, pond[0], pond[1])
			for difficulty: StringName in [&"easy", &"normal"]:
				var shot := _follow(made[0], made[1], ball, Surface.FAIRWAY, _weather(), _player(difficulty), 1)
				check(shot.outcome == ShotResult.REST, "pin %d, water %s, %s: stays dry" % [metres, pond, difficulty])


func test_pro_pace_allows_for_the_fringe() -> void:
	var made := _range(20.0)
	_paint(made[0], Surface.GREEN, 0.0, 60.0)
	_paint(made[0], Surface.FRINGE, 0.0, 15.0)
	var ball := Vector3(0, 0, 290)
	var s := ShotSetup.new()
	s.club_id = &"PT"
	var advice := Caddie.predict(made[0], made[1], ball, Surface.FRINGE, s, _weather(), _player(&"pro"))
	var swing := SwingResult.new()
	swing.omega = advice.target_power * SwingProfile.new().putt_omega
	var shot := BallPhysics.simulate(made[0], ball, BallPhysics.launch(swing, s, Surface.FRINGE, _player(&"pro")), 0.0, _weather())
	check_near(shot.total_m, 20.3, 0.6, "20 m putt, mostly fringe")


func test_follows_a_dog_leg_from_the_middle_of_it() -> void:
	var line := PackedVector2Array([Vector2(0, 0), Vector2(0, -400), Vector2(200, -500)])
	var p := Caddie._line_point(line, Vector3(0, 0, -215), 150.0)
	check(p.x == 0.0 and absf(p.z + 365.0) <= 5.0, "stays on the first leg: %s" % p)


func test_easy_never_aims_off_into_trees() -> void:
	var made := _range(140.0)
	var c: CourseData = made[0]
	for z in range(50, 111, 5):
		c.trees.append_array(PackedFloat32Array([-7.0, 290.0 - z, 38.0, 5.0, 1]))
	c.prepare()
	var ball := Vector3(0, 0, 290)
	var w := _weather(9.0)
	w.wind_from_deg = 270.0
	var p := _player(&"easy")
	var s := Caddie.suggest(c, made[1], ball, Surface.FAIRWAY, w, p)
	var power: float = Caddie.predict(c, made[1], ball, Surface.FAIRWAY, s, w, p).target_power
	check(Caddie._leaves(c, Caddie._play(c, ball, Surface.FAIRWAY, s, power, w, p).points, ball, 0.0) <= 3.0, "the advised shot is clear")


func test_aims_away_from_trees() -> void:
	var c := DemoCourse.build()
	var h := c.holes[1]
	var ball := c.ground(h.pin.x - 120.0, h.pin.y)
	var clear := Caddie.suggest(c, h, ball, Surface.FAIRWAY, _weather(), _player(&"normal"))
	for z in range(-9, 10, 3):
		c.trees.append_array(PackedFloat32Array([ball.x + 25.0, ball.z + z, 12.0, 3.0, 0]))
		c.trees.append_array(PackedFloat32Array([ball.x + 28.0, ball.z + z, 12.0, 3.0, 0]))
	c.prepare()
	var blocked := Caddie.suggest(c, h, ball, Surface.FAIRWAY, _weather(), _player(&"normal"))
	check(blocked.aim_deg != clear.aim_deg or blocked.club_id != clear.club_id, "a wall of trees changes the plan")


## Whatever is in the bag, the advice uses only that and still gets round.
func test_advice_stays_in_the_bag() -> void:
	var c := DemoCourse.build()
	for ids: Array in [["7W", "3I", "7I", "GW"], ["DR"], ["5I"], ["LW"], ["DR", "9W", "5H", "9I"]]:
		var p := _player(&"easy")
		p.bag = PackedStringArray(ids)
		for h in c.holes:
			var ball := c.tee_position(h, 0)
			var lie: int = Surface.TEE
			for stroke in 6:
				var setup := Caddie.suggest(c, h, ball, lie, _weather(), p)
				check(setup.club_id in Clubs.bag(p), "%s suggested from %s" % [setup.club_id, ids])
				var shot := _follow(c, h, ball, lie, _weather(), p, stroke)
				if shot.outcome == ShotResult.HOLED:
					break
				if shot.outcome == ShotResult.REST:
					ball = shot.end
					lie = shot.end_surface
			var left := Heading.dist(ball, c.pin_position(h))
			# A lob wedge alone can't carry the water on hole 2.
			check(ids == ["LW"] or left < Heading.dist(c.tee_position(h, 0), c.pin_position(h)) * 0.8, "%s gets nearer on hole %d: %.0f m left" % [ids, h.number, left])


func test_new_clubs_are_suggested() -> void:
	var c := DemoCourse.build()
	var p := _player(&"normal")
	p.bag = PackedStringArray(["DR", "7W", "7I", "PW"])
	var seen := {}
	for h in c.holes:
		for i in 12:
			var on := h.line[0].lerp(h.line[-1], i / 12.0)
			seen[Caddie.suggest(c, h, c.ground(on.x, on.y), Surface.FAIRWAY, _weather(), p).club_id] = true
	check(seen.has(&"7W"), "a 7 wood gets used: %s" % [seen.keys()])
	check(not seen.has(&"DR"), "no driver off the ground")
