class_name CoachScreen
extends UiScreen
## The swing coach: what to work on, how far each club goes, and the last swing in 3D.
## Opened as a sheet, from the home screen or the pause menu. Asks App for the `coach` event.

const TABS := { &"advice": "What to work on", &"distances": "Club distances", &"replay": "Last swing" }

var tab: StringName = &"advice"

var _report := {}
var _content := MarginContainer.new()


func build() -> void:
	backing()
	page("Swing coach", _content)
	# On the course the coach is about whoever's turn it is.
	var play := ui.page() as PlayScreen
	send(&"coach", { player = play.turn.player_name if play and play.turn and ui.is_local(play.turn.player_id) else ui.settings.player.name })


func handle_event(name: StringName, data: Dictionary) -> void:
	if name == &"coach":
		_report = data
		_fill()
	elif name == &"calibration" and data.finished and not _report.is_empty():
		send(&"coach", { player = _report.name })


func _show_tab(value: StringName) -> void:
	tab = value
	_fill()


func _fill() -> void:
	Kit.clear(_content)
	var tabs := Kit.choice(TABS, tab, _show_tab)
	var top := Kit.row([tabs])
	if _report.names.any(func(name: String) -> bool: return name != _report.name):
		top.add_child(Kit.button(_report.name, _next_person, "Hud", "right"))
	var inside: Control
	match tab:
		&"advice": inside = Kit.scroll(Kit.row([_advice("Full swings", _report.full), _advice("Putting", _report.putts)], 32))
		&"distances": inside = _distances()
		&"replay": inside = _replay()
	_content.add_child(Kit.column([top, Kit.fill(inside)]))


func _next_person() -> void:
	var names: Array = _report.names
	send(&"coach", { player = names[(names.find(_report.name) + 1) % names.size()] })


func _advice(about: String, advice: Dictionary) -> Control:
	var lines := Kit.column([Kit.label(about, "Small"), Kit.label(advice.title, "Heading", true)], 12)
	if advice.state == &"fault":
		lines.get_child(1).add_theme_color_override("font_color", Kit.FLAG)
	lines.add_child(Kit.label(advice.seen, "Body", true))
	if advice.state == &"steady":
		lines.add_child(Kit.label(advice.tip, "Body", true))
	elif advice.tip != "":
		lines.add_child(HSeparator.new())
		lines.add_child(Kit.label("Try this", "Small"))
		lines.add_child(Kit.label(advice.tip, "Strong", true))
	if advice.state == &"set_up" and not ui.page() is PlayScreen:
		lines.add_child(Kit.button("Set up your swing", func() -> void: ui.open(CalibrationSheet.new()), "Primary"))
	return Kit.grow(Kit.panel(lines, "Row"))


func _distances() -> Control:
	var clubs: Array = _report.clubs
	if clubs.is_empty():
		return _empty("No full swings yet", "Every full swing you make adds to your distance with that club. Setting up your swing again starts these afresh.")
	var units := ui.settings.units
	var table := GridContainer.new()
	table.columns = 5
	table.add_theme_constant_override("h_separation", 24)
	table.add_theme_constant_override("v_separation", 4)
	for title: String in ["Club", "Carry", "Total", "Carry range", "Swings"]:
		table.add_child(Kit.grow(Kit.label(title, "Small")))
	for d: Dictionary in clubs:
		var range := "%s to %s" % [Kit.distance(d.shortest_m, units).get_slice(" ", 0), Kit.distance(d.longest_m, units)] if d.count > 1 else "-"
		var cells := [Clubs.display_name(d.club), Kit.distance(d.carry_m, units), Kit.distance(d.total_m, units), range, str(d.count)]
		for text: String in cells:
			table.add_child(Kit.grow(Kit.label(text, "Cell")))
	var note := "Averages of your last %d full swings with each club, as if every shot was on a calm day from a level fairway. " % SwingBook.PER_CLUB
	note += "The caddie uses them to pick your club." if _report.caddie else "The caddie uses them after %d full swings." % SwingBook.ENOUGH
	return Kit.column([Kit.label(note, "Small", true), Kit.scroll(table)])


