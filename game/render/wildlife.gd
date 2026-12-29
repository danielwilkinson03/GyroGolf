class_name Wildlife
extends Node3D
## Birds in the air, geese and ducks at the ponds, butterflies, and what the wind carries along. They keep away from
## the line of play, and stay home at night and in bad weather.

const FLOCK := 26
const SKEIN := 11             ## geese flying in a V
const SPECKS := 90
const LEAVES := 40
const AUTUMN_LEAVES := 110

var course: CourseData
var _birds: MultiMeshInstance3D
var _gulls: MultiMeshInstance3D
var _hawks: MultiMeshInstance3D
var _skein: MultiMeshInstance3D
var _butterflies: MultiMeshInstance3D
var _leaves: MultiMeshInstance3D
var _specks: MultiMeshInstance3D
var _resting := Node3D.new()
var _camera_at := Vector3(INF, 0, 0)
var _rng := RandomNumberGenerator.new()
var _day := true
var _warm := true
var _sea := false
var _season := TimeOfYear.new()
var _level := 2


func _init() -> void:
	process_priority = CourseView.AFTER_CAMERA
	_rng.seed = 21
	_birds = _flyers("bird", { beat = 0.75, rests = 1.0 })
	_gulls = _flyers("gull", { beat = 0.45, rests = 1.0, lift = 0.1 })
	_hawks = _flyers("hawk", { beat = 0.0, lift = 0.16 })
	_skein = _flyers("goose_flying", { beat = 0.55 })
	_butterflies = _flyers("butterfly", { beat = 1.15, lift = 0.35, flutter = 1.0, banks = 0.3 })
	_leaves = _drifting(1.0, AUTUMN_LEAVES)
	_specks = _drifting(0.0, SPECKS)
	add_child(_resting)


func _flyers(id: String, look: Dictionary) -> MultiMeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = preload("res://render/shaders/flyer.gdshader")
	for key: String in look:
		material.set_shader_parameter(key, look[key])
	var node := Scatter.node(Scatter.mesh_of(id), material, PackedFloat32Array(), AABB(Vector3(-900, -300, -900), Vector3(1800, 600, 1800)))
	add_child(node)
	return node


func _drifting(leaves: float, count: int) -> MultiMeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = preload("res://render/shaders/drifting.gdshader")
	material.set_shader_parameter(&"leaves", leaves)
	var buffer := PackedFloat32Array()
	for i in count:
		buffer.append_array(Scatter.row(Vector3.ZERO, 0.0, 1.0, Color(_rng.randf(), _rng.randf(), _rng.randf())))
	var node := Scatter.node(QuadMesh.new(), material, buffer, AABB(Vector3(-5000, -500, -5000), Vector3(10000, 1500, 10000)))
	node.visible = false
	add_child(node)
	return node


func apply(w: WeatherState, look: StringName, to_sun: Vector3, sun: Color) -> void:
	_day = look not in [&"night", &"storm"] and w.rain_mm_h < 1.5 and not w.snow and w.fog < 0.6
	_warm = _day and w.temp_c > 12.0 and w.wind_ms < 8.0 and w.rain_mm_h < 0.05 and look != &"dusk"
	for node: MultiMeshInstance3D in [_birds, _gulls, _hawks, _skein]:
		node.visible = _day and w.wind_ms < 16.0
	_butterflies.visible = _warm and _season.flowers
	_specks.visible = _warm and look in [&"low_clear", &"low_partly", &"sunset", &"sunset_cloudy"]
	_specks.material_override.set_shader_parameter(&"to_sun", to_sun)
	_specks.material_override.set_shader_parameter(&"glow", Vector3(sun.r, sun.g, sun.b) * 1.1)
	_leaves.set_meta(&"windy", w.wind_ms > 2.0 and not w.snow)
	_camera_at = Vector3(INF, 0, 0)


## low, medium, high = 0, 1, 2
func set_level(level: int) -> void:
	_level = level
	_limit(_butterflies, [0, 5, 10][level])
	# The air is full of leaves while they fall, and none are left in winter.
	var falling := lerpf(lerpf(LEAVES, AUTUMN_LEAVES, _season.autumn), LEAVES * 0.2, _season.bare)
	_limit(_leaves, int(falling * [0.0, 0.6, 1.0][level]))
	_limit(_specks, [0, 40, SPECKS][level])
	_limit(_birds, [12, FLOCK, FLOCK][level])


