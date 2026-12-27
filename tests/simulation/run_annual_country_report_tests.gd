extends SceneTree

const BudgetFixture = preload("res://tests/fixtures/benchmark_budget_fixture.gd")
const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const Service = preload("res://scripts/save/save_game_service.gd")
const Repository = preload("res://scripts/save/save_game_repository.gd")
const DevelopmentProgram = preload("res://scripts/domain/world/development_program.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_test_benchmark_opening_budget()
	_test_partial_year_and_monthly_reconciliation()
	_test_january_first_project_and_program_dates()
	_test_unknown_population_is_not_zero()
	_test_midyear_save_reload_and_legacy_save()
	print("Annual country report tests: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)


func _make_engine(start_date: String = "2025-01-01", unknown_region_b: bool = false,
		zero_region_b: bool = false) -> SimulationEngine:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("T", "Państwo testowe", "T"))
	for row in [["A", 1_000_000], ["B", 500_000]]:
		var region_id: String = row[0]
		catalog.add_region(Region.new(region_id, region_id, "T", "T", 1, region_id,
			Geometry.new("annual-report-fixture", region_id, "EPSG:2180", "2025-01-01")))
		if region_id != "B" or not unknown_region_b:
			var population: int = 0 if region_id == "B" and zero_region_b else int(row[1])
			catalog.add_population_snapshot(PopulationSnapshot.new(region_id, population,
				"annual-report-fixture", "2024-12-31", true))
	var engine := SimulationEngine.new()
	var error: Error = engine.initialize(catalog, {
		"scenario_id": "annual-report-fixture",
		"country_id": "T",
		"start_date": start_date,
		"admin_level": 1,
		"infrastructure_index": 25,
		"expected_region_count": 2,
		"infrastructure_overrides": {"A": 25, "B": 30},
		"migration": {"config_version": 2, "initial_housing_reserve_bps": 200,
			"max_monthly_outflow_bps": 1,
			"minimum_attractiveness_difference": 1,
			"migration_bps_per_attractiveness_point": 1,
			"spontaneous_min_bps": 0, "spontaneous_max_bps": 0},
	})
	if error != OK:
		printerr("Annual report fixture failed to initialize: ", error)
		return null
	return engine


func _make_january_boundary_engine() -> SimulationEngine:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("T", "Państwo testowe", "T"))
	for row in [["A", 90], ["B", 100], ["C", 100]]:
		var region_id: String = row[0]
		catalog.add_region(Region.new(region_id, region_id, "T", "T", 1, region_id,
			Geometry.new("annual-boundary-fixture", region_id, "EPSG:2180", "2025-01-01")))
		catalog.add_population_snapshot(PopulationSnapshot.new(region_id, 1_000_000,
			"annual-boundary-fixture", "2024-12-31", true))
	var engine := SimulationEngine.new()
	var error: Error = engine.initialize(catalog, {
		"scenario_id": "annual-boundary-fixture",
		"country_id": "T",
		"start_date": "2025-07-05",
		"admin_level": 1,
		"infrastructure_index": 90,
		"expected_region_count": 3,
		"infrastructure_overrides": {"A": 90, "B": 100, "C": 100},
		"migration": {"config_version": 2, "initial_housing_reserve_bps": 200,
			"max_monthly_outflow_bps": 1,
			"minimum_attractiveness_difference": 1,
			"migration_bps_per_attractiveness_point": 1,
			"spontaneous_min_bps": 0, "spontaneous_max_bps": 0},
	})
	if error != OK:
		printerr("January boundary fixture failed to initialize: ", error)
		return null
	return engine


func _advance_until_year_closed(engine: SimulationEngine, year: int,
		monthly_summaries: Array[Dictionary] = []) -> bool:
	for _day in 400:
		var result: Dictionary = engine.step()
		if not result.success:
			return false
		if result.month_closed:
			monthly_summaries.append(result.month_summary.duplicate(true))
		if result.year_closed and int(result.current_date.substr(0, 4)) == year + 1:
			return true
	return false


