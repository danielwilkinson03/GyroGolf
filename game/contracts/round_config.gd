class_name RoundConfig
extends Dto

const NO_LIMIT := 99

var course_id := ""
var holes := PackedInt32Array()          ## hole numbers in playing order; empty = all
var format: StringName = &"stroke"       ## stroke, match, skins, stableford, scramble, best_ball
var weather: StringName = &"live"        ## live, calm, windy, wet, own
var max_strokes := 10                    ## pick up after this many, or NO_LIMIT
var mulligans := 0                       ## shots each player may take again in the round
var gimme_m := 0.0                       ## a ball this close counts as holed with one more stroke; 0 = off
var pin_seed := 0                        ## moves the flags, the same way for the same number; 0 = the course's own
var time_of_day: StringName = &"auto"    ## auto, dawn, morning, noon, afternoon, sunset, night
var teams := PackedInt32Array()          ## team number of each player in playing order; empty = all on one team
## For weather `own`:
var own_wind_ms := 3.0
var own_wind_from_deg := 240.0
var own_temp_c := 18.0
var own_rain_mm_h := 0.0
