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
var _order: int                        ## place in the round
var _name := LineEdit.new()


func _init(player: PlayerInfo, changed: Callable, order := 0) -> void:
	super()
	_player = player
	_changed = changed
	_order = order


func build() -> void:
	backing()
	_name.text = _player.name
	_name.max_length = 14
	_name.custom_minimum_size = Vector2(560, Kit.TAP)
	_name.select_all_on_focus = true
	var hint := Kit.label(HINTS[_player.difficulty], "Small", true)
	var colors := {}
	for c in Kit.PLAYER_COLORS:
		colors[c] = c
	page("Player", Kit.scroll(Kit.column([
		Kit.setting("Name", _name),
		Kit.setting("Ball colour", Kit.swatches(colors, _player.color, func(c: Color) -> void: _player.color = c)),
		Kit.setting("Style", Kit.choice_buttons([["Golfer", _open_golfer], ["Clubs", _open_bag]])),
		Kit.setting("Swings", Kit.choice({ false: "Right-handed", true: "Left-handed" }, _player.left_handed, func(v: bool) -> void: _player.left_handed = v)),
		Kit.setting("Hits it like", Kit.choice(LEVELS, _player.level, func(v: StringName) -> void: _player.level = v)),
		Kit.setting("Difficulty", Kit.column([Kit.choice(DIFFICULTIES, _player.difficulty, func(v: StringName) -> void:
			_player.difficulty = v
			hint.text = HINTS[v]), hint], 8)),
		Kit.setting("Tee", Kit.choice({ 0: "Back", 1: "Middle", 2: "Front" }, _player.tee_index, func(v: int) -> void: _player.tee_index = v)),
	])), [Kit.button("Done", back, "Primary")])


func _open_golfer() -> void:
	ui.open(GolferSheet.new(_player, func() -> void: pass, _order))


func _open_bag() -> void:
	ui.open(BagSheet.new(_player, func() -> void: pass))


func back() -> void:
	if _name.text.strip_edges() != "":
		_player.name = _name.text.strip_edges()
	super()
	_changed.call()
