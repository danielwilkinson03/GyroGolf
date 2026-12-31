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
var tv := TvScreen.new(ui)
var audio := GameAudio.new()
var library := CourseLibrary.new()
var weather := WeatherService.new()
var session := Session.new()
var performance := PerformanceGuard.new()
var coach := SwingCoach.new()
var records := Records.new()
var rivals := Rivals.new()
var practice_book := PracticeBook.new()
var scenery := PracticeScenery.new()
var updater := Updater.new()
var detector := SwingDetector.new()
var calibration: Calibration
var game: Game

var _world := Node3D.new()            ## the course and the play on it: on the phone, or in `tv`
var _companions: Array[Companion] = [coach, records, rivals, practice_book, updater]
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
var _first_look := false             ## a new course is drawn behind the loading screen


func _ready() -> void:
	_load_settings()
	ui.coach = coach
	ui.records = records
	ui.rivals = rivals
	ui.practice_book = practice_book
	ui.updater = updater
	add_child(_world)
	for node: Node in [view, scenery, stage, audio, library, weather, session, performance] + _companions + [ui, tv]:
		node.name = node.get_script().get_global_name()
		(_world if node in [view, scenery, stage] else self).add_child(node)
	for c in _companions:
		c.command.connect(_on_command)
		c.told.connect(_tell)
	coach.motion_done.connect(_rest_sensors)
	ui.command.connect(_on_command)
	stage.flyover_finished.connect(func() -> void: _to_game(&"intro_done", {}))
	stage.shot_finished.connect(func() -> void: _to_game(&"shot_shown", {}))
	stage.shot_time.connect(audio.shot_time)
	stage.shot_time.connect(view.shot_time)
	stage.replay_moved.connect(view.replay_moved)
	stage.told.connect(func(name: StringName, data: Dictionary) -> void:
		# Filming is slow and says nothing about playing.
		if name == &"video":
			performance.ignore_until_now()
		_tell(name, data))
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
	Platform.tv_changed.connect(func(_there: bool) -> void: _choose_screen())
	Platform.device_changed.connect(func(info: Dictionary) -> void:
		performance.device_changed(info)
		_tell(&"device", info))
	performance.quality_changed.connect(view.set_quality)
	# Any web page can open a join link, so the player confirms first.
	Platform.join_link.connect(func(text: String) -> void: _tell(&"join_request", { code = text, in_round = _in_round() }))
	detector.address_set.connect(func() -> void:
		Platform.haptic(&"address")
		_swing_state(&"address"))
	detector.backswing_started.connect(func() -> void: _swing_state(&"back"))
	detector.top_reached.connect(func() -> void: _swing_state(&"down"))
	detector.missed.connect(func(reason: String) -> void:
		Platform.log_line("putt" if detector.putting else "swing", "not counted: " + reason)
		_swing_state(&"missed", reason))
	coach.watch(detector, settings)  # first, so that wants_motion() is true when _on_swung rests the sensors
	detector.swung.connect(_on_swung)
	_apply_settings()
	_show_menu()
	if Platform.casting:
		_tell(&"cast", { on = true })
	records.say_restored()
	if "--autoplay" in OS.get_cmdline_user_args():
		add_child(Autoplay.new())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_tell(&"back", {})


func _process(delta: float) -> void:
	performance.watch(delta, (tv.hud.hides_course() if tv.on else ui.hides_course()) and not stage.moving() and not _first_look, detector.armed or stage.moving())
	if detector.armed:
		var progress := detector.progress()
		ui.set_meter(progress)
		tv.hud.set_meter(progress)


## The TV shows the game while there is one that can and the player wants it; otherwise the phone does.
func _choose_screen() -> void:
	var on := Platform.has_tv and settings.play_on_tv
	# Moving a course that is still being built would cut the work short. _prepare_course asks again.
	if on == tv.on or _building:
		return
	stage.stop_replay()
	if on:
		tv.start()
	else:
		tv.stop()
	_world.reparent(tv.screen if on else self)
	performance.draw_on(tv.screen if on else null)
	ui.set_remote(on)


func _show_menu() -> void:
	_tell(&"menu", { settings = settings.to_dict(), courses = library.list(), can_resume = FileAccess.file_exists(ROUND_PATH) })
	view.handle_event(&"menu", {})


