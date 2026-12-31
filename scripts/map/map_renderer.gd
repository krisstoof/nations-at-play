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
const RegionStyle = preload("res://scripts/map/map_region_style.gd")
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
var _region_admin_levels := {}
var _administrative_fill_colors := {}
var _administrative_border_layers := {}
var _operational_front_orders: Array[Dictionary] = []
var _operational_front_overlays: Dictionary = {}
var _operational_front_effective_scale := 1.0
var _player_country_id := ""
var _administrative_mode_active := true
var _selected_effective_scale := 1.0
var _map_data: MapData
var _mesh_data: MeshData
var _context_data: MapContextData
var _lod_state := MapLodState.new()
var terrain_relief: TerrainRelief
var _last_adm1_load_diagnostics := {}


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


func get_loaded_adm1_country_ids() -> Array[String]:
	return _map_data.get_loaded_adm1_country_ids() if _map_data != null else []


func get_last_adm1_load_diagnostics() -> Dictionary:
	return _last_adm1_load_diagnostics.duplicate(true)


func reset_adm1_load_diagnostics() -> void:
	_last_adm1_load_diagnostics = {
		"adm1_country_timings": {},
		"loaded_country_ids": [],
		"renderer_rebuild_ms": 0.0,
	}


func load_visible_adm1_packages(visible_map_rect: Rect2) -> bool:
	if _lod_state.country_view or _map_data == null or _mesh_data == null \
			or not visible_map_rect.has_area():
		return false
	var margin := maxf(visible_map_rect.size.x, visible_map_rect.size.y) * 0.05
	var load_bounds := visible_map_rect.grow(margin)
	var country_ids := _map_data.get_adm1_country_ids()
	var loaded_any := false
	var country_diagnostics: Dictionary = _last_adm1_load_diagnostics.get(
		"adm1_country_timings", {}).duplicate(true)
	var timing_totals := {}
	for prior_diagnostics in country_diagnostics.values():
		if not prior_diagnostics is Dictionary:
			continue
		for timing_key in prior_diagnostics:
			var timing_value: Variant = prior_diagnostics[timing_key]
			if timing_value is float or timing_value is int:
				timing_totals[timing_key] = float(timing_totals.get(timing_key, 0.0)) \
					+ float(timing_value)
	for country_id in country_ids:
		if _map_data.is_adm1_country_loaded(country_id):
			continue
		var country_bounds := _map_data.get_region_spatial_bounds("ADM0-" + country_id)
		if not country_bounds.has_area() or not country_bounds.intersects(load_bounds):
			continue
		if _map_data.load_adm1_country(country_id) != OK:
			continue
		var diagnostics: Dictionary = _map_data.get_last_adm1_load_diagnostics()
		if _mesh_data.load_adm1_country(country_id, _map_data) != OK:
			continue
		diagnostics.merge(_mesh_data.get_last_adm1_load_diagnostics(), true)
		country_diagnostics[country_id] = diagnostics
		for timing_key in diagnostics:
			var timing_value: Variant = diagnostics[timing_key]
			if timing_value is float or timing_value is int:
				timing_totals[timing_key] = float(timing_totals.get(timing_key, 0.0)) + float(timing_value)
		loaded_any = true
	var renderer_rebuild_ms := float(_last_adm1_load_diagnostics.get("renderer_rebuild_ms", 0.0))
	_last_adm1_load_diagnostics = timing_totals
	_last_adm1_load_diagnostics["adm1_country_timings"] = country_diagnostics
	_last_adm1_load_diagnostics["loaded_country_ids"] = _map_data.get_loaded_adm1_country_ids()
	_last_adm1_load_diagnostics["renderer_rebuild_ms"] = renderer_rebuild_ms
	if loaded_any:
		_rebuild_loaded_regions()
	return loaded_any


