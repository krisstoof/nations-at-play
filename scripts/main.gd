extends Control

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const SelectionController = preload("res://scripts/map/region_selection_controller.gd")
const MapRendererScript = preload("res://scripts/map/map_renderer.gd")
const RegionInfoController = preload("res://scripts/ui/region_info_controller.gd")
const RegionInfoPanelScript = preload("res://scripts/ui/region_info_panel.gd")
const DATA := "res://data/generated/prg-pl-2025"

@onready var renderer: MapRendererScript = $MapArea/MapRoot
@onready var status: Label = $StatusOverlay
@onready var camera: CameraController = $MapArea
@onready var atlas_overlay: Control = $AtlasOverlay
@onready var region_info_panel: RegionInfoPanelScript = $RegionInfoPanel
var selection_controller: SelectionController
var region_info_controller: RegionInfoController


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
	if data.load_from_directory(DATA) != OK:
		_failed(data.get_last_error())
		return
	if meshes.load_from_directory(DATA, data) != OK:
		_failed(meshes.get_last_error())
		return
	var loaded := Time.get_ticks_msec()
	if renderer.build(data, meshes) != OK:
		_failed("Nie można utworzyć siatek mapy.")
		return
	if not camera.configure(renderer, renderer.get_map_bounds()):
		_failed("Nieprawidłowy rozmiar obszaru mapy.")
		return
	selection_controller = SelectionController.new()
	selection_controller.name = "RegionSelectionController"
	add_child(selection_controller)
	if selection_controller.configure(data, camera, renderer) != OK:
		_failed("Nie można przygotować wyboru regionu.")
		return
	region_info_controller = RegionInfoController.new()
	region_info_controller.name = "RegionInfoController"
	add_child(region_info_controller)
	region_info_controller.panel_open_changed.connect(_on_panel_open_changed)
	if region_info_controller.configure(data.get_catalog(), selection_controller, region_info_panel) != OK:
		_failed("Nie można przygotować panelu regionu.")
		return
	var metadata := data.get_metadata()
	var meters_per_map_unit := float(metadata.get("meters_per_map_unit", 0.0))
	camera.view_changed.connect(atlas_overlay.set_view_scale.bind(meters_per_map_unit))
	atlas_overlay.set_view_scale(camera.get_effective_scale(), meters_per_map_unit)
	_apply_panel_layout(false)
	status.hide()
	print("Map load: %d ms, construction: %d ms" % [loaded - start, Time.get_ticks_msec() - loaded])


func _failed(message: String) -> void:
	push_warning(message)
	status.text = "Brak poprawnych danych mapy. Przygotuj dane poleceniem:\npython tools/gis/import_prg.py --download"


func _panel_width() -> float:
	return minf(360.0, maxf(280.0, size.x * 0.30))


func _on_main_resized() -> void:
	if region_info_panel == null:
		return
	region_info_panel.set_panel_width(_panel_width())
	if region_info_controller != null:
		_apply_panel_layout(region_info_controller.is_open())


func _on_panel_open_changed(is_open: bool) -> void:
	_apply_panel_layout(is_open)


func _apply_panel_layout(is_open: bool) -> void:
	var width := _panel_width()
	region_info_panel.set_panel_width(width)
	camera.offset_right = -width if is_open else 0.0
	atlas_overlay.set_reserved_right_width(width if is_open else 0.0)
	if is_open:
		call_deferred("_reveal_selected_region_after_layout")


func _on_map_area_resized() -> void:
	if region_info_controller != null and region_info_controller.is_open():
		call_deferred("_reveal_selected_region_after_layout")


func _reveal_selected_region_after_layout() -> void:
	await get_tree().process_frame
	if region_info_controller == null or not region_info_controller.is_open():
		return
	atlas_overlay.set_reserved_right_width(_panel_width())
	var bounds := selection_controller.get_selected_region_bounds()
	camera.keep_map_rect_visible(bounds)
