class_name RivalSheet
extends UiScreen
## Picks a computer golfer to add to a round. Calls `picked` with a PlayerInfo whose `rival` is set.
## STUB: group 6.

var _picked: Callable


func _init(picked: Callable) -> void:
	super()
	_picked = picked


func build() -> void:
	backing()
	page("Add a computer golfer", Kit.gap())
