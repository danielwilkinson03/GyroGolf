extends SceneTree
## Plays computer golfers through real courses with the game's own rules and physics, without the
## pauses of a real round, and prints their average score by level and hole.
##   godot --headless --path game -s res://tests/rival_scores.gd -- <level,level> <rounds> <course file or built-in id> ...


func _initialize() -> void:
	# Loaded late: the game's code names Platform, which isn't there before the first frame.
	await process_frame
	load("res://tests/rival_rounds.gd").new().run()
	quit()
