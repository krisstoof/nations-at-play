extends SceneTree

const ClockTests = preload("res://tests/simulation/run_clock_tests.gd")
const SimulationTests = preload("res://tests/simulation/run_simulation_tests.gd")
const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const TerritorialControl = preload("res://scripts/domain/politics/territorial_control.gd")
const EconomyConfig = preload("res://scripts/simulation/economy_config.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const InvestmentCancellationReport = preload("res://scripts/domain/world/investment_cancellation_report.gd")
const PopulationState = preload("res://scripts/domain/population/population_state.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)


func _initialize() -> void:
	var fixture = ClockTests.new()
	check(InvestmentConfig.is_valid(), "investment catalog validates")
	check(InvestmentConfig.is_valid_order_contract("TRANSPORT", "SMALL",
		InvestmentConfig.MAX_CONTRACT_COST_PLN, InvestmentConfig.MAX_CONTRACT_DURATION_DAYS, 2)
		and not InvestmentConfig.is_valid_order_contract("TRANSPORT", "SMALL",
			InvestmentConfig.MAX_CONTRACT_COST_PLN + 1, 30, 2)
		and not InvestmentConfig.is_valid_order_contract("TRANSPORT", "SMALL", 50_000_000, 367, 2),
		"saved contracts share the catalog cost and duration limits while allowing experimental values")
	check(InvestmentConfig.resolve_scale_overrides({"SMALL": {
		"cost_pln": InvestmentConfig.MAX_CONTRACT_COST_PLN, "duration_days": 366}}).size() == 3
		and InvestmentConfig.resolve_scale_overrides({"SMALL": {
			"cost_pln": InvestmentConfig.MAX_CONTRACT_COST_PLN + 1}}).is_empty()
		and InvestmentConfig.resolve_scale_overrides({"SMALL": {"duration_days": 367}}).is_empty(),
		"experimental catalog parameters enforce the same maximum cost and duration")
	check(InvestmentConfig.calculate_cancellation_refund(
		InvestmentConfig.MAX_CONTRACT_COST_PLN, 366, 366) == 4_000_000_000
		and InvestmentConfig.calculate_cancellation_refund(
			InvestmentConfig.MAX_CONTRACT_COST_PLN + 1, 366, 366) == -1,
		"cancellation arithmetic accepts the contract ceiling and rejects out-of-range costs")
	var engine = fixture.make_engine()
	var reader = engine.get_reader()
	check(reader.get_investment_budget("PL") == 5_000_000_000, "initial budget")
	var prices := {"SMALL": [50_000_000, 30, 2], "MEDIUM": [200_000_000, 90, 5], "LARGE": [500_000_000, 180, 10]}
	for scale in prices:
		var command := {"type": "start_infrastructure_investment", "region_id": "R00", "scale": scale}
		var quote: Dictionary = engine.quote_infrastructure_investment(command)
		check(quote.available and [quote.cost_pln, quote.duration_days, quote.infrastructure_gain] == prices[scale], "quote " + scale)
		check(reader.get_investment_budget("PL") == 5_000_000_000 and reader.get_active_investment("R00").is_empty(), "quote is read only")
	var shared_scale_quotes := {"SMALL": [50_000_000, 30], "MEDIUM": [200_000_000, 90], "LARGE": [500_000_000, 180]}
	var effect_keys := {"TRANSPORT": "infrastructure_gain",
		"ECONOMIC_SITE": "employment_bonus_bps", "HOUSING": "housing_capacity_people"}
	var expected_effects := {"TRANSPORT": {"SMALL": 2, "MEDIUM": 5, "LARGE": 10},
		"ECONOMIC_SITE": {"SMALL": 25, "MEDIUM": 50, "LARGE": 100},
		"HOUSING": {"SMALL": 500, "MEDIUM": 2_000, "LARGE": 5_000}}
	for project_type_id in ["TRANSPORT", "ECONOMIC_SITE", "HOUSING"]:
		for scale_id in shared_scale_quotes:
			var typed_quote: Dictionary = engine.quote_infrastructure_investment({
				"type": "start_infrastructure_investment", "region_id": "R00",
				"investment_type_id": project_type_id, "scale": scale_id})
			var expected_price: Array = shared_scale_quotes[scale_id]
			var shared_price_matches: bool = typed_quote.get("investment_type_id", "") == project_type_id \
				and [typed_quote.get("cost_pln"), typed_quote.get("duration_days")] == expected_price
			if project_type_id == "HOUSING":
				check(shared_price_matches and not typed_quote.get("available", false)
					and typed_quote.get("reason") == "housing_capacity_unknown",
					"housing uses the shared %s quote and refuses unknown capacity" % scale_id)
			else:
				check(shared_price_matches and typed_quote.get("available", false)
					and typed_quote.get(effect_keys[project_type_id]) == expected_effects[project_type_id][scale_id],
					"project type applies its catalog effect with the shared %s quote (%s)" % [scale_id, project_type_id])
	var type_engine = make_known_housing_engine()
	var economic_order: Dictionary = type_engine.execute_command({
		"type": "start_infrastructure_investment", "region_id": "R01",
		"investment_type_id": "ECONOMIC_SITE", "scale": "SMALL"})
	var housing_order: Dictionary = type_engine.execute_command({
		"type": "start_infrastructure_investment", "region_id": "R02",
		"investment_type_id": "HOUSING", "scale": "SMALL"})
	check(economic_order.get("success", false) and housing_order.get("success", false)
		and type_engine.get_investment_budget("PL") == 4_900_000_000
		and type_engine.get_active_investment("R01").employment_bonus_bps == 25
		and type_engine.get_active_investment("R02").housing_capacity_people == 500,
		"economic and housing projects reserve their own regions and charge their shared costs")
	var unknown_type_quote: Dictionary = engine.quote_infrastructure_investment({
		"type": "start_infrastructure_investment", "region_id": "R00",
		"investment_type_id": "UNKNOWN", "scale": "SMALL"})
	check(not unknown_type_quote.get("available", false)
		and unknown_type_quote.get("reason", "") == "unknown_project_type"
		and reader.get_investment_budget("PL") == 5_000_000_000,
		"unknown project types are rejected without changing funds")
	var bad := {"type": "start_infrastructure_investment", "region_id": "R00", "scale": "SMALL", "cost_pln": 1}
	check(not engine.execute_command(bad).success and reader.get_investment_budget("PL") == 5_000_000_000, "extra field rejected atomically")
	var command := {"type": "start_infrastructure_investment", "region_id": "R00", "scale": "SMALL"}
	check(engine.execute_command(command).success, "start")
	check(reader.get_investment_budget("PL") == 4_950_000_000, "cost charged once")
	check(not engine.execute_command(command).success and reader.get_investment_budget("PL") == 4_950_000_000, "duplicate rejected")
	var cancellation_engine = fixture.make_engine()
	var cancellation_reader = cancellation_engine.get_reader()
	var medium_command := {"type": "start_infrastructure_investment", "region_id": "R00", "scale": "MEDIUM"}
	check(cancellation_engine.execute_command(medium_command).success, "cancellation fixture starts a medium investment")
	var cancellation_order: Dictionary = cancellation_reader.get_active_investment("R00")
	var cancellation_command := {"type": "cancel_infrastructure_investment", "order_id": cancellation_order.order_id}
	for invalid_cancel: Dictionary in [
		{"type": "cancel_infrastructure_investment", "order_id": ""},
		{"type": "cancel_infrastructure_investment", "order_id": "investment-99999999"},
		{"type": "cancel_infrastructure_investment", "order_id": cancellation_order.order_id, "extra": true},
		{"type": "cancel_infrastructure_investment", "order_id": 1},
	]:
		var invalid_quote: Dictionary = cancellation_engine.quote_investment_cancellation(invalid_cancel)
		check(not invalid_quote.available and not cancellation_engine.execute_command(invalid_cancel).success
			and cancellation_reader.get_active_investment("R00").order_id == cancellation_order.order_id
			and cancellation_reader.get_investment_budget("PL") == 4_800_000_000
			and cancellation_engine.get_investment_cancellation_reports().is_empty(),
			"malformed and inactive cancellation IDs leave campaign state untouched")
	for _day in 45:
		cancellation_engine.step()
	var budget_before_cancel: int = cancellation_reader.get_investment_budget("PL")
	var finance_before_cancel: Dictionary = cancellation_reader.get_current_month_finances("PL")
	var order_before_cancel: Dictionary = cancellation_reader.get_active_investment("R00")
	var cancellation_quote: Dictionary = cancellation_engine.quote_investment_cancellation(cancellation_command)
	check(cancellation_quote.available and cancellation_quote.cost_pln == 200_000_000
		and cancellation_quote.completed_days == 45 and cancellation_quote.remaining_days == 45
		and cancellation_quote.refund_pln == 80_000_000 and cancellation_quote.net_cost_pln == 120_000_000,
		"midpoint cancellation quote applies one 80 percent recovery calculation: %s" % cancellation_quote)
	check(cancellation_reader.get_investment_budget("PL") == budget_before_cancel
		and cancellation_reader.get_active_investment("R00") == order_before_cancel
		and cancellation_reader.get_current_month_finances("PL") == finance_before_cancel,
		"cancellation quote is read only")
	var cancellation_events: Array[Dictionary] = []
	var cancellation_completion_events: Array[String] = []
	cancellation_engine.investment_cancelled.connect(func(order, report):
		cancellation_events.append({"order": order, "report": report}))
	cancellation_engine.investment_completed.connect(func(order): cancellation_completion_events.append(order.order_id))
	var cancellation_result: Dictionary = cancellation_engine.execute_command(cancellation_command)
	check(cancellation_result.success, "active investment cancels through the engine command: %s" % cancellation_result)
	var cancellation_finances: Dictionary = cancellation_reader.get_current_month_finances("PL")
	var cancellation_previous_finances: Dictionary = cancellation_reader.get_last_month_finances("PL")
	var cancellation_reports: Array[Dictionary] = cancellation_engine.get_investment_cancellation_reports()
	var expected_cancel_budget: int = budget_before_cancel + cancellation_quote.refund_pln
	check(cancellation_reader.get_investment_budget("PL") == expected_cancel_budget
		and cancellation_previous_finances.investment_expenses_pln == 200_000_000
		and cancellation_finances.investment_expenses_pln == 0
		and cancellation_finances.investment_refunds_pln == 80_000_000
		and cancellation_finances.net_change_pln == finance_before_cancel.net_change_pln + 80_000_000
		and cancellation_finances.closing_balance_pln == expected_cancel_budget,
		"refund is a separate current-period ledger entry while the paid cost stays in its original month")
	check(cancellation_reader.get_active_investment("R00").is_empty()
		and cancellation_reader.get_region_state("R00").active_order_ids.is_empty()
		and cancellation_reader.get_infrastructure_index("R00") == 25,
		"cancellation releases the region without applying the completion effect")
	check(cancellation_reports.size() == 1 and cancellation_reports[0].order_id == cancellation_order.order_id
		and cancellation_reports[0].cancellation_date == "2025-02-15"
		and cancellation_reports[0].cost_pln == 200_000_000
		and cancellation_reports[0].refund_pln == 80_000_000
		and cancellation_events.size() == 1 and cancellation_completion_events.is_empty(),
		"cancellation records one dated report and does not emit a completion event")
	var cancelled_save: Dictionary = cancellation_engine.export_save_state()
	var cancelled_restore = fixture.make_engine()
	check(cancelled_restore.restore_save_state(cancelled_save) == OK
		and cancelled_restore.get_active_investment("R00").is_empty()
		and cancelled_restore.get_investment_budget("PL") == 4_880_000_000
		and cancelled_restore.get_investment_cancellation_reports() == cancellation_reports,
		"cancelled investment and its single refund survive save and load")
	var old_cancellation_save: Dictionary = cancelled_save.duplicate(true)
	for old_report in old_cancellation_save.investment_cancellation_reports:
		old_report.erase("investment_type_id")
	var old_cancellation_restore = fixture.make_engine()
	check(old_cancellation_restore.restore_save_state(old_cancellation_save) == OK
		and old_cancellation_restore.get_investment_cancellation_reports()[0].investment_type_id == "TRANSPORT"
		and old_cancellation_restore.get_investment_budget("PL") == 4_880_000_000,
		"cancellation reports without a project type preserve their refund and migrate to TRANSPORT")
	var balance_after_restore: int = cancelled_restore.get_investment_budget("PL")
	check(not cancelled_restore.execute_command(cancellation_command).success
		and cancelled_restore.get_investment_budget("PL") == balance_after_restore
		and cancelled_restore.get_investment_cancellation_reports().size() == 1,
		"a repeated cancellation after load cannot refund twice")
	check(cancelled_restore.execute_command(command).success,
		"a cancelled project frees the region for a new investment")
	var start_day_engine = fixture.make_engine()
	check(start_day_engine.execute_command(command).success, "start-day cancellation fixture starts")
	var start_day_order: Dictionary = start_day_engine.get_active_investment("R00")
	var start_day_quote: Dictionary = start_day_engine.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment", "order_id": start_day_order.order_id})
	check(start_day_quote.refund_pln == 40_000_000 and start_day_quote.net_cost_pln == 10_000_000,
		"cancellation on the start day returns 80 percent of the unused cost")
	var paused_clock := Clock.new()
	paused_clock.configure(start_day_engine)
	var start_day_date: String = start_day_engine.get_current_date()
	check(paused_clock.is_paused() and start_day_engine.execute_command({
		"type": "cancel_infrastructure_investment", "order_id": start_day_order.order_id}).success
		and start_day_engine.get_current_date() == start_day_date,
		"cancellation works while paused without advancing time")
	var last_day_engine = fixture.make_engine()
	check(last_day_engine.execute_command(command).success, "last-day cancellation fixture starts")
	var last_day_order: Dictionary = last_day_engine.get_active_investment("R00")
	for _day in 29:
		last_day_engine.step()
	var last_day_quote: Dictionary = last_day_engine.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment", "order_id": last_day_order.order_id})
	check(last_day_quote.completed_days == 29 and last_day_quote.remaining_days == 1
		and last_day_quote.refund_pln == 1_333_333 and last_day_quote.net_cost_pln == 48_666_667,
		"cancellation before the final day rounds the exact partial refund down once")
	var complete_day_engine = fixture.make_engine()
	check(complete_day_engine.execute_command(command).success, "post-completion cancellation fixture starts")
	for _day in 30:
		complete_day_engine.step()
	var completed_order_id: String = "investment-00000001"
	var completed_cancel: Dictionary = complete_day_engine.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment", "order_id": completed_order_id})
	check(not completed_cancel.available and complete_day_engine.get_investment_cancellation_reports().is_empty()
		and complete_day_engine.get_current_month_finances("PL").investment_refunds_pln == 0,
		"completed investment cannot be cancelled or refunded")
	var boundary_engine = fixture.make_engine("2025-01-31")
	var boundary_state: RegionState = boundary_engine.get_reader().get_region_state("R00")
	check(boundary_engine._world.replace_region_state(RegionState.new("R00",
		boundary_state.territorial_control, 35, boundary_state.population,
		boundary_state.active_order_ids)) == OK,
		"month-boundary cancellation fixture includes nonzero infrastructure upkeep")
	check(boundary_engine.execute_command(command).success, "month-boundary cancellation fixture starts")
	var boundary_order: Dictionary = boundary_engine.get_active_investment("R00")
	var boundary_cancel: Dictionary = boundary_engine.execute_command({
		"type": "cancel_infrastructure_investment", "order_id": boundary_order.order_id})
	var boundary_step: Dictionary = boundary_engine.step()
	var boundary_finances: Dictionary = boundary_engine.get_last_month_finances("PL")
	check(boundary_cancel.success and boundary_step.success
		and boundary_finances.investment_refunds_pln == 40_000_000
		and boundary_finances.infrastructure_maintenance_due_pln == 10_000
		and boundary_finances.infrastructure_maintenance_paid_pln == 10_000
		and boundary_finances.infrastructure_maintenance_unpaid_pln == 0
		and boundary_finances.net_change_pln == -10_010_000
		and boundary_finances.opening_balance_pln + boundary_finances.net_change_pln
		== boundary_finances.closing_balance_pln
		and boundary_engine.get_last_month_summary().investment_refunds_pln == 40_000_000
		and boundary_engine.get_current_month_finances("PL").investment_refunds_pln == 0,
		"cancelled-investment refund and paid upkeep settle together in the closed month ledger (%s | %s)" % [
			boundary_step, boundary_finances])
	var permission_catalog := Catalog.new()
	permission_catalog.add_country(Country.new("PL", "Polska", "PL"))
	permission_catalog.add_country(Country.new("XX", "Państwo testowe", "XX"))
	for index in 16:
		var permission_region_id := "R%02d" % index
		permission_catalog.add_region(Region.new(permission_region_id, permission_region_id,
			"PL", "PL", 1, permission_region_id,
			Geometry.new("fixture", permission_region_id, "EPSG:2180", "2025-01-01")))
	var permission_engine := SimulationEngine.new()
	check(permission_engine.initialize(permission_catalog, {"scenario_id": "test", "country_id": "PL",
		"start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": 16}) == OK,
		"permission engine initializes with a second controller country")
	check(permission_engine.execute_command(command).success, "permission fixture starts an active project")
	var permission_order: Dictionary = permission_engine.get_active_investment("R00")
	var permission_state: RegionState = permission_engine._world.get_region_state("R00")
	check(permission_engine.apply_territorial_control_change({"region_id": "R00",
		"owner_country_id": "PL", "controller_country_id": "XX",
		"is_disputed": false, "reason_id": "test_occupation"}) == OK,
		"permission fixture removes the player's control")
	var permission_command := {"type": "cancel_infrastructure_investment", "order_id": permission_order.order_id}
	check(permission_engine.quote_investment_cancellation(permission_command).reason == "not_controlled"
		and not permission_engine.execute_command(permission_command).success
		and not permission_engine.get_active_investment("R00").is_empty()
		and permission_engine.get_investment_cancellation_reports().is_empty(),
		"unauthorized cancellation is rejected without changing the order")
	check(permission_state.active_order_ids.has(permission_order.order_id), "permission check preserves reservation")
	check(SimulationEngine.calculate_cancellation_refund(
		InvestmentConfig.MAX_CONTRACT_COST_PLN, 45, 90) == 2_000_000_000
		and SimulationEngine.calculate_cancellation_refund(
			9_223_372_036_854_775_807, 45, 90) == -1,
		"refund arithmetic handles the maximum contract cost and rejects overflow-sized inputs")
	var copy: Dictionary = reader.get_active_investment("R00")
	copy.completed_days = 100
	check(reader.get_active_investment("R00").completed_days == 0, "reader copy")
	var other := {"type": "start_infrastructure_investment", "region_id": "R01", "scale": "SMALL"}
	check(engine.execute_command(other).success, "parallel order")
	var paired_ledger: Dictionary = reader.get_current_month_finances("PL")
	check(paired_ledger.investment_expenses_pln == 100_000_000 and paired_ledger.net_change_pln == -100_000_000
		and paired_ledger.closing_balance_pln == 4_900_000_000, "two same-day orders deduct both costs immediately")
	var reference_engine: SimulationEngine = fixture.make_engine()
	reference_engine._budget = 5_052_000_000
	reference_engine._month_finances.investment_income_pln = 102_000_000
	reference_engine._month_finances.investment_expenses_pln = 50_000_000
	reference_engine._month_finances.tax_revenue_pln = 10_200_000_000
	reference_engine._month_finances.net_change_pln = 52_000_000
	reference_engine._month_finances.closing_balance_pln = 5_052_000_000
	check(reference_engine.execute_command(command).success and reference_engine.execute_command(other).success, "reference two orders")
	var reference_ledger: Dictionary = reference_engine.get_current_month_finances("PL")
	check(reference_ledger.net_change_pln == -48_000_000 and reference_ledger.closing_balance_pln == 4_952_000_000
		and reference_engine.get_investment_budget("PL") == 4_952_000_000
		and reference_ledger.tax_revenue_pln == 10_200_000_000,
		"reference ledger reconciles without adding total tax a second time")
	var events: Array[String] = []
	engine.investment_completed.connect(func(order): events.append(order.region_id))
	var original_control = reader.get_region_state("R00").territorial_control
	var original_population = reader.get_region_state("R00").population
	for i in 29:
		engine.step()
	check(reader.get_infrastructure_index("R00") == 25 and reader.get_active_investment("R00").completed_days == 29, "no early effect")
	engine.step()
	check(reader.get_infrastructure_index("R00") == 27 and reader.get_infrastructure_index("R01") == 27, "simultaneous completion")
	var reports: Array[Dictionary] = engine.get_investment_completion_reports()
	check(reports.size() == 2 and reports[0].region_id == "R00" and reports[1].region_id == "R01", "one immutable report for each same-day completion")
	check(reports[0].cost_pln == 50_000_000 and reports[0].start_date == "2025-01-01"
		and reports[0].completion_date == "2025-01-31", "report carries charged cost and actual dates")
	check(reports[0].infrastructure_before == 25 and reports[0].infrastructure_after == 27
		and reports[0].population_people == null and reports[0].economy_before.is_empty(), "unknown population is preserved as unknown")
	var detached_report: Array[Dictionary] = engine.get_investment_completion_reports()
	detached_report[0].infrastructure_before = 999
	check(engine.get_investment_completion_reports()[0].infrastructure_before == 25, "report history returns immutable copies")
	var latest_fixture = fixture.make_engine()
	var latest_reader = latest_fixture.get_reader()
	for completion in 2:
		check(latest_fixture.execute_command(command).success, "sequential regional order %d starts" % completion)
		for day in 30:
			latest_fixture.step()
	var latest_history: Array[Dictionary] = latest_fixture.get_investment_completion_reports()
	var latest_region_report: Dictionary = latest_reader.get_latest_investment_completion_report("R00")
	check(latest_history.size() == 2 and latest_region_report.report_id == latest_history.back().report_id
		and latest_region_report.completion_date == "2025-03-02",
		"read-only region query selects the latest report from its history")
	check(latest_reader.get_latest_investment_completion_report("R01").is_empty()
		and latest_reader.get_latest_investment_completion_report("").is_empty(),
		"latest report query isolates regions and handles empty IDs")
	latest_region_report.infrastructure_before = 999
	check(latest_reader.get_latest_investment_completion_report("R00").infrastructure_before == 27,
		"latest report query returns a detached copy")
	var report_save: Dictionary = engine.export_save_state()
	var report_restore = fixture.make_engine()
	check(report_restore.restore_save_state(report_save) == OK and report_restore.get_investment_completion_reports() == reports, "completed reports survive save and load")
	var old_completion_save: Dictionary = report_save.duplicate(true)
	for old_report in old_completion_save.investment_completion_reports:
		for key in ["investment_type_id", "employment_bonus_before_bps",
				"employment_bonus_after_bps", "housing_capacity_before_people",
				"housing_capacity_after_people", "attractiveness_before", "attractiveness_after",
				"maintenance_schema_version", "maintenance_cost_before_pln",
				"maintenance_cost_after_pln"]:
			old_report.erase(key)
	var old_completion_restore = fixture.make_engine()
	check(old_completion_restore.restore_save_state(old_completion_save) == OK
		and old_completion_restore.get_investment_completion_reports()[0].investment_type_id == "TRANSPORT"
		and old_completion_restore.get_investment_completion_reports()[0].employment_bonus_before_bps == 0
		and old_completion_restore.get_investment_completion_reports()[0].employment_bonus_after_bps == 0,
		"M2.3 completion reports without project type or effect fields restore as transport with zero bonus")
	var legacy_save: Dictionary = report_save.duplicate(true)
	legacy_save.erase("investment_completion_reports")
	var legacy_restore = fixture.make_engine()
	check(legacy_restore.restore_save_state(legacy_save) == OK and legacy_restore.get_investment_completion_reports().is_empty(), "legacy save without report history remains compatible")
	var invalid_report_save: Dictionary = report_save.duplicate(true)
	invalid_report_save.investment_completion_reports[0].cost_pln = -1
	check(engine.validate_save_state(invalid_report_save) != OK, "invalid historical report rejected")
	var mid_build = fixture.make_engine()
	check(mid_build.execute_command(command).success, "mid-build save fixture starts")
	for i in 12:
		mid_build.step()
	var mid_build_save: Dictionary = mid_build.export_save_state()
	var mid_build_restore = fixture.make_engine()
	check(mid_build_restore.restore_save_state(mid_build_save) == OK
		and mid_build_restore.get_active_investment("R00").completed_days == 12, "mid-build save restores exact progress")
	var invalid_restore_target = fixture.make_engine()
	check(invalid_restore_target.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R01", "scale": "SMALL"}).success,
		"invalid saved contract fixture has existing campaign state")
	var preserved_invalid_target_budget: int = invalid_restore_target.get_investment_budget("PL")
	var preserved_invalid_target_order: Dictionary = invalid_restore_target.get_active_investment("R01")
	for changed_gain in [10, 100]:
		var invalid_gain_save: Dictionary = mid_build_save.duplicate(true)
		invalid_gain_save.orders[0].infrastructure_gain = changed_gain
		check(invalid_restore_target.restore_save_state(invalid_gain_save) != OK
			and invalid_restore_target.get_investment_budget("PL") == preserved_invalid_target_budget
			and invalid_restore_target.get_active_investment("R01") == preserved_invalid_target_order
			and invalid_restore_target.get_active_investment("R00").is_empty(),
			"SMALL save with modified +%d effect is rejected atomically" % changed_gain)
	var over_maximum_save: Dictionary = mid_build_save.duplicate(true)
	for saved_region in over_maximum_save.regions:
		if saved_region.region_id == "R00":
			saved_region.infrastructure_index = 99
	check(invalid_restore_target.restore_save_state(over_maximum_save) != OK
		and invalid_restore_target.get_investment_budget("PL") == preserved_invalid_target_budget
		and invalid_restore_target.get_active_investment("R01") == preserved_invalid_target_order,
		"saved active project that would exceed infrastructure 100 is rejected atomically")
	var over_cost_save: Dictionary = mid_build_save.duplicate(true)
	over_cost_save.orders[0].cost_pln = InvestmentConfig.MAX_CONTRACT_COST_PLN + 1
	check(invalid_restore_target.restore_save_state(over_cost_save) != OK
		and invalid_restore_target.get_investment_budget("PL") == preserved_invalid_target_budget
		and invalid_restore_target.get_active_investment("R01") == preserved_invalid_target_order,
		"saved contract above the shared cost ceiling is rejected atomically")
	var mid_build_budget: int = mid_build_restore.get_investment_budget("PL")
	for i in 18:
		mid_build_restore.step()
	check(mid_build_restore.get_investment_completion_reports().size() == 1
		and mid_build_restore.get_investment_budget("PL") == mid_build_budget
		and mid_build_restore.get_reader().get_infrastructure_index("R00") == 27,
		"mid-build restore completes once without charging again")
	var legacy_mid_build = fixture.make_engine()
	check(legacy_mid_build.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R00", "scale": "MEDIUM"}).success,
		"legacy midpoint fixture starts a medium transport order")
	for _day in 45:
		legacy_mid_build.step()
	var legacy_mid_state: Dictionary = legacy_mid_build.export_save_state()
	legacy_mid_state.orders[0].erase("investment_type_id")
	var legacy_mid_restore = fixture.make_engine()
	check(legacy_mid_restore.restore_save_state(legacy_mid_state) == OK
		and legacy_mid_restore.get_current_date() == "2025-02-15"
		and legacy_mid_restore.get_investment_budget("PL") == 4_800_000_000
		and legacy_mid_restore.get_active_investment("R00").investment_type_id == "TRANSPORT"
		and legacy_mid_restore.get_active_investment("R00").completed_days == 45,
		"mid-period legacy orders restore their paid cost, date and progress as TRANSPORT")
	var legacy_mid_order_id: String = legacy_mid_restore.get_active_investment("R00").order_id
	var legacy_mid_cancel_quote: Dictionary = legacy_mid_restore.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment", "order_id": legacy_mid_order_id})
	check(legacy_mid_cancel_quote.available and legacy_mid_cancel_quote.refund_pln == 80_000_000,
		"legacy midpoint order keeps the original cancellation refund")
	check(legacy_mid_restore.execute_command({"type": "cancel_infrastructure_investment",
		"order_id": legacy_mid_order_id}).success
		and legacy_mid_restore.get_investment_cancellation_reports()[0].investment_type_id == "TRANSPORT"
		and legacy_mid_restore.get_investment_budget("PL") == 4_880_000_000,
		"legacy midpoint cancellation emits one typed report and applies one refund")
	var invalid_type_save: Dictionary = legacy_mid_state.duplicate(true)
	invalid_type_save.orders[0]["investment_type_id"] = "UNKNOWN"
	var invalid_type_restore = fixture.make_engine()
	var invalid_type_budget: int = invalid_type_restore.get_investment_budget("PL")
	check(invalid_type_restore.restore_save_state(invalid_type_save) != OK
		and invalid_type_restore.get_investment_budget("PL") == invalid_type_budget
		and invalid_type_restore.get_active_investment("R00").is_empty(),
		"unknown saved project types are rejected atomically")
	var variant_contract_engine = fixture.make_engine("2025-01-01", {
		"MEDIUM": {"cost_pln": 120_000_000, "duration_days": 95}})
	var variant_command := {"type": "start_infrastructure_investment", "region_id": "R00",
		"investment_type_id": "TRANSPORT", "scale": "MEDIUM"}
	check(variant_contract_engine.execute_command(variant_command).success
		and variant_contract_engine.get_investment_budget("PL") == 4_880_000_000,
		"test balance parameters create a frozen medium contract")
	for _day in 47:
		variant_contract_engine.step()
	var variant_contract_save: Dictionary = variant_contract_engine.export_save_state()
	var variant_contract_restore = fixture.make_engine()
	check(variant_contract_restore.restore_save_state(variant_contract_save) == OK
		and variant_contract_restore.get_active_investment("R00").cost_pln == 120_000_000
		and variant_contract_restore.get_active_investment("R00").duration_days == 95
		and variant_contract_restore.get_active_investment("R00").completed_days == 47
		and variant_contract_restore.get_investment_budget("PL") == 4_880_000_000,
		"a changed test catalog cannot reprice or reset an active contract")
	var variant_cancel_quote: Dictionary = variant_contract_restore.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment",
		"order_id": variant_contract_restore.get_active_investment("R00").order_id})
	check(variant_cancel_quote.available and variant_cancel_quote.refund_pln == 48_505_263,
		"changed test parameters keep the original proportional refund calculation")
	var max_cost_engine = fixture.make_engine("2025-01-01", {"SMALL": {
		"cost_pln": InvestmentConfig.MAX_CONTRACT_COST_PLN, "duration_days": 366}})
	var max_cost_quote: Dictionary = max_cost_engine.quote_infrastructure_investment({
		"type": "start_infrastructure_investment", "region_id": "R00", "scale": "SMALL"})
	check(max_cost_quote.available and max_cost_quote.cost_pln == InvestmentConfig.MAX_CONTRACT_COST_PLN
		and max_cost_engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": "R00", "scale": "SMALL"}).success
		and max_cost_engine.get_investment_budget("PL") == 0,
		"quote and order creation accept the inclusive experimental cost ceiling")
	var max_cost_save: Dictionary = max_cost_engine.export_save_state()
	var max_cost_restore = fixture.make_engine()
	check(max_cost_restore.restore_save_state(max_cost_save) == OK
		and max_cost_restore.get_active_investment("R00").cost_pln == InvestmentConfig.MAX_CONTRACT_COST_PLN
		and max_cost_restore.get_active_investment("R00").duration_days == 366,
		"saved contract preserves maximum experimental cost and duration")
	var max_cost_order_id: String = max_cost_restore.get_active_investment("R00").order_id
	var max_cost_cancel_quote: Dictionary = max_cost_restore.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment", "order_id": max_cost_order_id})
	check(max_cost_cancel_quote.available and max_cost_cancel_quote.refund_pln == 4_000_000_000
		and max_cost_restore.execute_command({"type": "cancel_infrastructure_investment",
			"order_id": max_cost_order_id}).success,
		"maximum-cost experimental contract can be cancelled with a bounded refund")
	var max_cost_cancel_report: Dictionary = max_cost_restore.get_investment_cancellation_reports()[0]
	check(InvestmentCancellationReport.is_valid(max_cost_cancel_report)
		and max_cost_cancel_report.cost_pln == InvestmentConfig.MAX_CONTRACT_COST_PLN
		and max_cost_cancel_report.refund_pln == 4_000_000_000,
		"cancellation report accepts the same inclusive cost ceiling")
	var over_cost_report: Dictionary = max_cost_restore.export_save_state()
	over_cost_report.investment_cancellation_reports[0].cost_pln = \
		InvestmentConfig.MAX_CONTRACT_COST_PLN + 1
	over_cost_report.investment_cancellation_reports[0].refund_pln = 4_000_000_000
	over_cost_report.investment_cancellation_reports[0].net_cost_pln = 1_000_000_001
	check(max_cost_restore.validate_save_state(over_cost_report) != OK,
		"saved cancellation report above the cost ceiling is rejected")
	check(events == ["R00", "R01"], "deterministic completion event ordering")
	check(reader.get_region_state("R00").territorial_control == original_control and reader.get_region_state("R00").population == original_population, "completion preserves control and population")
	check(reader.get_active_investment("R00").is_empty() and reader.get_region_state("R00").active_order_ids.is_empty(), "active IDs cleared")
	engine.step()
	var completed_day_finances: Dictionary = reader.get_last_month_finances("PL")
	check(reader.get_infrastructure_index("R00") == 27
		and reader.get_investment_budget("PL") == 4_899_996_000
		and completed_day_finances.infrastructure_maintenance_due_pln == 4_000
		and completed_day_finances.infrastructure_maintenance_paid_pln == 4_000,
		"completion applies infrastructure once and charges upkeep starting the next day (budget=%d, due=%d, paid=%d)" % [
			reader.get_investment_budget("PL"), completed_day_finances.infrastructure_maintenance_due_pln,
			completed_day_finances.infrastructure_maintenance_paid_pln])
	for invalid in [
		{"type": "start_infrastructure_investment", "region_id": "missing", "scale": "SMALL"},
		{"type": "start_infrastructure_investment", "region_id": "R02", "scale": "INVALID"},
		{"type": "start_infrastructure_investment", "region_id": 42, "scale": "SMALL"},
		{"type": "start_infrastructure_investment", "region_id": "R02", "scale": 1},
		{"type": "start_infrastructure_investment", "region_id": "R02"}]:
		var before: int = reader.get_investment_budget("PL")
		var step: int = engine.get_step_index()
		check(not engine.execute_command(invalid).success and reader.get_investment_budget("PL") == before and engine.get_step_index() == step, "invalid command is atomic")
	var near_limit = fixture.make_engine("9999-12-10")
	check(near_limit.quote_infrastructure_investment(command).reason == "date_out_of_range", "end date limit")
	var atomic = fixture.make_engine("2024-12-02")
	check(atomic.execute_command(command).success and atomic.execute_command(other).success, "atomic fixture orders")
	for i in 29:
		atomic.step()
	var second = atomic._world.get_region_state("R01")
	check(atomic._world.replace_region_state(RegionState.new("R01", second.territorial_control, 99, second.population, second.active_order_ids)) == OK, "atomic fixture modifies second region")
	var before_atomic := [atomic.get_current_date(), atomic.get_step_index(), atomic.get_investment_budget("PL"),
		atomic.get_last_month_summary(), atomic._days_in_period, atomic.get_active_investments("PL"),
		atomic.get_reader().get_region_state("R00"), atomic.get_reader().get_region_state("R01")]
	var emitted: Array[String] = []
	atomic.investment_progressed.connect(func(_value): emitted.append("progress"))
	atomic.investment_completed.connect(func(_value): emitted.append("complete"))
	atomic.regions_changed.connect(func(_value): emitted.append("region"))
	atomic.date_changed.connect(func(_value): emitted.append("date"))
	atomic.month_closed.connect(func(_value): emitted.append("month"))
	atomic.year_closed.connect(func(_value): emitted.append("year"))
	var failed_step: Dictionary = atomic.step()
	check(not failed_step.success and failed_step.error == ERR_INVALID_DATA and failed_step.changed_region_ids.is_empty(), "invalid completion rejects step")
	check(before_atomic == [atomic.get_current_date(), atomic.get_step_index(), atomic.get_investment_budget("PL"),
		atomic.get_last_month_summary(), atomic._days_in_period, atomic.get_active_investments("PL"),
		atomic.get_reader().get_region_state("R00"), atomic.get_reader().get_region_state("R01")], "failed completion preserves entire world and summary")
	check(atomic.get_active_investment("R00").completed_days == 29 and atomic.get_active_investment("R01").completed_days == 29 and emitted.is_empty(), "failure preserves progress and emits no success events")
	var released = fixture.make_engine()
	check(released.execute_command(command).success, "reader lifetime order")
	var surviving_reader = released.get_reader()
	var weak: WeakRef = weakref(released)
	released = null
	check(weak.get_ref() == null, "investment engine can be released")
	check(surviving_reader.get_investment_budget("PL") == null and surviving_reader.get_active_investment("R00").is_empty() and surviving_reader.get_active_investments("PL").is_empty(), "reader handles released investment engine")
	check(surviving_reader.get_infrastructure_index("R00") == 25, "reader retains region after engine release")
	var year_end = fixture.make_engine("2024-12-02")
	check(year_end.execute_command(command).success, "year-end order")
	var closing_events: Array[String] = []
	year_end.investment_completed.connect(func(_value): closing_events.append("completed"))
	year_end.date_changed.connect(func(_value): closing_events.append("date"))
	year_end.month_closed.connect(func(_value): closing_events.append("month"))
	year_end.year_closed.connect(func(_value): closing_events.append("year"))
	for i in 29:
		year_end.step()
	closing_events.clear()
	check(year_end.step().success and year_end.get_current_date() == "2025-01-01", "investment completes at year boundary")
	check(closing_events == ["completed", "date", "month", "year"] and year_end.get_last_month_summary().days == 30, "effects precede period events")
	var report_fixture := SimulationTests.new()
	var reference_catalog = report_fixture.make_catalog(16)
	var reference_config: Dictionary = report_fixture.config(16)
	reference_config.economy = EconomyConfig.defaults()
	var reference := SimulationEngine.new()
	check(reference.initialize(reference_catalog, reference_config) == OK, "reference economy fixture")
	var reference_state: RegionState = reference._world.get_region_state("R0000")
	var known_population := PopulationState.new(100_000, 45_000, 0, true)
	reference._world.replace_region_state(RegionState.new("R0000", reference_state.territorial_control, 25,
		known_population, reference_state.active_order_ids))
	check(reference.execute_command({"type": "start_infrastructure_investment", "region_id": "R0000", "scale": "SMALL"}).success, "reference investment start")
	for i in 29:
		reference.step()
	var completion_budget: int = reference.get_investment_budget("PL")
	var expected_completion_day_income: int = reference.get_country_economy("PL").daily_investment_contribution_pln
	reference.step()
	var reference_report: Dictionary = reference.get_investment_completion_reports()[0]
	check(reference_report.economy_before.daily_production_pln == 9_000_000
		and reference_report.economy_after.daily_production_pln == 9_090_000
		and reference_report.economy_after.daily_tax_revenue_pln - reference_report.economy_before.daily_tax_revenue_pln == 9_000
		and reference_report.economy_after.daily_investment_contribution_pln - reference_report.economy_before.daily_investment_contribution_pln == 90,
		"reference report matches model production, taxes and investment contribution")
	check(reference.get_investment_budget("PL") - completion_budget == expected_completion_day_income,
		"report creation adds no investment-budget accrual to the normal daily settlement")
	var changed_population_engine := SimulationEngine.new()
	var changed_population_catalog = report_fixture.make_catalog(16)
	check(changed_population_engine.initialize(changed_population_catalog, reference_config) == OK, "changed-population fixture")
	check(changed_population_engine.execute_command({"type": "start_infrastructure_investment", "region_id": "R0000", "scale": "SMALL"}).success, "changed-population order")
	for i in 5:
		changed_population_engine.step()
	var changed_state: RegionState = changed_population_engine._world.get_region_state("R0000")
	var changed_pop := PopulationState.new(110_000, 49_500, 0, true)
	changed_population_engine._world.replace_region_state(RegionState.new("R0000", changed_state.territorial_control,
		changed_state.infrastructure_index, changed_pop, changed_state.active_order_ids))
	for i in 25:
		changed_population_engine.step()
	var changed_report: Dictionary = changed_population_engine.get_investment_completion_reports()[0]
	check(changed_report.population_people == 110_000
		and changed_report.economy_before.population_people == changed_report.economy_after.population_people,
		"completion report uses current population and holds it fixed across the comparison")
	var migration_catalog := Catalog.new()
	migration_catalog.add_country(Country.new("PL", "Polska", "PL"))
	for i in 16:
		var id := "R%02d" % i
		migration_catalog.add_region(Region.new(id, id, "PL", "PL", 1, id,
			Geometry.new("fixture", id, "EPSG:2180", "2025-01-01")))
		if i == 0:
			migration_catalog.add_population_snapshot(PopulationSnapshot.new(id, 1_000_000, "fixture", "2024-12-31", true))
		elif i == 1:
			migration_catalog.add_population_snapshot(PopulationSnapshot.new(id, 500_000, "fixture", "2024-12-31", true))
	var migration_engine := SimulationEngine.new()
	var migration_config: Dictionary = report_fixture.config(16)
	migration_config.start_date = "2025-01-02"
	migration_config.migration = {"config_version": 2, "initial_housing_reserve_bps": 200,
		"max_monthly_outflow_bps": 10, "minimum_attractiveness_difference": 1,
		"migration_bps_per_attractiveness_point": 1,
		"spontaneous_min_bps": 0, "spontaneous_max_bps": 0}
	migration_config.infrastructure_overrides = {"R01": 30}
	check(migration_engine.initialize(migration_catalog, migration_config) == OK, "month-boundary report fixture")
	check(migration_engine.execute_command({"type": "start_infrastructure_investment", "region_id": "R00", "scale": "SMALL"}).success,
		"month-boundary project starts")
	for i in 30:
		migration_engine.step()
	var migration_report: Dictionary = migration_engine.get_investment_completion_reports()[0]
	check(migration_engine.get_current_date() == "2025-02-01"
		and migration_engine.get_reader().get_region_population("R00") == 999_900
		and migration_report.population_people == 1_000_000
		and migration_report.economy_before.population_people == migration_report.economy_after.population_people,
		"completion-day migration is excluded from the fixed-population project comparison")
	reference.step()
	check(reference.get_investment_completion_reports()[0] == reference_report,
		"historical report stays fixed on following days")
	var expensive = fixture.make_engine()
	for i in 10:
		var large := {"type": "start_infrastructure_investment", "region_id": "R%02d" % i, "scale": "LARGE"}
		check(expensive.execute_command(large).success, "purchase large %d" % i)
	check(expensive.get_investment_budget("PL") == 0, "purchase with exact budget")
	check(expensive.quote_infrastructure_investment({"type": "start_infrastructure_investment", "region_id": "R10", "scale": "SMALL"}).reason == "insufficient_funds", "insufficient funds")
	var maximum = fixture.make_engine()
	var old = maximum._world.get_region_state("R00")
	maximum._world.replace_region_state(RegionState.new("R00", old.territorial_control, 98, old.population))
	check(maximum.execute_command(command).success, "exactly 100 accepted")
	var maximum_save: Dictionary = maximum.export_save_state()
	var maximum_restore = fixture.make_engine()
	check(maximum_restore.restore_save_state(maximum_save) == OK
		and maximum_restore.get_active_investment("R00").infrastructure_gain == 2,
		"saved project that reaches exactly infrastructure 100 restores")
	maximum = maximum_restore
	for i in 30:
		maximum.step()
	check(maximum.get_reader().get_infrastructure_index("R00") == 100, "infrastructure reaches 100")
	check(maximum.quote_infrastructure_investment(command).reason == "infrastructure_maximum", "maximum rejected")
	old = maximum._world.get_region_state("R01")
	maximum._world.replace_region_state(RegionState.new("R01", old.territorial_control, 99, old.population))
	check(maximum.quote_infrastructure_investment(other).reason == "effect_exceeds_maximum", "overflow rejected")
	var report_atomic = fixture.make_engine()
	check(report_atomic.execute_command(command).success, "report atomicity history order starts")
	for i in 30:
		report_atomic.step()
	var prior_history: Array[Dictionary] = report_atomic.get_investment_completion_reports()
	check(prior_history.size() == 1, "report atomicity fixture has prior history")
	var next_region = report_atomic._world.get_region_state("R01")
	check(report_atomic.execute_command(other).success, "report atomicity completion order starts")
	for i in 29:
		report_atomic.step()
	next_region = report_atomic._world.get_region_state("R01")
	check(report_atomic._world.replace_region_state(RegionState.new("R01",
		next_region.territorial_control, 99, next_region.population,
		next_region.active_order_ids)) == OK, "invalid completion fixture preserves its active order")
	var atomic_date: String = report_atomic.get_current_date()
	var rejected_completion: Dictionary = report_atomic.step()
	check(not rejected_completion.success and rejected_completion.error == ERR_INVALID_DATA
		and report_atomic.get_current_date() == atomic_date
		and report_atomic.get_investment_completion_reports() == prior_history,
		"failed completion with existing history leaves reports and date unchanged")
	for speed in [1, 2, 3, 4, 5]:
		var timed = fixture.make_engine("2024-02-20")
		var clock := Clock.new()
		clock.configure(timed)
		check(timed.execute_command(command).success, "clock order")
		clock.advance(100.0)
		check(timed.get_active_investment("R00").completed_days == 0, "pause stops progress")
		clock.advance_one_day()
		clock.set_speed(speed)
		clock.set_paused(false)
		for i in 29:
			clock.advance(1.0 / float(clock.get_days_per_second()))
		check(timed.get_current_date() == "2024-03-21" and timed.get_reader().get_infrastructure_index("R00") == 27, "speed and leap day")
	var synthetic = SimulationTests.new()
	var catalog = synthetic.make_catalog(2)
	catalog.add_country(Country.new("XX", "Other", "XX"))
	catalog.add_region(Region.new("child", "County", "PL", "R0000", 2, "01", Geometry.new("fixture", "child", "EPSG:2180", "2025-01-01")))
	var controlled := SimulationEngine.new()
	check(controlled.initialize(catalog, synthetic.config(2)) == OK, "control fixture")
	var inactive := {"type": "start_infrastructure_investment", "region_id": "child", "scale": "SMALL"}
	check(controlled.quote_infrastructure_investment(inactive).reason == "inactive_region", "inactive ADM2 rejected")
	controlled.apply_territorial_control_change({"region_id": "R0000",
		"owner_country_id": "PL", "controller_country_id": "XX",
		"is_disputed": false, "reason_id": "test_occupation"})
	var foreign := {"type": "start_infrastructure_investment", "region_id": "R0000", "scale": "SMALL"}
	check(controlled.quote_infrastructure_investment(foreign).reason == "not_controlled", "uncontrolled region rejected")
	for count in [0, 16, 380]:
		var size := maxi(count, 16)
		var benchmark := SimulationEngine.new()
		check(benchmark.initialize(synthetic.make_catalog(size), synthetic.config(size)) == OK, "benchmark initialization")
		# Synthetic budget is intentionally enlarged only for this isolated benchmark.
		benchmark._budget = 50_000_000 * count
		for i in count:
			check(benchmark.execute_command({"type": "start_infrastructure_investment", "region_id": "R%04d" % i, "scale": "SMALL"}).success, "benchmark order")
		var started := Time.get_ticks_usec()
		for i in 20:
			benchmark.step()
		print("BENCH %d active investments, 20 in-progress days: %d us" % [count, Time.get_ticks_usec() - started])
	controlled = null
	catalog = null
	engine = null
	report_restore = null
	legacy_restore = null
	old_completion_restore = null
	old_cancellation_restore = null
	mid_build = null
	mid_build_restore = null
	legacy_mid_build = null
	legacy_mid_restore = null
	invalid_type_restore = null
	variant_contract_engine = null
	variant_contract_restore = null
	reference = null
	reference_catalog = null
	changed_population_engine = null
	changed_population_catalog = null
	migration_engine = null
	migration_catalog = null
	report_fixture.free()
	synthetic.free()
	fixture.free()
	print("Investment tests: %d failures" % failures)
	quit(1 if failures else 0)


func make_known_housing_engine() -> SimulationEngine:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	var housing_overrides := {}
	for index in 16:
		var region_id := "R%02d" % index
		catalog.add_region(Region.new(region_id, region_id, "PL", "PL", 1, region_id,
			Geometry.new("fixture", region_id, "EPSG:2180", "2025-01-01")))
		housing_overrides[region_id] = 1_000
	var engine := SimulationEngine.new()
	var error: Error = engine.initialize(catalog, {"scenario_id": "investment-test-housing",
		"country_id": "PL", "start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "housing_capacity_overrides": housing_overrides,
		"expected_region_count": 16})
	check(error == OK, "project-type fixture has explicit housing capacity")
	return engine
