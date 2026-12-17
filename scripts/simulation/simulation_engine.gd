extends RefCounted

signal regions_changed(region_ids: Array[String])
signal date_changed(date: String)
signal month_closed(summary: Dictionary)
signal year_closed(year: int)
signal investment_started(order: Dictionary)
signal investment_progressed(order: Dictionary)
signal investment_completed(order: Dictionary)
signal investment_budget_changed(country_id: String, budget: int)
signal economy_changed(country_id: String)
signal migration_changed(summary: Dictionary)

const Initializer = preload("res://scripts/simulation/scenario_initializer.gd")
const Reader = preload("res://scripts/simulation/world_state_reader.gd")
const Calendar = preload("res://scripts/simulation/simulation_calendar.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const InvestmentOrder = preload("res://scripts/domain/world/infrastructure_investment_order.gd")
const Economy = preload("res://scripts/simulation/regional_economy_calculator.gd")
const EconomyConfig = preload("res://scripts/simulation/economy_config.gd")
const MigrationConfig = preload("res://scripts/simulation/migration_config.gd")
const MigrationPlanner = preload("res://scripts/simulation/migration_planner.gd")
const DemographyState = preload("res://scripts/domain/demography/regional_demography_state.gd")
const PopulationState = preload("res://scripts/domain/population/population_state.gd")
const Attractiveness = preload("res://scripts/simulation/regional_attractiveness_calculator.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")

var _world
var _reader
var _step_index := 0
var _scenario_id := ""
var _start_date := ""
var _current_date := ""
var _days_in_period := 0
var _last_month_summary := {}
var _catalog
var _country_id := ""
var _budget: int = 0
var _orders := {}
var _next_order_id := 1
var _month_finances := {}
var _last_month_finances := {}
var _economy_config := {}
var _migration_config := {}
var _demography_states := {}
var _last_region_migration := {}
var _last_country_migration := {}


func initialize(catalog, config: Dictionary) -> Error:
	if _world != null:
		return ERR_ALREADY_IN_USE
	if not InvestmentConfig.is_valid():
		return ERR_INVALID_DATA
	var economy_values: Variant = config.get("economy", EconomyConfig.defaults())
	if not economy_values is Dictionary or not EconomyConfig.is_valid(economy_values):
		return ERR_INVALID_PARAMETER
	var migration_values: Variant = config.get("migration", MigrationConfig.defaults())
	var housing_overrides: Variant = config.get("housing_capacity_overrides", {})
	if not migration_values is Dictionary or not MigrationConfig.is_valid(migration_values) \
			or not housing_overrides is Dictionary:
		return ERR_INVALID_PARAMETER
	for override_id in housing_overrides:
		if not override_id is String or not housing_overrides[override_id] is int \
				or housing_overrides[override_id] < 0:
			return ERR_INVALID_PARAMETER
	var result := Initializer.create(catalog, config)
	if result.error != OK:
		return result.error
	var candidate_migration_config: Dictionary = migration_values.duplicate(true)
	var initialized_world = result.world
	var active_ids: Array[String] = initialized_world.get_active_region_ids()
	var demography := {}
	for id in active_ids:
		var initial_region_state = initialized_world.get_region_state(id)
		var housing_capacity: Variant = null
		if housing_overrides.has(id):
			housing_capacity = housing_overrides[id]
		elif initial_region_state.population != null:
			var capacity_result := MigrationConfig.initial_housing_capacity(
				initial_region_state.population.total_population, candidate_migration_config.initial_housing_reserve_bps)
			if not capacity_result.success:
				return ERR_INVALID_DATA
			housing_capacity = capacity_result.value
		var demography_state := DemographyState.new(id, housing_capacity)
		if not demography_state.is_valid():
			return ERR_INVALID_DATA
		demography[id] = demography_state
	for override_id in housing_overrides:
		if not active_ids.has(override_id):
			return ERR_INVALID_PARAMETER
	_world = initialized_world
	_catalog = catalog
	_country_id = config.country_id
	_budget = InvestmentConfig.INITIAL_BUDGET_PLN
	_scenario_id = config.scenario_id
	_start_date = config.start_date
	_current_date = _start_date
	_economy_config = economy_values.duplicate(true)
	_migration_config = candidate_migration_config
	_demography_states = demography
	_month_finances = _new_finance_period(_budget)
	_reader = Reader.new(_world, self)
	return OK


func is_initialized() -> bool:
	return _world != null


func get_reader():
	return _reader


func get_step_index() -> int:
	return _step_index


func get_active_region_ids() -> Array[String]:
	if _world != null:
		return _world.get_active_region_ids()
	var ids: Array[String] = []
	return ids


func get_scenario_id() -> String:
	return _scenario_id


func get_start_date() -> String:
	return _start_date


func get_current_date() -> String:
	return _current_date


func get_last_month_summary() -> Dictionary:
	return _last_month_summary.duplicate(true)


func get_investment_budget(country_id: String):
	return _budget if _world != null and country_id == _country_id else null


func _new_finance_period(opening_balance: int) -> Dictionary:
	return {"year": _current_date.substr(0, 4).to_int(),
		"month": _current_date.substr(5, 2).to_int(), "days": 0,
		"production_pln": 0, "tax_revenue_pln": 0, "investment_income_pln": 0,
		"investment_expenses_pln": 0, "opening_balance_pln": opening_balance,
		"net_change_pln": 0, "closing_balance_pln": opening_balance,
		"complete": true}


func get_current_month_finances(country_id: String) -> Dictionary:
	return _month_finances.duplicate(true) if _world != null and country_id == _country_id else {}


func get_last_month_finances(country_id: String) -> Dictionary:
	return _last_month_finances.duplicate(true) if _world != null and country_id == _country_id else {}


func get_region_economy(region_id: String) -> Dictionary:
	if _world == null:
		return {}
	var state = _world.get_region_state(region_id)
	if state == null:
		return {}
	return Economy.calculate(state.population.total_population if state.population != null else null,
		state.infrastructure_index, _economy_config)


func get_country_economy(country_id: String) -> Dictionary:
	var result := {"found": country_id == _country_id and _world != null,
		"success": true, "error": "",
		"known_regions": 0, "unknown_regions": 0, "complete": true,
		"daily_production_pln": 0, "daily_tax_revenue_pln": 0,
		"daily_investment_contribution_pln": 0}
	if not result.found:
		return result
	for id in _world.get_active_region_ids():
		var economy := get_region_economy(id)
		if not economy.get("success", false):
			result.success = false
			result.error = economy.get("error", "calculation_failed")
			return result
		if not economy.get("complete", false):
			result.unknown_regions += 1
			result.complete = false
			continue
		result.known_regions += 1
		for key in ["daily_production_pln", "daily_tax_revenue_pln", "daily_investment_contribution_pln"]:
			var addition := _checked_add(result[key], economy[key])
			if not addition.success:
				result.success = false
				result.error = "overflow"
				return result
			result[key] = addition.value
	return result


func _checked_add(left: int, right: int) -> Dictionary:
	if right > 0 and left > 9223372036854775807 - right:
		return {"success": false, "value": 0}
	if right < 0 and left < -9223372036854775807 - 1 - right:
		return {"success": false, "value": 0}
	return {"success": true, "value": left + right}


func _prepare_monthly_migration(candidate_states: Dictionary, elapsed_days: int,
		calendar_days: int) -> Dictionary:
	var snapshots: Array[Dictionary] = []
	var ids: Array[String] = _world.get_active_region_ids()
	for id in ids:
		var state: RegionState = candidate_states[id]
		var definition = _catalog.get_region(id)
		var demography_state: DemographyState = _demography_states[id]
		var population = state.population
		snapshots.append({"region_id": id, "country_id": definition.country_id,
			"population_known": population != null,
			"population": population.total_population if population != null else null,
			"housing_capacity_people": demography_state.housing_capacity_people,
			"infrastructure_index": state.infrastructure_index,
			"workforce_known": population.workforce_known if population != null else false,
			"workforce_capacity": population.workforce_capacity if population != null else 0,
			"reserved_workforce": population.reserved_workforce if population != null else 0})
	var plan := MigrationPlanner.plan(snapshots, _migration_config, elapsed_days, calendar_days)
	if not plan.success:
		return plan
	var flows: Array = plan.flows
	var flow_indices_by_source := {}
	for i in flows.size():
		var flow: Dictionary = flows[i]
		flow["workforce_capacity"] = 0
		if not candidate_states[flow.source_id].population.workforce_known:
			continue
		if not flow_indices_by_source.has(flow.source_id):
			flow_indices_by_source[flow.source_id] = []
		flow_indices_by_source[flow.source_id].append(i)
	var workforce_deltas := {}
	for source_id in flow_indices_by_source:
		var source: RegionState = candidate_states[source_id]
		var source_population = source.population
		var movable_people: int = source_population.total_population - source_population.reserved_workforce
		var available_workforce: int = source_population.workforce_capacity - source_population.reserved_workforce
		var outgoing: int = plan.regions[source_id].outgoing_people
		if movable_people < outgoing or (movable_people == 0 and outgoing > 0):
			return {"success": false, "error": "reserved_workforce"}
		var moved_workforce := 0
		if movable_people > 0 and outgoing > 0:
			if available_workforce > 9223372036854775807 / outgoing:
				return {"success": false, "error": "overflow"}
			moved_workforce = available_workforce * outgoing / movable_people
		var workforce_weights: Array[Dictionary] = []
		for flow_index in flow_indices_by_source[source_id]:
			var flow: Dictionary = flows[flow_index]
			workforce_weights.append({"key": flow.target_id, "weight": flow.people})
		var allocated := MigrationPlanner.allocate_largest_remainder(moved_workforce, workforce_weights)
		if not allocated.success:
			return allocated
		for flow_index in flow_indices_by_source[source_id]:
			var flow: Dictionary = flows[flow_index]
			var capacity_transfer: int = allocated.allocations.get(flow.target_id, 0)
			flow.workforce_capacity = capacity_transfer
			var source_delta := _checked_add(workforce_deltas.get(source_id, 0), -capacity_transfer)
			var target_delta := _checked_add(workforce_deltas.get(flow.target_id, 0), capacity_transfer)
			if not source_delta.success or not target_delta.success:
				return {"success": false, "error": "overflow"}
			workforce_deltas[source_id] = source_delta.value
			workforce_deltas[flow.target_id] = target_delta.value
	plan.flows = flows.duplicate(true)
	plan.country.flows = flows.duplicate(true)
	plan.country.year = _current_date.substr(0, 4).to_int()
	plan.country.month = _current_date.substr(5, 2).to_int()
	var replacements := {}
	var changed_ids: Array[String] = []
	for id in ids:
		var row: Dictionary = plan.regions[id]
		if row.incoming_people == 0 and row.outgoing_people == 0:
			continue
		var old_state: RegionState = candidate_states[id]
		if old_state.population == null:
			return {"success": false, "error": "unknown_population_transfer"}
		var new_population := _checked_add(old_state.population.total_population, row.net_migration)
		var workforce_delta: int = workforce_deltas.get(id, 0)
		row.workforce_capacity_delta = workforce_delta
		var new_workforce := _checked_add(old_state.population.workforce_capacity, workforce_delta)
		if not new_population.success or not new_workforce.success or new_population.value < 0:
			return {"success": false, "error": "overflow"}
		var population_state := PopulationState.new(new_population.value, new_workforce.value,
			old_state.population.reserved_workforce, old_state.population.workforce_known)
		if not population_state.is_valid():
			return {"success": false, "error": "invalid_population_state"}
		var replacement := RegionState.new(id, old_state.territorial_control,
			old_state.infrastructure_index, population_state, old_state.active_order_ids)
		if not replacement.is_valid():
			return {"success": false, "error": "invalid_region_state"}
		replacements[id] = replacement
		candidate_states[id] = replacement
		changed_ids.append(id)
	return {"success": true, "plan": plan, "candidate_states": candidate_states,
		"replacements": replacements, "changed_region_ids": changed_ids}


func get_country_finances(country_id: String) -> Dictionary:
	if _world == null or country_id != _country_id:
		return {}
	return {"investment_budget_pln": _budget,
		"daily_investment_forecast_pln": get_country_economy(country_id).daily_investment_contribution_pln}


func get_region_demography(region_id: String) -> Dictionary:
	if _world == null or not _demography_states.has(region_id):
		return {}
	var state = _world.get_region_state(region_id)
	var demography_state: DemographyState = _demography_states[region_id]
	var population: Variant = state.population.total_population if state.population != null else null
	var attractiveness := Attractiveness.calculate(state.infrastructure_index)
	var capacity: Variant = demography_state.housing_capacity_people
	var available: Variant = maxi(0, capacity - population) if capacity != null and population != null else null
	return {"region_id": region_id, "population_people": population,
		"population_known": population != null, "housing_capacity_people": capacity,
		"available_housing_people": available,
		"attractiveness_score": attractiveness.attractiveness_score,
		"last_migration": get_last_region_migration(region_id)}


func get_region_attractiveness(region_id: String):
	if _world == null:
		return null
	var state = _world.get_region_state(region_id)
	if state == null:
		return null
	var result := Attractiveness.calculate(state.infrastructure_index)
	return result.attractiveness_score if result.success else null


func get_region_housing(region_id: String) -> Dictionary:
	var demography := get_region_demography(region_id)
	if demography.is_empty():
		return {}
	return {"housing_capacity_people": demography.housing_capacity_people,
		"available_housing_people": demography.available_housing_people,
		"population_known": demography.population_known}


func get_last_region_migration(region_id: String) -> Dictionary:
	return _last_region_migration.get(region_id, {}).duplicate(true) if _world != null else {}


func get_last_country_migration(country_id: String) -> Dictionary:
	return _last_country_migration.duplicate(true) if _world != null and country_id == _country_id else {}


func get_active_investment(region_id: String) -> Dictionary:
	return _orders.get(region_id, {}).duplicate(true)


func get_active_investments(country_id: String) -> Array:
	var result: Array = []
	if country_id != _country_id or _world == null:
		return result
	var ids := _orders.keys()
	ids.sort()
	for id in ids:
		result.append(_orders[id].duplicate(true))
	return result


func quote_infrastructure_investment(command: Dictionary) -> Dictionary:
	var quote := {"available": false, "reason": "invalid_parameters"}
	if _world == null:
		quote.reason = "uninitialized"
		return quote
	if command.size() != 3 or not command.get("type") is String \
			or not command.get("region_id") is String or not command.get("scale") is String:
		return quote
	if command.type != "start_infrastructure_investment":
		return quote
	var id: String = command.region_id
	var definition = _catalog.get_region(id)
	if definition == null:
		quote.reason = "unknown_region"
		return quote
	var state = _world.get_region_state(id)
	if state == null or definition.admin_level != 1:
		quote.reason = "inactive_region"
		return quote
	if state.territorial_control.controller_country_id != _country_id:
		quote.reason = "not_controlled"
		return quote
	var scale := InvestmentConfig.get_scale(command.scale)
	if scale.is_empty():
		quote.reason = "unknown_scale"
		return quote
	var end_date := _current_date
	for day in scale.duration_days:
		end_date = Calendar.next_day(end_date)
		if end_date.is_empty():
			quote.reason = "date_out_of_range"
			return quote
	quote.merge(scale)
	quote.merge({"budget_pln": _budget, "balance_after_pln": _budget - scale.cost_pln,
		"end_date": end_date, "current_index": state.infrastructure_index,
		"predicted_index": state.infrastructure_index + scale.infrastructure_gain})
	var population = state.population.total_population if state.population != null else null
	var before_economy := Economy.calculate(population, state.infrastructure_index, _economy_config)
	var after_economy := Economy.calculate(population, state.infrastructure_index + scale.infrastructure_gain,
		_economy_config)
	if before_economy.success and after_economy.success and before_economy.complete and after_economy.complete:
		quote.merge({"production_delta_pln": after_economy.daily_production_pln - before_economy.daily_production_pln,
			"tax_delta_pln": after_economy.daily_tax_revenue_pln - before_economy.daily_tax_revenue_pln,
			"investment_delta_pln": after_economy.daily_investment_contribution_pln - before_economy.daily_investment_contribution_pln})
	else:
		quote.merge({"economy_forecast_available": false})
	if _orders.has(id):
		quote.reason = "investment_in_progress"
	elif state.infrastructure_index >= 100:
		quote.reason = "infrastructure_maximum"
	elif quote.predicted_index > 100:
		quote.reason = "effect_exceeds_maximum"
	elif _budget < scale.cost_pln:
		quote.reason = "insufficient_funds"
	else:
		quote.available = true
		quote.reason = ""
	return quote


func execute_command(command: Dictionary) -> Dictionary:
	var changed_region_ids: Array[String] = []
	var result := {"success": false, "error": OK, "step_index": _step_index,
		"changed_region_ids": changed_region_ids, "previous_date": _current_date,
		"current_date": _current_date, "month_closed": false, "year_closed": false, "month_summary": {}}
	if _world == null:
		result.error = ERR_UNCONFIGURED
		return result
	var command_type: Variant = command.get("type")
	if command_type is String and command_type == "start_infrastructure_investment":
		var quote := quote_infrastructure_investment(command)
		if not quote.available:
			result.error = ERR_INVALID_PARAMETER
			result["reason"] = quote.reason
			return result
		var id: String = command.region_id
		var state = _world.get_region_state(id)
		var order_id := "investment-%08d" % _next_order_id
		var order := InvestmentOrder.create(order_id, id, _country_id, command.scale, quote, _current_date, _step_index)
		var next_expenses := _checked_add(_month_finances.investment_expenses_pln, quote.cost_pln)
		var next_net := _checked_add(_month_finances.net_change_pln, -quote.cost_pln)
		if not next_expenses.success or not next_net.success:
			result.error = ERR_INVALID_DATA
			return result
		var order_ids: Array[String] = state.active_order_ids
		order_ids.append(order_id)
		var replacement = RegionState.new(id, state.territorial_control, state.infrastructure_index, state.population, order_ids)
		if _world.replace_region_state(replacement) != OK:
			result.error = ERR_INVALID_DATA
			return result
		_budget -= quote.cost_pln
		_month_finances.investment_expenses_pln = next_expenses.value
		_month_finances.net_change_pln = next_net.value
		_month_finances.closing_balance_pln = _budget
		_orders[id] = order
		_next_order_id += 1
		result.success = true
		result.changed_region_ids.append(id)
		result["order"] = order.duplicate(true)
		investment_budget_changed.emit(_country_id, _budget)
		investment_started.emit(order.duplicate(true))
		regions_changed.emit(result.changed_region_ids.duplicate())
		return result
	if command.size() != 1 or not command_type is String or command_type != "step":
		result.error = ERR_INVALID_PARAMETER
		return result
	var next := Calendar.next_day(_current_date)
	if next.is_empty():
		result.error = ERR_INVALID_DATA
		return result
	var previous := _current_date
	var daily_economy := get_country_economy(_country_id)
	if not daily_economy.success:
		result.error = ERR_INVALID_DATA
		result["reason"] = daily_economy.error
		return result
	var daily_income: int = daily_economy.daily_investment_contribution_pln
	var candidate_budget := _checked_add(_budget, daily_income)
	var candidate_production := _checked_add(_month_finances.production_pln, daily_economy.daily_production_pln)
	var candidate_taxes := _checked_add(_month_finances.tax_revenue_pln, daily_economy.daily_tax_revenue_pln)
	var candidate_income := _checked_add(_month_finances.investment_income_pln, daily_income)
	var candidate_net := _checked_add(_month_finances.net_change_pln, daily_income)
	if not candidate_budget.success or not candidate_production.success or not candidate_taxes.success \
			or not candidate_income.success or not candidate_net.success \
			or _month_finances.days >= 9223372036854775807 \
			or _days_in_period >= 9223372036854775807 or _step_index >= 9223372036854775807:
		result.error = ERR_INVALID_DATA
		return result
	var progressed: Array = []
	var completed: Array = []
	var candidate_states := {}
	for active_id in _world.get_active_region_ids():
		candidate_states[active_id] = _world.get_region_state(active_id)
	var next_orders := _orders.duplicate(true)
	var order_region_ids := _orders.keys()
	order_region_ids.sort()
	for id in order_region_ids:
		var order: Dictionary = next_orders[id]
		order.completed_days += 1
		if order.completed_days == order.duration_days:
			var state: RegionState = candidate_states[id]
			if state == null or not state.active_order_ids.has(order.order_id):
				result.error = ERR_INVALID_DATA
				return result
			var order_ids: Array[String] = state.active_order_ids
			order_ids.erase(order.order_id)
			var replacement = RegionState.new(id, state.territorial_control,
				state.infrastructure_index + order.infrastructure_gain, state.population, order_ids)
			candidate_states[id] = replacement
			order.status = "COMPLETED"
			completed.append(order.duplicate(true))
			next_orders.erase(id)
		else:
			progressed.append(order.duplicate(true))
	var candidate_period := _month_finances.duplicate(true)
	candidate_period.days += 1
	candidate_period.production_pln = candidate_production.value
	candidate_period.tax_revenue_pln = candidate_taxes.value
	candidate_period.investment_income_pln = candidate_income.value
	candidate_period.net_change_pln = candidate_net.value
	candidate_period.closing_balance_pln = candidate_budget.value
	candidate_period.complete = candidate_period.complete and daily_economy.complete
	var closes_month := previous.substr(0, 7) != next.substr(0, 7)
	var migration_plan := {}
	if closes_month:
		var expected_close := _checked_add(candidate_period.opening_balance_pln, candidate_period.net_change_pln)
		if not expected_close.success or expected_close.value != candidate_period.closing_balance_pln:
			result.error = ERR_INVALID_DATA
			return result
		var migration := _prepare_monthly_migration(candidate_states, candidate_period.days,
			DomainDate.days_in_month(previous.substr(0, 4).to_int(), previous.substr(5, 2).to_int()))
		if not migration.success:
			result.error = ERR_INVALID_DATA
			result["reason"] = migration.get("error", "migration_failed")
			return result
		candidate_states = migration.candidate_states
		migration_plan = migration.plan
	var replacements: Array[RegionState] = []
	for id in candidate_states:
		var replacement: RegionState = candidate_states[id]
		var original: RegionState = _world.get_region_state(id)
		if replacement != original:
			replacements.append(replacement)
	if _world.replace_region_states(replacements) != OK:
		result.error = ERR_INVALID_DATA
		return result
	for replacement in replacements:
		changed_region_ids.append(replacement.region_id)
	_orders = next_orders
	_current_date = next
	_month_finances = candidate_period
	_budget = candidate_budget.value
	_step_index += 1
	_days_in_period += 1
	result.success = true
	result.step_index = _step_index
	result.current_date = next
	result.month_closed = closes_month
	result.year_closed = previous.substr(0, 4) != next.substr(0, 4)
	if result.month_closed:
		_last_month_summary = {"year": previous.substr(0, 4).to_int(), "month": previous.substr(5, 2).to_int(),
			"end_date": previous, "days": _days_in_period, "step_index": _step_index}
		_month_finances.year = previous.substr(0, 4).to_int()
		_month_finances.month = previous.substr(5, 2).to_int()
		_last_month_finances = _month_finances.duplicate(true)
		_last_month_summary.merge(_last_month_finances, true)
		_last_region_migration = migration_plan.regions.duplicate(true)
		_last_country_migration = migration_plan.country.duplicate(true)
		_last_month_summary["migration"] = {"country": _last_country_migration.duplicate(true),
			"regions": _last_region_migration.duplicate(true),
			"flows": migration_plan.flows.duplicate(true)}
		_days_in_period = 0
		_month_finances = _new_finance_period(_budget)
		result.month_summary = _last_month_summary.duplicate(true)
		result["migration_summary"] = _last_month_summary.migration.duplicate(true)
	for order in progressed:
		investment_progressed.emit(order)
	for order in completed:
		investment_completed.emit(order)
	if not changed_region_ids.is_empty():
		regions_changed.emit(changed_region_ids.duplicate())
	date_changed.emit(next)
	if daily_income > 0:
		investment_budget_changed.emit(_country_id, _budget)
	economy_changed.emit(_country_id)
	if result.month_closed:
		month_closed.emit(_last_month_summary.duplicate(true))
		migration_changed.emit(_last_month_summary.migration.duplicate(true))
	if result.year_closed:
		year_closed.emit(previous.substr(0, 4).to_int())
	return result


func step() -> Dictionary:
	return execute_command({"type": "step"})
