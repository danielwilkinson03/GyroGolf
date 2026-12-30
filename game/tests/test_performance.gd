extends TestCase

var guard: PerformanceGuard
var levels: Array = []


func _begin() -> void:
	guard = PerformanceGuard.new()
	guard.set_process(false)
	add_child(guard)
	guard.quality_changed.connect(func(level: StringName) -> void: levels.append(level))


func _play(frame_ms: float, windows: int) -> void:
	for i in int(windows * PerformanceGuard.WINDOW_SECONDS * 1000.0 / frame_ms) + windows:
		guard._process(frame_ms / 1000.0)


func test_slow_phone_drops_quality_once_per_window() -> void:
	_begin()
	_play(30.0, 1)
	check(levels == [&"low"], "dropped: %s" % [levels])
	_play(30.0, 3)
	check(levels == [&"low"], "low is the lowest")


func test_fast_phone_climbs_slowly() -> void:
	_begin()
	_play(16.7, 4)
	check(levels.is_empty(), "not yet")
	_play(16.7, 4)
	check(levels == [&"high"], "climbed: %s" % [levels])


func test_hot_phone_gets_fewer_frames() -> void:
	_begin()
	guard.device_changed({ thermal = 3, power_saver = false })
	check(Engine.max_fps == 30, "30 when hot")
	_play(33.4, 1)
	check(levels == [&"low"], "and simpler pictures")
	guard.device_changed({ thermal = 0, power_saver = false })
	check(Engine.max_fps == 60, "60 when cool")


func test_chosen_quality_is_left_alone() -> void:
	_begin()
	guard.auto = false
	_play(50.0, 3)
	check(levels.is_empty(), "unchanged")


func test_a_still_picture_is_drawn_less_often() -> void:
	_begin()
	guard.watch(4.0, false, false)
	check(Engine.max_fps == 60, "not at once")
	guard.watch(2.0, false, false)
	check(Engine.max_fps == 30, "30 when nothing happens")
	_play(33.4, 8)
	check(levels.is_empty(), "which says nothing about the phone's speed")
	guard.stir()
	guard.watch(0.02, false, false)
	check(Engine.max_fps == 60, "60 again as soon as something happens")
	guard.watch(20.0, false, true)
	check(Engine.max_fps == 60, "and during a shot or a swing")


func test_a_tv_keeps_getting_pictures() -> void:
	_begin()
	var tv := SubViewport.new()
	add_child(tv)
	guard.watch(0.02, true, false)
	guard.draw_on(tv)
	check(not OS.low_processor_usage_mode, "a still menu would leave an old picture on the TV")
	check(tv.disable_3d and get_viewport().disable_3d, "but the course is not drawn behind it")
	guard.watch(20.0, true, false)
	check(Engine.max_fps == 30, "and it is drawn less often")
	guard.watch(0.02, false, true)
	check(not tv.disable_3d and get_viewport().disable_3d, "the course is on the TV only")
	guard.draw_on(null)
	check(not get_viewport().disable_3d, "and back on the phone")
	guard.watch(0.02, true, false)
	check(OS.low_processor_usage_mode, "where still menus cost nothing")
	guard.watch(0.02, false, false)


func test_a_slow_phone_is_noticed_between_rests() -> void:
	_begin()
	for shot in 4:
		guard.watch(20.0, false, false)
		_play(33.4, 1)
		guard.stir()
		guard.watch(0.02, false, true)
		for i in 100:
			guard._process(0.04)
	check(levels == [&"low"], "four slow shots of 4 seconds: %s" % [levels])
	guard.watch(0.02, false, false)


func test_a_course_behind_a_menu_is_not_drawn() -> void:
	_begin()
	guard.watch(0.02, true, false)
	check(get_viewport().disable_3d and OS.low_processor_usage_mode, "nothing drawn that nobody sees")
	_play(16.7, 8)
	check(levels.is_empty(), "an easy menu doesn't raise the quality")
	guard.watch(0.02, false, false)
	check(not get_viewport().disable_3d and not OS.low_processor_usage_mode, "back when the menu closes")


func test_a_hot_phone_gets_simpler_pictures_at_rest_too() -> void:
	_begin()
	guard.device_changed({ thermal = 3, power_saver = false })
	guard.watch(20.0, false, false)
	_play(33.4, 1)
	check(levels == [&"low"], "while aiming: %s" % [levels])
	guard._set_level(2)
	levels.clear()
	guard.watch(0.02, true, false)
	_play(16.7, 1)
	check(levels == [&"medium"], "and in a menu: %s" % [levels])
	guard.device_changed({ thermal = 0, power_saver = false })
	guard.watch(0.02, false, false)


func test_videos_are_full_hd_on_sharper_screens() -> void:
	var root := Window.new()
	for short: int in [720, 1080, 1344, 1440]:
		root.size = Vector2i(short, short * 2)
		var most := minf(1.0, CourseView.MOST_LINES / short)
		root.scaling_3d_scale = most
		check(ReplayVideo._pick_size(root).x == 1920 or _emulator(), "high at %d" % short)
		root.scaling_3d_scale = most * 0.8
		check(ReplayVideo._pick_size(root).x == 1280 or _emulator(), "medium at %d" % short)
	root.free()


func _emulator() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"
