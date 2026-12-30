extends Node2D

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const MapContextData = preload("res://scripts/data/map_context_data_loader.gd")
const RegionView = preload("res://scripts/map/region_map_view.gd")
const ContextLandLayer = preload("res://scripts/map/context_land_layer.gd")
const SelectionOverlay = preload("res://scripts/map/region_selection_overlay.gd")
const CountryBorderLayer = preload("res://scripts/map/country_border_layer.gd")
const BorderTiles = preload("res://scripts/map/border_mesh_tiles.gd")
const MapLodState = preload("res://scripts/map/map_lod_state.gd")
const TerrainRelief = preload("res://scripts/map/terrain_relief.gd")

# Stable IDs choose swatches independently of the source feature order.
const PALETTE := [
	"82a59a", "bdac7e", "85a7b6", "be9985", "96ae81", "9b90a8", "c49e87", "baa1b8",
	"87aba5", "a7b684", "88a1bc", "c4ae83", "849cbc", "b79eab", "9098b5", "90b59d"
]
const COUNTRY_PALETTE := [
	"c78e8e", "c7c78e", "8ec78e", "8ec7c7", "8e8ec7", "c78ec7"
]

var _layer: Node2D
var _views := {}
var _bounds := Rect2()
var _camera_bounds := Rect2()
var _selection_overlay: SelectionOverlay
var _selected_id := ""
var _country_border_layer: CountryBorderLayer
var _alliance_border_overlay: MeshInstance2D
var _alliance_country_ids: Array[String] = []
var _administrative_borders: Node2D
var _hydrography_layers: Array[Node2D] = []
var _hydrography_segment_counts: Array[int] = []
var _context_land_layer: ContextLandLayer
var _country_fill_colors := {}
var _region_country_ids := {}
var _lod_state := MapLodState.new()
var terrain_relief: TerrainRelief


func _set_relief_material(value: ShaderMaterial) -> void:
	for view: RegionView in _views.values():
		view.material = value


func get_map_bounds() -> Rect2:
	return _bounds


func get_camera_bounds() -> Rect2:
	return _camera_bounds


func has_context_land() -> bool:
	return _context_land_layer != null


func is_context_land_visible() -> bool:
	return _context_land_layer != null and _context_land_layer.is_visible_in_tree()


func get_context_mesh_count() -> int:
	return _context_land_layer.get_mesh_count() if _context_land_layer != null else 0


func get_context_vertex_count() -> int:
	return _context_land_layer.get_vertex_count() if _context_land_layer != null else 0


func get_context_triangle_count() -> int:
	return _context_land_layer.get_triangle_count() if _context_land_layer != null else 0


func get_region(id: String) -> RegionView:
	return _views.get(id)


func get_region_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_views.keys())
	ids.sort()
	return ids


func get_selection_overlay() -> SelectionOverlay:
	return _selection_overlay


func is_country_view() -> bool:
	return _lod_state.country_view


func get_country_fill_color(country_id: String) -> Color:
	return _country_fill_colors.get(country_id, Color("647b87"))


func get_country_border_segment_count() -> int:
	return _country_border_layer.get_segment_count() if _country_border_layer != null else 0


func set_alliance_country_ids(country_ids: Array[String]) -> void:
	_alliance_country_ids = country_ids.duplicate()
	_alliance_country_ids.sort()
	if _alliance_border_overlay == null or _country_border_layer == null:
		return
	_alliance_border_overlay.mesh = _country_border_layer.create_alliance_outline_mesh(
		_alliance_country_ids)
	_alliance_border_overlay.visible = _alliance_border_overlay.mesh != null


func get_alliance_country_ids() -> Array[String]:
	return _alliance_country_ids.duplicate()


func is_alliance_overlay_visible() -> bool:
	return _alliance_border_overlay != null and _alliance_border_overlay.visible \
		and _alliance_border_overlay.mesh != null


func get_hydrography_lod() -> int:
	return _lod_state.level


func get_hydrography_segment_count(lod: int) -> int:
	return _hydrography_segment_counts[lod] if lod >= 0 and lod < _hydrography_segment_counts.size() else 0


