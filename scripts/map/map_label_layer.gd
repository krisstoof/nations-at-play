extends Control
class_name MapLabelLayer

const Layout = preload("res://scripts/map/map_label_layout.gd")
const Style = preload("res://scripts/map/map_label_style.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const HitTester = preload("res://scripts/map/region_hit_tester.gd")

var _definitions: Array[Dictionary] = []
var _definitions_by_id := {}
var _labels: Dictionary = {}
var _visible_state := {}
var _visible_markers := {}
var _screen_positions := {}
var _screen_rects := {}
var _country_map_placements := {}
var _text_measurements := {}
var _active_exclusions: Array[Rect2] = []
var _layout_cache := {}
var _layout_order: Array[String] = []
var _label_font_sizes := {}
var _camera: CameraController
var _catalog: Variant
var _hit_tester: HitTester
var _exclusion_provider: Callable
var _font: Font
var _layout_refresh_count := 0
var _ui_update_count := 0
var _last_transform_zoom := -1.0
var _last_camera_position := Vector2.ZERO
var _relayout_timer: Timer
var _map_space_layer: Node2D
var _last_effective_scale := -1.0
var _country_view := false
var _country_map_placement_build_count := 0
var _country_map_placement_max_effective_scale := 0.0

const CITY_DETAIL_ZOOM := 8.0
const CITY_DETAIL_PRIORITY := 80
const RELAYOUT_DEBOUNCE_SECONDS := 0.14
const COUNTRY_ZOOM_SEARCH_STEPS := 5
const COUNTRY_MAP_CANDIDATES_PER_FONT_SIZE := 3


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	clip_contents = true
	_map_space_layer = Node2D.new()
	_map_space_layer.name = "MapSpaceLabels"
	add_child(_map_space_layer)
	_font = ThemeDB.fallback_font
	_relayout_timer = Timer.new()
	_relayout_timer.one_shot = true
	_relayout_timer.wait_time = RELAYOUT_DEBOUNCE_SECONDS
	_relayout_timer.timeout.connect(refresh_layout)
	add_child(_relayout_timer)
	visibility_changed.connect(_on_visibility_changed)
	resized.connect(refresh_layout)


func _exit_tree() -> void:
	if _map_space_layer != null and is_instance_valid(_map_space_layer):
		_map_space_layer.queue_free()


func configure(definitions: Array[Dictionary], catalog: Variant, camera: CameraController,
		exclusion_provider: Callable = Callable(), country_view: bool = false,
		hit_tester: HitTester = null) -> Error:
	if catalog == null or camera == null or definitions.is_empty():
		return ERR_INVALID_PARAMETER
	_camera = camera
	_catalog = catalog
	_hit_tester = hit_tester
	_exclusion_provider = exclusion_provider
	_country_view = country_view
	_country_map_placements.clear()
	_country_map_placement_build_count = 0
	_country_map_placement_max_effective_scale = 0.0
	_sync_map_space_transform()
	_definitions = definitions.duplicate(true)
	for definition in _definitions:
		_definitions_by_id[definition.id] = definition
		var text := _text_for(definition)
		var label := Label.new()
		label.name = "Label_" + str(definition.id).replace(":", "_").replace("-", "_")
		label.text = text
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.focus_mode = Control.FOCUS_NONE
		label.add_theme_font_override("font", _font)
		label.add_theme_font_size_override("font_size", _font_size(definition))
		label.add_theme_color_override("font_color", _color(definition))
		label.add_theme_color_override("font_outline_color", Style.HALO_COLOR)
		label.add_theme_constant_override("outline_size", 3)
		if definition.kind == "country" and definition.country_id == "PL":
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_map_space_layer.add_child(label)
		_labels[definition.id] = label
		_visible_state[definition.id] = false
	if not _camera.transform_changed.is_connected(_on_camera_transform_changed):
		_camera.transform_changed.connect(_on_camera_transform_changed)
	refresh_layout()
	return OK


func set_country_view(country_view: bool) -> void:
	if _country_view == country_view:
		return
	_country_view = country_view
	if not _layout_cache.is_empty():
		_apply_cached_positions(_get_zoom())
	_schedule_layout_refresh()


func set_exclusions_changed() -> void:
	var exclusions := _get_current_exclusions()
	if exclusions == _active_exclusions:
		return
	_active_exclusions = exclusions
	if _layout_cache.is_empty():
		refresh_layout()
		return
	# Cached positions remain collision-free. UI changes only hide or restore a
	# label whose current rectangle intersects an exclusion.
	_apply_cached_positions(_get_zoom())


func refresh_layout(_scale: float = 0.0) -> void:
	if _camera == null or not is_instance_valid(_camera) or _definitions.is_empty():
		return
	if _relayout_timer != null:
		_relayout_timer.stop()
	_layout_refresh_count += 1
	var zoom := _get_zoom()
	_ensure_country_map_placements()
	_active_exclusions = _get_current_exclusions()
	var layout_items: Array[Dictionary] = []
	for definition in _definitions:
		var id: String = definition.id
		var kind: String = definition.kind
		var label_should_be_visible := _label_should_be_visible(definition, zoom)
		_visible_state[id] = label_should_be_visible
		if not label_should_be_visible:
			continue
		var label: Label = _labels[id]
		var anchor: Vector2 = _camera.map_to_screen(Vector2(definition.map_position[0], definition.map_position[1]))
		var font_size := _font_size(definition, zoom)
		var measured := _measure_text(kind, label.text, font_size).max(label.size)
		var item := {"id": id, "kind": kind, "anchor": anchor, "size": measured,
			"font_size": font_size, "priority": _layout_priority(definition, zoom),
			"close_detail_city": kind == "city" and zoom >= CITY_DETAIL_ZOOM}
		if kind == "country":
			var font_size_variants: Array[Dictionary] = []
			for variant_font_size in _country_font_sizes(definition, zoom):
				var variant_size := _measure_text(kind, label.text, variant_font_size).max(label.size)
				var country_candidates: Array[Dictionary] = []
				for placement in _country_map_placements.get(id, {}).get(variant_font_size, []):
					if _camera.get_effective_scale() + 0.000001 \
							< float(placement.minimum_effective_scale):
						continue
					if not _country_placement_is_contained(placement.map_center, variant_size,
							str(definition.get("country_id", "")), _camera.get_effective_scale()):
						continue
					var placement_center: Vector2 = _camera.map_to_screen(placement.map_center)
					country_candidates.append({
						"position": placement_center - variant_size * 0.5,
						"map_center": placement.map_center,
						"minimum_effective_scale": placement.minimum_effective_scale,
					})
				font_size_variants.append({"font_size": variant_font_size,
					"size": variant_size, "country_candidates": country_candidates})
			item["font_size_variants"] = font_size_variants
			item["country_positions_precomputed"] = _hit_tester != null
		elif kind == "region":
			var region_font_variants: Array[Dictionary] = []
			for variant_font_size in [font_size, font_size - 2, font_size - 4, font_size - 6]:
				if variant_font_size < 11:
					continue
				region_font_variants.append({"font_size": variant_font_size,
					"size": _measure_text(kind, label.text, variant_font_size)})
			item["font_size_variants"] = region_font_variants
			item["region_contains_rect"] = Callable(self, "_region_contains_rect").bind(
				str(definition.get("region_id", "")))
		layout_items.append(item)
	var solved := Layout.solve(layout_items, size, _active_exclusions)
	var next_cache := {}
	var next_order: Array[String] = []
	var next_marker_visibility := {}
	var next_positions := {}
	var next_screen_rects := {}
	var solved_ids := {}
	for result in solved:
		var id: String = result.id
		var definition: Dictionary = _definitions_by_id[id]
		var kind: String = definition.kind
		var label: Label = _labels[id]
		var font_size := int(result.get("font_size", _font_size(definition, zoom)))
		var entry := {"kind": kind, "label_visible": bool(result.visible),
			"rect_size": result.rect.size, "font_size": font_size}
		if kind == "country":
			entry["country_candidates_by_font"] = _country_map_placements.get(id, {})
			entry["country_font_sizes"] = _country_font_sizes(definition, zoom)
		if result.visible:
			var map_center: Vector2 = result.get("map_center",
				_camera.screen_to_map(result.rect.get_center()))
			entry["map_center"] = map_center
			if kind == "country" and _hit_tester != null:
				entry["minimum_country_effective_scale"] = float(
					result.get("minimum_effective_scale", _camera.get_effective_scale()))
			_apply_label_state(id, true, result.rect, font_size, true)
			next_positions[id] = result.rect.position
			next_screen_rects[id] = result.rect
		else:
			_apply_label_state(id, false, Rect2(), font_size, true)
		if kind == "city":
			var marker_map_position := Vector2(definition.map_position[0], definition.map_position[1])
			entry["marker_map_position"] = marker_map_position
			var marker_visible := bool(result.get("marker_visible", false))
			next_marker_visibility[id] = marker_visible
			if marker_visible:
				next_positions["marker:" + id] = _camera.map_to_screen(marker_map_position)
		next_cache[id] = entry
		next_order.append(id)
		solved_ids[id] = true
	for id in _labels:
		if not solved_ids.has(id):
			var definition: Dictionary = _definitions_by_id[id]
			_apply_label_state(str(id), false, Rect2(), _font_size(definition), true)
	_layout_cache = next_cache
	_layout_order = next_order
	_last_transform_zoom = zoom
	_last_camera_position = _camera.camera_state.position
	_last_effective_scale = _camera.get_effective_scale()
	_screen_rects = next_screen_rects
	_update_screen_state(next_positions, next_marker_visibility)


func _on_camera_transform_changed(_effective_scale: float) -> void:
	if _camera == null or not is_instance_valid(_camera):
		return
	var zoom := _get_zoom()
	var zoom_changed := not is_equal_approx(zoom, _last_transform_zoom)
	var camera_position := _camera.camera_state.position
	var effective_scale_changed := not is_equal_approx(_camera.get_effective_scale(),
		_last_effective_scale)
	if not zoom_changed and not effective_scale_changed and camera_position == _last_camera_position:
		return
	if _layout_cache.is_empty():
		refresh_layout()
		return
	_apply_cached_positions(zoom)
	_last_transform_zoom = zoom
	_last_camera_position = camera_position
	if _relayout_timer != null:
		if zoom_changed or (not _country_view and not effective_scale_changed):
			# Detailed maps may bring new labels into the viewport. Solve once after
			# motion stops. Zoom visibility transitions also wait for this single solve.
			_relayout_timer.start()


func _schedule_layout_refresh() -> void:
	if _layout_cache.is_empty() or _relayout_timer == null:
		refresh_layout()
		return
	_relayout_timer.start()


func _apply_cached_positions(zoom: float) -> void:
	var occupied: Array[Rect2] = []
	var next_marker_visibility := {}
	var next_positions := {}
	var next_screen_rects := {}
	var effective_scale := _camera.get_effective_scale()
	var update_label_transform := not is_equal_approx(effective_scale, _last_effective_scale)
	var zoom_changed := not is_equal_approx(zoom, _last_transform_zoom)
	for id in _layout_order:
		var entry: Dictionary = _layout_cache[id]
		var kind: String = entry.kind
		var definition: Dictionary = _definitions_by_id[id]
		var label: Label = _labels[id]
		var marker_visible := false
		if kind == "city":
			var marker_center: Vector2 = _camera.map_to_screen(entry.marker_map_position)
			var marker := Rect2(marker_center - Vector2.ONE * (Layout.CITY_MARKER_SIZE * 0.5),
				Vector2.ONE * Layout.CITY_MARKER_SIZE)
			marker_visible = _rect_within_view(marker) and not _rect_excluded(marker) \
				and not _rect_collides(marker, occupied)
			if marker_visible:
				occupied.append(marker)
				next_positions["marker:" + id] = marker_center
			next_marker_visibility[id] = marker_visible
		var style_visible := _label_should_be_visible(definition, zoom)
		var label_visible := bool(entry.label_visible) and style_visible \
			and (kind != "city" or marker_visible)
		var rect := Rect2()
		var font_size := int(entry.font_size)
		var update_this_transform := update_label_transform
		if kind == "country" and style_visible:
			if label_visible:
				var country_center: Vector2 = _camera.map_to_screen(entry.map_center)
				var country_size: Vector2 = entry.rect_size
				rect = Rect2(country_center - country_size * 0.5, country_size)
				label_visible = _rect_within_view(rect) and not _rect_excluded(rect) \
					and effective_scale + 0.000001 >= float(
						entry.get("minimum_country_effective_scale", 0.0))
				if label_visible:
					label_visible = not _rect_collides(rect, occupied, 1.5)
			if not label_visible:
				var placement := _find_cached_country_placement(entry, effective_scale, occupied)
				if not placement.is_empty():
					var placement_center: Vector2 = placement.map_center
					var placement_size: Vector2 = placement.rect_size
					rect = Rect2(_camera.map_to_screen(placement_center) - placement_size * 0.5,
						placement_size)
					var previous_map_center: Vector2 = entry.get("map_center", Vector2.ZERO)
					update_this_transform = update_this_transform \
						or not entry.has("map_center") or previous_map_center != placement_center
					entry["label_visible"] = true
					entry["map_center"] = placement_center
					entry["rect_size"] = placement_size
					entry["font_size"] = int(placement.font_size)
					entry["minimum_country_effective_scale"] = float(
						placement.minimum_effective_scale)
					font_size = int(placement.font_size)
					label_visible = true
				else:
					entry["label_visible"] = false
					rect = Rect2()
		elif label_visible:
			var screen_center: Vector2 = _camera.map_to_screen(entry.map_center)
			var rect_size: Vector2 = entry.rect_size
			rect = Rect2(screen_center - rect_size * 0.5, rect_size)
			label_visible = _rect_within_view(rect) and not _rect_excluded(rect)
			if label_visible and (zoom_changed or update_label_transform):
				label_visible = not _rect_collides(rect, occupied, 1.5)
		if label_visible:
			occupied.append(rect)
			next_positions[id] = rect.position
			next_screen_rects[id] = rect
		_apply_label_state(id, label_visible, rect, font_size, update_this_transform)
	_last_effective_scale = effective_scale
	_screen_rects = next_screen_rects
	_update_screen_state(next_positions, next_marker_visibility)


func _find_cached_country_placement(entry: Dictionary, effective_scale: float,
		occupied: Array[Rect2]) -> Dictionary:
	var candidates_by_font: Dictionary = entry.get("country_candidates_by_font", {})
	var font_sizes: Array = entry.get("country_font_sizes", [])
	for font_size in font_sizes:
		for placement in candidates_by_font.get(font_size, []):
			if effective_scale + 0.000001 < float(placement.minimum_effective_scale):
				continue
			var rect_size: Vector2 = placement.rect_size
			var screen_center: Vector2 = _camera.map_to_screen(placement.map_center)
			var rect := Rect2(screen_center - rect_size * 0.5, rect_size)
			if not _rect_within_view(rect) or _rect_excluded(rect) \
					or _rect_collides(rect, occupied, 1.5):
				continue
			return placement
	return {}


func _country_placement_is_contained(map_center: Vector2, screen_size: Vector2,
		country_id: String, effective_scale: float) -> bool:
	return _hit_tester == null or _country_contains_map_rect_at_scale(map_center, screen_size,
		country_id, effective_scale)


func _label_should_be_visible(definition: Dictionary, zoom: float) -> bool:
	var visible := Style.is_visible(str(definition.kind), zoom,
		bool(_visible_state.get(definition.id, false)), str(definition.get("role", "")))
	if definition.kind == "region" and _country_view:
		visible = false
	if definition.kind == "city" and _country_view \
			and not Style.is_capital(str(definition.get("role", ""))):
		visible = false
	return visible


func _get_zoom() -> float:
	if _camera.camera_state.base_scale <= 0.0:
		return 1.0
	return _camera.get_effective_scale() / _camera.camera_state.base_scale


func _get_current_exclusions() -> Array[Rect2]:
	var exclusions: Array[Rect2] = []
	if _exclusion_provider.is_valid():
		var supplied: Variant = _exclusion_provider.call()
		if supplied is Array:
			exclusions.assign(supplied)
	return exclusions


func _rect_within_view(rect: Rect2) -> bool:
	return Layout._within(rect, size)


func _rect_excluded(rect: Rect2) -> bool:
	return Layout._excluded(rect, _active_exclusions)


func _rect_collides(rect: Rect2, occupied: Array[Rect2], padding: float = 0.0) -> bool:
	var padded := rect.grow(padding)
	for prior in occupied:
		if padded.intersects(prior.grow(padding)):
			return true
	return false


func _apply_label_state(id: String, visible: bool, rect: Rect2, font_size: int,
		update_transform: bool) -> void:
	var label: Label = _labels[id]
	var changed := false
	if label.visible != visible:
		label.visible = visible
		changed = true
	if update_transform and rect.has_area():
		var map_position := _camera.screen_to_map(rect.position)
		var effective_scale := maxf(_camera.get_effective_scale(), 0.000001)
		var inverse_scale := Vector2.ONE / effective_scale
		if label.position != map_position:
			label.position = map_position
			changed = true
		if label.scale != inverse_scale:
			label.scale = inverse_scale
			changed = true
	if visible:
		# Apply the selected font before sizing the Control so the measured layout
		# and the rendered label use the same font state.
		if int(_label_font_sizes.get(id, -1)) != font_size:
			label.add_theme_font_size_override("font_size", font_size)
			_label_font_sizes[id] = font_size
			changed = true
		var actual_size := label.size.max(rect.size)
		if label.size != actual_size:
			label.size = actual_size
			changed = true
	if changed:
		_ui_update_count += 1


func _update_screen_state(next_positions: Dictionary, next_marker_visibility: Dictionary) -> void:
	if next_positions == _screen_positions and next_marker_visibility == _visible_markers:
		return
	var marker_positions_changed := false
	for definition in _definitions:
		if definition.kind != "city":
			continue
		var marker_id: String = "marker:" + str(definition.id)
		if next_positions.get(marker_id, null) != _screen_positions.get(marker_id, null):
			marker_positions_changed = true
	_screen_positions = next_positions
	_visible_markers = next_marker_visibility
	if marker_positions_changed:
		queue_redraw()


func get_label_rect(label_id: String) -> Rect2:
	var label: Label = _labels.get(label_id)
	return _screen_rects.get(label_id, Rect2()) if label != null and label.visible else Rect2()


func get_visible_label_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in _labels:
		if (_labels[key] as Label).visible:
			ids.append(str(key))
	ids.sort()
	return ids


func is_city_marker_visible(label_id: String) -> bool:
	return bool(_visible_markers.get(label_id, false))


func _text_for(definition: Dictionary) -> String:
	if definition.kind == "country":
		var country = _catalog.get_country(str(definition.get("country_id", "")))
		return Style.label_text(definition, country.name if country != null else "")
	if definition.kind == "region":
		var region: Variant = _catalog.get_region(str(definition.region_id))
		return Style.label_text(definition, region.name if region != null else "")
	return Style.label_text(definition)


func _font_size(definition: Dictionary, zoom: float = 1.0) -> int:
	return Style.font_size(str(definition.get("kind", "")), definition, zoom)


func _country_font_sizes(definition: Dictionary, zoom: float = 1.0) -> Array[int]:
	var first_size := _font_size(definition, zoom)
	var minimum_size := mini(first_size, 10)
	var sizes: Array[int] = [first_size]
	var next_size := first_size
	while next_size > minimum_size:
		next_size = maxi(minimum_size, next_size - 2)
		if not sizes.has(next_size):
			sizes.append(next_size)
	return sizes


func _country_placement_font_sizes(definition: Dictionary) -> Array[int]:
	var maximum_size := _font_size(definition, Style.COUNTRY_DETAIL_ENTER_ZOOM + 2.0)
	var minimum_size := mini(maximum_size, 10)
	var sizes: Array[int] = []
	for font_size in range(maximum_size, minimum_size - 1, -2):
		sizes.append(font_size)
	if sizes.is_empty() or sizes[-1] != minimum_size:
		sizes.append(minimum_size)
	return sizes


func _measure_text(kind: String, text: String, font_size: int) -> Vector2:
	var key := "%s|%s|%d" % [kind, text, font_size]
	var measured: Vector2 = _text_measurements.get(key, Vector2.ZERO)
	if measured == Vector2.ZERO:
		measured = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			font_size) + Vector2(0.0, 4.0)
		measured.y += 4.0
		_text_measurements[key] = measured
	return measured


