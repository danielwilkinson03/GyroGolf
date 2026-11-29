## GyroGolf, phone-only: the game core (swing detection, physics, rules) runs natively/headless and
## this scene draws it — course, ball flight, broadcast cameras — with the HUD/controls on top. Cast
## the phone's screen to a TV for the big picture.
##
## Desktop runs need the core server: node scripts/core-server.mjs
## Scripted run with screenshots:  godot --path godot -- --auto --shots=<dir> [--course=<id>] [--holes=1]
extends Node3D

var core := CoreLink.new()
var hud := Hud.new()
var course := CourseData.new()
var world: Node3D
var cam := Camera3D.new()
var sun := DirectionalLight3D.new()
var env := Environment.new()
var ball: MeshInstance3D
var ghost: MeshInstance3D
var tracer := MeshInstance3D.new()
var aim_line := MeshInstance3D.new()
var landing_ring: MeshInstance3D
var args := {}
var prefs := {}
var courses: Array = []
var turn: Dictionary = {}
var hole: Dictionary = {}
var units := "yd"
var cam_pos := Vector3(0, 50, 50)
var cam_look := Vector3.ZERO
var cam_target_pos := Vector3(0, 50, 50)
var cam_target_look := Vector3.ZERO
var cam_lerp := 3.0
var flight: Dictionary = {}
var ghost_anim: Dictionary = {}
var intro: Dictionary = {}
var aim_drag := 0.0
var aim_drag_sent := 0.0
var device := {"thermal": 0, "battery": -1, "charging": false, "saver": false, "cast": false}
var frame_ms: Array[float] = []
var perf_t := 0.0
var res_t := 0.0
var start_btn: Button
var smoke_turn_done := false
var shots_dir := ""
var shot_no := 0
var auto_events: Array = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	shots_dir = args.get("shots", "")
	setup_world()
	add_child(core)
	add_child(hud)
	core.event.connect(on_event)
	core.device.connect(on_device)
	hud.action.connect(on_action)
	hud.say("Starting…")
	Engine.max_fps = 60
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)

# ---------------- world ----------------
func setup_world() -> void:
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/sky.gdshader")
	sm.set_shader_parameter("clouds", Tex.noise_tex(512, 0.008, 21))
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_128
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
	env.fog_density = 0.00045
	env.fog_light_color = Color(0.72, 0.8, 0.9)
	env.fog_aerial_perspective = 0.6
	env.fog_sky_affect = 0.15
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	env.adjustment_contrast = 1.04
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun.rotation_degrees = Vector3(-38, -140, 0)
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 400.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.2
	add_child(sun)
	cam.fov = 50; cam.near = 0.05; cam.far = 6000
	add_child(cam)
	ball = sphere(0.0214, Color(1, 1, 1), false)
	ghost = sphere(0.0214, Color(1, 1, 1, 0.45), true)
	ghost.visible = false
	for m in [tracer, aim_line]:
		m.mesh = ImmediateMesh.new()
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
	tracer.material_override = unshaded(Color(1.0, 0.85, 0.35, 0.95))
	aim_line.material_override = unshaded(Color(1, 1, 1, 0.75))
	landing_ring = MeshInstance3D.new()
	var tor := TorusMesh.new(); tor.inner_radius = 0.85; tor.outer_radius = 1.0
	landing_ring.mesh = tor
	landing_ring.material_override = unshaded(Color(1, 1, 1, 0.8))
	landing_ring.visible = false
	add_child(landing_ring)

