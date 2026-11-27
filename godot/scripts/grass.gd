## Grass tufts in the rough near the camera (MultiMesh, rebuilt when the camera moves on).
class_name Grass
extends MultiMeshInstance3D

const RADIUS := 34.0
const SPACING := 0.6
var course: CourseData
var center := Vector2(INF, INF)

func setup(c: CourseData) -> void:
	course = c
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = tuft_mesh()
	multimesh = mm
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/grass.gdshader")
	m.set_shader_parameter("blades", blade_texture())
	material_override = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func follow(cam_pos: Vector3, force := false) -> void:
	var p := Vector2(cam_pos.x, -cam_pos.z)
	if not force and p.distance_to(center) < 15.0:
		return
	center = p
	var xf := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var S := CourseData.SURF
	var r := RADIUS
	var y := -r
	while y <= r:
		var x := -r
		while x <= r:
			if x * x + y * y <= r * r:
				# Snap to a world grid so tufts don't swim when the area moves.
				var wx: float = floor((p.x + x) / SPACING) * SPACING
				var wy: float = floor((p.y + y) / SPACING) * SPACING
				var hsh := absf(sin(wx * 12.9898 + wy * 78.233) * 43758.5453)
				var jx: float = wx + (fmod(hsh, 1.0) - 0.5) * SPACING
				var jy: float = wy + (fmod(hsh * 7.31, 1.0) - 0.5) * SPACING
				var s := course.surface_at(jx, jy)
				var scale := 0.0
				if s == S.rough: scale = 0.7
				elif s == S.deep_rough or s == S.out: scale = 1.5
				elif s == S.woods: scale = 1.1
				if scale > 0.0:
					var b := Basis(Vector3.UP, fmod(hsh * 3.7, TAU)).scaled(Vector3(1.0, scale * (0.7 + fmod(hsh * 1.9, 0.6)), 1.0))
					xf.append(Transform3D(b, Vector3(jx, course.height_at(jx, jy) - 0.02, -jy)))
			x += SPACING
		y += SPACING
	multimesh.instance_count = xf.size()
	for i in xf.size():
		multimesh.set_instance_transform(i, xf[i])

static func tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 3:
		var a := k * PI / 3.0
		var d := Vector3(cos(a), 0, sin(a)) * 0.3
		var q := [-d, d, d + Vector3(0, 0.11, 0), -d + Vector3(0, 0.11, 0)]
		var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		for i in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.set_uv(uv[i])
			st.add_vertex(q[i])
	return st.commit()

static func blade_texture() -> ImageTexture:
	var img := Image.create(128, 128, true, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for b in 26:
		var x0 := rng.randf_range(6, 122)
		var lean := rng.randf_range(-18, 18)
		var hgt := rng.randf_range(60, 126)
		var w := rng.randf_range(1.5, 3.2)
		for yy in int(hgt):
			var t := yy / hgt
			var cx := x0 + lean * t * t
			var half := w * (1.0 - t)
			for xx in range(int(cx - half - 1), int(cx + half + 2)):
				if xx >= 0 and xx < 128 and absf(xx - cx) <= half + 0.5:
					img.set_pixel(xx, 127 - yy, Color(1, 1, 1, 1))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
