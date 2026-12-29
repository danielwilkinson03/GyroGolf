extends TestCase
## Spectators are decoration: never in the way of play, quiet for putts, gone on low quality.

var course := DemoCourse.build()


func _crowd(hole: HoleData, events := {}) -> Crowd:
	var crowd := Crowd.new()
	add_child(crowd)
	crowd.set_course(course)
	var config := RoundConfig.new()
	config.from_dict(config.to_dict().merged(events, true))
	crowd.handle_event(&"round", { config = config.to_dict() })
	await crowd.show_hole(hole, PackedVector3Array())
	return crowd


func _turn(ball: Vector3, pin: Vector3, putting: bool, par := 4) -> TurnInfo:
	var t := TurnInfo.new()
	t.ball = ball
	t.pin = pin
	t.putting = putting
	t.par = par
	return t


func _shot(from: Vector3, end: Vector3, outcome := ShotResult.REST) -> ShotResult:
	var s := ShotResult.new()
	s.points = PackedVector3Array([from, end])
	s.times = PackedFloat32Array([0.0, 2.0])
	s.end = end
	s.outcome = outcome
	return s


func test_only_the_closing_greens() -> void:
	var full := PackedInt32Array(range(1, 19))
	check(range(1, 19).filter(func(n: int) -> bool: return CrowdPlan.has_crowd(full, n)) == [9, 17, 18], "9, 17 and 18 of a full round")
	check(range(1, 10).filter(func(n: int) -> bool: return CrowdPlan.has_crowd(PackedInt32Array(range(1, 10)), n)) == [8, 9], "8 and 9 of nine holes")
	check(CrowdPlan.has_crowd(PackedInt32Array([18, 3]), 3) and not CrowdPlan.has_crowd(PackedInt32Array([18, 3]), 18), "the last hole as played")
	check(not CrowdPlan.has_crowd(full, 99), "not a hole of this round")


func test_nobody_stands_where_the_ball_is_played() -> void:
	var with_people := 0
	for file in DirAccess.get_files_at(CourseLibrary.BUILTIN):
		var on := CourseLibrary.read_file(CourseLibrary.BUILTIN.path_join(file))
		var numbers := PackedInt32Array()
		for hole in on.holes:
			numbers.append(hole.number)
		for hole in on.holes:
			if not CrowdPlan.has_crowd(numbers, hole.number):
				continue
			var plan := CrowdPlan.plan(on, hole, PackedVector3Array())
			var where := "%s hole %d" % [on.id, hole.number]
			with_people += int(plan.people.size() > 40)
			print("   ", where, ": ", plan.people.size(), " people, ", plan.stands.size(), " stands")
			check(plan.people.size() <= CrowdPlan.MOST, "not too many: " + where)
			var spots := PackedVector2Array()
			for person: Dictionary in plan.people:
				spots.append(Vector2(person.at.x, person.at.z))
			for rope: Transform3D in plan.ropes:
				spots.append(Vector2(rope.origin.x, rope.origin.z))
			for stand: Dictionary in plan.stands:
				var facing: Vector2 = stand.facing
				for corner: Vector2 in [Vector2(-6, 0), Vector2(6, 0), Vector2(-6, 5.6), Vector2(6, 5.6)]:
					spots.append(Vector2(stand.at.x, stand.at.z) + facing.orthogonal() * corner.x - facing * corner.y)
			for p in spots:
				check(on.surface_at(p.x, p.y) in [Surface.ROUGH, Surface.DEEP_ROUGH, Surface.OUT], "only on rough: " + where)
				check(Scatter.from_play(on, p) > 14.0, "clear of play: " + where)
	check(with_people >= 20, "most closing greens have a crowd: %d" % with_people)


func test_low_quality_and_practice_have_no_crowd() -> void:
	var last: HoleData = course.holes[-1]
	var crowd := await _crowd(last)
	check(crowd.visible and crowd._rows.size() > 30, "people at the last green: %d" % crowd._rows.size())
	crowd.set_level(0)
	check(not crowd.visible, "low quality drops them")
	crowd.set_level(2)
	check(crowd.visible, "and high brings them back")
	var w := WeatherState.new()
	w.sun_elevation_deg = -20.0
	crowd.apply(w)
	check(not crowd.visible, "they go home at night")
	w.sun_elevation_deg = 40.0
	crowd.apply(w)
	await crowd.show_hole(course.holes[0], PackedVector3Array())
	check(not crowd.visible, "none at the first green")
	crowd.queue_free()
	for mode: StringName in [&"range", &"green", &"closest"]:
		var practice := await _crowd(last, { mode = mode })
		check(practice._rows.is_empty(), "none in %s" % mode)
		practice.queue_free()


