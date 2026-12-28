class_name ScoreCell
extends Control
## One box on the card, marked the way golfers do by hand: circles under par, squares over.

var _text: String
var _color: Color
var _to_par: int
var _won := false                      ## took the hole, in match play and skins


func _init(text: String, color: Color, to_par := 0, width := 44.0, won := false) -> void:
	_text = text
	_color = color
	_to_par = to_par
	_won = won
	custom_minimum_size = Vector2(width, 84)
	mouse_filter = MOUSE_FILTER_IGNORE


func _draw() -> void:
	var c := size * 0.5
	var k := _zoom()
	for ring in mini(absi(_to_par), 2):
		var r := (23.0 + ring * 6.0) * k
		if _to_par < 0:
			draw_arc(c, r, 0.0, TAU, 40, Kit.UNDER, 3.0, true)
		else:
			draw_rect(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), Color(Kit.MIST, 0.8), false, 2.5)
	if _won:
		draw_rect(Rect2(c.x - 20.0 * k, size.y - 7.0, 40.0 * k, 5.0), Kit.FLAG)
	var px := font_size()
	var y := c.y + (Kit.NARROW.get_ascent(px) - Kit.NARROW.get_descent(px)) * 0.5
	draw_string(Kit.NARROW, Vector2(0, y), _text, HORIZONTAL_ALIGNMENT_CENTER, size.x, px, _color)


## Wide cards on small screens draw a little smaller.
func _zoom() -> float:
	return clampf(size.x / 56.0, 0.88, 1.15)


func font_size() -> int:
	return roundi(42.0 * _zoom())


func text_fits() -> bool:
	return Kit.NARROW.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size()).x <= size.x
