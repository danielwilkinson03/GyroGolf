class_name ScoreSplit
extends GridContainer
## How often each kind of score came up: a bar for each, with its share.

const NAMES := { "eagles": "Eagle or better", "birdies": "Birdie", "pars": "Par", "bogeys": "Bogey", "doubles": "Double or worse" }


func _init(stats: Dictionary) -> void:
	columns = 3
	add_theme_constant_override("h_separation", 24)
	add_theme_constant_override("v_separation", 14)
	var most := 1
	for key: String in NAMES:
		most = maxi(most, stats[key])
	for key: String in NAMES:
		add_child(Kit.label(NAMES[key], "Body"))
		add_child(Kit.grow(_Bar.new(float(stats[key]) / most)))
		var share := Kit.label("%d%%" % roundi(100.0 * stats[key] / maxi(stats.holes, 1)), "Cell")
		share.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		share.custom_minimum_size.x = 90
		add_child(share)


class _Bar extends Control:
	var _part: float

	func _init(part: float) -> void:
		_part = part
		custom_minimum_size = Vector2(120, 24)
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_filter = MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var box := StyleBoxFlat.new()
		box.bg_color = Kit.CHALK
		box.corner_radius_top_right = 5
		box.corner_radius_bottom_right = 5
		if _part > 0.0:
			draw_style_box(box, Rect2(0, 0, maxf(size.x * _part, 5.0), size.y))
