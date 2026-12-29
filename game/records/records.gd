class_name Records
extends Node
## This phone's golfing history: every finished round of the phone's owner, achievements, and the
## backup file. It only listens to a round and never changes one.

## Ids of achievements earned just now.
signal achieved(ids: Array[String])
## A round was added. new_bests: keys of GolfStats.bests() it beat; none for a first time.
signal round_saved(record: RoundRecord, new_bests: Array[String])

const PROGRESS := "progress.dat"
const REPEAT_S := 3600
const EARNED := "earned.dat"

## Where it is all kept. Tests point it elsewhere before adding this to the tree.
var folder := "user://records"
var courses_folder := "user://courses"
## Newest first.
var rounds: Array[RoundRecord] = []
## Achievement id -> when it was earned, in seconds since 1970.
var earned := {}

## The round that has just ended, until the next one starts. Null if it wasn't kept.
var latest: RoundRecord

var _recorder := RoundRecorder.new()
var _par := 4
var _work := BackgroundWork.new()


func _ready() -> void:
	add_child(_work)
	_load_all()


## Whose rounds are kept: the player id of this phone's owner. Set it before the `round` event.
func follow(player_id: String) -> void:
	_recorder.me = player_id


## Every round event, from our own game or the host's.
func handle_event(name: StringName, data: Dictionary) -> void:
	if name == &"round":
		latest = null
		var me := _recorder.me
		_recorder = RoundRecorder.new()
		var saved := _load(folder.path_join(PROGRESS))
		if saved.get("me") == me:
			_recorder.from_dict(saved)
		_recorder.me = me
	elif name == &"hole":
		_par = data.hole.par
	var hole := _recorder.handle_event(name, data)
	if not hole.is_empty():
		_earn(Achievements.from_hole(hole, _par))
	if name in [&"hole", &"outcome"]:
		_save(folder.path_join(PROGRESS), _recorder.to_dict())
	elif name == &"round_over":
		_finish(data)


func round_by_id(id: String) -> RoundRecord:
	for r in rounds:
		if r.id == id:
			return r
	return null


## Achievements stay: they were earned.
func remove_round(id: String) -> void:
	rounds = rounds.filter(func(r: RoundRecord) -> bool: return r.id != id)
	if RoundRecord.is_valid_id(id):
		DirAccess.remove_absolute(_round_path(id))


## Awaitable. {error, path}: a backup file in the app's own storage, to share or copy.
func make_backup(settings: Dictionary) -> Dictionary:
	var path := "user://share/GyroGolf backup %s.%s" % [Time.get_date_string_from_system(), Backup.EXTENSION]
	var courses := PackedStringArray()
	if DirAccess.dir_exists_absolute(courses_folder):
		for file in DirAccess.get_files_at(courses_folder):
			if file.get_extension() == "course":
				courses.append(courses_folder.path_join(file))
	var error := [""]
	var list := rounds.duplicate()
	var have := earned.duplicate()
	await _work.run(func() -> void:
		_empty("user://share")
		error[0] = Backup.write(path, settings, list, have, courses))
	return { error = error[0], path = path }


## Awaitable. True if the copy is complete.
func copy_backup(from: String, to: String) -> bool:
	var ok := [false]
	await _work.run(func() -> void: ok[0] = Backup.copy(from, to))
	return ok[0]


## Awaitable. {error, settings, rounds: how many were new, courses: how many were new, skipped}. Adds
## to what is on the phone: no round, achievement or course is lost. The caller takes over the settings,
## and has the owners of Backup.OTHERS read their files again.
func restore(path: String) -> Dictionary:
	const STAGING := "user://restore"
	var out: Array[Dictionary] = [{}]
	await _work.run(func() -> void:
		_empty(STAGING)
		out[0] = Backup.read(path, STAGING))
	var found := out[0]
	if found.error != "":
		_empty(STAGING)
		return found
	var new_courses := 0
	DirAccess.make_dir_recursive_absolute(courses_folder)
	for staged: String in found.courses:
		var place := courses_folder.path_join(staged.get_file())
		if not FileAccess.file_exists(place) and DirAccess.rename_absolute(staged, place) == OK:
			new_courses += 1
	_empty(STAGING)
	for other: String in found.others:
		App._save("user://" + other, found.others[other])
	var new_rounds := 0
	for r: RoundRecord in found.rounds:
		if not round_by_id(r.id):
			rounds.append(r)
			_save(_round_path(r.id), r.to_dict())
			new_rounds += 1
	_sort()
	for id: String in found.earned:
		earned[id] = mini(earned.get(id, found.earned[id]), found.earned[id])
	_save(folder.path_join(EARNED), earned)
	return { error = "", settings = found.settings, rounds = new_rounds, courses = new_courses, skipped = found.skipped }


func _finish(card: Dictionary) -> void:
	var r := _recorder.finish(card, int(Time.get_unix_time_from_system()))
	_recorder = RoundRecorder.new()
	DirAccess.remove_absolute(folder.path_join(PROGRESS))
	if not r:
		return
	# A phone that reconnects while the result is showing is told about it again.
	if rounds.size() and r.at - rounds[0].at < REPEAT_S and r.course_id == rounds[0].course_id and _scores(r) == _scores(rounds[0]):
		latest = rounds[0]
		return
	latest = r
	var before := GolfStats.bests(rounds)
	rounds.push_front(r)
	_save(_round_path(r.id), r.to_dict())
	var now := GolfStats.bests(rounds)
	var beaten: Array[String] = []
	for key: String in now:
		if now[key].id == r.id and before.has(key):
			beaten.append(key)
	round_saved.emit(r, beaten)
	_earn(Achievements.from_round(rounds))


static func _scores(r: RoundRecord) -> Array:
	return r.card.rows.map(func(row: Dictionary) -> Dictionary: return row.scores)


func _earn(ids: Array[String]) -> void:
	var fresh: Array[String] = []
	for id in ids:
		if not earned.has(id):
			earned[id] = int(Time.get_unix_time_from_system())
			fresh.append(id)
	if fresh.size():
		_save(folder.path_join(EARNED), earned)
		achieved.emit(fresh)


func _load_all() -> void:
	rounds.clear()
	var from := folder.path_join("rounds")
	if DirAccess.dir_exists_absolute(from):
		for file in DirAccess.get_files_at(from):
			var r := RoundRecord.read(_load(from.path_join(file))) if file.get_extension() == "dat" else null
			if r and r.id == file.get_basename():
				rounds.append(r)
	_sort()
	earned = {}
	var saved := _load(folder.path_join(EARNED))
	for id: Variant in saved:
		if id is String and saved[id] is int:
			earned[id] = saved[id]


func _sort() -> void:
	rounds.sort_custom(func(a: RoundRecord, b: RoundRecord) -> bool: return a.at > b.at if a.at != b.at else a.id > b.id)


func _round_path(id: String) -> String:
	return folder.path_join("rounds").path_join(id + ".dat")


static func _empty(path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		for file in DirAccess.get_files_at(path):
			DirAccess.remove_absolute(path.path_join(file))


static func _save(path: String, d: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	App._save(path, d)


static func _load(path: String) -> Dictionary:
	return App._load(path)