func _on_command(name: StringName, args: Dictionary) -> void:
	match name:
		&"start_round":
			_start_round(RoundConfig.new().from_dict(args.get("config", {})), args.get("players", []))
		&"resume_round":
			_resume_round()
		&"restart_round" when game and game.rules.config.event == "":
			_restart_round()
		&"leave_round":
			session.leave()
			_end_round()
		&"arm" when session.reconnecting():
			_tell(&"notice", { text = "Reconnecting to the host. Swing when you're back in the game." })
		&"arm":
			_practice = args.get("practice", false)
			tv.hud.practice = _practice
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
			Store.write(SETTINGS_PATH, settings.to_dict())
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
			coach.fill(settings.player)
			_tell(&"hosted", await session.host(settings.player))
		&"join":
			_end_round()
			coach.fill(settings.player)
			_tell(&"joined", await session.join(str(args.get("code", "")), settings.player))
		&"leave_lobby":
			session.leave()
		&"replay", &"stop_replay", &"save_video", &"cancel_video", &"share_video":
			stage.replay_command(name, args)
		&"coach":
			coach.report(str(args.get("player", "")))
		&"get_update":
			updater.open_download()
		&"backup":
			records.back_up(settings.to_dict(), args.get("to") == "file")
		&"restore":
			if await records.restore_from_file(_may_restart):
				# Every piece reads its saved files when it starts.
				get_tree().reload_current_scene()
		&"skip":
			stage.skip()
		&"remove_player" when session.hosting:
			session.remove_player(str(args.get("id", "")))
		_:
			_to_game(name, args)


func _to_game(name: StringName, args: Dictionary) -> void:
	if game:
		# With other phones in the round, the host may only play its own turns.
		var own_turn_only := session.hosting and name in [&"aim", &"club", &"shape", &"swing_state", &"swing", &"drop", &"pick_up", &"mulligan"]
		game.command(session.my_id if own_turn_only else "", name, args)
	elif session.connected and not session.hosting:
		session.send_command(name, args)


## players: PlayerInfo dictionaries sharing this phone; empty = just the owner.
func _start_round(config: RoundConfig, player_dicts: Array) -> void:
	_leave_host()
	if config.mode == Practice.ROUND and config.event == "":
		settings.last_round = config
		Store.write(SETTINGS_PATH, settings.to_dict())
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
			if players[i].rival == &"":
				coach.fill(players[i])
	var ready := await _load_for_round(config)
	if ready.is_empty():
		return
	_new_game()
	game.start(_course, players, config, ready.weather)


func _resume_round() -> void:
	var saved := Store.read(ROUND_PATH)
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
	_fill_club_powers(players)
	_new_game()
	if not game.resume(_course, saved, ready.weather):
		_refuse_save()


## The same people play the same holes again, from the first tee. The course is still there, so nothing loads.
func _restart_round() -> void:
	var rules := game.rules
	var config := rules.config
	var conditions := game.next_weather if game.next_weather else game.weather
	# Someone may have left since the teams were made.
	if rules.is_team_format():
		config.teams = PackedInt32Array(rules.players.map(func(p: PlayerInfo) -> int: return rules.teams[p.id]))
	for id in coach.local_ids:
		if rules.player(id):
			coach.fill(rules.player(id))
	_disarm()
	stage.stop()
	var first := game.restarts if game.restarts != "" else rules.id
	_new_game()
	game.restarts = first
	game.start(_course, rules.players, config, Practice.weather_for(config, conditions))
	_refresh_weather(game)


## The swing may have been set up again since the round was saved.
func _fill_club_powers(saved_players: Array) -> void:
	for d: Dictionary in saved_players:
		var p: PlayerInfo = PlayerInfo.new().from_dict(d)
		if p.rival == &"" and (session.my_id == "" or p.id == session.my_id):
			coach.fill(p)
			d.club_power = p.club_power


func _refuse_save() -> void:
	DirAccess.remove_absolute(ROUND_PATH)
	_end_round()
	_tell(&"notice", { text = "The saved round could not be opened." })


func _load_for_round(config: RoundConfig) -> Dictionary:
	_load_serial += 1
	var serial := _load_serial
	_loading = true
	_tell(&"loading", { text = "Loading the course", fraction = 0.0 })
	var course: CourseData = await Practice.load_course(library, config)
	if serial != _load_serial:
		return {}
	if not course:
		_loading = false
		_show_menu()
		_tell(&"notice", { text = "That course could not be opened. Try importing it again." })
		return {}
	session.send_course(course)
	await _prepare_course(course)
	var conditions: WeatherState = await weather.for_round(course, config)
	return { weather = Practice.weather_for(config, conditions) } if serial == _load_serial else {}


func _prepare_course(course: CourseData) -> void:
	# A cancelled load still has to finish building before the next can start.
	while _building:
		await get_tree().process_frame
	_building = true
	_course = course
	stage.set_course(course)
	scenery.set_course(course)
	ui.set_course(course)
	await view.load_course(course)
	# The first pictures of a course are slow. Draw them behind the loading screen, not in the flyover.
	_first_look = true
	for i in 4:
		await get_tree().process_frame
	_first_look = false
	_building = false
	performance.ignore_until_now()
	_choose_screen()


