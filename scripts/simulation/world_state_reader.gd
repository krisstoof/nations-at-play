extends RefCounted

var _world
var _engine: WeakRef


func _init(world, engine) -> void:
	_world = world
	_engine = weakref(engine)


func get_region_state(id: String):
	return _world.get_region_state(id)


func get_territorial_control(area_id: String) -> Dictionary:
	return _world.get_territorial_control(area_id).duplicate(true)


func get_control_change_history(region_id := "") -> Array[Dictionary]:
	return _world.get_control_change_history(region_id)


func get_region_population(id: String):
	var state = _world.get_region_state(id)
	return state.population.total_population if state != null and state.population != null else null


func get_infrastructure_index(id: String):
	var state = _world.get_region_state(id)
	return state.infrastructure_index if state != null else null


func get_investment_budget(country_id: String):
	var engine = _engine.get_ref()
	return engine.get_investment_budget(country_id) if engine != null else null


func get_active_investment(region_id: String) -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_active_investment(region_id) if engine != null else {}


func get_active_investments(country_id: String) -> Array:
	var engine = _engine.get_ref()
	return engine.get_active_investments(country_id) if engine != null else []


func quote_infrastructure_investment(command: Dictionary) -> Dictionary:
	var engine = _engine.get_ref()
	return engine.quote_infrastructure_investment(command).duplicate(true) if engine != null else {}


func get_latest_investment_completion_report(region_id: String) -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_latest_investment_completion_report(region_id) if engine != null else {}


func get_active_region_ids() -> Array[String]:
	return _world.get_active_region_ids()


func aggregate_population(id: String) -> Dictionary:
	return _world.aggregate_population(id)


func get_step_index():
	var engine = _engine.get_ref()
	return engine.get_step_index() if engine != null else null


func get_current_date():
	var engine = _engine.get_ref()
	return engine.get_current_date() if engine != null else null


func get_region_economy(region_id: String) -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_region_economy(region_id).duplicate(true) if engine != null else {}


func get_country_economy(country_id: String) -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_country_economy(country_id).duplicate(true) if engine != null else {}


func get_country_finances(country_id: String) -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_country_finances(country_id).duplicate(true) if engine != null else {}


func get_current_month_finances(country_id: String) -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_current_month_finances(country_id).duplicate(true) if engine != null else {}


func get_last_month_finances(country_id: String) -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_last_month_finances(country_id).duplicate(true) if engine != null else {}


func get_last_month_summary() -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_last_month_summary().duplicate(true) if engine != null else {}


func get_last_annual_report() -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_last_annual_report().duplicate(true) if engine != null else {}


func get_region_demography(region_id: String) -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_region_demography(region_id).duplicate(true) if engine != null else {}


func get_migration_config() -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_migration_config() if engine != null else {}


func get_development_program() -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_development_program() if engine != null else {}


func get_internal_politics_state() -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_internal_politics_state() if engine != null else {}


func quote_administrative_decision() -> Dictionary:
	var engine = _engine.get_ref()
	return engine.quote_administrative_decision().duplicate(true) if engine != null else {}


func get_administrative_decision_history() -> Array[Dictionary]:
	var engine = _engine.get_ref()
	return engine.get_administrative_decision_history() if engine != null else []


func get_last_administrative_decision() -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_last_administrative_decision() if engine != null else {}


func get_region_attractiveness(region_id: String):
	var engine = _engine.get_ref()
	return engine.get_region_attractiveness(region_id) if engine != null else null


func get_region_housing(region_id: String) -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_region_housing(region_id).duplicate(true) if engine != null else {}


func get_last_region_migration(region_id: String) -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_last_region_migration(region_id).duplicate(true) if engine != null else {}


func get_last_country_migration(country_id: String) -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_last_country_migration(country_id).duplicate(true) if engine != null else {}


func get_regional_problem_signals() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var engine = _engine.get_ref()
	if engine == null:
		return result
	for signal_record: Dictionary in engine.get_regional_problem_signals():
		result.append(signal_record.duplicate(true))
	return result


func get_last_regional_problem_signal_changes() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var engine = _engine.get_ref()
	if engine == null:
		return result
	for change: Dictionary in engine.get_last_regional_problem_signal_changes():
		result.append(change.duplicate(true))
	return result


## Uses the saved close date and elapsed days, including a partial first month.
func get_last_population_period() -> Dictionary:
	var engine = _engine.get_ref()
	return engine.get_last_population_period() if engine != null else {}
