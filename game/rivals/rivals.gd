class_name Rivals
extends Companion
## The computer golfers' side of the app: plays their turns, runs the tournament or season a round
## belongs to, and remembers both. Its screens call ask() and get `rivals` back; `leaderboard` goes
## out after each hole of a tournament round.

const VERSION := 1

var piece := "season"                  ## what Store calls the save
var season: Season
var single: Tournament
var rng := RandomNumberGenerator.new()

var round_path := App.ROUND_PATH

## Its own, only to look at the holes of a course before a tournament starts.
var _library := CourseLibrary.new()
var _driver: RivalDriver
var _starting := false
var _event_id := ""                    ## RoundConfig.event of the round being played


func _ready() -> void:
	rng.randomize()
	add_child(_library)
	_load()
	_drop_orphan_round()


func game_started(game: Game) -> void:
	if _driver:
		_driver.queue_free()
	_driver = RivalDriver.new(game)
	add_child(_driver)
	_starting = true


func handle_event(name: StringName, data: Dictionary) -> void:
	if name == &"round":
		# Only a round this phone runs can count: `round` also arrives from another host.
		_event_id = str(data.config.event) if _starting else ""
		_starting = false
	var t := _find(_event_id)
	if t:
		_follow(t, name, data)


## What the player asks for on the screens here.
func ask(name: StringName, args := {}) -> void:
	match name:
		&"show":
			_show()
		&"new_season":
			season = Season.create(_pick(args.get("scope"), RealEvents.SCOPES.keys(), &"big"), _level(args), _rounds(args), _holes(args), rng)
			_changed()
		&"end_season":
			if season and season.tournament:
				_drop_round(season.tournament)
			season = null
			_changed()
		&"new_tournament":
			await _new_tournament(args)
		&"end_tournament":
			single = null
			_changed()
		&"play_event":
			await _play(args.get("season") == true)
		&"skip_event":
			await _skip()
		&"withdraw":
			_withdraw(args.get("season") == true)


func _new_tournament(args: Dictionary) -> void:
	var about := RealEvents.find(str(args.get("key", "")))
	if about.is_empty():
		about = { key = "", name = str(args.get("name", "Tournament")).left(60), course_id = str(args.get("course_id", "")), field = 120, cut = 65 }
	var holes := await _holes_of(about.course_id)
	if holes.is_empty():
		return
	single = Tournament.create(about, _level(args), _rounds(args), _holes(args), holes, Season.make_ratings(about.field, rng))
	_changed()


## {} after telling the player that the course can't be opened. The player's own import is what they
## would play, and its holes can differ from the measured course that comes with the game.
func _holes_of(course_id: String) -> Dictionary:
	var holes := FieldScores.holes_by_id(course_id)
	if holes.is_empty() or _library.has_own(course_id):
		var course: CourseData = await _library.load_course(course_id)
		if not course:
			told.emit(&"notice", { text = "That course could not be opened. Try importing it again." })
			return {}
		holes = FieldScores.holes_of(course)
	return holes


func _play(in_season: bool) -> void:
	if in_season and season and not season.tournament and season.qualified():
		var holes := await _holes_of(season.current().course_id)
		# Tapped twice, the first tap has begun it.
		if holes.is_empty() or season.tournament:
			return
		season.begin_event(holes, true)
		_changed()
	var t := _tournament(in_season)
	if not t or t.state == Tournament.State.DONE:
		return
	# A play-off replays one hole; everything else about the round is the tournament's own.
	command.emit(&"start_round", { players = [], config = {
		course_id = t.course_id, holes = t.next_holes(), format = &"stroke", weather = &"live", event = _id_of(t, in_season) } })


## Leaves the next event of the season to the others.
func _skip() -> void:
	if season and not season.is_over() and not season.tournament:
		var index := season.index
		var holes := await _holes_of(season.current().course_id)
		if holes.is_empty() or season.index != index or season.tournament:
			return
		season.skip_event(holes, rng)
		_changed()


