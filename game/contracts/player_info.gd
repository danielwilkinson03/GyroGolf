class_name PlayerInfo
extends Dto

var id := ""                 ## unique in the round
var name := "Player"
var color := Color.WHITE
var level: StringName = &"amateur"     ## pro, amateur, junior: how far a full swing goes
var difficulty: StringName = &"normal" ## easy, normal, pro: how much a swing error is softened
var left_handed := false
var tee_index := 0
