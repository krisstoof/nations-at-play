extends Control
class_name InvestmentDialog

const InfrastructurePanel = preload("res://scripts/ui/infrastructure_panel.gd")
const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const GeographicNameResolver = preload("res://scripts/data/geographic_name_resolver.gd")

var _engine
var _catalog
var _region_id := ""
var _region_name := ""
var _ui_scale := 1.0
var _dialog_panel: PanelContainer
var _title: Label
var _region_caption: Label
var _budget_label: Label
var _close_button: Button
var _investment_panel: InfrastructurePanel
var _action_row: HBoxContainer
var _observed_viewport: Viewport


func _ready() -> void:
	name = "InvestmentDialog"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 70
	mouse_filter = Control.MOUSE_FILTER_STOP
	var backdrop := ColorRect.new()
	backdrop.name = "InvestmentDialogBackdrop"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.008, 0.016, 0.028, 0.78)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)
	_dialog_panel = PanelContainer.new()
	_dialog_panel.name = "InvestmentDialogPanel"
	_dialog_panel.custom_minimum_size = Vector2(620, 320)
	_dialog_panel.z_index = 1
	add_child(_dialog_panel)
	var margin := MarginContainer.new()
	margin.name = "DialogPadding"
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	_dialog_panel.add_child(margin)
	var content := VBoxContainer.new()
	content.name = "DialogContent"
	content.add_theme_constant_override("separation", 8)
	margin.add_child(content)
	var header := HBoxContainer.new()
	header.name = "DialogHeader"
	header.add_theme_constant_override("separation", 18)
	content.add_child(header)
	var identity := VBoxContainer.new()
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.add_theme_constant_override("separation", 2)
	_title = Label.new()
	_title.name = "DialogTitle"
	_title.text = "Inwestycje"
	_title.theme_type_variation = &"RegionName"
	_title.add_theme_font_size_override("font_size", 25)
	_title.clip_text = true
	identity.add_child(_title)
	_region_caption = Label.new()
	_region_caption.name = "DialogRegion"
	_region_caption.theme_type_variation = &"Secondary"
	_region_caption.text = "Wybierz rodzaj projektu i porównaj skalę."
	identity.add_child(_region_caption)
	header.add_child(identity)
	var funds := VBoxContainer.new()
	funds.alignment = BoxContainer.ALIGNMENT_CENTER
	_budget_label = Label.new()
	_budget_label.name = "AvailableInvestmentFunds"
	_budget_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_budget_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_budget_label.custom_minimum_size.x = 190
	_budget_label.text = "Dostępne środki\nBrak danych"
	funds.add_child(_budget_label)
	header.add_child(funds)
	_close_button = Button.new()
	_close_button.name = "CloseInvestmentDialogButton"
	_close_button.text = "×"
	_close_button.tooltip_text = "Wróć do mapy"
	_close_button.custom_minimum_size = Vector2(48, 48)
	_close_button.add_theme_font_size_override("font_size", 24)
	_close_button.pressed.connect(close_dialog)
	header.add_child(_close_button)
	content.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.name = "InvestmentDialogScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.mouse_force_pass_scroll_events = false
	content.add_child(scroll)
	_action_row = HBoxContainer.new()
	_action_row.name = "InvestmentDialogActions"
	_action_row.alignment = BoxContainer.ALIGNMENT_END
	_action_row.add_theme_constant_override("separation", 12)
	_action_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(HSeparator.new())
	content.add_child(_action_row)
	_investment_panel = InfrastructurePanel.new()
	_investment_panel.set_compact_mode(false)
	_investment_panel.set_action_container(_action_row)
	_investment_panel.name = "InvestmentForm"
	_investment_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_investment_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_investment_panel.close_requested.connect(close_dialog)
	scroll.add_child(_investment_panel)
	resized.connect(_on_resized)
	_observed_viewport = get_viewport()
	_observed_viewport.size_changed.connect(_on_viewport_size_changed)
	hide()
	call_deferred("layout_in_viewport", get_viewport_rect().size, _ui_scale)


func configure(engine, catalog) -> void:
	_disconnect_engine_signals()
	_engine = engine
	_catalog = catalog
	_investment_panel.configure(engine)
	_engine.investment_budget_changed.connect(_on_investment_budget_changed)
	_engine.economy_changed.connect(_on_economy_changed)
	_refresh_budget()


