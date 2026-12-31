extends Node
## Autoload `Platform`: everything that needs the phone itself. On a computer it only logs and records.
## The other half is the native plugin in /android, PhonePlugin.kt.

## SwingDetector.STRIDE numbers per sample, in time order, never dropped while the game draws.
signal motion(samples: PackedFloat64Array)
signal cast_changed(casting: bool)
## A TV on which the game may draw a picture of its own came or went. Android offers that for most ways
## of casting and for a cable; other TVs only copy the phone's screen.
signal tv_changed(there: bool)
## {thermal: 0..6, battery: 0..100, charging: bool, power_saver: bool}
signal device_changed(info: Dictionary)
## A link opened the app, or a QR code was scanned, with this join text. Anyone can make one.
signal join_link(text: String)
## The QR scanner could not open.
signal scan_failed
## The video is saved, or why it isn't; "" is good news.
signal video_done(error: String)

const LOG_FOLDER := "user://logs"
const SWING_FOLDER := "user://swings"
const SHARED_LOG := "user://gyrogolf-log.txt"

var casting := false
var has_tv := false
var has_motion := false
var haptics_on := true
var recording := false

var _phone: Object
var _log := AppLog.new(LOG_FOLDER)
var _moving := false
var _recorded := PackedFloat64Array()
var _samples := 0
var _first_ms := 0.0
var _last_ms := 0.0
var _longest_gap_ms := 0.0


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	OS.add_logger(_log)
	if not Engine.has_singleton("GyroGolfPhone"):
		log_line("app", _about() + ", no phone plugin")
		return
	use_phone(Engine.get_singleton("GyroGolfPhone"))
	# App connects to the signals above during this first frame.
	await get_tree().process_frame
	_phone.refresh()


func _exit_tree() -> void:
	OS.remove_logger(_log)


func _process(_delta: float) -> void:
	if _moving:
		_deliver()


## The native plugin, or a stand-in for it in tests.
func use_phone(phone: Object) -> void:
	_phone = phone
	has_motion = phone.hasMotion()
	log_line("app", "%s, gyroscope: %s" % [_about(), has_motion])
	phone.connect(&"cast_changed", func(on: bool) -> void:
		if on == casting:
			return
		casting = on
		log_line("cast", "on" if on else "off")
		if on:
			log_line("cast", "screens: " + phone.screens())
		cast_changed.emit(on))
	phone.connect(&"tv_changed", func(there: bool) -> void:
		if there == has_tv:
			return
		has_tv = there
		log_line("tv", "there" if there else "gone")
		tv_changed.emit(there))
	phone.connect(&"device_changed", func(thermal: int, battery: int, charging: bool, power_saver: bool) -> void:
		log_line("device", "heat %d, battery %d%%, charging %s, power saver %s" % [thermal, battery, charging, power_saver])
		device_changed.emit({ thermal = thermal, battery = battery, charging = charging, power_saver = power_saver }))
	phone.connect(&"join_link", func(text: String) -> void:
		log_line("join", "link received")
		join_link.emit(text))
	phone.connect(&"video_done", func(error: String) -> void:
		log_line("video", "saved" if error == "" else "failed: " + error)
		video_done.emit("" if error == "" else "The video could not be saved."))
	phone.connect(&"scan_failed", func(reason: String) -> void:
		log_line("join", "scanner failed: " + reason)
		scan_failed.emit())


func start_motion() -> void:
	if _moving or not has_motion:
		return
	_moving = true
	_samples = 0
	_longest_gap_ms = 0.0
	_phone.startMotion()


func stop_motion() -> void:
	if not _moving:
		return
	_moving = false
	_phone.stopMotion()
	if _samples > 1:
		log_line("motion", "%d samples, %.0f a second, longest gap %.1f ms" % [_samples, (_samples - 1) * 1000.0 / (_last_ms - _first_ms), _longest_gap_ms])
	else:
		log_line("motion", "%d samples" % _samples)


## kind: tick, address, strike, error.
func haptic(kind: StringName) -> void:
	if _phone and haptics_on:
		_phone.haptic(String(kind))


## The game's own picture on the TV instead of a copy of the phone. Then add_tv_frame for each picture,
## packed by game/tv/tv_pack.gdshader.
func start_tv(size: Vector2i) -> void:
	log_line("tv", "own picture, %dx%d" % [size.x, size.y])
	if _phone:
		_phone.startTv(size.x, size.y)


func stop_tv() -> void:
	log_line("tv", "own picture ended")
	if _phone:
		_phone.stopTv()


func add_tv_frame(frame: PackedByteArray) -> void:
	if _phone:
		_phone.addTvFrame(frame)


## Pictures handed over but not yet on the TV.
func tv_backlog() -> int:
	return _phone.tvBacklog() if _phone else 0


## Opens Android's "Cast screen" picker. False if there is none.
func open_cast_picker() -> bool:
	var opened: bool = _phone != null and _phone.openCastPicker()
	log_line("cast", "picker opened: %s" % opened)
	return opened


