extends Label

const INVESTMENT_COLOR := Color("9ff3df")

var _pin := Vector2.ZERO
var _show_pin := false
var _detailed_text := ""
var _compact_text := ""


func configure(caption: String, investment: bool, compact_caption := "") -> void:
	_detailed_text = caption
	text = _detailed_text
	_compact_text = compact_caption
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_theme_font_override("font", ThemeDB.fallback_font)
	add_theme_font_size_override("font_size", 15 if investment else 14)
	add_theme_color_override("font_color", INVESTMENT_COLOR if investment else Color("f5f6fa"))
	var background := StyleBoxFlat.new()
	background.bg_color = Color("172331f2")
	background.set_corner_radius_all(4)
	background.content_margin_left = 6
	background.content_margin_right = 6
	background.content_margin_top = 3
	background.content_margin_bottom = 3
	add_theme_stylebox_override("normal", background)


func set_detail_zoom(is_detailed: bool) -> void:
	if not _compact_text.is_empty():
		text = _detailed_text if is_detailed else _compact_text


func set_pin(point: Vector2, pin_visible: bool) -> void:
	_pin = point
	_show_pin = pin_visible
	queue_redraw()


func _draw() -> void:
	if not _show_pin:
		return
	var closest := _pin.clamp(Vector2.ZERO, size)
	draw_line(_pin, closest, Color("172331"), 3.5, true)
	draw_line(_pin, closest, INVESTMENT_COLOR, 1.5, true)
	draw_circle(_pin, 3.0, INVESTMENT_COLOR, true, -1.0, true)