func _rebuild_loaded_regions() -> void:
	var renderer_rebuild_started_usec := Time.get_ticks_usec()
	var prior_renderer_rebuild_ms := float(_last_adm1_load_diagnostics.get("renderer_rebuild_ms", 0.0))
	var selected_id := _selected_id
	var selected_scale := _selected_effective_scale
	var country_view := _lod_state.country_view
	var lod_level := _lod_state.level
	var alliances := _alliance_country_ids.duplicate()
	var relief_enabled := terrain_relief != null and terrain_relief._enabled
	if build(_map_data, _mesh_data, _context_data) != OK:
		_last_adm1_load_diagnostics["renderer_rebuild_ms"] = prior_renderer_rebuild_ms + float(
			Time.get_ticks_usec() - renderer_rebuild_started_usec) / 1000.0
		push_error("Unable to rebuild the map after an ADM1 package became ready")
		return
	set_alliance_country_ids(alliances)
	_lod_state.country_view = country_view
	_lod_state.level = lod_level
	if _administrative_borders != null:
		_administrative_borders.visible = not country_view
	if _administrative_mode_active:
		_apply_current_administrative_view_colors()
	for index in _hydrography_layers.size():
		_hydrography_layers[index].visible = index == lod_level
	if terrain_relief != null:
		terrain_relief.set_enabled(relief_enabled)
	if not selected_id.is_empty():
		set_selected_region(selected_id, selected_scale, _get_region_rings(selected_id))
	_sync_operational_front_overlays()
	_last_adm1_load_diagnostics["renderer_rebuild_ms"] = prior_renderer_rebuild_ms + float(
		Time.get_ticks_usec() - renderer_rebuild_started_usec) / 1000.0


func _get_region_rings(region_id: String) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	if _map_data == null:
		return result
	var geometry := _map_data.get_region_geometry(region_id)
	for polygon in geometry.get("polygons", []):
		if not polygon is Dictionary:
			continue
		var exterior := _packed_ring(polygon.get("exterior", []))
		if exterior.size() >= 4:
			result.append(exterior)
		for hole in polygon.get("holes", []):
			var packed_hole := _packed_ring(hole)
			if packed_hole.size() >= 4:
				result.append(packed_hole)
	return result


func get_selection_overlay() -> SelectionOverlay:
	return _selection_overlay


func get_operational_front_region_ids() -> Array[String]:
	var result: Array[String] = []
	for order: Dictionary in _operational_front_orders:
		var region_id := str(order.get("target_region_id", ""))
		if not region_id.is_empty() and not result.has(region_id):
			result.append(region_id)
	return result


func set_operational_fronts(orders: Array[Dictionary], effective_scale: float) -> bool:
	_operational_front_orders.clear()
	for order: Dictionary in orders:
		_operational_front_orders.append(order.duplicate(true))
	_operational_front_effective_scale = effective_scale if effective_scale > 0.0 else 1.0
	var loaded_any := false
	if _map_data != null and _mesh_data != null and _map_data.get_catalog() != null:
		for order: Dictionary in _operational_front_orders:
			var region_id := str(order.get("target_region_id", ""))
			var definition = _map_data.get_catalog().get_region(region_id)
			if definition == null or definition.admin_level != 1 \
					or _map_data.is_adm1_country_loaded(definition.country_id):
				continue
			if _map_data.load_adm1_country(definition.country_id) == OK \
					and _mesh_data.load_adm1_country(definition.country_id, _map_data) == OK:
				loaded_any = true
	if loaded_any:
		_rebuild_loaded_regions()
	else:
		_sync_operational_front_overlays()
	return loaded_any


func set_operational_front_effective_scale(effective_scale: float) -> void:
	if effective_scale <= 0.0:
		return
	_operational_front_effective_scale = effective_scale
	for overlay: SelectionOverlay in _operational_front_overlays.values():
		overlay.set_effective_scale(effective_scale)


