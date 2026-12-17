extends RefCounted

const DomainDate = preload("res://scripts/domain/domain_date.gd")

var _dataset_id: String
var dataset_id: String:
	get: return _dataset_id
	set(_value): push_error("GeometryReference.dataset_id is read-only")
var _feature_id: String
var feature_id: String:
	get: return _feature_id
	set(_value): push_error("GeometryReference.feature_id is read-only")
var _source_crs: String
var source_crs: String:
	get: return _source_crs
	set(_value): push_error("GeometryReference.source_crs is read-only")
var _administrative_reference_date: String
var administrative_reference_date: String:
	get: return _administrative_reference_date
	set(_value): push_error("GeometryReference.administrative_reference_date is read-only")
var _geometry_snapshot_date: String
var geometry_snapshot_date: String:
	get: return _geometry_snapshot_date
	set(_value): push_error("GeometryReference.geometry_snapshot_date is read-only")


func _init(
		p_dataset_id: String,
		p_feature_id: String,
		p_source_crs: String,
		p_administrative_reference_date: String,
		p_geometry_snapshot_date: String = ""
) -> void:
	_dataset_id = p_dataset_id
	_feature_id = p_feature_id
	_source_crs = p_source_crs
	_administrative_reference_date = p_administrative_reference_date
	_geometry_snapshot_date = p_geometry_snapshot_date


func is_valid(allow_undated_administrative_reference: bool = false) -> bool:
	return (
		not dataset_id.strip_edges().is_empty()
		and not feature_id.strip_edges().is_empty()
		and not source_crs.strip_edges().is_empty()
		and (DomainDate.is_valid(administrative_reference_date)
			or (allow_undated_administrative_reference and administrative_reference_date.is_empty()))
		and (geometry_snapshot_date.is_empty() or DomainDate.is_valid(geometry_snapshot_date))
	)
