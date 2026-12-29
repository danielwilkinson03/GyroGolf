extends RefCounted
## The screens of updating the game, for UiGallery.


static func scenes(g: UiGallery) -> Dictionary:
	var home := func() -> void:
		g.ui.updater.newer = "0.90"
		g.menu()
	return {
		"update_home": home,
		"update_sheet": func() -> void:
			home.call()
			g.press("Update"),
	}
