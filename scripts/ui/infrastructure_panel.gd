extends VBoxContainer

signal cancellation_requested(order_id: String)
signal investment_requested(region_id: String)
signal close_requested
signal quote_changed(snapshot: Dictionary)

const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const TYPE_IDS := ["TRANSPORT", "ECONOMIC_SITE", "HOUSING"]
const TYPE_NAMES := ["Transport", "Tereny inwestycyjne", "Mieszkalnictwo"]
const TYPE_TOOLTIPS := [
	"Transport: +2 / +5 / +10 pkt infrastruktury",
	"Tereny inwestycyjne: +25 / +50 / +100 pb modelowego potencjału pracy",
	"Mieszkalnictwo: +500 / +2 000 / +5 000 miejsc dla mieszkańców",
]
const SCALE_IDS := ["SMALL", "MEDIUM", "LARGE"]
const SCALE_NAMES := ["Mała", "Średnia", "Duża"]
const QUOTE_ACCENT := Color(0.94, 0.75, 0.38)
const QUOTE_WARNING := Color(1.0, 0.68, 0.38)

var _engine
var _region_id := ""
var _region_name := ""
var _form_open := false
var _compact_mode := false
var _had_active_order := false
var _refresh_queued := false
var _refresh_count := 0
var _selected_type := 0
var _selected_scale := 0
var _heading: Label
var _index: Label
var _level: ProgressBar
var _open: Button
var _launcher_preview: Label
var _launcher_progress: ProgressBar
var _form: Container
var _type_group: ButtonGroup
var _type_buttons: Array[Button] = []
var _scale_group: ButtonGroup
var _scale_buttons: Array[Button] = []
var _scale_details: Array[Label] = []
var _action_container: Container
var _quote: RichTextLabel
var _details_toggle: Button
var _details_text: Label
var _details_expanded := false
var _current_quote_snapshot: Dictionary = {}
var _confirm: Button
var _cancel_form: Button
var _progress: Label
var _progress_bar: ProgressBar
var _cancel_order: Button
var _active_investments: HFlowContainer
var _active_card: PanelContainer
var _active_title: Label


func _ready() -> void:
	_connect_engine_signals()
	if _compact_mode:
		_build_launcher()
	else:
		_build_dialog_form()
	refresh()


func _enter_tree() -> void:
	_connect_engine_signals()
	_restore_button_groups()


func _exit_tree() -> void:
	if _open != null and is_instance_valid(_open) \
			and _open.pressed.is_connected(_request_investment):
		_open.pressed.disconnect(_request_investment)
	if _cancel_order != null and is_instance_valid(_cancel_order) \
			and _cancel_order.pressed.is_connected(_request_cancellation):
		_cancel_order.pressed.disconnect(_request_cancellation)
	if _confirm != null and is_instance_valid(_confirm) \
			and _confirm.pressed.is_connected(_submit):
		_confirm.pressed.disconnect(_submit)
	if _cancel_form != null and is_instance_valid(_cancel_form) \
			and _cancel_form.pressed.is_connected(_close_form_requested):
		_cancel_form.pressed.disconnect(_close_form_requested)
	for index in _type_buttons.size():
		var type_callback := _on_project_type_pressed.bind(index)
		if _type_buttons[index].pressed.is_connected(type_callback):
			_type_buttons[index].pressed.disconnect(type_callback)
	for index in _scale_buttons.size():
		var scale_callback := _on_scale_button_pressed.bind(index)
		if _scale_buttons[index].pressed.is_connected(scale_callback):
			_scale_buttons[index].pressed.disconnect(scale_callback)
		if _scale_buttons[index].button_group == _scale_group:
			_scale_buttons[index].button_group = null
	for button: Button in _type_buttons:
		if is_instance_valid(button) and button.button_group == _type_group:
			button.button_group = null
	_disconnect_engine_signals()


func _restore_button_groups() -> void:
	for button: Button in _type_buttons:
		if is_instance_valid(button) and _type_group != null:
			button.button_group = _type_group
	for button: Button in _scale_buttons:
		if is_instance_valid(button) and _scale_group != null:
			button.button_group = _scale_group


func _build_launcher() -> void:
	_open = Button.new()
	_open.name = "OpenInvestmentDialogButton"
	_open.text = "Inwestycje"
	_open.tooltip_text = "Inwestycje"
	_open.icon = preload("res://assets/ui/investment.svg")
	_open.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_open.custom_minimum_size = Vector2(240, 48)
	_open.size_flags_horizontal = Control.SIZE_FILL
	_open.add_theme_font_size_override("font_size", 16)
	_open.pressed.connect(_request_investment)
	add_child(_open)
	_launcher_preview = Label.new()
	_launcher_preview.name = "ActiveInvestmentPreview"
	_launcher_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_launcher_preview.add_theme_font_size_override("font_size", 10)
	_launcher_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_launcher_preview)
	_launcher_progress = ProgressBar.new()
	_launcher_progress.name = "ActiveInvestmentProgressPreview"
	_launcher_progress.custom_minimum_size.y = 8
	_launcher_progress.show_percentage = true
	_launcher_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_launcher_progress)


