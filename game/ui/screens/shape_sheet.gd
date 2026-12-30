class_name ShapeSheet
extends UiScreen
## Planned curve, height and spin. Along the bottom, so the aim line shows the change live.

const SHAPES := [["curve", "Draw", "Fade"], ["height", "Low", "High"], ["spin", "Less spin", "More spin"]]

var _play: PlayScreen
var _sliders := {}


func _init(play: PlayScreen) -> void:
	super()
	_play = play
	covers = false


func build() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	var col := Kit.column([], 0)
	col.add_child(Kit.row([Kit.grow(Kit.label("Shape the shot", "Heading")), Kit.button("Reset", _reset, "Quiet"), Kit.button("Done", back)]))
	for shape: Array in SHAPES:
		var key: String = shape[0]
		var less := Kit.label(shape[1])
		less.custom_minimum_size.x = 170
		var more := Kit.label(shape[2])
		more.custom_minimum_size.x = 170
		more.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var s := Kit.slider(_play.turn.setup.get(key), -1.0, 1.0, 0.25, func(v: float) -> void: send(&"shape", { key = key, value = v }))
		s.custom_minimum_size.x = 300
		_sliders[key] = s
		col.add_child(Kit.row([less, Kit.grow(s), more]))
	var box := Kit.panel(col, "Sheet")
	body.add_child(box)
	box.size_flags_vertical = SIZE_SHRINK_END


func _reset() -> void:
	for key: String in _sliders:
		_sliders[key].value = 0.0


func handle_event(name: StringName, data: Dictionary) -> void:
	# The controls beside this stay live, so a swing can start while it is open. Every change to the
	# shot is answered with "idle", which must not close it.
	if name in [&"shot", &"hole"] or (name == &"swing_state" and StringName(data.state) != &"idle"):
		ui.close(self)