func _replay() -> Control:
	if _report.last.is_empty():
		return _empty("No swing to show yet", "Play a shot, then come back to see your swing from every side.")
	var swing: SwingRecord = SwingRecord.new().from_dict(_report.last.swing)
	var path: SwingPath = SwingPath.new().from_dict(_report.last.path)
	var best: SwingRecord = null
	var best_path: SwingPath = null
	if not _report.best.is_empty():
		best = SwingRecord.new().from_dict(_report.best.swing)
		best_path = SwingPath.new().from_dict(_report.best.path)
	var view := ReplayView.new()
	var golfer: GolferLook = GolferLook.new().from_dict(_report.look)
	view.ready.connect(func() -> void:
		view.replay.dress(golfer, _report.color)
		view.replay.show_swings(swing, path, best_path, _report.left_handed, best.back_angle_deg if best else 0.0)
		view.look(ReplayView.FRONT))
	var angles := Kit.choice({ ReplayView.FRONT: "Front", ReplayView.BEHIND: "Behind" }, ReplayView.FRONT, view.look)
	var slow := Kit.button("Slow motion", func() -> void: pass, "Choice")
	slow.toggle_mode = true
	slow.button_pressed = true
	slow.toggled.connect(func(on: bool) -> void: view.replay.slow = on)
	angles.add_child(slow)
	var note := Kit.label("The path shown is approximate.", "Small")
	note.position = Vector2(24, 12)
	view.add_child(note)

	var table := GridContainer.new()
	table.columns = 3 if best else 2
	table.add_child(Kit.grow(Kit.label("", "Small")))
	table.add_child(_key("This swing", SwingReplay.NOW))
	if best:
		table.add_child(_key("Your best", SwingReplay.BEST))
	for row: Array in _figures(swing, best):
		table.add_child(Kit.grow(Kit.label(row[0], "Small")))
		for i in range(1, row.size()):
			table.add_child(Kit.label(row[i], "Cell"))
	var side := Kit.column([Kit.label(Clubs.display_name(swing.club), "Heading"), table], 12)
	if not best:
		side.add_child(Kit.label("This is your best one of this kind so far.", "Small", true))
	side.add_child(Kit.gap())
	side.add_child(angles)
	side.custom_minimum_size.x = 660
	return Kit.row([Kit.fill(view), side], 32)


func _figures(swing: SwingRecord, best: SwingRecord) -> Array:
	var rows := []
	var add := func(name: String, read: Callable) -> void:
		rows.append([name, read.call(swing)] + ([read.call(best)] if best else []))
	add.call("Power", func(s: SwingRecord) -> String: return "%d%%" % roundi(s.power * 100.0))
	add.call("Face", func(s: SwingRecord) -> String: return _side(s.face_deg, "open", "closed"))
	if swing.kind != &"putt":
		add.call("Path", func(s: SwingRecord) -> String: return _side(s.path_deg, "out", "in"))
	add.call("Rhythm", func(s: SwingRecord) -> String: return "%.1f : 1" % s.tempo)
	add.call("Backswing", func(s: SwingRecord) -> String: return "%d°" % roundi(s.back_angle_deg))
	return rows


func _side(deg: float, plus: String, minus: String) -> String:
	return "Square" if absf(deg) < 0.5 else "%.1f° %s" % [absf(deg), plus if deg > 0.0 else minus]


func _key(text: String, color: Color) -> Label:
	var l := Kit.label(text, "Small")
	l.add_theme_color_override("font_color", color)
	return l


func _empty(title: String, text: String) -> Control:
	return Kit.column([Kit.label(title, "Heading"), Kit.label(text, "Body", true)], 12)
