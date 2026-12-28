class_name RoundConfig
extends Dto

const NO_LIMIT := 99

var course_id := ""
var holes := PackedInt32Array()          ## hole numbers in playing order; empty = all
var format: StringName = &"stroke"       ## stroke, match, skins, stableford
var weather: StringName = &"live"        ## live, calm, windy, wet
var max_strokes := 10                    ## pick up after this many, or NO_LIMIT
