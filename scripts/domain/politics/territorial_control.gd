extends RefCounted
class_name TerritorialControl

var _owner_country_id: String
var owner_country_id: String:
	get: return _owner_country_id
	set(_value): push_error("TerritorialControl.owner_country_id is read-only")
var _controller_country_id: String
var controller_country_id: String:
	get: return _controller_country_id
	set(_value): push_error("TerritorialControl.controller_country_id is read-only")
var _is_disputed := false
var is_disputed: bool:
	get: return _is_disputed
	set(_value): push_error("TerritorialControl.is_disputed is read-only")


func _init(
		p_owner_country_id: String,
		p_controller_country_id: String,
		p_is_disputed := false
) -> void:
	_owner_country_id = p_owner_country_id
	_controller_country_id = p_controller_country_id
	_is_disputed = p_is_disputed


func is_valid() -> bool:
	return (
		not owner_country_id.strip_edges().is_empty()
		and not controller_country_id.strip_edges().is_empty()
	)


func is_occupied() -> bool:
	return controller_country_id != owner_country_id


func is_same_as(other: Variant) -> bool:
	return other is TerritorialControl \
		and owner_country_id == other.owner_country_id \
		and controller_country_id == other.controller_country_id \
		and is_disputed == other.is_disputed


func to_dictionary() -> Dictionary:
	return {
		"owner_country_id": owner_country_id,
		"controller_country_id": controller_country_id,
		"is_disputed": is_disputed,
	}


static func from_dictionary(value: Variant, allow_legacy := false) -> TerritorialControl:
	if not value is Dictionary or not value.has_all(["owner_country_id", "controller_country_id"]):
		return null
	var owner: Variant = value.get("owner_country_id")
	var controller: Variant = value.get("controller_country_id")
	var disputed: Variant = value.get("is_disputed", false if allow_legacy else null)
	if not owner is String or not controller is String or not disputed is bool:
		return null
	var result := TerritorialControl.new(owner, controller, disputed)
	return result if result.is_valid() else null
