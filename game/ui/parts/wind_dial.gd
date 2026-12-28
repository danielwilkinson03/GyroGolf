class_name WindDial
extends Control
## An arrow showing where the wind pushes the ball, with up as the way you are aiming.

var angle_deg := 0.0:
	set(value):
		angle_deg = value
		queue_redraw()
var calm := false:
	set(value):
		calm = value
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(84, 84)
	mouse_filter = MOUSE_FILTER_IGNORE


func _draw() -> void:
	var c := size * 0.5
	var r := minf(c.x, c.y) - 3.0
	draw_arc(c, r, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	draw_line(c + Vector2(0, -r - 2), c + Vector2(0, -r + 10), Kit.CHALK, 5.0)
	if calm:
		draw_circle(c, 7.0, Kit.CHALK, true, -1.0, true)
		return
	draw_set_transform(c, deg_to_rad(angle_deg))
	draw_colored_polygon(PackedVector2Array([Vector2(0, -r + 12), Vector2(19, r * 0.55), Vector2(0, r * 0.28), Vector2(-19, r * 0.55)]), Kit.FLAG)
