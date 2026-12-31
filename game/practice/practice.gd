class_name Practice
## Things to play other than a round. RoundConfig.mode says which; each has its own rules class, and
## Game runs them all the same way.

const ROUND := &"round"
## Only these work with other phones; the rest are for whoever holds this one.
const CONTESTS: Array[StringName] = [&"closest", &"longest"]
## Where the same shot is played again and again, with no score and no end.
const GROUNDS: Array[StringName] = [&"range", &"green"]


## The rules for a mode. Rules for a new mode extend RoundRules and override what differs.
static func rules_for(config: RoundConfig) -> RoundRules:
	if config.mode in GROUNDS:
		return PracticeRules.new()
	if config.mode in CONTESTS:
		return ContestRules.new()
	return DailyChallenge.new() if config.mode == &"daily" else RoundRules.new()


## Awaitable. The course for this mode, or null. May fill in what the mode decides in `config`.
static func load_course(library: CourseLibrary, config: RoundConfig) -> CourseData:
	var make := Callable()
	if config.mode in GROUNDS:
		config.course_id = PracticeGround.ID
		make = PracticeGround.build
	elif config.mode == &"daily":
		make = DailyChallenge.prepare.bind(config)
	if not make.is_valid():
		return await library.load_course(config.course_id)
	var out := [null]
	var work := BackgroundWork.new()
	library.add_child(work)
	await work.run(func() -> void: out[0] = make.call())
	work.queue_free()
	return out[0]


## The weather for this mode; `fetched` is what a round there would get.
static func weather_for(config: RoundConfig, fetched: WeatherState) -> WeatherState:
	return DailyChallenge.weather(config.day) if config.mode == &"daily" else fetched


## Screen for `scorecard` and `round_over` when the usual card doesn't fit, otherwise null.
static func result_sheet(config: RoundConfig, event: StringName) -> UiScreen:
	return ContestBoard.new(event) if config.mode in CONTESTS or config.mode == &"daily" else null
