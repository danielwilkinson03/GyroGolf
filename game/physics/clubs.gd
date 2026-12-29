class_name Clubs
## Every club there is. Order is longest to shortest; the putter is last.

const ORDER: Array[StringName] = [&"DR", &"3W", &"5W", &"4H", &"5I", &"6I", &"7I", &"8I", &"9I", &"PW", &"GW", &"SW", &"LW", &"PT"]
## The bag of a player who has not chosen their own.
const USUAL: Array[StringName] = [&"DR", &"3W", &"5W", &"4H", &"5I", &"6I", &"7I", &"8I", &"9I", &"PW", &"GW", &"SW", &"LW", &"PT"]
const NAMES := {
	&"DR": "Driver", &"3W": "3 wood", &"5W": "5 wood", &"4H": "4 hybrid", &"5I": "5 iron", &"6I": "6 iron", &"7I": "7 iron",
	&"8I": "8 iron", &"9I": "9 iron", &"PW": "Pitching wedge", &"GW": "Gap wedge", &"SW": "Sand wedge", &"LW": "Lob wedge", &"PT": "Putter",
}

## A tour player's full swing: club speed (mph), ball speed (mph), launch (degrees), spin (rpm), and
## club loft (degrees). Driver to pitching wedge are TrackMan's published PGA Tour averages. TrackMan
## publishes none for the other wedges: those continue the trend and match a scratch golfer's carries
## (Shot Scope).
const TOUR := {
	&"DR": [113.0, 167.0, 10.9, 2686.0, 10.5],
	&"3W": [107.0, 158.0, 9.2, 3655.0, 15.0],
	&"5W": [103.0, 152.0, 9.4, 4350.0, 18.0],
	&"4H": [100.0, 146.0, 10.2, 4437.0, 22.0],
	&"5I": [94.0, 132.0, 12.1, 5361.0, 25.0],
	&"6I": [92.0, 127.0, 14.1, 6231.0, 28.0],
	&"7I": [90.0, 120.0, 16.3, 7097.0, 32.0],
	&"8I": [87.0, 115.0, 18.1, 7998.0, 36.0],
	&"9I": [85.0, 109.0, 20.4, 8647.0, 40.0],
	&"PW": [83.0, 102.0, 24.2, 9304.0, 45.0],
	&"GW": [81.0, 97.0, 26.5, 9700.0, 50.0],
	&"SW": [78.0, 88.0, 29.5, 10000.0, 55.0],
	&"LW": [75.0, 77.0, 33.0, 10300.0, 60.0],
}


static func display_name(id: StringName) -> String:
	return NAMES.get(id, "?")


static func is_putter(id: StringName) -> bool:
	return id == &"PT"


static func loft_deg(id: StringName) -> float:
	return 3.0 if is_putter(id) else TOUR[id][4]


## The club `step` places shorter (+) or longer (-) in this bag, stopping at the ends.
static func next(id: StringName, step: int, in_bag: Array[StringName] = USUAL) -> StringName:
	return in_bag[clampi(in_bag.find(id) + step, 0, in_bag.size() - 1)]


## The clubs this player carries, in ORDER.
static func bag(player: PlayerInfo) -> Array[StringName]:
	if player.bag.is_empty():
		return USUAL
	return ORDER.filter(func(id: StringName) -> bool: return is_putter(id) or String(id) in player.bag)


## A bag from another phone or an old save, with only clubs that exist.
static func tidy_bag(ids: PackedStringArray) -> PackedStringArray:
	return PackedStringArray(ORDER.filter(func(id: StringName) -> bool: return String(id) in ids))
