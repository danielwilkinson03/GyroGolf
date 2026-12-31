class_name PracticePanel
extends Control
## What practice and contests add to the play screen: how it is going, how close the last ball came,
## and on the practice ground the way to another shot.

const TOP := ShotReadout.TOP
const ABOVE_SKIP := 140.0

var ui: GameUi

var _status := Kit.label("", "Strong")
var _detail := Kit.label("", "Small")
var _more := Kit.label("", "Small")
var _box: PanelContainer
var _change: Button
var _left := VBoxContainer.new()
var _mark := Pennant.new()
var _mark_text := Kit.label("", "Title")
var _marks := {}                       ## as in the last TurnInfo
var _to_watch: bool


## to_watch: on the TV, without anything to press.
func _init(p_ui: GameUi, to_watch := false) -> void:
	ui = p_ui
	_to_watch = to_watch
	if not to_watch:
		SpotSheet.reset()
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_FULL_RECT)
	_box = Kit.panel(Kit.column([_status, _detail, _more], 4))
	_box.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_change = Kit.button("Change shot", _open_choices, "Hud")
	_change.name = "ChangeShot"
	_change.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_left.mouse_filter = MOUSE_FILTER_IGNORE
	_left.add_child(_box)
	_left.add_child(_change)
	add_child(_left)
	_left.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
	# On the TV the plates above it stand side by side.
	resized.connect(func() -> void: _left.offset_top = 160.0 if Kit.is_wide(self) else TOP)
	_mark_text.add_theme_color_override("font_color", Kit.INK)
	_mark.add_child(_mark_text)
	add_child(_mark)
	_mark.set_anchors_and_offsets_preset(PRESET_CENTER_BOTTOM)
	_mark.grow_horizontal = GROW_DIRECTION_BOTH
	_mark.grow_vertical = GROW_DIRECTION_BEGIN
	_mark.offset_top -= ABOVE_SKIP
	_mark.offset_bottom -= ABOVE_SKIP
	_mark.visible = false
	_left.visible = false
	_show_status("")


## Only while the player is choosing or waiting, and never over the read-out of a swing.
func show_status(on: bool) -> void:
	_left.visible = on and ui.config.mode != &"daily"


func handle_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"turn":
			_mark.visible = false
			_marks = data.get("marks", {})
			_show_status(data.player_id)
		&"outcome":
			var mark: float = data.get("mark_m", ContestRules.NO_MARK)
			if not _contest():
				_note_try(data)
			_mark_text.text = mark_text(ui.config.mode, mark, ui.settings.units) + ("" if _contest() else " away") + ("  Best so far" if data.get("new_best", false) and not _marks.get(data.player_id, []).is_empty() else "")
			Kit.wrap_at(_mark_text, get_viewport_rect().size.x - GameUi.EDGE * 2.0 - 110.0)
			# The play screen already shows a message about a ball that didn't count, or went in.
			_mark.visible = mark >= 0.0 and data.get("message", "") == ""


## "231 yd" for a drive, "8 ft 4 in" from a flag.
static func mark_text(mode: StringName, metres: float, units: StringName) -> String:
	if metres < 0.0:
		return "No mark"
	if mode == &"longest":
		return Kit.distance(metres, units)
	if metres == 0.0:
		return "Holed"
	if units == &"metres":
		return "%.2f m" % metres if metres < 10.0 else "%.1f m" % metres
	var inches := roundi(metres * 39.3701)
	@warning_ignore("integer_division")
	return "%d in" % inches if inches < 12 else "%d ft %d in" % [inches / 12, inches % 12] if inches < 1200 else Kit.distance(metres, units)


func _contest() -> bool:
	return ui.config.mode in Practice.CONTESTS


func _show_status(id: String) -> void:
	_change.visible = not _contest() and ui.leads() and not _to_watch
	if not _contest():
		# Nothing to tell before the first ball.
		_box.visible = _status.text != ""
		_more.visible = _more.text != ""
		return
	var each := clampi(ui.config.attempts, 1, ContestRules.MAX_TRIES)
	_status.text = "Try %d of %d" % [mini(_marks.get(id, []).size() + 1, each), each]
	var leader := ""
	_detail.text = ""
	_more.text = ""
	var closest := ui.config.mode == &"closest"
	var lead := ContestRules.NO_MARK
	for other: String in _marks:
		var m := ContestRules.best_in(_marks[other], closest)
		if m >= 0.0 and (leader == "" or ContestRules.beats(m, lead, closest)):
			leader = other
			lead = m
	var best := ContestRules.best_in(_marks.get(id, []), closest)
	if best >= 0.0:
		_detail.text = "%s best: %s" % ["Your" if ui.is_local(id) else _name(id) + "'s", mark_text(ui.config.mode, best, ui.settings.units)]
	if leader != "" and leader != id:
		_more.text = "%s leads with %s" % [_name(leader), mark_text(ui.config.mode, lead, ui.settings.units)]
	_detail.visible = _detail.text != ""
	_more.visible = _more.text != ""


func _name(id: String) -> String:
	return ui.players[id].name if ui.players.has(id) else "Someone"


func _note_try(data: Dictionary) -> void:
	var tries: int = data.get("tries", 0)
	var holed: int = data.get("holed", 0)
	_status.text = "Holed %d of %d" % [holed, tries] if ui.config.mode == &"green" else "Balls hit: %d" % tries
	var mark: float = data.get("mark_m", 0.0)
	var side: float = data.get("side_m", 0.0)
	_detail.text = "Last ball: " + (mark_text(&"closest", mark, ui.settings.units) + " away" if mark > 0.0 else "holed")
	_more.text = "" if absf(side) < 0.1 or mark == 0.0 else "%s to the %s" % [mark_text(&"closest", absf(side), ui.settings.units), "right" if side > 0.0 else "left"]


func _open_choices() -> void:
	ui.open(SpotSheet.new(func() -> void:
		_status.text = ""
		_show_status("")))
