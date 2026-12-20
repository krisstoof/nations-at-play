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
var _last_country_validation_zoom := -1.0
var _last_camera_position := Vector2.ZERO
var _relayout_timer: Timer
var _country_view := false

const CITY_DETAIL_ZOOM := 8.0
const CITY_DETAIL_PRIORITY := 80
const COUNTRY_VALIDATION_ZOOM_STEP := 0.18
const RELAYOUT_DEBOUNCE_SECONDS := 0.14


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	clip_contents = true
	_font = ThemeDB.fallback_font
	_relayout_timer = Timer.new()
	_relayout_timer.one_shot = true
	_relayout_timer.wait_time = RELAYOUT_DEBOUNCE_SECONDS
	_relayout_timer.timeout.connect(refresh_layout)
	add_child(_relayout_timer)
	resized.connect(refresh_layout)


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
		add_child(label)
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
	refresh_layout()


func set_exclusions_changed() -> void:
	var exclusions := _get_current_exclusions()
	if exclusions == _active_exclusions:
		return
	_active_exclusions = exclusions
	if _layout_cache.is_empty():
		refresh_layout()
		return
	_apply_cached_positions(_get_zoom())
	if _relayout_timer != null:
		_relayout_timer.start()


func refresh_layout(_scale: float = 0.0) -> void:
	if _camera == null or not is_instance_valid(_camera) or _definitions.is_empty():
		return
	if _relayout_timer != null:
		_relayout_timer.stop()
	_layout_refresh_count += 1
	var zoom := _get_zoom()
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
		var font_size := _font_size(definition)
		var measured := _measure_text(kind, label.text, font_size).max(label.size)
		var item := {"id": id, "kind": kind, "anchor": anchor, "size": measured,
			"font_size": font_size, "priority": _layout_priority(definition, zoom),
			"close_detail_city": kind == "city" and zoom >= CITY_DETAIL_ZOOM}
		if kind == "country":
			var country_id := str(definition.get("country_id", ""))
			var font_size_variants: Array[Dictionary] = []
			for variant_font_size in _country_font_sizes(definition):
				font_size_variants.append({"font_size": variant_font_size,
					"size": _measure_text(kind, label.text, variant_font_size).max(label.size)})
			item["font_size_variants"] = font_size_variants
			if _hit_tester != null:
				item["country_contains_rect"] = _country_contains_rect.bind(country_id)
				item["country_search_bounds"] = _country_screen_bounds(country_id)
				item["area_size"] = size
		layout_items.append(item)
	var solved := Layout.solve(layout_items, size, _active_exclusions)
	var next_cache := {}
	var next_order: Array[String] = []
	var next_marker_visibility := {}
	var next_positions := {}
	var solved_ids := {}
	for result in solved:
		var id: String = result.id
		var definition: Dictionary = _definitions_by_id[id]
		var kind: String = definition.kind
		var label: Label = _labels[id]
		var font_size := int(result.get("font_size", _font_size(definition)))
		var entry := {"kind": kind, "label_visible": bool(result.visible),
			"rect_size": result.rect.size, "font_size": font_size}
		if result.visible:
			entry["map_center"] = _camera.screen_to_map(result.rect.get_center())
			_apply_label_state(id, true, result.rect, font_size)
			next_positions[id] = result.rect.position
		else:
			_apply_label_state(id, false, Rect2(), font_size)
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
			_apply_label_state(str(id), false, Rect2(), _font_size(definition))
	_layout_cache = next_cache
	_layout_order = next_order
	_last_transform_zoom = zoom
	_last_country_validation_zoom = zoom
	_last_camera_position = _camera.camera_state.position
	_update_screen_state(next_positions, next_marker_visibility)


func _on_camera_transform_changed(_effective_scale: float) -> void:
	if _camera == null or not is_instance_valid(_camera):
		return
	var zoom := _get_zoom()
	var camera_position := _camera.camera_state.position
	if is_equal_approx(zoom, _last_transform_zoom) and camera_position == _last_camera_position:
		return
	if _layout_cache.is_empty() or _has_visibility_changes(zoom):
		refresh_layout()
		return
	_apply_cached_positions(zoom)
	_last_transform_zoom = zoom
	_last_camera_position = camera_position
	if _relayout_timer != null:
		_relayout_timer.start()