func set_lod_zoom(zoom: float) -> bool:
	var was_country_view := _lod_state.country_view
	var previous_level := _lod_state.level
	_lod_state.update_country_view(zoom)
	var level := _lod_state.update_zoom(zoom)
	if was_country_view != _lod_state.country_view:
		if _country_border_layer != null:
			_country_border_layer.visible = _lod_state.country_view
		if _administrative_borders != null:
			_administrative_borders.visible = not _lod_state.country_view
		_apply_selected_region_visibility()
	if previous_level != level:
		for i in _hydrography_layers.size():
			_hydrography_layers[i].visible = i == level
	return was_country_view != _lod_state.country_view


func needs_selection_geometry(id: String) -> bool:
	return _views.has(id) and _selection_overlay != null and not _selection_overlay.has_cached_region(id)


func set_selected_region(id: String, effective_scale: float, rings: Array[PackedVector2Array] = []) -> void:
	var country_id := _country_id_from_selection(id)
	var hidden_at_country_level := _lod_state.country_view and id.begins_with("PL-ADM1-")
	if _selected_id == id:
		if not country_id.is_empty():
			_set_country_regions_selected(country_id, true)
			_country_border_layer.set_selected_country_id(country_id)
			if _views.has(id):
				(_views[id] as RegionView).set_selected(true)
				_selection_overlay.clear_selection()
				_selection_overlay.visible = false
			else:
				_selection_overlay.visible = false
				_selection_overlay.clear_selection()
			return
		if _views.has(id):
			(_views[id] as RegionView).set_selected(not hidden_at_country_level)
		if _selection_overlay != null:
			_selection_overlay.visible = not hidden_at_country_level
			if hidden_at_country_level:
				_selection_overlay.show_outline(
					_selection_overlay.get_outline_mesh(id, rings), effective_scale)
			elif not id.is_empty():
				_selection_overlay.show_region(id, rings, effective_scale)
		return
	_clear_selected_visuals()
	_selected_id = id if _views.has(id) or not country_id.is_empty() \
		and _country_fill_colors.has(country_id) else ""
	if _selected_id.is_empty():
		_selection_overlay.visible = true
		_selection_overlay.clear_selection()
		return
	country_id = _country_id_from_selection(_selected_id)
	if not country_id.is_empty():
		_set_country_regions_selected(country_id, true)
		_country_border_layer.set_selected_country_id(country_id)
		if _views.has(_selected_id):
			(_views[_selected_id] as RegionView).set_selected(true)
			_selection_overlay.clear_selection()
			_selection_overlay.visible = false
		else:
			_selection_overlay.clear_selection()
			_selection_overlay.visible = false
		return
	hidden_at_country_level = _lod_state.country_view and _selected_id.begins_with("PL-ADM1-")
	(_views[_selected_id] as RegionView).set_selected(not hidden_at_country_level)
	_selection_overlay.visible = not hidden_at_country_level
	if hidden_at_country_level:
		_selection_overlay.get_outline_mesh(_selected_id, rings)
		_selection_overlay.clear_selection()
	else:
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


func _append_ring(ring: Array, vertices: PackedVector2Array) -> void:
	for i in ring.size() - 1:
		vertices.append(Vector2(ring[i][0], ring[i][1]))
		vertices.append(Vector2(ring[i + 1][0], ring[i + 1][1]))


func _build_country_colors(data: MapData, meshes: MeshData, country_neighbors: Dictionary) -> Dictionary:
	var country_ids := {}
	for region_id in meshes.get_region_ids():
		var definition = data.get_catalog().get_region(region_id)
		if definition != null:
			country_ids[definition.country_id] = true
	var sorted_ids: Array = country_ids.keys()
	sorted_ids.sort_custom(func(a: String, b: String) -> bool:
		var a_degree: int = country_neighbors.get(a, {}).size()
		var b_degree: int = country_neighbors.get(b, {}).size()
		return a_degree > b_degree if a_degree != b_degree else a < b)
	var colors := {}
	for country_id in sorted_ids:
		var neighbor_ids: Dictionary = country_neighbors.get(country_id, {})
		var best_color := Color(COUNTRY_PALETTE[0])
		var best_distance := -1.0
		for color_hex in COUNTRY_PALETTE:
			var candidate := Color(color_hex)
			var minimum_distance := 10.0
			for neighbor_id in neighbor_ids:
				if colors.has(neighbor_id):
					minimum_distance = minf(minimum_distance,
						_country_color_distance(candidate, colors[neighbor_id]))
			if minimum_distance > best_distance:
				best_color = candidate
				best_distance = minimum_distance
		colors[country_id] = best_color
	return colors


