class_name GroundBurst
extends CPUParticles3D
## A short spray where the ball meets the ground: sand, water or turf. Frees itself.


static func make(kind: String, strength: float) -> GroundBurst:
	var b := GroundBurst.new()
	b.one_shot = true
	b.explosiveness = 0.95
	b.direction = Vector3.UP
	b.gravity = Vector3(0, -9.8, 0)
	b.scale_amount_min = 0.4
	var look := Color(0.24, 0.2, 0.1)
	b.amount = 14
	b.lifetime = 0.8
	b.spread = 40.0
	var speed := 2.0
	var grain := 0.025
	match kind:
		"sand":
			look = Color(0.86, 0.77, 0.58)
			b.amount = 90
			b.lifetime = 1.1
			b.spread = 32.0
			speed = 4.2
			grain = 0.035
		"splash":
			look = Color(0.85, 0.93, 1.0, 0.75)
			b.amount = 110
			b.lifetime = 1.3
			b.spread = 24.0
			speed = 6.5
			grain = 0.06
	b.initial_velocity_min = speed * 0.3 * strength
	b.initial_velocity_max = speed * strength
	var mesh := SphereMesh.new()
	mesh.radius = grain
	mesh.height = grain * 2.0
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = look
	mat.roughness = 0.2 if kind == "splash" else 1.0
	if look.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material = mat
	b.mesh = mesh
	b.finished.connect(b.queue_free)
	return b