func _withdraw(in_season: bool) -> void:
	var t := _tournament(in_season)
	if t and t.state != Tournament.State.DONE:
		_drop_round(t)
		t.play_out(rng)
		_settle(t, in_season)


## Home must not offer to resume a round that no longer counts.
func _drop_round(t: Tournament) -> void:
	if _saved_round(t):
		DirAccess.remove_absolute(round_path)
		told.emit(&"round_dropped", {})


func _follow(t: Tournament, name: StringName, data: Dictionary) -> void:
	match name:
		&"hole":
			t.begin_round(WeatherState.new().from_dict(data.weather).wind_ms, rng)
			_save()
		&"scorecard":
			if not data.finished and t.state == Tournament.State.PLAYING:
				told.emit(&"leaderboard", board(t, _read_card(t, data)))
		&"round_over":
			var strokes := _read_card(t, data)
			if strokes.size() == t.next_holes().size():
				t.finish_round(strokes, rng)
				_settle(t, _event_id.begins_with("season"))


static func _read_card(t: Tournament, card: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	for n in t.next_holes():
		if card.rows[0].scores.has(n):
			out.append(card.rows[0].scores[n])
	return out


## Shows the board after a round, and closes the event if that was the last one.
func _settle(t: Tournament, in_season: bool) -> void:
	told.emit(&"leaderboard", board(t))
	if in_season and t.state == Tournament.State.DONE:
		season.finish_event()
	_changed()


## {title, length: holes in a round, summary, round, rounds, cut, playing, done, season, saved_round, rows}; see Tournament.leaderboard().
## `cut`: the last place that plays on, while that is still open; 0 = no cut to come.
func board(t: Tournament, mine := PackedInt32Array()) -> Dictionary:
	return {
		length = t.round_holes[mini(t.round_index, t.rounds - 1)].size(), title = t.name, summary = "" if mine.size() else t.summary(), round = mini(t.round_index + 1, t.rounds), rounds = t.rounds, playing = mine.size() > 0,
		cut = t.cut if t.round_index < t.cut_round() else 0, done = t.state == Tournament.State.DONE, playoff = t.state == Tournament.State.PLAYOFF,
		season = season != null and season.tournament == t, saved_round = _saved_round(t), rows = t.leaderboard(mine),
	}


## Is the round that "Resume" would open the one this tournament is waiting for?
func _saved_round(t: Tournament) -> bool:
	var saved: Variant = Store.read(round_path).get("config")
	return saved is Dictionary and _find(str(saved.get("event", ""))) == t


func _show() -> void:
	told.emit(&"rivals", { season = _season_view(), single = board(single) if single else {} })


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
static func _id_of(t: Tournament, in_season: bool) -> String:
	return "%s:%d:%d" % ["season" if in_season else "single", t.serial, t.round_index]


## Null for an ordinary round, or one that no longer counts.
func _find(event_id: String) -> Tournament:
	for in_season: bool in [true, false]:
		var t := _tournament(in_season)
		if t and t.state != Tournament.State.DONE and event_id == _id_of(t, in_season):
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
	Store.save_piece(piece, { version = VERSION, season = season.to_dict() if season else {}, single = single.to_dict() if single else {} })


func _load() -> void:
	var saved := Store.load_piece(piece)
	if saved.get("version") != VERSION:
		return
	if saved.get("season") is Dictionary:
		season = Season.from_dict(saved.season)
	if saved.get("single") is Dictionary:
		single = Tournament.from_dict(saved.single)


## A restored backup may hold another season than the one a half-played round belongs to.
func _drop_orphan_round() -> void:
	var saved: Variant = Store.read(round_path).get("config")
	if saved is Dictionary and str(saved.get("event", "")) != "" and not _find(str(saved.event)):
		DirAccess.remove_absolute(round_path)
