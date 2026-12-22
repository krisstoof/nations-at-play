extends Control

const GOLD := Color("d1b477")
const MUTED := Color("a4b7c5")
const EDGE := Color("354756")
const PAPER := Color("111b29")

var _effective_scale := 0.0
var _reserved_right_width := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func set_view_scale(effective_scale: float) -> void:
	var visibility_changed := (effective_scale > 0.0) != (_effective_scale > 0.0)
	_effective_scale = effective_scale
	if visibility_changed:
		queue_redraw()


func set_reserved_right_width(width: float) -> void:
	var next_width := maxf(width, 0.0)
	if is_equal_approx(_reserved_right_width, next_width):
		return
	_reserved_right_width = next_width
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


func _draw() -> void:
	if _effective_scale > 0.0 and size.x - _reserved_right_width > 300.0:
		_compass(get_compass_center())
