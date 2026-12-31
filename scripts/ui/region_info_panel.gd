extends PanelContainer
class_name RegionInfoPanel

signal close_requested
signal investment_report_requested(report_id: String)
signal manage_investment_requested(region_id: String)

const ViewModel = preload("res://scripts/ui/region_info_view_model.gd")

@onready var _close_button: Button = $Padding/Content/Header/CloseButton
@onready var _name_label: Label = $Padding/Content/Header/Name
@onready var _type_label: Label = $Padding/Content/Type
@onready var _summary_metrics: Label = $Padding/Content/SummaryMetrics
@onready var _active_investment_summary: Label = $Padding/Content/ActiveInvestmentSummary
@onready var _manage_button: Button = $Padding/Content/ManageInvestmentButton
@onready var _sections: VBoxContainer = $Padding/Content/Sections/SectionList

var _country_value: Label
var _owner_value: Label
var _controller_value: Label
var _control_status: Label
var _control_history: Label
var _code_caption: Label
var _code_value: Label
var _area: Label
var _density: Label
var _population_value: Label
var _population_share: Label
var _population_status: Label
var _population_date: Label
var _population_source: Label
var _demography_label: Label
var _migration_label: Label
var _economy_label: Label
var _infrastructure_label: Label
var _infrastructure_level: ProgressBar
var _investment_history: Label
var _investment_report_button: Button
var _displayed_region_id := ""
var _latest_investment_report_id := ""
var _section_open := {
	"region": true,
	"population": true,
	"economy": true,
	"infrastructure": true,
	"history": true,
}
var _section_records: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	_close_button.pressed.connect(_on_close_pressed)
	_close_button.tooltip_text = "Zamknij panel"
	_close_button.focus_mode = Control.FOCUS_ALL
	_manage_button.pressed.connect(_on_manage_pressed)
	_manage_button.tooltip_text = "Otwórz formularz inwestycji dla wybranego województwa"
	_build_sections()
	set_view_model(null)


func set_panel_width(width: float) -> void:
	var value := maxf(width, 0.0)
	custom_minimum_size.x = value
	offset_left = -value
	offset_right = 0.0


