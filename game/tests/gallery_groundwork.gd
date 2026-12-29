extends RefCounted
## Screens for UiGallery. Every tests/gallery_*.gd adds its own, so pieces don't share one long list.


static func scenes(g: UiGallery) -> Dictionary:
	return {
		"your_game": func() -> void: g.ui.show_page(YourGameScreen.new()),
		"practice_menu": func() -> void: g.ui.show_page(PracticeMenu.new()),
		"season": func() -> void: g.ui.show_page(SeasonScreen.new()),
		"replay": func() -> void: g.ui.open(ReplaySheet.new(&"last")),
		"add_rival": func() -> void: g.ui.open(RivalSheet.new(func(_p: PlayerInfo) -> void: pass)),
	}
