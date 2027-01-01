extends TestCase
## Finding a newer version of the game. No internet needed: the release text is written here.

const URL := "https://github.com/owner/repo/releases/download/latest/GyroGolf.apk"


func _release(notes := "Build 90 of 0a1b2c3, signed with the release key.", file := "GyroGolf.apk", url := URL) -> String:
	return JSON.stringify({ name = "GyroGolf", body = notes, assets = [{ name = "1-menu.png", browser_download_url = "x" }, { name = file, browser_download_url = url }] })


func test_only_a_higher_build_is_an_update() -> void:
	check(Updater.read(_release(), 83) == { version = "0.90", url = URL }, "a newer build is found")
	check(Updater.read(_release(), 90) == {}, "the same build is not an update")
	check(Updater.read(_release(), 104) == {}, "an older build is not an update")


func test_the_old_game_is_never_offered() -> void:
	check(Updater.read(_release("GyroGolf (latest build 14)", "gyrogolf.apk"), 1) == {}, "old notes and file")


func test_the_file_may_be_renamed() -> void:
	var url := URL.replace("GyroGolf.apk", "gyrogolf-latest.apk")
	check(Updater.read(_release("Build 90 of 0a1b2c3", "gyrogolf-latest.apk", url), 83) == { version = "0.90", url = url }, "the earlier file name")


func test_strange_answers_are_ignored() -> void:
	for text: String in ["", "<html>", "[]", "{}", "null", '{"body": 5, "assets": 5}', '{"body": "Build 90 of x", "assets": [5, {}]}',
			_release("Build 99999999999999999999 of x"), _release("Build soon")]:
		check(Updater.read(text, 1) == {}, "accepted " + text)


func test_only_github_downloads_are_opened() -> void:
	check(Updater.is_download(URL), "the real address")
	for url: String in ["http://github.com/a/b.apk", "https://github.com.evil.example/a.apk", "https://github.com@evil.example/a.apk",
			"https://example.com/a.apk", "https://github.com/a/b.html", "intent://a.apk", "https://github.com/a.apk\nx", ""]:
		check(not Updater.is_download(url), "accepted " + url)
		check(Updater.read(_release("Build 90 of 0a1b2c3", "GyroGolf.apk", url), 1) == {}, "offered " + url)


## The game only finds updates if releases keep the description and file name it looks for.
func test_the_build_names_releases_the_way_the_game_reads_them() -> void:
	var workflow := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../.github/workflows/app.yml"))
	check(workflow.contains('NOTES="Build ${{ github.run_number }} of '), "the start of the description changed")
	check(workflow.contains("FILE=GyroGolf.apk"), "file name changed")
	check(workflow.contains("VERSION_CODE: ${{ github.run_number }}"), "build number changed")


## Stands in for GitHub.
class FakeFetcher extends Fetcher:
	var code := 200
	var text := ""
	var asked := 0

	func fetch(_url: String, _max_bytes: int, _timeout := 30.0, _headers := PackedStringArray(), _post := "") -> Dictionary:
		asked += 1
		await get_tree().process_frame
		return { code = code, body = text.to_utf8_buffer(), headers = {} }


func _updater(news: Array) -> Updater:
	var updater := Updater.new()
	updater._fetcher.free()
	updater._fetcher = FakeFetcher.new()
	updater._fetcher.text = _release()
	updater.add_child(updater._fetcher)
	updater._may_look = true
	updater.told.connect(func(name: StringName, data: Dictionary) -> void: news.append([name, data]))
	add_child(updater)
	return updater


func _wait() -> void:
	for i in 3:
		await tree.process_frame


func test_the_setting_works_at_once() -> void:
	var news := []
	var updater := _updater(news)
	updater.set_wanted(false)
	updater.handle_event(&"menu", {})
	await _wait()
	check(updater._fetcher.asked == 0, "asked while switched off")
	updater.set_wanted(true)
	await _wait()
	check(news == [[&"update", { version = "0.90" }]], str(news))
	updater.handle_event(&"menu", {})
	updater.set_wanted(true)
	await _wait()
	check(updater._fetcher.asked == 1, "asked again after an answer")
	updater.set_wanted(false)
	check(updater.newer == "" and news[-1] == [&"update", { version = "" }], "the button stayed")
	# Switched off while the answer is on its way.
	updater.set_wanted(true)
	updater.set_wanted(false)
	await _wait()
	check(updater.newer == "" and news.size() == 2, "a late answer brought the button back")


func test_no_internet_is_quiet_and_tried_again_at_the_next_menu() -> void:
	var news := []
	var updater := _updater(news)
	updater._fetcher.code = 0
	updater.set_wanted(true)
	await _wait()
	check(news.is_empty() and updater.newer == "", "spoke up without an answer")
	updater._fetcher.code = 200
	updater.handle_event(&"menu", {})
	await _wait()
	check(updater.newer == "0.90", "never tried again")


func test_only_builds_players_get_look_for_updates() -> void:
	var updater := Updater.new()
	check(not updater._may_look, "a test build may look")
	updater.free()
	check(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../tools/build.sh")).contains('custom_features="updates"'), "no build has the feature")


func test_the_update_button_explains_then_downloads() -> void:
	var gallery := UiGallery.new()
	add_child(gallery)
	gallery.menu()
	check(gallery.ui.top().find_children("*", "Button", true, false).all(func(b: Button) -> bool: return b.text != "Update"), "a button without an update")
	gallery.scenes().update_sheet.call()
	check(gallery.press("Download"), "no Download button")
	check(gallery.sent[-1] == [&"get_update", {}], str(gallery.sent))
