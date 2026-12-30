extends SceneTree

const StrategicAi = preload("res://scripts/simulation/strategic_ai_policy.gd")
const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const EventJournalViewModel = preload("res://scripts/ui/event_journal_view_model.gd")

var _checks := 0
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_errors += 1
		printerr("FAIL: ", message)


func _scored(action_id: String, score: int) -> Dictionary:
	return {"action_id": action_id, "score": score}


func _action(action_id: String, cost_pln: int, impacts: Dictionary,
		region_id: String = "R00", executor_id: String = "housing_ministry",
		permitted: bool = true, risk_score: int = 0) -> Dictionary:
	return {"action_id": action_id, "cost_pln": cost_pln,
		"goal_impacts": impacts, "region_id": region_id,
		"executor_id": executor_id, "permitted": permitted,
		"risk_score": risk_score}


func _make_engine() -> Dictionary:
	var catalog := Catalog.new()
	_check(catalog.add_country(Country.new("PL", "Polska", "PL")) == OK,
		"integration fixture registers the player country")
	_check(catalog.add_country(Country.new("CZ", "Czechy", "CZ")) == OK,
		"integration fixture registers another country")
	for index in 16:
		var region_id := "R%02d" % index
		_check(catalog.add_region(Region.new(region_id, region_id, "PL", "PL", 1,
			region_id, Geometry.new("fixture", region_id, "EPSG:2180", "2025-01-01"))) == OK,
			"integration fixture registers %s" % region_id)
		var population := 1_000_000 if index == 0 else (100_000 if index == 1 else 40_000)
		_check(catalog.add_population_snapshot(PopulationSnapshot.new(region_id,
			population, "fixture", "2024-12-31", true)) == OK,
			"integration fixture registers population for %s" % region_id)
	var profile := {"country_id": "PL",
		"goal_weights": {"social_stability": 100, "regional_development": 0,
			"diplomatic_security": 0},
		"risk_tolerance": 100, "profile_source": "strategic_ai_test"}
	var config := {"scenario_id": "test-strategic-ai", "country_id": "PL",
		"start_date": "2025-01-01", "admin_level": 1, "infrastructure_index": 25,
		"expected_region_count": 16, "infrastructure_overrides": {"R00": 40, "R01": 20},
		"housing_capacity_overrides": {"R00": 1_000_000, "R01": 110_000},
		"strategic_ai_seed": 12345,
		"strategic_ai_profiles": {"PL": profile}}
	var engine := SimulationEngine.new()
	_check(engine.initialize(catalog, config) == OK, "integration fixture engine initializes")
	return {"catalog": catalog, "config": config, "engine": engine}


