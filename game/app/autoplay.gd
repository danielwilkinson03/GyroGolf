class_name Autoplay
extends Node
## Plays the demo course by itself, for automated checks on an emulator. Started with
## `-- --autoplay`. Prints "AUTOPLAY <stage>" lines that tools/emulator_check.sh waits for.

var _app: App
var _seen := {}
var _busy := 0                         ## checks that need the ball to stay where it is


func _ready() -> void:
	_app = get_parent()
	Platform.join_link.connect(_on_link)
	print("AUTOPLAY menu")
	await get_tree().create_timer(8.0).timeout
	_app.ui.command.emit(&"start_round", { config = { course_id = "demo", weather = &"calm" }, players = [] })
	while not _app.game:
		await get_tree().process_frame
	_app.game.event.connect(_on_event)


func _on_event(name: StringName, data: Dictionary) -> void:
	if name == &"turn" and not data.preview.is_empty():
		_mark("tee")
		await get_tree().create_timer(8.0).timeout
		while _busy > 0:
			await get_tree().process_frame
		var s := SwingResult.new()
		s.putt = data.putting
		s.power = data.target_power
		s.omega = data.target_power * (_app.settings.profile.putt_omega if s.putt else _app.settings.profile.full_omega)
		_app.ui.command.emit(&"swing", { swing = s.to_dict(), practice = false })
	elif name == &"shot":
		_mark("flight")
	elif name == &"outcome":
		_mark("landed")
	elif name == &"scorecard":
		_mark("holed")


func _mark(stage: String) -> void:
	if not _seen.has(stage):
		_seen[stage] = true
		print("AUTOPLAY " + stage)


## tools/emulator_check.sh asks for the phone checks with join links, which tests those too.
func _on_link(text: String) -> void:
	match text.get_slice("check=", 1):
		"motion":
			Platform.start_motion()
			for i in 6:
				# Stutters far worse than the game's own.
				OS.delay_msec(500)
				await get_tree().create_timer(0.1).timeout
			Platform.stop_motion()
		"video":
			_film()
		"stance":
			_stand()
		"update-latest", "update-pr-2":
			_app.ui.command.emit(&"leave_round", {})
			_app.updater.set_wanted(false) # its own search must not undo this one
			_app.updater._set_newer((await _app.updater.look(1, text.get_slice("check=update-", 1))).found)
		"get-update":
			_app.ui.command.emit(&"get_update", {})
		"cast":
			_app.ui.command.emit(&"cast", {})
		"logs":
			_app.ui.command.emit(&"share_logs", {})
		"card":
			var row := { id = "p1", name = "Alex", color = Color.WHITE, scores = { 1: 4, 2: 5, 3: 3 } }
			var r := RoundRecord.read({ version = 1, id = "1-00ab", at = 1, me = "p1", course_name = "GyroGolf Links",
				card = { format = &"stroke", holes = [{ number = 1, par = 4 }, { number = 2, par = 4 }, { number = 3, par = 4 }], rows = [row] } })
			_app.records.share_round(r)
		"save":
			_app.ui.command.emit(&"backup", { to = "file" })
		"restore":
			_app.ui.command.emit(&"leave_round", {})
			_app.ui.command.emit(&"restore", {})


## Takes a stance for a while, as a player does before a swing. On a TV the picture turns for it.
func _stand() -> void:
	_busy += 1
	while _app.game.phase != Game.Phase.AIMING:
		await get_tree().process_frame
	_app.ui.close_all() # the link that started this also asked to join a round
	_app.ui.command.emit(&"arm", {})
	_mark("stance")
	await get_tree().create_timer(12.0).timeout
	_app.ui.command.emit(&"disarm", {})
	_mark("stance over")
	await get_tree().create_timer(12.0).timeout
	_busy -= 1


## Saves the last shot as a video, the way the replay screen does it. Platform logs how it went.
func _film() -> void:
	_busy += 1
	while _app.game.phase != Game.Phase.AIMING:
		await get_tree().process_frame
	var sheet := ReplaySheet.new(&"last")
	_app.ui.open(sheet)
	await get_tree().create_timer(3.0).timeout
	sheet._angle = &"tv"
	sheet._save_video()
	await Platform.video_done
	await get_tree().create_timer(5.0).timeout
	# The app stands still under Android's own screens, so a later check may have left the round by now.
	if is_instance_valid(sheet):
		_app.ui.close(sheet)
	_busy -= 1
