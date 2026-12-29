class_name PracticeGround
## The practice ground: a driving range with target greens, three putting greens and a chipping
## green, on one small course. Made in code, the same every time.
##
## Each target and green is a "hole" of the course, so the flag, the map and the caddie work as in a
## round. The putting greens are true planes that rise to the north. That is how a player can ask for
## an uphill or a breaking putt and really get one: only the side the ball starts from changes.

const ID := "practice"
const YARD := 0.9144

## Hole numbers.
const RANGE_HOLES: Array[int] = [1, 2, 3, 4, 5]
const PUTT_HOLES := { &"flat": 6, &"gentle": 7, &"steep": 8 }
const CHIP_HOLE := 9

const RANGE_TEE := Vector2(-70, 180)
## Targets: metres from the tee, and metres to the side so that none hides the next.
const RANGE_TARGETS: Array[Vector2] = [Vector2(50 * YARD, -15), Vector2(100 * YARD, 16), Vector2(150 * YARD, -19), Vector2(200 * YARD, 20), Vector2(250 * YARD, 0)]

const _RANGE_DROP_M := 2.6       ## the tee looks down on the range
const _RANGE_RISE := 0.016       ## and the range rises away from it, so every target shows

## Metres of rise per metre. A ball can't rest on much more than twice the steep one.
const SLOPES := { &"flat": 0.0, &"gentle": 0.015, &"steep": 0.03 }
const PUTT_GREENS := { &"flat": Vector2(110, 140), &"gentle": Vector2(110, 60), &"steep": Vector2(110, -20) }
const PUTT_RADIUS := 17.0
## The plane goes on past the fringe, then melts into the ground around it.
const PLANE_M := 21.0
const PLANE_FADE_M := 34.0

const CHIP_GREEN := Vector2(110, -140)
const CHIP_RADIUS := 11.0
## Short grass to the south of the chipping green, rough to the west, sand to the east.
const CHIP_REACH := 62.0
const SAND_NEAR := 15.0
const SAND_FAR := 31.0
## Which way each lie is from the flag, as a compass heading.
const CHIP_SIDES := { &"fairway": 180.0, &"rough": 270.0, &"sand": 90.0 }


static func build() -> CourseData:
	var c := CourseData.new()
	c.id = ID
	c.name = "Practice ground"
	c.place = "GyroGolf"
	c.lat = 56.34
	c.lon = -2.80
	c.altitude_m = 12.0
	c.cell = 2.0
	c.cols = 221
	c.rows = 251
	c.origin = Vector2(-220, -250)
	var noise := FastNoiseLite.new()
	noise.seed = 21
	noise.frequency = 0.005
	noise.fractal_octaves = 3
	c.heights.resize(c.cols * c.rows)
	for r in c.rows:
		for col in c.cols:
			c.heights[r * c.cols + col] = 6.0 + 2.5 * noise.get_noise_2d(col * c.cell, r * c.cell)
	c.s_cell = 1.0
	c.s_cols = 440
	c.s_rows = 500
	c.surfaces.resize(c.s_cols * c.s_rows)
	c.surfaces.fill(Surface.ROUGH)
	_range(c)
	for id: StringName in PUTT_GREENS:
		var at: Vector2 = PUTT_GREENS[id]
		_area(c, Surface.FRINGE, _round(at, PUTT_RADIUS + 2.0))
		_area(c, Surface.GREEN, _round(at, PUTT_RADIUS))
		_add_hole(c, PUTT_HOLES[id], "Putting green, %s" % id, at)
	_chipping(c)
	_shape_ground(c, noise)
	_plant(c)
	c.prepare()
	return c


static func _range(c: CourseData) -> void:
	# A strip of short grass, wide enough to catch a poor shot.
	_area(c, Surface.FAIRWAY, _oval(RANGE_TEE - Vector2(0, 152), 50, 140, 5.0))
	_area(c, Surface.TEE, _box(RANGE_TEE, 26, 6))
	for i in RANGE_TARGETS.size():
		var at := target(i)
		_area(c, Surface.FRINGE, _oval(at, 11.5 + i, 9.5 + i))
		_area(c, Surface.GREEN, _oval(at, 9.5 + i, 7.5 + i))
		_add_hole(c, RANGE_HOLES[i], "%d yard target" % roundi(RANGE_TARGETS[i].x / YARD), at)
		c.holes[-1].line = PackedVector2Array([RANGE_TEE, at])
	for i: int in [1, 2, 3]:
		var side := signf(RANGE_TARGETS[i].y)
		_area(c, Surface.BUNKER, _oval(target(i) + Vector2(side * -(17.0 + i), 4.0), 4.0, 5.5))


static func _chipping(c: CourseData) -> void:
	_area(c, Surface.FAIRWAY, _oval(CHIP_GREEN + Vector2(0, 36), 15, 34))
	_area(c, Surface.FRINGE, _round(CHIP_GREEN, CHIP_RADIUS + 2.0))
	_area(c, Surface.GREEN, _round(CHIP_GREEN, CHIP_RADIUS))
	_area(c, Surface.BUNKER, _oval(CHIP_GREEN + Vector2((SAND_NEAR + SAND_FAR) * 0.5, 0), (SAND_FAR - SAND_NEAR) * 0.5, 5.5))
	_add_hole(c, CHIP_HOLE, "Chipping green", CHIP_GREEN)


