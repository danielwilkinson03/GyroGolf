class_name Conditions
## What today's weather does to a player's drives, worked out by hitting them on flat fairway with and
## without each part of it. Six shots take about 20 ms, so call it on a worker thread.

const RAIN_SEEN := 0.05              ## mm/h; less than this is not drawn or named


## Metres compared with a still, dry 20 °C day at sea level, + = further:
## {air: carry, into: total, with: total (straight into and with today's wind), rain: carry, ground: roll}
static func effects(weather: WeatherState, altitude_m: float, player: PlayerInfo) -> Dictionary:
	var standard := WeatherState.new()
	standard.temp_c = 20.0
	standard.humidity = 50.0
	standard.pressure_hpa = 1013.25
	standard.wind_ms = 0.0
	standard.gust_ms = 0.0
	var usual := _drive(standard, 0.0, player)

	var air: WeatherState = WeatherState.new().from_dict(standard.to_dict())
	air.temp_c = weather.temp_c
	air.humidity = weather.humidity
	air.pressure_hpa = weather.pressure_hpa
	var still := _drive(air, altitude_m, player)

	var windy: WeatherState = WeatherState.new().from_dict(air.to_dict())
	windy.wind_ms = weather.wind_ms
	windy.wind_from_deg = 0.0
	var into := _drive(windy, altitude_m, player)
	windy.wind_from_deg = 180.0
	var with := _drive(windy, altitude_m, player)

	var ground: WeatherState = WeatherState.new().from_dict(air.to_dict())
	ground.rain_mm_h = weather.rain_mm_h
	ground.snow = weather.snow
	var rained := _drive(ground, altitude_m, player)
	ground.firmness = weather.firmness
	var landed := _drive(ground, altitude_m, player)
	return {
		air = still.carry_m - usual.carry_m,
		into = into.total_m - still.total_m,
		with = with.total_m - still.total_m,
		rain = rained.carry_m - still.carry_m,
		ground = (landed.total_m - landed.carry_m) - (still.total_m - still.carry_m),
	}


## A full, straight drive to the north without luck.
static func _drive(weather: WeatherState, altitude_m: float, player: PlayerInfo) -> ShotResult:
	var c := CourseData.new()
	c.altitude_m = altitude_m
	c.origin = Vector2(-1000, -1000)
	c.cols = 2
	c.rows = 2
	c.cell = 2000.0
	c.heights = PackedFloat32Array([0, 0, 0, 0])
	c.s_cols = 1
	c.s_rows = 1
	c.s_cell = 2000.0
	c.surfaces = PackedByteArray([Surface.FAIRWAY])
	var swing := SwingResult.new()
	swing.power = 1.0
	return BallPhysics.simulate(c, Vector3.ZERO, BallPhysics.launch(swing, ShotSetup.new(), Surface.TEE, player), 0.0, weather, Vector3.INF, 0, true)
