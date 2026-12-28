class_name SunPosition
## Where the sun is, from the clock and the place on Earth. Good to about 0.1 degrees, using the
## Astronomical Almanac's low-precision formulas.


## Vector2(elevation, compass azimuth) in degrees. Elevation is negative at night.
static func at(unix_time: float, lat: float, lon: float) -> Vector2:
	var days := unix_time / 86400.0 - 10957.5 # since noon on 1 January 2000
	var anomaly := deg_to_rad(fposmod(357.528 + 0.9856003 * days, 360.0))
	var ecliptic := deg_to_rad(fposmod(280.460 + 0.9856474 * days + 1.915 * sin(anomaly) + 0.020 * sin(2.0 * anomaly), 360.0))
	var tilt := deg_to_rad(23.439 - 0.0000004 * days)
	var right_ascension := atan2(cos(tilt) * sin(ecliptic), cos(ecliptic))
	var declination := asin(sin(tilt) * sin(ecliptic))
	var sidereal := deg_to_rad(fposmod(280.46062 + 360.98564737 * days + lon, 360.0))
	var hour_angle := sidereal - right_ascension
	var phi := deg_to_rad(lat)
	var elevation := asin(sin(phi) * sin(declination) + cos(phi) * cos(declination) * cos(hour_angle))
	var azimuth := atan2(-sin(hour_angle) * cos(declination), sin(declination) * cos(phi) - cos(declination) * sin(phi) * cos(hour_angle))
	return Vector2(rad_to_deg(elevation), fposmod(rad_to_deg(azimuth), 360.0))