func _layout_priority(definition: Dictionary, zoom: float) -> int:
	var priority := int(definition.get("priority", 0))
	if definition.get("kind", "") == "country" \
			and zoom >= Style.COUNTRY_DETAIL_ENTER_ZOOM:
		# At detailed zoom, province and city names stay ahead of national labels.
		priority = maxi(10, priority - 40)
	if definition.get("kind", "") == "city" and zoom >= CITY_DETAIL_ZOOM:
		priority = maxi(priority, CITY_DETAIL_PRIORITY)
	return priority


func _country_contains_rect(rect: Rect2, country_id: String) -> bool:
	if country_id.is_empty() or _hit_tester == null or _camera == null:
		return false
	return _country_contains_map_rect(_camera.screen_to_map(rect.get_center()), rect.size,
		country_id, _get_zoom())


func _region_contains_rect(rect: Rect2, region_id: String) -> bool:
	if _hit_tester == null or _camera == null or region_id.is_empty():
		return true
	var inner_rect := rect.grow(-2.0)
	if not inner_rect.has_area():
		return false
	var sample_points := [inner_rect.get_center(), inner_rect.position,
		Vector2(inner_rect.end.x, inner_rect.position.y), inner_rect.end,
		Vector2(inner_rect.position.x, inner_rect.end.y)]
	for screen_point: Vector2 in sample_points:
		if not _hit_tester.is_position_in_region(region_id, _camera.screen_to_map(screen_point)):
			return false
	return true


