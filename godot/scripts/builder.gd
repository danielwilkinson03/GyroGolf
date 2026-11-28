## Builds the visible course from CourseData: textured terrain (two LODs per 64 m chunk), ponds,
## pins/flags and tee markers.
class_name CourseBuilder

const CHUNK := 64.0
const NEAR_STEP := 2.0
const FAR_STEP := 8.0
const NEAR_END := 280.0

static func build(c: CourseData, parent: Node3D) -> void:
	var mat := terrain_material(c)
	var x0 := c.s_min.x
	var y0 := c.s_min.y
	var nx := int(ceil(c.width_m() / CHUNK))
	var ny := int(ceil(c.height_m() / CHUNK))
	for j in ny:
		for i in nx:
			var cx := x0 + i * CHUNK
			var cy := y0 + j * CHUNK
			var dir := stripe_dir(c, Vector2(cx + CHUNK / 2, cy + CHUNK / 2))
			for lod in 2:
				var mi := MeshInstance3D.new()
				mi.mesh = chunk_mesh(c, cx, cy, NEAR_STEP if lod == 0 else FAR_STEP, lod == 1)
				mi.material_override = mat
				if lod == 0:
					mi.visibility_range_end = NEAR_END
					mi.visibility_range_end_margin = 20.0
				else:
					mi.visibility_range_begin = NEAR_END
					mi.visibility_range_begin_margin = 20.0
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				parent.add_child(mi)
				mi.set_instance_shader_parameter("stripe_dir", dir)
	build_water(c, parent)
	build_far(c, parent)
	for h in c.holes:
		build_pin(c, h, parent)
		build_tee(c, h, parent)

## Mowing direction: along the nearest hole (tee to pin).
static func stripe_dir(c: CourseData, p: Vector2) -> Vector2:
	var best := Vector2(0, 1)
	var bd := INF
	for h in c.holes:
		var t := Vector2(h.tees[0][0], h.tees[0][1])
		var pin := Vector2(h.pin[0], h.pin[1])
		var seg := pin - t
		var k := clampf((p - t).dot(seg) / max(seg.length_squared(), 1.0), 0.0, 1.0)
		var d := p.distance_to(t + seg * k)
		if d < bd:
			bd = d
			best = seg.normalized()
	return best

