extends RefCounted

signal regions_changed(region_ids: Array[String])
signal date_changed(date: String)
signal month_closed(summary: Dictionary)
signal year_closed(year: int)

const Initializer = preload("res://scripts/simulation/scenario_initializer.gd")
const Reader = preload("res://scripts/simulation/world_state_reader.gd")
const Calendar = preload("res://scripts/simulation/simulation_calendar.gd")

var _world
var _reader
var _step_index := 0
var _scenario_id := ""
var _start_date := ""
var _current_date := ""
var _days_in_period := 0
var _last_month_summary := {}


func initialize(catalog, config: Dictionary) -> Error:
	if _world != null:
		return ERR_ALREADY_IN_USE
	var result := Initializer.create(catalog, config)
	if result.error != OK:
		return result.error
	_world = result.world
	_scenario_id = config.scenario_id
	_start_date = config.start_date
	_current_date = _start_date
	_reader = Reader.new(_world, self)
	return OK


func is_initialized() -> bool:
	return _world != null


func get_reader():
	return _reader


func get_step_index() -> int:
	return _step_index


func get_active_region_ids() -> Array[String]:
	if _world != null:
		return _world.get_active_region_ids()
	var ids: Array[String] = []
	return ids


func get_scenario_id() -> String:
	return _scenario_id


func get_start_date() -> String:
	return _start_date


func get_current_date() -> String:
	return _current_date


func get_last_month_summary() -> Dictionary:
	return _last_month_summary.duplicate(true)


func execute_command(command: Dictionary) -> Dictionary:
	var changed_region_ids: Array[String] = []
	var result := {"success": false, "error": OK, "step_index": _step_index,
		"changed_region_ids": changed_region_ids, "previous_date": _current_date,
		"current_date": _current_date, "month_closed": false, "year_closed": false, "month_summary": {}}
	if _world == null:
		result.error = ERR_UNCONFIGURED
		return result
	var command_type: Variant = command.get("type")
	if command.size() != 1 or not command_type is String or command_type != "step":
		result.error = ERR_INVALID_PARAMETER
		return result
	var next := Calendar.next_day(_current_date)
	if next.is_empty():
		result.error = ERR_INVALID_DATA
		return result
	var previous := _current_date
	_current_date = next
	_step_index += 1
	_days_in_period += 1
	result.success = true
	result.step_index = _step_index
	result.current_date = next
	result.month_closed = previous.substr(0, 7) != next.substr(0, 7)
	result.year_closed = previous.substr(0, 4) != next.substr(0, 4)
	if result.month_closed:
		_last_month_summary = {"year": previous.substr(0, 4).to_int(), "month": previous.substr(5, 2).to_int(),
			"end_date": previous, "days": _days_in_period, "step_index": _step_index}
		_days_in_period = 0
		result.month_summary = _last_month_summary.duplicate(true)
	date_changed.emit(next)
	if result.month_closed:
		month_closed.emit(_last_month_summary.duplicate(true))
	if result.year_closed:
		year_closed.emit(previous.substr(0, 4).to_int())
	return result


func step() -> Dictionary:
	return execute_command({"type": "step"})
