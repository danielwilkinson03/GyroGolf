class_name Pennant
extends MarginContainer
## The game's signature shape: a plate cut like a pin flag. Holds the number that matters most.

var color := Kit.FLAG
## How deep the notch cuts in, as a part of the height.
const NOTCH := 0.26


static func with(child: Control, p_color := Kit.FLAG) -> Pennant:
	var p := Pennant.new()
	p.color = p_color
	p.add_child(child)
	return p


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	add_theme_constant_override("margin_left", 32)
	add_theme_constant_override("margin_right", 68)
	add_theme_constant_override("margin_top", 6)
	add_theme_constant_override("margin_bottom", 6)
	resized.connect(queue_redraw)


func _draw() -> void:
	var cut := size.y * NOTCH
	# Not laid out yet.
	if size.x <= cut:
		return
	draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), Vector2(size.x - cut, size.y * 0.5), size, Vector2(0, size.y)]), color)
