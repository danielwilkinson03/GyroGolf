extends RefCounted
## Screens for UiGallery: computer golfers, tournaments and the season.


static func scenes(g: UiGallery) -> Dictionary:
	var courses := {}
	for e in RealEvents.list():
		courses[e.course_id] = { id = e.course_id, name = "A Course With Quite a Long Name", place = "Example Town", holes = 18, par = 72, builtin = true }
	# As App does.
	if not g.ui.rivals.told.is_connected(g.ui.handle_event):
		g.ui.rivals.told.connect(g.ui.handle_event)
	return {
		"rivals_add": func() -> void: g.ui.open(RivalSheet.new(func(_p: PlayerInfo) -> void: pass)),
		"rivals_season_new": func() -> void:
			g.ui.rivals.season = null
			g.ui.courses = courses.values()
			g.ui.show_page(SeasonScreen.new()),
		"rivals_season_next": func() -> void:
			_season(g, 11)
			g.ui.courses = courses.values()
			g.ui.show_page(SeasonScreen.new()),
		"rivals_season_points": func() -> void:
			_season(g, 11)
			g.ui.show_page(SeasonScreen.new())
			g.press("Points"),
		"rivals_season_halfway": func() -> void:
			var s := _season(g, 5)
			s.begin_event(_holes(), true)
			_round(s.tournament, 1)
			g.ui.courses = courses.values()
			g.ui.show_page(SeasonScreen.new()),
		"rivals_season_out": func() -> void:
			_season(g, 28).points[Tournament.YOU] = 12.0
			g.ui.courses = courses.values()
			g.ui.show_page(SeasonScreen.new()),
		"rivals_season_over": func() -> void:
			_season(g, 31)
			g.ui.courses = courses.values()
			g.ui.show_page(SeasonScreen.new()),
		"rivals_tournament_new": func() -> void:
			g.ui.rivals.single = null
			g.ui.show_page(TournamentScreen.new()),
		"rivals_tournament_halfway": func() -> void:
			g.ui.rivals.single = _tournament(1)
			g.ui.show_page(TournamentScreen.new()),
		"rivals_tournament_over": func() -> void:
			g.ui.rivals.single = _tournament(4)
			g.ui.show_page(TournamentScreen.new()),
		"rivals_leaderboard": func() -> void:
			var t := _tournament(1)
			t.begin_round(3.0, _rng())
			g.ui.open(LeaderboardSheet.new(g.ui.rivals.board(t, PackedInt32Array([4, 4, 3, 5])))),
		"rivals_leaderboard_final": func() -> void: g.ui.open(LeaderboardSheet.new(g.ui.rivals.board(_tournament(4)))),
		"rivals_tournament_card": func() -> void:
			g.start_hole()
			g.ui.handle_event(&"round_over", g.card(18, 18, 1, &"stroke"))
			g.ui.handle_event(&"leaderboard", g.ui.rivals.board(_tournament(4))),
		"rivals_tournament_card_hole": func() -> void:
			g.start_hole()
			var t := _tournament(1)
			t.begin_round(3.0, _rng())
			g.ui.handle_event(&"scorecard", g.card(18, 4, 1, &"stroke"))
			g.ui.handle_event(&"leaderboard", g.ui.rivals.board(t, PackedInt32Array([4, 4, 3, 5]))),
		"rivals_setup_with_rival": func() -> void:
			SetupScreen._friends = [RivalGolfer.player("", GolferNames.short(36), &"beginner", Kit.PLAYER_COLORS[2])]
			g.ui.show_page(SetupScreen.new("big"))
			SetupScreen._friends = [],
	}


static func _rng() -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = 3
	return r


static func _holes() -> Dictionary:
	return FieldScores.holes_by_id("w871993734")


static func _round(t: Tournament, over: int) -> void:
	var strokes := PackedInt32Array()
	for n in t.next_holes():
		strokes.append(t.holes[n][0])
	strokes[0] += over
	t.finish_round(strokes, _rng())


static func _tournament(rounds: int) -> Tournament:
	var e := RealEvents.find("masters")
	var t := Tournament.create(e, &"tour", 4, 18, _holes(), Season.make_ratings(e.field, _rng()))
	for i in rounds:
		_round(t, -1)
	return t


## A season with this many events behind it.
static func _season(g: UiGallery, events: int) -> Season:
	var s := Season.create(&"all", &"tour", 4, 18, _rng())
	for i in events:
		if i % 4 == 3 or not s.qualified():
			s.skip_event(_holes(), _rng())
		else:
			s.begin_event(_holes(), true)
			while s.tournament.state != Tournament.State.DONE:
				_round(s.tournament, 2 if i % 3 else -3)
			s.finish_event()
	g.ui.rivals.season = s
	return s