func _test_benchmark_opening_budget() -> void:
	var engine := _make_engine("2025-01-31")
	_check(engine != null, "benchmark budget fixture initializes")
	if engine == null:
		return
	var initial_budget: int = engine.get_investment_budget("T")
	_check(BudgetFixture.ensure_initial_budget(engine, initial_budget - 1)
		and engine.get_investment_budget("T") == initial_budget,
		"benchmark funding never lowers the opening budget")
	var funded_budget := 8_000_000_000
	_check(BudgetFixture.ensure_initial_budget(engine, funded_budget),
		"fresh benchmark fixture accepts increased opening budget")
	_check(engine.get_investment_budget("T") == funded_budget
		and engine._month_finances.opening_balance_pln == funded_budget
		and engine._month_finances.closing_balance_pln == funded_budget
		and engine._annual_report_state.accumulator.opening_balance_pln == funded_budget
		and engine._annual_report_state.accumulator.closing_balance_pln == funded_budget,
		"benchmark budget and both opening ledgers agree")
	var started := engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": "A", "scale": "LARGE"})
	_check(started.success, "funded benchmark starts investment")
	var after_investment: int = engine.get_investment_budget("T")
	_check(not BudgetFixture.ensure_initial_budget(engine, funded_budget * 2)
		and engine.get_investment_budget("T") == after_investment,
		"benchmark funding cannot overwrite an active investment")
	var result: Dictionary = engine.step()
	_check(result.success and result.month_closed,
		"funded benchmark closes first month: %s" % str(result.get("reason", "")))
	if result.success and result.month_closed:
		_check(result.month_summary.opening_balance_pln == funded_budget
			and engine._annual_report_state.accumulator.opening_balance_pln == funded_budget
			and engine._annual_report_state.accumulator.closing_balance_pln == result.month_summary.closing_balance_pln,
			"first closed month reconciles with annual benchmark balance")
		_check(not BudgetFixture.ensure_initial_budget(engine, funded_budget * 2),
			"benchmark funding cannot overwrite a closed month")


