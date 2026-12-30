extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const Report = preload("res://scripts/domain/world/monthly_country_report.gd")
const Service = preload("res://scripts/save/save_game_service.gd")
const Repository = preload("res://scripts/save/save_game_repository.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_test_first_close_and_migration()
	_test_zero_movement()
	_test_stable_ties()
	_test_legacy_midmonth_save()
	await _test_december_save_and_reload()
	await _test_cross_year_completion_save_and_reload()
	print("Monthly country report tests: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)


func _make_engine(start_date: String = "2025-01-01", max_outflow_bps: int = 1) -> SimulationEngine:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("T", "Państwo testowe", "T"))
	for row in [["A", 1_000_000], ["B", 500_000]]:
		var region_id: String = row[0]
		catalog.add_region(Region.new(region_id, region_id, "T", "T", 1, region_id,
			Geometry.new("monthly-report-fixture", region_id, "EPSG:2180", "2025-01-01")))
		catalog.add_population_snapshot(PopulationSnapshot.new(region_id, row[1],
			"monthly-report-fixture", "2024-12-31", true))
	var engine := SimulationEngine.new()
	var error: Error = engine.initialize(catalog, {
		"scenario_id": "monthly-report-fixture",
		"country_id": "T",
		"start_date": start_date,
		"admin_level": 1,
		"infrastructure_index": 25,
		"expected_region_count": 2,
		"infrastructure_overrides": {"A": 25, "B": 30},
		"migration": {"config_version": 2, "initial_housing_reserve_bps": 200,
			"max_monthly_outflow_bps": max_outflow_bps,
			"minimum_attractiveness_difference": 1,
			"migration_bps_per_attractiveness_point": 1,
			"spontaneous_min_bps": 0, "spontaneous_max_bps": 0},
	})
	if error != OK:
		printerr("Monthly report fixture failed to initialize: ", error)
		return null
	return engine


func _close_month(engine: SimulationEngine) -> Dictionary:
	if engine == null:
		_check(false, "month-close engine fixture exists")
		return {"success": false}
	for _day in 32:
		var result: Dictionary = engine.step()
		if not result.success or result.month_closed:
			return result
	return {"success": false}


func _test_first_close_and_migration() -> void:
	var engine := _make_engine()
	if engine == null:
		return
	_check(engine.get_reader().get_last_month_summary().is_empty(),
		"first period has no report before month close")
	var close := _close_month(engine)
	var summary: Dictionary = engine.get_reader().get_last_month_summary()
	_check(close.success and close.month_closed and summary.get("country_id") == "T",
		"month close creates a country report with its owning country")
	_check(summary.get("period_start_date") == "2025-01-01"
		and summary.get("end_date") == "2025-01-31" and summary.get("days") == 31,
		"report records its inclusive period")
	_check(summary.get("production_source") == "regional_economy_daily_ledger"
		and summary.get("monthly_data_complete", false)
		and summary.get("regional_sum_matches_country", false),
		"production snapshot comes from complete daily regional counters")
	var regional_total := 0
	for row in summary.production_by_region.values():
		regional_total += row.production_pln
	_check(regional_total == summary.production_pln,
		"regional production totals reconcile to the country total")
	_check(not summary.production_comparison.available
		and summary.production_comparison.reason == "no_previous_period",
		"first close explains why no production comparison is available")
	var migration: Dictionary = summary.migration
	_check(migration.country.total_internal_migrants == 100
		and migration.country.total_incoming_people == 100
		and migration.country.total_outgoing_people == 100
		and migration.country.net_migration == 0,
		"country totals preserve 100 internal migrants with zero net movement")
	_check(summary.migration_highlights.largest_inflows == [
		{"region_id": "B", "people": 100}]
		and summary.migration_highlights.largest_outflows == [
		{"region_id": "A", "people": 100}],
		"report shows both regional sides of the migration flow")
	_check(summary.monthly_completed_projects.is_empty() and summary.finance_reconciled,
		"report has an explicit empty project period and reconciled finances")
	_check(summary.get("investment_refunds_pln") == 0
		and summary.get("finance_ledger_version") == 3
		and summary.get("diplomatic_expenses_pln") == 0
		and summary.get("infrastructure_maintenance_due_pln") == 155_000
		and summary.get("infrastructure_maintenance_paid_pln") == 155_000
		and summary.get("infrastructure_maintenance_unpaid_pln") == 0
		and Report.is_valid_month_summary(summary, engine.get_active_region_ids(), "T"),
		"closed monthly report carries versioned refund and upkeep ledgers and passes reconciliation validation (%s; valid=%s)" % [
			str({"version": summary.get("finance_ledger_version"),
				"refunds": summary.get("investment_refunds_pln"),
				"due": summary.get("infrastructure_maintenance_due_pln"),
				"paid": summary.get("infrastructure_maintenance_paid_pln"),
				"unpaid": summary.get("infrastructure_maintenance_unpaid_pln"),
				"income": summary.get("investment_income_pln"),
				"expenses": summary.get("investment_expenses_pln"),
				"net": summary.get("net_change_pln"),
				"opening": summary.get("opening_balance_pln"),
				"closing": summary.get("closing_balance_pln")}),
			str(Report.is_valid_month_summary(summary, engine.get_active_region_ids(), "T"))])
	var invalid_refund_summary: Dictionary = summary.duplicate(true)
	invalid_refund_summary["investment_refunds_pln"] = 1
	_check(not Report.is_valid_month_summary(invalid_refund_summary,
		engine.get_active_region_ids(), "T"),
		"monthly report rejects a refund amount inconsistent with its net change")
	var invalid_upkeep_summary: Dictionary = summary.duplicate(true)
	invalid_upkeep_summary["infrastructure_maintenance_due_pln"] = 1
	_check(not Report.is_valid_month_summary(invalid_upkeep_summary,
		engine.get_active_region_ids(), "T"),
		"monthly report rejects due upkeep that does not reconcile to paid and unpaid totals")
	var legacy_summary: Dictionary = summary.duplicate(true)
	for key in ["finance_ledger_version", "diplomatic_expenses_pln",
			"infrastructure_maintenance_due_pln",
			"infrastructure_maintenance_paid_pln", "infrastructure_maintenance_unpaid_pln"]:
		legacy_summary.erase(key)
	legacy_summary["net_change_pln"] = legacy_summary.investment_income_pln \
		+ legacy_summary.investment_refunds_pln - legacy_summary.investment_expenses_pln
	legacy_summary["closing_balance_pln"] = legacy_summary.opening_balance_pln \
		+ legacy_summary.net_change_pln
	_check(Report.is_valid_month_summary(legacy_summary, engine.get_active_region_ids(), "T"),
		"historical monthly finance without upkeep fields remains readable with zero historical upkeep (%s)" % str(legacy_summary))


func _test_zero_movement() -> void:
	var engine := _make_engine("2025-02-01", 0)
	if engine == null:
		return
	var close := _close_month(engine)
	var summary: Dictionary = engine.get_reader().get_last_month_summary()
	_check(close.success and summary.migration.country.total_internal_migrants == 0
		and summary.migration.country.total_incoming_people == 0
		and summary.migration.country.total_outgoing_people == 0
		and summary.migration.country.net_migration == 0,
		"zero migration reports zero gross, net and internal movement")
	_check(summary.migration_highlights.largest_inflows.is_empty()
		and summary.migration_highlights.largest_outflows.is_empty(),
		"zero movement has no misleading regional highlights")


func _test_stable_ties() -> void:
	var ids: Array[String] = ["B", "A"]
	var previous := {"monthly_data_complete": true, "days": 10,
		"period_start_date": "2025-01-01", "end_date": "2025-01-10",
		"production_by_region": {
			"A": {"production_pln": 10, "days_observed": 10, "complete": true},
			"B": {"production_pln": 10, "days_observed": 10, "complete": true}}}
	var counters := {"A": {"production_pln": 20, "days_observed": 10},
		"B": {"production_pln": 20, "days_observed": 10}}
	var increase: Dictionary = Report.build_production(ids, 10, 40, counters, true, previous)
	_check(increase.success and increase.regional_sum_matches_country
		and increase.production_comparison.available
		and increase.production_comparison.largest_increases.map(
			func(row: Dictionary) -> String: return row.region_id) == ["A", "B"],
		"equal production gains sort by stable region ID")
	previous.production_by_region.A.production_pln = 30
	previous.production_by_region.B.production_pln = 30
	var decrease: Dictionary = Report.build_production(ids, 10, 40, counters, true, previous)
	_check(decrease.production_comparison.largest_decreases.map(
		func(row: Dictionary) -> String: return row.region_id) == ["A", "B"],
		"equal production losses sort by stable region ID")
	var movement_tie: Dictionary = Report.build_migration_highlights({
		"B": {"incoming_people": 50, "outgoing_people": 50},
		"A": {"incoming_people": 50, "outgoing_people": 50}})
	_check(movement_tie.largest_inflows[0].region_id == "A"
		and movement_tie.largest_outflows[0].region_id == "A",
		"equal migration highlights sort by stable region ID")


func _test_legacy_midmonth_save() -> void:
	var source := _make_engine("2025-03-01")
	if source == null:
		return
	_check(source.step().success, "legacy compatibility fixture advances one day")
	var legacy_state: Dictionary = source.export_save_state()
	legacy_state.erase("monthly_report_state")
	var restored := _make_engine("2025-03-01")
	if restored == null:
		return
	_check(restored.restore_save_state(legacy_state) == OK,
		"older midmonth save without report counters remains loadable")
	var close := _close_month(restored)
	var summary: Dictionary = restored.get_reader().get_last_month_summary()
	_check(close.success and not summary.monthly_data_complete
		and not summary.production_comparison.available
		and summary.production_comparison.reason == "current_period_incomplete",
		"older partial period reports its missing baseline without inferring changes")


func _test_december_save_and_reload() -> void:
	var uninterrupted := _make_engine("2025-12-01")
	var save_source := _make_engine("2025-12-01")
	if uninterrupted == null or save_source == null:
		return
	var uninterrupted_clock := Clock.new()
	var save_clock := Clock.new()
	_check(uninterrupted_clock.configure(uninterrupted) == OK
		and save_clock.configure(save_source) == OK,
		"maximum-speed December clocks configure")
	for pair in [[uninterrupted, uninterrupted_clock], [save_source, save_clock]]:
		var engine: SimulationEngine = pair[0]
		var clock: Clock = pair[1]
		clock.set_speed(3)
		clock.set_paused(false)
		_check(engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": "A", "scale": "SMALL"}).success,
			"December investment starts and charges its funds")
		for _day in 30:
			var advanced: Dictionary = clock.advance(1.0 / float(clock.get_days_per_second()))
			_check(advanced.success and advanced.steps == 1,
				"maximum speed advances one deterministic December day")
		_check(engine.get_current_date() == "2025-12-31"
			and engine.get_investment_completion_reports().size() == 1,
			"first project completes on December 31 before year close")
		_check(engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": "A", "scale": "SMALL"}).success,
			"December 31 spending is recorded before the save checkpoint")

	var compatibility := Service.build_compatibility(save_source, save_source._catalog,
		{"dataset_id": "monthly-report-fixture", "schema_version": 1,
			"administrative_reference_date": "2025-01-01"}, "monthly-report-population-v1")
	var test_dir := "res://.godot/monthly-report-save-%d" % Time.get_ticks_usec()
	var service := Service.new()
	service.repository = Repository.new(test_dir)
	_check(service.save("slot_01", save_source, save_clock, "December report",
		compatibility).success, "save preserves the December report counters and spending")
	var reloaded := _make_engine("2025-12-01")
	var reloaded_clock := Clock.new()
	_check(reloaded_clock.configure(reloaded) == OK
		and service.restore("slot_01", reloaded, reloaded_clock, compatibility).success,
		"reload restores the December checkpoint")
	_check(reloaded.export_save_state() == save_source.export_save_state(),
		"restored December state exactly matches its saved source")

	for clock in [uninterrupted_clock, save_clock, reloaded_clock]:
		clock.set_speed(3)
		clock.set_paused(false)
		var advanced: Dictionary = clock.advance(1.0 / float(clock.get_days_per_second()))
		_check(advanced.success and advanced.steps == 1,
			"maximum speed crosses the year boundary by one simulation day")
	var baseline: Dictionary = uninterrupted.export_save_state()
	_check(baseline == save_source.export_save_state()
		and baseline == reloaded.export_save_state(),
		"reload across the year matches uninterrupted maximum-speed play")
	var legacy_state: Dictionary = save_source.export_save_state()
	for order in legacy_state.get("orders", []):
		order.erase("investment_type_id")
	var legacy_last_summary: Dictionary = legacy_state.get("last_month_summary", {})
	for project in legacy_last_summary.get("monthly_completed_projects", []):
		project.erase("investment_type_id")
	var legacy_reloaded := _make_engine("2025-12-01")
	var legacy_restore_error: Error = ERR_INVALID_DATA
	var legacy_current_date := ""
	var legacy_budget := -1
	var legacy_order: Dictionary = {}
	var legacy_closed_projects: Array = []
	if legacy_reloaded != null:
		legacy_restore_error = legacy_reloaded.restore_save_state(legacy_state)
		if legacy_restore_error == OK:
			legacy_current_date = legacy_reloaded.get_current_date()
			legacy_budget = legacy_reloaded.get_investment_budget("T")
			legacy_order = legacy_reloaded.get_active_investment("A")
			legacy_closed_projects = legacy_reloaded.get_reader().get_last_month_summary() \
				.get("monthly_completed_projects", [])
	_check(legacy_restore_error == OK and legacy_current_date == save_source.get_current_date()
		and legacy_budget == save_source.get_investment_budget("T")
		and legacy_order.get("investment_type_id") == "TRANSPORT"
		and legacy_closed_projects.size() == 1
		and legacy_closed_projects[0].get("investment_type_id") == "TRANSPORT",
		"legacy save migrates closed monthly project history and active order without another charge (error=%s, date=%s, budget=%s, order=%s, projects=%s)" % [
			legacy_restore_error, legacy_current_date, legacy_budget, legacy_order, legacy_closed_projects])
	var summary: Dictionary = reloaded.get_reader().get_last_month_summary()
	_check(summary.get("period_start_date") == "2025-12-01"
		and summary.get("end_date") == "2025-12-31"
		and summary.get("days") == 31,
		"year boundary closes the full December period")
	_check(summary.monthly_completed_projects.size() == 1
		and summary.monthly_completed_projects[0].order_id == "investment-00000001"
		and summary.monthly_completed_projects[0].completion_date == "2025-12-31",
		"monthly snapshot counts the completed project exactly once across reload")
	var finances: Dictionary = summary
	_check(finances.investment_expenses_pln == 100_000_000
		and finances.opening_balance_pln + finances.net_change_pln == finances.closing_balance_pln,
		"December includes both investments and reconciles opening, net and closing funds")
	for _reopen in 3:
		var reopened: Dictionary = reloaded.get_reader().get_last_month_summary()
		_check(reopened == summary, "reopening the report is read-only and does not recount")
		reopened.monthly_completed_projects.clear()
	_check(reloaded.get_reader().get_last_month_summary().monthly_completed_projects.size() == 1,
		"mutating a read result cannot erase the stored closed-period report")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _test_cross_year_completion_save_and_reload() -> void:
	var uninterrupted := _make_engine("2025-12-01")
	var save_source := _make_engine("2025-12-01")
	if uninterrupted == null or save_source == null:
		return
	for raw_engine in [uninterrupted, save_source]:
		var engine: SimulationEngine = raw_engine
		var first_day := engine.step()
		_check(first_day.success and engine.get_current_date() == "2025-12-02",
			"cross-year fixture reaches the investment start date")
		_check(engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": "A", "scale": "SMALL"}).success,
			"investment starts on December 2")
		var boundary_step := {"success": false}
		for _day in 30:
			boundary_step = engine.step()
			if not boundary_step.success:
				break
		var december: Dictionary = engine.get_reader().get_last_month_summary()
		_check(boundary_step.success and boundary_step.month_closed
			and engine.get_current_date() == "2026-01-01"
			and december.get("end_date") == "2025-12-31",
			"December closes when the investment completes on January 1")
		_check(engine.get_investment_completion_reports().size() == 1
			and engine.get_investment_completion_reports()[0].completion_date == "2026-01-01",
			"completion date remains January 1 in the campaign history")
		_check(december.get("monthly_completed_projects", []).is_empty(),
			"January 1 completion is not counted in the December report")
		var monthly_state: Dictionary = engine.export_save_state().get("monthly_report_state", {})
		var pending_projects: Array = monthly_state.get("completed_projects", [])
		_check(pending_projects.size() == 1
			and pending_projects[0].get("completion_date") == "2026-01-01",
			"January 1 completion is carried into the January report counters")

	var compatibility := Service.build_compatibility(save_source, save_source._catalog,
		{"dataset_id": "monthly-report-fixture", "schema_version": 1,
			"administrative_reference_date": "2025-01-01"}, "monthly-report-population-v1")
	var test_dir := "res://.godot/cross-year-report-save-%d" % Time.get_ticks_usec()
	var service := Service.new()
	service.repository = Repository.new(test_dir)
	var save_clock := Clock.new()
	_check(save_clock.configure(save_source) == OK,
		"post-close save clock configures at January 1")
	var save_result := service.save("slot_01", save_source, save_clock,
		"Cross-year completion", compatibility)
	_check(save_result.success,
		"save after December closes with a January 1 completion is valid")
	if not save_result.success:
		return

	var reloaded := _make_engine("2025-12-01")
	if reloaded == null:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))
		return
	var reloaded_clock := Clock.new()
	_check(reloaded_clock.configure(reloaded) == OK,
		"reload clock configures after the period close")
	var restore_result := service.restore("slot_01", reloaded, reloaded_clock, compatibility)
	_check(restore_result.success,
		"reload accepts the carried January completion after December closes")
	if not restore_result.success:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))
		return
	_check(reloaded.export_save_state() == save_source.export_save_state(),
		"reload preserves the January completion counter exactly")

	var january_uninterrupted := _close_month(uninterrupted)
	var january_source := _close_month(save_source)
	var january_reloaded := _close_month(reloaded)
	var uninterrupted_summary: Dictionary = uninterrupted.get_reader().get_last_month_summary()
	var source_summary: Dictionary = save_source.get_reader().get_last_month_summary()
	var reloaded_summary: Dictionary = reloaded.get_reader().get_last_month_summary()
	_check(january_uninterrupted.success and january_source.success and january_reloaded.success
		and uninterrupted_summary.get("end_date") == "2026-01-31",
		"January report closes after the cross-year save checkpoint")
	for summary in [uninterrupted_summary, source_summary, reloaded_summary]:
		var project_count := 0
		for project in summary.get("monthly_completed_projects", []):
			if project.get("order_id") == "investment-00000001" \
					and project.get("completion_date") == "2026-01-01":
				project_count += 1
		_check(project_count == 1 and summary.monthly_completed_projects.size() == 1,
			"January report counts the cross-year completion once, without loss or duplication")
	_check(uninterrupted_summary == source_summary and source_summary == reloaded_summary,
		"uninterrupted and save/reload runs produce the same January report")
	_check(reloaded.get_investment_completion_reports().size() == 1,
		"cross-year investment remains a single campaign completion after reload")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))
