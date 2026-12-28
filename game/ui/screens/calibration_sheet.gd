class_name CalibrationSheet
extends UiScreen
## Learns the player's own full swing, so 100% power is really theirs.

var _content := MarginContainer.new()
var _message := Kit.label("", "Heading", true)
var _dots := Kit.row([], 20)
var _running := false
var _done := false


func build() -> void:
	backing()
	page("Set up your swing", _content)
	_ask_hand()


func back() -> void:
	if _running and not _done:
		send(&"cancel_calibration")
	super()


func handle_event(name: StringName, data: Dictionary) -> void:
	if name != &"calibration" or not _running:
		return
	_message.text = data.message
	_show_dots(data.done, data.total)
	if data.finished:
		_done = true
		_finish()


func _ask_hand() -> void:
	var art := GripArt.new()
	art.left_handed = ui.settings.player.left_handed
	_two_sides(art, [
		Kit.label("Hold your phone like a golf club", "Heading", true),
		Kit.label("Both hands around the lower half, top edge pointing down at the ball, screen facing the target.", "Body", true),
		Kit.choice({ false: "Right-handed", true: "Left-handed" }, art.left_handed, func(left: bool) -> void:
			ui.settings.player.left_handed = left
			art.left_handed = left
			ui.save_settings()),
		Kit.gap(), Kit.button("Next", _ask_space, "Primary"),
	])


func _ask_space() -> void:
	var art := GripArt.new()
	art.left_handed = ui.settings.player.left_handed
	_two_sides(art, [
		Kit.label("Make some room", "Heading", true),
		Kit.label("Check that nobody, and nothing breakable, is within reach of your arms.", "Body", true),
		Kit.label("Grip firmly. A wrist strap or a case with some grip helps.", "Body", true),
		Kit.gap(), Kit.button("I have room", _begin, "Primary"),
	])


func _begin() -> void:
	_running = true
	var art := GripArt.new()
	art.left_handed = ui.settings.player.left_handed
	_message = Kit.label("Hold still over the ball, then make a full swing.", "Heading", true)
	_two_sides(art, [_message, Kit.label("Swing the way you would with a driver. The phone buzzes when it's ready for each one.", "Body", true), _dots, Kit.gap()])
	_show_dots(0, Calibration.SWINGS)
	send(&"calibrate")


func _finish() -> void:
	Kit.clear(_content)
	_content.add_child(Kit.column([
		Kit.label("You're set", "Title"),
		Kit.label("That swing is now your 100%. You can do this again any time in Settings.", "Body", true),
		Kit.gap(), Kit.row([Kit.button("Done", back, "Primary")]),
	]))


func _show_dots(done: int, total: int) -> void:
	Kit.clear(_dots)
	for i in total:
		var dot := Panel.new()
		var style := Kit.box(Kit.GOOD if i < done else Kit.RAISED)
		style.set_corner_radius_all(35)
		dot.add_theme_stylebox_override("panel", style)
		dot.custom_minimum_size = Vector2(70, 70)
		_dots.add_child(dot)


func _two_sides(art: Control, words: Array) -> void:
	if _dots.get_parent():
		_dots.get_parent().remove_child(_dots)
	Kit.clear(_content)
	_content.add_child(Kit.row([Kit.fill(art), Kit.grow(Kit.column(words), 1.3)], 64))
