extends Control

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const SelectionController = preload("res://scripts/map/region_selection_controller.gd")
const MapRendererScript = preload("res://scripts/map/map_renderer.gd")
const RegionInfoControllerScript = preload("res://scripts/ui/region_info_controller.gd")
const RegionInfoPanelScript = preload("res://scripts/ui/region_info_panel.gd")
const MapModeControllerScript = preload("res://scripts/map/modes/map_mode_controller.gd")
const MapModeSelectorScript = preload("res://scripts/ui/map_mode_selector.gd")
const DEFAULT_DATA_DIRECTORY := "res://data/generated/prg-pl-2025"
const POPULATION_METADATA_PATH := "res://data/population/pl-adm1-2024/metadata.json"
const REGION_SAFE_MARGIN := 40.0
const CAMERA_LAYOUT_MARGIN := 24.0

@onready var renderer: MapRendererScript = $MapArea/MapRoot
@onready var status: Label = $StatusOverlay
@onready var camera: CameraController = $MapArea
@onready var atlas_overlay: Control = $AtlasOverlay
@onready var region_info_panel: RegionInfoPanelScript = $RegionInfoPanel
@onready var map_mode_selector: MapModeSelectorScript = $MapModeSelector
var selection_controller: SelectionController
var region_info_controller: RegionInfoControllerScript
var map_mode_controller: MapModeControllerScript
var data_directory := DEFAULT_DATA_DIRECTORY
var _data_initialized := false
var _reveal_generation := 0
var _mode_reveal_generation := 0


func _ready() -> void:
	$Background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(_on_main_resized)
	camera.resized.connect(_on_map_area_resized)
	region_info_panel.set_panel_width(_panel_width())
	await get_tree().process_frame
	await get_tree().process_frame
	var start := Time.get_ticks_msec()
	var data := MapData.new()
	var meshes := MeshData.new()
	var population_path := POPULATION_METADATA_PATH if data_directory == DEFAULT_DATA_DIRECTORY else ""
	if data.load_from_directory(data_directory, population_path) != OK:
		_failed(data.get_last_error())
		return
	if not data.get_population_error().is_empty():
		push_warning("Dane ludnościowe są niedostępne: " + data.get_population_error())
	if meshes.load_from_directory(data_directory, data) != OK:
		_failed(meshes.get_last_error())
		return
	var loaded := Time.get_ticks_msec()
	var setup_error := setup_from_data(data, meshes)
	if setup_error != OK:
		_failed("Nie można przygotować warstw mapy i panelu regionu.")
		return
	print("Map load: %d ms, construction: %d ms" % [loaded - start, Time.get_ticks_msec() - loaded])


## Initializes the existing main scene from already validated data. Keeping the
## injection point explicit allows scene-level tests to use synthetic datasets.
func setup_from_data(data: MapData, meshes: MeshData) -> Error:
	if _data_initialized or data == null or meshes == null:
		return ERR_INVALID_PARAMETER
	if renderer.build(data, meshes) != OK:
		return ERR_INVALID_DATA
	if not camera.configure(renderer, renderer.get_map_bounds()):
		return ERR_INVALID_DATA
	camera.set_fit_rect(get_camera_fit_rect())
	camera.user_interaction_started.connect(_on_camera_user_interaction)
	selection_controller = SelectionController.new()
	selection_controller.name = "RegionSelectionController"
	add_child(selection_controller)
	if selection_controller.configure(data, camera, renderer) != OK:
		return ERR_INVALID_DATA
	region_info_controller = RegionInfoControllerScript.new()
	region_info_controller.name = "RegionInfoController"
	add_child(region_info_controller)
	region_info_controller.panel_open_changed.connect(_on_panel_open_changed)
	if region_info_controller.configure(data.get_catalog(), selection_controller, region_info_panel) != OK:
		return ERR_INVALID_DATA
	map_mode_controller = MapModeControllerScript.new()
	if map_mode_controller.configure(data.get_catalog(), renderer) != OK:
		return ERR_INVALID_DATA
	map_mode_controller.mode_changed.connect(_on_map_mode_changed)
	map_mode_selector.mode_requested.connect(_on_map_mode_requested)
	map_mode_selector.set_active_mode(map_mode_controller.get_current_mode())
	map_mode_selector.set_legend(map_mode_controller.get_legend())
	atlas_overlay.set_map_mode(map_mode_controller.get_current_mode())
	selection_controller.selection_changed.connect(_on_region_selection_changed)
	var metadata := data.get_metadata()
	var meters_per_map_unit := float(metadata.get("meters_per_map_unit", 0.0))
	camera.view_changed.connect(atlas_overlay.set_view_scale.bind(meters_per_map_unit))
	atlas_overlay.set_view_scale(camera.get_effective_scale(), meters_per_map_unit)
	_apply_panel_layout(false)
	status.hide()
	_data_initialized = true
	return OK