func _test_partial_year_and_monthly_reconciliation() -> void:
	var engine := _make_engine("2025-10-15")
	if engine == null:
		return
	var started := engine.execute_command({"type": "start_development_program",
		"program_type": DevelopmentProgram.TYPE_COUNTRY_PRODUCTION})
	_check(started.success, "development program starts before the annual period closes")
	var project_started := engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": "A", "scale": "SMALL"})
	_check(project_started.success, "one investment starts before annual project references are collected")
	var monthly_summaries: Array[Dictionary] = []
	_check(_advance_until_year_closed(engine, 2025, monthly_summaries),
		"partial calendar year closes on the December-to-January boundary")
	var report: Dictionary = engine.get_reader().get_last_annual_report()
	_check(report.get("year") == 2025 and report.get("period_start_date") == "2025-10-15"
		and report.get("end_date") == "2025-12-31" and report.get("days") == 78
		and report.get("months") == 3 and report.get("partial_period", false),
		"first calendar year is marked partial and reports only its actually closed days and months")
	for key in ["production_pln", "tax_revenue_pln", "investment_income_pln",
			"investment_refunds_pln", "investment_expenses_pln",
			"infrastructure_maintenance_paid_pln", "infrastructure_maintenance_unpaid_pln"]:
		var monthly_total := 0
		for summary in monthly_summaries:
			monthly_total += int(summary.get(key, 0))
		_check(report.get(key) == monthly_total,
			"annual %s equals the sum of settled monthly ledger entries" % key)
	_check(report.get("finance_reconciled", false)
		and report.get("opening_balance_pln") + report.get("investment_income_pln")
			+ report.get("investment_refunds_pln") - report.get("investment_expenses_pln")
			- report.get("infrastructure_maintenance_paid_pln") == report.get("closing_balance_pln"),
		"annual budget equation reconciles opening balance, allocated income, refunds, costs and closing balance")
	var net_migration := 0
	var population_change := 0
	for region in report.get("regions", []):
		if region.get("net_migration_people") is int:
			net_migration += region.net_migration_people
		if region.get("population_start_people") is int and region.get("population_end_people") is int:
			population_change += region.population_end_people - region.population_start_people
	_check(net_migration == 0 and population_change == 0 and net_migration == population_change,
		"regional migration preserves the country's population total across the annual snapshots")
	var budget_balance_without_taxes: int = report.opening_balance_pln \
		+ report.investment_income_pln + report.investment_refunds_pln \
		- report.investment_expenses_pln - report.infrastructure_maintenance_paid_pln
	var budget_balance_with_taxes: int = budget_balance_without_taxes + report.tax_revenue_pln
	_check(budget_balance_without_taxes == report.closing_balance_pln
		and report.tax_revenue_pln != report.investment_income_pln
		and (report.tax_revenue_pln == 0 or budget_balance_with_taxes != report.closing_balance_pln),
		"model taxes stay separate and are not added again to the budget income equation")
	var completed_projects: Array = report.get("completed_projects", [])
	_check(completed_projects.size() == 1
		and completed_projects[0].get("order_id") == project_started.get("order", {}).get("order_id")
		and not completed_projects[0].has("economy_before"),
		"annual report references completed projects without duplicating investment report details")
	var program_before: Dictionary = report.get("development_program", {}).duplicate(true)
	_check(program_before.get("program_id") == started.get("program", {}).get("program_id")
		and program_before.get("unit") == "PLN/day"
		and program_before.has_all(["baseline_value", "progress_basis_points", "status"]),
		"annual close stores the program ID, baseline, unit, progress and result")
	var cancel_result := engine.execute_command({"type": "cancel_development_program",
		"program_id": str(engine.get_development_program().get("program_id", ""))})
	_check(cancel_result.success and engine.get_reader().get_last_annual_report()
		.get("development_program") == program_before,
		"later program cancellation does not mutate the closed annual report")
	var next_program := engine.execute_command({"type": "start_development_program",
		"program_type": DevelopmentProgram.TYPE_POSITIVE_MONTHLY_NET})
	_check(next_program.success and engine.get_development_program().get("program_id")
		!= program_before.get("program_id") and engine.get_reader().get_last_annual_report()
		.get("development_program") == program_before,
		"starting the next program leaves the prior year's copied program result unchanged")
	var saved_state: Dictionary = engine.export_save_state()
	_check(saved_state.get("annual_report_state", {}).get("last_report", {}) == report
		and saved_state.get("annual_report_state", {}).get("accumulator", {}).get("year") == 2026
		and saved_state.get("annual_report_state", {}).get("accumulator", {}).get("days") == 0,
		"December 31 to January 1 keeps one last report and starts one empty next-year accumulator")
	var boundary_clock := Clock.new()
	_check(boundary_clock.configure(engine) == OK,
		"year-boundary save clock configures")
	var compatibility := Service.build_compatibility(engine, engine._catalog,
		{"dataset_id": "annual-report-fixture", "schema_version": 1,
			"administrative_reference_date": "2025-01-01"}, "annual-report-population-v1")
	var test_dir := "res://.godot/annual-report-save-%d" % Time.get_ticks_usec()
	var service := Service.new()
	service.repository = Repository.new(test_dir)
	var save_result: Dictionary = service.save("slot_01", engine, boundary_clock,
		"Annual report boundary", compatibility)
	_check(save_result.get("success", false),
		"serialized campaign writes its annual report and the next-year accumulator")
	var boundary_resume := _make_engine()
	var boundary_resume_clock := Clock.new()
	var restored_boundary: bool = boundary_resume_clock.configure(boundary_resume) == OK \
		and service.restore("slot_01", boundary_resume, boundary_resume_clock, compatibility).get("success", false)
	_check(restored_boundary
		and boundary_resume.get_reader().get_last_annual_report() == saved_state.annual_report_state.last_report,
		"file save at the year boundary restores the last annual report and next-year accumulator")
	var previous_annual_program: Dictionary = boundary_resume.get_reader() \
		.get_last_annual_report().get("development_program", {}).duplicate(true)
	for raw_engine in [engine, boundary_resume]:
		var target_engine: SimulationEngine = raw_engine
		var current_program: Dictionary = target_engine.get_development_program()
		var cancelled: Dictionary = target_engine.execute_command({"type": "cancel_development_program",
			"program_id": str(current_program.get("program_id", ""))})
		var started_next: Dictionary = target_engine.execute_command({"type": "start_development_program",
			"program_type": DevelopmentProgram.TYPE_COUNTRY_PRODUCTION})
		_check(cancelled.success and started_next.success
			and target_engine.get_reader().get_last_annual_report().get("development_program")
			== previous_annual_program,
			"canceling and replacing a program after reload leaves the prior year's snapshot frozen")
	for _day in 31:
		_check(engine.step().get("success", false) and boundary_resume.step().get("success", false),
			"both campaigns advance the first month after restoring at the year boundary")
	_check(engine.export_save_state().get("annual_report_state")
		== boundary_resume.export_save_state().get("annual_report_state"),
		"year-boundary save and reload continue with identical annual and program state")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))


