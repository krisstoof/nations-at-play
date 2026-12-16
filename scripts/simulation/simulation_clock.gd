extends RefCounted

signal pause_changed(paused: bool)
signal speed_changed(speed: int)

const BASE_REAL_SECONDS_PER_DAY := 2.0
const MAX_STEPS_PER_FRAME := 8
const MAX_ACCUMULATOR := 9000000000000000
# Floating-point conversion can land a few ulps below an integer microsecond.
# Carry any correction as a signed remainder, so it cannot accumulate as drift.
const CONVERSION_EPSILON_USEC := 0.0000001

var _engine
var _paused := true
var _speed := 1
var _day_usec := 0
var _max_steps := 0
var _accumulated := 0
var _fraction := 0.0


func configure(engine, seconds_per_day: float = BASE_REAL_SECONDS_PER_DAY, max_steps: int = MAX_STEPS_PER_FRAME) -> Error:
	if engine == null or not engine.is_initialized() or not is_finite(seconds_per_day) or seconds_per_day < 0.000001 or seconds_per_day > 1000000000.0 or max_steps < 1:
		return ERR_INVALID_PARAMETER
	_engine = engine
	_day_usec = int(round(seconds_per_day * 1000000.0))
	_max_steps = max_steps
	return OK


func is_paused() -> bool:
	return _paused


func get_speed() -> int:
	return _speed


func get_accumulated_usec() -> int:
	return _accumulated


func get_fractional_usec() -> float:
	return _fraction


func set_paused(value: bool) -> void:
	if _paused != value:
		_paused = value
		pause_changed.emit(value)


func set_speed(value: int) -> Error:
	if value not in [1, 2, 4]:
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
	var added := delta * 1000000.0 * _speed + _fraction
	if not is_finite(added) or added >= float(MAX_ACCUMULATOR - _accumulated):
		return {"success": false, "error": ERR_INVALID_DATA, "steps": 0}
	var whole := maxi(0, int(floor(added + CONVERSION_EPSILON_USEC)))
	_fraction = added - whole
	_accumulated += whole
	var steps := 0
	while not _paused and _accumulated >= _day_usec and steps < _max_steps:
		var result: Dictionary = _engine.step()
		if not result.success:
			set_paused(true)
			return {"success": false, "error": result.error, "steps": steps}
		_accumulated -= _day_usec
		steps += 1
	return {"success": true, "error": OK, "steps": steps}
