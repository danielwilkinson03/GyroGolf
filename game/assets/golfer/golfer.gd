class_name Golfer
extends Node3D
## Dresses a golfer model. This script is on the root of golfer.glb and golfer_b.glb (set in their import
## options). Make one with Golfer.create(body), then dress() it as a player, put_on() a GolferLook, or
## wear() one of the ready-made LOOKS.

## The choices for each part of a GolferLook, with their names on screen. The first is the default.
const BODIES := { &"a": "Man", &"b": "Woman" }
const SKINS := { &"a": Color("e3b9a0"), &"ab": Color("d4a183"), &"b": Color("c08a68"), &"c": Color("96684c"), &"cd": Color("734a36"), &"d": Color("4b3028") }
const HAIRS := { &"short": "Short", &"crop": "Cropped", &"slick": "Swept back", &"quiff": "Quiff", &"wavy": "Wavy", &"curly": "Curly",
	&"bob": "Bob", &"ponytail": "Ponytail", &"bun": "Bun", &"none": "Shaved" }
const HEADWEAR := { &"cap": "Cap", &"bucket": "Bucket hat", &"none": "None" }
const SHIRTS := { &"plain": "Plain", &"stripe": "Stripes", &"pin": "Fine stripes", &"block": "Two-tone", &"band": "Chest band", &"check": "Check" }
const LEGS := { &"trousers": "Trousers", &"shorts": "Shorts" }

const MODELS := { &"a": "res://assets/golfer/golfer.glb", &"b": "res://assets/golfer/golfer_b.glb" }
const TEXTURES := "res://assets/golfer/textures/"
## Pictures that fit only this body, by the start of their names. The man's are with the shared ones.
const FITTED: Array[String] = ["skin", "glove", "shirt", "trousers"]
const TEXTURES_B := "res://assets/golfer/textures_b/"
## Parts drawn with another part's pictures.
const SHARED := { "legs": "skin", "shorts": "trousers", "socks": "shoes", "bucket": "cap" }
## Metres from the camera at which the next, lighter model takes over.
const DETAIL_ENDS: Array[float] = [22.0, 60.0, 0.0]

## Parts whose inside can be seen: at sleeves, waist and cuffs, and through hair. It is a pass of its own, up
## close only, because a CULL_DISABLED material is lit inside out when a left-hander's model is mirrored.
const OPEN: Array[String] = ["shirt", "trousers", "glove", "hair"]

const BLACK := Color(0.045, 0.036, 0.03)
const BROWN := Color(0.11, 0.065, 0.035)
const BLOND := Color(0.42, 0.29, 0.15)
const GREY := Color(0.38, 0.36, 0.34)
const WHITE := Color(0.92, 0.92, 0.9)
const STONE := Color(0.85, 0.80, 0.715)
const NAVY := Color(0.293, 0.325, 0.40)
const SLATE := Color(0.606, 0.612, 0.624)

## Skin, hair, hair colour, cap colour (null: bare-headed), shirt and trouser colour.
const LOOKS: Array[Array] = [
	[&"a", &"short", BROWN, WHITE, &"plain", STONE],
	[&"d", &"short", BLACK, Color(0.10, 0.12, 0.17), &"stripe", WHITE],
	[&"b", &"slick", BLACK, null, &"block", NAVY],
	[&"c", &"short", BLACK, WHITE, &"plain", SLATE],
	[&"a", &"slick", BLOND, null, &"stripe", NAVY],
	[&"b", &"short", BLACK, Color(0.35, 0.08, 0.08), &"plain", STONE],
	[&"c", &"slick", GREY, null, &"block", STONE],
	[&"d", &"short", BLACK, WHITE, &"block", SLATE],
]

var _materials := {}           ## part name: StandardMaterial3D, this golfer's own
var _insides := {}             ## part name: ShaderMaterial, for the OPEN parts
var _parts := {}               ## part name: Array of MeshInstance3D, one for each detail level


static func create(body: StringName = &"a") -> Golfer:
	return (load(MODELS.get(body, MODELS[&"a"])) as PackedScene).instantiate()


## The ready-made look for a player's place in the round (any whole number).
static func stock(place: int) -> GolferLook:
	var l: Array = LOOKS[posmod(place, LOOKS.size())]
	var look := GolferLook.new()
	look.skin = l[0]
	look.hair = l[1]
	look.hair_color = l[2]
	look.headwear = &"cap" if l[3] != null else &"none"
	look.headwear_color = l[3] if l[3] != null else WHITE
	look.shirt = l[4]
	look.legs_color = l[5]
	return look


## The player's own design, or the ready-made look of their place in the round.
static func look_of(player: PlayerInfo, place: int) -> GolferLook:
	return player.look if player.look.chosen else stock(place)


