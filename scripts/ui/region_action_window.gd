extends PanelContainer
class_name RegionActionWindow

signal close_requested
signal cancellation_requested(order_id: String)

const InfrastructurePanel = preload("res://scripts/ui/infrastructure_panel.gd")

var _region_id := ""
var _can_manage := false
var _region_label: Label
var _details: HBoxContainer
var _infrastructure_panel


func _ready() -> void:
	custom_minimum_size = Vector2(680, 128)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	var margin := MarginContainer.new()
	margin.name = "Padding"
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	var column := VBoxContainer.new()
	column.name = "Content"
	column.add_theme_constant_override("separation", 6)
	var header := HBoxContainer.new()
	header.name = "Header"
	_region_label = Label.new()
	_region_label.theme_type_variation = &"Heading"
	_region_label.clip_text = true
	_region_label.tooltip_text = "Inwestycja dla wybranego województwa"
	_region_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_region_label)
	var close_button := Button.new()
	close_button.name = "CloseButton"
	close_button.text = "Zamknij"
	close_button.custom_minimum_size.x = 60
	close_button.add_theme_font_size_override("font_size", 12)
	close_button.pressed.connect(close_window)
	header.add_child(close_button)
	column.add_child(header)
	var scroll := ScrollContainer.new()
	scroll.name = "ActionDetailsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.mouse_force_pass_scroll_events = false
	_details = HBoxContainer.new()
	_details.name = "ActionDetails"
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_details.add_theme_constant_override("separation", 6)
	scroll.add_child(_details)
	column.add_child(scroll)
	margin.add_child(column)
	add_child(margin)
	_infrastructure_panel = InfrastructurePanel.new()
	_infrastructure_panel.set_compact_mode(true)
	_infrastructure_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_infrastructure_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_details.add_child(_infrastructure_panel)
	_infrastructure_panel.cancellation_requested.connect(func(order_id: String):
		cancellation_requested.emit(order_id))
	hide()


func configure(engine) -> void:
	_infrastructure_panel.configure(engine)
	_infrastructure_panel.set_region(_region_id, _region_label.text)


func set_region(region_id: String, region_name: String, can_manage: bool, force_refresh := true) -> void:
	var changed := _region_id != region_id
	var keep_form_open: bool = changed and visible and _infrastructure_panel.is_form_open()
	_region_id = region_id
	_can_manage = can_manage
	_region_label.text = "Inwestycje · %s" % region_name if not region_name.is_empty() else "Inwestycje"
	if changed or not can_manage:
		_infrastructure_panel.set_region(region_id, region_name)
	elif force_refresh:
		_infrastructure_panel.refresh()
	if keep_form_open and can_manage:
		_infrastructure_panel.open_form()
	if not can_manage and visible:
		close_window()


func open_for_region(region_id: String, region_name: String) -> bool:
	if not _can_manage or region_id.is_empty() or region_id != _region_id:
		return false
	_region_label.text = "Inwestycje · %s" % region_name
	_region_label.tooltip_text = _region_label.text
	_infrastructure_panel.set_region(region_id, region_name)
	show()
	return _infrastructure_panel.open_form()


func close_form() -> bool:
	return _infrastructure_panel.close_form()


func is_form_open() -> bool:
	return _infrastructure_panel.is_form_open()


func close_window() -> void:
	_infrastructure_panel.close_form()
	hide()
	close_requested.emit()


func get_infrastructure_panel():
	return _infrastructure_panel


func get_region_id() -> String:
	return _region_id


func refresh_target() -> void:
	if _can_manage and not _region_id.is_empty():
		_infrastructure_panel.refresh()
