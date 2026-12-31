extends TestCase
## The real app with a TV that comes and goes. The picture itself is checked by tv_pictures.tscn.


func _app() -> App:
	DirAccess.remove_absolute(App.ROUND_PATH)
	DirAccess.remove_absolute(App.SETTINGS_PATH)
	var app: App = load("res://app/app.tscn").instantiate()
	add_child(app)
	return app


func _tv(there: bool) -> void:
	Platform.has_tv = there
	Platform.tv_changed.emit(there)


func _where(app: App, on_tv: bool, when: String) -> void:
	check(app.tv.on == on_tv and app.ui.remote == on_tv, "%s: TV %s" % [when, app.tv.on])
	check(app.view.get_viewport() == (app.tv.screen if on_tv else app.get_viewport()), when + ": the course is drawn there")
	check(app.get_viewport().get_camera_3d() == null if on_tv else app.tv.screen.get_camera_3d() == null, when + ": and nowhere else")


func _aiming(app: App) -> bool:
	return await wait_until(func() -> bool: return app.ui.page() is PlayScreen and app.ui.page().mode == PlayScreen.Mode.AIM, 90.0)


func test_a_round_moves_between_phone_and_tv() -> void:
	var app := _app()
	_tv(true)
	_where(app, true, "menu")
	_tv(false)
	_where(app, false, "menu, gone")
	app.ui.command.emit(&"start_round", { config = { course_id = "demo", weather = &"calm" }, players = [] })
	check(await wait_until(func() -> bool: return app._building, 60.0), "loading")
	_tv(true)
	check(not app.tv.on, "a course being built stays where it is")
	Engine.time_scale = 8.0
	check(await _aiming(app), "on the tee")
	_where(app, true, "after loading")
	check(app.tv.hud.show_now == TvHud.Show.AIM, "the TV shows the shot")
	var s := SwingResult.new()
	s.power = 1.0
	s.omega = 22.0
	app.ui.command.emit(&"swing", { swing = s.to_dict(), practice = false })
	check(await wait_until(app.stage.moving, 30.0), "in the air")
	_tv(false)
	_where(app, false, "mid flight")
	check(await wait_until(func() -> bool: return app.ui.page() is PlayScreen and app.ui.page().turn.stroke >= 2, 90.0) and await _aiming(app), "the shot still finished")
	app.ui.command.emit(&"replay", { shot = "last" })
	check(await wait_until(app.stage.replaying, 30.0), "a replay")
	_tv(true)
	check(not app.stage.replaying(), "ends when the TV comes")
	_where(app, true, "replay")
	app.settings.play_on_tv = false
	app._apply_settings()
	_where(app, false, "the player chose the phone")
	app.ui.command.emit(&"leave_round", {})
	_tv(false)
	Engine.time_scale = 1.0
	app.queue_free()
	await tree.process_frame


func test_the_tv_is_let_go_when_the_game_starts_again() -> void:
	var app := _app()
	_tv(true)
	check(app.tv.on, "on the TV")
	remove_child(app)
	check(not app.tv.on, "no picture is left behind")
	app.free()
	_tv(false)
