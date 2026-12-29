class_name CourseLibrary
extends Node
## Courses saved on this phone, the ones that come with the game, and finding and importing new ones.
## Never blocks the screen: long work runs on worker threads.

signal import_progress(fraction: float, message: String)

const BUILTIN := "res://course/builtin"
const _FILE_VERSION := 2         ## 1 had plain heights
const _FINE := 512.0             ## heights are saved in 512ths of a metre: they look the same and pack far smaller
const _MAX_COURSE_BYTES := 80000000

## Where imported courses are kept. Tests point it elsewhere.
var folder := "user://courses"

var _work := BackgroundWork.new()
var _importer := CourseImporter.new()
var _importing := false
var _replaced := false
var _cancels := 0
var _list: Array[Dictionary] = []


func _ready() -> void:
	add_child(_work)
	add_child(_importer)
	_importer.progress.connect(func(f: float, message: String) -> void: import_progress.emit(f, message))


## [{id, name, place, holes: int, numbers: PackedInt32Array, par: int, builtin: bool}], the player's own courses first.
func list() -> Array[Dictionary]:
	if _list.is_empty():
		for own: bool in [true, false]:
			var from := folder if own else BUILTIN
			var part: Array[Dictionary] = []
			for file in DirAccess.get_files_at(from) if DirAccess.dir_exists_absolute(from) else PackedStringArray():
				var about := _read_about(from.path_join(file)) if file.get_extension() == "course" else {}
				if about.size() and about.id == file.get_basename() and not _list.any(func(c: Dictionary) -> bool: return c.id == about.id):
					about.builtin = not own
					part.append(about)
			part.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.name.naturalnocasecmp_to(b.name) < 0)
			_list.append_array(part)
		_list.append({ id = "demo", name = "GyroGolf Links", place = "Practice course", holes = 3, numbers = PackedInt32Array([1, 2, 3]), par = 12, builtin = true })
	return _list.duplicate(true)


## Has the player imported this one, even if it also comes with the game? load_course() opens theirs.
func has_own(id: String) -> bool:
	return is_valid_id(id) and FileAccess.file_exists(_path(id))


## Awaitable. Null if it is missing or damaged.
func load_course(id: String) -> CourseData:
	var out := [null]
	if id == "demo":
		await _work.run(func() -> void: out[0] = DemoCourse.build())
	elif is_valid_id(id):
		var path := _path(id)
		if not FileAccess.file_exists(path):
			path = BUILTIN.path_join(id + ".course")
		await _work.run(func() -> void: out[0] = read_file(path))
	else:
		await get_tree().process_frame
	return out[0]


## Awaitable. {ok, error, results: [{ref, name, place, lat, lon, box}]}
func search(text: String) -> Dictionary:
	return await _importer.search(text)


## Awaitable; `hit` is one of the search results. {ok, error, id, replaced}. `replaced`: it was
## cancelled and another import has begun, so there is nothing to tell the player. A club with several courses adds
## them all; `id` is the main one.
func import_course(hit: Dictionary) -> Dictionary:
	var cancels := _cancels
	# A cancelled import still has to finish the step it is on.
	while _importing and _importer.is_cancelling():
		_replaced = true
		await get_tree().process_frame
		if cancels != _cancels:
			return { ok = false, replaced = false, error = "Import cancelled.", id = "" }
	if _importing:
		return { ok = false, error = "Another course is still being imported.", id = "" }
	_importing = true
	var result := await _importer.import_course(hit)
	var error: String = result.error
	if error == "":
		var saved := [true]
		await _work.run(func() -> void:
			for c: CourseData in result.courses:
				saved[0] = saved[0] and write_file(c, _path(c.id)))
		_list.clear()
		if saved[0]:
			import_progress.emit(1.0, "Ready to play")
		else:
			error = "The course couldn't be saved. Check that the phone has free space."
	_importing = false
	var replaced := _replaced
	_replaced = false
	return { ok = error == "", replaced = replaced, error = error, id = result.courses[0].id if error == "" else "" }


func cancel_import() -> void:
	_cancels += 1
	_importer.cancel()


