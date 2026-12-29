class_name BackupSheet
extends UiScreen
## STUB: group 8.


func build() -> void:
	backing()
	page("Back up your game", Kit.gap())


func back() -> void:
	if ui.is_sheet(self):
		super()
	else:
		ui.show_page(HomeScreen.new())
