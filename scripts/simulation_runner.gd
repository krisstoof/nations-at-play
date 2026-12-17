extends Node

const Clock = preload("res://scripts/simulation/simulation_clock.gd")
var clock: Clock
var _top_bar
var _input_blocker: Callable


func configure(engine, top_bar) -> Error:
	for binding in [["time_pause", KEY_SPACE], ["time_speed_1", KEY_1], ["time_speed_2", KEY_2], ["time_speed_4", KEY_3], ["time_step", KEY_N]]:
		if not InputMap.has_action(binding[0]):
			InputMap.add_action(binding[0])
			var key := InputEventKey.new()
			key.physical_keycode = binding[1]
			InputMap.action_add_event(binding[0], key)
	clock = Clock.new()
	var error := clock.configure(engine)
	if error != OK:
		return error
	_top_bar = top_bar
	engine.date_changed.connect(_top_bar.set_game_date)
	clock.pause_changed.connect(_top_bar.set_paused)
	clock.speed_changed.connect(_top_bar.set_speed)
	_top_bar.pause_requested.connect(_toggle_pause)
	_top_bar.speed_requested.connect(_choose_speed)
	_top_bar.step_requested.connect(_step)
	_top_bar.set_game_date(engine.get_current_date())
	_top_bar.set_paused(clock.is_paused())
	_top_bar.set_speed(clock.get_speed())
	_top_bar.set_time_controls_enabled(true)
	return OK


func set_input_blocker(blocker: Callable) -> void:
	_input_blocker = blocker


func _is_input_blocked() -> bool:
	return not _input_blocker.is_null() and bool(_input_blocker.call())


func _process(delta: float) -> void:
	if clock != null:
		if _is_input_blocked():
			clock.set_paused(true)
			return
		var result: Dictionary = clock.advance(delta)
		if not result.success:
			push_error("Simulation clock error: %s" % result.error)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and clock != null:
		clock.set_paused(true)


func _input(event: InputEvent) -> void:
	if clock == null or _is_input_blocked() or not event is InputEventKey or not event.pressed or event.echo:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	if event.is_action_pressed("time_pause"):
		_toggle_pause()
	elif event.is_action_pressed("time_speed_1"):
		_choose_speed(1)
	elif event.is_action_pressed("time_speed_2"):
		_choose_speed(2)
	elif event.is_action_pressed("time_speed_4"):
		_choose_speed(4)
	elif event.is_action_pressed("time_step"):
		_step()
	else:
		return
	get_viewport().set_input_as_handled()


func _toggle_pause() -> void:
	if not _is_input_blocked():
		clock.set_paused(not clock.is_paused())


func _choose_speed(speed: int) -> void:
	if _is_input_blocked():
		return
	if clock.set_speed(speed) == OK:
		clock.set_paused(false)


func _step() -> void:
	if not _is_input_blocked() and clock.is_paused():
		var result: Dictionary = clock.advance_one_day()
		if not result.success:
			push_error("Simulation step error: %s" % result.error)
