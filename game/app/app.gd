class_name App
extends Node
## Wires the pieces together. Player actions arrive as GameUi commands; round facts leave Game as
## events and go to the screen, the 3D stage, sound and any guest phones.

const SETTINGS_PATH := "user://settings.dat"
const ROUND_PATH := "user://round.dat"

var settings := GameSettings.new()
var view := CourseView.new()
var stage := ShotStage.new()
var ui := GameUi.new()
var audio := GameAudio.new()
var library := CourseLibrary.new()
var weather := WeatherService.new()
var session := Session.new()
var performance := PerformanceGuard.new()
var records := Records.new()
var detector := SwingDetector.new()
var calibration: Calibration
var game: Game

var _course: CourseData
var _practice := false
var _turn_player := ""
## player id -> bool; people sharing one phone may differ.
var _left_handed := {}
var _lobby: Array = []
## Goes up when the player leaves or joins, so a round still loading knows to give up.
var _load_serial := 0
var _loading := false
var _building := false


func _ready() -> void:
	_load_settings()
	for node: Node in [view, stage, audio, library, weather, session, performance, records, ui]:
		node.name = node.get_script().get_global_name()
		add_child(node)
	ui.records = records
	ui.command.connect(_on_command)
	stage.flyover_finished.connect(func() -> void: _to_game(&"intro_done", {}))
	stage.shot_finished.connect(func() -> void: _to_game(&"shot_shown", {}))
	stage.shot_time.connect(audio.shot_time)
	view.progress.connect(func(f: float) -> void:
		if _loading:
			_tell(&"loading", { text = "Building the course", fraction = f }))
	library.import_progress.connect(func(f: float, text: String) -> void: _tell(&"import_progress", { fraction = f, text = text }))
	session.event_received.connect(_show)
	session.command_received.connect(func(id: String, n: StringName, args: Dictionary) -> void:
		if game:
			game.command(id, n, args))
	session.lobby_changed.connect(func(players: Array) -> void:
		_lobby = players
		_tell(&"lobby", { players = players, hosting = session.hosting, you = session.my_id }))
	session.course_received.connect(func(course: CourseData) -> void:
		_loading = true
		var serial := _load_serial
		await _prepare_course(course)
		if serial == _load_serial:
			session.course_ready(course))
	session.notice.connect(func(text: String) -> void: _tell(&"notice", { text = text }))
	session.player_left.connect(func(id: String) -> void: _to_game(&"remove_player", { id = id }))
	session.disconnected.connect(func(reason: String) -> void:
		_end_round()
		_tell(&"notice", { text = reason }))
	Platform.motion.connect(_on_motion)
	Platform.cast_changed.connect(func(on: bool) -> void: _tell(&"cast", { on = on }))
	Platform.device_changed.connect(func(info: Dictionary) -> void:
		performance.device_changed(info)
		_tell(&"device", info))
	performance.quality_changed.connect(view.set_quality)
	records.achieved.connect(func(ids: Array[String]) -> void: _tell(&"notice", { text = ScoreWords.achievement(ids) }))
	records.round_saved.connect(func(r: RoundRecord, new_bests: Array[String]) -> void:
		if new_bests.size():
			_tell(&"notice", { text = ScoreWords.news(new_bests, r, settings.units) }))
	# Any web page can open a join link, so the player confirms first.
	Platform.join_link.connect(func(text: String) -> void: _tell(&"join_request", { code = text, in_round = _in_round() }))
	detector.address_set.connect(func() -> void:
		Platform.haptic(&"address")
		_swing_state(&"address"))
	detector.backswing_started.connect(func() -> void: _swing_state(&"back"))
	detector.top_reached.connect(func() -> void: _swing_state(&"down"))
	detector.missed.connect(func(reason: String) -> void: _swing_state(&"missed", reason))
	detector.swung.connect(_on_swung)
	_apply_settings()
	_show_menu()
	if "--autoplay" in OS.get_cmdline_user_args():
		add_child(Autoplay.new())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_tell(&"back", {})


func _process(_delta: float) -> void:
	if detector.armed:
		ui.set_meter(detector.progress())


func _show_menu() -> void:
	_tell(&"menu", { settings = settings.to_dict(), courses = library.list(), can_resume = FileAccess.file_exists(ROUND_PATH) })


