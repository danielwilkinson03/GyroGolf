class_name Companion
extends Node
## A piece that follows the game from the side: it hears everything the screen hears and may ask for
## things, but the round never waits for it. App makes one of each and GameUi can reach them.

## Like GameUi.command: goes to App, and from there to Game if App doesn't know it.
signal command(name: StringName, args: Dictionary)
## Something for the screen and the sound of this phone only, such as `notice`.
signal told(name: StringName, data: Dictionary)

## The people playing on this phone in the current round, computer golfers left out. Set before `round`.
var local_ids: Array[String] = []
## The one of them who owns this phone.
var owner_id := ""


## Every event in docs/ARCHITECTURE.md, on the host's phone and on guests' phones.
func handle_event(_name: StringName, _data: Dictionary) -> void:
	pass


## A round starts or resumes on this phone, before its first event. Not called on guests' phones.
func game_started(_game: Game) -> void:
	pass
