class_name Commentary
extends RefCounted
## What the commentator says, in the manner of a golf broadcast: the hole, the ball in the air, where
## it ends, the score. Speaks after the shot, never during a swing, and not about everything.

const AIR_AT := 1.3                    ## seconds after the strike
const AIR_LASTS := 2.0                 ## flight a remark needs before the ball is down
const BIG_DRIVE := 260.0               ## metres
const LONG_PUTT := 6.0                 ## metres
const TROUBLE: Array[int] = [Surface.WOODS, Surface.DEEP_ROUGH, Surface.BUNKER]

var _booth: Booth
var _air: Array[StringName] = []       ## what to say about the shot in the air
var _to_par := 0                       ## last round score announced


func _init(booth: Booth) -> void:
	_booth = booth


func new_round(weather: WeatherState) -> void:
	_to_par = 0
	_booth.say(Booth.TV, [&"welcome", _sky(weather)], 6.0)


func hole(number: int, par: int, index: int, count: int) -> void:
	var lines: Array[StringName] = []
	if index > 0 and index == count - 1:
		lines.append(&"last_hole")
	elif index == 9 and count == 18:
		lines.append(&"halfway")
	var name := StringName("hole_%d_%d" % [number, par])
	lines.append(name if VoiceLines.TAKES.has(StringName("tv_" + name)) else StringName("par_%d" % par))
	_booth.say(Booth.TV, lines, 9.0)


func strike(turn: TurnInfo, shot: ShotResult, aim_deg: float, strike_quality: float) -> void:
	_air.clear()
	if turn.putting or shot.landing_t < AIR_AT + AIR_LASTS:
		return
	var line := _in_the_air(turn, shot, aim_deg, strike_quality)
	if line != &"":
		_air.append(line)


## Called every frame while a shot is drawn.
func shot_time(t: float) -> void:
	if t < AIR_AT or _air.is_empty():
		return
	# A skip jumps past the flight, and then it is too late for this.
	if t < AIR_AT + AIR_LASTS:
		_booth.say(Booth.TV, _air, 0.5)
	_air = []


## The ball is at rest. `moment` is described in GameAudio._moment().
func result(moment: Dictionary) -> void:
	_air.clear()
	if moment.holed:
		_booth.say(Booth.TV, _score(moment), 3.0)
	else:
		_booth.say(Booth.TV, [_place(moment)], 3.0)


func scorecard(card: Dictionary) -> void:
	if card.get("finished", false):
		return
	var rows: Array = card.get("rows", [])
	if rows.size() == 1 and card.get("format") == &"stroke":
		var to_par: int = rows[0].get("to_par", 0)
		if to_par != _to_par:
			_to_par = to_par
			_booth.say(Booth.TV, [StringName("to_par_m%d" % -to_par if to_par < 0 else "to_par_%d" % to_par)], 6.0)
	elif rows.size() > 1 and card.get("leader", "") == "":
		_booth.say(Booth.TV, [&"level"], 6.0)


func round_over(card: Dictionary) -> void:
	var rows: Array = card.get("rows", [])
	var line := &"over"
	if rows.size() > 1:
		line = &"over_tied" if card.get("leader", "") == "" else &"over_winner"
	elif rows.size() == 1 and rows[0].get("to_par", 1) <= 0:
		line = &"over_good"
	_booth.say(Booth.TV, [line], 6.0)


static func _sky(w: WeatherState) -> StringName:
	if w.thunder:
		return &"sky_storm"
	if w.rain_mm_h > 0.3 and not w.snow:
		return &"sky_rain"
	if w.wind_ms > 8.0:
		return &"sky_wind"
	if w.sun_elevation_deg < -4.0:
		return &"sky_night"
	if w.temp_c < 6.0:
		return &"sky_cold"
	return &"sky_fine" if w.wind_ms < 4.0 and w.fog < 0.3 and w.cloud < 0.7 else &""


static func _in_the_air(turn: TurnInfo, shot: ShotResult, aim_deg: float, strike_quality: float) -> StringName:
	if shot.outcome == ShotResult.WATER or shot.outcome == ShotResult.OUT:
		return &"air_trouble"
	if shot.outcome == ShotResult.HOLED or (turn.distance_m > 60.0 and Heading.dist(shot.end, turn.pin) < 6.0):
		return &"air_flag"
	if strike_quality < 0.5:
		return &"air_mishit"
	var off := (shot.landing - turn.ball).dot(Heading.to_dir(aim_deg + 90.0))
	if absf(off) > maxf(14.0, shot.carry_m * 0.09):
		return &"air_right" if off > 0.0 else &"air_left"
	if turn.stroke == 1 and turn.par > 3 and shot.end_surface == Surface.FAIRWAY and shot.total_m > CaddieVoice.PROPER_DRIVE:
		return &"air_drive"
	return &""


static func _score(m: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	if m.strokes == 1:
		return [&"ace"]
	if m.putting and m.from_m > LONG_PUTT:
		out.append(&"long_putt")
	elif not m.putting:
		out.append(&"holed_out")
	if m.to_par <= -3:
		out.append(&"albatross")
	else:
		out.append({ -2: &"eagle", -1: &"birdie", 0: &"par", 1: &"bogey", 2: &"double" }.get(m.to_par, &"worse"))
	return out


static func _place(m: Dictionary) -> StringName:
	if not m.shot:
		return &"picked_up" if m.picked_up else &"drop"
	if m.outcome == ShotResult.WATER:
		return &"water"
	if m.outcome == ShotResult.OUT:
		return &"out"
	if m.gimme:
		return &"gimme"
	if m.picked_up:
		return &"picked_up"
	if m.putting:
		if m.left_m < 0.7:
			return &"putt_near"
		if m.left_m > 1.5:
			return &"putt_past" if m.travelled_m > m.from_m else &"putt_short"
		return &""
	match int(m.end_surface):
		Surface.GREEN:
			if m.from_m < 45.0:
				return &"chip_close" if m.left_m < 2.5 else &"sand_out" if m.lie == Surface.BUNKER else &""
			return &"stiff" if m.left_m < 1.5 else &"close" if m.left_m < 5.0 else &"green"
		Surface.FAIRWAY:
			if CaddieVoice.is_good_drive(m):
				return &"big_drive" if m.travelled_m > BIG_DRIVE else &"fairway"
			return &"advance" if m.stroke > 1 and m.travelled_m > 60.0 else &""
		Surface.FRINGE:
			return &"fringe"
		Surface.BUNKER:
			return &"bunker"
		Surface.ROUGH:
			return &"rough" if m.lie != Surface.ROUGH else &""
		Surface.DEEP_ROUGH:
			return &"deep"
		Surface.WOODS:
			return &"trees"
		Surface.PATH:
			return &"path"
	return &""
