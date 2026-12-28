class_name GeoFrame
## Turns latitude/longitude into course metres and into pixels of the height and canopy maps.
## Both maps are Web Mercator, which over one course is just a scaled flat grid, so a pixel and a
## metre differ only by a constant factor. Pixels here are zoom 17 (canopy map pixels).
## Whole-world pixel numbers need 64-bit floats, so they are never put in a Vector2.

const WORLD_PX := 256.0 * 131072.0
const _EARTH_A := 6378137.0
const _EARTH_E2 := 0.00669437999014

var lat0: float
var lon0: float
## Pixel at local (0, 0).
var px0: float
var py0: float
## Metres per pixel, east and south.
var mx: float
var mz: float


func _init(lat: float, lon: float) -> void:
	lat0 = lat
	lon0 = lon
	px0 = pixel_x(lon)
	py0 = pixel_y(lat)
	var w := 1.0 - _EARTH_E2 * sin(deg_to_rad(lat)) ** 2
	var k := TAU * cos(deg_to_rad(lat)) / WORLD_PX
	mx = k * _EARTH_A / sqrt(w)
	mz = k * _EARTH_A * (1.0 - _EARTH_E2) / (w * sqrt(w))


static func pixel_x(lon: float) -> float:
	return (lon + 180.0) / 360.0 * WORLD_PX


static func pixel_y(lat: float) -> float:
	var r := deg_to_rad(lat)
	return (1.0 - log(tan(r) + 1.0 / cos(r)) / PI) * 0.5 * WORLD_PX


func to_local(lat: float, lon: float) -> Vector2:
	return Vector2((pixel_x(lon) - px0) * mx, (pixel_y(lat) - py0) * mz)


## Pixels covering a local rectangle, with `margin` extra pixels all round.
func pixel_rect(area: Rect2, margin: int) -> Rect2i:
	var a := Vector2i(floori(px0 + area.position.x / mx) - margin, floori(py0 + area.position.y / mz) - margin)
	var b := Vector2i(ceili(px0 + area.end.x / mx) + margin, ceili(py0 + area.end.y / mz) + margin)
	return Rect2i(a, b - a)
