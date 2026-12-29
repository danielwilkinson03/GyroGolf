extends RefCounted
## Screens for UiGallery: replays and saving a video.


static func scenes(g: UiGallery) -> Dictionary:
	return {
		"replay": func() -> void: _watch(g, false),
		"replay_putt_result": func() -> void: _watch(g, true),
		"replay_by_itself": func() -> void:
			g.start_hole(4)
			g.ui.handle_event(&"scorecard", g.card(18, 11, 4, &"stroke"))
			g.ui.open(ReplaySheet.new(&"best", true))
			_playing(g, false),
		"replay_saving": func() -> void:
			_watch(g, false)
			g.press("Save video")
			g.ui.handle_event(&"video", { fraction = 0.45, done = false }),
		"replay_saved": func() -> void:
			_watch(g, false)
			g.press("Save video")
			g.ui.handle_event(&"video", { fraction = 1.0, done = true, ok = true, error = "" }),
		"tee_with_replay": func() -> void:
			g.start_hole()
			_known(g)
			g.mulligans = 2 # its button is on the same side
			g.turn(0, 118.0, Surface.ROUGH),
		"pause_with_replay": func() -> void:
			g.start_hole()
			_known(g)
			g.turn(0, 118.0, Surface.ROUGH)
			g.press("Pause"),
		"scorecard_with_replay": func() -> void:
			g.start_hole(4)
			_known(g)
			var c := g.card(18, 11, 4, &"stroke")
			c.mulligan_for = "a"
			g.ui.handle_event(&"scorecard", c),
	}


static func _known(g: UiGallery) -> void:
	g.ui.handle_event(&"replay", { playing = false, interrupted = false, last = true, best = true })


static func _watch(g: UiGallery, putt: bool) -> void:
	g.start_hole()
	_known(g)
	g.turn()
	g.ui.open(ReplaySheet.new(&"last"))
	_playing(g, putt)


static func _playing(g: UiGallery, putt: bool) -> void:
	var angles: Array[StringName] = [&"highlight", &"tv", &"ball", &"side", &"green"]
	if putt:
		angles = [&"highlight", &"tv", &"side", &"hole"]
	g.ui.handle_event(&"replay", { playing = true, interrupted = false, last = true, best = true, angle = &"highlight", slow = false, angles = angles, rests_at = 0.0 if putt else 9.0,
		caption = { name = "Charlie the 3rd", color = Color("ff8a3d"), where = "Hole 12, par 4  ·  Sand wedge", course = "GyroGolf Links", result = "Holed for birdie", credit = "" } })
