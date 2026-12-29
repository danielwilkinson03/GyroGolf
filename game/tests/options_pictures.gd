extends "res://tests/screenshots.gd"
## The real app with round options on: a scramble at sunset with own weather and moved flags, a
## mulligan taken in it. Pictures and checks.  Same way to run as screenshots.gd.


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var app: App = load("res://app/app.tscn").instantiate()
	add_child(app)
	var players := []
	for name: String in ["Alex", "Sam"]:
		var p := PlayerInfo.new()
		p.name = name
		players.append(p.to_dict())
	app.ui.command.emit(&"start_round", { config = { course_id = "demo", format = &"scramble", weather = &"own", own_wind_ms = 8.0, own_rain_mm_h = 0.0,
		time_of_day = &"sunset", pin_seed = 5, mulligans = 1, gimme_m = 0.9, holes = PackedInt32Array([2]) }, players = players })
	if not await _wait(func() -> bool: return app.game != null, 120.0):
		return _fail("the course never loaded")
	if not await _wait(_aiming.bind(app, "p1"), 120.0):
		return _fail("never reached a playable shot")
	if app.game.turn.hole != 2 or app.game.turn.pin.is_equal_approx(app.game.course.pin_position(app.game.course.hole(2))):
		return _fail("wrong hole or flag")
	await _shoot(out + "/options-1-tee.png")
	_hit(app, 0.6)
	if not await _wait(_aiming.bind(app, "p2"), 120.0):
		return _fail("the partner never got a turn")
	await _shoot(out + "/options-2-partner.png")
	app.ui.command.emit(&"mulligan", {})
	if not await _wait(_aiming.bind(app, "p1"), 60.0) or app.game.turn.stroke != 1:
		return _fail("the mulligan was not given")
	_hit(app, 1.0)
	if not await _wait(_aiming.bind(app, "p2"), 120.0):
		return _fail("play stopped after the mulligan")
	_hit(app, 0.3)
	if not await _wait(func() -> bool: return _aiming(app, "p1") and app.game.turn.stroke == 2, 120.0):
		return _fail("the team never moved on")
	await _shoot(out + "/options-3-best-ball.png")
	print("SCREENSHOTS OK")
	get_tree().quit(0)


func _aiming(app: App, id: String) -> bool:
	return app.game.phase == Game.Phase.AIMING and app.game.turn.player_id == id and not app.game.turn.preview.is_empty()


func _hit(app: App, power: float) -> void:
	var s := SwingResult.new()
	s.power = power * app.game.turn.target_power
	s.omega = 22.0 * s.power
	app.ui.command.emit(&"swing", { swing = s.to_dict(), practice = false })
