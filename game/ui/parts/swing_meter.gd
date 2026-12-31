class_name SwingMeter
extends Control
## How far the club has gone back, live, against the swing this shot needs. Big enough to follow on
## a TV from the corner of your eye while holding the phone.

const FULL := 1.25                     ## the bar's right end

var target := 1.0:
	set(value):
		target = value
		queue_redraw()
var value := 0.0:
	set(v):
		if v != value:
			value = v
			queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(1100, 150)
	mouse_filter = MOUSE_FILTER_IGNORE


func _draw() -> void:
	var bar := Rect2(0, 48, size.x, 62)
	draw_style_box(Kit.box(Color(1, 1, 1, 0.16)), bar)
	var width := clampf(value / FULL, 0.0, 1.0) * bar.size.x
	if width > 8.0:
		var close := absf(value - target) <= minf(0.06, target * 0.15)
		draw_style_box(Kit.box(Kit.GOOD if close else Kit.CHALK), Rect2(bar.position, Vector2(width, bar.size.y)))
	for mark: float in [0.25, 0.5, 0.75, 1.0]:
		var x := bar.size.x * mark / FULL
		draw_line(Vector2(x, bar.position.y), Vector2(x, bar.end.y), Color(Kit.INK, 0.7), 3.0)
		draw_string(Kit.NARROW, Vector2(x - 50, bar.end.y + 40), "%d%%" % roundi(mark * 100), HORIZONTAL_ALIGNMENT_CENTER, 100, 34, Kit.MIST)
	var t := clampf(target / FULL, 0.0, 1.0) * bar.size.x
	draw_line(Vector2(t, 14), Vector2(t, bar.end.y + 4), Kit.FLAG, 8.0)
	draw_colored_polygon(PackedVector2Array([Vector2(t, 0), Vector2(t + 46, 17), Vector2(t, 34)]), Kit.FLAG)
