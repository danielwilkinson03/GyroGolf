extends Node
## Opens the real app, plays to the first hole and saves pictures of what is on screen.
##   tools/screenshots.sh [out-dir]


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var app: App = load("res://app/app.tscn").instantiate()
	add_child(app)
	await _shoot(out + "/1-menu.png")
	var seen := {}
	app.ui.command.emit(&"start_round", { config = { course_id = "demo", weather = &"calm" }, players = [] })
	if not await _wait(func() -> bool: return app.game != null, 120.0):
		return _fail("the course never loaded")
	app.game.event.connect(func(name: StringName, data: Dictionary) -> void: seen[name] = data)
	if not await _wait(func() -> bool: return seen.has(&"turn") and seen[&"turn"].preview.size() > 0, 120.0):
		return _fail("never reached a playable shot")
	await _shoot(out + "/2-tee.png")
	var s := SwingResult.new()
	s.power = 1.0
	s.omega = 22.0
	app.ui.command.emit(&"swing", { swing = s.to_dict(), practice = false })
	await _pass(1.5)
	await _shoot(out + "/3-flight.png")
	if not await _wait(func() -> bool: return seen.has(&"outcome"), 120.0):
		return _fail("the shot never finished")
	await _pass(2.5)
	await _shoot(out + "/4-second-shot.png")
	print("SCREENSHOTS OK")
	get_tree().quit(0)


func _wait(condition: Callable, seconds: float) -> bool:
	# Nobody looks while it waits, and without a graphics chip every drawn picture takes a second or more.
	RenderingServer.render_loop_enabled = false
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not condition.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	RenderingServer.render_loop_enabled = true
	return condition.call()


func _pass(seconds: float) -> void:
	var over := [false]
	get_tree().create_timer(seconds).timeout.connect(func() -> void: over[0] = true)
	await _wait(func() -> bool: return over[0], seconds * 20.0)


func _shoot(path: String) -> void:
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)


func _fail(text: String) -> void:
	printerr("SCREENSHOTS FAILED: " + text)
	get_tree().quit(1)
