class_name BagSheet
extends UiScreen
## Chooses the clubs a player carries. Changes apply as they are made; `changed` runs when the sheet closes.

const ROWS := { &"wood": "Woods", &"hybrid": "Hybrids", &"iron": "Irons", &"wedge": "Wedges", &"putter": "Putter" }

var _player: PlayerInfo
var _changed: Callable
var _clubs: Array[StringName]
var _count := Kit.label("", "Heading")
var _buttons := {}                     ## club id -> Button


func _init(player: PlayerInfo, changed: Callable) -> void:
	super()
	_player = player
	_changed = changed
	_clubs = Clubs.bag(player)


func build() -> void:
	backing()
	var rows := Kit.column()
	for family: StringName in ROWS:
		var flow := HFlowContainer.new()
		for id in Clubs.ORDER:
			var own := Clubs.family(id)
			if own == family or (own == &"driver" and family == &"wood"):
				flow.add_child(_club(id))
		rows.add_child(Kit.setting(ROWS[family], Kit.grow(flow)))
	rows.add_child(Kit.label("The caddie only suggests clubs you carry. A 7 wood goes about as far as a 2 iron, but it flies higher and stops sooner.", "Small", true))
	page("Clubs", Kit.scroll(rows), [_count, Kit.button("Standard set", _reset), Kit.button("Done", back, "Primary")])
	_show()


func back() -> void:
	super()
	_changed.call()


func _club(id: StringName) -> Button:
	var b := Kit.button(Clubs.display_name(id), _toggle.bind(id), "Choice")
	b.toggle_mode = true
	_buttons[id] = b
	return b


func _toggle(id: StringName) -> void:
	if Clubs.is_putter(id):
		ui.notice("The putter always comes along.")
	elif id in _clubs:
		if _clubs.size() > 2:
			_clubs.erase(id)
		else:
			ui.notice("You need at least one club besides the putter.")
	elif _clubs.size() < Clubs.MOST:
		_clubs.append(id)
	else:
		ui.notice("%d clubs is the most you can carry. Take one out first." % Clubs.MOST)
	_keep()


func _reset() -> void:
	_clubs = Clubs.USUAL.duplicate()
	_keep()


func _keep() -> void:
	_player.bag = Clubs.tidy_bag(PackedStringArray(_clubs))
	_clubs = Clubs.bag(_player)
	_show()


func _show() -> void:
	for id: StringName in _buttons:
		_buttons[id].set_pressed_no_signal(id in _clubs)
	_count.text = "%d of %d" % [_clubs.size(), Clubs.MOST]
