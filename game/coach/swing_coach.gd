class_name SwingCoach
extends Node
## Remembers the swings made on this phone, and answers with distances, advice and a replay.
## App passes it the motion samples (before the detector gets them), the detector and the round's
## events. Everything stays on this phone.

## The follow-through is recorded; the sensors may rest again.
signal motion_done

const GAP_MS := 100.0
## Give up on the follow-through when no samples come any more.
const WAIT_MS := 1500

var book := SwingBook.open()
var book_path := SwingBook.PATH

var _detector: SwingDetector
var _players := {}                     ## id -> PlayerInfo, people only
var _turn: TurnInfo
var _batch := PackedFloat64Array()
## The swing just made on this phone: { result, track, calibration, last_t, last_gyro, since }.
var _swing := {}
var _follow_swing := {}                ## the same while its follow-through is recorded
var _following := false
var _work := BackgroundWork.new()
var _saving := false
var _changed := false


func _init() -> void:
	add_child(_work)


## Call before anything else listens to `detector`, so that wants_motion() is true in time.
func watch(detector: SwingDetector) -> void:
	_detector = detector
	detector.swung.connect(_on_swung)


func wants_motion() -> bool:
	return _following


func feed(samples: PackedFloat64Array) -> void:
	_batch = samples
	if _following:
		_follow()


## `local`: does this event's player swing this phone?
func handle_event(name: StringName, data: Dictionary, local := true) -> void:
	match name:
		&"round":
			_turn = null
			_players.clear()
			for d: Dictionary in data.players:
				if str(d.get("rival", "")) == "":
					var p: PlayerInfo = PlayerInfo.new().from_dict(d)
					_players[p.id] = p
		&"turn":
			_turn = TurnInfo.new().from_dict(data)
		&"practice":
			# Rehearsals are often gentle or half-hearted, so they say nothing about real shots.
			_swing = {}
		&"shot":
			var made := _swing
			_swing = {}
			if local and not made.is_empty() and _turn and _players.has(data.player_id) and _same(made.result, data.swing):
				_remember(made, _turn, _players[data.player_id])


## Everything the coach's screen shows about one person, as plain values. `profile` is this phone's
## swing set-up.
func report(name: String, profile: SwingProfile) -> Dictionary:
	var names := book.people.values().map(func(p: Dictionary) -> String: return p.name)
	names.reverse()
	var person: Dictionary = book.people.get(SwingBook.key(name), SwingBook._new_person(name))
	var swings: Array[SwingRecord] = person.swings
	var id := calibration_id(profile)
	var out := { name = person.name, names = names, left_handed = person.left_handed,
		clubs = book.distances(name, person.level, id), caddie = not book.club_power(name, person.level, id).is_empty(),
		full = SwingAdvice.look(swings, false, person.left_handed, id), putts = SwingAdvice.look(swings, true, person.left_handed, id),
		last = {}, best = {} }
	if person.last:
		out.last = person.last.to_dict()
		# The newest swing can be the best one: then there is nothing to compare it with.
		var best: SwingBook.Replay = person.best.get(person.last.swing.kind)
		if best and best.swing.to_dict() != person.last.swing.to_dict():
			out.best = best.to_dict()
	return out


## Tells one swing set-up from another; 0 = not set up.
static func calibration_id(profile: SwingProfile) -> int:
	return hash([profile.full_omega, profile.face_bias_deg, profile.path_bias_deg, profile.lift_bias_deg]) if profile.calibrated else 0


## Is this shot the swing measured here? One that never reached the host leaves it waiting. The game
## limits wild values, so compare what it leaves alone.
static func _same(made: SwingResult, played: Dictionary) -> bool:
	return is_equal_approx(clampf(made.tempo, 0.0, 50.0), played.tempo) and is_equal_approx(clampf(made.face_deg, -90.0, 90.0), played.face_deg)


func _on_swung(result: SwingResult) -> void:
	_swing = { result = result, track = _detector.last_track, calibration = calibration_id(_detector.profile), since = Time.get_ticks_msec(), last_t = -1.0, last_gyro = Vector3.ZERO }
	_follow_swing = _swing
	_following = true
	_follow()


## Steps the swing's track on through the samples after the strike.
func _follow() -> void:
	var s := _follow_swing
	var strike: float = s.track.recording().strike_t
	var known: float = s.track.recording().times[-1]
	for i in range(0, _batch.size() - SwingDetector.STRIDE + 1, SwingDetector.STRIDE):
		var t := _batch[i]
		if t <= s.last_t:
			continue
		var gyro := Vector3(_batch[i + 1], _batch[i + 2], _batch[i + 3])
		if t > known:
			if t - s.last_t > GAP_MS or t - strike > SwingPath.FOLLOW_S * 1000.0:
				return _end_follow()
			s.track.step(t, (t - s.last_t) / 1000.0, (gyro + s.last_gyro) * 0.5)
		s.last_t = t
		s.last_gyro = gyro


func _process(_delta: float) -> void:
	if _following and Time.get_ticks_msec() - _follow_swing.since > WAIT_MS:
		_end_follow()


func _end_follow() -> void:
	_following = false
	motion_done.emit()


func _remember(made: Dictionary, turn: TurnInfo, player: PlayerInfo) -> void:
	var record := SwingRecord.from_swing(made.result, turn, player, made.calibration)
	await _work.run(record.measure.bind(made.result, player))
	while _following:
		await get_tree().process_frame
	book.add(player, record, SwingPath.from_track(made.track))
	_save()


func _save() -> void:
	_changed = true
	if _saving:
		return
	_saving = true
	while _changed:
		_changed = false
		var copy := book.snapshot()  # kept here, because a Callable does not keep it alive
		await _work.run(copy.save.bind(book_path))
	_saving = false
