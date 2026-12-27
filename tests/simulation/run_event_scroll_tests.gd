extends SceneTree

const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const Runner = preload("res://scripts/simulation_runner.gd")
const Fixture = preload("res://tests/fixtures/m2_loop_fixture.gd")
const Resolver = preload("res://scripts/simulation/next_investment_event_resolver.gd")
const SpeedConfig = preload("res://scripts/simulation/simulation_speed_config.gd")

class TestTopBar:
	extends Node
	signal pause_requested
	signal speed_adjust_requested(speed: int)
	signal step_requested
	signal event_requested
	var paused := true
	var speed := 1
	var event_available := false
	var event_active := false
	var event_status := ""
	var enabled := false
	var target_days_remaining := 0
	func set_game_date(_date: String) -> void: pass
	func set_paused(value: bool) -> void: paused = value
	func set_speed(value: int) -> void: speed = value
	func set_time_controls_enabled(value: bool) -> void: enabled = value
	func set_event_target(target: Dictionary, _region_name: String = "") -> void: event_available = target.get("available", false)
	func set_event_scroll(active: bool, _target: Dictionary = {}, _region_name: String = "", message: String = "") -> void:
		event_active = active
		event_status = message
		if active:
			target_days_remaining = int(_target.get("days_remaining", 0))
	func clear_event_status() -> void: event_status = ""


class TestEngine:
	extends RefCounted
	signal date_changed(date: String)
	signal investment_started(order: Dictionary)
	signal investment_completed(order: Dictionary)
	signal investment_report_created(report: Dictionary)
	var current_date := "2025-01-01"
	var orders: Array = []
	var reports: Array[Dictionary] = []
	var step_fails := false
	var active_investment_reads := 0
	var step_count := 0
	func is_initialized() -> bool: return true
	func get_country_id() -> String: return "T"
	func get_current_date() -> String: return current_date
	func get_active_investments(_country_id: String) -> Array:
		active_investment_reads += 1
		return orders.duplicate(true)
	func get_investment_completion_reports() -> Array[Dictionary]: return reports.duplicate(true)
	func step() -> Dictionary:
		if step_fails:
			return {"success": false, "error": ERR_INVALID_DATA}
		step_count += 1
		current_date = "2025-01-02"
		orders.clear()
		date_changed.emit(current_date)
		return {"success": true, "error": OK}

var failures := 0


func _initialize() -> void:
	_test_empty_and_single_event()
	_test_resolver_progress_and_determinism()
	_test_runner_avoids_repeated_event_search()
	_test_atomic_same_day_reports()
	_test_interrupt_restart_and_speed()
	_test_event_scroll_preserves_clock_backlog()
	_test_retarget_earlier_event()
	_test_staggered_and_next_day_events()
	_test_calendar_boundaries()
	_test_lost_target_and_focus()
	_test_auto_pause_options()
	_test_invalid_target_and_missing_report()
	print("Event scroll tests: %d failures" % failures)
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)


func make_runner(engine) -> Dictionary:
	var runner := Runner.new()
	var top_bar := TestTopBar.new()
	root.add_child(top_bar)
	root.add_child(runner)
	check(runner.configure(engine, top_bar) == OK, "runner configured")
	return {"runner": runner, "top_bar": top_bar}


func _start_investment(engine, region_id: String, scale: String = "SMALL") -> bool:
	return engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": region_id, "scale": scale}).success


func _test_empty_and_single_event() -> void:
	var engine = Fixture.make_engine()
	var pair: Dictionary = make_runner(engine)
	var runner: Runner = pair.runner
	var top_bar: TestTopBar = pair.top_bar
	var date_before: String = engine.get_current_date()
	check(not Resolver.resolve(engine, Fixture.COUNTRY_ID).available and not top_bar.event_available,
		"no investments means no event target")
	runner._toggle_event_scroll()
	check(engine.get_current_date() == date_before and engine.get_step_index() == 0 and runner.clock.is_paused(),
		"request with no event does not advance the date")
	check(_start_investment(engine, Fixture.INVESTMENT_REGION), "single investment starts")
	var target: Dictionary = Resolver.resolve(engine, Fixture.COUNTRY_ID)
	check(target.available and target.target_date == "2025-01-31" and target.days_remaining == 30
		and target.order_count == 1 and target.region_id == Fixture.INVESTMENT_REGION,
		"single earliest investment resolves with region and date")
	runner._toggle_event_scroll()
	for _frame in 5:
		runner._process(0.016)
	check(engine.get_current_date() == "2025-01-31" and engine.get_step_index() == 30
		and engine.get_investment_completion_reports().size() == 1,
		"single investment stops on its report date without an extra day")
	check(runner.clock.is_paused() and runner.clock.get_speed() == SpeedConfig.DEFAULT_LEVEL and not runner._event_active,
		"automatic event stop pauses and retains normal speed")
	runner.queue_free()
	top_bar.queue_free()


