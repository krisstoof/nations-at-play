extends RefCounted

signal pause_changed(paused: bool)
signal speed_changed(speed: int)

const SpeedConfig = preload("res://scripts/simulation/simulation_speed_config.gd")
const CONFIG_VERSION := SpeedConfig.CONFIG_VERSION
const DAY_USEC := SpeedConfig.DAY_USEC
const MAX_STEPS_PER_FRAME := 8
const DEFAULT_FRAME_BUDGET_USEC := 5000
const MAX_ACCUMULATOR := 9000000000000000
# Floating-point conversion can land a few ulps below an integer microsecond.
# Carry any correction as a signed remainder, so it cannot accumulate as drift.
const CONVERSION_EPSILON_USEC := 0.0000001

var _engine
var _paused := true
var _speed := SpeedConfig.DEFAULT_LEVEL
var _day_usec := DAY_USEC
var _max_steps := MAX_STEPS_PER_FRAME
var _frame_budget_usec := DEFAULT_FRAME_BUDGET_USEC
var _accumulated := 0
var _fraction := 0.0


func configure(engine, max_steps: int = MAX_STEPS_PER_FRAME,
		frame_budget_usec: int = DEFAULT_FRAME_BUDGET_USEC) -> Error:
	if engine == null or not engine.is_initialized() or max_steps < 1 or max_steps > 1000 \
			or frame_budget_usec < 1 or frame_budget_usec > 1000000:
		return ERR_INVALID_PARAMETER
	_engine = engine
	_day_usec = DAY_USEC
	_max_steps = max_steps
	_frame_budget_usec = frame_budget_usec
	return OK


func is_paused() -> bool:
	return _paused


func get_speed() -> int:
	return _speed


func get_days_per_second() -> float:
	return SpeedConfig.days_per_second(_speed)


func get_accumulated_usec() -> int:
	return _accumulated


func get_fractional_usec() -> float:
	return _fraction


func export_save_state() -> Dictionary:
	return {"config_version": CONFIG_VERSION, "paused": _paused, "speed": _speed,
		"day_usec": _day_usec, "max_steps": _max_steps,
		"accumulated_usec": _accumulated, "fractional_usec": _fraction}


func can_restore_save_state(state: Dictionary) -> bool:
	return _engine != null and is_valid_save_state(state)


## Restore the exact day fraction and backlog but default to a safe paused state.
## Legacy speed choices are mapped explicitly while preserving the saved day fraction.
func restore_save_state(state: Dictionary) -> Error:
	if not can_restore_save_state(state):
		return ERR_INVALID_DATA
	var version := int(state.get("config_version", 1))
	var target_speed := int(state.speed)
	var restored_accumulated := int(state.accumulated_usec)
	var restored_fraction := float(state.fractional_usec)
	if version == 1:
		target_speed = {1: 2, 2: 3, 4: 4}[target_speed]
		var progress := (float(restored_accumulated) + restored_fraction) * float(DAY_USEC) / float(state.day_usec)
		restored_accumulated = int(floor(progress))
		restored_fraction = progress - float(restored_accumulated)
	elif version == 2:
		# v2 exposed 1, 3, 7, 15 and 30 days/second; map to the nearest available rate.
		target_speed = {1: 3, 2: 4, 3: 4, 4: 4, 5: 4}[target_speed]
	elif version == 3:
		# v3 exposed 1, 3 and 7 days/second; 7 caps at the new 3-day maximum.
		target_speed = {1: 3, 2: 4, 3: 4}[target_speed]
	set_speed(target_speed)
	_day_usec = DAY_USEC
	_max_steps = state.max_steps
	_accumulated = restored_accumulated
	_fraction = restored_fraction
	set_paused(true)
	return OK


