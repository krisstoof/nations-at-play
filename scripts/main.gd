extends Control

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const DATA := "res://data/generated/prg-pl-2025"

@onready var renderer: Node2D = $MapArea/MapRoot
@onready var status: Label = $StatusOverlay
@onready var camera: CameraController = $MapArea
@onready var atlas_overlay: Control = $AtlasOverlay


func _ready() -> void:
	$Background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	var metadata := data.get_metadata()
	var meters_per_map_unit := float(metadata.get("meters_per_map_unit", 0.0))
	camera.view_changed.connect(atlas_overlay.set_view_scale.bind(meters_per_map_unit))
	atlas_overlay.set_view_scale(camera.get_effective_scale(), meters_per_map_unit)
	status.hide()
	print("Map load: %d ms, construction: %d ms" % [loaded - start, Time.get_ticks_msec() - loaded])


func _failed(message: String) -> void:
	push_warning(message)
	status.text = "Brak poprawnych danych mapy. Przygotuj dane poleceniem:\npython tools/gis/import_prg.py --download"
