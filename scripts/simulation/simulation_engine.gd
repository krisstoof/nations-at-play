extends RefCounted

const GeographicNameResolver = preload("res://scripts/data/geographic_name_resolver.gd")

signal regions_changed(region_ids: Array[String])
signal date_changed(date: String)
signal month_closed(summary: Dictionary)
signal year_closed(year: int)
signal annual_report_closed(report: Dictionary)
signal investment_started(order: Dictionary)
signal investment_progressed(order: Dictionary)
signal investment_completed(order: Dictionary)
signal investment_report_created(report: Dictionary)
signal investment_cancelled(order: Dictionary, report: Dictionary)
signal investment_budget_changed(country_id: String, budget: int)
signal economy_changed(country_id: String)
signal migration_changed(summary: Dictionary)
signal development_program_changed(program: Dictionary)
signal political_assessment_changed(assessment: Dictionary)
signal diplomacy_changed(state: Dictionary)
signal operational_warfare_changed(state: Dictionary)
signal ai_mandate_changed(mandate: Dictionary)
signal ai_decision_recorded(decision: Dictionary)
signal territorial_control_changed(change: Dictionary)

const Initializer = preload("res://scripts/simulation/scenario_initializer.gd")
const Reader = preload("res://scripts/simulation/world_state_reader.gd")
const Calendar = preload("res://scripts/simulation/simulation_calendar.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const MaintenanceConfig = preload("res://scripts/simulation/infrastructure_maintenance_config.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const TerritorialControl = preload("res://scripts/domain/politics/territorial_control.gd")
const InvestmentOrder = preload("res://scripts/domain/world/infrastructure_investment_order.gd")
const Economy = preload("res://scripts/simulation/regional_economy_calculator.gd")
const EconomyConfig = preload("res://scripts/simulation/economy_config.gd")
const MigrationConfig = preload("res://scripts/simulation/migration_config.gd")
const MigrationPlanner = preload("res://scripts/simulation/migration_planner.gd")
const DemographyState = preload("res://scripts/domain/demography/regional_demography_state.gd")
const PopulationState = preload("res://scripts/domain/population/population_state.gd")
const Attractiveness = preload("res://scripts/simulation/regional_attractiveness_calculator.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const InvestmentReport = preload("res://scripts/domain/world/investment_completion_report.gd")
const InvestmentCancellationReport = preload("res://scripts/domain/world/investment_cancellation_report.gd")
const MonthlyCountryReport = preload("res://scripts/domain/world/monthly_country_report.gd")
const AnnualCountryReport = preload("res://scripts/domain/world/annual_country_report.gd")
const DevelopmentProgram = preload("res://scripts/domain/world/development_program.gd")
const RegionalProblemSignalMonitor = preload("res://scripts/simulation/regional_problem_signal_monitor.gd")
const PoliticalAssessment = preload("res://scripts/domain/politics/internal_policy_assessment.gd")
const DiplomacySystem = preload("res://scripts/simulation/diplomacy_system.gd")
const StrategicAiPolicy = preload("res://scripts/simulation/strategic_ai_policy.gd")
const OperationalWarfareSystem = preload("res://scripts/simulation/operational_warfare_system.gd")

const POLICY_HOUSING_SCALE := "MEDIUM"
const POLICY_ALTERNATIVE_SCALE := "LARGE"

var _world
var _reader
var _step_index := 0
var _scenario_id := ""
var _start_date := ""
var _current_date := ""
var _days_in_period := 0
var _last_month_summary := {}
var _annual_report_state := {}
var _catalog
var _country_id := ""
var _budget: int = 0
var _orders := {}
var _investment_scale_catalog := {}
var _initialization_investment_scale_overrides := {}
var _scenario_config := {}
var _investment_completion_reports: Array[InvestmentReport] = []
var _investment_cancellation_reports: Array[InvestmentCancellationReport] = []
var _next_order_id := 1
var _month_finances := {}
var _last_month_finances := {}
var _month_regional_production := {}
var _month_completed_projects: Array[Dictionary] = []
var _month_report_elapsed_days := 0
var _month_report_data_complete := true
var _development_program := {}
var _development_program_sequence := 0
var _political_assessment_state := {}
var _diplomacy_system: DiplomacySystem
var _operational_warfare_system: OperationalWarfareSystem
var _strategic_ai_state := {}
var _processing_strategic_ai_mandate := false
var _economy_config := {}
var _maintenance_config := {}
var _migration_config := {}
var _regional_problem_signal_config := {}
var _active_regional_problem_signals: Array[Dictionary] = []
var _demography_states := {}
var _last_region_migration := {}
var _last_country_migration := {}
var _performance_diagnostics_enabled := false
var _diagnostic_step_count := 0
var _diagnostic_step_total_usec := 0
var _diagnostic_step_max_usec := 0


func initialize(catalog, config: Dictionary,
		investment_scale_overrides: Dictionary = {}) -> Error:
	if _world != null:
		return ERR_ALREADY_IN_USE
	if not InvestmentConfig.is_valid():
		return ERR_INVALID_DATA
	var investment_scale_catalog: Dictionary = InvestmentConfig.resolve_scale_overrides(
		investment_scale_overrides)
	if investment_scale_catalog.is_empty():
		return ERR_INVALID_PARAMETER
	var economy_values: Variant = config.get("economy", EconomyConfig.defaults())
	if not economy_values is Dictionary or not EconomyConfig.is_valid(economy_values):
		return ERR_INVALID_PARAMETER
	var maintenance_values: Variant = config.get("infrastructure_maintenance", MaintenanceConfig.defaults())
	if not maintenance_values is Dictionary or not MaintenanceConfig.is_valid(maintenance_values):
		return ERR_INVALID_PARAMETER
	var migration_values: Variant = config.get("migration", MigrationConfig.defaults())
	var regional_signal_values: Variant = config.get("regional_problem_signals",
		RegionalProblemSignalMonitor.defaults())
	var housing_overrides: Variant = config.get("housing_capacity_overrides", {})
	var strategic_ai_seed: Variant = config.get("strategic_ai_seed", 1)
	var strategic_ai_profile_overrides: Variant = config.get("strategic_ai_profiles", {})
	var operational_warfare_config: Variant = config.get("operational_warfare", {})
	var normalized_migration: Dictionary = {}
	if migration_values is Dictionary:
		normalized_migration = MigrationConfig.normalize(migration_values)
	if normalized_migration.is_empty() or not housing_overrides is Dictionary \
			or not regional_signal_values is Dictionary \
			or not RegionalProblemSignalMonitor.is_valid_config(regional_signal_values) \
			or not strategic_ai_seed is int or not strategic_ai_profile_overrides is Dictionary \
			or not operational_warfare_config is Dictionary:
		return ERR_INVALID_PARAMETER
	for override_id in housing_overrides:
		if not override_id is String or not housing_overrides[override_id] is int \
				or housing_overrides[override_id] < 0:
			return ERR_INVALID_PARAMETER
	var result := Initializer.create(catalog, config)
	if result.error != OK:
		return result.error
	var candidate_migration_config: Dictionary = normalized_migration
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
	var country_ids: Array[String] = catalog.get_country_ids()
	var candidate_strategic_ai_state := StrategicAiPolicy.create_state(country_ids,
		strategic_ai_seed)
	if candidate_strategic_ai_state.is_empty():
		return ERR_INVALID_PARAMETER
	var ai_profiles: Dictionary = candidate_strategic_ai_state.profiles
	for country_id_value in strategic_ai_profile_overrides:
		if not country_id_value is String or not ai_profiles.has(country_id_value) \
				or not StrategicAiPolicy.is_valid_profile(strategic_ai_profile_overrides[country_id_value]) \
				or strategic_ai_profile_overrides[country_id_value].country_id != country_id_value:
			return ERR_INVALID_PARAMETER
		ai_profiles[country_id_value] = strategic_ai_profile_overrides[country_id_value].duplicate(true)
	candidate_strategic_ai_state["profiles"] = ai_profiles
	_world = initialized_world
	_catalog = catalog
	_investment_scale_catalog = investment_scale_catalog
	_initialization_investment_scale_overrides = investment_scale_overrides.duplicate(true)
	_scenario_config = config.duplicate(true)
	_country_id = config.country_id
	_budget = InvestmentConfig.INITIAL_BUDGET_PLN
	_scenario_id = config.scenario_id
	_start_date = config.start_date
	_current_date = _start_date
	_economy_config = economy_values.duplicate(true)
	_maintenance_config = maintenance_values.duplicate(true)
	_migration_config = candidate_migration_config
	_regional_problem_signal_config = regional_signal_values.duplicate(true)
	_active_regional_problem_signals.clear()
	_demography_states = demography
	_month_finances = _new_finance_period(_budget)
	_investment_completion_reports.clear()
	_investment_cancellation_reports.clear()
	_month_regional_production = {}
	_month_completed_projects.clear()
	_month_report_elapsed_days = 0
	_month_report_data_complete = true
	var opening_regions := _build_annual_region_snapshot(_current_region_states(), _economy_config)
	_annual_report_state = AnnualCountryReport.create_state(
		_current_date.substr(0, 4).to_int(), _current_date, _budget, opening_regions)
	_political_assessment_state = _create_political_assessment_state()
	_strategic_ai_state = candidate_strategic_ai_state
	_diplomacy_system = DiplomacySystem.new()
	if _diplomacy_system.initialize(_catalog, _country_id, _current_date) != OK:
		return ERR_INVALID_DATA
	_operational_warfare_system = OperationalWarfareSystem.new()
	if _operational_warfare_system.initialize(_catalog, _country_id, active_ids,
			operational_warfare_config) != OK:
		return ERR_INVALID_DATA
	_reader = Reader.new(_world, self)
	return OK


func is_initialized() -> bool:
	return _world != null


func get_reader():
	return _reader


func get_step_index() -> int:
	return _step_index


## Opt-in timing for controlled profiling; disabled in normal play.
func set_performance_diagnostics_enabled(enabled: bool) -> void:
	_performance_diagnostics_enabled = enabled


func reset_performance_diagnostics() -> void:
	_diagnostic_step_count = 0
	_diagnostic_step_total_usec = 0
	_diagnostic_step_max_usec = 0


func get_performance_diagnostics() -> Dictionary:
	return {"step_count": _diagnostic_step_count,
		"total_step_usec": _diagnostic_step_total_usec,
		"mean_step_usec": float(_diagnostic_step_total_usec) / _diagnostic_step_count \
			if _diagnostic_step_count > 0 else 0.0,
		"max_step_usec": _diagnostic_step_max_usec}


func get_active_region_ids() -> Array[String]:
	if _world != null:
		return _world.get_active_region_ids()
	var ids: Array[String] = []
	return ids


func get_scenario_id() -> String:
	return _scenario_id


func get_country_id() -> String:
	return _country_id


## Shared command path for diplomacy and operational conflict outcomes.
func apply_territorial_control_change(command: Dictionary) -> Error:
	if _world == null or not command.has_all(["region_id", "owner_country_id",
			"controller_country_id", "is_disputed", "reason_id"]):
		return ERR_INVALID_PARAMETER
	var region_id: Variant = command.get("region_id")
	var owner_country_id: Variant = command.get("owner_country_id")
	var controller_country_id: Variant = command.get("controller_country_id")
	var is_disputed: Variant = command.get("is_disputed")
	var reason_id: Variant = command.get("reason_id")
	if not region_id is String or not owner_country_id is String \
			or not controller_country_id is String or not is_disputed is bool \
			or not reason_id is String:
		return ERR_INVALID_PARAMETER
	var replacement := TerritorialControl.new(owner_country_id, controller_country_id, is_disputed)
	var error: Error = _world.apply_territorial_control_change(region_id, replacement,
		_current_date, reason_id)
	if error != OK:
		return error
	var changes: Array[Dictionary] = _world.get_control_change_history(region_id)
	var change: Dictionary = changes.back()
	var changed_region_ids: Array[String] = [region_id]
	regions_changed.emit(changed_region_ids)
	territorial_control_changed.emit(change.duplicate(true))
	return OK


func get_strategic_ai_profile(country_id: String) -> Dictionary:
	return _strategic_ai_state.get("profiles", {}).get(country_id, {}).duplicate(true)


func get_strategic_ai_profiles() -> Dictionary:
	return _strategic_ai_state.get("profiles", {}).duplicate(true)


func get_strategic_ai_mandate() -> Dictionary:
	return _strategic_ai_state.get("active_mandate", {}).duplicate(true)


func get_strategic_ai_decision_history() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for decision: Dictionary in _strategic_ai_state.get("decision_history", []):
		result.append(decision.duplicate(true))
	return result


func create_strategic_ai_mandate(mandate: Dictionary) -> Dictionary:
	if _world == null or _strategic_ai_state.is_empty():
		return {"success": false, "reason": "uninitialized"}
	if mandate.size() != 5 or not mandate.has_all(["goal_id", "region_id", "executor_id",
			"limit_pln", "deadline_date"]):
		return {"success": false, "reason": "invalid_mandate"}
	var current: Dictionary = get_strategic_ai_mandate()
	if current.get("status", "") in ["PENDING", "WAITING_FOR_RESOURCES"]:
		return {"success": false, "reason": "mandate_already_active"}
	var profile: Dictionary = get_strategic_ai_profile(_country_id)
	var candidate := mandate.duplicate(true)
	if not StrategicAiPolicy.is_valid_mandate(candidate, profile, _current_date) \
			or candidate.deadline_date < _current_date:
		return {"success": false, "reason": "invalid_mandate"}
	var quote := quote_administrative_decision()
	if not quote.get("available", false) \
			or candidate.region_id not in [str(quote.get("housing_region_id", "")),
				str(quote.get("alternative_region_id", ""))]:
		return {"success": false, "reason": "region_not_available"}
	var mandate_sequence: int = int(_strategic_ai_state.get("mandate_sequence", 0)) + 1
	if mandate_sequence > 99999999:
		return {"success": false, "reason": "mandate_id_limit"}
	candidate["mandate_id"] = "ai-mandate-%08d" % mandate_sequence
	candidate["country_id"] = _country_id
	candidate["created_date"] = _current_date
	candidate["status"] = "PENDING"
	candidate["last_wait_reason"] = ""
	candidate["decision_id"] = ""
	_strategic_ai_state["mandate_sequence"] = mandate_sequence
	_strategic_ai_state["active_mandate"] = candidate
	ai_mandate_changed.emit(candidate.duplicate(true))
	return {"success": true, "mandate": candidate.duplicate(true)}


func cancel_strategic_ai_mandate() -> Dictionary:
	var mandate: Dictionary = get_strategic_ai_mandate()
	if mandate.get("status", "") not in ["PENDING", "WAITING_FOR_RESOURCES"]:
		return {"success": false, "reason": "no_active_mandate"}
	mandate["status"] = "CANCELLED"
	mandate["last_wait_reason"] = "cancelled_by_player"
	_strategic_ai_state["active_mandate"] = mandate
	ai_mandate_changed.emit(mandate.duplicate(true))
	return {"success": true, "mandate": mandate.duplicate(true)}


func get_development_program() -> Dictionary:
	return _development_program.duplicate(true)


func get_internal_politics_state() -> Dictionary:
	var result: Variant = PoliticalAssessment.canonicalize(_political_assessment_state)
	return result if result is Dictionary else {}


func get_administrative_decision_history() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for decision: Dictionary in _political_assessment_state.get("decision_history", []):
		var normalized: Variant = PoliticalAssessment.canonicalize(decision)
		if normalized is Dictionary:
			result.append(normalized)
	return result


func get_last_administrative_decision() -> Dictionary:
	var history: Array = _political_assessment_state.get("decision_history", [])
	if history.is_empty() or not history.back() is Dictionary:
		return {}
	var result: Variant = PoliticalAssessment.canonicalize(history.back())
	return result if result is Dictionary else {}


func get_diplomatic_relationship(country_a_id: String, country_b_id: String) -> Dictionary:
	return _diplomacy_system.get_relationship(country_a_id, country_b_id) \
		if _diplomacy_system != null else {}


func get_diplomatic_relationship_history(country_a_id: String,
		country_b_id: String) -> Array[Dictionary]:
	return _diplomacy_system.get_relationship_history(country_a_id, country_b_id) \
		if _diplomacy_system != null else []


func get_diplomatic_offers() -> Array[Dictionary]:
	return _diplomacy_system.get_offers() if _diplomacy_system != null else []


func get_diplomatic_agreements() -> Array[Dictionary]:
	return _diplomacy_system.get_agreements() if _diplomacy_system != null else []


func get_active_diplomatic_agreements() -> Array[Dictionary]:
	return _diplomacy_system.get_active_agreements() if _diplomacy_system != null else []


func get_active_alliance_country_ids() -> Array[String]:
	return _diplomacy_system.get_active_alliance_country_ids() \
		if _diplomacy_system != null else []


func get_operational_warfare_configuration() -> Dictionary:
	return _operational_warfare_system.get_public_configuration() \
		if _operational_warfare_system != null else {"configured": false}


func get_operational_warfare_state() -> Dictionary:
	return _operational_warfare_system.get_state() \
		if _operational_warfare_system != null else {"configured": false, "orders": [], "front_orders": []}


func get_operational_warfare_orders() -> Array[Dictionary]:
	return _operational_warfare_system.get_orders() \
		if _operational_warfare_system != null else []


func get_operational_front_orders() -> Array[Dictionary]:
	return _operational_warfare_system.get_front_orders() \
		if _operational_warfare_system != null else []


func quote_operational_order(command: Dictionary) -> Dictionary:
	if _operational_warfare_system == null or _world == null:
		return {"available": false, "reason": "conflict_not_configured"}
	var target_id: Variant = command.get("target_region_id")
	var target_state: RegionState = _world.get_region_state(target_id) \
		if target_id is String else null
	var controller := target_state.territorial_control.controller_country_id \
		if target_state != null else ""
	return _operational_warfare_system.quote_operation(command, controller)


func create_diplomatic_offer(recipient_country_id: String, terms: Dictionary) -> Dictionary:
	if _world == null or _diplomacy_system == null:
		return {"success": false, "reason": "uninitialized"}
	if not terms.get("cost_pln") is int or int(terms.cost_pln) > _budget:
		return {"success": false, "reason": "insufficient_funds"}
	var result := _diplomacy_system.create_offer(_country_id, recipient_country_id,
		terms, _current_date)
	if result.get("success", false):
		_diplomacy_state_changed()
	return result


func get_diplomatic_ai_recommendation(offer_id: String) -> Dictionary:
	return _diplomacy_system.get_ai_recommendation(offer_id) \
		if _diplomacy_system != null else {"success": false, "reason": "uninitialized"}


func resolve_diplomatic_offer_for_ai(offer_id: String) -> Dictionary:
	if _diplomacy_system == null:
		return {"success": false, "reason": "uninitialized"}
	var offer := _diplomacy_system.get_offer(offer_id)
	if offer.is_empty():
		return {"success": false, "reason": "offer_not_pending"}
	if offer.get("recipient_country_id") == _country_id:
		return {"success": false, "reason": "ai_cannot_answer_for_player"}
	if offer.get("status") != DiplomacySystem.OFFER_PENDING:
		return {"success": false, "reason": "offer_not_pending"}
	var previous_decision: Dictionary = {}
	var decision_history: Array[Dictionary] = get_strategic_ai_decision_history()
	for history_index in range(decision_history.size() - 1, -1, -1):
		var saved_decision: Dictionary = decision_history[history_index]
		if str(saved_decision.get("source_id", "")) == offer_id:
			previous_decision = saved_decision
			break
	if not previous_decision.is_empty() and str(previous_decision.get("outcome", "")) != "WAITED":
		return {"success": false, "reason": "ai_decision_already_recorded",
			"decision": previous_decision}
	var recommendation := _diplomacy_system.get_ai_recommendation(offer_id)
	if not recommendation.get("success", false):
		return recommendation
	var response := str(recommendation.get("response", ""))
	var action_id := "diplomacy_accept" if response == DiplomacySystem.OFFER_ACCEPTED else \
		"diplomacy_reject" if response == DiplomacySystem.OFFER_REJECTED else \
		"diplomacy_counter" if response == "COUNTEROFFER" else ""
	if action_id.is_empty():
		return {"success": false, "reason": "invalid_ai_recommendation"}
	var goal_impacts := _diplomatic_ai_goal_impacts(response,
		str(recommendation.get("reason_id", "")))
	var accepted_cost := int(offer.get("terms", {}).get("cost_pln", 0)) \
		if response == DiplomacySystem.OFFER_ACCEPTED else 0
	var profile: Dictionary = get_strategic_ai_profile(str(offer.recipient_country_id))
	var candidate := {"action_id": action_id, "region_id": "",
		"executor_id": "foreign_ministry", "cost_pln": accepted_cost,
		"permitted": true, "risk_score": 10,
		"goal_impacts": goal_impacts, "response": response,
		"counter_terms": recommendation.get("counter_terms", {}).duplicate(true)}
	var wait_action := {"action_id": "wait", "region_id": "", "cost_pln": 0,
		"permitted": true, "risk_score": 0,
		"goal_impacts": {StrategicAiPolicy.GOAL_SOCIAL_STABILITY: 50,
			StrategicAiPolicy.GOAL_REGIONAL_DEVELOPMENT: 50,
			StrategicAiPolicy.GOAL_DIPLOMATIC_SECURITY: 50}}
	var country_id := str(offer.get("recipient_country_id", ""))
	var rng_before: int = int(_strategic_ai_state.get("rng_state", 1))
	var plan := StrategicAiPolicy.plan(profile, [candidate, wait_action], _budget,
		{}, _current_date, rng_before)
	if not plan.get("success", false):
		return {"success": false, "reason": "invalid_ai_plan"}
	var selected: Dictionary = plan.get("selected_action", {})
	var rng_after: int = int(plan.get("rng_state", rng_before))
	var goal_id := str(plan.get("goal_id", ""))
	var rationale := _diplomatic_ai_rationale(goal_id, recommendation, selected)
	var alternative: Dictionary = plan.get("rejected_alternative", {})
	var wait_signature := ""
	var decision_rng_after := rng_after
	if selected.get("action_id", "") == "wait":
		var wait_reason := "insufficient_resources" \
			if candidate.cost_pln > _budget else "lower_score_than_wait"
		wait_signature = _diplomatic_ai_wait_signature(offer, recommendation,
			wait_reason)
		if previous_decision.get("outcome", "") == "WAITED" \
				and str(previous_decision.get("wait_signature", "")) == wait_signature:
			return {"success": false, "reason": "ai_decision_waiting", "pending": true,
				"decision": previous_decision}
		alternative = {"action_id": action_id, "reason": wait_reason,
			"cost_pln": accepted_cost}
		var waited_decision := _append_strategic_ai_decision(country_id, goal_id,
			wait_action, "WAITED", rationale, alternative, 0, int(selected.get("score", 0)),
			rng_before, rng_before, "", offer_id, wait_signature)
		if not waited_decision.is_empty():
			ai_decision_recorded.emit(waited_decision.duplicate(true))
		return {"success": false, "reason": wait_reason, "pending": true,
			"decision": waited_decision}
	var applied := _apply_diplomatic_response(offer_id, country_id, response,
		recommendation.get("counter_terms", {}), str(recommendation.get("reason_id", "")))
	var outcome := "EXECUTED" if applied.get("success", false) else "BLOCKED"
	var applied_reason := str(applied.get("reason", ""))
	if not applied.get("success", false):
		var remaining_offer: Dictionary = _diplomacy_system.get_offer(offer_id)
		if remaining_offer.get("status", "") == DiplomacySystem.OFFER_PENDING:
			outcome = "WAITED"
			wait_signature = _diplomatic_ai_wait_signature(offer, recommendation,
				applied_reason if not applied_reason.is_empty() else "action_not_applied")
			if previous_decision.get("outcome", "") == "WAITED" \
					and str(previous_decision.get("wait_signature", "")) == wait_signature:
				return {"success": false, "reason": "ai_decision_waiting", "pending": true,
					"decision": previous_decision}
			decision_rng_after = rng_before
	if outcome != "WAITED":
		_strategic_ai_state["rng_state"] = rng_after
	var decision_rationale := rationale
	if not applied.get("success", false):
		decision_rationale += " %s" % _diplomatic_ai_wait_reason_text(applied_reason)
	var decision := _append_strategic_ai_decision(country_id, goal_id, selected,
		outcome, decision_rationale,
		alternative, accepted_cost if outcome == "EXECUTED" else 0,
		int(selected.get("score", 0)), rng_before, decision_rng_after, "", offer_id,
		wait_signature)
	if not decision.is_empty():
		ai_decision_recorded.emit(decision.duplicate(true))
		applied["decision"] = decision
	return applied


func _process_pending_strategic_ai_diplomatic_offers() -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if _diplomacy_system == null:
		return results
	for offer: Dictionary in _diplomacy_system.get_offers():
		if offer.get("status", "") != DiplomacySystem.OFFER_PENDING \
				or str(offer.get("recipient_country_id", "")) == _country_id:
			continue
		var result := resolve_diplomatic_offer_for_ai(str(offer.get("offer_id", "")))
		if str(result.get("reason", "")) != "ai_decision_waiting":
			results.append({"offer_id": str(offer.get("offer_id", "")), "result": result})
	return results


func respond_to_diplomatic_offer(offer_id: String, response: String,
		counter_terms: Dictionary = {}) -> Dictionary:
	var result := _apply_diplomatic_response(offer_id, _country_id, response,
		counter_terms, "responded_by_player")
	if not result.get("success", false) or response != "COUNTEROFFER":
		return result
	var counter_offer: Dictionary = result.get("counter_offer", {})
	if counter_offer.is_empty() or counter_offer.get("sender_country_id") != _country_id:
		return result
	var ai_result := resolve_diplomatic_offer_for_ai(str(counter_offer.offer_id))
	result["recipient_response"] = ai_result.duplicate(true)
	return result


func _apply_diplomatic_response(offer_id: String, actor_country_id: String,
		response: String, counter_terms: Dictionary, reason_id: String) -> Dictionary:
	if _diplomacy_system == null:
		return {"success": false, "reason": "uninitialized"}
	var offer := _diplomacy_system.get_offer(offer_id)
	if offer.is_empty() or offer.get("status") != DiplomacySystem.OFFER_PENDING:
		return {"success": false, "reason": "offer_not_pending"}
	var cost := int(offer.get("terms", {}).get("cost_pln", 0)) \
		if response == DiplomacySystem.OFFER_ACCEPTED else 0
	if cost > 0 and not _can_record_diplomatic_cost(cost):
		return {"success": false, "reason": "insufficient_funds"}
	var result := _diplomacy_system.respond_to_offer(offer_id, actor_country_id,
		response, _current_date, _budget, counter_terms, reason_id)
	if not result.get("success", false):
		return result
	if cost > 0:
		_record_diplomatic_cost(cost)
	_diplomacy_state_changed()
	return result


func _can_record_diplomatic_cost(cost_pln: int) -> bool:
	if cost_pln < 0 or cost_pln > _budget or not _month_finances.has("diplomatic_expenses_pln"):
		return false
	var expense := _checked_add(_month_finances.diplomatic_expenses_pln, cost_pln)
	var net := _checked_add(_month_finances.net_change_pln, -cost_pln)
	var balance := _checked_add(_month_finances.opening_balance_pln,
		net.value if net.success else 0)
	return expense.success and net.success and balance.success and balance.value == _budget - cost_pln


func _record_diplomatic_cost(cost_pln: int) -> void:
	_month_finances.diplomatic_expenses_pln += cost_pln
	_month_finances.net_change_pln -= cost_pln
	_budget -= cost_pln
	_month_finances.closing_balance_pln = _budget
	investment_budget_changed.emit(_country_id, _budget)


func _diplomacy_state_changed() -> void:
	diplomacy_changed.emit(_diplomacy_system.export_save_state())


func get_region_name(region_id: String) -> String:
	if _catalog == null:
		return ""
	var definition = _catalog.get_region(region_id)
	if definition == null:
		return ""
	return GeographicNameResolver.region_name(definition)


func get_start_date() -> String:
	return _start_date


func get_current_date() -> String:
	return _current_date


func _create_political_assessment_state() -> Dictionary:
	if _world == null:
		return {}
	var candidates: Array[Dictionary] = []
	for region_id in _world.get_active_region_ids():
		var definition = _catalog.get_region(region_id)
		var state: RegionState = _world.get_region_state(region_id)
		var demography_state: DemographyState = _demography_states.get(region_id)
		if definition == null or state == null or demography_state == null \
				or definition.admin_level != 1 \
				or state.territorial_control.controller_country_id != _country_id \
				or state.population == null or not demography_state.housing_capacity_people is int \
				or demography_state.housing_capacity_people <= 0 or not state.active_order_ids.is_empty():
			continue
		candidates.append({"region_id": region_id,
			"population": state.population.total_population,
			"housing_capacity": demography_state.housing_capacity_people,
			"housing_pressure": float(state.population.total_population)
				/ float(demography_state.housing_capacity_people),
			"infrastructure_index": state.infrastructure_index})
	if candidates.size() < 2:
		return {}
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(a.housing_pressure, b.housing_pressure):
			return a.housing_pressure > b.housing_pressure
		return a.region_id < b.region_id)
	var housing_candidate: Dictionary = candidates[0]
	var regional_candidates: Array[Dictionary] = []
	for candidate: Dictionary in candidates:
		if candidate.region_id != housing_candidate.region_id:
			regional_candidates.append(candidate)
	regional_candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.infrastructure_index != b.infrastructure_index:
			return a.infrastructure_index < b.infrastructure_index
		return a.region_id < b.region_id)
	var regional_candidate: Dictionary = regional_candidates[0]
	return PoliticalAssessment.create_state(housing_candidate.region_id,
		regional_candidate.region_id, _current_date, housing_candidate.population,
		housing_candidate.housing_capacity, regional_candidate.infrastructure_index)