## Saves a course received from another phone.
func store(course: CourseData) -> bool:
	if not course or not is_valid_id(course.id) or course.id == "demo":
		return false
	_list.clear()
	return write_file(course, _path(course.id))


func is_importing() -> bool:
	return _importing


func remove(id: String) -> void:
	if is_valid_id(id) and FileAccess.file_exists(_path(id)):
		DirAccess.remove_absolute(_path(id))
		_list.clear()


## Ids become file names, and can come from another phone.
static func is_valid_id(id: String) -> bool:
	return RegEx.create_from_string("^[a-z0-9][a-z0-9-]{0,47}$").search(id) != null


## A course file is a short description, read for the menu, then the compressed course.
static func write_file(course: CourseData, path: String) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var data := course.to_dict()
	data.erase("heights")
	data.steps = _pack(course.heights, course.cols)
	var raw := var_to_bytes(data)
	var par := 0
	for h in course.holes:
		par += h.par
	# Written beside the old file and swapped in, so a full phone can't destroy a saved course.
	var part := path + ".part"
	var f := FileAccess.open(part, FileAccess.WRITE)
	if not f:
		return false
	f.store_var({ version = _FILE_VERSION, id = course.id, name = course.name, place = course.place, holes = course.holes.size(), par = par,
		numbers = PackedInt32Array(course.holes.map(func(h: HoleData) -> int: return h.number)), bytes = raw.size() })
	f.store_buffer(raw.compress(FileAccess.COMPRESSION_ZSTD))
	var ok := f.get_error() == OK
	f.close()
	if ok:
		ok = DirAccess.rename_absolute(part, path) == OK
	if not ok:
		DirAccess.remove_absolute(part)
	return ok


static func read_file(path: String) -> CourseData:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return null
	var about: Variant = f.get_var()
	if not about is Dictionary or about.get("version") not in [1, _FILE_VERSION] or not about.get("bytes") is int or about.bytes <= 0 or about.bytes > _MAX_COURSE_BYTES:
		return null
	var raw := f.get_buffer(f.get_length() - f.get_position()).decompress(about.bytes, FileAccess.COMPRESSION_ZSTD)
	var data: Variant = bytes_to_var(raw) if raw.size() == about.bytes else null
	if data is Dictionary and data.get("steps") is PackedInt32Array and data.get("cols") is int and data.cols > 0 and data.steps.size() % data.cols == 0:
		data.heights = _unpack(data.steps, data.cols)
	return CourseData.from_dict(data) if data is Dictionary else null


## Ground rarely changes slope at once, so what is left after taking off the slope of the row before is
## mostly zeros, and half the size once compressed.
static func _pack(heights: PackedFloat32Array, cols: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(heights.size())
	for row in range(0, heights.size(), cols):
		var last := 0
		for i in range(row, row + cols):
			var above := roundi(heights[i - cols] * _FINE) if row > 0 else 0
			var change := roundi(heights[i] * _FINE) - above
			out[i] = change - last
			last = change
	return out


static func _unpack(steps: PackedInt32Array, cols: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(steps.size())
	for row in range(0, steps.size(), cols):
		var change := 0
		for i in range(row, row + cols):
			change += steps[i]
			out[i] = (out[i - cols] if row > 0 else 0.0) + change / _FINE
	return out


func _path(id: String) -> String:
	return folder.path_join(id + ".course")


static func _read_about(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	var about: Variant = f.get_var() if f else null
	if not about is Dictionary or about.get("version") not in [1, _FILE_VERSION]:
		return {}
	var out := {}
	for key: String in ["id", "name", "place", "holes", "par"]:
		if typeof(about.get(key)) != (TYPE_INT if key in ["holes", "par"] else TYPE_STRING):
			return {}
		out[key] = about[key]
	# The map may lack some holes. Files from before 0.84 don't say which.
	var numbers: Variant = about.get("numbers")
	out.numbers = numbers if numbers is PackedInt32Array and numbers.size() == out.holes else PackedInt32Array(range(1, clampi(out.holes, 0, 72) + 1))
	return out
