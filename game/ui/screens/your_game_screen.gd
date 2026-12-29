class_name YourGameScreen
extends UiScreen
## The way to everything the game remembers about you.


func build() -> void:
	backing()
	page("Your game", Kit.scroll(Kit.column([
		_item("Rounds, stats and achievements", func() -> void: ui.open(HistoryScreen.new())),
		_item("Swing coach and club distances", func() -> void: ui.open(CoachScreen.new())),
	], 0)))


func back() -> void:
	ui.show_page(HomeScreen.new())


func _item(text: String, action: Callable) -> Button:
	var b := Kit.button(text, action, "Menu")
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return b
