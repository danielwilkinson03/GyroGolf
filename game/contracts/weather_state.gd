class_name WeatherState
extends Dto
## Conditions at the course. Defaults are a pleasant day, used whenever live weather is unavailable.

var live := false
## When it was read from the weather service, in seconds since 1970. 0 = not a reading.
var read_at := 0.0
var temp_c := 18.0
var humidity := 60.0         ## 0..100
var pressure_hpa := 0.0      ## at the station; 0 = unknown, use altitude
var wind_ms := 3.0           ## at 10 m
var gust_ms := 5.0
var wind_from_deg := 240.0   ## compass, where it blows FROM
var cloud := 0.3             ## 0..1
var rain_mm_h := 0.0
var snow := false
var fog := 0.0               ## 0..1
var thunder := false
## 0 soaked .. 1 baked, from the last days' rain.
var firmness := 0.6
## Course-local time of day for the light, hours 0..24, and the sun.
var local_hour := 14.0
var sun_elevation_deg := 45.0
var sun_azimuth_deg := 210.0


## Wind as a world vector (m/s) in the direction the air moves.
func wind_vector() -> Vector3:
	return Heading.to_dir(wind_from_deg + 180.0) * wind_ms
