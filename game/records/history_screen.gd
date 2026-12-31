class_name HistoryScreen
extends UiScreen
## Your rounds, averages, personal bests and achievements.

enum Tab { ROUNDS, STATS, BESTS, ACHIEVEMENTS }

const PAGE_SIZE := 30

var _tab: Tab
var _last := 0                         ## averages over this many rounds, 0 = all
var _shown := PAGE_SIZE
var _content := MarginContainer.new()


func _init(tab := Tab.ROUNDS) -> void:
	super()
	_tab = tab


func build() -> void:
	backing()
	var tabs := Kit.choice({ Tab.ROUNDS: "Rounds", Tab.STATS: "Averages", Tab.BESTS: "Bests", Tab.ACHIEVEMENTS: "Achievements" }, _tab, func(t: Tab) -> void:
		_tab = t
		_fill())
	page("Your scores", Kit.column([tabs, Kit.fill(_content)]), [Kit.button("Reset stats", func() -> void: ui.open(reset_question(ui, _fill)), "Quiet")])
	_fill()


## Asks, then empties everything this screen shows. done() is called afterwards.
static func reset_question(ui: GameUi, done := Callable()) -> ConfirmSheet:
	return ConfirmSheet.new("Reset your stats and achievements?", "This removes your rounds, averages, bests, handicap, achievements, and contest and daily challenge bests. A round you haven't finished won't count either. It can't be undone. Your swing setup, club distances, golfer, courses, season and settings stay.", "Reset", func() -> void:
		var records_saved := ui.records.reset()
		var saved := ui.practice_book.reset() and records_saved
		ui.notice("Your stats and achievements are reset." if saved else "The reset couldn't be saved. Free up space on the phone, then try again.")
		if done.is_valid():
			done.call())


func _fill() -> void:
	Kit.clear(_content)
	match _tab:
		Tab.ACHIEVEMENTS:
			_content.add_child(_achievements())
		_ when ui.records.rounds.is_empty():
			_content.add_child(Kit.label("Finish a round and it is kept here, with your averages, personal bests and a handicap.", "Body", true))
		Tab.ROUNDS:
			_content.add_child(_rounds())
		Tab.STATS:
			_content.add_child(_averages())
		Tab.BESTS:
			_content.add_child(_bests())


# --- Rounds ---

func _rounds() -> Control:
	var list := Kit.column([], 12)
	for r: RoundRecord in ui.records.rounds.slice(0, _shown):
		var row := r.my_row()
		var about := "%s  ·  %s, %s" % [ScoreWords.date(r.at), ScorecardSheet.format_name(r.card.format), Kit.plural(r.played().size(), "hole")]
		if r.card.rows.size() > 1:
			about += "  ·  " + r.card.summary
		var total := _right(Kit.label(str(row.total), "Stat"), 110)
		var to_par := _right(Kit.label(Kit.to_par(row.to_par), "Stat"), 110)
		to_par.add_theme_color_override("font_color", Kit.par_color(row.to_par))
		list.add_child(_entry(r.course_name, about, [total, to_par, Kit.button("See card", _open.bind(r))]))
	if ui.records.rounds.size() > _shown:
		list.add_child(Kit.button("Show older rounds", func() -> void:
			_shown += PAGE_SIZE
			_fill()))
	return Kit.scroll(list)


func _open(r: RoundRecord) -> void:
	ui.open(RoundSheet.new(r, _fill))


# --- Averages ---

func _averages() -> Control:
	var all := ui.records.rounds
	var rounds: Array[RoundRecord] = all.slice(0, _last) if _last else all
	var s := GolfStats.summary(rounds)
	var units := ui.settings.units

	var left := Kit.column([_handicap()])
	if all.size() > 5:
		left.add_child(Kit.choice({ 0: "All %d rounds" % all.size(), 5: "Last 5", 20: "Last 20" } if all.size() > 20 else { 0: "All %d rounds" % all.size(), 5: "Last 5" }, _last, func(n: int) -> void:
			_last = n
			_fill()))
	var values := PackedFloat32Array()
	for i in range(mini(rounds.size(), 20) - 1, -1, -1):
		var one: Array[RoundRecord] = [rounds[i]]
		var score := GolfStats.summary(one)
		if score.holes:
			values.append(score.to_par)
	if values.size() > 1:
		left.add_child(Kit.column([Kit.label("Score per 18 holes, last %d rounds" % values.size(), "Small"), ScoreChart.new(values)], 4))
	left.add_child(Kit.column([Kit.label("How your holes end, %s" % Kit.plural(s.holes, "hole"), "Small"), ScoreSplit.new(s)], 12))

	var tiles := GridContainer.new()
	tiles.columns = 2
	for t: Array in [
		["Score per 18", Kit.to_par(roundi(s.to_par)) if s.holes else "–"], ["Putts per 18", ScoreWords.number(s.putts)],
		["Fairways hit", ScoreWords.percent(s.fairways)], ["Greens in regulation", ScoreWords.percent(s.greens)],
		["Saved par, missed green", ScoreWords.percent(s.scrambles)], ["Saved par from sand", ScoreWords.percent(s.sand_saves)],
		["Three-putt holes", ScoreWords.percent(s.three_putts)], ["Penalties per 18", ScoreWords.number(s.penalties)],
		["Average drive", "–" if s.drive_m < 0.0 else Kit.distance(s.drive_m, units)], ["Rounds", str(s.rounds)],
	]:
		tiles.add_child(Kit.grow(Kit.panel(Kit.column([Kit.label(t[0], "Small", true), Kit.label(t[1], "Stat")], 0), "Row")))
	Kit.grow(tiles)
	return Kit.scroll(Kit.column([left, tiles], 48))