func set_season(season: TimeOfYear) -> void:
	_season = season
	_butterflies.visible = _warm and season.flowers
	set_level(_level)


static func _limit(node: MultiMeshInstance3D, most: int) -> void:
	node.set_meta(&"most", most)
	node.multimesh.visible_instance_count = mini(most, node.multimesh.instance_count)


## Geese on the bank and ducks on the water of every pond. Safe on a worker thread.
static func plan(p_course: CourseData) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(p_course.id) + 31
	var out: Array[Dictionary] = []
	for area in p_course.areas:
		if area.surface != Surface.WATER or not Scatter.is_pond(p_course, area.rings[0]):
			continue
		var ring: PackedVector2Array = area.rings[0]
		if Scatter.area_of(ring) < 250.0:
			continue
		for group in clampi(int(Scatter.area_of(ring) / 5000.0), 1, 3):
			_ducks(p_course, ring, rng, out)
			_geese(p_course, ring, rng, out)
	return out


static func _ducks(c: CourseData, ring: PackedVector2Array, rng: RandomNumberGenerator, out: Array[Dictionary]) -> void:
	for attempt in 12:
		var shore := ring[rng.randi() % ring.size()]
		var way := Vector2.from_angle(rng.randf() * TAU)
		var at := shore + way * 6.0
		var fits := Scatter.inside(c, at)
		for k in 8:
			var p := at + Vector2.from_angle(k * TAU / 8.0) * 4.5
			fits = fits and c.surface_at(p.x, p.y) == Surface.WATER
		if not fits:
			continue
		var buffer := PackedFloat32Array()
		for i in rng.randi_range(3, 5):
			var spot := Vector3(rng.randf_range(-1.6, 1.6), 0.0, rng.randf_range(-1.6, 1.6))
			buffer.append_array(Scatter.row(spot, 0.0, rng.randf_range(0.9, 1.1), Color(rng.randf() * 60.0, 0.0, rng.randf_range(1.4, 2.6), 0.16)))
		out.append({ id = "duck", at = c.ground(at.x, at.y), buffer = buffer })
		return


static func _geese(c: CourseData, ring: PackedVector2Array, rng: RandomNumberGenerator, out: Array[Dictionary]) -> void:
	for attempt in 16:
		var at := ring[rng.randi() % ring.size()] + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(5.0, 9.0)
		if not Scatter.inside(c, at) or c.surface_at(at.x, at.y) != Surface.ROUGH or c.normal_at(at.x, at.y).y < 0.97 or Scatter.from_play(c, at) < 22.0:
			continue
		var standing := PackedFloat32Array()
		var grazing := PackedFloat32Array()
		var middle := c.ground(at.x, at.y)
		var way := rng.randf() * TAU
		for i in rng.randi_range(5, 9):
			var p := at + Vector2.from_angle(i * 2.4) * (0.7 * sqrt(i + 0.3)) * rng.randf_range(0.9, 1.4)
			if c.surface_at(p.x, p.y) != Surface.ROUGH or not c.trees_near(p.x, p.y).is_empty():
				continue
			var row := Scatter.row(c.ground(p.x, p.y) - middle, way + rng.randf_range(-1.2, 1.2), rng.randf_range(0.9, 1.08), Color.WHITE)
			if rng.randf() < 0.55:
				grazing.append_array(row)
			else:
				standing.append_array(row)
		out.append({ id = "goose", at = middle, buffer = standing })
		out.append({ id = "goose_grazing", at = middle, buffer = grazing })
		return


func show_plan(p_course: CourseData, made: Array[Dictionary]) -> void:
	course = p_course
	for old in _resting.get_children():
		old.queue_free()
	var standing := ShaderMaterial.new()
	standing.shader = preload("res://render/shaders/plant.gdshader")
	standing.set_shader_parameter(&"animal", 1.0)
	var afloat := ShaderMaterial.new()
	afloat.shader = preload("res://render/shaders/flyer.gdshader")
	afloat.set_shader_parameter(&"banks", 0.0)
	afloat.set_shader_parameter(&"level", 1.0)
	for group in made:
		if group.buffer.is_empty():
			continue
		var node := Scatter.node(Scatter.mesh_of(group.id), afloat if group.id == "duck" else standing, group.buffer, AABB(Vector3(-6, -2, -6), Vector3(12, 4, 12)))
		node.position = group.at
		node.visibility_range_end = 190.0
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_resting.add_child(node)
	_sea = false
	for area in course.areas:
		if area.surface == Surface.WATER and not Scatter.is_pond(course, area.rings[0]):
			_sea = true
	_camera_at = Vector3(INF, 0, 0)


