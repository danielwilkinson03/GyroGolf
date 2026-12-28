class_name CourseView
extends Node3D
## Draws the course: ground, grass, trees, water, sky, weather. STUB, owned by the graphics piece.
## The camera and the ball belong to ShotStage, not here.

signal progress(fraction: float)

var course: CourseData


## Awaitable; spread over frames so the loading screen keeps moving.
func load_course(p_course: CourseData) -> void:
	course = p_course
	for child in get_children():
		child.queue_free()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.75, 0.95)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.5
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	add_child(sun)
	var ground := MeshInstance3D.new()
	ground.mesh = _ground_mesh()
	add_child(ground)
	progress.emit(1.0)
	await get_tree().process_frame


func set_weather(_weather: WeatherState) -> void:
	pass


## Move the flag and markers to this hole and favour detail near it.
func show_hole(_hole: HoleData) -> void:
	pass


## low, medium or high. The game lowers it when the phone gets hot or slow.
func set_quality(_level: StringName) -> void:
	pass


func _ground_mesh() -> ArrayMesh:
	const COLORS := [Color(0.35, 0.4, 0.25), Color(0.28, 0.5, 0.2), Color(0.15, 0.35, 0.15), Color(0.35, 0.65, 0.25), Color(0.4, 0.7, 0.3), Color(0.38, 0.68, 0.3), Color(0.45, 0.78, 0.38), Color(0.9, 0.84, 0.62), Color(0.2, 0.42, 0.7), Color(0.6, 0.6, 0.58), Color(0.24, 0.42, 0.18)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in course.rows:
		for c in course.cols:
			var x := course.origin.x + c * course.cell
			var z := course.origin.y + r * course.cell
			st.set_color(COLORS[course.surface_at(x, z)])
			st.set_normal(course.normal_at(x, z))
			st.add_vertex(Vector3(x, course.heights[r * course.cols + c], z))
	for r in course.rows - 1:
		for c in course.cols - 1:
			var i := r * course.cols + c
			for k: int in [i, i + 1, i + course.cols, i + 1, i + course.cols + 1, i + course.cols]:
				st.add_index(k)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 1.0
	st.set_material(m)
	return st.commit()
