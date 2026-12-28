extends SceneTree

const Calendar = preload("res://scripts/simulation/simulation_calendar.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const SpeedConfig = preload("res://scripts/simulation/simulation_speed_config.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const MAX_CLOCK_CATCH_UP_BATCHES := 8
var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)


func make_engine(start := "2025-01-01", investment_scale_overrides: Dictionary = {}):
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for i in 16:
		var id := "R%02d" % i
		catalog.add_region(Region.new(id, id, "PL", "PL", 1, id, Geometry.new("fixture", id, "EPSG:2180", "2025-01-01")))
	var engine := SimulationEngine.new()
	check(engine.initialize(catalog, {"scenario_id": "test", "country_id": "PL", "start_date": start,
		"admin_level": 1, "infrastructure_index": 25, "expected_region_count": 16},
		investment_scale_overrides) == OK, "initialize")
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
	check(clock.configure(engine) == OK and clock.is_paused()
		and clock.get_speed() == SpeedConfig.DEFAULT_LEVEL
		and is_equal_approx(clock.get_days_per_second(), 0.25),
		"clock starts paused at the slowest quarter-day-per-second level")
	check(clock.advance(10.0).steps == 0, "paused delta ignored")
	clock.set_paused(false)
	clock.advance(0.25)
	clock.set_paused(true)
	var before: int = engine.get_step_index()
	check(clock.advance_one_day().success and engine.get_step_index() == before + 1, "manual step")
	clock.set_speed(3)
	clock.set_paused(false)
	check(clock.advance(0.9375).steps == 1, "speed change preserves fractional day progress")
	check(not clock.advance_one_day().success, "manual step rejected while running")
	check(clock.set_speed(5) != OK and not clock.advance(-1.0).success and not clock.advance(INF).success and not clock.advance(NAN).success, "invalid inputs")
	for pair in [[1, 2], [2, 3], [4, 4]]:
		var migration_clock := Clock.new()
		migration_clock.configure(engine)
		var legacy_state := {"paused": false, "speed": pair[0], "day_usec": 2_000_000,
			"max_steps": 8, "accumulated_usec": 2_500_000, "fractional_usec": 0.5}
		check(Clock.is_valid_save_state(legacy_state)
			and migration_clock.restore_save_state(legacy_state) == OK,
			"legacy speed %d migrates" % pair[0])
		check(migration_clock.get_speed() == pair[1] and migration_clock.is_paused()
			and migration_clock.get_accumulated_usec() == 1_250_000
			and is_equal_approx(migration_clock.get_fractional_usec(), 0.25),
			"legacy progress and speed map %d to %d" % pair)
	for pair in [[1, 3], [2, 4], [3, 4], [4, 4], [5, 4]]:
		var migrated_clock := Clock.new()
		migrated_clock.configure(engine)
		var version_two_state := {"config_version": 2, "paused": false, "speed": pair[0],
			"day_usec": SpeedConfig.DAY_USEC, "max_steps": 8,
			"accumulated_usec": 250000, "fractional_usec": 0.5}
		check(Clock.is_valid_save_state(version_two_state)
			and migrated_clock.restore_save_state(version_two_state) == OK,
			"v2 speed %d migrates" % pair[0])
		check(migrated_clock.get_speed() == pair[1] and migrated_clock.is_paused()
			and migrated_clock.get_accumulated_usec() == 250000
			and is_equal_approx(migrated_clock.get_fractional_usec(), 0.5),
			"v2 speed maps to a supported rate without changing saved day progress")
	for pair in [[1, 3], [2, 4], [3, 4]]:
		var version_three_clock := Clock.new()
		version_three_clock.configure(engine)
		var version_three_state := {"config_version": 3, "paused": false, "speed": pair[0],
			"day_usec": SpeedConfig.DAY_USEC, "max_steps": 8,
			"accumulated_usec": 250000, "fractional_usec": 0.5}
		check(Clock.is_valid_save_state(version_three_state)
			and version_three_clock.restore_save_state(version_three_state) == OK
			and version_three_clock.get_speed() == pair[1]
			and version_three_clock.is_paused()
			and version_three_clock.get_accumulated_usec() == 250000
			and is_equal_approx(version_three_clock.get_fractional_usec(), 0.5),
			"v3 speed %d migrates to level %d without changing day progress" % pair)
	var current_clock_save: Dictionary = clock.export_save_state()
	check(current_clock_save.config_version == SpeedConfig.CONFIG_VERSION
		and Clock.is_valid_save_state(current_clock_save)
		and not current_clock_save.has("event_scroll"), "versioned clock save excludes transient event mode")
	var unsupported_clock_save: Dictionary = current_clock_save.duplicate(true)
	unsupported_clock_save.config_version = SpeedConfig.CONFIG_VERSION + 1
	check(not Clock.is_valid_save_state(unsupported_clock_save), "unknown clock configuration version rejected")
	clock.set_speed(4)
	check(clock.advance(10.0).steps == 8 and clock.advance(0.0).steps == 8, "backlog preserved")
	check(SpeedConfig.levels() == [1, 2, 3, 4]
		and [SpeedConfig.days_per_second(1), SpeedConfig.days_per_second(2),
			SpeedConfig.days_per_second(3), SpeedConfig.days_per_second(4)] == [0.25, 0.5, 1.0, 3.0]
		and SpeedConfig.rate_text(1) == "0,25 dnia/s"
		and SpeedConfig.rate_text(2) == "0,5 dnia/s"
		and SpeedConfig.rate_text(3) == "1 dzień/s"
		and SpeedConfig.rate_text(4) == "3 dni/s"
		and SpeedConfig.tooltip(1, "1") == "Poziom 1 · 0,25 dnia/s · klawisz 1"
		and not SpeedConfig.is_valid_level(5), "four fractional and whole-day rates have clear labels")
	for fps in [15, 30, 60, 120]:
		for speed in SpeedConfig.levels():
			var timed = make_engine()
			var fps_clock := Clock.new()
			fps_clock.configure(timed)
			fps_clock.set_speed(speed)
			fps_clock.set_paused(false)
			var rate := SpeedConfig.days_per_second(speed)
			for frame in fps * 4:
				fps_clock.advance(1.0 / fps)
				var elapsed_days := float(frame + 1) * rate / float(fps)
				var allowed_steps := int(floor(elapsed_days + 0.000001))
				check(timed.get_step_index() <= allowed_steps,
					"%d FPS speed %d never advances before its fractional day" % [fps, speed])
			var expected_days := roundi(rate * 4.0)
			_drain_clock_to_steps(fps_clock, timed, expected_days,
				"%d FPS speed %d four-second total" % [fps, speed])
	var long_engine = make_engine()
	var long_clock := Clock.new()
	long_clock.configure(long_engine)
	long_clock.set_speed(4)
	long_clock.set_paused(false)
	for i in 120 * 120:
		long_clock.advance(1.0 / 120.0)
	long_clock.advance(0.000001)
	var long_reference = make_engine()
	for i in 360:
		long_reference.step()
	check(long_engine.get_step_index() == 360 and long_engine.get_current_date() == long_reference.get_current_date(), "120 seconds at 120 FPS has no accumulated drift")
	for fps in [15, 30, 60, 120]:
		var duration_engine = make_engine("2025-12-30")
		var duration_clock := Clock.new()
		duration_clock.configure(duration_engine)
		duration_clock.set_speed(4)
		duration_clock.set_paused(false)
		var periods: Array[String] = []
		duration_engine.month_closed.connect(func(summary): periods.append("%04d-%02d" % [summary.year, summary.month]))
		duration_engine.year_closed.connect(func(year): periods.append(str(year)))
		for i in fps * 60:
			duration_clock.advance(1.0 / fps)
		_drain_clock_to_steps(duration_clock, duration_engine, 180,
			"60 seconds at %d FPS and 3 days/s" % fps)
		var date_reference = make_engine("2025-12-30")
		for i in 180:
			date_reference.step()
		check(duration_engine.get_current_date() == date_reference.get_current_date(), "accelerated calendar date at %d FPS" % fps)
		check(not periods.is_empty() and periods[0] == "2025-12" and periods[1] == "2025", "month and year events remain ordered at %d FPS" % fps)
	var early_engine = make_engine()
	var early_clock := Clock.new()
	early_clock.configure(early_engine)
	early_clock.set_speed(3)
	early_clock.set_paused(false)
	early_clock.advance(0.999999999)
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
		paused_clock.set_speed(3)
		var pause_callback := func(_value): paused_clock.set_paused(true)
		paused_engine.connect(event_name, pause_callback)
		paused_clock.set_paused(false)
		var paused_result: Dictionary = paused_clock.advance(10.0)
		check(paused_result.steps == 1 and paused_engine.get_current_date() == "2025-02-01" and paused_clock.is_paused() and paused_clock.get_accumulated_usec() == 9000000, "%s pauses backlog" % event_name)
		paused_engine.disconnect(event_name, pause_callback)
		paused_clock.set_paused(false)
		check(paused_clock.advance(0.0).steps == 8 and paused_engine.get_step_index() == 9, "%s resumes backlog" % event_name)
	var released_engine = make_engine()
	var surviving_reader = released_engine.get_reader()
	released_engine.step()
	var engine_reference: WeakRef = weakref(released_engine)
	released_engine = null
	check(engine_reference.get_ref() == null, "engine released without reference cycle")
	check(surviving_reader.get_current_date() == null and surviving_reader.get_step_index() == null, "reader reports unavailable clock after engine release")
	check(surviving_reader.get_active_region_ids().size() == 16, "reader keeps world data after engine release")
	for speed in SpeedConfig.levels():
		var timed = make_engine()
		var speed_clock := Clock.new()
		speed_clock.configure(timed)
		speed_clock.set_speed(speed)
		speed_clock.set_paused(false)
		var expected_days := roundi(SpeedConfig.days_per_second(speed) * 4.0)
		var initial_advance: Dictionary = speed_clock.advance(4.0)
		check(initial_advance.success, "speed level %d initial four-second advance" % speed)
		_drain_clock_to_steps(speed_clock, timed, expected_days, "speed level %d" % speed)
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
	for speed in SpeedConfig.levels():
		var session = make_engine()
		var session_clock := Clock.new()
		session_clock.configure(session)
		session_clock.set_speed(speed)
		session_clock.set_paused(false)
		for i in 40:
			session_clock.advance(1.0 / SpeedConfig.days_per_second(speed))
		comparisons.append([session.get_current_date(), session.get_step_index(), session.get_last_month_summary(), session.get_reader().aggregate_population("PL")])
	for index in range(1, comparisons.size()):
		check(comparisons[index] == comparisons[0], "same world at speed level %d" % (index + 1))
	var irregular = make_engine()
	var irregular_clock := Clock.new()
	irregular_clock.configure(irregular)
	irregular_clock.set_speed(3)
	irregular_clock.set_paused(false)
	for elapsed in [0.1, 0.3, 0.6, 1.0, 4.0]:
		irregular_clock.advance(elapsed)
	check(irregular.get_step_index() == 6, "irregular deltas preserve elapsed simulation days")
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


func _drain_clock_to_steps(clock, engine, expected_days: int, context: String) -> void:
	for _batch in MAX_CLOCK_CATCH_UP_BATCHES:
		var current_days: int = engine.get_step_index()
		if current_days >= expected_days:
			break
		var result: Dictionary = clock.advance(0.0)
		var advanced_days: int = engine.get_step_index() - current_days
		if not result.get("success", false) or advanced_days <= 0:
			check(false, "%s catch-up made no progress before day %d" % [context, expected_days])
			return
	check(engine.get_step_index() == expected_days,
		"%s reaches exactly %d days within %d bounded catch-up batches" % [
			context, expected_days, MAX_CLOCK_CATCH_UP_BATCHES])
