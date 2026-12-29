class_name ScorecardSheet
extends UiScreen
## The card after each hole, the final result, or a look at it mid-round.

const NAME_WIDTH := 230.0

var _kind: StringName                  ## scorecard, round_over, or look
var _bar: HBoxContainer
var _under: Label


func _init(kind: StringName) -> void:
	super()
	_kind = kind


func build() -> void:
	backing(Color(Kit.INK, 0.95))
	var card := ui.card
	var action: Array = []
	if _kind == &"round_over":
		action = [Kit.button("Finish", _finish, "Primary")]
	elif _kind == &"scorecard" and ui.leads():
		action = [Kit.button("See the result" if card.finished else "Next hole", func() -> void: send(&"next"), "Primary")]
	elif _kind == &"scorecard":
		action = [Kit.label("The host starts the next hole")]
	if _kind == &"scorecard" and card.get("mulligan_for", "") in ui.players and ui.is_local(card.mulligan_for):
		var again := Kit.button("Take a mulligan", func() -> void: ui.open(ConfirmSheet.mulligan(self)))
		again.name = "Mulligan"
		action.push_front(again)
	var bar := Kit.row([Kit.grow(Kit.label(_title(card), "Title"))] + action)
	if _kind != &"look" and ui.replays.best:
		bar.add_child(Kit.button("Best shot", func() -> void: ui.open(ReplaySheet.new(&"best"))))
		bar.move_child(bar.get_child(-1), 1)
	if _kind == &"round_over":
		bar.add_child(Kit.button("Share", func() -> void: ui.records.share_card(card)))
		bar.move_child(bar.get_child(-1), 1)
	if _kind == &"look":
		bar.add_child(Kit.button("", back, "Quiet", "close"))
		bar.move_child(bar.get_child(-1), 0)
	var under := Kit.label("%s, %s%s" % [ui.course_name, Kit.FORMATS.get(StringName(card.format), ""), "" if card.summary == "" or _kind == &"round_over" else ". " + card.summary], "Small")
	_bar = bar
	_under = under
	body.add_child(Kit.column([bar, under, Kit.scroll(table(card))], 16))


func handle_event(name: StringName, data: Dictionary) -> void:
	# A mulligan opens the hole again.
	if name in [&"outcome", &"turn"] and _kind == &"scorecard":
		ui.close(self)
	# In a tournament round the field's scores follow each card.
	if name != &"leaderboard" or _kind == &"look":
		return
	_bar.add_child(Kit.button("Leaderboard", func() -> void: ui.open(LeaderboardSheet.new(data))))
	_bar.move_child(_bar.get_child(-1), 1)
	var me := RivalParts.mine(data)
	_under.text = "%s. %s" % [data.title, data.summary if data.summary else "You're %s at %s." % [Tournament.place_text(me), Kit.to_par(me.to_par)]]


func back() -> void:
	if _kind == &"look":
		super()
	elif _kind == &"round_over":
		_finish()
	else:
		ui.open(PauseSheet.new())


## A host goes back to the lobby: leaving would close the result on everyone else's phone, and
## from there the same group can play again.
func _finish() -> void:
	if ui.hosting:
		ui.show_page(LobbyScreen.new())
	else:
		var event := ui.config.event
		ui.leave_round()
		if event != "":
			ui.show_page(SeasonScreen.new() if event.begins_with("season") else TournamentScreen.new())


func _title(card: Dictionary) -> String:
	return result(card) if _kind == &"round_over" else "Scorecard"


## A saved card may come from a newer version, with formats this one doesn't know.
static func format_name(format: StringName) -> String:
	return Kit.FORMATS.get(format, "Round")


## How it ended, in a few words.
static func result(card: Dictionary) -> String:
	if card.rows.size() == 1:
		var row: Dictionary = card.rows[0]
		return "%d strokes, %s" % [row.total, "level par" if row.to_par == 0 else "%d %s par" % [absi(row.to_par), "under" if row.to_par < 0 else "over"]]
	if card.summary != "":
		return card.summary
	for row: Dictionary in card.rows:
		if row.id == card.leader:
			return "%s wins" % row.name
	return "All square"


