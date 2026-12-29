class_name RivalDriver
extends Node
## Plays the computer golfers' turns in a round, by sending Game the same commands a person's phone
## would. It only listens to Game's events, so every format works without knowing about it.

const THINK_S := 1.4
## After a person's shot they may still take back: time to find the button and answer its question.
const MULLIGAN_S := 7.0
const BACK_S := 0.9
const DOWN_S := 0.3

var game: Game
var _levels := {}                      ## player id -> level of each computer golfer
var rng := RandomNumberGenerator.new()

var _turn := 0


func _init(p_game: Game) -> void:
	game = p_game
	rng.randomize()
	game.event.connect(_on_event)


func _on_event(name: StringName, data: Dictionary) -> void:
	if name == &"round":
		for p: Dictionary in data.players:
			if RivalGolfer.is_level(p.rival):
				_levels[p.id] = p.rival
	if name in [&"turn", &"hole", &"shot", &"outcome"]:
		_turn += 1
	# The second `turn`, with the prediction, says how hard to swing.
	if name == &"turn" and _levels.has(data.player_id) and not data.preview.is_empty():
		_play(data)


func _play(turn: Dictionary) -> void:
	var mine := _turn
	var id: String = turn.player_id
	for step: Array in [[THINK_S if turn.mulligan_for == "" else MULLIGAN_S, &"address"], [BACK_S, &"back"], [DOWN_S, &"down"]]:
		await get_tree().create_timer(step[0]).timeout
		if mine != _turn or not is_instance_valid(game):
			return
		game.command(id, &"swing_state", { state = step[1] })
	var swing := RivalGolfer.swing(_levels[id], turn.putting, turn.target_power, rng)
	game.command(id, &"swing", { swing = swing.to_dict() })
