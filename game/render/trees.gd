class_name Trees
extends Node3D
## All trees and bushes. Near ones are full models in three detail levels, regrouped as the camera moves so
## that each species needs only a few draw calls. Beyond that every tree is one flat picture.

## Model height and crown radius (metres, as in art/nature/trees.py), leaf picture and bark.
const SPECIES := {
	oak_a = [14.0, 6.4, "broad_a", "broad"], oak_b = [15.0, 5.0, "broad_a", "broad"],
	lime_a = [15.0, 4.0, "broad_b", "broad"], lime_b = [14.0, 3.0, "broad_b", "broad"],
	spruce_a = [16.0, 3.4, "spruce", "conifer"], spruce_b = [15.0, 2.5, "spruce", "conifer"],
	pine_a = [20.0, 4.2, "pine", "conifer"], pine_b = [19.0, 3.4, "pine", "conifer"],
	palm_a = [11.0, 2.9, "palm", "palm"], palm_b = [9.0, 2.6, "palm", "palm"],
	bush_a = [1.8, 1.15, "bush", "broad"], bush_b = [1.5, 0.95, "bush", "broad"],
}
## CourseData tree kind -> species that can stand for it.
const KINDS: Array[Array] = [[0, 1, 2, 3], [4, 5], [8, 9], [10, 11], [6, 7]]
const LEAF_FALL := { broad_a = 1.0, broad_b = 1.0, bush = BUSHES_THAT_CHANGE }    ## leaf picture -> share that change with the seasons
const BUSHES_THAT_CHANGE := 0.6
const OWN := 0.96                ## keeps a tree's random number below the next picture's number in impostor.gdshader
const CELL := 32.0
const LOD_ENDS: Array[float] = [32.0, 95.0, 200.0]
const SHADOW_END := 90.0     ## farther trees use the shade picture from GroundData
const NEAREST := 16           ## at most this many trees at full detail
const FLOATS := 20            ## transform + colour + custom data

var course: CourseData
var _pos := PackedVector3Array()
var _species := PackedInt32Array()
var _data := PackedFloat32Array()
var _tall := PackedFloat32Array()
var to_sun := Vector3.UP: set = _set_to_sun
var _cells := {}
var _groups: Array[MultiMeshInstance3D] = []      ## three per species, then one shadow caster per species
var _shadows: Array[MultiMeshInstance3D] = []
var _far: MultiMeshInstance3D
var _reach := 1.0
var _last := Vector3(INF, 0, 0)
var _last_dir := Vector3.ZERO
var _task := -1
var _ready_buffers: Array[PackedFloat32Array] = []


func _init() -> void:
	process_priority = CourseView.AFTER_CAMERA
	for id: String in SPECIES:
		var scene: Node = load("res://assets/nature/%s.glb" % id).instantiate()
		var leaves := _leaves(SPECIES[id][2])
		var bark := _bark(SPECIES[id][3], LEAF_FALL.get(SPECIES[id][2], 0.0))
		for lod in 3:
			var source: MeshInstance3D = scene.find_child("lod%d" % lod)
			var mesh: ArrayMesh = source.mesh.duplicate()
			for s in mesh.get_surface_count():
				var is_leaf := mesh.surface_get_material(s).resource_name.begins_with("leaves")
				mesh.surface_set_material(s, leaves if is_leaf else bark)
			var node := MultiMeshInstance3D.new()
			node.multimesh = _multimesh(mesh)
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.custom_aabb = AABB(Vector3(-5000, -500, -5000), Vector3(10000, 1500, 10000))
			add_child(node)
			_groups.append(node)
			if lod == 2:
				_shadows.append(_shadow_caster(mesh, SPECIES[id][2], leaves))
				add_child(_shadows[-1])
		scene.free()
	_groups.append_array(_shadows)
	_far = MultiMeshInstance3D.new()
	var quad := QuadMesh.new()
	_far.multimesh = _multimesh(quad)
	var material := ShaderMaterial.new()
	material.shader = preload("res://render/shaders/impostor.gdshader")
	material.set_shader_parameter(&"albedo", preload("res://assets/nature/impostor_albedo.png"))
	material.set_shader_parameter(&"normal", preload("res://assets/nature/impostor_normal.jpg"))
	material.set_shader_parameter(&"bushes", BUSHES_THAT_CHANGE)
	_far.material_override = material
	_far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_far.custom_aabb = AABB(Vector3(-5000, -500, -5000), Vector3(10000, 1500, 10000))
	add_child(_far)
	set_reach(1.0)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## 1 is full quality; lower values switch to simpler trees sooner.
