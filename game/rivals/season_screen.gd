class_name SeasonScreen
extends UiScreen
## A season of real events: what is next, and the calendar or the points table under it.

var _choices := { scope = &"big", level = &"tour", rounds = 2, holes = 9 }
var _season := {}
var _table: StringName = &"calendar"
var _page := MarginContainer.new()
var _content: VBoxContainer
var _side: VBoxContainer
var _list: VBoxContainer
var _scroll: ScrollContainer


func build() -> void:
	backing()
	page("Season", _page, [Kit.button("Single tournament", func() -> void: ui.show_page(TournamentScreen.new()))])
	ui.rivals.ask(&"show")


func back() -> void:
	ui.show_page(HomeScreen.new())


func handle_event(name: StringName, data: Dictionary) -> void:
	if name != &"rivals":
		return
	_season = data.season
	Kit.clear(_page)
	_content = Kit.column()
	_side = Kit.column([], 12)
	if _season.is_empty():
		_page.add_child(Kit.scroll(Kit.column([_content, _side], 48)))
		_show_setup()
	else:
		_page.add_child(Kit.column([_content, Kit.fill(_side)], 32))
		_show_next()
		_show_side()


func _show_setup() -> void:
	var scopes := {}
	for scope: StringName in RealEvents.SCOPES:
		scopes[scope] = "%s (%d)" % [RealEvents.SCOPES[scope][0], RealEvents.list(scope).size()]
	_content.add_child(Kit.setting("Calendar", Kit.choice(scopes, _choices.scope, func(v: StringName) -> void: _choices.scope = v)))
	for setting: Control in RivalParts.length_settings(_choices):
		_content.add_child(setting)
	var start := Kit.button("Start the %d season" % RealEvents.YEAR, func() -> void: ui.rivals.ask(&"new_season", _choices), "Primary")
	start.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_side.add_child(start)
	_side.add_child(Kit.label("How it works", "Heading"))
	_side.add_child(Kit.label("Play the real calendar in order, on the real courses, against 155 computer golfers. Good finishes earn points. The best 70 reach the playoffs, 50 the second event and 30 the final, and whoever wins the final is the champion. A season of majors goes to the most points.", "Body", true))
	_side.add_child(Kit.label(RivalParts.DISCLAIMER, "Small", true))


func _show_next() -> void:
	if _season.over:
		var won: bool = _season.champion == Tournament.YOU
		_content.add_child(Kit.label("You're the %d champion!" % _season.year if won else "%s is the %d champion" % [GolferNames.of(_season.champion), _season.year], "Heading", true))
		_content.add_child(Kit.label(_standing(), "Body", true))
		_action("Start a new season", func() -> void: ui.rivals.ask(&"end_season"), "Primary")
		return
	var e: Dictionary = _season.events[_season.index]
	var board: Dictionary = _season.board
	var kind: String = RealEvents.KIND_NAMES[e.kind]
	_content.add_child(Kit.label("%s%s%s" % [e.dates, "  ·  " + kind if kind else "", "  ·  On right now" if e.on_now else ""], "Small", true))
	_content.add_child(Kit.label(e.name, "Heading", true))
	_content.add_child(Kit.label(RivalParts.course_name(ui, e.course_id), "Body", true))
	if board:
		_content.add_child(Kit.label(RivalParts.status(board), "Body", true))
		_add(RivalParts.play_button(ui, board))
		_action("Leaderboard", func() -> void: ui.open(LeaderboardSheet.new(board)))
		_add(RivalParts.withdraw_button(ui, board))
	elif _season.qualified:
		_content.add_child(Kit.label(_standing(), "Body", true))
		_action("Play", func() -> void: ui.rivals.ask(&"play_event", { season = true }), "Primary")
		_action("Skip this one", func() -> void: ui.rivals.ask(&"skip_event"), "Quiet")
	else:
		_content.add_child(Kit.label("%s The best %d play here, so your season is over." % [_standing(), e.field], "Body", true))
		_action("See how it ends", func() -> void: ui.rivals.ask(&"skip_event"), "Primary")
	_action("End this season", func() -> void: ui.open(ConfirmSheet.new("End this season?", "Its results and points are deleted.", "End season", func() -> void: ui.rivals.ask(&"end_season"))), "Quiet")


func _action(text: String, action: Callable, kind := "") -> void:
	_add(Kit.button(text, action, kind))


func _add(b: Button) -> void:
	b.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_content.add_child(b)


func _standing() -> String:
	for row: Dictionary in _season.standings:
		if row.you:
			return "You haven't any points yet." if row.points == 0.0 else "You're %s with %d points." % [Tournament.ordinal(row.position), roundi(row.points)]
	return ""


func _show_side() -> void:
	_side.add_child(Kit.choice({ &"calendar": "Calendar", &"points": "Points" }, _table, func(v: StringName) -> void:
		_table = v
		_fill_list()))
	_list = Kit.column([], 4)
	_scroll = Kit.scroll(_list)
	_side.add_child(_scroll)
	_fill_list()


func _fill_list() -> void:
	Kit.clear(_list)
	if _table == &"points":
		for row: Dictionary in _season.standings:
			_list.add_child(RivalParts.table_row([RivalParts.cell(str(row.position), 90, Kit.MIST), RivalParts.trimmed(row.name, "Strong"), RivalParts.cell(str(roundi(row.points)), 140)], row.you))
			if row.you:
				_show_line(_list.get_child(-1))
		return
	for i: int in _season.events.size():
		var e: Dictionary = _season.events[i]
		var words := Kit.column([RivalParts.trimmed(e.name, "Strong"), RivalParts.trimmed(_about(e), "Small")], 0)
		var mark := ""
		if e.has("result") and e.result.position > 0:
			mark = RivalParts.place(e.result)
		_list.add_child(RivalParts.table_row([Kit.grow(words), RivalParts.cell(mark, 110)], i == _season.index))
		if i == mini(_season.index, _season.events.size() - 1):
			_show_line(_list.get_child(-1))


## Scrolls to the player's own line or the next event, once the list has its size.
func _show_line(line: Control) -> void:
	for i in 2:
		await get_tree().process_frame
	if is_instance_valid(line) and line.is_inside_tree() and is_instance_valid(_scroll):
		_scroll.scroll_vertical = maxi(0, int(line.position.y - _scroll.size.y * 0.4))


func _about(e: Dictionary) -> String:
	if e.has("result"):
		return "%s  ·  Won by %s" % [e.dates, "you" if e.result.winner == Tournament.YOU else e.result.winner_name]
	return "%s  ·  %s" % [e.dates, RivalParts.course_name(ui, e.course_id)]
