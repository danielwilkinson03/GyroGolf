class_name CourseView
extends Node3D
## Draws the course: ground, grass, trees, water, sky, weather.
## The camera and the ball belong to ShotStage, not here.

signal progress(fraction: float)

const MOST_LINES := 1080.0
const AFTER_CAMERA := 100     ## process priority: what follows the camera moves after the stage has placed it

var course: CourseData
var date := 0.0                ## seconds since 1970, for tests and pictures; 0 = today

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
var _crowd := Crowd.new()
var _undergrowth: Undergrowth
var _weather := WeatherState.new()
var _season := TimeOfYear.new()
var _quality := &"high"
var _share_of_pixels := 1.0
var _loader: Thread
var _work := BackgroundWork.new()
var _share := 0.0             ## written by the worker thread, read by the loading screen


func _init() -> void:
	add_child(_light)
	add_child(_falling)
	for node: Node in [_items, _clouds, _beams, _wildlife, _company, _crowd, _work]:
		add_child(node)
	_crowd.visibility_changed.connect(_set_grass)
	_set_sky(_weather)


## Again each time the picture moves between the phone and the TV.
func _enter_tree() -> void:
	get_viewport().size_changed.connect(_set_resolution)
	set_quality(_quality)


## The app can close, or a round end, while a course is still being built.
func _exit_tree() -> void:
	get_viewport().size_changed.disconnect(_set_resolution)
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
	_season = TimeOfYear.at(date if date else Time.get_unix_time_from_system(), course.lat, course.lon, course.altitude_m, course.climate)
	_season.publish()
	_ground = GroundData.new(course, _season)
	# One for each job: two threads adding to the same Dictionary can crash.
	var made := {}
	var dressed := {}
	_share = 0.0
	# A thread of its own, because it waits for jobs in the worker pool and a pool worker that waits can block them.
	_loader = Thread.new()
	_loader.start(func() -> void:
		var planting := WorkerThreadPool.add_task(func() -> void: made.far = _trees.plan(course), true)
		var dressing := WorkerThreadPool.add_task(func() -> void:
			dressed.plants = Undergrowth.plan(course)
			dressed.animals = Wildlife.plan(course)
			dressed.house = Company.plan(course), true)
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
	_undergrowth.set_season(_season)
	_wildlife.set_season(_season)
	_wildlife.show_plan(course, dressed.animals)
	_company.show_plan(course, dressed.house)
	_crowd.set_course(course)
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
	_crowd.apply(w)


## Move the flag and markers to this hole.
func show_hole(hole: HoleData) -> void:
	_items.show_hole(hole, _weather)
	_company.show_hole(hole)
	_crowd.show_hole(hole, _company.spots())


## Every event of the round, after show_hole.
func handle_event(name: StringName, data: Dictionary) -> void:
	_crowd.handle_event(name, data)


## Each frame while a shot plays, 0 = impact.
func shot_time(t: float) -> void:
	_crowd.shot_time(t)


## Each frame while a shot is shown again; `shot` is null when that ends.
func replay_moved(shot: ShotResult, t: float) -> void:
	_crowd.replay_moved(shot, t)


## On a hole with spectators the farthest ring of grass blades goes, so both fit in what a phone can draw.
func _set_grass() -> void:
	if _grass:
		_grass.density = { &"low": 0.25, &"medium": 0.5 }.get(_quality, 0.5 if _crowd.visible else 1.0)


## low, medium or high. The game lowers it when the phone gets hot or slow.
func set_quality(level: StringName) -> void:
	_quality = level
	var step := maxi([&"low", &"medium", &"high"].find(level), 0)
	# Every phone with a proper graphics chip runs on Vulkan. OpenGL means an emulator drawing on the processor,
	# which would need seconds for one full picture.
	var plain := RenderingServer.get_current_rendering_method() == "gl_compatibility"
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
	_crowd.set_level(step)
	_set_grass()
	if _trees:
		_trees.set_reach([0.55, 0.75, 1.0][step])
	if _undergrowth:
		_undergrowth.set_reach([0.4, 0.75, 1.0][step])
	_wildlife.set_level(step)
	_company.set_level(step)
	_beams.allowed = step > 0
	_light.set_shadow_reach([50.0, 70.0, 85.0][step])
	if is_inside_tree():
		_share_of_pixels = 0.35 if plain else [0.7, 0.8, 1.0][step]
		_set_resolution()


## A television shows no more than 1080 lines, and on a phone nobody can see more, so sharper screens don't pay for it.
func _set_resolution() -> void:
	var size := get_viewport().get_texture().get_size()
	var short := minf(size.x, size.y)
	get_viewport().scaling_3d_scale = _share_of_pixels * minf(1.0, MOST_LINES / maxf(short, 1.0))
