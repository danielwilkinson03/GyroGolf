extends TestCase
## Weather without the internet: a small web server on this machine stands in for Open-Meteo.
## tests/live_weather.gd checks the real one.

const SAVED := "user://test_weather.dat"

var _server := TCPServer.new()
var _peers: Array[StreamPeerTCP] = []
var _answer := ""      ## empty = accept the connection and never answer
var _asked := 0


func test_reads_report() -> void:
	var w := OpenMeteo.read(_report())
	check_near(w.temp_c, 7.1, 0.001, "temperature")
	check_near(w.humidity, 72, 0.001, "humidity")
	check_near(w.pressure_hpa, 1005.7, 0.001, "pressure")
	check_near(w.wind_ms, 6.7, 0.001, "wind")
	check_near(w.gust_ms, 11.2, 0.001, "gusts")
	check_near(w.wind_from_deg, 254, 0.001, "wind direction")
	check(w.wind_vector().x > 0.0, "a west wind blows east")
	check_near(w.cloud, 0.67, 0.001, "cloud")
	check_near(w.rain_mm_h, 2.0, 0.001, "0.5 mm in 15 minutes is 2 mm an hour")
	check(w.fog == 0.0 and not w.snow and not w.thunder, "clear air")


func test_weather_codes() -> void:
	check(_with({ weather_code = 73.0 }).snow, "snow")
	check(not _with({ weather_code = 65.0 }).snow, "heavy rain is not snow")
	check(_with({ weather_code = 95.0 }).thunder, "thunder")
	check(_with({ weather_code = 45.0, visibility = 100.0 }).fog == 1.0, "thick fog")
	check(_with({ weather_code = 45.0, visibility = null }).fog >= 0.4, "fog without a visibility figure")


func test_odd_reports() -> void:
	check(OpenMeteo.read({}) == null, "empty")
	check(OpenMeteo.read({ error = true, reason = "no" }) == null, "error message")
	check(_with({ wind_speed_10m = "fast" }) == null, "wind that is not a number")
	var w := _with({ temperature_2m = 9999.0, cloud_cover = -5.0, wind_gusts_10m = null, surface_pressure = null, precipitation = [], visibility = 0.0, interval = 0.0 })
	check(w.temp_c == 60.0 and w.cloud == 0.0 and w.gust_ms == w.wind_ms and w.pressure_hpa == 0.0 and w.rain_mm_h == 0.0, "kept within limits")
	var r := _report()
	r.hourly = { precipitation = [null, "x", 5.0], et0_fao_evapotranspiration = 3.0 }
	w = OpenMeteo.read(r)
	check(w.firmness > 0.0 and w.firmness < 1.0, "damaged rain history")


func test_firmness() -> void:
	var hot := _firmness(0.0, 5.0)
	var mild := _firmness(1.5, 2.0)
	var winter := _firmness(4.0, 0.4)
	var soaked := _firmness(25.0, 0.3)
	check(hot > 0.85, "a hot dry week bakes the turf: %.2f" % hot)
	check(hot > mild and mild > winter and winter > soaked, "wetter is softer: %.2f %.2f %.2f %.2f" % [hot, mild, winter, soaked])
	check(soaked < 0.2, "a soaking week: %.2f" % soaked)
	check(_firmness(0.0, 0.2) < hot - 0.2, "a cold dry week does not bake it: %.2f" % _firmness(0.0, 0.2))
	var dry: Array = []
	dry.resize(168)
	dry.fill(0.0)
	var storm_today := dry.duplicate()
	storm_today[166] = 20.0
	var storm_last_week := dry.duplicate()
	storm_last_week[2] = 20.0
	check(OpenMeteo.firmness(storm_today, []) < OpenMeteo.firmness(storm_last_week, []) - 0.2, "recent rain matters most")


## Expected values from the Python library "astral".
func test_sun() -> void:
	_check_sun(56.34, -2.80, 1798438500, -18.88, 103.88)
	_check_sun(33.50, -82.02, 1782835200, 67.36, 111.27)
	_check_sun(-37.97, 145.03, 1798426800, 73.14, 327.79)
	_check_sun(35.60, 139.50, 1774224000, 37.74, 121.91)
	_check_sun(21.00, -156.64, 1790640000, 55.66, 230.27)


func test_presets() -> void:
	var calm := WeatherService.preset(&"calm")
	var windy := WeatherService.preset(&"windy")
	var wet := WeatherService.preset(&"wet")
	check(calm.wind_ms == 0.0 and calm.gust_ms == 0.0, "calm")
	check(windy.wind_ms > 8.0 and windy.gust_ms > windy.wind_ms, "windy")
	check(wet.rain_mm_h > 0.0 and wet.firmness < calm.firmness, "wet")
	check(calm.sun_elevation_deg > 20.0 and not calm.live, "daylight, not live")


