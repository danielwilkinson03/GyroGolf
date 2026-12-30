class_name SwingPanel
extends Control
## Shown while the phone is in the player's hands as a club: what to do now, and the live meter.
## The grip covers the screen, so only a double tap counts: a resting hand is one long press.

signal cancelled

const DOUBLE_TAP_MS := 700
const WORDS := {
	&"arming": ["Take your stance", "Hold the phone like a club, top edge toward the ball, and keep still."],
	&"address": ["Swing when ready", ""],
	&"back": ["", ""],                 ## keep the words still during the swing
	&"down": ["", ""],
	&"missed": ["Swing not counted", "Settle over the ball and swing again."],
}

var _title := Kit.label("", "Heading")
var _hint := Kit.label("", "Body")
var _meter := SwingMeter.new()
var _light := ColorRect.new()
var _cancel := Kit.button("Tap twice to cancel", _on_cancel, "Hud")
var _strip: BoxContainer
var _plate: Control
var _tapped_ms := -DOUBLE_TAP_MS


func _init() -> void:
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_light.custom_minimum_size.y = 14
	_meter.custom_minimum_size.x = 600
	_meter.size_flags_vertical = SIZE_SHRINK_CENTER
	var words := Kit.column([_title, _hint], 0)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	# A low strip, so the golfer and the ball stay in view during the swing.
	_strip = Kit._fill(BoxContainer.new(), [Kit.grow(words, 0.8), Kit.grow(_meter)], 32)
	resized.connect(func() -> void: _strip.vertical = not Kit.is_wide(self))
	_plate = Kit.panel(Kit.column([_light, _strip], 8))
	_plate.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_plate)
	Kit.pin_bottom(_plate)
	add_child(_cancel)
	_cancel.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	_cancel.grow_horizontal = GROW_DIRECTION_BOTH


## On the TV: only what to read.
func watch_only() -> void:
	_cancel.visible = false


## On the phone while the TV shows the rest: only what to press.
func press_only(on: bool) -> void:
	_plate.visible = not on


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


func _on_cancel() -> void:
	var now := Time.get_ticks_msec()
	if now - _tapped_ms < DOUBLE_TAP_MS:
		cancelled.emit()
	_tapped_ms = now
