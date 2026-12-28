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
