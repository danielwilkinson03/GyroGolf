class_name SwingRecord
extends Dto
## One swing that counted, as the coach remembers it.

const FULL := 0.99

var club: StringName = &"DR"
## What it is compared with: wood, iron, short (a chip or pitch) or putt.
var kind: StringName = &"iron"
var level: StringName = &"amateur"
## Which swing set-up it was measured with; 0 = none. Swings from different set-ups don't compare.
var calibration := 0
var power := 0.0
## The power that would have reached the hole, or 0 when nobody can say.
var target := 1.0
var face_deg := 0.0
var path_deg := 0.0
var tempo := 0.0
var strike := 1.0
var back_angle_deg := 0.0
## What this swing gives on a calm day from a level fairway, whatever the real shot met.
var carry_m := 0.0
var total_m := 0.0
## Ball speed compared with a perfect full swing.
var pace := 1.0


static func from_swing(swing: SwingResult, turn: TurnInfo, player: PlayerInfo, p_calibration: int) -> SwingRecord:
	var r := SwingRecord.new()
	r.club = turn.setup.club_id
	r.kind = kind_of(r.club, turn.target_power)
	r.level = player.level
	r.calibration = p_calibration
	r.target = turn.target_power
	# On pro the caddie leaves the slope out, so a good uphill putt would look too strong.
	if r.kind == &"putt" and player.difficulty == &"pro":
		r.target = 0.0
	for key: String in ["power", "face_deg", "path_deg", "tempo", "strike", "back_angle_deg"]:
		r.set(key, swing.get(key))
	return r


static func kind_of(p_club: StringName, p_target: float) -> StringName:
	if Clubs.is_putter(p_club):
		return &"putt"
	if p_target < 0.5:
		return &"short"
	return &"wood" if p_club == &"DR" or (str(p_club).ends_with("W") and str(p_club)[0].is_valid_int()) else &"iron"


## Meant as a full swing and really made, so it says how far this club goes. Hitting an asked-for 90%
## exactly is not a weak full swing.
func is_full() -> bool:
	return kind in [&"wood", &"iron"] and target >= FULL and power > 0.6


## Fills in the distances. Slow: call from a worker thread.
func measure(swing: SwingResult, player: PlayerInfo) -> void:
	if kind == &"putt":
		return
	var setup := ShotSetup.new()
	setup.club_id = club
	var lie := Surface.TEE if club == &"DR" else Surface.FAIRWAY
	var perfect := SwingResult.new()
	perfect.power = 1.0
	var launch := BallPhysics.launch(swing, setup, lie, player)
	var shot := BallPhysics.simulate(_level_fairway(), Vector3(0, 0, 900), launch, 0.0, _calm_day(), Vector3.INF, 0, true)
	carry_m = shot.carry_m
	total_m = shot.total_m
	pace = launch.speed / BallPhysics.launch(perfect, setup, lie, player).speed


## How far from ideal, 0 = perfect: picks the best swing.
func error() -> float:
	var strength := power / target - 1.0 if target > 0.05 else 0.0
	if is_full():
		strength = minf(strength, 0.0)  # a full swing can't be too strong
	var narrow := 3.0 if kind == &"putt" else 1.0
	return absf(face_deg) * narrow / 5.0 + absf(path_deg) / 8.0 + (1.0 - strike) * 2.0 + absf(strength) / 0.15


func usable() -> bool:
	for v: float in [power, target, face_deg, path_deg, tempo, strike, back_angle_deg, carry_m, total_m, pace]:
		if not is_finite(v) or absf(v) > 1000.0:
			return false
	return club in Clubs.ORDER and kind in [&"wood", &"iron", &"short", &"putt"]


static func _level_fairway() -> CourseData:
	var c := CourseData.new()
	c.cols = 2
	c.rows = 2
	c.cell = 2000.0
	c.origin = Vector2(-1000, -1000)
	c.heights = PackedFloat32Array([0, 0, 0, 0])
	c.s_cols = 1
	c.s_rows = 1
	c.s_cell = 2000.0
	c.surfaces = PackedByteArray([Surface.FAIRWAY])
	return c


static func _calm_day() -> WeatherState:
	var w := WeatherState.new()
	w.wind_ms = 0.0
	w.gust_ms = 0.0
	return w
