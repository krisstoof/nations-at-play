extends PanelContainer
class_name RegionInfoPanel

signal close_requested

const ViewModel = preload("res://scripts/ui/region_info_view_model.gd")
const PANEL_COLOR := Color("111b29")
const SECTION_COLOR := Color("0d1622")
const EDGE_COLOR := Color("354756")
const TEXT_COLOR := Color("e6e9e9")
const MUTED_COLOR := Color("a4b7c5")
const GOLD_COLOR := Color("d1b477")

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


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_close_button.pressed.connect(_on_close_pressed)
	_close_button.tooltip_text = "Zamknij panel"
	_close_button.focus_mode = Control.FOCUS_ALL
	_close_button.custom_minimum_size = Vector2(40, 40)
	$Padding.add_theme_constant_override("margin_left", 22)
	$Padding.add_theme_constant_override("margin_right", 22)
	$Padding.add_theme_constant_override("margin_top", 18)
	$Padding.add_theme_constant_override("margin_bottom", 18)
	$Padding/Content.add_theme_constant_override("separation", 14)
	$Padding/Content/Header.add_theme_constant_override("separation", 8)
	$Padding/Content/Scroll/Details.add_theme_constant_override("separation", 10)
	_apply_theme()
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
		_population_status.hide()
		_population_date.hide()
		_population_source.hide()
		return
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


func _on_close_pressed() -> void:
	close_requested.emit()


func _apply_theme() -> void:
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = PANEL_COLOR
	panel_style.border_color = EDGE_COLOR
	panel_style.border_width_left = 1
	panel_style.border_width_top = 1
	panel_style.corner_radius_top_left = 5
	panel_style.corner_radius_bottom_left = 5
	panel_style.content_margin_left = 0
	panel_style.content_margin_right = 0
	panel_style.content_margin_top = 0
	panel_style.content_margin_bottom = 0
	add_theme_stylebox_override("panel", panel_style)
	for label: Label in [
		$Padding/Content/Header/Eyebrow,
		$Padding/Content/Scroll/Details/InfoHeading,
		$Padding/Content/Scroll/Details/PopulationHeading,
		$Padding/Content/Scroll/Details/CountryRow/Caption,
		$Padding/Content/Scroll/Details/CodeRow/Caption,
		_population_date,
		_population_source,
	]:
		label.add_theme_color_override("font_color", MUTED_COLOR)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for label: Label in [_name_label, _population_value]:
		label.add_theme_color_override("font_color", TEXT_COLOR)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for label: Label in [_type_label, _country_value, _code_value, _population_status]:
		label.add_theme_color_override("font_color", GOLD_COLOR if label == _population_status else TEXT_COLOR)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$Padding/Content/Scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	$Padding/Content/Scroll/Details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for row: Control in [$Padding/Content/Scroll/Details/CountryRow, $Padding/Content/Scroll/Details/CodeRow]:
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for separator: HSeparator in [$Padding/Content/Scroll/Details/DividerOne, $Padding/Content/Scroll/Details/DividerTwo]:
		var separator_style := StyleBoxFlat.new()
		separator_style.bg_color = EDGE_COLOR
		separator.add_theme_stylebox_override("separator", separator_style)
	$Padding/Content/Header/Eyebrow.add_theme_color_override("font_color", GOLD_COLOR)
	$Padding/Content/Scroll/Details/PopulationHeading.add_theme_color_override("font_color", GOLD_COLOR)
	$Padding/Content/Scroll/Details/InfoHeading.add_theme_color_override("font_color", GOLD_COLOR)
	_close_button.add_theme_color_override("font_color", MUTED_COLOR)
	_close_button.add_theme_color_override("font_hover_color", TEXT_COLOR)
	_close_button.add_theme_stylebox_override("normal", _button_style(SECTION_COLOR))
	_close_button.add_theme_stylebox_override("hover", _button_style(EDGE_COLOR))
	_close_button.add_theme_stylebox_override("pressed", _button_style(SECTION_COLOR))


func _button_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = EDGE_COLOR
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style