func test_a_late_plan_for_an_old_hole_is_dropped() -> void:
	var crowd := Crowd.new()
	add_child(crowd)
	crowd.set_course(course)
	crowd.show_hole(course.holes[-1], PackedVector3Array())
	await crowd.show_hole(course.holes[0], PackedVector3Array())
	for i in 30:
		await tree.process_frame
	check(crowd._rows.is_empty() and crowd._stands.is_empty(), "nobody at the first green")
	crowd.queue_free()


func test_quiet_for_a_putt_then_a_cheer() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var last: HoleData = course.holes[-1]
	var crowd := await _crowd(last)
	var pin := course.pin_position(last)
	camera.look_at_from_position(pin + Vector3(0, 2, 8), pin)
	var ball := pin + Vector3(7.5, 0, 0)
	crowd.handle_event(&"turn", _turn(ball + Vector3(60, 0, 0), pin, false).to_dict())
	await tree.process_frame
	check(crowd._sound.murmur > 0.5, "they talk before a long shot")
	crowd.handle_event(&"swing_state", { state = "address" })
	await tree.process_frame
	check(crowd._sound.murmur == 0.0, "quiet while a player stands over the ball")
	crowd.handle_event(&"turn", _turn(ball, pin, true).to_dict())
	await tree.process_frame
	check(crowd._sound.murmur == 0.0, "quiet for a putt")
	var shot := _shot(ball, pin, ShotResult.HOLED)
	crowd.handle_event(&"shot", { shot = shot.to_dict() })
	crowd.shot_time(1.0)
	crowd.handle_event(&"outcome", { strokes = 3 })
	await tree.process_frame
	check(crowd._cheer.y <= 0.0, "nobody cheers before the ball is in")
	crowd.shot_time(2.0)
	await tree.process_frame
	check(crowd._cheer.x > 0.5 and crowd._cheer.y > 0.0, "a birdie putt is cheered")
	check(crowd._sound.murmur > 0.5, "and they talk again")
	check(_watched(crowd).is_equal_approx(pin), "they look at the hole, not back at where the putt came from")
	crowd.handle_event(&"menu", {})
	await tree.process_frame
	check(not crowd.visible and crowd._sound.murmur == 0.0, "they are gone once the round is left")
	crowd.queue_free()
	camera.queue_free()


func test_how_they_take_a_shot() -> void:
	var pin := Vector3.ZERO
	var near := _turn(Vector3(3, 0, 0), pin, true)
	check(Crowd.mood_for(_shot(near.ball, pin, ShotResult.HOLED), near, 5).cheer == 0.0, "a short putt for bogey: applause only")
	check(Crowd.mood_for(_shot(near.ball, pin, ShotResult.HOLED), near, 3).cheer == 1.0, "birdie: cheers")
	check(Crowd.mood_for(_shot(near.ball, Vector3(-0.4, 0, 0)), near, 4).groan > 0.0, "a short miss: a groan")
	var far := _turn(Vector3(140, 0, 0), pin, false)
	check(Crowd.mood_for(_shot(far.ball, Vector3(1, 0, 0)), far, 2).cheer > 0.0, "a shot stone dead: cheers")
	check(Crowd.mood_for(_shot(far.ball, Vector3(30, 0, 0)), far, 2) == { clap = 0.0, cheer = 0.0, groan = 0.0 }, "an ordinary shot: nothing")
	check(Crowd.mood_for(_shot(far.ball, Vector3(20, 0, 0), ShotResult.WATER), far, 2).groan > 0.0, "in the water: a groan")


func test_nobody_blocks_the_player_or_the_camera() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var last: HoleData = course.holes[-1]
	var crowd := await _crowd(last)
	var pin := course.pin_position(last)
	var person: Dictionary = crowd._plan.people[0]
	# A ball that ends up among the people, or behind them.
	for behind: float in [0.0, 4.0]:
		var ball: Vector3 = person.at - Vector3(person.facing.x, 0, person.facing.y) * behind
		camera.look_at_from_position(ball + (ball - pin).normalized() * 5.0 + Vector3.UP * 1.8, pin)
		crowd.handle_event(&"turn", _turn(ball, pin, false).to_dict())
		var start := Time.get_ticks_usec()
		crowd._regroup(camera)
		print("   regroup: %.2f ms" % ((Time.get_ticks_usec() - start) / 1000.0))
		var drawn := _standing(crowd)
		check(drawn.size() > 5, "others are still there: %d" % drawn.size())
		for at in drawn:
			check(not Crowd._in_line(at, ball, pin, 2.4), "the line to the flag is free")
			check(at.distance_to(ball) > 4.9, "room to swing")
	crowd.queue_free()
	camera.queue_free()


