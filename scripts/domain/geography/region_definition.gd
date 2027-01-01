extends RefCounted

const GeometryReference = preload("res://scripts/domain/geography/geometry_reference.gd")
const NATURAL_EARTH_ADM1_DATASET_PREFIX := "natural-earth-admin1-"

var _id: String
var id: String:
	get: return _id
	set(_value): push_error("RegionDefinition.id is read-only")
var _name: String
var name: String:
	get: return _name
	set(_value): push_error("RegionDefinition.name is read-only")
var _country_id: String
var country_id: String:
	get: return _country_id
	set(_value): push_error("RegionDefinition.country_id is read-only")
var _parent_id: String
var parent_id: String:
	get: return _parent_id
	set(_value): push_error("RegionDefinition.parent_id is read-only")
var _admin_level: int
var admin_level: int:
	get: return _admin_level
	set(_value): push_error("RegionDefinition.admin_level is read-only")
var _source_code: String
var source_code: String:
	get: return _source_code
	set(_value): push_error("RegionDefinition.source_code is read-only")
var _geometry_reference: GeometryReference
var geometry_reference: GeometryReference:
	get: return _geometry_reference
	set(_value): push_error("RegionDefinition.geometry_reference is read-only")
var _administrative_unit_type: String
var administrative_unit_type: String:
	get: return _administrative_unit_type
	set(_value): push_error("RegionDefinition.administrative_unit_type is read-only")
var _name_pl := ""
var name_pl: String:
	get: return _name_pl
	set(_value): push_error("RegionDefinition.name_pl is read-only")


func _init(
		p_id: String,
		p_name: String,
		p_country_id: String,
		p_parent_id: String,
		p_admin_level: int,
		p_source_code: String,
		p_geometry_reference: GeometryReference,
		p_administrative_unit_type: String = "",
		p_name_pl: String = ""
) -> void:
	_id = p_id
	_name = p_name
	_country_id = p_country_id
	_parent_id = p_parent_id
	_admin_level = p_admin_level
	_source_code = p_source_code
	_geometry_reference = p_geometry_reference
	_administrative_unit_type = p_administrative_unit_type if not p_administrative_unit_type.is_empty() \
		else ("administrative_unit" if p_admin_level == 2 else "")
	_name_pl = p_name_pl


func is_valid() -> bool:
	var undated_geometry_reference_is_allowed := administrative_unit_type == "country" \
		or (admin_level == 1 and geometry_reference != null \
			and geometry_reference.dataset_id.begins_with(NATURAL_EARTH_ADM1_DATASET_PREFIX))
	return (
		not id.strip_edges().is_empty()
		and not name.strip_edges().is_empty()
		and not country_id.strip_edges().is_empty()
		and not parent_id.strip_edges().is_empty()
		and not source_code.strip_edges().is_empty()
		and id != parent_id
		and admin_level >= 0
		and (admin_level != 0 or administrative_unit_type == "country")
		and (admin_level != 2 or not administrative_unit_type.strip_edges().is_empty())
		and geometry_reference != null
		and geometry_reference.is_valid(undated_geometry_reference_is_allowed)
	)