func _exit_tree() -> void:
	if resized.is_connected(_on_resized):
		resized.disconnect(_on_resized)
	if _observed_viewport != null and is_instance_valid(_observed_viewport) \
			and _observed_viewport.size_changed.is_connected(_on_viewport_size_changed):
		_observed_viewport.size_changed.disconnect(_on_viewport_size_changed)
	_observed_viewport = null
	if _close_button != null and is_instance_valid(_close_button) \
			and _close_button.pressed.is_connected(close_dialog):
		_close_button.pressed.disconnect(close_dialog)
	if _investment_panel != null and is_instance_valid(_investment_panel) \
			and _investment_panel.close_requested.is_connected(close_dialog):
		_investment_panel.close_requested.disconnect(close_dialog)
	_disconnect_engine_signals()


func _disconnect_engine_signals() -> void:
	if _engine == null or not is_instance_valid(_engine):
		return
	if _engine.investment_budget_changed.is_connected(_on_investment_budget_changed):
		_engine.investment_budget_changed.disconnect(_on_investment_budget_changed)
	if _engine.economy_changed.is_connected(_on_economy_changed):
		_engine.economy_changed.disconnect(_on_economy_changed)


func _on_investment_budget_changed(_country_id: String, _budget: int) -> void:
	_refresh_budget()


func _on_economy_changed(_country_id: String) -> void:
	_refresh_budget()


func open_for_region(region_id: String, region_name: String = "",
		preferred_type_id: String = "", preferred_scale_id: String = "") -> bool:
	if _engine == null or _catalog == null or region_id.is_empty():
		return false
	var region = _catalog.get_region(region_id)
	if region == null:
		return false
	_region_id = region_id
	_region_name = GeographicNameResolver.region_name(region) if region_name.is_empty() else region_name
	_title.text = "Inwestycje · %s" % _region_name
	_region_caption.text = "Wybierz rodzaj projektu, potem skalę. Zatwierdzenie ponownie sprawdza warunki."
	_investment_panel.set_region(_region_id, _region_name)
	_investment_panel.set_project_choice(preferred_type_id, preferred_scale_id)
	show()
	move_to_front()
	layout_in_viewport(get_viewport_rect().size, _ui_scale)
	_investment_panel.open_form()
	_investment_panel.refresh()
	_refresh_budget()
	if not _engine.get_reader().get_active_investment(_region_id).is_empty():
		_region_caption.text = "Aktywne zlecenie · postęp, efekt i anulowanie po potwierdzeniu."
	else:
		call_deferred("_focus_first_type")
	return true


func close_dialog() -> void:
	if not visible:
		return
	_investment_panel.close_form()
	hide()


func get_region_id() -> String:
	return _region_id


func get_investment_panel() -> InfrastructurePanel:
	return _investment_panel


func get_dialog_rect() -> Rect2:
	return _dialog_panel.get_global_rect() if _dialog_panel != null else Rect2()


func layout_in_viewport(viewport_size: Vector2, scale_factor: float = 1.0) -> void:
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0 or _dialog_panel == null:
		return
	_ui_scale = clampf(scale_factor, 0.8, 1.2)
	var logical_size := viewport_size / _ui_scale
	var dialog_size := Vector2(
		minf(1080.0, maxf(560.0, logical_size.x - 56.0)),
		minf(740.0, maxf(320.0, logical_size.y - 32.0)))
	_dialog_panel.size = dialog_size
	var resolved_size := _dialog_panel.size
	var effective_scale := minf(_ui_scale, minf(viewport_size.x / resolved_size.x,
		viewport_size.y / resolved_size.y))
	_dialog_panel.scale = Vector2.ONE * effective_scale
	_dialog_panel.pivot_offset = resolved_size * 0.5
	_dialog_panel.position = (viewport_size - resolved_size) * 0.5


func _refresh_budget() -> void:
	if _engine == null or _budget_label == null:
		return
	var country_id: String = _engine.get_country_id()
	var budget = _engine.get_reader().get_investment_budget(country_id)
	_budget_label.text = "Dostępne środki\n%s zł" % (
		Formatter.format_population(int(budget)) if budget is int else "Brak danych")


func _on_resized() -> void:
	layout_in_viewport(size, _ui_scale)


func _on_viewport_size_changed() -> void:
	layout_in_viewport(get_viewport_rect().size, _ui_scale)


func _focus_first_type() -> void:
	if visible and _investment_panel._type_buttons.size() == 3:
		_investment_panel._type_buttons[_investment_panel._selected_type].grab_focus()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE:
		close_dialog()
		get_viewport().set_input_as_handled()
