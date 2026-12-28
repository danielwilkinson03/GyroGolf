class_name HoleItems
extends Node3D
## The flag, the cup and the tee markers of the hole being played. Uses the finished models from
## assets/items when they are there, and simple shapes until then.

const POLE := 2.13            ## metres, the height the ball physics uses

var course: CourseData


func show_hole(hole: HoleData, weather: WeatherState) -> void:
	for child in get_children():
		child.queue_free()
	var flag := _item("flagstick")
	if not flag:
		flag = _plain_flag()
	flag.position = course.pin_position(hole)
	var wind := weather.wind_vector()
	if wind.length() > 0.1:                         # the cloth hangs along +x and points where the wind blows
		flag.rotation.y = atan2(-wind.z, wind.x)
	add_child(flag)
	var cup := _item("cup")
	if cup:
		cup.position = flag.position
		add_child(cup)
	var out := (hole.line[1] - hole.line[0]).normalized()
	for tee in hole.tees:
		for side: float in [-2.6, 2.6]:
			var marker := _item("tee_marker")
			if not marker:
				marker = _plain_marker()
			var at := tee + out.orthogonal() * side + out * 0.6
			marker.position = course.ground(at.x, at.y)
			marker.rotation.y = atan2(-out.x, -out.y)
			add_child(marker)


static func _item(name: String) -> Node3D:
	var path := "res://assets/items/%s.glb" % name
	return load(path).instantiate() if ResourceLoader.exists(path) else null


static func _plain_flag() -> Node3D:
	var root := Node3D.new()
	var pole := MeshInstance3D.new()
	var tube := CylinderMesh.new()
	tube.top_radius = 0.009
	tube.bottom_radius = 0.009
	tube.height = POLE
	pole.mesh = tube
	pole.position.y = POLE * 0.5
	pole.material_override = _paint(Color(0.92, 0.92, 0.88))
	root.add_child(pole)
	var cloth := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.5, 0.36)
	cloth.mesh = quad
	cloth.position = Vector3(0.25, POLE - 0.2, 0)
	cloth.material_override = _paint(Color(0.75, 0.06, 0.05))
	cloth.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
	root.add_child(cloth)
	return root


static func _plain_marker() -> Node3D:
	var ball := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.07
	mesh.height = 0.14
	ball.mesh = mesh
	ball.position.y = 0.05
	ball.material_override = _paint(Color(0.85, 0.85, 0.82))
	var root := Node3D.new()
	root.add_child(ball)
	return root


static func _paint(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.5
	return m
