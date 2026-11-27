## The course as exported by scripts/export-godot.mjs (same model as the physics in shared/course.js).
## Course coordinates: x = east, y = north, z = up.  Godot: X = east, Y = up, Z = -north.
class_name CourseData

const SURF := {"out": 0, "rough": 1, "woods": 2, "fairway": 3, "tee": 4, "fringe": 5, "green": 6, "bunker": 7, "water": 8, "path": 9, "deep_rough": 10}

var id := ""
var name := ""
var meta := {}
var holes: Array = []
var t_cols := 0
var t_rows := 0
var cell := 3.0
var t_min := Vector2.ZERO
var heights := PackedFloat32Array()
var s_cols := 0
var s_rows := 0
var res := 1.0
var s_min := Vector2.ZERO
var surface := PackedByteArray()
var trees := PackedFloat32Array() # x, y, h, w, kind

func load_course(dir: String) -> bool:
	var m = JSON.parse_string(FileAccess.get_file_as_string(dir + "/meta.json"))
	if m == null:
		return false
	meta = m
	id = m.id
	name = m.name
	holes = m.holes
	var t = m.terrain
	t_cols = int(t.cols); t_rows = int(t.rows); cell = float(t.cellSize)
	t_min = Vector2(t.minX, t.minY)
	heights = FileAccess.get_file_as_bytes(dir + "/heights.bin").to_float32_array()
	var s = m.surface
	s_cols = int(s.cols); s_rows = int(s.rows); res = float(s.res)
	s_min = Vector2(s.minX, s.minY)
	var img := Image.new()
	img.load_png_from_buffer(FileAccess.get_file_as_bytes(dir + "/surface.png"))
	surface = img.get_data()
	trees = FileAccess.get_file_as_bytes(dir + "/trees.bin").to_float32_array()
	return heights.size() == t_cols * t_rows and surface.size() == s_cols * s_rows

## Same bilinear interpolation as Course.heightAt.
func height_at(x: float, y: float) -> float:
	var gx := clampf((x - t_min.x) / cell, 0.0, t_cols - 1.001)
	var gy := clampf((y - t_min.y) / cell, 0.0, t_rows - 1.001)
	var ix := int(gx); var iy := int(gy)
	var fx := gx - ix; var fy := gy - iy
	var i := iy * t_cols + ix
	var a := heights[i]; var b := heights[i + 1]
	var d := heights[i + t_cols]; var e := heights[i + t_cols + 1]
	return (a * (1.0 - fx) + b * fx) * (1.0 - fy) + (d * (1.0 - fx) + e * fx) * fy

func surface_at(x: float, y: float) -> int:
	var c := int(round((x - s_min.x) / res))
	var r := int(round((y - s_min.y) / res))
	if c < 0 or r < 0 or c >= s_cols or r >= s_rows:
		return SURF.out
	return surface[r * s_cols + c]

func width_m() -> float: return s_cols * res
func height_m() -> float: return s_rows * res

static func to_godot(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, z, -y)
