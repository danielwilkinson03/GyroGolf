class_name SeasonScreen
extends UiScreen
## STUB: group 6.


func build() -> void:
	backing()
	page("Tournaments and season", Kit.gap())


func back() -> void:
	if ui.is_sheet(self):
		super()
	else:
		ui.show_page(HomeScreen.new())