func _new_game() -> void:
	if game:
		game.queue_free()
	game = Game.new()
	add_child(game)
	var mine := game
	game.event.connect(func(name: StringName, data: Dictionary) -> void:
		# A round that was started again may still finish what it was doing.
		if mine != game:
			return
		session.send_event(name, data)
		_show(name, data))
	for c in _companions:
		c.game_started(game)


## News for this phone only: the screen and the sound.
func _tell(name: StringName, data: Dictionary) -> void:
	ui.handle_event(name, data)
	tv.hud.handle_event(name, data)
	audio.handle_event(name, data)
	for c in _companions:
		c.handle_event(name, data)


## A round event, from our own game or the host's.
func _show(name: StringName, data: Dictionary) -> void:
	performance.stir()
	if name in [&"round", &"hole"]:
		# The host can start the round again while someone here is swinging.
		_disarm()
	match name:
		&"round":
			_loading = false
			view.set_weather(WeatherState.new().from_dict(data.weather))
			_left_handed.clear()
			var here: Array[String] = []
			for p: Dictionary in data.players:
				_left_handed[p.id] = p.left_handed
				if p.get("rival", &"") == &"" and (session.my_id == "" or p.id == session.my_id):
					here.append(p.id)
			for c in _companions:
				c.local_ids = here
				c.owner_id = session.my_id if session.my_id != "" else "p1"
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
			if game and game.rules.saves():
				DirAccess.remove_absolute(ROUND_PATH)
	if game and game.rules.saves() and name in [&"hole", &"outcome"]:
		Store.write(ROUND_PATH, game.save_state())
	# The screen first: the stage may answer at once.
	_tell(name, data)
	if name == &"turn" and not detector.armed:
		# A swing sent just as the connection broke never arrived, and the turn is still open.
		_close_swing()
	view.handle_event(name, data)
	scenery.handle_event(name, data)
	stage.handle_event(name, data)
	# Over the scorecard, so a guest who is still watching when the next hole starts just moves on.
	if name == &"scorecard" and settings.best_replay and stage.best_shot() and ui.config.mode == Practice.ROUND:
		ui.open(ReplaySheet.new(&"best", true))


## A round takes hours, so it follows the real weather from hole to hole. The players are reading the
## scorecard meanwhile; an answer that comes too late is used for the hole after.
func _refresh_weather(for_game: Game) -> void:
	if for_game.rules.config.weather != &"live":
		return
	var fresh := await weather.for_round(for_game.course, for_game.rules.config)
	# Out of reach: the last weather stays, and the game stops calling it live once it is old.
	if is_instance_valid(for_game) and fresh.live:
		for_game.next_weather = fresh


## A guest who starts a round of their own is no longer waiting for the host's.
func _leave_host() -> void:
	if session.connected and not session.hosting:
		session.leave()


func _in_round() -> bool:
	return game != null or (session.connected and not session.hosting)


## Whether nothing would be lost if the whole game started again now.
func _may_restart() -> bool:
	return not (_in_round() or _loading or session.hosting or library.is_importing())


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
	coach.feed(samples)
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
	if not detector.armed and not calibration and not Platform.recording and not coach.wants_motion():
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
		audio.handle_event(&"swing_state", { state = &"idle" })  # the music was waiting for the swings
	_rest_sensors()


func _calibrate() -> void:
	calibration = Calibration.new()
	calibration.updated.connect(func(done: int, message: String, state: StringName) -> void: _tell(&"calibration", { done = done, total = Calibration.SWINGS, message = message, state = state, finished = false }))
	calibration.finished.connect(func(profile: SwingProfile) -> void:
		settings.profile = profile
		Store.write(SETTINGS_PATH, settings.to_dict())
		calibration = null
		_rest_sensors()
		if game:
			for id in coach.local_ids:
				if game.rules.player(id):
					coach.fill(game.rules.player(id))
		_tell(&"calibration", { done = Calibration.SWINGS, total = Calibration.SWINGS, message = "Calibrated", finished = true }))
	Platform.start_motion()
	calibration.start(settings.profile)


func _apply_settings() -> void:
	settings.profile.left_handed = settings.player.left_handed
	performance.auto = settings.quality == &"auto"
	view.set_quality(PerformanceGuard.LEVELS[performance.level] if performance.auto else settings.quality)
	audio.set_volume(settings.effects_volume, settings.ambience_volume)
	audio.units = settings.units
	records.units = settings.units
	audio.set_switches(settings.caddie_voice, settings.commentary, settings.music)
	Platform.haptics_on = settings.haptics
	scenery.units = settings.units
	updater.set_wanted(settings.check_updates)
	_choose_screen()


func _load_settings() -> void:
	settings.from_dict(Store.read(SETTINGS_PATH))

