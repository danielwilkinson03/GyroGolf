class_name SwingBook
extends RefCounted
## Everything the coach remembers, for each person who swings this phone, saved with Store.
## People are told apart by name, because players sharing a phone have no other identity. A guest who
## kept the name the game gave them could be anyone next time, so their swings are never saved.

const PIECE := "swings"
## Before 2, putts were measured on another scale, so they are left out.
const VERSION := 2
## The newest swings kept with each club, full ones and others apart: distances and advice should be about today's swing.
const PER_CLUB := 20
const MAX_PEOPLE := 12
## Swings with one club before its average is worth trusting.
const ENOUGH := 5
const KINDS: Array[StringName] = [&"wood", &"iron", &"short", &"putt"]

## key -> { name, level, left_handed, look: GolferLook as worn, color, swings: Array[SwingRecord] oldest first, last: Replay, best: { kind: Replay } }.
## The person who swung last comes last.
var people := {}


## A swing and its movement.
class Replay:
	var swing: SwingRecord
	var path: SwingPath

	func _init(p_swing: SwingRecord, p_path: SwingPath) -> void:
		swing = p_swing
		path = p_path

	func to_dict() -> Dictionary:
		return { swing = swing.to_dict(), path = path.to_dict() }

	static func from_dict(d: Variant) -> Replay:
		if not (d is Dictionary and d.get("swing") is Dictionary and d.get("path") is Dictionary):
			return null
		var r := Replay.new(SwingRecord.new().from_dict(d.swing), SwingPath.new().from_dict(d.path))
		return r if r.swing.usable() and r.path.usable() else null


static func key(name: String) -> String:
	return name.strip_edges().to_lower()


## "Player 2" and so on: a name nobody chose.
static func is_guest(name: String) -> bool:
	return key(name).begins_with("player ") and key(name).trim_prefix("player ").is_valid_int()


func forget_guests() -> void:
	for k: String in people.keys():
		if is_guest(k):
			people.erase(k)


## `path` may be null when the movement wasn't recorded. `player.look` is what their golfer wears, also
## when they haven't designed one.
func add(player: PlayerInfo, swing: SwingRecord, path: SwingPath) -> void:
	var k := key(player.name)
	var person: Dictionary = people.get(k, _new_person(player.name))
	people.erase(k)
	people[k] = person
	if people.size() > MAX_PEOPLE:
		people.erase(people.keys()[0])
	person.name = player.name
	person.level = player.level
	person.left_handed = player.left_handed
	person.look = player.look
	person.color = player.color
	person.swings.append(swing)
	_trim(person.swings, swing)
	if not path or not path.usable():
		return
	person.last = Replay.new(swing, path)
	var best: Replay = person.best.get(swing.kind)
	var outdated: bool = best and swing.kind != &"putt" and best.swing.calibration != swing.calibration
	if not best or outdated or swing.error() < best.swing.error():
		person.best[swing.kind] = person.last


func swings(name: String) -> Array[SwingRecord]:
	var none: Array[SwingRecord] = []
	return people[key(name)].swings if people.has(key(name)) else none


