class_name Updater
extends Companion
## Finds out whether a newer version of the game is ready, from its releases on GitHub. Sends nothing
## about the phone or the player, and treats every failure as "nothing new".

## By number, because an address with a name in it would break if the repo were renamed.
const RELEASE := "https://api.github.com/repositories/1469143065/releases/tags/%s"
const MAX_BYTES := 200_000
const TIMEOUT_S := 10.0

## The newer version's name, or "" when there is none or it isn't known. `told` sends `update` when it changes.
var newer := ""

var _url := ""
var _fetcher := Fetcher.new()
var _asking := false
var _answered := false


func _init() -> void:
	add_child(_fetcher)


func handle_event(name: StringName, data: Dictionary) -> void:
	# tools/build.sh says which builds have this feature. Without an answer it asks again at the next menu.
	if name != &"menu" or not OS.has_feature("updates"):
		return
	if not data.settings.check_updates:
		newer = ""
		_answered = false
	elif not _asking and not _answered:
		look(Platform.app_build())


## Asks once whether there is a build newer than `build`. tag: `latest` is what players get.
func look(build: int, tag := "latest") -> void:
	_asking = true
	var answer := await _fetcher.fetch(RELEASE % tag, MAX_BYTES, TIMEOUT_S)
	_asking = false
	if answer.code != 200:
		Platform.log_line("update", "no answer (%d)" % answer.code)
		return
	_answered = true
	var found := read(answer.body.get_string_from_utf8(), build, tag)
	Platform.log_line("update", "newer version: %s" % found.get("version", "none"))
	if not found.is_empty():
		newer = found.version
		_url = found.url
		told.emit(&"update", { version = newer })


## Opens the download in the phone's browser, which then offers to install it.
func open_download() -> void:
	var opened := is_download(_url) and OS.shell_open(_url) == OK
	Platform.log_line("update", "download opened: %s" % opened)
	if not opened:
		told.emit(&"notice", { text = "The download could not be opened." })


## {version, url} of a build newer than `build`, else {}.
## .github/workflows/app.yml titles a release "GyroGolf <tag> (build <number>)" once its app,
## gyrogolf-<tag>.apk, is up. The old game's releases have other file names, so they never match.
static func read(text: String, build: int, tag := "latest") -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {}
	var title := RegEx.create_from_string("\\(build ([0-9]{1,9})\\)$").search(str(json.data.get("name")))
	var files: Variant = json.data.get("assets")
	if not title or title.get_string(1).to_int() <= build or not files is Array:
		return {}
	for file: Variant in files:
		if file is Dictionary and file.get("name") == "gyrogolf-%s.apk" % tag and is_download(str(file.get("browser_download_url"))):
			# tools/build.sh names version 0.N after build N.
			return { version = "0." + title.get_string(1), url = file.browser_download_url }
	return {}


## Only an app file on GitHub itself is ever opened.
static func is_download(url: String) -> bool:
	return RegEx.create_from_string("^https://github\\.com/[A-Za-z0-9._/-]+\\.apk$").search(url) != null
