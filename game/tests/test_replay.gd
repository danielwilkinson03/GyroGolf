extends TestCase
## Replays: every angle shows the shot that was played and ends where it ended, the best shot is a
## good one, the live game always comes first, and a video has every frame and its sound.

var course := DemoCourse.build()
var weather := WeatherState.new()


## Stands in for the phone's video encoder.
class FakePhone extends Object:
	signal cast_changed(on: bool)
	signal device_changed(thermal: int, battery: int, charging: bool, power_saver: bool)
	signal join_link(text: String)
	signal scan_failed(reason: String)
	signal video_done(error: String)

	var frames := 0
	var size := Vector2i.ZERO
	var sound := PackedByteArray()
	var wrong_size := 0
	var cancelled := false
	var shared := ""

	func hasMotion() -> bool:
		return false

	func appVersion() -> String:
		return "test"

	func startVideo(_path: String, width: int, height: int, _fps: int, p_sound: PackedByteArray, _rate: int) -> bool:
		frames = 0
		cancelled = false
		size = Vector2i(width, height)
		sound = p_sound
		return true

	func addVideoFrame(pixels: PackedByteArray) -> void:
		frames += 1
		wrong_size += int(pixels.size() != size.x * size.y * 4)

	func videoBacklog() -> int:
		return 0

	func finishVideo() -> void:
		video_done.emit("")

	func cancelVideo() -> void:
		cancelled = true

	func shareFile(path: String) -> bool:
		shared = path
		return true


## There is nothing to draw with in these tests; tools/replay_pictures.sh films real pictures.
class BlankVideo extends ReplayVideo:
	func _shoot() -> void:
		_undrawn = false
		var blank := PackedByteArray()
		blank.resize(_screen.size.x * _screen.size.y * 4)
		_deliver.call_deferred(blank, _take)


func _replay(ball: Vector3, club: StringName, aim_off: float, power: float, left := false) -> ShotReplay:
	var hole := course.holes[0]
	var r := ShotReplay.new()
	r.course = course
	r.player = PlayerInfo.new()
	r.player.id = "a"
	r.player.left_handed = left
	r.turn = TurnInfo.new()
	r.turn.player_id = "a"
	r.turn.par = hole.par
	r.turn.ball = ball
	r.turn.pin = course.pin_position(hole)
	r.turn.lie = course.surface_at(ball.x, ball.z)
	r.turn.distance_m = Heading.dist(ball, r.turn.pin)
	r.turn.setup.club_id = club
	r.turn.setup.aim_deg = Heading.between(ball, r.turn.pin) + aim_off
	r.turn.putting = Clubs.is_putter(club)
	r.swing = SwingResult.new()
	r.swing.putt = r.turn.putting
	r.swing.power = power
	if r.turn.putting:
		var ideal: float = Caddie.predict(course, hole, ball, r.turn.lie, r.turn.setup, weather, r.player).target_power
		r.swing.omega = ideal * power * SwingProfile.new().putt_omega
	r.shot = BallPhysics.simulate(course, ball, BallPhysics.launch(r.swing, r.turn.setup, r.turn.lie, r.player), r.turn.setup.aim_deg, weather, r.turn.pin, 1)
	r.value = ShotValue.of(r.turn, r.shot)
	return r


func _some_shots(count: int) -> Array[ShotReplay]:
	var out: Array[ShotReplay] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var hole := course.holes[0]
	var pin := course.pin_position(hole)
	for i in count:
		if i % 4 == 3:
			var away := rng.randf_range(1.0, 11.0)
			var angle := rng.randf() * TAU
			out.append(_replay(course.ground(pin.x + cos(angle) * away, pin.z + sin(angle) * away), &"PT", rng.randf_range(-3, 3), rng.randf_range(0.6, 1.4), i % 8 == 3))
		else:
			var along := hole.line[0].lerp(hole.pin, rng.randf_range(0.0, 0.9))
			var ball := course.ground(along.x + rng.randf_range(-25, 25), along.y + rng.randf_range(-25, 25))
			out.append(_replay(ball, [&"DR", &"5I", &"8I", &"LW"][rng.randi() % 4], rng.randf_range(-10, 10), rng.randf_range(0.3, 1.0), i % 2 == 0))
	return out