func set_reach(value: float) -> void:
	_reach = value
	_far.material_override.set_shader_parameter(&"near", LOD_ENDS[2] * _reach)
	_last = Vector3(INF, 0, 0)


## Chooses a model for every tree. Slow; safe on a worker thread.
func plan(p_course: CourseData) -> PackedFloat32Array:
	var sizes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/nature/impostors.json"))
	var ids := SPECIES.keys()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(p_course.id)
	var all := p_course.trees.duplicate()
	all.append_array(_scenery(p_course, rng))
	var far := PackedFloat32Array()
	for o in range(0, all.size(), CourseData.TREE_STRIDE):
		var x := all[o]
		var z := all[o + 1]
		var h := all[o + 2]
		var r := all[o + 3]
		var options: Array = KINDS[clampi(int(all[o + 4]), 0, KINDS.size() - 1)]
		var best: int = options[0]
		var off := INF
		for s: int in options:
			var model: Array = SPECIES[ids[s]]
			var miss := absf(log((r / h) / (model[1] / model[0]))) + rng.randf() * 0.5
			if miss < off:
				off = miss
				best = s
		var id: String = ids[best]
		var wide: float = r / SPECIES[id][1]
		var tall: float = h / SPECIES[id][0]
		var turn := rng.randf() * TAU
		var y := p_course.height_at(x, z) + far_hills(p_course, x, z) - 0.05
		var tone := rng.randf_range(0.78, 1.18)
		var warm := rng.randf_range(-0.02, 0.14)
		var tint := Vector3(tone * (1.0 + warm), tone, tone * (1.0 - warm))
		var own := fposmod(turn * 7.7, 1.0)          # decides when it turns, and to which colour
		var c := cos(turn)
		var s1 := sin(turn)
		var i := _pos.size()
		_pos.append(Vector3(x, y, z))
		_species.append(best)
		_tall.append(h)
		_data.append_array([c * wide, 0, s1 * wide, x, 0, tall, 0, y, -s1 * wide, 0, c * wide, z, 1, 1, 1, 1, tint.x, tint.y, tint.z, own])
		var w: float = sizes[id].width * wide
		var hh: float = sizes[id].height * tall
		far.append_array([c * w, 0, s1, x, 0, hh, 0, y, -s1 * w, 0, c, z, 1, 1, 1, 1, tint.x, tint.y, tint.z, best + own * OWN])
		var key := Vector2i(floori(x / CELL), floori(z / CELL))
		if not _cells.has(key):
			_cells[key] = PackedInt32Array()
		_cells[key].append(i)
	return far


func show_plan(p_course: CourseData, far: PackedFloat32Array) -> void:
	course = p_course
	@warning_ignore("integer_division")
	_far.multimesh.instance_count = far.size() / FLOATS
	if not far.is_empty():
		_far.multimesh.buffer = far
	_last = Vector3(INF, 0, 0)


## The same hills as in course.gdshaderinc. Keep them equal.
static func far_hills(c: CourseData, x: float, z: float) -> float:
	var hi := c.origin + c.size_m()
	var away := Vector2(maxf(maxf(c.origin.x - x, x - hi.x), 0.0), maxf(maxf(c.origin.y - z, z - hi.y), 0.0)).length()
	if away <= 0.0 or _edge_surface(c, x, z) == Surface.WATER:
		return 0.0
	var w := clampf(away / 500.0, 0.0, 1.0)
	return w * w * (14.0 + 11.0 * sin(x * 0.0061 + 1.3) * sin(z * 0.0052) + 7.0 * sin(x * 0.0137 + z * 0.0093))