func _run() -> void:
	var tie_a := StrategicAi.select_highest_scored([
		_scored("policy_housing", 9), _scored("policy_transport", 9), _scored("wait", 7)], 12345)
	var tie_b := StrategicAi.select_highest_scored([
		_scored("policy_housing", 9), _scored("policy_transport", 9), _scored("wait", 7)], 12345)
	_check(tie_a.success and tie_b.success and tie_a.tie_count == 2
		and tie_a.selected_action.action_id in ["policy_housing", "policy_transport"]
		and tie_a.selected_action.action_id == tie_b.selected_action.action_id
		and tie_a.rng_state == tie_b.rng_state,
		"a seeded 9/9/7 choice draws only from the two equally best actions and replays")

	var unique_best := StrategicAi.select_highest_scored([
		_scored("policy_housing", 9), _scored("policy_transport", 8), _scored("wait", 7)], 12345)
	_check(unique_best.success and unique_best.tie_count == 1
		and unique_best.selected_action.action_id == "policy_housing"
		and unique_best.rng_state == 12345,
		"a 9/8/7 choice always selects the first action without consuming randomness")

	var profile := StrategicAi.default_profile("PL")
	var impacts := {"social_stability": 75, "regional_development": 70,
		"diplomatic_security": 60}
	var planned := StrategicAi.plan(profile, [
		_action("forbidden", 0, {"social_stability": 100}, "R00", "housing_ministry", false),
		_action("over_budget", 101, impacts),
		_action("allowed", 40, impacts),
		_action("wait", 0, {"social_stability": 50, "regional_development": 50,
			"diplomatic_security": 50})], 100, {}, "2025-01-01", 77)
	_check(planned.success and planned.selected_action.action_id == "allowed"
		and planned.rejected_actions.size() == 2
		and planned.rejected_actions[0].reason == "not_permitted"
		and planned.rejected_actions[1].reason == "insufficient_resources",
		"the planner filters unauthorized and unaffordable actions before scoring")

	var mandate := {"goal_id": "social_stability", "region_id": "R00",
		"executor_id": "housing_ministry", "limit_pln": 50,
		"deadline_date": "2025-02-01"}
	var within_mandate := StrategicAi.plan(profile, [
		_action("wrong_region", 20, impacts, "R01", "housing_ministry"),
		_action("wrong_executor", 20, impacts, "R00", "transport_ministry"),
		_action("over_limit", 51, impacts),
		_action("in_scope", 50, impacts),
		_action("wait", 0, {"social_stability": 50, "regional_development": 50,
			"diplomatic_security": 50})], 100, mandate, "2025-01-15", 5)
	_check(within_mandate.success and within_mandate.selected_action.action_id == "in_scope"
		and within_mandate.rejected_actions.size() == 3
		and within_mandate.rejected_actions[0].reason == "outside_mandate"
		and within_mandate.rejected_actions[1].reason == "executor_not_authorized"
		and within_mandate.rejected_actions[2].reason == "mandate_limit_exceeded",
		"a delegation enforces its goal, region, executor, budget cap, and active deadline")

	var expired := StrategicAi.plan(profile, [
		_action("in_scope", 20, impacts),
		_action("wait", 0, {"social_stability": 50, "regional_development": 50,
			"diplomatic_security": 50})], 100, mandate, "2025-02-02", 5)
	_check(expired.selected_action.action_id == "wait"
		and expired.rejected_actions[0].reason == "mandate_expired",
		"expired delegations cannot spend from a later simulation step")

	var no_action := StrategicAi.plan(profile, [
		_action("unavailable", 0, impacts, "R00", "housing_ministry", false)],
		100, {}, "2025-01-01", 1)
	_check(no_action.success and no_action.selected_action.action_id == "wait"
		and no_action.rejected_actions.size() == 1,
		"the planner returns a single wait choice when no legal action exists")
	var rationale_fixture := _make_engine()
	var rationale_engine: SimulationEngine = rationale_fixture.engine
	var default_goal_profile: Dictionary = StrategicAi.default_profile("PL")
	for goal_id in StrategicAi.GOAL_IDS:
		var goal_impacts := {StrategicAi.GOAL_SOCIAL_STABILITY: 49,
			StrategicAi.GOAL_REGIONAL_DEVELOPMENT: 49,
			StrategicAi.GOAL_DIPLOMATIC_SECURITY: 49}
		var goal_mandate := {"goal_id": goal_id, "region_id": "R00",
			"executor_id": "housing_ministry", "limit_pln": 100,
			"deadline_date": "2025-02-01"}
		var goal_plan := StrategicAi.plan(default_goal_profile, [
			_action("policy_housing", 0, goal_impacts),
			_action("wait", 0, {"social_stability": 50,
				"regional_development": 50, "diplomatic_security": 50})],
			1_000_000, goal_mandate, "2025-01-15", 5)
		var wait_rationale: String = rationale_engine._strategic_ai_wait_rationale(goal_id,
			goal_plan.get("selected_action", {}), goal_plan.get("rejected_alternative", {}))
		_check(goal_plan.get("success", false)
			and goal_plan.get("selected_action", {}).get("action_id") == "wait"
			and goal_plan.get("rejected_alternative", {}).get("score") == 49
			and goal_plan.get("selected_action", {}).get("score") == 50
			and wait_rationale.contains("49 pkt") and wait_rationale.contains("50 pkt")
			and wait_rationale.contains("niższą ocenę")
			and not wait_rationale.contains("policy_housing")
			and not wait_rationale.contains(goal_id),
			"the default profile explains a lower legal action score for goal %s" % goal_id)
	var no_legal_action_rationale: String = rationale_engine._strategic_ai_no_legal_action_rationale(
		StrategicAi.GOAL_SOCIAL_STABILITY)
	_check(no_legal_action_rationale.contains("Nie ma legalnego działania")
		and not no_legal_action_rationale.contains("no_legal_action"),
		"the no-legal-action explanation is clear and contains no internal identifier")

	var integration := _make_engine()
	var engine: SimulationEngine = integration.engine
	var profiles: Dictionary = engine.get_strategic_ai_profiles()
	_check(profiles.size() == 2 and profiles.has("PL") and profiles.has("CZ")
		and StrategicAi.is_valid_profile(profiles.get("PL", {}))
		and StrategicAi.is_valid_profile(profiles.get("CZ", {})),
		"every catalog country has a validated strategic goal profile")
	var quote: Dictionary = engine.quote_administrative_decision()
	var mandate_request := {"goal_id": "social_stability", "region_id": "R00",
		"executor_id": "housing_ministry",
		"limit_pln": int(quote.get("housing_quote", {}).get("cost_pln", 0)),
		"deadline_date": "2025-01-03"}
	var delegated: Dictionary = engine.create_strategic_ai_mandate(mandate_request)
	_check(delegated.get("success", false)
		and engine.create_strategic_ai_mandate(mandate_request).get("reason", "")
			== "mandate_already_active",
		"the player can delegate one scoped task and duplicate active mandates are refused")
	var before_decision: Dictionary = engine.export_save_state()
	var budget_before: int = engine.get_investment_budget("PL")
	var restored_engine := SimulationEngine.new()
	_check(restored_engine.initialize(integration.catalog, integration.config) == OK
		and restored_engine.validate_save_state(before_decision) == OK
		and restored_engine.restore_save_state(before_decision) == OK,
		"a pending delegation restores before it has made a decision")
	var first_step: Dictionary = engine.step()
	var replay_step: Dictionary = restored_engine.step()
	var decisions: Array[Dictionary] = engine.get_strategic_ai_decision_history()
	var replayed_decisions: Array[Dictionary] = restored_engine.get_strategic_ai_decision_history()
	var first_decision: Dictionary = decisions[0] if not decisions.is_empty() else {}
	var replayed_decision: Dictionary = replayed_decisions[0] \
		if not replayed_decisions.is_empty() else {}
	_check(first_step.get("success", false) and replay_step.get("success", false)
		and decisions.size() == 1 and replayed_decisions == decisions
		and first_decision.get("outcome") == "EXECUTED"
		and first_decision.get("action_id") == "policy_housing"
		and first_decision.get("rationale", "") != ""
		and first_decision.get("rejected_alternative") is Dictionary
		and replayed_decision.get("decision_id") == first_decision.get("decision_id"),
		"an authorized policy mandate executes once and replay after a pre-decision save matches")
	var expected_cost := int(first_decision.get("cost_pln", 0))
	_check(expected_cost > 0
		and engine.get_investment_budget("PL") == restored_engine.get_investment_budget("PL")
		and engine.get_current_month_finances("PL").get("investment_expenses_pln") == expected_cost
		and restored_engine.get_current_month_finances("PL").get("investment_expenses_pln") == expected_cost
		and engine.get_last_administrative_decision().get("author") == "ai"
		and restored_engine.get_last_administrative_decision().get("author") == "ai",
		"both replay paths charge the shared investment command exactly once and record AI authorship")
	var journal := EventJournalViewModel.new()
	var empty_reports: Array[Dictionary] = []
	journal.configure(empty_reports, integration.catalog, empty_reports, empty_reports, decisions)
	_check(journal.get_entries().size() == 1
		and journal.get_entries()[0].get("event_type") == EventJournalViewModel.EVENT_AI_DECISION
		and journal.get_entries()[0].get("ai_decision", {}).get("rationale", "") != ""
		and journal.add_ai_decision(first_decision).is_empty()
		and journal.get_report_dictionaries().is_empty(),
		"the event journal displays saved AI decisions once without treating them as investment reports")

	var limit_fixture := _make_engine()
	var limit_engine: SimulationEngine = limit_fixture.engine
	var limit_quote: Dictionary = limit_engine.quote_administrative_decision()
	var limit_request := {"goal_id": "social_stability", "region_id": "R00",
		"executor_id": "housing_ministry",
		"limit_pln": int(limit_quote.housing_quote.cost_pln) - 1,
		"deadline_date": "2025-01-03"}
	var limit_budget: int = limit_engine.get_investment_budget("PL")
	var limit_created: Dictionary = limit_engine.create_strategic_ai_mandate(limit_request)
	var limit_step: Dictionary = limit_engine.step()
	var limit_history: Array[Dictionary] = limit_engine.get_strategic_ai_decision_history()
	_check(limit_created.get("success", false) and limit_step.get("success", false)
		and limit_history.size() == 1 and limit_history[0].get("outcome") == "ESCALATED"
		and limit_history[0].get("rejected_alternative", {}).get("reason") == "mandate_limit_exceeded"
		and limit_history[0].get("rationale", "").contains("przekracza limit")
		and not limit_history[0].get("rationale", "").contains("mandate_limit_exceeded")
		and limit_engine.get_current_month_finances("PL").get("investment_expenses_pln") == 0
		and limit_engine.get_investment_budget("PL") >= limit_budget,
		"an over-limit action escalates before spending and writes one decision record")

	var executor_fixture := _make_engine()
	var executor_engine: SimulationEngine = executor_fixture.engine
	var executor_quote: Dictionary = executor_engine.quote_administrative_decision()
	var executor_request := {"goal_id": "social_stability", "region_id": "R00",
		"executor_id": "transport_ministry",
		"limit_pln": int(executor_quote.housing_quote.cost_pln),
		"deadline_date": "2025-01-03"}
	var executor_created: Dictionary = executor_engine.create_strategic_ai_mandate(executor_request)
	var executor_budget: int = executor_engine.get_investment_budget("PL")
	var executor_step: Dictionary = executor_engine.step()
	var executor_history: Array[Dictionary] = executor_engine.get_strategic_ai_decision_history()
	_check(executor_created.get("success", false) and executor_step.get("success", false)
		and executor_history.size() == 1 and executor_history[0].get("outcome") == "ESCALATED"
		and executor_history[0].get("rejected_alternative", {}).get("reason") == "executor_not_authorized"
		and executor_history[0].get("rationale", "").contains("nie ma uprawnień")
		and not executor_history[0].get("rationale", "").contains("executor_not_authorized")
		and executor_engine.get_current_month_finances("PL").get("investment_expenses_pln") == 0
		and executor_engine.get_investment_budget("PL") >= executor_budget,
		"an unauthorized executor escalates before the common command can spend")

	var waiting_fixture := _make_engine()
	var waiting_engine: SimulationEngine = waiting_fixture.engine
	var waiting_quote: Dictionary = waiting_engine.quote_administrative_decision()
	var waiting_request := {"goal_id": "social_stability", "region_id": "R00",
		"executor_id": "housing_ministry",
		"limit_pln": int(waiting_quote.housing_quote.cost_pln),
		"deadline_date": "2025-01-03"}
	var waiting_created: Dictionary = waiting_engine.create_strategic_ai_mandate(waiting_request)
	waiting_engine._budget = 0
	var first_wait: Dictionary = waiting_engine._process_strategic_ai_mandate()
	var repeated_wait: Dictionary = waiting_engine._process_strategic_ai_mandate()
	var waiting_history: Array[Dictionary] = waiting_engine.get_strategic_ai_decision_history()
	_check(waiting_created.get("success", false) and first_wait.get("waiting", false)
		and repeated_wait.get("waiting", false)
		and waiting_history.size() == 1 and waiting_history[0].get("outcome") == "WAITED"
		and waiting_history[0].get("rationale", "").contains("Brakuje środków")
		and not waiting_history[0].get("rationale", "").contains("social_stability")
		and not first_wait.get("decision", {}).is_empty()
		and repeated_wait.get("decision", {}).is_empty()
		and waiting_engine.get_strategic_ai_mandate().get("status") == "WAITING_FOR_RESOURCES",
		"insufficient funds write one wait event and repeated checks do not duplicate it")
	var cancellation_fixture := _make_engine()
	var cancellation_engine: SimulationEngine = cancellation_fixture.engine
	var cancellation_quote: Dictionary = cancellation_engine.quote_administrative_decision()
	var cancellation_request := {"goal_id": "social_stability", "region_id": "R00",
		"executor_id": "housing_ministry",
		"limit_pln": int(cancellation_quote.housing_quote.cost_pln),
		"deadline_date": "2025-01-03"}
	var cancellation_created := cancellation_engine.create_strategic_ai_mandate(
		cancellation_request)
	var cancellation_budget: int = cancellation_engine.get_investment_budget("PL")
	var cancellation_result := cancellation_engine.cancel_strategic_ai_mandate()
	var cancellation_snapshot: Dictionary = cancellation_engine.export_save_state()
	var cancellation_replay := SimulationEngine.new()
	var cancellation_replay_ready: Error = cancellation_replay.initialize(
		cancellation_fixture.catalog, cancellation_fixture.config)
	var cancellation_replay_restore: Error = cancellation_replay.restore_save_state(
		cancellation_snapshot)
	_check(cancellation_created.get("success", false)
		and cancellation_result.get("success", false)
		and cancellation_engine.get_strategic_ai_mandate().get("status") == "CANCELLED"
		and cancellation_engine.get_investment_budget("PL") == cancellation_budget
		and cancellation_replay_ready == OK and cancellation_replay_restore == OK
		and cancellation_replay.get_strategic_ai_mandate().get("status") == "CANCELLED",
		"revoking a mandate spends nothing and persists its terminal status through save and load")

	if _errors == 0:
		print("Strategic AI tests: %d checks passed" % _checks)
	else:
		printerr("Strategic AI tests: %d checks, %d failures" % [_checks, _errors])
	quit(0 if _errors == 0 else 1)