func _build_dialog_form() -> void:
	_heading = Label.new()
	_index = Label.new()
	_level = ProgressBar.new()
	_progress = Label.new()
	_progress_bar = ProgressBar.new()
	_cancel_order = Button.new()
	_quote = RichTextLabel.new()
	_confirm = Button.new()
	_type_group = ButtonGroup.new()
	_scale_group = ButtonGroup.new()
	_heading.name = "InvestmentFormHeading"
	_heading.text = "Wybór projektu"
	_heading.theme_type_variation = &"Heading"
	add_child(_heading)
	_index.name = "InfrastructureIndex"
	_index.add_theme_font_size_override("font_size", 13)
	add_child(_index)
	_level.max_value = 100
	_level.show_percentage = false
	_level.custom_minimum_size.y = 8
	add_child(_level)
	_progress.name = "ActiveInvestmentDetails"
	_progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_progress.add_theme_font_size_override("font_size", 14)
	add_child(_progress)
	_progress_bar.name = "ActiveInvestmentProgress"
	_progress_bar.custom_minimum_size.y = 16
	_progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_progress_bar.show_percentage = true
	add_child(_progress_bar)
	_cancel_order.name = "CancelInvestmentButton"
	_cancel_order.text = "Anuluj inwestycję"
	_cancel_order.tooltip_text = "Anuluj aktywne zlecenie po potwierdzeniu"
	_cancel_order.custom_minimum_size = Vector2(180, 40)
	_cancel_order.pressed.connect(_request_cancellation)
	add_child(_cancel_order)
	_form = VBoxContainer.new()
	_form.name = "InvestmentForm"
	_form.add_theme_constant_override("separation", 8)
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_form.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	add_child(_form)
	_type_group.allow_unpress = false
	_scale_group.allow_unpress = false
	var type_heading := Label.new()
	type_heading.text = "1 · Wybierz rodzaj projektu"
	type_heading.theme_type_variation = &"Heading"
	type_heading.add_theme_font_size_override("font_size", 17)
	_form.add_child(type_heading)
	var type_row := HFlowContainer.new()
	type_row.name = "ProjectTypeTiles"
	type_row.add_theme_constant_override("h_separation", 12)
	type_row.add_theme_constant_override("v_separation", 12)
	type_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for index in TYPE_NAMES.size():
		var type_button := Button.new()
		type_button.name = ["TransportInvestmentTile", "EconomicSiteInvestmentTile",
			"HousingInvestmentTile"][index]
		type_button.text = _type_tile_text(index)
		type_button.tooltip_text = TYPE_TOOLTIPS[index]
		type_button.toggle_mode = true
		type_button.button_group = _type_group
		type_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		type_button.custom_minimum_size = Vector2(180, 96)
		type_button.add_theme_font_size_override("font_size", 15)
		type_button.pressed.connect(_on_project_type_pressed.bind(index))
		_type_buttons.append(type_button)
		type_row.add_child(type_button)
	_type_buttons[_selected_type].button_pressed = true
	_form.add_child(type_row)
	var scale_heading := Label.new()
	scale_heading.text = "2 · Wybierz skalę i porównaj wycenę"
	scale_heading.theme_type_variation = &"Heading"
	scale_heading.add_theme_font_size_override("font_size", 17)
	_form.add_child(scale_heading)
	var scale_row := HFlowContainer.new()
	scale_row.name = "ScaleButtons"
	scale_row.add_theme_constant_override("h_separation", 12)
	scale_row.add_theme_constant_override("v_separation", 12)
	scale_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for index in SCALE_NAMES.size():
		var card := PanelContainer.new()
		card.name = ["SmallScaleCard", "MediumScaleCard", "LargeScaleCard"][index]
		card.custom_minimum_size = Vector2(170, 96)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var card_content := VBoxContainer.new()
		card_content.add_theme_constant_override("separation", 6)
		card.add_child(card_content)
		var scale_button := Button.new()
		scale_button.name = ["SmallScaleButton", "MediumScaleButton", "LargeScaleButton"][index]
		scale_button.text = SCALE_NAMES[index]
		scale_button.tooltip_text = SCALE_NAMES[index]
		scale_button.toggle_mode = true
		scale_button.button_group = _scale_group
		scale_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scale_button.custom_minimum_size.y = 36
		scale_button.add_theme_font_size_override("font_size", 15)
		scale_button.pressed.connect(_on_scale_button_pressed.bind(index))
		_scale_buttons.append(scale_button)
		card_content.add_child(scale_button)
		var detail := Label.new()
		detail.name = "ScaleQuoteDetails"
		detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		detail.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail.clip_text = false
		detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		detail.custom_minimum_size.x = 0
		detail.custom_minimum_size.y = 52
		detail.add_theme_font_size_override("font_size", 12)
		detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_scale_details.append(detail)
		card_content.add_child(detail)
		scale_row.add_child(card)
	_scale_buttons[_selected_scale].button_pressed = true
	_form.add_child(scale_row)
	_quote.name = "InvestmentQuote"
	_quote.fit_content = true
	_quote.scroll_active = false
	_quote.selection_enabled = false
	_quote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quote.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quote.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_quote.add_theme_font_size_override("normal_font_size", 14)
	_form.add_child(_quote)
	_details_toggle = Button.new()
	_details_toggle.name = "InvestmentQuoteDetailsToggle"
	_details_toggle.text = "Pokaż szczegóły decyzji"
	_details_toggle.toggle_mode = true
	_details_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_details_toggle.custom_minimum_size.y = 38
	_details_toggle.pressed.connect(_on_details_toggled)
	_details_text = Label.new()
	_details_text.name = "InvestmentQuoteDetails"
	_details_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_details_text.add_theme_font_size_override("font_size", 13)
	_details_text.visible = false
	_form.add_child(_details_text)
	_confirm.name = "ConfirmInvestmentButton"
	_confirm.text = "Rozpocznij inwestycję"
	_confirm.custom_minimum_size = Vector2(236, 48)
	_confirm.add_theme_font_size_override("font_size", 16)
	_confirm.pressed.connect(_submit)
	_cancel_form = Button.new()
	_cancel_form.name = "CancelInvestmentFormButton"
	_cancel_form.text = "Wróć"
	_cancel_form.custom_minimum_size = Vector2(112, 48)
	_cancel_form.pressed.connect(_close_form_requested)
	if _action_container == null:
		var action_row := HBoxContainer.new()
		action_row.name = "InvestmentActions"
		action_row.alignment = BoxContainer.ALIGNMENT_END
		action_row.add_theme_constant_override("separation", 12)
		_form.add_child(action_row)
		_action_container = action_row
	_action_container.add_child(_details_toggle)
	_action_container.add_child(_cancel_form)
	_action_container.add_child(_confirm)


