class_name SwingDetector
extends RefCounted
## Finds real swings in the phone's motion samples.
## Grip: phone held like a club, top edge toward the ball; x = right edge, y = top edge, z = out of screen.
##
## Holding still sets an address pose and a SwingTrack follows the club from there. Stillness can also
## be a pause at the top, so the previous track is kept for a moment and whichever comes back through
## its own ball first is the swing.

signal address_set                      ## held still: ready to swing
signal backswing_started
signal top_reached
signal swung(result: SwingResult)       ## ball struck; the detector stops until armed again
signal missed(reason: String)           ## a swing too weak or broken off; still armed

## Numbers per sample: t_ms, gyro x y z (rad/s), acceleration x y z (m/s², incl. gravity).
## Acceleration is 0,0,0 when unavailable (old recordings), and detection must still work.
const STRIDE := 7

const STILL_MS := 200.0
## Rotation (rad/s, smoothed) that still counts as holding still.
const STILL_FULL := 0.6
const STILL_PUTT := 0.4
const SMOOTHING_S := 0.03
## Turning further than this (rad) in STILL_MS is a slow takeaway, not holding still.
const STILL_TURN_FULL := 0.06
const STILL_TURN_PUTT := 0.03
## Longer stillness than this is an address, never part of a swing.
const PAUSE_MS := 1000.0
## Sensors were stopped in between.
const GAP_MS := 100.0
## Usual length of a full backswing, for the meter (rad).
const FULL_BACK := 2.4
## For putts, the backswing that usually comes down at PUTT_OMEGA: the recorded putts reach about 5 rad/s
## for each rad taken back. So the meter shows during the backswing what the stroke will be worth.
const FULL_BACK_PUTT := 1.2

var profile := SwingProfile.new()
var putting := false
var armed := false
## Of the last swing: see SwingProfile.lift_bias_deg.
var lift_deg := 0.0
## The movement of the last swing, for the swing coach.
var last_track: SwingTrack

var _phase: StringName = &"settling"    ## what the player has been told
var _tracks: Array[SwingTrack] = []     ## oldest first, at most two
var _last_t := -1.0
var _last_gyro := Vector3.ZERO
var _smooth := Vector3.ZERO
## The current stillness: when it began, its samples from the last STILL_MS, and gravity.
var _still_from := -1.0
var _held: Array[Array] = []


## Start looking for an address, then a swing.
func arm() -> void:
	armed = true
	_restart()


func disarm() -> void:
	armed = false


func feed(samples: PackedFloat64Array) -> void:
	for i in range(0, samples.size() - STRIDE + 1, STRIDE):
		if not armed:  # a listener may disarm in the middle of a batch
			return
		_step(samples[i], Vector3(samples[i + 1], samples[i + 2], samples[i + 3]), Vector3(samples[i + 4], samples[i + 5], samples[i + 6]))


## For the power meter: phase is idle, settling, address, back or down; value is a fraction of full.
func progress() -> Dictionary:
	if not armed:
		return { phase = &"idle", value = 0.0 }
	var value := 0.0
	if not _tracks.is_empty():
		var track: SwingTrack = _tracks[0]
		if _phase == &"back":
			value = track.top / (FULL_BACK_PUTT if putting else FULL_BACK)
		elif _phase == &"down":
			value = track.speed / (SwingProfile.PUTT_OMEGA if putting else profile.full_omega)
	return { phase = _phase, value = value }


func _restart() -> void:
	_phase = &"settling"
	_tracks.clear()
	_last_t = -1.0
	_forget_stillness()


func _forget_stillness() -> void:
	_still_from = -1.0
	_held.clear()


func _step(t: float, gyro: Vector3, accel: Vector3) -> void:
	if _last_t >= 0.0 and t <= _last_t:
		return
	if _last_t < 0.0 or t - _last_t > GAP_MS:
		var lost := _phase != &"settling"
		_restart()
		if lost:
			missed.emit("The motion sensor paused")
			if not armed:
				return
		_last_t = t
		_last_gyro = gyro
		_smooth = gyro
		return
	var dt := (t - _last_t) / 1000.0
	var mean := (gyro + _last_gyro) * 0.5
	_last_t = t
	_last_gyro = gyro
	_smooth = _smooth.lerp(gyro, minf(1.0, dt / SMOOTHING_S))

	for track in _tracks:
		track.step(t, dt, mean)
	# Both going back: the stillness was the real address, and the older pose was only where the
	# last swing finished. After a pause at the top the older one would be coming down.
	if _tracks.size() == 2 and _tracks[1].is_swinging() and _tracks[0].angle > _tracks[0].top * 0.92:
		_tracks.pop_front()
	if _smooth.length() < (STILL_PUTT if putting else STILL_FULL):
		_hold(t, dt, mean, accel)
	else:
		_forget_stillness()
	_report()


## Holding still: after STILL_MS there is an address, which then follows the player's small movements.
func _hold(t: float, dt: float, gyro: Vector3, accel: Vector3) -> void:
	if _still_from < 0.0:
		_still_from = t
	_held.append([t, dt, gyro, accel])
	while t - _held[0][0] > STILL_MS:
		_held.pop_front()
	var turned := Vector3.ZERO
	for sample in _held:
		turned += sample[2] * sample[1]
	if turned.length() > (STILL_TURN_PUTT if putting else STILL_TURN_FULL):
		_still_from = t
	if t - _still_from < STILL_MS:
		return
	var up := Vector3.ZERO
	for sample in _held:
		up += sample[3]
	up /= _held.size()
	if up.length() < 5.0:
		up = Vector3.ZERO
	elif up.normalized().y > 0.3:  # the club points up: the finish or the top, never an address
		return
	var pausing: SwingTrack = null
	if not _tracks.is_empty() and t - _still_from < PAUSE_MS:
		# Also when already coming down: a short putt starts down slower than hands shake.
		if _tracks[0].is_swinging():
			pausing = _tracks[0]
	if _phase == &"down" and pausing == null:
		_miss("Stopped before going through the ball")
		return
	_tracks.clear()
	if pausing:
		_tracks.append(pausing)
	# Start from the beginning of the held samples, because a slow takeaway looks still at first.
	var track := SwingTrack.new(profile, putting, up.normalized())
	for sample in _held:
		track.step(sample[0], sample[1], sample[2])
	_tracks.append(track)


func _miss(reason: String) -> void:
	_tracks.clear()
	_forget_stillness()
	_phase = &"settling"
	missed.emit(reason)


## Tells listeners what changed. They may arm or disarm this detector, so stop after a final signal.
func _report() -> void:
	for track: SwingTrack in _tracks.duplicate():
		if track.phase == SwingTrack.Phase.STRUCK:
			armed = false
			_tracks.clear()
			lift_deg = track.lift_deg
			last_track = track
			swung.emit(track.result)
			return
		if track.phase == SwingTrack.Phase.FAILED:
			_tracks.erase(track)
			if _tracks.is_empty():
				if _phase in [&"back", &"down"]:
					_miss(track.fail_reason)
				else:
					_phase = &"settling"
				return
	var phase: StringName = &"settling" if _tracks.is_empty() else &"address"
	for track in _tracks:
		if track.phase == SwingTrack.Phase.DOWN:
			phase = &"down"
		elif track.is_swinging() and phase != &"down":
			phase = &"back"
	if phase == _phase:
		return
	var before := _phase
	_phase = phase
	match phase:
		&"address": address_set.emit()
		&"back":
			if before != &"down":
				backswing_started.emit()
		&"down": top_reached.emit()
