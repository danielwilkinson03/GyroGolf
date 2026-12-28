class_name HelpArt
extends MarginContainer
## The drawing beside each help page.


func _init(page: int, left_handed: bool) -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	var art: Control
	match page:
		1:
			art = _aim()
		2, 3:
			var meter := SwingMeter.new()
			meter.custom_minimum_size = Vector2(720, 150)
			meter.target = 1.0 if page == 2 else 0.45
			meter.value = 0.98 if page == 2 else 0.43
			art = meter
		4:
			art = _tv()
		_:
			art = GripArt.new()
			art.left_handed = left_handed
	art.size_flags_vertical = SIZE_SHRINK_CENTER
	art.size_flags_horizontal = SIZE_SHRINK_CENTER
	add_child(art)


func _drawing(paint: Callable) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(620, 460)
	c.draw.connect(paint.bind(c))
	return c


func _aim() -> Control:
	return _drawing(func(c: Control) -> void:
		var ball := Vector2(310, 420)
		for i in 3:
			var to := Vector2(130.0 + i * 180.0, 70)
			var color := Kit.FLAG if i == 1 else Color(Kit.FLAG, 0.35)
			c.draw_dashed_line(ball, to, color, 7.0, 22.0)
			c.draw_circle(to, 14.0, color, true, -1.0, true)
		c.draw_circle(ball, 20.0, Kit.CHALK, true, -1.0, true)
		for side: float in [-1.0, 1.0]:
			var tip := Vector2(310.0 + side * 250.0, 270)
			c.draw_line(Vector2(310.0 + side * 110.0, 270), tip, Kit.CHALK, 7.0, true)
			c.draw_polyline(PackedVector2Array([tip + Vector2(-side * 26, -26), tip, tip + Vector2(-side * 26, 26)]), Kit.CHALK, 7.0, true))


func _tv() -> Control:
	return _drawing(func(c: Control) -> void:
		var frame := Kit.box(Kit.RAISED)
		frame.border_color = Kit.CHALK
		frame.set_border_width_all(6)
		c.draw_style_box(frame, Rect2(120, 40, 480, 280))
		c.draw_line(Vector2(270, 350), Vector2(450, 350), Kit.CHALK, 8.0, true)
		c.draw_style_box(frame, Rect2(20, 330, 220, 110))
		for r: Rect2 in [Rect2(120, 40, 480, 280), Rect2(20, 330, 220, 110)]:
			var hill := r.grow(-14)
			c.draw_rect(hill, Color("6fae57"))
			c.draw_rect(Rect2(hill.position, hill.size * Vector2(1, 0.45)), Color("8fc4e0"))
			var pin := hill.position + hill.size * Vector2(0.62, 0.62)
			var h := hill.size.y * 0.4
			c.draw_line(pin, pin - Vector2(0, h), Color.WHITE, 4.0)
			c.draw_colored_polygon(PackedVector2Array([pin - Vector2(0, h), pin + Vector2(h * 0.6, -h * 0.75), pin - Vector2(0, h * 0.5)]), Kit.FLAG))