func _country_color_distance(first: Color, second: Color) -> float:
	var red_delta := first.r - second.r
	var green_delta := first.g - second.g
	var blue_delta := first.b - second.b
	return sqrt(red_delta * red_delta + green_delta * green_delta + blue_delta * blue_delta)


func _apply_selected_region_visibility() -> void:
	var country_id := _country_id_from_selection(_selected_id)
	if not country_id.is_empty():
		_set_country_regions_selected(country_id, true)
		_country_border_layer.set_selected_country_id(country_id)
		if _views.has(_selected_id):
			(_views[_selected_id] as RegionView).set_selected(true)
			_selection_overlay.clear_selection()
			_selection_overlay.visible = false
		else:
			_selection_overlay.visible = false
		return
	if not _views.has(_selected_id):
		return
	var hidden_at_country_level := _lod_state.country_view and _selected_id.begins_with("PL-ADM1-")
	(_views[_selected_id] as RegionView).set_selected(not hidden_at_country_level)
	if _selection_overlay != null:
		_selection_overlay.visible = not hidden_at_country_level
	if _country_border_layer != null:
		_country_border_layer.set_selected_country_id("")


func _clear_selected_visuals() -> void:
	var country_id := _country_id_from_selection(_selected_id)
	if not country_id.is_empty():
		_set_country_regions_selected(country_id, false)
	elif _views.has(_selected_id):
		(_views[_selected_id] as RegionView).set_selected(false)
	if _country_border_layer != null:
		_country_border_layer.set_selected_country_id("")


func _set_country_regions_selected(country_id: String, selected: bool) -> void:
	for region_id in _region_country_ids:
		if _region_country_ids[region_id] == country_id and _views.has(region_id):
			(_views[region_id] as RegionView).set_selected(selected)


func _country_id_from_selection(id: String) -> String:
	return id.trim_prefix("ADM0-") if id.begins_with("ADM0-") else ""


