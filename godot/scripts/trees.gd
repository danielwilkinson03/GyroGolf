## Real 3D trees built in code: bark trunks plus clusters of CC0 leaf cards (broadleaf, conifer, tall
## pine), instanced with MultiMesh in 128 m cells. Two levels of detail per cell.
class_name Trees

const CELL := 128.0
const NEAR_END := 240.0

static func build(c: CourseData, parent: Node3D) -> void:
	var bark := ShaderMaterial.new()
	bark.shader = load("res://shaders/bark.gdshader")
	bark.set_shader_parameter("bark_a", Tex.load_tex("res://assets/textures/bark_albedo.jpg"))
	bark.set_shader_parameter("bark_n", Tex.load_tex("res://assets/textures/bark_normal.jpg"))
	var broad := leaf_mat("leaves_broad.png", Color(0.95, 1.0, 0.85))
	var conif := leaf_mat("leaves_conifer.png", Color(0.8, 0.95, 0.85))
	var meshes := []
	for kind in 3:
		var lods := []
		for lod in 2:
			lods.append(tree_mesh(kind, lod, bark, conif if kind > 0 else broad))
		meshes.append(lods)
	border(c, parent, meshes)
	# Group trees by cell and kind.
	var groups := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var n := c.trees.size() / 5
	for i in n:
		var x := c.trees[i * 5]
		var y := c.trees[i * 5 + 1]
		var key := Vector3i(int(floor(x / CELL)), int(floor(y / CELL)), int(c.trees[i * 5 + 4]))
		if not groups.has(key):
			groups[key] = []
		groups[key].append(i)
	for key in groups:
		var list: Array = groups[key]
		var xf := []
		for i in list:
			var x := c.trees[i * 5]
			var y := c.trees[i * 5 + 1]
			var h := c.trees[i * 5 + 2]
			var w := c.trees[i * 5 + 3]
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(w, h, w))
			xf.append(Transform3D(basis, Vector3(x, c.height_at(x, y) - 0.15, -y)))
		for lod in 2:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = meshes[key.z][lod]
			mm.instance_count = xf.size()
			for k in xf.size():
				mm.set_instance_transform(k, xf[k])
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			if lod == 0:
				mmi.visibility_range_end = NEAR_END
				mmi.visibility_range_end_margin = 30.0
			else:
				mmi.visibility_range_begin = NEAR_END
				mmi.visibility_range_begin_margin = 30.0
			parent.add_child(mmi)

## A band of woodland just outside the course so the edges never look like the end of the world.
static func border(c: CourseData, parent: Node3D, meshes: Array) -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 21
	var xs := {0: [], 1: [], 2: []}
	var x0 := c.s_min.x; var y0 := c.s_min.y; var x1 := x0 + c.width_m(); var y1 := y0 + c.height_m()
	var step := 13.0
	var x := x0 - 220.0
	while x < x1 + 220.0:
		var y := y0 - 220.0
		while y < y1 + 220.0:
			var inside := x > x0 and x < x1 and y > y0 and y < y1
			if not inside and rng.randf() < 0.8:
				var px := x + rng.randf_range(-5, 5); var py := y + rng.randf_range(-5, 5)
				var h := rng.randf_range(12, 22)
				var k := rng.randi_range(0, 2)
				var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(h * 0.55, h, h * 0.55))
				var gz := c.height_at(clampf(px, x0, x1), clampf(py, y0, y1)) - 1.0
				xs[k].append(Transform3D(basis, Vector3(px, gz, -py)))
			y += step
		x += step
	for k in 3:
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[k][1]
		mm.instance_count = xs[k].size()
		for i in xs[k].size(): mm.set_instance_transform(i, xs[k][i])
		var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mmi)

