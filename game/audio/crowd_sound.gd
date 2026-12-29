class_name CrowdSound
extends Node
## What the spectators at a closing green sound like: a murmur that dies away for a putt, applause, a roar, a groan.
## Crowd decides when; the volume settings in GameAudio apply because it plays on the same buses.

const FOLDER := "res://audio/sounds/"
const TAKES: Dictionary[StringName, int] = { &"clap_small": 2, &"clap_big": 2, &"crowd_roar": 2, &"crowd_groan": 2 }

## Loudness wanted for the murmur, 0 to 1. It fades there.
var murmur := 0.0
var _talk := AudioStreamPlayer.new()
var _level := 0.0
var _last := {}


func _ready() -> void:
	var stream: AudioStreamOggVorbis = load(FOLDER + "loop_crowd.ogg")
	stream.loop = true
	_talk.stream = stream
	_talk.bus = _bus(&"Ambience")
	add_child(_talk)


func _process(delta: float) -> void:
	# People stop talking quickly and start again slowly.
	_level = move_toward(_level, murmur, delta * (0.9 if murmur < _level else 0.25))
	_talk.volume_db = linear_to_db(maxf(_level * 0.30, 0.0001))
	if _level > 0.001 and not _talk.playing:
		_talk.play(randf() * _talk.stream.get_length())
	elif _level <= 0.001 and _talk.playing:
		_talk.stop()


func play(sound: StringName, loudness: float) -> void:
	if loudness < 0.02:
		return
	var take := randi() % TAKES[sound] + 1
	if take == _last.get(sound, 0):
		take = take % TAKES[sound] + 1
	_last[sound] = take
	var player := AudioStreamPlayer.new()
	player.stream = load(FOLDER + "%s_%d.ogg" % [sound, take])
	player.volume_db = linear_to_db(loudness) - 9.0
	player.bus = _bus(&"Effects")
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()


func stop() -> void:
	murmur = 0.0
	for player in get_children():
		if player != _talk:
			player.queue_free()


## Pictures and tests of the course alone run without GameAudio, which makes the buses.
static func _bus(bus: StringName) -> StringName:
	return bus if AudioServer.get_bus_index(bus) >= 0 else &"Master"