static func is_valid_save_state(state: Dictionary) -> bool:
	var version: Variant = state.get("config_version", 1)
	if not version is int or version not in [1, 2, 3, CONFIG_VERSION]:
		return false
	var allowed_speeds: Array
	if version == 1:
		allowed_speeds = [1, 2, 4]
	elif version == 2:
		allowed_speeds = [1, 2, 3, 4, 5]
	elif version == 3:
		allowed_speeds = [1, 2, 3]
	else:
		allowed_speeds = SpeedConfig.levels()
	if not state.get("paused") is bool or not state.get("speed") is int \
			or state.speed not in allowed_speeds or not state.get("day_usec") is int \
			or state.day_usec < 1 or state.day_usec > 1000000000000000 \
			or (version >= 2 and state.day_usec != DAY_USEC) \
			or not state.get("max_steps") is int or state.max_steps < 1 or state.max_steps > 1000 \
			or not state.get("accumulated_usec") is int or state.accumulated_usec < 0 \
			or state.accumulated_usec > MAX_ACCUMULATOR \
			or not state.get("fractional_usec") is float or not is_finite(state.fractional_usec) \
			or state.fractional_usec < -1.0 or state.fractional_usec >= 1.0:
		return false
	if version == 1:
		var migrated_progress: float = (float(state.accumulated_usec) + state.fractional_usec) \
				* float(DAY_USEC) / float(state.day_usec)
		if not is_finite(migrated_progress) or migrated_progress < 0.0 \
				or migrated_progress > float(MAX_ACCUMULATOR):
			return false
	return true


func set_paused(value: bool) -> void:
	if _paused != value:
		_paused = value
		pause_changed.emit(value)


func set_speed(value: int) -> Error:
	if not SpeedConfig.is_valid_level(value):
		return ERR_INVALID_PARAMETER
	if _speed != value:
		_speed = value
		speed_changed.emit(value)
	return OK


func advance_one_day() -> Dictionary:
	if _engine == null:
		return {"success": false, "error": ERR_UNCONFIGURED}
	if not _paused:
		return {"success": false, "error": ERR_UNAVAILABLE}
	return _engine.step()


func advance(delta: float) -> Dictionary:
	if _engine == null:
		return {"success": false, "error": ERR_UNCONFIGURED, "steps": 0}
	if not is_finite(delta) or delta < 0.0:
		return {"success": false, "error": ERR_INVALID_PARAMETER, "steps": 0}
	if _paused:
		return {"success": true, "error": OK, "steps": 0}
	var added := delta * float(get_days_per_second()) * float(DAY_USEC) + _fraction
	if not is_finite(added) or added >= float(MAX_ACCUMULATOR - _accumulated):
		return {"success": false, "error": ERR_INVALID_DATA, "steps": 0}
	var whole := maxi(0, int(floor(added + CONVERSION_EPSILON_USEC)))
	_fraction = added - whole
	_accumulated += whole
	return _advance_accumulated_steps()


## Advance at most the requested number of complete days for event scrolling.
## This ignores wall-clock delta and leaves the configured normal speed untouched.
func advance_event_days(max_days: int) -> Dictionary:
	if _engine == null:
		return {"success": false, "error": ERR_UNCONFIGURED, "steps": 0}
	if _paused or max_days < 1:
		return {"success": false, "error": ERR_UNAVAILABLE, "steps": 0}
	var started_usec := Time.get_ticks_usec()
	var steps := 0
	while not _paused and steps < _max_steps and steps < max_days:
		var result: Dictionary = _engine.step()
		if not result.success:
			set_paused(true)
			return {"success": false, "error": result.error, "steps": steps,
				"elapsed_usec": Time.get_ticks_usec() - started_usec}
		steps += 1
		if Time.get_ticks_usec() - started_usec >= _frame_budget_usec:
			break
	return {"success": true, "error": OK, "steps": steps,
		"elapsed_usec": Time.get_ticks_usec() - started_usec}


func _advance_accumulated_steps() -> Dictionary:
	var started_usec := Time.get_ticks_usec()
	var steps := 0
	while not _paused and _accumulated >= _day_usec and steps < _max_steps:
		var result: Dictionary = _engine.step()
		if not result.success:
			set_paused(true)
			return {"success": false, "error": result.error, "steps": steps}
		_accumulated -= _day_usec
		steps += 1
		if Time.get_ticks_usec() - started_usec >= _frame_budget_usec:
			break
	return {"success": true, "error": OK, "steps": steps}
