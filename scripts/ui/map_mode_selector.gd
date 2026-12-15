extends PanelContainer
class_name MapModeSelector

signal mode_requested(mode: int)

const MapMode = preload("res://scripts/map/modes/map_mode_controller.gd")
const PANEL_COLOR := Color("111b29")
const SECTION_COLOR := Color("0d1622")
const EDGE_COLOR := Color("354756")
const TEXT_COLOR := Color("e6e9e9")
const MUTED_COLOR := Color("a4b7c5")
const GOLD_COLOR := Color("d1b477")
const LegendPanel = preload("res://scripts/ui/map_legend_panel.gd")

var _buttons: Dictionary = {}
var _button_group := ButtonGroup.new()
var _legend: LegendPanel
var _divider: HSeparator


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size.x = 244.0
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = PANEL_COLOR
	panel_style.border_color = EDGE_COLOR
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(4)
	add_theme_stylebox_override("panel", panel_style)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	margin.add_child(content)
	var heading := _make_label("TRYB MAPY", 13, GOLD_COLOR, true)
	content.add_child(heading)
	_add_button(content, MapMode.Mode.ADMINISTRATIVE, "Administracyjna")
	_add_button(content, MapMode.Mode.POPULATION, "Ludność")
	_divider = HSeparator.new()
	_divider.add_theme_color_override("separator", EDGE_COLOR)
	content.add_child(_divider)
	_legend = LegendPanel.new()
	_legend.name = "PopulationLegend"
	content.add_child(_legend)
	set_active_mode(MapMode.Mode.ADMINISTRATIVE)
	call_deferred("_fit_to_visible_content")


func set_active_mode(mode: int) -> void:
	for candidate in _buttons.keys():
		var button: Button = _buttons[candidate]
		button.set_pressed_no_signal(int(candidate) == mode)
	if _legend != null:
		_legend.visible = mode == MapMode.Mode.POPULATION
		_divider.visible = _legend.visible
		call_deferred("_fit_to_visible_content")


func _fit_to_visible_content() -> void:
	if not is_inside_tree():
		return
	var minimum := get_combined_minimum_size()
	size = Vector2(maxf(size.x, minimum.x), minimum.y)


func set_legend(value: Dictionary) -> void:
	if _legend != null:
		_legend.set_legend(value)


func get_mode_button(mode: int) -> Button:
	return _buttons.get(mode)


func get_legend_panel() -> LegendPanel:
	return _legend


func _add_button(parent: VBoxContainer, mode: int, text: String) -> void:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.button_group = _button_group
	button.custom_minimum_size.y = 38.0
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.add_theme_color_override("font_color", TEXT_COLOR)
	button.add_theme_color_override("font_hover_color", TEXT_COLOR)
	button.add_theme_color_override("font_pressed_color", TEXT_COLOR)
	button.add_theme_stylebox_override("normal", _button_style(SECTION_COLOR, EDGE_COLOR))
	button.add_theme_stylebox_override("hover", _button_style(Color("172536"), MUTED_COLOR))
	button.add_theme_stylebox_override("pressed", _button_style(Color("263747"), GOLD_COLOR))
	button.add_theme_stylebox_override("focus", _button_style(SECTION_COLOR, GOLD_COLOR))
	button.pressed.connect(func() -> void: mode_requested.emit(mode))
	_buttons[mode] = button
	parent.add_child(button)


func _button_style(background: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	return style


func _make_label(text: String, font_size: int, color: Color, bold := false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if bold:
		label.add_theme_color_override("font_outline_color", Color("0d1622"))
		label.add_theme_constant_override("outline_size", 1)
	return label
