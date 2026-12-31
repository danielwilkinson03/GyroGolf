class_name AimPad
extends Control
## The middle of the phone's screen while it is the remote: what sliding a finger does, or where to look.

var _aiming := true
var _words := Kit.label("", "Heading")


func _init() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	_words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_words.add_theme_color_override("font_color", Kit.MIST)
	add_child(_words)
	_words.set_anchors_preset(PRESET_HCENTER_WIDE)
	_words.anchor_top = 0.36
	_words.anchor_bottom = 0.36


func show_mode(aiming: bool) -> void:
	_aiming = aiming
	_words.text = "Slide left or right to aim" if aiming else "Watch your TV"
	queue_redraw()


func _draw() -> void:
	if not _aiming:
		return
	var middle := Vector2(size.x * 0.5, size.y * 0.3)
	for side: float in [-1.0, 1.0]:
		var tip := middle + Vector2(side * 300.0, 0)
		draw_line(middle + Vector2(side * 60.0, 0), tip, Kit.FLAG, 8.0, true)
		draw_polyline(PackedVector2Array([tip + Vector2(-side * 34, -34), tip, tip + Vector2(-side * 34, 34)]), Kit.FLAG, 8.0, true)
	draw_circle(middle, 22.0, Kit.CHALK, true, -1.0, true)