func test_live_then_saved_then_offline() -> void:
	var s := _service()
	_listen(s, JSON.stringify(_report()))
	var w := await s.fetch(56.34, -2.80, &"live")
	check(w.live and is_equal_approx(w.temp_c, 7.1), "live weather arrives")
	var now := Time.get_unix_time_from_system()
	check_near(w.sun_elevation_deg, SunPosition.at(now, 56.34, -2.80).x, 0.1, "sun is where it is now")
	check_near(angle_difference(w.local_hour * TAU / 24.0, (now + 32400.0) * TAU / 86400.0), 0.0, 0.01, "course's own time zone")
	await s.fetch(56.34, -2.80, &"live")
	check(_asked == 1, "fresh weather is not asked for twice")

	_server.stop()
	_age_saved(3600.0)
	w = await s.fetch(56.34, -2.80, &"live")
	check(not w.live and is_equal_approx(w.temp_c, 7.1), "offline: the last known weather, not called live")
	w = await s.fetch(10.0, 10.0, &"live")
	check(not w.live and w.temp_c == WeatherState.new().temp_c, "offline somewhere new: the default")
	_age_saved(WeatherService.KEEP_S)
	w = await s.fetch(56.34, -2.80, &"live")
	check(w.temp_c == WeatherState.new().temp_c, "yesterday's weather is dropped")


func test_never_waits_long() -> void:
	var s := _service()
	_listen(s, "")
	var start := Time.get_ticks_msec()
	var frames := Engine.get_process_frames()
	var w := await s.fetch(1.0, 1.0, &"live")
	check(Engine.get_process_frames() - frames > 20, "the game keeps running meanwhile")
	var took := (Time.get_ticks_msec() - start) / 1000.0
	check(_asked == 1 and not w.live, "gave up on a silent server")
	check(took < 3.0, "answered in %.2f s" % took)


func test_bad_answers() -> void:
	var s := _service()
	for body: String in ["<html>Log in to this Wi-Fi</html>", "[1, 2]", "{\"current\": 5}", "x".repeat(300_000)]:
		_listen(s, body)
		var w := await s.fetch(2.0, 2.0, &"live")
		check(not w.live and w.temp_c == WeatherState.new().temp_c, "default after: " + body.left(20))


func test_damaged_save() -> void:
	var s := _service()
	s.server = "http://127.0.0.1"
	s.port = 1
	var file := FileAccess.open(SAVED, FileAccess.WRITE)
	file.store_var({ "3.00,3.00": { time = "soon" }, 7: 8 })
	file.close()
	var w := await s.fetch(3.0, 3.0, &"live")
	check(not w.live and w.temp_c == WeatherState.new().temp_c, "damaged save is ignored")


