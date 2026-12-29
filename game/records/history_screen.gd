class_name HistoryScreen
extends UiScreen
## STUB: group 8.


func build() -> void:
	backing()
	page("Rounds, stats and achievements", Kit.gap())


func back() -> void:
	if ui.is_sheet(self):
		super()
	else:
		ui.show_page(HomeScreen.new())
