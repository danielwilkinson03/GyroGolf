class_name OpenMeteo
## Turns Open-Meteo's forecast answer into a WeatherState. The answer comes from outside, so every
## number is checked and kept within what weather can be.


static func query(lat: float, lon: float) -> String:
	return "?latitude=%.2f&longitude=%.2f" % [lat, lon] \
		+ "&current=temperature_2m,relative_humidity_2m,surface_pressure,wind_speed_10m,wind_gusts_10m" \
		+ ",wind_direction_10m,cloud_cover,precipitation,weather_code,visibility" \
		+ "&hourly=precipitation,et0_fao_evapotranspiration&past_hours=168&forecast_hours=1" \
		+ "&wind_speed_unit=ms&timezone=auto"


## Null if the answer lacks the basics. Leaves the time of day and sun alone.
static func read(report: Dictionary) -> WeatherState:
	var c: Variant = report.get("current")
	if not (c is Dictionary and c.get("temperature_2m") is float and c.get("wind_speed_10m") is float and c.get("wind_direction_10m") is float):
		return null
	var w := WeatherState.new()
	w.temp_c = _number(c, "temperature_2m", w.temp_c, -60.0, 60.0)
	w.humidity = _number(c, "relative_humidity_2m", w.humidity, 0.0, 100.0)
	w.pressure_hpa = _number(c, "surface_pressure", 0.0, 0.0, 1100.0)
	if w.pressure_hpa < 400.0:
		w.pressure_hpa = 0.0
	w.wind_ms = _number(c, "wind_speed_10m", w.wind_ms, 0.0, 60.0)
	w.gust_ms = maxf(w.wind_ms, _number(c, "wind_gusts_10m", w.wind_ms, 0.0, 90.0))
	w.wind_from_deg = fposmod(_number(c, "wind_direction_10m", 0.0, 0.0, 360.0), 360.0)
	w.cloud = _number(c, "cloud_cover", w.cloud * 100.0, 0.0, 100.0) / 100.0
	# Precipitation is the total over the last `interval` seconds.
	w.rain_mm_h = clampf(_number(c, "precipitation", 0.0, 0.0, 200.0) * 3600.0 / _number(c, "interval", 900.0, 60.0, 3600.0), 0.0, 200.0)
	var code := int(_number(c, "weather_code", 0.0, 0.0, 99.0))
	w.snow = code in [71, 73, 75, 77, 85, 86]
	w.thunder = code >= 95
	# None at 5 km of visibility, full at 100 m. Even on this scale because eyes notice ratios.
	var visibility := _number(c, "visibility", 10_000.0, 1.0, 100_000.0)
	w.fog = clampf(inverse_lerp(log(5000.0), log(100.0), log(visibility)), 0.0, 1.0)
	if code in [45, 48]:
		w.fog = maxf(w.fog, 0.4)
	var hourly: Variant = report.get("hourly")
	if hourly is Dictionary and hourly.get("precipitation") is Array and not hourly.precipitation.is_empty():
		var drying: Variant = hourly.get("et0_fao_evapotranspiration")
		w.firmness = firmness(hourly.precipitation, drying if drying is Array else [])
	return w


static func utc_offset(report: Dictionary) -> float:
	return _number(report, "utc_offset_seconds", 0.0, -14.0 * 3600.0, 14.0 * 3600.0)


## How firm the turf is after these hours of rain and evaporation (mm, oldest first).
## Tracks the water left near the surface. Rain adds to it. What the soil can't hold drains, a quarter
## of it a day; the rest only leaves by drying, so a cold dry week doesn't bake the turf. It never
## dries out fully, because greenkeepers water their courses.
static func firmness(rain: Array, drying: Array) -> float:
	const HOLDS := 6.0
	var water := HOLDS
	for i in rain.size():
		water += clampf(rain[i], 0.0, 100.0) if rain[i] is float else 0.0
		if water > HOLDS:
			water = HOLDS + (water - HOLDS) * pow(0.75, 1.0 / 24.0)
		# Half, because roots take the rest from deeper down.
		water -= 0.5 * clampf(drying[i], 0.0, 2.0) if i < drying.size() and drying[i] is float else 0.0
		water = clampf(water, 1.0, 40.0)
	return 8.0 / (8.0 + water)


static func _number(d: Dictionary, key: String, fallback: float, low: float, high: float) -> float:
	var v: Variant = d.get(key)
	return clampf(v, low, high) if v is float and is_finite(v) else fallback
