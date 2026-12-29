class_name Backup
## Everything the player would miss, in one file they can keep anywhere: settings with the measured
## swing, rounds, achievements and imported courses.
##
## The file: "GYROGOLF", version, size of the index, the index ({files: [[name, size], ...]}), the
## files one after the other, and a SHA-256 of all of it. The checksum finds damage. It proves nothing
## about who made the file, so every part is also checked like a stranger's. Nothing on the phone
## changes until all of it has been read. All functions here are slow: call them from a worker thread.

## What other pieces keep with Store.save_piece(). Each must cope with odd values in its own file. A
## restore replaces them.
const OTHERS: Array[String] = ["practice", "swings", "season"]

const EXTENSION := "gyrogolf"
const VERSION := 1
const _MAGIC := "GYROGOLF"
const _HASH_SIZE := 32
const _MAX_INDEX := 1 << 20
const _MAX_SMALL := 1 << 20
const _MAX_OTHER := 1 << 24
const _MAX_COURSE := 80000000
const _MAX_FILES := 20000
const _CHUNK := 1 << 20
## Far more than anyone plays. Without a limit a made-up file could freeze the game at every start.
const MAX_ROUNDS := 3000


## Returns an error for the player, or "". `courses` are paths of course files.
static func write(path: String, settings: Dictionary, rounds: Array[RoundRecord], earned: Dictionary, courses: PackedStringArray) -> String:
	const FULL := "The backup couldn't be saved. Check that the phone has free space."
	var small := { "settings": var_to_bytes(settings), "earned": var_to_bytes(earned) }
	for r: RoundRecord in rounds.slice(0, MAX_ROUNDS):
		small["rounds/" + r.id] = var_to_bytes(r.to_dict())
	for other in OTHERS:
		var saved := Store.load_piece(other)
		if not saved.is_empty() and _fits(saved):
			small["others/" + other] = var_to_bytes(saved)
	var index := []
	for name: String in small:
		index.append([name, small[name].size()])
	for course in courses:
		index.append(["courses/" + course.get_file().get_basename(), FileAccess.get_file_as_bytes(course).size()])
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if not f:
		return FULL
	var head := var_to_bytes({ files = index })
	f.store_buffer(_MAGIC.to_ascii_buffer())
	f.store_32(VERSION)
	f.store_32(head.size())
	f.store_buffer(head)
	for name: String in small:
		f.store_buffer(small[name])
	for course in courses:
		f.store_buffer(FileAccess.get_file_as_bytes(course))
	var ok := f.get_error() == OK
	f.close()
	if ok:
		var digest := _digest(path, 0)
		f = FileAccess.open(path, FileAccess.READ_WRITE)
		f.seek_end()
		f.store_buffer(digest)
		ok = f.get_error() == OK
		f.close()
	return "" if ok else FULL


## Which of OTHERS write() leaves out, because read() would refuse them.
static func left_out() -> PackedStringArray:
	return PackedStringArray(OTHERS.filter(func(other: String) -> bool: return not _fits(Store.load_piece(other))))


static func _fits(piece: Dictionary) -> bool:
	return NetGuard._sane(piece) and var_to_bytes(piece).size() <= _MAX_OTHER


## Copies a finished backup to where the player chose, and reads it back to be sure.
static func copy(from: String, to: String) -> bool:
	var source := FileAccess.open(from, FileAccess.READ)
	var target := FileAccess.open(to, FileAccess.WRITE)
	if not source or not target:
		return false
	while source.get_position() < source.get_length():
		target.store_buffer(source.get_buffer(_CHUNK))
	target.close()
	return _is_undamaged(to)