func _failed(message: String) -> void:
	push_warning(message)
	status.text = "Brak poprawnych danych mapy. Przygotuj dane poleceniem:\npython tools/gis/import_prg.py --download"


func _on_map_mode_requested(mode: int) -> void:
	if map_mode_controller == null:
		return
	if map_mode_controller.set_mode(mode) != OK:
		map_mode_selector.set_active_mode(map_mode_controller.get_current_mode())


func _on_map_mode_changed(_previous_mode: int, current_mode: int) -> void:
	var selected_id := ""
	var selected_point := Vector2.ZERO
	var should_reveal := false
	if selection_controller != null and region_info_controller != null and region_info_controller.is_open() \
			and selection_controller.has_selected_map_point():
		selected_id = selection_controller.get_selected_region_id()
		selected_point = selection_controller.get_selected_map_point()
		should_reveal = _is_map_point_visible(selected_point, get_map_exclusion_rects())
	map_mode_selector.set_active_mode(current_mode)
	map_mode_selector.set_legend(map_mode_controller.get_legend())
	atlas_overlay.set_map_mode(current_mode)
	_mode_reveal_generation += 1
	if should_reveal:
		call_deferred("_reveal_selected_after_mode_layout", selected_id, selected_point,
			_mode_reveal_generation, _reveal_generation)


## Returns current overlay-control bounds in MapArea-local logical pixels.
## These can be passed directly to the camera's safe-view API.
func get_map_exclusion_rects() -> Array[Rect2]:
	var result: Array[Rect2] = []
	if camera == null or map_mode_selector == null or not map_mode_selector.is_visible_in_tree():
		return result
	var global_rect := map_mode_selector.get_global_rect()
	if not global_rect.has_area():
		return result
	var to_map_area: Transform2D = camera.get_global_transform_with_canvas().affine_inverse()
	var corners := [
		global_rect.position,
		Vector2(global_rect.end.x, global_rect.position.y),
		global_rect.end,
		Vector2(global_rect.position.x, global_rect.end.y),
	]
	var minimum := Vector2(INF, INF)
	var maximum := Vector2(-INF, -INF)
	for corner in corners:
		var local_point: Vector2 = to_map_area * corner
		minimum.x = minf(minimum.x, local_point.x)
		minimum.y = minf(minimum.y, local_point.y)
		maximum.x = maxf(maximum.x, local_point.x)
		maximum.y = maxf(maximum.y, local_point.y)
	result.append(Rect2(minimum, maximum - minimum))
	return result


func get_camera_fit_rect() -> Rect2:
	var fit_rect := Rect2(Vector2.ZERO, camera.size)
	var exclusions := get_map_exclusion_rects()
	if not exclusions.is_empty():
		var left_edge := exclusions[0].end.x
		if camera.size.x - left_edge > CAMERA_LAYOUT_MARGIN * 2.0:
			fit_rect.position.x = left_edge
			fit_rect.size.x = camera.size.x - left_edge
	return fit_rect


