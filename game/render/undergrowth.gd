class_name Undergrowth
extends Node3D
## Reeds and stones along the ponds, wildflowers and dry grasses in the rough, agaves in the desert. Only what
## the ball can lie among: it never stands on mown turf or near a line of play.

const CELL := 48.0
const MOST := 9000            ## plants on one course
## Plant -> metres at which it is no longer drawn.
const REACH := { reeds_a = 130.0, reeds_b = 130.0, flowers = 70.0, grass_tuft = 75.0, agave = 95.0, stones = 110.0 }
const PETALS: Array[Color] = [
	Color(0.85, 0.83, 0.78), Color(0.90, 0.60, 0.03), Color(0.42, 0.18, 0.62), Color(0.75, 0.12, 0.07), Color(0.82, 0.33, 0.48),
]

var _nodes: Array[MultiMeshInstance3D] = []
var _material := ShaderMaterial.new()


func _init() -> void:
	_material.shader = preload("res://render/shaders/plant.gdshader")


## Safe on a worker thread. Returns cell and plant -> buffer.
static func plan(course: CourseData) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(course.id) + 5
	var out := {}
	_along_water(course, rng, out)
	_in_the_rough(course, rng, out)
	return out


static func _along_water(course: CourseData, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.035
	for area in course.areas:
		if area.surface != Surface.WATER or not Scatter.is_pond(course, area.rings[0]):
			continue
		var ring: PackedVector2Array = area.rings[0]
		for i in ring.size():
			var a := ring[i]
			var b := ring[(i + 1) % ring.size()]
			var along := (b - a).normalized()
			var d := rng.randf() * 0.7
			while d < a.distance_to(b):
				var at := a + along * d + along.orthogonal() * rng.randf_range(-0.7, 0.7)
				d += rng.randf_range(0.45, 0.95)
				var here := noise.get_noise_2dv(at)
				# Bare banks get a few stones instead of reeds.
				var stony := here < -0.12 and rng.randf() < 0.10
				if here < 0.07 and not stony or not Scatter.inside(course, at) or not _is_wild(course, at) or Scatter.from_play(course, at) < 16.0:
					continue
				if stony:
					_put(course, out, "stones", at, rng, rng.randf_range(0.5, 1.1), Color.WHITE)
					continue
				_put(course, out, "reeds_a" if rng.randf() < 0.5 else "reeds_b", at, rng, rng.randf_range(0.7, 1.15), Color.WHITE)


static func _in_the_rough(course: CourseData, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 9
	noise.frequency = 0.022
	var desert := course.climate == "desert"
	var size := course.size_m()
	var tries := mini(int(size.x * size.y / 2.5), 400000)
	var count := 0
	for i in tries:
		var at := course.origin + Vector2(rng.randf(), rng.randf()) * size
		# In patches, the way they seed themselves: thick in a few places instead of thin everywhere.
		var here := noise.get_noise_2dv(at)
		if here < (0.12 if desert else 0.36):
			continue
		var surface := course.surface_at(at.x, at.y)
		if surface not in [Surface.ROUGH, Surface.DEEP_ROUGH, Surface.WOODS, Surface.OUT]:
			continue
		var bare := desert and surface != Surface.ROUGH
		if here < 0.36 and rng.randf() < 0.75:
			continue
		if not _is_wild(course, at) or Scatter.from_play(course, at) < 24.0:
			continue
		count += 1
		if count > MOST:
			return
		if bare:
			var kind: String = ["agave", "grass_tuft", "grass_tuft", "stones"][rng.randi() % 4]
			_put(course, out, kind, at, rng, rng.randf_range(0.6, 1.3), Color.WHITE)
		elif rng.randf() < (0.8 if course.climate == "links" else 0.25):
			_put(course, out, "grass_tuft", at, rng, rng.randf_range(0.6, 1.1), Color.WHITE)
		else:
			# One kind of flower per patch, with a few strangers.
			var patch := int((noise.get_noise_2d(at.x * 0.4 + 900.0, at.y * 0.4) + 1.0) * 6.0) + int(rng.randf() < 0.12)
			_put(course, out, "flowers", at, rng, rng.randf_range(0.7, 1.15), PETALS[patch % PETALS.size()])


## Not mown, and not at the very edge of something that is.
static func _is_wild(course: CourseData, p: Vector2) -> bool:
	for off: Vector2 in [Vector2.ZERO, Vector2(1.6, 0), Vector2(-1.6, 0), Vector2(0, 1.6), Vector2(0, -1.6)]:
		if course.surface_at(p.x + off.x, p.y + off.y) in [Surface.FAIRWAY, Surface.TEE, Surface.FRINGE, Surface.GREEN, Surface.BUNKER, Surface.PATH]:
			return false
	return true


static func _put(course: CourseData, out: Dictionary, id: String, at: Vector2, rng: RandomNumberGenerator, size: float, tint: Color) -> void:
	var key := "%s %d %d" % [id, floori(at.x / CELL), floori(at.y / CELL)]
	if not out.has(key):
		out[key] = PackedFloat32Array()
	out[key].append_array(Scatter.row(course.ground(at.x, at.y), rng.randf() * TAU, size, tint))


func show_plan(made: Dictionary) -> void:
	var meshes := {}
	for key: String in made:
		var bits := key.split(" ")
		var id := bits[0]
		if not meshes.has(id):
			meshes[id] = Scatter.mesh_of(id)
		var buffer: PackedFloat32Array = made[key]
		# The node stands in the middle of its cell, because its distance decides whether it is drawn.
		var middle := Vector3((bits[1].to_int() + 0.5) * CELL, buffer[7], (bits[2].to_int() + 0.5) * CELL)
		for o in range(0, buffer.size(), Trees.FLOATS):
			buffer[o + 3] -= middle.x
			buffer[o + 7] -= middle.y
			buffer[o + 11] -= middle.z
		var node := Scatter.node(meshes[id], _material, buffer, AABB(Vector3(-CELL * 0.55, -15, -CELL * 0.55), Vector3(CELL * 1.1, 30, CELL * 1.1)))
		node.position = middle
		node.set_meta(&"reach", REACH[id])
		add_child(node)
		_nodes.append(node)


## No flowers in winter.
func set_season(season: TimeOfYear) -> void:
	for node in _nodes:
		if node.get_meta(&"reach") == REACH.flowers:
			node.visible = season.flowers


func set_reach(share: float) -> void:
	for node in _nodes:
		node.visibility_range_end = node.get_meta(&"reach") * share