func test_every_angle_sees_the_whole_shot() -> void:
	var bad := []
	var worst_ms := 0.0
	var shots := _some_shots(40)
	for n in shots.size():
		var r := shots[n]
		for angle in ReplayDirector.angles(r.shot):
			var began := Time.get_ticks_usec()
			var plan := ReplayDirector.plan(r, angle, n % 3 == 0)
			worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - began) / 1000.0)
			var fault := _fault(r, plan)
			if fault != "":
				bad.append("%d %s %s: %s" % [n, r.turn.setup.club_id, angle, fault])
	print("     slowest replay planned in %.0f ms" % worst_ms)
	check(bad.is_empty(), "%d bad: %s" % [bad.size(), bad.slice(0, 15)])


func _fault(r: ShotReplay, plan: ReplayDirector.Plan) -> String:
	if plan.clock[0] != ReplayDirector.START or plan.clock[-1] < r.shot.duration() + 1.0:
		return "does not show the whole shot"
	if plan.length() > 45.0:
		return "%.0f s long" % plan.length()
	var hidden := 0
	for i in plan.clock.size():
		var t := plan.clock[i]
		if i > 0 and t <= plan.clock[i - 1]:
			return "time stands still at %.2f s" % t
		var v := ShotDirector.track_at(plan.tracks, t).at(t)
		var at := r.shot.position_at(t)
		if v.pos.y < course.height_at(v.pos.x, v.pos.z) + 0.3:
			return "underground at %.1f s" % t
		if Sight.in_tree(course, v.pos, 0.0):
			return "in a tree at %.1f s" % t
		# The view of the swing lets the ball fly out of the picture.
		var swing_view := plan.tracks[0].start < 0.0 and t > 0.0 and t < ReplayDirector.SWING_VIEW_ENDS
		if not swing_view and rad_to_deg((v.dir as Vector3).angle_to(at - v.pos)) > v.fov * 0.47:
			return "ball out of the picture at %.1f s" % t
		if not swing_view and not Sight.clear(course, v.pos, at + Vector3.UP * 0.1) and not Sight.in_tree(course, at, 0.3):
			hidden += 1
	return "ball hidden %d%% of the time" % (100 * hidden / plan.clock.size()) if hidden > plan.clock.size() * 0.3 else ""


func test_slow_motion_is_slow_at_the_strike() -> void:
	var r := _replay(course.tee_position(course.holes[0], 0), &"DR", 0.0, 1.0)
	var normal := ReplayDirector.plan(r, &"tv", false)
	var slow := ReplayDirector.plan(r, &"tv", true)
	check_near(normal.length(), r.shot.duration() + ReplayDirector.HOLD - ReplayDirector.START, 0.05, "normal speed takes as long as the shot")
	check(slow.length() > normal.length() * 1.5, "slow motion takes longer: %.1f and %.1f s" % [slow.length(), normal.length()])
	var at := slow.screen_time(0.0)
	check_near((slow.shot_time(at + 0.1) - slow.shot_time(at)) / 0.1, ReplayDirector.SLOWEST, 0.05, "speed at the strike")


func test_shot_value() -> void:
	var tee := course.tee_position(course.holes[0], 0)
	var drive := _replay(tee, &"DR", -20.0, 1.0)
	check(drive.value < 1.0, "a drive is worth less than a hole in one")
	var pin := course.pin_position(course.holes[0])
	var tap_in := _made(0.3, ShotResult.HOLED, 0.0)
	var long_putt := _made(9.0, ShotResult.HOLED, 0.0)
	var missed := _made(9.0, ShotResult.REST, 0.5)
	check(tap_in.value < ShotValue.WORTH_SEEING, "nobody needs to see a tap-in: %.2f" % tap_in.value)
	check(long_putt.value > 0.9, "a long putt holed: %.2f" % long_putt.value)
	check(ShotReplay.best_of([tap_in, missed, long_putt] as Array[ShotReplay]) == long_putt, "the holed putt is the best")
	check(ShotReplay.best_of([tap_in, missed] as Array[ShotReplay]) == null, "a dull hole has no best shot")
	var wet := _made(9.0, ShotResult.WATER, 0.5)
	check(wet.value < 0.0, "a lost ball is never the best")
	check(pin.is_finite() and long_putt.result(&"yards") == "Holed", "a five on a par four gets no name: " + long_putt.result(&"yards"))


