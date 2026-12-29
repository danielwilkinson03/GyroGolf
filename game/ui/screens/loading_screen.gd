class_name LoadingScreen
extends UiScreen

var _text := Kit.label("", "Heading")
var _bar := ProgressBar.new()


func build() -> void:
	add_child(Backdrop.new())
	opaque = true
	move_child(get_child(-1), 0)
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.custom_minimum_size = Vector2(760, 14)
	_bar.show_percentage = false
	var col := Kit.column([Kit.gap(), _text, _bar, Kit.button("Cancel", back, "Quiet")], 28)
	col.size_flags_horizontal = SIZE_SHRINK_BEGIN
	body.add_child(col)


func handle_event(name: StringName, data: Dictionary) -> void:
	if name == &"loading":
		_text.text = data.text
		_bar.value = data.fraction


func back() -> void:
	ui.leave_round()
