class_name GripArt
extends Control
## Drawing of how to hold the phone, seen from the target: like a grip, its top edge pointing down
## at the ball.

var left_handed := false:
	set(value):
		left_handed = value
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(520, 560)
	mouse_filter = MOUSE_FILTER_IGNORE


func _draw() -> void:
	var side := 1.0 if left_handed else -1.0
	var k := minf(size.x / 520.0, size.y / 560.0)
	draw_set_transform(size * 0.5, 0.0, Vector2(k * side, k))
	draw_line(Vector2(-240, 236), Vector2(240, 236), Kit.GOOD, 6.0, true)
	var ball := Vector2(150, 214)
	var tilt := Vector2(-90, -150)
	draw_circle(ball, 20.0, Kit.CHALK, true, -1.0, true)
	# The club you imagine, then the phone where its grip would be.
	var way := (ball - tilt).normalized()
	draw_dashed_line(tilt + way * 150.0, ball - way * 38.0, Kit.FLAG, 7.0, 22.0)
	draw_set_transform(size * 0.5 + Vector2(tilt.x * side, tilt.y) * k, (way.angle() + PI * 0.5) * side, Vector2(k * side, k))
	var phone := Kit.box(Kit.RAISED)
	phone.border_color = Kit.CHALK
	phone.set_border_width_all(6)
	phone.set_corner_radius_all(22)
	draw_style_box(phone, Rect2(-62, -135, 124, 270))
	draw_line(Vector2(-34, -135), Vector2(34, -135), Kit.FLAG, 12.0)
	draw_circle(Vector2(0, -108), 8.0, Kit.CHALK, true, -1.0, true)
	# Two hands around the lower half.
	for y: float in [28.0, 96.0]:
		for f in 4:
			var knuckle := Kit.box(Kit.MIST)
			knuckle.set_corner_radius_all(9)
			draw_style_box(knuckle, Rect2(-78, y - 30.0 + f * 15.0, 70, 13))
