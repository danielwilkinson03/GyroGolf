class_name DayTimes
## Turns "morning" or "sunset" into a moment today at the course, so the light suits its season.

const STEP_S := 300.0
## Sunrise and sunset light is best with the sun just clear of the horizon.
const LOW_SUN_DEG := 4.0


## Unix time. name: dawn, morning, noon, afternoon, sunset, night. Any other name means noon.
static func at(name: StringName, now: float, utc_offset_hours: float, lat: float, lon: float) -> float:
	var ahead := utc_offset_hours * 3600.0
	var midnight := floorf((now + ahead) / 86400.0) * 86400.0 - ahead
	var noon := midnight + 43200.0
	var highest := -INF
	for i in range(int(6.0 * 3600.0 / STEP_S), int(18.0 * 3600.0 / STEP_S)):
		var up := SunPosition.at(midnight + i * STEP_S, lat, lon).x
		if up > highest:
			highest = up
			noon = midnight + i * STEP_S
	# Where the sun stays low or never sets, the lowest or highest it gets has to do.
	var dawn := _low_sun(noon, -1.0, lat, lon)
	var sunset := _low_sun(noon, 1.0, lat, lon)
	match name:
		&"dawn": return dawn
		&"morning": return lerpf(dawn, noon, 0.5)
		&"afternoon": return lerpf(noon, sunset, 0.55)
		&"sunset": return sunset
		&"night": return noon + 43200.0
	return noon


static func _low_sun(noon: float, way: float, lat: float, lon: float) -> float:
	var t := noon
	while absf(t - noon) < 43200.0 - STEP_S and SunPosition.at(t + way * STEP_S, lat, lon).x >= LOW_SUN_DEG:
		t += way * STEP_S
	return t
