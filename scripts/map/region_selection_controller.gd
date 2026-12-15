extends Node
class_name RegionSelectionController

signal selection_changed(previous_region_id: String, current_region_id: String)

const MapData = preload("res://scripts/data/map_data_loader.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const MapRenderer = preload("res://scripts/map/map_renderer.gd")
const HitTester = preload("res://scripts/map/region_hit_tester.gd")
const Selection = preload("res://scripts/map/region_selection.gd")

var _camera: CameraController
var _renderer: MapRenderer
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
	state.configure(data.get_region_ids())
	_camera = camera
	_renderer = renderer
	_hit_tester = tester
	_selection = state
	_camera.click_requested.connect(_on_click_requested)
	_camera.clear_selection_requested.connect(_selection.clear)
	_camera.view_changed.connect(_on_view_changed)
	_camera.zoom_target_changed.connect(_on_zoom_target_changed)
	_selection.selection_changed.connect(_on_selection_changed)
	return OK


func get_selected_region_id() -> String:
	return _selection.get_selected_region_id() if _selection != null else ""


func get_selection_state() -> Selection:
	return _selection


func get_hit_tester() -> HitTester:
	return _hit_tester


func get_selected_region_bounds() -> Rect2:
	if _hit_tester == null or _selection == null:
		return Rect2()
	return _hit_tester.get_region_bounds(_selection.get_selected_region_id())


func has_selected_map_point() -> bool:
	return not _selected_point_region_id.is_empty() and _selected_point_region_id == get_selected_region_id()


func get_selected_map_point() -> Vector2:
	return _selected_map_point if has_selected_map_point() else Vector2.ZERO


func _on_click_requested(local_position: Vector2) -> void:
	var map_position := _camera.screen_to_map(local_position)
	var region_id := _hit_tester.find_region(map_position)
	if region_id.is_empty():
		_selected_point_region_id = ""
		_selected_map_point = Vector2.ZERO
		_selection.clear()
	else:
		_selected_point_region_id = region_id
		_selected_map_point = map_position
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
