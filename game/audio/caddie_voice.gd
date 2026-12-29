class_name CaddieVoice
extends RefCounted
## What the caddie says before a shot: how far, what to watch for, which club. It never tells more
## than the screen does, so on pro difficulty the wind and the slopes stay the player's own puzzle.
## When the commentator is off, the caddie also reacts to the shot.

const PATIENCE := 5.0
const WINDY := 4.5                     ## m/s worth mentioning
const STEEP := 0.035                   ## climb per metre worth mentioning on a full shot
const PUTT_STEEP := 0.012
## A tee shot shorter than this, in metres, earns no praise.
const PROPER_DRIVE := 110.0
const LIES := {
	Surface.BUNKER: &"lie_bunker", Surface.ROUGH: &"lie_rough", Surface.DEEP_ROUGH: &"lie_deep",
	Surface.WOODS: &"lie_trees", Surface.PATH: &"lie_path",
}

var units: StringName = &"yards"

var _booth: Booth
var _advised := ""                     ## the shot already talked about


func _init(booth: Booth) -> void:
	_booth = booth


func new_round() -> void:
	_advised = ""


## Called for every turn event. Speaks once for each shot, when its preview is in.
func turn(t: TurnInfo, weather: WeatherState, difficulty: StringName) -> void:
	if t.preview.is_empty():
		return
	var shot := "%s %d %d %s" % [t.player_id, t.hole, t.stroke, t.ball]
	if shot == _advised:
		return
	_advised = shot
	var lines := _putt(t, difficulty) if t.putting else _full_shot(t, weather, difficulty)
	_booth.say(Booth.CADDIE, lines, PATIENCE)


func _putt(t: TurnInfo, difficulty: StringName) -> Array[StringName]:
	if t.distance_m < 1.0:
		return [&"short_putt"]
	var out: Array[StringName] = []
	out.append(putt_length(t.distance_m))
	if difficulty == &"pro":
		return out
	var tips: Array[StringName] = []
	var climb := t.elevation_m / t.distance_m
	if absf(climb) > PUTT_STEEP:
		tips.append(&"putt_up" if climb > 0.0 else &"putt_down")
	var bend := _bend(t)
	if absf(bend) > maxf(0.06, t.distance_m * 0.012):
		tips.append(&"break_right" if bend > 0.0 else &"break_left")
	elif tips.is_empty():
		tips.append(&"straight")
	return out + tips


func _full_shot(t: TurnInfo, weather: WeatherState, difficulty: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var from_tee := t.stroke == 1
	# The most useful first, for players who don't wait to hear it all.
	out.append(length(t.distance_m))
	var call_line := StringName("call_%s" % t.suggested_club)
	out.append(call_line if _booth.has_fresh(Booth.CADDIE, call_line) else StringName("club_%s" % t.suggested_club))
	# One thing to think about, the most important first. More would be a lecture.
	var tips: Array[StringName] = []
	if LIES.has(t.lie):
		tips.append(LIES[t.lie])
	if difficulty != &"pro":
		if weather and weather.wind_ms >= WINDY:
			tips.append(_wind(t, weather))
		var climb := t.elevation_m / maxf(t.distance_m, 1.0)
		if absf(climb) > STEEP and absf(t.elevation_m) > 3.0:
			tips.append(&"uphill" if climb > 0.0 else &"downhill")
	if from_tee:
		tips.append(&"tee_short" if t.par == 3 else &"tee_long")
	for tip in tips:
		if _booth.has_fresh(Booth.CADDIE, tip):
			out.append(tip)
			break
	return out


## After the shot, when nobody else is there to say something.
func react(moment: Dictionary) -> void:
	var line := &""
	if moment.holed:
		line = &"ace" if moment.strokes == 1 else &"in_good" if moment.to_par < 0 else &"in_par" if moment.to_par == 0 else &"in_over"
	elif moment.penalty > 0 or (moment.shot and moment.end_surface in [Surface.WOODS, Surface.DEEP_ROUGH, Surface.BUNKER]):
		line = &"poor"
	elif moment.shot and not moment.putting and (moment.left_m < 8.0 or is_good_drive(moment)):
		line = &"good"
	if line != &"":
		_booth.say(Booth.CADDIE, [line], 2.5)


## Relative to the way to the pin, because that is where the shot has to go.
static func _wind(t: TurnInfo, weather: WeatherState) -> StringName:
	var from := rad_to_deg(angle_difference(deg_to_rad(Heading.between(t.ball, t.pin)), deg_to_rad(weather.wind_from_deg)))
	if absf(from) < 45.0:
		return &"wind_into"
	if absf(from) > 135.0:
		return &"wind_help"
	return &"wind_right" if from > 0.0 else &"wind_left"


## How far the predicted putt curves, in metres, + = to the right. Measured against the way it sets off.
static func _bend(t: TurnInfo) -> float:
	var end := t.preview[-1] - t.ball
	var right := Heading.to_dir(t.setup.aim_deg + 90.0)
	return end.dot(right)


static func is_good_drive(moment: Dictionary) -> bool:
	return moment.stroke == 1 and moment.par > 3 and moment.end_surface == Surface.FAIRWAY and moment.travelled_m > PROPER_DRIVE


## Recorded from 3 to 650. Any other distance is left unsaid.
func length(metres: float) -> StringName:
	var n := roundi(metres if units == &"metres" else metres * 1.0936133)
	if n > 250:
		n = roundi(n / 5.0) * 5
	return StringName("dist_%d" % n)


## Recorded up to 150 feet or 50 metres.
func putt_length(metres: float) -> StringName:
	if units == &"metres":
		return StringName("metres_%d" % (roundi(metres) if metres < 30.5 else roundi(metres / 5.0) * 5))
	var feet := roundi(metres * 3.28084)
	if feet > 30:
		feet = roundi(feet / 5.0) * 5
	return StringName("feet_%d" % feet)