func _on_command(name: StringName, args: Dictionary) -> void:
	match name:
		&"start_round":
			_start_round(RoundConfig.new().from_dict(args.get("config", {})), args.get("players", []))
		&"resume_round":
			_resume_round()
		&"leave_round":
			session.leave()
			_end_round()
		&"arm" when session.reconnecting():
			_tell(&"notice", { text = "Reconnecting to the host. Swing when you're back in the game." })
		&"arm":
			_practice = args.get("practice", false)
			detector.profile = SwingProfile.new().from_dict(settings.profile.to_dict())
			detector.profile.left_handed = _left_handed.get(_turn_player, settings.player.left_handed)
			detector.putting = args.get("putting", false)
			detector.arm()
			Platform.start_motion()
			_swing_state(&"arming")
		&"disarm":
			_disarm()
			_swing_state(&"idle")
		&"calibrate":
			_calibrate()
		&"cancel_calibration":
			_cancel_calibration()
		&"settings":
			settings.from_dict(args)
			_apply_settings()
			_save(SETTINGS_PATH, settings.to_dict())
		&"cast":
			_tell(&"cast_opened", { ok = Platform.open_cast_picker() })
		&"share_logs":
			Platform.share_logs()
		&"start_recording":
			Platform.start_motion()
			Platform.start_recording()
		&"stop_recording":
			Platform.share_file(Platform.stop_recording(str(args.get("label", "swing"))))
			_rest_sensors()
		&"search_courses":
			_tell(&"search_results", await library.search(str(args.get("text", ""))))
		&"import_course":
			var result := await library.import_course(args)
			# A newer import has already taken this one's place on the screen.
			if not result.get("replaced", false):
				_tell(&"import_done", result)
			_tell(&"courses", { courses = library.list() })
		&"cancel_import":
			library.cancel_import()
		&"remove_course":
			library.remove(str(args.get("id", "")))
			_tell(&"courses", { courses = library.list() })
		&"scan_code":
			Platform.scan_join_code()
		&"host":
			_tell(&"hosted", await session.host(settings.player))
		&"join":
			_end_round()
			_tell(&"joined", await session.join(str(args.get("code", "")), settings.player))
		&"leave_lobby":
			session.leave()
		&"backup":
			_back_up(args.get("to") == "file")
		&"restore":
			Platform.choose_open(_restore)
		&"share_card":
			var saved := records.round_by_id(str(args.get("id", "")))
			if saved:
				Platform.share_file(await ScorecardPicture.save(self, saved, settings.units))
		&"skip":
			stage.skip()
		&"remove_player" when session.hosting:
			session.remove_player(str(args.get("id", "")))
		_:
			_to_game(name, args)


func _back_up(to_file: bool) -> void:
	_tell(&"backup", { busy = true, text = "Making the backup…" })
	var made := await records.make_backup(settings.to_dict())
	if made.error != "":
		_tell(&"backup", { busy = false, text = made.error })
	elif not to_file:
		_tell(&"backup", { busy = false, text = "The backup is ready to send." })
		Platform.share_file(made.path)
	else:
		_tell(&"backup", { busy = false, text = "" })
		Platform.choose_save(made.path.get_file(), func(to: String) -> void:
			if to != "":
				var ok := await records.copy_backup(made.path, to)
				Platform.log_line("backup", "saved: %s" % ok)
				_tell(&"backup", { busy = false, text = "Backup saved." if ok else "The backup couldn't be saved there. Try another folder." }))


func _restore(from: String) -> void:
	if from == "" or _in_round() or _loading:
		return
	_tell(&"backup", { busy = true, text = "Reading the backup…" })
	var got := await records.restore(from)
	Platform.log_line("backup", "restored: %s" % (got.error if got.error != "" else "%d rounds, %d courses" % [got.rounds, got.courses]))
	if got.error != "":
		_tell(&"backup", { busy = false, text = got.error })
		return
	settings.from_dict(got.settings)
	_apply_settings()
	_save(SETTINGS_PATH, settings.to_dict())
	library.reload()
	# The menu again, with the restored name, settings and courses.
	if not _in_round() and not _loading:
		_show_menu()
	_tell(&"notice", { text = ScoreWords.restored(got) })


