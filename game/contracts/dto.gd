class_name Dto
extends RefCounted
## Base for plain data objects shared between pieces. to_dict() gives a value that can be sent to
## other phones, saved, or put in an event; from_dict() reads one back and ignores anything unknown
## or of the wrong type, because it may come from another phone.


func to_dict() -> Dictionary:
	var out := {}
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out[p.name] = _pack(get(p.name))
	return out


## Fills this object from `d` and returns it: `SwingResult.new().from_dict(d)`.
func from_dict(d: Dictionary) -> Variant:
	for p in get_property_list():
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE) or not d.has(p.name):
			continue
		var value: Variant = d[p.name]
		var current: Variant = get(p.name)
		if current is Dto and value is Dictionary:
			current.from_dict(value)
		elif typeof(value) == p.type:
			if current is Array and current.is_typed() and not value.is_same_typed(current):
				continue
			set(p.name, value)
		elif p.type == TYPE_FLOAT and value is int:
			set(p.name, float(value))
	return self


static func _pack(v: Variant) -> Variant:
	if v is Dto:
		return v.to_dict()
	return v
