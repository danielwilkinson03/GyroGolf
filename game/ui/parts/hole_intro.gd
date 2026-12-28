class_name HoleIntro
extends Control
## The hole's name plate while the camera flies over it.

signal skipped

var _number := Kit.label("", "Figure")
var _title := Kit.label("", "Heading")
var _facts := Kit.label("", "Strong")
var _where := Kit.label("", "Small")
var _conditions := ConditionsBar.new()


func _init() -> void:
	_number.add_theme_color_override("font_color", Kit.INK)
	_number.add_theme_font_size_override("font_size", 210)
	var words := Kit.column([_title, _facts, _where], 4)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	var plate := Kit.row([Pennant.with(_number), Kit.panel(words)], 0)
	add_child(plate)
	plate.set_anchors_and_offsets_preset(PRESET_BOTTOM_LEFT)
	plate.grow_vertical = GROW_DIRECTION_BEGIN
	_conditions.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_conditions)
	_conditions.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	_conditions.grow_horizontal = GROW_DIRECTION_BEGIN
	var skip := Kit.button("Skip", skipped.emit, "Hud")
	skip.name = "SkipIntro"
	add_child(skip)
	skip.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
	skip.grow_horizontal = GROW_DIRECTION_BEGIN
	skip.grow_vertical = GROW_DIRECTION_BEGIN


func show_hole(ui: GameUi, hole: HoleData, index: int, count: int) -> void:
	_number.text = str(hole.number)
	_title.text = hole.name if hole.name != "" else "Hole %d" % hole.number
	_facts.text = "Par %d  ·  %s%s" % [hole.par, Kit.distance(hole.length_m, ui.settings.units), "  ·  Handicap %d" % hole.stroke_index if hole.stroke_index else ""]
	_where.text = "%s, %d of %d" % [ui.course_name, index + 1, count]
	var tee := hole.line[0]
	var ahead := hole.line[1]
	_conditions.show_weather(ui, Heading.between(Vector3(tee.x, 0, tee.y), Vector3(ahead.x, 0, ahead.y)))