func set_view_model(view_model: ViewModel) -> void:
	if view_model == null or not view_model.is_available:
		_displayed_region_id = ""
		_latest_investment_report_id = ""
		_name_label.text = ""
		_type_label.text = ""
		_summary_metrics.text = ""
		_active_investment_summary.text = ""
		_country_value.text = ""
		_owner_value.text = ""
		_controller_value.text = ""
		_control_status.text = ""
		_control_history.text = ""
		_code_caption.text = "Kod źródłowy"
		_code_value.text = ""
		_area.text = ""
		_density.text = ""
		_population_value.text = "Brak danych"
		_population_share.text = ""
		_population_share.hide()
		_population_status.text = ""
		_population_status.hide()
		_population_date.text = ""
		_population_date.hide()
		_population_source.text = ""
		_population_source.hide()
		_demography_label.text = "DEMOGRAFIA\nBrak danych"
		_migration_label.text = "MIGRACJE\nBrak danych"
		_economy_label.text = "GOSPODARKA\nBrak danych"
		_infrastructure_label.text = "Brak danych infrastrukturalnych."
		_infrastructure_level.hide()
		_investment_history.text = "Brak historii inwestycji w tym regionie."
		_investment_report_button.hide()
		_manage_button.disabled = true
		_manage_button.tooltip_text = "Wybierz aktywne województwo, aby zarządzać inwestycjami."
		return

	_displayed_region_id = view_model.region_id
	_name_label.text = view_model.region_name
	_type_label.text = view_model.administrative_type
	_country_value.text = view_model.country_name
	_owner_value.text = view_model.owner_country_name
	_controller_value.text = view_model.controller_country_name
	_control_status.text = view_model.territorial_control_status
	_control_history.text = view_model.territorial_control_history_text
	_control_history.visible = not view_model.territorial_control_history_text.is_empty()
	_code_caption.text = view_model.source_code_label
	_code_value.text = view_model.source_code
	_area.text = "%s\n%s" % [view_model.area_label, view_model.area_text]
	_density.text = "Gęstość obliczona\n%s" % view_model.density_text
	_population_value.text = view_model.population_text
	_population_share.text = "%s ludności kraju" % view_model.population_share
	_population_share.visible = not view_model.population_share.is_empty()
	_population_status.text = view_model.population_status
	_population_status.visible = not view_model.population_status.is_empty()
	_population_date.text = "Data odniesienia: %s" % view_model.population_reference_date_text \
		if not view_model.population_reference_date_text.is_empty() else ""
	_population_date.visible = not view_model.population_reference_date_text.is_empty()
	_population_source.text = "Źródło: %s" % view_model.population_source \
		if not view_model.population_source.is_empty() else ""
	_population_source.visible = not view_model.population_source.is_empty()
	_demography_label.text = view_model.demography_text if not view_model.demography_text.is_empty() \
		else "DEMOGRAFIA\nBrak danych"
	_migration_label.text = view_model.migration_text if not view_model.migration_text.is_empty() \
		else "MIGRACJE\nBrak danych"
	_economy_label.text = view_model.economy_text if not view_model.economy_text.is_empty() \
		else "GOSPODARKA\nBrak danych"
	_investment_history.text = view_model.investment_history_text
	_latest_investment_report_id = str(view_model.latest_investment_report.get("report_id", ""))
	_investment_report_button.visible = not _latest_investment_report_id.is_empty()
	_active_investment_summary.text = view_model.investment_summary_text
	if view_model.has_infrastructure:
		_infrastructure_label.text = "Indeks infrastruktury: %d / 100" % view_model.infrastructure_index
		_infrastructure_level.value = view_model.infrastructure_index
		_infrastructure_level.show()
	else:
		_infrastructure_label.text = "Brak aktywnej symulacji infrastruktury dla tego regionu."
		_infrastructure_level.hide()
	var summary_parts: Array[String] = ["Ludność: %s" % view_model.population_text]
	if view_model.has_infrastructure:
		summary_parts.append("Infrastruktura: %d/100" % view_model.infrastructure_index)
	_summary_metrics.text = " · ".join(summary_parts)
	_manage_button.disabled = not view_model.can_manage_investment
	_manage_button.tooltip_text = "Zarządzaj inwestycją w tym regionie." \
		if view_model.can_manage_investment else "Inwestycje są dostępne dla aktywnych województw ADM1."
	var migration_color := Color("d9e0e8")
	if view_model.migration_net is int and view_model.migration_net > 0:
		migration_color = Color("8bc98f")
	elif view_model.migration_net is int and view_model.migration_net < 0:
		migration_color = Color("e08d8d")
	_demography_label.add_theme_color_override("font_color", migration_color)
	_migration_label.add_theme_color_override("font_color", migration_color)
	_demography_label.tooltip_text = "Atrakcyjność wynika z infrastruktury i bonusu zatrudnienia. Pojemność mieszkaniowa to limit przyjęć mieszkańców, a wolne miejsca określają możliwy napływ. Wartości są parametrami modelu gry."
	_migration_label.tooltip_text = "Napływ to mieszkańcy przybywający z innych regionów; odpływ to mieszkańcy wyjeżdżający; saldo to napływ minus odpływ. Są to zagregowane, modelowe przepływy."
	_economy_label.tooltip_text = "Wartości modelowe: pracujący wynikają z populacji i parametru zatrudnienia; produkcja zależy od pracujących i infrastruktury; podatki od produkcji; część podatków zasila budżet inwestycyjny."


func select_information_tab() -> void:
	# Kept for callers from earlier UI revisions; the single details view is always active.
	return


func select_investment_tab() -> void:
	_on_manage_pressed()


func is_section_open(section_id: String) -> bool:
	return bool(_section_open.get(section_id, false))


func set_section_open(section_id: String, is_open: bool) -> void:
	if not _section_records.has(section_id):
		return
	_section_open[section_id] = is_open
	_update_section(section_id)