func _test_atomic_same_day_reports() -> void:
	var engine = Fixture.make_engine()
	check(_start_investment(engine, Fixture.ZERO_REGION) and _start_investment(engine, Fixture.INVESTMENT_REGION),
		"same-day investments start")
	var pair: Dictionary = make_runner(engine)
	var runner: Runner = pair.runner
	var target: Dictionary = Resolver.resolve(engine, Fixture.COUNTRY_ID)
	check(runner._count_word(1, "raport", "raporty", "raportów") == "raport"
		and runner._count_word(22, "raport", "raporty", "raportów") == "raporty"
		and runner._count_word(14, "raport", "raporty", "raportów") == "raportów",
		"completion status uses correct Polish singular and plural forms")
	check(target.order_count == 2 and target.order_ids == ["investment-00000001", "investment-00000002"],
		"same-date orders are sorted deterministically")
	runner._toggle_event_scroll()
	for _frame in 5:
		runner._process(0.016)
	var reports: Array = engine.get_investment_completion_reports()
	check(engine.get_current_date() == "2025-01-31" and reports.size() == 2,
		"both same-day investment reports exist before the scroll stops")
	check(reports[0].order_id == target.order_ids[0] and reports[1].order_id == target.order_ids[1]
		and runner.clock.is_paused(), "same-day completion order is deterministic and automatically paused")
	var reference = Fixture.make_engine()
	_start_investment(reference, Fixture.ZERO_REGION)
	_start_investment(reference, Fixture.INVESTMENT_REGION)
	for _day in 30:
		reference.step()
	check(engine.export_save_state() == reference.export_save_state(),
		"event scroll produces exact same domain state as manual daily steps")
	runner.queue_free()
	pair.top_bar.queue_free()


func _test_resolver_progress_and_determinism() -> void:
	var progressed_engine := TestEngine.new()
	progressed_engine.current_date = "2025-01-03"
	progressed_engine.orders = [{"order_id": "investment-00000001", "region_id": "R01",
		"start_date": "2025-01-01", "end_date": "2025-01-31",
		"duration_days": 30, "completed_days": 2}]
	var progressed: Dictionary = Resolver.resolve(progressed_engine, "T")
	check(progressed.get("available", false) and progressed.days_remaining == 28,
		"resolver derives remaining days from completed project progress")
	progressed_engine.orders[0].completed_days = 1
	var inconsistent: Dictionary = Resolver.resolve(progressed_engine, "T")
	check(not inconsistent.get("available", false) and inconsistent.reason == "invalid_target",
		"resolver rejects inconsistent progress and date data")
	var tied_engine = Fixture.make_engine()
	check(_start_investment(tied_engine, Fixture.ZERO_REGION)
		and _start_investment(tied_engine, Fixture.INVESTMENT_REGION),
		"determinism fixture starts same-date investments")
	var first: Dictionary = Resolver.resolve(tied_engine, Fixture.COUNTRY_ID)
	var repeat_result: Dictionary = Resolver.resolve(tied_engine, Fixture.COUNTRY_ID)
	check(first.available and first.target_date == repeat_result.target_date
		and first.order_ids == repeat_result.order_ids and first.region_ids == repeat_result.region_ids,
		"optimized resolver returns deterministic same-date target ordering")


