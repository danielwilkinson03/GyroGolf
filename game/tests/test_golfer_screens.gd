extends TestCase
## Designing a golfer and packing a bag. test_ui checks the layout of both screens.

var _g: UiGallery


func _person() -> PlayerInfo:
	# The screen of the test before is gone after a frame.
	await tree.process_frame
	_g = UiGallery.new()
	add_child(_g)
	_g.menu()
	return _g.ui.settings.player


func test_a_design_is_kept_only_once_something_is_chosen() -> void:
	var p: PlayerInfo = await _person()
	var closed := [0]
	_g.ui.open(GolferSheet.new(p, func() -> void: closed[0] += 1, 2))
	check(not p.look.chosen, "looking changes nothing")
	check(_g.press("Woman") and _g.press("Shorts"), "buttons are there")
	await tree.process_frame
	check(p.look.chosen and p.look.body == &"b" and p.look.legs == &"shorts", "kept: %s" % p.look.to_dict())
	check(p.look.skin == Golfer.stock(2).skin, "starts from the look they had in the round")
	_g.press("Done")
	check(closed[0] == 1, "tells the screen below")


func test_a_design_is_saved_before_the_player_sheet_closes() -> void:
	var p: PlayerInfo = await _person()
	_g.ui.open(PlayerSheet.new(p, func() -> void: pass))
	for sheet: Array in [["Golfer", "Bucket hat"], ["Clubs", "5 iron"]]:
		_g.sent.clear()
		_g.press(sheet[0])
		_g.press(sheet[1])
		_g.press("Done")
		check(_g.sent.any(func(c: Array) -> bool: return c[0] == &"settings"), "%s: saved" % sheet[0])


func test_a_guest_starts_from_the_golfer_others_see() -> void:
	await _person()
	_g.lobby(false, "b")
	_g.ui.open(SettingsSheet.new())
	_g.press("Edit Alex")
	_g.press("Golfer")
	check((_g.ui.top() as GolferSheet)._look.skin == Golfer.stock(1).skin, "the second player's look")


func test_surprises_are_real_choices() -> void:
	var p: PlayerInfo = await _person()
	_g.ui.open(GolferSheet.new(p, func() -> void: pass))
	for i in 12:
		_g.press("Surprise me")
		var l := p.look
		check(l.body in Golfer.BODIES and l.skin in Golfer.SKINS and l.hair in Golfer.HAIRS and l.headwear in Golfer.HEADWEAR and l.shirt in Golfer.SHIRTS and l.legs in Golfer.LEGS, "%s" % l.to_dict())
		await tree.process_frame


func test_packing_a_bag() -> void:
	var p: PlayerInfo = await _person()
	_g.ui.open(BagSheet.new(p, func() -> void: pass))
	check(p.bag.is_empty(), "looking changes nothing")
	_g.press("7 wood")
	check(not &"7W" in Clubs.bag(p), "fourteen is the most")
	_g.press("5 iron")
	_g.press("7 wood")
	var bag := Clubs.bag(p)
	check(&"7W" in bag and not &"5I" in bag and bag.size() == Clubs.MOST, "swapped: %s" % [bag])
	for id: StringName in Clubs.ORDER:
		if id in Clubs.bag(p) and id != &"PT":
			_g.press(Clubs.display_name(id))
	check(Clubs.bag(p).size() == 2, "one club and the putter stay: %s" % [Clubs.bag(p)])
	_g.press("Standard set")
	check(Clubs.bag(p) == Clubs.USUAL, "back to the usual")
