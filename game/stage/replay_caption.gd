class_name ReplayCaption
extends Control
## The words over a replay, on the screen and in a video: who, where, and how it ended up. `data` is
## ShotReplay.caption().

const EDGE := 48.0

var _result := Pennant.new()


func _init(data: Dictionary, in_video: bool) -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	var stripe := ColorRect.new()
	stripe.color = data.color
	stripe.custom_minimum_size.x = 12
	var words := Kit.column([Kit.label(data.name, "Heading"), Kit.label(data.where, "Small")], 0)
	var who := Kit.panel(Kit.row([stripe, words], 20))
	who.size_flags_horizontal = SIZE_SHRINK_BEGIN
	var result := Kit.label(data.result, "Title")
	result.add_theme_color_override("font_color", Kit.INK)
	_result.add_child(result)
	_result.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_result.modulate.a = 0.0
	var box := Kit.column([_result, who], 0)
	add_child(box)
	box.set_anchors_and_offsets_preset(PRESET_BOTTOM_LEFT)
	box.grow_vertical = GROW_DIRECTION_BEGIN
	if not in_video:
		return
	box.position += Vector2(EDGE, -EDGE)
	# A shared video leaves the app, so it carries the game's name, and the credit the maps ask for.
	var name_line := Kit.label("GyroGolf" if data.course == "" else "GyroGolf  ·  " + data.course, "Strong")
	_outline(name_line)
	add_child(name_line)
	name_line.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
	name_line.position = Vector2(EDGE, EDGE * 0.6)
	var credit := Kit.label(data.credit, "Small", true)
	credit.add_theme_font_size_override("font_size", 22)
	credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_outline(credit)
	add_child(credit)
	credit.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
	credit.grow_horizontal = GROW_DIRECTION_BEGIN
	credit.grow_vertical = GROW_DIRECTION_BEGIN
	credit.offset_left = -760.0
	credit.offset_right = -EDGE
	credit.offset_bottom = -EDGE * 0.5


## 0..1 as the ball comes to rest.
func show_result(share: float) -> void:
	_result.modulate.a = share


static func _outline(l: Label) -> void:
	l.add_theme_color_override("font_outline_color", Color(Kit.INK, 0.8))
	l.add_theme_constant_override("outline_size", 8)
