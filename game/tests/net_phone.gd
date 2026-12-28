extends Node
## One phone of the four-phone test: the real app, played by a simple robot.
## Arguments after --net-phone: shared folder, name, then "host" or "join". Started by test_net.gd.

var app: App
var folder: String
var my_name: String
var last_turn := -1


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	folder = args[0]
	my_name = args[1]
	Engine.time_scale = 20.0
	app = load("res://app/app.tscn").instantiate()
	add_child(app)
	app.settings.player.name = my_name
	app.session.notice.connect(func(text: String) -> void: _log("notice " + text))
	app.session.disconnected.connect(func(reason: String) -> void: _log("disconnected " + reason))
	app.session.event_received.connect(_on_event)
	app.session.lobby_changed.connect(func(players: Array) -> void: _log("lobby %d" % players.size()))
	if args[2] == "host":
		var opened: Dictionary = await app.session.host(app.settings.player)
		_write("code.txt", opened.code)
		await _until(func() -> bool: return app._lobby.size() == 4)
		app.ui.command.emit(&"start_round", { config = { course_id = "demo", weather = &"calm" }, players = [] })
		await _until(func() -> bool: return app.game != null)
		app.game.event.connect(_on_event)
	else:
		var joined: Dictionary = await app.session.join(FileAccess.get_file_as_string(folder + "/code.txt"), app.settings.player)
		_log("joined %s %s" % [joined.ok, joined.error])


func _on_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"turn":
			var t: TurnInfo = TurnInfo.new().from_dict(data)
			if t.preview.is_empty() or t.player_id != app.session.my_id:
				return
			_log("turn")
			var s := SwingResult.new()
			s.putt = t.putting
			s.power = t.target_power
			s.omega = t.target_power * SwingProfile.new().putt_omega
			app.ui.command.emit.call_deferred(&"swing", { swing = s.to_dict(), practice = false })
		&"shot":
			_log("shot " + data.player_id)
		&"hole":
			_log("hole %d" % data.hole.number)
		&"scorecard":
			if app.session.hosting:
				app.ui.command.emit.call_deferred(&"next", {})
		&"round_over":
			_write(my_name + ".score", JSON.stringify(data.rows.map(func(r: Dictionary) -> Array: return [r.name, r.total])))


func _until(condition: Callable) -> void:
	while not condition.call():
		await get_tree().process_frame


func _log(text: String) -> void:
	var path := folder + "/" + my_name + ".log"
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	f.seek_end()
	f.store_line(text)


## Written beside, then renamed, so the reader never sees half a file.
func _write(file: String, text: String) -> void:
	var f := FileAccess.open(folder + "/" + file + ".new", FileAccess.WRITE)
	f.store_string(text)
	f.close()
	DirAccess.rename_absolute(folder + "/" + file + ".new", folder + "/" + file)
