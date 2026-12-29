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


func test_a_course_behind_a_menu_is_not_drawn() -> void:
	_begin()
	guard.watch(0.02, true, false)
	check(get_viewport().disable_3d and OS.low_processor_usage_mode, "nothing drawn that nobody sees")
	_play(16.7, 8)
	check(levels.is_empty(), "an easy menu doesn't raise the quality")
	guard.watch(0.02, false, false)
	check(not get_viewport().disable_3d and not OS.low_processor_usage_mode, "back when the menu closes")
