extends RefCounted

const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const PopulationState = preload("res://scripts/domain/population/population_state.gd")
const TerritorialControl = preload("res://scripts/domain/politics/territorial_control.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")

var _catalog: WorldCatalog
var _states := {}
var _initial_control := {}
var _control_change_history: Array[Dictionary] = []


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
	_control_change_history.clear()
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


func get_territorial_control(area_id: String) -> Dictionary:
	if _catalog == null or area_id.is_empty() \
			or (_catalog.get_country(area_id) == null and _catalog.get_region(area_id) == null):
		return {"found": false}
	var exact: RegionState = get_region_state(area_id)
	if exact != null:
		return exact.territorial_control.to_dictionary().merged({
			"found": true, "is_mixed": false, "is_owner_mixed": false,
			"is_controller_mixed": false, "is_dispute_mixed": false, "region_count": 1,
		}, true)
	var active_controls: Array[TerritorialControl] = []
	var stack: Array[String] = _catalog.get_children(area_id)
	while not stack.is_empty():
		var id: String = stack.pop_back()
		var state: RegionState = get_region_state(id)
		if state != null:
			active_controls.append(state.territorial_control)
		else:
			stack.append_array(_catalog.get_children(id))
	if active_controls.is_empty():
		return {"found": false}
	var initial := active_controls[0]
	var owner_mixed := false
	var controller_mixed := false
	var dispute_mixed := false
	for control in active_controls:
		owner_mixed = owner_mixed or initial.owner_country_id != control.owner_country_id
		controller_mixed = controller_mixed \
			or initial.controller_country_id != control.controller_country_id
		dispute_mixed = dispute_mixed or initial.is_disputed != control.is_disputed
	return {
		"found": true,
		"is_mixed": owner_mixed or controller_mixed or dispute_mixed,
		"is_owner_mixed": owner_mixed,
		"is_controller_mixed": controller_mixed,
		"is_dispute_mixed": dispute_mixed,
		"owner_country_id": initial.owner_country_id if not owner_mixed else "",
		"controller_country_id": initial.controller_country_id if not controller_mixed else "",
		"is_disputed": initial.is_disputed if not dispute_mixed else false,
		"region_count": active_controls.size(),
	}


func get_control_change_history(region_id := "") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var included_regions := {}
	if not region_id.is_empty():
		if _states.has(region_id):
			included_regions[region_id] = true
		elif _catalog != null and (_catalog.get_country(region_id) != null \
				or _catalog.get_region(region_id) != null):
			var stack: Array[String] = _catalog.get_children(region_id)
			while not stack.is_empty():
				var id: String = stack.pop_back()
				if _states.has(id):
					included_regions[id] = true
				else:
					stack.append_array(_catalog.get_children(id))
		else:
			return result
	for event in _control_change_history:
		if region_id.is_empty() or included_regions.has(event.region_id):
			result.append(event.duplicate(true))
	return result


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
		var current: RegionState = _states[state.region_id]
		if not _valid_state(_catalog, state) \
				or not current.territorial_control.is_same_as(state.territorial_control):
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


func apply_territorial_control_change(region_id: String, control: TerritorialControl,
		date: String, reason_id: String) -> Error:
	var current: RegionState = get_region_state(region_id)
	if current == null or not _is_valid_control(control) or not DomainDate.is_valid(date) \
			or not _is_valid_reason_id(reason_id):
		return ERR_INVALID_PARAMETER
	if current.territorial_control.is_same_as(control):
		return ERR_ALREADY_EXISTS
	var replacement := build_region_state_with_territorial_control(current, control)
	if replacement == null:
		return ERR_INVALID_PARAMETER
	return replace_region_states_with_control_changes([replacement], date, reason_id)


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


