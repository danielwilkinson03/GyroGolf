class_name ScoreCell
extends Control
## One box on the card, marked the way golfers do by hand: circles under par, squares over.

var _text: String
var _color: Color
var _to_par: int


func _init(text: String, color: Color, to_par := 0, width := 44.0) -> void:
	_text = text
	_color = color
	_to_par = to_par
	custom_minimum_size = Vector2(width, 84)
	mouse_filter = MOUSE_FILTER_IGNORE


func _draw() -> void:
	var c := size * 0.5
	var k := clampf(size.x / 56.0, 0.88, 1.15)
	for ring in mini(absi(_to_par), 2):
		var r := (23.0 + ring * 6.0) * k
		if _to_par < 0:
			draw_arc(c, r, 0.0, TAU, 40, Kit.UNDER, 3.0, true)
		else:
			draw_rect(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), Color(Kit.MIST, 0.8), false, 2.5)
	var font := Kit.NARROW
	var px := roundi(42.0 * k)
	var y := c.y + (font.get_ascent(px) - font.get_descent(px)) * 0.5
	draw_string(font, Vector2(0, y), _text, HORIZONTAL_ALIGNMENT_CENTER, size.x, px, _color)
