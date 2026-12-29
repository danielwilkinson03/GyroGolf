class_name GolferSheet
extends UiScreen
## Designs a player's golfer. Changes apply as they are made; `changed` runs when the sheet closes.

const HAIR_COLORS: Array[Color] = [Color("0c0a08"), Color("2b1a10"), Color("5a3a22"), Color("7d3a1a"), Color("a87b45"), Color("d6bd8c"), Color("8f8b86"), Color("dcdad5")]
const CLOTH_COLORS: Array[Color] = [Color("f5f5f2"), Color("1d2026"), Color("1f3358"), Color("4f8fcf"), Color("1f5a3a"), Color("8cc152"), Color("f2c230"), Color("ef7d32"), Color("b3262e"), Color("e98bb0"), Color("6b4a8f")]
const LEGS_COLORS: Array[Color] = [Color("f5f5f2"), Color("d9ccb6"), Color("a08a68"), Color("9b9c9f"), Color("54585f"), Color("1d2026"), Color("26365a"), Color("3f5a44"), Color("8c2f35")]
const SHOE_COLORS: Array[Color] = [Color("ffffff"), Color("3a3c40"), Color("8a5a36"), Color("3c5a8c"), Color("b3262e")]

var _player: PlayerInfo
var _changed: Callable
var _look: GolferLook
var _preview := GolferPreview.new()
var _options := Kit.column()


## `order`: the player's place in the round, which dresses anyone who hasn't designed a golfer yet.
func _init(player: PlayerInfo, changed: Callable, order := 0) -> void:
	super()
	_player = player
	_changed = changed
	_look = Golfer.look_of(player, order)


func build() -> void:
	backing()
	page("Golfer", Kit.column([Kit.fill(_preview), Kit.scroll(_options)], 32),
		[Kit.button("Surprise me", _surprise), Kit.button("Done", back, "Primary")])
	_options.get_parent().get_parent().size_flags_stretch_ratio = 1.2
	_show_options()
	_dress()


func back() -> void:
	super()
	_changed.call()


func _show_options() -> void:
	Kit.clear(_options)
	_choice("Body", "body", Golfer.BODIES, false)
	_options.add_child(Kit.setting("Skin", Kit.swatches(Golfer.SKINS, _look.skin, _pick.bind("skin", true))))
	_choice("Hair", "hair", Golfer.HAIRS, true)
	if _look.hair != &"none":
		_colors("Hair colour", "hair_color", HAIR_COLORS, true)
	_choice("Hat", "headwear", Golfer.HEADWEAR, true)
	if _look.headwear != &"none":
		_colors("Hat colour", "headwear_color", CLOTH_COLORS, true)
	_choice("Shirt", "shirt", Golfer.SHIRTS, false)
	_choice("Shirt colour", "shirt_matches_ball", { true: "Same as ball", false: "Pick a colour" }, false)
	if not _look.shirt_matches_ball:
		_colors("", "shirt_color", CLOTH_COLORS, false)
	_choice("Legs", "legs", Golfer.LEGS, false)
	_colors("Shorts colour" if _look.legs == &"shorts" else "Trouser colour", "legs_color", LEGS_COLORS, false)
	_colors("Shoes", "shoes_color", SHOE_COLORS, false)


func _choice(title: String, key: String, options: Dictionary, close: bool) -> void:
	_options.add_child(Kit.setting(title, Kit.choice(options, _look.get(key), _pick.bind(key, close))))


func _colors(title: String, key: String, colors: Array[Color], close: bool) -> void:
	var options := {}
	for c in colors:
		options[c] = c
	_options.add_child(Kit.setting(title, Kit.swatches(options, _nearest(colors, _look.get(key)), _pick.bind(key, close))))


## The ready-made looks have colours of their own, so mark the one here that comes closest.
static func _nearest(colors: Array[Color], c: Color) -> Color:
	var away := func(o: Color) -> float: return Vector3(o.r - c.r, o.g - c.g, o.b - c.b).length()
	return colors.reduce(func(best: Color, o: Color) -> Color: return o if away.call(o) < away.call(best) else best)


## `close`: this shows on the head, so the camera moves in.
func _pick(value: Variant, key: String, close: bool) -> void:
	_look.set(key, value)
	_keep()
	_preview.look_closer(close)
	_dress()
	# These decide which other choices there are. Not at once: the button is still being pressed.
	if key in ["hair", "headwear", "shirt_matches_ball", "legs"]:
		_show_options.call_deferred()


func _surprise() -> void:
	_look.body = Golfer.BODIES.keys().pick_random()
	_look.skin = Golfer.SKINS.keys().pick_random()
	_look.hair = Golfer.HAIRS.keys().pick_random()
	_look.hair_color = HAIR_COLORS.pick_random()
	_look.headwear = Golfer.HEADWEAR.keys().pick_random()
	_look.headwear_color = CLOTH_COLORS.pick_random()
	_look.shirt = Golfer.SHIRTS.keys().pick_random()
	_look.shirt_matches_ball = false
	_look.shirt_color = CLOTH_COLORS.pick_random()
	_look.legs = Golfer.LEGS.keys().pick_random()
	_look.legs_color = LEGS_COLORS.pick_random()
	_look.shoes_color = SHOE_COLORS.pick_random()
	_preview.look_closer(false)
	_show_options()
	_dress()
	_keep()


func _keep() -> void:
	_look.chosen = true
	_player.look = _look


func _dress() -> void:
	_preview.show_golfer(_look, _player.color, _player.left_handed)