func _process(_delta: float) -> void:
	if _server.is_listening() and _server.is_connection_available():
		_peers.append(_server.take_connection())
		_asked += 1
	for p in _peers:
		p.poll()
		if _answer != "" and p.get_status() == StreamPeerTCP.STATUS_CONNECTED and p.get_available_bytes() > 0:
			p.get_data(p.get_available_bytes())
			p.put_data(("HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [_answer.length(), _answer]).to_ascii_buffer())


func _exit_tree() -> void:
	_server.stop()
	if FileAccess.file_exists(SAVED):
		DirAccess.remove_absolute(SAVED)


func _service() -> WeatherService:
	var s := WeatherService.new()
	s.saved_path = SAVED
	add_child(s)
	return s


func _listen(s: WeatherService, answer: String) -> void:
	_server.stop()
	_answer = answer
	_asked = 0
	check(_server.listen(0, "127.0.0.1") == OK, "test server started")
	s.server = "http://127.0.0.1"
	s.port = _server.get_local_port()


func _age_saved(seconds: float) -> void:
	var data: Dictionary = FileAccess.open(SAVED, FileAccess.READ).get_var()
	for place: String in data:
		data[place].time -= seconds
	var file := FileAccess.open(SAVED, FileAccess.WRITE)
	file.store_var(data)


func _firmness(rain_a_day: float, drying_a_day: float) -> float:
	var rain: Array = []
	var drying: Array = []
	rain.resize(168)
	drying.resize(168)
	rain.fill(rain_a_day / 24.0)
	drying.fill(drying_a_day / 24.0)
	return OpenMeteo.firmness(rain, drying)


func _check_sun(lat: float, lon: float, time: int, elevation: float, azimuth: float) -> void:
	var sun := SunPosition.at(time, lat, lon)
	check_near(sun.x, elevation, 0.1, "elevation at %s" % lat)
	check_near(sun.y, azimuth, 0.2, "azimuth at %s" % lat)


func _with(changes: Dictionary) -> WeatherState:
	var r := _report()
	r.current.merge(changes, true)
	return OpenMeteo.read(r)


## Shaped like a real answer, after JSON (which makes every number a float).
func _report() -> Dictionary:
	return {
		utc_offset_seconds = 32400.0,
		current = {
			time = "2026-12-28T06:15", interval = 900.0, temperature_2m = 7.1, relative_humidity_2m = 72.0,
			surface_pressure = 1005.7, wind_speed_10m = 6.7, wind_gusts_10m = 11.2, wind_direction_10m = 254.0,
			cloud_cover = 67.0, precipitation = 0.5, weather_code = 2.0, visibility = 40320.0,
		},
		hourly = { precipitation = [0.0, 1.0, 0.2], et0_fao_evapotranspiration = [0.0, 0.1, 0.05] },
	}


# --- Chosen conditions ---

func test_times_of_day() -> void:
	const JUNE := 1_782_000_000.0         # 20 June 2026, 24:00 UTC
	const DECEMBER := 1_797_900_000.0     # 21 December 2026
	for spot: Array in [["Kansas", 39.2, -96.6, -6.0], ["Scotland", 56.0, -3.0, 0.0], ["Melbourne", -37.9, 145.0, 10.0], ["Hawaii", 21.3, -157.8, -10.0]]:
		for now: float in [JUNE, DECEMBER]:
			var last := 0.0
			var ups := {}
			for name: StringName in [&"dawn", &"morning", &"noon", &"afternoon", &"sunset", &"night"]:
				var t := DayTimes.at(name, now, spot[3], spot[1], spot[2])
				check(t > last, "%s: %s comes after the one before" % [spot[0], name])
				check(absf(t - now) < 129600.0, "%s: %s is today" % [spot[0], name])
				last = t
				ups[name] = SunPosition.at(t, spot[1], spot[2]).x
			check(ups.dawn >= 4.0 and ups.dawn < 6.0 and ups.sunset >= 4.0 and ups.sunset < 6.0, "%s: a low sun at each end: %s" % [spot[0], ups])
			check(ups.night < -9.0 and ups.noon > ups.morning and ups.noon > ups.afternoon and ups.morning > ups.dawn, "%s: dark at night, highest at noon: %s" % [spot[0], ups])
	# Nothing breaks where the sun never rises or never sets.
	for now: float in [JUNE, DECEMBER]:
		check(is_finite(DayTimes.at(&"dawn", now, 0.0, 85.0, 0.0)), "polar")


func test_own_weather() -> void:
	var config := RoundConfig.new()
	config.weather = &"own"
	config.own_wind_ms = 9.0
	config.own_wind_from_deg = 450.0
	config.own_temp_c = 30.0
	var w := WeatherService.own(config)
	check(w.wind_ms == 9.0 and w.gust_ms > 9.0 and w.wind_from_deg == 90.0 and w.temp_c == 30.0, "as chosen")
	check(w.rain_mm_h == 0.0 and not w.snow and w.firmness > 0.5 and not w.live, "dry")
	config.own_rain_mm_h = 6.0
	w = WeatherService.own(config)
	check(w.cloud == 1.0 and w.firmness < 0.3 and not w.snow, "rain brings clouds and soft turf")
	config.own_temp_c = -2.0
	check(WeatherService.own(config).snow, "and snow when it is cold")
	config.own_wind_ms = 500.0
	check(WeatherService.own(config).wind_ms <= WeatherService.MAX_OWN_WIND_MS, "within reason")


func test_time_of_day_for_a_round() -> void:
	var service := WeatherService.new()
	add_child(service)
	var course := DemoCourse.build()
	var config := RoundConfig.new()
	config.weather = &"calm"
	var plain := await service.for_round(course, config)
	check(plain.sun_elevation_deg == 45.0 and plain.wind_ms == 0.0, "unchanged unless chosen")
	config.time_of_day = &"sunset"
	var evening := await service.for_round(course, config)
	check(evening.sun_elevation_deg < 7.0 and evening.sun_elevation_deg >= 0.0, "a low sun: %.1f" % evening.sun_elevation_deg)
	check(evening.local_hour > 14.0 and evening.local_hour < 23.0 and evening.wind_ms == 0.0, "in the evening: %.1f" % evening.local_hour)
	config.time_of_day = &"night"
	check((await service.for_round(course, config)).sun_elevation_deg < 0.0, "dark")
	# A live reading knows the course's own clock.
	var live := WeatherState.new()
	live.read_at = Time.get_unix_time_from_system()
	for ahead: float in [-6.0, 5.5, 13.0]:
		live.local_hour = fposmod(live.read_at / 3600.0 + ahead, 24.0)
		check_near(WeatherService.utc_offset_hours(live, 175.0 if ahead > 12.0 else ahead * 15.0), ahead, 0.01, "clock")
