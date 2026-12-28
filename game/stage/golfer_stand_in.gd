class_name GolferStandIn
extends Node3D
## Plain shapes in the golfer's place, only used while res://assets/golfer/golfer.glb is missing.
## Same origin, facing and swing timing as the real model.

const SHOULDERS := Vector3(-0.62, 1.32, 0.0)

var _shirt := StandardMaterial3D.new()
var _arms := Node3D.new()


func _init() -> void:
	_shirt.albedo_color = Color.WHITE
	var trousers := StandardMaterial3D.new()
	trousers.albedo_color = Color(0.16, 0.18, 0.24)
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.72, 0.52, 0.4)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.7, 0.72, 0.75)
	for side: float in [-0.17, 0.17]:
		_limb(self, Vector3(-0.8, 0.0, side * 1.3), Vector3(-0.86, 0.88, side * 0.6), 0.085, trousers)
	_limb(self, Vector3(-0.86, 0.85, 0.0), Vector3(-0.66, 1.42, 0.0), 0.17, _shirt)
	_limb(self, Vector3(-0.56, 1.6, 0.0), Vector3(-0.54, 1.68, 0.0), 0.11, skin)
	_arms.position = SHOULDERS
	add_child(_arms)
	var grip := Vector3(-0.34, 0.86, 0.0) - SHOULDERS
	for side: float in [-0.2, 0.2]:
		_limb(_arms, Vector3(0.0, 0.03, side), grip, 0.05, _shirt)
	_limb(_arms, grip, Vector3(-0.02, 0.03, 0.03) - SHOULDERS, 0.012, steel)
	_limb(_arms, Vector3(-0.05, 0.03, 0.04) - SHOULDERS, Vector3(0.03, 0.03, 0.04) - SHOULDERS, 0.03, steel)


func tint(color: Color) -> void:
	_shirt.albedo_color = color


func pose(kind: String, t: float) -> void:
	var back: float = { driver = 165.0, iron = 150.0, chip = 55.0, putt = 22.0 }[kind]
	var angle := 0.0
	if t < StageGolfer.TOP:
		angle = -back * smoothstep(0.0, StageGolfer.TOP, t)
	elif t < StageGolfer.IMPACT:
		var f := (t - StageGolfer.TOP) / (StageGolfer.IMPACT - StageGolfer.TOP)
		angle = -back * (1.0 - f * f)
	else:
		angle = back * 0.9 * sin(smoothstep(0.0, 1.0, (t - StageGolfer.IMPACT) / 0.95) * PI * 0.5)
	# Arms swing around an axis tilted with the body.
	_arms.basis = Basis(Vector3(-0.8, -0.6, 0.0).normalized(), deg_to_rad(angle))


static func _limb(parent: Node3D, from: Vector3, to: Vector3, radius: float, mat: Material) -> void:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = from.distance_to(to) + radius * 2.0
	mesh.material = mat
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = (from + to) * 0.5
	node.quaternion = Quaternion(Vector3.UP, (to - from).normalized())
	parent.add_child(node)
