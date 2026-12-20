extends Control
class_name MapLabelLayer

const Layout = preload("res://scripts/map/map_label_layout.gd")
const Style = preload("res://scripts/map/map_label_style.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const HitTester = preload("res://scripts/map/region_hit_tester.gd")

var _definitions: Array[Dictionary] = []
var _labels: Dictionary = {}
var _visible_state := {}
var _visible_markers := {}
var _screen_positions := {}
var _text_measurements := {}
var _active_exclusions: Array[Rect2] = []
var _camera: CameraController
var _catalog: Variant
var _hit_tester: HitTester
var _exclusion_provider: Callable
var _font: Font
var _layout_refresh_count := 0
var _country_view := false

const CITY_DETAIL_ZOOM := 8.0
const CITY_DETAIL_PRIORITY := 80


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	clip_contents = true
	_font = ThemeDB.fallback_font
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
	if not _camera.transform_changed.is_connected(refresh_layout):
		_camera.transform_changed.connect(refresh_layout)
	refresh_layout()
	return OK


func set_country_view(country_view: bool) -> void:
	if _country_view == country_view:
		return
	_country_view = country_view
	refresh_layout()


func set_exclusions_changed() -> void:
	refresh_layout()


func refresh_layout(_scale: float = 0.0) -> void:
	if _camera == null or not is_instance_valid(_camera) or _definitions.is_empty():
		return
	_layout_refresh_count += 1
	var zoom := 1.0
	if _camera.camera_state.base_scale > 0.0:
		zoom = _camera.get_effective_scale() / _camera.camera_state.base_scale
	var exclusions: Array[Rect2] = []
	if _exclusion_provider.is_valid():
		var supplied: Variant = _exclusion_provider.call()
		if supplied is Array:
			exclusions.assign(supplied)
	_active_exclusions = exclusions
	var layout_items: Array[Dictionary] = []
	var next_marker_visibility := {}
	for definition in _definitions:
		var id: String = definition.id
		var kind: String = definition.kind
		var was_visible := bool(_visible_state.get(id, false))
		var label_should_be_visible := Style.is_visible(kind, zoom, was_visible,
			str(definition.get("role", "")))
		if kind in ["region", "city"] and _country_view:
			label_should_be_visible = false
		_visible_state[id] = label_should_be_visible
		if kind == "city":
			next_marker_visibility[id] = false
		var label: Label = _labels[id]
		label.visible = false
		if not label_should_be_visible:
			continue
		var anchor: Vector2 = _camera.map_to_screen(Vector2(definition.map_position[0], definition.map_position[1]))
		var font_size := _font_size(definition)
		var measured := _measure_text(kind, label.text, font_size)
		var item := {"id": id, "kind": kind, "anchor": anchor, "size": measured,
			"font_size": font_size, "priority": _layout_priority(definition, zoom),
			"close_detail_city": kind == "city" and zoom >= CITY_DETAIL_ZOOM}
		if kind == "country":
			var country_id := str(definition.get("country_id", ""))
			var font_size_variants: Array[Dictionary] = []
			for variant_font_size in _country_font_sizes(definition):
				font_size_variants.append({"font_size": variant_font_size,
					"size": _measure_text(kind, label.text, variant_font_size)})
			item["font_size_variants"] = font_size_variants
			if _hit_tester != null:
				item["country_contains_rect"] = _country_contains_rect.bind(country_id)
				item["country_search_bounds"] = _country_screen_bounds(country_id)
				item["area_size"] = size
		layout_items.append(item)
	var solved := Layout.solve(layout_items, size, exclusions)
	var next_positions := {}
	for result in solved:
		if result.kind == "city":
			next_marker_visibility[result.id] = bool(result.get("marker_visible", false))
		if not result.visible:
			continue
		var label: Label = _labels[result.id]
		if result.has("font_size"):
			label.add_theme_font_size_override("font_size", int(result.font_size))
		label.position = result.rect.position
		label.size = result.rect.size
		label.visible = true
		next_positions[result.id] = result.rect.position
	_visible_markers = next_marker_visibility
	var all_positions := next_positions.duplicate()
	for definition in _definitions:
		if definition.kind == "city" and _visible_markers.get(definition.id, false):
			var anchor: Vector2 = _camera.map_to_screen(Vector2(definition.map_position[0], definition.map_position[1]))
			all_positions["marker:" + definition.id] = anchor
	if all_positions != _screen_positions:
		_screen_positions = all_positions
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