## What lies at the edge of the map nearest to a point outside it. The sea goes on past the edge.
static func _edge_surface(c: CourseData, x: float, z: float) -> int:
	return c.surface_at(clampf(x, c.origin.x + 0.5, c.origin.x + (c.s_cols - 0.5) * c.s_cell), clampf(z, c.origin.y + 0.5, c.origin.y + (c.s_rows - 0.5) * c.s_cell))


## Woodland beyond the mapped ground, so the course does not end in an empty field.
static func _scenery(c: CourseData, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var noise := FastNoiseLite.new()
	noise.seed = 4
	noise.frequency = 0.004
	var share := PackedInt32Array([0, 0, 0, 0, 0])
	for i in c.tree_count():
		share[clampi(int(c.trees[i * CourseData.TREE_STRIDE + 4]), 0, 4)] += 1
	if c.tree_count() < 40:
		return out                                 # an open links stays open
	var box := Rect2(c.origin, c.size_m())
	var wide := box.grow(650.0)
	var desert := c.climate == "desert"             # a few low trees and bushes
	for i in 2500 if desert else 500 if c.climate == "links" else 9000:
		var p := wide.position + Vector2(rng.randf(), rng.randf()) * wide.size
		if box.grow(8.0).has_point(p) or noise.get_noise_2d(p.x, p.y) < 0.02 or _edge_surface(c, p.x, p.y) == Surface.WATER:
			continue
		var pick := rng.randi_range(0, c.tree_count() - 1)
		var kind := int(c.trees[pick * CourseData.TREE_STRIDE + 4])
		if kind == 3:
			kind = 0
		var h := rng.randf_range(2.5, 7.0) if desert else rng.randf_range(7.0, 22.0)
		out.append_array([p.x, p.y, h, h * [0.3, 0.19, 0.25, 0.5, 0.2][kind] * rng.randf_range(0.75, 1.4), kind])
	return out


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera or not course:
		return
	var pos := camera.global_position
	var dir := -camera.global_basis.z
	var cut := not pos.distance_squared_to(_last) < 400.0 or dir.dot(_last_dir) < 0.9
	if _task >= 0:
		if not cut and not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_upload()
	if pos.distance_squared_to(_last) < 9.0 and dir.dot(_last_dir) > 0.985:
		return
	_last = pos
	_last_dir = dir
	var work := _regroup.bind(pos, dir, half_view(camera) + 0.35, to_sun)
	if cut:                                        # a new camera cannot wait a frame for its trees
		work.call()
		_upload()
	else:
		_task = WorkerThreadPool.add_task(work)


func _set_to_sun(value: Vector3) -> void:
	to_sun = value
	_last = Vector3(INF, 0, 0)


func _upload() -> void:
	for i in _groups.size():
		var mm := _groups[i].multimesh
		@warning_ignore("integer_division")
		var count := _ready_buffers[i].size() / FLOATS
		mm.visible_instance_count = 0
		if mm.instance_count < count:
			mm.instance_count = count + 24
		if count > 0:
			var buffer := _ready_buffers[i]
			buffer.resize(mm.instance_count * FLOATS)
			mm.buffer = buffer
		mm.visible_instance_count = count


## Set while a video, which is wide, is filmed on an upright phone.
static var film_aspect := 0.0


## How many times as wide as tall the picture is.
static func aspect(camera: Camera3D) -> float:
	return maxf(camera.get_viewport().get_visible_rect().size.aspect(), film_aspect)


## The angle from the middle of the picture to its corners, upright or wide.
static func half_view(camera: Camera3D) -> float:
	return atan(tan(deg_to_rad(camera.fov) * 0.5) * Vector2(aspect(camera), 1.0).length())


## `spread`: how far to either side trees are needed, in radians.
func _regroup(pos: Vector3, dir: Vector3, spread: float, sun: Vector3) -> void:
	var buffers: Array[PackedFloat32Array] = []
	buffers.resize(_groups.size())
	var end := LOD_ENDS[2] * _reach
	var flat := Vector2(dir.x, dir.z)
	var narrow := flat.length() > 0.6
	flat = flat.normalized()
	var limit := cos(minf(spread, 2.6))
	var shade_end := SHADOW_END * _reach
	var shade := -Vector2(sun.x, sun.z) / maxf(sun.y, 0.1)        # where the shadow of a one metre tree ends
	var near := []
	var reach := ceili(end / CELL)
	var home := Vector2i(floori(pos.x / CELL), floori(pos.z / CELL))
	for cz in range(-reach, reach + 1):
		for cx in range(-reach, reach + 1):
			var key := home + Vector2i(cx, cz)
			if not _cells.has(key):
				continue
			for i: int in _cells[key]:
				var d := Vector2(_pos[i].x - pos.x, _pos[i].z - pos.z)
				var dist := d.length()
				var seen := not narrow or dist < 45.0 or d.dot(flat) >= dist * limit
				# A tree behind you still casts its evening shadow into the picture.
				var tip := d + shade * _tall[i]
				var tip_seen := not narrow or tip.dot(flat) >= tip.length() * limit
				if (seen and dist < shade_end) or (tip_seen and dist < shade_end + 60.0 and tip.length() < shade_end):
					buffers[SPECIES.size() * 3 + _species[i]].append_array(_data.slice(i * FLOATS, (i + 1) * FLOATS))
				if not seen or dist > end + 3.0:
					continue
				if dist < LOD_ENDS[0] * _reach:
					near.append(Vector2(dist, i))
				else:
					var lod := 1 if dist < LOD_ENDS[1] * _reach else 2
					buffers[_species[i] * 3 + lod].append_array(_data.slice(i * FLOATS, (i + 1) * FLOATS))
	near.sort()
	for k in near.size():
		var i := int(near[k].y)
		buffers[_species[i] * 3 + (0 if k < NEAREST else 1)].append_array(_data.slice(i * FLOATS, (i + 1) * FLOATS))
	_ready_buffers = buffers


static func _multimesh(mesh: Mesh) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	# Always white, but without it OpenGL multiplies the models' colours by whatever is in memory.
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	return mm


## The simplest model stands in for the tree in the shadow pass, which would otherwise cost more than the picture.
static func _shadow_caster(mesh: ArrayMesh, atlas: String, leaves: Material) -> MultiMeshInstance3D:
	var simple: ArrayMesh = mesh.duplicate()
	var m := ShaderMaterial.new()
	m.shader = preload("res://render/shaders/leaf_shadow.gdshader")
	m.set_shader_parameter(&"albedo", load("res://assets/nature/%s_albedo.png" % atlas))
	_winter(m, atlas)
	for s in simple.get_surface_count():
		if simple.surface_get_material(s) == leaves:
			simple.surface_set_material(s, m)
	var node := MultiMeshInstance3D.new()
	node.multimesh = _multimesh(simple)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	node.custom_aabb = AABB(Vector3(-5000, -500, -5000), Vector3(10000, 1500, 10000))
	return node


static func _leaves(atlas: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://render/shaders/leaves.gdshader")
	m.set_shader_parameter(&"albedo", load("res://assets/nature/%s_albedo.png" % atlas))
	m.set_shader_parameter(&"normal", load("res://assets/nature/%s_normal.png" % atlas))
	_winter(m, atlas)
	m.set_shader_parameter(&"fill", 0.5 if atlas == "spruce" else 0.28)
	return m


static func _winter(m: ShaderMaterial, atlas: String) -> void:
	if LEAF_FALL.has(atlas):
		m.set_shader_parameter(&"bare", load("res://assets/nature/%s_bare_albedo.png" % atlas))
		m.set_shader_parameter(&"changes", LEAF_FALL[atlas])


static func _bark(kind: String, changes: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://render/shaders/bark.gdshader")
	m.set_shader_parameter(&"albedo", load("res://assets/nature/bark_%s_albedo.jpg" % kind))
	m.set_shader_parameter(&"normal", load("res://assets/nature/bark_%s_normal.jpg" % kind))
	m.set_shader_parameter(&"changes", changes)
	return m
