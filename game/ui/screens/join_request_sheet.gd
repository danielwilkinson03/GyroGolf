class_name JoinRequestSheet
extends ConfirmSheet
## A link or QR code asked to join a round. Any web page can open such a link, so the player decides.

var _code: String
var _in_round: bool


func _init(code: String, in_round: bool) -> void:
	super("Join this round?",
		"This leaves the round you are playing now." if in_round else "Someone nearby shared a round with you. Both phones must be on the same Wi-Fi.",
		"Join round", _join)
	_code = code
	_kind = "Danger" if in_round else "Primary"
	_in_round = in_round


func _join() -> void:
	if _in_round:
		ui.leave_round()
	elif ui.in_lobby:
		send(&"leave_lobby")
		ui.leave_lobby()
	ui.show_page(LobbyScreen.new(_code))