func _country_contains_map_rect(map_center: Vector2, screen_size: Vector2,
		country_id: String, zoom: float) -> bool:
	if country_id.is_empty() or _hit_tester == null or _camera == null:
		return false
	return _country_contains_map_rect_at_scale(map_center, screen_size, country_id,
		_camera.camera_state.base_scale * zoom)


func _country_contains_map_rect_at_scale(map_center: Vector2, screen_size: Vector2,
		country_id: String, effective_scale: float) -> bool:
	if country_id.is_empty() or _hit_tester == null or _camera == null:
		return false
	if effective_scale <= 0.0:
		return false
	# Keep a small interior margin so the rendered halo and font rounding do not
	# place the visible glyph edges on a political boundary.
	var half_size := (screen_size * 0.5 + Vector2.ONE * 5.0) / effective_scale
	var sample_positions: Array[Vector2] = [
		map_center + Vector2(-half_size.x, -half_size.y),
		map_center + Vector2(half_size.x, -half_size.y),
		map_center + half_size,
		map_center + Vector2(-half_size.x, half_size.y),
		map_center + Vector2(0.0, -half_size.y),
		map_center + Vector2(half_size.x, 0.0),
		map_center + Vector2(0.0, half_size.y),
		map_center + Vector2(-half_size.x, 0.0),
		map_center,
	]
	for map_position in sample_positions:
		if not _hit_tester.is_position_in_country(country_id, map_position):
			return false
	return true


