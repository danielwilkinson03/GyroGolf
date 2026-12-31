extends RefCounted
## The golfer and bag screens, for UiGallery.


static func scenes(g: UiGallery) -> Dictionary:
	return {
		"golfer": func() -> void: _golfer(g, {}),
		"golfer_other": func() -> void: _golfer(g, { chosen = true, body = &"b", skin = &"d", hair = &"curly", hair_color = Color("0c0a08"), headwear = &"none", shirt = &"check", legs = &"shorts", shirt_matches_ball = false, shirt_color = Color("8cc152") }),
		"golfer_head": func() -> void:
			_golfer(g, {})
			g.ui.top()._pick(&"bucket", "headwear", true),
		"bag": func() -> void: g.ui.open(BagSheet.new(g.ui.settings.player, func() -> void: pass)),
		"bag_full": func() -> void:
			g.ui.open(BagSheet.new(g.ui.settings.player, func() -> void: pass))
			g.press("7 wood"),
	}


static func _golfer(g: UiGallery, look: Dictionary) -> void:
	g.ui.settings.player.look = GolferLook.new().from_dict(look)
	g.ui.open(GolferSheet.new(g.ui.settings.player, func() -> void: pass))
