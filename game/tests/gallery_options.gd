extends RefCounted
## Round options, team games and mulligans, for UiGallery.


static func scenes(g: UiGallery) -> Dictionary:
	return {
		"setup_team_game": func() -> void:
			g.ui.settings.last_round.format = &"scramble"
			g.ui.settings.last_round.weather = &"own"
			g.ui.settings.last_round.course_id = "big"
			g.ui.settings.last_round.holes = PackedInt32Array([2, 5, 7, 11, 12, 16, 18])
			g.lobby(true, "a")
			g.ui.show_page(SetupScreen.new())
			if g.ui.page().find_child("Team0", true, false) == null:
				g.press("Two teams"),
		"setup_more_options": func() -> void:
			g.ui.show_page(SetupScreen.new("big"))
			_scroll_down.call_deferred(g.ui.page()),
		"holes": func() -> void: g.ui.open(HolesSheet.new(PackedInt32Array(range(1, 19)), PackedInt32Array([2, 5, 7]), func(_h: PackedInt32Array) -> void: pass)),
		"own_weather": func() -> void: g.ui.open(OwnWeatherSheet.new(RoundConfig.new(), func() -> void: pass)),
		"mulligan": func() -> void:
			g.start_hole()
			g.mulligans = 2
			g.turn(0, 118.0, Surface.BUNKER),
		"mulligan_pass_phone": func() -> void:
			g.start_hole(4)
			g.mulligans = 1
			g.turn(1),
		"mulligan_scorecard": func() -> void:
			g.start_hole(4)
			var c := g.card(18, 1, 4, &"stroke")
			c.mulligan_for = "a"
			g.ui.handle_event(&"scorecard", c),
		"team_card": func() -> void:
			g.start_hole(4)
			g.ui.handle_event(&"scorecard", team_card(g)),
	}


## Two teams at best ball, with everyone's own scores under their team.
static func team_card(g: UiGallery) -> Dictionary:
	var c := g.card(18, 11, 4, &"best_ball")
	var teams := []
	for pair: Array in [c.rows.slice(0, 2), c.rows.slice(2)]:
		var row: Dictionary = pair[0].duplicate()
		row.name = "%s & %s" % [pair[0].name, pair[1].name]
		row.members = pair
		teams.append(row)
	c.rows = teams
	return c


static func _scroll_down(page: Control) -> void:
	if not is_instance_valid(page) or not page.is_inside_tree():
		return
	await page.get_tree().process_frame
	if is_instance_valid(page):
		page.find_children("*", "ScrollContainer", true, false)[0].scroll_vertical = 10000
