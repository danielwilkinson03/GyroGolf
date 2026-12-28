class_name MapSheet
extends UiScreen
## The hole map, large. Tap a spot to aim at it.

var _play: PlayScreen
var _map := HoleMap.new()
var _note := Kit.label("", "Strong")


func _init(play: PlayScreen) -> void:
	super()
	_play = play


func build() -> void:
	backing(Color(Kit.INK, 0.95))
	_map.set_hole(ui.course, _play.hole, ui.players)
	_map.picked.connect(_aim_at)
	_note.text = "Tap a spot to aim at it" if _play.mode == PlayScreen.Mode.AIM else ""
	page("Hole %d" % _play.hole.number, _map, [_note])
	if _play.turn:
		_map.set_turn(_play.turn)


func _aim_at(at: Vector2) -> void:
	if _play.mode != PlayScreen.Mode.AIM:
		return
	var ball := _play.turn.ball
	var spot := Vector3(at.x, 0.0, at.y)
	_note.text = "Aiming %s away" % Kit.distance(Heading.dist(ball, spot), ui.settings.units)
	send(&"aim", { deg = Heading.between(ball, spot) })


func handle_event(name: StringName, data: Dictionary) -> void:
	if name == &"turn":
		_map.set_turn(TurnInfo.new().from_dict(data))
	elif name in [&"shot", &"hole"]:
		ui.close(self)
