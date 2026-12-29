class_name RangeRules
extends RoundRules
## Hit as many balls as you like from the same spot. STUB of the simplest mode: group 2 replaces it.


func saves() -> bool:
	return false


func flies_over() -> bool:
	return false


func apply_shot(player_id: String, shot: ShotResult) -> Dictionary:
	var b: Dictionary = balls[player_id]
	b.strokes += 1
	return _result(b, 0, "%d m" % roundi(shot.total_m))


func take_drop(_player_id: String) -> Dictionary:
	return {}


func pick_up(_player_id: String) -> Dictionary:
	return {}
