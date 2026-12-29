class_name PracticePanel
extends Control
## What a practice mode or contest shows over the course. PlayScreen adds it when the mode isn't a
## round, and passes on every event. STUB: group 2.

var _ui: GameUi


func _init(ui: GameUi) -> void:
	_ui = ui
	mouse_filter = MOUSE_FILTER_IGNORE


func handle_event(_name: StringName, _data: Dictionary) -> void:
	pass
