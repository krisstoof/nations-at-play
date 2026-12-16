extends RefCounted
class_name MapModeController

signal mode_changed(previous_mode: int, current_mode: int)

enum Mode { ADMINISTRATIVE, POPULATION }

const AdministrativeMode = preload("res://scripts/map/modes/administrative_map_mode.gd")
const PopulationMode = preload("res://scripts/map/modes/population_map_mode.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")

var _catalog: WorldCatalog
var _renderer: Node
var _current_mode := Mode.ADMINISTRATIVE
var _configured := false
var _administrative := AdministrativeMode.new()
var _population := PopulationMode.new()
var _legend: Dictionary = {}
var _reader


func configure(catalog: WorldCatalog, renderer: Node, reader = null) -> Error:
	if _configured or catalog == null or renderer == null:
		return ERR_INVALID_PARAMETER
	_catalog = catalog
	_reader = reader
	_renderer = renderer
	_configured = true
	return set_mode(Mode.ADMINISTRATIVE)


func get_current_mode() -> int:
	return _current_mode


func get_available_modes() -> Array[int]:
	return [Mode.ADMINISTRATIVE, Mode.POPULATION]


func get_legend() -> Dictionary:
	return _legend.duplicate(true)


func set_mode(mode: int) -> Error:
	if not _configured or mode not in [Mode.ADMINISTRATIVE, Mode.POPULATION]:
		return ERR_INVALID_PARAMETER
	if mode == _current_mode:
		return OK
	var pending: Dictionary
	if mode == Mode.ADMINISTRATIVE:
		pending = _administrative.prepare(_renderer)
	else:
		pending = _population.prepare(_catalog, _renderer, _reader)
	if not pending.get("ok", false):
		return ERR_INVALID_DATA
	var colors: Dictionary = pending.colors
	var region_ids: Array[String] = _renderer.get_region_ids()
	if colors.size() != region_ids.size():
		return ERR_INVALID_DATA
	for region_id in region_ids:
		if not colors.has(region_id) or _renderer.get_region(region_id) == null:
			return ERR_INVALID_DATA
	# Prepare the entire mode before touching any live RegionMapView.
	for region_id in region_ids:
		var view = _renderer.get_region(region_id)
		view.set_selection_tint_strength(0.06 if mode == Mode.POPULATION else 0.22)
		view.set_fill_color(colors[region_id])
	var previous := _current_mode
	_current_mode = mode
	_legend = pending.get("legend", {})
	mode_changed.emit(previous, _current_mode)
	return OK


func refresh() -> Error:
	if not _configured:
		return ERR_UNCONFIGURED
	var pending: Dictionary
	if _current_mode == Mode.ADMINISTRATIVE:
		pending = _administrative.prepare(_renderer)
	else:
		pending = _population.prepare(_catalog, _renderer, _reader)
	if not pending.get("ok", false):
		return ERR_INVALID_DATA
	var colors: Dictionary = pending.colors
	var region_ids: Array[String] = _renderer.get_region_ids()
	for region_id in region_ids:
		if not colors.has(region_id) or _renderer.get_region(region_id) == null:
			return ERR_INVALID_DATA
	for region_id in region_ids:
		var view = _renderer.get_region(region_id)
		view.set_selection_tint_strength(0.06 if _current_mode == Mode.POPULATION else 0.22)
		view.set_fill_color(colors[region_id])
	_legend = pending.get("legend", {})
	return OK