func _build_sections() -> void:
	var region_body := _add_section("region", "Dane regionu")
	_country_value = _add_pair(region_body, "CountryRow", "Państwo mapy")
	_owner_value = _add_pair(region_body, "OwnerRow", "Właściciel")
	_controller_value = _add_pair(region_body, "ControllerRow", "Faktyczny kontroler")
	_control_status = _add_pair(region_body, "ControlStatusRow", "Status terytorium")
	_control_history = _new_info_label("TerritorialControlHistory")
	_control_history.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	region_body.add_child(_control_history)
	_code_value = _add_pair(region_body, "CodeRow", "Kod źródłowy")
	_code_caption = region_body.get_node("CodeRow/Caption")
	_area = _new_info_label("Area")
	region_body.add_child(_area)
	_density = _new_info_label("Density")
	region_body.add_child(_density)

	var population_body := _add_section("population", "Ludność i migracje")
	_population_value = _new_info_label("PopulationValue")
	_population_value.theme_type_variation = &"Metric"
	_population_value.text = "Brak danych"
	population_body.add_child(_population_value)
	_population_share = _new_info_label("PopulationShare")
	population_body.add_child(_population_share)
	_population_status = _new_info_label("PopulationStatus")
	population_body.add_child(_population_status)
	_population_date = _new_info_label("PopulationDate")
	population_body.add_child(_population_date)
	_population_source = _new_info_label("PopulationSource")
	population_body.add_child(_population_source)
	_demography_label = _new_info_label("Demography")
	_demography_label.text = "DEMOGRAFIA\nBrak danych"
	population_body.add_child(_demography_label)
	_migration_label = _new_info_label("Migration")
	_migration_label.text = "MIGRACJE\nBrak danych"
	population_body.add_child(_migration_label)

	var economy_body := _add_section("economy", "Gospodarka")
	_economy_label = _new_info_label("Economy")
	_economy_label.text = "GOSPODARKA\nBrak danych"
	economy_body.add_child(_economy_label)

	var infrastructure_body := _add_section("infrastructure", "Infrastruktura")
	_infrastructure_label = _new_info_label("InfrastructureValue")
	infrastructure_body.add_child(_infrastructure_label)
	_infrastructure_level = ProgressBar.new()
	_infrastructure_level.name = "InfrastructureLevel"
	_infrastructure_level.max_value = 100.0
	_infrastructure_level.show_percentage = false
	_infrastructure_level.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	infrastructure_body.add_child(_infrastructure_level)

	var history_body := _add_section("history", "Historia inwestycji")
	_investment_history = _new_info_label("InvestmentHistory")
	_investment_history.text = "Brak historii inwestycji w tym regionie."
	history_body.add_child(_investment_history)
	_investment_report_button = Button.new()
	_investment_report_button.name = "InvestmentReportButton"
	_investment_report_button.text = "Otwórz raport w dzienniku"
	_investment_report_button.tooltip_text = "Otwórz szczegóły ostatniej inwestycji"
	_investment_report_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_investment_report_button.pressed.connect(_on_investment_report_pressed)
	_investment_report_button.hide()
	history_body.add_child(_investment_report_button)


func _add_section(section_id: String, title: String) -> VBoxContainer:
	var wrapper := VBoxContainer.new()
	wrapper.name = "Section_%s" % section_id
	wrapper.add_theme_constant_override("separation", 4)
	var toggle := Button.new()
	toggle.name = "Toggle"
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.focus_mode = Control.FOCUS_ALL
	toggle.pressed.connect(_toggle_section.bind(section_id))
	wrapper.add_child(toggle)
	var body := VBoxContainer.new()
	body.name = "Body"
	body.add_theme_constant_override("separation", 5)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrapper.add_child(body)
	_sections.add_child(wrapper)
	_section_records[section_id] = {"title": title, "toggle": toggle, "body": body}
	_update_section(section_id)
	return body


func _add_pair(parent: VBoxContainer, row_name: String, caption: String) -> Label:
	var row := HBoxContainer.new()
	row.name = row_name
	var caption_label := _new_info_label("Caption")
	caption_label.text = caption
	caption_label.custom_minimum_size.x = 112.0
	caption_label.size_flags_horizontal = Control.SIZE_FILL
	row.add_child(caption_label)
	var value_label := _new_info_label("Value")
	value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	parent.add_child(row)
	return value_label


func _new_info_label(node_name: String) -> Label:
	var label := Label.new()
	label.name = node_name
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	return label


func _toggle_section(section_id: String) -> void:
	set_section_open(section_id, not is_section_open(section_id))


func _update_section(section_id: String) -> void:
	var record: Dictionary = _section_records.get(section_id, {})
	if record.is_empty():
		return
	var is_open := is_section_open(section_id)
	var toggle: Button = record.toggle
	toggle.text = ("▼ " if is_open else "▶ ") + str(record.title)
	record.body.visible = is_open


func _on_investment_report_pressed() -> void:
	if not _latest_investment_report_id.is_empty():
		investment_report_requested.emit(_latest_investment_report_id)


func _on_manage_pressed() -> void:
	if not _displayed_region_id.is_empty() and not _manage_button.disabled:
		manage_investment_requested.emit(_displayed_region_id)


func _on_close_pressed() -> void:
	close_requested.emit()
