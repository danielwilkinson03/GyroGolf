class_name Rivals
extends Node
## The computer golfers' side of the app: plays their turns, runs the tournament or season a round
## belongs to, and remembers both. App passes it the player's commands and every new Game.

## For the screens: `rivals` (what season_view() and the single tournament look like now) and
## `leaderboard`. App hands both to GameUi.
signal event(name: StringName, data: Dictionary)
## Asks App to start a round.
signal command(name: StringName, args: Dictionary)

const VERSION := 1

var path := "user://rivals.dat"
## Reads a course by id, awaitable: CourseLibrary.load_course.
var load_course: Callable
var season: Season
var single: Tournament
var rng := RandomNumberGenerator.new()

var _driver: RivalDriver
var _strokes := PackedInt32Array()


func _ready() -> void:
	rng.randomize()
	_load()


## Call before the game starts or resumes. `levels`: player id -> level of each computer golfer.
## `event_id` is RoundConfig.event.
func watch(game: Game, levels: Dictionary, event_id: String) -> void:
	if _driver:
		_driver.queue_free()
	_driver = RivalDriver.new(game, levels)
	add_child(_driver)
	var t := _find(event_id)
	if t:
		_strokes.clear()
		game.event.connect(func(name: StringName, data: Dictionary) -> void: _on_game(t, event_id, name, data))


## What the player asked for. False if it isn't about computer golfers.
func handle(name: StringName, args: Dictionary) -> bool:
	match name:
		&"show_rivals":
			_show()
		&"new_season":
			season = Season.create(_pick(args.get("scope"), RealEvents.SCOPES.keys(), &"big"), _level(args), _rounds(args), _holes(args), rng)
			_changed()
		&"end_season":
			season = null
			_changed()
		&"new_tournament":
			await _new_tournament(args)
		&"end_tournament":
			single = null
			_changed()
		&"play_event":
			_play(args.get("season") == true)
		&"skip_event":
			_skip()
		&"withdraw":
			_withdraw(args.get("season") == true)
		_:
			return false
	return true


func _new_tournament(args: Dictionary) -> void:
	var about := RealEvents.find(str(args.get("key", "")))
	if about.is_empty():
		about = { key = "", name = str(args.get("name", "Tournament")).left(60), course_id = str(args.get("course_id", "")), field = 120, cut = 65 }
	var holes := FieldScores.holes_by_id(about.course_id)
	if holes.is_empty():
		var course: CourseData = await load_course.call(about.course_id)
		if not course:
			event.emit(&"notice", { text = "That course could not be opened. Try importing it again." })
			return
		holes = FieldScores.holes_of(course)
	single = Tournament.create(about, _level(args), _rounds(args), _holes(args), holes, Season.make_ratings(about.field, rng))
	_changed()


func _play(in_season: bool) -> void:
	if in_season and season and not season.tournament and season.qualified():
		season.begin_event(FieldScores.holes_by_id(season.current().course_id), true)
		_changed()
	var t := _tournament(in_season)
	if not t or t.state == Tournament.State.DONE:
		return
	# A play-off replays one hole; everything else about the round is the tournament's own.
	command.emit(&"start_round", { players = [], config = {
		course_id = t.course_id, holes = t.next_holes(), format = &"stroke", weather = &"live", event = _event_id(t, in_season) } })


## Leaves the next event of the season to the others.
func _skip() -> void:
	if season and not season.is_over() and not season.tournament:
		season.skip_event(FieldScores.holes_by_id(season.current().course_id), rng)
		_changed()


func _withdraw(in_season: bool) -> void:
	var t := _tournament(in_season)
	if t and t.state != Tournament.State.DONE:
		t.play_out(rng)
		_settle(t, in_season)


func _on_game(t: Tournament, event_id: String, name: StringName, data: Dictionary) -> void:
	# The player may have withdrawn or started a new season meanwhile.
	if _find(event_id) != t:
		return
	match name:
		&"hole":
			t.begin_round(WeatherState.new().from_dict(data.weather).wind_ms, rng)
			_save()
		&"scorecard":
			_strokes = _read_card(t, data)
			if not data.finished and t.state == Tournament.State.PLAYING:
				event.emit(&"leaderboard", board(t, _strokes))
		&"round_over":
			_strokes = _read_card(t, data)
			if _strokes.size() == t.next_holes().size():
				t.finish_round(_strokes, rng)
				_settle(t, event_id.begins_with("season"))


