class_name PauseSheet
extends UiScreen

var _count: Button


func build() -> void:
	backing(Color(Kit.INK, 0.95))
	refresh()


## Also when a TV comes or goes: the remote reaches some things only from here.
func refresh() -> void:
	Kit.clear(body)
	var left := Kit.column([], 0)
	left.add_child(_item("Keep playing", back))
	if not ui.card.is_empty():
		left.add_child(_item("Scorecard", func() -> void: ui.open(ScorecardSheet.new(&"look"))))
	var play := ui.page() as PlayScreen
	# Without a TV these open from the play screen.
	if ui.remote and play and play.turn:
		left.add_child(_item("Aim on the map", func() -> void: ui.open(MapSheet.new(play))))
		left.add_child(_item("Weather and ground", func() -> void: ui.open(ConditionsSheet.new())))
	# On the practice ground every ball is a fresh one.
	if play and play.mode == PlayScreen.Mode.AIM and ui.config.mode not in Practice.GROUNDS:
		if not play.turn.putting and play.turn.stroke > 1 and ui.config.mode not in Practice.CONTESTS:
			var cost := "Two penalty strokes to get out of the bunker, or one if you must play again from the same spot." if play.turn.lie == Surface.BUNKER else "One penalty stroke. You play from a fair spot nearby."
			left.add_child(_item("Unplayable ball, take a drop", _ask.bind("Take a drop?", cost, "Drop the ball", &"drop")))
		if ui.config.mode in Practice.CONTESTS:
			left.add_child(_item("Skip my other tries", _ask.bind("Skip your other tries?", "Your best so far still counts.", "Skip them", &"pick_up")))
		else:
			left.add_child(_item("Pick up", _ask.bind("Pick up your ball?", "Your hole ends here and scores as a pick-up.", "Pick up", &"pick_up")))
	if ui.replays.last:
		left.add_child(_item("Watch the last shot again", func() -> void: ui.open(ReplaySheet.new(&"last"))))
	left.add_child(_item("Swing coach", func() -> void: ui.open(CoachScreen.new())))
	left.add_child(_item("How to play", func() -> void: ui.open(HelpSheet.new(0))))
	left.add_child(_item("Settings", func() -> void: ui.open(SettingsSheet.new())))
	if ui.records.is_following():
		_count = _item("", _switch_count)
		_name_count()
		# A reset in the settings changes it.
		_count.visibility_changed.connect(_name_count)
		left.add_child(_count)
	# A tournament score stands, or anyone could play on until they win.
	if ui.leads() and ui.config.mode not in Practice.GROUNDS and ui.config.event == "":
		left.add_child(_item("Restart round" if ui.config.mode == Practice.ROUND else "Start again", _restart))
	left.add_child(_item("Leave practice" if ui.config.mode in Practice.GROUNDS else "Leave round", _leave))
	var where := Kit.row([Kit.label("Play on", "Strong"), Kit.grow(ui.mode_choice())])
	var people := Kit.column([Kit.label(ui.course_name, "Heading")], 12)
	if ui.course and ui.course.attribution != "":
		people.add_child(Kit.label(ui.course.attribution, "Small", true))
	for id: String in ui.players:
		var p: PlayerInfo = ui.players[id]
		var buttons: Array = []
		if ui.leads() and ui.players.size() > 1 and not (ui.my_id != "" and id == ui.my_id):
			buttons.append(Kit.button("", _remove.bind(p), "Quiet", "close"))
		people.add_child(PlayerRow.new(p, "", buttons))
	page("Paused", Kit.scroll(Kit.column([left, where, people], 48)))


func _item(text: String, action: Callable) -> Button:
	var b := Kit.button(text, action, "Menu")
	b.add_theme_font_size_override("font_size", 64)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = SIZE_SHRINK_BEGIN
	return b


func _ask(title: String, text: String, yes: String, command: StringName) -> void:
	ui.open(ConfirmSheet.new(title, text, yes, func() -> void:
		send(command)
		ui.close(self)))


func _name_count() -> void:
	_count.text = "Don't count this round" if ui.records.is_counting() else "Count this round again"


func _switch_count() -> void:
	ui.records.count_round(not ui.records.is_counting())
	_name_count()
	ui.notice("This round counts toward your stats and achievements." if ui.records.is_counting() else "This round won't count toward your stats and achievements.")


func _restart() -> void:
	var text := "Everyone goes back to the start with a clean card." if ui.players.size() > 1 else "You go back to the start with a clean card."
	ui.open(ConfirmSheet.new("Start this round again?" if ui.config.mode == Practice.ROUND else "Start again?", text + " The scores so far are lost.", "Restart", func() -> void: send(&"restart_round")))


func _leave() -> void:
	var text := "The round closes for everyone." if ui.hosting else "The others play on without you." if ui.my_id != "" else "You can resume it later from the start of this hole."
	if ui.config.mode in Practice.GROUNDS:
		return ui.leave_round()
	if ui.config.mode != Practice.ROUND and ui.my_id == "":
		text = "It can't be resumed, but you can start it again."
	ui.open(ConfirmSheet.new("Leave this round?", text, "Leave round", ui.leave_round))


func _remove(p: PlayerInfo) -> void:
	ui.open(ConfirmSheet.new("Remove %s?" % p.name, "Their scores are taken off the card.", "Remove player", func() -> void:
		send(&"remove_player", { id = p.id })
		ui.players.erase(p.id)
		ui.close(self)))
