class_name WeatherService
extends Node
## Current conditions at a course, from Open-Meteo (free for non-commercial use, no key, CC BY 4.0).

## How long to wait for the forecast, leaving room to answer within 3 seconds.
const TIMEOUT_S := 2.5
## Open-Meteo updates every 15 minutes, so asking again sooner gives nothing new.
const FRESH_S := 600.0
## Older saved weather says little about now; a pleasant day is the better guess.
const KEEP_S := 24.0 * 3600.0
const MAX_BYTES := 200_000
## A strong gale; past this golf stops being a game.
const MAX_OWN_WIND_MS := 18.0

## Tests point these elsewhere.
var server := "https://api.open-meteo.com"
var port := -1
var saved_path := "user://weather.dat"

var _work := BackgroundWork.new()


func _init() -> void:
	add_child(_work)


## Awaitable. The conditions for a round: the chosen weather at the chosen time of day.
func for_round(course: CourseData, config: RoundConfig) -> WeatherState:
	var state: WeatherState
	if config.weather == &"own":
		await get_tree().process_frame
		state = own(config)
	else:
		state = await fetch(course.lat, course.lon, config.weather)
	if config.time_of_day != &"auto":
		var hours_ahead := utc_offset_hours(state, course.lon)
		var time := DayTimes.at(config.time_of_day, Time.get_unix_time_from_system(), hours_ahead, course.lat, course.lon)
		var sun := SunPosition.at(time, course.lat, course.lon)
		state.local_hour = fposmod(time / 3600.0 + hours_ahead, 24.0)
		state.sun_elevation_deg = sun.x
		state.sun_azimuth_deg = sun.y
	return state


## How far the course's clock is ahead of UTC: from a live reading, or else about right from the map.
static func utc_offset_hours(state: WeatherState, lon: float) -> float:
	var guess := roundf(lon / 15.0)
	if state.read_at <= 0.0:
		return guess
	# local_hour was the time when the reading was fetched, a moment ago. The map settles which side
	# of the date line this is. Clocks differ by quarter hours.
	var off := state.local_hour - Time.get_unix_time_from_system() / 3600.0 - guess
	return guess + roundf((fposmod(off + 12.0, 24.0) - 12.0) * 4.0) / 4.0


## Weather made from the player's own wind, temperature and rain, with the rest to match.
static func own(config: RoundConfig) -> WeatherState:
	var w := WeatherState.new()
	w.wind_ms = clampf(config.own_wind_ms, 0.0, MAX_OWN_WIND_MS)
	w.gust_ms = w.wind_ms * 1.4
	w.wind_from_deg = fposmod(config.own_wind_from_deg, 360.0)
	w.temp_c = clampf(config.own_temp_c, -10.0, 45.0)
	w.rain_mm_h = clampf(config.own_rain_mm_h, 0.0, 12.0)
	if w.rain_mm_h > 0.0:
		w.humidity = 95.0
		w.cloud = 1.0
		w.fog = 0.02 * w.rain_mm_h
		w.snow = w.temp_c <= 1.0
		# It has been raining like this for a while: drizzle leaves the turf soft, a downpour soaks it.
		w.firmness = clampf(0.45 - 0.05 * w.rain_mm_h, 0.1, 0.45)
	return w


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
	state.read_at = saved.time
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
	if OS.has_feature("web"):
		var answer := await WebFetch.ask(server + "/v1/forecast" + OpenMeteo.query(lat, lon), MAX_BYTES, TIMEOUT_S)
		var read: Variant = JSON.parse_string(answer.body.get_string_from_utf8()) if answer.code == 200 else null
		if not read is Dictionary:
			print("Weather: no usable answer (status %d)" % answer.code)
		return read if read is Dictionary else {}
	# Not an HTTPRequest: without its thread it advances once per frame, so slow frames while a course
	# loads eat up the time, and with its thread a silent server freezes the game.
	var out: Array[Dictionary] = []
	await _work.run(func() -> void: out.append(_ask(server, port, "/v1/forecast" + OpenMeteo.query(lat, lon))))
	return out[0]


## Runs on a worker thread. Always back within TIMEOUT_S.
static func _ask(host: String, host_port: int, path: String) -> Dictionary:
	var deadline := Time.get_ticks_msec() + int(TIMEOUT_S * 1000.0)
	var http := HTTPClient.new()
	var asked := false
	var body := PackedByteArray()
	http.connect_to_host(host, host_port)
	while Time.get_ticks_msec() < deadline and body.size() <= MAX_BYTES:
		http.poll()
		match http.get_status():
			HTTPClient.STATUS_CONNECTED when not asked:
				asked = true
				http.request(HTTPClient.METHOD_GET, path, [])
			HTTPClient.STATUS_BODY:
				body.append_array(http.read_response_body_chunk())
			HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_REQUESTING:
				pass
			_:
				# Finished or failed.
				var json := JSON.new()
				if http.get_response_code() == 200 and json.parse(body.get_string_from_utf8()) == OK and json.data is Dictionary:
					return json.data
				print("Weather: no usable answer (state %d, status %d)" % [http.get_status(), http.get_response_code()])
				return {}
		OS.delay_msec(5)
	print("Weather: gave up waiting")
	return {}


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
