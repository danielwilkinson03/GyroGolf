class_name PlayerRow
extends PanelContainer
## One player: ball colour, name and a line about them.


func _init(p: PlayerInfo, detail := "", buttons: Array = []) -> void:
	theme_type_variation = "Row"
	var stripe := ColorRect.new()
	stripe.color = p.color
	stripe.custom_minimum_size = Vector2(12, 0)
	var name_label := Kit.label(p.name, "Strong")
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	Kit.grow(name_label)
	var words := Kit.column([name_label], 0)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	if detail != "":
		words.add_child(Kit.label(detail, "Small", true))
	add_child(Kit.row([stripe, Kit.grow(words)] + buttons, 16))
	custom_minimum_size.y = Kit.TAP


static func describe(p: PlayerInfo) -> String:
	if p.rival != &"":
		return "Computer, %s" % RivalGolfer.LEVELS[p.rival].name.to_lower()
	return "%s, %s%s" % [PlayerSheet.LEVELS[p.level], PlayerSheet.DIFFICULTIES[p.difficulty], ", left-handed" if p.left_handed else ""]
