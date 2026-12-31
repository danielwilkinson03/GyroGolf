class_name Calibration
extends RefCounted
## Learns a player's full swing from three swings: its speed, and where the face, path and height
## usually end up at impact, so that their normal swing is a straight 100% shot.

## `state` uses the names of the `swing_state` event: arming, address or missed.
signal updated(swings_done: int, message: String, state: StringName)
signal finished(profile: SwingProfile)

const SWINGS := 3
## Slower than this (rad/s) is a chip or a rehearsal, not a full swing.
const MIN_SPEED := 9.0
const MAX_FACE_BIAS := 40.0
const MAX_PATH_BIAS := 25.0
const READY := "Hold still, then make a full swing"

var _profile: SwingProfile
var _detector := SwingDetector.new()
var _swings: Array[SwingResult] = []
var _lifts: Array[float] = []


## Fills in `profile` once all swings are done; it is not touched before that.
func start(profile: SwingProfile) -> void:
	_profile = profile
	_swings.clear()
	_lifts.clear()
	_detector = SwingDetector.new()
	# No earlier corrections: the swings must be measured raw.
	_detector.profile.left_handed = profile.left_handed
	_detector.address_set.connect(_on_address)
	_detector.missed.connect(_on_missed)
	_detector.swung.connect(_on_swung)
	_detector.arm()
	updated.emit(0, READY, &"arming")


func cancel() -> void:
	_detector.disarm()


func feed(samples: PackedFloat64Array) -> void:
	_detector.feed(samples)


func _on_address() -> void:
	Platform.haptic(&"address")  # the player is looking at the ball, not at the screen
	updated.emit(_swings.size(), "Ready. Swing!", &"address")


func _on_missed(reason: String) -> void:
	updated.emit(_swings.size(), reason + ". Hold still and try again", &"missed")


func _on_swung(result: SwingResult) -> void:
	Platform.haptic(&"strike")
	if result.omega < MIN_SPEED:
		_detector.arm()
		updated.emit(_swings.size(), "That was a gentle one. Hold still, then make a full swing", &"arming")
		return
	_swings.append(result)
	_lifts.append(_detector.lift_deg)
	if _swings.size() < SWINGS:
		_detector.arm()
		updated.emit(_swings.size(), "Good swing. " + READY, &"arming")
		return
	_profile.full_omega = _median(_swings.map(func(s: SwingResult) -> float: return s.omega))
	_profile.face_bias_deg = clampf(_median(_swings.map(func(s: SwingResult) -> float: return s.face_deg)), -MAX_FACE_BIAS, MAX_FACE_BIAS)
	_profile.path_bias_deg = clampf(_median(_swings.map(func(s: SwingResult) -> float: return s.path_deg)), -MAX_PATH_BIAS, MAX_PATH_BIAS)
	_profile.lift_bias_deg = _median(_lifts)
	_profile.calibrated = true
	# Deferred, because the listener lets go of this object while feed() is still running.
	finished.emit.call_deferred(_profile)


## One odd swing out of three must not shift the result.
func _median(values: Array) -> float:
	values.sort()
	return values[values.size() / 2]