func _find_policy_group(groups: Array, group_id: String) -> Dictionary:
	for group: Dictionary in groups:
		if group.get("group_id") == group_id:
			return group.duplicate(true)
	return {}


func quote_administrative_decision() -> Dictionary:
	var result := {"available": false, "reason": "decision_unavailable",
		"decision_id": PoliticalAssessment.DECISION_ID}
	if _world == null or _political_assessment_state.is_empty():
		result.reason = "uninitialized"
		return result
	var latest := get_last_administrative_decision()
	if latest.get("status") == "IN_PROGRESS":
		result.reason = "decision_in_progress"
		result["current_decision"] = latest
		return result
	var housing_region_id: String = str(_political_assessment_state.get("housing_region_id", ""))
	var regional_region_id: String = str(_political_assessment_state.get("regional_region_id", ""))
	if housing_region_id.is_empty() or regional_region_id.is_empty():
		result.reason = "regional_data_unavailable"
		return result
	var housing_command := {"type": "start_infrastructure_investment",
		"region_id": housing_region_id, "investment_type_id": "HOUSING",
		"scale": POLICY_HOUSING_SCALE}
	var alternative_command := {"type": "start_infrastructure_investment",
		"region_id": regional_region_id, "investment_type_id": "TRANSPORT",
		"scale": POLICY_ALTERNATIVE_SCALE}
	var housing_quote := quote_infrastructure_investment(housing_command)
	var alternative_quote := quote_infrastructure_investment(alternative_command)
	if not housing_quote.get("available", false):
		result.reason = str(housing_quote.get("reason", "housing_project_unavailable"))
		return result
	if not alternative_quote.get("available", false):
		result.reason = "alternative_unavailable:" + str(alternative_quote.get("reason", ""))
		result["housing_quote"] = housing_quote
		result["alternative_quote"] = alternative_quote
		return result
	var housing_state: RegionState = _world.get_region_state(housing_region_id)
	var regional_state: RegionState = _world.get_region_state(regional_region_id)
	if housing_state == null or regional_state == null \
			or housing_state.population == null \
			or not _demography_states[housing_region_id].housing_capacity_people is int:
		result.reason = "regional_data_unavailable"
		return result
	var housing_definition = _catalog.get_region(housing_region_id)
	var regional_definition = _catalog.get_region(regional_region_id)
	var would_delay_alternative: bool = _budget - int(housing_quote.cost_pln) \
		< int(alternative_quote.cost_pln)
	var current_groups: Array = _political_assessment_state.get("groups", []).duplicate(true)
	var housing_group := _find_policy_group(current_groups, PoliticalAssessment.HOUSING_GROUP_ID)
	var regional_group := _find_policy_group(current_groups, PoliticalAssessment.REGIONAL_GROUP_ID)
	var housing_after_score := PoliticalAssessment.satisfaction_for_housing(
		housing_state.population.total_population, int(housing_quote.predicted_housing_capacity_people))
	var regional_after_score := PoliticalAssessment.satisfaction_for_infrastructure(
		int(alternative_quote.predicted_index))
	var would_delay_housing: bool = _budget - int(alternative_quote.cost_pln) \
		< int(housing_quote.cost_pln)
	var current_housing_support := float(housing_group.get("support", 50.0))
	var current_regional_support := float(regional_group.get("support", 50.0))
	var housing_support_baseline := clampf(PoliticalAssessment.BASE_APPROVAL \
		+ (float(housing_group.get("satisfaction", 50.0)) - 50.0) * 0.1, 0.0, 100.0)
	var regional_support_baseline := clampf(PoliticalAssessment.BASE_APPROVAL \
		+ (float(regional_group.get("satisfaction", 50.0)) - 50.0) * 0.1, 0.0, 100.0)
	var housing_support_after_a_target := clampf(housing_support_baseline + 6.0, 0.0, 100.0)
	var regional_support_after_a_target := clampf(regional_support_baseline \
		+ (-6.0 if would_delay_alternative else 0.0), 0.0, 100.0)
	var housing_support_after_b_target := clampf(housing_support_baseline \
		+ (-6.0 if would_delay_housing else 0.0), 0.0, 100.0)
	var regional_support_after_b_target := clampf(regional_support_baseline + 6.0, 0.0, 100.0)
	var housing_support_change_a := housing_support_after_a_target - current_housing_support
	var regional_support_change_a := regional_support_after_a_target - current_regional_support
	var housing_support_change_b := housing_support_after_b_target - current_housing_support
	var regional_support_change_b := regional_support_after_b_target - current_regional_support
	var housing_support_after_a := clampf(current_housing_support + housing_support_change_a, 0.0, 100.0)
	var regional_support_after_a := clampf(current_regional_support + regional_support_change_a, 0.0, 100.0)
	var housing_support_after_b := clampf(current_housing_support + housing_support_change_b, 0.0, 100.0)
	var regional_support_after_b := clampf(current_regional_support + regional_support_change_b, 0.0, 100.0)
	var current_metrics: Dictionary = _political_assessment_state.get("metrics", {}).duplicate(true)
	var current_trust: float = float(current_metrics.get("trust", {}).get("score", 50.0))
	var housing_result := housing_quote.duplicate(true)
	housing_result["region_name"] = GeographicNameResolver.region_name(housing_definition) \
		if housing_definition != null else housing_region_id
	var alternative_result := alternative_quote.duplicate(true)
	alternative_result["region_name"] = GeographicNameResolver.region_name(regional_definition) \
		if regional_definition != null else regional_region_id
	var option_a_forecast := _build_policy_option_forecast("A",
		str(housing_quote.get("end_date", "")), housing_group, regional_group,
		housing_after_score, float(regional_group.get("satisfaction", 0.0)), housing_support_change_a,
		regional_support_change_a, current_trust,
		absf(housing_support_after_a - regional_support_after_a) >= PoliticalAssessment.TENSION_GAP_THRESHOLD,
		would_delay_alternative)
	var option_b_forecast := _build_policy_option_forecast("B",
		str(alternative_quote.get("end_date", "")), housing_group, regional_group,
		float(housing_group.get("satisfaction", 0.0)), regional_after_score,
		housing_support_change_b, regional_support_change_b, current_trust,
		absf(housing_support_after_b - regional_support_after_b) >= PoliticalAssessment.TENSION_GAP_THRESHOLD,
		would_delay_housing)
	result.merge({
		"available": true,
		"reason": "",
		"date": _current_date,
		"author": "player",
		"housing_region_id": housing_region_id,
		"housing_region_name": housing_result.region_name,
		"housing_quote": housing_result,
		"alternative_region_id": regional_region_id,
		"alternative_region_name": alternative_result.region_name,
		"alternative_quote": alternative_result,
		"current": {"groups": current_groups, "metrics": current_metrics},
		"forecast": {
			"option_a": option_a_forecast,
			"option_b": option_b_forecast,
			"alternative_delayed_by_choice": would_delay_alternative,
			"source": "existing_infrastructure_investment_command"
		}}, true)
	return result


func _build_policy_option_forecast(option_id: String, completion_date: String,
		housing_group: Dictionary, regional_group: Dictionary,
		housing_satisfaction_after: float, regional_satisfaction_after: float,
		housing_support_change: float, regional_support_change: float,
		current_trust: float, tension_after_seven_days: bool,
		alternative_delayed_by_choice: bool) -> Dictionary:
	var housing_support_after: float = clampf(
		float(housing_group.get("support", 50.0)) + housing_support_change, 0.0, 100.0)
	var regional_support_after: float = clampf(
		float(regional_group.get("support", 50.0)) + regional_support_change, 0.0, 100.0)
	var projected_tension_days := int(_political_assessment_state.get("tension_days", 0))
	if tension_after_seven_days:
		projected_tension_days += 7
	else:
		projected_tension_days = maxi(0, projected_tension_days - 7)
	var forecast_stability := maxf(0.0, PoliticalAssessment.BASE_STABILITY \
		- floori(float(projected_tension_days) / PoliticalAssessment.TENSION_DAYS_PER_STEP) \
		* PoliticalAssessment.TENSION_STABILITY_LOSS)
	var housing_reason := "Warunki mieszkaniowe pozostają bez zmian."
	if option_id == "A":
		housing_reason = "Projekt A zwiększy pojemność o 2 000 miejsc."
	elif alternative_delayed_by_choice:
		housing_reason = "Koszt projektu B czasowo blokuje dostępny projekt A."
	var regional_reason := "Warunki infrastrukturalne pozostają bez zmian."
	if option_id == "B":
		regional_reason = "Projekt B zwiększy indeks infrastruktury o 10 pkt."
	elif alternative_delayed_by_choice:
		regional_reason = "Koszt projektu A czasowo blokuje dostępny projekt B."
	var housing_forecast_support := clampf(
		float(housing_group.get("support", 50.0)) + housing_support_change, 0.0, 100.0)
	var regional_forecast_support := clampf(
		float(regional_group.get("support", 50.0)) + regional_support_change, 0.0, 100.0)
	return {
		"selected_option": option_id,
		"completion_date": completion_date,
		"group_support_changes": {
			PoliticalAssessment.HOUSING_GROUP_ID: housing_support_change,
			PoliticalAssessment.REGIONAL_GROUP_ID: regional_support_change},
		"approval_after_decision": (housing_support_after + regional_support_after) / 2.0,
		"trust_after_completion": minf(100.0, current_trust + 5.0),
		"stability_after_seven_tension_days": forecast_stability,
		"alternative_delayed_by_choice": alternative_delayed_by_choice,
		"groups": [
			{"group_id": PoliticalAssessment.HOUSING_GROUP_ID,
				"current_satisfaction": housing_group.get("satisfaction", 0.0),
				"after_satisfaction": housing_satisfaction_after,
				"support_change": housing_support_change,
				"forecast_support": housing_forecast_support,
				"reason": housing_reason},
			{"group_id": PoliticalAssessment.REGIONAL_GROUP_ID,
				"current_satisfaction": regional_group.get("satisfaction", 0.0),
				"after_satisfaction": regional_satisfaction_after,
				"support_change": regional_support_change,
				"forecast_support": regional_forecast_support,
				"reason": regional_reason}]
	}


func get_last_month_summary() -> Dictionary:
	var summary := _last_month_summary.duplicate(true)
	if not summary.is_empty() and not summary.has("period_start_date"):
		var end_date: String = str(summary.get("end_date", ""))
		var day_count: int = int(summary.get("days", 0))
		if DomainDate.is_valid(end_date) and day_count > 0:
			summary["period_start_date"] = "%s-%02d" % [
				end_date.substr(0, 7), end_date.substr(8, 2).to_int() - day_count + 1]
	return summary


func get_last_annual_report() -> Dictionary:
	return _annual_report_state.get("last_report", {}).duplicate(true)


func get_last_population_period() -> Dictionary:
	if _last_month_summary.is_empty():
		return {}
	var end_date: String = _last_month_summary.end_date
	var start_day: int = end_date.substr(8, 2).to_int() - int(_last_month_summary.days) + 1
	return {"start_date": "%s-%02d" % [end_date.substr(0, 7), start_day], "end_date": end_date}


func get_investment_completion_reports() -> Array[Dictionary]:
	var reports: Array[Dictionary] = []
	for report in _investment_completion_reports:
		reports.append(report.to_dictionary())
	return reports


func get_investment_cancellation_reports() -> Array[Dictionary]:
	var reports: Array[Dictionary] = []
	for report: InvestmentCancellationReport in _investment_cancellation_reports:
		reports.append(report.to_dictionary())
	return reports


func get_latest_investment_completion_report(region_id: String) -> Dictionary:
	if region_id.is_empty():
		return {}
	var latest: InvestmentReport
	for report: InvestmentReport in _investment_completion_reports:
		if report.region_id != region_id:
			continue
		if latest == null or report.completion_date > latest.completion_date \
				or (report.completion_date == latest.completion_date and report.report_id > latest.report_id):
			latest = report
	return latest.to_dictionary() if latest != null else {}


func has_all_investment_completion_reports(order_ids: Array, completion_date: String) -> bool:
	if order_ids.is_empty() or not DomainDate.is_valid(completion_date):
		return false
	var missing: Dictionary = {}
	for order_id in order_ids:
		if not order_id is String or order_id.is_empty():
			return false
		missing[order_id] = true
	for report: InvestmentReport in _investment_completion_reports:
		if report.completion_date == completion_date and missing.has(report.order_id):
			missing.erase(report.order_id)
			if missing.is_empty():
				return true
	return false


## Returns a detached, data-only representation of the mutable campaign state.
## Save code must use this API instead of reaching into private engine fields.
func export_save_state() -> Dictionary:
	if _world == null:
		return {}
	var regions: Array[Dictionary] = []
	for id in _world.get_active_region_ids():
		var state: RegionState = _world.get_region_state(id)
		var control = state.territorial_control
		var population: Variant = null
		if state.population != null:
			population = {"total_population": state.population.total_population,
				"workforce_known": state.population.workforce_known,
				"workforce_capacity": state.population.workforce_capacity,
				"reserved_workforce": state.population.reserved_workforce}
		regions.append({"region_id": id, "owner_country_id": control.owner_country_id,
			"controller_country_id": control.controller_country_id,
			"is_disputed": control.is_disputed,
			"infrastructure_index": state.infrastructure_index, "population": population,
			"employment_bonus_bps": state.employment_bonus_bps,
			"active_order_ids": state.active_order_ids,
			"housing_capacity_people": _demography_states[id].housing_capacity_people})
	var orders: Array[Dictionary] = []
	for region_id in _orders.keys():
		orders.append(_orders[region_id].duplicate(true))
	orders.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.order_id < b.order_id)
	var saved_last_summary := _last_month_summary.duplicate(true)
	for key in ["production_pln", "tax_revenue_pln", "investment_income_pln",
			"investment_expenses_pln", "investment_refunds_pln", "diplomatic_expenses_pln",
			"finance_ledger_version",
			"infrastructure_maintenance_due_pln", "infrastructure_maintenance_paid_pln",
			"infrastructure_maintenance_unpaid_pln", "opening_balance_pln", "net_change_pln",
			"closing_balance_pln", "complete"]:
		saved_last_summary.erase(key)
	if saved_last_summary.get("migration") is Dictionary:
		var migration: Dictionary = saved_last_summary.migration
		if migration.get("country") is Dictionary:
			migration.country.erase("flows")
	return {"scenario_id": _scenario_id, "country_id": _country_id,
		"start_date": _start_date, "current_date": _current_date,
		"step_index": _step_index, "days_in_period": _days_in_period,
		"last_month_summary": saved_last_summary, "budget_pln": _budget,
		"annual_report_state": _annual_report_state.duplicate(true),
		"orders": orders, "next_order_id": _next_order_id,
		"month_finances": _month_finances.duplicate(true),
		"last_month_finances": _last_month_finances.duplicate(true),
		"monthly_report_state": {"schema_version": 1,
			"elapsed_days": _month_report_elapsed_days,
			"data_complete": _month_report_data_complete,
			"regional_production": _month_regional_production.duplicate(true),
			"completed_projects": _month_completed_projects.duplicate(true)},
		"economy_config": _economy_config.duplicate(true),
		"infrastructure_maintenance_config": _maintenance_config.duplicate(true),
		"migration_config": _migration_config.duplicate(true),
		"regional_problem_signal_config": _regional_problem_signal_config.duplicate(true),
		"active_regional_problem_signals": _active_regional_problem_signals.duplicate(true),
		"development_program": _development_program.duplicate(true),
		"development_program_sequence": _development_program_sequence,
		"political_assessment_state": PoliticalAssessment.canonicalize(_political_assessment_state),
		"strategic_ai_state": _strategic_ai_state.duplicate(true),
		"diplomacy_state": _diplomacy_system.export_save_state(),
		"operational_warfare_state": _operational_warfare_system.export_save_state(),
		"regions": regions,
		"territorial_control_history": _world.get_control_change_history(),
		"investment_completion_reports": get_investment_completion_reports(),
		"investment_cancellation_reports": get_investment_cancellation_reports()}


