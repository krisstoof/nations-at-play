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

const Initializer = preload("res://scripts/simulation/scenario_initializer.gd")
const Reader = preload("res://scripts/simulation/world_state_reader.gd")
const Calendar = preload("res://scripts/simulation/simulation_calendar.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const InvestmentOrder = preload("res://scripts/domain/world/infrastructure_investment_order.gd")
const Economy = preload("res://scripts/simulation/regional_economy_calculator.gd")
const EconomyConfig = preload("res://scripts/simulation/economy_config.gd")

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


func initialize(catalog, config: Dictionary) -> Error:
	if _world != null:
		return ERR_ALREADY_IN_USE
	if not InvestmentConfig.is_valid():
		return ERR_INVALID_DATA
	var economy_values: Variant = config.get("economy", EconomyConfig.defaults())
	if not economy_values is Dictionary or not EconomyConfig.is_valid(economy_values):
		return ERR_INVALID_PARAMETER
	var result := Initializer.create(catalog, config)
	if result.error != OK:
		return result.error
	_world = result.world
	_catalog = catalog
	_country_id = config.country_id
	_budget = InvestmentConfig.INITIAL_BUDGET_PLN
	_scenario_id = config.scenario_id
	_start_date = config.start_date
	_current_date = _start_date
	_economy_config = economy_values.duplicate(true)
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


func get_country_finances(country_id: String) -> Dictionary:
	if _world == null or country_id != _country_id:
		return {}
	return {"investment_budget_pln": _budget,
		"daily_investment_forecast_pln": get_country_economy(country_id).daily_investment_contribution_pln}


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
	var replacements: Array = []
	var next_orders := _orders.duplicate(true)
	var order_region_ids := _orders.keys()
	order_region_ids.sort()
	for id in order_region_ids:
		var order: Dictionary = next_orders[id]
		order.completed_days += 1
		if order.completed_days == order.duration_days:
			var state = _world.get_region_state(id)
			if state == null or not state.active_order_ids.has(order.order_id):
				result.error = ERR_INVALID_DATA
				return result
			var order_ids: Array[String] = state.active_order_ids
			order_ids.erase(order.order_id)
			var replacement = RegionState.new(id, state.territorial_control,
				state.infrastructure_index + order.infrastructure_gain, state.population, order_ids)
			replacements.append(replacement)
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
	if closes_month:
		var expected_close := _checked_add(candidate_period.opening_balance_pln, candidate_period.net_change_pln)
		if not expected_close.success or expected_close.value != candidate_period.closing_balance_pln:
			result.error = ERR_INVALID_DATA
			return result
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
		_days_in_period = 0
		_month_finances = _new_finance_period(_budget)
		result.month_summary = _last_month_summary.duplicate(true)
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
	if result.year_closed:
		year_closed.emit(previous.substr(0, 4).to_int())
	return result


func step() -> Dictionary:
	return execute_command({"type": "step"})