func _test_runner_avoids_repeated_event_search() -> void:
	var engine := TestEngine.new()
	engine.orders = [{"order_id": "investment-00000001", "region_id": "R01",
		"start_date": "2025-01-01", "end_date": "2025-01-31",
		"duration_days": 30, "completed_days": 0}]
	var pair: Dictionary = make_runner(engine)
	var runner: Runner = pair.runner
	var top_bar: TestTopBar = pair.top_bar
	check(not runner.is_processing(),
		"paused campaign disables the simulation process callback")
	var reads_before: int = engine.active_investment_reads
	runner._process(0.016)
	check(engine.active_investment_reads == reads_before,
		"paused rendering does not rerun the investment target resolver")
	runner._toggle_event_scroll()
	check(runner.is_processing(), "running campaign enables the simulation process callback")
	reads_before = engine.active_investment_reads
	runner._process(0.016)
	check(engine.active_investment_reads == reads_before and runner._event_active
		and top_bar.target_days_remaining == 29,
		"event frame updates the countdown without repeating a full investment search")
	var stopped_step: int = engine.step_count
	runner.interrupt_event_scroll()
	check(not runner.is_processing(), "paused campaign disables the process callback after event scroll")
	runner._process(0.016)
	check(engine.step_count == stopped_step and runner.clock.is_paused(),
		"stopping the event scroll does not advance another day")
	runner.queue_free()
	top_bar.queue_free()


func _test_interrupt_restart_and_speed() -> void:
	var engine = Fixture.make_engine()
	_start_investment(engine, Fixture.INVESTMENT_REGION, "MEDIUM")
	var pair: Dictionary = make_runner(engine)
	var runner: Runner = pair.runner
	runner.clock.set_speed(4)
	runner._toggle_event_scroll()
	runner._process(0.016)
	check(engine.get_step_index() == 8 and runner._event_active, "event travel is capped to one responsive frame batch")
	var saved_simulation: Dictionary = engine.export_save_state()
	var saved_clock: Dictionary = runner.clock.export_save_state()
	check(not saved_clock.has("event_scroll"), "event controller is absent from save data")
	var loaded_engine = Fixture.make_engine()
	var loaded_clock := Clock.new()
	loaded_clock.configure(loaded_engine)
	check(loaded_engine.restore_save_state(saved_simulation) == OK
		and loaded_clock.restore_save_state(saved_clock) == OK and loaded_clock.is_paused(),
		"mid-event save restores the campaign paused without event mode")
	runner._toggle_event_scroll()
	check(runner.clock.is_paused() and not runner._event_active and engine.get_step_index() == 8,
		"repeating event action interrupts without rollback")
	runner._toggle_event_scroll()
	while runner._event_active:
		runner._process(0.016)
	for _day in 82:
		loaded_engine.step()
	check(engine.get_current_date() == "2025-04-01" and engine.get_step_index() == 90
		and runner.clock.get_speed() == 4 and runner.clock.is_paused(),
		"restarted scroll reaches the original target and retains normal speed")
	check(engine.export_save_state() == loaded_engine.export_save_state(),
		"interrupted scroll and paused mid-investment load match manual continuation")
	var shortcuts_engine = Fixture.make_engine()
	_start_investment(shortcuts_engine, Fixture.INVESTMENT_REGION)
	var shortcuts_pair: Dictionary = make_runner(shortcuts_engine)
	var shortcuts_runner: Runner = shortcuts_pair.runner
	var event_key := InputEventKey.new()
	event_key.physical_keycode = KEY_E
	event_key.pressed = true
	shortcuts_runner._input(event_key)
	check(shortcuts_runner._event_active, "E starts event scrolling")
	shortcuts_runner._process(0.016)
	var paused_date: String = shortcuts_engine.get_current_date()
	var space_key := InputEventKey.new()
	space_key.physical_keycode = KEY_SPACE
	space_key.pressed = true
	shortcuts_runner._input(space_key)
	check(not shortcuts_runner._event_active and shortcuts_runner.clock.is_paused()
		and shortcuts_engine.get_current_date() == paused_date, "Space interrupts and pauses event scrolling")
	shortcuts_runner._input(event_key)
	shortcuts_runner._choose_speed(4)
	check(not shortcuts_runner._event_active and not shortcuts_runner.clock.is_paused()
		and shortcuts_runner.clock.get_speed() == 4, "normal speed selection interrupts and resumes at that speed")
	shortcuts_runner._input(event_key)
	var date_before_adjust: String = shortcuts_engine.get_current_date()
	shortcuts_runner._adjust_speed(2)
	check(not shortcuts_runner._event_active and not shortcuts_runner.clock.is_paused()
		and shortcuts_runner.clock.get_speed() == 2
		and shortcuts_engine.get_current_date() == date_before_adjust,
		"speed adjustment interrupts event scrolling without an extra day and resumes normal time")
	shortcuts_runner._input(event_key)
	var escape_key := InputEventKey.new()
	escape_key.keycode = KEY_ESCAPE
	escape_key.pressed = true
	var step_before_escape: int = shortcuts_engine.get_step_index()
	shortcuts_runner._unhandled_input(escape_key)
	check(not shortcuts_runner._event_active and shortcuts_runner.clock.is_paused()
		and shortcuts_engine.get_step_index() == step_before_escape,
		"unhandled Escape interrupts without adding a day and pauses event scrolling")
	var focus_engine = Fixture.make_engine()
	_start_investment(focus_engine, Fixture.INVESTMENT_REGION)
	var focus_pair: Dictionary = make_runner(focus_engine)
	focus_pair.runner._toggle_event_scroll()
	focus_pair.runner.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(not focus_pair.runner._event_active and focus_pair.runner.clock.is_paused()
		and focus_engine.get_step_index() == 0, "focus loss interrupts event travel immediately")
	runner.queue_free()
	pair.top_bar.queue_free()
	shortcuts_runner.queue_free()
	shortcuts_pair.top_bar.queue_free()
	focus_pair.runner.queue_free()
	focus_pair.top_bar.queue_free()


