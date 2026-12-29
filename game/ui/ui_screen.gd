class_name UiScreen
extends Control
## A full-screen page or a sheet over the game. `body` keeps clear of the camera hole and corners.

var ui: GameUi
## A sheet that leaves what is under it showing sets this to false.
var covers := true
## Nothing of the course can be seen through it, so the course need not be drawn.
var opaque := false
var body := MarginContainer.new()
## Nothing to press here, so a TV may have it all: see GameUi.wide.
var to_watch := false


func _init() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	body.set_anchors_preset(PRESET_FULL_RECT)
	body.mouse_filter = MOUSE_FILTER_IGNORE


## Called once, when `ui` is set and the screen is in the tree.
func build() -> void:
	pass


func handle_event(_name: StringName, _data: Dictionary) -> void:
	pass


## Called whenever this goes away, also when an event replaces it: stop anything still running.
func closed() -> void:
	pass


## The phone's back gesture. A sheet closes; pages say what back means.
func back() -> void:
	if ui.is_sheet(self):
		ui.close(self)


func send(command: StringName, args: Dictionary = {}) -> void:
	ui.command.emit(command, args)


## Title bar with a back button, then `content` filling the rest, then `actions` in reach of a thumb.
func page(title: String, content: Control, actions: Array = []) -> void:
	var bar := Kit.row([Kit.button("", back, "Quiet", "close" if ui.is_sheet(self) else "back"), Kit.title(title)])
	body.add_child(Kit.column([bar, Kit.fill(content)] + ([Kit.actions(actions)] if actions else [])))


## Plain dark backing, for pages without the course behind them.
func backing(color := Kit.INK) -> void:
	var r := ColorRect.new()
	r.color = color
	opaque = color.a >= 1.0
	r.set_anchors_preset(PRESET_FULL_RECT)
	add_child(r)
	move_child(r, 0)
