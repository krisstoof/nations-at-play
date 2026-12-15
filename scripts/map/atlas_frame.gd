extends Control

const GOLD := Color("d1b477")
const LIGHT := Color("e6e9e9")
const MUTED := Color("a4b7c5")
const EDGE := Color("354756")
const PAPER := Color("111b29")

var map_scale := 0.0


func _ready() -> void:
	resized.connect(queue_redraw)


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
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	var mid := size * 0.5
	var bottom := size.y - 54
	for x in range(int(mid.x) % 80, int(size.x), 80):
		draw_line(Vector2(x, 72), Vector2(x, bottom), Color("192534"))
	for y in range(int(mid.y) % 80 + 80, int(bottom), 80):
		draw_line(Vector2(0, y), Vector2(size.x, y), Color("192534"))
	draw_rect(Rect2(0, 0, size.x, 72), Color("0d1622"))
	draw_rect(Rect2(0, bottom, size.x, 54), Color("0d1622"))
	for y in [71.0, bottom]:
		draw_line(Vector2(0, y), Vector2(size.x, y), EDGE)
	# Meridian emblem
	var center := Vector2(49, 36)
	draw_arc(center, 17, 0, TAU, 64, GOLD, 1.7, true)
	var meridian := PackedVector2Array()
	for i in 65:
		meridian.append(center + Vector2(cos(TAU*i/64)*8, sin(TAU*i/64)*17))
	draw_polyline(meridian, GOLD, 1.2, true)
	for y in [-7, 0, 7]:
		draw_line(center + Vector2(-15, y), center + Vector2(15, y), GOLD, 1.15, true)
	_text(Vector2(84, 44), "N A T I O N S   A T   P L A Y", 19, LIGHT, true)
	_text(Vector2(size.x - 280, 42), "ATLAS ADMINISTRACYJNY", 16, MUTED)
	draw_circle(Vector2(size.x - 304, 36), 3.5, GOLD, true, -1, true)
	_text(Vector2(32, bottom + 33), "Źródło: GUGiK — PRG 2025  •  GUS — TERYT/TERC  •  Stan podziału administracyjnego 01.01.2025", 16, MUTED)
	if map_scale <= 0:
		return
	if size.x > 1200:
		draw_line(Vector2(48, 139), Vector2(95, 139), GOLD, 3)
		_text(Vector2(46, 194), "Polska", 46, LIGHT, true)
		_text(Vector2(48, 228), "16 województw", 20, GOLD)
		_compass(Vector2(size.x - 99, 190))
	var end := Vector2(size.x - 36, bottom + 27)
	var start := end - Vector2(map_scale * 100, 0)
	draw_line(start, end, MUTED, 2)
	for point in [start, (start + end)*0.5, end]:
		draw_line(point - Vector2(0, 5), point + Vector2(0, 5), MUTED, 2)
	_text(start - Vector2(78, -6), "100 km", 16, LIGHT)
