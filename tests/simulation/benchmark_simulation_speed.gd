extends SceneTree

const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const SpeedConfig = preload("res://scripts/simulation/simulation_speed_config.gd")
const Fixture = preload("res://tests/fixtures/m2_loop_fixture.gd")
const BudgetFixture = preload("res://tests/fixtures/benchmark_budget_fixture.gd")
const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const SimulationRunner = preload("res://scripts/simulation_runner.gd")

class BenchmarkTopBar:
	extends Node
	signal pause_requested
	signal speed_adjust_requested(speed: int)
	signal step_requested
	signal event_requested
	var status_updates := 0
	var event_available := false
	var event_active := false
	func set_game_date(_date: String) -> void: pass
	func set_paused(_paused: bool) -> void: pass
	func set_speed(_speed: int) -> void: pass
	func set_time_controls_enabled(_enabled: bool) -> void: pass
	func set_event_target(target: Dictionary, _region_name: String = "") -> void:
		event_available = bool(target.get("available", false))
	func set_event_scroll(active: bool, _target: Dictionary = {}, _region_name: String = "",
			_message: String = "") -> void:
		status_updates += 1
		event_active = active

const RUNS := 3
const EVENT_SCROLL_RUNS := 5
const REAL_TIMEOUT_SECONDS := 150.0
const REAL_NO_ACTION_RUNS := 1

var failures := 0


func _initialize() -> void:
	var mode := ""
	for argument in OS.get_cmdline_user_args():
		if argument == "--post-real":
			mode = "post-real"
	if mode == "post-real":
		print("TEMPO_REAL environment=%s processor=%s godot=%s" % [
			OS.get_name(), OS.get_processor_name(), Engine.get_version_info().string])
		for profile in _real_speed_profiles():
			print("TEMPO_REAL_PROFILE name=%s baseline_levels=%s candidate_level=%s rate=%.2f days_per_second" % [
				profile.name, profile.get("baseline_levels", "—"),
				profile.get("candidate_level", "—"), profile.rate])
			await _run_real_no_action(profile)
			await _run_real_investments(profile)
	else:
		_run_benchmarks()
	quit(1 if failures else 0)


func _run_benchmarks() -> void:
	print("BENCHMARK NOTE: CPU timings are headless; FPS values are synthetic delta schedules, not rendered FPS.")
	print("BENCHMARK EVENT_SCROLL_PHASE: after")
	for region_count in [16, 380, 1000]:
		_measure("ordinary_day", region_count, func(engine): return engine.step())
		_measure("month_end", region_count, func(engine): return engine.step(), "2025-01-31")
		_measure("year_end", region_count, func(engine): return engine.step(), "2025-12-31")
	for day_count in [30, 90, 180, 365]:
		_measure_duration(day_count)
	_measure_investment_completion(false)
	_measure_investment_completion(true)
	_measure_event_scroll()
	_measure_full_event_scroll()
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


func _measure_full_event_scroll() -> void:
	for duration in [30, 90, 180]:
		var scale: String = {30: "SMALL", 90: "MEDIUM", 180: "LARGE"}[duration]
		for project_count in [1, 4, 8, 16]:
			var total_samples: Array[float] = []
			var clock_samples: Array[float] = []
			var frame_samples: Array[float] = []
			for _run in EVENT_SCROLL_RUNS:
				var clock_engine = _event_engine(project_count, scale)
				var clock := Clock.new()
				if clock_engine == null or clock.configure(clock_engine) != OK:
					_fail("clock-only event benchmark setup")
					return
				clock.set_paused(false)
				var clock_usec := 0
				var clock_days := 0
				while clock_days < duration:
					var clock_call_started := Time.get_ticks_usec()
					var clock_result: Dictionary = clock.advance_event_days(duration - clock_days)
					var clock_call_elapsed := Time.get_ticks_usec() - clock_call_started
					if not clock_result.success or clock_result.steps < 1:
						_fail("clock-only event benchmark stalled at %s: %s" % [
							clock_engine.get_current_date(), str(clock_result)])
						return
					clock_days += clock_result.steps
					clock_usec += int(clock_result.get("elapsed_usec", clock_call_elapsed))
				if clock_engine.get_investment_completion_reports().size() != project_count:
					_fail("clock-only event benchmark report count mismatch")
					return

				var engine = _event_engine(project_count, scale)
				var top_bar := BenchmarkTopBar.new()
				var runner := SimulationRunner.new()
				root.add_child(top_bar)
				root.add_child(runner)
				if engine == null or runner.configure(engine, top_bar) != OK:
					_fail("full event scroll benchmark setup")
					runner.free()
					top_bar.free()
					return
				var total_usec := 0
				var activation_started := Time.get_ticks_usec()
				runner._toggle_event_scroll()
				total_usec += Time.get_ticks_usec() - activation_started
				var frames := 0
				while runner._event_active and frames < 100:
					var frame_started := Time.get_ticks_usec()
					runner._process(0.016)
					total_usec += Time.get_ticks_usec() - frame_started
					frames += 1
				if runner._event_active or not runner.clock.is_paused() \
						or engine.get_step_index() != duration \
						or engine.get_investment_completion_reports().size() != project_count \
						or top_bar.status_updates < 2:
					_fail("full event scroll benchmark failed to stop on its target")
					runner.free()
					top_bar.free()
					return
				total_samples.append(float(total_usec))
				clock_samples.append(float(clock_usec))
				frame_samples.append(float(frames))
				runner.free()
				top_bar.free()
			var total_summary := _summaries(total_samples)
			var clock_summary := _summaries(clock_samples)
			var frame_summary := _summaries(frame_samples)
			print("BENCH event_scroll_after projects=%d duration_days=%d runs=%d median_total_path_us=%.0f median_clock_us=%.0f median_frames=%.0f range_total_path_us=%.0f..%.0f" % [
				project_count, duration, EVENT_SCROLL_RUNS, total_summary.median, clock_summary.median,
				frame_summary.median, total_summary.minimum, total_summary.maximum])
	_measure_event_scroll_interrupt()


