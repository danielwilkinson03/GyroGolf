class_name ClubDistances
## How strong a player's usual full swing is with each club. SwingBook works it out.


## PlayerInfo.club_power from another phone or an old save, with only real clubs and sensible numbers.
static func tidy(power: Dictionary) -> Dictionary:
	var out := {}
	for id in Clubs.ORDER:
		var v: Variant = power.get(id)
		if v is float and is_finite(v):
			out[id] = clampf(v, 0.3, 1.5)
	return out