static func chunk_mesh(c: CourseData, cx: float, cy: float, step: float, skirt: bool) -> ArrayMesh:
	var n := int(CHUNK / step) + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	verts.resize(n * n)
	normals.resize(n * n)
	for j in n:
		for i in n:
			var x := cx + i * step
			var y := cy + j * step
			var z := c.height_at(x, y)
			verts[j * n + i] = Vector3(x, z, -y)
			var e := 1.5
			var dzdx := (c.height_at(x + e, y) - c.height_at(x - e, y)) / (2.0 * e)
			var dzdy := (c.height_at(x, y + e) - c.height_at(x, y - e)) / (2.0 * e)
			normals[j * n + i] = Vector3(-dzdx, 1.0, dzdy).normalized()
	for j in n - 1:
		for i in n - 1:
			var a := j * n + i
			var b := a + 1
			var d := a + n
			var e := d + 1
			idx.append_array([a, d, b, b, d, e])
	if skirt:
		# Hang a 2 m skirt from the edges so coarse far chunks never show cracks next to fine ones.
		var edges := [[0, 1, 0], [n * (n - 1), 1, 0], [0, n, 1], [n - 1, n, 1]]
		for ed in edges:
			var start: int = ed[0]
			var stride: int = ed[1]
			for k in n - 1:
				var p0 := start + k * stride
				var p1 := p0 + stride
				var base := verts.size()
				verts.append(verts[p0] - Vector3(0, 2, 0)); normals.append(normals[p0])
				verts.append(verts[p1] - Vector3(0, 2, 0)); normals.append(normals[p1])
				idx.append_array([p0, p1, base, p1, base + 1, base, p0, base, p1, p1, base, base + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

static func terrain_material(c: CourseData) -> ShaderMaterial:
	var s := CourseData.SURF
	var n := c.s_cols * c.s_rows
	var a := PackedByteArray(); a.resize(n * 4)
	var b := PackedByteArray(); b.resize(n * 4)
	var cpath := PackedByteArray(); cpath.resize(n * 4)
	for k in n:
		var v: int = c.surface[k]
		var o := k * 4
		a[o] = 255 if v == s.fairway else 0
		a[o + 1] = 255 if v == s.green else 0
		a[o + 2] = 255 if v == s.fringe else 0
		a[o + 3] = 255 if v == s.bunker else 0
		b[o] = 255 if v == s.water else 0
		b[o + 1] = 255 if v == s.deep_rough else 0
		b[o + 2] = 255 if v == s.woods else 0
		b[o + 3] = 255 if v == s.out else 0
		cpath[o] = 255 if v == s.path else 0
		cpath[o + 1] = 255 if v == s.tee else 0
	var ia := Image.create_from_data(c.s_cols, c.s_rows, false, Image.FORMAT_RGBA8, a)
	ia.generate_mipmaps()
	var ib := Image.create_from_data(c.s_cols, c.s_rows, false, Image.FORMAT_RGBA8, b)
	var ic := Image.create_from_data(c.s_cols, c.s_rows, false, Image.FORMAT_RGBA8, cpath)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/terrain.gdshader")
	m.set_shader_parameter("splat_a", ImageTexture.create_from_image(ia))
	m.set_shader_parameter("splat_b", ImageTexture.create_from_image(ib))
	m.set_shader_parameter("splat_c", ImageTexture.create_from_image(ic))
	# Texel centres: cell (0,0) is centred on s_min.
	m.set_shader_parameter("surf_rect", Vector4(c.s_min.x - c.res / 2, c.s_min.y - c.res / 2, c.width_m(), c.height_m()))
	var T := "res://assets/textures/"
	m.set_shader_parameter("grass_fine_a", Tex.load_tex(T + "fairway_albedo.jpg"))
	m.set_shader_parameter("grass_fine_n", Tex.load_tex(T + "fairway_normal.jpg"))
	m.set_shader_parameter("grass_rough_a", Tex.load_tex(T + "rough_albedo.jpg"))
	m.set_shader_parameter("grass_rough_n", Tex.load_tex(T + "rough_normal.jpg"))
	m.set_shader_parameter("forest_a", Tex.load_tex(T + "forest_albedo.jpg"))
	m.set_shader_parameter("forest_n", Tex.load_tex(T + "forest_normal.jpg"))
	m.set_shader_parameter("sand_a", Tex.load_tex(T + "sand_albedo.jpg"))
	m.set_shader_parameter("sand_n", Tex.load_tex(T + "sand_normal.jpg"))
	m.set_shader_parameter("macro_noise", Tex.noise_tex(512, 0.01, 7))
	return m

## Ponds: flood-fill water cells (2 m grid) into ponds; each gets a surface just under its banks.
static func build_water(c: CourseData, parent: Node3D) -> void:
	var st := 2
	var cols := c.s_cols / st
	var rows := c.s_rows / st
	var wet := PackedByteArray(); wet.resize(cols * rows)
	for r in rows:
		for q in cols:
			wet[r * cols + q] = 1 if c.surface[(r * st) * c.s_cols + q * st] == CourseData.SURF.water else 0
	var seen := PackedByteArray(); seen.resize(cols * rows)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water.gdshader")
	mat.set_shader_parameter("ripple_n", Tex.noise_tex(256, 0.04, 3, true))
	for start in cols * rows:
		if wet[start] == 0 or seen[start] == 1:
			continue
		var cells := PackedInt32Array()
		var stack := PackedInt32Array([start])
		seen[start] = 1
		var bank := INF
		while stack.size() > 0:
			var k := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			cells.append(k)
			var r := k / cols
			var q := k % cols
			for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
				var rr: int = r + d[1]
				var qq: int = q + d[0]
				if rr < 0 or qq < 0 or rr >= rows or qq >= cols:
					continue
				var kk := rr * cols + qq
				if wet[kk] == 1:
					if seen[kk] == 0:
						seen[kk] = 1
						stack.append(kk)
				else:
					bank = min(bank, c.height_at(c.s_min.x + qq * st * c.res, c.s_min.y + rr * st * c.res))
		if cells.size() < 4:
			continue
		var level := bank - 0.3
		var verts := PackedVector3Array()
		for k in cells:
			var x := c.s_min.x + (k % cols) * st * c.res
			var y := c.s_min.y + (k / cols) * st * c.res
			var h := float(st) * c.res * 0.75 # overlap neighbours and banks a little
			var p := [Vector3(x - h, level, -(y - h)), Vector3(x + h, level, -(y - h)), Vector3(x + h, level, -(y + h)), Vector3(x - h, level, -(y + h))]
			verts.append_array([p[0], p[2], p[1], p[0], p[3], p[2]])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		var norms := PackedVector3Array(); norms.resize(verts.size()); norms.fill(Vector3.UP)
		arr[Mesh.ARRAY_NORMAL] = norms
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)

static func build_pin(c: CourseData, h: Dictionary, parent: Node3D) -> void:
	var x: float = h.pin[0]
	var y: float = h.pin[1]
	var z := c.height_at(x, y)
	var pole := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.012; cyl.bottom_radius = 0.012; cyl.height = 2.3
	pole.mesh = cyl
	var pm := StandardMaterial3D.new(); pm.albedo_color = Color(0.95, 0.95, 0.92)
	pole.material_override = pm
	pole.position = Vector3(x, z + 1.15, -y)
	parent.add_child(pole)
	var flag := MeshInstance3D.new()
	var q := QuadMesh.new(); q.size = Vector2(0.5, 0.35)
	flag.mesh = q
	var fm := StandardMaterial3D.new(); fm.albedo_color = Color(0.9, 0.12, 0.1); fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	flag.material_override = fm
	flag.position = Vector3(x + 0.26, z + 2.1, -y)
	parent.add_child(flag)
	var cup := MeshInstance3D.new()
	var cm := CylinderMesh.new(); cm.top_radius = 0.054; cm.bottom_radius = 0.054; cm.height = 0.02
	cup.mesh = cm
	var cmat := StandardMaterial3D.new(); cmat.albedo_color = Color(0.03, 0.03, 0.03)
	cup.material_override = cmat
	cup.position = Vector3(x, z + 0.005, -y)
	parent.add_child(cup)

static func build_tee(c: CourseData, h: Dictionary, parent: Node3D) -> void:
	var t: Array = h.tees[0]
	var pin := Vector2(h.pin[0], h.pin[1])
	var tv := Vector2(t[0], t[1])
	var side := (pin - tv).normalized().orthogonal() * 2.5
	for s in [-1.0, 1.0]:
		var p: Vector2 = tv + side * s
		var mk := MeshInstance3D.new()
		var sp := SphereMesh.new(); sp.radius = 0.07; sp.height = 0.14
		mk.mesh = sp
		var m := StandardMaterial3D.new(); m.albedo_color = Color(0.95, 0.85, 0.15)
		mk.material_override = m
		mk.position = Vector3(p.x, c.height_at(p.x, p.y) + 0.06, -p.y)
		parent.add_child(mk)

## Scenery to the horizon: tree-covered rolling hills around the course, fading into the haze.
static func build_far(c: CourseData, parent: Node3D) -> void:
	var cx := c.s_min.x + c.width_m() / 2
	var cy := c.s_min.y + c.height_m() / 2
	var r0 := Vector2(c.width_m(), c.height_m()).length() * 0.5
	var noise := FastNoiseLite.new(); noise.seed = 4; noise.frequency = 0.0015; noise.fractal_octaves = 4
	var base := c.height_at(cx, cy)
	var A := 96
	var R := 28
	var verts := PackedVector3Array(); var norms := PackedVector3Array(); var idx := PackedInt32Array()
	for j in R + 1:
		var t := float(j) / R
		var rad := r0 * 0.92 + pow(t, 1.8) * 6000.0
		for i in A:
			var ang := TAU * i / A
			var x := cx + cos(ang) * rad
			var y := cy + sin(ang) * rad
			var edge := c.height_at(clampf(x, c.s_min.x, c.s_min.x + c.width_m()), clampf(y, c.s_min.y, c.s_min.y + c.height_m()))
			var hills := (noise.get_noise_2d(x, y) * 0.5 + 0.5) * (25.0 + 140.0 * t)
			var z := lerpf(edge - 1.5, base + hills, smoothstep(0.0, 0.25, t))
			verts.append(Vector3(x, z, -y)); norms.append(Vector3.UP)
	for j in R:
		for i in A:
			var p0 := j * A + i; var p1 := j * A + (i + 1) % A
			var q0 := p0 + A; var q1 := p1 + A
			idx.append_array([p0, p1, q0, p1, q1, q0])
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_NORMAL] = norms; arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var st := SurfaceTool.new(); st.create_from(m, 0); st.generate_normals(); m = st.commit()
	var mi := MeshInstance3D.new(); mi.mesh = m
	var mat := ShaderMaterial.new(); mat.shader = load("res://shaders/far.gdshader")
	mat.set_shader_parameter("forest_a", Tex.load_tex("res://assets/textures/forest_albedo.jpg"))
	mat.set_shader_parameter("macro_noise", Tex.noise_tex(512, 0.01, 7))
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
