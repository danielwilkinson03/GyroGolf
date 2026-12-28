class_name Session
extends Node
## Playing together from several phones on one Wi-Fi or hotspot. STUB, owned by the multiplayer piece.
## The host phone runs the only Game. Guests see the host's events and send commands back.

signal lobby_changed(players: Array)                                ## PlayerInfo dictionaries
signal command_received(player_id: String, name: StringName, args: Dictionary) ## on the host
signal event_received(name: StringName, data: Dictionary)           ## on a guest
signal course_received(course: CourseData)                          ## on a guest, before the round
signal player_left(player_id: String)
signal player_returned(player_id: String)
signal disconnected(reason: String)
signal notice(text: String)                                          ## to show the player

var hosting := false
var connected := false
## This phone's PlayerInfo.id in the session, "" when playing alone.
var my_id := ""


## Awaitable. {ok, error, code, link}: the code guests type and the link for the QR picture.
func host(_me: PlayerInfo) -> Dictionary:
	await get_tree().process_frame
	return { ok = false, error = "Multiplayer isn't built yet.", code = "", link = "" }


## Awaitable; accepts a typed code or a scanned link. {ok, error}
func join(_code_or_link: String, _me: PlayerInfo) -> Dictionary:
	await get_tree().process_frame
	return { ok = false, error = "Multiplayer isn't built yet." }


func leave() -> void:
	pass


## Host: to every guest. Late or returning guests get what they missed.
func send_event(_name: StringName, _data: Dictionary) -> void:
	pass


## Guest: this course is loaded, so events may start.
func course_ready(_course: CourseData) -> void:
	pass


## Host: disconnects a phone, then emits player_left.
func remove_player(_id: String) -> void:
	pass


func send_course(_course: CourseData) -> void:
	pass


## Guest: to the host.
func send_command(_name: StringName, _args: Dictionary) -> void:
	pass
