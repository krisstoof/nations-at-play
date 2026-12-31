extends PanelContainer
class_name MapModeSelector

signal mode_requested(mode: int)
signal collapse_changing
signal change_animations_toggled(enabled: bool)

const MapMode = preload("res://scripts/map/modes/map_mode_controller.gd")
const LegendPanel = preload("res://scripts/ui/map_legend_panel.gd")
const EXPANDED_WIDTH := 256.0

var _buttons: Dictionary = {}
var _button_group := ButtonGroup.new()
var _legend: LegendPanel
var _legend_refresh_count := 0
var _scroll := ScrollContainer.new()
var _heading := Label.new()
var _collapse := Button.new()
var _divider := HSeparator.new()
var _animations := Button.new()
var _active_mode := MapMode.Mode.ADMINISTRATIVE
var _collapsed := true
var _available_height := 620.0


func _ready() -> void:
	mouse_force_pass_scroll_events = false
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 1)
	add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	_heading.text = "TRYB MAPY"
	_heading.theme_type_variation = &"Heading"
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_heading)
	_animations.text = "Animacje"
	_animations.tooltip_text = "Animacje ukończonych inwestycji na mapie"
	_animations.toggle_mode = true
	_animations.set_pressed_no_signal(true)
	_animations.toggled.connect(func(enabled: bool) -> void: change_animations_toggled.emit(enabled))
	header.add_child(_animations)
	_collapse.pressed.connect(func() -> void: set_collapsed(not _collapsed))
	header.add_child(_collapse)
	_add_button(content, MapMode.Mode.ADMINISTRATIVE, "Administracyjna", preload("res://assets/ui/administrative.svg"))
	_add_button(content, MapMode.Mode.POPULATION, "Ludność", preload("res://assets/ui/population.svg"))
	_add_button(content, MapMode.Mode.POPULATION_CHANGE, "Zmiana ludności", preload("res://assets/ui/population_change.svg"))
	_add_button(content, MapMode.Mode.TERRITORIAL_CONTROL, "Kontrola", preload("res://assets/ui/territorial_control.svg"))
	content.add_child(_divider)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.mouse_force_pass_scroll_events = false
	content.add_child(_scroll)
	_legend = LegendPanel.new()
	_legend.name = "PopulationLegend"
	_legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_legend.minimum_size_changed.connect(_queue_fit)
	_scroll.add_child(_legend)
	set_collapsed(false)
	set_active_mode(MapMode.Mode.ADMINISTRATIVE)


func set_active_mode(mode: int) -> void:
	_active_mode = mode
	for candidate in _buttons:
		_buttons[candidate].set_pressed_no_signal(candidate == mode)
	_update_legend_visibility()


func set_collapsed(collapsed: bool) -> void:
	if collapsed == _collapsed:
		return
	collapse_changing.emit()
	_collapsed = collapsed
	_heading.visible = not collapsed
	_animations.visible = not collapsed
	_collapse.icon = preload("res://assets/ui/expand.svg") if collapsed else preload("res://assets/ui/collapse.svg")
	_collapse.tooltip_text = "Rozwiń tryby mapy" if collapsed else "Zwiń tryby mapy"
	for button: Button in _buttons.values():
		button.text = "" if collapsed else button.tooltip_text
	custom_minimum_size.x = 0.0 if collapsed else EXPANDED_WIDTH
	_update_legend_visibility()


func is_collapsed() -> bool:
	return _collapsed


func set_available_height(height: float) -> void:
	_available_height = height
	_queue_fit()


func set_legend(value: Dictionary) -> void:
	_legend_refresh_count += 1
	_legend.set_legend(value)
	_queue_fit()


func get_mode_button(mode: int) -> Button:
	return _buttons.get(mode)


func get_legend_panel() -> LegendPanel:
	return _legend


func set_change_animations_enabled(enabled: bool) -> void:
	_animations.set_pressed_no_signal(enabled)


func _update_legend_visibility() -> void:
	_scroll.visible = not _collapsed and _active_mode != MapMode.Mode.ADMINISTRATIVE
	_legend.visible = _scroll.visible
	_divider.visible = _scroll.visible
	_queue_fit()


func _queue_fit() -> void:
	_fit_to_visible_content.call_deferred()


func _fit_to_visible_content() -> void:
	var desired_height := 0.0
	if _scroll.visible:
		var chrome := get_combined_minimum_size().y - _scroll.custom_minimum_size.y
		desired_height = minf(_legend.get_combined_minimum_size().y, maxf(32.0, _available_height - chrome))
	if not is_equal_approx(_scroll.custom_minimum_size.y, desired_height):
		_scroll.custom_minimum_size.y = desired_height
		_queue_fit()
	size = get_combined_minimum_size()


func _add_button(parent: VBoxContainer, mode: int, caption: String, icon: Texture2D) -> void:
	var button := Button.new()
	button.text = caption
	button.tooltip_text = caption
	button.icon = icon
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.toggle_mode = true
	button.button_group = _button_group
	button.custom_minimum_size.y = 30.0
	for style_name: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		var source_style: StyleBox = button.get_theme_stylebox(style_name)
		if source_style == null:
			continue
		var compact_style := source_style.duplicate()
		compact_style.content_margin_top = 4.0
		compact_style.content_margin_bottom = 4.0
		button.add_theme_stylebox_override(style_name, compact_style)
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(func() -> void: mode_requested.emit(mode))
	_buttons[mode] = button
	parent.add_child(button)