func build(data: MapData, meshes: MeshData, context: MapContextData = null) -> Error:
	if data == null or meshes == null or not meshes.matches(data):
		return ERR_INVALID_DATA
	var pending := Node2D.new()
	var pending_context: ContextLandLayer
	if context != null:
		if not context.get_camera_bounds().has_area() or context.get_components().is_empty():
			pending.free()
			return ERR_INVALID_DATA
		pending_context = ContextLandLayer.new()
		if pending_context.build(context.get_components()) != OK:
			pending.free()
			pending_context.free()
			return ERR_CANT_CREATE
		pending.add_child(pending_context)
	var views := {}
	var region_country_ids := {}
	var pending_country_borders := CountryBorderLayer.new()
	var vertices := PackedVector2Array()
	var outlines := data.get_polish_outlines()
	var hydrography_layers: Array[Node2D] = []
	var hydrography_segment_counts: Array[int] = []
	var polish_region_index := 0
	if pending_country_borders.build(data) != OK:
		pending.free()
		pending_country_borders.free()
		return ERR_CANT_CREATE
	var country_colors := _build_country_colors(data, meshes,
		pending_country_borders.get_country_neighbors())
	pending_country_borders.visible = true
	pending_country_borders.z_index = 1
	pending.add_child(pending_country_borders)
	var pending_alliance_overlay := MeshInstance2D.new()
	pending_alliance_overlay.name = "AllianceBorderOverlay"
	pending_alliance_overlay.z_index = 2
	pending_alliance_overlay.modulate = Color("62d9c2")
	pending_alliance_overlay.hide()
	pending.add_child(pending_alliance_overlay)
	if not outlines.is_empty():
		vertices.append_array(outlines.country)
		vertices.append_array(outlines.administrative)
		for lines: PackedVector2Array in outlines.hydrography:
			var hydrography := BorderTiles.build(lines, CountryBorderLayer.BORDER_COLOR)
			if hydrography == null:
				pending.free()
				return ERR_CANT_CREATE
			hydrography.name = "HydrographyLOD%d" % hydrography_layers.size()
			hydrography.visible = hydrography_layers.is_empty()
			pending.add_child(hydrography)
			hydrography_layers.append(hydrography)
			hydrography_segment_counts.append(lines.size() >> 1)
	for id in meshes.get_region_ids():
		var view := RegionView.new()
		pending.add_child(view)
		var definition = data.get_catalog().get_region(id)
		if definition == null:
			pending.free()
			return ERR_INVALID_DATA
		var color: Color
		if id.begins_with("PL-ADM1-"):
			color = Color(PALETTE[polish_region_index % PALETTE.size()])
			polish_region_index += 1
		else:
			color = country_colors.get(definition.country_id, Color("647b87"))
		if view.build(id, meshes.get_region_mesh_data(id), color) != OK:
			pending.free()
			return ERR_CANT_CREATE
		views[id] = view
		region_country_ids[id] = definition.country_id
		if not outlines.is_empty() and id.begins_with("PL-ADM1-"):
			continue
		var source_geometry: Dictionary = data.get_region_geometry(id)
		for polygon in source_geometry.polygons:
			_append_ring(polygon.exterior, vertices)
			for hole in polygon.holes:
				_append_ring(hole, vertices)
	# Opaque, single-pixel GL lines. Coincident edges cannot accumulate opacity.
	var borders := BorderTiles.build(vertices, Color("263b46"))
	if borders == null:
		pending.free()
		return ERR_CANT_CREATE
	borders.name = "AdministrativeBorders"
	borders.visible = false
	pending.add_child(borders)
	if _layer != null:
		_layer.free()
	if _selection_overlay != null:
		_selection_overlay.free()
	_layer = pending
	terrain_relief = TerrainRelief.new()
	terrain_relief.configure(data.get_metadata())
	terrain_relief.material_changed.connect(_set_relief_material)
	_layer.add_child(terrain_relief)
	_views = views
	_region_country_ids = region_country_ids
	_country_fill_colors = country_colors
	_bounds = data.get_map_bounds()
	_camera_bounds = _bounds.merge(context.get_camera_bounds()) if context != null else _bounds
	add_child(_layer)
	_context_land_layer = pending_context
	_country_border_layer = pending_country_borders
	_alliance_border_overlay = pending_alliance_overlay
	_alliance_country_ids.clear()
	_administrative_borders = borders
	_hydrography_layers = hydrography_layers
	_hydrography_segment_counts = hydrography_segment_counts
	_lod_state.reset()
	set_lod_zoom(1.0)
	_selection_overlay = SelectionOverlay.new()
	_selection_overlay.name = "RegionSelectionOverlay"
	_selection_overlay.z_index = 2
	_prebuild_country_selection_outlines(data, meshes, _selection_overlay)
	add_child(_selection_overlay)
	_selected_id = ""
	return OK


func _prebuild_country_selection_outlines(data: MapData, meshes: MeshData,
		overlay: SelectionOverlay) -> void:
	for region_id in meshes.get_region_ids():
		if not str(region_id).begins_with("ADM0-"):
			continue
		var geometry: Dictionary = data.get_region_geometry(str(region_id))
		var rings: Array[PackedVector2Array] = []
		for polygon in geometry.get("polygons", []):
			if not polygon is Dictionary:
				continue
			var exterior: PackedVector2Array = _packed_ring(polygon.get("exterior", []))
			if exterior.size() >= 4:
				rings.append(exterior)
			for hole in polygon.get("holes", []):
				var packed_hole: PackedVector2Array = _packed_ring(hole)
				if packed_hole.size() >= 4:
					rings.append(packed_hole)
		if not rings.is_empty():
			overlay.cache_outline(str(region_id), rings)


func _packed_ring(source: Array) -> PackedVector2Array:
	var ring := PackedVector2Array()
	for point in source:
		if not point is Array or point.size() != 2:
			return PackedVector2Array()
		ring.append(Vector2(float(point[0]), float(point[1])))
	return ring
