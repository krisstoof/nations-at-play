extends RefCounted

signal regions_changed(region_ids: Array[String])

const Initializer = preload("res://scripts/simulation/scenario_initializer.gd")
const Reader = preload("res://scripts/simulation/world_state_reader.gd")

var _world
var _reader
var _step_index := 0
var _scenario_id := ""
var _start_date := ""


func initialize(catalog, config: Dictionary) -> Error:
	if _world != null:
		return ERR_ALREADY_IN_USE
	var result := Initializer.create(catalog, config)
	if result.error != OK:
		return result.error
	_world = result.world
	_scenario_id = config.scenario_id
	_start_date = config.start_date
	_reader = Reader.new(_world)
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


func execute_command(command: Dictionary) -> Dictionary:
	var changed_region_ids: Array[String] = []
	if _world == null:
		return {"success": false, "error": ERR_UNCONFIGURED, "step_index": _step_index, "changed_region_ids": changed_region_ids}
	var command_type: Variant = command.get("type")
	if command.size() != 1 or not command_type is String or command_type != "step":
		return {"success": false, "error": ERR_INVALID_PARAMETER, "step_index": _step_index, "changed_region_ids": changed_region_ids}
	_step_index += 1
	_reader._step_index = _step_index
	return {"success": true, "error": OK, "step_index": _step_index, "changed_region_ids": changed_region_ids}


func step() -> Dictionary:
	return execute_command({"type": "step"})
