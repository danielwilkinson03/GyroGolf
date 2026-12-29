class_name BagSheet
extends UiScreen
## Changes one player's clubs (PlayerInfo.bag); `changed` runs when the sheet closes. STUB: group 10.

var _player: PlayerInfo
var _changed: Callable


func _init(player: PlayerInfo, changed: Callable) -> void:
	super()
	_player = player
	_changed = changed


func build() -> void:
	backing()
	page("Clubs in the bag", Kit.gap(), [Kit.button("Done", back, "Primary")])


func back() -> void:
	super()
	_changed.call()