func _sync_operational_front_overlays() -> void:
	var wanted := {}
	for order: Dictionary in _operational_front_orders:
		var operation_id := str(order.get("operation_id", ""))
		var region_id := str(order.get("target_region_id", ""))
		if operation_id.is_empty() or region_id.is_empty() or not _views.has(region_id):
			continue
		wanted[operation_id] = true
		var overlay: SelectionOverlay = _operational_front_overlays.get(operation_id)
		if overlay == null or not is_instance_valid(overlay):
			overlay = SelectionOverlay.new()
			overlay.name = "OperationalFront_" + operation_id
			overlay.z_index = 4
			add_child(overlay)
			_operational_front_overlays[operation_id] = overlay
		var color := Color("e05b53")
		match str(order.get("status", "")):
			"awaiting_government_decision":
				color = Color("f2c66d")
			"halted":
				color = Color("ed994e")
		var mesh: ArrayMesh = _selection_overlay.get_outline_mesh(region_id, _get_region_rings(region_id)) \
			if _selection_overlay != null else null
		overlay.show_outline(mesh, _operational_front_effective_scale, color, 5.0)
	for operation_id in _operational_front_overlays.keys():
		if wanted.has(operation_id):
			continue
		var overlay: SelectionOverlay = _operational_front_overlays[operation_id]
		if is_instance_valid(overlay):
			overlay.queue_free()
		_operational_front_overlays.erase(operation_id)


func is_country_view() -> bool:
	return _lod_state.country_view


func get_country_fill_color(country_id: String) -> Color:
	return _country_fill_colors.get(country_id, Color("647b87"))


func get_player_country_id() -> String:
	return _player_country_id


func set_player_country_id(country_id: String) -> void:
	if _player_country_id == country_id and not _views.is_empty():
		return
	_player_country_id = country_id
	_refresh_administrative_styles()


func set_administrative_mode_active(active: bool) -> void:
	if _administrative_mode_active == active:
		return
	_administrative_mode_active = active
	if active:
		_apply_current_administrative_view_colors()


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


func set_lod_scale(zoom: float, meters_per_pixel: float,
		detail_enter_meters_per_pixel: float, reset_visibility: bool = false) -> bool:
	var was_country_view := _lod_state.country_view
	var previous_level := _lod_state.level
	_lod_state.update_country_view_meters_per_pixel(meters_per_pixel,
		detail_enter_meters_per_pixel, reset_visibility)
	var level := _lod_state.update_zoom(zoom)
	if was_country_view != _lod_state.country_view:
		if _administrative_borders != null:
			_administrative_borders.visible = not _lod_state.country_view
		if _administrative_mode_active:
			_apply_current_administrative_view_colors()
		_apply_selected_region_visibility()
	if previous_level != level:
		for i in _hydrography_layers.size():
			_hydrography_layers[i].visible = i == level
	return was_country_view != _lod_state.country_view


## Compatibility helper for tests and callers that only have the map zoom.
## The live camera path supplies measured m/px through set_lod_scale().
func set_lod_zoom(zoom: float) -> bool:
	if not is_finite(zoom) or zoom <= 0.0:
		return set_lod_scale(zoom, INF, 1.0)
	return set_lod_scale(zoom, MapLodState.COUNTRY_EXIT_ZOOM / zoom, 1.0)


func needs_selection_geometry(id: String) -> bool:
	return _views.has(id) and _selection_overlay != null and not _selection_overlay.has_cached_region(id)


func set_selected_region(id: String, effective_scale: float, rings: Array[PackedVector2Array] = []) -> void:
	_selected_effective_scale = effective_scale
	var selected_country_id := _country_id_for_selection(id)
	var valid_id := _views.has(id) or _is_indexed_adm1_selection(id) \
		or (_is_country_selection(id) and _country_fill_colors.has(selected_country_id))
	if id != _selected_id:
		_clear_selected_visuals()
		_selected_id = id if valid_id else ""
	_sync_selected_region_visuals(rings)


func fit(area: Vector2, margin: float = 24.0) -> void:
	var space := area - Vector2.ONE * (margin * 2.0)
	if space.x <= 0 or space.y <= 0 or not area.is_finite() or not _bounds.has_area():
		hide()
		return
	var factor := minf(space.x / _bounds.size.x, space.y / _bounds.size.y)
	scale = Vector2.ONE * factor
	position = area * 0.5 - _bounds.get_center() * factor
	show()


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


