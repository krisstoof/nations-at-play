extends PanelContainer
class_name EuropeOverview

const DATA_PATH := "res://data/europe/europe_adm0_overview.json"
const COLORS := ["82a59a", "bdac7e", "85a7b6", "be9985", "96ae81", "9b90a8", "c49e87", "baa1b8"]

var _countries: Array = []
var _bounds := Rect2()
var _canvas: Control
var _error := ""


func _ready() -> void:
	name = "EuropeADM0Overview"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		_error = "Brak europejskiego podglądu ADM0"
	else:
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		if not parsed is Dictionary or parsed.get("schema_version") != 1 or parsed.get("crs") != "EPSG:3035" or not parsed.get("countries") is Array:
			_error = "Nieprawidłowy plik europejskiego podglądu"
		else:
			_countries = parsed.countries
			if _countries.size() != 51:
				_error = "Niepełny zestaw państw europejskich"
			for country in _countries:
				var vertices: Variant = country.get("mesh_vertices")
				var indices: Variant = country.get("mesh_indices")
				if not vertices is Array or not indices is Array or indices.is_empty() or indices.size() % 3 != 0:
					_error = "Brak siatki kraju " + str(country.get("id", "?"))
					break
				for index in indices:
					if not (index is int or index is float and index == floor(index)) or index < 0 or index >= vertices.size():
						_error = "Nieprawidłowa siatka kraju " + str(country.get("id", "?"))
						break
	if not _error.is_empty():
		push_warning(_error)
		return
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	add_child(column)
	var heading := Label.new()
	heading.text = "EUROPA · PAŃSTWA ADM0"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(heading)
	_canvas = Control.new()
	_canvas.custom_minimum_size = Vector2(280, 190)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_map)
	column.add_child(_canvas)
	_compute_bounds()
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = -324.0
	offset_right = -20.0
	offset_top = 76.0
	offset_bottom = 302.0


func get_country_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for country in _countries:
		ids.append(str(country.get("id", "")))
	return ids


func get_last_error() -> String:
	return _error


func _compute_bounds() -> void:
	var left := INF
	var top := INF
	var right := -INF
	var bottom := -INF
	for country in _countries:
		var geometry: Dictionary = country.get("geometry", {})
		for polygon in _polygons(geometry):
			for ring in polygon:
				for point in ring:
					left = minf(left, point[0])
					top = minf(top, point[1])
					right = maxf(right, point[0])
					bottom = maxf(bottom, point[1])
	_bounds = Rect2(left, top, right - left, bottom - top)


func _polygons(geometry: Dictionary) -> Array:
	var coordinates: Variant = geometry.get("coordinates", [])
	if geometry.get("type") == "Polygon":
		return [coordinates]
	if geometry.get("type") == "MultiPolygon":
		return coordinates
	return []


func _point(point: Array, target: Rect2, scale: float, margin: float) -> Vector2:
	return Vector2(margin + (float(point[0]) - _bounds.position.x) * scale,
		target.size.y - margin - (float(point[1]) - _bounds.position.y) * scale)


func _draw_map() -> void:
	if _countries.is_empty() or not _bounds.has_area():
		return
	var area := Rect2(Vector2.ZERO, _canvas.size)
	_canvas.draw_rect(area, Color("14232b"), true)
	var margin := 8.0
	var scale := minf((area.size.x - margin * 2.0) / _bounds.size.x,
		(area.size.y - margin * 2.0) / _bounds.size.y)
	for index in _countries.size():
		var country: Dictionary = _countries[index]
		var color := Color(COLORS[index % COLORS.size()])
		var raw_vertices: Array = country.get("mesh_vertices", [])
		var raw_indices: Array = country.get("mesh_indices", [])
		var vertices := PackedVector2Array()
		for point in raw_vertices:
			vertices.append(_point(point, area, scale, margin))
		for triangle_start in range(0, raw_indices.size(), 3):
			var triangle := PackedVector2Array([
				vertices[int(raw_indices[triangle_start])],
				vertices[int(raw_indices[triangle_start + 1])],
				vertices[int(raw_indices[triangle_start + 2])],
			])
			if absf((triangle[1] - triangle[0]).cross(triangle[2] - triangle[0])) > 0.01:
				_canvas.draw_colored_polygon(triangle, color)
		for polygon in _polygons(country.get("geometry", {})):
			if polygon.is_empty():
				continue
			var outer := PackedVector2Array()
			for point in polygon[0]:
				outer.append(_point(point, area, scale, margin))
			if outer.size() >= 4:
				outer.remove_at(outer.size() - 1)
				var outline := outer.duplicate()
				outline.append(outer[0])
				_canvas.draw_polyline(outline, Color("243943"), 0.75, true)
				var bounds := Rect2(outer[0], Vector2.ZERO)
				for vertex in outer:
					bounds = bounds.expand(vertex)
				if bounds.size.x * bounds.size.y > 320.0:
					_canvas.draw_string(ThemeDB.fallback_font, bounds.get_center(), str(country.get("id", "")),
						HORIZONTAL_ALIGNMENT_CENTER, -1.0, 9, Color("15242b"))
				for hole_index in range(1, polygon.size()):
					var hole := PackedVector2Array()
					for point in polygon[hole_index]:
						hole.append(_point(point, area, scale, margin))
					if hole.size() >= 4:
						_canvas.draw_polyline(hole, Color("243943"), 0.6, true)
