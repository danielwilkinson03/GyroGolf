class_name PracticeMenu
extends UiScreen
## STUB: group 2.


func build() -> void:
	backing()
	page("Practice and contests", Kit.gap())


func back() -> void:
	ui.show_page(HomeScreen.new())
