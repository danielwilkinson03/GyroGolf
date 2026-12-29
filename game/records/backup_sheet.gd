class_name BackupSheet
extends UiScreen
## Saves everything to a file, and brings it back, for a new phone or after a reinstall.

var _status := Kit.label("", "Body", true)
var _buttons: Array[Button] = []


func build() -> void:
	backing()
	_buttons = [
		Kit.button("Save on this phone", _start.bind(&"backup", { to = "file" })), Kit.button("Send a copy", _start.bind(&"backup", { to = "share" }), "Primary"),
		Kit.button("Restore from a backup", _ask),
	]
	var save := Kit.row([_buttons[1], _buttons[0]])
	for b in _buttons:
		b.size_flags_horizontal = SIZE_SHRINK_BEGIN
	# It replaces the settings a round is being played with.
	var in_round := not ui.page() is HomeScreen
	_buttons[2].visible = not in_round
	page("Back up and restore", Kit.scroll(Kit.column([
		Kit.label("Back up", "Heading"),
		Kit.label("One file with your rounds, achievements, season, practice, settings, swing setup and the courses you added. Send a copy to Drive or your email, so you still have it if you lose this phone. It holds the players' names from your scorecards.", "Body", true),
		save, _status,
		Kit.label("Restore", "Heading"),
		Kit.label("Leave your round first. You can resume it afterwards." if in_round else "Pick a backup file on this phone. If it is in Drive or an email, download it first.", "Body", true),
		_buttons[2],
	])))


func handle_event(name: StringName, data: Dictionary) -> void:
	if name == &"backup":
		_status.text = data.text
		for b in _buttons:
			b.disabled = data.busy


func _ask() -> void:
	var kind := ConfirmSheet.new("Restore from a backup?", "Its rounds, achievements and courses are added to what is here. Your settings, swing setup, practice, coach and season are replaced by the ones in the backup.", "Choose the file", _start.bind(&"restore", {}))
	kind._kind = "Primary"
	ui.open(kind)


func _start(command: StringName, args: Dictionary) -> void:
	send(command, args)
