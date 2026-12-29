class_name RivalDriver
extends Node
## Plays the computer golfers' turns in a round, by sending Game the same commands a person's phone
## would. It only listens to Game's events, so every format works without knowing about it.

const THINK_S := 1.4
const BACK_S := 0.9
const DOWN_S := 0.3

var game: Game
## player id -> level (RivalGolfer.LEVELS). Everyone else is a person.
var levels := {}
var rng := RandomNumberGenerator.new()

var _turn := 0


func _init(p_game: Game, p_levels: Dictionary) -> void:
	game = p_game
	levels = p_levels
	rng.randomize()
	game.event.connect(_on_event)


func _on_event(name: StringName, data: Dictionary) -> void:
	if name in [&"turn", &"hole", &"shot", &"outcome"]:
		_turn += 1
	# The second `turn`, with the prediction, says how hard to swing.
	if name == &"turn" and levels.has(data.player_id) and not data.preview.is_empty():
		_play(data)


func _play(turn: Dictionary) -> void:
	var mine := _turn
	var id: String = turn.player_id
	for step: Array in [[THINK_S, &"address"], [BACK_S, &"back"], [DOWN_S, &"down"]]:
		await get_tree().create_timer(step[0]).timeout
		if mine != _turn or not is_instance_valid(game):
			return
		game.command(id, &"swing_state", { state = step[1] })
	var swing := RivalGolfer.swing(levels[id], turn.putting, turn.target_power, rng)
	game.command(id, &"swing", { swing = swing.to_dict() })
