extends RefCounted
## The scores and backup screens for UiGallery.


static func scenes(g: UiGallery) -> Dictionary:
	var all := {
		"scores_none": func() -> void:
			_history(g, 0)
			g.ui.open(HistoryScreen.new()),
		"scores_rounds": func() -> void: g.ui.open(HistoryScreen.new()),
		"scores_averages": func() -> void: g.ui.open(HistoryScreen.new(HistoryScreen.Tab.STATS)),
		"scores_averages_first": func() -> void:
			_history(g, 1)
			g.ui.open(HistoryScreen.new(HistoryScreen.Tab.STATS)),
		"scores_bests": func() -> void: g.ui.open(HistoryScreen.new(HistoryScreen.Tab.BESTS)),
		"scores_achievements": func() -> void: g.ui.open(HistoryScreen.new(HistoryScreen.Tab.ACHIEVEMENTS)),
		"scores_round": func() -> void:
			g.ui.open(HistoryScreen.new())
			g.ui.open(RoundSheet.new(g.ui.records.rounds[1])),
		"scores_long_names": func() -> void:
			g.long_names = true
			_history(g, 3)
			g.ui.open(HistoryScreen.new())
			g.ui.open(RoundSheet.new(g.ui.records.rounds[0])),
		"scores_remove": func() -> void:
			g.ui.open(HistoryScreen.new())
			g.ui.open(RoundSheet.new(g.ui.records.rounds[0]))
			g.ui.top()._ask(),
		"scores_reset": func() -> void:
			g.ui.open(HistoryScreen.new())
			g.ui.open(HistoryScreen.reset_question(g.ui)),
		"pause_uncounted": func() -> void:
			_pause(g)
			g.press("Don't count this round"),
		"restart": func() -> void:
			_pause(g)
			g.press("Restart round"),
		"backup": func() -> void: g.ui.open(BackupSheet.new()),
		"backup_done": func() -> void:
			g.ui.open(BackupSheet.new())
			g.ui.handle_event(&"backup", { busy = false, text = "Restored 24 rounds and 3 courses, with your settings and swing setup." }),
	}
	var out := {}
	for name: String in all:
		out[name] = func() -> void:
			if g.ui.records.rounds.size() != 24:
				_history(g)
			all[name].call()
	return out


## Paused in a round that this phone is following.
static func _pause(g: UiGallery) -> void:
	g.start_hole()
	g.ui.records.owner_id = "a"
	g.ui.records.handle_event(&"round", { id = "1000-00aa", course_id = "demo", course_name = "Demo", config = {}, weather = {}, players = g.people(1) })
	g.turn()
	g.press("Pause")


## Made-up rounds that slowly get better, and a few achievements.
static func _history(g: UiGallery, count := 24) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	g.ui.records.rounds.clear()
	g.ui.records.earned = {}
	for i in count:
		var n := 9 if i % 5 == 3 else 18
		var c := g.card(n, n, 1 + i % 4, &"stroke" if i % 4 != 2 else &"match")
		var row: Dictionary = c.rows[0]
		row.picked_up = []
		var stats := {}
		for h: Dictionary in c.holes:
			h.length_m = 95.0 * h.par
			row.scores[h.number] = h.par + [0, 1, 0, 1, 2, 0, -1, 1][rng.randi_range(0, 7)] + int(rng.randf() < i * 0.02)
			stats[h.number] = { strokes = row.scores[h.number], holed = true, replayed = false, putts = rng.randi_range(1, 3), fairway = -1 if h.par == 3 else rng.randi_range(0, 1), green = rng.randf() < 0.4,
				penalties = int(rng.randf() < 0.06), sand = rng.randf() < 0.15, drive_m = 0.0 if h.par == 3 else rng.randf_range(180.0, 250.0), putt_m = rng.randf_range(0.3, 9.0), chip_m = 0.0, near_m = rng.randf_range(1.0, 15.0) if h.par == 3 else -1.0 }
		var totals: Array = c.rows.map(func(other: Dictionary) -> int: return other.scores.values().reduce(func(a: int, b: int) -> int: return a + b))
		c.leader = c.rows[totals.find(totals.min())].id
		c.summary = "%s wins" % c.rows[totals.find(totals.min())].name if c.rows.size() > 1 else ""
		var at := 1766000000 - i * 260000
		g.ui.records.rounds.append(RoundRecord.read({ version = 1, id = "%d-00ab" % at, at = at, me = "a", course_id = "demo", difficulty = &"normal", stats = stats, card = c, wind_ms = 3.6, temp_c = 19.0,
			course_name = "The Royal and Ancient Championship Links at Example Head" if g.long_names else ["GyroGolf Links", "Pinewood Muni", "Lakeside Nine"][i % 3] }))
	for id: String in ["par", "birdie", "round", "break_100", "putt_20", "win", "rounds_10"].slice(0, count):
		g.ui.records.earned[id] = 1766000000 - id.length() * 100000
