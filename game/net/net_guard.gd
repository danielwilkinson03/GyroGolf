class_name NetGuard
## Checks everything that arrives from another phone before the game sees it. Anything odd is refused,
## so a broken or hostile phone can't crash or freeze this one.

const MAX_COURSE := 32 * 1024 * 1024        ## packed, on the wire
const MAX_COURSE_UNPACKED := 96 * 1024 * 1024
const NAME_LENGTH := 16
const MAX_TEXT := 2000

## What a guest may ask for. Everything else is the host's own business.
const COMMANDS: Array[StringName] = [&"aim", &"club", &"shape", &"swing_state", &"swing", &"drop", &"pick_up", &"mulligan"]
const SWING_STATES: Array[StringName] = [&"idle", &"arming", &"address", &"back", &"down", &"missed"]

## Every event Game sends, with the fields that must be there. Add new Game events here: guests ignore
## the ones that aren't listed.
const EVENTS := {
	&"round": { course_id = TYPE_STRING, course_name = TYPE_STRING, config = TYPE_DICTIONARY, weather = TYPE_DICTIONARY, players = TYPE_ARRAY },
	&"hole": { hole = TYPE_DICTIONARY, index = TYPE_INT, count = TYPE_INT },
	&"turn": { player_id = TYPE_STRING, ball = TYPE_VECTOR3, pin = TYPE_VECTOR3, lie = TYPE_INT, setup = TYPE_DICTIONARY, balls = TYPE_DICTIONARY, preview = TYPE_PACKED_VECTOR3_ARRAY },
	&"swing_state": { player_id = TYPE_STRING, state = TYPE_STRING_NAME },
	&"practice": { player_id = TYPE_STRING, club_id = TYPE_STRING_NAME, aim_deg = TYPE_FLOAT, swing = TYPE_DICTIONARY, shot = TYPE_DICTIONARY },
	&"shot": { player_id = TYPE_STRING, club_id = TYPE_STRING_NAME, aim_deg = TYPE_FLOAT, swing = TYPE_DICTIONARY, shot = TYPE_DICTIONARY },
	&"outcome": { player_id = TYPE_STRING, strokes = TYPE_INT, penalty = TYPE_INT, message = TYPE_STRING, done = TYPE_BOOL },
	&"scorecard": { holes = TYPE_ARRAY, rows = TYPE_ARRAY },
	&"round_over": { holes = TYPE_ARRAY, rows = TYPE_ARRAY },
}


## A guest's command with only known, sensible values left, or null to ignore it.
static func command(name: StringName, args: Dictionary) -> Variant:
	match name:
		&"aim":
			for key: String in ["deg", "delta"]:
				if _number(args.get(key)):
					return { key: float(args[key]) }
		&"club":
			if _text(args.get("id")) and StringName(args.id) in Clubs.ORDER:
				return { id = StringName(args.id) }
		&"shape":
			if _text(args.get("key")) and _number(args.get("value")):
				return { key = str(args.key), value = clampf(args.value, -1.0, 1.0) }
		&"swing_state":
			if _text(args.get("state")) and StringName(args.state) in SWING_STATES:
				return { state = StringName(args.state) }
		&"swing":
			if args.get("swing") is Dictionary and _sane(args.swing):
				var s: SwingResult = SwingResult.new().from_dict(args.swing)
				# Wider than any real swing, but small enough that the ball flight stays cheap to compute.
				s.power = clampf(s.power, 0.0, 2.0)
				s.omega = clampf(s.omega, 0.0, 15.0 if s.putt else 60.0)
				s.face_deg = clampf(s.face_deg, -90.0, 90.0)
				s.path_deg = clampf(s.path_deg, -90.0, 90.0)
				s.tempo = clampf(s.tempo, 0.0, 50.0)
				s.strike = clampf(s.strike, 0.0, 1.0)
				s.back_angle_deg = clampf(s.back_angle_deg, -720.0, 720.0)
				return { swing = s.to_dict(), practice = args.get("practice") is bool and args.practice }
		&"drop", &"pick_up", &"mulligan":
			return {}
	return null


## An event from the host with its contract types cleaned up, or {} if it can't be shown safely.
static func event(name: StringName, data: Dictionary) -> Dictionary:
	if not EVENTS.has(name) or not _sane(data):
		return {}
	for key: String in EVENTS[name]:
		if typeof(data.get(key)) != EVENTS[name][key]:
			return {}
	if data.has("lie") and not _surface(data.lie):
		return {}
	var out := data.duplicate()
	var ok := true
	match name:
		&"round":
			ok = data.players.all(func(p: Variant) -> bool: return p is Dictionary and p.get("id") is String)
			if ok:
				out.players = data.players.map(func(p: Dictionary) -> Dictionary: return player(p, p.id).to_dict())
				out.config = RoundConfig.new().from_dict(data.config).to_dict()
				out.weather = WeatherState.new().from_dict(data.weather).to_dict()
		&"hole":
			var h: HoleData = HoleData.new().from_dict(data.hole)
			ok = not h.tees.is_empty() and h.line.size() >= 2 and data.get("weather", {}) is Dictionary
			out.hole = h.to_dict()
			if ok and data.has("weather"):
				out.weather = WeatherState.new().from_dict(data.weather).to_dict()
		&"turn":
			var t: TurnInfo = TurnInfo.new().from_dict(data)
			ok = t.setup.club_id in Clubs.ORDER and t.suggested_club in Clubs.ORDER and t.balls.values().all(func(b: Variant) -> bool: return b is Vector3) \
				and t.marks.values().all(_numbers)
			out.merge(t.to_dict(), true)
		&"shot", &"practice":
			var s: ShotResult = ShotResult.new().from_dict(data.shot)
			ok = data.club_id in Clubs.ORDER and not s.points.is_empty() and s.points.size() == s.times.size() \
				and s.hit_times.size() == s.hit_kinds.size() and _surface(s.end_surface)
			out.shot = s.to_dict()
			out.swing = SwingResult.new().from_dict(data.swing).to_dict()
		&"outcome":
			ok = ["mark_m", "best_m", "side_m"].all(func(key: String) -> bool: return _number(data.get(key, 0.0))) \
				and data.get("tries", 0) is int and data.get("holed", 0) is int and data.get("new_best", false) is bool and data.get("picked_up", false) is bool
		&"scorecard", &"round_over":
			ok = not data.holes.is_empty() and not data.rows.is_empty() and data.get("summary") is String and data.holes.all(func(h: Variant) -> bool: return h is Dictionary and h.get("number") is int and h.get("par") is int) \
				and data.rows.all(func(r: Variant) -> bool: return r is Dictionary and r.get("id") is String and r.get("name") is String \
					and r.get("scores") is Dictionary and r.get("total") is int and r.get("to_par") is int \
					and r.get("color") is Color and _numbers(r.get("marks", [])) and _number(r.get("best_m", 0.0)) and r.get("picked_up", []) is Array \
					and r.get("members", []) is Array and r.get("members", []).all(func(m: Variant) -> bool: return m is Dictionary \
						and m.get("name") is String and m.get("scores") is Dictionary and m.get("picked_up") is Array))
	return out if ok else {}


