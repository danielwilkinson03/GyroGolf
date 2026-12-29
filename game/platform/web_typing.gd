class_name WebTyping
extends Node
## Typing in a browser. An iPhone only shows its keyboard for a real field of the page, tapped by the player, so
## every LineEdit of the game borrows one from web/shell.html.

var _page: Variant
var _field: LineEdit
## The browser keeps no hold on it, so it must live here.
var _typed := JavaScriptBridge.create_callback(_on_typed)


func _init(page: Variant) -> void:
	_page = page


func _ready() -> void:
	get_viewport().gui_focus_changed.connect(func(control: Control) -> void:
		if control is LineEdit and control.editable:
			_field = control
			_page.type(_field.placeholder_text, _field.text, _field.max_length, _typed))


## answer: [what was typed], or [null] when the player cancelled.
func _on_typed(answer: Array) -> void:
	if not is_instance_valid(_field):
		return
	var field := _field
	_field = null
	field.release_focus()
	if answer[0] != null:
		field.text = str(answer[0])
		field.text_changed.emit(field.text)
		field.text_submitted.emit(field.text)
