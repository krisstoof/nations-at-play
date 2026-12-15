extends VBoxContainer
class_name MapLegendPanel

const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const RegionInfoViewModel = preload("res://scripts/ui/region_info_view_model.gd")
const TEXT_COLOR := Color("e6e9e9")
const MUTED_COLOR := Color("a4b7c5")
const GOLD_COLOR := Color("d1b477")

var _rows: Array[Dictionary] = []
var _unit_label: Label
var _coverage_label: Label
var _total_caption: Label
var _total_label: Label
var _date_label: Label
var _source_label: Label
var _status_label: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 7)
	var heading := _label("LUDNOŚĆ", 15, GOLD_COLOR, true)
	add_child(heading)
	_unit_label = _label("Liczba mieszkańców · osoby", 13, MUTED_COLOR)
	add_child(_unit_label)
	var divider := HSeparator.new()
	divider.add_theme_color_override("separator", Color("354756"))
	add_child(divider)
	for definition in PopulationScale.get_classes():
		_add_row(definition.label, definition.color)
	_add_row(PopulationScale.NO_DATA_LABEL, PopulationScale.NO_DATA_COLOR)
	_coverage_label = _label("", 12, MUTED_COLOR)
	_total_caption = _label("", 13, MUTED_COLOR, true)
	_total_label = _label("", 18, TEXT_COLOR, true)
	_date_label = _label("", 12, MUTED_COLOR)
	_source_label = _label("", 12, MUTED_COLOR)
	_status_label = _label("", 12, GOLD_COLOR)
	for label in [_coverage_label, _total_caption, _total_label, _date_label, _source_label, _status_label]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(label)
	set_legend({})


func set_legend(value: Dictionary) -> void:
	if not is_node_ready():
		return
	var has_data: bool = value.get("has_data", false)
	var complete: bool = value.get("is_complete", false)
	var expected := int(value.get("expected_count", 0))
	var available := int(value.get("available_count", 0))
	_coverage_label.text = "Dane dla %d z %d województw" % [available, expected] if has_data and not complete else ""
	_total_caption.text = str(value.get("country_name", ""))
	_total_caption.visible = complete and not _total_caption.text.is_empty()
	_total_label.text = RegionInfoViewModel.format_population(int(value.total_population)) if complete else ""
	_date_label.text = "Stan na %s" % RegionInfoViewModel.format_date(str(value.reference_date)) \
		if complete and not str(value.get("reference_date", "")).is_empty() else ""
	_source_label.text = "Źródło: %s" % str(value.source) if complete and not str(value.source).is_empty() else ""
	_status_label.text = "Brak danych ludnościowych" if not has_data else ""
	if value.get("is_aggregate_ambiguous", false):
		_status_label.text = "Suma niedostępna dla widoku wielu państw"
	elif value.get("is_heterogeneous", false):
		_status_label.text = "Dane niejednorodne: różne daty lub źródła"
	elif has_data and not complete:
		_status_label.text = "Suma kraju niedostępna dla niepełnych danych"
	elif complete and value.get("is_synthetic", false):
		_status_label.text = "Dane testowe"


func get_country_caption_text() -> String:
	return _total_caption.text if _total_caption != null else ""


func _add_row(text: String, color: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var swatch := ColorRect.new()
	swatch.custom_minimum_size = Vector2(18, 14)
	swatch.color = color
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(swatch)
	var label := _label(text, 13, TEXT_COLOR)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	_rows.append({"color": color, "swatch": swatch, "label": label})
	add_child(row)


func _label(text: String, size: int, color: Color, bold := false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if bold:
		label.add_theme_color_override("font_outline_color", Color("0d1622"))
		label.add_theme_constant_override("outline_size", 1)
	return label
