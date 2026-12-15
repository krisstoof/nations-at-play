extends RefCounted

var _id: String
var id: String:
	get: return _id
	set(_value): push_error("CountryDefinition.id is read-only")
var _name: String
var name: String:
	get: return _name
	set(_value): push_error("CountryDefinition.name is read-only")
var _source_code: String
var source_code: String:
	get: return _source_code
	set(_value): push_error("CountryDefinition.source_code is read-only")


func _init(
		p_id: String,
		p_name: String,
		p_source_code: String
) -> void:
	_id = p_id
	_name = p_name
	_source_code = p_source_code


func is_valid() -> bool:
	return (
		not id.strip_edges().is_empty()
		and not name.strip_edges().is_empty()
		and not source_code.strip_edges().is_empty()
	)