func _refresh_administrative_styles() -> void:
	if _views.is_empty():
		return
	var palette: Array[Color] = []
	for color_hex in PALETTE:
		palette.append(Color(color_hex))
	_administrative_fill_colors = RegionStyle.build_administrative_colors(
		get_region_ids(), _region_country_ids, _region_admin_levels,
		_country_fill_colors, _player_country_id, palette,
		_country_border_layer.get_region_neighbors() if _country_border_layer != null else {})
	for region_id in _views:
		var view: RegionView = _views[region_id]
		view.set_administrative_fill_color(_administrative_fill_colors.get(
			region_id, get_country_fill_color(str(_region_country_ids.get(region_id, "")))))
	for country_id in _administrative_border_layers:
		var border_layer: Node2D = _administrative_border_layers[country_id]
		border_layer.modulate = Color(1.0, 1.0, 1.0,
			1.0 if str(country_id) == _player_country_id else 0.5)
	if _administrative_mode_active:
		_apply_current_administrative_view_colors()


func _apply_current_administrative_view_colors() -> void:
	if _lod_state.country_view:
		for region_id in _views:
			var view: RegionView = _views[region_id]
			view.set_fill_color(get_country_fill_color(
				str(_region_country_ids.get(region_id, ""))))
	else:
		_apply_administrative_fill_colors()


func _apply_administrative_fill_colors() -> void:
	for region_id in _administrative_fill_colors:
		if _views.has(region_id):
			(_views[region_id] as RegionView).set_fill_color(_administrative_fill_colors[region_id])


func _apply_selected_region_visibility() -> void:
	_sync_selected_region_visuals()


func _clear_selected_visuals() -> void:
	if _is_country_selection(_selected_id):
		_set_country_regions_selected(_country_id_from_selection(_selected_id), false)
	elif _views.has(_selected_id):
		(_views[_selected_id] as RegionView).set_selected(false)
	if _country_border_layer != null:
		_country_border_layer.set_selected_country_id("")
	if _selection_overlay != null:
		_selection_overlay.visible = false
		_selection_overlay.clear_selection()


func _sync_selected_region_visuals(rings: Array[PackedVector2Array] = []) -> void:
	if _selection_overlay == null or _country_border_layer == null:
		return
	if _selected_id.is_empty():
		_selection_overlay.visible = false
		_country_border_layer.set_selected_country_id("")
		return
	if _is_country_selection(_selected_id):
		var selected_country_id := _country_id_from_selection(_selected_id)
		_set_country_regions_selected(selected_country_id, true)
		_country_border_layer.set_selected_country_id(selected_country_id)
		_selection_overlay.visible = false
		_selection_overlay.clear_selection()
		return
	var parent_country_id := _country_id_for_selection(_selected_id)
	if not _views.has(_selected_id):
		_selection_overlay.visible = false
		_country_border_layer.set_selected_country_id(parent_country_id \
			if _lod_state.country_view and _is_indexed_adm1_selection(_selected_id) else "")
		return
	var hidden_at_country_level := _lod_state.country_view \
		and _should_hide_selected_detail_region(_selected_id)
	var selected_view: RegionView = _views[_selected_id]
	selected_view.set_selected(not hidden_at_country_level)
	if hidden_at_country_level:
		_country_border_layer.set_selected_country_id(parent_country_id)
		_selection_overlay.get_outline_mesh(_selected_id, rings)
		_selection_overlay.visible = false
	else:
		_country_border_layer.set_selected_country_id("")
		_selection_overlay.show_region(_selected_id, rings, _selected_effective_scale)
		_selection_overlay.visible = true

func _set_country_regions_selected(country_id: String, selected: bool) -> void:
	for region_id in _region_country_ids:
		if _region_country_ids[region_id] == country_id and _views.has(region_id):
			(_views[region_id] as RegionView).set_selected(selected)


func _country_id_from_selection(id: String) -> String:
	return id.trim_prefix("ADM0-") if id.begins_with("ADM0-") else ""


func _is_indexed_adm1_selection(id: String) -> bool:
	if _map_data == null:
		return false
	var definition = _map_data.get_catalog().get_region(id)
	return definition != null and definition.admin_level == 1 \
		and _map_data.get_adm1_country_ids().has(definition.country_id)


