class_name WeatherService
extends Node
## Current conditions at a course, from Open-Meteo (free for non-commercial use, no key, CC BY 4.0).

## How long to wait for the forecast, leaving room to answer within 3 seconds.
const TIMEOUT_S := 2.5
## Open-Meteo updates every 15 minutes, so asking again sooner gives nothing new.
const FRESH_S := 600.0
## Older saved weather says little about now; a pleasant day is the better guess.
const KEEP_S := 24.0 * 3600.0

## Tests point these elsewhere.
var url := "https://api.open-meteo.com/v1/forecast"
var saved_path := "user://weather.dat"


## Awaitable. Never fails and never takes more than about 3 seconds: without internet it returns the
## last known or default conditions. mode: live, calm, windy, wet.
## `live` is only true for conditions measured in the last few minutes.
func fetch(lat: float, lon: float, mode: StringName) -> WeatherState:
	if mode != &"live":
		await get_tree().process_frame
		return preset(mode)
	var now := Time.get_unix_time_from_system()
	# About 1 km: exact enough for weather, and it keeps the exact spot out of the request.
	var place := "%.2f,%.2f" % [lat, lon]
	var all_saved := _load(now)
	var saved: Dictionary = all_saved.get(place, {})
	if saved.is_empty() or now - saved.time > FRESH_S:
		var report := await _download(lat, lon)
		var w := OpenMeteo.read(report)
		if w:
			saved = { time = now, utc_offset = OpenMeteo.utc_offset(report), weather = w.to_dict() }
			all_saved[place] = saved
			_save(all_saved)
	else:
		await get_tree().process_frame
	if saved.is_empty():
		return WeatherState.new()
	var state: WeatherState = WeatherState.new().from_dict(saved.weather)
	state.live = now - saved.time <= FRESH_S
	state.local_hour = fposmod((now + saved.utc_offset) / 3600.0, 24.0)
	var sun := SunPosition.at(now, lat, lon)
	state.sun_elevation_deg = sun.x
	state.sun_azimuth_deg = sun.y
	return state


## Made-up weather for players who choose it, always on a bright afternoon.
static func preset(mode: StringName) -> WeatherState:
	var w := WeatherState.new()
	match mode:
		&"calm":
			w.wind_ms = 0.0
			w.gust_ms = 0.0
			w.cloud = 0.1
		&"windy":
			w.wind_ms = 11.0
			w.gust_ms = 16.0
			w.cloud = 0.5
		&"wet":
			w.temp_c = 13.0
			w.humidity = 95.0
			w.rain_mm_h = 3.0
			w.cloud = 1.0
			w.fog = 0.15
			w.firmness = 0.15
	return w


## The service's answer, or an empty Dictionary if anything goes wrong.
func _download(lat: float, lon: float) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = TIMEOUT_S
	http.body_size_limit = 200_000
	http.max_redirects = 0
	add_child(http)
	var reply: Array = []
	if http.request(url + OpenMeteo.query(lat, lon)) == OK:
		reply = await http.request_completed
	else:
		await get_tree().process_frame
	http.queue_free()
	if reply.is_empty() or reply[0] != HTTPRequest.RESULT_SUCCESS or reply[1] != 200:
		print("Weather: no answer (result %s, status %s)" % ([reply[0], reply[1]] if reply else ["not sent", 0]))
		return {}
	var json := JSON.new()
	if json.parse((reply[3] as PackedByteArray).get_string_from_utf8()) != OK or not json.data is Dictionary:
		print("Weather: unreadable answer")
		return {}
	return json.data


## Saved weather by place, without old or damaged entries.
func _load(now: float) -> Dictionary:
	var out := {}
	var file := FileAccess.open(saved_path, FileAccess.READ)
	var data: Variant = file.get_var() if file else null
	if data is Dictionary:
		for place: Variant in data:
			var e: Variant = data[place]
			if not (e is Dictionary and e.get("time") is float and e.get("utc_offset") is float and e.get("weather") is Dictionary):
				continue
			# A time in the future means the phone's clock was wrong when it was saved.
			if e.time <= now and now - e.time < KEEP_S:
				out[place] = e
	return out


func _save(all_saved: Dictionary) -> void:
	var file := FileAccess.open(saved_path, FileAccess.WRITE)
	if file:
		file.store_var(all_saved)
