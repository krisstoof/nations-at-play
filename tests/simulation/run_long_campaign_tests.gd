extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const EventResolver = preload("res://scripts/simulation/next_investment_event_resolver.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const SaveService = preload("res://scripts/save/save_game_service.gd")
const SaveRepository = preload("res://scripts/save/save_game_repository.gd")

const REGION_COUNT := 16
const YEARS := 20
const LARGE_COST := 500_000_000
const NORMAL_BUDGET := 5_000_000_000
const STRESS_BUDGET := 45_000_000_000

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_normal_budget()
	_test_long_campaign()
	print("Long campaign tests: %d failures" % failures)
	quit(1 if failures else 0)


func _test_normal_budget() -> void:
	var engine = _new_engine("normal-budget")
	var accepted := 0
	var rejected := 0
	for index in REGION_COUNT:
		var result: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": _region_id(index), "scale": "LARGE"})
		if result.success:
			accepted += 1
		else:
			rejected += 1
	_check(accepted == 10 and rejected == 6 and engine.get_investment_budget("PL") == 0,
			"normal 5bn PLN campaign budget accepts ten concurrent large projects without changing balance")
	_check(engine.get_active_investments("PL").size() == accepted,
		"insufficient-funds rejections leave the active project set unchanged")


func _test_long_campaign() -> void:
	var engine = _new_engine("long-campaign-stress")
	_set_budget(engine, STRESS_BUDGET)
	var domain_days: int = EventResolver.days_between("2025-01-01", "2045-01-01")
	var halfway_days: int = EventResolver.days_between("2025-01-01", "2035-01-01")
	var completed := 0
	for batch_index in 5:
		if not _start_large_batch(engine):
			return
		if not _advance(engine, 180):
			return
		completed += REGION_COUNT
		_check(engine.get_investment_completion_reports().size() == completed,
			"completion batch %d keeps the complete report history" % (batch_index + 1))
		print("LONG_CAMPAIGN_DIAG stage=large_batch_%d date=%s step=%d reports=%d budget=%d" % [
			batch_index + 1, engine.get_current_date(), engine.get_step_index(), completed,
			engine.get_investment_budget("PL")])
	_check(completed == 80, "five large investments finish in each of sixteen regions")
	var days_to_mid_order: int = halfway_days - 90 - engine.get_step_index()
	_check(days_to_mid_order > 0 and _advance(engine, days_to_mid_order),
		"campaign advances to the mid-campaign save point")
	var order_region := _region_id(0)
	var started: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": order_region, "scale": "LARGE"})
	_check(started.success, "stress budget allows a mid-campaign save with an active project")
	_check(_advance(engine, 90), "mid-campaign investment reaches half progress")
	var snapshot: Dictionary = engine.export_save_state()
	_check(engine.get_current_date() == "2035-01-01"
		and engine.get_active_investment(order_region).completed_days == 90,
		"mid-campaign save records exact date and active investment progress")
	var resumed = _new_engine("long-campaign-stress")
	var campaign_clock := Clock.new()
	var resumed_clock := Clock.new()
	_check(campaign_clock.configure(engine) == OK and resumed_clock.configure(resumed) == OK,
		"long campaign save clocks configure")
	var save_directory := "res://.godot/long-campaign-save-%d" % Time.get_ticks_usec()
	var save_service := SaveService.new()
	save_service.repository = SaveRepository.new(save_directory)
	var compatibility := SaveService.build_compatibility(engine, engine._catalog,
		{"dataset_id": "long-campaign-fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "long-campaign-population")
	var persisted_save: Dictionary = save_service.save("slot_01", engine, campaign_clock,
		"Twenty-year stress campaign", compatibility)
	_check(persisted_save.success, "80-report active project persists through the save service")
	var restored_save: Dictionary = save_service.restore("slot_01", resumed, resumed_clock, compatibility)
	_check(restored_save.success and resumed.export_save_state() == snapshot,
		"file save/load restores reports, migration state, budget and active investment exactly")
	_check(resumed.get_investment_completion_reports().size() == 80
		and resumed.get_active_investment(order_region).completed_days == 90,
		"file save/load retains the full report history and mid-project progress")
	var year_end_count := 0
	var remaining_days: int = domain_days - halfway_days
	for day in remaining_days:
		var reference_step: Dictionary = engine.step()
		var resumed_step: Dictionary = resumed.step()
		if not reference_step.success or not resumed_step.success:
			_fail("campaign step failed at %s / day %d" % [engine.get_current_date(), day])
			break
		if reference_step != resumed_step:
			_fail("continuous and restored step results differ at %s" % engine.get_current_date())
			break
		if reference_step.year_closed:
			year_end_count += 1
			print("LONG_CAMPAIGN_DIAG stage=year_end_%d date=%s step=%d reports=%d" % [
				year_end_count, engine.get_current_date(), engine.get_step_index(),
				engine.get_investment_completion_reports().size()])
	_check(engine.get_current_date() == "2045-01-01"
		and engine.get_step_index() == domain_days,
		"campaign reaches the exact twenty-year date and daily step count")
	_check(year_end_count == YEARS - 10, "all ten post-save campaign year ends are processed")
	var final_state: Dictionary = engine.export_save_state()
	_check(final_state == resumed.export_save_state(),
		"continuous and mid-campaign save/load histories, budgets, migration and reports match exactly")
	var reports: Array[Dictionary] = engine.get_investment_completion_reports()
	var seen := {}
	for report in reports:
		if seen.has(report.report_id):
			_fail("duplicate completion report id %s" % report.report_id)
		seen[report.report_id] = true
	_check(reports.size() == 81 and seen.size() == reports.size(),
		"the 80 project run plus the mid-campaign project has no missing or duplicate report")
	_check(engine.get_investment_budget("PL") >= 0,
		"stress-budget campaign never overdraws investment funds")
	print("LONG_CAMPAIGN_DIAG stage=complete date=%s step=%d reports=%d budget=%d year_ends=%d" % [
		engine.get_current_date(), engine.get_step_index(), reports.size(),
		engine.get_investment_budget("PL"), year_end_count])
	_remove_test_save(save_directory)


func _start_large_batch(engine) -> bool:
	for index in REGION_COUNT:
		var result: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": _region_id(index), "scale": "LARGE"})
		if not result.success:
			_fail("large project could not start in %s: %s" % [_region_id(index), str(result.error)])
			return false
	return true


func _advance(engine, days: int) -> bool:
	for day in days:
		var result: Dictionary = engine.step()
		if not result.success:
			_fail("simulation step failed on day %s (%d/%d)" % [engine.get_current_date(), day + 1, days])
			return false
	return true


func _new_engine(scenario_id: String):
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for index in REGION_COUNT:
		var id := _region_id(index)
		var geometry := Geometry.new("long-campaign-fixture", id, "EPSG:2180", "2025-01-01")
		catalog.add_region(Region.new(id, "Województwo %d" % (index + 1), "PL", "PL", 1, id, geometry))
		catalog.add_population_snapshot(Snapshot.new(id, 1_000_000, "controlled-test-data", "2024-12-31", true))
	var engine := SimulationEngine.new()
	var error: Error = engine.initialize(catalog, {"scenario_id": scenario_id, "country_id": "PL",
		"start_date": "2025-01-01", "admin_level": 1, "infrastructure_index": 25,
		"expected_region_count": REGION_COUNT})
	if error != OK:
		_fail("engine initialization failed: %s" % error_string(error))
		return null
	return engine


func _set_budget(engine, value: int) -> void:
	var adjustment: int = value - engine.get_investment_budget("PL")
	engine._budget = value
	engine._month_finances.opening_balance_pln += adjustment
	engine._month_finances.closing_balance_pln += adjustment
	var annual_state: Dictionary = engine._annual_report_state.duplicate(true)
	var annual_accumulator: Dictionary = annual_state.get("accumulator", {}).duplicate(true)
	annual_accumulator["opening_balance_pln"] = value
	annual_accumulator["closing_balance_pln"] = value
	annual_state["accumulator"] = annual_accumulator
	engine._annual_report_state = annual_state


func _region_id(index: int) -> String:
	return "R%04d" % index


func _remove_test_save(directory: String) -> void:
	var absolute_directory := ProjectSettings.globalize_path(directory)
	var save_path := absolute_directory.path_join("slot_01.napsave")
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)
	if DirAccess.dir_exists_absolute(absolute_directory):
		DirAccess.remove_absolute(absolute_directory)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_fail(message)


func _fail(message: String) -> void:
	failures += 1
	printerr("FAIL: ", message)
