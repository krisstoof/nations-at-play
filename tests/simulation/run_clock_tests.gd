extends SceneTree

const Calendar = preload("res://scripts/simulation/simulation_calendar.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)


func make_engine(start := "2025-01-01"):
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for i in 16:
		var id := "R%02d" % i
		catalog.add_region(Region.new(id, id, "PL", "PL", 1, id, Geometry.new("fixture", id, "EPSG:2180", "2025-01-01")))
	var engine := SimulationEngine.new()
	check(engine.initialize(catalog, {"scenario_id": "test", "country_id": "PL", "start_date": start,
		"admin_level": 1, "infrastructure_index": 25, "expected_region_count": 16}) == OK, "initialize")
	return engine


func _initialize() -> void:
	var dates := {"2025-01-01": "2025-01-02", "2025-01-31": "2025-02-01", "2025-04-30": "2025-05-01",
		"2025-02-28": "2025-03-01", "2024-02-28": "2024-02-29", "2024-02-29": "2024-03-01",
		"2025-12-31": "2026-01-01", "1900-02-28": "1900-03-01", "2000-02-28": "2000-02-29",
		"2100-02-28": "2100-03-01", "2400-02-28": "2400-02-29", "9999-12-31": ""}
	for date in dates:
		check(Calendar.next_day(date) == dates[date], "calendar " + date)
	var engine = make_engine("2025-01-15")
	for i in 17:
		engine.step()
	check(engine.get_current_date() == "2025-02-01" and engine.get_last_month_summary().days == 17, "partial month")
	var boundary = make_engine("9999-12-31")
	check(not boundary.step().success and boundary.get_step_index() == 0 and boundary.get_current_date() == "9999-12-31", "date limit atomic")
	var clock := Clock.new()
	check(clock.configure(engine) == OK and clock.is_paused(), "clock starts paused")
	check(clock.advance(10.0).steps == 0, "paused delta ignored")
	clock.set_paused(false)
	clock.advance(1.0)
	clock.set_paused(true)
	var before: int = engine.get_step_index()
	check(clock.advance_one_day().success and engine.get_step_index() == before + 1, "manual step")
	clock.set_speed(4)
	clock.set_paused(false)
	check(clock.advance(0.25).steps == 1, "speed preserves progress")
	check(not clock.advance_one_day().success, "manual step rejected while running")
	check(clock.set_speed(3) != OK and not clock.advance(-1.0).success and not clock.advance(INF).success and not clock.advance(NAN).success, "invalid inputs")
	check(clock.advance(10.0).steps == 8 and clock.advance(0.0).steps == 8, "backlog preserved")
	for fps in [24, 30, 60, 120, 144, 165, 240]:
		for speed in [1, 2, 4]:
			var timed = make_engine()
			var fps_clock := Clock.new()
			fps_clock.configure(timed)
			fps_clock.set_speed(speed)
			fps_clock.set_paused(false)
			for i in fps * 2 - 1:
				fps_clock.advance(1.0 / fps)
			check(timed.get_step_index() == speed - 1, "%d FPS %dx no early step" % [fps, speed])
			fps_clock.advance(1.0 / fps)
			check(timed.get_step_index() == speed, "%d FPS %dx over two seconds" % [fps, speed])
	var long_engine = make_engine()
	var long_clock := Clock.new()
	long_clock.configure(long_engine)
	long_clock.set_paused(false)
	for i in 144 * 1000:
		long_clock.advance(1.0 / 144.0)
	check(long_engine.get_step_index() == 500, "1000 seconds at 144 FPS without drift")
	for fps in [24, 60, 165, 240]:
		var duration_engine = make_engine("2025-12-30")
		var duration_clock := Clock.new()
		duration_clock.configure(duration_engine)
		duration_clock.set_speed(4)
		duration_clock.set_paused(false)
		var periods: Array[String] = []
		duration_engine.month_closed.connect(func(summary): periods.append("%04d-%02d" % [summary.year, summary.month]))
		duration_engine.year_closed.connect(func(year): periods.append(str(year)))
		for i in fps * 600:
			duration_clock.advance(1.0 / fps)
		check(duration_engine.get_step_index() in [1199, 1200], "600 seconds at %d FPS and 4x" % fps)
		# Floating-point frame durations can sum just below the exact boundary.
		# A microsecond of real time must resolve that error without a full-frame drift.
		duration_clock.advance(0.000001)
		check(duration_engine.get_step_index() == 1200, "bounded long-run drift at %d FPS" % fps)
		check(duration_engine.get_current_date() == "2029-04-13", "accelerated date at %d FPS" % fps)
		check(periods.size() == 44 and periods[0] == "2025-12" and periods[1] == "2025", "accelerated month and year events at %d FPS" % fps)
	var early_engine = make_engine()
	var early_clock := Clock.new()
	early_clock.configure(early_engine)
	early_clock.set_paused(false)
	early_clock.advance(1.999999999)
	check(early_engine.get_step_index() == 0, "no step one nanosecond early")
	early_clock.advance(0.000000001)
	check(early_engine.get_step_index() == 1, "step on completion after fractional delta")
	var accumulator_before: int = early_clock.get_accumulated_usec()
	var fraction_before: float = early_clock.get_fractional_usec()
	check(not early_clock.advance(1.0e30).success and early_clock.get_accumulated_usec() == accumulator_before and early_clock.get_fractional_usec() == fraction_before, "overflow leaves accumulator unchanged")
	for event_name in ["month_closed", "date_changed"]:
		var paused_engine = make_engine("2025-01-31")
		var paused_clock := Clock.new()
		paused_clock.configure(paused_engine)
		var pause_callback := func(_value): paused_clock.set_paused(true)
		paused_engine.connect(event_name, pause_callback)
		paused_clock.set_paused(false)
		var paused_result: Dictionary = paused_clock.advance(10.0)
		check(paused_result.steps == 1 and paused_engine.get_current_date() == "2025-02-01" and paused_clock.is_paused() and paused_clock.get_accumulated_usec() == 8000000, "%s pauses backlog" % event_name)
		paused_engine.disconnect(event_name, pause_callback)
		paused_clock.set_paused(false)
		check(paused_clock.advance(0.0).steps == 4 and paused_engine.get_step_index() == 5, "%s resumes backlog" % event_name)
	var released_engine = make_engine()
	var surviving_reader = released_engine.get_reader()
	released_engine.step()
	var engine_reference: WeakRef = weakref(released_engine)
	released_engine = null
	check(engine_reference.get_ref() == null, "engine released without reference cycle")
	check(surviving_reader.get_current_date() == null and surviving_reader.get_step_index() == null, "reader reports unavailable clock after engine release")
	check(surviving_reader.get_active_region_ids().size() == 16, "reader keeps world data after engine release")
	for speed in [1, 2, 4]:
		var timed = make_engine()
		var speed_clock := Clock.new()
		speed_clock.configure(timed)
		speed_clock.set_speed(speed)
		speed_clock.set_paused(false)
		speed_clock.advance(2.0)
		check(timed.get_step_index() == speed, "speed %d" % speed)
	var year = make_engine()
	for i in 365:
		year.step()
	check(year.get_current_date() == "2026-01-01", "365 days")
	var leap = make_engine("2024-01-01")
	for i in 366:
		leap.step()
	check(leap.get_current_date() == "2025-01-01", "366 days")
	var events: Array[String] = []
	var end_of_year = make_engine("2025-12-31")
	end_of_year.date_changed.connect(func(_date): events.append("date"))
	end_of_year.month_closed.connect(func(_summary): events.append("month"))
	end_of_year.year_closed.connect(func(_year): events.append("year"))
	end_of_year.step()
	check(events == ["date", "month", "year"], "ordered period events")
	var comparisons := []
	for speed in [1, 2, 4]:
		var session = make_engine()
		var session_clock := Clock.new()
		session_clock.configure(session)
		session_clock.set_speed(speed)
		session_clock.set_paused(false)
		for i in 40:
			session_clock.advance(2.0 / speed)
		comparisons.append([session.get_current_date(), session.get_step_index(), session.get_last_month_summary(), session.get_reader().aggregate_population("PL")])
	check(comparisons[0] == comparisons[1] and comparisons[1] == comparisons[2], "same world at every speed")
	var irregular = make_engine()
	var irregular_clock := Clock.new()
	irregular_clock.configure(irregular)
	irregular_clock.set_paused(false)
	for elapsed in [0.1, 0.3, 0.6, 1.0, 4.0]:
		irregular_clock.advance(elapsed)
	check(irregular.get_step_index() == 3, "irregular deltas")
	for count in [10000, 100000]:
		var date := "2025-01-01"
		var calendar_started := Time.get_ticks_usec()
		for i in count:
			date = Calendar.next_day(date)
		var calendar_elapsed := Time.get_ticks_usec() - calendar_started
		var bench = make_engine()
		var started := Time.get_ticks_usec()
		for i in count:
			bench.step()
		check(bench.get_current_date() == date, "calendar and engine agree after %d steps" % count)
		print("BENCH 16 regions %d steps: %d us; calendar: %d us" % [count, Time.get_ticks_usec() - started, calendar_elapsed])
	print("Clock tests: %d failures" % failures)
	quit(1 if failures else 0)