static func leaf_mat(file: String, tint: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/foliage.gdshader")
	m.set_shader_parameter("leaves", Tex.load_tex("res://assets/textures/" + file))
	m.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	return m

## Unit tree: height 1, crown width ~1 (scaled per instance by the tree's height and width).
static func tree_mesh(kind: int, lod: int, bark: Material, leaves: Material) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 100 + kind * 10 + lod
	var trunk := SurfaceTool.new()
	trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var crown := SurfaceTool.new()
	crown.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		0: # broadleaf: trunk + a few limbs, rounded crown
			cylinder(trunk, Vector3.ZERO, Vector3(0, 0.6, 0), 0.045, 0.025, 7 if lod == 0 else 5)
			if lod == 0:
				for k in 4:
					var a := k * TAU / 4 + rng.randf()
					cylinder(trunk, Vector3(0, 0.42 + k * 0.04, 0), Vector3(cos(a) * 0.22, 0.68, sin(a) * 0.22), 0.018, 0.008, 5)
			# Several leaf clumps make an irregular crown instead of one ball.
			var clumps := []
			for k in (5 if lod == 0 else 3):
				var d := rand_dir(rng)
				clumps.append(Vector3(d.x * 0.26, 0.7 + d.y * 0.14, d.z * 0.26))
			var cards := 80 if lod == 0 else 12
			for k in cards:
				var cc: Vector3 = clumps[k % clumps.size()]
				var d := rand_dir(rng)
				var p := cc + Vector3(d.x * 0.2, d.y * 0.15, d.z * 0.2)
				var out := (p - Vector3(0, 0.62, 0)).normalized()
				card(crown, p, out.lerp(rand_dir(rng), 0.35).normalized(), (0.28 if lod == 0 else 0.62) * (0.8 + rng.randf() * 0.4), rng, occl(p, Vector3(0, 0.7, 0), 0.45))
		1: # conifer: whorls of drooping twig cards to the top
			cylinder(trunk, Vector3.ZERO, Vector3(0, 0.97, 0), 0.04, 0.006, 6 if lod == 0 else 4)
			var levels := 9 if lod == 0 else 4
			for l in levels:
				var t := float(l) / (levels - 1)
				var y := 0.14 + t * 0.82
				var r := 0.5 * pow(1.0 - t, 0.85) + 0.05
				var per := 7 if lod == 0 else 4
				for k in per:
					var a := (k + rng.randf() * 0.5 + l * 0.37) * TAU / per
					var out := Vector3(cos(a), 0, sin(a))
					var p: Vector3 = Vector3(0, y, 0) + out * r * 0.55
					var nrm := (out + Vector3(0, 0.9, 0)).normalized()
					card(crown, p - Vector3(0, 0.04, 0), nrm, r * 1.25 + 0.08, rng, 0.6 + 0.4 * t)
		2: # tall pine: bare trunk, flat crown at the top
			cylinder(trunk, Vector3.ZERO, Vector3(0, 0.85, 0), 0.035, 0.015, 6 if lod == 0 else 4)
			var cards := 20 if lod == 0 else 6
			for k in cards:
				var d := rand_dir(rng)
				d.y = abs(d.y) * 0.5 + 0.2
				var p := Vector3(d.x * 0.45, 0.83 + d.y * 0.12, d.z * 0.45)
				card(crown, p, d.normalized(), 0.45 if lod == 0 else 0.7, rng, occl(p, Vector3(0, 0.83, 0), 0.4))
	var m := ArrayMesh.new()
	trunk.generate_tangents()
	crown.generate_tangents()
	trunk.commit(m)
	crown.commit(m)
	m.surface_set_material(0, bark)
	m.surface_set_material(1, leaves)
	return m

static func rand_dir(rng: RandomNumberGenerator) -> Vector3:
	while true:
		var v := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		if v.length_squared() <= 1.0 and v.length_squared() > 0.05:
			return v.normalized()
	return Vector3.UP

## One leaf card facing roughly along n, with the crown's outward normal for soft, round shading.
## Fake ambient occlusion: leaves deep inside or under the crown get less sky.
static func occl(p: Vector3, center: Vector3, r: float) -> float:
	var q := p - center
	var outward := clampf(q.length() / r, 0.0, 1.0)
	var up := clampf(q.y / r * 0.5 + 0.5, 0.0, 1.0)
	return 0.45 + 0.35 * outward + 0.25 * up

static func card(st: SurfaceTool, p: Vector3, n: Vector3, size: float, rng: RandomNumberGenerator, shade := 1.0) -> void:
	var ref := Vector3.UP if abs(n.y) < 0.9 else Vector3.RIGHT
	var t1 := n.cross(ref).normalized()
	var t2 := n.cross(t1).normalized()
	var a := rng.randf() * TAU
	var u := (t1 * cos(a) + t2 * sin(a)) * size * 0.5
	var v := (t2 * cos(a) - t1 * sin(a)) * size * 0.5
	var c := [p - u - v, p + u - v, p + u + v, p - u + v]
	var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_color(Color(shade, shade, shade))
		st.set_normal(n)
		st.set_uv(uv[i])
		st.add_vertex(c[i])

static func cylinder(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, sides: int) -> void:
	var axis := (b - a).normalized()
	var ref := Vector3.RIGHT if abs(axis.dot(Vector3.UP)) > 0.9 else Vector3.UP
	var t1 := axis.cross(ref).normalized()
	var t2 := axis.cross(t1)
	for k in sides:
		var a0 := k * TAU / sides
		var a1 := (k + 1) * TAU / sides
		var d0 := t1 * cos(a0) + t2 * sin(a0)
		var d1 := t1 * cos(a1) + t2 * sin(a1)
		var q := [a + d0 * ra, a + d1 * ra, b + d1 * rb, b + d0 * rb]
		var nn := [d0, d1, d1, d0]
		var uv := [Vector2(float(k) / sides, 1), Vector2(float(k + 1) / sides, 1), Vector2(float(k + 1) / sides, 0), Vector2(float(k) / sides, 0)]
		for i in [0, 2, 1, 0, 3, 2]:
			st.set_normal(nn[i])
			st.set_uv(uv[i])
			st.add_vertex(q[i])
