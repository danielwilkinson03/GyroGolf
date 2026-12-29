class_name GolferLook
extends Dto
## How a player's golfer looks. The names are the keys of the lists in Golfer, which draws a safe
## default for any it doesn't know: they may come from a newer version on another phone.

## False: not designed yet, so the golfer is dressed by place in the round.
var chosen := false
var body: StringName = &"a"
var skin: StringName = &"a"
var hair: StringName = &"short"
var hair_color := Color.WHITE
var headwear: StringName = &"cap"
var headwear_color := Color.WHITE
var shirt: StringName = &"plain"
var shirt_color := Color.WHITE
var shirt_matches_ball := true       ## the shirt takes the player's ball colour instead
var legs: StringName = &"trousers"
var legs_color := Color.WHITE
var shoes_color := Color.WHITE