## Applies a previously validated state as one batch. No simulation work is run
## during restoration; readers keep their reference to the same WorldState.
func restore_save_state(snapshot: Dictionary) -> Error:
	if _world == null or not snapshot.has_all(["scenario_id", "country_id", "start_date",
			"current_date", "step_index", "days_in_period", "last_month_summary",
			"budget_pln", "orders", "next_order_id", "month_finances",
			"last_month_finances", "economy_config", "migration_config", "regions"]) \
			or not snapshot.get("scenario_id") is String \
			or not snapshot.get("country_id") is String \
			or not snapshot.get("start_date") is String \
			or not snapshot.get("current_date") is String \
			or not snapshot.get("step_index") is int \
			or not snapshot.get("days_in_period") is int \
			or not snapshot.get("budget_pln") is int \
			or not snapshot.get("next_order_id") is int \
			or not snapshot.get("last_month_summary") is Dictionary \
			or not snapshot.get("orders") is Array or not snapshot.get("regions") is Array \
			or not snapshot.get("month_finances") is Dictionary \
			or not snapshot.get("last_month_finances") is Dictionary \
			or not snapshot.get("economy_config") is Dictionary \
			or not snapshot.get("migration_config") is Dictionary:
		return ERR_INVALID_DATA
	var scenario_id: String = snapshot.scenario_id
	var country_id: String = snapshot.country_id
	var start_date: String = snapshot.start_date
	var current_date: String = snapshot.current_date
	var step: int = snapshot.step_index
	var period_days: int = snapshot.days_in_period
	var budget: int = snapshot.budget_pln
	var next_id: int = snapshot.next_order_id
	var last_summary: Dictionary = snapshot.last_month_summary
	var saved_program: Variant = snapshot.get("development_program", {})
	var saved_program_sequence: Variant = snapshot.get("development_program_sequence", 0)
	var saved_political_assessment: Variant = snapshot.get("political_assessment_state", {})
	if scenario_id != _scenario_id or country_id != _country_id \
			or not DomainDate.is_valid(start_date) or not DomainDate.is_valid(current_date) \
			or current_date < start_date or step < 0 or period_days < 0 \
			or budget < 0 or next_id < 1:
		return ERR_INVALID_DATA
	var ids: Array[String] = _world.get_active_region_ids()
	if not saved_program is Dictionary or not saved_program_sequence is int \
			or not DevelopmentProgram.is_valid(saved_program, ids, current_date, saved_program_sequence):
		return ERR_INVALID_DATA
	if not saved_political_assessment is Dictionary:
		return ERR_INVALID_DATA
	if not saved_political_assessment.is_empty() \
			and not PoliticalAssessment.is_valid(saved_political_assessment, ids, current_date):
		return ERR_INVALID_DATA
	var region_rows: Variant = snapshot.get("regions")
	var order_rows: Variant = snapshot.get("orders")
	var control_history: Variant = snapshot.get("territorial_control_history", [])
	var has_control_history := snapshot.has("territorial_control_history")
	if not region_rows is Array or region_rows.size() != ids.size() or not order_rows is Array \
			or not control_history is Array:
		return ERR_INVALID_DATA
	var candidate_regions := {}
	var seen_orders := {}
	var candidate_demography := {}
	var replacements: Array[RegionState] = []
	for row in region_rows:
		if not row is Dictionary or not row.has_all(["region_id", "owner_country_id",
				"controller_country_id", "infrastructure_index", "population",
				"active_order_ids", "housing_capacity_people"]) \
				or not row.get("region_id") is String:
			return ERR_INVALID_DATA
		var id: String = row.region_id
		if not ids.has(id) or candidate_regions.has(id):
			return ERR_INVALID_DATA
		var owner: Variant = row.get("owner_country_id")
		var controller: Variant = row.get("controller_country_id")
		var is_disputed: Variant = row.get("is_disputed", false)
		var infrastructure: Variant = row.get("infrastructure_index")
		var employment_bonus: Variant = row.get("employment_bonus_bps", 0)
		var active_ids: Variant = row.get("active_order_ids")
		var housing: Variant = row.get("housing_capacity_people")
		var raw_population: Variant = row.get("population")
		if not owner is String or not controller is String or not is_disputed is bool \
				or not infrastructure is int \
				or infrastructure < 0 or infrastructure > 100 \
				or not employment_bonus is int or employment_bonus < 0 \
				or employment_bonus > InvestmentConfig.MAX_EMPLOYMENT_BONUS_BPS \
				or not active_ids is Array \
				or (housing != null and (not housing is int or housing < 0)):
			return ERR_INVALID_DATA
		var population: Variant = null
		if raw_population != null:
			if not raw_population is Dictionary or not raw_population.has_all(["total_population",
					"workforce_known", "workforce_capacity", "reserved_workforce"]) \
					or not raw_population.get("total_population") is int \
					or not raw_population.get("workforce_known") is bool \
					or not raw_population.get("workforce_capacity") is int \
					or not raw_population.get("reserved_workforce") is int:
				return ERR_INVALID_DATA
			population = PopulationState.new(raw_population.total_population,
				raw_population.workforce_capacity, raw_population.reserved_workforce,
				raw_population.workforce_known)
			if not population.is_valid():
				return ERR_INVALID_DATA
			if not housing is int or housing < 0:
				return ERR_INVALID_DATA
		else:
			if housing != null:
				return ERR_INVALID_DATA
		var baseline_population = _catalog.get_population_snapshot(id)
		if (baseline_population != null) != (population != null):
			return ERR_INVALID_DATA
		var string_order_ids: Array[String] = []
		for order_id in active_ids:
			if not order_id is String or seen_orders.has(order_id):
				return ERR_INVALID_DATA
			seen_orders[order_id] = id
			string_order_ids.append(order_id)
		var replacement := RegionState.new(id,
			TerritorialControl.new(owner, controller, is_disputed),
			infrastructure, population, string_order_ids, employment_bonus)
		if not replacement.is_valid() or _catalog.get_country(owner) == null \
				or _catalog.get_country(controller) == null:
			return ERR_INVALID_DATA
		candidate_regions[id] = replacement
		candidate_demography[id] = DemographyState.new(id, housing)
		if not candidate_demography[id].is_valid():
			return ERR_INVALID_DATA
		replacements.append(replacement)
	if candidate_regions.size() != ids.size():
		return ERR_INVALID_DATA
	if not _preserves_known_population(candidate_regions, ids):
		return ERR_INVALID_DATA
	var candidate_orders := {}
	var largest_order_number := 0
	for order in order_rows:
		if not order is Dictionary or not order.has_all(["region_id", "order_id", "status",
				"completed_days", "duration_days", "country_id", "cost_pln", "start_step_index",
				"investment_scale", "start_date", "end_date", "infrastructure_gain"]):
			return ERR_INVALID_DATA
		var id: Variant = order.get("region_id")
		var order_id: Variant = order.get("order_id")
		if not id is String or not order_id is String or not candidate_regions.has(id) \
				or candidate_orders.has(id) or not seen_orders.has(order_id) or seen_orders[order_id] != id:
			return ERR_INVALID_DATA
		var order_status: Variant = order.get("status")
		var completed_days: Variant = order.get("completed_days")
		var duration_days: Variant = order.get("duration_days")
		var order_country_id: Variant = order.get("country_id")
		var cost_pln: Variant = order.get("cost_pln")
		var start_step_index: Variant = order.get("start_step_index")
		var scale_name: Variant = order.get("investment_scale")
		var order_start_date: Variant = order.get("start_date")
		var order_end_date: Variant = order.get("end_date")
		var infrastructure_gain: Variant = order.get("infrastructure_gain")
		var employment_bonus_bps: Variant = order.get("employment_bonus_bps", 0)
		var housing_capacity_effect: Variant = order.get("housing_capacity_people", 0)
		var investment_type_id: Variant = order.get("investment_type_id",
			InvestmentConfig.DEFAULT_PROJECT_TYPE_ID)
		if not order_status is String or not completed_days is int or not duration_days is int \
				or not order_country_id is String or not cost_pln is int \
				or not start_step_index is int or not scale_name is String \
				or not order_start_date is String or not order_end_date is String \
				or not infrastructure_gain is int or not employment_bonus_bps is int \
				or not housing_capacity_effect is int or not investment_type_id is String:
			return ERR_INVALID_DATA
		if order_status != "IN_PROGRESS" \
				or order.completed_days < 0 or order.duration_days < 1 \
				or order.completed_days > order.duration_days:
			return ERR_INVALID_DATA
		if order.completed_days >= order.duration_days:
			return ERR_INVALID_DATA
		if order_country_id != _country_id or cost_pln < 0 or start_step_index < 0 \
				or start_step_index > step or not DomainDate.is_valid(order_start_date) \
				or not DomainDate.is_valid(order_end_date):
			return ERR_INVALID_DATA
		if not InvestmentConfig.is_valid_order_contract(investment_type_id, scale_name,
				cost_pln, duration_days, infrastructure_gain, employment_bonus_bps,
				housing_capacity_effect) \
				or step - start_step_index != completed_days:
			return ERR_INVALID_DATA
		var candidate_region: RegionState = candidate_regions[id]
		if infrastructure_gain > 100 - candidate_region.infrastructure_index \
				or employment_bonus_bps > InvestmentConfig.MAX_EMPLOYMENT_BONUS_BPS \
				- candidate_region.employment_bonus_bps:
			return ERR_INVALID_DATA
		if housing_capacity_effect > 0:
			var saved_capacity: Variant = candidate_demography[id].housing_capacity_people
			if not saved_capacity is int or saved_capacity > 9223372036854775807 - housing_capacity_effect:
				return ERR_INVALID_DATA
		var expected_end: String = order_start_date
		for _day in duration_days:
			expected_end = Calendar.next_day(expected_end)
		var expected_current: String = order_start_date
		for _day in completed_days:
			expected_current = Calendar.next_day(expected_current)
		if expected_end != order_end_date or expected_current != current_date:
			return ERR_INVALID_DATA
		var order_number := _investment_order_number(order_id)
		if order_number < 1:
			return ERR_INVALID_DATA
		largest_order_number = maxi(largest_order_number, order_number)
		var normalized_order: Dictionary = order.duplicate(true)
		normalized_order["investment_type_id"] = investment_type_id
		normalized_order["employment_bonus_bps"] = employment_bonus_bps
		normalized_order["housing_capacity_people"] = housing_capacity_effect
		candidate_orders[id] = normalized_order
	if seen_orders.size() != order_rows.size():
		return ERR_INVALID_DATA
	if _date_ordinal(current_date) - _date_ordinal(start_date) != step:
		return ERR_INVALID_DATA
	var normalized_migration_config: Dictionary = MigrationConfig.normalize(snapshot.migration_config)
	var regional_signal_values: Variant = snapshot.get("regional_problem_signal_config",
		_regional_problem_signal_config)
	var active_signal_rows: Variant = snapshot.get("active_regional_problem_signals", [])
	var maintenance_values: Variant = snapshot.get("infrastructure_maintenance_config",
		MaintenanceConfig.defaults())
	if not snapshot.get("economy_config") is Dictionary \
			or not EconomyConfig.is_valid(snapshot.economy_config) \
			or not maintenance_values is Dictionary \
			or not MaintenanceConfig.is_valid(maintenance_values) \
			or not snapshot.get("migration_config") is Dictionary \
			or normalized_migration_config.is_empty() \
			or not regional_signal_values is Dictionary \
			or not RegionalProblemSignalMonitor.is_valid_config(regional_signal_values) \
			or not RegionalProblemSignalMonitor.is_valid_active_signals(active_signal_rows,
				_country_id, ids, current_date):
		return ERR_INVALID_DATA
	var finances: Variant = snapshot.get("month_finances")
	var last_finances: Variant = snapshot.get("last_month_finances")
	if not last_finances is Dictionary or not last_summary is Dictionary \
			or not _valid_finance_period(finances, budget) or (not last_finances.is_empty() \
			and not _valid_finance_period(last_finances, null)):
		return ERR_INVALID_DATA
	var normalized_finances: Dictionary = finances.duplicate(true)
	normalized_finances["investment_refunds_pln"] = finances.get("investment_refunds_pln", 0)
	_normalize_finance_ledger(normalized_finances)
	var normalized_last_finances: Dictionary = last_finances.duplicate(true)
	if not normalized_last_finances.is_empty():
		normalized_last_finances["investment_refunds_pln"] = last_finances.get("investment_refunds_pln", 0)
		_normalize_finance_ledger(normalized_last_finances)
	if not _valid_migration_snapshot(last_summary, ids):
		return ERR_INVALID_DATA
	if not last_summary.is_empty():
		for key in ["year", "month", "days", "step_index"]:
			if not last_summary.get(key) is int:
				return ERR_INVALID_DATA
		if not last_summary.get("end_date") is String \
				or not DomainDate.is_valid(last_summary.end_date):
			return ERR_INVALID_DATA
	var current_parts: PackedStringArray = current_date.split("-")
	var current_month_start := "%s-%s-01" % [current_parts[0], current_parts[1]]
	var current_period_start: String = start_date if start_date > current_month_start else current_month_start
	var expected_period_days := _date_ordinal(current_date) - _date_ordinal(current_period_start)
	if finances.year != current_parts[0].to_int() or finances.month != current_parts[1].to_int() \
			or finances.days != period_days or period_days != expected_period_days:
		return ERR_INVALID_DATA
	var monthly_state_result := _validate_monthly_report_state(
		snapshot.get("monthly_report_state"), snapshot.has("monthly_report_state"),
		ids, period_days, current_date, start_date, finances)
	if not monthly_state_result.success:
		return ERR_INVALID_DATA
	var validated_last_summary := last_summary.duplicate(true)
	if not normalized_last_finances.is_empty():
		validated_last_summary.merge(normalized_last_finances, true)
	if not MonthlyCountryReport.is_valid_month_summary(validated_last_summary, ids, _country_id):
		return ERR_INVALID_DATA
	var has_closed_month: bool = current_month_start > start_date
	if has_closed_month:
		var previous_end := _previous_day(current_month_start)
		var previous_parts: PackedStringArray = previous_end.split("-")
		var previous_month_start := "%s-%s-01" % [previous_parts[0], previous_parts[1]]
		var previous_period_start: String = start_date if start_date > previous_month_start else previous_month_start
		var expected_previous_days := _date_ordinal(previous_end) - _date_ordinal(previous_period_start) + 1
		var expected_close_step := _date_ordinal(current_month_start) - _date_ordinal(start_date)
		if normalized_last_finances.is_empty() or normalized_last_finances.year != previous_parts[0].to_int() \
				or normalized_last_finances.month != previous_parts[1].to_int() \
				or normalized_last_finances.days != expected_previous_days \
				or normalized_finances.opening_balance_pln != normalized_last_finances.closing_balance_pln \
				or last_summary.get("year") != normalized_last_finances.year \
				or last_summary.get("month") != normalized_last_finances.month \
				or last_summary.get("days") != expected_previous_days \
				or last_summary.get("end_date") != previous_end \
				or last_summary.get("step_index") != expected_close_step:
			return ERR_INVALID_DATA
		var migration_summary: Variant = last_summary.get("migration")
		if not migration_summary is Dictionary or not migration_summary.get("country") is Dictionary \
				or not migration_summary.country.get("year") is int \
				or not migration_summary.country.get("month") is int \
				or migration_summary.country.get("year") != normalized_last_finances.year \
				or migration_summary.country.get("month") != normalized_last_finances.month:
			return ERR_INVALID_DATA
	else:
		if not last_finances.is_empty() or not last_summary.is_empty():
			return ERR_INVALID_DATA
	if not normalized_last_finances.is_empty() and (last_summary.get("year") != normalized_last_finances.year \
			or last_summary.get("month") != normalized_last_finances.month \
			or last_summary.get("days") != normalized_last_finances.days):
		return ERR_INVALID_DATA
	var candidate_annual_report_state: Dictionary
	if snapshot.has("annual_report_state"):
		var saved_annual_state: Variant = snapshot.get("annual_report_state")
		if not AnnualCountryReport.is_valid_state(saved_annual_state, ids, _country_id,
				current_date, saved_program_sequence):
			return ERR_INVALID_DATA
		candidate_annual_report_state = AnnualCountryReport.migrate_legacy_project_types(
			saved_annual_state)
	else:
		var legacy_regions := _build_annual_region_snapshot(candidate_regions, snapshot.economy_config)
		candidate_annual_report_state = AnnualCountryReport.create_legacy_state(
			current_date.substr(0, 4).to_int(), current_date, legacy_regions)
	var report_rows: Variant = snapshot.get("investment_completion_reports", [])
	var cancellation_rows: Variant = snapshot.get("investment_cancellation_reports", [])
	if not report_rows is Array or not cancellation_rows is Array:
		return ERR_INVALID_DATA
	var candidate_reports: Array[InvestmentReport] = []
	var report_ids := {}
	for report in report_rows:
		if not InvestmentReport.is_valid(report) or report_ids.has(report.get("report_id", "")) \
				or seen_orders.has(report.get("order_id", "")) \
				or not ids.has(report.region_id) or report.country_id != _country_id \
				or report.completion_date > current_date:
			return ERR_INVALID_DATA
		var order_number := _investment_order_number(report.get("order_id", ""))
		if order_number < 1:
			return ERR_INVALID_DATA
		largest_order_number = maxi(largest_order_number, order_number)
		report_ids[report.get("report_id", "")] = true
		candidate_reports.append(InvestmentReport.from_dictionary(report))
	var candidate_cancellation_reports: Array[InvestmentCancellationReport] = []
	var current_period_refunds := 0
	var last_period_refunds := 0
	var current_period_key: String = current_date.substr(0, 7)
	var last_period_key := ""
	if not normalized_last_finances.is_empty():
		last_period_key = "%04d-%02d" % [normalized_last_finances.year, normalized_last_finances.month]
	for report in cancellation_rows:
		if not InvestmentCancellationReport.is_valid(report) \
				or report_ids.has(report.get("report_id", "")) \
				or seen_orders.has(report.get("order_id", "")) \
				or not ids.has(report.region_id) or report.country_id != _country_id \
				or report.cancellation_date > current_date:
			return ERR_INVALID_DATA
		var order_number := _investment_order_number(report.get("order_id", ""))
		if order_number < 1:
			return ERR_INVALID_DATA
		largest_order_number = maxi(largest_order_number, order_number)
		report_ids[report.report_id] = true
		var candidate_report := InvestmentCancellationReport.from_dictionary(report)
		candidate_cancellation_reports.append(candidate_report)
		var report_period_key: String = candidate_report.cancellation_date.substr(0, 7)
		if report_period_key == current_period_key:
			var current_refunds := _checked_add(current_period_refunds, candidate_report.refund_pln)
			if not current_refunds.success:
				return ERR_INVALID_DATA
			current_period_refunds = current_refunds.value
		elif report_period_key == last_period_key:
			var last_refunds := _checked_add(last_period_refunds, candidate_report.refund_pln)
			if not last_refunds.success:
				return ERR_INVALID_DATA
			last_period_refunds = last_refunds.value
	if next_id <= largest_order_number \
		or current_period_refunds != normalized_finances.get("investment_refunds_pln", 0) \
		or (not normalized_last_finances.is_empty() \
			and last_period_refunds != normalized_last_finances.get("investment_refunds_pln", 0)):
		return ERR_INVALID_DATA
	var candidate_diplomacy := DiplomacySystem.new()
	if candidate_diplomacy.initialize(_catalog, _country_id, start_date) != OK:
		return ERR_INVALID_DATA
	if snapshot.has("diplomacy_state"):
		if candidate_diplomacy.restore_save_state(snapshot.diplomacy_state, current_date) != OK:
			return ERR_INVALID_DATA
	else:
		candidate_diplomacy.update_for_date(current_date)
	if candidate_diplomacy.get_costs_for_period(current_period_key) \
			!= normalized_finances.get("diplomatic_expenses_pln", 0):
		return ERR_INVALID_DATA
	if not normalized_last_finances.is_empty() \
			and candidate_diplomacy.get_costs_for_period(last_period_key) \
			!= normalized_last_finances.get("diplomatic_expenses_pln", 0):
		return ERR_INVALID_DATA
	var controller_by_region := {}
	for region_id in candidate_regions:
		var candidate_region: RegionState = candidate_regions[region_id]
		controller_by_region[region_id] = candidate_region.territorial_control.controller_country_id
	var saved_warfare_state: Variant = snapshot.get("operational_warfare_state") \
		if snapshot.has("operational_warfare_state") else null
	var candidate_warfare_restore := _operational_warfare_system.prepare_restore(
		saved_warfare_state, current_date, controller_by_region, control_history)
	if not candidate_warfare_restore.get("success", false):
		return ERR_INVALID_DATA
	var country_ids: Array[String] = _catalog.get_country_ids()
	var candidate_strategic_ai_state := StrategicAiPolicy.create_state(country_ids,
		int(_strategic_ai_state.get("seed", 1)))
	if candidate_strategic_ai_state.is_empty():
		return ERR_INVALID_DATA
	candidate_strategic_ai_state["profiles"] = _strategic_ai_state.get("profiles", {}).duplicate(true)
	if snapshot.has("strategic_ai_state"):
		var saved_ai_state: Variant = snapshot.get("strategic_ai_state")
		if not StrategicAiPolicy.is_valid_state(saved_ai_state, country_ids, _country_id,
				ids, current_date):
			return ERR_INVALID_DATA
		candidate_strategic_ai_state = saved_ai_state.duplicate(true)
	if _world.restore_campaign_state(replacements, control_history, start_date,
			current_date, has_control_history) != OK:
		return ERR_INVALID_DATA
	_operational_warfare_system.apply_preview({"success": true,
		"state": candidate_warfare_restore.state})
	_step_index = step
	_start_date = start_date
	_current_date = current_date
	_days_in_period = period_days
	_last_month_summary = MonthlyCountryReport.migrate_legacy_project_types(
		validated_last_summary)
	_budget = budget
	_orders = candidate_orders
	_investment_completion_reports = candidate_reports
	_investment_cancellation_reports = candidate_cancellation_reports
	_next_order_id = next_id
	_development_program = saved_program.duplicate(true)
	_development_program_sequence = saved_program_sequence
	_political_assessment_state = PoliticalAssessment.canonicalize(saved_political_assessment)
	_strategic_ai_state = candidate_strategic_ai_state
	_diplomacy_system = candidate_diplomacy
	operational_warfare_changed.emit(_operational_warfare_system.get_state())
	_month_finances = normalized_finances
	_last_month_finances = normalized_last_finances
	if not _last_month_finances.is_empty():
		_last_month_summary.merge(_last_month_finances, true)
	var restored_monthly_state: Dictionary = monthly_state_result.state
	_month_report_elapsed_days = restored_monthly_state.elapsed_days
	_month_report_data_complete = restored_monthly_state.data_complete
	_month_regional_production = restored_monthly_state.regional_production.duplicate(true)
	_month_completed_projects.assign(restored_monthly_state.completed_projects)
	_economy_config = snapshot.economy_config.duplicate(true)
	_maintenance_config = maintenance_values.duplicate(true)
	_migration_config = normalized_migration_config
	_regional_problem_signal_config = regional_signal_values.duplicate(true)
	_active_regional_problem_signals.clear()
	for signal_record: Dictionary in active_signal_rows:
		_active_regional_problem_signals.append(signal_record.duplicate(true))
	_last_region_migration = {}
	_last_country_migration = {}
	if _last_month_summary.get("migration") is Dictionary:
		var migration_summary: Dictionary = _last_month_summary.migration
		_last_region_migration = migration_summary.get("regions", {}).duplicate(true)
		_last_country_migration = migration_summary.get("country", {}).duplicate(true)
		if _last_country_migration is Dictionary and migration_summary.get("flows") is Array:
			_last_country_migration["flows"] = migration_summary.flows.duplicate(true)
			migration_summary.country["flows"] = migration_summary.flows.duplicate(true)
	_demography_states = candidate_demography
	if _political_assessment_state.is_empty():
		_political_assessment_state = _create_political_assessment_state()
	_annual_report_state = candidate_annual_report_state
	_refresh_political_assessment(false)
	return OK


func _investment_order_number(order_id: Variant) -> int:
	if not order_id is String or not order_id.begins_with("investment-"):
		return -1
	var order_number: int = order_id.trim_prefix("investment-").to_int()
	if order_number < 1 or "investment-%08d" % order_number != order_id:
		return -1
	return order_number


