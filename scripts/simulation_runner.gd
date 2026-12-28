extends Node

const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const SpeedConfig = preload("res://scripts/simulation/simulation_speed_config.gd")
const EventResolver = preload("res://scripts/simulation/next_investment_event_resolver.gd")
const DateFormat = preload("res://scripts/ui/region_info_view_model.gd")

var clock: Clock
var _engine
var _top_bar
var _country_id := ""
var _input_blocker: Callable
var _event_active := false
var _event_target: Dictionary = {}
var _event_target_region_name := ""
var _event_target_dirty := true
var _target_refresh_queued := false
var _event_countdown_refresh_queued := false
var _auto_pause_on_focus_lost := true
var _auto_pause_on_investment_completed := false
var _auto_pause_on_month_changed := false
var _last_observed_month := ""


func configure(engine, top_bar) -> Error:
	for binding in [["time_pause", KEY_SPACE], ["time_speed_1", KEY_1],
			["time_speed_2", KEY_2], ["time_speed_3", KEY_3],
			["time_speed_4", KEY_4], ["time_speed_5", KEY_5],
			["time_step", KEY_N], ["time_advance_event", KEY_E],
			["toggle_event_journal", KEY_J], ["map_home", KEY_HOME]]:
		if not InputMap.has_action(binding[0]):
			InputMap.add_action(binding[0])
		if InputMap.action_get_events(binding[0]).is_empty():
			var key := InputEventKey.new()
			key.physical_keycode = binding[1]
			InputMap.action_add_event(binding[0], key)
	clock = Clock.new()
	var error := clock.configure(engine)
	if error != OK:
		return error
	_engine = engine
	_country_id = engine.get_country_id()
	_last_observed_month = _month_key(engine.get_current_date())
	_top_bar = top_bar
	engine.date_changed.connect(_on_date_changed)
	engine.investment_started.connect(_on_investment_started)
	engine.investment_completed.connect(_on_investment_completed)
	engine.investment_report_created.connect(_on_investment_report_created)
	clock.pause_changed.connect(_top_bar.set_paused)
	clock.pause_changed.connect(_on_pause_changed)
	clock.speed_changed.connect(_top_bar.set_speed)
	_top_bar.pause_requested.connect(_toggle_pause)
	_top_bar.speed_adjust_requested.connect(_adjust_speed)
	_top_bar.step_requested.connect(_step)
	_top_bar.event_requested.connect(_toggle_event_scroll)
	_top_bar.set_game_date(engine.get_current_date())
	_top_bar.set_paused(clock.is_paused())
	_top_bar.set_speed(clock.get_speed())
	_top_bar.set_time_controls_enabled(true)
	set_process(not clock.is_paused())
	_event_target_dirty = true
	_refresh_event_target(true)
	return OK


func set_input_blocker(blocker: Callable) -> void:
	_input_blocker = blocker


func set_auto_pause_options(options: Dictionary) -> void:
	_auto_pause_on_focus_lost = bool(options.get("focus_lost", true))
	_auto_pause_on_investment_completed = bool(options.get("investment_completed", false))
	_auto_pause_on_month_changed = bool(options.get("month_changed", false))


func interrupt_event_scroll(message: String = "Przewijanie zatrzymano.") -> void:
	if _event_active:
		_stop_event_scroll(message)


## Stop event scrolling from Escape when no higher-priority UI needs to close.
func handle_escape() -> bool:
	if not _event_active:
		return false
	_stop_event_scroll("Przewijanie zatrzymano.")
	return true


## Rebuild time and event controls after a successful campaign restore.
func synchronize_after_load() -> void:
	if clock == null or _engine == null or _top_bar == null:
		return
	_last_observed_month = _month_key(_engine.get_current_date())
	_event_active = false
	_event_target.clear()
	_event_target_region_name = ""
	_event_target_dirty = true
	_target_refresh_queued = false
	_top_bar.set_event_scroll(false)
	if _top_bar.has_method("clear_event_status"):
		_top_bar.clear_event_status()
	_top_bar.set_game_date(_engine.get_current_date())
	_top_bar.set_paused(clock.is_paused())
	_refresh_event_target(true)


func _is_input_blocked() -> bool:
	return not _input_blocker.is_null() and bool(_input_blocker.call())


func _on_pause_changed(paused: bool) -> void:
	set_process(not paused)