func _test_january_first_project_and_program_dates() -> void:
	var engine := _make_january_boundary_engine()
	if engine == null:
		return
	var program_started := engine.execute_command({"type": "start_development_program",
		"program_type": DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT})
	var project_started := engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": "A", "scale": "LARGE"})
	var economic_project_started := engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": "B", "investment_type_id": "ECONOMIC_SITE", "scale": "LARGE"})
	_check(program_started.success and project_started.success
		and economic_project_started.success
		and engine._orders.get("A", {}).get("end_date") == "2026-01-01"
		and engine._orders.get("B", {}).get("end_date") == "2026-01-01",
		"regional program, transport, and employment projects are set to complete on January 1")
	if not program_started.success or not project_started.success or not economic_project_started.success:
		return
	var last_step: Dictionary = {}
	for _day in 180:
		last_step = engine.step()
		if not last_step.get("success", false):
			break
	_check(last_step.get("success", false) and last_step.get("year_closed", false)
			and engine.get_current_date() == "2026-01-01",
		"the annual boundary step closes December 31 and advances to January 1")
	var completion_reports: Array[Dictionary] = engine.get_investment_completion_reports()
	var project_report: Dictionary = completion_reports[-1] if not completion_reports.is_empty() else {}
	var annual_report: Dictionary = engine.get_reader().get_last_annual_report()
	var annual_program: Dictionary = annual_report.get("development_program", {})
	var annual_region_row: Dictionary = {}
	for row in annual_report.get("regions", []):
		if row is Dictionary and row.get("region_id") == "A":
			annual_region_row = row
	var end_region: Dictionary = annual_report.get("end_snapshot", {}).get("regions", {}).get("A", {})
	var end_economic_region: Dictionary = annual_report.get("end_snapshot", {}).get("regions", {}).get("B", {})
	var next_year_start: Dictionary = engine.export_save_state() \
		.get("annual_report_state", {}).get("accumulator", {}).get("start_regions", {}).get("A", {})
	var next_year_economic_start: Dictionary = engine.export_save_state() \
		.get("annual_report_state", {}).get("accumulator", {}).get("start_regions", {}).get("B", {})
	_check(project_report.get("completion_date") == "2026-01-01",
		"investment completion report dates the infrastructure change to January 1")
	_check(annual_report.get("end_date") == "2025-12-31"
		and end_region.get("infrastructure_index") == 90
		and annual_region_row.get("infrastructure_end_index") == 90,
		"the December 31 regional snapshot excludes infrastructure completed on January 1")
	_check(end_economic_region.get("employment_bonus_bps") == 0
		and next_year_economic_start.get("employment_bonus_bps") == 100,
		"the December 31 annual snapshot excludes the January 1 employment bonus while next year starts with it")
	_check(next_year_start.get("infrastructure_index") == 100,
		"the January 1 annual accumulator starts with infrastructure after the project completion")
	_check(annual_report.get("completed_projects", []).is_empty(),
		"a January 1 project is not listed as completed in the prior annual period")
	_check(annual_program.get("status") == DevelopmentProgram.STATUS_ACTIVE
		and str(annual_program.get("end_date", "")).is_empty(),
		"the December 31 annual snapshot does not credit the January 1 project with program success")
	var current_program: Dictionary = engine.get_development_program()
	_check(current_program.get("status") == DevelopmentProgram.STATUS_SUCCEEDED
		and current_program.get("end_date") == "2026-01-01",
		"the regional program succeeds on January 1 after the investment is completed")


