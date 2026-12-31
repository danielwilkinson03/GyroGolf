class_name ConfirmSheet
extends UiScreen
## One question before something that can't be taken back.

var _title: String
var _text: String
var _yes: String
var _action: Callable
var _kind := "Danger"


func _init(title: String, text: String, yes: String, action: Callable) -> void:
	super()
	_title = title
	_text = text
	_yes = yes
	_action = action
	covers = false


## The same question wherever a mulligan is offered.
static func mulligan(from: UiScreen) -> ConfirmSheet:
	return ConfirmSheet.new("Take that shot again?", "The last shot won't count, wherever it went.", "Take it again", func() -> void: from.send(&"mulligan"))


func build() -> void:
	backing(Color(Kit.INK, 0.75))
	var yes := Kit.button(_yes, func() -> void:
		ui.close(self)
		_action.call(), _kind)
	var words := Kit.label(_text, "Body", true)
	words.custom_minimum_size.x = 760
	var box := Kit.panel(Kit.column([Kit.label(_title, "Heading", true), words, Kit.row([Kit.gap(), Kit.button("Cancel", back), yes])]), "Sheet")
	var middle := CenterContainer.new()
	middle.add_child(box)
	body.add_child(middle)
