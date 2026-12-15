extends Control

const MUTED := Color("a4b7c5")
const EDGE := Color("354756")
const PAPER := Color("111b29")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	var mid := size * 0.5
	var bottom := size.y - 54.0
	for x in range(int(mid.x) % 80, int(size.x), 80):
		draw_line(Vector2(x, 72), Vector2(x, bottom), Color("192534"))
	for y in range(int(mid.y) % 80 + 80, int(bottom), 80):
		draw_line(Vector2(0, y), Vector2(size.x, y), Color("192534"))
	draw_rect(Rect2(0, 0, size.x, 72), Color("0d1622"))
	draw_rect(Rect2(0, bottom, size.x, 54), Color("0d1622"))
	for y in [71.0, bottom]:
		draw_line(Vector2(0, y), Vector2(size.x, y), EDGE)
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(32, bottom + 33),
		"Źródło: GUGiK — PRG 2025  •  GUS — TERYT/TERC  •  Stan podziału administracyjnego 01.01.2025",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 16, MUTED)
