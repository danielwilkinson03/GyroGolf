class_name SwingPanel
extends Control
## Shown while the phone is in the player's hands as a club: what to do now, and the live meter.
## The grip covers the screen, so nothing reacts to a short touch.

signal cancelled

const HOLD_SECONDS := 0.8
const WORDS := {
	&"arming": ["Take your stance", "Hold the phone like a club, top edge toward the ball, and keep still."],
	&"address": ["Swing when ready", ""],
	&"back": ["", ""],                 ## keep the words still during the swing
	&"down": ["", ""],
	&"missed": ["Swing not counted", "Settle over the ball and swing again."],
}

var _title := Kit.label("", "Title")
var _hint := Kit.label("", "Body")
var _meter := SwingMeter.new()
var _light := ColorRect.new()
var _cancel := Kit.button("Hold to cancel", func() -> void: pass, "Hud")
var _held := 0.0


func _init() -> void:
	for l: Label in [_title, _hint]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_light.custom_minimum_size.y = 14
	var col := Kit.column([_light, _title, _hint, _meter], 14)
	var plate := Kit.panel(col, "Sheet")
	plate.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(plate)
	plate.set_anchors_and_offsets_preset(PRESET_CENTER_BOTTOM)
	plate.grow_horizontal = GROW_DIRECTION_BOTH
	plate.grow_vertical = GROW_DIRECTION_BEGIN
	add_child(_cancel)
	_cancel.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	_cancel.grow_horizontal = GROW_DIRECTION_BOTH


func set_state(state: StringName, turn: TurnInfo, practice: bool, why := "") -> void:
	var words: Array = WORDS.get(state, WORDS[&"arming"])
	if words[0] != "":
		_title.text = words[0]
		_hint.text = words[1]
	if why != "":
		_hint.text = why
	if state == &"address":
		_hint.text = "Practice swing: the ball stays where it is." if practice else "The flag on the meter is the swing this shot needs."
	_light.color = Kit.GOOD if state in [&"address", &"back", &"down"] else Kit.UNDER if state == &"missed" else Kit.FLAG
	_meter.target = turn.target_power
	if state in [&"arming", &"missed"]:
		_meter.value = 0.0


func set_meter(progress: Dictionary) -> void:
	if progress.phase in [&"back", &"down"]:
		_meter.value = progress.value


func _process(delta: float) -> void:
	_held = _held + delta if _cancel.button_pressed and is_visible_in_tree() else 0.0
	if _held >= HOLD_SECONDS:
		_held = 0.0
		cancelled.emit()