## A putt from `away` metres that ended `left` metres from the hole.
func _made(away: float, outcome: int, left: float) -> ShotReplay:
	var r := ShotReplay.new()
	r.turn = TurnInfo.new()
	r.turn.stroke = 6
	r.turn.lie = Surface.GREEN
	r.turn.distance_m = away
	r.shot = ShotResult.new()
	r.shot.outcome = outcome
	r.shot.end = Vector3(left, 0, 0)
	r.shot.end_surface = Surface.GREEN
	r.value = ShotValue.of(r.turn, r.shot)
	return r


## Through the stage, as App drives it.
func test_a_replay_lands_exactly_where_the_shot_did() -> void:
	var live := _on_stage()
	var stage: ShotStage = live.stage
	var told: Array = live.told
	for angle in ReplayDirector.angles(live.shot):
		stage.replay_command(&"replay", { shot = &"last", angle = angle, slow = false })
		check(await wait_until(func() -> bool: return _latest(told, &"replay").get("playing", false), 5.0), "%s plays" % angle)
		check(not stage._live.visible, "the live golfer and ball make way")
		# A few long steps, as on a phone that stutters.
		while not stage._replay.finished():
			stage._process(0.4)
		check(not _latest(told, &"replay").playing and not _latest(told, &"replay").interrupted, "it says that it ended")
		var ball := stage._replay._show._ball.position
		check(Vector2(ball.x - live.shot.end.x, ball.z - live.shot.end.z).length() < 0.001, "%s ends at %s, the shot at %s" % [angle, ball, live.shot.end])
	stage.replay_command(&"stop_replay", {})
	check(stage._live.visible and not stage.replaying(), "back to the live picture")


func test_the_live_game_comes_first() -> void:
	var live := _on_stage()
	var stage: ShotStage = live.stage
	var told: Array = live.told
	stage.replay_command(&"replay", { shot = &"last" })
	await wait_until(func() -> bool: return stage.replaying(), 5.0)
	stage.handle_event(&"turn", live.turn.to_dict())
	check(stage.replaying(), "a small change of aim can wait")
	var other: TurnInfo = TurnInfo.new().from_dict(live.turn.to_dict())
	other.ball += Vector3(30, 0, 0)
	var watching := stage.camera.global_position
	stage.handle_event(&"turn", other.to_dict())
	check(stage.replaying() and stage.camera.global_position == watching, "nor does the next turn take the camera")
	stage.handle_event(&"swing_state", { player_id = "a", state = &"arming" })
	check(not stage.replaying() and _latest(told, &"replay").interrupted, "a swing can't")
	check(stage.camera.global_position.distance_to(stage._view.pos) < 0.01, "the camera is back behind the ball")
	# Stopped while the cameras are still being planned.
	stage.replay_command(&"replay", { shot = &"last" })
	told.clear()
	stage.handle_event(&"hole", { hole = course.holes[1].to_dict() })
	check(told.any(func(t: Array) -> bool: return t[0] == &"replay" and t[1].interrupted), "the replay screen hears that it won't come")
	await tree.create_timer(0.5).timeout
	check(not stage.replaying(), "a late plan is dropped")
	check(stage.last_shot() == null, "a new hole starts without replays")
	stage.replay_command(&"replay", { shot = &"best" })
	check(_latest(told, &"replay").interrupted, "nothing to show")
	check(not stage._replay._golfer._golfers.is_empty(), "the replay's golfer is ready for the next one")
	stage.handle_event(&"round", { players = [], course_name = "Test" })
	check(stage._replay._golfer._golfers.is_empty(), "but a new round dresses them again")