func _normalize_finance_ledger(value: Dictionary) -> void:
	if value.get("finance_ledger_version") == 3:
		return
	if not value.has("finance_ledger_version"):
		value["infrastructure_maintenance_due_pln"] = 0
		value["infrastructure_maintenance_paid_pln"] = 0
		value["infrastructure_maintenance_unpaid_pln"] = 0
	if value.get("finance_ledger_version") in [null, 2]:
		value["diplomatic_expenses_pln"] = 0
		value["finance_ledger_version"] = 3


func _valid_finance_period(value: Variant, expected_balance: Variant) -> bool:
	if not value is Dictionary:
		return false
	for key in ["year", "month", "days", "production_pln", "tax_revenue_pln",
			"investment_income_pln", "investment_expenses_pln", "opening_balance_pln",
			"net_change_pln", "closing_balance_pln"]:
		if not value.get(key) is int:
			return false
	for key in ["days", "production_pln", "tax_revenue_pln", "investment_income_pln",
			"investment_expenses_pln", "opening_balance_pln", "closing_balance_pln"]:
		if value[key] < 0:
			return false
	var diplomatic_expenses: Variant = value.get("diplomatic_expenses_pln", 0)
	if not diplomatic_expenses is int or diplomatic_expenses < 0 \
			or (value.get("finance_ledger_version") == 3 \
				and not value.has("diplomatic_expenses_pln")):
		return false
	var refunds: Variant = value.get("investment_refunds_pln", 0)
	if not refunds is int or refunds < 0:
		return false
	var maintenance_paid := 0
	var has_maintenance_ledger: bool = value.has("finance_ledger_version") \
		or value.has("infrastructure_maintenance_due_pln") \
		or value.has("infrastructure_maintenance_paid_pln") \
		or value.has("infrastructure_maintenance_unpaid_pln")
	if has_maintenance_ledger:
		for key in ["infrastructure_maintenance_due_pln", "infrastructure_maintenance_paid_pln",
				"infrastructure_maintenance_unpaid_pln"]:
			if not value.get(key) is int or value[key] < 0:
				return false
		if value.get("finance_ledger_version") not in [2, 3] \
				or value.infrastructure_maintenance_due_pln < value.infrastructure_maintenance_paid_pln \
				or value.infrastructure_maintenance_due_pln - value.infrastructure_maintenance_paid_pln \
				!= value.infrastructure_maintenance_unpaid_pln:
			return false
		maintenance_paid = value.infrastructure_maintenance_paid_pln
	var calculated_closing := _checked_add(value.opening_balance_pln, value.net_change_pln)
	var income_and_refunds := _checked_add(value.investment_income_pln, refunds)
	if not income_and_refunds.success:
		return false
	var investment_and_maintenance := _checked_add(value.investment_expenses_pln, maintenance_paid)
	if not investment_and_maintenance.success:
		return false
	var total_expenses := _checked_add(investment_and_maintenance.value, diplomatic_expenses)
	if not total_expenses.success:
		return false
	var calculated_net := _checked_add(income_and_refunds.value, -total_expenses.value)
	if not value.get("complete") is bool or value.year < 1 or value.month < 1 or value.month > 12 \
			or value.days < 0 or value.days > 31 or not calculated_closing.success \
			or not calculated_net.success or calculated_closing.value != value.closing_balance_pln \
			or calculated_net.value != value.net_change_pln:
		return false
	return expected_balance == null or value.closing_balance_pln == expected_balance


func _validate_monthly_report_state(value: Variant, has_state: bool,
		active_region_ids: Array[String], period_days: int, current_date: String,
		campaign_start_date: String, finance_period: Dictionary) -> Dictionary:
	if not has_state:
		return {"success": true, "state": {"elapsed_days": period_days,
			"data_complete": period_days == 0, "regional_production": {},
			"completed_projects": []}}
	if not value is Dictionary or not value.has_all(["schema_version", "elapsed_days",
			"data_complete", "regional_production", "completed_projects"]) \
			or value.get("schema_version") != 1 or not value.get("elapsed_days") is int \
			or value.elapsed_days != period_days or not value.get("data_complete") is bool \
			or not value.get("regional_production") is Dictionary \
			or not value.get("completed_projects") is Array \
			or (period_days == 0 and not value.data_complete):
		return {"success": false}
	var regional_production: Dictionary = value.regional_production
	if value.data_complete and period_days > 0 \
			and regional_production.size() != active_region_ids.size():
		return {"success": false}
	var regional_total := 0
	for id in regional_production:
		if not id is String or not active_region_ids.has(id) \
				or not regional_production[id] is Dictionary:
			return {"success": false}
		var row: Dictionary = regional_production[id]
		var amount: Variant = row.get("production_pln")
		var observed: Variant = row.get("days_observed")
		if not amount is int or amount < 0 or not observed is int \
				or observed < 1 or observed > period_days:
			return {"success": false}
		if value.data_complete and observed != period_days:
			return {"success": false}
		var next_total := _checked_add(regional_total, amount)
		if not next_total.success:
			return {"success": false}
		regional_total = next_total.value
	if value.data_complete and regional_total != finance_period.get("production_pln", -1):
		return {"success": false}
	if not value.data_complete and regional_total > finance_period.get("production_pln", -1):
		return {"success": false}
	var parts: PackedStringArray = current_date.split("-")
	var month_start := "%s-%s-01" % [parts[0], parts[1]]
	var tracking_start: String = campaign_start_date if campaign_start_date > month_start else month_start
	var project_ids := {}
	var normalized_completed_projects: Array[Dictionary] = []
	for project in value.completed_projects:
		if not InvestmentReport.is_valid(project) or project_ids.has(project.get("order_id", "")) \
				or project.country_id != _country_id or not active_region_ids.has(project.region_id) \
				or project.completion_date < tracking_start or project.completion_date > current_date:
			return {"success": false}
		project_ids[project.order_id] = true
		var normalized_project := InvestmentReport.from_dictionary(project)
		if normalized_project == null:
			return {"success": false}
		normalized_completed_projects.append(normalized_project.to_dictionary())
	return {"success": true, "state": {"elapsed_days": value.elapsed_days,
		"data_complete": value.data_complete,
		"regional_production": regional_production.duplicate(true),
		"completed_projects": normalized_completed_projects}}


func _date_ordinal(value: String) -> int:
	var parts: PackedStringArray = value.split("-")
	var year: int = parts[0].to_int()
	var month: int = parts[1].to_int()
	var previous_year: int = year - 1
	var ordinal: int = 365 * previous_year + floori(previous_year / 4.0) \
		- floori(previous_year / 100.0) + floori(previous_year / 400.0)
	for index in range(1, month):
		ordinal += DomainDate.days_in_month(year, index)
	return ordinal + parts[2].to_int()


## Validates the complete save against an isolated engine built from this
## engine's immutable catalog. The live campaign is never changed.
func validate_save_state(snapshot: Dictionary) -> Error:
	if _world == null or _catalog == null or not snapshot.get("start_date") is String:
		return ERR_INVALID_DATA
	var ids: Array[String] = get_active_region_ids()
	if ids.is_empty() or _scenario_config.is_empty():
		return ERR_INVALID_DATA
	var saved_economy: Variant = snapshot.get("economy_config", _economy_config)
	var saved_maintenance: Variant = snapshot.get(
		"infrastructure_maintenance_config", _maintenance_config)
	var saved_migration: Variant = snapshot.get("migration_config", _migration_config)
	var saved_regional_signals: Variant = snapshot.get(
		"regional_problem_signal_config", _regional_problem_signal_config)
	if not saved_economy is Dictionary or not saved_maintenance is Dictionary \
			or not saved_migration is Dictionary or not saved_regional_signals is Dictionary:
		return ERR_INVALID_DATA
	var probe = get_script().new()
	var probe_config: Dictionary = _scenario_config.duplicate(true)
	probe_config["start_date"] = snapshot.start_date
	probe_config["economy"] = saved_economy.duplicate(true)
	probe_config["infrastructure_maintenance"] = saved_maintenance.duplicate(true)
	probe_config["migration"] = saved_migration.duplicate(true)
	probe_config["regional_problem_signals"] = saved_regional_signals.duplicate(true)
	var error: Error = probe.initialize(_catalog, probe_config,
		_initialization_investment_scale_overrides)
	if error != OK:
		return ERR_INVALID_DATA
	return probe.restore_save_state(snapshot)


func _previous_day(value: String) -> String:
	var parts: PackedStringArray = value.split("-")
	var year: int = parts[0].to_int()
	var month: int = parts[1].to_int()
	if month == 1:
		year -= 1
		month = 12
	else:
		month -= 1
	return "%04d-%02d-%02d" % [year, month, DomainDate.days_in_month(year, month)]


func _preserves_known_population(regions: Dictionary, active_ids: Array[String]) -> bool:
	var baseline_total := 0
	var restored_total := 0
	for id in active_ids:
		var baseline = _catalog.get_population_snapshot(id)
		if baseline == null:
			continue
		var base_sum := _checked_add(baseline_total, baseline.total_population)
		var restored: RegionState = regions[id]
		var population: PopulationState = restored.population
		var current_sum := _checked_add(restored_total, population.total_population)
		if not base_sum.success or not current_sum.success:
			return false
		baseline_total = base_sum.value
		restored_total = current_sum.value
	return baseline_total == restored_total


func _valid_migration_snapshot(summary: Variant, active_ids: Array[String]) -> bool:
	if not summary is Dictionary or not summary.has("migration"):
		return true
	var migration: Variant = summary.get("migration")
	if not migration is Dictionary or not migration.get("country") is Dictionary \
			or not migration.get("regions") is Dictionary or not migration.get("flows") is Array:
		return false
	var country: Dictionary = migration.country
	var regions: Dictionary = migration.regions
	var flows: Array = migration.flows
	var report_schema: Variant = migration.get("schema_version", 1)
	if not report_schema is int or report_schema < 1 or report_schema > MigrationPlanner.REPORT_SCHEMA_VERSION:
		return false
	var has_breakdown: bool = report_schema >= MigrationPlanner.REPORT_SCHEMA_VERSION
	var country_id: Variant = country.get("country_id")
	if not country_id is String or country_id != _country_id:
		return false
	for key in ["opening_population", "closing_population", "total_internal_migrants",
			"total_incoming_people", "total_outgoing_people", "net_migration",
			"known_regions", "unknown_regions"]:
		if not country.get(key) is int:
			return false
	var country_breakdown_keys := ["economic_incoming_people", "economic_outgoing_people",
		"economic_net_migration", "spontaneous_incoming_people", "spontaneous_outgoing_people",
		"spontaneous_net_migration", "spontaneous_min_bps", "spontaneous_max_bps"]
	if has_breakdown:
		if not country.has_all(country_breakdown_keys):
			return false
		for key in country_breakdown_keys:
			if not country[key] is int:
				return false
		if country.spontaneous_min_bps < 0 or country.spontaneous_max_bps < country.spontaneous_min_bps \
				or country.spontaneous_max_bps > MigrationConfig.BASIS_POINTS:
			return false
	if not country.get("data_complete") is bool or not country.get("year") is int \
			or not country.get("month") is int or country.month < 1 or country.month > 12:
		return false
	var incoming := {}
	var outgoing := {}
	var economic_incoming_by_id := {}
	var economic_outgoing_by_id := {}
	var spontaneous_incoming_by_id := {}
	var spontaneous_outgoing_by_id := {}
	var workforce_incoming := {}
	var workforce_outgoing := {}
	var total_people := 0
	var total_economic_people := 0
	var total_spontaneous_people := 0
	var total_in := 0
	var total_out := 0
	var opening := 0
	var closing := 0
	var known_count := 0
	var unknown_count := 0
	for id in active_ids:
		if not regions.has(id) or not regions[id] is Dictionary:
			return false
		var row: Dictionary = regions[id]
		var row_id: Variant = row.get("region_id")
		var data_complete: Variant = row.get("data_complete")
		var housing_capacity: Variant = row.get("housing_capacity_people")
		var available_housing: Variant = row.get("available_housing_people")
		var attractiveness_score: Variant = row.get("attractiveness_score")
		var diagnostic_keys := ["opening_available_housing_people", "eligible_destination_count",
			"potential_outflow_before_reserve_people", "potential_outflow_people",
			"eligible_incoming_source_count", "potential_incoming_source_count"]
		var breakdown_keys := ["economic_incoming_people", "economic_outgoing_people",
			"economic_net_migration", "spontaneous_incoming_people", "spontaneous_outgoing_people",
			"spontaneous_net_migration", "spontaneous_rate_bps",
			"spontaneous_potential_outflow_people", "spontaneous_remaining_outflow_capacity_people",
			"spontaneous_eligible_destination_count", "spontaneous_available_destination_capacity_people",
			"spontaneous_eligible_incoming_source_count", "spontaneous_potential_incoming_source_count"]
		var explanation_diagnostic_keys := ["spontaneous_compatible_destination_count",
			"spontaneous_sampled_incoming_source_count"]
		var has_explanation_diagnostics := false
		for key in explanation_diagnostic_keys:
			has_explanation_diagnostics = has_explanation_diagnostics or row.has(key)
		if has_breakdown:
			diagnostic_keys.append_array(["spontaneous_rate_bps", "spontaneous_potential_outflow_people",
				"spontaneous_remaining_outflow_capacity_people", "spontaneous_eligible_destination_count",
				"spontaneous_available_destination_capacity_people",
				"spontaneous_eligible_incoming_source_count",
				"spontaneous_potential_incoming_source_count"])
		var has_diagnostics := false
		for key in diagnostic_keys:
			has_diagnostics = has_diagnostics or row.has(key)
		if not row_id is String or row_id != id or not data_complete is bool \
				or not attractiveness_score is int or attractiveness_score < 0 \
				or attractiveness_score > 100:
			return false
		if has_breakdown and not row.has_all(breakdown_keys):
			return false
		if has_breakdown and has_explanation_diagnostics and not row.has_all(explanation_diagnostic_keys):
			return false
		if has_diagnostics and not row.has_all(diagnostic_keys):
			return false
		for key in ["incoming_people", "outgoing_people", "workforce_capacity_delta"]:
			if not row.get(key) is int or row[key] < -9223372036854775807:
				return false
		incoming[id] = 0
		outgoing[id] = 0
		economic_incoming_by_id[id] = 0
		economic_outgoing_by_id[id] = 0
		spontaneous_incoming_by_id[id] = 0
		spontaneous_outgoing_by_id[id] = 0
		workforce_incoming[id] = 0
		workforce_outgoing[id] = 0
		if data_complete:
			if not housing_capacity is int or housing_capacity < 0 \
					or not available_housing is int or available_housing < 0:
				return false
			for key in ["opening_population", "closing_population", "net_migration"]:
				if not row.get(key) is int:
					return false
			var expected_close := _checked_add(row.opening_population, row.net_migration)
			var expected_net := _checked_add(row.incoming_people, -row.outgoing_people)
			if row.opening_population < 0 or row.closing_population < 0 \
					or not expected_close.success or not expected_net.success \
					or expected_close.value != row.closing_population or expected_net.value != row.net_migration \
					or available_housing != maxi(0, housing_capacity - row.closing_population):
				return false
			if has_breakdown:
				for key in ["economic_incoming_people", "economic_outgoing_people",
						"spontaneous_incoming_people", "spontaneous_outgoing_people"]:
					if not row[key] is int or row[key] < 0:
						return false
				for key in ["economic_net_migration", "spontaneous_net_migration"]:
					if not row[key] is int:
						return false
				var component_incoming := _checked_add(row.economic_incoming_people,
					row.spontaneous_incoming_people)
				var component_outgoing := _checked_add(row.economic_outgoing_people,
					row.spontaneous_outgoing_people)
				var component_net := _checked_add(row.economic_net_migration,
					row.spontaneous_net_migration)
				if not component_incoming.success or not component_outgoing.success \
						or not component_net.success or component_incoming.value != row.incoming_people \
						or component_outgoing.value != row.outgoing_people \
						or component_net.value != row.net_migration \
						or row.economic_net_migration != row.economic_incoming_people - row.economic_outgoing_people \
						or row.spontaneous_net_migration != row.spontaneous_incoming_people \
						- row.spontaneous_outgoing_people:
					return false
			if has_diagnostics:
				for key in diagnostic_keys:
					if not row[key] is int or row[key] < 0:
						return false
				if row.opening_available_housing_people != maxi(0, housing_capacity - row.opening_population) \
						or row.eligible_destination_count > active_ids.size() - 1 \
						or row.eligible_incoming_source_count > active_ids.size() - 1 \
						or row.potential_incoming_source_count > row.eligible_incoming_source_count \
						or row.potential_outflow_people > row.potential_outflow_before_reserve_people \
						or row.potential_outflow_before_reserve_people > row.opening_population \
						or row.potential_outflow_people > row.opening_population:
					return false
				if has_breakdown and (row.spontaneous_rate_bps < 0 \
						or row.spontaneous_rate_bps > MigrationConfig.BASIS_POINTS \
						or row.spontaneous_potential_outflow_people > row.spontaneous_remaining_outflow_capacity_people \
						or row.spontaneous_remaining_outflow_capacity_people > row.opening_population \
						or row.spontaneous_eligible_destination_count > active_ids.size() - 1 \
						or row.spontaneous_eligible_incoming_source_count > active_ids.size() - 1 \
						or row.spontaneous_potential_incoming_source_count > \
						row.spontaneous_eligible_incoming_source_count \
						or row.spontaneous_available_destination_capacity_people > \
						row.opening_available_housing_people):
					return false
				if has_explanation_diagnostics:
					for key in explanation_diagnostic_keys:
						if not row[key] is int or row[key] < 0:
							return false
					if row.spontaneous_eligible_destination_count > \
							row.spontaneous_compatible_destination_count \
							or row.spontaneous_sampled_incoming_source_count > \
							row.spontaneous_potential_incoming_source_count:
						return false
			var opening_sum := _checked_add(opening, row.opening_population)
			var closing_sum := _checked_add(closing, row.closing_population)
			if not opening_sum.success or not closing_sum.success:
				return false
			opening = opening_sum.value
			closing = closing_sum.value
			known_count += 1
		else:
			if (housing_capacity != null and (not housing_capacity is int or housing_capacity < 0)) \
					or available_housing != null:
				return false
			if row.get("opening_population") != null or row.get("closing_population") != null \
					or row.get("net_migration") != null:
				return false
			if has_diagnostics:
				for key in diagnostic_keys:
					if row[key] != null:
						return false
			if has_breakdown:
				for key in breakdown_keys:
					if row[key] != null:
						return false
			if has_breakdown and has_explanation_diagnostics:
				for key in explanation_diagnostic_keys:
					if row[key] != null:
						return false
			unknown_count += 1
	var seen_flow_pairs := {}
	for flow in flows:
		if not flow is Dictionary or not flow.get("source_id") is String \
				or not flow.get("target_id") is String or not active_ids.has(flow.source_id) \
				or not active_ids.has(flow.target_id) or flow.source_id == flow.target_id \
				or not flow.get("people") is int or flow.people <= 0 \
				or not flow.get("workforce_capacity") is int or flow.workforce_capacity < 0:
			return false
		var source_id: String = flow.source_id
		var target_id: String = flow.target_id
		var pair_key: String = JSON.stringify([source_id, target_id])
		if seen_flow_pairs.has(pair_key):
			return false
		seen_flow_pairs[pair_key] = true
		var flow_economic_people: int = 0
		var flow_spontaneous_people: int = 0
		if has_breakdown:
			var economic_people: Variant = flow.get("economic_people")
			var spontaneous_people: Variant = flow.get("spontaneous_people")
			if not economic_people is int or economic_people < 0 \
					or not spontaneous_people is int or spontaneous_people < 0:
				return false
			flow_economic_people = economic_people
			flow_spontaneous_people = spontaneous_people
			var component_total := _checked_add(flow_economic_people, flow_spontaneous_people)
			if not component_total.success or component_total.value != flow.people:
				return false
		var out_sum := _checked_add(outgoing[source_id], flow.people)
		var in_sum := _checked_add(incoming[target_id], flow.people)
		var economic_out_sum := _checked_add(economic_outgoing_by_id[source_id], flow_economic_people)
		var economic_in_sum := _checked_add(economic_incoming_by_id[target_id], flow_economic_people)
		var spontaneous_out_sum := _checked_add(spontaneous_outgoing_by_id[source_id], flow_spontaneous_people)
		var spontaneous_in_sum := _checked_add(spontaneous_incoming_by_id[target_id], flow_spontaneous_people)
		var workforce_out_sum := _checked_add(workforce_outgoing[source_id], flow.workforce_capacity)
		var workforce_in_sum := _checked_add(workforce_incoming[target_id], flow.workforce_capacity)
		var people_sum := _checked_add(total_people, flow.people)
		var economic_total_sum := _checked_add(total_economic_people, flow_economic_people)
		var spontaneous_total_sum := _checked_add(total_spontaneous_people, flow_spontaneous_people)
		var total_out_sum := _checked_add(total_out, flow.people)
		var total_in_sum := _checked_add(total_in, flow.people)
		if not out_sum.success or not in_sum.success or not economic_out_sum.success \
				or not economic_in_sum.success or not spontaneous_out_sum.success \
				or not spontaneous_in_sum.success or not workforce_out_sum.success \
				or not workforce_in_sum.success or not people_sum.success \
				or not economic_total_sum.success or not spontaneous_total_sum.success \
				or not total_out_sum.success or not total_in_sum.success:
			return false
		outgoing[source_id] = out_sum.value
		incoming[target_id] = in_sum.value
		economic_outgoing_by_id[source_id] = economic_out_sum.value
		economic_incoming_by_id[target_id] = economic_in_sum.value
		spontaneous_outgoing_by_id[source_id] = spontaneous_out_sum.value
		spontaneous_incoming_by_id[target_id] = spontaneous_in_sum.value
		workforce_outgoing[source_id] = workforce_out_sum.value
		workforce_incoming[target_id] = workforce_in_sum.value
		total_people = people_sum.value
		total_economic_people = economic_total_sum.value
		total_spontaneous_people = spontaneous_total_sum.value
		total_out = total_out_sum.value
		total_in = total_in_sum.value
	for id in active_ids:
		var row: Dictionary = regions[id]
		if incoming[id] != row.incoming_people or outgoing[id] != row.outgoing_people \
				or workforce_incoming[id] - workforce_outgoing[id] != row.workforce_capacity_delta:
			return false
		if has_breakdown and row.data_complete and (economic_incoming_by_id[id] != row.economic_incoming_people \
				or economic_outgoing_by_id[id] != row.economic_outgoing_people \
				or spontaneous_incoming_by_id[id] != row.spontaneous_incoming_people \
				or spontaneous_outgoing_by_id[id] != row.spontaneous_outgoing_people):
			return false
	if regions.size() != active_ids.size() or country.opening_population != opening \
			or country.closing_population != closing or country.total_internal_migrants != total_people \
			or country.total_incoming_people != total_in or country.total_outgoing_people != total_out \
			or country.net_migration != closing - opening or country.known_regions != known_count \
			or country.unknown_regions != unknown_count or country.data_complete != (unknown_count == 0):
		return false
	if has_breakdown and (country.economic_incoming_people != total_economic_people \
			or country.economic_outgoing_people != total_economic_people \
			or country.economic_net_migration != 0 \
			or country.spontaneous_incoming_people != total_spontaneous_people \
			or country.spontaneous_outgoing_people != total_spontaneous_people \
			or country.spontaneous_net_migration != 0):
		return false
	return true


func get_investment_budget(country_id: String):
	return _budget if _world != null and country_id == _country_id else null


