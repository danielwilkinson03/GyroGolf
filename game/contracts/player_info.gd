class_name PlayerInfo
extends Dto

var id := ""                 ## unique in the round
var name := "Player"
var color := Color.WHITE
var level: StringName = &"amateur"     ## pro, amateur, junior: how far a full swing goes
var difficulty: StringName = &"normal" ## easy, normal, pro: how much a swing error is softened
var left_handed := false
var tee_index := 0           ## 0 back, 1 middle, 2 front; see HoleData.tee_for()
## A computer golfer's level, "" = a person. Only on the phone that runs the round.
var rival: StringName = &""
var look := GolferLook.new()
## Club ids in the bag; empty = the usual fourteen. The putter is always there. See Clubs.bag().
var bag := PackedStringArray()
## Club id -> how strong the player's usual full swing is with it, 1.0 = the book distance. Empty = not
## known yet.
var club_power := {}
