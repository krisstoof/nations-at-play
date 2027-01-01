extends Control
class_name MapLabelLayer

const Layout = preload("res://scripts/map/map_label_layout.gd")
const Style = preload("res://scripts/map/map_label_style.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const HitTester = preload("res://scripts/map/region_hit_tester.gd")
const GeographicNameResolver = preload("res://scripts/data/geographic_name_resolver.gd")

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
var _relayout_deadline_usec := 0
var _map_space_layer: Node2D
var _last_effective_scale := -1.0
var _country_view := false
var _country_map_placement_build_count := 0
var _geometry_check_count := 0
var _country_placement_build_usec := 0
var _country_map_placement_max_effective_scale := 0.0
var _capital_star := PackedVector2Array()
var _capital_outline := PackedVector2Array()

const CITY_DETAIL_ZOOM := 8.0
const CITY_DETAIL_PRIORITY := 80
const RELAYOUT_DEBOUNCE_SECONDS := 0.14
const COUNTRY_ZOOM_SEARCH_STEPS := 5
const COUNTRY_MAP_CANDIDATES_PER_FONT_SIZE := 3
const COUNTRY_CACHE_REFERENCE_VIEWPORT := Vector2(1920, 1080)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	clip_contents = true
	_map_space_layer = Node2D.new()
	_map_space_layer.name = "MapSpaceLabels"
	add_child(_map_space_layer)
	_font = ThemeDB.fallback_font
	for index in 10:
		var radius := 7.0 if index % 2 == 0 else 3.2
		_capital_star.append(Vector2.UP.rotated(PI * index / 5.0) * radius)
	_capital_outline = _capital_star + PackedVector2Array([_capital_star[0]])
	_relayout_timer = Timer.new()
	_relayout_timer.one_shot = true
	_relayout_timer.wait_time = RELAYOUT_DEBOUNCE_SECONDS
	_relayout_timer.timeout.connect(_on_relayout_timeout)
	add_child(_relayout_timer)
	visibility_changed.connect(_on_visibility_changed)
	resized.connect(_schedule_layout_refresh)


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
	return set_definitions(definitions)


func set_definitions(definitions: Array[Dictionary]) -> Error:
	if _camera == null or _catalog == null or definitions.is_empty():
		return ERR_INVALID_PARAMETER
	for label in _labels.values():
		if label is Label and is_instance_valid(label):
			label.free()
	_definitions.clear()
	_definitions_by_id.clear()
	_labels.clear()
	_visible_state.clear()
	_visible_markers.clear()
	_screen_positions.clear()
	_screen_rects.clear()
	_country_map_placements.clear()
	_layout_cache.clear()
	_layout_order.clear()
	_label_font_sizes.clear()
	_text_measurements.clear()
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


func invalidate_layout() -> void:
	_schedule_layout_refresh(true)


func set_exclusions_changed() -> void:
	var exclusions := _get_current_exclusions()
	if exclusions == _active_exclusions:
		return
	_active_exclusions = exclusions
	if _layout_cache.is_empty():
		refresh_layout()
		return
	# The overlay receives the camera signal first. Its exclusions will be used
	# by the label callback for this transform, without a second layout pass.
	if _camera.camera_state.position != _last_camera_position \
			or not is_equal_approx(_camera.get_effective_scale(), _last_effective_scale):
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
	var effective_scale := _camera.get_effective_scale()
	var map_view := _camera.get_visible_map_rect()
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
			item["country_positions_precomputed"] = _hit_tester != null
			if _hit_tester != null and not map_view.intersects(
					_hit_tester.get_country_bounds(str(definition.country_id))):
				layout_items.append(item)
				continue
			var font_size_variants: Array[Dictionary] = []
			for variant_font_size in _country_font_sizes(definition, zoom):
				var variant_size := _measure_text(kind, label.text, variant_font_size)
				var country_candidates: Array[Dictionary] = []
				for placement in _country_map_placements.get(id, {}).get(variant_font_size, []):
					if not _country_placement_is_available(placement, zoom, effective_scale, map_view):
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
			# A single region's cached rectangle certifies all smaller rectangles.
			# Countries formed from multiple regions still use a sampled union.
			if _hit_tester != null and _hit_tester.get_single_country_region_id(
					str(definition.country_id)).is_empty():
				item["country_contains_rect"] = Callable(self, "_country_contains_rect").bind(
					str(definition.get("country_id", "")))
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
			if _hit_tester != null:
				entry["country_bounds"] = _hit_tester.get_country_bounds(str(definition.country_id))
		if result.visible:
			var map_center: Vector2 = result.get("map_center",
				_camera.screen_to_map(result.rect.get_center()))
			entry["map_center"] = map_center
			if kind == "country" and _hit_tester != null:
				entry["minimum_country_effective_scale"] = float(
					result.get("minimum_effective_scale", _camera.get_effective_scale()))
			_apply_label_state(id, true, result.rect, font_size, true)
			next_screen_rects[id] = result.rect
		else:
			_apply_label_state(id, false, Rect2(), font_size, true)
		if kind == "city":
			entry["is_capital"] = Style.is_capital(str(definition.get("role", "")))
			var marker_map_position := Vector2(definition.map_position[0], definition.map_position[1])
			entry["marker_map_position"] = marker_map_position
			var marker_visible := bool(result.get("marker_visible", false))
			next_marker_visibility[id] = marker_visible
			if marker_visible:
				next_positions[id] = _camera.map_to_screen(marker_map_position)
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
			_schedule_layout_refresh()


func _schedule_layout_refresh(force_debounce: bool = false) -> void:
	if _relayout_timer == null:
		return
	if _layout_cache.is_empty() and not force_debounce:
		refresh_layout()
		return
	_relayout_deadline_usec = Time.get_ticks_usec() + roundi(RELAYOUT_DEBOUNCE_SECONDS * 1000000.0)
	_relayout_timer.start(RELAYOUT_DEBOUNCE_SECONDS)


func _on_relayout_timeout() -> void:
	# A long preceding frame can consume a newly started Timer on the next
	# process tick. The wall-clock deadline is measured from the actual input.
	var remaining_usec := _relayout_deadline_usec - Time.get_ticks_usec()
	if remaining_usec > 0:
		_relayout_timer.start(float(remaining_usec) / 1000000.0)
		return
	refresh_layout()


func _apply_cached_positions(zoom: float) -> void:
	var occupied: Array[Rect2] = []
	var next_marker_visibility := {}
	var next_positions := {}
	var next_screen_rects := {}
	var effective_scale := _camera.get_effective_scale()
	var camera_position: Vector2 = _camera.camera_state.position
	var update_label_transform := not is_equal_approx(effective_scale, _last_effective_scale)
	var zoom_changed := not is_equal_approx(zoom, _last_transform_zoom)
	var map_view := _camera.get_visible_map_rect()
	var country_font_changed := zoom_changed and Style.country_font_step(zoom) \
		!= Style.country_font_step(_last_transform_zoom)
	# All entries passed their style test in the last full layout. Their exit
	# thresholds depend only on the category, so evaluate each category once.
	var countries_visible := Style.is_visible("country", zoom, true)
	var regions_visible := not _country_view and Style.is_visible("region", zoom, true)
	var capitals_visible := Style.is_visible("city", zoom, true, "country_capital")
	var cities_visible := not _country_view and Style.is_visible("city", zoom, true)
	for id in _layout_order:
		var entry: Dictionary = _layout_cache[id]
		var kind: String = entry.kind
		var style_visible := regions_visible
		if kind == "country":
			if country_font_changed:
				entry["country_font_sizes"] = _country_font_sizes(_definitions_by_id[id], zoom)
			if not countries_visible or not map_view.intersects(entry.get("country_bounds", map_view)):
				_apply_label_state(id, false, Rect2(), 0, false)
				continue
			style_visible = true
		elif kind == "city":
			style_visible = capitals_visible if entry.is_capital else cities_visible
		if not style_visible:
			_apply_label_state(id, false, Rect2(), 0, false)
			continue
		var marker_visible := false
		if kind == "city":
			var marker_center: Vector2 = camera_position + entry.marker_map_position * effective_scale
			var marker := Rect2(marker_center - Vector2.ONE * (Layout.CITY_MARKER_SIZE * 0.5),
				Vector2.ONE * Layout.CITY_MARKER_SIZE)
			marker_visible = _rect_within_view(marker) and not _rect_excluded(marker) \
				and not _rect_collides(marker, occupied)
			if marker_visible:
				occupied.append(marker)
				next_positions[id] = marker_center
			next_marker_visibility[id] = marker_visible
		var label_visible := bool(entry.label_visible) and (kind != "city" or marker_visible)
		var rect := Rect2()
		var font_size := int(entry.font_size)
		var update_this_transform := update_label_transform
		if kind == "country":
			var font_sizes: Array = entry.country_font_sizes
			label_visible = label_visible and not country_font_changed and font_size <= int(font_sizes[0])
			if label_visible:
				var country_center: Vector2 = camera_position + entry.map_center * effective_scale
				var country_size: Vector2 = entry.rect_size
				rect = Rect2(country_center - country_size * 0.5, country_size)
				label_visible = _rect_within_view(rect) and not _rect_excluded(rect) \
					and effective_scale + 0.000001 >= float(
						entry.get("minimum_country_effective_scale", 0.0))
				if label_visible:
					label_visible = _cached_country_position_is_available(entry, zoom,
						effective_scale, map_view)
				if label_visible:
					label_visible = not _rect_collides(rect, occupied, 1.5)
			if not label_visible:
				var placement := _find_cached_country_placement(entry, effective_scale,
					camera_position, map_view, occupied, zoom)
				if not placement.is_empty():
					var placement_center: Vector2 = placement.map_center
					var placement_size: Vector2 = placement.rect_size
					rect = Rect2(camera_position + placement_center * effective_scale - placement_size * 0.5,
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
		elif label_visible:
			var screen_center: Vector2 = camera_position + entry.map_center * effective_scale
			var rect_size: Vector2 = entry.rect_size
			rect = Rect2(screen_center - rect_size * 0.5, rect_size)
			label_visible = _rect_within_view(rect) and not _rect_excluded(rect)
			if label_visible and (zoom_changed or update_label_transform):
				label_visible = not _rect_collides(rect, occupied, 1.5)
		if label_visible:
			occupied.append(rect)
			next_screen_rects[id] = rect
		_apply_label_state(id, label_visible, rect, font_size, update_this_transform)
	_last_effective_scale = effective_scale
	_screen_rects = next_screen_rects
	_update_screen_state(next_positions, next_marker_visibility)


func _find_cached_country_placement(entry: Dictionary, effective_scale: float,
		camera_position: Vector2, map_view: Rect2, occupied: Array[Rect2], zoom: float) -> Dictionary:
	var candidates_by_font: Dictionary = entry.get("country_candidates_by_font", {})
	var font_sizes: Array = entry.get("country_font_sizes", [])
	for font_size in font_sizes:
		for placement in candidates_by_font.get(font_size, []):
			if not _country_placement_is_available(placement, zoom, effective_scale, map_view):
				continue
			var rect_size: Vector2 = placement.rect_size
			var screen_center: Vector2 = camera_position + placement.map_center * effective_scale
			var rect := Rect2(screen_center - rect_size * 0.5, rect_size)
			if not _rect_within_view(rect) or _rect_excluded(rect) \
					or _rect_collides(rect, occupied, 1.5):
				continue
			return placement
	return {}


func _country_placement_is_available(placement: Dictionary, zoom: float,
		effective_scale: float, map_view: Rect2) -> bool:
	if bool(placement.get("overview_only", false)) and zoom > Style.COUNTRY_EXIT_ZOOM:
		return false
	return effective_scale + 0.000001 >= float(placement.get("minimum_effective_scale", 0.0)) \
		and map_view.has_point(placement.get("map_center", Vector2.ZERO))


func _cached_country_position_is_available(entry: Dictionary, zoom: float,
		effective_scale: float, map_view: Rect2) -> bool:
	if not entry.has("map_center"):
		return false
	var center: Vector2 = entry.map_center
	var font_size := int(entry.get("font_size", 0))
	var candidates_by_font: Dictionary = entry.get("country_candidates_by_font", {})
	for placement in candidates_by_font.get(font_size, []):
		if center.distance_squared_to(placement.get("map_center", Vector2.ZERO)) <= 0.000001 \
				and _country_placement_is_available(placement, zoom, effective_scale, map_view):
			return true
	return false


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
	var padded := rect.grow(padding * 2.0)
	for prior in occupied:
		if padded.intersects(prior):
			return true
	return false


func _apply_label_state(id: String, visible: bool, rect: Rect2, font_size: int,
		update_transform: bool) -> void:
	var label: Label = _labels[id]
	var showing := visible and not label.visible
	var changed := false
	if label.visible != visible:
		label.visible = visible
		changed = true
	if (update_transform or showing) and rect.has_area():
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
		if label.size != rect.size:
			label.size = rect.size
			changed = true
	if changed:
		_ui_update_count += 1


func _update_screen_state(next_positions: Dictionary, next_marker_visibility: Dictionary) -> void:
	_visible_markers = next_marker_visibility
	if next_positions != _screen_positions:
		_screen_positions = next_positions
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
		return Style.label_text(definition, GeographicNameResolver.region_name(region))
	if definition.kind == "city":
		var localized_definition := definition.duplicate(true)
		localized_definition["name"] = GeographicNameResolver.city_name(definition)
		return Style.label_text(localized_definition)
	return Style.label_text(definition)


func _font_size(definition: Dictionary, zoom: float = 1.0) -> int:
	return Style.font_size(str(definition.get("kind", "")), definition, zoom)


func _country_font_sizes(definition: Dictionary, zoom: float = 1.0) -> Array[int]:
	var base_size := _font_size(definition)
	var preferred_size := _font_size(definition, zoom)
	var minimum_size := mini(base_size, 10)
	var sizes: Array[int] = []
	for font_size in range(preferred_size, base_size, -1):
		sizes.append(font_size)
	for font_size in range(base_size, minimum_size - 1, -2):
		sizes.append(font_size)
	if sizes[-1] != minimum_size:
		sizes.append(minimum_size)
	return sizes


func _country_placement_font_sizes(definition: Dictionary) -> Array[int]:
	return _country_font_sizes(definition, Style.COUNTRY_DETAIL_ENTER_ZOOM + 2.0)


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
	_geometry_check_count += 1
	var top_left := _camera.screen_to_map(inner_rect.position)
	var bottom_right := _camera.screen_to_map(inner_rect.end)
	return _hit_tester.contains_region_rect(region_id, Rect2(top_left, bottom_right - top_left))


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
	_geometry_check_count += 1
	# Keep a small interior margin so the rendered halo and font rounding do not
	# place the visible glyph edges on a political boundary.
	var half_size := (screen_size * 0.5 + Vector2.ONE * 5.0) / effective_scale
	var region_id := _hit_tester.get_single_country_region_id(country_id)
	if not region_id.is_empty():
		return _hit_tester.contains_region_rect(region_id,
			Rect2(map_center - half_size, half_size * 2.0))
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
	var lower_bound := minimum_scale
	var upper_bound := minf(minimum_scale * 2.0, maximum_scale)
	while not _country_contains_map_rect_at_scale(map_center, screen_size, country_id, upper_bound):
		if upper_bound >= maximum_scale:
			return INF
		lower_bound = upper_bound
		upper_bound = minf(upper_bound * 2.0, maximum_scale)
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
	var state := _camera.camera_state
	if state.base_scale <= 0.0 or not state.map_bounds.has_area():
		return
	var maximum_scale: float = state.base_scale * state.max_zoom
	# Placements store absolute map coordinates and minimum effective scales.
	# Cover both supported layouts before first use, including fit changes from panels.
	var reference_fit := COUNTRY_CACHE_REFERENCE_VIEWPORT / state.map_bounds.size
	var reference_scale := minf(reference_fit.x, reference_fit.y) * float(state.max_zoom)
	if maximum_scale > _country_map_placement_max_effective_scale + 0.000001 \
			or _country_map_placements.is_empty():
		_country_map_placements.clear()
		_country_map_placement_max_effective_scale = maxf(maximum_scale, reference_scale)
	else:
		return
	var minimum_scale: float = state.base_scale * state.min_zoom
	for definition in _definitions:
		if str(definition.get("kind", "")) != "country":
			continue
		var definition_id := str(definition.get("id", ""))
		if _country_map_placements.has(definition_id):
			continue
		var started := Time.get_ticks_usec()
		_country_map_placements[definition_id] = _build_country_map_placements(
				definition, _labels[definition_id], minimum_scale,
				_country_map_placement_max_effective_scale)
		_country_placement_build_usec += Time.get_ticks_usec() - started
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
	var font_sizes := _country_placement_font_sizes(definition)
	var overview_by_font := {}
	if bool(definition.get("overview_label", false)):
		var overview_centers := _overview_country_centers(country_id, anchor,
			_measure_text("country", label.text, int(font_sizes[0])), minimum_scale)
		var overview_maximum_scale := minf(maximum_scale,
			base_scale * Style.COUNTRY_EXIT_ZOOM)
		for font_size in font_sizes:
			var screen_size := _measure_text("country", label.text, font_size)
			var candidates: Array[Dictionary] = []
			for map_center in overview_centers:
				var minimum := _minimum_country_effective_scale(map_center, screen_size,
					country_id, minimum_scale, overview_maximum_scale)
				if is_finite(minimum):
					candidates.append({"map_center": map_center, "rect_size": screen_size,
						"font_size": font_size, "minimum_effective_scale": minimum,
						"overview_only": true})
			overview_by_font[font_size] = candidates
	if _hit_tester.get_single_country_region_id(country_id).is_empty():
		for font_size in font_sizes:
			var candidates: Array[Dictionary] = []
			candidates.append_array(overview_by_font.get(font_size, []))
			candidates.append_array(_find_country_map_placements(country_id, anchor,
				_measure_text("country", label.text, font_size), font_size, placement_zooms))
			placements_by_font[font_size] = candidates
		return placements_by_font

	# Both reference sizes supply candidate centers. Scale each certified
	# rectangle to cover the next font including its halo, without retesting rings.
	var references: Array[Dictionary] = []
	for font_size: int in [font_sizes[0], font_sizes[-1]]:
		references.append_array(_find_country_map_placements(country_id, anchor,
			_measure_text("country", label.text, font_size), font_size, placement_zooms))
	for font_size in font_sizes:
		var screen_size := _measure_text("country", label.text, font_size)
		var by_center := {}
		for reference in references:
			var center: Vector2 = reference.map_center
			var ratio: Vector2 = (screen_size + Vector2.ONE * 10.0) \
				/ (reference.rect_size + Vector2.ONE * 10.0)
			var minimum := float(reference.minimum_effective_scale) * maxf(ratio.x, ratio.y)
			if not by_center.has(center) or minimum < float(by_center[center].minimum_effective_scale):
				by_center[center] = {"map_center": center, "rect_size": screen_size,
					"font_size": font_size, "minimum_effective_scale": minimum}
		var candidates: Array[Dictionary] = []
		candidates.append_array(overview_by_font.get(font_size, []))
		candidates.append_array(by_center.values())
		placements_by_font[font_size] = candidates
	return placements_by_font


func _overview_country_centers(country_id: String, anchor: Vector2, screen_size: Vector2,
		minimum_scale: float) -> Array[Vector2]:
	var centers: Array[Vector2] = [anchor]
	var bounds: Rect2 = _hit_tester.get_country_bounds(country_id)
	var scale := maxf(minimum_scale, 0.000001)
	if not bounds.has_area():
		return centers
	var step := (screen_size + Vector2(12.0, 10.0)) * 0.55 / scale
	for row in range(-2, 3):
		for column in range(-2, 3):
			if row == 0 and column == 0:
				continue
			var candidate := anchor + Vector2(float(column) * step.x, float(row) * step.y)
			if bounds.has_point(candidate) and _hit_tester.is_position_in_country(country_id, candidate) \
					and not centers.has(candidate):
				centers.append(candidate)
	centers.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return a.distance_squared_to(anchor) < b.distance_squared_to(anchor))
	if centers.size() > 9:
		centers.resize(9)
	return centers


func _find_country_map_placements(country_id: String, anchor: Vector2, screen_size: Vector2,
		font_size: int, placement_zooms: Array) -> Array[Dictionary]:
	var placements: Array[Dictionary] = []
	for zoom_definition: Dictionary in placement_zooms:
		var zoom := float(zoom_definition.zoom)
		var count := 0
		for map_center in _country_map_center_candidates(country_id, anchor, screen_size, zoom):
			var minimum := _minimum_country_effective_scale(map_center, screen_size, country_id,
				float(zoom_definition.minimum_scale), float(zoom_definition.maximum_scale))
			if not is_finite(minimum):
				continue
			placements.append({"map_center": map_center, "rect_size": screen_size,
				"font_size": font_size, "minimum_effective_scale": minimum})
			count += 1
			if count >= COUNTRY_MAP_CANDIDATES_PER_FONT_SIZE:
				break
	return placements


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
	for id in _screen_positions:
		var point: Vector2 = _screen_positions[id]
		var definition: Dictionary = _definitions_by_id[id]
		if Style.is_capital(str(definition.get("role", ""))):
			draw_set_transform(point)
			draw_colored_polygon(_capital_star, Style.CAPITAL_COLOR)
			draw_polyline(_capital_outline, Style.HALO_COLOR, 1.0, true)
			draw_set_transform(Vector2.ZERO)
		else:
			draw_circle(point, 5.5, Style.HALO_COLOR, true, -1.0, true)
			draw_circle(point, 3.0, Style.CITY_COLOR, true, -1.0, true)
