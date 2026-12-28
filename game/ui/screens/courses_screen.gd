class_name CoursesScreen
extends UiScreen
## Courses on this phone, and searching for real ones to add. Tapping a course sets up a round there.

var _query := LineEdit.new()
var _list := Kit.column([], 12)
var _status := Kit.label("", "Body", true)
var _bar := ProgressBar.new()
var _cancel := Kit.button("Cancel", func() -> void: send(&"cancel_import"))
var _progress: Control
var _results: Array = []
var _importing := false
var _searching := false


func build() -> void:
	backing()
	_query.placeholder_text = "Course name or town"
	_query.custom_minimum_size.y = Kit.TAP
	_query.text_submitted.connect(func(_t: String) -> void: _search())
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.custom_minimum_size.y = 14
	_bar.show_percentage = false
	_progress = Kit.row([Kit.grow(Kit.column([_status, _bar], 10)), _cancel])
	_progress.visible = false
	page("Choose a course", Kit.column([
		Kit.row([Kit.grow(_query), Kit.button("Search", _search, "", "search")]), _progress, Kit.scroll(_list)]))
	_show_list()


func back() -> void:
	ui.show_page(LobbyScreen.new() if ui.in_lobby else HomeScreen.new())


func closed() -> void:
	if _importing:
		send(&"cancel_import")


func handle_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"courses":
			_show_list()
		&"search_results":
			_searching = false
			_results = data.results if data.ok else []
			_say("" if data.ok and _results.size() else data.error if not data.ok else "No courses found. Try the town, or fewer words.")
			_show_list()
		&"import_progress":
			_say(data.text, data.fraction)
		&"import_done":
			_importing = false
			if data.ok:
				_say("")
				ui.show_page.call_deferred(SetupScreen.new(data.id))
			else:
				_say(data.error)
				_show_list()


func _search() -> void:
	if _query.text.strip_edges() == "" or _importing or _searching:
		return
	_query.release_focus()
	_searching = true
	_say("Searching…")
	send(&"search_courses", { text = _query.text.strip_edges() })


func _say(text: String, fraction := -1.0) -> void:
	_progress.visible = text != ""
	_status.text = text
	_bar.visible = fraction >= 0.0
	_bar.value = fraction
	_cancel.visible = _importing


func _show_list() -> void:
	Kit.clear(_list)
	if not _results.is_empty():
		_list.add_child(Kit.label("Found", "Heading"))
		for hit: Dictionary in _results:
			var add := Kit.button("Add", _import.bind(hit), "", "plus")
			add.disabled = _importing
			_list.add_child(_entry(hit.name, hit.place, [add]))
		_list.add_child(Kit.label("On this phone", "Heading"))
	for c: Dictionary in ui.courses:
		var about := "%s, par %d" % [Kit.plural(c.holes, "hole"), c.par]
		var buttons: Array = [Kit.button("Play here", func() -> void: ui.show_page(SetupScreen.new(c.id)))]
		if not c.builtin:
			buttons.push_front(Kit.button("", _remove.bind(c), "Quiet", "trash"))
		_list.add_child(_entry(c.name, "%s  ·  %s" % [c.place, about] if c.place != "" else about, buttons))


func _entry(title: String, detail: String, buttons: Array) -> Control:
	var words := Kit.column([Kit.label(title, "Strong"), Kit.label(detail, "Small")], 0)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	for l: Label in words.get_children():
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		Kit.grow(l)
	return Kit.panel(Kit.row([Kit.grow(words)] + buttons), "Row")


func _import(hit: Dictionary) -> void:
	_importing = true
	_say("Getting %s…" % hit.name, 0.0)
	_show_list()
	send(&"import_course", hit)


func _remove(c: Dictionary) -> void:
	ui.open(ConfirmSheet.new("Remove %s?" % c.name, "You can add it again later with a search.", "Remove course", func() -> void: send(&"remove_course", { id = c.id })))