func _new_finance_period(opening_balance: int) -> Dictionary:
	return {"year": _current_date.substr(0, 4).to_int(),
		"month": _current_date.substr(5, 2).to_int(), "days": 0,
		"production_pln": 0, "tax_revenue_pln": 0, "investment_income_pln": 0,
		"investment_expenses_pln": 0, "investment_refunds_pln": 0,
		"diplomatic_expenses_pln": 0, "finance_ledger_version": 3,
		"infrastructure_maintenance_due_pln": 0,
		"infrastructure_maintenance_paid_pln": 0,
		"infrastructure_maintenance_unpaid_pln": 0,
		"opening_balance_pln": opening_balance,
		"net_change_pln": 0, "closing_balance_pln": opening_balance,
		"complete": true}


func _current_region_states() -> Dictionary:
	var states := {}
	if _world == null:
		return states
	for region_id in _world.get_active_region_ids():
		states[region_id] = _world.get_region_state(region_id)
	return states


func _build_annual_region_snapshot(region_states: Dictionary,
		economy_config: Dictionary = {}, infrastructure_overrides: Dictionary = {},
		employment_bonus_overrides: Dictionary = {}) -> Dictionary:
	var result := {}
	var config := _economy_config if economy_config.is_empty() else economy_config
	var ids: Array[String] = get_active_region_ids()
	ids.sort()
	for region_id in ids:
		var state: Variant = region_states.get(region_id)
		if state == null:
			continue
		var population: Variant = state.population.total_population if state.population != null else null
		var infrastructure: int = int(infrastructure_overrides.get(region_id, state.infrastructure_index))
		var employment_bonus_bps: int = int(employment_bonus_overrides.get(
			region_id, state.employment_bonus_bps))
		var production_per_capita: Variant = null
		var available_workforce: Variant = state.population.available_workforce \
			if state.population != null and state.population.workforce_known else null
		var economy := Economy.calculate(population, infrastructure, config,
			employment_bonus_bps, available_workforce)
		if economy.get("success", false) and economy.get("complete", false) \
				and population is int and population > 0 \
				and economy.get("daily_production_pln") is int:
			var daily_production: int = economy.daily_production_pln
			var whole_pln: int = daily_production / population
			var remainder: int = daily_production % population
			if whole_pln <= 9223372036854775807 / 1000:
				var fractional_milli := int(round(float(remainder) * 1000.0 / float(population)))
				var base_milli := whole_pln * 1000
				if base_milli <= 9223372036854775807 - fractional_milli:
					production_per_capita = base_milli + fractional_milli
		result[region_id] = {"population_people": population,
			"infrastructure_index": infrastructure,
			"employment_bonus_bps": employment_bonus_bps,
			"model_production_per_capita_milli_pln_per_day": production_per_capita}
	return result


func _daily_maintenance_cost() -> Dictionary:
	if _world == null:
		return {"success": false, "error": "uninitialized"}
	var indexes: Array[int] = []
	for id in _world.get_active_region_ids():
		var state: RegionState = _world.get_region_state(id)
		if state == null:
			return {"success": false, "error": "missing_region_state"}
		indexes.append(state.infrastructure_index)
	return MaintenanceConfig.total_daily_cost(indexes, _maintenance_config)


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
	var available_workforce: Variant = state.population.available_workforce \
		if state.population != null and state.population.workforce_known else null
	return Economy.calculate(state.population.total_population if state.population != null else null,
		state.infrastructure_index, _economy_config, state.employment_bonus_bps,
		available_workforce)


func get_country_economy(country_id: String,
		include_regional_production: bool = false) -> Dictionary:
	var result := {"found": country_id == _country_id and _world != null,
		"success": true, "error": "",
		"known_regions": 0, "unknown_regions": 0, "complete": true,
		"daily_production_pln": 0, "daily_tax_revenue_pln": 0,
		"daily_investment_contribution_pln": 0}
	if include_regional_production:
		result["regional_production_pln"] = {}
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
		if include_regional_production:
			result.regional_production_pln[id] = economy.daily_production_pln
		for key in ["daily_production_pln", "daily_tax_revenue_pln", "daily_investment_contribution_pln"]:
			var addition := _checked_add(result[key], economy[key])
			if not addition.success:
				result.success = false
				result.error = "overflow"
				return result
			result[key] = addition.value
	return result


func _get_country_max_infrastructure_production() -> Dictionary:
	var result := {"success": _world != null, "complete": _world != null,
		"daily_production_pln": 0, "error": ""}
	if _world == null:
		result.error = "world_unavailable"
		return result
	for id in _world.get_active_region_ids():
		var state: RegionState = _world.get_region_state(id)
		if state == null:
			result.success = false
			result.error = "region_state_unavailable"
			return result
		var economy := Economy.calculate(
			state.population.total_population if state.population != null else null,
			100, _economy_config, state.employment_bonus_bps,
			state.population.available_workforce if state.population != null \
				and state.population.workforce_known else null)
		if not economy.get("success", false):
			result.success = false
			result.complete = false
			result.error = economy.get("error", "calculation_failed")
			return result
		if not economy.get("complete", false):
			result.complete = false
			continue
		var addition := _checked_add(result.daily_production_pln,
			int(economy.get("daily_production_pln", 0)))
		if not addition.success:
			result.success = false
			result.error = "overflow"
			return result
		result.daily_production_pln = addition.value
	return result


func _checked_add(left: int, right: int) -> Dictionary:
	if right > 0 and left > 9223372036854775807 - right:
		return {"success": false, "value": 0}
	if right < 0 and left < -9223372036854775807 - 1 - right:
		return {"success": false, "value": 0}
	return {"success": true, "value": left + right}


func _prepare_monthly_migration(candidate_states: Dictionary,
		candidate_demography: Dictionary, elapsed_days: int, calendar_days: int) -> Dictionary:
	var snapshots: Array[Dictionary] = []
	var ids: Array[String] = _world.get_active_region_ids()
	for id in ids:
		var state: RegionState = candidate_states[id]
		var definition = _catalog.get_region(id)
		var demography_state: DemographyState = candidate_demography[id]
		var population = state.population
		snapshots.append({"region_id": id, "country_id": definition.country_id,
			"population_known": population != null,
			"population": population.total_population if population != null else null,
			"housing_capacity_people": demography_state.housing_capacity_people,
			"infrastructure_index": state.infrastructure_index,
			"employment_bonus_bps": state.employment_bonus_bps,
			"workforce_known": population.workforce_known if population != null else false,
			"workforce_capacity": population.workforce_capacity if population != null else 0,
			"reserved_workforce": population.reserved_workforce if population != null else 0})
	var plan := MigrationPlanner.plan(snapshots, _migration_config, elapsed_days, calendar_days,
		_scenario_id, _current_date.substr(0, 7))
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
			old_state.infrastructure_index, population_state, old_state.active_order_ids,
			old_state.employment_bonus_bps)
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
	var economy := get_country_economy(country_id)
	var maintenance := _daily_maintenance_cost()
	var maintenance_cost: Variant = maintenance.amount_pln if maintenance.get("success", false) else null
	var forecast_available: bool = economy.get("success", false) \
		and (economy.get("known_regions", 0) > 0 or economy.get("complete", false)) \
		and maintenance.get("success", false)
	var net_forecast: Variant = economy.daily_investment_contribution_pln - maintenance.amount_pln \
		if forecast_available else null
	var actual_balance_delta: Variant = null
	var unpaid_maintenance_forecast: Variant = null
	if economy.get("success", false) and economy.get("complete", false) \
			and maintenance.get("success", false):
		var funds_after_income := _checked_add(_budget, economy.daily_investment_contribution_pln)
		if funds_after_income.success:
			var maintenance_paid: int = mini(maintenance.amount_pln, funds_after_income.value)
			var settled_delta := _checked_add(economy.daily_investment_contribution_pln, -maintenance_paid)
			if settled_delta.success:
				actual_balance_delta = settled_delta.value
				unpaid_maintenance_forecast = maintenance.amount_pln - maintenance_paid
	return {"investment_budget_pln": _budget,
		"daily_investment_forecast_pln": economy.daily_investment_contribution_pln,
		"daily_infrastructure_maintenance_pln": maintenance_cost,
		"daily_economic_balance_delta_pln": net_forecast,
		"daily_available_funds_delta_pln": net_forecast,
		"daily_actual_balance_delta_pln": actual_balance_delta,
		"daily_unpaid_maintenance_forecast_pln": unpaid_maintenance_forecast,
		"forecast_success": economy.success, "forecast_complete": economy.complete,
		"known_regions": economy.known_regions, "unknown_regions": economy.unknown_regions}


func get_region_demography(region_id: String) -> Dictionary:
	if _world == null or not _demography_states.has(region_id):
		return {}
	var state = _world.get_region_state(region_id)
	var demography_state: DemographyState = _demography_states[region_id]
	var population: Variant = state.population.total_population if state.population != null else null
	var attractiveness := Attractiveness.calculate(state.infrastructure_index,
		state.employment_bonus_bps)
	var capacity: Variant = demography_state.housing_capacity_people
	var available: Variant = maxi(0, capacity - population) if capacity != null and population != null else null
	return {"region_id": region_id, "population_people": population,
		"population_known": population != null, "housing_capacity_people": capacity,
		"available_housing_people": available,
		"employment_bonus_bps": state.employment_bonus_bps,
		"attractiveness_score": attractiveness.attractiveness_score,
		"last_migration": get_last_region_migration(region_id)}


func get_migration_config() -> Dictionary:
	return _migration_config.duplicate(true) if _world != null else {}


func get_region_attractiveness(region_id: String):
	if _world == null:
		return null
	var state = _world.get_region_state(region_id)
	if state == null:
		return null
	var result := Attractiveness.calculate(state.infrastructure_index,
		state.employment_bonus_bps)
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


func get_regional_problem_signals() -> Array[Dictionary]:
	return _active_regional_problem_signals.duplicate(true) if _world != null else []


func get_last_regional_problem_signal_changes() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if _world == null:
		return result
	var changes: Variant = _last_month_summary.get("regional_problem_signal_changes", [])
	if not changes is Array:
		return result
	for change in changes:
		if change is Dictionary:
			result.append(change.duplicate(true))
	return result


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
	var has_type_id: bool = command.has("investment_type_id")
	if command.size() != (4 if has_type_id else 3) or not command.get("type") is String \
			or not command.get("region_id") is String or not command.get("scale") is String:
		return quote
	if command.type != "start_infrastructure_investment":
		return quote
	var investment_type_id: Variant = command.get("investment_type_id",
		InvestmentConfig.DEFAULT_PROJECT_TYPE_ID)
	if not investment_type_id is String:
		return quote
	var project_type := InvestmentConfig.get_project_type(investment_type_id)
	if project_type.is_empty():
		quote.reason = "unknown_project_type"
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
	var scale := InvestmentConfig.get_scale_from_catalog(_investment_scale_catalog, command.scale)
	if scale.is_empty():
		quote.reason = "unknown_scale"
		return quote
	var effect := InvestmentConfig.get_effect(investment_type_id, command.scale)
	if effect.is_empty():
		quote.reason = "project_type_unavailable"
		return quote
	var end_date := _current_date
	for day in scale.duration_days:
		end_date = Calendar.next_day(end_date)
		if end_date.is_empty():
			quote.reason = "date_out_of_range"
			return quote
	quote.merge({"investment_type_id": investment_type_id,
		"investment_scale": command.scale})
	quote.merge(scale)
	quote.merge({"budget_pln": _budget, "balance_after_pln": _budget - scale.cost_pln,
		"end_date": end_date})
	var infrastructure_gain: int = int(effect.get("infrastructure_gain", 0))
	var employment_bonus_gain: int = int(effect.get("employment_bonus_bps", 0))
	var housing_capacity_gain: int = int(effect.get("housing_capacity_people", 0))
	var current_index: int = state.infrastructure_index
	var predicted_index: int = current_index + infrastructure_gain
	var current_employment_bonus: int = state.employment_bonus_bps
	var predicted_employment_bonus: int = current_employment_bonus + employment_bonus_gain
	var demography_state: DemographyState = _demography_states[id]
	var current_housing_capacity: Variant = demography_state.housing_capacity_people
	var predicted_housing_capacity: Variant = current_housing_capacity
	if housing_capacity_gain > 0:
		if not current_housing_capacity is int:
			quote.reason = "housing_capacity_unknown"
			return quote
		if current_housing_capacity > 9223372036854775807 - housing_capacity_gain:
			quote.reason = "housing_capacity_overflow"
			return quote
		predicted_housing_capacity = current_housing_capacity + housing_capacity_gain
	quote.merge({"current_index": current_index, "predicted_index": predicted_index,
		"current_employment_bonus_bps": current_employment_bonus,
		"predicted_employment_bonus_bps": predicted_employment_bonus,
		"current_housing_capacity_people": current_housing_capacity,
		"predicted_housing_capacity_people": predicted_housing_capacity})
	quote.merge(effect)
	if infrastructure_gain > 100 - current_index:
		quote.reason = "effect_exceeds_maximum" if current_index < 100 else "infrastructure_maximum"
		return quote
	if employment_bonus_gain > InvestmentConfig.MAX_EMPLOYMENT_BONUS_BPS - current_employment_bonus:
		quote.reason = "employment_bonus_maximum"
		return quote
	var maintenance_delta := {"success": true, "amount_pln": 0}
	if infrastructure_gain > 0:
		maintenance_delta = MaintenanceConfig.daily_delta(state.infrastructure_index,
			predicted_index, _maintenance_config)
	if not maintenance_delta.success:
		quote.reason = "invalid_maintenance_data"
		return quote
	quote["daily_maintenance_delta_pln"] = maintenance_delta.amount_pln
	var population = state.population.total_population if state.population != null else null
	var available_workforce: Variant = state.population.available_workforce \
		if state.population != null and state.population.workforce_known else null
	var before_economy := Economy.calculate(population, state.infrastructure_index,
		_economy_config, current_employment_bonus, available_workforce)
	var after_economy := Economy.calculate(population, predicted_index,
		_economy_config, predicted_employment_bonus, available_workforce)
	if before_economy.success and after_economy.success and before_economy.complete and after_economy.complete:
		quote["economy_forecast_available"] = true
		quote["employment_delta_people"] = after_economy.employed_people - before_economy.employed_people
		quote["current_employed_people"] = before_economy.employed_people
		quote["predicted_employed_people"] = after_economy.employed_people
		quote["available_workforce_people"] = after_economy.get("available_workforce_people")
		var workforce_limited := false
		if employment_bonus_gain > 0 and available_workforce is int:
			var uncapped_after_economy := Economy.calculate(population, predicted_index,
				_economy_config, predicted_employment_bonus)
			workforce_limited = uncapped_after_economy.get("success", false) \
				and uncapped_after_economy.get("complete", false) \
				and int(uncapped_after_economy.get("employed_people", 0)) > after_economy.employed_people
		quote["workforce_limited"] = workforce_limited
		var investment_delta: int = after_economy.daily_investment_contribution_pln \
			- before_economy.daily_investment_contribution_pln
		quote.merge({"production_delta_pln": after_economy.daily_production_pln - before_economy.daily_production_pln,
			"tax_delta_pln": after_economy.daily_tax_revenue_pln - before_economy.daily_tax_revenue_pln,
			"investment_delta_pln": investment_delta,
			"daily_available_funds_delta_pln": investment_delta - maintenance_delta.amount_pln})
	else:
		quote.merge({"economy_forecast_available": false})
	if _orders.has(id):
		quote.reason = "investment_in_progress"
	elif quote.predicted_index > 100:
		quote.reason = "effect_exceeds_maximum"
	elif _budget < scale.cost_pln:
		quote.reason = "insufficient_funds"
	else:
		quote.available = true
		quote.reason = ""
	return quote


func quote_investment_cancellation(command: Dictionary) -> Dictionary:
	var quote := {"available": false, "reason": "invalid_parameters"}
	if _world == null:
		quote.reason = "uninitialized"
		return quote
	if command.size() != 2 or command.get("type") != "cancel_infrastructure_investment" \
			or not command.get("order_id") is String or command.order_id.is_empty():
		return quote
	var order_id: String = command.order_id
	var region_id := ""
	var order: Dictionary = {}
	for candidate_region_id in _orders:
		var candidate: Dictionary = _orders[candidate_region_id]
		if candidate.get("order_id") != order_id:
			continue
		if not order.is_empty():
			quote.reason = "invalid_order_state"
			return quote
		region_id = str(candidate_region_id)
		order = candidate
	if order.is_empty():
		quote.reason = "order_not_active"
		return quote
	var definition = _catalog.get_region(region_id)
	var state: RegionState = _world.get_region_state(region_id)
	if definition == null or state == null or definition.admin_level != 1:
		quote.reason = "inactive_region"
		return quote
	if not order.has_all(["order_id", "region_id", "country_id", "investment_scale", "cost_pln",
			"duration_days", "completed_days", "infrastructure_gain", "start_date",
			"start_step_index", "end_date", "status"]):
		quote.reason = "invalid_order_state"
		return quote
	var investment_type_id: Variant = order.get("investment_type_id",
		InvestmentConfig.DEFAULT_PROJECT_TYPE_ID)
	var employment_bonus_bps: Variant = order.get("employment_bonus_bps", 0)
	var housing_capacity_effect: Variant = order.get("housing_capacity_people", 0)
	if order.region_id != region_id or order.country_id != _country_id \
			or state.territorial_control.controller_country_id != _country_id:
		quote.reason = "not_controlled"
		return quote
	var scale := InvestmentConfig.get_scale(str(order.investment_scale))
	if scale.is_empty() or not investment_type_id is String or order.status != "IN_PROGRESS" \
			or not order.cost_pln is int or not order.duration_days is int \
			or not order.infrastructure_gain is int \
			or not employment_bonus_bps is int or not housing_capacity_effect is int \
			or not InvestmentConfig.is_valid_order_contract(investment_type_id,
				str(order.investment_scale), order.cost_pln, order.duration_days,
				order.infrastructure_gain, employment_bonus_bps, housing_capacity_effect) \
			or not order.completed_days is int or order.completed_days < 0 \
			or order.completed_days >= order.duration_days \
			or not order.start_step_index is int or order.start_step_index < 0 \
			or order.start_step_index > _step_index \
			or order.completed_days != _step_index - order.start_step_index \
			or not order.start_date is String or not DomainDate.is_valid(order.start_date) \
			or not order.end_date is String or not DomainDate.is_valid(order.end_date) \
			or state.active_order_ids.size() != 1 or not state.active_order_ids.has(order_id):
		quote.reason = "invalid_order_state"
		return quote
	var expected_current_date: String = order.start_date
	var expected_end_date: String = order.start_date
	for day in order.duration_days:
		expected_end_date = Calendar.next_day(expected_end_date)
		if expected_end_date.is_empty():
			quote.reason = "invalid_order_state"
			return quote
		if day < order.completed_days:
			expected_current_date = expected_end_date
	if expected_current_date != _current_date or expected_end_date != order.end_date:
		quote.reason = "invalid_order_state"
		return quote
	var remaining_days: int = order.duration_days - order.completed_days
	var refund_pln: int = calculate_cancellation_refund(order.cost_pln, remaining_days,
		order.duration_days)
	if refund_pln < 0:
		quote.reason = "overflow"
		return quote
	quote.merge({"available": true, "reason": "", "order_id": order_id,
		"region_id": region_id, "region_name": get_region_name(region_id),
		"investment_type_id": investment_type_id,
		"investment_scale": order.investment_scale, "start_date": order.start_date,
		"current_date": _current_date, "cost_pln": order.cost_pln,
		"duration_days": order.duration_days, "completed_days": order.completed_days,
		"remaining_days": remaining_days, "refund_pln": refund_pln,
		"net_cost_pln": order.cost_pln - refund_pln}, true)
	return quote


## Computes floor(cost × remaining / duration × refund rate) without an
## overflowing product or an intermediate rounding. The final division is the
## only rounding point in the refund formula.
static func calculate_cancellation_refund(cost_pln: int, remaining_days: int,
		duration_days: int) -> int:
	return InvestmentConfig.calculate_cancellation_refund(cost_pln, remaining_days,
		duration_days)


func quote_development_program(command: Dictionary) -> Dictionary:
	var result := {"available": false, "reason": "invalid_command",
		"program_type": "", "deadline_date": "", "baseline_value": 0,
		"target_value": 0, "unit": "", "region_targets": []}
	if _world == null or command.size() != 2 or command.get("type") != "start_development_program" \
			or not command.get("program_type") is String:
		return result
	var program_type: String = command.program_type
	result.program_type = program_type
	if program_type not in DevelopmentProgram.template_types():
		result.reason = "unknown_program_type"
		return result
	if _development_program.get("status", "") == DevelopmentProgram.STATUS_ACTIVE:
		result.reason = "program_already_active"
		return result
	var deadline_date := DevelopmentProgram.deadline_for(_current_date)
	if deadline_date.is_empty():
		result.reason = "deadline_out_of_range"
		return result
	result.deadline_date = deadline_date
	if program_type == DevelopmentProgram.TYPE_COUNTRY_PRODUCTION:
		var economy := get_country_economy(_country_id)
		if not economy.get("success", false) or not economy.get("complete", false) \
				or not economy.get("daily_production_pln") is int \
				or economy.daily_production_pln <= 0:
			result.reason = "country_production_unavailable"
			return result
		var target := DevelopmentProgram.country_production_target(economy.daily_production_pln)
		if target <= economy.daily_production_pln:
			result.reason = "country_production_unavailable"
			return result
		var maximum_economy := _get_country_max_infrastructure_production()
		if not maximum_economy.get("success", false) \
				or not maximum_economy.get("complete", false) \
				or not maximum_economy.get("daily_production_pln") is int:
			result.reason = "country_production_unavailable"
			return result
		if maximum_economy.daily_production_pln < target:
			result.reason = "country_production_target_unreachable"
			return result
		result.baseline_value = economy.daily_production_pln
		result.target_value = target
		result.unit = "PLN/day"
	elif program_type == DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT:
		var candidates: Array[Dictionary] = []
		for region_id in _world.get_active_region_ids():
			var state: RegionState = _world.get_region_state(region_id)
			if state == null or state.territorial_control.controller_country_id != _country_id:
				continue
			candidates.append({"region_id": region_id,
				"baseline_value": state.infrastructure_index})
		if candidates.size() < DevelopmentProgram.REGIONAL_TARGET_COUNT:
			result.reason = "regional_data_unavailable"
			return result
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if a.baseline_value != b.baseline_value:
				return a.baseline_value < b.baseline_value
			return a.region_id < b.region_id)
		var has_room_to_develop := false
		var region_targets: Array[Dictionary] = []
		for state in candidates:
			if state.baseline_value < 100:
				has_room_to_develop = true
		for index in DevelopmentProgram.REGIONAL_TARGET_COUNT:
			var candidate: Dictionary = candidates[index]
			region_targets.append({"region_id": candidate.region_id,
				"baseline_value": candidate.baseline_value,
				"target_value": mini(100, candidate.baseline_value + DevelopmentProgram.REGIONAL_GAIN_POINTS)})
		if not has_room_to_develop:
			result.reason = "all_regions_at_maximum"
			return result
		result.region_targets = region_targets
		result.baseline_value = 0
		result.target_value = 10000
		result.unit = "basis_points"
	else:
		result.baseline_value = 0
		result.target_value = DevelopmentProgram.MONTHLY_NET_TARGET
		result.unit = "months"
	result.available = true
	result.reason = ""
	return result