## Flocks follow their own paths; when the camera cuts somewhere else, new ones are already there.
func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera or not course:
		return
	var pos := camera.global_position
	if pos.distance_squared_to(_camera_at) < 60.0 * 60.0:
		return
	_camera_at = pos
	var dir := -camera.global_basis.z
	var ahead := Vector3(dir.x, 0, dir.z).normalized()
	var right := Vector3(-ahead.z, 0, ahead.x)
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var base := pos + ahead * _rng.randf_range(75.0, 100.0) + right * side * _rng.randf_range(12.0, 30.0)
	base.y = course.height_at(base.x, base.z)
	_fill(_birds, base + Vector3.UP * _rng.randf_range(14.0, 20.0), FLOCK, Vector3(8, 3.5, 8), 1.3, 5.2, 34.0, 11.0)
	_fill(_gulls, base + right * -side * 40.0 + Vector3.UP * 20.0, 7 if _sea else 0, Vector3(25, 8, 25), 1.0, 1.7, 40.0, 8.0)
	_fill(_hawks, base - right * side * 70.0 + ahead * 40.0 + Vector3.UP * 48.0, 2, Vector3(20, 8, 20), 1.3, 0.0, 32.0, 8.5)
	var line := pos + ahead * 330.0 + Vector3.UP * 85.0
	var geese := PackedFloat32Array()
	for i in SKEIN:
		var back := absf(i - 4.0)                       # one arm is longer than the other
		geese.append_array(Scatter.row(line + Vector3.UP * back * 0.25, 0.0, 1.35, Color(back * 0.17, 2.6 + _rng.randf() * 0.15, 260.0 + (i - 4.0) * 2.0, 14.5)))
	_set_buffer(_skein, geese)
	_skein.position = Vector3.ZERO
	_skein.custom_aabb = AABB(line - Vector3(400, 60, 400), Vector3(800, 120, 800))
	var near := PackedFloat32Array()
	for i in 10:
		var p := pos + ahead.rotated(Vector3.UP, _rng.randf_range(-0.7, 0.7)) * _rng.randf_range(6.0, 16.0)
		if course.surface_at(p.x, p.z) in [Surface.ROUGH, Surface.DEEP_ROUGH, Surface.WOODS]:
			p.y = course.height_at(p.x, p.z) + _rng.randf_range(0.7, 1.4)
			near.append_array(Scatter.row(p, 0.0, _rng.randf_range(0.9, 1.4), Color(_rng.randf() * 60.0, 7.0 + _rng.randf() * 3.0, _rng.randf_range(0.8, 1.6), 0.9)))
	_set_buffer(_butterflies, near)
	_butterflies.custom_aabb = AABB(pos - Vector3(25, 10, 25), Vector3(50, 20, 50))
	var trees := 0
	for cz in range(-1, 2):
		for cx in range(-1, 2):
			trees += course.trees_near(pos.x + cx * 16.0, pos.z + cz * 16.0).size()
	_leaves.visible = trees > 2 and _leaves.get_meta(&"windy", false)


func _fill(node: MultiMeshInstance3D, at: Vector3, count: int, spread: Vector3, size: float, beats: float, radius: float, speed: float) -> void:
	var buffer := PackedFloat32Array()
	for i in count:
		var off := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()) * spread * 0.5
		buffer.append_array(Scatter.row(at + off, 0.0, size * _rng.randf_range(0.9, 1.15),
			Color(_rng.randf() * 1.2, beats * _rng.randf_range(0.9, 1.1), radius * _rng.randf_range(0.93, 1.07), speed)))
	_set_buffer(node, buffer)
	var reach := Vector3(radius, 15, radius) * 1.2 + spread * 1.5
	node.custom_aabb = AABB(at - reach, reach * 2.0)


static func _set_buffer(node: MultiMeshInstance3D, buffer: PackedFloat32Array) -> void:
	@warning_ignore("integer_division")
	var count := buffer.size() / Trees.FLOATS
	node.multimesh.instance_count = count
	if count > 0:
		node.multimesh.buffer = buffer
	node.multimesh.visible_instance_count = mini(count, node.get_meta(&"most", count))