func _minimum_country_effective_scale(map_center: Vector2, screen_size: Vector2,
		country_id: String, minimum_scale: float, maximum_scale: float) -> float:
	if maximum_scale <= minimum_scale + 0.000001:
		return INF
	if _country_contains_map_rect_at_scale(map_center, screen_size, country_id, minimum_scale):
		return minimum_scale
	if not _country_contains_map_rect_at_scale(map_center, screen_size, country_id, maximum_scale):
		return INF
	var lower_bound := minimum_scale
	var upper_bound := maximum_scale
	for _step in COUNTRY_ZOOM_SEARCH_STEPS:
		var test_zoom := (lower_bound + upper_bound) * 0.5
		if _country_contains_map_rect_at_scale(map_center, screen_size, country_id, test_zoom):
			upper_bound = test_zoom
		else:
			lower_bound = test_zoom
	return upper_bound


func _ensure_country_map_placements() -> void:
	if _hit_tester == null or _camera == null:
		return
	var maximum_scale := _camera.camera_state.base_scale * _camera.camera_state.max_zoom
	if maximum_scale <= 0.0:
		return
	if maximum_scale > _country_map_placement_max_effective_scale + 0.000001:
		_country_map_placements.clear()
		_country_map_placement_max_effective_scale = maximum_scale
	var minimum_scale := _camera.camera_state.base_scale * _camera.camera_state.min_zoom
	for definition in _definitions:
		if str(definition.get("kind", "")) != "country":
			continue
		var definition_id := str(definition.get("id", ""))
		if _country_map_placements.has(definition_id):
			continue
		_country_map_placements[definition_id] = _build_country_map_placements(
				definition, _labels[definition_id], minimum_scale, maximum_scale)
		_country_map_placement_build_count += 1


