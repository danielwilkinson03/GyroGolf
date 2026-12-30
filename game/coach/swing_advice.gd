class_name SwingAdvice
## Looks for a steady habit in someone's recent swings and picks the one thing worth trying.
## One bad swing is luck; only a fault that most of the swings share is a pattern.

const LOOK_BACK := 12
const MIN_SWINGS := 8
## Share of swings that must lean the same way.
const MOST := 0.7

## How large the usual error must be to matter. The hands' path swings about twice as wide as a club
## head's, so it gets more room.
const FACE := 5.0
const PATH := 8.0
const CURVE := 7.0
const PUTT_FACE := 2.0
const PUTT_PACE := 0.15
## Shortest putts are taps with no real pace to judge.
const PUTT_MIN_TARGET := 0.2
## Backswing time over downswing time. About 2 is normal with a phone.
const HURRIED := 1.4
const SLOW := 3.2
const STRIKE_LOSS := 0.35
const POWER_SPREAD := 0.1


## Advice about full swings or putts, for swings made with the set-up `calibration` (0 = none): { state, count, needed, title, seen, tip }.
## state: too_few, set_up (no swing set-up yet), steady (no pattern) or fault.
static func look(all: Array[SwingRecord], putts: bool, left_handed: bool, calibration: int) -> Dictionary:
	var recent := all.filter(func(s: SwingRecord) -> bool: return s.kind == &"putt" if putts else s.is_full())
	if not putts:
		if calibration == 0:
			return _say(&"set_up", recent.size(), "Set up your swing first", "The game doesn't know your normal swing yet, so it can't tell a habit from the way you hold the phone.", "Make the three set-up swings. It takes about a minute.")
		# A new set-up moves what counts as straight, so older swings no longer say anything.
		recent = recent.filter(func(s: SwingRecord) -> bool: return s.calibration == calibration)
	recent = recent.slice(-LOOK_BACK)
	if recent.size() < MIN_SWINGS:
		var needed := MIN_SWINGS - recent.size()
		var what := "putt" if putts else "full swing"
		return _say(&"too_few", recent.size(), "%d more %s%s to go" % [needed, what, "" if needed == 1 else "s"], "A few swings can be luck. The coach waits until there is a pattern.", "", needed)
	var worst := {}
	for fault: Dictionary in (_putt_faults(recent) if putts else _full_faults(recent, left_handed)):
		if fault.size >= 1.0 and (worst.is_empty() or fault.size > worst.size):
			worst = fault
	if worst.is_empty():
		return _say(&"steady", recent.size(), "No steady fault", "Your last %d %s show no habit worth fixing." % [recent.size(), "putts" if putts else "full swings"], "Keep doing what you're doing.")
	return _say(&"fault", recent.size(), worst.title, worst.seen, worst.tip)


static func _say(state: StringName, count: int, title: String, seen: String, tip: String, needed := 0) -> Dictionary:
	return { state = state, count = count, needed = needed, title = title, seen = seen, tip = tip }


## Each: { size: 1.0 = just worth mentioning, title, seen, tip }.
static func _full_faults(swings: Array, left_handed: bool) -> Array[Dictionary]:
	var faults: Array[Dictionary] = []
	var right := "left" if left_handed else "right"
	var left := "right" if left_handed else "left"

	var face := _lean(swings, func(s: SwingRecord) -> float: return s.face_deg, FACE)
	if face.value > 0.0:
		faults.append(_fault(face, "Your club face is open", "The face was %d° open on average, in %s. The ball starts to the %s." % [roundi(face.value), _of(face), right], "Turn your lead hand a little further over the top of the grip before you swing."))
	else:
		faults.append(_fault(face, "Your club face is closed", "The face was %d° closed on average, in %s. The ball starts to the %s." % [roundi(-face.value), _of(face), left], "Loosen your grip a little, and let your chest turn through before your hands roll over."))

	var path := _lean(swings, func(s: SwingRecord) -> float: return s.path_deg, PATH)
	if path.value > 0.0:
		faults.append(_fault(path, "You swing too far out to the %s" % right, "The path was %d° out to the %s on average, in %s." % [roundi(path.value), right, _of(path)], "Turn your hips toward the target as you start down, so your arms don't get stuck behind you."))
	else:
		faults.append(_fault(path, "You swing across the ball", "The path came across to the %s by %d° on average, in %s." % [left, roundi(-path.value), _of(path)], "Start down by dropping your hands toward your back pocket, then swing out at the target."))

	# Only when the ball bends because face and path disagree, and neither alone is the bigger story.
	var curve := _lean(swings, func(s: SwingRecord) -> float: return s.face_deg - s.path_deg, CURVE)
	if curve.value > 0.0:
		faults.append(_fault(curve, "You slice the ball", "The face was open to the path in %s, which bends the ball to the %s." % [_of(curve), right], "Feel the back of your lead hand turn down toward the ground just as you reach the ball."))
	else:
		faults.append(_fault(curve, "You hook the ball", "The face was closed to the path in %s, which bends the ball to the %s." % [_of(curve), left], "Keep turning your body through the ball, so your hands don't roll over on their own."))

	faults.append_array(_tempo_faults(swings))

	var loss := _median(swings.map(func(s: SwingRecord) -> float: return 1.0 - s.strike))
	faults.append({ size = loss / STRIKE_LOSS, title = "You miss the middle of the club", seen = "Your hands came back to the ball at a different height from your normal swing.", tip = "Keep your head at the same height from start to finish." })

	var spread := _spread(swings.map(func(s: SwingRecord) -> float: return s.power))
	faults.append({ size = spread / POWER_SPREAD, title = "Your power changes a lot", seen = "From %d%% to %d%% in your last %d full swings, so your distances are hard to trust." % [_percent(swings, false), _percent(swings, true), swings.size()], tip = "Swing at a pace you could repeat ten times in a row, and pick a longer club if you need more." })
	return faults


