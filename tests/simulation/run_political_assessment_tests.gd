extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const SimulationClock = preload("res://scripts/simulation/simulation_clock.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")

var _checks := 0
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_errors += 1
		printerr("FAIL: ", message)


func _make_fixture(populated := true) -> Dictionary:
	var catalog := Catalog.new()
	_check(catalog.add_country(Country.new("PL", "Polska", "PL")) == OK,
		"fixture country registers")
	for index in 16:
		var region_id := "R%02d" % index
		_check(catalog.add_region(Region.new(region_id, region_id, "PL", "PL", 1,
			region_id, Geometry.new("fixture", region_id, "EPSG:2180", "2025-01-01"))) == OK,
			"fixture region %s registers" % region_id)
		if populated:
			var population := 1_000_000 if index == 0 else (100_000 if index == 1 else 40_000)
			_check(catalog.add_population_snapshot(PopulationSnapshot.new(region_id,
				population, "fixture", "2024-12-31", true)) == OK,
				"fixture population %s registers" % region_id)
	var engine := SimulationEngine.new()
	var config := {"scenario_id": "test-political-assessment", "country_id": "PL",
		"start_date": "2025-01-01", "admin_level": 1, "infrastructure_index": 25,
		"expected_region_count": 16, "infrastructure_overrides": {"R00": 40, "R01": 20},
		"housing_capacity_overrides": {"R00": 1_000_000, "R01": 110_000}}
	_check(engine.initialize(catalog, config) == OK, "fixture engine initializes")
	return {"engine": engine, "catalog": catalog, "config": config}


func _group(state: Dictionary, group_id: String) -> Dictionary:
	for group in state.get("groups", []):
		if group is Dictionary and group.get("group_id") == group_id:
			return group
	return {}


func _run_days(engine, days: int) -> void:
	for _day in days:
		var result: Dictionary = engine.step()
		if not result.success:
			_check(false, "step succeeds: %s" % result.get("reason", ""))
			return


