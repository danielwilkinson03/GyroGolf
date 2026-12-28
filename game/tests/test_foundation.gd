extends TestCase


func test_course_round_trip() -> void:
	var c := DemoCourse.build()
	check(c.holes.size() == 3, "three holes")
	check(c.surface_at(c.holes[0].pin.x, c.holes[0].pin.y) == Surface.GREEN, "pin is on the green")
	check(c.surface_at(c.holes[0].tees[0].x, c.holes[0].tees[0].y) == Surface.TEE, "tee is a tee")
	var copy := CourseData.from_dict(bytes_to_var(var_to_bytes(c.to_dict())))
	check(copy != null and copy.height_at(10, 20) == c.height_at(10, 20), "same ground after saving")
	var bad := c.to_dict()
	bad.cols = 9999
	check(CourseData.from_dict(bad) == null, "damaged course is refused")
	bad = c.to_dict()
	bad.surfaces = c.surfaces.duplicate()
	bad.surfaces[5] = 200
	check(CourseData.from_dict(bad) == null, "unknown surface is refused")
	bad = c.to_dict()
	bad.cell = NAN
	check(CourseData.from_dict(bad) == null, "not-a-number is refused")


func test_dto_ignores_wrong_types() -> void:
	var s: SwingResult = SwingResult.new().from_dict({ power = "lots", face_deg = 3, nonsense = 1 })
	check(s.power == 0.0 and s.face_deg == 3.0, "keeps good fields only")
	var t: TurnInfo = TurnInfo.new().from_dict(TurnInfo.new().to_dict())
	check(t.setup is ShotSetup, "nested objects survive")


func test_headings() -> void:
	check(Heading.to_dir(90).is_equal_approx(Vector3.RIGHT), "90 is east")
	check_near(Heading.between(Vector3.ZERO, Vector3(0, 0, 5)), 180, 0.01, "south")
	var w := WeatherState.new()
	w.wind_from_deg = 0.0
	check(w.wind_vector().z > 0.0, "north wind blows south")


## A whole round for two players through commands and events only, as a guest phone would see it.
func test_full_round() -> void:
	var g := Game.new()
	add_child(g)
	Engine.time_scale = 50.0
	var state := { over = false, shots = 0, holes = 0 }
	g.event.connect(func(name: StringName, data: Dictionary) -> void:
		data = bytes_to_var(var_to_bytes(data))
		match name:
			&"hole":
				state.holes += 1
				g.command.call_deferred("", &"intro_done", {})
			&"turn":
				var t: TurnInfo = TurnInfo.new().from_dict(data)
				if t.preview.is_empty():
					return
				var s := SwingResult.new()
				s.putt = t.putting
				s.power = t.target_power
				s.omega = t.target_power * SwingProfile.new().putt_omega
				g.command.call_deferred(t.player_id, &"swing", { swing = s.to_dict() })
			&"shot":
				state.shots += 1
				g.command.call_deferred("", &"shot_shown", {})
			&"scorecard":
				g.command.call_deferred("", &"next", {})
			&"round_over":
				state.over = data.finished and data.rows.size() == 2
	)
	var a := PlayerInfo.new()
	a.id = "a"
	var b := PlayerInfo.new()
	b.id = "b"
	g.start(DemoCourse.build(), [a, b], RoundConfig.new(), WeatherState.new())
	await wait_until(func() -> bool: return state.over, 60.0)
	Engine.time_scale = 1.0
	check(state.over, "round finished (%s)" % state)
	check(state.holes == 3 and state.shots >= 12, "played every hole: %s" % state)
