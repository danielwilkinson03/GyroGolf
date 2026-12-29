class_name Booth
extends Node
## The one microphone the caddie and the commentator share, so they can never talk over each other
## or over a swing. A line waits its turn, is dropped when its moment has passed, and is not used
## again for a few holes.

## A line began.
signal said(line: StringName)

const FOLDER := "res://audio/voice/"
const BUS := &"Voice"
const CADDIE := &"caddie"
const TV := &"tv"
## Holes before the same recording may be used again. Facts, such as distances, are exempt.
const HOLES_BETWEEN := 4
const GAP := 0.18                      ## seconds between two lines
const FADE := 0.12                     ## how fast a line is cut off when the club moves
## A swing that is never finished must not silence the round for good.
const LONGEST_SWING := 45.0

## Which speakers are switched on.
var on: Dictionary[StringName, bool] = { CADDIE: true, TV: true }
var clock := 0.0

var _player := AudioStreamPlayer.new()
## Waiting lines: {line, speaker, until: clock time after which it is too late}.
var _queue: Array[Dictionary] = []
var _speaker: StringName               ## whose line is playing
var _ends := 0.0
var _fading := -1.0                    ## seconds of fade left, or -1
var _quiet_until := 0.0
var _hole := 0
var _used: Dictionary[String, int] = {}   ## file -> hole it was last used on


func _ready() -> void:
	_player.bus = BUS
	add_child(_player)


## Says one take of each line, in order, starting within `patience` seconds or not at all.
## Lines with no unused take are left out: silence is better than the same joke twice. During a swing
## nothing is kept for later: by then its moment has passed.
func say(speaker: StringName, lines: Array[StringName], patience: float) -> void:
	if not on[speaker] or hushed():
		return
	for line in lines:
		_queue.append({ line = line, speaker = speaker, until = clock + patience })


## True if `line` could be said now without repeating itself.
func has_fresh(speaker: StringName, line: StringName) -> bool:
	return not _fresh_takes(speaker, line).is_empty()


func talking() -> bool:
	return _player.playing


func hushed() -> bool:
	return clock < _quiet_until


## Nobody starts a new line until the swing is over. `now` also cuts off the line being said.
func hush(now: bool) -> void:
	_queue.clear()
	_quiet_until = clock + LONGEST_SWING
	if now:
		_cut()


func unhush() -> void:
	_quiet_until = 0.0


func stop() -> void:
	_queue.clear()
	_cut()


func switch(speaker: StringName, is_on: bool) -> void:
	on[speaker] = is_on
	if is_on:
		return
	_queue = _queue.filter(func(q: Dictionary) -> bool: return q.speaker != speaker)
	if _speaker == speaker:
		_cut()


func next_hole() -> void:
	_hole += 1


func _process(delta: float) -> void:
	clock += delta
	if _fading >= 0.0:
		_fading -= delta
		_player.volume_db = linear_to_db(maxf(_fading / FADE, 0.0001))
		if _fading <= 0.0:
			_fading = -1.0
			_player.stop()
	if _player.playing:
		_ends = clock
		return
	if hushed() or clock - _ends < GAP:
		return
	while not _queue.is_empty():
		var next: Dictionary = _queue.pop_front()
		if clock <= next.until and _start(next.speaker, next.line):
			# The rest of what this speaker had to say belongs with it.
			for q in _queue:
				if q.speaker == next.speaker:
					q.until = maxf(q.until, clock + 6.0)
			return


func _start(speaker: StringName, line: StringName) -> bool:
	var takes := _fresh_takes(speaker, line)
	if takes.is_empty():
		return false
	var file: String = takes.pick_random()
	_used[file] = _hole
	_speaker = speaker
	_fading = -1.0
	_player.volume_db = 0.0
	_player.stream = load(FOLDER + file + ".ogg")
	_player.play()
	said.emit(StringName("%s_%s" % [speaker, line]))
	return true


func _fresh_takes(speaker: StringName, line: StringName) -> Array[String]:
	var id := StringName("%s_%s" % [speaker, line])
	var count: int = VoiceLines.TAKES.get(id, 0)
	var out: Array[String] = []
	for i in range(1, count + 1):
		var file := "%s_%d" % [id, i]
		# A line with a single take is a fact: it is said whenever it is true.
		if count == 1 or not _used.has(file) or _hole - _used[file] >= HOLES_BETWEEN:
			out.append(file)
	return out


func _cut() -> void:
	if _player.playing and _fading < 0.0:
		_fading = FADE
