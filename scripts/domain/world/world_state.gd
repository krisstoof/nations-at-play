extends RefCounted

const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const PopulationState = preload("res://scripts/domain/population/population_state.gd")
const TerritorialControl = preload("res://scripts/domain/politics/territorial_control.gd")

var _catalog: WorldCatalog
var _states := {}
var _initial_control := {}


func initialize(catalog: WorldCatalog, active_ids: Array[String], states: Array[RegionState]) -> Error:
	if _catalog != null:
		return ERR_ALREADY_IN_USE
	if catalog == null or states.size() != active_ids.size():
		return ERR_INVALID_PARAMETER
	var active := {}
	for id in active_ids:
		if active.has(id) or catalog.get_region(id) == null:
			return ERR_INVALID_PARAMETER
		active[id] = true
	for id in active_ids:
		var ancestor := catalog.get_parent_id(id)
		while not ancestor.is_empty():
			if active.has(ancestor):
				return ERR_INVALID_PARAMETER
			ancestor = catalog.get_parent_id(ancestor)

	var pending := {}
	var baseline := {}
	for state in states:
		if state == null or not active.has(state.region_id) or pending.has(state.region_id):
			return ERR_INVALID_PARAMETER
		if not _valid_state(catalog, state) or not state.active_order_ids.is_empty():
			return ERR_INVALID_PARAMETER
		pending[state.region_id] = state
		baseline[state.region_id] = state.territorial_control
	catalog.seal()
	_catalog = catalog
	_states = pending
	_initial_control = baseline
	return OK


func _valid_state(catalog: WorldCatalog, state: RegionState) -> bool:
	return (
		state.is_valid()
		and catalog.get_country(state.territorial_control.owner_country_id) != null
		and catalog.get_country(state.territorial_control.controller_country_id) != null
	)


func get_region_state(id: String) -> RegionState:
	return _states.get(id)


func get_initial_territorial_control(id: String) -> TerritorialControl:
	return _initial_control.get(id)


func get_active_region_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_states.keys())
	ids.sort()
	return ids


func replace_region_state(state: RegionState) -> Error:
	return replace_region_states([state])


## Validate the complete batch before changing any region.
func replace_region_states(states: Array) -> Error:
	var pending := {}
	for state in states:
		if not state is RegionState or not _states.has(state.region_id) or pending.has(state.region_id):
			return ERR_INVALID_PARAMETER
		if not _valid_state(_catalog, state):
			return ERR_INVALID_PARAMETER
		pending[state.region_id] = state
	_states.merge(pending, true)
	return OK


func update_population(id: String, population: PopulationState) -> Error:
	var current := get_region_state(id)
	if current == null or population == null:
		return ERR_INVALID_PARAMETER
	return replace_region_state(RegionState.new(
		id, current.territorial_control, current.infrastructure_index, population,
		current.active_order_ids, current.employment_bonus_bps
	))


func update_territorial_control(id: String, control: TerritorialControl) -> Error:
	var current := get_region_state(id)
	if current == null:
		return ERR_INVALID_PARAMETER
	var replacement := build_region_state_with_territorial_control(current, control)
	if replacement == null:
		return ERR_INVALID_PARAMETER
	return replace_region_state(replacement)


## Stage a control update for the same atomic batch as other daily region changes.
## Ownership and the other mutable region fields remain explicit in the result.
func build_region_state_with_territorial_control(current: RegionState,
		control: TerritorialControl) -> RegionState:
	if current == null or control == null or not _states.has(current.region_id):
		return null
	var replacement := RegionState.new(current.region_id, control,
		current.infrastructure_index, current.population, current.active_order_ids,
		current.employment_bonus_bps)
	if not _valid_state(_catalog, replacement):
		return null
	return replacement


func aggregate_population(area_id: String) -> Dictionary:
	var found := _catalog != null and (
		_catalog.get_country(area_id) != null or _catalog.get_region(area_id) != null
	)
	var result := {
		"found": found, "subtotal": 0, "known_regions": 0, "unknown_regions": 0,
		"coverage_complete": found, "complete": false, "total_population": null
	}
	if not found:
		return result
	var stack: Array[String] = [area_id]
	while not stack.is_empty():
		var id: String = stack.pop_back()
		var state := get_region_state(id)
		if state == null:
			var children := _catalog.get_children(id)
			if children.is_empty():
				result.coverage_complete = false
			stack.append_array(children)
		elif state.population == null:
			result.unknown_regions += 1
		else:
			result.known_regions += 1
			result.subtotal += state.population.total_population
	result.complete = result.coverage_complete and result.unknown_regions == 0
	if result.complete:
		result.total_population = result.subtotal
	return result
