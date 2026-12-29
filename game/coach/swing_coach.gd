class_name SwingCoach
extends Companion
## Remembers this phone's swings: club distances, advice, and the best swing to compare with.
## STUB: group 3.

## The follow-through is in: the sensors may rest.
signal motion_done


## Every batch of motion samples, in SwingDetector's layout, before the detector gets it.
func feed(_samples: PackedFloat64Array) -> void:
	pass


## True for the moment after a swing in which the sensors must stay on.
func wants_motion() -> bool:
	return false


## Puts what is known about this phone's player into `player`, before a round starts or is joined.
func fill(_player: PlayerInfo) -> void:
	pass


## The screen asks: answer with `told.emit(&"coach", …)`.
func report(_player_id: String) -> void:
	pass