## Average full-swing distances with one swing set-up, longest club first. Setting up again changes
## what counts as 100%, so older swings no longer say how far the player hits it:
## [{ club, count, carry_m, total_m, shortest_m, longest_m, pace }].
func distances(name: String, level: StringName, calibration: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for club in Clubs.ORDER:
		var full := swings(name).filter(func(s: SwingRecord) -> bool: return s.club == club and s.level == level and s.calibration == calibration and s.is_full())
		if full.is_empty():
			continue
		var carries := full.map(func(s: SwingRecord) -> float: return s.carry_m)
		out.append({ club = club, count = full.size(), carry_m = _mean(carries), shortest_m = carries.min(), longest_m = carries.max(),
			total_m = _mean(full.map(func(s: SwingRecord) -> float: return s.total_m)),
			pace = _mean(full.map(func(s: SwingRecord) -> float: return s.pace)) })
	return out


## For PlayerInfo.club_power: how strong this player's usual full swing is with each club. A club with
## few swings gets their average over all clubs, so neighbours in the bag stay in order. Empty until
## there are enough swings.
func club_power(name: String, level: StringName, calibration: int) -> Dictionary:
	var known := distances(name, level, calibration)
	var count := 0
	var sum := 0.0
	for d in known:
		count += d.count
		sum += d.pace * d.count
	if count < ENOUGH:
		return {}
	var out := {}
	for club in Clubs.ORDER:
		if not Clubs.is_putter(club):
			out[club] = sum / count
	for d in known:
		if d.count >= ENOUGH:
			out[d.club] = d.pace
	return out


## A quick copy to save from a worker thread. Swings never change once they are in the book.
func snapshot() -> SwingBook:
	var copy := SwingBook.new()
	for k: String in people:
		if is_guest(k):
			continue
		var p: Dictionary = people[k].duplicate()
		p.swings = p.swings.duplicate()
		p.best = p.best.duplicate()
		copy.people[k] = p
	return copy


## Slow for a full book.
func to_dict() -> Dictionary:
	var out := {}
	for k: String in people:
		var p: Dictionary = people[k]
		var best := {}
		for kind: StringName in p.best:
			best[kind] = p.best[kind].to_dict()
		out[k] = { name = p.name, level = p.level, left_handed = p.left_handed, look = p.look.to_dict(), color = p.color, swings = p.swings.map(func(s: SwingRecord) -> Dictionary: return s.to_dict()),
			last = p.last.to_dict() if p.last else {}, best = best }
	return { version = VERSION, people = out }


## Reads what it can. The file may be from an older version, damaged, or restored from a backup that
## someone else made, so anything odd is left out.
static func from_dict(d: Dictionary) -> SwingBook:
	var book := SwingBook.new()
	var saved: Variant = d.get("people")
	if not saved is Dictionary:
		return book
	var version: Variant = d.get("version")
	var old_putts: bool = not version is int or version < 2
	for k: Variant in saved:
		var p: Variant = saved[k]
		if book.people.size() >= MAX_PEOPLE or not p is Dictionary or not p.get("name") is String or not p.get("swings") is Array:
			continue
		var name: String = p.name.left(40)
		var person := _new_person(name)
		for s: Variant in p.swings.slice(-2 * PER_CLUB * Clubs.ORDER.size()):
			var swing: SwingRecord = SwingRecord.new().from_dict(s) if s is Dictionary else null
			if swing and swing.usable() and not (old_putts and swing.kind == &"putt"):
				person.swings.append(swing)
				_trim(person.swings, swing)
		if p.get("level") in BallPhysics.LEVEL_SPEED:
			person.level = StringName(p.level)
		person.left_handed = p.get("left_handed") is bool and p.left_handed
		if p.get("look") is Dictionary:
			person.look.from_dict(p.look)
			for part: String in person.look.to_dict():
				if person.look.get(part) is Color:
					person.look.set(part, _safe(person.look.get(part)))
		if p.get("color") is Color:
			person.color = _safe(p.color)
		person.last = Replay.from_dict(p.get("last"))
		if old_putts and person.last and person.last.swing.kind == &"putt":
			person.last = null
		if p.get("best") is Dictionary:
			for kind in KINDS:
				var best := Replay.from_dict(p.best.get(kind))
				if best and not (old_putts and best.swing.kind == &"putt"):
					person.best[kind] = best
		book.people[key(name)] = person
	return book


## Call on a snapshot, from a worker thread.
func save(piece := PIECE) -> void:
	Store.save_piece(piece, to_dict())


static func open(piece := PIECE) -> SwingBook:
	return from_dict(Store.load_piece(piece))


static func _new_person(name: String) -> Dictionary:
	var none: Array[SwingRecord] = []
	return { name = name, level = &"amateur", left_handed = false, look = Golfer.stock(0), color = Color.WHITE, swings = none, last = null, best = {} }


static func _trim(list: Array[SwingRecord], added: SwingRecord) -> void:
	var same := list.filter(func(s: SwingRecord) -> bool: return s.club == added.club and s.is_full() == added.is_full())
	if same.size() > PER_CLUB:
		list.erase(same[0])


static func _safe(c: Color) -> Color:
	return Color(c.clamp(), 1.0) if is_finite(c.r) and is_finite(c.g) and is_finite(c.b) else Color.WHITE


static func _mean(values: Array) -> float:
	var sum := 0.0
	for v: float in values:
		sum += v
	return sum / values.size()