func _handicap() -> Control:
	var difficulty := ui.settings.player.difficulty
	var h := Handicap.of(ui.records.rounds, difficulty)
	var name: String = { &"easy": "Easy", &"normal": "Normal", &"pro": "Pro" }.get(difficulty, "Normal")
	var number := Kit.label(Handicap.text(h.value) if h.ready else "–", "Title")
	number.add_theme_color_override("font_color", Kit.INK)
	var plate := Pennant.with(number)
	plate.size_flags_vertical = SIZE_SHRINK_CENTER
	var about := "From your best recent rounds on %s. Not an official handicap." % name
	if not h.ready:
		about = "%d more %s of 18 holes on %s and you have one. Two rounds of 9 count as one." % [h.needed, "round" if h.needed == 1 else "rounds", name]
	return Kit.row([plate, Kit.grow(Kit.column([Kit.label("GyroGolf handicap", "Strong"), Kit.label(about, "Small", true)], 2))])


# --- Bests ---

func _bests() -> Control:
	var bests := GolfStats.bests(ui.records.rounds)
	var list := Kit.column([], 12)
	for key: String in ScoreWords.BESTS:
		if bests.has(key):
			var r := ui.records.round_by_id(bests[key].id)
			var value := _right(Kit.label(ScoreWords.best(key, bests[key].value, ui.settings.units), "Stat"), 200)
			list.add_child(_entry(ScoreWords.BESTS[key], "%s  ·  %s" % [r.course_name, ScoreWords.date(r.at)], [value, Kit.button("See card", _open.bind(r))]))
	return Kit.scroll(list)


# --- Achievements ---

func _achievements() -> Control:
	var list := Kit.column([], 12)
	var earned := ui.records.earned
	var ids := Achievements.ALL.keys()
	# Earned ones first, the newest on top.
	ids.sort_custom(func(a: String, b: String) -> bool:
		var ea: int = earned.get(a, 0)
		var eb: int = earned.get(b, 0)
		return ea > eb if ea != eb else Achievements.ALL.keys().find(a) < Achievements.ALL.keys().find(b))
	for id: String in ids:
		var have: bool = earned.has(id)
		var title := Kit.label(Achievements.ALL[id][0], "Strong", true)
		var words := Kit.column([title, Kit.label(Achievements.ALL[id][1], "Small", true)], 0)
		var row := Kit.row([Kit.grow(words)])
		if have:
			var tick := TextureRect.new()
			tick.texture = load("res://ui/icons/check.svg")
			tick.modulate = Kit.FLAG
			tick.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tick.custom_minimum_size = Vector2(64, 64)
			row.add_child(Kit.column([tick, Kit.label(ScoreWords.date(earned[id]), "Small")], 0))
		else:
			title.add_theme_color_override("font_color", Kit.MIST)
		list.add_child(Kit.panel(row, "Row"))
	var count := ids.filter(func(id: String) -> bool: return earned.has(id)).size()
	return Kit.column([Kit.label("%d of %d earned" % [count, ids.size()], "Body"), Kit.scroll(list)], 12)


# --- Pieces ---

func _entry(title: String, detail: String, extras: Array) -> Control:
	var words := Kit.column([Kit.grow(Kit.label(title, "Strong")), Kit.label(detail, "Small", true)], 0)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.get_child(0).text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return Kit.panel(Kit.row([Kit.grow(words)] + extras), "Row")


func _right(l: Label, width: float) -> Label:
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.size_flags_vertical = SIZE_SHRINK_CENTER
	l.custom_minimum_size.x = width
	return l
