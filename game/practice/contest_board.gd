class_name ContestBoard
extends UiScreen
## The result of a contest or a daily challenge, next to the best this phone has seen on that hole.

var _kind: StringName                  ## scorecard or round_over


func _init(kind: StringName) -> void:
	super()
	_kind = kind


func build() -> void:
	backing(Color(Kit.INK, 0.95))
	if _kind == &"scorecard":
		# One hole only, so there is no next hole to wait for.
		if ui.leads():
			send.call_deferred(&"next")
	else:
		# The book hears of the result just after the screen does.
		_fill.call_deferred()


func _fill() -> void:
	var card := ui.card
	# Closed again before it could show anything.
	if card.is_empty() or not is_inside_tree():
		return
	var daily := ui.config.mode == &"daily"
	var actions: Array = [Kit.button("Finish", back)]
	if ui.leads():
		actions.append(Kit.button("Play again", _again, "Primary"))
	var bar := Kit.row([Kit.grow(Kit.label(_daily_title(card) if daily else card.summary if card.summary != "" else PracticeMenu.MODES[ui.config.mode], "Title"))] + actions)
	var hole: Dictionary = card.holes[0]
	var under := Kit.label("%s, hole %d, par %d" % [ui.course_name, hole.number, hole.par], "Small")
	var results := Kit.column([], 12)
	var records := Kit.column([], 4)
	if daily:
		_show_daily(results, records, card, hole)
	else:
		_show_contest(results, records, card, hole)
	var sides := Kit.row([Kit.scroll(results), Kit.scroll(records)], 48)
	sides.get_child(1).size_flags_stretch_ratio = 0.6
	body.add_child(Kit.column([bar, under, Kit.fill(sides)], 16))


func back() -> void:
	if _kind == &"scorecard":
		return
	if ui.hosting:
		ui.show_page(LobbyScreen.new())
	else:
		ui.leave_round()


func _show_contest(results: Control, records: Control, card: Dictionary, hole: Dictionary) -> void:
	var units := ui.settings.units
	for row: Dictionary in card.rows:
		var p := PlayerInfo.new()
		p.name = row.name
		p.color = row.color
		var marks: Array = row.get("marks", [])
		var tries := ",  ".join(marks.map(func(m: float) -> String: return PracticePanel.mark_text(ui.config.mode, m, units).replace(" ", "\u00a0") if m >= 0.0 else "–"))
		results.add_child(PlayerRow.new(p, tries if marks.size() > 1 else "", [Kit.label(PracticePanel.mark_text(ui.config.mode, row.get("best_m", ContestRules.NO_MARK), units), "Stat")]))
	records.add_child(Kit.label("Best on this hole", "Heading"))
	var book := ui.practice_book
	var place := 1
	for m: Dictionary in book.marks(ui.config.mode, ui.config.course_id, hole.number):
		records.add_child(Kit.row([Kit.grow(_line("%d  %s" % [place, m.name], m)), _line(PracticePanel.mark_text(ui.config.mode, m.mark_m, units), m)]))
		place += 1
	if place == 1:
		records.add_child(Kit.label("Nothing here yet.", "Small"))


## Yellow for a mark made today.
func _line(text: String, m: Dictionary) -> Label:
	var l := Kit.label(text, "Body")
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if l.text.length() > 14 else TextServer.OVERRUN_NO_TRIMMING
	if m.day == DailyChallenge.today():
		l.add_theme_color_override("font_color", Kit.FLAG)
	return l


func _show_daily(results: Control, records: Control, card: Dictionary, hole: Dictionary) -> void:
	var row: Dictionary = card.rows[0]
	var best := ui.practice_book.best_on(ui.config.day, row.name)
	results.add_child(Kit.label("Your best today: %s" % PracticeMenu._score(best, hole.par) if best else "No score yet today. Hole out to set one.", "Heading", true))
	if best and row.total == best and row.get("picked_up", []).is_empty():
		results.add_child(Kit.label("That's the score to beat.", "Body", true))
	results.add_child(Kit.label("There's a new hole tomorrow. Friends with the same version of the game get this one too.", "Body", true))
	records.add_child(Kit.label(ui.config.day, "Small"))


func _daily_title(card: Dictionary) -> String:
	var row: Dictionary = card.rows[0]
	return "Picked up" if not row.get("picked_up", []).is_empty() else PracticeMenu._score(row.total, card.holes[0].par)


## Other phones' players come from the lobby, as when starting a round.
func _again() -> void:
	var list: Array = []
	if not ui.in_lobby:
		list = ui.players.values().map(func(p: PlayerInfo) -> Dictionary: return p.to_dict())
	send(&"start_round", { config = ui.config.to_dict(), players = list })
