extends VBoxContainer
class_name MapLegendPanel

const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const PopulationChange = preload("res://scripts/map/modes/population_change_map_mode.gd")
const TerritorialControlMode = preload("res://scripts/map/modes/territorial_control_map_mode.gd")
const RegionInfoViewModel = preload("res://scripts/ui/region_info_view_model.gd")
const MONTH_NAMES := ["", "Styczeń", "Luty", "Marzec", "Kwiecień", "Maj", "Czerwiec",
	"Lipiec", "Sierpień", "Wrzesień", "Październik", "Listopad", "Grudzień"]

var _rows: Array[Dictionary] = []
var _change_rows: Array[Dictionary] = []
var _control_rows: Array[Dictionary] = []
var _heading: Label
var _period_label: Label
var _map_level_note: Label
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
	_heading = _label("LUDNOŚĆ", &"Heading")
	add_child(_heading)
	_unit_label = _label("Liczba mieszkańców · osoby", &"Secondary")
	add_child(_unit_label)
	_period_label = _label("", &"Secondary")
	_period_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_period_label)
	_map_level_note = _label("", &"Secondary")
	_map_level_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_map_level_note)
	var divider := HSeparator.new()
	add_child(divider)
	for definition in PopulationScale.get_classes():
		_add_row(definition.label, definition.color)
	_add_row(PopulationScale.NO_DATA_LABEL, PopulationScale.NO_DATA_COLOR)
	for definition in PopulationChange.legend_classes():
		_add_row(definition.label, definition.color, true)
	for definition in TerritorialControlMode.legend_classes():
		_add_row(definition.label, definition.color, false, true)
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
	var change_mode: bool = value.get("population_change", false)
	var control_mode: bool = value.get("territorial_control", false)
	_heading.text = "KONTROLA TERYTORIUM" if control_mode else ("ZMIANA LUDNOŚCI" if change_mode else "LUDNOŚĆ")
	_unit_label.text = "Wypełnienie: faktyczny kontroler" if control_mode else \
		("Jednostka: osoby" if change_mode else "Liczba mieszkańców · osoby")
	_period_label.visible = change_mode
	var country_level_note: String = str(value.get("country_level_note", ""))
	_map_level_note.text = country_level_note if not country_level_note.is_empty() else \
		(str(value.get("territorial_control_note", "")) if control_mode else "")
	_map_level_note.visible = not _map_level_note.text.is_empty()
	var period: Dictionary = value.get("period", {})
	for entry in _rows:
		entry.row.visible = not change_mode and not control_mode
	for entry in _change_rows:
		entry.row.visible = change_mode and (not period.is_empty() or entry == _change_rows.back())
	for entry in _control_rows:
		entry.row.visible = control_mode
	if change_mode:
		_period_label.text = "Brak zamkniętego miesiąca do porównania." if period.is_empty() else \
			"%s %s\n%s – %s" % [
				MONTH_NAMES[str(period.end_date).substr(5, 2).to_int()],
				str(period.end_date).substr(0, 4),
				RegionInfoViewModel.format_date(period.start_date),
				RegionInfoViewModel.format_date(period.end_date)]
		for label in [_coverage_label, _foreign_label, _total_caption, _total_label, _date_label, _source_label, _status_label]:
			label.text = ""
			label.hide()
		return
	if control_mode:
		for label in [_coverage_label, _foreign_label, _total_caption, _total_label, _date_label, _source_label, _status_label]:
			label.text = ""
			label.hide()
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


func _add_row(text: String, color: Color, change := false, control := false) -> void:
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
	var entries := _control_rows if control else (_change_rows if change else _rows)
	entries.append({"row": row, "color": color, "swatch": swatch, "label": label})
	add_child(row)


func _label(text: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = variation
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