func quote_development_program_cancellation(command: Dictionary) -> Dictionary:
	var result := {"available": false, "reason": "invalid_program"}
	if _world == null or command.size() != 2 \
			or command.get("type") != "cancel_development_program" \
			or not command.get("program_id") is String:
		return result
	if _development_program.get("status", "") != DevelopmentProgram.STATUS_ACTIVE \
			or command.program_id != _development_program.get("program_id", ""):
		return result
	result.available = true
	result.reason = ""
	return result


func _find_policy_completion_report(order_id: String) -> InvestmentReport:
	if order_id.is_empty():
		return null
	for report: InvestmentReport in _investment_completion_reports:
		if report.order_id == order_id:
			return report
	return null


func _find_policy_cancellation_report(order_id: String) -> InvestmentCancellationReport:
	if order_id.is_empty():
		return null
	for report: InvestmentCancellationReport in _investment_cancellation_reports:
		if report.order_id == order_id:
			return report
	return null


func _policy_alternative_delay_is_causal(decision: Dictionary) -> bool:
	var saved_causality: Variant = decision.get("alternative_delay_caused_by_decision")
	if saved_causality is bool:
		return saved_causality
	var budget_before: Variant = decision.get("budget_before_pln", -1)
	var selected_cost: Variant = decision.get("cost_pln", -1)
	var alternative_cost: Variant = decision.get("alternative_cost_pln", -1)
	return budget_before is int and selected_cost is int and alternative_cost is int \
			and budget_before >= selected_cost and budget_before >= alternative_cost \
			and budget_before - selected_cost < alternative_cost


func _refresh_policy_primary_project(decision: Dictionary) -> void:
	if decision.get("status") != "IN_PROGRESS":
		return
	var order_id: String = str(decision.get("investment_order_id", ""))
	var completion_report := _find_policy_completion_report(order_id)
	if completion_report != null:
		decision.status = "COMPLETED"
		decision.result_date = completion_report.completion_date
		decision.actual_refund_pln = 0
		decision.net_cost_pln = completion_report.cost_pln
		return
	var cancellation_report := _find_policy_cancellation_report(order_id)
	if cancellation_report != null:
		decision.status = "CANCELLED"
		decision.result_date = cancellation_report.cancellation_date
		decision.actual_refund_pln = cancellation_report.refund_pln
		decision.net_cost_pln = cancellation_report.net_cost_pln


func _refresh_policy_alternative_project(decision: Dictionary,
		count_simulation_day: bool) -> void:
	var previous_status: String = str(decision.get("alternative_status", "AVAILABLE"))
	if previous_status in ["COMPLETED", "CANCELLED"]:
		return
	var alternative_region_id: String = str(decision.get("alternative_region_id", ""))
	var alternative_order_id: String = str(decision.get("alternative_order_id", ""))
	var alternative_order: Dictionary = _orders.get(alternative_region_id, {})
	var active_order_matches: bool = not alternative_order.is_empty() \
		and alternative_order.get("investment_type_id") == decision.get("alternative_type_id") \
		and alternative_order.get("investment_scale") == decision.get("alternative_scale")
	if previous_status == "IN_PROGRESS":
		if active_order_matches and (alternative_order_id.is_empty() \
				or alternative_order.get("order_id") == alternative_order_id):
			decision.alternative_order_id = str(alternative_order.get("order_id", ""))
			decision.alternative_start_date = str(alternative_order.get("start_date", _current_date))
			decision.alternative_expected_completion_date = str(alternative_order.get("end_date", ""))
			return
		var completion_report := _find_policy_completion_report(alternative_order_id)
		if completion_report != null:
			decision.alternative_status = "COMPLETED"
			decision.alternative_result_date = completion_report.completion_date
			decision.alternative_actual_refund_pln = 0
			decision.alternative_net_cost_pln = completion_report.cost_pln
			decision.alternative_unavailable_reason = ""
			return
		var cancellation_report := _find_policy_cancellation_report(alternative_order_id)
		if cancellation_report != null:
			decision.alternative_status = "CANCELLED"
			decision.alternative_result_date = cancellation_report.cancellation_date
			decision.alternative_actual_refund_pln = cancellation_report.refund_pln
			decision.alternative_net_cost_pln = cancellation_report.net_cost_pln
			decision.alternative_unavailable_reason = ""
		return
	if active_order_matches:
		var alternative_start_date: String = str(alternative_order.get("start_date", _current_date))
		if previous_status == "DELAYED_BUDGET" \
				and _policy_alternative_delay_is_causal(decision) \
				and not bool(decision.get("alternative_delay_closed", false)):
			decision.alternative_available_again_date = alternative_start_date
			decision.alternative_delay_closed = true
		decision.alternative_status = "IN_PROGRESS"
		decision.alternative_order_id = str(alternative_order.get("order_id", ""))
		decision.alternative_start_date = alternative_start_date
		decision.alternative_expected_completion_date = str(
			alternative_order.get("end_date", decision.get("alternative_expected_completion_date", "")))
		decision.alternative_unavailable_reason = ""
		return
	var alternative_command := {"type": "start_infrastructure_investment",
		"region_id": alternative_region_id,
		"investment_type_id": str(decision.get("alternative_type_id", "")),
		"scale": str(decision.get("alternative_scale", ""))}
	var alternative_quote := quote_infrastructure_investment(alternative_command)
	var delay_is_open_and_causal: bool = _policy_alternative_delay_is_causal(decision) \
		and not bool(decision.get("alternative_delay_closed", false))
	if alternative_quote.get("available", false):
		if previous_status == "DELAYED_BUDGET" and delay_is_open_and_causal:
			decision.alternative_available_again_date = _current_date
			decision.alternative_delay_closed = true
		decision.alternative_status = "AVAILABLE"
		decision.alternative_unavailable_reason = ""
	elif alternative_quote.get("reason") == "insufficient_funds":
		if delay_is_open_and_causal:
			if previous_status == "DELAYED_BUDGET":
				if count_simulation_day:
					decision.alternative_delay_days = int(decision.get("alternative_delay_days", 0)) + 1
			else:
				decision.alternative_delay_started_date = _current_date
			decision.alternative_status = "DELAYED_BUDGET"
			decision.alternative_unavailable_reason = ""
		else:
			decision.alternative_status = "UNAVAILABLE"
			decision.alternative_unavailable_reason = "insufficient_funds_unrelated"
	else:
		if previous_status == "DELAYED_BUDGET" and delay_is_open_and_causal:
			decision.alternative_delay_closed = true
		decision.alternative_status = "UNAVAILABLE"
		decision.alternative_unavailable_reason = str(alternative_quote.get("reason", ""))


func _refresh_political_assessment(count_simulation_day: bool) -> void:
	if _world == null:
		return
	if _political_assessment_state.is_empty():
		_political_assessment_state = _create_political_assessment_state()
		if _political_assessment_state.is_empty():
			return
	var latest := get_last_administrative_decision()
	if not latest.is_empty():
		var previous := latest.duplicate(true)
		if not latest.has("alternative_delay_caused_by_decision"):
			latest.alternative_delay_caused_by_decision = _policy_alternative_delay_is_causal(latest)
		if not latest.has("alternative_delay_closed"):
			latest.alternative_delay_closed = not str(latest.get(
				"alternative_available_again_date", "")).is_empty()
		for key in ["alternative_result_date", "alternative_unavailable_reason"]:
			if not latest.has(key):
				latest[key] = ""
		for key in ["alternative_actual_refund_pln", "alternative_net_cost_pln"]:
			if not latest.has(key):
				latest[key] = 0
		_refresh_policy_primary_project(latest)
		_refresh_policy_alternative_project(latest, count_simulation_day)
		if latest != previous:
			_political_assessment_state = PoliticalAssessment.replace_decision(
				_political_assessment_state, str(latest.decision_id), latest)
	var housing_region_id: String = str(_political_assessment_state.get("housing_region_id", ""))
	var regional_region_id: String = str(_political_assessment_state.get("regional_region_id", ""))
	var housing_state: RegionState = _world.get_region_state(housing_region_id)
	var regional_state: RegionState = _world.get_region_state(regional_region_id)
	if housing_state == null or regional_state == null or housing_state.population == null:
		return
	var demography_state: DemographyState = _demography_states.get(housing_region_id)
	if demography_state == null or not demography_state.housing_capacity_people is int:
		return
	var alternative_status := str(get_last_administrative_decision().get("alternative_status", "AVAILABLE"))
	var updated_state := PoliticalAssessment.update(_political_assessment_state, _current_date,
		housing_state.population.total_population, demography_state.housing_capacity_people,
		regional_state.infrastructure_index, alternative_status, count_simulation_day)
	if updated_state.is_empty():
		return
	_political_assessment_state = updated_state
	political_assessment_changed.emit(get_internal_politics_state())


func _execute_investment_start(command: Dictionary, result: Dictionary,
		policy_record: Dictionary = {}) -> Dictionary:
	var quote := quote_infrastructure_investment(command)
	if not quote.available:
		result.error = ERR_INVALID_PARAMETER
		result["reason"] = quote.reason
		return result
	var id: String = command.region_id
	var state: RegionState = _world.get_region_state(id)
	var order_id := "investment-%08d" % _next_order_id
	if not policy_record.is_empty() \
			and policy_record.get("investment_order_id") != order_id:
		result.error = ERR_INVALID_DATA
		return result
	var order := InvestmentOrder.create(order_id, id, _country_id,
		quote.investment_type_id, command.scale, quote, _current_date, _step_index)
	var next_expenses := _checked_add(_month_finances.investment_expenses_pln, quote.cost_pln)
	var next_net := _checked_add(_month_finances.net_change_pln, -quote.cost_pln)
	if not next_expenses.success or not next_net.success:
		result.error = ERR_INVALID_DATA
		return result
	var order_ids: Array[String] = state.active_order_ids
	order_ids.append(order_id)
	var replacement := RegionState.new(id, state.territorial_control,
		state.infrastructure_index, state.population, order_ids, state.employment_bonus_bps)
	if _world.replace_region_state(replacement) != OK:
		result.error = ERR_INVALID_DATA
		return result
	_budget -= quote.cost_pln
	_month_finances.investment_expenses_pln = next_expenses.value
	_month_finances.net_change_pln = next_net.value
	_month_finances.closing_balance_pln = _budget
	_orders[id] = order
	_next_order_id += 1
	if not policy_record.is_empty():
		_political_assessment_state = PoliticalAssessment.append_decision(
			_political_assessment_state, policy_record)
	_refresh_political_assessment(false)
	result.success = true
	result.changed_region_ids.append(id)
	result["order"] = order.duplicate(true)
	result["investment_quote"] = quote.duplicate(true)
	if not policy_record.is_empty():
		result["decision"] = get_last_administrative_decision()
	investment_budget_changed.emit(_country_id, _budget)
	investment_started.emit(order.duplicate(true))
	regions_changed.emit(result.changed_region_ids.duplicate())
	return result


func _build_ai_policy_candidate(option_id: String, quote: Dictionary) -> Dictionary:
	var is_housing := option_id == "A"
	var forecast: Dictionary = quote.get("forecast", {}).get(
		"option_a" if is_housing else "option_b", {})
	var selected_quote: Dictionary = quote.get("housing_quote", {}) if is_housing \
		else quote.get("alternative_quote", {})
	var region_id := str(quote.get("housing_region_id", "")) if is_housing \
		else str(quote.get("alternative_region_id", ""))
	var regional_satisfaction := 50.0
	for group: Dictionary in forecast.get("groups", []):
		if group.get("group_id") == PoliticalAssessment.REGIONAL_GROUP_ID:
			regional_satisfaction = float(group.get("after_satisfaction", 50.0))
	var approval := float(forecast.get("approval_after_decision", 50.0))
	var stability := float(forecast.get("stability_after_seven_tension_days", 50.0))
	return {"action_id": "policy_housing" if is_housing else "policy_transport",
		"option_id": option_id,
		"region_id": region_id,
		"executor_id": "housing_ministry" if is_housing else "transport_ministry",
		"cost_pln": int(selected_quote.get("cost_pln", 0)),
		"permitted": true,
		"risk_score": 35 if bool(forecast.get("alternative_delayed_by_choice", false)) else 10,
		"goal_impacts": {
			StrategicAiPolicy.GOAL_SOCIAL_STABILITY: roundi((approval + stability) * 0.5),
			StrategicAiPolicy.GOAL_REGIONAL_DEVELOPMENT: roundi(
				(regional_satisfaction + approval) * 0.5),
			StrategicAiPolicy.GOAL_DIPLOMATIC_SECURITY: 50,
		},
		"public_basis": {"cost_pln": int(selected_quote.get("cost_pln", 0)),
			"completion_date": str(selected_quote.get("end_date", "")),
			"approval_after_decision": approval,
			"stability_after_seven_tension_days": stability,
			"regional_satisfaction_after": regional_satisfaction}}


func _process_strategic_ai_mandate() -> Dictionary:
	if _strategic_ai_state.is_empty():
		return {}
	var mandate: Dictionary = get_strategic_ai_mandate()
	if mandate.get("status", "") not in ["PENDING", "WAITING_FOR_RESOURCES"]:
		return {}
	var profile: Dictionary = get_strategic_ai_profile(_country_id)
	var rng_before: int = int(_strategic_ai_state.get("rng_state", 1))
	if _current_date > str(mandate.get("deadline_date", "")):
		return {"decision": _finish_strategic_ai_mandate(mandate, {}, "EXPIRED",
			"Termin mandatu minął przed wykonaniem działania.",
			{"action_id": "wait", "reason": "mandate_expired"}, 0, 0,
			rng_before, rng_before)}
	var quote := quote_administrative_decision()
	if not quote.get("available", false):
		var unavailable_reason := str(quote.get("reason", "decision_unavailable"))
		if unavailable_reason == "insufficient_funds" \
				or unavailable_reason == "alternative_unavailable:insufficient_funds":
			return _wait_for_strategic_ai_resources(mandate,
				{"action_id": "policy_options", "reason": unavailable_reason}, 0,
				rng_before, rng_before)
		return {"decision": _finish_strategic_ai_mandate(mandate, {}, "BLOCKED",
			"Nie ma legalnego działania: aktualna wycena inwestycji jest niedostępna. Mandat zakończono bez wydatku.",
			{"action_id": "wait", "reason": unavailable_reason}, 0, 0,
			rng_before, rng_before)}
	var actions: Array[Dictionary] = [
		_build_ai_policy_candidate("A", quote),
		_build_ai_policy_candidate("B", quote),
		{"action_id": "wait", "cost_pln": 0, "permitted": true, "risk_score": 0,
			"goal_impacts": {StrategicAiPolicy.GOAL_SOCIAL_STABILITY: 50,
				StrategicAiPolicy.GOAL_REGIONAL_DEVELOPMENT: 50,
				StrategicAiPolicy.GOAL_DIPLOMATIC_SECURITY: 50}},
	]
	var plan := StrategicAiPolicy.plan(profile, actions, _budget, mandate,
		_current_date, rng_before)
	if not plan.get("success", false):
		return {"decision": _finish_strategic_ai_mandate(mandate, {}, "BLOCKED",
			"AI nie mogło ocenić dostępnych inwestycji. Mandat zakończono bez wydatku.",
			{"action_id": "wait", "reason": str(plan.get("reason", "invalid_plan"))},
			0, 0, rng_before, rng_before)}
	var rng_after: int = int(plan.get("rng_state", rng_before))
	_strategic_ai_state["rng_state"] = rng_after
	var selected: Dictionary = plan.get("selected_action", {})
	if selected.get("action_id", "") == "wait":
		var legal_actions: Array[Dictionary] = []
		for scored_action: Dictionary in plan.get("scored_actions", []):
			if str(scored_action.get("action_id", "")) != "wait":
				legal_actions.append(scored_action)
		var rejected_actions: Array = plan.get("rejected_actions", [])
		var relevant_rejection := _strategic_ai_mandate_rejection(
			rejected_actions, str(mandate.get("region_id", "")))
		var wait_score := int(selected.get("score", 0))
		if legal_actions.is_empty():
			var blocked_reason := str(relevant_rejection.get("reason", ""))
			if blocked_reason == "insufficient_resources":
				return _wait_for_strategic_ai_resources(mandate, relevant_rejection,
					wait_score, rng_before, rng_after)
			if blocked_reason in ["mandate_limit_exceeded", "executor_not_authorized"]:
				var escalation_rationale := _strategic_ai_escalation_rationale(
					str(mandate.get("goal_id", "")), blocked_reason, relevant_rejection, mandate)
				return {"decision": _finish_strategic_ai_mandate(mandate, {}, "ESCALATED",
					escalation_rationale,
					{"action_id": str(relevant_rejection.get("action_id", "")),
						"reason": blocked_reason,
						"cost_pln": int(relevant_rejection.get("cost_pln", 0))},
					0, wait_score, rng_before, rng_after)}
			var rejected: Dictionary = relevant_rejection
			if rejected.is_empty() and not rejected_actions.is_empty():
				rejected = rejected_actions[0].duplicate(true)
			if rejected.is_empty():
				rejected = {"action_id": "wait", "reason": "no_legal_action"}
			return {"decision": _finish_strategic_ai_mandate(mandate, selected, "BLOCKED",
				_strategic_ai_no_legal_action_rationale(str(mandate.get("goal_id", ""))),
				rejected, 0, wait_score, rng_before, rng_after)}
		var best_legal_action: Dictionary = plan.get("rejected_alternative", {})
		return {"decision": _finish_strategic_ai_mandate(mandate, selected, "WAITED",
			_strategic_ai_wait_rationale(str(mandate.get("goal_id", "")),
				selected, best_legal_action),
			best_legal_action, 0, wait_score, rng_before, rng_after)}
	var option_id := "A" if selected.action_id == "policy_housing" else "B"
	_processing_strategic_ai_mandate = true
	var command_result: Dictionary = execute_command({
		"type": "commit_administrative_decision",
		"decision_id": PoliticalAssessment.DECISION_ID,
		"option_id": option_id,
		"actor": "ai"})
	_processing_strategic_ai_mandate = false
	if not command_result.get("success", false):
		if str(command_result.get("reason", "")) == "insufficient_funds":
			return _wait_for_strategic_ai_resources(mandate, selected,
				int(selected.get("score", 0)), rng_before, rng_after)
		return {"decision": _finish_strategic_ai_mandate(mandate, {}, "BLOCKED",
			"Wspólne polecenie nie zatwierdziło inwestycji. Mandat zakończono bez wydatku.",
			{"action_id": str(selected.get("action_id", "")),
				"reason": str(command_result.get("reason", "unknown"))},
			0, int(selected.get("score", 0)), rng_before, rng_after)}
	var alternative: Dictionary = plan.get("rejected_alternative", {})
	var rationale := _strategic_ai_rationale(str(plan.get("goal_id", "")), selected)
	var decision := _finish_strategic_ai_mandate(mandate, selected, "EXECUTED",
		rationale, alternative, int(selected.get("cost_pln", 0)),
		int(selected.get("score", 0)), rng_before, rng_after)
	var latest: Dictionary = get_last_administrative_decision()
	if not latest.is_empty() and str(command_result.get("decision", {}).get("decision_id", "")) \
			== str(latest.get("decision_id", "")):
		latest["ai_decision_id"] = str(decision.get("decision_id", ""))
		latest["ai_goal_id"] = str(decision.get("goal_id", ""))
		latest["ai_rationale"] = rationale
		latest["ai_rejected_alternative"] = alternative.duplicate(true)
		_political_assessment_state = PoliticalAssessment.replace_decision(
			_political_assessment_state, str(latest.decision_id), latest)
		_refresh_political_assessment(false)
	return {"decision": decision, "command": command_result}


func _wait_for_strategic_ai_resources(mandate: Dictionary,
		rejected_action: Dictionary, selected_score: int,
		rng_before: int, rng_after: int) -> Dictionary:
	var changed: bool = mandate.get("status") != "WAITING_FOR_RESOURCES" \
		or str(mandate.get("last_wait_reason", "")) != "insufficient_resources"
	var decision: Dictionary = {}
	var needs_wait_record := str(mandate.get("decision_id", "")).is_empty()
	if needs_wait_record:
		var recorded_rejection := rejected_action.duplicate(true)
		if recorded_rejection.is_empty():
			recorded_rejection = {"action_id": "policy_options", "reason": "insufficient_resources"}
		var wait_action := {"action_id": "wait", "region_id": str(mandate.get("region_id", ""))}
		var action_name := _strategic_ai_action_name(
			str(recorded_rejection.get("action_id", "policy_options")))
		var action_cost := int(recorded_rejection.get("cost_pln", 0))
		var resource_detail := "Dostępny budżet wynosi %d PLN, ale nie wystarcza na wycenę wymaganych inwestycji." % _budget
		if action_cost > 0:
			resource_detail = "Koszt %s wynosi %d PLN, a dostępny budżet %d PLN." % [
				action_name, action_cost, _budget]
		var wait_rationale := "Cel %s. Brakuje środków: %s AI będzie czekać na budżet; nie zlecono wydatku." % [
			_strategic_ai_goal_name(str(mandate.get("goal_id", ""))), resource_detail]
		decision = _append_strategic_ai_decision(_country_id,
			str(mandate.get("goal_id", "")), wait_action, "WAITED", wait_rationale,
			recorded_rejection, 0, selected_score, rng_before, rng_after,
			str(mandate.get("mandate_id", "")))
		if not decision.is_empty():
			mandate["decision_id"] = str(decision.get("decision_id", ""))
	mandate["status"] = "WAITING_FOR_RESOURCES"
	mandate["last_wait_reason"] = "insufficient_resources"
	_strategic_ai_state["active_mandate"] = mandate
	if changed or needs_wait_record:
		ai_mandate_changed.emit(mandate.duplicate(true))
	if not decision.is_empty():
		ai_decision_recorded.emit(decision.duplicate(true))
	return {"waiting": true, "reason": "insufficient_resources", "decision": decision}


func _strategic_ai_rationale(goal_id: String, action: Dictionary) -> String:
	var breakdown: Dictionary = action.get("score_breakdown", {})
	return "Cel %s. Ocena %d, korzyść %d, kara kosztu %d, kara ryzyka %d. AI wykorzystało bieżącą wycenę i prognozę widoczną graczowi." % [
		_strategic_ai_goal_name(goal_id), int(action.get("score", 0)),
		int(breakdown.get("benefit_score", 0)), int(breakdown.get("cost_penalty", 0)),
		int(breakdown.get("risk_penalty", 0))]


func _strategic_ai_goal_name(goal_id: String) -> String:
	return {
		StrategicAiPolicy.GOAL_SOCIAL_STABILITY: "stabilność społeczna",
		StrategicAiPolicy.GOAL_REGIONAL_DEVELOPMENT: "rozwój regionalny",
		StrategicAiPolicy.GOAL_DIPLOMATIC_SECURITY: "bezpieczeństwo dyplomatyczne",
	}.get(goal_id, "cel strategiczny")


func _strategic_ai_action_name(action_id: String) -> String:
	return {
		"policy_housing": "inwestycja mieszkaniowa",
		"policy_transport": "inwestycja transportowa",
		"policy_options": "wymagane inwestycje",
	}.get(action_id, "inwestycja")