func _to_game(name: StringName, args: Dictionary) -> void:
	if game:
		# With other phones in the round, the host may only play its own turns.
		var own_turn_only := session.hosting and name in [&"aim", &"club", &"shape", &"swing_state", &"swing", &"drop", &"pick_up"]
		game.command(session.my_id if own_turn_only else "", name, args)
	elif session.connected and not session.hosting:
		session.send_command(name, args)


## players: PlayerInfo dictionaries sharing this phone; empty = just the owner.
func _start_round(config: RoundConfig, player_dicts: Array) -> void:
	_leave_host()
	settings.last_round = config
	_save(SETTINGS_PATH, settings.to_dict())
	if session.hosting:
		player_dicts = _lobby
	var players: Array[PlayerInfo] = []
	for d: Dictionary in player_dicts:
		players.append(PlayerInfo.new().from_dict(d))
	if players.is_empty():
		players.append(PlayerInfo.new().from_dict(settings.player.to_dict()))
	if not session.hosting:
		for i in players.size():
			players[i].id = "p%d" % (i + 1)
	var ready := await _load_for_round(config)
	if ready.is_empty():
		return
	_new_game()
	game.start(_course, players, config, ready.weather)


func _resume_round() -> void:
	var saved := _load(ROUND_PATH)
	var players: Variant = saved.get("players")
	if not saved.get("config") is Dictionary or not players is Array \
			or not players.all(func(p: Variant) -> bool: return p is Dictionary):
		return _refuse_save()
	_leave_host()
	if session.hosting and not players.any(func(p: Dictionary) -> bool: return p.get("id") == session.my_id):
		_tell(&"notice", { text = "That round was played on one phone. Leave the lobby to resume it." })
		return
	var ready := await _load_for_round(RoundConfig.new().from_dict(saved.config))
	if ready.is_empty():
		return
	_new_game()
	if not game.resume(_course, saved, ready.weather):
		_refuse_save()


func _refuse_save() -> void:
	DirAccess.remove_absolute(ROUND_PATH)
	_end_round()
	_tell(&"notice", { text = "The saved round could not be opened." })


func _load_for_round(config: RoundConfig) -> Dictionary:
	_load_serial += 1
	var serial := _load_serial
	_loading = true
	_tell(&"loading", { text = "Loading the course", fraction = 0.0 })
	var course: CourseData = await library.load_course(config.course_id)
	if serial != _load_serial:
		return {}
	if not course:
		_loading = false
		_show_menu()
		_tell(&"notice", { text = "That course could not be opened. Try importing it again." })
		return {}
	session.send_course(course)
	await _prepare_course(course)
	var conditions: WeatherState = await weather.fetch(course.lat, course.lon, config.weather)
	return { weather = conditions } if serial == _load_serial else {}


func _prepare_course(course: CourseData) -> void:
	# A cancelled load still has to finish building before the next can start.
	while _building:
		await get_tree().process_frame
	_building = true
	_course = course
	stage.set_course(course)
	ui.set_course(course)
	await view.load_course(course)
	_building = false
	performance.ignore_until_now()


func _new_game() -> void:
	if game:
		game.queue_free()
	game = Game.new()
	add_child(game)
	game.event.connect(func(name: StringName, data: Dictionary) -> void:
		session.send_event(name, data)
		_show(name, data))


## News for this phone only: the screen and the sound.
func _tell(name: StringName, data: Dictionary) -> void:
	ui.handle_event(name, data)
	audio.handle_event(name, data)


## A round event, from our own game or the host's.
func _show(name: StringName, data: Dictionary) -> void:
	match name:
		&"round":
			_loading = false
			view.set_weather(WeatherState.new().from_dict(data.weather))
			records.follow(session.my_id if session.connected else "p1")
			_left_handed.clear()
			for p: Dictionary in data.players:
				_left_handed[p.id] = p.left_handed
		&"hole":
			if data.has("weather"):
				view.set_weather(WeatherState.new().from_dict(data.weather))
			view.show_hole(HoleData.new().from_dict(data.hole))
		&"turn":
			_turn_player = data.player_id
		&"shot", &"outcome":
			# The turn is over however it ended, so passing the phone on can't count as a swing.
			_disarm()
		&"scorecard":
			if game:
				_refresh_weather(game)
		&"round_over":
			if game:
				DirAccess.remove_absolute(ROUND_PATH)
	if game and name in [&"hole", &"outcome"]:
		_save(ROUND_PATH, game.save_state())
	records.handle_event(name, data)
	# The screen first: the stage may answer at once.
	_tell(name, data)
	if name == &"turn" and not detector.armed:
		# A swing sent just as the connection broke never arrived, and the turn is still open.
		_close_swing()
	stage.handle_event(name, data)