func _type_tile_text(index: int) -> String:
	return [
		"↔  Transport\nDrogi i dostępność\nInfrastruktura\n+2 / +5 / +10 pkt",
		"▦  Tereny inwestycyjne\nModelowy potencjał pracy\nBonus zatrudnienia\n+25 / +50 / +100 pb",
		"⌂  Mieszkalnictwo\nMiejsca dla mieszkańców\nPojemność\n+500 / +2 000\n/ +5 000 osób",
	][index]


func set_action_container(container: Container) -> void:
	_action_container = container


func set_project_choice(type_id: String = "", scale_id: String = "") -> void:
	var type_index: int = TYPE_IDS.find(type_id) if not type_id.is_empty() else 0
	var scale_index: int = SCALE_IDS.find(scale_id) if not scale_id.is_empty() else 0
	if type_index >= 0:
		_selected_type = type_index
	if scale_index >= 0:
		_selected_scale = scale_index
	for index in _type_buttons.size():
		_type_buttons[index].button_pressed = index == _selected_type
	for index in _scale_buttons.size():
		_scale_buttons[index].button_pressed = index == _selected_scale
	refresh()


func get_selected_project_type_id() -> String:
	if _selected_type < 0 or _selected_type >= TYPE_IDS.size():
		return ""
	return TYPE_IDS[_selected_type]


func get_selected_scale_id() -> String:
	if _selected_scale < 0 or _selected_scale >= SCALE_IDS.size():
		return ""
	return SCALE_IDS[_selected_scale]


func set_compact_mode(compact: bool) -> void:
	_compact_mode = compact


func configure(engine) -> void:
	_disconnect_engine_signals()
	_engine = engine
	_connect_engine_signals()


func _connect_engine_signals() -> void:
	if _engine == null or not is_instance_valid(_engine):
		return
	if not _engine.investment_progressed.is_connected(_on_investment_changed):
		_engine.investment_progressed.connect(_on_investment_changed)
	if not _engine.investment_started.is_connected(_on_investment_changed):
		_engine.investment_started.connect(_on_investment_changed)
	if not _engine.investment_completed.is_connected(_on_investment_changed):
		_engine.investment_completed.connect(_on_investment_changed)
	if not _engine.investment_cancelled.is_connected(_on_investment_cancelled):
		_engine.investment_cancelled.connect(_on_investment_cancelled)
	if not _engine.investment_budget_changed.is_connected(_on_investment_budget_changed):
		_engine.investment_budget_changed.connect(_on_investment_budget_changed)
	if not _engine.date_changed.is_connected(_on_investment_date_changed):
		_engine.date_changed.connect(_on_investment_date_changed)


