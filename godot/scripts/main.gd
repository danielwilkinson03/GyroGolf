## GyroGolf renderer preview: loads a course, builds it, and flies broadcast-style cameras around the
## holes. Tap / click / D-pad: next view; long press or Back: next hole.
## Screenshot mode (CI and side-by-side comparisons):
##   godot --path godot -- --shot=<dir> [--course=<id>] [--holes=1,2] [--views=tee,landing,green]
extends Node3D

const VIEWS := ["tee", "landing", "green", "aerial"]

var course := CourseData.new()
var cam := Camera3D.new()
var sun := DirectionalLight3D.new()
var grass := Grass.new()
var label := Label.new()
var hole_i := 0
var view_i := 0
var from_xf: Transform3D
var to_xf: Transform3D
var blend := 1.0
var auto_t := 0.0
var args := {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var t0 := Time.get_ticks_msec()
	var id: String = args.get("course", "")
	if id == "":
		var idx = JSON.parse_string(FileAccess.get_file_as_string("res://courses/index.json"))
		id = idx[0].id
	if not course.load_course("res://courses/" + id):
		push_error("could not load course " + id)
		get_tree().quit(1)
		return
	setup_world()
	var world := Node3D.new()
	add_child(world)
	CourseBuilder.build(course, world)
	Trees.build(course, world)
	# Grass tufts are still being tuned (they read as dark specks): off unless --grass.
	if args.has("grass"):
		grass.setup(course)
		add_child(grass)
	else:
		grass.free()
		grass = null
	add_child(cam)
	cam.fov = 50
	cam.near = 0.1
	cam.far = 4000
	setup_ui()
	print("GyroGolfRender: built %s in %d ms (%d trees)" % [course.name, Time.get_ticks_msec() - t0, course.trees.size() / 5])
	go_to(0, 0, true)
	if args.has("shot"):
		screenshots.call_deferred()

func setup_world() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/sky.gdshader")
	sm.set_shader_parameter("clouds", Tex.noise_tex(512, 0.008, 21))
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.1
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.05
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.00055
	env.fog_light_color = Color(0.72, 0.8, 0.9)
	env.fog_aerial_perspective = 0.6
	env.fog_sky_affect = 0.15
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.04
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# Mid-afternoon sun from the south-west.
	sun.rotation_degrees = Vector3(-38, -140, 0)
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 450.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.2
	add_child(sun)

func setup_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	label.position = Vector2(24, 18)
	label.add_theme_font_size_override("font_size", 26)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	label.add_theme_constant_override("outline_size", 6)
	layer.add_child(label)

# ---------------- cameras ----------------
func ground(x: float, y: float) -> float: return course.height_at(x, y)

func view_xf(hole: Dictionary, view: String) -> Transform3D:
	var tee := Vector2(hole.tees[0][0], hole.tees[0][1])
	var pin := Vector2(hole.pin[0], hole.pin[1])
	var line: Array = hole.line
	var land := Vector2(line[1][0], line[1][1]) if line.size() > 2 else tee.lerp(pin, 0.6)
	var dir := (land - tee).normalized()
	var eye: Vector3
	var look: Vector3
	match view:
		"tee": # behind the player on the tee, like the TV game's stance camera
			var e := tee - dir * 9.0
			eye = CourseData.to_godot(e.x, e.y, ground(e.x, e.y) + 2.6)
			var l := tee + dir * 170.0
			look = CourseData.to_godot(l.x, l.y, ground(l.x, l.y) + 3.0)
		"landing":
			var d2 := (pin - land).normalized()
			var e := land - d2 * 22.0 + d2.orthogonal() * 4.0
			eye = CourseData.to_godot(e.x, e.y, ground(e.x, e.y) + 4.5)
			look = CourseData.to_godot(pin.x, pin.y, ground(pin.x, pin.y) + 1.0)
		"green":
			var d3 := (pin - land).normalized()
			var e := pin - d3 * 24.0 - d3.orthogonal() * 7.0
			eye = CourseData.to_godot(e.x, e.y, ground(e.x, e.y) + 3.2)
			look = CourseData.to_godot(pin.x, pin.y, ground(pin.x, pin.y) + 0.6)
		_: # aerial
			var e := tee - dir * 70.0
			eye = CourseData.to_godot(e.x, e.y, ground(e.x, e.y) + 75.0)
			var mid := tee.lerp(pin, 0.55)
			look = CourseData.to_godot(mid.x, mid.y, ground(mid.x, mid.y))
	return Transform3D(Basis(), eye).looking_at(look, Vector3.UP)

func go_to(h: int, v: int, instant := false) -> void:
	hole_i = posmod(h, course.holes.size())
	view_i = posmod(v, VIEWS.size())
	from_xf = cam.global_transform
	to_xf = view_xf(course.holes[hole_i], VIEWS[view_i])
	blend = 1.0 if instant else 0.0
	if instant:
		cam.global_transform = to_xf
	if grass: grass.follow(to_xf.origin, true)
	auto_t = 0.0

func _process(delta: float) -> void:
	if blend < 1.0:
		blend = min(1.0, blend + delta / 2.5)
		var k := blend * blend * (3.0 - 2.0 * blend)
		cam.global_transform = Transform3D(from_xf.basis.slerp(to_xf.basis, k), from_xf.origin.lerp(to_xf.origin, k))
	if not args.has("shot"):
		auto_t += delta
		if auto_t > 7.0:
			if view_i == VIEWS.size() - 1: go_to(hole_i + 1, 0)
			else: go_to(hole_i, view_i + 1)
	var h: Dictionary = course.holes[hole_i]
	label.text = "%s · Hole %d · Par %d · %s view · %d fps" % [course.name, int(h.number), int(h.par), VIEWS[view_i], Engine.get_frames_per_second()]

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and e.pressed:
		go_to(hole_i, view_i + 1)
	elif e.is_action_pressed("ui_accept") or e.is_action_pressed("ui_right"):
		go_to(hole_i, view_i + 1)
	elif e.is_action_pressed("ui_left"):
		go_to(hole_i, view_i - 1)
	elif e.is_action_pressed("ui_down") or e.is_action_pressed("ui_cancel"):
		go_to(hole_i + 1, 0)
	elif e.is_action_pressed("ui_up"):
		go_to(hole_i - 1, 0)

# ---------------- screenshots ----------------
func screenshots() -> void:
	var dir: String = args.shot
	DirAccess.make_dir_recursive_absolute(dir)
	var holes: Array = Array(args.get("holes", "1").split(",")).map(func(s): return int(s))
	var views: Array = Array(args.get("views", "tee,landing,green").split(","))
	label.visible = args.has("label")
	for hn in holes:
		for v in views:
			var hi := course.holes.find(course.holes.filter(func(x): return int(x.number) == hn)[0])
			go_to(hi, VIEWS.find(v), true)
			for f in 12:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			var path := "%s/hole%d-%s.png" % [dir, hn, v]
			img.save_png(path)
			print("GyroGolfRender: saved ", path)
	get_tree().quit()
