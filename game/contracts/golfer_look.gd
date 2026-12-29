class_name GolferLook
extends Dto
## What a player's golfer looks like. The names are listed in `Golfer`, which shows its usual one for
## a name it doesn't know.

var chosen := false                    ## false = dressed by place in the round
var body: StringName = &"a"
var skin: StringName = &"a"
var hair: StringName = &"short"
var headwear: StringName = &"cap"
var shirt: StringName = &"plain"
var legs: StringName = &"trousers"
var hair_color := Color.WHITE
var headwear_color := Color.WHITE
var shirt_color := Color.WHITE
var legs_color := Color.WHITE
var shoes_color := Color.WHITE
var shirt_matches_ball := true
