class_name LeaderboardSheet
extends UiScreen
## The whole field, best first, with the player's own line kept in sight above the list.

var _board: Dictionary


func _init(board: Dictionary) -> void:
	super()
	_board = board


func build() -> void:
	backing(Color(Kit.INK, 0.95))
	var top := Kit.column([], 8)
	var about: String = _board.summary
	if not _board.done and not _board.playoff:
		about = "Round %d of %d%s" % [_board.round, _board.rounds, ". The best %d and ties make the cut" % _board.cut if _board.cut else ""]
	top.add_child(Kit.label(about, "Body", true))
	top.add_child(RivalParts.table_row([RivalParts.cell("", 110), RivalParts.trimmed("", "Small"), _head("Total"), _head("Round"), _head("Thru")], false))
	var me := RivalParts.mine(_board)
	if me:
		top.add_child(_line(me))
	var list := Kit.column([], 0)
	for row: Dictionary in _board.rows:
		list.add_child(_line(row))
	# The list keeps this much free for its scroll bar.
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_child(top)
	page(_board.title, Kit.column([margin, Kit.scroll(list)], 8))


func _head(text: String) -> Label:
	var l := RivalParts.cell(text, 104, Kit.MIST)
	l.theme_type_variation = "Small"
	return l


func _line(row: Dictionary) -> Control:
	var today := "" if row.cut or row.thru < 0 else Kit.to_par(row.today)
	var length: int = _board.length
	var thru: String = "" if row.cut or row.thru < 0 else "F" if row.thru >= length else str(row.thru)
	var name_label := RivalParts.trimmed(row.name, "Strong")
	if row.cut:
		name_label.add_theme_color_override("font_color", Kit.MIST)
	return RivalParts.table_row([RivalParts.cell(RivalParts.place(row), 110, Kit.MIST), name_label,
		RivalParts.cell(Kit.to_par(row.to_par), 104, Kit.par_color(row.to_par)), RivalParts.cell(today, 104, Kit.MIST), RivalParts.cell(thru, 104, Kit.MIST)], row.you)