func _is_map_point_visible(map_point: Vector2, exclusions: Array[Rect2]) -> bool:
	var screen_point := camera.map_to_screen(map_point)
	if not Rect2(Vector2.ZERO, camera.size).has_point(screen_point):
		return false
	for rect in exclusions:
		if rect.has_point(screen_point):
			return false
	return true


func _reveal_selected_after_mode_layout(selected_id: String, map_point: Vector2,
		mode_generation: int, reveal_generation: int) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if mode_generation != _mode_reveal_generation or reveal_generation != _reveal_generation:
		return
	if region_info_controller == null or not region_info_controller.is_open() \
			or selection_controller.get_selected_region_id() != selected_id \
			or not selection_controller.has_selected_map_point() \
			or not selection_controller.get_selected_map_point().is_equal_approx(map_point):
		return
	var screen_point := camera.map_to_screen(map_point)
	for rect in get_map_exclusion_rects():
		if rect.has_point(screen_point):
			camera.keep_map_point_in_safe_view(map_point, REGION_SAFE_MARGIN, get_map_exclusion_rects())
			return


func _panel_width() -> float:
	return minf(360.0, maxf(280.0, size.x * 0.30))


func _on_main_resized() -> void:
	if region_info_panel == null:
		return
	region_info_panel.set_panel_width(_panel_width())
	if region_info_controller != null:
		_apply_panel_layout(region_info_controller.is_open(), false)


func _on_panel_open_changed(is_open: bool) -> void:
	_apply_panel_layout(is_open, is_open)


func _apply_panel_layout(is_open: bool, reveal_on_open: bool = false) -> void:
	_reveal_generation += 1
	var width := _panel_width()
	region_info_panel.set_panel_width(width)
	camera.offset_right = -width if is_open else 0.0
	atlas_overlay.set_reserved_right_width(width if is_open else 0.0)
	if is_open and reveal_on_open:
		_schedule_selected_region_reveal()


func _on_map_area_resized() -> void:
	if camera != null and camera.camera_state != null:
		camera.set_fit_rect(get_camera_fit_rect())


func _on_region_selection_changed(_previous_region_id: String, current_region_id: String) -> void:
	_reveal_generation += 1
	if current_region_id.is_empty() or region_info_controller == null or not region_info_controller.is_open():
		return
	_schedule_selected_region_reveal()


func _on_camera_user_interaction() -> void:
	_reveal_generation += 1
	_mode_reveal_generation += 1


func _schedule_selected_region_reveal() -> void:
	if selection_controller == null or not region_info_controller.is_open():
		return
	_reveal_generation += 1
	var selected_id := selection_controller.get_selected_region_id()
	if selected_id.is_empty():
		return
	var use_click_point := selection_controller.has_selected_map_point()
	var map_point := selection_controller.get_selected_map_point()
	var bounds := selection_controller.get_selected_region_bounds()
	call_deferred("_reveal_selected_region_after_layout", selected_id, _reveal_generation,
		use_click_point, map_point, bounds)


func _reveal_selected_region_after_layout(selected_id: String, generation: int,
		use_click_point: bool, map_point: Vector2, bounds: Rect2) -> void:
	await get_tree().process_frame
	if generation != _reveal_generation or region_info_controller == null or not region_info_controller.is_open():
		return
	if selection_controller.get_selected_region_id() != selected_id:
		return
	atlas_overlay.set_reserved_right_width(_panel_width())
	if camera.size.x <= 0.0 or camera.size.y <= 0.0:
		return
	if use_click_point and selection_controller.has_selected_map_point():
		camera.keep_map_point_in_safe_view(map_point, REGION_SAFE_MARGIN, get_map_exclusion_rects())
	else:
		camera.keep_map_rect_visible(bounds, REGION_SAFE_MARGIN, get_map_exclusion_rects())
