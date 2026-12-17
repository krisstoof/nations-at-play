extends VBoxContainer
class_name MapLegendPanel

const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const RegionInfoViewModel = preload("res://scripts/ui/region_info_view_model.gd")

var _rows: Array[Dictionary] = []
var _unit_label: Label
var _coverage_label: Label
var _foreign_label: Label
var _total_caption: Label
var _total_label: Label
var _date_label: Label
var _source_label: Label
var _status_label: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var heading := _label("LUDNOŚĆ", &"Heading")
	add_child(heading)
	_unit_label = _label("Liczba mieszkańców · osoby", &"Secondary")
	add_child(_unit_label)
	var divider := HSeparator.new()
	add_child(divider)
	for definition in PopulationScale.get_classes():
		_add_row(definition.label, definition.color)
	_add_row(PopulationScale.NO_DATA_LABEL, PopulationScale.NO_DATA_COLOR)
	_coverage_label = _label("", &"Secondary")
	_foreign_label = _label("", &"Secondary")
	_total_caption = _label("", &"Secondary")
	_total_label = _label("", &"Metric")
	_date_label = _label("", &"Secondary")
	_source_label = _label("", &"Secondary")
	_status_label = _label("", &"Heading")
	for label in [_coverage_label, _foreign_label, _total_caption, _total_label, _date_label, _source_label, _status_label]:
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
	var country_feature_count := int(value.get("country_feature_count", 0))
	var country_feature_unknown_count := int(value.get("country_feature_unknown_count", 0))
	if country_feature_count > 0 and expected > 0:
		_coverage_label.text = "Polskie województwa z danymi: %d z %d" % [available, expected]
	else:
		_coverage_label.text = "Dane dla %d z %d województw" % [available, expected] if has_data and not complete else ""
	_foreign_label.text = "Brak danych ludnościowych dla %d państw ADM0" % country_feature_unknown_count \
		if country_feature_unknown_count > 0 else ""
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
	for label in [_coverage_label, _foreign_label, _total_caption, _total_label, _date_label, _source_label, _status_label]:
		label.visible = not label.text.is_empty()


func get_country_caption_text() -> String:
	return _total_caption.text if _total_caption != null else ""


func get_coverage_text() -> String:
	return _coverage_label.text if _coverage_label != null else ""


func get_foreign_data_text() -> String:
	return _foreign_label.text if _foreign_label != null else ""


func _add_row(text: String, color: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var swatch := ColorRect.new()
	swatch.custom_minimum_size = Vector2(18, 14)
	swatch.color = color
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(swatch)
	var label := _label(text, &"Secondary")
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(label)
	_rows.append({"color": color, "swatch": swatch, "label": label})
	add_child(row)


func _label(text: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = variation
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
