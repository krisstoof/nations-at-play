extends Control

const GOLD := Color("d1b477")
const LIGHT := Color("e6e9e9")
const MUTED := Color("a4b7c5")
const EDGE := Color("354756")
const PAPER := Color("111b29")
const MapMode = preload("res://scripts/map/modes/map_mode_controller.gd")

var _effective_scale := 0.0
var _meters_per_map_unit := 0.0
var _reserved_right_width := 0.0
var _map_mode := MapMode.Mode.ADMINISTRATIVE


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func set_view_scale(effective_scale: float, meters_per_map_unit: float) -> void:
	if is_equal_approx(_effective_scale, effective_scale) and is_equal_approx(_meters_per_map_unit, meters_per_map_unit):
		return
	_effective_scale = effective_scale
	_meters_per_map_unit = meters_per_map_unit
	queue_redraw()


func set_reserved_right_width(width: float) -> void:
	var next_width := maxf(width, 0.0)
	if is_equal_approx(_reserved_right_width, next_width):
		return
	_reserved_right_width = next_width
	queue_redraw()


func set_map_mode(mode: int) -> void:
	if _map_mode == mode:
		return
	_map_mode = mode
	queue_redraw()


func get_compass_center() -> Vector2:
	return Vector2(size.x - _reserved_right_width - 99.0, 190.0)


func get_reserved_right_width() -> float:
	return _reserved_right_width


func _text(at: Vector2, text: String, height: int, color: Color, bold := false) -> void:
	var font := ThemeDB.fallback_font
	if bold:
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, height, 1, color)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, height, color)


func _compass(center: Vector2) -> void:
	_text(center + Vector2(-6, -50), "N", 16, GOLD)
	draw_arc(center, 30, 0, TAU, 96, EDGE, 1.5, true)
	for i in 4:
		var direction := Vector2.UP.rotated(i * PI / 2)
		var tip := center + direction * (42.0 if i % 2 == 0 else 35.0)
		var side := center + direction.rotated(PI / 4) * 7
		draw_colored_polygon([center, tip, side], GOLD if i == 0 else MUTED)
		draw_polyline([center, tip, side, center], GOLD if i == 0 else MUTED, 1, true)
		draw_polyline([center, tip, center + direction.rotated(-PI / 4) * 7, center], MUTED, 1, true)
	draw_circle(center, 4, PAPER, true, -1, true)
	draw_circle(center, 2, GOLD, true, -1, true)


func _nice_distance(meters: float) -> float:
	if meters <= 0.0:
		return 0.0
	var power := pow(10.0, floor(log(meters) / log(10.0)))
	var scaled := meters / power
	var nice := 1.0
	var best_error := INF
	for candidate in [1.0, 2.0, 5.0, 10.0]:
		var error := absf(candidate - scaled)
		if error < best_error:
			nice = candidate
			best_error = error
	return nice * power


func _format_distance(meters: float) -> String:
	if meters >= 1000.0:
		return "%s km" % _compact_number(meters / 1000.0)
	return "%s m" % _compact_number(meters)


func _compact_number(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(roundi(value))
	return str(snappedf(value, 0.1))


func _draw() -> void:
	# These decorations are drawn over the clipped, zooming MapArea.
	var available_width := size.x - _reserved_right_width
	var center := Vector2(49, 36)
	draw_arc(center, 17, 0, TAU, 64, GOLD, 1.7, true)
	var meridian := PackedVector2Array()
	for i in 65:
		meridian.append(center + Vector2(cos(TAU * i / 64) * 8, sin(TAU * i / 64) * 17))
	draw_polyline(meridian, GOLD, 1.2, true)
	for y in [-7, 0, 7]:
		draw_line(center + Vector2(-15, y), center + Vector2(15, y), GOLD, 1.15, true)
	_text(Vector2(84, 44), "N A T I O N S   A T   P L A Y", 19, LIGHT, true)
	if available_width > 580.0:
		var title := "ATLAS LUDNOŚCI" if _map_mode == MapMode.Mode.POPULATION else "ATLAS ADMINISTRACYJNY"
		_text(Vector2(available_width - 280, 42), title, 16, MUTED)
		draw_circle(Vector2(available_width - 304, 36), 3.5, GOLD, true, -1, true)
	if _effective_scale <= 0.0 or available_width <= 760.0:
		return
	_compass(get_compass_center())
	if _meters_per_map_unit <= 0.0:
		return
	var meters_per_pixel := _meters_per_map_unit / _effective_scale
	var distance := _nice_distance(meters_per_pixel * 150.0)
	var bar_width := distance / meters_per_pixel
	var end := Vector2(available_width - 36.0, size.y - 27.0)
	var start := end - Vector2(bar_width, 0)
	# Attribution occupies the left side of this footer at the reference layout.
	if start.x < 790.0 or end.x > available_width - 12.0:
		return
	draw_line(start, end, MUTED, 2)
	for point in [start, (start + end) * 0.5, end]:
		draw_line(point - Vector2(0, 5), point + Vector2(0, 5), MUTED, 2)
	_text(start - Vector2(78, -6), _format_distance(distance), 16, LIGHT)