func _apply_cached_positions(zoom: float) -> void:
	var zooming_out := zoom < _last_transform_zoom and not is_equal_approx(zoom, _last_transform_zoom)
	var validate_country_geometry := zooming_out \
		or zoom - _last_country_validation_zoom >= COUNTRY_VALIDATION_ZOOM_STEP
	var occupied: Array[Rect2] = []
	var next_marker_visibility := {}
	var next_positions := {}
	for id in _layout_order:
		var entry: Dictionary = _layout_cache[id]
		var kind: String = entry.kind
		var definition: Dictionary = _definitions_by_id[id]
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
		var label_visible := bool(entry.label_visible) and (kind != "city" or marker_visible)
		var rect := Rect2()
		if label_visible:
			var screen_center: Vector2 = _camera.map_to_screen(entry.map_center)
			var rect_size: Vector2 = entry.rect_size
			rect = Rect2(screen_center - rect_size * 0.5, rect_size)
			label_visible = _rect_within_view(rect) and not _rect_excluded(rect)
			if label_visible and validate_country_geometry and kind == "country":
				label_visible = _country_contains_rect(rect, str(definition.get("country_id", "")))
			if label_visible:
				label_visible = not _rect_collides(rect, occupied, 1.5)
		if label_visible:
			occupied.append(rect)
			next_positions[id] = rect.position
		_apply_label_state(id, label_visible, rect, int(entry.font_size))
	if validate_country_geometry:
		_last_country_validation_zoom = zoom
	_update_screen_state(next_positions, next_marker_visibility)


func _has_visibility_changes(zoom: float) -> bool:
	for definition in _definitions:
		var id: String = definition.id
		if _label_should_be_visible(definition, zoom) != bool(_visible_state.get(id, false)):
			return true
	return false


func _label_should_be_visible(definition: Dictionary, zoom: float) -> bool:
	var visible := Style.is_visible(str(definition.kind), zoom,
		bool(_visible_state.get(definition.id, false)), str(definition.get("role", "")))
	if definition.kind in ["region", "city"] and _country_view:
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


func _apply_label_state(id: String, visible: bool, rect: Rect2, font_size: int) -> void:
	var label: Label = _labels[id]
	var changed := false
	if label.visible != visible:
		label.visible = visible
		changed = true
	if visible:
		# Apply the selected font before sizing the Control so the measured layout
		# and the rendered label use the same font state.
		if int(_label_font_sizes.get(id, -1)) != font_size:
			label.add_theme_font_size_override("font_size", font_size)
			_label_font_sizes[id] = font_size
			changed = true
		if label.position != rect.position:
			label.position = rect.position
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
	_screen_positions = next_positions
	_visible_markers = next_marker_visibility
	queue_redraw()


func get_label_rect(label_id: String) -> Rect2:
	var label: Label = _labels.get(label_id)
	return label.get_rect() if label != null and label.visible else Rect2()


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


func _font_size(definition: Dictionary) -> int:
	var font_size := Style.font_size(str(definition.get("kind", "")), definition)
	if definition.get("kind", "") == "country" and definition.get("country_id", "") == "PL":
		# The letter-spaced national name needs a compact size to fit inside Poland at ADM0.
		font_size = mini(font_size, 12)
	return font_size


func _country_font_sizes(definition: Dictionary) -> Array[int]:
	var first_size := _font_size(definition)
	var minimum_size := mini(first_size, 10)
	var sizes: Array[int] = [first_size]
	var next_size := first_size
	while next_size > minimum_size:
		next_size = maxi(minimum_size, next_size - 2)
		if not sizes.has(next_size):
			sizes.append(next_size)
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


func _country_screen_bounds(country_id: String) -> Rect2:
	if country_id.is_empty() or _hit_tester == null or _camera == null:
		return Rect2()
	var map_bounds := _hit_tester.get_country_bounds(country_id)
	if not map_bounds.has_area():
		return Rect2()
	var top_left := _camera.map_to_screen(map_bounds.position)
	var bottom_right := _camera.map_to_screen(map_bounds.end)
	return Rect2(top_left, bottom_right - top_left).abs().intersection(Rect2(Vector2.ZERO, size))


func _layout_priority(definition: Dictionary, zoom: float) -> int:
	var priority := int(definition.get("priority", 0))
	if definition.get("kind", "") == "city" and zoom >= CITY_DETAIL_ZOOM:
		priority = maxi(priority, CITY_DETAIL_PRIORITY)
	return priority


func _country_contains_rect(rect: Rect2, country_id: String) -> bool:
	if country_id.is_empty() or _hit_tester == null or _camera == null:
		return false
	var padded := rect.grow(2.0)
	var sample_positions: Array[Vector2] = [
		padded.position,
		Vector2(padded.end.x, padded.position.y),
		padded.end,
		Vector2(padded.position.x, padded.end.y),
		Vector2(padded.get_center().x, padded.position.y),
		Vector2(padded.end.x, padded.get_center().y),
		Vector2(padded.get_center().x, padded.end.y),
		Vector2(padded.position.x, padded.get_center().y),
		padded.get_center(),
	]
	for screen_position in sample_positions:
		var region_id := _hit_tester.find_region(_camera.screen_to_map(screen_position))
		var region = _catalog.get_region(region_id)
		if region == null or region.country_id != country_id:
			return false
	return true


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
