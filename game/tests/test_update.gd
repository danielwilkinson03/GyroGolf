extends TestCase
## Finding a newer version of the game. No internet needed: the release text is written here.

const URL := "https://github.com/owner/repo/releases/download/latest/gyrogolf-latest.apk"


func _release(title := "GyroGolf latest (build 90)", file := "gyrogolf-latest.apk", url := URL) -> String:
	return JSON.stringify({ name = title, assets = [{ name = "1-menu.png", browser_download_url = "x" }, { name = file, browser_download_url = url }] })


func test_only_a_higher_build_is_an_update() -> void:
	check(Updater.read(_release(), 83) == { version = "0.90", url = URL }, "a newer build is found")
	check(Updater.read(_release(), 90) == {}, "the same build is not an update")
	check(Updater.read(_release(), 104) == {}, "an older build is not an update")


func test_the_old_game_is_never_offered() -> void:
	check(Updater.read(_release("GyroGolf (latest build 14)", "gyrogolf.apk"), 1) == {}, "old title and file")
	check(Updater.read(_release("GyroGolf latest (build 14)", "gyrogolf.apk"), 1) == {}, "old file")


func test_strange_answers_are_ignored() -> void:
	for text: String in ["", "<html>", "[]", "{}", "null", '{"name": 5, "assets": 5}', '{"name": "x (build 90)", "assets": [5, {}]}',
			_release("GyroGolf (build 99999999999999999999)"), _release("build soon")]:
		check(Updater.read(text, 1) == {}, "accepted " + text)


func test_only_github_downloads_are_opened() -> void:
	check(Updater.is_download(URL), "the real address")
	for url: String in ["http://github.com/a/b.apk", "https://github.com.evil.example/a.apk", "https://github.com@evil.example/a.apk",
			"https://example.com/a.apk", "https://github.com/a/b.html", "intent://a.apk", "https://github.com/a.apk\nx", ""]:
		check(not Updater.is_download(url), "accepted " + url)
		check(Updater.read(_release("GyroGolf latest (build 90)", "gyrogolf-latest.apk", url), 1) == {}, "offered " + url)


## The game only finds updates if releases keep the title and file name it looks for.
func test_the_build_names_releases_the_way_the_game_reads_them() -> void:
	var workflow := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../.github/workflows/app.yml"))
	check(workflow.contains('TITLE="GyroGolf $TAG (build ${{ github.run_number }})"'), "release title changed")
	check(workflow.contains('"gyrogolf-$TAG.apk"'), "file name changed")
	check(workflow.contains("VERSION_CODE: ${{ github.run_number }}"), "build number changed")


## This test build is not one of those that may look, as tools/build.sh decides.
func test_other_builds_and_a_switched_off_setting_never_ask() -> void:
	var updater := Updater.new()
	add_child(updater)
	updater.handle_event(&"menu", { settings = { check_updates = true } })
	check(not updater._asking, "a test build asked")
	updater.newer = "0.90"
	updater.open_download()
	check(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../tools/build.sh")).contains('custom_features="updates"'), "no build has the feature")


func test_the_update_button_explains_then_downloads() -> void:
	var gallery := UiGallery.new()
	add_child(gallery)
	gallery.menu()
	check(gallery.ui.top().find_children("*", "Button", true, false).all(func(b: Button) -> bool: return b.text != "Update"), "a button without an update")
	gallery.scenes().update_sheet.call()
	check(gallery.press("Download"), "no Download button")
	check(gallery.sent[-1] == [&"get_update", {}], str(gallery.sent))