func test_a_video_has_every_frame_and_sound() -> void:
	var phone := FakePhone.new()
	var before: Object = Platform._phone
	Platform.use_phone(phone)
	var live := _on_stage()
	var stage: ShotStage = live.stage
	var told: Array = live.told
	stage.set_process(true)
	stage.replay_command(&"save_video", { shot = &"last" })
	await wait_until(func() -> bool: return stage._video.running(), 10.0)
	var length: float = stage._replay.plan.length()
	check(await wait_until(func() -> bool: return _latest(told, &"video").get("done", false), 40.0), "the video is finished")
	check(_latest(told, &"video").ok, "and saved")
	check(phone.frames == floori(length * ReplayVideo.FPS) + 1 and phone.wrong_size == 0, "%d frames for %.1f s" % [phone.frames, length])
	check_near(phone.sound.size() / 8.0 / AudioServer.get_mix_rate(), length, 0.01, "seconds of sound")
	check(stage._replay.finished() and not stage.get_viewport().disable_3d, "the last picture stays and the course is drawn again")
	stage.replay_command(&"share_video", {})
	check(phone.shared.ends_with(".mp4"), "shared " + phone.shared)

	stage.replay_command(&"save_video", { shot = &"last" })
	await wait_until(func() -> bool: return stage._video.running(), 10.0)
	stage.replay_command(&"cancel_video", {})
	check(phone.cancelled and _latest(told, &"video").done and not _latest(told, &"video").ok, "cancelled")
	check(stage.replaying() and not stage.get_viewport().disable_3d, "the replay is still there to try again")
	stage.replay_command(&"save_video", { shot = &"last" })
	stage.handle_event(&"swing_state", { player_id = "a", state = &"arming" })
	await tree.create_timer(1.5).timeout
	check(not stage._video.running() and not stage.replaying(), "a swing stops a video that has hardly begun")
	stage.queue_free()
	await tree.process_frame
	Platform._phone = before
	phone.free()


func test_no_phone_no_video() -> void:
	var live := _on_stage()
	live.stage.set_process(true)
	live.stage.replay_command(&"save_video", { shot = &"last" })
	check(await wait_until(func() -> bool: return _latest(live.told, &"video").get("done", false), 10.0), "an answer")
	check(not _latest(live.told, &"video").ok and _latest(live.told, &"video").error != "", "that says why")
	check(not live.stage._video.running(), "and nothing left running")


func _on_stage() -> Dictionary:
	var stage := ShotStage.new()
	stage._video = BlankVideo.new()
	add_child(stage)
	stage.set_course(course)
	var told: Array = []
	stage.told.connect(func(name: StringName, data: Dictionary) -> void: told.append([name, data]))
	var r := _replay(course.tee_position(course.holes[0], 0), &"DR", -15.0, 0.9)
	stage.handle_event(&"round", { players = [r.player.to_dict()], course_name = "Test" })
	stage.handle_event(&"hole", { hole = course.holes[0].to_dict() })
	stage.handle_event(&"turn", r.turn.to_dict())
	stage.handle_event(&"shot", { player_id = "a", club_id = &"DR", aim_deg = r.turn.setup.aim_deg, swing = r.swing.to_dict(), shot = r.shot.to_dict() })
	stage.skip()
	stage._process(ReplayDirector.HOLD)
	stage._process(ShotDirector.HOLD)
	stage.handle_event(&"outcome", { player_id = "a", strokes = 1, penalty = 0, message = "", lie = r.shot.end_surface, pos = r.shot.end, done = false })
	var next: TurnInfo = TurnInfo.new().from_dict(r.turn.to_dict())
	next.ball = r.shot.end
	next.stroke = 2
	stage.handle_event(&"turn", next.to_dict())
	stage.set_process(false)
	return { stage = stage, told = told, shot = r.shot, turn = next }


func _latest(told: Array, name: StringName) -> Dictionary:
	for i in range(told.size() - 1, -1, -1):
		if told[i][0] == name:
			return told[i][1]
	return {}


