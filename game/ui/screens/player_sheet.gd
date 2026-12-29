class_name PlayerSheet
extends UiScreen
## Edits one player. Changes apply as they are made; `changed` runs when the sheet closes.

const LEVELS := { &"junior": "Junior", &"amateur": "Amateur", &"pro": "Tour pro" }
const DIFFICULTIES := { &"easy": "Easy", &"normal": "Normal", &"pro": "Realistic" }
const HINTS := {
	&"easy": "Small mistakes in your swing are mostly forgiven.",
	&"normal": "Mistakes show, but softer than in real golf.",
	&"pro": "The ball does exactly what your swing did.",
}

var _player: PlayerInfo
var _changed: Callable
var _name := LineEdit.new()


func _init(player: PlayerInfo, changed: Callable) -> void:
	super()
	_player = player
	_changed = changed


func build() -> void:
	backing()
	_name.text = _player.name
	_name.max_length = 14
	_name.custom_minimum_size = Vector2(560, Kit.TAP)
	_name.select_all_on_focus = true
	var hint := Kit.label(HINTS[_player.difficulty], "Small", true)
	var swatches := Kit.row([], 16)
	var group := ButtonGroup.new()
	for c in Kit.PLAYER_COLORS:
		var b := Kit.button("", func() -> void: _player.color = c)
		b.toggle_mode = true
		b.button_group = group
		var off := Kit.box(c)
		var on := off.duplicate()
		on.border_color = Kit.INK
		on.set_border_width_all(12)
		on.expand_margin_left = 6
		on.expand_margin_right = 6
		on.expand_margin_top = 6
		on.expand_margin_bottom = 6
		for state in ["normal", "hover"]:
			b.add_theme_stylebox_override(state, off)
		for state in ["pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, on)
		b.button_pressed = c.is_equal_approx(_player.color)
		if b.button_pressed:
			b.icon = preload("res://ui/icons/check.svg")
		b.toggled.connect(func(pressed: bool) -> void: b.icon = preload("res://ui/icons/check.svg") if pressed else null)
		for state in ["icon_normal_color", "icon_pressed_color", "icon_hover_color", "icon_hover_pressed_color"]:
			b.add_theme_color_override(state, Kit.INK)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		swatches.add_child(b)
	page("Player", Kit.scroll(Kit.column([
		Kit.setting("Name", _name),
		Kit.setting("Ball colour", swatches),
		Kit.setting("Swings", Kit.choice({ false: "Right-handed", true: "Left-handed" }, _player.left_handed, func(v: bool) -> void: _player.left_handed = v)),
		Kit.setting("Hits it like", Kit.choice(LEVELS, _player.level, func(v: StringName) -> void: _player.level = v)),
		Kit.setting("Difficulty", Kit.column([Kit.choice(DIFFICULTIES, _player.difficulty, func(v: StringName) -> void:
			_player.difficulty = v
			hint.text = HINTS[v]), hint], 8)),
		Kit.setting("Golfer", _left(Kit.button("Design your golfer", func() -> void: ui.open(GolferSheet.new(_player, func() -> void: pass))))),
		Kit.setting("Clubs", _left(Kit.button("Choose your clubs", func() -> void: ui.open(BagSheet.new(_player, func() -> void: pass))))),
		Kit.setting("Tee", Kit.choice({ 0: "Back", 1: "Middle", 2: "Front" }, _player.tee_index, func(v: int) -> void: _player.tee_index = v)),
	])), [Kit.button("Done", back, "Primary")])


func _left(b: Button) -> Button:
	b.size_flags_horizontal = SIZE_SHRINK_BEGIN
	return b


func back() -> void:
	if _name.text.strip_edges() != "":
		_player.name = _name.text.strip_edges()
	super()
	_changed.call()