func _ready() -> void:
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		var part := mesh.name.left(-2)              # names are part_level
		var level := mesh.name.right(1).to_int()
		if not _parts.has(part):
			_parts[part] = []
		_parts[part].append(mesh)
		mesh.visibility_range_begin = 0.0 if level == 0 else DETAIL_ENDS[level - 1]
		mesh.visibility_range_end = DETAIL_ENDS[level]
		mesh.extra_cull_margin = 1.0                # a swing reaches outside the resting shape
	wear(0, Color(0.16, 0.29, 0.46))


## The player's own design, or the ready-made look of their `place` in the round.
func dress(player: PlayerInfo, place: int) -> void:
	put_on(look_of(player, place), player.color)


## look: a player's place in the round, or any whole number. shirt: the player's colour.
func wear(look: int, shirt: Color) -> void:
	put_on(stock(look), shirt)


## ball: the player's colour. The look's body is not used here: that takes another model, see create().
func put_on(look: GolferLook, ball: Color) -> void:
	var skin := "skin_%s.jpg" % _known(look.skin, SKINS)
	var hair := _known(look.hair, HAIRS)
	var headwear := _known(look.headwear, HEADWEAR)
	var legs := cloth(look.legs_color)
	var worn := {
		"eyes": ["eyes.jpg", Color.WHITE], "brows": ["brows.png", Color.WHITE], "lashes": ["lashes.png", Color.WHITE],
		"skin": [skin, Color.WHITE], "glove": ["glove.jpg", Color.WHITE],
		"shirt": ["shirt_%s.jpg" % _known(look.shirt, SHIRTS), cloth(ball if look.shirt_matches_ball else look.shirt_color)],
		"belt": ["belt.jpg", WHITE if legs.v > 0.88 else Color(0.10, 0.06, 0.04) if legs.v > 0.7 else Color(0.05, 0.05, 0.05)],
		"shoes": ["shoes.jpg", look.shoes_color],
	}
	if _known(look.legs, LEGS) == "shorts":
		worn.merge({ "shorts": ["trousers.jpg", legs], "legs": [skin, Color.WHITE], "socks": ["shoes.jpg", Color.WHITE] })
	else:
		worn["trousers"] = ["trousers.jpg", legs]
	if headwear != "none":
		worn[headwear] = ["cap.jpg", cloth(look.headwear_color)]
	if hair != "none":
		worn[("hair_" if headwear == "none" else "under_") + hair] = ["hair_%s.png" % hair, look.hair_color]
	for part: String in _parts:
		for mesh: MeshInstance3D in _parts[part]:
			mesh.visible = worn.has(part)
	for part: String in worn:
		_paint(part, worn[part][0], worn[part][1])


## A screen colour as cloth: real dye is never pure or fully bright.
static func cloth(color: Color) -> Color:
	return Color.from_hsv(color.h, color.s * 0.8, clampf(color.v, 0.12, 0.92))


static func _known(id: StringName, choices: Dictionary) -> String:
	return id if choices.has(id) else choices.keys()[0]


## The part whose pictures and kind of material this one has.
static func _kind(part: String) -> String:
	return "hair" if part.begins_with("hair_") or part.begins_with("under_") else SHARED.get(part, part)


func _picture(file: String) -> Texture2D:
	var fitted := scene_file_path == MODELS[&"b"] and FITTED.any(func(start: String) -> bool: return file.begins_with(start))
	return load((TEXTURES_B if fitted else TEXTURES) + file)


## Parts get their materials the first time they are worn.
func _paint(part: String, file: String, tint: Color) -> void:
	var open := _kind(part) in OPEN
	if not _materials.has(part):
		_materials[part] = _material(_kind(part))
		if open:
			_insides[part] = ShaderMaterial.new()
			_insides[part].shader = load("res://assets/golfer/inside.gdshader")
		for mesh: MeshInstance3D in _parts[part]:
			mesh.material_override = _materials[part]
			if mesh.visibility_range_begin == 0.0:
				mesh.material_overlay = _insides.get(part)
	var m: StandardMaterial3D = _materials[part]
	m.albedo_texture = _picture(file)
	m.albedo_color = Color(tint, 1.0)
	if open:
		_insides[part].set_shader_parameter("picture", m.albedo_texture)
		_insides[part].set_shader_parameter("tint", tint)


func _material(part: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = part
	m.metallic_specular = 0.4
	match part:
		"eyes":
			m.roughness = 0.15
		"hair", "brows", "lashes":
			m.roughness = 0.6
			if part in ["brows", "lashes"]:         # too fine to cut out, and tiny, so blending is cheap
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			else:
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				m.alpha_scissor_threshold = 0.4
		"cap":
			m.roughness = 0.85
			_relief(m, part)
		_:
			_relief(m, part)
			var surface: Texture2D = _picture(part + "_surface.png")
			m.ao_enabled = true
			m.ao_texture = surface
			m.ao_light_affect = 0.3
			m.roughness_texture = surface
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			if part == "belt":
				m.metallic = 1.0
				m.metallic_texture = surface
				m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	return m


func _relief(m: StandardMaterial3D, part: String) -> void:
	m.normal_enabled = true
	m.normal_texture = _picture(part + "_normal.png")
