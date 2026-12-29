extends RefCounted
## Screens for UiGallery. Every tests/gallery_*.gd adds its own, so pieces don't share one long list.


static func scenes(g: UiGallery) -> Dictionary:
	return {
		"your_game": func() -> void: g.ui.show_page(YourGameScreen.new()),
		"practice_menu": func() -> void: g.ui.show_page(PracticeMenu.new()),
		"season": func() -> void: g.ui.show_page(SeasonScreen.new()),
		"golfer": func() -> void: g.ui.open(GolferSheet.new(g.ui.settings.player, func() -> void: pass)),
		"bag": func() -> void: g.ui.open(BagSheet.new(g.ui.settings.player, func() -> void: pass)),
		"history": func() -> void: g.ui.open(HistoryScreen.new()),
		"coach": func() -> void: g.ui.open(CoachScreen.new()),
		"replay": func() -> void: g.ui.open(ReplaySheet.new(&"last")),
		"backup": func() -> void: g.ui.open(BackupSheet.new()),
		"add_rival": func() -> void: g.ui.open(RivalSheet.new(func(_p: PlayerInfo) -> void: pass)),
	}
