extends Node2D

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const RegionView = preload("res://scripts/map/region_map_view.gd")
const SelectionOverlay = preload("res://scripts/map/region_selection_overlay.gd")
const Adm2BorderLayer = preload("res://scripts/map/adm2_border_layer.gd")
const MapLodState = preload("res://scripts/map/map_lod_state.gd")

# Stable IDs choose swatches independently of the source feature order.
const PALETTE := [
	"82a59a", "bdac7e", "85a7b6", "be9985", "96ae81", "9b90a8", "c49e87", "baa1b8",
	"87aba5", "a7b684", "88a1bc", "c4ae83", "849cbc", "b79eab", "9098b5", "90b59d"
]

var _layer: Node2D
var _views := {}
var _bounds := Rect2()
var _selection_overlay: SelectionOverlay
var _selected_id := ""
var _adm2_border_layer: Adm2BorderLayer
var _lod_state := MapLodState.new()


func get_map_bounds() -> Rect2:
	return _bounds


func get_region(id: String) -> RegionView:
	return _views.get(id)


func get_region_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_views.keys())
	ids.sort()
	return ids


func get_selection_overlay() -> SelectionOverlay:
	return _selection_overlay


func get_active_adm2_lod() -> int:
	return _adm2_border_layer.get_active_lod() if _adm2_border_layer != null else 0


func get_adm2_segment_count(lod: int) -> int:
	return _adm2_border_layer.get_segment_count(lod) if _adm2_border_layer != null else 0


func set_lod_zoom(zoom: float) -> void:
	var level := _lod_state.update_zoom(zoom)
	if _adm2_border_layer != null:
		_adm2_border_layer.set_active_lod(level)


func needs_selection_geometry(id: String) -> bool:
	return _views.has(id) and _selection_overlay != null and not _selection_overlay.has_cached_region(id)


func set_selected_region(id: String, effective_scale: float, rings: Array[PackedVector2Array] = []) -> void:
	if _selected_id == id:
		if _selection_overlay != null:
			_selection_overlay.set_effective_scale(effective_scale)
		return
	if _views.has(_selected_id):
		(_views[_selected_id] as RegionView).set_selected(false)
	_selected_id = id if _views.has(id) else ""
	if _selected_id.is_empty():
		_selection_overlay.clear_selection()
		return
	(_views[_selected_id] as RegionView).set_selected(true)
	_selection_overlay.show_region(_selected_id, rings, effective_scale)


func fit(area: Vector2, margin: float = 24.0) -> void:
	var space := area - Vector2.ONE * (margin * 2.0)
	if space.x <= 0 or space.y <= 0 or not area.is_finite() or not _bounds.has_area():
		hide()
		return
	var factor := minf(space.x / _bounds.size.x, space.y / _bounds.size.y)
	scale = Vector2.ONE * factor
	position = area * 0.5 - _bounds.get_center() * factor
	show()


func _append_ring(ring: Array, vertices: PackedVector2Array, lines: PackedInt32Array) -> void:
	var first := vertices.size()
	for i in ring.size() - 1:
		vertices.append(Vector2(ring[i][0], ring[i][1]))
		lines.append(first + i)
		lines.append(first + (i + 1) % (ring.size() - 1))


func build(data: MapData, meshes: MeshData) -> Error:
	if data == null or meshes == null or not meshes.matches(data):
		return ERR_INVALID_DATA
	var pending := Node2D.new()
	var views := {}
	var pending_adm2: Adm2BorderLayer
	var vertices := PackedVector2Array()
	var lines := PackedInt32Array()
	var polish_region_index := 0
	for id in meshes.get_region_ids():
		var view := RegionView.new()
		pending.add_child(view)
		var color: Color
		if id.begins_with("PL-ADM1-"):
			color = Color(PALETTE[polish_region_index % PALETTE.size()])
			polish_region_index += 1
		else:
			color = Color("647b87")
		if view.build(id, meshes.get_region_mesh_data(id), color) != OK:
			pending.free()
			return ERR_CANT_CREATE
		views[id] = view
		var source_geometry: Dictionary = data.get_region_geometry(id)
		for polygon in source_geometry.polygons:
			_append_ring(polygon.exterior, vertices, lines)
			for hole in polygon.holes:
				_append_ring(hole, vertices, lines)
	if data.has_adm2():
		pending_adm2 = Adm2BorderLayer.new()
		pending_adm2.name = "ADM2BorderLOD"
		if pending_adm2.build(data) != OK:
			pending.free()
			pending_adm2.free()
			return ERR_CANT_CREATE
		pending.add_child(pending_adm2)

	# Opaque, single-pixel GL lines. Coincident edges cannot accumulate opacity.
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = lines
	var outline := ArrayMesh.new()
	outline.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
	if outline.get_surface_count() != 1:
		pending.free()
		return ERR_CANT_CREATE
	var borders := MeshInstance2D.new()
	borders.name = "AdministrativeBorders"
	borders.mesh = outline
	borders.modulate = Color("263b46")
	pending.add_child(borders)
	if _layer != null:
		_layer.free()
	if _selection_overlay != null:
		_selection_overlay.free()
	_layer = pending
	_views = views
	_bounds = data.get_map_bounds()
	add_child(_layer)
	_adm2_border_layer = pending_adm2
	_lod_state.reset()
	set_lod_zoom(1.0)
	_selection_overlay = SelectionOverlay.new()
	_selection_overlay.name = "RegionSelectionOverlay"
	_selection_overlay.z_index = 2
	add_child(_selection_overlay)
	_selected_id = ""
	return OK
