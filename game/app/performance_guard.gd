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
var level := 1
var thermal := 0
var power_saver := false

var _frames: PackedFloat32Array = []
var _seconds := 0.0
var _good_windows := 0
var _still := 0.0
var _resting := false
var _covered := false
var _easy := false                 ## the course was hidden or still for part of this window


func device_changed(info: Dictionary) -> void:
	thermal = info.get("thermal", 0)
	power_saver = info.get("power_saver", false)
	_apply_frame_limit()


## Every frame. covered: a menu hides the course. moving: a shot, a flyover or a swing is on.
func watch(delta: float, covered: bool, moving: bool) -> void:
	if covered != _covered:
		_covered = covered
		# Menus are redrawn only when something in them changes, and the course behind them not at all.
		get_viewport().disable_3d = covered
		OS.low_processor_usage_mode = covered
		_easy = true
	_still = 0.0 if moving else _still + delta
	if _resting != (_still > REST_AFTER and not covered):
		_resting = not _resting
		_apply_frame_limit()
		_easy = true


func _input(_event: InputEvent) -> void:
	_still = 0.0


## Most of a round is reading the lie, walking and waiting. Swaying grass looks the same at half the frames.
func stir() -> void:
	_still = 0.0


func _process(delta: float) -> void:
	_frames.append(delta * 1000.0)
	_seconds += delta
	if _seconds >= WINDOW_SECONDS:
		_judge()
		ignore_until_now()


## Loading makes long frames that say nothing about playing.
func ignore_until_now() -> void:
	_frames.clear()
	_seconds = 0.0
	_easy = _covered or _resting


func _judge() -> void:
	_frames.sort()
	var typical := _frames[int(_frames.size() * 0.5)]
	var slow := _frames[int(_frames.size() * 0.95)]
	Platform.log_line("perf", "fps %d, typical %.1f ms, slowest 5%% over %.1f ms, quality %s, heat %d%s, %d draws, %d k triangles, %d MB textures" % [
		roundi(_frames.size() / _seconds), typical, slow, LEVELS[level], thermal, ", resting" if _easy else "",
		_count(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		_count(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
		_count(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576])
	if auto:
		_adjust(slow)


## Drops at once when frames are late; climbs only after a minute of easy running, so it can't flicker.
func _adjust(slow_ms: float) -> void:
	var target := 1000.0 / Engine.max_fps
	if thermal > HOT or (slow_ms > target * 1.35 and not _easy):
		_good_windows = 0
		_set_level(level - 1)
	elif _easy:
		pass                          # drawing little says nothing about how well the game runs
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
