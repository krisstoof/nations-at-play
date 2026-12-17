extends PanelContainer
class_name RegionInfoPanel

signal close_requested

const ViewModel = preload("res://scripts/ui/region_info_view_model.gd")

@onready var _close_button: Button = $Padding/Content/Header/CloseButton
@onready var _name_label: Label = $Padding/Content/Scroll/Details/Name
@onready var _type_label: Label = $Padding/Content/Scroll/Details/Type
@onready var _country_value: Label = $Padding/Content/Scroll/Details/CountryRow/Value
@onready var _code_caption: Label = $Padding/Content/Scroll/Details/CodeRow/Caption
@onready var _code_value: Label = $Padding/Content/Scroll/Details/CodeRow/Value
@onready var _population_value: Label = $Padding/Content/Scroll/Details/PopulationValue
@onready var _population_status: Label = $Padding/Content/Scroll/Details/PopulationStatus
@onready var _population_date: Label = $Padding/Content/Scroll/Details/PopulationDate
@onready var _population_source: Label = $Padding/Content/Scroll/Details/PopulationSource
var _economy_label: Label
var _demography_label: Label
var _migration_label: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_close_button.pressed.connect(_on_close_pressed)
	_close_button.tooltip_text = "Zamknij panel"
	_close_button.focus_mode = Control.FOCUS_ALL
	$Padding/Content/Scroll.mouse_force_pass_scroll_events = false
	_economy_label = Label.new()
	_economy_label.name = "Economy"
	_economy_label.text = "GOSPODARKA\nBrak danych"
	_economy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	$Padding/Content/Scroll/Details.add_child(_economy_label)
	_demography_label = Label.new()
	_demography_label.name = "Demography"
	_demography_label.text = "DEMOGRAFIA\nBrak danych"
	_demography_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	$Padding/Content/Scroll/Details.add_child(_demography_label)
	_migration_label = Label.new()
	_migration_label.name = "Migration"
	_migration_label.text = "MIGRACJE\nBrak danych"
	_migration_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	$Padding/Content/Scroll/Details.add_child(_migration_label)
	set_view_model(null)


func set_panel_width(width: float) -> void:
	var value := maxf(width, 0.0)
	custom_minimum_size.x = value
	offset_left = -value
	offset_right = 0.0


func set_view_model(view_model: ViewModel) -> void:
	if view_model == null or not view_model.is_available:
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
		_population_status.hide()
		_population_date.hide()
		_population_source.hide()
		return
	$Padding/Content/Scroll/Details/CountyCount.text = "Powiaty · %s" % view_model.county_count
	$Padding/Content/Scroll/Details/CountyCount.visible = not view_model.county_count.is_empty()
	$Padding/Content/Scroll/Details/PopulationShare.text = "%s ludności kraju" % view_model.population_share
	$Padding/Content/Scroll/Details/PopulationShare.visible = not view_model.population_share.is_empty()
	$Padding/Content/Scroll/Details/Area.text = "Powierzchnia geometryczna (PRG)\n%s" % view_model.area_text
	$Padding/Content/Scroll/Details/Density.text = "Gęstość obliczona\n%s" % view_model.density_text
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


func _on_close_pressed() -> void:
	close_requested.emit()
