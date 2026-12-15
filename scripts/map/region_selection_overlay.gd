extends Node2D
class_name RegionSelectionOverlay

const GOLD := Color("f2c66d")
const LINE_WIDTH := 3.0

var _lines: Array[Line2D] = []
var _effective_scale := 0.0


func show_region(region_id: String, polygons: Array, effective_scale: float) -> void:
	_clear_lines()
	name = "Selection_%s" % region_id
	for polygon in polygons:
		_add_ring(polygon.get("exterior", []))
		for hole in polygon.get("holes", []):
			_add_ring(hole)
	set_effective_scale(effective_scale)


func clear_selection() -> void:
	_clear_lines()
	name = "RegionSelectionOverlay"


func set_effective_scale(value: float) -> void:
	if value <= 0.0 or is_equal_approx(value, _effective_scale):
		return
	_effective_scale = value
	for line in _lines:
		line.width = LINE_WIDTH / value


func get_line_count() -> int:
	return _lines.size()


func _add_ring(source: Array) -> void:
	if source.size() < 4:
		return
	var points := PackedVector2Array()
	var end := source.size() - 1 if source[0] == source[-1] else source.size()
	for index in end:
		points.append(Vector2(float(source[index][0]), float(source[index][1])))
	var line := Line2D.new()
	line.name = "Ring"
	line.points = points
	line.closed = true
	line.width = LINE_WIDTH / maxf(_effective_scale, 0.000001)
	line.default_color = GOLD
	line.antialiased = true
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	add_child(line)
	_lines.append(line)


func _clear_lines() -> void:
	for line in _lines:
		if is_instance_valid(line):
			line.free()
	_lines.clear()
