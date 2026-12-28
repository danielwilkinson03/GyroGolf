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


## Keeps the service's own answer to compare with.
class Watched extends WeatherService:
	var raw := {}

	func _download(lat: float, lon: float) -> Dictionary:
		raw = await super(lat, lon)
		return raw


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var service := Watched.new()
	service.saved_path = "user://live_weather_check.dat"
	DirAccess.remove_absolute(service.saved_path)
	root.add_child(service)
	var bad := 0
	for place: String in PLACES:
		var p: Vector2 = PLACES[place]
		var start := Time.get_ticks_msec()
		var w := await service.fetch(p.x, p.y, &"live")
		var took := Time.get_ticks_msec() - start
		var c: Dictionary = service.raw.get("current", {})
		var same: bool = w.live and w.temp_c == c.get("temperature_2m") and w.wind_ms == c.get("wind_speed_10m") and w.wind_from_deg == fposmod(c.get("wind_direction_10m"), 360.0)
		bad += 0 if same else 1
		print("%s %s (%d ms)\n  game: %s\n  service: %s" % ["ok  " if same else "FAIL", place, took, w.to_dict(), c])
	quit(1 if bad else 0)
