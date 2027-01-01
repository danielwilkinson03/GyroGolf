class_name Updater
extends Companion
## Finds out whether a newer version of the game is ready, from its releases on GitHub. Sends nothing
## about the phone or the player, and treats every failure as "nothing new".

## By number, because an address with a name in it would break if the repo were renamed.
const RELEASE := "https://api.github.com/repositories/1469143065/releases/tags/latest"
const MAX_BYTES := 200_000
const TIMEOUT_S := 10.0

## The newer version's name, or "" when there is none or it isn't known. `told` sends `update` when it changes.
var newer := ""

var _url := ""
var _fetcher := Fetcher.new()
## tools/build.sh says which builds have this feature.
var _may_look := OS.has_feature("updates")
var _wanted := false
var _asking := false
var _answered := false


func _init() -> void:
	add_child(_fetcher)


## The player's setting, at the start and whenever it changes.
func set_wanted(on: bool) -> void:
	_wanted = on
	if on:
		_look_once()
	else:
		_answered = false
		_set_newer({})


func handle_event(name: StringName, _data: Dictionary) -> void:
	# There may have been no internet the last time.
	if name == &"menu":
		_look_once()


func _look_once() -> void:
	if not _may_look or not _wanted or _asking or _answered:
		return
	_asking = true
	var answer := await look(Platform.app_build())
	_asking = false
	# The player may have switched it off meanwhile.
	if _wanted and answer.code == 200:
		_answered = true
		_set_newer(answer.found)


## Awaitable. {code, found}: whether GitHub answered (200) and what read() made of it.
func look(build: int) -> Dictionary:
	var answer := await _fetcher.fetch(RELEASE, MAX_BYTES, TIMEOUT_S)
	var found := read(answer.body.get_string_from_utf8(), build) if answer.code == 200 else {}
	Platform.log_line("update", "newer version: %s" % found.get("version", "none") if answer.code == 200 else "no answer (%d)" % answer.code)
	return { code = answer.code, found = found }


func _set_newer(found: Dictionary) -> void:
	var before := newer
	newer = found.get("version", "")
	_url = found.get("url", "")
	if newer != before:
		told.emit(&"update", { version = newer })


## Opens the download in the phone's browser, which then offers to install it.
func open_download() -> void:
	var opened := is_download(_url) and OS.shell_open(_url) == OK
	Platform.log_line("update", "download opened: %s" % opened)
	if not opened:
		told.emit(&"notice", { text = "The download could not be opened." })


## {version, url} of a build newer than `build`, else {}.
## .github/workflows/app.yml starts the release's description with "Build <number> of" once its app
## is up. The app is the only .apk file there; its name may change.
static func read(text: String, build: int) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {}
	var notes := RegEx.create_from_string("^Build ([0-9]{1,9}) of ").search(str(json.data.get("body")))
	var files: Variant = json.data.get("assets")
	if not notes or notes.get_string(1).to_int() <= build or not files is Array:
		return {}
	for file: Variant in files:
		if file is Dictionary and is_download(str(file.get("browser_download_url"))):
			# tools/build.sh names version 0.N after build N.
			return { version = "0." + notes.get_string(1), url = file.browser_download_url }
	return {}


## Only an app file on GitHub itself is ever opened.
static func is_download(url: String) -> bool:
	return RegEx.create_from_string("^https://github\\.com/[A-Za-z0-9._/-]+\\.apk$").search(url) != null
