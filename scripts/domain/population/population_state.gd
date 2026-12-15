extends RefCounted

var _total_population: int
var total_population: int:
	get: return _total_population
	set(_value): push_error("PopulationState.total_population is read-only")
var _workforce_capacity: int
var workforce_capacity: int:
	get: return _workforce_capacity
	set(_value): push_error("PopulationState.workforce_capacity is read-only")
var _reserved_workforce: int
var reserved_workforce: int:
	get: return _reserved_workforce
	set(_value): push_error("PopulationState.reserved_workforce is read-only")
var _workforce_known: bool
var workforce_known: bool:
	get: return _workforce_known
	set(_value): push_error("PopulationState.workforce_known is read-only")

var available_workforce: Variant:
	get: return workforce_capacity - reserved_workforce if workforce_known else null
	set(_value): push_error("available_workforce is derived")


func _init(
		p_total_population: int,
		p_workforce_capacity: int = 0,
		p_reserved_workforce: int = 0,
		p_workforce_known: bool = false
) -> void:
	_total_population = p_total_population
	_workforce_capacity = p_workforce_capacity
	_reserved_workforce = p_reserved_workforce
	_workforce_known = p_workforce_known


func is_valid() -> bool:
	return (
		reserved_workforce >= 0
		and reserved_workforce <= workforce_capacity
		and workforce_capacity <= total_population
		and (workforce_known or workforce_capacity == 0)
	)
