extends RefCounted
## Fixed absolute population classes, measured in individual people.

const MISSING_CLASS := -1
const INVALID_CLASS := -2
const CLASSES: Array[Dictionary] = [
	{"lower_bound_inclusive": 0, "upper_bound_exclusive": 1000000, "color": Color("fff3d6"), "label": "Poniżej 1 mln"},
	{"lower_bound_inclusive": 1000000, "upper_bound_exclusive": 1500000, "color": Color("fdd49e"), "label": "1 – poniżej 1,5 mln"},
	{"lower_bound_inclusive": 1500000, "upper_bound_exclusive": 2000000, "color": Color("fdbb84"), "label": "1,5 – poniżej 2 mln"},
	{"lower_bound_inclusive": 2000000, "upper_bound_exclusive": 3000000, "color": Color("fc8d59"), "label": "2 – poniżej 3 mln"},
	{"lower_bound_inclusive": 3000000, "upper_bound_exclusive": 4000000, "color": Color("e34a33"), "label": "3 – poniżej 4 mln"},
	{"lower_bound_inclusive": 4000000, "upper_bound_exclusive": null, "color": Color("b30000"), "label": "Od 4 mln"},
]
const NO_DATA_COLOR := Color("687582")
const NO_DATA_LABEL := "Brak danych"


static func classify(value: Variant) -> int:
	if value == null:
		return MISSING_CLASS
	if not (value is int or value is float) or not is_finite(value) or value < 0 or value != floor(value):
		return INVALID_CLASS
	for index in CLASSES.size():
		var entry: Dictionary = CLASSES[index]
		if value >= entry.lower_bound_inclusive and (entry.upper_bound_exclusive == null or value < entry.upper_bound_exclusive):
			return index
	return INVALID_CLASS


static func color_for(value: Variant) -> Color:
	var index := classify(value)
	if index == MISSING_CLASS or index == INVALID_CLASS:
		return NO_DATA_COLOR
	return CLASSES[index].color


static func get_classes() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry in CLASSES:
		result.append(entry.duplicate())
	return result
