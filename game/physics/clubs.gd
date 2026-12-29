class_name Clubs
## Every club there is, and the bag a player carries. ORDER is longest to shortest; the putter is last.

const ORDER: Array[StringName] = [&"DR", &"3W", &"5W", &"3H", &"4H", &"7W", &"2I", &"3I", &"5H", &"9W", &"4I",
	&"5I", &"6I", &"7I", &"8I", &"9I", &"PW", &"GW", &"SW", &"LW", &"PT"]
const NAMES := {
	&"DR": "Driver", &"3W": "3 wood", &"5W": "5 wood", &"7W": "7 wood", &"9W": "9 wood", &"3H": "3 hybrid", &"4H": "4 hybrid",
	&"5H": "5 hybrid", &"2I": "2 iron", &"3I": "3 iron", &"4I": "4 iron", &"5I": "5 iron", &"6I": "6 iron", &"7I": "7 iron",
	&"8I": "8 iron", &"9I": "9 iron", &"PW": "Pitching wedge", &"GW": "Gap wedge", &"SW": "Sand wedge", &"LW": "Lob wedge", &"PT": "Putter",
}
## What everybody carries until they choose for themselves. The rules of golf allow 14.
const STANDARD: Array[StringName] = [&"DR", &"3W", &"5W", &"4H", &"5I", &"6I", &"7I", &"8I", &"9I", &"PW", &"GW", &"SW", &"LW", &"PT"]
const MOST := 14

## A tour player's full swing: club speed (mph), ball speed (mph), launch (degrees), spin (rpm), and
## club loft (degrees). Driver to pitching wedge are TrackMan's published PGA Tour averages. TrackMan
## publishes none for the other wedges: those continue the trend and match a scratch golfer's carries
## (Shot Scope). The 7 and 9 wood, 3 and 5 hybrid and 2 iron have no published average either: they are
## fitted between their neighbours, with the woods and hybrids flying higher than the irons.
const TOUR := {
	&"DR": [113.0, 167.0, 10.9, 2686.0, 10.5],
	&"3W": [107.0, 158.0, 9.2, 3655.0, 15.0],
	&"5W": [103.0, 152.0, 9.4, 4350.0, 18.0],
	&"3H": [101.0, 148.0, 9.9, 4390.0, 20.0],
	&"4H": [100.0, 146.0, 10.2, 4437.0, 22.0],
	&"7W": [100.0, 143.5, 11.2, 4800.0, 21.0],
	&"2I": [100.0, 143.7, 9.9, 4300.0, 18.0],
	&"3I": [98.0, 142.0, 10.4, 4630.0, 20.0],
	&"5H": [97.0, 139.5, 11.6, 4800.0, 25.0],
	&"9W": [97.0, 137.4, 12.6, 5300.0, 24.0],
	&"4I": [96.0, 137.0, 11.0, 4836.0, 22.5],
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


## driver, wood, hybrid, iron, wedge or putter: how it looks, swings and sounds.
static func family(id: StringName) -> StringName:
	match id:
		&"DR": return &"driver"
		&"PT": return &"putter"
	return { "W": &"wedge" if id in [&"PW", &"GW", &"SW", &"LW"] else &"wood", "H": &"hybrid" }.get(String(id).right(1), &"iron")


## The clubs this player carries, longest first.
static func bag(player: PlayerInfo) -> Array[StringName]:
	var clubs: Array[StringName] = []
	for id in tidy_bag(player.bag):
		clubs.append(StringName(id))
	return clubs if not clubs.is_empty() else STANDARD.duplicate()


## A bag from a save or another phone, made playable: real clubs only, each once and in order, no more
## than MOST, always with a putter and something to hit with. Empty, for the standard one, if it can't be.
static func tidy_bag(ids: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for id in ORDER:
		if id != &"PT" and id in ids and out.size() < MOST - 1:
			out.append(id)
	if not out.is_empty():
		out.append("PT")
	return out


## The club `step` places shorter (+) or longer (-) in this bag, stopping at the ends.
static func next(id: StringName, step: int, clubs: Array[StringName] = STANDARD) -> StringName:
	return clubs[clampi(clubs.find(id) + step, 0, clubs.size() - 1)]
