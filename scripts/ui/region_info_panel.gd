extends PanelContainer
class_name RegionInfoPanel

signal close_requested
signal investment_report_requested(report_id: String)
signal investment_tab_selected

const ViewModel = preload("res://scripts/ui/region_info_view_model.gd")

@onready var _close_button: Button = $Padding/Content/Header/CloseButton
@onready var _pages: TabContainer = $Padding/Content/Pages
@onready var _details: VBoxContainer = $Padding/Content/Pages/Information/Details
@onready var _name_label: Label = $Padding/Content/Pages/Information/Details/Name
@onready var _type_label: Label = $Padding/Content/Pages/Information/Details/Type
@onready var _country_value: Label = $Padding/Content/Pages/Information/Details/CountryRow/Value
@onready var _code_caption: Label = $Padding/Content/Pages/Information/Details/CodeRow/Caption
@onready var _code_value: Label = $Padding/Content/Pages/Information/Details/CodeRow/Value
@onready var _population_value: Label = $Padding/Content/Pages/Information/Details/PopulationValue
@onready var _population_status: Label = $Padding/Content/Pages/Information/Details/PopulationStatus
@onready var _population_date: Label = $Padding/Content/Pages/Information/Details/PopulationDate
@onready var _population_source: Label = $Padding/Content/Pages/Information/Details/PopulationSource
var _economy_label: Label
var _demography_label: Label
var _migration_label: Label
var _investment_history: Label
var _investment_deadline: Label
var _investment_report_button: Button
var _displayed_region_id := ""
var _latest_investment_report_id := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_pages.set_tab_title(0, "Informacje")
	_pages.set_tab_title(1, "Zleć inwestycję")
	_pages.tab_changed.connect(_on_tab_changed)
	_close_button.pressed.connect(_on_close_pressed)
	_close_button.tooltip_text = "Zamknij panel"
	_close_button.focus_mode = Control.FOCUS_ALL
	$Padding/Content/Pages/Information.mouse_force_pass_scroll_events = false
	$Padding/Content/Pages/Actions.mouse_force_pass_scroll_events = false
	_economy_label = _new_info_label("Economy")
	_economy_label.text = "GOSPODARKA\nBrak danych"
	_details.add_child(_economy_label)
	_demography_label = _new_info_label("Demography")
	_demography_label.text = "DEMOGRAFIA\nBrak danych"
	_details.add_child(_demography_label)
	_migration_label = _new_info_label("Migration")
	_migration_label.text = "MIGRACJE\nBrak danych"
	_details.add_child(_migration_label)
	var investment_heading := Label.new()
	investment_heading.name = "InvestmentHistoryHeading"
	investment_heading.text = "OSTATNIA INWESTYCJA"
	investment_heading.theme_type_variation = &"Heading"
	_details.add_child(investment_heading)
	_investment_history = _new_info_label("InvestmentHistory")
	_investment_history.text = "Brak historii inwestycji w tym regionie."
	_details.add_child(_investment_history)
	_investment_deadline = _new_info_label("InvestmentDeadline")
	_investment_deadline.text = "Brak aktywnej budowy."
	_details.add_child(_investment_deadline)
	_investment_report_button = Button.new()
	_investment_report_button.name = "InvestmentReportButton"
	_investment_report_button.text = "Otwórz raport w dzienniku"
	_investment_report_button.tooltip_text = "Otwórz szczegóły ostatniej inwestycji"
	_investment_report_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_investment_report_button.pressed.connect(_on_investment_report_pressed)
	_details.add_child(_investment_report_button)
	set_view_model(null)


func set_panel_width(width: float) -> void:
	var value := maxf(width, 0.0)
	custom_minimum_size.x = value
	offset_left = -value
	offset_right = 0.0


