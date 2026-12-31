extends Node
class_name RegionSelectionController

signal selection_changed(previous_region_id: String, current_region_id: String)
signal region_reclicked(region_id: String)

const MapData = preload("res://scripts/data/map_data_loader.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const MapRenderer = preload("res://scripts/map/map_renderer.gd")
const HitTester = preload("res://scripts/map/region_hit_tester.gd")
const Selection = preload("res://scripts/map/region_selection.gd")

var _camera: CameraController
var _renderer: MapRenderer
var _data: MapData
var _hit_tester: HitTester
var _selection: Selection
var _selected_point_region_id := ""
var _selected_map_point := Vector2.ZERO


func configure(data: MapData, camera: CameraController, renderer: MapRenderer) -> Error:
	if data == null or camera == null or renderer == null:
		return ERR_INVALID_PARAMETER
	var tester := HitTester.new()
	var status := tester.configure(data)
	if status != OK:
		return status
	var state := Selection.new()
	_data = data
	_camera = camera
	_renderer = renderer
	_hit_tester = tester
	state.configure(_get_selectable_ids())
	_selection = state
	_camera.click_requested.connect(_on_click_requested)
	_camera.clear_selection_requested.connect(_selection.clear)
	_camera.view_changed.connect(_on_view_changed)
	_camera.zoom_target_changed.connect(_on_zoom_target_changed)
	_selection.selection_changed.connect(_on_selection_changed)
	return OK


func refresh_geometry() -> Error:
	if _data == null or _camera == null or _renderer == null or _hit_tester == null:
		return ERR_INVALID_PARAMETER
	if _hit_tester.configure(_data) != OK:
		return ERR_INVALID_DATA
	_selection.configure(_get_selectable_ids())
	var selected_id := _selection.get_selected_region_id()
	var rings: Array[PackedVector2Array] = []
	if not selected_id.is_empty() and _renderer.needs_selection_geometry(selected_id):
		rings = _hit_tester.get_region_rings(selected_id)
	_renderer.set_selected_region(selected_id, _camera.get_effective_scale(), rings)
	return OK


func refresh_country_geometry(country_id: String,
		prepared_regions: Dictionary = {}) -> Error:
	if _data == null or _camera == null or _renderer == null or _hit_tester == null:
		return ERR_INVALID_PARAMETER
	var refresh_status: Error = _hit_tester.replace_country_regions(_data, country_id) \
		if prepared_regions.is_empty() else _hit_tester.replace_country_regions_prepared(
			_data, country_id, prepared_regions)
	if refresh_status != OK:
		return ERR_INVALID_DATA
	var selected_id := _selection.get_selected_region_id()
	var rings: Array[PackedVector2Array] = []
	if not selected_id.is_empty() and _renderer.needs_selection_geometry(selected_id):
		rings = _hit_tester.get_region_rings(selected_id)
	_renderer.set_selected_region(selected_id, _camera.get_effective_scale(), rings)
	return OK


func _get_selectable_ids() -> Array[String]:
	var result := _data.get_region_ids() if _data != null else []
	if _data == null:
		return result
	var resources := _data.get_adm1_geometry_resources()
	for country_id in _data.get_adm1_country_ids():
		var resource: Dictionary = resources.get(country_id, {})
		for region_id in resource.get("region_ids", []):
			if region_id is String and not result.has(region_id):
				result.append(region_id)
	if _hit_tester == null:
		return result
	for region_id in result.duplicate():
		var country_id := _hit_tester.get_region_country_id(region_id)
		var country_selection_id := "ADM0-" + country_id
		if not country_id.is_empty() and not result.has(country_selection_id):
			result.append(country_selection_id)
	return result

func get_selected_region_id() -> String:
	return _selection.get_selected_region_id() if _selection != null else ""


func get_selection_state() -> Selection:
	return _selection


func get_hit_tester() -> HitTester:
	return _hit_tester


func get_selected_region_bounds() -> Rect2:
	if _hit_tester == null or _selection == null:
		return Rect2()
	var selected_id := _selection.get_selected_region_id()
	var bounds := _hit_tester.get_region_bounds(selected_id)
	if not bounds.has_area() and selected_id.begins_with("ADM0-"):
		bounds = _hit_tester.get_country_bounds(selected_id.trim_prefix("ADM0-"))
	return bounds


func has_selected_map_point() -> bool:
	return not _selected_point_region_id.is_empty() and _selected_point_region_id == get_selected_region_id()


func get_selected_map_point() -> Vector2:
	return _selected_map_point if has_selected_map_point() else Vector2.ZERO


func is_selectable_region_id(region_id: String) -> bool:
	if _selection == null or _data == null:
		return false
	if _selection.is_valid_id(region_id):
		return true
	var definition = _data.get_catalog().get_region(region_id)
	return definition != null and definition.admin_level == 1 \
		and _data.get_adm1_country_ids().has(definition.country_id)


func restore_selection(region_id: String) -> bool:
	if not is_selectable_region_id(region_id):
		return false
	_selection.select(region_id)
	return _selection.get_selected_region_id() == region_id


func _on_click_requested(local_position: Vector2) -> void:
	var map_position := _camera.screen_to_map(local_position)
	var region_id := _hit_tester.find_region(map_position)
	if not region_id.is_empty() and _renderer.is_country_view():
		var country_id := _hit_tester.get_region_country_id(region_id)
		var country_region_id := "ADM0-" + country_id
		if not country_id.is_empty():
			region_id = country_region_id
	if region_id.is_empty():
		_selected_point_region_id = ""
		_selected_map_point = Vector2.ZERO
		_selection.clear()
	else:
		_selected_point_region_id = region_id
		_selected_map_point = map_position
		if _selection.get_selected_region_id() == region_id:
			region_reclicked.emit(region_id)
		else:
			_selection.select(region_id)


func _on_selection_changed(previous_id: String, current_id: String) -> void:
	if current_id.is_empty() or current_id != _selected_point_region_id:
		_selected_point_region_id = ""
		_selected_map_point = Vector2.ZERO
	var rings: Array[PackedVector2Array] = []
	if not current_id.is_empty() and _renderer.needs_selection_geometry(current_id):
		rings = _hit_tester.get_region_rings(current_id)
	_renderer.set_selected_region(current_id, _camera.get_effective_scale(), rings)
	selection_changed.emit(previous_id, current_id)


func _on_view_changed(effective_scale: float) -> void:
	# The cached outline mesh stays in map space. Only this uniform changes each
	# camera frame so its stroke remains a constant screen-space width in flight.
	_renderer.set_selected_region(_selection.get_selected_region_id(), effective_scale)


func _on_zoom_target_changed(effective_scale: float) -> void:
	_renderer.set_selected_region(_selection.get_selected_region_id(), effective_scale)