func _process(delta: float) -> void:
	if clock == null:
		return
	if _is_input_blocked():
		if _event_active:
			_stop_event_scroll("Przewijanie zatrzymano przed menu zapisu.")
		else:
			clock.set_paused(true)
		return
	if _event_active:
		_advance_event_scroll()
		return
	var result: Dictionary = clock.advance(delta)
	if not result.success:
		push_error("Simulation clock error: %s" % result.error)
		return
	_refresh_event_target()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and clock != null and _auto_pause_on_focus_lost:
		if _event_active:
			_stop_event_scroll("Przewijanie zatrzymano po utracie fokusu.")
		else:
			clock.set_paused(true)


func _input(event: InputEvent) -> void:
	if clock == null or _is_input_blocked() or not event is InputEventKey or not event.pressed or event.echo:
		return
	var viewport := get_viewport()
	var focus = viewport.gui_get_focus_owner() if viewport != null else null
	if focus is LineEdit or focus is TextEdit:
		return
	if event.is_action_pressed("time_pause"):
		_toggle_pause()
	elif event.is_action_pressed("time_speed_1"):
		_choose_speed(1)
	elif event.is_action_pressed("time_speed_2"):
		_choose_speed(2)
	elif event.is_action_pressed("time_speed_3"):
		_choose_speed(3)
	elif event.is_action_pressed("time_speed_4"):
		_choose_speed(4)
	elif event.is_action_pressed("time_speed_5"):
		_choose_speed(4)
	elif event.is_action_pressed("time_advance_event"):
		_toggle_event_scroll()
	elif event.is_action_pressed("time_step"):
		_step()
	else:
		return
	# SimulationRunner consumes these shortcuts, so close the menu here as well
	# as in Main to cover either _input callback order in the scene tree.
	if _top_bar != null and _top_bar.has_method("close_navigation_menu"):
		_top_bar.close_navigation_menu()
	if viewport != null:
		viewport.set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _event_active and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE:
		handle_escape()
		var viewport := get_viewport()
		if viewport != null:
			viewport.set_input_as_handled()


func _toggle_pause() -> void:
	if _is_input_blocked():
		return
	if _event_active:
		_stop_event_scroll("Przewijanie zatrzymano.")
		return
	clock.set_paused(not clock.is_paused())


func _choose_speed(speed: int) -> void:
	if _is_input_blocked():
		return
	if clock.set_speed(speed) != OK:
		return
	if _event_active:
		_stop_event_scroll("Przewijanie zatrzymano po wyborze prędkości.")
	clock.set_paused(false)


func _adjust_speed(speed: int) -> void:
	if _is_input_blocked() or clock.set_speed(speed) != OK:
		return
	var remain_paused := clock.is_paused()
	if _event_active:
		remain_paused = false
		_stop_event_scroll("Przewijanie zatrzymano po zmianie zwykłej prędkości.")
	clock.set_paused(remain_paused)


func _step() -> void:
	if not _is_input_blocked() and not _event_active and clock.is_paused():
		var result: Dictionary = clock.advance_one_day()
		if not result.success:
			push_error("Simulation step error: %s" % result.error)
			return
		_refresh_event_target()


func _toggle_event_scroll() -> void:
	if _is_input_blocked():
		return
	if _event_active:
		_stop_event_scroll("Przewijanie zatrzymano.")
		return
	_refresh_event_target(true)
	if not _event_target.get("available", false):
		_top_bar.set_event_scroll(false, {}, "", "Brak aktywnych inwestycji do ukończenia.")
		_refresh_event_target(true)
		return
	_event_active = true
	clock.set_paused(false)
	_update_event_status()


func _advance_event_scroll() -> void:
	if _event_target_dirty:
		_refresh_event_target(true)
	if not _event_target.get("available", false):
		_stop_event_scroll("Nie znaleziono oczekującej inwestycji.")
		return
	var current_date: String = _engine.get_current_date()
	var target_date: String = _event_target.target_date
	var days_remaining := EventResolver.days_between(current_date, target_date)
	if days_remaining <= 0:
		_stop_event_scroll("Oczekiwane wydarzenie nie wystąpiło.")
		return
	_event_target.days_remaining = days_remaining
	_update_event_status()
	var result: Dictionary = clock.advance_event_days(days_remaining)
	if not result.success:
		_stop_event_scroll("Przewijanie zatrzymano z powodu błędu kroku symulacji.")
		return
	if _engine.get_current_date() == target_date:
		if _has_all_target_reports(_event_target):
			var count: int = _event_target.order_count
			var report_word := _count_word(count, "raport", "raporty", "raportów")
			_stop_event_scroll("%d %s · %s" % [count, report_word, DateFormat.format_date(target_date)])
		else:
			_stop_event_scroll("Oczekiwana data minęła bez raportu inwestycji.")
		return
	if _event_target_dirty:
		_refresh_event_target(true)
	else:
		_event_target.days_remaining = EventResolver.days_between(_engine.get_current_date(), target_date)
		_update_event_status()