func _watched(crowd: Crowd) -> Vector3:
	return crowd._material.get_shader_parameter(&"watching")


func test_talks_again_after_a_practice_swing() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var last: HoleData = course.holes[-1]
	var crowd := await _crowd(last)
	var pin := course.pin_position(last)
	camera.look_at_from_position(pin + Vector3(0, 2, 8), pin)
	crowd.handle_event(&"turn", _turn(pin + Vector3(60, 0, 0), pin, false).to_dict())
	crowd.handle_event(&"swing_state", { state = "down" })
	crowd.handle_event(&"practice", {})
	await tree.process_frame
	check(crowd._sound.murmur > 0.5, "no longer waiting for a swing")
	crowd.queue_free()
	camera.queue_free()


func test_makes_room_when_the_ball_moves_but_the_camera_does_not() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var last: HoleData = course.holes[-1]
	var crowd := await _crowd(last)
	var pin := course.pin_position(last)
	var at: Vector3 = crowd._plan.people[0].at
	camera.look_at_from_position(pin + Vector3.UP * 2.0, at)
	crowd.handle_event(&"turn", _turn(pin + (pin - at), pin, false).to_dict())
	# The signal comes before the frame's own work, so wait twice.
	await tree.process_frame
	await tree.process_frame
	check(_standing_near(crowd, at) > 0, "people there at first")
	crowd.handle_event(&"turn", _turn(at, pin, false).to_dict())
	await tree.process_frame
	await tree.process_frame
	check(_standing_near(crowd, at) == 0, "room to swing at the new ball")
	crowd.queue_free()
	camera.queue_free()


## Where everybody drawn on their feet is. From the buffer: without a screen, Godot answers zero for each one's transform.
func _standing(crowd: Crowd) -> PackedVector3Array:
	var out := PackedVector3Array()
	for group in crowd._groups:
		var data := group.multimesh.buffer
		for i in group.multimesh.visible_instance_count:
			var o := i * Trees.FLOATS
			if data[o + 18] < 0.5:
				out.append(Vector3(data[o + 3], data[o + 7], data[o + 11]))
	return out


func _standing_near(crowd: Crowd, at: Vector3) -> int:
	return Array(_standing(crowd)).filter(func(p: Vector3) -> bool: return p.distance_to(at) < 4.9).size()


func test_the_rounds_own_settings_are_left_alone() -> void:
	var crowd := Crowd.new()
	add_child(crowd)
	crowd.set_course(course)
	var config := RoundConfig.new().to_dict()
	crowd.handle_event(&"round", { config = config })
	await crowd.show_hole(course.holes[-1], PackedVector3Array())
	check(config.holes.is_empty(), "\"all holes\" stays \"all holes\"")
	crowd.queue_free()


func test_the_grass_makes_way_on_high_quality() -> void:
	var view := CourseView.new()
	add_child(view)
	await view.load_course(course)
	view.set_quality(&"high")
	var full := view._grass.density
	var w := WeatherState.new()
	w.sun_elevation_deg = 40.0
	await view.set_weather(w)
	view.show_hole(course.holes[-1])
	check(await wait_until(func() -> bool: return view._crowd.visible, 10.0), "a crowd at the last green")
	check(view._grass.density < full, "fewer blades with a crowd")
	view.show_hole(course.holes[0])
	check(view._grass.density == full, "all of them without")
	view.queue_free()


func test_a_grandstand_never_hides_a_replay() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var last: HoleData = course.holes[-1]
	var crowd := await _crowd(last)
	check(not crowd._plan.stands.is_empty(), "the last green has a stand")
	var pin := course.pin_position(last)
	crowd.handle_event(&"turn", _turn(pin + Vector3(3, 0, 0), pin, true).to_dict())
	var stand: Dictionary = crowd._plan.stands[0]
	# From right behind the stand, looking at a ball on the green.
	camera.look_at_from_position(stand.at - Vector3(stand.facing.x, 0, stand.facing.y) * 14.0 + Vector3.UP * 1.5, pin)
	var again := _shot(pin + (pin - stand.at), pin)
	crowd.replay_moved(again, 1.0)
	await tree.process_frame
	await tree.process_frame
	check(not crowd._stands[0].visible, "out of the way")
	check(_watched(crowd).is_equal_approx(again.position_at(1.0)), "they watch the replay")
	crowd.replay_moved(null, 0.0)
	camera.look_at_from_position(pin + Vector3.UP * 2.0, stand.at)
	await tree.process_frame
	await tree.process_frame
	check(crowd._stands[0].visible, "back afterwards")
	crowd.queue_free()
	camera.queue_free()