func _disconnect_engine_signals() -> void:
	if _engine == null or not is_instance_valid(_engine):
		return
	if _engine.investment_progressed.is_connected(_on_investment_changed):
		_engine.investment_progressed.disconnect(_on_investment_changed)
	if _engine.investment_started.is_connected(_on_investment_changed):
		_engine.investment_started.disconnect(_on_investment_changed)
	if _engine.investment_completed.is_connected(_on_investment_changed):
		_engine.investment_completed.disconnect(_on_investment_changed)
	if _engine.investment_cancelled.is_connected(_on_investment_cancelled):
		_engine.investment_cancelled.disconnect(_on_investment_cancelled)
	if _engine.investment_budget_changed.is_connected(_on_investment_budget_changed):
		_engine.investment_budget_changed.disconnect(_on_investment_budget_changed)
	if _engine.date_changed.is_connected(_on_investment_date_changed):
		_engine.date_changed.disconnect(_on_investment_date_changed)


func _on_investment_cancelled(order: Dictionary, _report: Dictionary) -> void:
	_on_investment_changed(order)


func _on_investment_budget_changed(_country_id: String, _budget: int) -> void:
	if _form_open and is_visible_in_tree():
		_queue_refresh()


func _on_investment_date_changed(_date: String) -> void:
	if _form_open and is_visible_in_tree():
		_queue_refresh()


func _request_investment() -> void:
	investment_requested.emit(_region_id)


func _on_investment_changed(order: Dictionary) -> void:
	if order.region_id == _region_id and is_visible_in_tree():
		_queue_refresh()


func _queue_refresh() -> void:
	if _refresh_queued or not is_inside_tree():
		return
	_refresh_queued = true
	call_deferred("_flush_queued_refresh")


func _flush_queued_refresh() -> void:
	_refresh_queued = false
	if is_inside_tree() and is_visible_in_tree():
		refresh()



func set_region(id: String, region_name: String, force_refresh := true) -> void:
	var changed := id != _region_id or region_name != _region_name
	if changed:
		_collapse_details()
	if id != _region_id:
		_form_open = false
		_had_active_order = false
	_region_id = id
	_region_name = region_name
	if force_refresh or changed:
		refresh()


func is_form_open() -> bool:
	return _form_open and _form != null and _form.visible and is_visible_in_tree()


func open_form() -> bool:
	if _engine == null or _region_id.is_empty() or not is_visible_in_tree():
		return false
	_collapse_details()
	var reader = _engine.get_reader()
	if not reader.get_active_investment(_region_id).is_empty():
		_form_open = false
		refresh()
		return false
	_form_open = true
	refresh()
	return _form.visible


func close_form() -> bool:
	var was_open := _form_open
	_form_open = false
	_collapse_details()
	if was_open:
		refresh()
	return was_open


func _collapse_details() -> void:
	_set_details_expanded(false)


func _set_details_expanded(expanded: bool) -> void:
	_details_expanded = expanded
	if _details_toggle != null:
		_details_toggle.set_pressed_no_signal(expanded)
		_details_toggle.text = "Ukryj szczegóły decyzji" if expanded \
			else "Pokaż szczegóły decyzji"
	if _details_text != null:
		_details_text.visible = expanded and _form_open


func get_quote_summary_text() -> String:
	return _quote.get_parsed_text() if _quote != null else ""


func get_current_quote_snapshot() -> Dictionary:
	return _current_quote_snapshot.duplicate(true)


func _append_quote_line(text: String, font_size: int, color: Color, bold: bool) -> void:
	if _quote == null:
		return
	_quote.push_font_size(font_size)
	_quote.push_color(color)
	if bold:
		_quote.push_bold()
	_quote.add_text(text)
	if bold:
		_quote.pop()
	_quote.pop()
	_quote.pop()
	_quote.newline()


static func format_money_delta(value: Variant) -> String:
	if not value is int:
		return "Brak danych"
	var formatted := Formatter.format_population(value)
	if value > 0:
		formatted = "+" + formatted
	return formatted + " zł"


static func format_daily_delta(value: Variant) -> String:
	if not value is int:
		return "Brak danych"
	return format_money_delta(value) + "/d"


func _command() -> Dictionary:
	return {"type": "start_infrastructure_investment", "region_id": _region_id,
		"investment_type_id": TYPE_IDS[_selected_type],
		"scale": SCALE_IDS[_selected_scale]}


