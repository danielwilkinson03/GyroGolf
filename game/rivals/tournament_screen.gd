class_name TournamentScreen
extends UiScreen
## One tournament at a time: a real event, or any course on this phone.

var _choices := { key = "", course_id = "", level = &"tour", rounds = 2, holes = 9 }
var _picked := ""                      ## name of the chosen event or course
var _content := Kit.column()
var _side := Kit.column([], 12)


func build() -> void:
	backing()
	page("Tournament", Kit.row([Kit.scroll(_content), Kit.scroll(_side)], 48))
	send(&"show_rivals")


func back() -> void:
	ui.show_page(HomeScreen.new())


func handle_event(name: StringName, data: Dictionary) -> void:
	if name != &"rivals":
		return
	Kit.clear(_content)
	Kit.clear(_side)
	if data.single.is_empty():
		_show_setup()
	else:
		_show_tournament(data.single)


func _show_setup() -> void:
	if _picked == "":
		var first := RealEvents.find("masters")
		_choices.key = first.key
		_picked = first.name
	_content.add_child(Kit.label(_picked, "Heading", true))
	for setting: Control in RivalParts.length_settings(_choices):
		_content.add_child(setting)
	var start := Kit.button("Start", _start, "Primary")
	start.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_content.add_child(start)
	_content.add_child(Kit.label(RivalParts.DISCLAIMER, "Small", true))
	_side.add_child(Kit.label("Real events", "Heading"))
	for e in RealEvents.list():
		_side.add_child(_option(e.name, RivalParts.course_name(ui, e.course_id), _pick.bind(e.key, e.course_id, e.name)))
	_side.add_child(Kit.label("Any course", "Heading"))
	for c: Dictionary in ui.courses:
		_side.add_child(_option(c.name, c.place, _pick.bind("", c.id, c.name)))


func _option(title: String, detail: String, action: Callable) -> Button:
	var b := Kit.button(title if detail == "" else title + "\n" + detail, action, "Choice")
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return b


func _pick(key: String, course_id: String, name: String) -> void:
	_choices.key = key
	_choices.course_id = course_id
	_picked = name
	(_content.get_child(0) as Label).text = name


func _start() -> void:
	var args := _choices.duplicate()
	args.name = _picked
	send(&"new_tournament", args)
	send(&"play_event", { season = false })


func _show_tournament(board: Dictionary) -> void:
	_content.add_child(Kit.label(board.title, "Heading", true))
	_content.add_child(Kit.label(RivalParts.status(board), "Body", true))
	if board.done:
		_content.add_child(Kit.button("Play another", func() -> void: send(&"end_tournament"), "Primary"))
	else:
		_content.add_child(Kit.button("Play off" if board.playoff else "Play round %d" % board.round, func() -> void: send(&"play_event", { season = false }), "Primary"))
		_content.add_child(Kit.button("Withdraw", func() -> void: ui.open(ConfirmSheet.new("Withdraw?", "The others finish without you.", "Withdraw", func() -> void: send(&"withdraw", { season = false }))), "Quiet"))
	for b: Node in _content.get_children():
		if b is Button:
			b.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_side.add_child(Kit.button("Full leaderboard", func() -> void: ui.open(LeaderboardSheet.new(board))))
	for row: Dictionary in board.rows.slice(0, 10):
		_side.add_child(RivalParts.table_row([RivalParts.cell(RivalParts.place(row), 90, Kit.MIST), RivalParts.trimmed(row.name, "Strong"), RivalParts.cell(Kit.to_par(row.to_par), 100, Kit.par_color(row.to_par))], row.you))
