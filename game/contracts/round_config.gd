class_name RoundConfig
extends Dto

const NO_LIMIT := 99

var course_id := ""
var holes := PackedInt32Array()          ## hole numbers in playing order; empty = all
var format: StringName = &"stroke"       ## stroke, match, skins, stableford, scramble, best_ball
var weather: StringName = &"live"        ## live, calm, windy, wet, own
var max_strokes := 10                    ## pick up after this many, or NO_LIMIT

## What is played: round, or a practice mode or contest: range, green, closest, longest, daily.
var mode: StringName = &"round"
## Tries each player gets in a contest.
var attempts := 3
## The daily challenge's date, YYYY-MM-DD.
var day := ""
## The tournament this round belongs to, "" for none.
var event := ""
## Whether it goes into each phone's stats and achievements. A player can still change that for their
## own phone while playing.
var counts := true

## Shots each player may take again in this round.
var mulligans := 0
## A ball that stops this near the hole counts as holed with one more stroke. 0 = off.
var gimme_m := 0.0
## 0 = the course's own flags; anything else moves them, the same way on every phone. See FlagPicker.
var pin_seed := 0
## auto (the time it is there now), dawn, morning, noon, afternoon, sunset, night
var time_of_day: StringName = &"auto"
## Team number of each player in playing order, for the team formats; empty = all one team.
var teams := PackedInt32Array()
## Used when `weather` is `own`.
var own_wind_ms := 3.0
var own_wind_from_deg := 240.0
var own_temp_c := 18.0
var own_rain_mm_h := 0.0