func _country_id_for_selection(id: String) -> String:
	if _is_country_selection(id):
		return _country_id_from_selection(id)
	var country_id := str(_region_country_ids.get(id, ""))
	if not country_id.is_empty():
		return country_id
	var definition = _map_data.get_catalog().get_region(id) if _map_data != null else null
	return str(definition.country_id) if definition != null else ""


func _should_hide_selected_detail_region(id: String) -> bool:
	var country_id := str(_region_country_ids.get(id, ""))
	if country_id.is_empty() or int(_region_admin_levels.get(id, 0)) <= 0:
		return false
	var detail_region_count := 0
	for region_id in _views:
		if str(_region_country_ids.get(region_id, "")) != country_id:
			continue
		var admin_level := int(_region_admin_levels.get(region_id, 0))
		if admin_level == 0:
			return true
		if admin_level > 0:
			detail_region_count += 1
			if detail_region_count > 1:
				return true
	return false


func _is_country_selection(id: String) -> bool:
	return id.begins_with("ADM0-")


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
	var region_admin_levels := {}
	var pending_country_borders := CountryBorderLayer.new()
	var outlines := data.get_polish_outlines()
	var hydrography_layers: Array[Node2D] = []
	var hydrography_segment_counts: Array[int] = []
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
	var pending_administrative_borders := Node2D.new()
	pending_administrative_borders.name = "AdministrativeBorders"
	pending_administrative_borders.visible = false
	pending_administrative_borders.z_index = 1
	var administrative_border_layers := {}
	var internal_border_vertices: Dictionary = pending_country_borders.get_administrative_vertices_by_country()
	var border_country_ids: Array = internal_border_vertices.keys()
	border_country_ids.sort()
	for border_country_id in border_country_ids:
		var vertices: PackedVector2Array = internal_border_vertices[border_country_id]
		if vertices.is_empty():
			continue
		if vertices.size() < 2 or vertices.size() % 2 != 0:
			pending.free()
			return ERR_INVALID_DATA
		var border_layer := BorderTiles.build(vertices, CountryBorderLayer.BORDER_COLOR)
		if border_layer == null:
			pending.free()
			return ERR_CANT_CREATE
		border_layer.name = "ADM1Borders-" + str(border_country_id)
		border_layer.modulate = Color(1.0, 1.0, 1.0, 0.5)
		pending_administrative_borders.add_child(border_layer)
		administrative_border_layers[border_country_id] = border_layer
	pending.add_child(pending_administrative_borders)
	if not outlines.is_empty():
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
		var color: Color = country_colors.get(definition.country_id, Color("647b87"))
		if view.build(id, meshes.get_region_mesh_data(id), color) != OK:
			pending.free()
			return ERR_CANT_CREATE
		views[id] = view
		region_country_ids[id] = definition.country_id
		region_admin_levels[id] = definition.admin_level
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
	_region_admin_levels = region_admin_levels
	_country_fill_colors = country_colors
	_administrative_border_layers = administrative_border_layers
	_bounds = data.get_map_bounds()
	_camera_bounds = _bounds.merge(context.get_camera_bounds()) if context != null else _bounds
	add_child(_layer)
	_context_land_layer = pending_context
	_country_border_layer = pending_country_borders
	_alliance_border_overlay = pending_alliance_overlay
	_alliance_country_ids.clear()
	_administrative_borders = pending_administrative_borders
	_hydrography_layers = hydrography_layers
	_hydrography_segment_counts = hydrography_segment_counts
	_lod_state.reset()
	set_lod_zoom(1.0)
	_refresh_administrative_styles()
	_selection_overlay = SelectionOverlay.new()
	_selection_overlay.name = "RegionSelectionOverlay"
	_selection_overlay.z_index = 2
	_prebuild_country_selection_outlines(data, meshes, _selection_overlay)
	add_child(_selection_overlay)
	_selected_id = ""
	_map_data = data
	_mesh_data = meshes
	_context_data = context
	_sync_operational_front_overlays()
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