func _test_event_scroll_preserves_clock_backlog() -> void:
	var engine = Fixture.make_engine()
	_start_investment(engine, Fixture.INVESTMENT_REGION, "MEDIUM")
	var pair: Dictionary = make_runner(engine)
	var runner: Runner = pair.runner
	runner.clock.set_speed(4)
	runner.clock.set_paused(false)
	runner.clock.advance(8.0001)
	runner.clock.set_paused(true)
	var accumulated_before: int = runner.clock.get_accumulated_usec()
	var fraction_before: float = runner.clock.get_fractional_usec()
	check(engine.get_step_index() == 8 and accumulated_before > Clock.DAY_USEC,
		"regular clock retains backlog after the per-frame step cap")
	runner._toggle_event_scroll()
	runner._process(0.016)
	check(engine.get_step_index() == 16 and runner.clock.get_accumulated_usec() == accumulated_before
		and is_equal_approx(runner.clock.get_fractional_usec(), fraction_before),
		"event travel does not consume normal-speed backlog or fractional time")
	runner._toggle_event_scroll()
	check(runner.clock.get_accumulated_usec() == accumulated_before
		and is_equal_approx(runner.clock.get_fractional_usec(), fraction_before),
		"interrupting event travel preserves the exact normal-clock remainder")
	runner._toggle_event_scroll()
	while runner._event_active:
		runner._process(0.016)
	var reference = Fixture.make_engine()
	_start_investment(reference, Fixture.INVESTMENT_REGION, "MEDIUM")
	for _day in 90:
		reference.step()
	check(engine.get_step_index() == 90 and engine.get_current_date() == "2025-04-01"
		and runner.clock.is_paused() and runner.clock.get_accumulated_usec() == accumulated_before
		and is_equal_approx(runner.clock.get_fractional_usec(), fraction_before),
		"completed event leaves ordinary clock remainder untouched and pauses")
	check(engine.export_save_state() == reference.export_save_state(),
		"event scroll with ordinary-clock backlog matches manual daily steps")
	runner.queue_free()
	pair.top_bar.queue_free()


func _test_retarget_earlier_event() -> void:
	var engine = Fixture.make_engine()
	_start_investment(engine, Fixture.INVESTMENT_REGION, "MEDIUM")
	var pair: Dictionary = make_runner(engine)
	var runner: Runner = pair.runner
	runner._toggle_event_scroll()
	runner._process(0.016)
	check(engine.get_current_date() == "2025-01-09" and runner._event_target.target_date == "2025-04-01",
		"long event starts with its later target")
	check(_start_investment(engine, Fixture.ZERO_REGION, "SMALL"), "earlier target investment starts during scroll")
	runner._process(0.016)
	check(runner._event_active and runner._event_target.target_date == "2025-02-08"
		and runner._event_target.region_id == Fixture.ZERO_REGION,
		"active scroll retargets a newly created earlier completion")
	while runner._event_active:
		runner._process(0.016)
	check(engine.get_current_date() == "2025-02-08" and engine.get_step_index() == 38
		and engine.get_investment_completion_reports().size() == 1,
		"retargeted scroll stops on the earlier report and leaves later order active")
	runner.queue_free()
	pair.top_bar.queue_free()


