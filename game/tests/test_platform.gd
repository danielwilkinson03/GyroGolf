extends TestCase
## The phone piece without a phone: FakePhone stands in for the native plugin.

const PlatformScript := preload("res://platform/platform.gd")


## Same methods and signals as PhonePlugin.kt. Its sensor runs on a thread, as on the phone.
class FakePhone extends Object:
	signal cast_changed(on: bool)
	signal tv_changed(there: bool)
	signal device_changed(thermal: int, battery: int, charging: bool, power_saver: bool)
	signal join_link(text: String)
	signal scan_failed(reason: String)
	signal video_done(error: String)

	var made := 0
	var haptics: Array[String] = []
	var shared := ""
	var tv_calls: Array = []
	var _rows := PackedFloat64Array()
	var _mutex := Mutex.new()
	var _thread: Thread
	var _on := false

	func hasMotion() -> bool:
		return true

	func appVersion() -> String:
		return "0.1"

	func appBuild() -> int:
		return 83

	func startMotion() -> void:
		_on = true
		_thread = Thread.new()
		_thread.start(func() -> void:
			while _on:
				add()
				OS.delay_usec(5000))

	func stopMotion() -> void:
		_on = false
		_thread.wait_to_finish()

	func add() -> void:
		_mutex.lock()
		_rows.append_array([1e8 + made * 5.0, float(made), 0.25, -0.5, 0.0, 9.81, 0.0])
		made += 1
		_mutex.unlock()

	func takeMotion() -> PackedFloat64Array:
		_mutex.lock()
		var out := _rows.duplicate()
		_rows.clear()
		_mutex.unlock()
		return out

	func haptic(kind: String) -> void:
		haptics.append(kind)

	func screens() -> String:
		return "1080x2424, 1920x1080 own picture"

	func startTv(width: int, height: int) -> void:
		tv_calls.append([width, height])

	func stopTv() -> void:
		tv_calls.append("stop")

	func addTvFrame(frame: PackedByteArray) -> void:
		tv_calls.append(frame.size())

	func tvBacklog() -> int:
		return 1

	func openCastPicker() -> bool:
		return true

	func crashReports() -> String:
		return "yesterday: froze"

	func shareFile(path: String) -> bool:
		shared = path
		return true


func _platform(phone: FakePhone) -> Node:
	var p: Node = PlatformScript.new()
	add_child(p)
	p.use_phone(phone)
	return p


func test_no_sample_lost_or_reordered_while_the_game_stutters() -> void:
	var phone := FakePhone.new()
	var p := _platform(phone)
	var got := PackedFloat64Array()
	p.motion.connect(func(samples: PackedFloat64Array) -> void: got.append_array(samples))
	p.start_motion()
	for frame in 40:
		OS.delay_msec(250 if frame % 8 == 7 else 5)
		await tree.process_frame
	phone.stopMotion()
	p._deliver()
	p._moving = false
	check(phone.made > 100, "sensor ran: %d" % phone.made)
	check(got.size() == phone.made * SwingDetector.STRIDE, "got %d numbers for %d samples" % [got.size(), phone.made])
	var in_order := true
	for i in got.size() / SwingDetector.STRIDE:
		in_order = in_order and got[i * SwingDetector.STRIDE + 1] == float(i)
	check(in_order, "samples out of order")
	phone.free()


func test_recording_has_the_fixture_format() -> void:
	var phone := FakePhone.new()
	var p := _platform(phone)
	p._moving = true
	p.start_recording()
	for i in 10:
		phone.add()
	p._process(0.0)
	phone.add() # Not yet delivered when recording stops.
	var path: String = p.stop_recording("full-3/../x")
	p._moving = false
	check(path.begins_with("user://swings/full-3----x-") and path.ends_with(".json"), path)
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(rows.size() == 11, "%d rows" % rows.size())
	check(rows[0] == [0.0, 0.0, 0.25, -0.5, 0.0, 9.81, 0.0], str(rows[0]))
	check(rows[10][0] == 50.0 and rows[10][1] == 10.0, str(rows[10]))
	DirAccess.remove_absolute(path)
	p.start_recording()
	check(p.stop_recording("none") == "", "an empty recording has no file")
	phone.free()


func test_shared_log_has_errors_and_the_last_crash() -> void:
	var phone := FakePhone.new()
	var p := _platform(phone)
	p.log_line("test", "a line to find")
	p.share_logs()
	check(phone.shared.is_absolute_path(), "shared " + phone.shared)
	var text := FileAccess.get_file_as_string(p.SHARED_LOG)
	check(text.contains("[test] a line to find"), "log line missing")
	check(text.contains("yesterday: froze"), "crash report missing")
	phone.free()


func test_log_keeps_errors_and_stays_small() -> void:
	var folder := "user://test-logs"
	var log := AppLog.new(folder)
	log._log_error("f", "x.gd", 7, "code", "it broke", false, 0, [])
	check(log.read_all().contains("ERROR it broke (x.gd:7 f)"), "error missing")
	for i in 30:
		log._log_message("x".repeat(100_000), false)
		OS.delay_msec(2)
	log._log_message("the newest line", false)
	check(DirAccess.get_files_at(folder).size() <= AppLog.KEEP, "too many files")
	check(log.read_all().contains("the newest line"), "newest line missing")
	for i in AppLog.KEEP:
		FileAccess.open(folder.path_join("9999-%d.txt" % i), FileAccess.WRITE)
	log = AppLog.new(folder)
	log._log_message("after the clock was set back", false)
	check(log.read_all().contains("after the clock was set back"), "the log in use was deleted")
	log = null
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)


func test_phone_signals_and_haptics() -> void:
	var phone := FakePhone.new()
	var p := _platform(phone)
	var seen: Array = []
	p.cast_changed.connect(func(on: bool) -> void: seen.append(on))
	p.device_changed.connect(func(info: Dictionary) -> void: seen.append(info))
	p.join_link.connect(func(text: String) -> void: seen.append(text))
	phone.cast_changed.emit(false) # Already off.
	phone.cast_changed.emit(true)
	phone.device_changed.emit(3, 55, false, true)
	phone.join_link.emit("gyrogolf://join?code=A")
	check(p.casting, "casting")
	check(seen == [true, { thermal = 3, battery = 55, charging = false, power_saver = true }, "gyrogolf://join?code=A"], str(seen))
	p.haptic(&"strike")
	p.haptics_on = false
	p.haptic(&"tick")
	check(phone.haptics == ["strike"], str(phone.haptics))
	phone.free()


func test_the_tv_gets_its_own_picture() -> void:
	var phone := FakePhone.new()
	var p := _platform(phone)
	var seen: Array = []
	p.tv_changed.connect(func(there: bool) -> void: seen.append(there))
	phone.tv_changed.emit(false) # Nothing was there.
	phone.tv_changed.emit(true)
	check(seen == [true] and p.has_tv, str(seen))
	p.start_tv(Vector2i(1920, 1080))
	p.add_tv_frame(PackedByteArray([1, 2, 3]))
	check(p.tv_backlog() == 1, "backlog")
	p.stop_tv()
	check(phone.tv_calls == [[1920, 1080], 3, "stop"], str(phone.tv_calls))
	phone.tv_changed.emit(false)
	check(seen == [true, false] and not p.has_tv, "gone")
	phone.free()
