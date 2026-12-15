extends Control
class_name MapLabelLayer

const Layout = preload("res://scripts/map/map_label_layout.gd")
const Style = preload("res://scripts/map/map_label_style.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")

var _definitions: Array[Dictionary] = []
var _labels: Dictionary = {}
var _visible_state := {}
var _screen_positions := {}
var _text_measurements := {}
var _active_exclusions: Array[Rect2] = []
var _camera: CameraController
var _catalog: Variant
var _exclusion_provider: Callable
var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	clip_contents = true
	_font = ThemeDB.fallback_font
	resized.connect(refresh_layout)


func configure(definitions: Array[Dictionary], catalog: Variant, camera: CameraController,
		exclusion_provider: Callable = Callable()) -> Error:
	if catalog == null or camera == null or definitions.is_empty():
		return ERR_INVALID_PARAMETER
	_camera = camera
	_catalog = catalog
	_exclusion_provider = exclusion_provider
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
		label.add_theme_font_size_override("font_size", Style.font_size(definition.kind))
		label.add_theme_color_override("font_color", _color(definition))
		label.add_theme_color_override("font_outline_color", Style.HALO_COLOR)
		label.add_theme_constant_override("outline_size", 3)
		if definition.kind == "country":
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.add_theme_constant_override("spacing_glyph", 2)
		add_child(label)
		_labels[definition.id] = label
		_visible_state[definition.id] = false
	if not _camera.transform_changed.is_connected(refresh_layout):
		_camera.transform_changed.connect(refresh_layout)
	refresh_layout()
	return OK


func set_exclusions_changed() -> void:
	refresh_layout()


func refresh_layout(_scale: float = 0.0) -> void:
	if _camera == null or not is_instance_valid(_camera) or _definitions.is_empty():
		return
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
	for definition in _definitions:
		var id: String = definition.id
		var kind: String = definition.kind
		var was_visible := bool(_visible_state.get(id, false))
		var visible := Style.is_visible(kind, zoom, was_visible, str(definition.get("role", "")))
		_visible_state[id] = visible
		var label: Label = _labels[id]
		label.visible = false
		if not visible:
			continue
		var anchor: Vector2 = _camera.map_to_screen(Vector2(definition.map_position[0], definition.map_position[1]))
		if anchor.x < -24.0 or anchor.y < -24.0 or anchor.x > size.x + 24.0 or anchor.y > size.y + 24.0:
			continue
		var key := "%s|%s|%d" % [kind, label.text, Style.font_size(kind)]
		var measured: Vector2 = _text_measurements.get(key, Vector2.ZERO)
		if measured == Vector2.ZERO:
			var glyph_spacing := 2.0 if kind == "country" else 0.0
			measured = _font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
				Style.font_size(kind)) + Vector2(glyph_spacing * maxf(label.text.length() - 1, 0), 4.0)
			measured.y += 4.0
			_text_measurements[key] = measured
		layout_items.append({"id": id, "kind": kind, "anchor": anchor, "size": measured,
			"priority": int(definition.get("priority", 0))})
	var solved := Layout.solve(layout_items, size, exclusions)
	var next_positions := {}
	for result in solved:
		if not result.visible:
			continue
		var label: Label = _labels[result.id]
		label.position = result.rect.position
		label.size = result.rect.size
		label.visible = true
		next_positions[result.id] = result.rect.position
	var all_positions := next_positions.duplicate()
	for definition in _definitions:
		if definition.kind == "city" and _visible_state.get(definition.id, false):
			var anchor: Vector2 = _camera.map_to_screen(Vector2(definition.map_position[0], definition.map_position[1]))
			if Rect2(Vector2.ZERO, size).has_point(anchor):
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


func _text_for(definition: Dictionary) -> String:
	if definition.kind == "country":
		return Style.label_text(definition)
	if definition.kind == "region":
		var region: Variant = _catalog.get_region(str(definition.region_id))
		return Style.label_text(definition, region.name if region != null else "")
	return Style.label_text(definition)


func _color(definition: Dictionary) -> Color:
	if definition.kind == "country":
		return Style.COUNTRY_COLOR
	if definition.kind == "region":
		return Style.REGION_COLOR
	return Style.WARSAW_COLOR if definition.get("name", "") == "Warszawa" else Style.CITY_COLOR


func _draw() -> void:
	for definition in _definitions:
		if definition.kind != "city" or not _visible_state.get(definition.id, false):
			continue
		var point: Vector2 = _camera.map_to_screen(Vector2(definition.map_position[0], definition.map_position[1]))
		if not Rect2(Vector2.ZERO, size).has_point(point):
			continue
		var marker_rect := Rect2(point - Vector2.ONE * (Layout.CITY_MARKER_SIZE * 0.5),
			Vector2.ONE * Layout.CITY_MARKER_SIZE)
		var blocked := false
		for exclusion in _active_exclusions:
			if marker_rect.intersects(exclusion):
				blocked = true
				break
		if blocked:
			continue
		if definition.get("name", "") == "Warszawa":
			var star := PackedVector2Array()
			for i in 10:
				var radius := 7.0 if i % 2 == 0 else 3.2
				star.append(point + Vector2.UP.rotated(PI * i / 5.0) * radius)
			draw_colored_polygon(star, Style.WARSAW_COLOR)
			draw_polyline(star + PackedVector2Array([star[0]]), Style.HALO_COLOR, 1.0, true)
		else:
			draw_circle(point, 5.5, Style.HALO_COLOR, true, -1.0, true)
			draw_circle(point, 3.0, Style.CITY_COLOR, true, -1.0, true)
