extends PanelContainer
class_name RegionManagementPanel

signal close_requested
signal cancellation_requested(order_id: String)
signal investment_dialog_requested(region_id: String, preferred_type_id: String, preferred_scale_id: String)
signal collapse_changed

const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const InfrastructurePanel = preload("res://scripts/ui/infrastructure_panel.gd")
const DEVELOPMENT_TAB_ID := &"development"

var _engine
var _region_id := ""
var _region_name := ""
var _can_manage := false
var _collapsed := false
var _region_label: Label
var _region_summary: Label
var _collapse_button: Button
var _management_tabs: TabContainer
var _registered_tabs: Dictionary = {}
var _development_panel


func _ready() -> void:
	custom_minimum_size = Vector2(680, 176)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	var margin := MarginContainer.new()
	margin.name = "Padding"
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	var content := VBoxContainer.new()
	content.name = "Content"
	content.add_theme_constant_override("separation", 6)
	var header := HBoxContainer.new()
	header.name = "Header"
	var identity := VBoxContainer.new()
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.add_theme_constant_override("separation", 2)
	_region_label = Label.new()
	_region_label.name = "RegionName"
	_region_label.theme_type_variation = &"Heading"
	_region_label.clip_text = true
	_region_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_region_label.tooltip_text = "Wybrane województwo"
	identity.add_child(_region_label)
	_region_summary = Label.new()
	_region_summary.name = "RegionSummary"
	_region_summary.theme_type_variation = &"Secondary"
	_region_summary.add_theme_font_size_override("font_size", 12)
	_region_summary.clip_text = true
	_region_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.add_child(_region_summary)
	header.add_child(identity)
	_collapse_button = Button.new()
	_collapse_button.name = "CollapseButton"
	_collapse_button.text = "Zwiń"
	_collapse_button.tooltip_text = "Zwiń panel zarządzania regionem"
	_collapse_button.custom_minimum_size.x = 64
	_collapse_button.add_theme_font_size_override("font_size", 12)
	_collapse_button.pressed.connect(func(): set_collapsed(not _collapsed))
	header.add_child(_collapse_button)
	var close_button := Button.new()
	close_button.name = "CloseButton"
	close_button.text = "Zamknij"
	close_button.custom_minimum_size.x = 60
	close_button.add_theme_font_size_override("font_size", 12)
	close_button.pressed.connect(close_panel)
	header.add_child(close_button)
	content.add_child(header)
	_management_tabs = TabContainer.new()
	_management_tabs.name = "ManagementTabs"
	_management_tabs.tabs_visible = true
	_management_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_management_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_management_tabs)
	margin.add_child(content)
	add_child(margin)
	_register_development_tab()
	_refresh_region_header()
	hide()


func _register_development_tab() -> void:
	var page := ScrollContainer.new()
	page.name = "Development"
	page.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.mouse_force_pass_scroll_events = false
	var content := HFlowContainer.new()
	content.name = "DevelopmentTiles"
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("h_separation", 14)
	content.add_theme_constant_override("v_separation", 14)
	_development_panel = InfrastructurePanel.new()
	_development_panel.name = "InvestmentTileCard"
	_development_panel.set_compact_mode(true)
	_development_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_development_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_development_panel.custom_minimum_size = Vector2(240, 128)
	content.add_child(_development_panel)
	page.add_child(content)
	if register_tab(DEVELOPMENT_TAB_ID, "Rozwój", page):
		_development_panel.investment_requested.connect(_on_development_investment_requested)
		_development_panel.cancellation_requested.connect(_on_development_cancellation_requested)


func _on_development_investment_requested(region_id: String) -> void:
	investment_dialog_requested.emit(region_id, "", "")


func _on_development_cancellation_requested(order_id: String) -> void:
	cancellation_requested.emit(order_id)


