class_name Records
extends Companion
## This phone's golfing history: every finished round of the phone's owner, achievements, and the
## backup file. It only listens to a round and never changes one.

const ROUNDS := "records"
const ACHIEVEMENTS := "achievements"
## Rounds not finished yet, by id. Not worth a backup.
const PROGRESS := "user://round_record.dat"
## A round someone else hosted may never be finished, so only the newest are kept.
const MAX_UNFINISHED := 5
const IN_USE := "Nothing was restored, because a round, lobby or course import is open. Leave it and try again."

## Where imported courses are. Tests point it elsewhere.
var courses_folder := "user://courses"
## Newest first.
var rounds: Array[RoundRecord] = []
## Achievement id -> when it was earned, in seconds since 1970.
var earned := {}
## For what it says itself. Set by App.
var units: StringName = &"yards"

## What to say once the game has started again with restored files.
static var _restored := ""

var _recorder := RoundRecorder.new()
## The newest `round` event.
var _about := {}
var _par := 4
## The last round that ended without counting: a phone that reconnects is told about it again.
var _left_out := ""
var _work := BackgroundWork.new()


func _ready() -> void:
	add_child(_work)
	_load_all()


func handle_event(name: StringName, data: Dictionary) -> void:
	var before: RoundRecorder = null
	match name:
		&"round":
			# The host of the round may be anyone.
			var id := str(data.get("id", ""))
			# A round that is started again counts, or not, as this phone last chose.
			if _recorder.round_id() != id and _recorder.is_restarted_by(str(data.get("restarts", ""))):
				before = _recorder
				_forget_progress()
			_about = data.merged({ id = id }, true)
			# A phone that reconnects still knows it, and better than the file does.
			if _recorder.round_id() == "" or _recorder.round_id() != id or _recorder.me != owner_id:
				_recorder = RoundRecorder.new()
				var saved: Variant = Store.read(PROGRESS).get(id)
				if saved is Dictionary and saved.get("me") == owner_id:
					_recorder.from_dict(saved)
				_recorder.me = owner_id
		&"hole":
			_par = data.hole.par
	var hole := _recorder.handle_event(name, data)
	if before != null:
		_recorder.set_counts(before.counts())
		_recorder.set_unlocked(before.unlocked())
	if not hole.is_empty() and _recorder.counts():
		_recorder.set_unlocked(_recorder.unlocked() + _earn(Achievements.from_hole(hole, _par)))
	if name in [&"hole", &"outcome"] and _recorder.is_following():
		_keep_progress()
	elif name == &"round_over":
		_finish(data)


func round_by_id(id: String) -> RoundRecord:
	for r in rounds:
		if r.id == id:
			return r
	return null


## Whether a round is being played that could go into the stats.
func is_following() -> bool:
	return _recorder.is_following()


func is_counting() -> bool:
	return _recorder.counts()


## For the round being played, on this phone only. Leaving it out takes back what it unlocked,
## unless a finished round earned it as well, and counting it after all gives that again.
func count_round(on: bool) -> void:
	_recorder.set_counts(on)
	if not _recorder.unlocked().is_empty():
		var elsewhere := {}
		if not on:
			for r in rounds:
				for id in Achievements.from_holes(r):
					elsewhere[id] = true
		for id: String in _recorder.unlocked():
			if on:
				earned.get_or_add(id, int(Time.get_unix_time_from_system()))
			elif not elsewhere.has(id):
				earned.erase(id)
		Store.save_piece(ACHIEVEMENTS, earned)
	_keep_progress()


## Forgets every round and achievement. False if the phone could not save that. Rounds that aren't
## finished no longer count, or their first holes would bring back what was just removed.
func reset() -> bool:
	rounds.clear()
	earned = {}
	_recorder.set_counts(false)
	_recorder.set_unlocked([])
	var unfinished := Store.read(PROGRESS)
	for id: Variant in unfinished:
		var kept := RoundRecorder.new()
		kept.from_dict(unfinished[id])
		kept.set_counts(false)
		kept.set_unlocked([])
		unfinished[id] = kept.to_dict()
	var saved := unfinished.is_empty() or Store.write(PROGRESS, unfinished)
	saved = _save_rounds() and saved
	return Store.save_piece(ACHIEVEMENTS, earned) and saved


## Achievements stay: they were earned.
func remove_round(id: String) -> void:
	rounds = rounds.filter(func(r: RoundRecord) -> bool: return r.id != id)
	_save_rounds()


