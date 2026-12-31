class_name HoleItems
extends Node3D
## The flag, the cup, the tee markers and the course furniture of the hole being played.

## Back tee first, as painted on most courses.
const TEE_COLORS: Array[Color] = [
	Color(0.05, 0.05, 0.06), Color(0.04, 0.12, 0.45), Color(0.9, 0.9, 0.88), Color(0.85, 0.6, 0.08), Color(0.6, 0.04, 0.04),
]
const POSTS := { "yardage_post_100": 91.44, "yardage_post": 137.16, "yardage_post_200": 182.88 }

const POLE_WIDTH := 0.019

var course: CourseData
var _flag: Node3D
var _poles: Array[Node] = []


func _init() -> void:
	process_priority = CourseView.AFTER_CAMERA


func show_hole(hole: HoleData, weather: WeatherState) -> void:
	for child in get_children():
		child.queue_free()
	var pin := course.pin_position(hole)
	# The ground shader leaves this circle open, so the liner and a dropping ball can be seen.
	RenderingServer.global_shader_parameter_set(&"course_cup", Vector3(pin.x, pin.z, 0.053))
	_flag = _item("flagstick", pin, Vector2.UP)
	_poles = _flag.find_children("lod*", "MeshInstance3D")
	var cloth := _flag.find_child("flag") as MeshInstance3D
	var material := ShaderMaterial.new()
	material.shader = preload("res://render/shaders/flag.gdshader")
	material.set_shader_parameter(&"albedo", (cloth.mesh.surface_get_material(0) as BaseMaterial3D).albedo_texture)
	cloth.material_override = material
	turn_flag(weather)
	_item("cup", pin, Vector2.UP)
	var out := (hole.line[1] - hole.line[0]).normalized()
	for i in hole.tees.size():
		if i > 0 and hole.tees[i].distance_to(hole.tees[i - 1]) < 1.0:
			continue # two sets on the scorecard share these markers
		_markers(hole.tees[i] + out * 0.6, out, TEE_COLORS[mini(i, TEE_COLORS.size() - 1)])
	_tee_furniture(hole.tees[0], out)
	_posts(hole)
	_rakes(hole)


## A pole is thinner than a pixel from most of the fairway, so it widens with distance to stay in sight.
func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not _flag or not camera:
		return
	# Real pixels: the visible rect is in the units of the menus.
	var pixel := camera.global_position.distance_to(_flag.position) * 2.0 * tan(deg_to_rad(camera.fov) * 0.5) / (get_viewport().get_texture().get_height() * get_viewport().scaling_3d_scale)
	var wide := clampf(pixel * 1.3 / POLE_WIDTH, 1.0, 8.0)
	for part: MeshInstance3D in _poles:
		part.scale = Vector3(wide, 1.0, wide)


## The cloth hangs along +x and points where the wind blows.
func turn_flag(weather: WeatherState) -> void:
	var wind := weather.wind_vector()
	if _flag and wind.length() > 0.1:
		_flag.rotation.y = atan2(-wind.z, wind.x)


func _item(id: String, at: Vector3, facing: Vector2) -> Node3D:
	var node: Node3D = load("res://assets/items/%s.glb" % id).instantiate()
	node.position = at
	node.rotation.y = atan2(-facing.x, -facing.y)
	add_child(node)
	return node


func _markers(tee: Vector2, out: Vector2, color: Color) -> void:
	for side: float in [-2.6, 2.6]:
		var at := tee + out.orthogonal() * side
		var marker := _item("tee_marker", course.ground(at.x, at.y), out)
		for part: MeshInstance3D in marker.find_children("*", "MeshInstance3D"):
			var paint: BaseMaterial3D = part.mesh.surface_get_material(0).duplicate()
			paint.albedo_color = color
			part.material_override = paint


## A bench, a bin and a ball washer in a row beside the back tee, facing it.
func _tee_furniture(tee: Vector2, out: Vector2) -> void:
	for side: float in [1.0, -1.0]:
		var across := out.orthogonal() * side
		for away in range(5, 13):
			var middle := tee + across * away - out * 1.0
			var spots: Array[Vector2] = [middle, middle + out * 1.6, middle - out * 1.5]
			if spots.all(_is_free):
				_item("bench", course.ground(spots[0].x, spots[0].y), -across)
				_item("ball_washer", course.ground(spots[1].x, spots[1].y), -across)
				_item("bin", course.ground(spots[2].x, spots[2].y), -across)
				return


## Distance posts just off the fairway, measured to the flag.
func _posts(hole: HoleData) -> void:
	for id: String in POSTS:
		if hole.par < 4 or hole.length_m < POSTS[id] + 60.0:
			continue
		for i in range(hole.line.size() - 2, -1, -1):
			var a := hole.line[i]
			var b := hole.line[i + 1]
			if a.distance_to(hole.pin) < POSTS[id]:
				continue
			var cut := Geometry2D.segment_intersects_circle(a, b, hole.pin, POSTS[id])
			if cut >= 0.0:
				_post(id, a.lerp(b, cut), (b - a).normalized())
			break


func _post(id: String, from: Vector2, along: Vector2) -> void:
	for off in range(8, 45):
		var at := from + along.orthogonal() * off
		if _is_free(at):
			_item(id, course.ground(at.x, at.y), -along)
			return


## One rake beside every bunker near this hole.
func _rakes(hole: HoleData) -> void:
	for area in course.areas:
		if area.surface != Surface.BUNKER:
			continue
		var ring: PackedVector2Array = area.rings[0]
		var middle := Vector2.ZERO
		for p in ring:
			middle += p / ring.size()
		var near := false
		for i in hole.line.size() - 1:
			near = near or Geometry2D.get_closest_point_to_segment(middle, hole.line[i], hole.line[i + 1]).distance_to(middle) < 45.0
		if not near:
			continue
		for i in ring.size():
			var out := (ring[i] - middle).normalized()
			var at := ring[i] + out * 1.2
			var along := out.orthogonal()
			if _is_free(at) and _is_free(at + along) and _is_free(at - along):
				_item("bunker_rake", course.ground(at.x, at.y), along)
				break


## Rough, close to level and with room between the trees.
func _is_free(p: Vector2) -> bool:
	if course.surface_at(p.x, p.y) != Surface.ROUGH or course.normal_at(p.x, p.y).y < 0.95:
		return false
	for i in course.trees_near(p.x, p.y):
		var o := i * CourseData.TREE_STRIDE
		if Vector2(course.trees[o], course.trees[o + 1]).distance_to(p) < 2.0:
			return false
	return true
