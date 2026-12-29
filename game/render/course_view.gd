class_name CourseView
extends Node3D
## Draws the course: ground, grass, trees, water, sky, weather.
## The camera and the ball belong to ShotStage, not here.

signal progress(fraction: float)

const AFTER_CAMERA := 100     ## process priority: what follows the camera moves after the stage has placed it

## Drawing with OpenGL on a real graphics chip, as a browser does. The argument shows that look on a computer.
static var in_browser := OS.has_feature("web") or "--browser-look" in OS.get_cmdline_user_args()

var course: CourseData

var _ground: GroundData
var _light := SkyLight.new()
var _terrain: Terrain
var _grass: Grass
var _trees: Trees
var _falling := Falling.new()
var _items := HoleItems.new()
var _clouds := Clouds.new()
var _beams := Sunbeams.new()
var _wildlife := Wildlife.new()
var _company := Company.new()
var _undergrowth: Undergrowth
var _weather := WeatherState.new()
var _quality := &"high"
var _loader: Thread
var _work := BackgroundWork.new()
var _share := 0.0             ## written by the worker thread, read by the loading screen


func _init() -> void:
	add_child(_light)
	add_child(_falling)
	for node: Node in [_items, _clouds, _beams, _wildlife, _company, _work]:
		add_child(node)
	_set_sky(_weather)


## The app can close, or a round end, while a course is still being built.
func _exit_tree() -> void:
	if _loader:
		_loader.wait_to_finish()
		_loader = null


## Awaitable; spread over frames so the loading screen keeps moving.
func load_course(p_course: CourseData) -> void:
	for old: Node in [_terrain, _grass, _trees, _undergrowth]:
		if old:
			old.queue_free()
	_terrain = null
	_grass = null
	_trees = null
	_undergrowth = null
	course = p_course
	progress.emit(0.05)
	await get_tree().process_frame
	_trees = Trees.new()
	_terrain = Terrain.new()
	_grass = Grass.new()
	_undergrowth = Undergrowth.new()
	_trees.to_sun = _light.to_sun
	for node: Node3D in [_terrain, _grass, _trees, _undergrowth]:
		add_child(node)
	progress.emit(0.15)
	_ground = GroundData.new(course)
	# One for each job: two threads adding to the same Dictionary can crash.
	var made := {}
	var dressed := {}
	_share = 0.0
	# A thread of its own, because it waits for jobs in the worker pool and a pool worker that waits can block them.
	_loader = Thread.new()
	_loader.start(func() -> void:
		var planting := WorkerThreadPool.add_task(func() -> void: made.far = _trees.plan(course))
		var dressing := WorkerThreadPool.add_task(func() -> void:
			dressed.plants = Undergrowth.plan(course)
			dressed.animals = Wildlife.plan(course)
			dressed.house = Company.plan(course))
		_ground.build(func(f: float) -> void: _share = f * 0.8)
		WorkerThreadPool.wait_for_task_completion(planting)
		WorkerThreadPool.wait_for_task_completion(dressing)
		made.shade = _ground.shade_image(_light.to_sun))
	while _loader.is_alive():
		progress.emit(0.15 + 0.8 * _share)
		await get_tree().process_frame
	_loader.wait_to_finish()
	_loader = null
	_ground.publish()
	_ground.publish_shade(made.shade)
	_terrain.course = course
	_grass.course = course
	_trees.show_plan(course, made.far)
	_items.course = course
	_beams.course = course
	_undergrowth.show_plan(dressed.plants)
	_wildlife.show_plan(course, dressed.animals)
	_company.show_plan(course, dressed.house)
	set_quality(_quality)
	progress.emit(1.0)
	await get_tree().process_frame


func set_weather(weather: WeatherState) -> void:
	var before := _light.to_sun
	_weather = weather
	_set_sky(weather)
	_falling.apply(weather)
	_items.turn_flag(weather)
	if _trees:
		_trees.to_sun = _light.to_sun
	if _ground and before.dot(_light.to_sun) < 0.9999:
		var ground := _ground
		var made := {}
		await _work.run(func() -> void: made.shade = ground.shade_image(_light.to_sun))
		if ground == _ground:
			_ground.publish_shade(made.shade)


func _set_sky(w: WeatherState) -> void:
	_light.apply(w)
	var id := SkyLight.look_for(w)
	var look: Dictionary = SkyLight.LOOKS[id]
	_clouds.apply(w, id, _light.to_sun, look.sun * look.lit, look.shade, look.haze)
	_beams.apply(w, id, _light.to_sun, look.sun)
	_wildlife.apply(w, id, _light.to_sun, look.sun)
	_company.apply(w)


## Move the flag and markers to this hole.
func show_hole(hole: HoleData) -> void:
	_items.show_hole(hole, _weather)
	_company.show_hole(hole)


## Round events, for what reacts to play. STUB: group 9.
func handle_event(_name: StringName, _data: Dictionary) -> void:
	pass


## Each frame while a shot plays, 0 = impact. STUB: group 9.
func shot_time(_t: float) -> void:
	pass


## low, medium or high. The game lowers it when the phone gets hot or slow.
func set_quality(level: StringName) -> void:
	_quality = level
	var step := maxi([&"low", &"medium", &"high"].find(level), 0)
	# Every phone with a proper graphics chip runs on Vulkan, and a browser always on OpenGL. OpenGL in the app
	# means an emulator drawing on the processor, which would need seconds for one full picture.
	var plain := RenderingServer.get_current_rendering_method() == "gl_compatibility" and not in_browser
	if plain:
		step = 0
		if is_inside_tree():
			get_viewport().msaa_3d = Viewport.MSAA_DISABLED
			get_viewport().anisotropic_filtering_level = Viewport.ANISOTROPY_DISABLED
		_light.sun.shadow_enabled = false
		_light.hide_rays()
		if _undergrowth:
			_undergrowth.hide()
		if _grass:
			_grass.hide()
			_grass.set_process(false)
	if _grass:
		_grass.density = [0.25, 0.5, 1.0][step]
	if _trees:
		_trees.set_reach([0.55, 0.75, 1.0][step])
	if _undergrowth:
		_undergrowth.set_reach([0.4, 0.75, 1.0][step])
	_wildlife.set_level(step)
	_company.set_level(step)
	_beams.allowed = step > 0
	_light.set_shadow_reach([50.0, 70.0, 85.0][step])
	if in_browser:
		# OpenGL adds a light with shadows in a second pass that doubles the drawing and comes out too bright.
		# The precomputed tree shade takes over everywhere instead.
		_light.sun.shadow_enabled = false
		_light.set_shadow_reach([-50.0, -70.0, -85.0][step])
	if is_inside_tree():
		get_viewport().scaling_3d_scale = 0.35 if plain else [0.7, 0.8, 1.0][step]
