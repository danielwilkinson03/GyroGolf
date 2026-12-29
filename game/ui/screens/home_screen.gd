class_name HomeScreen
extends UiScreen
## First thing you see: straight into a round, with everything else one tap away.


func build() -> void:
	add_child(Backdrop.new())
	move_child(get_child(-1), 0)
	_fill()


func _fill() -> void:
	Kit.clear(body)
	var logo := Kit.label("GyroGolf", "Title")
	logo.add_theme_color_override("font_color", Kit.INK)
	var logo_plate := Pennant.with(logo)
	logo_plate.size_flags_horizontal = SIZE_SHRINK_BEGIN

	var menu := Kit.column([], 0)
	if ui.can_resume:
		menu.add_child(_item("Resume round", func() -> void: send(&"resume_round")))
	elif not ui.settings.profile.calibrated:
		menu.add_child(_item("Set up your swing (1 minute)", func() -> void: ui.open(CalibrationSheet.new())))
	menu.add_child(_item("New round" if ui.can_resume else "Play", func() -> void: ui.show_page(SetupScreen.new())))
	menu.add_child(_item("Play with other phones", func() -> void: ui.show_page(LobbyScreen.new())))
	menu.add_child(_item("Your scores", func() -> void: ui.show_page(HistoryScreen.new())))
	menu.add_child(_item("Find a course", func() -> void: ui.show_page(CoursesScreen.new())))
	menu.add_child(_item("How to play", func() -> void: ui.open(HelpSheet.new(0))))

	# The first line is the thing to do next.
	menu.get_child(0).theme_type_variation = "Primary"
	menu.get_child(0).add_theme_font_size_override("font_size", 76)
	var left := Kit.column([logo_plate, Kit.gap(), menu, Kit.gap()])
	var corner := Kit.row([
		Kit.button("On your TV" if ui.casting else "Cast to TV", func() -> void: send(&"cast"), "Hud", "cast"),
		Kit.button("Settings", func() -> void: ui.open(SettingsSheet.new()), "Hud", "settings"),
	])
	corner.size_flags_vertical = SIZE_SHRINK_BEGIN
	body.add_child(Kit.row([Kit.grow(left), corner]))


func back() -> void:
	get_tree().quit()


func handle_event(name: StringName, _data: Dictionary) -> void:
	if name == &"cast" or (name == &"calibration" and _data.finished):
		_fill()


func _item(text: String, action: Callable) -> Button:
	var b := Kit.button(text, action, "Menu")
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = SIZE_SHRINK_BEGIN
	return b
