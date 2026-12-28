class_name WeatherService
extends Node
## Current conditions at a course. STUB: presets only. Owned by the weather piece.


## Awaitable. Never fails and never takes more than about 3 seconds: without internet it returns the
## last known or default conditions. mode: live, calm, windy, wet.
func fetch(_lat: float, _lon: float, mode: StringName) -> WeatherState:
	await get_tree().process_frame
	var w := WeatherState.new()
	match mode:
		&"calm":
			w.wind_ms = 0.0
			w.gust_ms = 0.0
		&"windy":
			w.wind_ms = 11.0
			w.gust_ms = 16.0
		&"wet":
			w.rain_mm_h = 3.0
			w.cloud = 1.0
			w.firmness = 0.15
	return w