## A round takes hours, so it follows the real weather from hole to hole. The players are reading the
## scorecard meanwhile; an answer that comes too late is used for the hole after.
func _refresh_weather(for_game: Game) -> void:
	var mode := for_game.rules.config.weather
	if mode != &"live":
		return
	var fresh: WeatherState = await weather.fetch(for_game.course.lat, for_game.course.lon, mode)
	# Out of reach: the last weather stays, and the game stops calling it live once it is old.
	if is_instance_valid(for_game) and fresh.live:
		for_game.next_weather = fresh


## A guest who starts a round of their own is no longer waiting for the host's.
func _leave_host() -> void:
	if session.connected and not session.hosting:
		session.leave()


func _in_round() -> bool:
	return game != null or (session.connected and not session.hosting)


func _end_round() -> void:
	_load_serial += 1
	_loading = false
	_disarm()
	_cancel_calibration()
	stage.stop()
	if game:
		game.queue_free()
		game = null
	_show_menu()


func _on_motion(samples: PackedFloat64Array) -> void:
	if calibration:
		calibration.feed(samples)
	elif detector.armed:
		detector.feed(samples)


func _on_swung(result: SwingResult) -> void:
	Platform.haptic(&"strike")
	_disarm()
	if session.reconnecting():
		_close_swing()
		_tell(&"notice", { text = "That swing couldn't reach the host. Play it again when you're back in the game." })
		return
	_to_game(&"swing", { swing = result.to_dict(), practice = _practice })


func _disarm() -> void:
	detector.disarm()
	_rest_sensors()


## Others play on while someone calibrates or records, so their shots must not stop it.
func _rest_sensors() -> void:
	if not detector.armed and not calibration and not Platform.recording:
		Platform.stop_motion()


## Back to aiming, on this phone only.
func _close_swing() -> void:
	_tell(&"swing_state", { player_id = _turn_player, state = &"idle", text = "" })


func _swing_state(state: StringName, text := "") -> void:
	_to_game(&"swing_state", { state = state, text = text })


func _cancel_calibration() -> void:
	if calibration:
		calibration.cancel()
		calibration = null
	_rest_sensors()


func _calibrate() -> void:
	calibration = Calibration.new()
	calibration.updated.connect(func(done: int, message: String, state: StringName) -> void: _tell(&"calibration", { done = done, total = Calibration.SWINGS, message = message, state = state, finished = false }))
	calibration.finished.connect(func(profile: SwingProfile) -> void:
		settings.profile = profile
		_save(SETTINGS_PATH, settings.to_dict())
		calibration = null
		_rest_sensors()
		_tell(&"calibration", { done = Calibration.SWINGS, total = Calibration.SWINGS, message = "Calibrated", finished = true }))
	Platform.start_motion()
	calibration.start(settings.profile)


func _apply_settings() -> void:
	settings.profile.left_handed = settings.player.left_handed
	performance.auto = settings.quality == &"auto"
	view.set_quality(PerformanceGuard.LEVELS[performance.level] if performance.auto else settings.quality)
	audio.set_volume(settings.effects_volume, settings.ambience_volume)
	Platform.haptics_on = settings.haptics


func _load_settings() -> void:
	settings.from_dict(_load(SETTINGS_PATH))


static func _save(path: String, d: Dictionary) -> void:
	# Write beside it, then swap, so a crash can't leave half a file.
	var f := FileAccess.open(path + ".new", FileAccess.WRITE)
	if not f:
		return
	var ok := f.store_var(d) and f.get_error() == OK
	f.close()
	if not ok:
		DirAccess.remove_absolute(path + ".new")
		return
	DirAccess.rename_absolute(path + ".new", path)


static func _load(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return {}
	var v: Variant = f.get_var()
	return v if v is Dictionary else {}
