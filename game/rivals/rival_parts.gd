class_name RivalParts
## Pieces the season, tournament and leaderboard screens share.

const DISCLAIMER := "Real events, dates and courses. GyroGolf has no connection with them, and all the golfers are invented."
const ROUNDS := { 1: "1 round", 2: "2 rounds", 4: "4 rounds" }
const HOLES := { 3: "3 holes", 9: "9 holes", 18: "18 holes" }


static func levels() -> Dictionary:
	var out := {}
	for level: StringName in RivalGolfer.LEVELS:
		out[level] = RivalGolfer.LEVELS[level].name
	return out


## Level, rounds and holes, written into `choices` as they are picked.
static func length_settings(choices: Dictionary) -> Array:
	return [
		Kit.setting("Opponents", Kit.choice(levels(), choices.level, func(v: StringName) -> void: choices.level = v)),
		Kit.setting("Rounds", Kit.choice(ROUNDS, choices.rounds, func(v: int) -> void: choices.rounds = v)),
		Kit.setting("Each round", Kit.choice(HOLES, choices.holes, func(v: int) -> void: choices.holes = v)),
	]


## "T12", "1", or "CUT".
static func place(row: Dictionary) -> String:
	return "CUT" if row.cut else ("T%d" if row.tied else "%d") % row.position


## The player's own line on a board, {} if they aren't in it.
static func mine(board: Dictionary) -> Dictionary:
	for row: Dictionary in board.rows:
		if row.you:
			return row
	return {}


## Where a tournament stands: "Round 2 of 4. You're tied for 12th at -3."
static func status(board: Dictionary) -> String:
	if board.done or board.playoff:
		return board.summary
	var out := "Round %d of %d." % [board.round, board.rounds]
	return out if board.round == 1 else out + " " + board.summary


static func course_name(ui: GameUi, id: String) -> String:
	for c: Dictionary in ui.courses:
		if c.id == id:
			return c.name
	return ""


static func trimmed(text: String, kind := "Body") -> Label:
	var l := Kit.label(text, kind)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return Kit.grow(l)


## A figure in a table column.
static func cell(text: String, width: float, color := Kit.CHALK) -> Label:
	var l := Kit.label(text, "Cell")
	l.custom_minimum_size.x = width
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_color_override("font_color", color)
	return l


## One line of a table, lit up when it is the player's.
static func table_row(cells: Array, you: bool) -> Control:
	var row := Kit.panel(Kit.row(cells), "Row")
	var plate := Kit.box(Kit.RAISED if you else Color.TRANSPARENT, 24, 4)
	if you:
		plate.border_color = Kit.FLAG
		plate.border_width_left = 8
	row.add_theme_stylebox_override("panel", plate)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return row


## Plays the next round of a tournament, or goes on with the one that was left halfway.
static func play_button(ui: GameUi, board: Dictionary) -> Button:
	if board.saved_round:
		return Kit.button("Resume round", func() -> void: ui.command.emit(&"resume_round", {}), "Primary")
	return Kit.button("Play off" if board.playoff else "Play round %d" % board.round, func() -> void: ui.rivals.ask(&"play_event", { season = board.season }), "Primary")


static func withdraw_button(ui: GameUi, board: Dictionary) -> Button:
	var words := "The others finish without you" + (", and you get no points." if board.season else ".")
	return Kit.button("Withdraw", func() -> void: ui.open(ConfirmSheet.new("Withdraw?", words, "Withdraw", func() -> void: ui.rivals.ask(&"withdraw", { season = board.season }))), "Quiet")
