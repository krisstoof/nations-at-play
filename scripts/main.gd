extends Control

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const DATA := "res://data/generated/prg-pl-2025"

@onready var area: Control = $MapArea
@onready var renderer: Node2D = $MapArea/MapRoot
@onready var status: Label = $StatusOverlay


func _ready() -> void:
	area.resized.connect(_fit)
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
	_fit()
	status.hide()
	print("Map load: %d ms, construction: %d ms" % [loaded - start, Time.get_ticks_msec() - loaded])


func _fit() -> void:
	renderer.fit(area.size)
	$Background.map_scale = renderer.scale.x if renderer.visible else 0.0
	$Background.queue_redraw()


func _failed(message: String) -> void:
	push_warning(message)
	status.text = "Brak poprawnych danych mapy. Przygotuj dane poleceniem:\npython tools/gis/import_prg.py --download"