static func _putt_faults(swings: Array) -> Array[Dictionary]:
	var faults: Array[Dictionary] = []
	var face := _lean(swings, func(s: SwingRecord) -> float: return s.face_deg, PUTT_FACE)
	var side := "open" if face.value > 0.0 else "closed"
	faults.append(_fault(face, "Your putter face is %s" % side, "The face was %.1f° %s on average, in %s." % [absf(face.value), side, _of(face)], "Rock your shoulders and keep your wrists still, so the face stays square through the ball."))

	var judged := swings.filter(func(s: SwingRecord) -> bool: return s.target >= PUTT_MIN_TARGET)
	if judged.size() >= MIN_SWINGS / 2:
		var pace := _lean(judged, func(s: SwingRecord) -> float: return s.power / s.target - 1.0, PUTT_PACE)
		if pace.value < 0.0:
			faults.append(_fault(pace, "You leave putts short", "Your stroke was %d%% too soft on average, in %s." % [roundi(-pace.value * 100.0), _of(pace)], "Pick a spot just past the hole and putt to that."))
		else:
			faults.append(_fault(pace, "You hit putts too hard", "Your stroke was %d%% too strong on average, in %s." % [roundi(pace.value * 100.0), _of(pace)], "Take the putter back a shorter way, and keep the same smooth rhythm."))
	return faults


static func _tempo_faults(swings: Array) -> Array[Dictionary]:
	var tempo := _median(swings.map(func(s: SwingRecord) -> float: return s.tempo))
	var seen := "Your backswing took %.1f times as long as your downswing. About 2 is usual here." % tempo
	return [
		{ size = 1.0 + (HURRIED - tempo) / 0.3, title = "You rush your backswing", seen = seen, tip = "Say \"one\" going back, and \"two\" as you come through." },
		{ size = 1.0 + (tempo - SLOW) / 1.0, title = "Your backswing is very slow", seen = seen, tip = "Go back in one smooth move, without stopping on the way." },
	]


static func _fault(lean: Dictionary, title: String, seen: String, tip: String) -> Dictionary:
	return { size = lean.size, title = title, seen = seen, tip = tip }


## The usual error and how many swings share it. size is 0 unless most of them do.
static func _lean(swings: Array, read: Callable, limit: float) -> Dictionary:
	var values := swings.map(read)
	var usual := _median(values)
	var same := values.filter(func(v: float) -> bool: return v * signf(usual) > limit * 0.4).size()
	return { value = usual, same = same, count = values.size(), size = absf(usual) / limit if same >= values.size() * MOST else 0.0 }


static func _of(lean: Dictionary) -> String:
	return "%d of your last %d swings" % [lean.same, lean.count]


static func _percent(swings: Array, most: bool) -> int:
	var powers := swings.map(func(s: SwingRecord) -> float: return s.power)
	return roundi((powers.max() if most else powers.min()) * 100.0)


static func _median(values: Array) -> float:
	values = values.duplicate()
	values.sort()
	var middle := values.size() / 2
	return values[middle] if values.size() % 2 else (values[middle - 1] + values[middle]) / 2.0


## Standard deviation, without the two most extreme swings: one duff is not a habit.
static func _spread(values: Array) -> float:
	values = values.duplicate()
	values.sort()
	values = values.slice(1, -1)
	var mean := SwingBook._mean(values)
	return sqrt(SwingBook._mean(values.map(func(v: float) -> float: return (v - mean) * (v - mean))))
