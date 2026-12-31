class_name HoleIntro
extends Control
## The hole's name plate while the camera flies over it.

signal skipped

var _number := Kit.label("", "Figure")
var _title := Kit.label("", "Heading")
var _facts := Kit.label("", "Strong")
var _where := Kit.label("", "Small")
var _conditions := ConditionsBar.new()
var _skip := Kit.button("Skip", skipped.emit, "Hud")


func _init() -> void:
	_number.add_theme_color_override("font_color", Kit.INK)
	_number.add_theme_font_size_override("font_size", 210)
	for l: Label in [_title, _facts, _where]:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var words := Kit.column([_title, _facts, _where], 4)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	_skip.name = "SkipIntro"
	_skip.size_flags_horizontal = SIZE_SHRINK_END
	var plate := Kit.column([_skip, Kit.row([Pennant.with(_number), Kit.grow(Kit.panel(words))], 0)])
	add_child(plate)
	Kit.pin_bottom(plate)
	resized.connect(func() -> void: plate.anchor_right = 0.62 if Kit.is_wide(self) else 1.0)
	_conditions.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_conditions)
	_conditions.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	_conditions.grow_horizontal = GROW_DIRECTION_BEGIN


## On the TV: only what to read.
func watch_only() -> void:
	_skip.visible = false


func show_hole(ui: GameUi, hole: HoleData, index: int, count: int) -> void:
	_number.text = str(hole.number)
	_title.text = hole.name if hole.name != "" else "Hole %d" % hole.number
	_facts.text = "Par %d  ·  %s%s" % [hole.par, _length(ui, hole), "  ·  Handicap %d" % hole.stroke_index if hole.stroke_index else ""]
	_where.text = "%s, %d of %d" % [ui.course_name, index + 1, count]
	var tee := hole.line[0]
	var ahead := hole.line[1]
	_conditions.show_weather(ui, Heading.between(Vector3(tee.x, 0, tee.y), Vector3(ahead.x, 0, ahead.y)))


## From the tees being played: more than one length if the players here chose different ones.
static func _length(ui: GameUi, hole: HoleData) -> String:
	var lengths := PackedStringArray()
	for id: String in ui.players:
		var length := Kit.distance(length_for(ui, hole, id), ui.settings.units)
		if ui.is_local(id) and not length in lengths:
			lengths.append(length)
	return " / ".join(lengths) if lengths.size() else Kit.distance(hole.length_m, ui.settings.units)


## In a contest everyone plays from the first player's tee.
static func length_for(ui: GameUi, hole: HoleData, id: String) -> float:
	var p: PlayerInfo = ui.players.values()[0] if ui.config.mode in Practice.CONTESTS else ui.players[id]
	return hole.length_from(hole.tees[hole.tee_for(p.tee_index)])