func _test_midyear_save_reload_and_legacy_save() -> void:
	var continuous := _make_engine()
	var resumed := _make_engine()
	if continuous == null or resumed == null:
		return
	var project_started: Dictionary = continuous.execute_command({"type": "start_infrastructure_investment",
		"region_id": "A", "scale": "SMALL"})
	_check(project_started.get("success", false),
		"annual compatibility fixture starts a transport project")
	for _day in 181:
		_check(continuous.step().get("success", false), "continuous campaign advances before the save")
	var save_state: Dictionary = continuous.export_save_state()
	var saved_projects: Array = save_state.get("annual_report_state", {}).get("accumulator", {}) \
		.get("completed_projects", [])
	_check(saved_projects.size() == 1,
		"annual save fixture contains the completed project's catalog reference")
	for project in saved_projects:
		project.erase("investment_type_id")
	_check(resumed.restore_save_state(save_state) == OK,
		"midyear save restores and migrates an untyped annual project reference")
	var restored_projects: Array = resumed.export_save_state().annual_report_state.accumulator.completed_projects
	_check(restored_projects.size() == 1
		and restored_projects[0].get("investment_type_id") == "TRANSPORT",
		"legacy annual accumulator project references normalize to TRANSPORT")
	var continuous_reports: Array[Dictionary] = []
	var resumed_reports: Array[Dictionary] = []
	_check(_advance_until_year_closed(continuous, 2025, continuous_reports)
		and _advance_until_year_closed(resumed, 2025, resumed_reports),
		"continuous and resumed campaigns close the same calendar year")
	_check(continuous.get_reader().get_last_annual_report()
		== resumed.get_reader().get_last_annual_report(),
		"save and reload midyear produce an identical annual report")
	var legacy := _make_engine()
	if legacy == null:
		return
	var legacy_state: Dictionary = save_state.duplicate(true)
	legacy_state.erase("annual_report_state")
	_check(legacy.restore_save_state(legacy_state) == OK,
		"legacy save without an annual accumulator starts an explicitly incomplete period")
	var legacy_reports: Array[Dictionary] = []
	_check(_advance_until_year_closed(legacy, 2025, legacy_reports),
		"legacy annual period reaches the year boundary without reconstructing prior months")
	var legacy_report: Dictionary = legacy.get_reader().get_last_annual_report()
	_check(legacy_report.get("partial_period", false)
		and not legacy_report.get("start_snapshot_known", true)
		and legacy_report.get("largest_production_per_capita_change") == null,
		"legacy annual report labels missing history and does not compare against an unknown baseline")


func _test_unknown_population_is_not_zero() -> void:
	var unknown := _make_engine("2025-10-15", true, false)
	var zero := _make_engine("2025-10-15", false, true)
	if unknown == null or zero == null:
		return
	_check(_advance_until_year_closed(unknown, 2025)
		and _advance_until_year_closed(zero, 2025),
		"unknown and zero population fixtures close their partial calendar year")
	var unknown_report: Dictionary = unknown.get_reader().get_last_annual_report()
	var zero_report: Dictionary = zero.get_reader().get_last_annual_report()
	var unknown_b: Dictionary = {}
	var zero_b: Dictionary = {}
	for region in unknown_report.get("regions", []):
		if region.get("region_id") == "B":
			unknown_b = region
	for region in zero_report.get("regions", []):
		if region.get("region_id") == "B":
			zero_b = region
	var unknown_production: Dictionary = unknown_report.get("regional_production", {}).get("B", {})
	var zero_production: Dictionary = zero_report.get("regional_production", {}).get("B", {})
	_check(unknown_b.get("population_start_people") == null
		and unknown_b.get("population_end_people") == null
		and unknown_b.get("net_migration_people") == null
		and unknown_production.get("production_pln") == null
		and unknown_production.get("days_observed") == 0
		and not unknown_report.get("data_complete", true),
		"missing population and model output stay unavailable instead of becoming zero")
	_check(zero_b.get("population_start_people") == 0
		and zero_b.get("population_end_people") == 0
		and zero_b.get("model_production_start_milli_pln_per_person_day") == null
		and zero_production.get("production_pln") == 0
		and zero_production.get("days_observed") == 78
		and zero_report.get("data_complete", false),
		"known zero population and observed zero production remain distinct from missing data")