func _build_country_map_placements(definition: Dictionary, label: Label,
		minimum_scale: float, maximum_scale: float) -> Dictionary:
	var country_id := str(definition.get("country_id", ""))
	var placements_by_font := {}
	if country_id.is_empty() or _hit_tester == null or _camera == null:
		return placements_by_font
	var anchor := Vector2(definition.map_position[0], definition.map_position[1])
	var base_scale := _camera.camera_state.base_scale
	var placement_zooms := [
		{"zoom": Style.COUNTRY_EXIT_ZOOM, "minimum_scale": minimum_scale,
			"maximum_scale": base_scale * Style.COUNTRY_EXIT_ZOOM},
		{"zoom": Style.COUNTRY_DETAIL_ENTER_ZOOM,
			"minimum_scale": base_scale * Style.COUNTRY_DETAIL_ENTER_ZOOM,
			"maximum_scale": maximum_scale},
	]
	for font_size in _country_placement_font_sizes(definition):
		var screen_size := _measure_text("country", label.text, font_size).max(label.size)
		var placements: Array[Dictionary] = []
		for zoom_definition: Dictionary in placement_zooms:
			var zoom := float(zoom_definition.zoom)
			var placement_minimum_scale := float(zoom_definition.minimum_scale)
			var placement_maximum_scale := float(zoom_definition.maximum_scale)
			var zoom_placement_count := 0
			for map_center in _country_map_center_candidates(country_id, anchor, screen_size, zoom):
				if not _country_contains_map_rect_at_scale(map_center, screen_size, country_id,
						placement_maximum_scale):
					continue
				var minimum_effective_scale := _minimum_country_effective_scale(map_center,
					screen_size, country_id, placement_minimum_scale, placement_maximum_scale)
				if not is_finite(minimum_effective_scale):
					continue
				placements.append({"map_center": map_center, "rect_size": screen_size,
					"font_size": font_size, "minimum_effective_scale": minimum_effective_scale})
				zoom_placement_count += 1
				if zoom_placement_count >= COUNTRY_MAP_CANDIDATES_PER_FONT_SIZE:
					break
		placements_by_font[font_size] = placements
	return placements_by_font