func _on_project_type_pressed(index: int) -> void:
	if index < 0 or index >= TYPE_IDS.size():
		return
	_selected_type = index
	for type_index in _type_buttons.size():
		_type_buttons[type_index].button_pressed = type_index == index
	refresh()


func _on_scale_button_pressed(index: int) -> void:
	if index < 0 or index >= SCALE_IDS.size():
		return
	_selected_scale = index
	_scale_buttons[index].button_pressed = true
	refresh()


func _on_details_toggled() -> void:
	_set_details_expanded(_details_toggle.button_pressed and _form_open)
	if _details_expanded:
		var quote_scroll := get_parent() as ScrollContainer
		if quote_scroll != null:
			quote_scroll.ensure_control_visible(_details_text)
		var quote: Dictionary = _engine.quote_infrastructure_investment(_command()) \
			if _engine != null else {}
		_refresh_details(quote)


func _refresh_details(quote: Dictionary) -> void:
	if not _details_expanded or _details_text == null:
		return
	var lines: Array[String] = [
		"Zatwierdzenie: wymaga kliknięcia „Rozpocznij inwestycję”.",
		"Warunkowo po ukończeniu · wpływ na region: %s." % _quote_effect_text(quote),
		"Grupy społeczne: wycena nie udostępnia osobnego rozbicia.",
		"Prognoza budżetu (na dzień): produkcja %s · podatki %s · wpływ do puli %s · utrzymanie %s · zmiana netto %s." % [
			format_daily_delta(quote.get("production_delta_pln")),
			format_daily_delta(quote.get("tax_delta_pln")),
			format_daily_delta(quote.get("investment_delta_pln")),
			format_daily_delta(quote.get("daily_maintenance_delta_pln")),
			format_daily_delta(quote.get("daily_available_funds_delta_pln"))],
		"Budżet po zleceniu: %s zł z %s zł dostępnych." % [
			Formatter.format_population(int(quote.get("balance_after_pln", 0))) \
				if quote.get("balance_after_pln") is int else "Brak danych",
			Formatter.format_population(int(quote.get("budget_pln", 0))) \
				if quote.get("budget_pln") is int else "Brak danych"],
	]
	if quote.get("economy_forecast_available", false):
		lines.append("Założenia i źródło: dzienna prognoza modelu gospodarczego scenariusza przy stałej populacji i pozostałych warunkach gospodarczych.")
	else:
		lines.append("Założenia i źródło: brak prognozy produkcji i podatków, ponieważ populacja lub dane gospodarcze są nieznane.")
	if quote.has("employment_bonus_bps"):
		lines.append(_quote_employment_limit_text(quote))
		if bool(quote.get("workforce_limited", false)):
			lines.append("Ograniczenie: dostępna siła robocza zmniejsza prognozowany wzrost zatrudnienia.")
	var report: Dictionary = _engine.get_reader().get_latest_investment_completion_report(_region_id) \
		if _engine != null else {}
	if report.is_empty():
		lines.append("Historia regionu: brak zakończonej inwestycji do porównania.")
	else:
		var report_type: String = {"TRANSPORT": "Transport", "ECONOMIC_SITE": "Teren inwestycyjny",
			"HOUSING": "Mieszkalnictwo"}.get(str(report.get("investment_type_id", "")), "Inwestycja")
		lines.append("Ostatni raport regionu: %s · %s · koszt %s zł." % [
			Formatter.format_date(str(report.get("completion_date", ""))), report_type,
			Formatter.format_population(int(report.get("cost_pln", 0)))])
	_details_text.text = "\n".join(lines)


static func _net_change_warning(value: Variant) -> String:
	return "\nUwaga: prognozowana zmiana netto jest ujemna." \
		if value is int and value < 0 else ""


func _submit() -> void:
	if _engine != null:
		var result: Dictionary = _engine.execute_command(_command())
		if result.success:
			_form_open = false
			_collapse_details()
		else:
			_append_quote_line("Nie zlecono: " + _reason(str(result.get("reason", ""))),
				14, QUOTE_WARNING, true)
	refresh()


func _close_form_requested() -> void:
	close_form()
	close_requested.emit()


