extends SceneTree

const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const SpeedConfig = preload("res://scripts/simulation/simulation_speed_config.gd")
const Fixture = preload("res://tests/fixtures/m2_loop_fixture.gd")
const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")

const RUNS := 3
const REAL_TIMEOUT_SECONDS := 20.0

var failures := 0


func _initialize() -> void:
	var mode := ""
	for argument in OS.get_cmdline_user_args():
		if argument == "--post-real":
			mode = "post-real"
	if mode == "post-real":
		await _run_real_investments(5, "POST_REAL")
	else:
		_run_benchmarks()
	quit(1 if failures else 0)


func _run_benchmarks() -> void:
	print("BENCHMARK NOTE: CPU timings are headless; FPS values are synthetic delta schedules, not rendered FPS.")
	for region_count in [16, 380, 1000]:
		_measure("ordinary_day", region_count, func(engine): return engine.step())
		_measure("month_end", region_count, func(engine): return engine.step(), "2025-01-31")
		_measure("year_end", region_count, func(engine): return engine.step(), "2025-12-31")
	for day_count in [30, 90, 180, 365]:
		_measure_duration(day_count)
	_measure_investment_completion(false)
	_measure_investment_completion(true)
	_measure_event_scroll()
	_measure_rate_profiles()


func _new_engine(region_count: int, start_date: String = "2025-01-15"):
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for index in region_count:
		var region_id := "R%04d" % index
		catalog.add_region(Region.new(region_id, region_id, "PL", "PL", 1, region_id,
			Geometry.new("benchmark", region_id, "EPSG:2180", "2025-01-01")))
		catalog.add_population_snapshot(Snapshot.new(region_id, 1_000_000, "benchmark", "2024-12-31", true))
	var engine := SimulationEngine.new()
	var error: Error = engine.initialize(catalog, {"scenario_id": "simulation-speed-benchmark",
		"country_id": "PL", "start_date": start_date, "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": region_count})
	if error != OK:
		printerr("FAIL: benchmark engine setup (%d): %s" % [region_count, error])
		failures += 1
		return null
	return engine


func _measure(label: String, region_count: int, action: Callable,
		start_date: String = "2025-01-15") -> void:
	var samples: Array[float] = []
	for _run in RUNS:
		var engine = _new_engine(region_count, start_date)
		if engine == null:
			return
		var started := Time.get_ticks_usec()
		var result: Dictionary = action.call(engine)
		var elapsed := float(Time.get_ticks_usec() - started)
		if not result.success:
			printerr("FAIL: benchmark %s step failed" % label)
			failures += 1
			return
		samples.append(elapsed)
	_print_summary(label, region_count, samples)


func _measure_duration(day_count: int) -> void:
	var samples: Array[float] = []
	for _run in RUNS:
		var engine = _new_engine(16)
		if engine == null:
			return
		var started := Time.get_ticks_usec()
		for _day in day_count:
			var result: Dictionary = engine.step()
			if not result.success:
				printerr("FAIL: benchmark %d-day run failed" % day_count)
				failures += 1
				return
		samples.append(float(Time.get_ticks_usec() - started))
	_print_summary("%d_days" % day_count, 16, samples)


func _measure_investment_completion(multiple: bool) -> void:
	var samples: Array[float] = []
	var count := 16 if multiple else 1
	for _run in RUNS:
		var engine = _new_engine(16)
		if engine == null:
			failures += 1
			return
		for index in count:
			var region_id := "R%04d" % index
			var started: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
				"region_id": region_id, "scale": "SMALL"})
			if not started.success:
				printerr("FAIL: benchmark investment %s setup: %s" % [region_id, started.error])
				failures += 1
				return
		for _day in 29:
			engine.step()
		var started_usec := Time.get_ticks_usec()
		var result: Dictionary = engine.step()
		var elapsed := float(Time.get_ticks_usec() - started_usec)
		if not result.success or engine.get_investment_completion_reports().size() != count:
			printerr("FAIL: benchmark investment completion day was not atomic")
			failures += 1
			return
		samples.append(elapsed)
	_print_summary("%d_investment_completion_day" % count, 16, samples)


func _measure_event_scroll() -> void:
	var samples: Array[float] = []
	var max_batch_ms := 0.0
	for _run in RUNS:
		var engine = Fixture.make_engine()
		engine.execute_command({"type": "start_infrastructure_investment", "region_id": Fixture.ZERO_REGION, "scale": "SMALL"})
		engine.execute_command({"type": "start_infrastructure_investment", "region_id": "TEST-01", "scale": "SMALL"})
		var clock := Clock.new()
		clock.configure(engine)
		clock.set_paused(false)
		var started := Time.get_ticks_usec()
		var completed := 0
		while completed < 30:
			var before := Time.get_ticks_usec()
			var result: Dictionary = clock.advance_event_days(30 - completed)
			var batch_usec := Time.get_ticks_usec() - before
			max_batch_ms = maxf(max_batch_ms, float(batch_usec) / 1000.0)
			if not result.success or result.steps < 1:
				printerr("FAIL: benchmark event scroll stalled")
				failures += 1
				return
			completed += result.steps
		if engine.get_investment_completion_reports().size() != 2 or engine.get_step_index() != 30:
			printerr("FAIL: benchmark event scroll result mismatch")
			failures += 1
			return
		samples.append(float(Time.get_ticks_usec() - started))
	_print_summary("event_scroll_two_reports", 3, samples)
	print("BENCH event_frame_batch_max_ms=%.3f frame_budget_ms=%.3f" % [max_batch_ms, float(Clock.DEFAULT_FRAME_BUDGET_USEC) / 1000.0])


