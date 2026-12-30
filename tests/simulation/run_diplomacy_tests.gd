extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const DiplomacySystem = preload("res://scripts/simulation/diplomacy_system.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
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


func _catalog() -> Catalog:
	var catalog := Catalog.new()
	for country in [
		Country.new("PL", "Polska", "PL"),
		Country.new("CZ", "Czechy", "CZ"),
		Country.new("DE", "Niemcy", "DE"),
	]:
		_check(catalog.add_country(country) == OK, "%s registers in diplomacy fixture" % country.id)
	return catalog


func _system(catalog: Catalog) -> DiplomacySystem:
	var system := DiplomacySystem.new()
	_check(system.initialize(catalog, "PL", "2025-01-01") == OK,
		"diplomacy system initializes from the shared country catalog")
	return system


func _terms(cost: int, duration: int = 365, notice: int = 30) -> Dictionary:
	return {"agreement_type": DiplomacySystem.AGREEMENT_DEFENSE_PACT,
		"cost_pln": cost, "duration_days": duration, "exit_notice_days": notice,
		"obligations": DiplomacySystem.obligations_for_type(
			DiplomacySystem.AGREEMENT_DEFENSE_PACT)}


func _assert_invalid_restore(system: DiplomacySystem, snapshot: Dictionary,
		current_date: String, description: String) -> void:
	var before := system.export_save_state()
	_check(system.restore_save_state(snapshot, current_date) == ERR_INVALID_DATA
		and system.export_save_state() == before,
		"%s is rejected without changing the active diplomacy state" % description)


func _engine() -> SimulationEngine:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	catalog.add_country(Country.new("CZ", "Czechy", "CZ"))
	catalog.add_country(Country.new("DE", "Niemcy", "DE"))
	var region := Region.new("PL-ADM1-01", "Region testowy", "PL", "PL", 1, "01",
		Geometry.new("fixture", "01", "EPSG:4258", "2025-01-01"))
	_check(catalog.add_region(region) == OK, "engine fixture region registers")
	var engine := SimulationEngine.new()
	var config := {"scenario_id": "test-diplomacy", "country_id": "PL",
		"start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": 1}
	_check(engine.initialize(catalog, config) == OK,
		"simulation engine initializes diplomacy with its country catalog")
	return engine


func _credit_test_funds(engine: SimulationEngine, amount_pln: int) -> void:
	engine._budget += amount_pln
	engine._month_finances["investment_income_pln"] += amount_pln
	engine._month_finances["net_change_pln"] += amount_pln
	engine._month_finances["closing_balance_pln"] = engine._budget


func _spend_test_funds(engine: SimulationEngine, amount_pln: int) -> void:
	engine._budget -= amount_pln
	engine._month_finances["investment_expenses_pln"] += amount_pln
	engine._month_finances["net_change_pln"] -= amount_pln
	engine._month_finances["closing_balance_pln"] = engine._budget


func _run() -> void:
	var catalog := _catalog()
	var system := _system(catalog)
	var baseline := system.get_relationship("PL", "CZ")
	_check(baseline.trust == 50 and baseline.economic_cooperation == 50
		and baseline.security == 50 and baseline.history.size() == 1,
		"bilateral trust, economic cooperation, and security begin as separate scenario values")
	var self_offer := system.create_offer("PL", "PL", _terms(10_000_000), "2025-01-01")
	_check(not self_offer.success and self_offer.reason == "invalid_parties",
		"the system rejects an offer addressed to the sender")
	var sent := system.create_offer("PL", "CZ", _terms(250_000_000), "2025-01-01")
	_check(sent.success and sent.offer.status == DiplomacySystem.OFFER_PENDING,
		"sending a proposal creates a pending offer without activating an alliance")
	var offer_id: String = sent.offer.offer_id
	var recommendation := system.get_ai_recommendation(offer_id)
	_check(recommendation.response == "COUNTEROFFER"
		and recommendation.reason_id == "cost_or_duration_needs_revision",
		"the recipient AI uses the shared deterministic offer terms and records its reason")
	var counter := system.respond_to_offer(offer_id, "CZ", recommendation.response,
		"2025-01-01", 50_000_000_000, recommendation.counter_terms, recommendation.reason_id)
	_check(counter.success and counter.offer.status == DiplomacySystem.OFFER_COUNTERED
		and counter.counter_offer.status == DiplomacySystem.OFFER_PENDING
		and counter.counter_offer.sender_country_id == "CZ"
		and counter.counter_offer.recipient_country_id == "PL"
		and counter.counter_offer.terms.cost_pln == DiplomacySystem.AI_COUNTER_COST_PLN
		and system.get_active_agreements().is_empty(),
		"counteroffers preserve both sides and terms but do not create an alliance")
	var counter_id: String = counter.counter_offer.offer_id
	var before_invalid_response := system.export_save_state()
	var wrong_actor := system.respond_to_offer(counter_id, "DE", DiplomacySystem.OFFER_ACCEPTED,
		"2025-01-01", 50_000_000_000)
	_check(not wrong_actor.success and wrong_actor.reason == "not_recipient"
		and system.export_save_state() == before_invalid_response,
		"only the offer recipient can respond and a rejected command changes no state")
	var counter_snapshot := system.export_save_state()
	var restored := _system(catalog)
	_check(restored.restore_save_state(counter_snapshot, "2025-01-01") == OK
		and restored.get_offers().size() == 2
		and restored.get_offers()[1].terms.cost_pln == 100_000_000,
		"a save between the original offer and its response preserves cost, parties, and history")
	var accepted := restored.respond_to_offer(counter_id, "PL", DiplomacySystem.OFFER_ACCEPTED,
		"2025-01-02", 49_900_000_000, {}, "accepted_by_player")
	_check(accepted.success and accepted.cost_pln == 100_000_000
		and accepted.agreement.country_a_id == "CZ" and accepted.agreement.country_b_id == "PL"
		and accepted.agreement.payer_country_id == "PL"
		and accepted.agreement.obligations.size() == 2
		and accepted.agreement.start_date == "2025-01-02"
		and accepted.agreement.end_date == "2026-01-02"
		and restored.get_active_alliance_country_ids() == ["CZ", "PL"],
		"accepting the counteroffer creates a dated agreement and marks both countries")
	var relation := restored.get_relationship("PL", "CZ")
	_check(relation.trust == 55 and relation.economic_cooperation == 55 and relation.security == 60
		and relation.history.size() == 2,
		"agreement consequences update all three relationship dimensions and retain history")
	var accepted_again := restored.respond_to_offer(counter_id, "PL", DiplomacySystem.OFFER_ACCEPTED,
		"2025-01-02", 49_900_000_000)
	_check(not accepted_again.success and accepted_again.reason == "offer_not_pending",
		"a resolved proposal cannot be answered a second time")
	var saved_after_agreement := restored.export_save_state()
	var after_load := _system(catalog)
	_check(after_load.restore_save_state(saved_after_agreement, "2025-01-02") == OK
		and after_load.get_active_agreements().size() == 1
		and after_load.get_active_alliance_country_ids() == ["CZ", "PL"],
		"saving after acceptance preserves obligations, history, and the active map marker")
	_check(after_load.update_for_date("2026-01-02")
		and after_load.get_active_agreements().is_empty()
		and after_load.get_active_alliance_country_ids().is_empty()
		and after_load.get_agreements()[0].status == DiplomacySystem.AGREEMENT_EXPIRED
		and after_load.get_relationship("PL", "CZ").history.size() == 3,
		"the agreement expires on its saved end date and its map marker is removed")
	var expired_snapshot := after_load.export_save_state()
	var after_expiry_load := _system(catalog)
	_check(after_expiry_load.restore_save_state(expired_snapshot, "2026-01-02") == OK
		and after_expiry_load.get_active_alliance_country_ids().is_empty(),
		"an expired agreement stays inactive after another save and load")
	var accepted_state_target := _system(catalog)
	_check(accepted_state_target.restore_save_state(saved_after_agreement, "2025-01-02") == OK,
		"a valid accepted offer and its active agreement restore together")
	var party_mismatch := saved_after_agreement.duplicate(true)
	party_mismatch.agreements[0].country_a_id = "DE"
	_assert_invalid_restore(accepted_state_target, party_mismatch, "2025-01-02",
		"an agreement whose parties differ from its accepted offer")
	var payer_mismatch := saved_after_agreement.duplicate(true)
	payer_mismatch.agreements[0].payer_country_id = "CZ"
	_assert_invalid_restore(accepted_state_target, payer_mismatch, "2025-01-02",
		"an agreement assigned to a payer other than the player")
	var cost_mismatch := saved_after_agreement.duplicate(true)
	cost_mismatch.agreements[0].cost_pln = 110_000_000
	_assert_invalid_restore(accepted_state_target, cost_mismatch, "2025-01-02",
		"an agreement whose cost differs from the accepted offer")
	var type_mismatch := saved_after_agreement.duplicate(true)
	type_mismatch.agreements[0].agreement_type = "NONAGGRESSION_PACT"
	_assert_invalid_restore(accepted_state_target, type_mismatch, "2025-01-02",
		"an agreement whose type differs from the accepted offer")
	var duration_mismatch := saved_after_agreement.duplicate(true)
	duration_mismatch.agreements[0].duration_days = 366
	duration_mismatch.agreements[0].end_date = "2026-01-03"
	_assert_invalid_restore(accepted_state_target, duration_mismatch, "2025-01-02",
		"an agreement whose duration differs from the accepted offer")
	var obligations_mismatch := saved_after_agreement.duplicate(true)
	obligations_mismatch.agreements[0].obligations = []
	_assert_invalid_restore(accepted_state_target, obligations_mismatch, "2025-01-02",
		"an agreement whose obligations differ from the accepted offer")

	var reject_system := _system(catalog)
	var high_cost := reject_system.create_offer("PL", "CZ", _terms(2_000_000_000), "2025-01-01")
	var rejection := reject_system.get_ai_recommendation(high_cost.offer.offer_id)
	var rejected := reject_system.respond_to_offer(high_cost.offer.offer_id, "CZ",
		rejection.response, "2025-01-01", 50_000_000_000, {}, rejection.reason_id)
	_check(rejected.success and rejected.offer.status == DiplomacySystem.OFFER_REJECTED
		and rejection.reason_id == "cost_exceeds_diplomatic_limit"
		and reject_system.get_active_alliance_country_ids().is_empty()
		and reject_system.get_relationship("PL", "CZ").trust == 48,
		"a costly proposal is rejected with a public reason and a recorded trust consequence")
	var no_funds_system := _system(catalog)
	var cheap_offer := no_funds_system.create_offer("PL", "CZ", _terms(50_000_000), "2025-01-01")
	var no_funds := no_funds_system.respond_to_offer(cheap_offer.offer.offer_id, "CZ",
		DiplomacySystem.OFFER_ACCEPTED, "2025-01-01", 10_000_000)
	_check(not no_funds.success and no_funds.reason == "insufficient_funds"
		and no_funds_system.get_offers()[0].status == DiplomacySystem.OFFER_PENDING,
		"an unaffordable acceptance leaves the proposal pending and records no agreement")
	var engine := _engine()
	var original_budget: int = engine.get_investment_budget("PL")
	var engine_offer := engine.create_diplomatic_offer("CZ", _terms(250_000_000))
	var engine_ai_recommendation := engine.get_diplomatic_ai_recommendation(
		str(engine_offer.offer.offer_id))
	var engine_ai_response := engine.resolve_diplomatic_offer_for_ai(engine_offer.offer.offer_id)
	var live_counter: Dictionary = engine_ai_response.counter_offer
	var diplomatic_ai_history: Array[Dictionary] = engine.get_strategic_ai_decision_history()
	var live_acceptance := engine.respond_to_diplomatic_offer(live_counter.offer_id,
		DiplomacySystem.OFFER_ACCEPTED)
	var current_finances := engine.get_current_month_finances("PL")
	_check(engine_offer.success and engine_ai_response.success and live_acceptance.success
		and live_acceptance.agreement.agreement_type == DiplomacySystem.AGREEMENT_DEFENSE_PACT
		and engine.get_investment_budget("PL") == original_budget - 100_000_000
		and current_finances.diplomatic_expenses_pln == 100_000_000
		and current_finances.net_change_pln == -100_000_000
		and current_finances.closing_balance_pln == original_budget - 100_000_000,
		"the shared engine API charges an accepted counteroffer to the budget and finance ledger")
	_check(diplomatic_ai_history.size() == 1
		and diplomatic_ai_history[0].get("action_id") == "diplomacy_counter"
		and diplomatic_ai_history[0].get("country_id") == "CZ"
		and diplomatic_ai_history[0].get("outcome") == "EXECUTED"
		and diplomatic_ai_history[0].get("source_id") == engine_offer.offer.offer_id
		and diplomatic_ai_history[0].get("rationale", "") != "",
		"the recipient AI decision records its country, goal, rationale, outcome, and source offer")
	var journal := EventJournalViewModel.new()
	var no_reports: Array[Dictionary] = []
	journal.configure(no_reports, engine._catalog, no_reports, no_reports, diplomatic_ai_history)
	_check(journal.get_entries().size() == 1
		and journal.get_entries()[0].get("short_title", "").contains("Kontrpropozycja")
		and journal.get_entries()[0].get("ai_decision", {}).get("source_id") == engine_offer.offer.offer_id,
		"the diplomatic AI decision is presented as a journal event")
	var decision_goal_id := str(diplomatic_ai_history[0].get("goal_id", "")) \
		if not diplomatic_ai_history.is_empty() else ""
	var expected_goal_name := engine._strategic_ai_goal_name(decision_goal_id)
	var expected_reason_name := DiplomacySystem.reason_name(
		str(engine_ai_recommendation.get("reason_id", "")))
	var actual_rationale := str(diplomatic_ai_history[0].get("rationale", "")) \
		if not diplomatic_ai_history.is_empty() else ""
	var journal_summary := str(journal.get_entries()[0].get("summary", "")) \
		if not journal.get_entries().is_empty() else ""
	_check(engine_ai_recommendation.get("reason_id") == "cost_or_duration_needs_revision"
		and actual_rationale.contains("Cel " + expected_goal_name)
		and actual_rationale.contains(expected_reason_name)
		and not actual_rationale.contains(decision_goal_id)
		and not actual_rationale.contains("cost_or_duration_needs_revision")
		and journal_summary.contains(actual_rationale),
		"the journal shows the diplomatic rationale with Polish goal and recommendation names")
	var engine_snapshot: Dictionary = engine.export_save_state()
	var loaded_engine := _engine()
	_check(loaded_engine.restore_save_state(engine_snapshot) == OK
		and loaded_engine.get_investment_budget("PL") == original_budget - 100_000_000
		and loaded_engine.get_active_alliance_country_ids() == ["CZ", "PL"]
		and loaded_engine.get_current_month_finances("PL").diplomatic_expenses_pln == 100_000_000,
		"the engine save stores the response, bilateral agreement, map state, and exact cost")
	var pending_engine := _engine()
	var pending_offer := pending_engine.create_diplomatic_offer("CZ", _terms(50_000_000, 180))
	var pending_offer_id: String = pending_offer.get("offer", {}).get("offer_id", "")
	var pending_save := pending_engine.export_save_state()
	var restored_pending_engine := _engine()
	var pending_restore_error := restored_pending_engine.restore_save_state(pending_save)
	var original_response := pending_engine.resolve_diplomatic_offer_for_ai(pending_offer_id)
	var resumed_response := restored_pending_engine.resolve_diplomatic_offer_for_ai(pending_offer_id)
	_check(pending_restore_error == OK and resumed_response.get("success", false)
		and resumed_response.get("response") == DiplomacySystem.OFFER_ACCEPTED
		and restored_pending_engine.get_active_diplomatic_agreements().size() == 1
		and original_response.get("decision", {}) == resumed_response.get("decision", {})
		and restored_pending_engine.get_strategic_ai_decision_history().size() == 1,
		"an outgoing offer has a deterministic, saved AI decision when replayed after loading")
	var no_funds_engine := _engine()
	var no_funds_engine_offer := no_funds_engine.create_diplomatic_offer("CZ", _terms(50_000_000))
	no_funds_engine._budget = 0
	var no_funds_ai_response := no_funds_engine.resolve_diplomatic_offer_for_ai(
		str(no_funds_engine_offer.get("offer", {}).get("offer_id", "")))
	var duplicate_wait_response := no_funds_engine.resolve_diplomatic_offer_for_ai(
		str(no_funds_engine_offer.get("offer", {}).get("offer_id", "")))
	_check(no_funds_ai_response.get("reason") == "insufficient_resources"
		and no_funds_ai_response.get("decision", {}).get("outcome") == "WAITED"
		and no_funds_engine.get_diplomatic_offers()[0].get("status") == DiplomacySystem.OFFER_PENDING
		and duplicate_wait_response.get("reason") == "ai_decision_waiting"
		and no_funds_engine.get_strategic_ai_decision_history().size() == 1,
		"an unaffordable AI acceptance remains pending without duplicating an unchanged wait")
	var gradual_budget_engine := _engine()
	var gradual_budget_offer := gradual_budget_engine.create_diplomatic_offer("DE",
		_terms(50_000_000))
	var gradual_budget_offer_id := str(gradual_budget_offer.get("offer", {}).get("offer_id", ""))
	_spend_test_funds(gradual_budget_engine,
		gradual_budget_engine._budget - 50_000_000)
	var gradual_first_wait := gradual_budget_engine.resolve_diplomatic_offer_for_ai(
		gradual_budget_offer_id)
	var gradual_budget_before_days: int = gradual_budget_engine._budget
	var gradual_steps_succeeded := true
	for _day in 5:
		_credit_test_funds(gradual_budget_engine, 1_000_000)
		var gradual_step := gradual_budget_engine.step()
		gradual_steps_succeeded = gradual_steps_succeeded and gradual_step.get("success", false)
	var gradual_budget_after_days: int = gradual_budget_engine._budget
	var gradual_wait_history := gradual_budget_engine.get_strategic_ai_decision_history()
	var gradual_wait_reason := str(gradual_wait_history[0].get(
		"rejected_alternative", {}).get("reason", "")) if not gradual_wait_history.is_empty() else ""
	var gradual_expenses_before_unlock := int(gradual_budget_engine.get_current_month_finances("PL")
		.get("diplomatic_expenses_pln", 0))
	var gradual_funds_to_unlock := maxi(0,
		InvestmentConfig.INITIAL_BUDGET_PLN - gradual_budget_engine._budget)
	_credit_test_funds(gradual_budget_engine, gradual_funds_to_unlock)
	var gradual_unlock_step := gradual_budget_engine.step()
	var gradual_final_history := gradual_budget_engine.get_strategic_ai_decision_history()
	var gradual_expenses_after_unlock := int(gradual_budget_engine.get_current_month_finances("PL")
		.get("diplomatic_expenses_pln", 0))
	_check(gradual_first_wait.get("decision", {}).get("outcome") == "WAITED"
		and gradual_wait_reason == "lower_score_than_wait" and gradual_steps_succeeded
		and gradual_budget_after_days > gradual_budget_before_days
		and gradual_wait_history.size() == 1,
		"five days of increasing affordable budget and unchanged evaluation retain one WAITED entry")
	_check(gradual_unlock_step.get("success", false) and gradual_final_history.size() == 2
		and gradual_final_history[1].get("outcome") == "EXECUTED"
		and gradual_expenses_before_unlock == 0
		and gradual_expenses_after_unlock == 50_000_000,
		"a later budget increase records one execution and one diplomatic expense")
	var recovery_engine := _engine()
	var recovery_offer := recovery_engine.create_diplomatic_offer("DE", _terms(50_000_000))
	var funding_offer: Dictionary = recovery_engine._diplomacy_system._new_offer("CZ", "PL",
		_terms(InvestmentConfig.INITIAL_BUDGET_PLN), recovery_engine.get_current_date(),
		0, "", "test_funding_offer")
	recovery_engine._diplomacy_system._offers.append(funding_offer)
	var funding_response := recovery_engine.respond_to_diplomatic_offer(
		str(funding_offer.get("offer_id", "")), DiplomacySystem.OFFER_ACCEPTED)
	var recovery_offer_id := str(recovery_offer.get("offer", {}).get("offer_id", ""))
	var first_resource_wait := recovery_engine.resolve_diplomatic_offer_for_ai(recovery_offer_id)
	var same_condition_wait := recovery_engine.resolve_diplomatic_offer_for_ai(recovery_offer_id)
	var waited_snapshot: Dictionary = recovery_engine.export_save_state()
	var replay_after_wait := _engine()
	var replay_wait_validation: Error = replay_after_wait.validate_save_state(waited_snapshot)
	var replay_wait_restore: Error = replay_after_wait.restore_save_state(waited_snapshot)
	var replay_same_condition_wait := replay_after_wait.resolve_diplomatic_offer_for_ai(recovery_offer_id)
	_check(recovery_offer.get("success", false) and funding_response.get("success", false)
		and recovery_engine.get_investment_budget("PL") == 0
		and first_resource_wait.get("decision", {}).get("outcome") == "WAITED",
		"the test recovers a valid unaffordable pending offer")
	_check(same_condition_wait.get("reason") == "ai_decision_waiting"
		and recovery_engine.get_strategic_ai_decision_history().size() == 1,
		"an unchanged unaffordable offer does not add another wait event")
	_check(replay_wait_validation == OK and replay_wait_restore == OK
		and replay_same_condition_wait.get("reason") == "ai_decision_waiting"
		and replay_after_wait.get_strategic_ai_decision_history()
			== recovery_engine.get_strategic_ai_decision_history(),
		"a saved waiting offer restores its decision and suppresses a duplicate wait")
	var expenses_before_recovery := int(recovery_engine.get_current_month_finances("PL")
		.get("diplomatic_expenses_pln", 0))
	_credit_test_funds(recovery_engine, InvestmentConfig.INITIAL_BUDGET_PLN)
	_credit_test_funds(replay_after_wait, InvestmentConfig.INITIAL_BUDGET_PLN)
	var automatic_recovery_step := recovery_engine.step()
	var replayed_recovery_step := replay_after_wait.step()
	var recovered_history := recovery_engine.get_strategic_ai_decision_history()
	var replayed_recovered_history := replay_after_wait.get_strategic_ai_decision_history()
	var recovered_offer := recovery_engine.get_diplomatic_offers().filter(
		func(row: Dictionary) -> bool: return row.get("offer_id") == recovery_offer_id)
	var expenses_after_recovery := int(recovery_engine.get_current_month_finances("PL")
		.get("diplomatic_expenses_pln", 0))
	var repeated_cycle := recovery_engine.step()
	_check(automatic_recovery_step.get("success", false)
		and replayed_recovery_step.get("success", false)
		and recovered_history.size() == 2 and replayed_recovered_history == recovered_history
		and recovered_history[0].get("outcome") == "WAITED"
		and recovered_history[1].get("outcome") == "EXECUTED",
		"the saved simulation cycle retries after funds recover with a deterministic decision")
	_check(recovered_offer.size() == 1
		and recovered_offer[0].get("status") == DiplomacySystem.OFFER_ACCEPTED
		and expenses_after_recovery - expenses_before_recovery == 50_000_000,
		"the restored pending offer accepts once and charges its agreement cost")
	_check(repeated_cycle.get("success", false)
		and recovery_engine.get_strategic_ai_decision_history().size() == 2
		and recovery_engine.get_current_month_finances("PL").get("diplomatic_expenses_pln")
			== expenses_after_recovery,
		"a later cycle neither repeats the decision nor charges its cost again")
	var guarded_engine := _engine()
	var guard_offer := guarded_engine.create_diplomatic_offer("CZ", _terms(250_000_000))
	var guard_counter := guarded_engine.resolve_diplomatic_offer_for_ai(
		str(guard_offer.get("offer", {}).get("offer_id", "")))
	var incoming_offer: Dictionary = guard_counter.get("counter_offer", {})
	var before_guarded_ai_response := guarded_engine.export_save_state()
	var forbidden_ai_recommendation := guarded_engine.get_diplomatic_ai_recommendation(
		str(incoming_offer.get("offer_id", "")))
	var forbidden_ai_response := guarded_engine.resolve_diplomatic_offer_for_ai(
		str(incoming_offer.get("offer_id", "")))
	_check(not forbidden_ai_recommendation.get("success", false)
		and not forbidden_ai_response.get("success", false)
		and forbidden_ai_response.get("reason") == "ai_cannot_answer_for_player"
		and guarded_engine.export_save_state() == before_guarded_ai_response,
		"the AI recommendation and response APIs cannot act for the player on an incoming offer")
	for _day in 31:
		if not loaded_engine.step().success:
			_check(false, "diplomacy ledger survives each monthly simulation step")
			break
	var closed_finances := loaded_engine.get_last_month_finances("PL")
	_check(closed_finances.get("diplomatic_expenses_pln") == 100_000_000
		and loaded_engine.get_last_month_summary().get("finance_reconciled", false),
		"the closed month reports and reconciles the one-off diplomatic cost")
	var corrupted := saved_after_agreement.duplicate(true)
	corrupted.relationships[0].trust = 101
	var before_corruption := after_load.export_save_state()
	_check(after_load.restore_save_state(corrupted, "2025-01-02") == ERR_INVALID_DATA
		and after_load.export_save_state() == before_corruption,
		"invalid relationship values are rejected atomically during load")

	print("Diplomacy tests: %d passed, %d failed" % [_checks - _errors, _errors])
	if _errors == 0:
		quit(0)
	else:
		quit(1)