func _test_staggered_and_next_day_events() -> void:
	var engine = Fixture.make_engine()
	_start_investment(engine, Fixture.ZERO_REGION, "SMALL")
	_start_investment(engine, Fixture.INVESTMENT_REGION, "MEDIUM")
	var pair: Dictionary = make_runner(engine)
	var runner: Runner = pair.runner
	var first_target: Dictionary = Resolver.resolve(engine, Fixture.COUNTRY_ID)
	check(first_target.available and first_target.target_date == "2025-01-31"
		and first_target.order_count == 1, "staggered investments choose the earliest due date only")
	runner._toggle_event_scroll()
	while runner._event_active:
		runner._process(0.016)
	check(engine.get_current_date() == "2025-01-31"
		and engine.get_active_investment(Fixture.INVESTMENT_REGION).completed_days == 30,
		"first staggered event stops while the later project remains active")
	var later_target: Dictionary = Resolver.resolve(engine, Fixture.COUNTRY_ID)
	check(later_target.available and later_target.target_date == "2025-04-01"
		and later_target.days_remaining == 60, "next event resolves after the first report")
	runner._toggle_event_scroll()
	while runner._event_active:
		runner._process(0.016)
	check(engine.get_current_date() == "2025-04-01" and engine.get_step_index() == 90
		and engine.get_investment_completion_reports().size() == 2,
		"second staggered event stops on its own date")
	runner.queue_free()
	pair.top_bar.queue_free()

	var next_day_engine = Fixture.make_engine()
	_start_investment(next_day_engine, Fixture.INVESTMENT_REGION)
	for _day in 29:
		next_day_engine.step()
	var next_target: Dictionary = Resolver.resolve(next_day_engine, Fixture.COUNTRY_ID)
	check(next_target.available and next_target.days_remaining == 1
		and next_target.target_date == "2025-01-31", "one-day-away investment target resolves without overshooting")
	var next_pair: Dictionary = make_runner(next_day_engine)
	next_pair.runner._toggle_event_scroll()
	next_pair.runner._process(0.016)
	check(next_day_engine.get_current_date() == "2025-01-31" and next_day_engine.get_step_index() == 30
		and not next_pair.runner._event_active, "next-day event completes with exactly one step")
	next_pair.runner.queue_free()
	next_pair.top_bar.queue_free()


func _test_calendar_boundaries() -> void:
	for pair in [["2024-01-30", "2024-02-29"], ["2024-12-02", "2025-01-01"]]:
		var engine = Fixture.make_engine(false, pair[0])
		check(_start_investment(engine, Fixture.INVESTMENT_REGION), "calendar boundary project starts")
		var target: Dictionary = Resolver.resolve(engine, Fixture.COUNTRY_ID)
		check(target.available and target.target_date == pair[1] and target.days_remaining == 30,
			"month, year and leap-year target resolves to %s" % pair[1])
		var pair_runner: Dictionary = make_runner(engine)
		var events: Array[String] = []
		engine.date_changed.connect(func(_date): events.append("date"))
		engine.month_closed.connect(func(_summary): events.append("month"))
		engine.year_closed.connect(func(_year): events.append("year"))
		pair_runner.runner._toggle_event_scroll()
		while pair_runner.runner._event_active:
			pair_runner.runner._process(0.016)
		check(engine.get_current_date() == pair[1] and engine.get_investment_completion_reports().size() == 1,
			"event scroll completes correctly at calendar boundary %s" % pair[1])
		check(not events.is_empty() and events[0] == "date" and events.has("month")
			and (pair[1] != "2025-01-01" or events.has("year")),
			"normal month and year events stay ordered during event scroll")
		pair_runner.runner.queue_free()
		pair_runner.top_bar.queue_free()


func _test_lost_target_and_focus() -> void:
	var engine = Fixture.make_engine()
	_start_investment(engine, Fixture.INVESTMENT_REGION)
	var clean_state: Dictionary = Fixture.make_engine().export_save_state()
	var pair: Dictionary = make_runner(engine)
	var runner: Runner = pair.runner
	runner._toggle_event_scroll()
	check(engine.restore_save_state(clean_state) == OK, "load removes the active target atomically")
	runner.clock.set_paused(true)
	runner.synchronize_after_load()
	runner._process(0.016)
	check(not runner._event_active and runner.clock.is_paused() and engine.get_step_index() == 0,
		"lost target stops without advancing an unrelated date")
	var blocker := {"value": false}
	runner.set_input_blocker(Callable(self, "_is_blocked").bind(blocker))
	_start_investment(engine, Fixture.INVESTMENT_REGION)
	runner._toggle_event_scroll()
	blocker.value = true
	runner._process(0.016)
	check(not runner._event_active and runner.clock.is_paused() and engine.get_step_index() == 0,
		"opening save menu interrupts event mode without saving it")
	runner.queue_free()
	pair.top_bar.queue_free()