func sphere(r: float, col: Color, transparent: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new(); s.radius = r; s.height = r * 2
	mi.mesh = s
	var m := StandardMaterial3D.new(); m.albedo_color = col; m.roughness = 0.35
	if transparent: m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	add_child(mi)
	return mi

func unshaded(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	return m

func g(p) -> Vector3: return Vector3(float(p[0]), float(p[2]), -float(p[1]))

func build_course(e: Dictionary) -> void:
	if world: world.queue_free()
	course = CourseData.new()
	if not course.from_event(e):
		hud.banner("Course data error")
		return
	world = Node3D.new()
	add_child(world)
	var t0 := Time.get_ticks_msec()
	CourseBuilder.build(course, world)
	Trees.build(course, world)
	hud.minimap.set_course(course)
	print("GyroGolfRender: built %s in %d ms" % [course.name, Time.get_ticks_msec() - t0])

# ---------------- core events ----------------
func on_event(e: Dictionary) -> void:
	match e.t:
		"coreReady":
			print("GyroGolf: core ready, asking for courses")
			core.cmd({"t": "init"})
		"courses":
			courses = e.list
			prefs = e.prefs
			units = prefs.settings.units
			if args.has("auto"): auto_start()
			else: show_start_menu()
		"loading":
			hud.close_overlay(); hud.show_controls(false); hud.show_game_panels(false); hud.say(e.text)
		"course":
			hud.say("Building the course…")
			await get_tree().process_frame
			build_course(e)
		"loaded":
			hud.say("")
		"hole":
			hole = e
			hud.show_game_panels(true)
			hud.minimap.set_hole(e)
			hud.minimap.balls = []
			hud.minimap.preview = []
			hud.show_controls(false)
			hud.banner("Hole %d · Par %d · %s" % [int(e.number), int(e.par), Hud.dist(float(e.lengthM), units)], 3.5)
			hud.set_wind(e.wind, units)
			ball.position = g(e.tee) + Vector3(0, 0.021, 0)
			ball.visible = true
			start_intro(e)
		"turn":
			turn = e
			hud.stats_t = min(hud.stats_t, 0.01)
			hud.set_turn(e, units)
			hud.show_controls(true)
			hud.say("")
			hud.meter.visible = false
			ball.position = g(e.ball) + Vector3(0, 0.021, 0)
			draw_aim(e.preview if e.preview != null else [])
			hud.minimap.balls = e.balls
			hud.minimap.preview = e.preview if e.preview != null and not e.putting else []
			hud.minimap.queue_redraw()
			cam_address()
			if e.needsCal and not prefs.get("calPrompted", false):
				prefs.calPrompted = true
				hud.banner("Tip: ☰ → Calibrate swing (3 full swings) so power and face read right", 6.0)
			auto_on_turn(e)
			if not smoke_turn_done:
				smoke_turn_done = true
				smoke_report.call_deferred("turn", {"hole": int(e.hole), "club": e.club})
		"swingState":
			if e.state == "cancelled":
				hud.meter.visible = false
				return
			hud.show_controls(false)
			hud.say(e.text)
			hud.meter.visible = true
			if e.state == "arming": hud.meter.set_value(0.0, e.get("target"))
			if e.state == "whiff": core.vibrate(30)
		"meter":
			hud.meter.set_value(float(e.value), e.get("target"))
		"shot":
			hud.say("")
			hud.meter.set_value(float(e.swing.power), e.swing.get("target"))
			draw_aim([])
			hud.minimap.preview = []
			play_flight(e)
		"practice":
			hud.meter.set_value(float(e.swing.power), e.swing.get("target"))
			hud.banner(e.text, 3.5)
			hud.say("")
			if e.ghost != null: play_ghost(e.ghost)
			get_tree().create_timer(2.5).timeout.connect(func(): hud.meter.visible = false)
		"scorecard":
			show_scorecard(e)
		"menu":
			prefs = e.prefs
			show_start_menu()
		"prefs":
			prefs = e.prefs
			units = prefs.settings.units
		"cal":
			show_calibration(e)
		"error":
			push_warning("core: " + str(e.text))
			hud.banner(str(e.text).split("\n")[0], 5.0)

func on_device(e: Dictionary) -> void:
	if e.t == "device":
		for k in e: device[k] = e[k]
		apply_budget()
	elif e.t == "cast":
		device.cast = e.on
		set_tv_layout(e.on)
		hud.banner("Casting to TV — TV layout on" if e.on else "Cast stopped", 2.5)

## TV layout: everything a little bigger so it reads from the sofa; the phone shows the same picture.
func set_tv_layout(on: bool) -> void:
	get_tree().root.content_scale_factor = 1.15 if on else 1.0

## 60 fps normally; 30 when warm (thermal >= 1) or in battery saver. Resolution adapts separately.
func apply_budget() -> void:
	var cap := 30 if int(device.get("thermal", 0)) >= 1 or device.get("saver", false) else 60
	if Engine.max_fps != cap:
		Engine.max_fps = cap
	if int(device.get("thermal", 0)) >= 2 and not device.get("warned", false):
		device.warned = true
		hud.banner("Phone is getting hot — graphics eased. Plug in for long rounds.", 5.0)
	if int(device.get("battery", 100)) >= 0 and int(device.get("battery", 100)) < 20 and not device.get("charging", false) and not device.get("lowWarned", false):
		device.lowWarned = true
		hud.banner("Battery low — plug in for long rounds", 5.0)

# ---------------- input ----------------
func on_action(name: String, arg) -> void:
	match name:
		"aim": core.cmd({"t": "aim", "delta": arg})
		"aimReset": core.cmd({"t": "aimReset"})
		"club": core.cmd({"t": "club", "dir": arg})
		"shape":
			var cur := int(turn.shape[arg]) if turn.has("shape") else 0
			core.cmd({"t": "shape", "key": arg, "v": (cur + 2) % 3 - 1})
		"ready": core.cmd({"t": "ready"}); core.vibrate(20)
		"practice": core.cmd({"t": "practice"})
		"menu": show_pause_menu()

func _unhandled_input(ev: InputEvent) -> void:
	# Drag sideways anywhere on the course to aim (fine control, like turning your stance).
	if hud.controls.visible and ev is InputEventScreenDrag:
		aim_drag += ev.relative.x * 0.06
	elif hud.controls.visible and ev is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		aim_drag += ev.relative.x * 0.06
	if ev is InputEventKey and ev.pressed and hud.meter.visible and not hud.controls.visible:
		# Desktop testing: number keys swing at 10–100 % power.
		if ev.keycode >= KEY_1 and ev.keycode <= KEY_9: core.cmd({"t": "simSwing", "power": (ev.keycode - KEY_0) / 10.0})
		if ev.keycode == KEY_0: core.cmd({"t": "simSwing", "power": 1.0})
		if ev.keycode == KEY_ESCAPE: core.cmd({"t": "cancel"})

# ---------------- cameras ----------------
func cam_address() -> void:
	var b := g(turn.ball)
	var h := deg_to_rad(float(turn.aim))
	var dir := Vector3(sin(h), 0, -cos(h))
	if turn.putting:
		cam_target_pos = b - dir * 3.4 + Vector3(0, 1.35, 0)
		var pin := g(turn.pin)
		cam_target_look = pin.lerp(b, 0.25) + Vector3(0, 0.1, 0)
	else:
		cam_target_pos = b - dir * 7.0 + Vector3(0, 2.5, 0)
		var far := b + dir * 140.0
		far.y = course.height_at(far.x, -far.z) + 6.0
		cam_target_look = far
	cam_lerp = 3.5

func start_intro(e: Dictionary) -> void:
	var pts := [e.tee]
	for p in e.line.slice(1, max(1, e.line.size() - 1)): pts.append([p[0], p[1], course.height_at(p[0], p[1])])
	pts.append(e.pin)
	intro = {"pts": pts, "t": 0.0, "dur": 1.0 if args.has("auto") else 4.5}
	var a := g(pts[0]); var b := g(pts[1])
	cam_pos = a - (b - a).normalized() * 60.0 + Vector3(0, 55, 0)
	cam_look = a.lerp(b, 0.5)
	cam_target_pos = cam_pos; cam_target_look = cam_look

func step_intro(dt: float) -> void:
	intro.t += dt
	var k: float = clamp(intro.t / intro.dur, 0.0, 1.0)
	var pts: Array = intro.pts
	var f := k * (pts.size() - 1)
	var i: int = min(int(f), pts.size() - 2)
	var p := g(pts[i]).lerp(g(pts[i + 1]), f - i)
	var dir := (g(pts[-1]) - g(pts[0])).normalized()
	cam_target_pos = p - dir * 70.0 + Vector3(0, 45, 0)
	cam_target_look = p + dir * 60.0
	cam_lerp = 2.0
	if intro.t >= intro.dur:
		intro = {}
		core.cmd({"t": "introDone"})

func _process(dt: float) -> void:
	frame_ms.append(dt * 1000.0)
	if not intro.is_empty(): step_intro(dt)
	if not flight.is_empty(): step_flight(dt)
	if not ghost_anim.is_empty(): step_ghost(dt)
	if abs(aim_drag - aim_drag_sent) >= 0.5 and Time.get_ticks_msec() % 100 < 34:
		core.cmd({"t": "aim", "delta": snappedf(aim_drag - aim_drag_sent, 0.1)})
		aim_drag_sent = aim_drag
	var k := 1.0 - exp(-cam_lerp * dt)
	cam_pos = cam_pos.lerp(cam_target_pos, k)
	cam_look = cam_look.lerp(cam_target_look, min(1.0, k * 1.3))
	var gy := course.height_at(cam_pos.x, -cam_pos.z) + 0.6 if course.t_cols > 0 else -INF
	if cam_pos.y < gy: cam_pos.y = gy
	if cam_pos.distance_to(cam_look) > 0.01:
		cam.global_transform = Transform3D(Basis(), cam_pos).looking_at(cam_look, Vector3.UP)
	# Keep the ball visible at any distance.
	for b in [ball, ghost]:
		if b.visible: b.scale = Vector3.ONE * max(1.0, cam.global_position.distance_to(b.global_position) * 0.006)
	perf(dt)

# ---------------- ball flight ----------------
func play_flight(e: Dictionary) -> void:
	tracer.mesh.clear_surfaces()
	flight = {"e": e, "path": e.path, "t": 0.0, "i": 0, "end_t": float(e.path[-1][3]), "hold": 0.0}
	var s: Dictionary = e.stats
	var face := fmt_angle(s.face, "open", "closed")
	var path := fmt_angle(s.path, "in-out", "out-in")
	var read := ""
	if abs(float(s.faceRead) - float(s.face)) >= 1.0 or abs(float(s.pathRead) - float(s.path)) >= 1.0:
		read = "  [color=#bbbbbb](read: face %.0f°, path %.0f°)[/color]" % [abs(float(s.faceRead)), abs(float(s.pathRead))]
	hud.show_stats("[b]%s[/b] · Power %d%% · Club %d mph · Ball %d mph · Launch %.1f° · Spin %d rpm\nFace %s · Path %s · Tempo %.1f:1%s" % [e.club, roundi(float(e.swing.power) * 100), roundi(float(s.clubSpeed) * 2.237), roundi(float(s.ballSpeed) * 2.237), float(s.launchDeg), roundi(float(s.spinRpm)), face, path, float(s.tempo), read], 30.0)
	core.vibrate(40)

func step_flight(dt: float) -> void:
	var e: Dictionary = flight.e
	var path: Array = flight.path
	# Rolls play a little faster than real time; flights in real time.
	var speed := 1.0 if flight.t < float(e.landingT if e.landingT != null else 1e9) else 1.6
	flight.t += dt * speed
	var t: float = min(flight.t, flight.end_t)
	while flight.i < path.size() - 2 and float(path[flight.i + 1][3]) < t: flight.i += 1
	var a = path[flight.i]; var b = path[min(flight.i + 1, path.size() - 1)]
	var span: float = max(0.0001, float(b[3]) - float(a[3]))
	var p := g(a).lerp(g(b), clamp((t - float(a[3])) / span, 0.0, 1.0))
	ball.position = p + Vector3(0, 0.021, 0)
	draw_tracer(path, flight.i, p)
	# Broadcast chase: behind and above in the air, then a side-on view of the landing.
	var start := g(path[0])
	var dir := (g(path[-1]) - start); dir.y = 0
	dir = dir.normalized() if dir.length() > 0.5 else Vector3(0, 0, -1)
	if e.putting:
		cam_target_look = p
		cam_lerp = 2.5
	elif e.landingT == null or t < float(e.landingT):
		cam_target_pos = p - dir * 26.0 + Vector3(0, 7.0 + (p.y - start.y) * 0.25, 0)
		cam_target_look = p + dir * 20.0
		cam_lerp = 2.2
	else:
		cam_target_pos = p - dir * 14.0 + dir.cross(Vector3.UP) * 9.0 + Vector3(0, 4.5, 0)
		cam_target_look = p
		cam_lerp = 1.6
	if shots_dir != "" and not flight.has("snapped") and e.landingT != null and t > float(e.landingT) * 0.5 and not e.putting:
		flight.snapped = true
		snap("flight")
	if flight.t >= flight.end_t:
		if flight.hold == 0.0:
			hud.stats_t = 6.0
			ball.position = g(e.rest) + Vector3(0, 0.021, 0)
			hud.banner(e.message, 3.0)
			core.vibrate(60 if e.holed else 25)
			if e.holed: ball.visible = false
		flight.hold += dt
		if flight.hold > (0.4 if args.has("auto") else 2.2):
			flight = {}
			tracer.mesh.clear_surfaces()
			core.cmd({"t": "shotShown"})

func draw_tracer(path: Array, upto: int, cur: Vector3) -> void:
	var im: ImmediateMesh = tracer.mesh
	im.clear_surfaces()
	if upto < 1: return
	var pts: Array[Vector3] = []
	var step: int = max(1, upto / 120)
	for i in range(0, upto + 1, step): pts.append(g(path[i]))
	pts.append(cur)
	ribbon(im, pts, 0.09)

## A camera-facing ribbon through the points (lines are 1 px on phones).
func ribbon(im: ImmediateMesh, pts: Array[Vector3], width: float) -> void:
	if pts.size() < 2: return
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var eye := cam.global_position
	for i in pts.size():
		var p := pts[i]
		var t := (pts[min(i + 1, pts.size() - 1)] - pts[max(i - 1, 0)]).normalized()
		var w: float = width * max(1.0, eye.distance_to(p) * 0.012)
		var side: Vector3 = t.cross((eye - p).normalized()).normalized() * w
		im.surface_add_vertex(p - side)
		im.surface_add_vertex(p + side)
	im.surface_end()

func draw_aim(preview: Array) -> void:
	var im: ImmediateMesh = aim_line.mesh
	im.clear_surfaces()
	landing_ring.visible = false
	if preview.size() < 2: return
	var pts: Array[Vector3] = []
	for p in preview: pts.append(g(p) + Vector3(0, 0.05, 0))
	ribbon(im, pts, 0.07)
	if not turn.get("putting", false):
		var l := pts[-1]
		landing_ring.position = Vector3(l.x, course.height_at(l.x, -l.z) + 0.08, l.z)
		landing_ring.scale = Vector3.ONE * max(1.5, ball.position.distance_to(l) / 40.0)
		landing_ring.visible = true

func play_ghost(path: Array) -> void:
	ghost_anim = {"path": path, "t": 0.0}
	ghost.visible = true

func step_ghost(dt: float) -> void:
	ghost_anim.t += dt
	var path: Array = ghost_anim.path
	var t: float = ghost_anim.t
	var i := 0
	while i < path.size() - 2 and float(path[i + 1][3]) < t: i += 1
	var a = path[i]; var b = path[min(i + 1, path.size() - 1)]
	var span: float = max(0.0001, float(b[3]) - float(a[3]))
	ghost.position = g(a).lerp(g(b), clamp((t - float(a[3])) / span, 0.0, 1.0)) + Vector3(0, 0.021, 0)
	if t > float(path[-1][3]) + 1.2:
		ghost.visible = false
		ghost_anim = {}

# ---------------- menus ----------------
func show_start_menu() -> void:
	hud.show_controls(false)
	hud.show_game_panels(false)
	hud.say("")
	var box := hud.open_overlay("GyroGolf")
	var st: Dictionary = prefs.get("settings", {})
	var sel := {"course": courses[0].id if courses.size() > 0 else "", "difficulty": st.get("difficulty", "normal"), "conditions": st.get("conditions", "live"), "holes": st.get("holes", "all"), "units": st.get("units", "yd")}
	var cr := hud.row(box)
	var ids := courses.map(func(c): return c.id)
	var names := courses.map(func(c): return "%s (%d holes)" % [c.name, int(c.holes)])
	var cb := hud.cycler(cr, "Course", ids, names, sel.course, func(v): sel.course = v)
	cb.custom_minimum_size = Vector2(900, 78)
	var r1 := hud.row(box)
	hud.cycler(r1, "Difficulty", ["easy", "normal", "pro"], ["Easy", "Normal", "Pro"], sel.difficulty, func(v): sel.difficulty = v)
	hud.cycler(r1, "Weather", ["live", "calm", "windy", "wet"], ["Live", "Calm", "Windy", "Wet"], sel.conditions, func(v): sel.conditions = v)
	var r2 := hud.row(box)
	hud.cycler(r2, "Holes", ["all", "front", "back"], ["All", "Front 9", "Back 9"], sel.holes, func(v): sel.holes = v)
	hud.cycler(r2, "Units", ["yd", "m"], ["Yards", "Metres"], sel.units, func(v): sel.units = v)
	if prefs.get("needsCal", false):
		var w := hud.label("Calibrate your swing first (3 full swings) so power and face read right.", 26)
		w.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(w)
	var r3 := hud.row(box)
	r3.add_child(hud.button("Cast to TV", func(): cast(), Vector2(330, 90)))
	r3.add_child(hud.button("Calibrate swing", func(): core.cmd({"t": "calibrate"}), Vector2(330, 90)))
	start_btn = hud.button("Start round", func():
		units = sel.units
		core.cmd({"t": "start", "courseId": sel.course, "difficulty": sel.difficulty, "conditions": sel.conditions, "holes": sel.holes, "units": sel.units}), Vector2(330, 90))
	r3.add_child(start_btn)
	var hint := hud.label("Hold the phone like a club: top of the phone toward the ball, screen facing the target.", 22)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)
	smoke_report.call_deferred("menu", {"courses": courses.map(func(c): return c.name)})

func show_pause_menu() -> void:
	var box := hud.open_overlay("Menu")
	var r := hud.row(box)
	r.add_child(hud.button("Resume", func(): hud.close_overlay(), Vector2(300, 90)))
	r.add_child(hud.button("Cast to TV", func(): cast(), Vector2(300, 90)))
	r.add_child(hud.button("Calibrate", func(): hud.close_overlay(); core.cmd({"t": "calibrate"}), Vector2(300, 90)))
	var r2 := hud.row(box)
	r2.add_child(hud.button("Show FPS", func(): hud.perf_lbl.visible = not hud.perf_lbl.visible, Vector2(300, 90)))
	r2.add_child(hud.button("TV layout", func(): set_tv_layout(get_tree().root.content_scale_factor == 1.0), Vector2(300, 90)))
	r2.add_child(hud.button("Quit round", func(): hud.close_overlay(); core.cmd({"t": "quit"}), Vector2(300, 90)))

func cast() -> void:
	if not core.open_cast():
		hud.banner("Open Quick Settings → Screen cast, and pick your TV", 5.0)

func show_scorecard(e: Dictionary) -> void:
	hud.show_controls(false)
	var box := hud.open_overlay("Round complete" if e.last else "Scorecard")
	var grid := GridContainer.new()
	var holes: Array = e.holes
	grid.columns = holes.size() + 2
	grid.add_theme_constant_override("h_separation", 18)
	var cell := func(t: String, b := false): var l := hud.label(t, 26, b); grid.add_child(l)
	cell.call("Hole", true)
	for h in holes: cell.call(str(int(h.number)), true)
	cell.call("Tot", true)
	cell.call("Par")
	var par := 0
	for h in holes: cell.call(str(int(h.par))); par += int(h.par)
	cell.call(str(par))
	for p in e.totals:
		cell.call(p.name, true)
		for h in holes:
			var sc = e.scores[p.id].get(str(int(h.number)))
			cell.call("–" if sc == null else str(int(sc)))
		cell.call("%d (%s)" % [int(p.strokes), "E" if int(p.toPar) == 0 else "%+d" % int(p.toPar)], true)
	box.add_child(grid)
	var r := hud.row(box)
	r.add_child(hud.button("Main menu" if e.last else "Next hole", func(): hud.close_overlay(); core.cmd({"t": "next"}), Vector2(360, 90)))
	if shots_dir != "": snap.call_deferred("scorecard")
	if args.has("auto"):
		get_tree().create_timer(1.0).timeout.connect(func(): get_tree().quit())

func show_calibration(e: Dictionary) -> void:
	if e.state == "cancelled":
		hud.close_overlay(); return
	var box := hud.open_overlay("Calibrate")
	var t := hud.label("Take 3 full, comfortable swings. This sets what counts as your 100% swing and your “square”.", 26)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD; t.custom_minimum_size = Vector2(1000, 0)
	box.add_child(t)
	var s := hud.label(e.text, 36, true); s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(s)
	if e.get("speeds", []).size() > 0:
		box.add_child(hud.label("  ·  ".join(e.speeds.map(func(x): return "%.1f rad/s" % float(x))), 26))
	if e.state == "done":
		var p: Dictionary = e.prefs
		prefs = p
		box.add_child(hud.label("Full swing = %.1f rad/s · your square: face %s, path %s" % [float(p.refOmega), fmt_angle(p.faceBias, "open", "closed"), fmt_angle(p.pathBias, "in-out", "out-in")], 26))
	var r := hud.row(box)
	r.add_child(hud.button("Done" if e.state == "done" else "Cancel", func():
		if e.state == "done": hud.close_overlay(); if turn.is_empty(): show_start_menu()
		else: core.cmd({"t": "cancel"}), Vector2(300, 90)))

static func fmt_angle(v, pos: String, neg: String) -> String:
	if v == null: return "–"
	var f := float(v)
	return "square" if abs(f) < 0.5 else "%.1f° %s" % [abs(f), pos if f > 0 else neg]

# ---------------- perf, resolution, logging ----------------
func perf(dt: float) -> void:
	perf_t += dt
	res_t += dt
	if res_t >= 3.0 and frame_ms.size() > 30:
		res_t = 0.0
		var s := frame_ms.duplicate(); s.sort()
		var p95: float = s[int(s.size() * 0.95)]
		var budget := 1000.0 / Engine.max_fps
		var vp := get_viewport()
		# Dynamic resolution: drop quickly when frames run long, recover slowly.
		if p95 > budget * 1.35 and vp.scaling_3d_scale > 0.6: vp.scaling_3d_scale = max(0.6, vp.scaling_3d_scale - 0.05)
		elif p95 < budget * 1.08 and vp.scaling_3d_scale < 1.0: vp.scaling_3d_scale = min(1.0, vp.scaling_3d_scale + 0.025)
	if perf_t >= 5.0 and frame_ms.size() > 10:
		perf_t = 0.0
		var s := frame_ms.duplicate(); s.sort()
		var avg := 0.0
		for f in s: avg += f
		avg /= s.size()
		var d := {
			"fps": roundi(1000.0 / avg), "p50": snappedf(s[s.size() / 2], 0.1), "p95": snappedf(s[int(s.size() * 0.95)], 0.1),
			"cpuMs": snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.1),
			"gpuMs": snappedf(RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()), 0.1),
			"draws": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			"tris": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
			"scale": snappedf(get_viewport().scaling_3d_scale, 0.01), "fpsCap": Engine.max_fps,
			"cast": device.get("cast", false), "hole": int(hole.get("number", 0)),
			"coreReady": core.is_ready, "menu": hud.overlay.visible,
			"vramMb": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0),
			"texMb": int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0),
		}
		hud.perf_lbl.text = "%d fps · p95 %.1f ms · gpu %.1f ms · %dk tris · %d draws · scale %.2f · thermal %s · battery %s%% · %s" % [d.fps, d.p95, d.gpuMs, d.tris / 1000, d.draws, d.scale, str(device.get("thermal", "?")), str(device.get("battery", "?")), "casting" if d.cast else "not casting"]
		core.log_perf(d)
		frame_ms.clear()

