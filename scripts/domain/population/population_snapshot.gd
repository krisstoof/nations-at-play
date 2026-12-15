extends RefCounted

const DomainDate = preload("res://scripts/domain/domain_date.gd")

var _region_id: String
var region_id: String:
	get: return _region_id
	set(_value): push_error("PopulationSnapshot.region_id is read-only")
var _total_population: int
var total_population: int:
	get: return _total_population
	set(_value): push_error("PopulationSnapshot.total_population is read-only")
var _source_id: String
var source_id: String:
	get: return _source_id
	set(_value): push_error("PopulationSnapshot.source_id is read-only")
var _reference_date: String
var reference_date: String:
	get: return _reference_date
	set(_value): push_error("PopulationSnapshot.reference_date is read-only")
var _is_synthetic: bool
var is_synthetic: bool:
	get: return _is_synthetic
	set(_value): push_error("PopulationSnapshot.is_synthetic is read-only")
var _source_name: String
var source_name: String:
	get: return _source_name
	set(_value): push_error("PopulationSnapshot.source_name is read-only")


func _init(
		p_region_id: String,
		p_total_population: int,
		p_source_id: String,
		p_reference_date: String,
		p_is_synthetic: bool,
		p_source_name: String = ""
) -> void:
	_region_id = p_region_id
	_total_population = p_total_population
	_source_id = p_source_id
	_reference_date = p_reference_date
	_is_synthetic = p_is_synthetic
	_source_name = p_source_name


func is_valid() -> bool:
	return (
		not region_id.strip_edges().is_empty()
		and not source_id.strip_edges().is_empty()
		and total_population >= 0
		and ((is_synthetic and reference_date.is_empty()) or DomainDate.is_valid(reference_date))
	)