## Makes a picture of the card of the round just played and offers to share it.
func share_card(card: Dictionary) -> void:
	var kept := round_by_id(_about.get("id", ""))
	if kept:
		return share_round(kept)
	# Not a round that is kept, such as one the owner of this phone wasn't in.
	var weather: Dictionary = _about.get("weather", {})
	var once := RoundRecord.read({ version = RoundRecord.VERSION, id = RoundRecord.new_id(0), at = int(Time.get_unix_time_from_system()), me = card.rows[0].id,
		course_name = _about.get("course_name", ""), wind_ms = weather.get("wind_ms"), temp_c = weather.get("temp_c"), card = card })
	if once:
		share_round(once)


func share_round(r: RoundRecord) -> void:
	Platform.share_file(await ScorecardPicture.save(self, r, units))


# --- Backup, called by App ---

func back_up(settings: Dictionary, to_file: bool) -> void:
	_say_backup("Making the backup…", true)
	var made := await make_backup(settings)
	if made.error != "":
		_say_backup(made.error)
	elif not to_file:
		_say_backup("The backup is ready to send." + ScoreWords.left_out(made.left_out))
		Platform.share_file(made.path)
	else:
		_say_backup("")
		Platform.choose_save(made.path.get_file(), func(to: String) -> void:
			if to != "":
				var ok := await copy_backup(made.path, to)
				Platform.log_line("backup", "saved: %s" % ok)
				_say_backup("Backup saved." + ScoreWords.left_out(made.left_out) if ok else "The backup couldn't be saved there. Try another folder."))


## Awaitable. True once everything is saved on the phone: the game must then start again to read it.
## `may_restart` says whether it can: the player may do something else while a file is chosen or read.
func restore_from_file(may_restart: Callable) -> bool:
	if not may_restart.call():
		_say_backup(IN_USE)
		return false
	# In an array: a lambda gets its own copy of a plain value.
	var chosen := []
	Platform.choose_open(func(path: String) -> void: chosen.append(path))
	while chosen.is_empty():
		await get_tree().process_frame
	if chosen[0] == "":
		return false
	_say_backup("Reading the backup…", true)
	var got := await restore(chosen[0], may_restart)
	Platform.log_line("backup", "restored: %s" % (got.error if got.error != "" else "%d rounds, %d courses" % [got.rounds, got.courses]))
	if got.error != "":
		_say_backup(got.error)
		return false
	_restored = ScoreWords.restored(got)
	return true


func say_restored() -> void:
	if _restored != "":
		told.emit(&"notice", { text = _restored })
	_restored = ""


func _say_backup(text: String, busy := false) -> void:
	told.emit(&"backup", { text = text, busy = busy })


## Awaitable. {error, path, left_out: from Backup}: a backup file in the app's own storage, to share or copy.
func make_backup(settings: Dictionary) -> Dictionary:
	var path := "user://share/GyroGolf backup %s.%s" % [Time.get_date_string_from_system(), Backup.EXTENSION]
	var courses := PackedStringArray()
	if DirAccess.dir_exists_absolute(courses_folder):
		for file in DirAccess.get_files_at(courses_folder):
			if file.get_extension() == "course":
				courses.append(courses_folder.path_join(file))
	var out := { error = "", path = path, left_out = PackedStringArray() }
	var list := rounds.duplicate()
	var have := earned.duplicate()
	await _work.run(func() -> void:
		_empty("user://share")
		out.error = Backup.write(path, settings, list, have, courses)
		out.left_out = Backup.left_out())
	return out


## Awaitable. True if the copy is complete.
func copy_backup(from: String, to: String) -> bool:
	var ok := [false]
	await _work.run(func() -> void: ok[0] = Backup.copy(from, to))
	return ok[0]


