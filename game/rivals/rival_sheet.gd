class_name RivalSheet
extends UiScreen
## Picks a computer golfer to add to a round. Calls `picked` with a PlayerInfo whose `rival` is set.

const ABOUT := {
	&"beginner": "Short and wild. Usually 27 to 40 over par.",
	&"casual": "Plays now and then. Usually 15 to 24 over.",
	&"club": "A steady weekly golfer. Usually 7 to 14 over.",
	&"expert": "Close to level par, from the middle tees.",
	&"tour": "Shoots around par or better, from the back tees.",
}

var _picked: Callable


func _init(picked: Callable) -> void:
	super()
	_picked = picked


func build() -> void:
	backing()
	var list := Kit.column([], 12)
	for level: StringName in RivalGolfer.LEVELS:
		var words := Kit.column([Kit.label(RivalGolfer.LEVELS[level].name, "Strong"), Kit.label(ABOUT[level], "Small", true)], 0)
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		list.add_child(Kit.panel(Kit.row([Kit.grow(words), Kit.button("Add", _pick.bind(level), "", "plus")]), "Row"))
	page("Add a computer golfer", Kit.scroll(list))


func _pick(level: StringName) -> void:
	var others: Array = [ui.settings.player] + SetupScreen._friends
	var free: Array = Kit.PLAYER_COLORS.filter(func(c: Color) -> bool: return not others.any(func(p: PlayerInfo) -> bool: return p.color == c))
	var number := randi_range(1, Season.GOLFERS - 1)
	ui.close(self)
	_picked.call(RivalGolfer.player("", GolferNames.short(number), level, free[0]))
