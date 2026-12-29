class_name WebPhone
extends RefCounted
## What the Android plugin does, for the version that runs in an iPhone's browser. `page` is
## window.gyrogolf from web/shell.html, or a stand-in for it in tests.

@warning_ignore_start("unused_signal")
signal cast_changed(casting: bool)
signal device_changed(thermal: int, battery: int, charging: bool, power_saver: bool)
signal join_link(text: String)
signal scan_failed(reason: String)
@warning_ignore_restore("unused_signal")

var _page: Variant


func _init(page: Variant) -> void:
	_page = page


## A browser tells nothing about heat, battery or the TV.
func refresh() -> void:
	pass


func hasMotion() -> bool:
	return _page.hasMotion()


func startMotion() -> void:
	_page.startMotion()


func stopMotion() -> void:
	_page.stopMotion()


## About 60 samples a second, already in the order and units of SwingDetector.STRIDE.
func takeMotion() -> PackedFloat64Array:
	return JavaScriptBridge.js_buffer_to_packed_byte_array(_page.takeMotion()).to_float64_array()


## iPhones ignore this: their browser can't vibrate. The game's sounds mark the same moments.
func haptic(kind: String) -> void:
	_page.buzz({ tick = 5, address = 30, strike = 60, error = 120 }.get(kind, 10))


## A page can't open Screen Mirroring, so the game shows how to instead.
func openCastPicker() -> bool:
	return false


func scanCode() -> void:
	scan_failed.emit("a browser can't scan")


func shareFile(path: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return false
	_page.share(path.get_file(), Marshalls.raw_to_base64(bytes))
	return true


func crashReports() -> String:
	return str(_page.notes())


func appVersion() -> String:
	return "%s (web)" % _page.version


## The page itself fetches newer versions, so none ever looks newer to the game.
func appBuild() -> int:
	return 0x7fffffff
