extends RefCounted
class_name MapModeController

signal mode_changed(previous_mode: int, current_mode: int)

enum Mode { ADMINISTRATIVE = 0, POPULATION = 1, POPULATION_CHANGE = 2, TERRITORIAL_CONTROL = 3 }

const AdministrativeMode = preload("res://scripts/map/modes/administrative_map_mode.gd")
const PopulationMode = preload("res://scripts/map/modes/population_map_mode.gd")
const PopulationChangeMode = preload("res://scripts/map/modes/population_change_map_mode.gd")
const TerritorialControlMode = preload("res://scripts/map/modes/territorial_control_map_mode.gd")
const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")

var _catalog: WorldCatalog
var _renderer: Node
var _current_mode := Mode.ADMINISTRATIVE
var _configured := false
var _administrative := AdministrativeMode.new()
var _population := PopulationMode.new()
var _population_change := PopulationChangeMode.new()
var _territorial_control := TerritorialControlMode.new()
var _legend: Dictionary = {}
var _labels: Dictionary = {}
var _reader
var _mode_refresh_count := 0


func configure(catalog: WorldCatalog, renderer: Node, reader = null) -> Error:
	if _configured or catalog == null or renderer == null:
		return ERR_INVALID_PARAMETER
	_catalog = catalog
	_reader = reader
	_renderer = renderer
	_configured = true
	var status := _apply_mode(Mode.ADMINISTRATIVE)
	if status != OK:
		_configured = false
	return status


func get_current_mode() -> int:
	return _current_mode


func get_available_modes() -> Array[int]:
	return [Mode.ADMINISTRATIVE, Mode.POPULATION, Mode.POPULATION_CHANGE, Mode.TERRITORIAL_CONTROL]


func get_legend() -> Dictionary:
	return _legend.duplicate(true)


func get_change_labels() -> Dictionary:
	return _labels.duplicate(true)


func set_mode(mode: int) -> Error:
	if not _configured or mode not in get_available_modes():
		return ERR_INVALID_PARAMETER
	if mode == _current_mode:
		return OK
	var status := _apply_mode(mode)
	if status != OK:
		return status
	var previous := _current_mode
	_current_mode = mode
	mode_changed.emit(previous, _current_mode)
	return OK


func refresh() -> Error:
	if not _configured:
		return ERR_UNCONFIGURED
	return _apply_mode(_current_mode)


func _apply_mode(mode: int) -> Error:
	var pending: Dictionary
	match mode:
		Mode.ADMINISTRATIVE:
			pending = _administrative.prepare(_renderer)
		Mode.POPULATION:
			pending = _population.prepare(_catalog, _renderer, _reader)
		Mode.POPULATION_CHANGE:
			pending = _population_change.prepare(_renderer, _reader)
		Mode.TERRITORIAL_CONTROL:
			pending = _territorial_control.prepare(_catalog, _renderer, _reader)
	if not pending.get("ok", false):
		return ERR_INVALID_DATA
	var colors: Dictionary = pending.colors.duplicate()
	var region_ids: Array[String] = _renderer.get_region_ids()
	if colors.size() != region_ids.size():
		return ERR_INVALID_DATA
	for region_id in region_ids:
		if not colors.has(region_id) or _renderer.get_region(region_id) == null:
			return ERR_INVALID_DATA
	var legend: Dictionary = pending.get("legend", {}).duplicate(true)
	var country_view: bool = _renderer.has_method("is_country_view") and _renderer.is_country_view()
	if country_view:
		for region_id in region_ids:
			var region = _catalog.get_region(region_id)
			if region == null or region.admin_level == 0:
				continue
			match mode:
				Mode.ADMINISTRATIVE:
					if _renderer.has_method("get_country_fill_color"):
						colors[region_id] = _renderer.get_country_fill_color(region.country_id)
				Mode.POPULATION:
					var country_population: Variant = null
					if _reader != null:
						country_population = _reader.get_region_population("ADM0-" + region.country_id)
					var country_snapshot = _catalog.get_population_snapshot("ADM0-" + region.country_id)
					if country_population == null and country_snapshot != null:
						country_population = country_snapshot.total_population
					if country_population == null:
						var summary: Dictionary = PopulationMode.country_summary(
							_catalog, region.country_id, _reader)
						if summary.get("is_complete", false):
							country_population = summary.get("total_population")
					colors[region_id] = PopulationScale.color_for(country_population)
				Mode.POPULATION_CHANGE:
					colors[region_id] = PopulationChangeMode.NO_DATA
				Mode.TERRITORIAL_CONTROL:
					continue
		if mode == Mode.TERRITORIAL_CONTROL:
			legend["country_level_note"] = "Widok państw pokazuje zagregowany stan kontroli; kolor wskazuje kontrolera, a jasny złoty — mieszaną kontrolę województw."
		elif mode == Mode.POPULATION:
			legend["country_level_note"] = "Widok państw używa populacji krajowej; państwa bez kompletnej wartości pozostają bez danych."
		elif mode == Mode.POPULATION_CHANGE:
			legend["country_level_note"] = "Widok państw nie pokazuje zmian zagregowanych z niższych szczebli."
	for region_id in region_ids:
		var view = _renderer.get_region(region_id)
		view.set_selection_tint_strength(0.22 if mode == Mode.ADMINISTRATIVE else 0.06)
		view.set_fill_color(colors[region_id])
	if _renderer.has_method("set_administrative_mode_active"):
		_renderer.set_administrative_mode_active(mode == Mode.ADMINISTRATIVE)
	if _renderer.has_method("set_hydrography_style_mode"):
		_renderer.set_hydrography_style_mode(
			"administrative" if mode == Mode.ADMINISTRATIVE else "analytical")
	_mode_refresh_count += 1
	_legend = legend
	_labels = pending.get("labels", {})
	return OK
