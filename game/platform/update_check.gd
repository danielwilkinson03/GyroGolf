class_name UpdateCheck
extends Node
## Looks for a newer version of the game among its releases on GitHub. Asks once, sends nothing about
## the phone or the player, and treats every failure as "nothing new".

## By number, because the address with a name in it would break if the repo were renamed.
const RELEASE := "https://api.github.com/repositories/1469143065/releases/tags/%s"
const MAX_BYTES := 200_000
const TIMEOUT_S := 10.0

var _fetcher := Fetcher.new()


func _init() -> void:
	add_child(_fetcher)


## Awaitable. {version, url} of a build newer than `build`, else {}. tag: `latest` is what players get.
func find(build: int, tag := "latest") -> Dictionary:
	var answer := await _fetcher.fetch(RELEASE % tag, MAX_BYTES, TIMEOUT_S)
	if answer.code != 200:
		print("[update] no answer (%d)" % answer.code)
		return {}
	var found := read(answer.body.get_string_from_utf8(), build, tag)
	print("[update] newer version: %s" % found.get("version", "none"))
	return found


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


## Only a file on GitHub itself is ever opened.
static func is_download(url: String) -> bool:
	return RegEx.create_from_string("^https://github\\.com/[A-Za-z0-9._/-]+\\.apk$").search(url) != null