func _strategic_ai_wait_rationale(goal_id: String, wait_action: Dictionary,
		best_legal_action: Dictionary) -> String:
	var goal_name := _strategic_ai_goal_name(goal_id)
	if best_legal_action.is_empty():
		return "Cel %s. Nie ma legalnego działania inwestycyjnego w zakresie mandatu. Mandat zakończono bez wydatku." % goal_name
	var breakdown: Dictionary = best_legal_action.get("score_breakdown", {})
	var action_score := int(best_legal_action.get("score", 0))
	var wait_score := int(wait_action.get("score", 0))
	var comparison := "niższą ocenę niż oczekiwanie" if action_score < wait_score \
		else "taką samą ocenę co oczekiwanie"
	return "Cel %s. Najlepsze legalne działanie (%s) uzyskało %d pkt: korzyść %d, kara kosztu %d, kara ryzyka %d. Oczekiwanie uzyskało %d pkt; inwestycja miała %s, więc AI jej nie zleciło." % [
		goal_name,
		_strategic_ai_action_name(str(best_legal_action.get("action_id", ""))),
		action_score,
		int(breakdown.get("benefit_score", 0)),
		int(breakdown.get("cost_penalty", 0)),
		int(breakdown.get("risk_penalty", 0)),
		wait_score, comparison]


func _strategic_ai_no_legal_action_rationale(goal_id: String) -> String:
	return "Cel %s. Nie ma legalnego działania inwestycyjnego w zakresie mandatu. Mandat zakończono bez wydatku." % _strategic_ai_goal_name(goal_id)


func _strategic_ai_mandate_rejection(rejected_actions: Array,
		region_id: String) -> Dictionary:
	for reason in ["insufficient_resources", "executor_not_authorized", "mandate_limit_exceeded"]:
		for rejection_value in rejected_actions:
			if not rejection_value is Dictionary:
				continue
			if str(rejection_value.get("region_id", "")) == region_id \
					and str(rejection_value.get("reason", "")) == reason:
				return rejection_value.duplicate(true)
	return {}


func _strategic_ai_escalation_rationale(goal_id: String, reason: String,
		rejection: Dictionary, mandate: Dictionary) -> String:
	var goal_name := _strategic_ai_goal_name(goal_id)
	var action_name := _strategic_ai_action_name(str(rejection.get("action_id", "")))
	if reason == "mandate_limit_exceeded":
		return "Cel %s. Koszt %s (%d PLN) przekracza limit mandatu (%d PLN). Sprawa wróciła do gracza przed wydatkiem." % [
			goal_name, action_name, int(rejection.get("cost_pln", 0)),
			int(mandate.get("limit_pln", 0))]
	return "Cel %s. Wskazany wykonawca nie ma uprawnień do realizacji: %s. Sprawa wróciła do gracza przed wydatkiem." % [
		goal_name, action_name]


func _diplomatic_ai_goal_impacts(response: String, reason_id: String) -> Dictionary:
	if response == DiplomacySystem.OFFER_ACCEPTED:
		return {StrategicAiPolicy.GOAL_SOCIAL_STABILITY: 65,
			StrategicAiPolicy.GOAL_REGIONAL_DEVELOPMENT: 60,
			StrategicAiPolicy.GOAL_DIPLOMATIC_SECURITY: 80}
	if response == "COUNTEROFFER":
		return {StrategicAiPolicy.GOAL_SOCIAL_STABILITY: 60,
			StrategicAiPolicy.GOAL_REGIONAL_DEVELOPMENT: 55,
			StrategicAiPolicy.GOAL_DIPLOMATIC_SECURITY: 75}
	var security_impact := 80 if reason_id in ["insufficient_trust_or_security",
		"cost_exceeds_diplomatic_limit"] else 45
	return {StrategicAiPolicy.GOAL_SOCIAL_STABILITY: 55,
		StrategicAiPolicy.GOAL_REGIONAL_DEVELOPMENT: 50,
		StrategicAiPolicy.GOAL_DIPLOMATIC_SECURITY: security_impact}


func _diplomatic_ai_rationale(goal_id: String, recommendation: Dictionary,
		selected: Dictionary) -> String:
	var response_name := "przyjęcie" if selected.get("action_id") == "diplomacy_accept" else \
		"odrzucenie" if selected.get("action_id") == "diplomacy_reject" else \
		"kontrpropozycję" if selected.get("action_id") == "diplomacy_counter" else "oczekiwanie"
	var reason_id := str(recommendation.get("reason_id", ""))
	var reason_name := DiplomacySystem.reason_name(reason_id)
	if reason_id.is_empty():
		reason_name = "brak dodatkowego uzasadnienia"
	return "Cel %s. AI wybrało %s na podstawie widocznych warunków oferty i relacji. Uzasadnienie rekomendacji: %s." % [
		_strategic_ai_goal_name(goal_id), response_name, reason_name]


func _diplomatic_ai_wait_signature(offer: Dictionary, recommendation: Dictionary,
		wait_reason: String) -> String:
	var signature_data := {
		"offer_id": str(offer.get("offer_id", "")),
		"counter_round": int(offer.get("counter_round", 0)),
		"terms": _canonical_diplomatic_terms(offer.get("terms", {})),
		"response": str(recommendation.get("response", "")),
		"recommendation_reason": str(recommendation.get("reason_id", "")),
		"counter_terms": _canonical_diplomatic_terms(
			recommendation.get("counter_terms", {})),
		"wait_reason": wait_reason,
	}
	return JSON.stringify(signature_data).sha256_text()


func _diplomatic_ai_wait_reason_text(reason: String) -> String:
	match reason:
		"insufficient_funds":
			return "Budżet nie wystarcza na koszt tej umowy."
		"already_in_force":
			return "Umowa tego typu już obowiązuje."
		"invalid_date":
			return "Nie można wyznaczyć prawidłowego terminu umowy."
		_:
			return "Umowa pozostała nierozstrzygnięta i zostanie oceniona ponownie."