## Opens Google's QR scanner. The answer is `join_link`, `scan_failed`, or nothing if the player goes back.
func scan_join_code() -> void:
	if _phone:
		_phone.scanCode()
	else:
		scan_failed.emit()


## Adds a line to the app's own log file. No names, places or network details.
func log_line(tag: String, text: String) -> void:
	# AppLog saves everything that is printed.
	print("[%s] %s" % [tag, text])


## Opens the share sheet with everything needed to find a fault, in one text file.
func share_logs() -> void:
	var text := _about() + "\n\n"
	if _phone:
		text += "===== How the app last ended =====\n%s\n" % _phone.crashReports()
	if _save(SHARED_LOG, text + _log.read_all()):
		share_file(SHARED_LOG)


func share_file(path: String) -> void:
	if path == "":
		return
	var shared: bool = _phone != null and _phone.shareFile(ProjectSettings.globalize_path(path))
	log_line("share", "%s, share sheet opened: %s" % [path.get_file(), shared])


## Starts an MP4. Then add_video_frame for every picture, finish_video, and wait for `video_done`.
## `sound` is the whole track. A finished video is also put in the phone's gallery.
func start_video(path: String, size: Vector2i, fps: int, sound: PackedVector2Array, sound_rate: int) -> bool:
	var ok: bool = _phone != null and _phone.startVideo(ProjectSettings.globalize_path(path), size.x, size.y, fps, sound.to_byte_array(), sound_rate)
	log_line("video", "%dx%d, started: %s" % [size.x, size.y, ok])
	return ok


## `pixels`: four bytes each, RGBA, top row first.
func add_video_frame(pixels: PackedByteArray) -> void:
	_phone.addVideoFrame(pixels)


## Frames handed over but not yet encoded.
func video_backlog() -> int:
	return _phone.videoBacklog()


func finish_video() -> void:
	_phone.finishVideo()


func cancel_video() -> void:
	_phone.cancelVideo()


## Lets the player choose where a file goes on the phone. done(path) gets a path for FileAccess, or ""
## if they went back.
func choose_save(file_name: String, done: Callable) -> void:
	_choose(file_name, DisplayServer.FILE_DIALOG_MODE_SAVE_FILE, done)


func choose_open(done: Callable) -> void:
	_choose("", DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, done)


## Android's own file picker. It hands over the one file that was picked, so the app needs no
## permission for the phone's storage.
func _choose(file_name: String, mode: DisplayServer.FileDialogMode, done: Callable) -> void:
	var answer := func(ok: bool, paths: PackedStringArray, _filter: int) -> void:
		log_line("file", "chosen: %s" % ok)
		done.call(paths[0] if ok and paths.size() else "")
	if not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE) \
			or DisplayServer.file_dialog_show("", "", file_name, false, mode, PackedStringArray(), answer) != OK:
		log_line("file", "no file picker")
		done.call("")


## Grows with every published build.
func app_build() -> int:
	return _phone.appBuild() if _phone else 0


## Keeps raw samples between start and stop; stop returns the saved file's path, or "" if there were none.
func start_recording() -> void:
	_recorded.clear()
	recording = true


## The format of test/fixtures/swings, so a recording can become a test. label: such as "full-3".
func stop_recording(label: String) -> String:
	if _moving:
		_deliver()
	recording = false
	var rows := PackedStringArray()
	for i in range(0, _recorded.size(), SwingDetector.STRIDE):
		var row := PackedStringArray([String.num(_recorded[i] - _recorded[0], 3)])
		for k in range(1, SwingDetector.STRIDE):
			row.append(String.num(_recorded[i + k], 5))
		rows.append("[%s]" % ",".join(row))
	_recorded.clear()
	log_line("motion", "recorded %d samples" % rows.size())
	if rows.is_empty():
		return ""
	DirAccess.make_dir_recursive_absolute(SWING_FOLDER)
	var time := Time.get_datetime_string_from_system().replace(":", "").replace("T", "-")
	var path := "%s/%s-%s-%s.json" % [SWING_FOLDER, _slug(label), _slug(OS.get_model_name()), time]
	return path if _save(path, "[%s]" % ",\n".join(rows)) else ""


func _deliver() -> void:
	var samples: PackedFloat64Array = _phone.takeMotion()
	if samples.is_empty():
		return
	for i in range(0, samples.size(), SwingDetector.STRIDE):
		if _samples == 0:
			_first_ms = samples[i]
		else:
			_longest_gap_ms = maxf(_longest_gap_ms, samples[i] - _last_ms)
		_last_ms = samples[i]
		_samples += 1
	if recording:
		_recorded.append_array(samples)
	motion.emit(samples)


func _about() -> String:
	return "GyroGolf %s on %s, Android %s, %s" % [_phone.appVersion() if _phone else "dev", OS.get_model_name(), OS.get_version(), RenderingServer.get_video_adapter_name()]


func _save(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		log_line("app", "could not save %s" % path.get_file())
		return false
	file.store_string(text)
	return true


## Safe as part of a file name.
static func _slug(text: String) -> String:
	var slug := ""
	for c in text.to_lower().left(40):
		slug += c if c in "abcdefghijklmnopqrstuvwxyz0123456789" else "-"
	return slug