## {error, settings, rounds: Array[RoundRecord], earned, courses: paths in `staging`, others: file
## name -> what is in it, skipped: courses that can't be used, left_out: OTHERS that can't be used}. With an error there is nothing else to use.
static func read(path: String, staging: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return { error = "That file couldn't be opened." }
	var length := f.get_length()
	if length < _MAGIC.length() + 8 + _HASH_SIZE or f.get_buffer(_MAGIC.length()) != _MAGIC.to_ascii_buffer():
		return { error = "That isn't a GyroGolf backup." }
	var version := f.get_32()
	if version > VERSION:
		return { error = "That backup was made by a newer version of GyroGolf. Update the game first." }
	if not _is_undamaged(path):
		return { error = "That backup is damaged, so nothing was changed." }
	const ODD := { error = "That backup can't be used, so nothing was changed." }
	var head_size := f.get_32()
	var head: Variant = bytes_to_var(f.get_buffer(head_size)) if head_size >= 4 and head_size <= _MAX_INDEX else null
	if not (head is Dictionary and head.get("files") is Array) or head.files.size() > _MAX_FILES:
		return ODD
	var end := length - _HASH_SIZE
	var out := { error = "", settings = {}, rounds = [] as Array[RoundRecord], earned = {}, courses = PackedStringArray(), others = {}, skipped = 0, left_out = PackedStringArray() }
	for entry: Variant in head.files:
		if not (entry is Array and entry.size() == 2 and entry[0] is String and entry[1] is int):
			return ODD
		var name: String = entry[0]
		var size: int = entry[1]
		var most := _MAX_COURSE if name.begins_with("courses/") else _MAX_OTHER if name.begins_with("others/") else _MAX_SMALL
		if size < 4 or size > most or size > end - f.get_position():
			return ODD
		if name.begins_with("courses/"):
			var next := f.get_position() + size
			var staged := _stage_course(f, name.trim_prefix("courses/"), size, staging)
			if staged != "":
				out.courses.append(staged)
			else:
				out.skipped += 1
			f.seek(next)
			continue
		var value: Variant = bytes_to_var(f.get_buffer(size))
		if not value is Dictionary:
			return ODD
		if name == "settings":
			out.settings = _check_settings(value)
			if out.settings.is_empty():
				return ODD
		elif name == "earned":
			for id: Variant in value:
				if Achievements.ALL.has(id) and value[id] is int:
					out.earned[id] = value[id]
		elif name.trim_prefix("others/") in OTHERS:
			var other := name.trim_prefix("others/")
			if NetGuard._sane(value):
				out.others[other] = value
			else:
				out.left_out.append(other)
		elif name.begins_with("rounds/") and out.rounds.size() < MAX_ROUNDS:
			var r := RoundRecord.read(value)
			if not r:
				return ODD
			out.rounds.append(r)
	return out


## Reads the course as if it came from another phone, and writes it out again.
static func _stage_course(f: FileAccess, id: String, size: int, staging: String) -> String:
	if not CourseLibrary.is_valid_id(id) or id == "demo":
		return ""
	DirAccess.make_dir_recursive_absolute(staging)
	var raw := staging.path_join("raw")
	var out := FileAccess.open(raw, FileAccess.WRITE)
	if not out:
		return ""
	out.store_buffer(f.get_buffer(size))
	out.close()
	var course := CourseLibrary.read_file(raw)
	DirAccess.remove_absolute(raw)
	if course:
		var packed := NetGuard.pack_course(course)
		course = NetGuard.unpack_course(packed.size, packed.bytes)
	var path := staging.path_join(id + ".course")
	return path if course and course.id == id and CourseLibrary.write_file(course, path) else ""


## Known settings with sensible values, or {}.
static func _check_settings(d: Dictionary) -> Dictionary:
	if not NetGuard._sane(d):
		return {}
	var s := GameSettings.new()
	var usual := GameSettings.new()
	s.from_dict(d)
	s.player.from_dict(NetGuard.player(s.player.to_dict(), s.player.id.left(64)).to_dict())
	for key: String in ["effects_volume", "ambience_volume"]:
		s.set(key, clampf(s.get(key), 0.0, 1.0))
	for rule: Array in [["units", [&"yards", &"metres"]], ["quality", [&"auto", &"low", &"medium", &"high"]], ["tv_layout", [&"auto", &"on", &"off"]]]:
		if not s.get(rule[0]) in rule[1]:
			s.set(rule[0], usual.get(rule[0]))
	# A swing speed near zero would turn every twitch into a full shot.
	s.profile.full_omega = clampf(s.profile.full_omega, 5.0, 60.0)
	s.profile.putt_omega = clampf(s.profile.putt_omega, 0.3, 15.0)
	for key: String in ["face_bias_deg", "path_bias_deg", "lift_bias_deg"]:
		s.profile.set(key, clampf(s.profile.get(key), -90.0, 90.0))
	if not _is_usual_round(s.last_round):
		s.last_round = RoundConfig.new()
	return s.to_dict()


## The setup screen offers nothing outside this. A gale of a million metres a second would hang the ball flight.
static func _is_usual_round(c: RoundConfig) -> bool:
	return Kit.FORMATS.has(c.format) and Kit.WEATHERS.has(c.weather) and SetupScreen.TIMES.has(c.time_of_day) and c.max_strokes >= 1 and c.max_strokes <= RoundConfig.NO_LIMIT and c.mode == &"round" \
		and c.mulligans >= 0 and c.mulligans <= 99 and c.gimme_m >= 0.0 and c.gimme_m <= 10.0 and c.own_wind_ms >= 0.0 and c.own_wind_ms <= 40.0 \
		and absf(c.own_temp_c) <= 60.0 and c.own_rain_mm_h >= 0.0 and c.own_rain_mm_h <= 100.0


static func _is_undamaged(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f or f.get_length() <= _HASH_SIZE:
		return false
	f.seek(f.get_length() - _HASH_SIZE)
	return f.get_buffer(_HASH_SIZE) == _digest(path, _HASH_SIZE)


## Of the whole file but the last `leave` bytes.
static func _digest(path: String, leave: int) -> PackedByteArray:
	var f := FileAccess.open(path, FileAccess.READ)
	var sum := HashingContext.new()
	sum.start(HashingContext.HASH_SHA256)
	var left := f.get_length() - leave
	while left > 0:
		var part := f.get_buffer(mini(left, _CHUNK))
		if part.is_empty():
			break
		sum.update(part)
		left -= part.size()
	return sum.finish()
