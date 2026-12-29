class_name SwingCoach
extends Companion
## Remembers the swings made on this phone, and answers with distances, advice and a replay.
## App passes it the motion samples (before the detector gets them), the detector and every event.
## Everything stays on this phone, except the club strengths in PlayerInfo.club_power, which the caddie
## on the host's phone needs.

## The follow-through is recorded; the sensors may rest again.
signal motion_done

const GAP_MS := 100.0
## Give up on the follow-through when no samples come any more.
const WAIT_MS := 1500

var book := SwingBook.open()
var save_name := SwingBook.PIECE

var _detector: SwingDetector
var _settings := GameSettings.new()    ## App's own: always the current swing set-up
var _players := {}                     ## id -> PlayerInfo, people on this phone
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
func watch(detector: SwingDetector, settings: GameSettings) -> void:
	_detector = detector
	_settings = settings
	detector.swung.connect(_on_swung)


func wants_motion() -> bool:
	return _following


func feed(samples: PackedFloat64Array) -> void:
	_batch = samples
	if _following:
		_follow()


## The saved file was replaced from a backup.
func reload() -> void:
	book = SwingBook.open(save_name)


## Puts how strong the player's usual full swings are into `player`, for the caddie.
func fill(player: PlayerInfo) -> void:
	player.club_power = {} if SwingBook.is_guest(player.name) else book.club_power(player.name, player.level, calibration_id(_settings.profile))


func handle_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"round":
			_turn = null
			_players.clear()
			book.forget_guests()
			var taken := {}
			for i: int in data.players.size():
				var p: PlayerInfo = PlayerInfo.new().from_dict(data.players[i])
				p.look = Golfer.look_of(p, i)
				# Two people with one name can't be told apart later: only the first is remembered.
				if p.id in local_ids and not taken.has(SwingBook.key(p.name)):
					taken[SwingBook.key(p.name)] = true
					_players[p.id] = p
		&"turn":
			_turn = TurnInfo.new().from_dict(data)
		&"practice":
			# Rehearsals are often gentle or half-hearted, so they say nothing about real shots.
			_swing = {}
		&"shot":
			var made := _swing
			_swing = {}
			if not made.is_empty() and _turn and _players.has(data.player_id) and _same(made.result, data.swing):
				_remember(made, _turn, _players[data.player_id])


## The screen asks about someone, by name.
func report(player_name: String) -> void:
	told.emit(&"coach", describe(player_name))


## Everything the coach's screen shows about one person, as plain values.
func describe(name: String) -> Dictionary:
	var names := book.people.values().map(func(p: Dictionary) -> String: return p.name)
	names.reverse()
	var person: Dictionary = book.people.get(SwingBook.key(name), SwingBook._new_person(name))
	var swings: Array[SwingRecord] = person.swings
	# As they play now, or as they last played.
	var level: StringName = person.level
	var left_handed: bool = person.left_handed
	var look: GolferLook = person.look
	var color: Color = person.color
	for p: PlayerInfo in [_settings.player] + _players.values():
		if SwingBook.key(p.name) == SwingBook.key(name):
			level = p.level
			left_handed = p.left_handed
			if p != _settings.player:
				look = p.look
				color = p.color
	# The owner may have changed theirs since the round began.
	var owner := _settings.player
	if SwingBook.key(owner.name) == SwingBook.key(name):
		look = owner.look if owner.look.chosen else look
		color = owner.color
	var id := calibration_id(_settings.profile)
	var out := { name = person.name, names = names, left_handed = left_handed, look = look.to_dict(), color = color,
		clubs = book.distances(name, level, id), caddie = not SwingBook.is_guest(name) and not book.club_power(name, level, id).is_empty(),
		full = SwingAdvice.look(swings, false, left_handed, id), putts = SwingAdvice.look(swings, true, left_handed, id),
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
		await _work.run(copy.save.bind(save_name))
	_saving = false
