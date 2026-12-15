extends RefCounted

var _owner_country_id: String
var owner_country_id: String:
	get: return _owner_country_id
	set(_value): push_error("TerritorialControl.owner_country_id is read-only")
var _controller_country_id: String
var controller_country_id: String:
	get: return _controller_country_id
	set(_value): push_error("TerritorialControl.controller_country_id is read-only")


func _init(
		p_owner_country_id: String,
		p_controller_country_id: String
) -> void:
	_owner_country_id = p_owner_country_id
	_controller_country_id = p_controller_country_id


func is_valid() -> bool:
	return (
		not owner_country_id.strip_edges().is_empty()
		and not controller_country_id.strip_edges().is_empty()
	)