func _event_engine(project_count: int, scale: String):
	var engine = _new_engine(project_count, "2025-01-15")
	if engine == null:
		return null
	var cost: int = {"SMALL": 50_000_000, "MEDIUM": 200_000_000, "LARGE": 500_000_000}[scale]
	var required_budget := cost * project_count
	if not BudgetFixture.ensure_initial_budget(engine, required_budget):
		_fail("synthetic event project budget setup")
		return null
	for index in project_count:
		var result: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": "R%04d" % index, "scale": scale})
		if not result.success:
			_fail("synthetic event project setup: %s" % str(result.error))
			return null
	return engine


func _measure_event_scroll_interrupt() -> void:
	var samples: Array[float] = []
	for _run in EVENT_SCROLL_RUNS:
		var engine = _event_engine(16, "LARGE")
		var top_bar := BenchmarkTopBar.new()
		var runner := SimulationRunner.new()
		root.add_child(top_bar)
		root.add_child(runner)
		if engine == null or runner.configure(engine, top_bar) != OK:
			_fail("event interruption benchmark setup")
			runner.free()
			top_bar.free()
			return
		runner._toggle_event_scroll()
		runner._process(0.016)
		var step_before_interrupt: int = engine.get_step_index()
		var started := Time.get_ticks_usec()
		runner.interrupt_event_scroll("Benchmark interrupt")
		samples.append(float(Time.get_ticks_usec() - started))
		if runner._event_active or not runner.clock.is_paused() \
				or engine.get_step_index() != step_before_interrupt:
			_fail("interrupt added a day or failed to pause")
		runner.free()
		top_bar.free()
	var summary := _summaries(samples)
	print("BENCH event_scroll_interrupt_after projects=16 duration_days=180 runs=%d median_reaction_us=%.0f range_us=%.0f..%.0f" % [
		samples.size(), summary.median, summary.minimum, summary.maximum])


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
				for _frame in fps * 4:
					var started := Time.get_ticks_usec()
					clock.advance(1.0 / float(fps))
					frame_costs.append(float(Time.get_ticks_usec() - started))
				while clock.get_accumulated_usec() >= Clock.DAY_USEC:
					clock.advance(0.0)
				actual_days = engine.get_step_index()
				var expected_days := roundi(SpeedConfig.days_per_second(level) * 4.0)
				if actual_days != expected_days:
					printerr("FAIL: benchmark speed level %d produced %d days at %d FPS, expected %d" % [level, actual_days, fps, expected_days])
					failures += 1
					return
			var summary := _summaries(frame_costs)
			print("BENCH frame_profile nominal_fps=%d level=%d days_per_second=%.2f simulated_seconds=4 runs=%d days=%d median_frame_cpu_us=%.2f max_frame_cpu_us=%.2f"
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


func _real_speed_profiles() -> Array[Dictionary]:
	return [
		{"name": "baseline_level_3", "baseline_levels": "3", "level": 4, "rate": 7.0},
		{"name": "baseline_2_candidate_4", "baseline_levels": "2", "candidate_level": "4",
			"level": 4, "rate": 3.0},
		{"name": "baseline_1_candidate_3", "baseline_levels": "1", "candidate_level": "3",
			"level": 3, "rate": 1.0},
		{"name": "candidate_level_2", "candidate_level": "2", "level": 2, "rate": 0.5},
		{"name": "candidate_level_1", "candidate_level": "1", "level": 1, "rate": 0.25},
	]


func _run_real_investments(profile: Dictionary) -> void:
	var durations: Array[float] = []
	var frame_rates: Array[float] = []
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
		clock.set_speed(int(profile.level))
		clock.set_paused(false)
		var started_usec := Time.get_ticks_usec()
		var previous_usec := started_usec
		var frames := 0
		while not completion.seen and float(Time.get_ticks_usec() - started_usec) / 1000000.0 < REAL_TIMEOUT_SECONDS:
			await process_frame
			frames += 1
			var now_usec := Time.get_ticks_usec()
			var delta := float(now_usec - previous_usec) / 1000000.0
			previous_usec = now_usec
			var adjusted_delta := delta * float(profile.rate) / SpeedConfig.days_per_second(int(profile.level))
			var advance_result: Dictionary = clock.advance(adjusted_delta)
			if not advance_result.success:
				_fail("real-time clock failed: %s" % str(advance_result.error))
				return
		var elapsed := float(Time.get_ticks_usec() - started_usec) / 1000000.0
		if not completion.seen or engine.get_current_date() != "2025-01-31" or engine.get_step_index() != 30:
			_fail("real-time run timed out or reached an unexpected date: %.3f s, %s" % [elapsed, engine.get_current_date()])
			return
		durations.append(elapsed)
		frame_rates.append(float(frames) / elapsed if elapsed > 0.0 else 0.0)
		print("POST_REAL_INVESTMENT profile=%s run=%d elapsed_seconds=%.3f days=%d candidate_level=%s rate=%.2f" % [
			profile.name, run_index + 1, elapsed, engine.get_step_index(),
			profile.get("candidate_level", "—"), profile.rate])
	var sorted := durations.duplicate()
	sorted.sort()
	var sorted_rates := frame_rates.duplicate()
	sorted_rates.sort()
	print("POST_REAL_INVESTMENT_SUMMARY profile=%s runs=%d median_seconds=%.3f range_seconds=%.3f..%.3f median_fps=%.2f" % [
		profile.name, sorted.size(), sorted[sorted.size() / 2], sorted[0], sorted[-1],
		sorted_rates[sorted_rates.size() / 2]])


func _run_real_no_action(profile: Dictionary) -> void:
	var durations: Array[float] = []
	var frame_rates: Array[float] = []
	for run_index in REAL_NO_ACTION_RUNS:
		var engine = Fixture.make_engine()
		var clock := Clock.new()
		if engine == null or clock.configure(engine) != OK or clock.set_speed(int(profile.level)) != OK:
			_fail("real-time no-action fixture setup %d" % (run_index + 1))
			return
		clock.set_paused(false)
		var started_usec := Time.get_ticks_usec()
		var previous_usec := started_usec
		var frames := 0
		while engine.get_step_index() < 30 \
				and float(Time.get_ticks_usec() - started_usec) / 1000000.0 < REAL_TIMEOUT_SECONDS:
			await process_frame
			frames += 1
			var now_usec := Time.get_ticks_usec()
			var delta := float(now_usec - previous_usec) / 1000000.0
			previous_usec = now_usec
			var adjusted_delta := delta * float(profile.rate) / SpeedConfig.days_per_second(int(profile.level))
			var advance_result: Dictionary = clock.advance(adjusted_delta)
			if not advance_result.success:
				_fail("real-time no-action clock failed: %s" % str(advance_result.error))
				return
		var elapsed := float(Time.get_ticks_usec() - started_usec) / 1000000.0
		if engine.get_step_index() != 30 or engine.get_current_date() != "2025-01-31":
			_fail("real-time no-action run timed out or reached an unexpected date: %.3f s, %s" % [
				elapsed, engine.get_current_date()])
			return
		durations.append(elapsed)
		frame_rates.append(float(frames) / elapsed if elapsed > 0.0 else 0.0)
		print("POST_REAL_NO_ACTION profile=%s run=%d elapsed_seconds=%.3f days=%d candidate_level=%s rate=%.2f reports=%d" % [
			profile.name, run_index + 1, elapsed, engine.get_step_index(),
			profile.get("candidate_level", "—"), profile.rate,
			engine.get_investment_completion_reports().size()])
	var sorted := durations.duplicate()
	sorted.sort()
	print("POST_REAL_NO_ACTION_SUMMARY profile=%s runs=%d median_seconds=%.3f range_seconds=%.3f..%.3f median_fps=%.2f" % [
		profile.name, sorted.size(), sorted[sorted.size() / 2], sorted[0], sorted[-1], frame_rates[0]])


func _fail(message: String) -> void:
	failures += 1
	printerr("FAIL: ", message)