## Awaitable. {error, rounds: how many were new, courses: how many were new, skipped, left_out}. No round,
## achievement or course on the phone is lost; settings and Backup.OTHERS are replaced.
func restore(path: String, may_replace := func() -> bool: return true) -> Dictionary:
	const STAGING := "user://restore"
	var out: Array[Dictionary] = [{}]
	await _work.run(func() -> void:
		_empty(STAGING)
		out[0] = Backup.read(path, STAGING))
	var found := out[0]
	# From here to the end nothing else can happen in between.
	if found.error == "" and not may_replace.call():
		found.error = IN_USE
	if found.error != "":
		_empty(STAGING)
		return found
	var saved := true
	var new_courses := 0
	DirAccess.make_dir_recursive_absolute(courses_folder)
	for staged: String in found.courses:
		var place := courses_folder.path_join(staged.get_file())
		if not FileAccess.file_exists(place):
			saved = DirAccess.rename_absolute(staged, place) == OK and saved
			new_courses += 1
	_empty(STAGING)
	for other: String in found.others:
		saved = Store.save_piece(other, found.others[other]) and saved
	if not found.settings.is_empty():
		saved = Store.write(App.SETTINGS_PATH, found.settings) and saved
	var new_rounds := 0
	var ids := {}
	for r in rounds:
		ids[r.id] = true
	for r: RoundRecord in found.rounds:
		if not ids.has(r.id) and rounds.size() < Backup.MAX_ROUNDS:
			ids[r.id] = true
			rounds.append(r)
			new_rounds += 1
	_sort()
	saved = _save_rounds() and saved
	for id: String in found.earned:
		earned[id] = mini(earned.get(id, found.earned[id]), found.earned[id])
	saved = Store.save_piece(ACHIEVEMENTS, earned) and saved
	return {
		error = "" if saved else "Not all of the backup could be saved. Free up space on the phone, then restore it again.",
		rounds = new_rounds, courses = new_courses, skipped = found.skipped, left_out = found.left_out,
	}


func _keep_progress() -> void:
	var all := Store.read(PROGRESS)
	# Last in the file is the newest.
	all.erase(_recorder.round_id())
	all[_recorder.round_id()] = _recorder.to_dict()
	for id: Variant in all.keys().slice(0, maxi(0, all.size() - MAX_UNFINISHED)):
		all.erase(id)
	Store.write(PROGRESS, all)


func _forget_progress() -> void:
	var unfinished := Store.read(PROGRESS)
	if unfinished.erase(_recorder.round_id()):
		Store.write(PROGRESS, unfinished)


func _finish(card: Dictionary) -> void:
	var r := _recorder.finish(card, int(Time.get_unix_time_from_system()))
	var id := _recorder.round_id()
	var left_out := id != "" and (not _recorder.counts() or id == _left_out)
	_forget_progress()
	_recorder = RoundRecorder.new()
	if left_out:
		if id != _left_out:
			told.emit(&"notice", { text = "This round didn't count toward your stats and achievements." })
		_left_out = id
		return
	# A phone that reconnects while the result is showing is told about it again.
	if not r or round_by_id(r.id):
		return
	var before := GolfStats.bests(rounds)
	rounds.push_front(r)
	_save_rounds()
	# Nothing is a record the first time.
	var beaten: Array[String] = []
	var mine := GolfStats.of_round(r)
	for key: String in mine:
		if before.has(key) and GolfStats.beats(key, mine[key], before[key].value):
			beaten.append(key)
	if beaten.size():
		told.emit(&"notice", { text = ScoreWords.news(beaten, r, units) })
	_earn(Achievements.from_round(rounds))


## Returns the ones that are new.
func _earn(ids: Array[String]) -> Array[String]:
	var fresh: Array[String] = []
	for id in ids:
		if not earned.has(id):
			earned[id] = int(Time.get_unix_time_from_system())
			fresh.append(id)
	if fresh.size():
		Store.save_piece(ACHIEVEMENTS, earned)
		told.emit(&"notice", { text = ScoreWords.achievement(fresh) })
	return fresh


func _load_all() -> void:
	rounds.clear()
	var list: Variant = Store.load_piece(ROUNDS).get("rounds")
	for d: Variant in list if list is Array else []:
		var r := RoundRecord.read(d) if d is Dictionary else null
		if r:
			rounds.append(r)
	_sort()
	earned = {}
	var saved := Store.load_piece(ACHIEVEMENTS)
	for id: Variant in saved:
		if id is String and saved[id] is int:
			earned[id] = saved[id]


func _save_rounds() -> bool:
	return Store.save_piece(ROUNDS, { rounds = rounds.map(func(r: RoundRecord) -> Dictionary: return r.to_dict()) })


func _sort() -> void:
	rounds.sort_custom(func(a: RoundRecord, b: RoundRecord) -> bool: return a.at > b.at if a.at != b.at else a.id > b.id)


static func _empty(path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		for file in DirAccess.get_files_at(path):
			DirAccess.remove_absolute(path.path_join(file))