func _refresh_launcher(reader, value: Variant) -> void:
	_open.show()
	_open.text = "Inwestycje"
	_open.disabled = reader == null or value == null or _region_id.is_empty()
	var order: Dictionary = reader.get_active_investment(_region_id) if reader != null else {}
	_launcher_preview.visible = not order.is_empty()
	_launcher_progress.visible = not order.is_empty()
	if order.is_empty():
		_open.tooltip_text = "Otwórz wybór inwestycji"
		return
	var type_id := str(order.get("investment_type_id", "TRANSPORT"))
	var type_name: String = TYPE_NAMES[TYPE_IDS.find(type_id)] if TYPE_IDS.has(type_id) else "Inwestycja"
	var completed := int(order.get("completed_days", 0))
	var duration := int(order.get("duration_days", 0))
	var remaining := maxi(0, duration - completed)
	var deadline := Formatter.format_date(str(order.get("end_date", "")))
	_launcher_preview.text = "%s · %d/%d dni · pozostało %d · koniec %s" % [
		type_name, completed, duration, remaining, deadline]
	_launcher_progress.max_value = maxi(1, duration)
	_launcher_progress.value = completed
	_open.tooltip_text = "%s\n%s\nEfekt po ukończeniu: %s" % [
		_launcher_preview.text, _scale_name_for_order(order), _order_effect_text(order, int(value))]


func _scale_name_for_order(order: Dictionary) -> String:
	return str({"SMALL": "Mała skala", "MEDIUM": "Średnia skala", "LARGE": "Duża skala"}.get(
		str(order.get("investment_scale", "SMALL")), "Mała skala"))


func _refresh_scale_quotes() -> void:
	if _engine == null or _scale_buttons.is_empty():
		return
	for index in _scale_buttons.size():
		var command := _command()
		command["scale"] = SCALE_IDS[index]
		var quote: Dictionary = _engine.quote_infrastructure_investment(command)
		var summary: String = ""
		if quote.has("cost_pln"):
			summary = "%s zł · %d dni\nKoniec %s\n%s" % [
				Formatter.format_population(int(quote.cost_pln)), int(quote.duration_days),
				Formatter.format_date(str(quote.get("end_date", ""))),
				_scale_effect_for_type(_selected_type, quote)]
		else:
			summary = "Brak wyceny\nEfekt: brak danych"
		if not bool(quote.get("available", false)):
			summary += "\nNiedostępna · " + _reason(str(quote.get("reason", "")))
		_scale_details[index].text = summary
		_scale_buttons[index].tooltip_text = summary.replace("\n", " · ")


func _request_cancellation() -> void:
	if _engine == null or _region_id.is_empty():
		return
	var order: Dictionary = _engine.get_reader().get_active_investment(_region_id)
	if not order.is_empty():
		cancellation_requested.emit(str(order.get("order_id", "")))