func _canonical_diplomatic_terms(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	var obligations: Array[String] = []
	var obligation_values: Variant = value.get("obligations", [])
	if obligation_values is Array:
		for obligation in obligation_values:
			obligations.append(str(obligation))
	return {"agreement_type": str(value.get("agreement_type", "")),
		"cost_pln": int(value.get("cost_pln", 0)),
		"duration_days": int(value.get("duration_days", 0)),
		"exit_notice_days": int(value.get("exit_notice_days", 0)),
		"obligations": obligations}


func _append_strategic_ai_decision(country_id: String, goal_id: String,
		action: Dictionary, outcome: String, rationale: String,
		rejected_alternative: Dictionary, cost_pln: int, selected_score: int,
		rng_before: int, rng_after: int, mandate_id: String = "",
		source_id: String = "", wait_signature: String = "") -> Dictionary:
	var sequence: int = int(_strategic_ai_state.get("decision_sequence", 0)) + 1
	if sequence > 99999999:
		return {}
	var decision := {"decision_id": "ai-decision-%08d" % sequence,
		"date": _current_date,
		"country_id": country_id,
		"goal_id": goal_id,
		"action_id": str(action.get("action_id", "wait")),
		"region_id": str(action.get("region_id", "")),
		"rationale": rationale,
		"rejected_alternative": rejected_alternative.duplicate(true),
		"cost_pln": maxi(0, cost_pln),
		"outcome": outcome,
		"mandate_id": mandate_id,
		"selected_score": selected_score,
		"rng_state_before": StrategicAiPolicy.normalize_seed(rng_before),
		"rng_state_after": StrategicAiPolicy.normalize_seed(rng_after)}
	if not source_id.is_empty():
		decision["source_id"] = source_id
	if outcome == "WAITED" and not source_id.is_empty() and not wait_signature.is_empty():
		decision["wait_signature"] = wait_signature
	var decision_history: Array = _strategic_ai_state.get("decision_history", []).duplicate(true)
	decision_history.append(decision.duplicate(true))
	while decision_history.size() > StrategicAiPolicy.MAX_DECISION_HISTORY:
		decision_history.pop_front()
	_strategic_ai_state["decision_sequence"] = sequence
	_strategic_ai_state["decision_history"] = decision_history
	return decision


func _finish_strategic_ai_mandate(mandate: Dictionary, action: Dictionary,
		outcome: String, rationale: String, rejected_alternative: Dictionary,
		cost_pln: int, selected_score: int, rng_before: int, rng_after: int) -> Dictionary:
	var recorded_action := action.duplicate(true)
	if recorded_action.is_empty():
		recorded_action = {"action_id": "wait", "region_id": str(mandate.get("region_id", ""))}
	elif str(recorded_action.get("region_id", "")).is_empty():
		recorded_action["region_id"] = str(mandate.get("region_id", ""))
	var decision := _append_strategic_ai_decision(_country_id,
		str(mandate.get("goal_id", "")), recorded_action, outcome, rationale,
		rejected_alternative, cost_pln, selected_score, rng_before, rng_after,
		str(mandate.get("mandate_id", "")))
	if decision.is_empty():
		return {}
	mandate["status"] = {"EXECUTED": "COMPLETED", "WAITED": "COMPLETED",
		"ESCALATED": "ESCALATED", "EXPIRED": "EXPIRED", "BLOCKED": "BLOCKED"}.get(outcome, "BLOCKED")
	mandate["last_wait_reason"] = outcome.to_lower()
	mandate["decision_id"] = decision.decision_id
	_strategic_ai_state["active_mandate"] = mandate
	ai_mandate_changed.emit(mandate.duplicate(true))
	ai_decision_recorded.emit(decision.duplicate(true))
	return decision


func _execute_operational_command(command: Dictionary, result: Dictionary) -> Dictionary:
	if _operational_warfare_system == null:
		result.error = ERR_UNCONFIGURED
		result["reason"] = "conflict_not_configured"
		return result
	var command_type: String = str(command.get("type", ""))
	var outcome: Dictionary
	match command_type:
		"start_operational_order":
			var target_id: Variant = command.get("target_region_id")
			var target_state: RegionState = _world.get_region_state(target_id) \
				if target_id is String else null
			var controller := target_state.territorial_control.controller_country_id \
				if target_state != null else ""
			outcome = _operational_warfare_system.start_operation(command, _current_date, controller)
			if outcome.get("success", false):
				result["operation"] = outcome.order.duplicate(true)
				result["quote"] = outcome.quote.duplicate(true)
		"approve_operational_cost_overrun":
			outcome = _operational_warfare_system.approve_cost_overrun(
				str(command.get("operation_id", "")), int(command.get("approved_limit_pln", -1)),
				_current_date)
			if outcome.get("success", false):
				result["operation"] = outcome.order.duplicate(true)
		"reject_operational_cost_overrun":
			outcome = _operational_warfare_system.reject_cost_overrun(
				str(command.get("operation_id", "")), _current_date)
			if outcome.get("success", false):
				result["operation"] = outcome.order.duplicate(true)
		"stop_operational_order":
			outcome = _operational_warfare_system.stop_operation(
				str(command.get("operation_id", "")), _current_date)
			if outcome.get("success", false):
				result["operation"] = outcome.order.duplicate(true)
		"sign_operational_ceasefire":
			var controller_by_region := {}
			for region_id in _world.get_active_region_ids():
				var region_state: RegionState = _world.get_region_state(region_id)
				controller_by_region[region_id] = region_state.territorial_control.controller_country_id
			outcome = _operational_warfare_system.sign_ceasefire(
				str(command.get("operation_id", "")), _current_date, controller_by_region)
			if outcome.get("success", false):
				if outcome.get("order") is Dictionary and not outcome.order.is_empty():
					result["operation"] = outcome.order.duplicate(true)
				result["political_success"] = bool(outcome.get("political_success", false))
				result["conflict_ceasefire_signed"] = bool(
					outcome.get("conflict_ceasefire_signed", false))
		_:
			outcome = {"success": false, "reason": "unknown_operational_command"}
	if not outcome.get("success", false):
		result.error = ERR_INVALID_PARAMETER
		result["reason"] = outcome.get("reason", "operational_order_rejected")
		if outcome.get("quote") is Dictionary:
			result["quote"] = outcome.quote.duplicate(true)
		return result
	result.success = true
	result["operational_warfare_state"] = _operational_warfare_system.get_state()
	operational_warfare_changed.emit(_operational_warfare_system.get_state())
	return result


func execute_command(command: Dictionary) -> Dictionary:
	var changed_region_ids: Array[String] = []
	var result := {"success": false, "error": OK, "step_index": _step_index,
		"changed_region_ids": changed_region_ids, "previous_date": _current_date,
		"current_date": _current_date, "month_closed": false, "year_closed": false, "month_summary": {}}
	if _world == null:
		result.error = ERR_UNCONFIGURED
		return result
	var command_type: Variant = command.get("type")
	if command_type is String and command_type in ["start_operational_order",
			"approve_operational_cost_overrun", "reject_operational_cost_overrun",
			"stop_operational_order",
			"sign_operational_ceasefire"]:
		return _execute_operational_command(command, result)
	if command_type is String and command_type == "start_development_program":
		var quote := quote_development_program(command)
		if not quote.available:
			result.error = ERR_INVALID_PARAMETER
			result["reason"] = quote.reason
			return result
		var sequence := _development_program_sequence + 1
		if sequence > 99999999:
			result.error = ERR_INVALID_DATA
			result["reason"] = "program_id_limit"
			return result
		var program_id := "development-program-%08d" % sequence
		var program := DevelopmentProgram.create(program_id, quote.program_type, _current_date,
			quote.baseline_value, quote.target_value, quote.region_targets)
		if program.is_empty():
			result.error = ERR_INVALID_DATA
			result["reason"] = "invalid_program_state"
			return result
		_development_program = program
		_development_program_sequence = sequence
		result.success = true
		result["program"] = _development_program.duplicate(true)
		development_program_changed.emit(_development_program.duplicate(true))
		return result
	if command_type is String and command_type == "cancel_development_program":
		var quote := quote_development_program_cancellation(command)
		if not quote.available:
			result.error = ERR_INVALID_PARAMETER
			result["reason"] = quote.reason
			return result
		_development_program = DevelopmentProgram.cancel(_development_program, _current_date)
		result.success = true
		result["program"] = _development_program.duplicate(true)
		development_program_changed.emit(_development_program.duplicate(true))
		return result
	if command_type is String and command_type == "commit_administrative_decision":
		var actor := "player"
		if command.size() == 4 and command.get("actor") == "ai" \
				and _processing_strategic_ai_mandate:
			actor = "ai"
		elif command.size() != 3:
			result.error = ERR_INVALID_PARAMETER
			result["reason"] = "invalid_decision"
			return result
		if not command.get("decision_id") is String \
				or command.decision_id != PoliticalAssessment.DECISION_ID \
				or not command.get("option_id") is String or command.option_id not in ["A", "B"]:
			result.error = ERR_INVALID_PARAMETER
			result["reason"] = "invalid_decision"
			return result
		var decision_quote := quote_administrative_decision()
		if not decision_quote.get("available", false):
			result.error = ERR_INVALID_PARAMETER
			result["reason"] = decision_quote.get("reason", "decision_unavailable")
			return result
		var sequence: int = int(_political_assessment_state.get("decision_sequence", 0)) + 1
		if sequence > 99999999:
			result.error = ERR_INVALID_DATA
			result["reason"] = "decision_id_limit"
			return result
		var option_id: String = command.option_id
		var selected_quote: Dictionary = decision_quote.housing_quote \
			if option_id == "A" else decision_quote.alternative_quote
		var alternative_quote: Dictionary = decision_quote.alternative_quote \
			if option_id == "A" else decision_quote.housing_quote
		var selected_region_id: String = str(decision_quote.housing_region_id) \
			if option_id == "A" else str(decision_quote.alternative_region_id)
		var alternative_region_id: String = str(decision_quote.alternative_region_id) \
			if option_id == "A" else str(decision_quote.housing_region_id)
		var selected_type_id := "HOUSING" if option_id == "A" else "TRANSPORT"
		var selected_scale_id := POLICY_HOUSING_SCALE if option_id == "A" else POLICY_ALTERNATIVE_SCALE
		var alternative_type_id := "TRANSPORT" if option_id == "A" else "HOUSING"
		var alternative_scale_id := POLICY_ALTERNATIVE_SCALE \
			if option_id == "A" else POLICY_HOUSING_SCALE
		var alternative_blocked_by_decision: bool = _budget >= int(alternative_quote.cost_pln) \
			and _budget - int(selected_quote.cost_pln) < int(alternative_quote.cost_pln)
		var option_forecast: Dictionary = decision_quote.forecast.option_a \
			if option_id == "A" else decision_quote.forecast.option_b
		var policy_record := {
			"decision_id": "political-decision-%08d" % sequence,
			"choice_id": PoliticalAssessment.DECISION_ID,
			"selected_option": option_id,
			"date": _current_date,
			"author": actor,
			"region_id": selected_region_id,
			"investment_order_id": "investment-%08d" % _next_order_id,
			"investment_type_id": selected_type_id,
			"investment_scale": selected_scale_id,
			"cost_pln": int(selected_quote.cost_pln),
			"expected_completion_date": str(selected_quote.end_date),
			"status": "IN_PROGRESS",
			"source": "infrastructure_investment",
			"alternative_region_id": alternative_region_id,
			"alternative_type_id": alternative_type_id,
			"alternative_scale": alternative_scale_id,
			"alternative_cost_pln": int(alternative_quote.cost_pln),
			"alternative_status": "DELAYED_BUDGET" if alternative_blocked_by_decision else "AVAILABLE",
			"alternative_delay_days": 0,
			"alternative_delay_started_date": _current_date if alternative_blocked_by_decision else "",
			"alternative_available_again_date": "",
			"alternative_delay_caused_by_decision": alternative_blocked_by_decision,
			"alternative_delay_closed": false,
			"alternative_order_id": "",
			"alternative_start_date": "",
			"alternative_expected_completion_date": str(alternative_quote.end_date),
			"alternative_result_date": "",
			"alternative_unavailable_reason": "",
			"alternative_actual_refund_pln": 0,
			"alternative_net_cost_pln": 0,
			"actual_refund_pln": 0,
			"result_date": "",
			"forecast": option_forecast.duplicate(true),
			"budget_before_pln": _budget,
		}
		var investment_command := {"type": "start_infrastructure_investment",
			"region_id": selected_region_id,
			"investment_type_id": selected_type_id, "scale": selected_scale_id}
		return _execute_investment_start(investment_command, result, policy_record)
	if command_type is String and command_type == "start_infrastructure_investment":
		return _execute_investment_start(command, result)
	if command_type is String and command_type == "cancel_infrastructure_investment":
		var quote := quote_investment_cancellation(command)
		if not quote.available:
			result.error = ERR_INVALID_PARAMETER
			result["reason"] = quote.reason
			return result
		var order_id: String = quote.order_id
		var region_id: String = quote.region_id
		var order: Dictionary = _orders[region_id]
		var state: RegionState = _world.get_region_state(region_id)
		var refund_pln: int = quote.refund_pln
		var next_budget := _checked_add(_budget, refund_pln)
		var next_refunds := _checked_add(_month_finances.get("investment_refunds_pln", 0), refund_pln)
		var next_net := _checked_add(_month_finances.net_change_pln, refund_pln)
		if not next_budget.success or not next_refunds.success or not next_net.success:
			result.error = ERR_INVALID_DATA
			result["reason"] = "overflow"
			return result
		var report: InvestmentCancellationReport = InvestmentCancellationReport.create(order,
			_current_date, refund_pln)
		if report == null or not InvestmentCancellationReport.is_valid(report.to_dictionary()):
			result.error = ERR_INVALID_DATA
			result["reason"] = "invalid_cancellation_report"
			return result
		var order_ids: Array[String] = state.active_order_ids.duplicate()
		if not order_ids.has(order_id):
			result.error = ERR_INVALID_DATA
			result["reason"] = "invalid_order_state"
			return result
		order_ids.erase(order_id)
		var replacement := RegionState.new(region_id, state.territorial_control,
			state.infrastructure_index, state.population, order_ids, state.employment_bonus_bps)
		if not replacement.is_valid() or _world.replace_region_state(replacement) != OK:
			result.error = ERR_INVALID_DATA
			result["reason"] = "invalid_region_state"
			return result
		var cancelled_order := order.duplicate(true)
		cancelled_order.status = "CANCELLED"
		_orders.erase(region_id)
		_budget = next_budget.value
		_month_finances["investment_refunds_pln"] = next_refunds.value
		_month_finances.net_change_pln = next_net.value
		_month_finances.closing_balance_pln = _budget
		_investment_cancellation_reports.append(report)
		_refresh_political_assessment(false)
		result.success = true
		result["cancellation_report"] = report.to_dictionary()
		result.changed_region_ids.append(region_id)
		if refund_pln > 0:
			investment_budget_changed.emit(_country_id, _budget)
		investment_cancelled.emit(cancelled_order, report.to_dictionary())
		regions_changed.emit(result.changed_region_ids.duplicate())
		return result
	if command.size() != 1 or not command_type is String or command_type != "step":
		result.error = ERR_INVALID_PARAMETER
		return result
	var budget_before_step: int = _budget
	var next := Calendar.next_day(_current_date)
	if next.is_empty():
		result.error = ERR_INVALID_DATA
		return result
	var previous := _current_date
	var closes_month := previous.substr(0, 7) != next.substr(0, 7)
	var daily_economy := get_country_economy(_country_id, true)
	if not daily_economy.success:
		result.error = ERR_INVALID_DATA
		result["reason"] = daily_economy.error
		return result
	var daily_income: int = daily_economy.daily_investment_contribution_pln
	var daily_maintenance := _daily_maintenance_cost()
	if not daily_maintenance.get("success", false):
		result.error = ERR_INVALID_DATA
		result["reason"] = daily_maintenance.get("error", "maintenance_calculation_failed")
		return result
	var maintenance_due: int = daily_maintenance.amount_pln
	var budget_after_income := _checked_add(_budget, daily_income)
	var maintenance_paid: int = mini(maintenance_due, budget_after_income.value)
	var maintenance_unpaid: int = maintenance_due - maintenance_paid
	var candidate_budget := _checked_add(budget_after_income.value, -maintenance_paid)
	var candidate_production := _checked_add(_month_finances.production_pln, daily_economy.daily_production_pln)
	var candidate_taxes := _checked_add(_month_finances.tax_revenue_pln, daily_economy.daily_tax_revenue_pln)
	var candidate_income := _checked_add(_month_finances.investment_income_pln, daily_income)
	var candidate_net_after_income := _checked_add(_month_finances.net_change_pln, daily_income)
	var candidate_maintenance_due := _checked_add(
		_month_finances.get("infrastructure_maintenance_due_pln", 0), maintenance_due)
	var candidate_maintenance_paid := _checked_add(
		_month_finances.get("infrastructure_maintenance_paid_pln", 0), maintenance_paid)
	var candidate_maintenance_unpaid := _checked_add(
		_month_finances.get("infrastructure_maintenance_unpaid_pln", 0), maintenance_unpaid)
	if not budget_after_income.success or not candidate_budget.success \
			or not candidate_production.success or not candidate_taxes.success \
			or not candidate_income.success or not candidate_net_after_income.success \
			or not candidate_maintenance_due.success or not candidate_maintenance_paid.success \
			or not candidate_maintenance_unpaid.success \
			or _month_finances.days >= 9223372036854775807 \
			or _days_in_period >= 9223372036854775807 or _step_index >= 9223372036854775807:
		result.error = ERR_INVALID_DATA
		return result
	var candidate_net := _checked_add(candidate_net_after_income.value, -maintenance_paid)
	if not candidate_net.success:
		result.error = ERR_INVALID_DATA
		return result
	var active_region_ids: Array[String] = _world.get_active_region_ids()
	var active_region_lookup := {}
	for active_id in active_region_ids:
		active_region_lookup[active_id] = true
	if _month_report_elapsed_days != _days_in_period \
			or _month_report_elapsed_days >= 9223372036854775807:
		result.error = ERR_INVALID_DATA
		return result
	var candidate_month_report_elapsed_days: int = _month_report_elapsed_days + 1
	var candidate_month_report_data_complete: bool = _month_report_data_complete \
		and daily_economy.complete
	# Existing counter rows are replaced, never mutated, so a shallow candidate
	# avoids deep-copying the full regional ledger on every daily step.
	var candidate_month_regional_production: Dictionary = _month_regional_production.duplicate()
	var daily_regional_production: Variant = daily_economy.get("regional_production_pln")
	if not daily_regional_production is Dictionary:
		result.error = ERR_INVALID_DATA
		return result
	for region_id in daily_regional_production:
		var amount: Variant = daily_regional_production[region_id]
		if not region_id is String or not active_region_lookup.has(region_id) \
				or not amount is int or amount < 0:
			result.error = ERR_INVALID_DATA
			return result
		var existing: Dictionary = candidate_month_regional_production.get(region_id,
			{"production_pln": 0, "days_observed": 0})
		var next_production := _checked_add(existing.get("production_pln", 0), amount)
		if not next_production.success:
			result.error = ERR_INVALID_DATA
			return result
		candidate_month_regional_production[region_id] = {
			"production_pln": next_production.value,
			"days_observed": int(existing.get("days_observed", 0)) + 1}
	var progressed: Array = []
	var completed: Array = []
	var completed_reports: Array[InvestmentReport] = []
	var candidate_states := {}
	for active_id in active_region_ids:
		candidate_states[active_id] = _world.get_region_state(active_id)
	var year_end_infrastructure_by_region := {}
	var year_end_employment_bonus_by_region := {}
	if previous.ends_with("-12-31"):
		for active_id in active_region_ids:
			var state: RegionState = candidate_states[active_id]
			if state == null:
				result.error = ERR_INVALID_DATA
				result["reason"] = "missing_year_end_region_state"
				return result
			year_end_infrastructure_by_region[active_id] = state.infrastructure_index
			year_end_employment_bonus_by_region[active_id] = state.employment_bonus_bps
	var next_orders := _orders.duplicate(true)
	var candidate_demography: Dictionary = _demography_states.duplicate()
	var order_region_ids := _orders.keys()
	order_region_ids.sort()
	for id in order_region_ids:
		var order: Dictionary = next_orders[id]
		order.completed_days += 1
		if order.completed_days == order.duration_days:
			var state: RegionState = candidate_states[id]
			var infrastructure_gain: Variant = order.get("infrastructure_gain", 0)
			var employment_bonus_gain: Variant = order.get("employment_bonus_bps", 0)
			var housing_capacity_gain: Variant = order.get("housing_capacity_people", 0)
			if state == null or not state.active_order_ids.has(order.order_id) \
					or state.infrastructure_index < 0 or state.infrastructure_index > 100 \
					or not infrastructure_gain is int or not employment_bonus_gain is int \
					or not housing_capacity_gain is int \
					or not InvestmentConfig.is_valid_order_contract(
						str(order.get("investment_type_id", InvestmentConfig.DEFAULT_PROJECT_TYPE_ID)),
						str(order.get("investment_scale", "")), int(order.get("cost_pln", 0)),
						int(order.get("duration_days", 0)), infrastructure_gain,
						employment_bonus_gain, housing_capacity_gain) \
					or infrastructure_gain > 100 - state.infrastructure_index \
					or employment_bonus_gain > InvestmentConfig.MAX_EMPLOYMENT_BONUS_BPS \
						- state.employment_bonus_bps:
				result.error = ERR_INVALID_DATA
				return result
			var order_ids: Array[String] = state.active_order_ids
			var population_value: Variant = state.population.total_population if state.population != null else null
			var available_workforce: Variant = state.population.available_workforce \
				if state.population != null and state.population.workforce_known else null
			var current_demography: DemographyState = candidate_demography[id]
			var housing_before: Variant = current_demography.housing_capacity_people
			var housing_after: Variant = housing_before
			if housing_capacity_gain > 0:
				if not housing_before is int \
						or housing_before > 9223372036854775807 - housing_capacity_gain:
					result.error = ERR_INVALID_DATA
					return result
				housing_after = housing_before + housing_capacity_gain
			var economy_before: Dictionary = Economy.calculate(population_value,
				state.infrastructure_index, _economy_config, state.employment_bonus_bps,
				available_workforce)
			var next_infrastructure: int = state.infrastructure_index + infrastructure_gain
			var next_employment_bonus: int = state.employment_bonus_bps + employment_bonus_gain
			if not economy_before.get("success", false):
				result.error = ERR_INVALID_DATA
				return result
			var economy_after: Dictionary = Economy.calculate(population_value,
				next_infrastructure, _economy_config, next_employment_bonus,
				available_workforce)
			if not economy_after.get("success", false):
				result.error = ERR_INVALID_DATA
				return result
			var maintenance_before := MaintenanceConfig.daily_cost(
				state.infrastructure_index, _maintenance_config)
			var maintenance_after := MaintenanceConfig.daily_cost(
				next_infrastructure, _maintenance_config)
			if not maintenance_before.success or not maintenance_after.success:
				result.error = ERR_INVALID_DATA
				return result
			var attractiveness_before := Attractiveness.calculate(state.infrastructure_index,
				state.employment_bonus_bps)
			var attractiveness_after := Attractiveness.calculate(next_infrastructure,
				next_employment_bonus)
			if not attractiveness_before.success or not attractiveness_after.success:
				result.error = ERR_INVALID_DATA
				return result
			order_ids.erase(order.order_id)
			var replacement = RegionState.new(id, state.territorial_control,
				next_infrastructure, state.population, order_ids, next_employment_bonus)
			candidate_states[id] = replacement
			var next_demography := DemographyState.new(id, housing_after)
			if not next_demography.is_valid():
				result.error = ERR_INVALID_DATA
				return result
			candidate_demography[id] = next_demography
			order.status = "COMPLETED"
			completed.append(order.duplicate(true))
			completed_reports.append(InvestmentReport.create(order, next, population_value,
				state.infrastructure_index, next_infrastructure, economy_before, economy_after,
				maintenance_before.amount_pln, maintenance_after.amount_pln,
				state.employment_bonus_bps, next_employment_bonus, housing_before,
				housing_after, attractiveness_before.attractiveness_score,
				attractiveness_after.attractiveness_score))
			next_orders.erase(id)
		else:
			progressed.append(order.duplicate(true))
	var candidate_month_completed_projects: Array[Dictionary] = _month_completed_projects.duplicate()
	var candidate_next_period_completed_projects: Array[Dictionary] = []
	for report in completed_reports:
		var project := report.to_dictionary()
		if not InvestmentReport.is_valid(project):
			result.error = ERR_INVALID_DATA
			return result
		var completion_month: String = report.completion_date.substr(0, 7)
		if completion_month == previous.substr(0, 7):
			candidate_month_completed_projects.append(project)
		elif closes_month and completion_month == next.substr(0, 7):
			candidate_next_period_completed_projects.append(project)
		else:
			result.error = ERR_INVALID_DATA
			result["reason"] = "invalid_project_completion_period"
			return result
	var candidate_period := _month_finances.duplicate(true)
	candidate_period.days += 1
	candidate_period.production_pln = candidate_production.value
	candidate_period.tax_revenue_pln = candidate_taxes.value
	candidate_period.investment_income_pln = candidate_income.value
	candidate_period["infrastructure_maintenance_due_pln"] = candidate_maintenance_due.value
	candidate_period["infrastructure_maintenance_paid_pln"] = candidate_maintenance_paid.value
	candidate_period["infrastructure_maintenance_unpaid_pln"] = candidate_maintenance_unpaid.value
	candidate_period.net_change_pln = candidate_net.value
	candidate_period.closing_balance_pln = candidate_budget.value
	candidate_period.complete = candidate_period.complete and daily_economy.complete
	var migration_plan := {}
	if closes_month:
		var expected_close := _checked_add(candidate_period.opening_balance_pln, candidate_period.net_change_pln)
		if not expected_close.success or expected_close.value != candidate_period.closing_balance_pln:
			result.error = ERR_INVALID_DATA
			return result
		var migration := _prepare_monthly_migration(candidate_states, candidate_demography,
			candidate_period.days,
			DomainDate.days_in_month(previous.substr(0, 4).to_int(), previous.substr(5, 2).to_int()))
		if not migration.success:
			result.error = ERR_INVALID_DATA
			result["reason"] = migration.get("error", "migration_failed")
			return result
		candidate_states = migration.candidate_states
		migration_plan = migration.plan
	var replacements: Array[RegionState] = []
	var candidate_report_history: Array[InvestmentReport] = []
	if not completed_reports.is_empty():
		for report in completed_reports:
			if not InvestmentReport.is_valid(report.to_dictionary()):
				result.error = ERR_INVALID_DATA
				return result
		candidate_report_history = _investment_completion_reports.duplicate()
		candidate_report_history.append_array(completed_reports)
	var candidate_last_month_summary := {}
	var candidate_last_month_finances := {}
	var candidate_last_region_migration := {}
	var candidate_last_country_migration := {}
	var candidate_active_regional_signals: Array[Dictionary] = _active_regional_problem_signals.duplicate(true)
	var candidate_regional_signal_changes: Array[Dictionary] = []
	var candidate_annual_accumulator: Dictionary = {}
	if closes_month:
		candidate_annual_accumulator = _annual_report_state.get("accumulator", {}).duplicate(true)
		var finance_income_and_refunds := _checked_add(candidate_period.investment_income_pln,
			candidate_period.get("investment_refunds_pln", 0))
		var investment_and_maintenance := _checked_add(candidate_period.investment_expenses_pln,
			candidate_period.infrastructure_maintenance_paid_pln)
		var finance_expenses := _checked_add(
			investment_and_maintenance.value if investment_and_maintenance.success else 0,
			candidate_period.diplomatic_expenses_pln)
		var finance_revenue_minus_costs := _checked_add(
			finance_income_and_refunds.value if finance_income_and_refunds.success else 0,
			-finance_expenses.value if finance_expenses.success else 0)
		var expected_close := _checked_add(candidate_period.opening_balance_pln,
			candidate_period.net_change_pln)
		if not finance_income_and_refunds.success or not investment_and_maintenance.success \
				or not finance_expenses.success \
				or not finance_revenue_minus_costs.success or not expected_close.success \
				or candidate_period.infrastructure_maintenance_due_pln \
				!= candidate_period.infrastructure_maintenance_paid_pln \
				+ candidate_period.infrastructure_maintenance_unpaid_pln \
				or finance_revenue_minus_costs.value != candidate_period.net_change_pln \
				or expected_close.value != candidate_period.closing_balance_pln:
			result.error = ERR_INVALID_DATA
			return result
		candidate_period.year = previous.substr(0, 4).to_int()
		candidate_period.month = previous.substr(5, 2).to_int()
		candidate_last_month_finances = candidate_period.duplicate(true)
		candidate_last_region_migration = migration_plan.regions.duplicate(true)
		candidate_last_country_migration = migration_plan.country.duplicate(true)
		var period_start_day: int = previous.substr(8, 2).to_int() - candidate_period.days + 1
		candidate_last_month_summary = {"year": candidate_period.year, "month": candidate_period.month,
			"period_start_date": "%s-%02d" % [previous.substr(0, 7), period_start_day],
			"end_date": previous, "days": candidate_period.days, "step_index": _step_index + 1,
			"country_id": _country_id}
		candidate_last_month_summary.merge(candidate_last_month_finances, true)
		candidate_last_month_summary["migration"] = {"schema_version": migration_plan.schema_version,
			"country": candidate_last_country_migration.duplicate(true),
			"regions": candidate_last_region_migration.duplicate(true),
			"flows": migration_plan.flows.duplicate(true)}
		var production_report := MonthlyCountryReport.build_production(active_region_ids,
			candidate_period.days, candidate_period.production_pln,
			candidate_month_regional_production, candidate_month_report_data_complete,
			_last_month_summary)
		if not production_report.get("success", false):
			result.error = ERR_INVALID_DATA
			result["reason"] = production_report.get("error", "monthly_report_failed")
			return result
		for key in ["production_by_region", "production_comparison",
				"regional_production_pln", "regional_sum_matches_country"]:
			candidate_last_month_summary[key] = production_report[key]
		candidate_last_month_summary["migration_highlights"] = \
			MonthlyCountryReport.build_migration_highlights(candidate_last_region_migration)
		candidate_last_month_summary["monthly_data_complete"] = candidate_month_report_data_complete
		candidate_last_month_summary["monthly_completed_projects"] = \
			MonthlyCountryReport.sort_project_completions(candidate_month_completed_projects)
		candidate_last_month_summary["production_source"] = "regional_economy_daily_ledger"
		candidate_last_month_summary["finance_reconciled"] = true
		var regional_signal_snapshots: Array[Dictionary] = []
		for id in active_region_ids:
			var state: RegionState = candidate_states[id]
			var definition = _catalog.get_region(id)
			var population_known: bool = state.population != null
			var available_housing: Variant = null
			var demography_state: DemographyState = candidate_demography[id]
			var attractiveness := Attractiveness.calculate(state.infrastructure_index,
				state.employment_bonus_bps)
			if not attractiveness.success:
				result.error = ERR_INVALID_DATA
				return result
			if population_known and demography_state.housing_capacity_people is int:
				available_housing = maxi(0,
					demography_state.housing_capacity_people - state.population.total_population)
			regional_signal_snapshots.append({"region_id": id,
				"country_id": str(definition.country_id),
				"region_name": GeographicNameResolver.region_name(definition),
				"infrastructure_index": state.infrastructure_index,
				"attractiveness_score": attractiveness.attractiveness_score,
				"available_housing_people": available_housing})
		var country_definition = _catalog.get_country(_country_id)
		candidate_last_month_summary["country_name"] = str(country_definition.name) \
			if country_definition != null else _country_id
		var signal_result := RegionalProblemSignalMonitor.update(regional_signal_snapshots,
			candidate_last_month_summary, _country_id, _regional_problem_signal_config,
			_active_regional_problem_signals)
		if not signal_result.get("success", false):
			result.error = ERR_INVALID_DATA
			result["reason"] = signal_result.get("error", "regional_signal_evaluation_failed")
			return result
		candidate_active_regional_signals.assign(signal_result.get("active_signals", []))
		candidate_regional_signal_changes.assign(signal_result.get("changes", []))
		candidate_last_month_summary["regional_problem_signal_changes"] = \
			candidate_regional_signal_changes.duplicate(true)
		var closing_infrastructure_overrides: Dictionary = year_end_infrastructure_by_region \
			if previous.ends_with("-12-31") else {}
		var closing_employment_bonus_overrides: Dictionary = year_end_employment_bonus_by_region \
			if previous.ends_with("-12-31") else {}
		var annual_append := AnnualCountryReport.append_month(candidate_annual_accumulator,
			candidate_last_month_summary,
			_build_annual_region_snapshot(candidate_states, _economy_config,
				closing_infrastructure_overrides, closing_employment_bonus_overrides))
		if not annual_append.get("success", false):
			result.error = ERR_INVALID_DATA
			result["reason"] = annual_append.get("error", "annual_report_failed")
			return result
		candidate_annual_accumulator = annual_append.accumulator
	var controller_by_region := {}
	for region_id in candidate_states:
		var candidate_region: RegionState = candidate_states[region_id]
		controller_by_region[region_id] = candidate_region.territorial_control.controller_country_id
	var operational_warfare_preview := _operational_warfare_system.preview_day(next, controller_by_region)
	if not operational_warfare_preview.get("success", false):
		result.error = ERR_INVALID_DATA
		result["reason"] = operational_warfare_preview.get("reason", "operational_warfare_step_failed")
		return result
	var control_update_region_ids: Array[String] = []
	for region_id in operational_warfare_preview.get("control_updates", {}):
		var control_target: RegionState = candidate_states.get(region_id)
		if control_target == null:
			result.error = ERR_INVALID_DATA
			result["reason"] = "operational_target_outside_active_regions"
			return result
		var controller_country_id: String = str(operational_warfare_preview.control_updates[region_id])
		var updated_control := TerritorialControl.new(
			control_target.territorial_control.owner_country_id, controller_country_id,
			control_target.territorial_control.is_disputed)
		var control_replacement: RegionState = _world.build_region_state_with_territorial_control(
			control_target, updated_control)
		if control_replacement == null:
			result.error = ERR_INVALID_DATA
			result["reason"] = "invalid_territorial_control_update"
			return result
		candidate_states[region_id] = control_replacement
		control_update_region_ids.append(region_id)
	for id in candidate_states:
		var replacement: RegionState = candidate_states[id]
		var original: RegionState = _world.get_region_state(id)
		if replacement != original:
			replacements.append(replacement)
	var region_replace_error: Error
	if not control_update_region_ids.is_empty():
		control_update_region_ids.sort()
		region_replace_error = _world.replace_region_states_with_control_changes(replacements,
			next, "operational_warfare")
	else:
		region_replace_error = _world.replace_region_states(replacements)
	if region_replace_error != OK:
		result.error = ERR_INVALID_DATA
		return result
	if operational_warfare_preview.get("changed", false):
		_operational_warfare_system.apply_preview(operational_warfare_preview)
		result["operational_warfare_state"] = _operational_warfare_system.get_state()
		operational_warfare_changed.emit(_operational_warfare_system.get_state())
	_demography_states = candidate_demography
	for replacement in replacements:
		changed_region_ids.append(replacement.region_id)
	_orders = next_orders
	if not completed_reports.is_empty():
		_investment_completion_reports = candidate_report_history
	_current_date = next
	_month_finances = candidate_period
	_budget = candidate_budget.value
	_month_report_elapsed_days = candidate_month_report_elapsed_days
	_month_report_data_complete = candidate_month_report_data_complete
	_month_regional_production = candidate_month_regional_production
	_month_completed_projects = candidate_month_completed_projects
	_step_index += 1
	_days_in_period += 1
	result.success = true
	result.step_index = _step_index
	result.current_date = next
	result.month_closed = closes_month
	result.year_closed = previous.substr(0, 4) != next.substr(0, 4)
	if result.month_closed:
		_last_month_summary = candidate_last_month_summary
		_last_month_finances = candidate_last_month_finances
		_last_region_migration = candidate_last_region_migration
		_last_country_migration = candidate_last_country_migration
		_active_regional_problem_signals = candidate_active_regional_signals
		_days_in_period = 0
		_month_finances = _new_finance_period(_budget)
		_month_report_elapsed_days = 0
		_month_regional_production = {}
		_month_completed_projects = candidate_next_period_completed_projects
		_month_report_data_complete = true
		result.month_summary = _last_month_summary.duplicate(true)
		result["migration_summary"] = _last_month_summary.migration.duplicate(true)
		result["regional_problem_signals"] = get_regional_problem_signals()
	var program_before: Dictionary = _development_program
	var program_after: Dictionary = program_before.duplicate(true)
	if result.month_closed and not program_after.is_empty():
		program_after = DevelopmentProgram.record_month(program_after,
			str(_last_month_summary.get("end_date", "")),
			int(_last_month_summary.get("net_change_pln", 0)))
	var program_at_year_end: Dictionary = program_after.duplicate(true)
	if program_after.get("status", "") == DevelopmentProgram.STATUS_ACTIVE:
		var current_production: Variant = null
		var regional_infrastructure := {}
		if program_after.type == DevelopmentProgram.TYPE_COUNTRY_PRODUCTION:
			var current_economy := get_country_economy(_country_id)
			if current_economy.get("success", false) and current_economy.get("complete", false):
				current_production = current_economy.get("daily_production_pln")
		elif program_after.type == DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT:
			for target in program_after.region_targets:
				var region_state: RegionState = _world.get_region_state(target.region_id)
				if region_state != null:
					regional_infrastructure[target.region_id] = region_state.infrastructure_index
		program_after = DevelopmentProgram.update_day(program_after, _current_date,
			current_production, regional_infrastructure)
	if program_after != program_before:
		_development_program = program_after
		development_program_changed.emit(_development_program.duplicate(true))
	if result.month_closed:
		if result.year_closed:
			if program_at_year_end.get("status", "") == DevelopmentProgram.STATUS_ACTIVE:
				var year_end_production: Variant = null
				if program_at_year_end.type == DevelopmentProgram.TYPE_COUNTRY_PRODUCTION:
					if daily_economy.get("success", false) and daily_economy.get("complete", false):
						year_end_production = daily_economy.get("daily_production_pln")
				program_at_year_end = DevelopmentProgram.update_day(program_at_year_end,
					previous, year_end_production, year_end_infrastructure_by_region)
			var annual_close := AnnualCountryReport.close_year(candidate_annual_accumulator,
				previous, _budget, program_at_year_end, _country_id)
			if not annual_close.get("success", false):
				result.error = ERR_INVALID_DATA
				result["reason"] = annual_close.get("error", "annual_report_close_failed")
				return result
			var next_year_state := AnnualCountryReport.create_state(next.substr(0, 4).to_int(),
				next, _budget, _build_annual_region_snapshot(_current_region_states(), _economy_config))
			next_year_state["last_report"] = annual_close.report
			_annual_report_state = next_year_state
			result["annual_summary"] = annual_close.report.duplicate(true)
			annual_report_closed.emit(annual_close.report.duplicate(true))
		else:
			_annual_report_state["accumulator"] = candidate_annual_accumulator
	_refresh_political_assessment(true)
	for order in progressed:
		investment_progressed.emit(order)
	for order in completed:
		investment_completed.emit(order)
	for report in completed_reports:
		investment_report_created.emit(report.to_dictionary())
	for region_id in control_update_region_ids:
		var control_history: Array[Dictionary] = _world.get_control_change_history(region_id)
		if not control_history.is_empty():
			territorial_control_changed.emit(control_history.back().duplicate(true))
	if not changed_region_ids.is_empty():
		regions_changed.emit(changed_region_ids.duplicate())
	if _diplomacy_system != null and _diplomacy_system.update_for_date(next):
		_diplomacy_state_changed()
	date_changed.emit(next)
	if candidate_budget.value != budget_before_step:
		investment_budget_changed.emit(_country_id, _budget)
	economy_changed.emit(_country_id)
	if result.month_closed:
		month_closed.emit(_last_month_summary.duplicate(true))
		migration_changed.emit(_last_month_summary.migration.duplicate(true))
	if result.year_closed:
		year_closed.emit(previous.substr(0, 4).to_int())
	var ai_result := _process_strategic_ai_mandate()
	if not ai_result.is_empty():
		result["strategic_ai"] = ai_result.duplicate(true)
	var diplomatic_ai_results := _process_pending_strategic_ai_diplomatic_offers()
	if not diplomatic_ai_results.is_empty():
		result["strategic_ai_diplomacy"] = diplomatic_ai_results
	return result


func step() -> Dictionary:
	var started_usec := Time.get_ticks_usec() if _performance_diagnostics_enabled else 0
	var result: Dictionary = execute_command({"type": "step"})
	if _performance_diagnostics_enabled:
		var elapsed_usec: int = Time.get_ticks_usec() - started_usec
		_diagnostic_step_count += 1
		_diagnostic_step_total_usec += elapsed_usec
		_diagnostic_step_max_usec = maxi(_diagnostic_step_max_usec, elapsed_usec)
	return result