func _run() -> void:
	var fixture := _make_fixture()
	var engine: SimulationEngine = fixture.engine
	var before_state: Dictionary = engine.export_save_state()
	var before_budget: int = engine.get_investment_budget("PL")
	var before_finances: Dictionary = engine.get_current_month_finances("PL")
	var quote: Dictionary = engine.quote_administrative_decision()
	_check(quote.get("available", false)
		and quote.get("decision_id") == "regional_housing_vs_transport",
		"one real administrative choice is quoted from the shared state (%s, state regions %s/%s)" % [
		str(quote.get("reason", "")), str(engine.get_internal_politics_state().get("housing_region_id", "")),
		str(engine.get_internal_politics_state().get("regional_region_id", ""))])
	_check(quote.get("housing_region_id") == "R00"
		and quote.get("alternative_region_id") == "R01"
		and quote.get("housing_quote", {}).get("investment_type_id") == "HOUSING"
		and quote.get("alternative_quote", {}).get("investment_type_id") == "TRANSPORT",
		"the housing action and transport alternative are selected from live regional data")
	_check(quote.get("housing_quote", {}).get("cost_pln", 0) > 0
		and quote.get("housing_quote", {}).get("duration_days", 0) > 0
		and quote.get("alternative_quote", {}).get("cost_pln", 0) > 0,
		"both options expose their real existing investment cost and duration")
	_check(engine.export_save_state() == before_state
		and engine.get_investment_budget("PL") == before_budget
		and engine.get_current_month_finances("PL") == before_finances,
		"quoting and choosing to wait do not spend money or mutate the simulation")

	var state: Dictionary = engine.get_internal_politics_state()
	_check(state.get("last_updated_date") == "2025-01-01"
		and state.get("metrics") is Dictionary and state.get("groups") is Array,
		"political measures are initialized as part of the shared simulation state")
	for metric_name in ["government_approval", "trust", "stability"]:
		var metric: Dictionary = state.get("metrics", {}).get(metric_name, {})
		_check(metric.get("unit") == "points" and metric.get("minimum") == 0
			and metric.get("maximum") == 100 and metric.get("source", "") != "",
			"%s exposes its unit, range, and source" % metric_name)
	var housing_group := _group(state, "housing_seekers")
	var transport_group := _group(state, "regional_commuters")
	_check(not housing_group.is_empty() and not transport_group.is_empty()
		and housing_group.get("region_id") == "R00"
		and transport_group.get("region_id") == "R01",
		"two distinct groups are anchored to their actual regions")
	_check(housing_group.get("satisfaction") is float
		and transport_group.get("satisfaction") is float
		and housing_group.get("source", "") != ""
		and transport_group.get("source", "") != "",
		"group satisfaction is measurable and names the live conditions used")
	_check(quote.get("forecast", {}).get("option_a", {}).get("completion_date", "") != ""
		and quote.get("forecast", {}).get("option_b", {}).get("completion_date", "") != ""
		and quote.get("forecast", {}).get("option_a", {}).get("group_support_changes", {}).get("housing_seekers", 0.0) > 0
		and quote.get("forecast", {}).get("option_a", {}).get("group_support_changes", {}).get("regional_commuters", 0.0) == 0
		and not quote.get("forecast", {}).get("option_a", {}).get("alternative_delayed_by_choice", true)
		and quote.get("forecast", {}).get("option_b", {}).get("group_support_changes", {}).get("regional_commuters", 0.0) > 0,
		"the forecast names its date and leaves the affordable alternative without a penalty: %s" % str({
			"date": quote.get("forecast", {}).get("completion_date", ""),
			"option_a": quote.get("forecast", {}).get("option_a", {}).get("group_support_changes", {}),
			"option_a_delayed": quote.get("forecast", {}).get("option_a", {}).get("alternative_delayed_by_choice", true),
			"option_b": quote.get("forecast", {}).get("option_b", {}).get("group_support_changes", {})}))
	_check(engine.get_reader().get_internal_politics_state() == state,
		"the world-state reader exposes the same political assessment used by the engine")
	var legacy_snapshot: Dictionary = before_state.duplicate(true)
	legacy_snapshot.erase("political_assessment_state")
	var legacy_restored := SimulationEngine.new()
	_check(legacy_restored.initialize(fixture.catalog, fixture.config) == OK
		and legacy_restored.validate_save_state(legacy_snapshot) == OK
		and legacy_restored.restore_save_state(legacy_snapshot) == OK
		and not legacy_restored.get_internal_politics_state().is_empty()
		and legacy_restored.get_administrative_decision_history().is_empty(),
		"a pre-policy save restores with a fresh assessment and no invented decision history")

	var clock := SimulationClock.new()
	_check(clock.configure(engine) == OK and clock.is_paused(), "clock starts paused")
	var paused_snapshot: Dictionary = engine.get_internal_politics_state()
	_check(clock.advance(2.0).get("steps", -1) == 0
		and engine.get_internal_politics_state() == paused_snapshot,
		"pausing the clock does not advance support or stability")

	var confirmed: Dictionary = engine.execute_command({"type": "commit_administrative_decision",
		"decision_id": quote.decision_id, "option_id": "A"})
	_check(confirmed.get("success", false)
		and confirmed.get("order", {}).get("investment_type_id") == "HOUSING",
		"confirmation starts the existing housing investment command")
	var committed_decision: Dictionary = engine.get_last_administrative_decision()
	_check(committed_decision.get("date") == "2025-01-01"
		and committed_decision.get("author") == "player"
		and committed_decision.get("region_id") == "R00"
		and committed_decision.get("alternative_region_id") == "R01"
		and committed_decision.get("source") == "infrastructure_investment",
		"history records the author, date, region, alternative, and existing investment source")
	_check(engine.get_investment_budget("PL") == before_budget - quote.housing_quote.cost_pln
		and engine.get_current_month_finances("PL").investment_expenses_pln
			== before_finances.investment_expenses_pln + quote.housing_quote.cost_pln,
		"a confirmed choice is charged exactly once by the investment ledger")
	var saved_active: Dictionary = engine.export_save_state()
	var restored := SimulationEngine.new()
	_check(restored.initialize(fixture.catalog, fixture.config) == OK
		and restored.validate_save_state(saved_active) == OK
		and restored.restore_save_state(saved_active) == OK,
		"an active decision and its investment survive save validation and restore")
	_check(restored.get_internal_politics_state() == engine.get_internal_politics_state(),
		"decision history, group readings, and measures survive save and restore")
	_check(engine.get_reader().get_last_administrative_decision() == committed_decision,
		"the reader publishes the exact stored choice for issue #26")

	var transport_fixture := _make_fixture()
	var transport_engine: SimulationEngine = transport_fixture.engine
	var transport_quote: Dictionary = transport_engine.quote_administrative_decision()
	var transport_before_budget: int = transport_engine.get_investment_budget("PL")
	var transport_result: Dictionary = transport_engine.execute_command({
		"type": "commit_administrative_decision", "decision_id": transport_quote.decision_id,
		"option_id": "B"})
	var transport_decision: Dictionary = transport_engine.get_last_administrative_decision()
	_check(transport_result.success and transport_decision.get("selected_option") == "B"
		and transport_result.get("order", {}).get("investment_type_id") == "TRANSPORT"
		and transport_decision.get("region_id") == "R01"
		and transport_decision.get("alternative_region_id") == "R00"
		and transport_engine.get_investment_budget("PL")
			== transport_before_budget - transport_quote.alternative_quote.cost_pln
		and transport_engine.get_current_month_finances("PL").investment_expenses_pln
			== transport_quote.alternative_quote.cost_pln,
		"choosing option B records its region and uses the existing transport ledger once")

	var constrained_transport := _make_fixture()
	var constrained_transport_engine: SimulationEngine = constrained_transport.engine
	for index in range(2, 10):
		_check(constrained_transport_engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": "R%02d" % index, "scale": "LARGE"}).success,
			"transport opportunity fixture spends a large project in R%02d" % index)
	for index in [10, 11]:
		_check(constrained_transport_engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": "R%02d" % index, "scale": "MEDIUM"}).success,
			"transport opportunity fixture spends a medium project in R%02d" % index)
	var constrained_transport_quote: Dictionary = constrained_transport_engine.quote_administrative_decision()
	var constrained_transport_result: Dictionary = constrained_transport_engine.execute_command({
		"type": "commit_administrative_decision",
		"decision_id": constrained_transport_quote.decision_id, "option_id": "B"})
	_check(constrained_transport_result.success
		and not constrained_transport_engine.quote_infrastructure_investment({
			"type": "start_infrastructure_investment", "region_id": "R00",
			"investment_type_id": "HOUSING", "scale": "MEDIUM"}).available,
		"the real transport expense makes the previously affordable housing alternative unavailable")
	_run_days(constrained_transport_engine, 7)
	var blocked_housing_decision: Dictionary = constrained_transport_engine.get_last_administrative_decision()
	var transport_order: Dictionary = constrained_transport_result.order
	var transport_cancel_quote: Dictionary = constrained_transport_engine.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment", "order_id": transport_order.order_id})
	var transport_cancelled: Dictionary = constrained_transport_engine.execute_command({
		"type": "cancel_infrastructure_investment", "order_id": transport_order.order_id})
	_check(blocked_housing_decision.get("alternative_delay_days", -1) >= 1
		and blocked_housing_decision.get("alternative_status") == "DELAYED_BUDGET"
		and transport_cancelled.success
		and transport_cancelled.get("cancellation_report", {}).get("refund_pln") == transport_cancel_quote.refund_pln
		and constrained_transport_engine.get_last_administrative_decision().get("alternative_status") == "AVAILABLE",
		"the housing alternative delay tracks only real budget loss and ends after the actual refund")

	var constrained := _make_fixture()
	var constrained_engine: SimulationEngine = constrained.engine
	for index in range(2, 10):
		_check(constrained_engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": "R%02d" % index, "scale": "LARGE"}).success,
			"fixture can spend a large project in R%02d" % index)
	for index in [10, 11]:
		_check(constrained_engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": "R%02d" % index, "scale": "MEDIUM"}).success,
			"fixture can spend a medium project in R%02d" % index)
	var constrained_quote: Dictionary = constrained_engine.quote_administrative_decision()
	_check(constrained_engine.get_investment_budget("PL") == 600_000_000
		and constrained_quote.available
		and constrained_quote.alternative_quote.cost_pln > constrained_quote.housing_quote.cost_pln,
		"both projects are initially affordable in the constrained-budget case")
	var constrained_result: Dictionary = constrained_engine.execute_command({
		"type": "commit_administrative_decision", "decision_id": constrained_quote.decision_id,
		"option_id": "A"})
	_check(constrained_result.success and not constrained_engine.quote_infrastructure_investment({
		"type": "start_infrastructure_investment", "region_id": "R01",
		"investment_type_id": "TRANSPORT", "scale": "LARGE"}).available,
		"the real housing expense makes the previously affordable alternative unaffordable")
	_run_days(constrained_engine, 7)
	var tense_state: Dictionary = constrained_engine.get_internal_politics_state()
	_check(tense_state.metrics.stability.score < state.metrics.stability.score
		and tense_state.metrics.government_approval.score >= 0
		and tense_state.metrics.government_approval.score <= 100,
		"daily steps update bounded government approval and tension-based stability")
	var active_order: Dictionary = constrained_result.order
	var cancel_quote: Dictionary = constrained_engine.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment", "order_id": active_order.order_id})
	var cancelled: Dictionary = constrained_engine.execute_command({
		"type": "cancel_infrastructure_investment", "order_id": active_order.order_id})
	var last_decision: Dictionary = constrained_engine.get_last_administrative_decision()
	_check(cancelled.success and cancelled.get("cancellation_report", {}).get("refund_pln") == cancel_quote.refund_pln
		and last_decision.get("status") == "CANCELLED"
		and last_decision.get("actual_refund_pln") == cancel_quote.refund_pln,
		"cancellation records only the actual refund and never invents a second refund")
	_check(last_decision.get("alternative_delay_days", -1) >= 1
		and last_decision.get("alternative_status") == "AVAILABLE",
		"the alternative delay lasts only while the real budget blocks its existing quote")
	_check(constrained_engine.get_current_month_finances("PL").investment_refunds_pln
		== cancel_quote.refund_pln,
		"the existing cancellation refund remains the only refund in the monthly ledger")

	var completion_fixture := _make_fixture()
	var completion_engine: SimulationEngine = completion_fixture.engine
	var completion_quote: Dictionary = completion_engine.quote_administrative_decision()
	var completion_result: Dictionary = completion_engine.execute_command({
		"type": "commit_administrative_decision", "decision_id": completion_quote.decision_id,
		"option_id": "A"})
	_check(completion_result.success, "unconstrained housing decision confirms")
	_run_days(completion_engine, completion_quote.housing_quote.duration_days)
	var completed: Dictionary = completion_engine.get_last_administrative_decision()
	var completed_region = completion_engine.get_reader().get_region_state("R00")
	_check(completed.get("status") == "COMPLETED"
		and completed.get("source") == "infrastructure_investment"
		and completed.get("result_date", "") != ""
		and completed_region != null
		and completion_engine.get_reader().get_region_housing("R00").housing_capacity_people
			== 1_002_000,
		"completion changes housing capacity once and preserves its investment source")
	_check(completion_engine.get_internal_politics_state().metrics.trust.score > 50.0,
		"a fulfilled commitment changes trust after the completion report")

	if _errors == 0:
		print("Political assessment tests: %d checks passed" % _checks)
	else:
		printerr("Political assessment tests: %d checks, %d failures" % [_checks, _errors])
	quit(0 if _errors == 0 else 1)
