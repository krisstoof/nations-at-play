extends PanelContainer

const ScaleRuler = preload("res://scripts/ui/scale_ruler.gd")

var _ruler := ScaleRuler.new()
var _zoom := Label.new()


func _ready() -> void:
	var row := HBoxContainer.new()
	add_child(row)
	var credits := Label.new()
	credits.text = "Granice: GUGiK · PRG 2025   •   Podział administracyjny: GUS · TERYT/TERC 01.01.2025"
	credits.theme_type_variation = &"Secondary"
	credits.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	credits.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(credits)
	row.add_child(_ruler)
	row.add_child(_zoom)


func set_view_scale(effective_scale: float, meters_per_map_unit: float, zoom: float) -> void:
	_zoom.text = ("%.2f×" % zoom).replace(".", ",")
	_ruler.set_view_scale(effective_scale, meters_per_map_unit)