## Atomically replace region state and append the same auditable transitions used by #23.
func replace_region_states_with_control_changes(states: Array, date: String,
		reason_id: String) -> Error:
	if _catalog == null or not DomainDate.is_valid(date) or not _is_valid_reason_id(reason_id) \
			or (not _control_change_history.is_empty() \
			and date < str(_control_change_history.back().date)):
		return ERR_INVALID_PARAMETER
	var pending := {}
	var events: Array[Dictionary] = []
	for state in states:
		if not state is RegionState or not _states.has(state.region_id) or pending.has(state.region_id) \
				or not _valid_state(_catalog, state):
			return ERR_INVALID_PARAMETER
		var current_state: RegionState = _states[state.region_id]
		if not current_state.territorial_control.is_same_as(state.territorial_control):
			if not _is_valid_control(state.territorial_control):
				return ERR_INVALID_PARAMETER
			events.append({"region_id": state.region_id, "date": date,
				"reason_id": reason_id,
				"previous_control": current_state.territorial_control.to_dictionary(),
				"new_control": state.territorial_control.to_dictionary()})
		pending[state.region_id] = state
	if events.is_empty():
		return ERR_ALREADY_EXISTS
	_states.merge(pending, true)
	_control_change_history.append_array(events)
	return OK


func restore_campaign_state(states: Array, history: Variant, start_date: String,
		current_date: String, has_history := true) -> Error:
	if _catalog == null or states.size() != _states.size() \
			or not DomainDate.is_valid(start_date) or not DomainDate.is_valid(current_date) \
			or current_date < start_date:
		return ERR_INVALID_DATA
	var pending := {}
	for state in states:
		if not state is RegionState or not _states.has(state.region_id) or pending.has(state.region_id) \
				or not _valid_state(_catalog, state):
			return ERR_INVALID_DATA
		pending[state.region_id] = state
	if pending.size() != _states.size():
		return ERR_INVALID_DATA
	var normalized_history: Array[Dictionary] = []
	if has_history:
		if not history is Array:
			return ERR_INVALID_DATA
		for event in history:
			if not event is Dictionary:
				return ERR_INVALID_DATA
			normalized_history.append(event.duplicate(true))
	if not _control_history_matches(normalized_history, pending, start_date, current_date, has_history):
		return ERR_INVALID_DATA
	_states = pending
	_control_change_history = normalized_history
	return OK


func _is_valid_control(control: TerritorialControl) -> bool:
	return control != null and control.is_valid() \
		and _catalog.get_country(control.owner_country_id) != null \
		and _catalog.get_country(control.controller_country_id) != null


func _is_valid_reason_id(reason_id: String) -> bool:
	if reason_id.is_empty() or reason_id.length() > 64 or reason_id != reason_id.strip_edges():
		return false
	for index in reason_id.length():
		var code := reason_id.unicode_at(index)
		if not (code >= 97 and code <= 122) and not (code >= 48 and code <= 57) \
				and code != 95 and code != 45 and code != 46:
			return false
	return true


func _control_history_matches(history: Array[Dictionary], candidates: Dictionary,
		start_date: String, current_date: String, has_history: bool) -> bool:
	var expected := _initial_control.duplicate()
	if not has_history:
		for region_id in candidates:
			var state: RegionState = candidates[region_id]
			var baseline: TerritorialControl = expected.get(region_id)
			if baseline == null or not baseline.is_same_as(state.territorial_control):
				return false
		return true
	var previous_date := start_date
	for event in history:
		if not event.has_all(["region_id", "date", "reason_id", "previous_control", "new_control"]):
			return false
		var region_id: Variant = event.get("region_id")
		var date: Variant = event.get("date")
		var reason_id: Variant = event.get("reason_id")
		var previous: TerritorialControl = TerritorialControl.from_dictionary(event.get("previous_control"))
		var next: TerritorialControl = TerritorialControl.from_dictionary(event.get("new_control"))
		if not region_id is String or not candidates.has(region_id) \
				or not date is String or not DomainDate.is_valid(date) \
				or date < start_date or date > current_date or date < previous_date \
				or not reason_id is String or not _is_valid_reason_id(reason_id) \
				or previous == null or next == null or not _is_valid_control(previous) \
				or not _is_valid_control(next) or previous.is_same_as(next):
			return false
		var expected_previous: TerritorialControl = expected.get(region_id)
		if expected_previous == null or not expected_previous.is_same_as(previous):
			return false
		expected[region_id] = next
		previous_date = date
	for region_id in candidates:
		var state: RegionState = candidates[region_id]
		var expected_control: TerritorialControl = expected.get(region_id)
		if expected_control == null or not expected_control.is_same_as(state.territorial_control):
			return false
	return true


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
