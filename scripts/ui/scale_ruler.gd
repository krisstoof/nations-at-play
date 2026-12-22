extends Control

var _meters_per_pixel := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(220, 30)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func set_view_scale(scale: float, meters_per_map_unit: float) -> void:
	var meters_per_pixel := meters_per_map_unit / scale if scale > 0.0 else 0.0
	if is_equal_approx(_meters_per_pixel, meters_per_pixel):
		return
	_meters_per_pixel = meters_per_pixel
	queue_redraw()


func _draw() -> void:
	if _meters_per_pixel <= 0.0:
		return
	var target := 100.0 * _meters_per_pixel
	var distance := _nice_distance(target)
	var caption := _format_distance(distance)
	var color := get_theme_color("font_color", "Secondary")
	var start := Vector2(78, 15)
	var end := start + Vector2(distance / _meters_per_pixel, 0)
	draw_line(start, end, color, 2.0)
	for point in [start, (start + end) / 2.0, end]:
		draw_line(point - Vector2(0, 4), point + Vector2(0, 4), color, 2.0)
	draw_string(get_theme_default_font(), Vector2(0, 20), caption.replace(".", ","),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, color)


func _nice_distance(meters: float) -> float:
	if meters <= 0.0:
		return 0.0
	var power := pow(10.0, floor(log(meters) / log(10.0)))
	var distance := power
	for step in [2.0, 5.0, 10.0]:
		if absf(step * power - meters) < absf(distance - meters):
			distance = step * power
	return distance


func _format_distance(meters: float) -> String:
	if meters >= 1000.0:
		return "%s km" % _compact_number(meters / 1000.0)
	return "%s m" % _compact_number(meters)


func _compact_number(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(roundi(value))
	return str(snappedf(value, 0.1)).replace(".", ",")
