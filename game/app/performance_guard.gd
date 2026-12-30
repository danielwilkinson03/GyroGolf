class_name PerformanceGuard
extends Node
## Keeps the game smooth and the phone cool when picture quality is "auto", and writes a line to the
## log every 10 seconds so a slow or hot phone can be diagnosed from "Send logs".

signal quality_changed(level: StringName)

const LEVELS: Array[StringName] = [&"low", &"medium", &"high"]
const WINDOW_SECONDS := 10.0
const REST_AFTER := 5.0        ## seconds without a touch or an event before a still picture is drawn less often
const HOT := 2                 ## Android's "moderate": the phone has started slowing itself down

var auto := true
var picture: Viewport          ## where the course is drawn, unless that is the phone's own screen
var level := 1
var thermal := 0
var power_saver := false

var _frames: PackedFloat32Array = []   ## how long each took, only of those that show how well the game runs
var _seconds := 0.0                ## of those frames
var _report_in := WINDOW_SECONDS
var _good_windows := 0
var _still := 0.0
var _resting := false
var _covered := false
var _skip := 0                     ## frames still to leave out after a change between resting and playing


func device_changed(info: Dictionary) -> void:
	thermal = info.get("thermal", 0)
	power_saver = info.get("power_saver", false)
	_apply_frame_limit()


## Every frame. covered: a menu hides the course. moving: a shot, a flyover or a swing is on.
func watch(delta: float, covered: bool, moving: bool) -> void:
	if covered != _covered:
		_covered = covered
		_cover()
		_skip = 2
	_still = 0.0 if moving else _still + delta
	if _resting != (_still > REST_AFTER and (picture or not covered)):
		_resting = not _resting
		_apply_frame_limit()
		_skip = 2


## The course is drawn on the TV now, or on the phone again if `on` is null.
func draw_on(on: Viewport) -> void:
	picture = on
	_cover()
	ignore_until_now()


## Menus are redrawn only when something in them changes, and the course behind them not at all.
func _cover() -> void:
	if picture:
		picture.disable_3d = _covered
	get_viewport().disable_3d = _covered or picture != null
	# A picture reaches the TV with the help of the frames after it, so those must keep coming.
	OS.low_processor_usage_mode = _covered and not picture


func _input(_event: InputEvent) -> void:
	_still = 0.0


## Most of a round is reading the lie, walking and waiting. Swaying grass looks the same at half the frames.
func stir() -> void:
	_still = 0.0


func _process(delta: float) -> void:
	_report_in -= delta
	# Drawing little says nothing about how well the game runs, so those frames don't count. The others
	# add up, because a shot is over in a few seconds.
	if _skip > 0:
		_skip -= 1
	elif not _covered and not _resting:
		_frames.append(delta * 1000.0)
		_seconds += delta
	if _seconds >= WINDOW_SECONDS:
		_judge()
		ignore_until_now()
	elif _report_in <= 0.0:
		_report_in = WINDOW_SECONDS
		_log("resting")
		if auto and thermal > HOT:
			_set_level(level - 1)


## Loading makes long frames that say nothing about playing.
func ignore_until_now() -> void:
	_frames.clear()
	_seconds = 0.0
	_report_in = WINDOW_SECONDS


func _judge() -> void:
	_frames.sort()
	var typical := _frames[int(_frames.size() * 0.5)]
	var slow := _frames[int(_frames.size() * 0.95)]
	_log("fps %d, typical %.1f ms, slowest 5%% over %.1f ms" % [roundi(_frames.size() / _seconds), typical, slow])
	if auto:
		_adjust(slow)


func _log(speed: String) -> void:
	Platform.log_line("perf", "%s, quality %s, heat %d, %d draws, %d k triangles, %d MB textures" % [speed, LEVELS[level], thermal,
		_count(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		_count(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
		_count(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576])


## Drops at once when frames are late; climbs only after a minute of easy running, so it can't flicker.
func _adjust(slow_ms: float) -> void:
	var target := 1000.0 / Engine.max_fps
	if slow_ms > target * 1.35 or thermal > HOT:
		_good_windows = 0
		_set_level(level - 1)
	elif slow_ms < target * 1.1 and thermal < HOT:
		_good_windows += 1
		if _good_windows >= 6:
			_good_windows = 0
			_set_level(level + 1)
	else:
		_good_windows = 0


func _set_level(new_level: int) -> void:
	new_level = clampi(new_level, 0, LEVELS.size() - 1)
	if new_level != level:
		level = new_level
		quality_changed.emit(LEVELS[level])


## 30 steady frames a second when hot or saving power: better than an uneven 45.
func _apply_frame_limit() -> void:
	Engine.max_fps = 30 if thermal > HOT or power_saver or _resting else 60


static func _count(info: RenderingServer.RenderingInfo) -> int:
	return RenderingServer.get_rendering_info(info)