func _test_invalid_target_and_missing_report() -> void:
	var invalid_engine := TestEngine.new()
	invalid_engine.orders = [{"order_id": "invalid", "region_id": "R00", "start_date": "bad-date",
		"end_date": "2025-01-02", "duration_days": 1, "completed_days": 0}]
	var invalid: Dictionary = Resolver.resolve(invalid_engine, "T")
	check(not invalid.available and invalid.reason == "invalid_target", "malformed investment target is rejected")
	var missing_report_engine := TestEngine.new()
	missing_report_engine.orders = [{"order_id": "investment-test", "region_id": "R00",
		"start_date": "2025-01-01", "end_date": "2025-01-02", "duration_days": 1, "completed_days": 0}]
	var pair: Dictionary = make_runner(missing_report_engine)
	var runner: Runner = pair.runner
	runner._toggle_event_scroll()
	runner._process(0.016)
	check(not runner._event_active and runner.clock.is_paused()
		and missing_report_engine.get_current_date() == "2025-01-02"
		and pair.top_bar.event_status.contains("bez raportu"),
		"expected event date without a report stops without an extra day")
	var failed_engine := TestEngine.new()
	failed_engine.orders = missing_report_engine.orders.duplicate(true)
	failed_engine.step_fails = true
	var failed_pair: Dictionary = make_runner(failed_engine)
	failed_pair.runner._toggle_event_scroll()
	failed_pair.runner._process(0.016)
	check(not failed_pair.runner._event_active and failed_pair.runner.clock.is_paused()
		and failed_engine.get_current_date() == "2025-01-01",
		"event step error pauses without advancing the date")
	runner.queue_free()
	pair.top_bar.queue_free()
	failed_pair.runner.queue_free()
	failed_pair.top_bar.queue_free()


func _test_auto_pause_options() -> void:
	var engine := TestEngine.new()
	var pair: Dictionary = make_runner(engine)
	var runner: Runner = pair.runner
	runner.set_auto_pause_options({"focus_lost": false})
	runner.clock.set_paused(false)
	runner._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(not runner.clock.is_paused(), "disabled focus-loss pause keeps the clock running")
	runner.set_auto_pause_options({"focus_lost": true})
	runner._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(runner.clock.is_paused(), "enabled focus-loss pause stops the clock")

	runner.set_auto_pause_options({"focus_lost": false, "month_changed": false})
	runner.clock.set_paused(false)
	runner._on_date_changed("2025-01-02")
	check(not runner.clock.is_paused(), "disabled month-change pause leaves the clock running")
	runner.set_auto_pause_options({"focus_lost": false, "month_changed": true})
	runner._on_date_changed("2025-02-01")
	check(runner.clock.is_paused(), "enabled month-change pause stops on the new month")
	runner.set_auto_pause_options({"focus_lost": false, "month_changed": true})
	engine.current_date = "2026-02-01"
	runner.synchronize_after_load()
	runner.clock.set_paused(false)
	runner._on_date_changed("2026-02-02")
	check(not runner.clock.is_paused(),
		"loading a campaign resets the month-change pause baseline to its saved month")
	runner._on_date_changed("2026-03-01")
	check(runner.clock.is_paused(),
		"month-change pause still triggers after the first loaded month")

	runner.set_auto_pause_options({"focus_lost": false, "investment_completed": false})
	runner.clock.set_paused(false)
	runner._on_investment_completed({})
	check(not runner.clock.is_paused(), "disabled investment pause leaves the clock running")
	runner.set_auto_pause_options({"focus_lost": false, "investment_completed": true})
	runner._on_investment_completed({})
	check(runner.clock.is_paused(), "enabled investment pause stops after completion")
	runner.queue_free()
	pair.top_bar.queue_free()


func _is_blocked(state: Dictionary) -> bool:
	return bool(state.value)
