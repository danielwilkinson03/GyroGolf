extends SceneTree
## Asks the real weather service about five places and prints what the game would use, next to the
## service's own numbers. Not part of tools/test.sh, because it needs the internet. The free service
## limits requests per internet address, so a shared cloud machine can be refused (status 429):
##   source tools/env.sh; "$GODOT" --headless --path game -s res://tests/live_weather.gd

const PLACES := {
	"St Andrews, Scotland": Vector2(56.34, -2.80),
	"Augusta, Georgia": Vector2(33.50, -82.02),
	"Melbourne, Australia": Vector2(-37.97, 145.03),
	"Tokyo, Japan": Vector2(35.60, 139.50),
	"Maui, Hawaii": Vector2(21.00, -156.64),
}

var _raw := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var service := WeatherService.new()
	service.saved_path = "user://live_weather_check.dat"
	DirAccess.remove_absolute(service.saved_path)
	service.child_entered_tree.connect(_watch)
	root.add_child(service)
	var bad := 0
	for place: String in PLACES:
		var p: Vector2 = PLACES[place]
		_raw = {}
		var start := Time.get_ticks_msec()
		var w := await service.fetch(p.x, p.y, &"live")
		var took := Time.get_ticks_msec() - start
		var c: Dictionary = _raw.get("current", {})
		var same: bool = w.live and w.temp_c == c.get("temperature_2m") and w.wind_ms == c.get("wind_speed_10m") and w.wind_from_deg == fposmod(c.get("wind_direction_10m"), 360.0)
		bad += 0 if same else 1
		print("%s %s (%d ms)\n  game: %s\n  service: %s" % ["ok  " if same else "FAIL", place, took, w.to_dict(), c])
	quit(1 if bad else 0)


## Keeps the service's own answer, and uses the proxy if there is one: cloud machines may reach the
## internet only through it, and Godot doesn't find it by itself.
func _watch(http: HTTPRequest) -> void:
	http.request_completed.connect(func(_result: int, _status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		var answer: Variant = JSON.parse_string(body.get_string_from_utf8()) if body else null
		if answer is Dictionary:
			_raw = answer)
	var proxy := OS.get_environment("HTTPS_PROXY").trim_prefix("http://").trim_suffix("/")
	if proxy.contains(":") and not proxy.contains("@"):
		http.set_https_proxy(proxy.get_slice(":", 0), int(proxy.get_slice(":", 1)))