func set_view_model(view_model: ViewModel) -> void:
	if view_model == null or not view_model.is_available:
		_displayed_region_id = ""
		_pages.current_tab = 0
		_latest_investment_report_id = ""
		_name_label.text = ""
		_type_label.text = ""
		_country_value.text = ""
		_code_caption.text = "Kod źródłowy"
		_code_value.text = ""
		_population_value.text = ""
		_population_status.text = ""
		_population_date.text = ""
		_population_source.text = ""
		_economy_label.text = "GOSPODARKA\nBrak danych"
		_demography_label.text = "DEMOGRAFIA\nBrak danych"
		_migration_label.text = "MIGRACJE\nBrak danych"
		_investment_history.text = "Brak historii inwestycji w tym regionie."
		_investment_deadline.text = "Brak aktywnej budowy."
		_investment_report_button.hide()
		_population_status.hide()
		_population_date.hide()
		_population_source.hide()
		return
	if view_model.region_id != _displayed_region_id:
		_pages.current_tab = 0
	_displayed_region_id = view_model.region_id
	$Padding/Content/Pages/Information/Details/CountyCount.text = "Powiaty · %s" % view_model.county_count
	$Padding/Content/Pages/Information/Details/CountyCount.visible = not view_model.county_count.is_empty()
	$Padding/Content/Pages/Information/Details/PopulationShare.text = "%s ludności kraju" % view_model.population_share
	$Padding/Content/Pages/Information/Details/PopulationShare.visible = not view_model.population_share.is_empty()
	$Padding/Content/Pages/Information/Details/Area.text = "%s\n%s" % [view_model.area_label, view_model.area_text]
	$Padding/Content/Pages/Information/Details/Density.text = "Gęstość obliczona\n%s" % view_model.density_text
	_name_label.text = view_model.region_name
	_type_label.text = view_model.administrative_type
	_country_value.text = view_model.country_name
	_code_caption.text = view_model.source_code_label
	_code_value.text = view_model.source_code
	_population_value.text = view_model.population_text
	_population_status.text = view_model.population_status
	_population_status.visible = not view_model.population_status.is_empty()
	_population_date.text = "Data odniesienia: %s" % view_model.population_reference_date_text \
		if not view_model.population_reference_date_text.is_empty() else ""
	_population_date.visible = not view_model.population_reference_date_text.is_empty()
	_population_source.text = "Źródło: %s" % view_model.population_source \
		if not view_model.population_source.is_empty() else ""
	_population_source.visible = not view_model.population_source.is_empty()
	_economy_label.text = view_model.economy_text if not view_model.economy_text.is_empty() else "GOSPODARKA\nBrak danych"
	_demography_label.text = view_model.demography_text if not view_model.demography_text.is_empty() else "DEMOGRAFIA\nBrak danych"
	_migration_label.text = view_model.migration_text if not view_model.migration_text.is_empty() else "MIGRACJE\nBrak danych"
	_investment_history.text = view_model.investment_history_text
	_investment_deadline.text = view_model.investment_deadline_text
	_latest_investment_report_id = str(view_model.latest_investment_report.get("report_id", ""))
	_investment_report_button.visible = not _latest_investment_report_id.is_empty()
	var migration_color := Color("d9e0e8")
	if view_model.migration_net is int and view_model.migration_net > 0:
		migration_color = Color("8bc98f")
	elif view_model.migration_net is int and view_model.migration_net < 0:
		migration_color = Color("e08d8d")
	_demography_label.add_theme_color_override("font_color", migration_color)
	_migration_label.add_theme_color_override("font_color", migration_color)
	_demography_label.tooltip_text = "Atrakcyjność wynika z indeksu infrastruktury. Pojemność mieszkaniowa to limit przyjęć mieszkańców, a wolne miejsca określają możliwy napływ. Wartości są parametrami modelu gry."
	_migration_label.tooltip_text = "Napływ to mieszkańcy przybywający z innych regionów; odpływ to mieszkańcy wyjeżdżający; saldo to napływ minus odpływ. Są to zagregowane, modelowe przepływy."
	_economy_label.tooltip_text = "Wartości modelowe: pracujący wynikają z populacji i parametru zatrudnienia; produkcja zależy od pracujących i infrastruktury; podatki od produkcji; część podatków zasila budżet inwestycyjny."


func select_information_tab() -> void:
	_pages.current_tab = 0


func select_investment_tab() -> void:
	_pages.current_tab = 1


func _new_info_label(node_name: String) -> Label:
	var label := Label.new()
	label.name = node_name
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	return label


func _on_investment_report_pressed() -> void:
	if not _latest_investment_report_id.is_empty():
		investment_report_requested.emit(_latest_investment_report_id)


func _on_tab_changed(tab: int) -> void:
	if tab == 1:
		investment_tab_selected.emit()


func _on_close_pressed() -> void:
	close_requested.emit()
