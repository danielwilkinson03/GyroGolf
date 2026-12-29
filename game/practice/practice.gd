class_name Practice
## Things to play other than a round. RoundConfig.mode says which; each has its own rules class, and
## Game runs them all the same way. STUB: group 2.

const ROUND := &"round"


## The rules for a mode. Rules for a new mode extend RoundRules and override what differs.
static func rules_for(config: RoundConfig) -> RoundRules:
	return RangeRules.new() if config.mode == &"range" else RoundRules.new()


## Awaitable. The course for this mode, or null. A daily challenge needs the bundled file, and a
## driving range is made here.
static func load_course(library: CourseLibrary, config: RoundConfig) -> CourseData:
	return await library.load_course(config.course_id)


## The weather for this mode; `fetched` is what a round there would get.
static func weather_for(_config: RoundConfig, fetched: WeatherState) -> WeatherState:
	return fetched


## Screen for `scorecard` and `round_over` when the usual card doesn't fit, otherwise null.
static func result_sheet(_config: RoundConfig, _event: StringName) -> UiScreen:
	return null
