## Mini-map: the hole from above (tee at the bottom, green at the top), balls, pin and the
## predicted ball flight.
class_name Minimap
extends Control

const COLORS := {0: Color(0.32, 0.36, 0.26), 1: Color(0.27, 0.47, 0.2), 2: Color(0.13, 0.3, 0.12), 3: Color(0.42, 0.68, 0.3),
	4: Color(0.45, 0.7, 0.33), 5: Color(0.48, 0.74, 0.36), 6: Color(0.52, 0.8, 0.38), 7: Color(0.9, 0.84, 0.62),
	8: Color(0.25, 0.5, 0.75), 9: Color(0.6, 0.58, 0.52), 10: Color(0.22, 0.4, 0.16)}
var course: CourseData
var tex: ImageTexture
var hole: Dictionary = {}
var balls: Array = []
var active_ball := Vector3.ZERO
var preview: Array = []
var rot := 0.0
var k := 1.0
var c := Vector2.ZERO

func set_course(cd: CourseData) -> void:
	course = cd
	var img := Image.create(cd.s_cols, cd.s_rows, false, Image.FORMAT_RGB8)
	for r in cd.s_rows:
		for q in cd.s_cols:
			img.set_pixel(q, cd.s_rows - 1 - r, COLORS.get(cd.surface[r * cd.s_cols + q], COLORS[1]))
	tex = ImageTexture.create_from_image(img)

func set_hole(h: Dictionary) -> void:
	hole = h
	var tee := Vector2(h.tee[0], h.tee[1])
	var pin := Vector2(h.pin[0], h.pin[1])
	var pts := [tee, pin]
	for p in h.line: pts.append(Vector2(p[0], p[1]))
	var d := m(pin) - m(tee)
	rot = -PI / 2 - d.angle()
	var lo := Vector2(INF, INF); var hi := Vector2(-INF, -INF)
	for p in pts:
		var q := m(p).rotated(rot)
		lo = lo.min(q); hi = hi.max(q)
	c = ((lo + hi) / 2).rotated(-rot)
	k = min((size.x - 24) / max(hi.x - lo.x, 60.0), (size.y - 24) / max(hi.y - lo.y + 40.0, 60.0))
	queue_redraw()

func m(p: Vector2) -> Vector2: return Vector2(p.x, -p.y)
func to_screen(p: Vector2) -> Vector2: return size / 2 + (m(p) - c).rotated(rot) * k

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35))
	if course == null or hole.is_empty():
		return
	draw_set_transform(size / 2, rot, Vector2(k, k))
	var origin := Vector2(course.s_min.x - course.res / 2, -(course.s_min.y + (course.s_rows - 0.5) * course.res)) - c
	draw_texture_rect(tex, Rect2(origin, Vector2(course.s_cols, course.s_rows) * course.res), false)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	if preview.size() > 1:
		var line := PackedVector2Array()
		for p in preview: line.append(to_screen(Vector2(p[0], p[1])))
		draw_polyline(line, Color(1, 1, 1, 0.9), 2.5, true)
		draw_arc(line[line.size() - 1], 6, 0, TAU, 20, Color(1, 1, 1, 0.9), 2.0, true)
	var pin := to_screen(Vector2(hole.pin[0], hole.pin[1]))
	draw_line(pin, pin + Vector2(0, -14), Color.WHITE, 2.0)
	draw_colored_polygon(PackedVector2Array([pin + Vector2(0, -14), pin + Vector2(10, -11), pin + Vector2(0, -8)]), Color(0.95, 0.15, 0.1))
	for b in balls:
		if b.holed: continue
		draw_circle(to_screen(Vector2(b.pos[0], b.pos[1])), 5.0, Color.WHITE)
		draw_arc(to_screen(Vector2(b.pos[0], b.pos[1])), 5.0, 0, TAU, 16, Color.BLACK, 1.5, true)