## The whole card, also for saved rounds and for the picture to share.
static func table(card: Dictionary) -> Control:
	var points: bool = StringName(card.format) in [&"match", &"skins", &"stableford"]
	var grid := GridContainer.new()
	var spans := _spans(card.holes)
	grid.columns = 1 + card.holes.size() + (spans.size() if spans.size() > 1 else 0) + 2 + int(points)
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 8)

	_name_cell(grid, "Hole", Kit.MIST)
	_line(grid, card.holes, spans, func(h: Dictionary) -> Control: return ScoreCell.new(str(h.number), Kit.MIST), func(_part: Array) -> String: return "")
	_heads(grid, ["Total", "+/-"] + (["Points"] if points else []))
	_name_cell(grid, "Par", Kit.MIST)
	_line(grid, card.holes, spans, func(h: Dictionary) -> Control: return ScoreCell.new(str(h.par), Kit.MIST), func(part: Array) -> String: return str(_sum(part, func(h: Dictionary) -> int: return h.par)))
	_heads(grid, [str(_sum(card.holes, func(h: Dictionary) -> int: return h.par)), ""] + ([""] if points else []))
	for row: Dictionary in card.rows:
		_name_cell(grid, row.name, row.color)
		_line(grid, card.holes, spans, func(h: Dictionary) -> Control:
			var strokes: int = row.scores.get(h.number, 0)
			var up: bool = h.number in row.get("picked_up", [])
			return ScoreCell.new("–" if up else str(strokes) if strokes else "", Kit.CHALK, strokes - h.par if strokes and not up else 0, 44.0, h.get("winner", "") == row.id),
			func(part: Array) -> String: return str(_sum(part, func(h: Dictionary) -> int: return row.scores.get(h.number, 0))))
		grid.add_child(ScoreCell.new(str(row.total), Kit.CHALK, 0, 84.0))
		grid.add_child(ScoreCell.new(Kit.to_par(row.to_par), Kit.par_color(row.to_par), 0, 84.0))
		if points:
			grid.add_child(ScoreCell.new(str(row.points), Kit.FLAG, 0, 124.0))
		if StringName(card.format) == &"best_ball" and row.get("members", []).size() > 1:
			for m: Dictionary in row.members:
				_member_line(grid, card.holes, spans, m)
	return grid


## One player's own scores, quieter, under their team.
static func _member_line(grid: GridContainer, holes: Array, spans: Array, m: Dictionary) -> void:
	_name_cell(grid, "  " + m.name, Kit.MIST)
	_line(grid, holes, spans, func(h: Dictionary) -> Control:
		var strokes: int = m.scores.get(h.number, 0)
		return ScoreCell.new("–" if h.number in m.picked_up else str(strokes) if strokes else "", Kit.MIST),
		func(_part: Array) -> String: return " ")
	_heads(grid, ["", ""])


## Nines, so a long card gets subtotals.
static func _spans(holes: Array) -> Array:
	return [holes.slice(0, 9), holes.slice(9)] if holes.size() > 9 else [holes]


static func _line(grid: GridContainer, _holes: Array, spans: Array, cell: Callable, subtotal: Callable) -> void:
	for i in spans.size():
		for h: Dictionary in spans[i]:
			grid.add_child(Kit.grow(cell.call(h)))
		if spans.size() > 1:
			var text: String = subtotal.call(spans[i])
			grid.add_child(ScoreCell.new(text if text != "" else ["Out", "In"][i], Kit.MIST, 0, 60.0))


static func _heads(grid: GridContainer, texts: Array) -> void:
	for i in texts.size():
		grid.add_child(ScoreCell.new(texts[i], Kit.MIST, 0, 124.0 if i == 2 else 84.0))


static func _name_cell(grid: GridContainer, text: String, color: Color) -> void:
	var l := Kit.label(text, "Strong")
	l.add_theme_color_override("font_color", color)
	l.custom_minimum_size = Vector2(NAME_WIDTH, 0)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_FILL
	grid.add_child(l)


static func _sum(items: Array, value: Callable) -> int:
	var n := 0
	for i: Variant in items:
		n += value.call(i)
	return n
