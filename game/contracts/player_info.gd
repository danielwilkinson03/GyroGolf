class_name PlayerInfo
extends Dto

var id := ""                 ## unique in the round
var name := "Player"
var color := Color.WHITE
var level: StringName = &"amateur"     ## pro, amateur, junior: how far a full swing goes
var difficulty: StringName = &"normal" ## easy, normal, pro: how much a swing error is softened
var left_handed := false
var tee_index := 0           ## 0 back, 1 middle, 2 front; see HoleData.tee_for()
var look := GolferLook.new()
var bag := PackedStringArray()         ## club ids; empty = the standard set. See Clubs.bag()
