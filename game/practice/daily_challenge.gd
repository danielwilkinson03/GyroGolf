class_name DailyChallenge
extends RoundRules
## One hole a day: the course, hole, flag, wind and tee all follow from the date, so everyone playing
## the same version of the game gets the same challenge. Play it as often as you like; your best counts.

## How much of the year is wet. Rain makes for a different challenge, but nobody wants it every day.
const RAIN_CHANCE := 0.15


func saves() -> bool:
	return false


## Everyone plays the middle tee, whatever they play in a round.
func start(p_course: CourseData, p_players: Array[PlayerInfo], p_config: RoundConfig) -> void:
	var same: Array[PlayerInfo] = []
	for p in p_players:
		var copy: PlayerInfo = PlayerInfo.new().from_dict(p.to_dict())
		copy.tee_index = 1
		same.append(copy)
	super(p_course, same, p_config)


## Today's date where the player is.
static func today() -> String:
	return Time.get_date_string_from_system()


static func is_day(day: String) -> bool:
	return day.length() == 10 and Time.get_datetime_string_from_unix_time(Time.get_unix_time_from_datetime_string(day)).left(10) == day


## Picks from the courses that come with the game: everyone has those, and an own import may differ.
static func course_id(day: String) -> String:
	var ids := Array(DirAccess.get_files_at(CourseLibrary.BUILTIN)).filter(func(f: String) -> bool: return f.get_extension() == "course")
	return str(_pick(day, ids)).get_basename()


## Slow: call from a worker thread. The course with the day's flag in place and `holes` in `config`
## filled in, or null if it can't be read.
static func prepare(config: RoundConfig) -> CourseData:
	if not is_day(config.day):
		config.day = today()
	var course := CourseLibrary.read_file(CourseLibrary.BUILTIN.path_join(course_id(config.day) + ".course"))
	if not course:
		return null
	var number: int = _pick(config.day, course.holes.map(func(h: HoleData) -> int: return h.number))
	var hole := course.hole(number)
	hole.pin = FlagPicker.pick(course, hole, _number(config.day, "flag") & 0x7fffffff)
	config.course_id = course.id
	config.holes = PackedInt32Array([number])
	config.format = &"stroke"
	# The day brings its own, see weather(). This only keeps the game from asking for the real one.
	config.weather = &"calm"
	return course


static func weather(day: String) -> WeatherState:
	var rng := RandomNumberGenerator.new()
	rng.seed = _number(day, "weather")
	var w := WeatherState.new()
	# Mostly a breeze, now and then a real blow.
	w.wind_ms = snappedf(1.0 + 11.0 * pow(rng.randf(), 1.6), 0.1)
	w.gust_ms = snappedf(w.wind_ms * rng.randf_range(1.2, 1.6), 0.1)
	w.wind_from_deg = rng.randi_range(0, 359)
	w.temp_c = rng.randi_range(9, 29)
	w.firmness = snappedf(rng.randf_range(0.4, 0.8), 0.01)
	w.cloud = snappedf(rng.randf_range(0.0, 0.6), 0.01)
	if rng.randf() < RAIN_CHANCE:
		w.rain_mm_h = snappedf(rng.randf_range(0.5, 3.0), 0.1)
		w.cloud = 0.95
		w.humidity = 92.0
		w.firmness = 0.3
	return w


## Every choice gets a number from the day, and the highest wins. When a later version of the game adds
## a course, most days stay as they were.
static func _pick(day: String, choices: Array) -> Variant:
	var best: Variant = null
	var best_number := -1
	for c: Variant in choices:
		var n := _number(day, str(c))
		if n > best_number:
			best_number = n
			best = c
	return best


## The same on every phone and in every version, which hash() does not promise.
static func _number(day: String, what: String) -> int:
	return ("%s|%s" % [day, what]).md5_buffer().decode_u32(0)