func test_sounds_match_the_shot() -> void:
	var r := _replay(course.tee_position(course.holes[0], 0), &"DR", -15.0, 1.0)
	r.outcome = { strokes = 1, penalty = 0 }
	var plan := ReplayDirector.plan(r, &"highlight", false)
	var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var cues := ReplaySound.cues(r, plan)
	ReplaySound.atmosphere(weather)
	check(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == orphans, "nothing is left behind")
	var strike := plan.screen_time(0.0)
	check(cues.any(func(c: Dictionary) -> bool: return absf(c.at - strike) < 0.05), "a strike as the club meets the ball")
	var landing := plan.screen_time(r.shot.landing_t)
	check(cues.any(func(c: Dictionary) -> bool: return absf(c.at - landing) < 0.1), "a landing as it comes down")
	var began := Time.get_ticks_msec()
	var track := ReplaySound.mix(cues, ReplaySound.atmosphere(weather), plan.length())
	print("     %.0f s of sound mixed in %d ms" % [plan.length(), Time.get_ticks_msec() - began])
	var rate := AudioServer.get_mix_rate()
	check_near(track.size() / rate, plan.length(), 0.01, "as long as the replay")
	var loud := func(from: float, until: float) -> float:
		var most := 0.0
		for i in range(int(from * rate), int(until * rate)):
			most = maxf(most, track[i].length())
		return most
	check(loud.call(strike, strike + 0.1) > 4.0 * loud.call(0.2, 0.6), "the strike stands out: %.3f, before %.3f" % [loud.call(strike, strike + 0.1), loud.call(0.2, 0.6)])
	check(loud.call(0.5, 1.0) > 0.0005, "the course can be heard")


func test_no_hole_number_on_the_practice_ground() -> void:
	var r := _replay(course.tee_position(course.holes[0], 0), &"DR", -15.0, 0.9)
	check("par" in r.caption(&"yards").where, "a hole says so")
	r.course = PracticeGround.build()
	check(r.caption(&"yards").where == Clubs.display_name(&"DR"), "the range names only the club")


func test_a_shot_taken_back_is_not_replayed() -> void:
	var on := _on_stage()
	var stage: ShotStage = on.stage
	stage._replays[0].value = 1.0
	check(stage.best_shot() != null, "there is a best shot")
	stage.handle_event(&"outcome", { player_id = "a", strokes = 0, penalty = 0, message = "", lie = Surface.TEE, pos = Vector3.ZERO, done = false, mulligan = true })
	check(stage.best_shot() == null and stage.last_shot() == null, "gone after a mulligan")
	check(not _latest(on.told, &"replay").last, "and its button too")
	stage.queue_free()


## The whole app: the shot of the hole plays over the scorecard, gives way to it, and can be left early.
func test_shot_of_the_hole_in_the_app() -> void:
	var app: App = load("res://app/app.tscn").instantiate()
	add_child(app)
	await app._prepare_course(course)
	app.settings.best_replay = true
	var r := _replay(course.tee_position(course.holes[0], 0), &"DR", -15.0, 0.9)
	var play := func(hole: int) -> void:
		app._show(&"hole", { hole = course.holes[hole].to_dict(), index = hole, count = 3, fly_over = false })
		app._show(&"turn", r.turn.to_dict())
		app._show(&"shot", { player_id = "a", club_id = &"DR", aim_deg = r.turn.setup.aim_deg, swing = r.swing.to_dict(), shot = r.shot.to_dict() })
		app.stage._replays[0].value = 1.0
		app.stage.skip()
		await wait_until(func() -> bool: return app.stage._mode == ShotStage.Mode.STILL, 10.0)
		app._show(&"scorecard", { format = &"stroke", holes = [], rows = [], leader = "", summary = "", finished = false })
	app._show(&"round", { course_id = "demo", course_name = "Test", config = RoundConfig.new().to_dict(), weather = weather.to_dict(), players = [r.player.to_dict()] })
	await play.call(0)
	check(app.ui.top() is ReplaySheet, "it opens over the scorecard")
	await wait_until(func() -> bool: return app.stage.replaying(), 10.0)
	Engine.time_scale = 20.0
	check(await wait_until(func() -> bool: return app.ui.top() is ScorecardSheet, 20.0), "then makes way for the scorecard")
	Engine.time_scale = 1.0
	check(not app.stage.replaying(), "and the stage is free")
	await play.call(1)
	await wait_until(func() -> bool: return app.stage.replaying(), 10.0)
	app._show(&"hole", { hole = course.holes[2].to_dict(), index = 2, count = 3, fly_over = false })
	check(not app.stage.replaying() and app.ui.top() is PlayScreen, "the host moves on: a guest moves on too")
	app.settings.best_replay = false
	await play.call(2)
	check(app.ui.top() is ScorecardSheet, "switched off")
	app.queue_free()