## A player as described by another phone, made safe to show and to play with.
static func player(d: Dictionary, id: String) -> PlayerInfo:
	var p := PlayerInfo.new()
	if _sane(d):
		p.from_dict(d)
	p.id = id
	p.name = text(p.name, NAME_LENGTH)
	if p.name == "":
		p.name = "Player"
	p.color = Color(p.color.clamp(), 1.0)
	if not p.level in [&"pro", &"amateur", &"junior"]:
		p.level = &"amateur"
	if not p.difficulty in [&"easy", &"normal", &"pro"]:
		p.difficulty = &"normal"
	p.tee_index = clampi(p.tee_index, 0, 2)
	# Computer golfers only play where the round runs.
	p.rival = &""
	p.bag = Clubs.tidy_bag(p.bag)
	p.club_power = ClubDistances.tidy(p.club_power)
	for key: String in p.look.to_dict():
		if p.look.get(key) is Color:
			p.look.set(key, Color(p.look.get(key).clamp(), 1.0))
	return p


## One short line without control or text-direction characters.
static func text(value: String, length: int) -> String:
	var out := ""
	for c in value.left(length * 4):
		var u := c.unicode_at(0)
		if u >= 32 and not (u >= 127 and u < 160) and not (u >= 0x200B and u <= 0x200F) and not (u >= 0x2028 and u <= 0x202E) and not (u >= 0x2066 and u <= 0x2069):
			out += c
	return out.strip_edges().left(length).strip_edges()


## Slow for a big course: call from a worker thread. {size, bytes}
static func pack_course(course: CourseData) -> Dictionary:
	var raw := var_to_bytes(course.to_dict())
	return { size = raw.size(), bytes = raw.compress(FileAccess.COMPRESSION_ZSTD) }


## Slow: call from a worker thread. Null if the course is damaged.
static func unpack_course(size: int, bytes: PackedByteArray) -> CourseData:
	if size <= 0 or size > MAX_COURSE_UNPACKED or bytes.is_empty():
		return null
	var raw := bytes.decompress(size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != size:
		return null
	var d: Variant = bytes_to_var(raw)
	if not (d is Dictionary and d.get("holes") is Array and d.holes.size() <= 72 and _sane(d)):
		return null
	var course := CourseData.from_dict(d)
	if not course:
		return null
	var kinds := course.surfaces.duplicate()
	kinds.sort()
	if not _surface(kinds[-1]):
		return null
	for a in course.areas:
		if not _surface(a.surface) or a.rings.is_empty():
			return null
	return course


static func _surface(v: Variant) -> bool:
	return v is int and v >= 0 and v < Surface.COUNT


static func _number(v: Variant) -> bool:
	return v is int or (v is float and is_finite(v))


static func _numbers(v: Variant) -> bool:
	return v is Array and v.all(_number)


static func _text(v: Variant) -> bool:
	return (v is String or v is StringName) and str(v).length() <= 32


## Only plain values, no endless nesting, and every number finite.
static func _sane(v: Variant, depth := 0) -> bool:
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY:
			return true
		TYPE_STRING, TYPE_STRING_NAME:
			return str(v).length() <= MAX_TEXT
		TYPE_FLOAT:
			return is_finite(v)
		TYPE_VECTOR2, TYPE_VECTOR3:
			return v.is_finite()
		TYPE_VECTOR2I, TYPE_VECTOR3I:
			return true
		TYPE_COLOR:
			return is_finite(v.r + v.g + v.b + v.a)
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY:
			for f: float in v:
				if not is_finite(f):
					return false
			return true
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY:
			for p: Variant in v:
				if not p.is_finite():
					return false
			return true
		TYPE_PACKED_STRING_ARRAY:
			for s: String in v:
				if s.length() > MAX_TEXT:
					return false
			return true
		TYPE_ARRAY:
			if depth > 8:
				return false
			for e: Variant in v:
				if not _sane(e, depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			if depth > 8:
				return false
			for k: Variant in v:
				if not (k is String or k is StringName or k is int) or not _sane(v[k], depth + 1):
					return false
			return true
	return false