func refresh() -> void:
	if not is_node_ready():
		return
	_refresh_count += 1
	var reader = _engine.get_reader() if _engine != null else null
	var value = reader.get_infrastructure_index(_region_id) if reader != null else null
	visible = value != null
	if value == null:
		_set_current_quote_snapshot({})
		_collapse_details()
		if _cancel_order != null:
			_cancel_order.hide()
		if _active_investments != null:
			_active_investments.hide()
		if _heading != null:
			_heading.hide()
		if _quote != null:
			_quote.hide()
		if _open != null:
			_open.hide()
		if _launcher_preview != null:
			_launcher_preview.hide()
		if _launcher_progress != null:
			_launcher_progress.hide()
		if _progress != null:
			_progress.hide()
		if _progress_bar != null:
			_progress_bar.hide()
		if _confirm != null:
			_confirm.hide()
		if _cancel_form != null:
			_cancel_form.hide()
		if _details_toggle != null:
			_details_toggle.hide()
		if _details_text != null:
			_details_text.hide()
		return
	if _compact_mode:
		_set_current_quote_snapshot({})
		_refresh_launcher(reader, value)
		return
	_index.text = "%d / 100" % value
	_level.value = value
	var order: Dictionary = reader.get_active_investment(_region_id)
	if order.is_empty():
		if _had_active_order and is_visible_in_tree():
			_form_open = true
		_had_active_order = false
	else:
		_form_open = false
		_collapse_details()
		_had_active_order = true
	_heading.visible = order.is_empty() and _form_open
	_index.visible = true
	_level.visible = true
	if _open != null:
		_open.hide()
	_form.visible = order.is_empty() and _form_open
	_progress.visible = not order.is_empty()
	_progress_bar.visible = not order.is_empty()
	_cancel_order.visible = not order.is_empty()
	_quote.visible = order.is_empty() and _form_open
	_details_toggle.visible = order.is_empty() and _form_open
	_details_text.visible = order.is_empty() and _form_open and _details_expanded
	_confirm.visible = order.is_empty() and _form_open
	_cancel_form.visible = _form_open or not order.is_empty()
	_cancel_form.text = "Wróć" if order.is_empty() else "Zamknij"
	if not order.is_empty():
		_set_current_quote_snapshot({})
		var active_type_id: String = str(order.get("investment_type_id", "TRANSPORT"))
		var active_type_name: String = TYPE_NAMES[TYPE_IDS.find(active_type_id)] \
			if TYPE_IDS.has(active_type_id) else "Inwestycja"
		var scale_name: String = {"SMALL": "Mała", "MEDIUM": "Średnia", "LARGE": "Duża"}.get(
			str(order.get("investment_scale", "SMALL")), "Mała")
		_progress.text = "%s\nSkala: %s\nKoszt poniesiony: %s zł\nPostęp: %d/%d dni · pozostało %d\nPlanowane zakończenie: %s\nEfekt po ukończeniu: %s" % [
			active_type_name, scale_name, Formatter.format_population(int(order.get("cost_pln", 0))),
			int(order.get("completed_days", 0)), int(order.get("duration_days", 0)),
			maxi(0, int(order.get("duration_days", 0)) - int(order.get("completed_days", 0))),
			Formatter.format_date(str(order.get("end_date", ""))), _order_effect_text(order, value)]
		_progress_bar.max_value = order.duration_days
		_progress_bar.value = order.completed_days
	elif _form_open:
		_refresh_scale_quotes()
		var quote: Dictionary = _engine.quote_infrastructure_investment(_command())
		_set_current_quote_snapshot({
			"region_id": _region_id,
			"region_name": _region_name,
			"project_type_id": TYPE_IDS[_selected_type],
			"project_type_name": TYPE_NAMES[_selected_type],
			"scale_id": SCALE_IDS[_selected_scale],
			"scale_name": SCALE_NAMES[_selected_scale],
			"quote": quote.duplicate(true),
			"effect_text": _quote_effect_text(quote),
			"reason_text": _reason(str(quote.get("reason", ""))) if not quote.get("available", false) else "",
		})
		_confirm.disabled = not quote.available
		if quote.has("cost_pln"):
			var scale_name: String = {"SMALL": "Mała", "MEDIUM": "Średnia", "LARGE": "Duża"}[SCALE_IDS[_selected_scale]]
			var type_name: String = TYPE_NAMES[_selected_type]
			var effect_text: String = _quote_effect_text(quote)
			var recurring_cost: String = format_daily_delta(quote.get("daily_maintenance_delta_pln"))
			var net_change: String = format_daily_delta(quote.get("daily_available_funds_delta_pln"))
			var net_warning := _net_change_warning(quote.get("daily_available_funds_delta_pln"))
			_quote.clear()
			_append_quote_line("Koszt jednorazowy: %s zł" % \
				Formatter.format_population(int(quote.cost_pln)), 17, QUOTE_ACCENT, true)
			_append_quote_line("Termin: %s (%d dni)" % [
				Formatter.format_date(str(quote.end_date)), int(quote.duration_days)],
				14, Color.WHITE, true)
			_append_quote_line("Efekt po ukończeniu · %s · %s: %s" % [
				type_name, scale_name, effect_text], 15, QUOTE_ACCENT, true)
			_append_quote_line("Koszt stały: %s" % recurring_cost, 14, Color.WHITE, true)
			if TYPE_IDS[_selected_type] == "ECONOMIC_SITE":
				_append_quote_line(_quote_employment_delta_text(quote), 13, Color.WHITE, false)
				var workforce_warning := _quote_workforce_warning(quote)
				if not workforce_warning.is_empty():
					_append_quote_line(workforce_warning, 13, QUOTE_WARNING, true)
			if not quote.available:
				_append_quote_line("Niedostępna: " + _reason(str(quote.reason)),
					13, QUOTE_WARNING, true)
			else:
				_append_quote_line("Wymaga Twojego zatwierdzenia.", 13, Color.WHITE, false)
			if not net_warning.is_empty():
				_append_quote_line(net_warning.trim_prefix("\n"), 13, QUOTE_WARNING, true)
			_quote.tooltip_text = "Dostępne środki: %s zł · środki po zleceniu: %s zł" % [
				Formatter.format_population(int(quote.budget_pln)),
				Formatter.format_population(int(quote.balance_after_pln))]
			if quote.get("economy_forecast_available", quote.has("production_delta_pln")):
				_quote.tooltip_text += "\nPrognoza netto: %s." % net_change
			else:
				_quote.tooltip_text += "\nZmiana netto: brak danych."
		else:
			_heading.text = "Wycena niedostępna"
			_quote.clear()
			_append_quote_line("%s · Niedostępna: %s" % [
				_region_name, _reason(str(quote.get("reason", "")))], 14, QUOTE_WARNING, true)
		if _details_expanded:
			_refresh_details(quote)
	else:
		_set_current_quote_snapshot({})


func _set_current_quote_snapshot(snapshot: Dictionary) -> void:
	if _current_quote_snapshot == snapshot:
		return
	_current_quote_snapshot = snapshot.duplicate(true)
	quote_changed.emit(_current_quote_snapshot.duplicate(true))


