class_name ScorecardSheet
extends UiScreen
## The card after each hole, the final result, or a look at it mid-round.

const NAME_WIDTH := 200.0

var _kind: StringName                  ## scorecard, round_over, or look
var _actions: HFlowContainer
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
	if _kind != &"look" and ui.replays.best:
		action.push_front(Kit.button("Best shot", func() -> void: ui.open(ReplaySheet.new(&"best"))))
	if _kind == &"round_over":
		action.push_front(Kit.button("Share", func() -> void: ui.records.share_card(card)))
	var bar := Kit.row([Kit.title(_title(card))])
	if _kind == &"look":
		bar.add_child(Kit.button("", back, "Quiet", "close"))
		bar.move_child(bar.get_child(-1), 0)
	var under := Kit.label("%s, %s%s" % [ui.course_name, Kit.FORMATS.get(StringName(card.format), ""), "" if card.summary == "" or _kind == &"round_over" else ". " + card.summary], "Small", true)
	_actions = Kit.actions(action)
	_under = under
	body.add_child(Kit.column([bar, under, Kit.scroll(upright_table(card)), _actions], 16))


func handle_event(name: StringName, data: Dictionary) -> void:
	# A mulligan opens the hole again.
	if name in [&"outcome", &"turn"] and _kind == &"scorecard":
		ui.close(self)
	# In a tournament round the field's scores follow each card.
	if name != &"leaderboard" or _kind == &"look":
		return
	_actions.add_child(Kit.grow(Kit.button("Leaderboard", func() -> void: ui.open(LeaderboardSheet.new(data)))))
	_actions.move_child(_actions.get_child(-1), 0)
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


## The card on the upright phone: how everyone stands, then nine holes at a time.
static func upright_table(card: Dictionary) -> Control:
	var points := _has_points(card)
	var totals := _grid(3 + int(points))
	_name_cell(totals, "", Kit.MIST)
	_heads(totals, ["Total", "+/-"] + (["Points"] if points else []))
	for row: Dictionary in card.rows:
		_name_cell(totals, row.name, row.color)
		_totals(totals, row, points)
	Kit.grow(totals.get_child(0))
	var parts: Array = [totals]
	var spans := _spans(card.holes)
	for i in spans.size():
		var nine := _grid(1 + spans[i].size() + int(spans.size() > 1))
		_lines(nine, card, [spans[i]], ["Out", "In"][i] if spans.size() > 1 else "")
		parts.append(nine)
	return Kit.column(parts, 40)


## The whole card side by side, for the picture to share.
static func table(card: Dictionary) -> Control:
	var points := _has_points(card)
	var spans := _spans(card.holes)
	var grid := _grid(1 + card.holes.size() + (spans.size() if spans.size() > 1 else 0) + 2 + int(points))

	_lines(grid, card, spans, "", func(row: Variant) -> void:
		if row is Dictionary:
			_totals(grid, row, points)
		else:
			_heads(grid, (["Total", "+/-"] if row == "Hole" else [str(_par(card.holes)), ""] if row == "Par" else ["", ""]) + (["Points" if row == "Hole" else ""] if points else [])))
	return grid


static func _has_points(card: Dictionary) -> bool:
	return StringName(card.format) in [&"match", &"skins", &"stableford"]


static func _grid(columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 8)
	return grid


## The hole numbers, the pars, and everyone's scores. `half`: what to call the subtotal of a lone nine.
## after_line(what) adds to the end of each: "Hole", "Par", a row of the card, or null for a team member.
static func _lines(grid: GridContainer, card: Dictionary, spans: Array, half := "", after_line := Callable()) -> void:
	var line := func(name: String, color: Color, what: Variant, cell: Callable, subtotal: Callable) -> void:
		_name_cell(grid, name, color)
		for i in spans.size():
			for h: Dictionary in spans[i]:
				grid.add_child(Kit.grow(cell.call(h)))
			if spans.size() > 1 or half != "":
				grid.add_child(ScoreCell.new(subtotal.call(spans[i], i), Kit.MIST, 0, 60.0))
		if after_line.is_valid():
			after_line.call(what)
	line.call("Hole", Kit.MIST, "Hole", func(h: Dictionary) -> Control: return ScoreCell.new(str(h.number), Kit.MIST), func(_part: Array, i: int) -> String: return half if half != "" else ["Out", "In"][i])
	line.call("Par", Kit.MIST, "Par", func(h: Dictionary) -> Control: return ScoreCell.new(str(h.par), Kit.MIST), func(part: Array, _i: int) -> String: return str(_par(part)))
	for row: Dictionary in card.rows:
		line.call(row.name, row.color, row, func(h: Dictionary) -> Control:
			var strokes: int = row.scores.get(h.number, 0)
			var up: bool = h.number in row.get("picked_up", [])
			return ScoreCell.new("–" if up else str(strokes) if strokes else "", Kit.CHALK, strokes - h.par if strokes and not up else 0, 44.0, h.get("winner", "") == row.id),
			func(part: Array, _i: int) -> String:
				var strokes := _sum(part, func(h: Dictionary) -> int: return row.scores.get(h.number, 0))
				return str(strokes) if strokes else "")
		# Each player's own scores, quieter, under their team.
		if StringName(card.format) == &"best_ball" and row.get("members", []).size() > 1:
			for m: Dictionary in row.members:
				line.call("  " + m.name, Kit.MIST, null, func(h: Dictionary) -> Control:
					var strokes: int = m.scores.get(h.number, 0)
					return ScoreCell.new("–" if h.number in m.picked_up else str(strokes) if strokes else "", Kit.MIST),
					func(_part: Array, _i: int) -> String: return "")


static func _totals(grid: GridContainer, row: Dictionary, points: bool) -> void:
	grid.add_child(ScoreCell.new(str(row.total), Kit.CHALK, 0, 84.0))
	grid.add_child(ScoreCell.new(Kit.to_par(row.to_par), Kit.par_color(row.to_par), 0, 84.0))
	if points:
		grid.add_child(ScoreCell.new(str(row.points), Kit.FLAG, 0, 124.0))


static func _par(holes: Array) -> int:
	return _sum(holes, func(h: Dictionary) -> int: return h.par)


## Nines, so a long card gets subtotals.
static func _spans(holes: Array) -> Array:
	return [holes.slice(0, 9), holes.slice(9)] if holes.size() > 9 else [holes]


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