func _country_map_center_candidates(country_id: String, anchor: Vector2, screen_size: Vector2,
		zoom: float) -> Array[Vector2]:
	var candidates: Array[Vector2] = [anchor]
	var bounds: Rect2 = _hit_tester.get_country_bounds(country_id)
	var effective_scale := _camera.camera_state.base_scale * zoom
	if not bounds.has_area() or effective_scale <= 0.0:
		return candidates
	var half_size := screen_size * 0.5 / effective_scale
	var minimum_center := bounds.position + half_size
	var maximum_center := bounds.end - half_size
	if maximum_center.x < minimum_center.x or maximum_center.y < minimum_center.y:
		return candidates
	var horizontal_step := maxf(screen_size.x * 0.7, 18.0) / effective_scale
	var vertical_step := maxf(screen_size.y * 0.8, 16.0) / effective_scale
	var columns := clampi(ceili((maximum_center.x - minimum_center.x) / horizontal_step) + 1, 1, 9)
	var rows := clampi(ceili((maximum_center.y - minimum_center.y) / vertical_step) + 1, 1, 9)
	for row in rows:
		var vertical_t := 0.5 if rows == 1 else float(row) / float(rows - 1)
		for column in columns:
			var horizontal_t := 0.5 if columns == 1 else float(column) / float(columns - 1)
			var point := Vector2(lerpf(minimum_center.x, maximum_center.x, horizontal_t),
				lerpf(minimum_center.y, maximum_center.y, vertical_t))
			if not candidates.has(point):
				candidates.append(point)
	candidates.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		var a_distance := a.distance_squared_to(anchor)
		var b_distance := b.distance_squared_to(anchor)
		if not is_equal_approx(a_distance, b_distance):
			return a_distance < b_distance
		return a.y < b.y if not is_equal_approx(a.y, b.y) else a.x < b.x)
	return candidates


