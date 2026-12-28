extends Node
## Plays one of flyover, drive, approach, bunker or putt through the real stage and course drawing and
## saves a picture of each important moment. tools/shots.sh runs them all and records a clip.

var view := CourseView.new()
var stage := ShotStage.new()
var course := DemoCourse.build()
var weather := WeatherState.new()
var player := PlayerInfo.new()
var friend := PlayerInfo.new()
var out := ""
var finished := false


func _ready() -> void:
	out = OS.get_cmdline_user_args()[0]
	add_child(view)
	add_child(stage)
	_run.call_deferred()


func _run() -> void:
	player.id = "a"
	player.color = Color(0.9, 0.2, 0.15)
	friend.id = "b"
	friend.name = "Sam"
	friend.color = Color(0.2, 0.55, 1.0)
	await view.load_course(course)
	view.set_weather(weather)
	stage.set_course(course)
	stage.shot_finished.connect(func() -> void: finished = true)
	stage.flyover_finished.connect(func() -> void: finished = true)
	stage.handle_event(&"round", { players = [player.to_dict(), friend.to_dict()] })
	var hole := course.holes[0]
	var pin := course.pin_position(hole)
	view.show_hole(hole)
	stage.handle_event(&"hole", { hole = hole.to_dict(), index = 0, count = 3 })
	match OS.get_cmdline_user_args()[1]:
		"flyover":
			for i in 3:
				await _seconds(1.9)
				await _picture("flyover-%d" % (i + 1))
			await _until_finished()
		"drive":
			var tee := course.tee_position(hole, 0)
			await _play("drive", hole, tee, &"DR", Heading.between(tee, Vector3(-205, 0, 20)), 0.97)
		"approach":
			var fairway := course.ground(-206, 30)
			await _play("approach", hole, fairway, &"9I", Heading.between(fairway, pin) + 1.5, 0.93)
		"bunker":
			var sand := _bunker_near(pin)
			await _play("bunker", hole, sand, &"LW", Heading.between(sand, pin), 0.42)
		"putt":
			var green := course.ground(pin.x + 6.0, pin.z + 5.0)
			await _play("putt", hole, green, &"PT", Heading.between(green, pin), 1.0)
	print("SHOTS OK")
	get_tree().quit()


func _bunker_near(pin: Vector3) -> Vector3:
	var best := Vector3.INF
	for area in course.areas:
		var middle := Vector2.ZERO
		for p: Vector2 in area.rings[0]:
			middle += p / area.rings[0].size()
		var spot := course.ground(middle.x, middle.y)
		if area.surface == Surface.BUNKER and (not best.is_finite() or spot.distance_to(pin) < best.distance_to(pin)):
			best = spot
	return best


func _play(title: String, hole: HoleData, ball: Vector3, club: StringName, aim: float, power: float) -> void:
	var t := TurnInfo.new()
	t.player_id = player.id
	t.par = hole.par
	t.stroke += 1
	t.ball = ball
	t.pin = course.pin_position(hole)
	t.lie = course.surface_at(ball.x, ball.z)
	t.distance_m = Heading.dist(ball, t.pin)
	t.setup.club_id = club
	t.setup.aim_deg = aim
	t.putting = Clubs.is_putter(club)
	var spot := t.pin.lerp(ball, 0.35)
	t.balls = { friend.id: course.ground(spot.x + 1.2, spot.z + 0.8) }
	stage.handle_event(&"turn", t.to_dict())
	var guess := Caddie.predict(course, hole, ball, t.lie, t.setup, weather, player)
	t.preview = guess.preview
	t.target_power = guess.target_power
	stage.handle_event(&"turn", t.to_dict())
	await _seconds(1.4)
	await _picture(title + "-1-address")
	var swing := SwingResult.new()
	swing.putt = t.putting
	swing.power = power
	swing.omega = t.target_power * SwingProfile.new().putt_omega
	stage.handle_event(&"swing_state", { player_id = player.id, state = &"back" })
	await _seconds(1.0)
	await _picture(title + "-2-top")
	stage.handle_event(&"swing_state", { player_id = player.id, state = &"down" })
	await _seconds(0.1)
	var shot := BallPhysics.simulate(course, ball, BallPhysics.launch(swing, t.setup, t.lie, player), aim, weather, t.pin, 3)
	finished = false
	stage.handle_event(&"shot", { player_id = player.id, club_id = club, aim_deg = aim, swing = swing.to_dict(), shot = shot.to_dict() })
	var moments: Array[float] = [0.5, shot.landing_t * 0.6, shot.landing_t - 0.7, shot.landing_t + 0.3, shot.duration() + 0.6]
	if t.putting:
		moments = [0.7, shot.duration() * 0.45, shot.duration() * 0.75, shot.duration() + 0.3]
	for i in moments.size():
		while not finished and stage._t < moments[i]:
			await get_tree().process_frame
		await _picture("%s-%d" % [title, i + 3])
	await _until_finished()
	var holed := shot.outcome == ShotResult.HOLED
	stage.handle_event(&"outcome", { player_id = player.id, strokes = 3, penalty = 0, message = "", lie = shot.end_surface, pos = shot.end, done = holed })
	await _seconds(1.0)
	if holed:
		await _picture(title + "-8-reaction")
	await _seconds(0.8)


func _seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until_finished() -> void:
	while not finished:
		await get_tree().process_frame
	finished = false


func _picture(title: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, title])
