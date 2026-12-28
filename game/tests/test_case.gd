class_name TestCase
extends Node
## Base for tests. Added to the tree, so nodes under test can be children of it.

var tree: SceneTree
var failures: Array[String] = []
var checks := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)


func check_near(value: float, expected: float, tolerance: float, message: String) -> void:
	check(absf(value - expected) <= tolerance, "%s: got %.3f, expected %.3f ± %.3f" % [message, value, expected, tolerance])


## Waits for `condition` to become true, up to `seconds`.
func wait_until(condition: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > end:
			return false
		await tree.process_frame
	return true
