class_name Store
## Small saved files. Everything the player would miss goes in FOLDER, one file per piece, so that
## a backup can take the whole folder. Files hold plain values only: reading one never creates objects.

const FOLDER := "user://save/"


## What a piece saved under its name (letters, digits and _), or {} if there is nothing readable.
static func load_piece(name: String) -> Dictionary:
	return read(_path(name))


static func save_piece(name: String, d: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	return write(_path(name), d)


## Never half a file: it is written beside the old one, then swapped.
static func write(path: String, d: Dictionary) -> bool:
	var f := FileAccess.open(path + ".new", FileAccess.WRITE)
	if not f:
		return false
	var ok := f.store_var(d) and f.get_error() == OK
	f.close()
	if not ok:
		DirAccess.remove_absolute(path + ".new")
		return false
	var swapped := DirAccess.rename_absolute(path + ".new", path) == OK
	keep()
	return swapped


## Call after renaming a saved file. A browser copies files to lasting storage after one was written or deleted but
## not renamed, so it may keep only the old name when the page closes. Does nothing in the app.
static func keep() -> void:
	JavaScriptBridge.force_fs_sync()


static func read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return {}
	var v: Variant = f.get_var()
	return v if v is Dictionary else {}


static func _path(name: String) -> String:
	return FOLDER.path_join(name + ".dat")
