class_name GameUi
extends CanvasLayer
## Every screen, menu and read-out. Shows what events say and reports what the player does through
## `command`. STUB: plain buttons that can play a round. Owned by the screens piece.

signal command(name: StringName, args: Dictionary)

var _root := VBoxContainer.new()
var _turn: TurnInfo
var _on_menu := false


func _ready() -> void:
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 48)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)


## For the mini-map. Read only. Called before each round.
func set_course(_course: CourseData) -> void:
	pass


## Called every frame while a swing is awaited; see SwingDetector.progress().
func set_meter(_progress: Dictionary) -> void:
	pass


func handle_event(name: StringName, data: Dictionary) -> void:
	if name == &"back":
		if _on_menu:
			get_tree().quit()
		else:
			command.emit(&"leave_round", {})
		return
	_on_menu = name == &"menu" or (_on_menu and name in [&"cast", &"device", &"notice"])
	match name:
		&"menu":
			_page("GyroGolf")
			_button("Play", func() -> void: command.emit(&"start_round", { config = { course_id = "demo" }, players = [] }))
			if data.can_resume:
				_button("Resume round", func() -> void: command.emit(&"resume_round", {}))
			_button("Cast to TV", func() -> void: command.emit(&"cast", {}))
			_button("Send logs", func() -> void: command.emit(&"share_logs", {}))
		&"loading":
			_page("%s… %d%%" % [data.text, data.fraction * 100.0])
		&"hole":
			_page("Hole %d  ·  Par %d  ·  %d m" % [data.hole.number, data.hole.par, data.hole.length_m])
		&"turn":
			_turn = TurnInfo.new().from_dict(data)
			_page("%s  ·  Hole %d  ·  Stroke %d  ·  %d m  ·  %s  ·  %s" % [_turn.player_name, _turn.hole, _turn.stroke, _turn.distance_m, _turn.club_name, Surface.NAMES[_turn.lie]])
			_button("Swing", func() -> void: command.emit(&"arm", { practice = false, putting = _turn.putting }))
			_button("Test swing (no sensor)", _test_swing)
			_button("Leave", func() -> void: command.emit(&"leave_round", {}))
		&"shot":
			_page("%s" % Clubs.display_name(data.club_id))
		&"outcome":
			_page(data.message)
		&"scorecard":
			_page("Scorecard")
			for row: Dictionary in data.rows:
				_label("%s  %d  (%+d)" % [row.name, row.total, row.to_par])
			_button("Continue", func() -> void: command.emit(&"next", {}))
		&"round_over":
			_page("Round finished")
			_button("Menu", func() -> void: command.emit(&"leave_round", {}))
		&"notice":
			_label(data.text)


func _test_swing() -> void:
	var s := SwingResult.new()
	s.putt = _turn.putting
	s.power = _turn.target_power
	s.omega = _turn.target_power * (SwingProfile.new().putt_omega if s.putt else SwingProfile.new().full_omega)
	command.emit(&"swing", { swing = s.to_dict(), practice = false })


func _page(title: String) -> void:
	for c in _root.get_children():
		c.queue_free()
	_label(title)


func _label(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 40)
	l.add_theme_constant_override("outline_size", 10)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_root.add_child(l)


func _button(text: String, action: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.name = text.validate_node_name()
	b.custom_minimum_size = Vector2(420, 96)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.add_theme_font_size_override("font_size", 36)
	b.pressed.connect(action)
	_root.add_child(b)