func _exit_tree() -> void:
	if _development_panel != null and is_instance_valid(_development_panel):
		if _development_panel.investment_requested.is_connected(_on_development_investment_requested):
			_development_panel.investment_requested.disconnect(_on_development_investment_requested)
		if _development_panel.cancellation_requested.is_connected(_on_development_cancellation_requested):
			_development_panel.cancellation_requested.disconnect(_on_development_cancellation_requested)
	if _management_tabs == null or not is_instance_valid(_management_tabs):
		return
	for tab_page in _registered_tabs.values():
		if tab_page != null and is_instance_valid(tab_page) \
				and tab_page.get_parent() == _management_tabs:
			_management_tabs.remove_child(tab_page)
			tab_page.free()
	_registered_tabs.clear()


func register_tab(tab_id: StringName, title: String, page: Control) -> bool:
	if _management_tabs == null or String(tab_id).strip_edges().is_empty() \
			or title.strip_edges().is_empty() \
			or page == null or page.get_parent() != null or _registered_tabs.has(tab_id):
		return false
	page.name = "Development" if tab_id == DEVELOPMENT_TAB_ID else "ManagementTab_%s" % String(tab_id)
	_management_tabs.add_child(page)
	var tab_index := _management_tabs.get_tab_count() - 1
	_management_tabs.set_tab_title(tab_index, title)
	_registered_tabs[tab_id] = page
	return true


func configure(engine) -> void:
	_engine = engine
	_development_panel.configure(engine)
	_development_panel.set_region(_region_id, _region_name)
	_refresh_region_header()


func set_region(region_id: String, region_name: String, can_manage: bool, force_refresh := true) -> void:
	var changed := _region_id != region_id
	_region_id = region_id
	_region_name = region_name
	_can_manage = can_manage
	_region_label.text = region_name if not region_name.is_empty() else "Wybierz województwo"
	_region_label.tooltip_text = _region_label.text
	if changed or not can_manage:
		_development_panel.set_region(region_id, region_name)
	elif force_refresh:
		_development_panel.refresh()
	_refresh_region_header()
	if not can_manage and visible:
		close_panel()


func _refresh_region_header() -> void:
	if _region_summary == null:
		return
	_region_summary.text = ""
	if _engine == null or _region_id.is_empty():
		return
	var reader = _engine.get_reader()
	var summary: Array[String] = []
	var population = reader.get_region_population(_region_id)
	if population != null:
		summary.append("%s mieszkańców" % Formatter.format_population(int(population)))
	var infrastructure = reader.get_infrastructure_index(_region_id)
	if infrastructure != null:
		summary.append("Infrastruktura %d/100" % int(infrastructure))
	var state = reader.get_region_state(_region_id)
	if state != null:
		summary.append("Bonus zatrudnienia +%d pb" % int(state.employment_bonus_bps))
	_region_summary.text = " · ".join(summary)


func set_collapsed(collapsed: bool) -> void:
	if _collapsed == collapsed:
		return
	_collapsed = collapsed
	_management_tabs.visible = not collapsed
	_collapse_button.text = "Rozwiń" if collapsed else "Zwiń"
	_collapse_button.tooltip_text = "Rozwiń panel zarządzania regionem" if collapsed \
		else "Zwiń panel zarządzania regionem"
	collapse_changed.emit()


func is_collapsed() -> bool:
	return _collapsed


func open_for_region(region_id: String, region_name: String) -> bool:
	if not _can_manage or region_id.is_empty() or region_id != _region_id:
		return false
	if _collapsed:
		set_collapsed(false)
	_region_name = region_name
	_region_label.text = region_name
	_region_label.tooltip_text = region_name
	_development_panel.set_region(region_id, region_name)
	_refresh_region_header()
	show()
	return true


func close_form() -> bool:
	return _development_panel.close_form()


func is_form_open() -> bool:
	return _development_panel.is_form_open()


func close_panel() -> void:
	_development_panel.close_form()
	hide()
	close_requested.emit()


func get_development_panel() -> Control:
	return _development_panel


func get_region_id() -> String:
	return _region_id


func refresh_target() -> void:
	if _can_manage and not _region_id.is_empty():
		_refresh_region_header()
		_development_panel.refresh()
