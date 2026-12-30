class_name HelpSheet
extends UiScreen
## Short pages for a first round, and for getting the picture onto a TV.

const CASTING := 4
const PAGES := [
	["Hold it like a club", ["Both hands around the lower half, top edge pointing down at the ball, screen facing the target.", "Give yourself room, and hold on tight."]],
	["Aim", ["Drag left or right across the course to turn.", "The caddie picks a club. Use the arrows beside it to change.", "Tap the small map to see the whole hole and aim at a spot."]],
	["Swing", ["Tap Swing, set the phone toward the ball and keep still until it buzzes.", "Then swing through. How fast you swing decides how far it goes, and the angle of the phone decides which way.", "Practice swing shows you the shot without counting it."]],
	["Putt", ["Tap Swing and make a short, smooth stroke.", "The yellow flag on the meter is the stroke that reaches the hole."]],
	["Play on your TV", ["Your TV needs Google Cast (most Google TV and Android TV sets, and Chromecast), on the same Wi-Fi as your phone.", "Tap TV under Play on, and pick your TV. If Android asks, share the entire screen.", "Nothing opens? Swipe down from the top of your phone twice, tap Cast, and pick your TV.", "The game moves to the TV and your phone becomes the remote: slide to aim, then swing.", "Some TVs can only copy your phone's screen. The game still works there, upright.", "The TV picture runs a moment behind. Your swing is measured on the phone, so that never affects your shot."]],
]

var _at := 0
var _content := MarginContainer.new()
var _next := Kit.button("Next", func() -> void: _go(1), "Primary")
var _previous := Kit.button("Back", func() -> void: _go(-1), "Quiet")


func _init(first := 0) -> void:
	super()
	_at = first


func build() -> void:
	backing()
	page("How to play", _content, [_previous, _next])
	_show()


func _go(step: int) -> void:
	_at += step
	if _at >= PAGES.size():
		back()
	else:
		_show()


func _show() -> void:
	_previous.disabled = _at == 0
	_next.text = "Done" if _at == PAGES.size() - 1 else "Next"
	Kit.clear(_content)
	var words := Kit.column([Kit.label(PAGES[_at][0], "Heading")], 28)
	for line: String in PAGES[_at][1]:
		words.add_child(Kit.label(line, "Body", true))
	if _at == CASTING:
		words.add_child(Kit.row([Kit.button("Pick your TV", func() -> void: send(&"cast"), "", "cast")]))
	_content.add_child(Kit.column([Kit.fill(HelpArt.new(_at, ui.settings.player.left_handed)), Kit.scroll(words)], 48))