func _reason(code: String) -> String:
	return {"insufficient_funds": "brak środków na wybraną skalę",
		"investment_in_progress": "w regionie trwa już inwestycja",
		"infrastructure_maximum": "region osiągnął limit infrastruktury",
		"effect_exceeds_maximum": "wybrana skala przekroczyłaby limit infrastruktury",
		"employment_bonus_maximum": "region osiągnął limit bonusu zatrudnienia",
		"housing_capacity_unknown": "brak danych o pojemności mieszkaniowej",
		"housing_capacity_overflow": "przekroczony zakres pojemności mieszkaniowej",
		"not_controlled": "państwo nie kontroluje regionu",
		"date_out_of_range": "termin zakończenia poza zakresem scenariusza"}.get(code, "nieprawidłowe dane")


func _quote_effect_text(quote: Dictionary) -> String:
	return _quote_effect_for_type(_selected_type, quote)


func _scale_effect_for_type(type_index: int, quote: Dictionary) -> String:
	match type_index:
		0:
			return "Infrastruktura +%d pkt" % int(quote.infrastructure_gain) \
				if quote.get("infrastructure_gain") is int else "Efekt: brak danych"
		1:
			return "Potencjał +%d pb" % int(quote.employment_bonus_bps) \
				if quote.get("employment_bonus_bps") is int else "Efekt: brak danych"
		2:
			return "Miejsca +%s osób" % Formatter.format_population(int(quote.housing_capacity_people)) \
				if quote.get("housing_capacity_people") is int else "Efekt: brak danych"
	return "Efekt: brak danych"


func _quote_employment_limit_text(quote: Dictionary) -> String:
	var current: Variant = quote.get("current_employed_people")
	var predicted: Variant = quote.get("predicted_employed_people")
	var workforce: Variant = quote.get("available_workforce_people")
	if not current is int or not predicted is int:
		return "Pracujący modelowo: brak danych · limit siły roboczej: brak danych"
	var workforce_text := Formatter.format_population(workforce) + " osób" \
		if workforce is int else "brak danych"
	return "Pracujący modelowo %s → %s osób · dostępna siła robocza %s" % [
		Formatter.format_population(current), Formatter.format_population(predicted), workforce_text]


func _quote_employment_delta_text(quote: Dictionary) -> String:
	var delta: Variant = quote.get("employment_delta_people")
	if not delta is int:
		return "Prognoza dodatkowych pracujących: brak danych"
	var formatted := Formatter.format_population(delta)
	if delta > 0:
		formatted = "+" + formatted
	return "Prognoza dodatkowych pracujących: %s osób" % formatted


func _quote_workforce_warning(quote: Dictionary) -> String:
	if not bool(quote.get("workforce_limited", false)):
		return ""
	return "Uwaga: dostępna siła robocza ogranicza prognozowany wzrost zatrudnienia."


func _quote_effect_for_type(type_index: int, quote: Dictionary) -> String:
	if type_index < 0 or type_index >= TYPE_IDS.size():
		return "Brak efektu"
	match TYPE_IDS[type_index]:
		"TRANSPORT":
			if quote.get("current_index") is int and quote.get("predicted_index") is int:
				return "Infrastruktura %d → %d/100" % [quote.current_index, quote.predicted_index]
			return "Infrastruktura: brak danych"
		"ECONOMIC_SITE":
			if quote.get("current_employment_bonus_bps") is int \
					and quote.get("predicted_employment_bonus_bps") is int:
				return "Modelowy bonus zatrudnienia %d → %d pb" % [
					quote.current_employment_bonus_bps, quote.predicted_employment_bonus_bps]
			return "Modelowy bonus zatrudnienia: brak danych"
		"HOUSING":
			if quote.get("current_housing_capacity_people") is int \
					and quote.get("predicted_housing_capacity_people") is int:
				return "Pojemność mieszkaniowa %s → %s osób" % [
					Formatter.format_population(quote.current_housing_capacity_people),
					Formatter.format_population(quote.predicted_housing_capacity_people)]
			return "Pojemność mieszkaniowa: brak danych"
	return "Brak efektu"


func _order_effect_text(order: Dictionary, current_index: int) -> String:
	match str(order.get("investment_type_id", "TRANSPORT")):
		"TRANSPORT":
			return "infrastruktura %d → %d" % [current_index,
				current_index + int(order.get("infrastructure_gain", 0))]
		"ECONOMIC_SITE":
			return "bonus zatrudnienia +%d pb" % int(order.get("employment_bonus_bps", 0))
		"HOUSING":
			return "pojemność +%s osób" % Formatter.format_population(
				int(order.get("housing_capacity_people", 0)))
	return "brak efektu"
