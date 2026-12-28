class_name AppLog
extends Logger
## The app's own log files: everything printed and every error, from any thread. The newest few are
## kept on the phone and leave it only when the player shares them.

const KEEP := 6
const MAX_BYTES := 300_000

var folder: String

var _file: FileAccess
var _mutex := Mutex.new()


func _init(log_folder: String) -> void:
	folder = log_folder
	DirAccess.make_dir_recursive_absolute(folder)
	_next_file()


func _log_message(message: String, _error: bool) -> void:
	_write(message.strip_edges())


func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, _type: int, backtraces: Array[ScriptBacktrace]) -> void:
	var text := "ERROR %s (%s:%d %s)" % [rationale if rationale != "" else code, file, line, function]
	for trace in backtraces:
		text += "\n" + trace.format()
	_write(text)


## Every kept log in one text, oldest first.
func read_all() -> String:
	_mutex.lock()
	var text := ""
	for name in _names():
		text += "===== %s =====\n%s\n" % [name, FileAccess.get_file_as_string(folder.path_join(name))]
	_mutex.unlock()
	return text


# Must not print or raise an error: that would come straight back here.
func _write(text: String) -> void:
	_mutex.lock()
	if _file:
		_file.store_line("%s %s" % [Time.get_time_string_from_system(), text])
		# A crash gives no other chance to save it.
		_file.flush()
		if _file.get_length() > MAX_BYTES:
			_next_file()
	_mutex.unlock()


func _next_file() -> void:
	var name := "%s-%07d.txt" % [Time.get_datetime_string_from_system(true).replace(":", "-"), Time.get_ticks_msec()]
	_file = FileAccess.open(folder.path_join(name), FileAccess.WRITE)
	var names := _names()
	# The clock may have been set back, which would sort the new file among the old.
	names.erase(name)
	for old in names.slice(0, maxi(0, names.size() - KEEP + 1)):
		DirAccess.remove_absolute(folder.path_join(old))


func _names() -> PackedStringArray:
	var names := DirAccess.get_files_at(folder)
	names.sort()
	return names
