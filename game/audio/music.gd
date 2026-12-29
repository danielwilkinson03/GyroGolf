class_name Music
extends Node
## Background music: one piece after another in a shuffled order. Loud enough to enjoy in the menus,
## low over the course, under every voice, and silent for the swing.

const FOLDER := "res://audio/music/"
const BUS := &"Music"
const MENU := 0.55
const BETWEEN := 0.42                  ## flyover and scorecard
const COURSE := 0.2
const UNDER_VOICE := 0.35              ## share that is left while someone talks
const DOWN := 1.6                      ## how fast it gets quieter, in loudness a second
const UP := 0.25
const PAUSE := 4.0                     ## seconds between two pieces
const PIECES := 8

var on := true:
	set(value):
		on = value
		if not on:
			_player.stop()
			level = 0.0
## Where the game is: one of the loudnesses above.
var place := MENU
var under_voice := false
var swinging := false
var level := 0.0

var _player := AudioStreamPlayer.new()
var _order: Array[int] = []
var _last := -1
var _wait := 1.0


func _ready() -> void:
	_player.bus = BUS
	add_child(_player)


func playing() -> bool:
	return _player.playing


func _process(delta: float) -> void:
	if not on:
		return
	var wanted := 0.0 if swinging else place * (UNDER_VOICE if under_voice else 1.0)
	level = move_toward(level, wanted, delta * (UP if wanted > level else DOWN))
	_player.volume_db = linear_to_db(maxf(level, 0.0001))
	if _player.playing:
		_wait = PAUSE
		return
	_wait -= delta
	if _wait <= 0.0:
		_play_next()


func _play_next() -> void:
	if _order.is_empty():
		_order.assign(range(1, PIECES + 1))
		_order.shuffle()
		if _order[0] == _last:
			_order.reverse()
	_last = _order.pop_front()
	_player.stream = load("%smusic_%d.ogg" % [FOLDER, _last])
	_player.play()