# ---------------- smoke test (CI emulator + phones) ----------------
## One logcat line per milestone (tag GyroGolfSmoke): whether the key UI is fully on screen, in
## screen pixels, so scripts/smoke-android.sh can check it and tap the real buttons.
func smoke_report(stage: String, extra: Dictionary) -> void:
	for i in 3: await get_tree().process_frame
	var d := {"stage": stage}
	d.merge(extra)
	if stage == "menu":
		d.overlay = hud.on_screen(hud.overlay)
		d.start = hud.on_screen(start_btn)
	elif stage == "turn":
		d.ready = hud.on_screen(hud.ready_btn)
		d.minimap = hud.on_screen(hud.minimap)
		d.club = hud.on_screen(hud.club_lbl)
	var ok := true
	for k in d:
		if typeof(d[k]) == TYPE_DICTIONARY and d[k].has("ok") and not d[k].ok: ok = false
	d.ok = ok
	var line := JSON.stringify(d)
	if core.plugin: core.plugin.smoke(line)
	print("GyroGolfSmoke: ", line)
	if shots_dir != "": await snap("smoke-" + stage)
	# Desktop smoke run (--smoke): press Start like a player would, quit once hole 1 is up.
	if args.has("smoke"):
		if stage == "menu": start_btn.pressed.emit()
		elif stage == "turn": get_tree().quit(0 if ok else 2)

# ---------------- scripted run (desktop tests + screenshots) ----------------
func auto_start() -> void:
	var id: String = args.get("course", courses[0].id)
	core.cmd({"t": "start", "courseId": id, "conditions": "calm", "holes": "all", "difficulty": "normal", "units": "yd"})

func auto_on_turn(e: Dictionary) -> void:
	if not args.has("auto"): return
	if int(e.hole) > int(args.get("holes", "1")):
		get_tree().quit(); return
	await get_tree().create_timer(1.2).timeout
	if shots_dir != "": snap("putt" if e.putting else "address")
	core.cmd({"t": "ready"})
	await get_tree().create_timer(0.3).timeout
	var p: float = float(e.target) if e.putting and e.target != null else (float(e.powerHint) if e.powerHint != null else 1.0)
	core.cmd({"t": "simSwing", "power": p})

func snap(tag: String) -> void:
	await RenderingServer.frame_post_draw
	shot_no += 1
	var path := "%s/%02d-%s.png" % [shots_dir, shot_no, tag]
	DirAccess.make_dir_recursive_absolute(shots_dir)
	get_viewport().get_texture().get_image().save_png(path)
	print("GyroGolfRender: saved ", path)