func _measure_rate_profiles() -> void:
	for fps in [15, 30, 60, 120]:
		for level in SpeedConfig.levels():
			var frame_costs: Array[float] = []
			var actual_days := -1
			for _run in RUNS:
				var engine = Fixture.make_engine()
				var clock := Clock.new()
				clock.configure(engine)
				clock.set_speed(level)
				clock.set_paused(false)
				for _frame in fps:
					var started := Time.get_ticks_usec()
					clock.advance(1.0 / float(fps))
					frame_costs.append(float(Time.get_ticks_usec() - started))
				clock.advance(0.000001)
				while clock.get_accumulated_usec() >= Clock.DAY_USEC:
					clock.advance(0.0)
				actual_days = engine.get_step_index()
				if actual_days != SpeedConfig.days_per_second(level):
					printerr("FAIL: benchmark speed level %d produced %d days at %d FPS" % [level, actual_days, fps])
					failures += 1
					return
			var summary := _summaries(frame_costs)
			print("BENCH frame_profile nominal_fps=%d level=%d days_per_second=%d runs=%d days=%d median_frame_cpu_us=%.2f max_frame_cpu_us=%.2f"
				% [fps, level, SpeedConfig.days_per_second(level), RUNS, actual_days, summary.median, summary.maximum])


func _print_summary(label: String, region_count: int, samples: Array[float]) -> void:
	var summary := _summaries(samples)
	print("BENCH case=%s regions=%d runs=%d median_us=%.0f range_us=%.0f..%.0f"
		% [label, region_count, samples.size(), summary.median, summary.minimum, summary.maximum])


func _summaries(values: Array[float]) -> Dictionary:
	var sorted := values.duplicate()
	sorted.sort()
	var middle: float = sorted[sorted.size() / 2]
	if sorted.size() % 2 == 0:
		middle = (sorted[sorted.size() / 2 - 1] + sorted[sorted.size() / 2]) / 2.0
	return {"minimum": sorted[0], "maximum": sorted[-1], "median": middle}


func _run_real_investments(speed_level: int, label: String) -> void:
	var durations: Array[float] = []
	for run_index in RUNS:
		var engine = Fixture.make_engine()
		var clock := Clock.new()
		if engine == null or clock.configure(engine) != OK:
			_fail("real-time fixture setup %d" % (run_index + 1))
			return
		var completion := {"seen": false}
		engine.investment_completed.connect(func(_order: Dictionary): completion.seen = true)
		var command := {"type": "start_infrastructure_investment", "region_id": Fixture.INVESTMENT_REGION, "scale": "SMALL"}
		if not engine.execute_command(command).success:
			_fail("real-time investment start %d" % (run_index + 1))
			return
		clock.set_speed(speed_level)
		clock.set_paused(false)
		var started_usec := Time.get_ticks_usec()
		var previous_usec := started_usec
		while not completion.seen and float(Time.get_ticks_usec() - started_usec) / 1000000.0 < REAL_TIMEOUT_SECONDS:
			await process_frame
			var now_usec := Time.get_ticks_usec()
			var delta := float(now_usec - previous_usec) / 1000000.0
			previous_usec = now_usec
			var advance_result: Dictionary = clock.advance(delta)
			if not advance_result.success:
				_fail("real-time clock failed: %s" % str(advance_result.error))
				return
		var elapsed := float(Time.get_ticks_usec() - started_usec) / 1000000.0
		if not completion.seen or engine.get_current_date() != "2025-01-31" or engine.get_step_index() != 30:
			_fail("real-time run timed out or reached an unexpected date: %.3f s, %s" % [elapsed, engine.get_current_date()])
			return
		durations.append(elapsed)
		print("%s run=%d elapsed_seconds=%.3f days=%d level=%d rate=%d" % [label, run_index + 1,
			elapsed, engine.get_step_index(), speed_level, SpeedConfig.days_per_second(speed_level)])
	var sorted := durations.duplicate()
	sorted.sort()
	print("%s summary runs=%d median_seconds=%.3f range_seconds=%.3f..%.3f" % [label,
		sorted.size(), sorted[sorted.size() / 2], sorted[0], sorted[-1]])


func _fail(message: String) -> void:
	failures += 1
	printerr("FAIL: ", message)
