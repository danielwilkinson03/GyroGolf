class_name Clubs
## The bag. Order is longest to shortest; the putter is last.
## STUB values: the ball-physics piece owns this file and tunes it.

const ORDER: Array[StringName] = [&"DR", &"3W", &"5W", &"4H", &"5I", &"6I", &"7I", &"8I", &"9I", &"PW", &"GW", &"SW", &"LW", &"PT"]
const NAMES := {
	&"DR": "Driver", &"3W": "3 wood", &"5W": "5 wood", &"4H": "4 hybrid", &"5I": "5 iron", &"6I": "6 iron", &"7I": "7 iron",
	&"8I": "8 iron", &"9I": "9 iron", &"PW": "Pitching wedge", &"GW": "Gap wedge", &"SW": "Sand wedge", &"LW": "Lob wedge", &"PT": "Putter",
}
const _CARRY := { &"DR": 230.0, &"3W": 205.0, &"5W": 190.0, &"4H": 178.0, &"5I": 165.0, &"6I": 154.0, &"7I": 143.0, &"8I": 132.0, &"9I": 121.0, &"PW": 110.0, &"GW": 96.0, &"SW": 80.0, &"LW": 65.0, &"PT": 0.0 }


static func display_name(id: StringName) -> String:
	return NAMES.get(id, "?")


static func is_putter(id: StringName) -> bool:
	return id == &"PT"


## The club `step` places shorter (+) or longer (-), stopping at the ends.
static func next(id: StringName, step: int) -> StringName:
	return ORDER[clampi(ORDER.find(id) + step, 0, ORDER.size() - 1)]
