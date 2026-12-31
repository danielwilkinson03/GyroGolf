class_name LobbyScreen
extends UiScreen
## Playing with other phones: host a round and show its code, or join one.

## No I, L, O or U, so a code read aloud can't be mistyped.
const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
const CODE_LENGTH := 6

var _content := MarginContainer.new()
var _code := ""
var _code_label: Label
var _join_button: Button
var _busy := false
var _joining_now := ""


## With a code from a link, joins right away.
func _init(code := "") -> void:
	super()
	_joining_now = code


func build() -> void:
	backing()
	page("Play with other phones", _content)
	if ui.in_lobby:
		_show_lobby()
	elif _joining_now != "":
		_join(_joining_now)
	else:
		_show_choice()


func back() -> void:
	if ui.in_lobby and not ui.link.is_empty():
		ui.open(ConfirmSheet.new("Close this round?", "Everyone who joined will be sent back to their menu.", "Close round", _leave))
	elif ui.in_lobby:
		ui.open(ConfirmSheet.new("Leave this round?", "You can join again with the same code.", "Leave round", _leave))
	else:
		if _busy:
			ui.leave_lobby()
			send(&"leave_lobby")
		ui.show_page(HomeScreen.new())


func handle_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"hosted", &"joined":
			_busy = false
			if data.ok:
				_show_lobby()
			else:
				ui.notice(data.error)
				_show_choice()
		&"lobby":
			if ui.in_lobby and not _busy:
				_show_lobby()


## Also ends a finished round this lobby came from.
func _leave() -> void:
	ui.leave_round()


func _show_choice() -> void:
	Kit.clear(_content)
	_code = ""
	var host := Kit.button("Host a round", func() -> void: _wait("Opening your round…", &"host", {}), "Primary")
	var left := Kit.column([
		Kit.label("Host", "Heading"),
		Kit.label("Your phone runs the round and is the one to cast. Up to 4 phones, all on the same Wi-Fi or on one phone's hotspot.", "Body", true),
		host,
	])
	_code_label = Kit.label("", "Figure")
	_code_label.add_theme_font_size_override("font_size", 84)
	_join_button = Kit.button("Join", func() -> void: _join(_code), "Primary")
	var keys := GridContainer.new()
	keys.columns = 8
	keys.add_theme_constant_override("h_separation", 10)
	keys.add_theme_constant_override("v_separation", 10)
	for ch in ALPHABET:
		var b := Kit.button(ch, _type.bind(ch))
		b.name = "Key" + ch
		b.custom_minimum_size.x = 88         # eight across, also with bigger text
		b.add_theme_stylebox_override("normal", Kit.box(Kit.RAISED, 8, 8))
		b.add_theme_stylebox_override("pressed", Kit.box(Kit.RAISED_DOWN, 8, 8))
		keys.add_child(Kit.grow(b))
	var right := Kit.column([
		Kit.row([Kit.grow(Kit.label("Join with a code", "Heading", true)), Kit.button("Scan QR code", func() -> void: send(&"scan_code"), "Quiet")]),
		Kit.row([Kit.grow(_code_label), Kit.button("Delete", _type.bind(""), "Quiet"), _join_button]),
		keys,
	], 14)
	_content.add_child(Kit.scroll(Kit.column([left, right], 72)))
	_type("")


func _type(ch: String) -> void:
	_code = _code.left(-1) if ch == "" else (_code + ch).left(CODE_LENGTH)
	_code_label.text = _code + "–".repeat(CODE_LENGTH - _code.length())
	_code_label.modulate.a = 1.0 if _code != "" else 0.45
	_join_button.disabled = _code.length() < CODE_LENGTH


func _join(code: String) -> void:
	ui.joining = true
	_wait("Joining…", &"join", { code = code })


func _wait(text: String, command: StringName, args: Dictionary) -> void:
	_busy = true
	Kit.clear(_content)
	var l := Kit.label(text, "Heading")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(l)
	send(command, args)


func _show_lobby() -> void:
	Kit.clear(_content)
	var people := Kit.column([Kit.label("Players", "Heading")], 12)
	for d: Dictionary in ui.lobby:
		var p: PlayerInfo = PlayerInfo.new().from_dict(d)
		var about := "This phone" if p.id == ui.my_id else "" if d.get("online", true) else "Reconnecting"
		var buttons: Array = []
		if ui.hosting and p.id != ui.my_id:
			buttons.append(Kit.button("", func() -> void: send(&"remove_player", { id = p.id }), "Quiet", "close"))
		people.add_child(PlayerRow.new(p, about, buttons))
	if ui.hosting:
		var next := Kit.button("Choose course and start", func() -> void: ui.show_page(SetupScreen.new()), "Primary")
		var side := Kit.column([_invitation(), Kit.scroll(people), next, Kit.button("Closest to the pin or longest drive", func() -> void: ui.show_page(PracticeMenu.new()))])
		if ui.can_resume:
			side.add_child(Kit.button("Resume saved round", func() -> void: send(&"resume_round")))
		_content.add_child(side)
	else:
		var waiting := Kit.column([Kit.label("You're in", "Title"), Kit.label("The round starts here when the host tees off. Keep the app open.", "Body", true)])
		_content.add_child(Kit.column([waiting, Kit.scroll(people)], 48))


func _invitation() -> Control:
	var code: String = ui.link.get("code", "")
	var big := Kit.label(code.left(3) + " " + code.substr(3), "Figure")
	var words := Kit.column([Kit.label("Code", "Heading"), big])
	var how := Kit.label("On the other phone, open GyroGolf, tap Play with other phones, and type this code or scan the picture.", "Body", true)
	var img := Qr.image(ui.link.get("link", ""))
	if not img:
		return Kit.column([words, how])
	var qr := TextureRect.new()
	qr.texture = ImageTexture.create_from_image(img)
	qr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	qr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	qr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	qr.custom_minimum_size = Vector2(400, 400)
	qr.size_flags_vertical = SIZE_SHRINK_BEGIN
	return Kit.column([Kit.row([qr, Kit.grow(words)], 40), how])
