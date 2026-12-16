extends SceneTree

const ClockTests = preload("res://tests/simulation/run_clock_tests.gd")
const SimulationTests = preload("res://tests/simulation/run_simulation_tests.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const TerritorialControl = preload("res://scripts/domain/politics/territorial_control.gd")
var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)


func _initialize() -> void:
	var fixture = ClockTests.new()
	var engine = fixture.make_engine()
	var reader = engine.get_reader()
	check(reader.get_investment_budget("PL") == 5_000_000_000, "initial budget")
	var prices := {"SMALL": [50_000_000, 30, 2], "MEDIUM": [200_000_000, 90, 5], "LARGE": [500_000_000, 180, 10]}
	for scale in prices:
		var command := {"type": "start_infrastructure_investment", "region_id": "R00", "scale": scale}
		var quote: Dictionary = engine.quote_infrastructure_investment(command)
		check(quote.available and [quote.cost_pln, quote.duration_days, quote.infrastructure_gain] == prices[scale], "quote " + scale)
		check(reader.get_investment_budget("PL") == 5_000_000_000 and reader.get_active_investment("R00").is_empty(), "quote is read only")
	var bad := {"type": "start_infrastructure_investment", "region_id": "R00", "scale": "SMALL", "cost_pln": 1}
	check(not engine.execute_command(bad).success and reader.get_investment_budget("PL") == 5_000_000_000, "extra field rejected atomically")
	var command := {"type": "start_infrastructure_investment", "region_id": "R00", "scale": "SMALL"}
	check(engine.execute_command(command).success, "start")
	check(reader.get_investment_budget("PL") == 4_950_000_000, "cost charged once")
	check(not engine.execute_command(command).success and reader.get_investment_budget("PL") == 4_950_000_000, "duplicate rejected")
	var copy: Dictionary = reader.get_active_investment("R00")
	copy.completed_days = 100
	check(reader.get_active_investment("R00").completed_days == 0, "reader copy")
	var other := {"type": "start_infrastructure_investment", "region_id": "R01", "scale": "SMALL"}
	check(engine.execute_command(other).success, "parallel order")
	var events: Array[String] = []
	engine.investment_completed.connect(func(order): events.append(order.region_id))
	var original_control = reader.get_region_state("R00").territorial_control
	var original_population = reader.get_region_state("R00").population
	for i in 29:
		engine.step()
	check(reader.get_infrastructure_index("R00") == 25 and reader.get_active_investment("R00").completed_days == 29, "no early effect")
	engine.step()
	check(reader.get_infrastructure_index("R00") == 27 and reader.get_infrastructure_index("R01") == 27, "simultaneous completion")
	check(events == ["R00", "R01"], "deterministic completion event ordering")
	check(reader.get_region_state("R00").territorial_control == original_control and reader.get_region_state("R00").population == original_population, "completion preserves control and population")
	check(reader.get_active_investment("R00").is_empty() and reader.get_region_state("R00").active_order_ids.is_empty(), "active IDs cleared")
	engine.step()
	check(reader.get_infrastructure_index("R00") == 27 and reader.get_investment_budget("PL") == 4_900_000_000, "effect and charge once")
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
	for i in 30:
		maximum.step()
	check(maximum.get_reader().get_infrastructure_index("R00") == 100, "infrastructure reaches 100")
	check(maximum.quote_infrastructure_investment(command).reason == "infrastructure_maximum", "maximum rejected")
	old = maximum._world.get_region_state("R01")
	maximum._world.replace_region_state(RegionState.new("R01", old.territorial_control, 99, old.population))
	check(maximum.quote_infrastructure_investment(other).reason == "effect_exceeds_maximum", "overflow rejected")
	for speed in [1, 2, 4]:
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
			clock.advance(2.0 / speed)
		check(timed.get_current_date() == "2024-03-21" and timed.get_reader().get_infrastructure_index("R00") == 27, "speed and leap day")
	var synthetic = SimulationTests.new()
	var catalog = synthetic.make_catalog(2)
	catalog.add_country(Country.new("XX", "Other", "XX"))
	catalog.add_region(Region.new("child", "County", "PL", "R0000", 2, "01", Geometry.new("fixture", "child", "EPSG:2180", "2025-01-01")))
	var controlled := SimulationEngine.new()
	check(controlled.initialize(catalog, synthetic.config(2)) == OK, "control fixture")
	var inactive := {"type": "start_infrastructure_investment", "region_id": "child", "scale": "SMALL"}
	check(controlled.quote_infrastructure_investment(inactive).reason == "inactive_region", "inactive ADM2 rejected")
	controlled._world.update_territorial_control("R0000", TerritorialControl.new("PL", "XX"))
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
	synthetic.free()
	fixture.free()
	print("Investment tests: %d failures" % failures)
	quit(1 if failures else 0)
