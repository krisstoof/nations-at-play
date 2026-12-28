extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const DevelopmentProgram = preload("res://scripts/domain/world/development_program.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const SimulationClock = preload("res://scripts/simulation/simulation_clock.gd")

var _checks := 0
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_errors += 1
		printerr("FAIL: ", message)


func _make_fixture(start_date := "2025-01-01", population_mode := 0,
		infrastructure_overrides: Dictionary = {}, reverse_region_order := false,
		region_count := 16) -> Dictionary:
	var catalog := Catalog.new()
	_check(catalog.add_country(Country.new("PL", "Polska", "PL")) == OK,
		"fixture country registers")
	var indices: Array[int] = []
	for index in region_count:
		indices.append(index)
	if reverse_region_order:
		indices.reverse()
	for index in indices:
		var region_id := "R%02d" % index
		_check(catalog.add_region(Region.new(region_id, region_id, "PL", "PL", 1,
			region_id, Geometry.new("fixture", region_id, "EPSG:2180", "2025-01-01"))) == OK,
			"fixture region %s registers" % region_id)
		if population_mode >= 0:
			var population := 0
			if population_mode == 1:
				population = 1_000_000 if index == 0 else 0
			_check(catalog.add_population_snapshot(PopulationSnapshot.new(region_id,
				population, "fixture", "2024-12-31", true)) == OK,
				"fixture population %s registers" % region_id)
	var engine := SimulationEngine.new()
	var config := {"scenario_id": "test-programs", "country_id": "PL",
		"start_date": start_date, "admin_level": 1, "infrastructure_index": 25,
		"expected_region_count": region_count, "infrastructure_overrides": infrastructure_overrides}
	var initialized: Error = engine.initialize(catalog, config)
	_check(initialized == OK, "fixture engine initializes: %s" % error_string(initialized))
	return {"engine": engine, "catalog": catalog, "config": config}


func _start(engine, program_type: String) -> Dictionary:
	return engine.execute_command({"type": "start_development_program",
		"program_type": program_type})


func _run_days(engine, days: int) -> void:
	for _day in days:
		var result: Dictionary = engine.step()
		if not result.success:
			_check(false, "simulation step succeeds: %s" % result.get("reason", ""))
			return


func _restore_engine(catalog, config: Dictionary, snapshot: Dictionary):
	var restored := SimulationEngine.new()
	var initialized: Error = restored.initialize(catalog, config)
	_check(initialized == OK, "save fixture engine initializes")
	_check(restored.validate_save_state(snapshot) == OK, "development program save validates")
	_check(restored.restore_save_state(snapshot) == OK, "development program save restores")
	return restored


func _run() -> void:
	var national_fixture := _make_fixture("2025-01-01", 1)
	var national_engine: SimulationEngine = national_fixture.engine
	var national_quote: Dictionary = national_engine.quote_development_program({
		"type": "start_development_program",
		"program_type": DevelopmentProgram.TYPE_COUNTRY_PRODUCTION})
	_check(national_quote.available
		and national_quote.target_value > national_quote.baseline_value
		and national_quote.unit == "PLN/day", "national production quote uses a complete modelled baseline")
	var maxed_infrastructure := {}
	for index in 16:
		maxed_infrastructure["R%02d" % index] = 100
	var maxed_fixture := _make_fixture("2025-01-01", 1, maxed_infrastructure)
	var unreachable_quote: Dictionary = maxed_fixture.engine.quote_development_program({
		"type": "start_development_program",
		"program_type": DevelopmentProgram.TYPE_COUNTRY_PRODUCTION})
	_check(not unreachable_quote.available
		and unreachable_quote.reason == "country_production_target_unreachable",
		"country production objective is unavailable when max infrastructure cannot reach its target")
	var national_budget_before: int = national_engine.get_investment_budget("PL")
	var national_finances_before: Dictionary = national_engine.get_current_month_finances("PL")
	var national_started := _start(national_engine, DevelopmentProgram.TYPE_COUNTRY_PRODUCTION)
	_check(national_started.success and national_engine.get_investment_budget("PL") == national_budget_before
		and national_engine.get_current_month_finances("PL") == national_finances_before,
		"starting a program has no budget or ledger cost")
	var national_program: Dictionary = national_engine.get_development_program()
	_check(national_program.program_id == "development-program-00000001"
		and national_program.status == DevelopmentProgram.STATUS_ACTIVE
		and national_program.start_date == "2025-01-01"
		and national_program.deadline_date == "2027-01-01",
		"program ID, start date, and 24-month deadline are stable")
	var active_restore = _restore_engine(national_fixture.catalog, national_fixture.config,
		national_engine.export_save_state())
	_check(active_restore.get_development_program() == national_program,
		"active program and baseline survive save and load")
	for _upgrade in 2:
		_check(national_engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": "R00", "scale": "LARGE"}).success,
			"national goal fixture starts a controlled infrastructure order")
		_run_days(national_engine, 180)
	var completed_national: Dictionary = national_engine.get_development_program()
	_check(completed_national.status == DevelopmentProgram.STATUS_SUCCEEDED
		and completed_national.end_date <= completed_national.deadline_date
		and completed_national.progress_basis_points == DevelopmentProgram.FULL_PROGRESS_BASIS_POINTS,
		"national production target succeeds when the modelled daily output grows by ten percent")

	var regional_fixture := _make_fixture("2025-01-01", 0, {}, true)
	var regional_engine: SimulationEngine = regional_fixture.engine
	var regional_quote: Dictionary = regional_engine.quote_development_program({
		"type": "start_development_program",
		"program_type": DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT})
	var region_ids: Array[String] = []
	for target in regional_quote.get("region_targets", []):
		region_ids.append(target.region_id)
	_check(regional_quote.available and region_ids == ["R00", "R01", "R02"],
		"regional tie-break is stable by region ID even when catalog insertion is reversed")
	_check(_start(regional_engine, DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT).success,
		"regional program starts")
	var frozen_regions: Array = regional_engine.get_development_program().region_targets.duplicate(true)
	for region_id in region_ids:
		_check(regional_engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": region_id, "scale": "LARGE"}).success,
			"regional objective starts infrastructure order for %s" % region_id)
	_run_days(regional_engine, 180)
	var completed_regional: Dictionary = regional_engine.get_development_program()
	_check(completed_regional.status == DevelopmentProgram.STATUS_SUCCEEDED
		and completed_regional.region_targets.size() == 3
		and completed_regional.progress_basis_points == DevelopmentProgram.FULL_PROGRESS_BASIS_POINTS,
		"regional objective succeeds after all frozen regions reach their individual targets")
	_check(frozen_regions[0].region_id == completed_regional.region_targets[0].region_id
		and frozen_regions[0].baseline_value == completed_regional.region_targets[0].baseline_value,
		"regional IDs and baselines remain frozen after selection")
	var regional_restore = _restore_engine(regional_fixture.catalog, regional_fixture.config,
		regional_engine.export_save_state())
	_check(regional_restore.get_development_program() == completed_regional,
		"completed regional program survives save and load")

	var monthly_fixture := _make_fixture("2025-01-31", 0)
	var monthly_engine: SimulationEngine = monthly_fixture.engine
	var monthly_started := _start(monthly_engine, DevelopmentProgram.TYPE_POSITIVE_MONTHLY_NET)
	_check(monthly_started.success, "six-month net program starts at the end of January")
	var monthly_budget_before: int = monthly_engine.get_investment_budget("PL")
	_run_days(monthly_engine, 1)
	var boundary_program: Dictionary = monthly_engine.get_development_program()
	_check(boundary_program.consecutive_months == 0
		and boundary_program.last_counted_month_end_date.is_empty()
		and monthly_engine.get_current_date() == "2025-02-01",
		"month containing the selection date is not counted as a full month")
	_run_days(monthly_engine, 28)
	var first_full_month: Dictionary = monthly_engine.get_development_program()
	_check(first_full_month.consecutive_months == 1
		and first_full_month.last_counted_month_end_date == "2025-02-28"
		and monthly_engine.get_current_date() == "2025-03-01",
		"first complete calendar month after selection counts at its close")
	_check(monthly_engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R00", "scale": "SMALL"}).success,
		"second month fixture can start an optional infrastructure expense")
	_run_days(monthly_engine, 31)
	_check(monthly_engine.get_development_program().consecutive_months == 0,
		"negative closed month breaks a run of nonnegative monthly results")
	_check(monthly_engine.get_investment_budget("PL") < monthly_budget_before,
		"program choice itself does not replenish investment funds")
	var net_fixture := _make_fixture("2025-01-01", 0)
	var net_engine: SimulationEngine = net_fixture.engine
	_check(_start(net_engine, DevelopmentProgram.TYPE_POSITIVE_MONTHLY_NET).success,
		"six-month program starts without known population records")
	_run_days(net_engine, 181)
	var completed_net: Dictionary = net_engine.get_development_program()
	_check(completed_net.status == DevelopmentProgram.STATUS_SUCCEEDED
		and completed_net.consecutive_months == 6 and completed_net.end_date == "2025-06-30",
		"six nonnegative closed months complete the net program")
	var fast_fixture := _make_fixture("2025-01-01", 0)
	var fast_engine: SimulationEngine = fast_fixture.engine
	_check(_start(fast_engine, DevelopmentProgram.TYPE_POSITIVE_MONTHLY_NET).success,
		"speed comparison program starts")
	var fast_clock := SimulationClock.new()
	_check(fast_clock.configure(fast_engine) == OK and fast_clock.set_speed(4) == OK,
		"speed comparison clock configures at the fastest level")
	fast_clock.set_paused(false)
	for _frame in 15 * 60:
		fast_clock.advance(1.0 / 15.0)
	fast_clock.advance(1.0 / 3.0 + 0.0001)
	_check(fast_engine.get_step_index() == net_engine.get_step_index()
		and fast_engine.get_development_program() == completed_net,
		"program result is identical when the same simulation steps run at three days per second")
	var net_restore = _restore_engine(net_fixture.catalog, net_fixture.config,
		net_engine.export_save_state())
	_check(net_restore.get_development_program() == completed_net,
		"completed monthly result survives save and load")

	var cancel_fixture := _make_fixture("2025-04-30", 0)
	var cancel_engine: SimulationEngine = cancel_fixture.engine
	var cancel_budget: int = cancel_engine.get_investment_budget("PL")
	_check(_start(cancel_engine, DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT).success,
		"program can start before cancellation")
	var first_program_id: String = cancel_engine.get_development_program().program_id
	var cancelled := cancel_engine.execute_command({"type": "cancel_development_program",
		"program_id": first_program_id})
	_check(cancelled.success and cancelled.program.status == DevelopmentProgram.STATUS_CANCELLED
		and cancelled.program.end_date == "2025-04-30"
		and cancel_engine.get_investment_budget("PL") == cancel_budget,
		"cancellation freezes the result without a charge")
	_check(_start(cancel_engine, DevelopmentProgram.TYPE_POSITIVE_MONTHLY_NET).success
		and cancel_engine.get_development_program().program_id == "development-program-00000002",
		"a new program can start after cancellation with a distinct stable ID")

	var missing_fixture := _make_fixture("2025-01-01", -1)
	var missing_engine: SimulationEngine = missing_fixture.engine
	var missing_quote: Dictionary = missing_engine.quote_development_program({
		"type": "start_development_program",
		"program_type": DevelopmentProgram.TYPE_COUNTRY_PRODUCTION})
	_check(not missing_quote.available and missing_quote.reason == "country_production_unavailable",
		"missing country production data does not offer a national objective")
	var full_overrides := {}
	for index in 16:
		full_overrides["R%02d" % index] = 100
	var full_fixture := _make_fixture("2025-01-01", 0, full_overrides)
	var full_quote: Dictionary = full_fixture.engine.quote_development_program({
		"type": "start_development_program",
		"program_type": DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT})
	_check(not full_quote.available and full_quote.reason == "all_regions_at_maximum",
		"regional objective is unavailable when all regions are already at 100")
	var small_fixture := _make_fixture("2025-01-01", 0, {}, false, 2)
	var small_quote: Dictionary = small_fixture.engine.quote_development_program({
		"type": "start_development_program",
		"program_type": DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT})
	_check(not small_quote.available and small_quote.reason == "regional_data_unavailable",
		"regional objective is unavailable with fewer than three controlled regions")

	var expiry_fixture := _make_fixture("2025-01-01", 1)
	var expiry_engine: SimulationEngine = expiry_fixture.engine
	_check(_start(expiry_engine, DevelopmentProgram.TYPE_COUNTRY_PRODUCTION).success,
		"no-growth production program starts for expiry test")
	_run_days(expiry_engine, 731)
	var expired: Dictionary = expiry_engine.get_development_program()
	var frozen_progress: int = expired.progress_basis_points
	_check(expired.status == DevelopmentProgram.STATUS_EXPIRED
		and expired.end_date == expired.deadline_date,
		"program expires exactly after the 24-month deadline")
	var near_expiry := DevelopmentProgram.create("development-program-00000001",
		DevelopmentProgram.TYPE_COUNTRY_PRODUCTION, "2025-01-01", 1_000_000, 1_100_000)
	near_expiry = DevelopmentProgram.update_day(near_expiry, near_expiry.deadline_date, 1_099_999)
	_check(near_expiry.status == DevelopmentProgram.STATUS_ACTIVE
		and near_expiry.progress_basis_points == DevelopmentProgram.FULL_PROGRESS_BASIS_POINTS - 1,
		"a production goal just short of its target remains below 100% on the deadline")
	var near_expired := DevelopmentProgram.update_day(near_expiry, "2027-01-02", 1_100_000)
	_check(near_expired.status == DevelopmentProgram.STATUS_EXPIRED
		and near_expired.progress_basis_points == DevelopmentProgram.FULL_PROGRESS_BASIS_POINTS - 1,
		"an unachieved near-complete goal expires below 100% even when late data meets the target")
	var partial_regional_goal := DevelopmentProgram.create("development-program-00000001",
		DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT, "2025-01-01", 0, 10000, [
			{"region_id": "R00", "baseline_value": 0, "target_value": 10},
			{"region_id": "R01", "baseline_value": 0, "target_value": 10},
			{"region_id": "R02", "baseline_value": 0, "target_value": 10}])
	partial_regional_goal = DevelopmentProgram.update_day(partial_regional_goal,
		"2025-01-02", null, {"R00": 10, "R01": 10, "R02": 9})
	_check(partial_regional_goal.status == DevelopmentProgram.STATUS_ACTIVE
		and partial_regional_goal.progress_basis_points < DevelopmentProgram.FULL_PROGRESS_BASIS_POINTS,
		"regional average remains below 100% while one frozen region target is incomplete")
	var near_expiry_save: Dictionary = expiry_engine.export_save_state()
	near_expiry_save.development_program = near_expired
	near_expiry_save.development_program_sequence = 1
	var near_expiry_restore = _restore_engine(expiry_fixture.catalog, expiry_fixture.config,
		near_expiry_save)
	_check(near_expiry_restore.get_development_program() == near_expired
		and near_expiry_restore.get_development_program().progress_basis_points
			== DevelopmentProgram.FULL_PROGRESS_BASIS_POINTS - 1,
		"a near-100% expired result survives save and load")
	_check(expiry_engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R00", "scale": "LARGE"}).success,
		"economy can change after the program expires")
	_run_days(expiry_engine, 180)
	_check(expiry_engine.get_development_program().status == DevelopmentProgram.STATUS_EXPIRED
		and expiry_engine.get_development_program().progress_basis_points == frozen_progress,
		"expired program score is frozen while later economy changes")

	var old_save_fixture := _make_fixture("2025-01-01", 0)
	var old_save: Dictionary = old_save_fixture.engine.export_save_state()
	old_save.erase("development_program")
	old_save.erase("development_program_sequence")
	var legacy_restore = _restore_engine(old_save_fixture.catalog,
		old_save_fixture.config, old_save)
	_check(legacy_restore.get_development_program().is_empty(),
		"legacy save without a development program restores with no program")

	var short_program := DevelopmentProgram.create("development-program-00000001",
		DevelopmentProgram.TYPE_COUNTRY_PRODUCTION, "2025-01-01", 100, 110)
	var long_program := DevelopmentProgram.create("development-program-00000002",
		DevelopmentProgram.TYPE_COUNTRY_PRODUCTION, "2025-01-01", 200, 220)
	short_program.deadline_date = "2025-01-02"
	var updated_short: Dictionary = DevelopmentProgram.update_day(short_program,
		"2025-01-02", 110)
	var updated_long: Dictionary = DevelopmentProgram.update_day(long_program,
		"2025-01-02", 110)
	_check(updated_short.status == DevelopmentProgram.STATUS_SUCCEEDED
		and updated_long.status == DevelopmentProgram.STATUS_ACTIVE
		and updated_long.progress_basis_points == 0,
		"two independent goals evaluate the same metric using their own target and deadline")
	var exact_deadline := DevelopmentProgram.create("development-program-00000003",
		DevelopmentProgram.TYPE_COUNTRY_PRODUCTION, "2025-01-01", 100, 110)
	var reached_on_deadline: Dictionary = DevelopmentProgram.update_day(exact_deadline,
		exact_deadline.deadline_date, 110)
	var missed_deadline: Dictionary = DevelopmentProgram.update_day(exact_deadline,
		"2027-01-02", 110)
	_check(reached_on_deadline.status == DevelopmentProgram.STATUS_SUCCEEDED
		and missed_deadline.status == DevelopmentProgram.STATUS_EXPIRED
		and missed_deadline.progress_basis_points == 0,
		"the deadline day is eligible and later data cannot change an expired result")

	print("DEVELOPMENT_PROGRAM_CHECKS %d" % _checks)
	print("DEVELOPMENT_PROGRAM_ERRORS %d" % _errors)
	quit(0 if _errors == 0 else 1)
