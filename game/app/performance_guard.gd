class_name PerformanceGuard
extends Node
## Keeps the game smooth and the phone cool when picture quality is "auto", and writes a line to the
## log every 10 seconds so a slow or hot phone can be diagnosed from "Send logs".

signal quality_changed(level: StringName)

const LEVELS: Array[StringName] = [&"low", &"medium", &"high"]
const WINDOW_SECONDS := 10.0
const HOT := 2                 ## Android's "moderate": the phone has started slowing itself down

var auto := true
var level := 1
var thermal := 0
var power_saver := false

var _frames: PackedFloat32Array = []
var _seconds := 0.0
var _good_windows := 0


func device_changed(info: Dictionary) -> void:
	thermal = info.get("thermal", 0)
	power_saver = info.get("power_saver", false)
	_apply_frame_limit()


func _process(delta: float) -> void:
	_frames.append(delta * 1000.0)
	_seconds += delta
	if _seconds >= WINDOW_SECONDS:
		_judge()
		_frames.clear()
		_seconds = 0.0


## Loading makes long frames that say nothing about playing.
func ignore_until_now() -> void:
	_frames.clear()
	_seconds = 0.0


func _judge() -> void:
	_frames.sort()
	var typical := _frames[int(_frames.size() * 0.5)]
	var slow := _frames[int(_frames.size() * 0.95)]
	Platform.log_line("perf", "fps %d, typical %.1f ms, slowest 5%% over %.1f ms, quality %s, heat %d, %d draws, %d k triangles, %d MB textures" % [
		roundi(_frames.size() / _seconds), typical, slow, LEVELS[level], thermal,
		_count(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		_count(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
		_count(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576])
	if auto:
		_adjust(slow)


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
	Engine.max_fps = 30 if thermal > HOT or power_saver else 60


static func _count(info: RenderingServer.RenderingInfo) -> int:
	return RenderingServer.get_rendering_info(info)
