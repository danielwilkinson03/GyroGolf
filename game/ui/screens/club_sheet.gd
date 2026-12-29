class_name ClubSheet
extends UiScreen
## The whole bag at once.

var _turn: TurnInfo
var _pick: Callable


func _init(turn: TurnInfo, pick: Callable) -> void:
	super()
	_turn = turn
	_pick = pick


func build() -> void:
	backing(Color(Kit.INK, 0.95))
	var grid := GridContainer.new()
	grid.columns = 4
	for id in Clubs.bag(ui.players.get(_turn.player_id, ui.settings.player)):
		var b := Kit.button(Clubs.display_name(id), func() -> void:
			ui.close(self)
			_pick.call(id), "Choice")
		b.toggle_mode = true
		b.button_pressed = id == _turn.setup.club_id
		if id == _turn.suggested_club:
			b.text += "  (caddie)"
		b.custom_minimum_size.y = 130
		grid.add_child(Kit.grow(b))
	page("Pick a club", grid)


func handle_event(name: StringName, _data: Dictionary) -> void:
	if name in [&"shot", &"hole"]:
		ui.close(self)
