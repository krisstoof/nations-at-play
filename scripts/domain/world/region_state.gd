extends RefCounted

const TerritorialControl = preload("res://scripts/domain/politics/territorial_control.gd")
const PopulationState = preload("res://scripts/domain/population/population_state.gd")

var _region_id: String
var region_id: String:
	get: return _region_id
	set(_value): push_error("RegionState.region_id is read-only")
var _territorial_control: TerritorialControl
var territorial_control: TerritorialControl:
	get: return _territorial_control
	set(_value): push_error("RegionState.territorial_control is read-only")
var _infrastructure_index: int
var infrastructure_index: int:
	get: return _infrastructure_index
	set(_value): push_error("RegionState.infrastructure_index is read-only")
var _employment_bonus_bps: int
var employment_bonus_bps: int:
	get: return _employment_bonus_bps
	set(_value): push_error("RegionState.employment_bonus_bps is read-only")
var _population: PopulationState
var population: PopulationState:
	get: return _population
	set(_value): push_error("RegionState.population is read-only")
var _active_order_ids: Array[String]
var active_order_ids: Array[String]:
	get: return _active_order_ids.duplicate()
	set(_value): push_error("RegionState.active_order_ids is read-only")


func _init(
		p_region_id: String,
		p_territorial_control: TerritorialControl,
		p_infrastructure_index: int,
		p_population: PopulationState = null,
		p_active_order_ids: Array[String] = [],
		p_employment_bonus_bps: int = 0
) -> void:
	_region_id = p_region_id
	_territorial_control = p_territorial_control
	_infrastructure_index = p_infrastructure_index
	_employment_bonus_bps = p_employment_bonus_bps
	_population = p_population
	_active_order_ids = p_active_order_ids.duplicate()


func is_valid() -> bool:
	if region_id.strip_edges().is_empty() or infrastructure_index < 0 or infrastructure_index > 100 \
			or employment_bonus_bps < 0 or employment_bonus_bps > 1000:
		return false
	if territorial_control == null or not territorial_control.is_valid():
		return false
	if population != null and not population.is_valid():
		return false
	var seen := {}
	for order_id in _active_order_ids:
		if order_id.strip_edges().is_empty() or seen.has(order_id):
			return false
		seen[order_id] = true
	return true