static func target(i: int) -> Vector2:
	var t := RANGE_TARGETS[i]
	# The distance is to the flag, however far to the side that is.
	return RANGE_TEE + Vector2(t.y, -sqrt(t.x * t.x - t.y * t.y))


static func _add_hole(c: CourseData, number: int, name: String, pin: Vector2) -> void:
	var h := HoleData.new()
	h.number = number
	h.name = name
	h.par = 3
	h.pin = pin
	# The tee markers stay on the range: beside a practice green they would only be in the way.
	h.tees = PackedVector2Array([RANGE_TEE])
	h.line = PackedVector2Array([pin + Vector2(0, 30), pin])
	h.length_m = pin.distance_to(RANGE_TEE)
	c.holes.append(h)


static func _shape_ground(c: CourseData, noise: FastNoiseLite) -> void:
	for r in c.rows:
		for col in c.cols:
			var p := c.origin + Vector2(col, r) * c.cell
			var out := RANGE_TEE.y - p.y
			var inside := smoothstep(85.0, 55.0, absf(p.x - RANGE_TEE.x)) * smoothstep(-50.0, -20.0, out) * smoothstep(370.0, 300.0, out)
			var i := r * c.cols + col
			var wanted := 5.0 + maxf(out - 25.0, 0.0) * _RANGE_RISE + _RANGE_DROP_M * smoothstep(26.0, 9.0, out) + (c.heights[i] - 6.0) * 0.15
			c.heights[i] = lerpf(c.heights[i], wanted, inside)
	noise.frequency = 1.0 / 26.0
	for i in RANGE_TARGETS.size():
		GroundShaper.green(c, [_oval(target(i), 9.5 + i, 7.5 + i)], {}, 0, PackedVector2Array([target(i)]), false, noise)
	GroundShaper.green(c, [_round(CHIP_GREEN, CHIP_RADIUS)], {}, 0, PackedVector2Array([CHIP_GREEN]), false, noise)
	GroundShaper.tee(c, [_box(RANGE_TEE, 26, 6)], {}, 0, false)
	for id: StringName in PUTT_GREENS:
		_tilt(c, PUTT_GREENS[id], SLOPES[id])
	for a in c.areas:
		if a.surface == Surface.BUNKER:
			GroundShaper.bunker(c, a.rings)


static func _tilt(c: CourseData, at: Vector2, slope: float) -> void:
	var middle := c.height_at(at.x, at.y) + 0.3
	for r in c.rows:
		for col in c.cols:
			var p := c.origin + Vector2(col, r) * c.cell
			var far := p.distance_to(at)
			if far < PLANE_FADE_M:
				var i := r * c.cols + col
				c.heights[i] = lerpf(middle + (at.y - p.y) * slope, c.heights[i], smoothstep(PLANE_M, PLANE_FADE_M, far))


static func _plant(c: CourseData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 2600:
		var p := Vector2(rng.randf_range(c.origin.x + 4, c.origin.x + 436), rng.randf_range(c.origin.y + 4, c.origin.y + 496))
		if c.surface_at(p.x, p.y) != Surface.ROUGH or not _may_plant(p):
			continue
		var h := rng.randf_range(8.0, 17.0)
		c.trees.append_array(PackedFloat32Array([p.x, p.y, h, h * 0.24, rng.randi_range(0, 1)]))


## Woods around the outside and a thin belt between the range and the greens.
static func _may_plant(p: Vector2) -> bool:
	var on_range := absf(p.x - RANGE_TEE.x) < 78.0 and p.y > -170.0
	if on_range:
		return false
	if p.x < 40.0:
		return p.x > 14.0 or p.x < RANGE_TEE.x - 78.0 or p.y < -170.0
	for at: Vector2 in PUTT_GREENS.values():
		if p.distance_to(at) < 46.0:
			return false
	return p.distance_to(CHIP_GREEN) > CHIP_REACH + 12.0


static func _round(at: Vector2, r: float) -> PackedVector2Array:
	return _oval(at, r, r)


## A higher `power` than 2 squares it off, with round corners.
static func _oval(at: Vector2, rx: float, rz: float, power := 2.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 48:
		var way := Vector2.from_angle(TAU * i / 48.0)
		way /= pow(pow(absf(way.x), power) + pow(absf(way.y), power), 1.0 / power)
		out.append(at + way * Vector2(rx, rz))
	return out


static func _box(at: Vector2, half_x: float, half_z: float) -> PackedVector2Array:
	return PackedVector2Array([at + Vector2(-half_x, -half_z), at + Vector2(half_x, -half_z), at + Vector2(half_x, half_z), at + Vector2(-half_x, half_z)])


static func _area(c: CourseData, surface: int, ring: PackedVector2Array) -> void:
	c.areas.append({ surface = surface, rings = [ring] })
	for s in Shapes.spans([ring], c.origin + Vector2.ONE * c.s_cell * 0.5, c.s_cell, c.s_cols, c.s_rows):
		for col in range(s.y, s.z):
			c.surfaces[s.x * c.s_cols + col] = surface