static func _read_card(t: Tournament, card: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	for n in t.next_holes():
		if card.rows[0].scores.has(n):
			out.append(card.rows[0].scores[n])
	return out


## Shows the board after a round, and closes the event if that was the last one.
func _settle(t: Tournament, in_season: bool) -> void:
	event.emit(&"leaderboard", board(t))
	if in_season and t.state == Tournament.State.DONE:
		season.finish_event()
	_changed()


## {title, length: holes in a round, summary, round, rounds, cut, playing, done, season, rows}; see Tournament.leaderboard().
## `cut`: the last place that plays on, while that is still open; 0 = no cut to come.
func board(t: Tournament, mine := PackedInt32Array()) -> Dictionary:
	return {
		length = t.round_holes[mini(t.round_index, t.rounds - 1)].size(), title = t.name, summary = "" if mine.size() else t.summary(), round = mini(t.round_index + 1, t.rounds), rounds = t.rounds, playing = mine.size() > 0,
		cut = t.cut if t.round_index < t.cut_round() else 0, done = t.state == Tournament.State.DONE, playoff = t.state == Tournament.State.PLAYOFF,
		season = season != null and season.tournament == t, rows = t.leaderboard(mine),
	}


func _show() -> void:
	event.emit(&"rivals", { season = _season_view(), single = board(single) if single else {} })


func _season_view() -> Dictionary:
	if not season:
		return {}
	var events := season.events()
	for i in events.size():
		events[i].dates = RealEvents.dates(events[i])
		events[i].on_now = RealEvents.is_on(events[i], Time.get_date_string_from_system())
		if i < season.results.size():
			var r: Dictionary = season.results[i].duplicate()
			r.winner_name = "You" if r.winner == Tournament.YOU else GolferNames.of(r.winner)
			events[i].result = r
	return {
		year = season.year, level = season.level, rounds = season.rounds, holes = season.holes_a_round, index = season.index, events = events,
		standings = season.standings(), over = season.is_over(), qualified = season.qualified(), champion = season.champion,
		board = board(season.tournament) if season.tournament else {},
	}


func _tournament(in_season: bool) -> Tournament:
	return (season.tournament if season else null) if in_season else single


## Says which round of which tournament a saved round belongs to.
static func _event_id(t: Tournament, in_season: bool) -> String:
	return "%s:%d:%d" % ["season" if in_season else "single", t.serial, t.round_index]


## Null for an ordinary round, or one that no longer counts.
func _find(event_id: String) -> Tournament:
	for in_season: bool in [true, false]:
		var t := _tournament(in_season)
		if t and t.state != Tournament.State.DONE and event_id == _event_id(t, in_season):
			return t
	return null


static func _pick(value: Variant, allowed: Array, usual: Variant) -> Variant:
	return value if value in allowed else usual


static func _level(args: Dictionary) -> StringName:
	return _pick(args.get("level"), RivalGolfer.LEVELS.keys(), &"tour")


static func _rounds(args: Dictionary) -> int:
	return _pick(args.get("rounds"), [1, 2, 4], 2)


static func _holes(args: Dictionary) -> int:
	return _pick(args.get("holes"), [3, 9, 18], 9)


func _changed() -> void:
	_save()
	_show()


func _save() -> void:
	# Write beside it, then swap, so a crash can't leave half a file.
	var f := FileAccess.open(path + ".new", FileAccess.WRITE)
	if not f:
		return
	var ok := f.store_var({ version = VERSION, season = season.to_dict() if season else {}, single = single.to_dict() if single else {} }) and f.get_error() == OK
	f.close()
	if ok:
		DirAccess.rename_absolute(path + ".new", path)
	else:
		DirAccess.remove_absolute(path + ".new")


func _load() -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	var saved: Variant = f.get_var() if f else null
	if not saved is Dictionary or saved.get("version") != VERSION:
		return
	if saved.get("season") is Dictionary:
		season = Season.from_dict(saved.season)
	if saved.get("single") is Dictionary:
		single = Tournament.from_dict(saved.single)