func _has_all_target_reports(target: Dictionary) -> bool:
	if _engine.has_method("has_all_investment_completion_reports"):
		return _engine.has_all_investment_completion_reports(target.order_ids, target.target_date)
	if target.get("order_ids", []).is_empty():
		return false
	var required: Dictionary = {}
	for order_id in target.order_ids:
		required[order_id] = true
	for report in _engine.get_investment_completion_reports():
		if report.get("completion_date") == target.target_date and required.has(report.get("order_id", "")):
			required.erase(report.order_id)
			if required.is_empty():
				return true
	return required.is_empty()


func _stop_event_scroll(message: String) -> void:
	if not _event_active:
		return
	_event_active = false
	_event_target_dirty = true
	clock.set_paused(true)
	_top_bar.set_event_scroll(false, {}, "", message)
	_refresh_event_target(true)


func _update_event_status() -> void:
	_event_target_region_name = _region_names_for_target(_event_target)
	_top_bar.set_event_scroll(true, _event_target, _event_target_region_name)


func _region_names_for_target(target: Dictionary) -> String:
	var names: Array[String] = []
	for region_id in target.get("region_ids", []):
		var name := ""
		if _engine.has_method("get_region_name"):
			name = str(_engine.get_region_name(region_id)).strip_edges()
		if name.is_empty():
			name = str(region_id)
		names.append(name)
	if names.is_empty():
		var fallback := str(target.get("region_id", ""))
		return fallback
	return ", ".join(names)


func _refresh_event_target(force: bool = false) -> void:
	if _top_bar == null or (not force and not _event_target_dirty):
		return
	if _event_active and not force:
		return
	_event_target_dirty = false
	_event_target = EventResolver.resolve(_engine, _country_id)
	_event_target_region_name = _region_names_for_target(_event_target)
	if _event_active:
		if not _event_target.get("available", false):
			_stop_event_scroll("Nie znaleziono oczekującej inwestycji.")
		else:
			_update_event_status()
	else:
		_top_bar.set_event_target(_event_target, _event_target_region_name)


func _update_event_target_countdown() -> void:
	if _event_active or not _event_target.get("available", false):
		return
	var days_remaining := EventResolver.days_between(_engine.get_current_date(),
		str(_event_target.get("target_date", "")))
	if days_remaining < 1:
		return
	_event_target.days_remaining = days_remaining
	_top_bar.set_event_target(_event_target, _event_target_region_name)


func _queue_event_target_refresh() -> void:
	_event_target_dirty = true
	if _event_active or _target_refresh_queued or not is_inside_tree():
		return
	_target_refresh_queued = true
	call_deferred("_refresh_queued_event_target")


func _refresh_queued_event_target() -> void:
	_target_refresh_queued = false
	_refresh_event_target()


func _count_word(count: int, singular: String, few: String, many: String) -> String:
	if count == 1:
		return singular
	var last_two_digits := posmod(count, 100)
	return few if posmod(count, 10) in [2, 3, 4] and last_two_digits not in [12, 13, 14] else many


func _on_date_changed(date: String) -> void:
	_top_bar.set_game_date(date)
	var current_month := _month_key(date)
	var month_changed := not _last_observed_month.is_empty() \
		and not current_month.is_empty() and current_month != _last_observed_month
	_last_observed_month = current_month
	if month_changed and _auto_pause_on_month_changed:
		_pause_for_automatic_event("Pauza automatyczna · rozpoczął się nowy miesiąc.")
	if _event_countdown_refresh_queued:
		return
	_event_countdown_refresh_queued = true
	call_deferred("_flush_event_countdown_refresh")


func _flush_event_countdown_refresh() -> void:
	_event_countdown_refresh_queued = false
	_update_event_target_countdown()


func _on_investment_started(_order: Dictionary) -> void:
	_queue_event_target_refresh()


func _on_investment_completed(_order: Dictionary) -> void:
	_queue_event_target_refresh()
	if _auto_pause_on_investment_completed:
		_pause_for_automatic_event("Pauza automatyczna · ukończono inwestycję.")


func _on_investment_report_created(_report: Dictionary) -> void:
	_queue_event_target_refresh()


func _pause_for_automatic_event(message: String) -> void:
	if _event_active:
		_stop_event_scroll(message)
	elif clock != null:
		clock.set_paused(true)


func _month_key(date: String) -> String:
	return date.substr(0, 7) if date.length() >= 7 else ""
