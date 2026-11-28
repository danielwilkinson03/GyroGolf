## Power meter: the swing as it happens (backswing length, then club speed) against the caddie's target.
class_name PowerMeter
extends Control

var value := 0.0
var target := -1.0
var peak := 0.0

func set_value(v: float, t) -> void:
	value = v
	target = float(t) if t != null else -1.0
	queue_redraw()

func _draw() -> void:
	var maxv: float = max(1.15, target * 1.33)
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0, 0, 0, 0.55))
	var w: float = clamp(value / maxv, 0.0, 1.0) * size.x
	var col := Color(0.35, 0.85, 0.4) if target < 0 or abs(value - target) < 0.08 * max(target, 0.3) else (Color(1.0, 0.8, 0.25) if value < target else Color(1.0, 0.45, 0.3))
	draw_rect(Rect2(Vector2.ZERO, Vector2(w, size.y)), col)
	if target > 0:
		var x: float = clamp(target / maxv, 0.0, 1.0) * size.x
		draw_rect(Rect2(Vector2(x - 2, -6), Vector2(4, size.y + 12)), Color.WHITE)
	var x100: float = 1.0 / maxv * size.x
	draw_line(Vector2(x100, 0), Vector2(x100, size.y), Color(1, 1, 1, 0.35), 1.0)
	draw_string(get_theme_default_font(), Vector2(8, size.y - 8), "%d%%" % roundi(value * 100), HORIZONTAL_ALIGNMENT_LEFT, -1, int(size.y * 0.6), Color.WHITE)
