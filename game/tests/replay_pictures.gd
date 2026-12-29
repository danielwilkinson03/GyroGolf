extends Node
## Films replays through the real stage and course drawing, with the game's own video code, and saves
## pictures along the way. tools/replay_pictures.sh turns the frames into videos with sound.
## Arguments: folder, shot (drive, approach or putt), angle, `slow` or `normal`, only every nth frame,
## picture height.

var out := ""


## Writes the frames and the sound to a folder instead of an MP4.
class FolderPhone extends Object:
	signal cast_changed(on: bool)
	signal device_changed(thermal: int, battery: int, charging: bool, power_saver: bool)
	signal join_link(text: String)
	signal scan_failed(reason: String)
	signal video_done(error: String)

	var folder := ""
	var count := 0
	var size := Vector2i.ZERO

	func hasMotion() -> bool:
		return false

	func appVersion() -> String:
		return "pictures"

	func startVideo(_path: String, width: int, height: int, _fps: int, sound: PackedByteArray, rate: int) -> bool:
		size = Vector2i(width, height)
		FileAccess.open(folder + "/sound.f32", FileAccess.WRITE).store_buffer(sound)
		FileAccess.open(folder + "/rate", FileAccess.WRITE).store_string(str(rate))
		return true

	func addVideoFrame(pixels: PackedByteArray) -> void:
		Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, pixels).save_jpg("%s/%04d.jpg" % [folder, count], 0.92)
		count += 1

	func videoBacklog() -> int:
		return 0

	func finishVideo() -> void:
		video_done.emit("")

	func cancelVideo() -> void:
		pass


## The game films every frame. Drawing without a graphics chip is slow, so this can skip some.
class SparseVideo extends ReplayVideo:
	var every := 1
	var small := Vector2i.ZERO

	func begin(player: ReplayPlayer, main: StageCamera, caption: Dictionary, sound: PackedVector2Array) -> void:
		super(player, main, caption, sound)
		_frames = ceili(float(_frames) / every)

	func film(delta: float) -> void:
		if _state == FILMING and not _undrawn:
			for i in every - 1:
				_player.advance(1.0 / FPS, _main)
		super(delta)

	func _pick_size(_root: Viewport) -> Vector2i:
		return small


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var phone := FolderPhone.new()
	phone.folder = out
	Platform.use_phone(phone)
	var course := DemoCourse.build()
	var hole := course.holes[0]
	var weather := WeatherState.new()
	var player := PlayerInfo.new()
	player.id = "a"
	player.name = "Alex"
	player.color = Color(0.9, 0.2, 0.15)
	var view := CourseView.new()
	var stage := ShotStage.new()
	var video := SparseVideo.new()
	video.every = int(args[4])
	video.small = Vector2i(int(args[5]) * 16 / 9, int(args[5]))
	stage._video = video
	add_child(view)
	add_child(stage)
	get_viewport().disable_3d = true
	await view.load_course(course)
	view.set_quality(&"medium")
	view.set_weather(weather)
	view.show_hole(hole)
	stage.set_course(course)

	var pin := course.pin_position(hole)
	var t := TurnInfo.new()
	t.player_id = player.id
	t.par = hole.par
	t.pin = pin
	t.ball = course.tee_position(hole, 0)
	t.setup.club_id = &"DR"
	t.setup.aim_deg = Heading.between(t.ball, Vector3(-205, 0, 20))
	match args[1]:
		"approach":
			t.ball = course.ground(-206, 30)
			t.setup.club_id = &"9I"
			t.setup.aim_deg = Heading.between(t.ball, pin) + 1.5
		"putt":
			t.ball = course.ground(pin.x + 6.0, pin.z + 5.0)
			t.setup.club_id = &"PT"
			t.setup.aim_deg = Heading.between(t.ball, pin)
	t.stroke = { "drive": 1, "approach": 2, "putt": 3 }[args[1]]
	t.lie = course.surface_at(t.ball.x, t.ball.z)
	t.distance_m = Heading.dist(t.ball, pin)
	t.putting = Clubs.is_putter(t.setup.club_id)
	var swing := SwingResult.new()
	swing.putt = t.putting
	swing.power = 0.95
	swing.omega = Caddie.predict(course, hole, t.ball, t.lie, t.setup, weather, player).target_power * SwingProfile.new().putt_omega
	if t.putting:
		# The caddie's pace with the aim that drops: try a few.
		for off: float in [0.0, 1.0, -1.0, 2.0, -2.0, 3.0, -3.0, 4.0, -4.0, 6.0, -6.0]:
			var tried := BallPhysics.simulate(course, t.ball, BallPhysics.launch(swing, t.setup, t.lie, player), t.setup.aim_deg + off, weather, pin, 3)
			if tried.outcome == ShotResult.HOLED:
				t.setup.aim_deg += off
				break
	var shot := BallPhysics.simulate(course, t.ball, BallPhysics.launch(swing, t.setup, t.lie, player), t.setup.aim_deg, weather, pin, 3)
	stage.handle_event(&"round", { players = [player.to_dict()], course_name = "GyroGolf Links" })
	stage.handle_event(&"hole", { hole = hole.to_dict(), fly_over = false })
	stage.handle_event(&"turn", t.to_dict())
	stage.handle_event(&"shot", { player_id = "a", club_id = t.setup.club_id, aim_deg = t.setup.aim_deg, swing = swing.to_dict(), shot = shot.to_dict() })
	var done := { yes = false }
	stage.shot_finished.connect(func() -> void: done.yes = true)
	while not done.yes:
		stage.skip()
		await get_tree().process_frame
	stage.handle_event(&"outcome", { player_id = "a", strokes = t.stroke, penalty = 0, message = "", lie = shot.end_surface, pos = shot.end, done = shot.outcome == ShotResult.HOLED })

	var answer := { error = "still running" }
	video.finished.connect(func(error: String) -> void: answer.error = error)
	stage.replay_command(&"save_video", { shot = &"last", angle = StringName(args[2]), slow = args[3] == "slow" })
	while answer.error == "still running":
		await get_tree().process_frame
	print("REPLAY PICTURES OK" if answer.error == "" else "FAILED: " + answer.error)
	get_tree().quit()
