class_name Golfer
extends Node3D
## Dresses the golfer model. This script is on the root of golfer.glb (set in its import options).
## Call wear() to pick one of LOOKS; the model starts in the first.

const TEXTURES := "res://assets/golfer/textures/"
## Metres from the camera at which the next, lighter model takes over.
const DETAIL_ENDS: Array[float] = [22.0, 60.0, 0.0]

## Parts whose inside can be seen: at sleeves, waist and cuffs, and through hair. It is a pass of its own, up
## close only, because a CULL_DISABLED material is lit inside out when a left-hander's model is mirrored.
const OPEN: Array[String] = ["shirt", "trousers", "glove", "hair", "hair_cap"]

const BLACK := Color(0.045, 0.036, 0.03)
const BROWN := Color(0.11, 0.065, 0.035)
const BLOND := Color(0.42, 0.29, 0.15)
const GREY := Color(0.38, 0.36, 0.34)

## skin and trousers name a texture; belt, hair and cap are colours; no cap shows the hair.
const LOOKS: Array[Dictionary] = [
	{ skin = "a", hair = BROWN, cap = Color(0.92, 0.92, 0.9), shirt = "plain", trousers = "stone", belt = Color(0.10, 0.06, 0.04) },
	{ skin = "d", hair = BLACK, cap = Color(0.10, 0.12, 0.17), shirt = "stripe", trousers = "white", belt = Color(0.8, 0.8, 0.78) },
	{ skin = "b", hair = BLACK, cap = null, shirt = "block", trousers = "navy", belt = Color(0.05, 0.05, 0.05) },
	{ skin = "c", hair = BLACK, cap = Color(0.92, 0.92, 0.9), shirt = "plain", trousers = "grey", belt = Color(0.05, 0.05, 0.05) },
	{ skin = "a", hair = BLOND, cap = null, shirt = "stripe", trousers = "navy", belt = Color(0.8, 0.8, 0.78) },
	{ skin = "b", hair = BLACK, cap = Color(0.35, 0.08, 0.08), shirt = "plain", trousers = "stone", belt = Color(0.10, 0.06, 0.04) },
	{ skin = "c", hair = GREY, cap = null, shirt = "block", trousers = "stone", belt = Color(0.10, 0.06, 0.04) },
	{ skin = "d", hair = BLACK, cap = Color(0.92, 0.92, 0.9), shirt = "block", trousers = "grey", belt = Color(0.05, 0.05, 0.05) },
]

var _materials := {}           ## part name: StandardMaterial3D, this golfer's own
var _insides := {}             ## part name: ShaderMaterial, for the OPEN parts
var _parts := {}               ## part name: Array of MeshInstance3D, one for each detail level


func _ready() -> void:
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		var part := mesh.name.left(-2)              # names are part_level
		var level := mesh.name.right(1).to_int()
		if not _parts.has(part):
			_parts[part] = []
			_materials[part] = _material(part)
			if part in OPEN:
				_insides[part] = ShaderMaterial.new()
				_insides[part].shader = load("res://assets/golfer/inside.gdshader")
		_parts[part].append(mesh)
		mesh.material_override = _materials[part]
		if level == 0:
			mesh.material_overlay = _insides.get(part)
		mesh.visibility_range_begin = 0.0 if level == 0 else DETAIL_ENDS[level - 1]
		mesh.visibility_range_end = DETAIL_ENDS[level]
		mesh.extra_cull_margin = 1.0                # a swing reaches outside the resting shape
	for part: String in ["glove", "shoes"]:
		_paint(part, part + ".jpg", Color.WHITE)
	wear(0, Color(0.16, 0.29, 0.46))


## The player's own design, or the look of their `place` in the round. STUB: group 10 reads player.look.
func dress(player: PlayerInfo, place: int) -> void:
	wear(place, player.color)


## look: any whole number, so a player's place in the round will do. shirt: the player's colour.
func wear(look: int, shirt: Color) -> void:
	var l := LOOKS[posmod(look, LOOKS.size())]
	_paint("skin", "skin_%s.jpg" % l.skin, Color.WHITE)
	_paint("shirt", "shirt_%s.jpg" % l.shirt, cloth(shirt))
	_paint("trousers", "trousers_%s.jpg" % l.trousers, Color.WHITE)
	_paint("belt", "belt.jpg", l.belt)
	_paint("hair", "hair.png", l.hair)
	_paint("hair_cap", "hair_cap.png", l.hair)
	var capped: bool = l.cap != null
	if capped:
		_paint("cap", "cap.jpg", l.cap)
	for part: String in ["cap", "hair_cap", "hair"]:
		for mesh: MeshInstance3D in _parts[part]:
			mesh.visible = capped != (part == "hair")


## A screen colour as cloth: real dye is never pure or fully bright.
static func cloth(color: Color) -> Color:
	return Color.from_hsv(color.h, color.s * 0.8, clampf(color.v, 0.12, 0.92))


func _paint(part: String, file: String, tint: Color) -> void:
	var m: StandardMaterial3D = _materials[part]
	m.albedo_texture = load(TEXTURES + file)
	m.albedo_color = tint
	if part in OPEN:
		var inside: ShaderMaterial = _insides[part]
		inside.set_shader_parameter("picture", m.albedo_texture)
		inside.set_shader_parameter("tint", tint)


func _material(part: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = part
	m.metallic_specular = 0.4
	match part:
		"eyes":
			m.albedo_texture = load(TEXTURES + "eyes.jpg")
			m.roughness = 0.15
		"hair", "hair_cap", "brows", "lashes":
			m.roughness = 0.6
			if part in ["brows", "lashes"]:         # too fine to cut out, and tiny, so blending is cheap
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.albedo_texture = load(TEXTURES + part + ".png")
			else:
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				m.alpha_scissor_threshold = 0.4
		"cap":
			m.roughness = 0.85
			_relief(m, part)
		_:
			_relief(m, part)
			var surface: Texture2D = load(TEXTURES + part + "_surface.png")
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
	m.normal_texture = load(TEXTURES + part + "_normal.png")
