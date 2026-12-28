extends TestCase
## The whole app when things around it go wrong: ruined files, no internet, leaving at bad moments.


func _write(path: String, bytes: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)


func _exit_tree() -> void:
	for path: String in [App.SETTINGS_PATH, App.ROUND_PATH]:
		DirAccess.remove_absolute(path)
	Engine.time_scale = 1.0


func test_ruined_files() -> void:
	var junk: Array[PackedByteArray] = [
		PackedByteArray(), PackedByteArray([1, 2, 3]), var_to_bytes("text"), "x".repeat(5000).to_utf8_buffer(),
	]
	for wrong: Variant in [{}, { config = 5, players = "x" }, { profile = 3, player = [], last_round = null, quality = 9 }]:
		var f := FileAccess.open(App.ROUND_PATH, FileAccess.WRITE)
		f.store_var(wrong)
		f.close()
		junk.append(FileAccess.get_file_as_bytes(App.ROUND_PATH))
	for bytes in junk:
		_write(App.SETTINGS_PATH, bytes)
		_write(App.ROUND_PATH, bytes)
		var app: App = load("res://app/app.tscn").instantiate()
		add_child(app)
		check(app.ui.page() is HomeScreen, "opens the menu")
		app.ui.command.emit(&"resume_round", {})
		for i in 40:
			await tree.process_frame
		check(app.ui.page() is HomeScreen and app.game == null, "a ruined round goes back to the menu (%s)" % [bytes.slice(0, 12)])
		check(not FileAccess.file_exists(App.ROUND_PATH), "and is not offered again")
		app.queue_free()
		await tree.process_frame


func test_leaving_at_any_moment() -> void:
	var app: App = load("res://app/app.tscn").instantiate()
	add_child(app)
	var players := [PlayerInfo.new().to_dict(), PlayerInfo.new().to_dict()]
	Engine.time_scale = 10.0
	# Leave in each phase in turn, then check that a round can still be started.
	for phase: Game.Phase in [Game.Phase.INTRO, Game.Phase.PREPARING, Game.Phase.AIMING, Game.Phase.FLYING, Game.Phase.OUTCOME]:
		app.ui.command.emit(&"start_round", { config = { course_id = "demo", weather = &"calm" }, players = players })
		check(await wait_until(func() -> bool: return app.game != null, 30.0), "started")
		await wait_until(func() -> bool:
			if app.game.phase == Game.Phase.INTRO and phase != Game.Phase.INTRO:
				app.ui.command.emit(&"skip", {})
			if app.game.phase == Game.Phase.AIMING and phase > Game.Phase.AIMING:
				var s := SwingResult.new()
				s.power = 0.5
				s.omega = 11.0
				app.ui.command.emit(&"swing", { swing = s.to_dict(), practice = false })
			return app.game.phase == phase, 40.0)
		check(app.game.phase == phase, "reached %s" % Game.Phase.keys()[phase])
		app.ui.leave_round()
		check(app.ui.page() is HomeScreen and app.game == null, "home from %s" % Game.Phase.keys()[phase])
		for i in 20:
			await tree.process_frame
		check(app.ui.page() is HomeScreen, "and stays there")


func test_without_internet() -> void:
	var library := CourseLibrary.new()
	add_child(library)
	var before := OS.get_environment("HTTPS_PROXY")
	OS.set_environment("HTTPS_PROXY", "http://127.0.0.1:9")
	var found := await library.search("Pebble Beach")
	check(not found.ok and found.error == CourseImporter.NO_INTERNET, "search says so: %s" % found)
	var weather := WeatherService.new()
	weather.server = "http://127.0.0.1"
	weather.port = 9
	weather.saved_path = "user://no-weather.dat"
	add_child(weather)
	var w := await weather.fetch(10.0, 10.0, &"live")
	check(w != null and not w.live, "live weather falls back")
	OS.set_environment("HTTPS_PROXY", before)