func _sync_map_space_transform() -> void:
	if _map_space_layer == null or not is_instance_valid(_map_space_layer) \
			or _camera == null or not is_instance_valid(_camera):
		return
	var map_root := _camera.get_map_root()
	if map_root == null or _map_space_layer.get_parent() == map_root:
		return
	var current_parent := _map_space_layer.get_parent()
	if current_parent != null:
		current_parent.remove_child(_map_space_layer)
	map_root.add_child(_map_space_layer)
	_map_space_layer.transform = Transform2D.IDENTITY
	_map_space_layer.z_index = z_index
	_map_space_layer.visible = is_visible_in_tree()


func _on_visibility_changed() -> void:
	if _map_space_layer != null and is_instance_valid(_map_space_layer):
		_map_space_layer.visible = is_visible_in_tree()


func _color(definition: Dictionary) -> Color:
	if definition.kind == "country":
		return Style.COUNTRY_COLOR
	if definition.kind == "region":
		return Style.REGION_COLOR
	return Style.CAPITAL_COLOR if Style.is_capital(str(definition.get("role", ""))) else Style.CITY_COLOR


func _draw() -> void:
	for definition in _definitions:
		if definition.kind != "city" or not _visible_markers.get(definition.id, false):
			continue
		var point: Vector2 = _camera.map_to_screen(Vector2(definition.map_position[0], definition.map_position[1]))
		if Style.is_capital(str(definition.get("role", ""))):
			var star := PackedVector2Array()
			for i in 10:
				var radius := 7.0 if i % 2 == 0 else 3.2
				star.append(point + Vector2.UP.rotated(PI * i / 5.0) * radius)
			draw_colored_polygon(star, Style.CAPITAL_COLOR)
			draw_polyline(star + PackedVector2Array([star[0]]), Style.HALO_COLOR, 1.0, true)
		else:
			draw_circle(point, 5.5, Style.HALO_COLOR, true, -1.0, true)
			draw_circle(point, 3.0, Style.CITY_COLOR, true, -1.0, true)
