extends RefCounted

var _region_id: String
var region_id: String:
	get: return _region_id
var _housing_capacity_people: Variant
var housing_capacity_people: Variant:
	get: return _housing_capacity_people


func _init(region_id_value: String, housing_capacity_value: Variant) -> void:
	_region_id = region_id_value
	_housing_capacity_people = housing_capacity_value


func is_valid() -> bool:
	return not _region_id.is_empty() and (_housing_capacity_people == null \
		or (_housing_capacity_people is int and _housing_capacity_people >= 0))
