extends PanelContainer

const ScaleRuler = preload("res://scripts/ui/scale_ruler.gd")
const SOURCE_CREDITS := "Granice: GUGiK · PRG 2025   •   Podział: GUS · TERYT/TERC 2025"
const SOURCE_DETAILS := "Granice: GUGiK · PRG 2025; podział administracyjny: GUS · TERYT/TERC, stan na 01.01.2025."

var _ruler := ScaleRuler.new()
var _zoom := Label.new()
var _credits := Label.new()


func _ready() -> void:
	theme_type_variation = &"Bar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate = Color(1.0, 1.0, 1.0, 0.5)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 0)
	add_child(content)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	content.add_child(row)
	row.add_child(_ruler)
	_ruler.mouse_filter = Control.MOUSE_FILTER_PASS
	_zoom.theme_type_variation = &"Secondary"
	_zoom.custom_minimum_size.x = 48
	_zoom.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_zoom.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_zoom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zoom.hide()
	row.add_child(_zoom)
	_credits.text = SOURCE_CREDITS
	_credits.tooltip_text = SOURCE_DETAILS
	_credits.theme_type_variation = &"Secondary"
	_credits.add_theme_font_size_override("font_size", 10)
	_credits.mouse_filter = Control.MOUSE_FILTER_STOP
	_credits.hide()
	content.add_child(_credits)


func set_view_scale(effective_scale: float, meters_per_map_unit: float, zoom: float) -> void:
	var zoom_text := ("%.2f×" % zoom).replace(".", ",")
	if _zoom.text != zoom_text:
		_zoom.text = zoom_text
	_ruler.set_view_scale(effective_scale, meters_per_map_unit)
	_ruler.tooltip_text = "%s · zbliżenie %s\n%s" % [
		_ruler.get_distance_description(), zoom_text, SOURCE_DETAILS]
