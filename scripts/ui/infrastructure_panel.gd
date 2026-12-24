extends VBoxContainer

signal cancellation_requested(order_id: String)

const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const INVESTMENT_ICON = preload("res://assets/ui/investment.svg")
const SCALE_IDS := ["SMALL", "MEDIUM", "LARGE"]
const SCALE_NAMES := ["Mała", "Średnia", "Duża"]

var _engine
var _region_id := ""
var _region_name := ""
var _form_open := false
var _compact_mode := false
var _refresh_queued := false
var _refresh_count := 0
var _selected_scale := 0
var _heading := Label.new()
var _index := Label.new()
var _level := ProgressBar.new()
var _open := Button.new()
var _form: Container
var _scale_group := ButtonGroup.new()
var _scale_buttons: Array[Button] = []
var _quote := Label.new()
var _quote_title := Label.new()
var _confirm := Button.new()
var _cancel_form: Button
var _progress := Label.new()
var _progress_bar := ProgressBar.new()
var _cancel_order := Button.new()
var _active_investments: HFlowContainer
var _active_card: PanelContainer
var _active_title: Label


func _ready() -> void:
	_heading.text = "INFRASTRUKTURA"
	add_child(_heading)
	add_child(_index)
	_level.max_value = 100
	_level.show_percentage = false
	add_child(_level)
	_open.text = "Zleć inwestycję"
	_open.pressed.connect(func(): _form_open = true; refresh())
	add_child(_open)
	_cancel_order.name = "CancelInvestmentButton"
	_cancel_order.text = "Anuluj inwestycję"
	_cancel_order.pressed.connect(_request_cancellation)
	if _compact_mode:
		_build_active_investment_tiles()
	else:
		add_child(_progress)
		add_child(_progress_bar)
		add_child(_cancel_order)
	_form = HBoxContainer.new() if _compact_mode else VBoxContainer.new()
	_form.name = "InvestmentForm"
	_form.add_theme_constant_override("separation", 6)
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_form)
	_scale_group.allow_unpress = false
	var scale_row := HBoxContainer.new()
	scale_row.name = "ScaleButtons"
	scale_row.add_theme_constant_override("separation", 6)
	if _compact_mode:
		scale_row.custom_minimum_size.x = 390
		scale_row.size_flags_stretch_ratio = 1.35
	for index in SCALE_NAMES.size():
		var scale_button := Button.new()
		scale_button.name = ["SmallScaleButton", "MediumScaleButton", "LargeScaleButton"][index]
		scale_button.text = SCALE_NAMES[index]
		scale_button.toggle_mode = true
		scale_button.button_group = _scale_group
		scale_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if _compact_mode:
			scale_button.custom_minimum_size = Vector2(120, 84)
			scale_button.icon = INVESTMENT_ICON
			scale_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			scale_button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			scale_button.add_theme_font_size_override("font_size", 14)
		scale_button.pressed.connect(_on_scale_button_pressed.bind(index))
		_scale_buttons.append(scale_button)
		scale_row.add_child(scale_button)
	_form.add_child(scale_row)
	_scale_buttons[_selected_scale].button_pressed = true
	_quote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quote.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quote.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if _compact_mode:
		_quote.custom_minimum_size.x = 0
		_quote.add_theme_font_size_override("font_size", 12)
	var quote_column := VBoxContainer.new()
	quote_column.name = "QuoteColumn"
	quote_column.add_theme_constant_override("separation", 3)
	quote_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quote_column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	quote_column.size_flags_stretch_ratio = 2.4
	_quote_title.name = "QuoteTitle"
	_quote_title.theme_type_variation = &"Heading"
	_quote_title.add_theme_font_size_override("font_size", 16 if _compact_mode else 14)
	_quote_title.add_theme_color_override("font_color", Color("#e8bd61"))
	_quote_title.visible = _compact_mode
	if _compact_mode:
		quote_column.add_child(_quote_title)
		quote_column.add_child(_quote)
		_form.add_child(quote_column)
	else:
		_form.add_child(_quote)
	_confirm.text = "Rozpocznij inwestycję" if _compact_mode else "Zatwierdź"
	if _compact_mode:
		_confirm.custom_minimum_size.x = 148
		_confirm.add_theme_font_size_override("font_size", 12)
	_confirm.pressed.connect(_submit)
	_form.add_child(_confirm)
	_cancel_form = Button.new()
	_cancel_form.name = "CancelInvestmentFormButton"
	_cancel_form.text = "Anuluj"
	if _compact_mode:
		_cancel_form.custom_minimum_size.x = 72
		_cancel_form.add_theme_font_size_override("font_size", 12)
	_cancel_form.pressed.connect(func(): _form_open = false; refresh())
	_form.add_child(_cancel_form)
	refresh()


func _build_active_investment_tiles() -> void:
	_active_investments = HFlowContainer.new()
	_active_investments.name = "ActiveInvestmentCards"
	_active_investments.add_theme_constant_override("h_separation", 8)
	_active_investments.add_theme_constant_override("v_separation", 8)
	_active_investments.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_active_investments.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	add_child(_active_investments)

	_active_card = PanelContainer.new()
	_active_card.name = "ActiveInvestmentCard"
	_active_card.custom_minimum_size = Vector2(520, 0)
	_active_card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_active_card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color("#172638")
	card_style.border_color = Color("#526477")
	card_style.set_border_width_all(1)
	card_style.set_corner_radius_all(7)
	card_style.content_margin_left = 10
	card_style.content_margin_right = 10
	card_style.content_margin_top = 4
	card_style.content_margin_bottom = 4
	_active_card.add_theme_stylebox_override("panel", card_style)
	_active_investments.add_child(_active_card)

	var card_content := VBoxContainer.new()
	card_content.name = "CardContent"
	card_content.add_theme_constant_override("separation", 3)
	_active_card.add_child(card_content)
	var card_header := HBoxContainer.new()
	card_header.name = "CardHeader"
	card_header.add_theme_constant_override("separation", 8)
	card_content.add_child(card_header)
	var icon := TextureRect.new()
	icon.name = "InvestmentIcon"
	icon.texture = INVESTMENT_ICON
	icon.custom_minimum_size = Vector2(24, 24)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.tooltip_text = "Inwestycja infrastrukturalna"
	card_header.add_child(icon)
	_active_title = Label.new()
	_active_title.name = "InvestmentTitle"
	_active_title.theme_type_variation = &"Heading"
	_active_title.add_theme_font_size_override("font_size", 15)
	_active_title.add_theme_color_override("font_color", Color("#e8bd61"))
	_active_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_active_title.clip_text = true
	card_header.add_child(_active_title)
	_cancel_order.text = "Anuluj"
	_cancel_order.tooltip_text = "Anuluj aktywną inwestycję"
	_cancel_order.custom_minimum_size = Vector2(86, 34)
	_cancel_order.add_theme_font_size_override("font_size", 12)
	card_header.add_child(_cancel_order)
	_progress.name = "ActiveInvestmentDetails"
	_progress.autowrap_mode = TextServer.AUTOWRAP_OFF
	_progress.add_theme_font_size_override("font_size", 12)
	card_content.add_child(_progress)
	_progress_bar.name = "ActiveInvestmentProgress"
	_progress_bar.custom_minimum_size.y = 12
	_progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_progress_bar.show_percentage = true
	card_content.add_child(_progress_bar)


func set_compact_mode(compact: bool) -> void:
	_compact_mode = compact


func configure(engine) -> void:
	_engine = engine
	_engine.investment_progressed.connect(_on_investment_changed)
	_engine.investment_started.connect(_on_investment_changed)
	_engine.investment_completed.connect(_on_investment_changed)
	_engine.investment_cancelled.connect(func(order: Dictionary, _report: Dictionary):
		_on_investment_changed(order))
	_engine.investment_budget_changed.connect(func(_country, _budget):
		if _form_open and is_visible_in_tree():
			_queue_refresh())
	_engine.date_changed.connect(func(_date):
		if _form_open and is_visible_in_tree():
			_queue_refresh())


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
	if id != _region_id:
		_form_open = false
	_region_id = id
	_region_name = region_name
	if force_refresh or changed:
		refresh()


func is_form_open() -> bool:
	return _form_open and _form.visible and is_visible_in_tree()


func open_form() -> bool:
	if _engine == null or _region_id.is_empty() or not is_visible_in_tree():
		return false
	var reader = _engine.get_reader()
	if not reader.get_active_investment(_region_id).is_empty():
		_form_open = false
		refresh()
		return false
	_form_open = true
	refresh()
	return _form.visible


func close_form() -> bool:
	if not _form_open:
		return false
	_form_open = false
	refresh()
	return true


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
		"scale": SCALE_IDS[_selected_scale]}


func _on_scale_button_pressed(index: int) -> void:
	if index < 0 or index >= SCALE_IDS.size():
		return
	_selected_scale = index
	_scale_buttons[index].button_pressed = true
	refresh()


func _submit() -> void:
	if _engine != null:
		var result: Dictionary = _engine.execute_command(_command())
		if result.success:
			_form_open = false
	refresh()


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
		_cancel_order.hide()
		if _active_investments != null:
			_active_investments.hide()
		_quote_title.hide()
		_quote.hide()
		return
	_index.text = "%d / 100" % value
	_level.value = value
	var order: Dictionary = reader.get_active_investment(_region_id)
	_heading.visible = not _compact_mode and not _form_open
	_index.visible = not _compact_mode and not _form_open
	_level.visible = not _compact_mode and not _form_open
	_open.visible = order.is_empty() and not _form_open
	_form.visible = order.is_empty() and _form_open
	_progress.visible = not order.is_empty()
	_progress_bar.visible = not order.is_empty()
	_cancel_order.visible = not order.is_empty()
	if _active_investments != null:
		_active_investments.visible = not order.is_empty()
	_quote_title.visible = _compact_mode and order.is_empty() and _form_open
	_quote.visible = order.is_empty() and _form_open
	if not order.is_empty():
		if _compact_mode:
			var scale_name: String = {"SMALL": "Mała", "MEDIUM": "Średnia", "LARGE": "Duża"}[order.investment_scale]
			_active_title.text = "Infrastruktura · %s · %s zł" % [
				scale_name, Formatter.format_population(int(order.cost_pln))]
			_progress.text = "Postęp: %d/%d dni · pozostało %d\nZakończenie: %s · infrastruktura %d → %d" % [
				order.completed_days, order.duration_days, order.duration_days - order.completed_days,
				Formatter.format_date(order.end_date), value, value + order.infrastructure_gain]
		else:
			_progress.text = "Inwestycja infrastrukturalna\nSkala: %s\nKoszt poniesiony: %s zł\nPostęp: %d/%d dni\nPozostało: %d dni\nPlanowane zakończenie: %s\nEfekt po ukończeniu: %d → %d" % [
				{"SMALL": "Mała", "MEDIUM": "Średnia", "LARGE": "Duża"}[order.investment_scale],
				Formatter.format_population(int(order.cost_pln)), order.completed_days, order.duration_days, order.duration_days - order.completed_days,
				Formatter.format_date(order.end_date), value, value + order.infrastructure_gain]
		_progress_bar.max_value = order.duration_days
		_progress_bar.value = order.completed_days
	elif _form_open:
		var quote: Dictionary = _engine.quote_infrastructure_investment(_command())
		_confirm.disabled = not quote.available
		if quote.has("cost_pln"):
			var scale_name: String = {"SMALL": "Mała", "MEDIUM": "Średnia", "LARGE": "Duża"}[SCALE_IDS[_selected_scale]]
			var net_funds_delta := format_daily_delta(quote.get("daily_available_funds_delta_pln"))
			var investment_pool_delta := format_daily_delta(quote.get("investment_delta_pln"))
			if _compact_mode:
				_quote_title.text = "%s inwestycja · Koszt: %s zł" % [
					scale_name, Formatter.format_population(quote.cost_pln)]
				var production_delta := format_daily_delta(quote.get("production_delta_pln"))
				var tax_delta := format_daily_delta(quote.get("tax_delta_pln"))
				_quote.text = "Czas: %d dni · Zakończenie: %s · Infrastruktura: %d → %d\nProdukcja: %s · podatki: %s\nZmiana netto środków: %s\nZmiana wpływu do puli inwestycyjnej: %s" % [
					quote.duration_days, Formatter.format_date(quote.end_date),
					quote.current_index, quote.predicted_index, production_delta,
					tax_delta, net_funds_delta, investment_pool_delta]
				_quote.tooltip_text = "Budżet: %s zł · saldo po zleceniu: %s zł\nDodatkowe utrzymanie publiczne: %s\nZmiana netto środków: %s\nZmiana wpływu do puli inwestycyjnej: %s" % [
					Formatter.format_population(quote.budget_pln),
					Formatter.format_population(quote.balance_after_pln),
					format_daily_delta(quote.get("daily_maintenance_delta_pln")),
					net_funds_delta, investment_pool_delta]
				if quote.get("economy_forecast_available", quote.has("production_delta_pln")):
					_quote.tooltip_text += "\nPrognoza przy stałej populacji i pozostałych warunkach gospodarczych."
				else:
					_quote.tooltip_text += "\nPrognoza niedostępna przy nieznanej populacji lub niekompletnych danych gospodarczych."
			else:
				_quote_title.text = ""
				_quote.text = "%s\nKoszt: %s zł\nCzas: %d dni\nZakończenie: %s\nInfrastruktura: %d → %d\nBudżet: %s zł\nSaldo: %s zł" % [
					_region_name, Formatter.format_population(quote.cost_pln), quote.duration_days,
					Formatter.format_date(quote.end_date), quote.current_index, quote.predicted_index,
					Formatter.format_population(quote.budget_pln), Formatter.format_population(quote.balance_after_pln)]
				if quote.has("production_delta_pln"):
					_quote.text += "\nPrognoza dzienna (przy stałej populacji):\nProdukcja: %s · podatki: %s\nNa inwestycje: %s\nDodatkowe utrzymanie publiczne: %s\nZmiana netto środków: %s" % [
						format_money_delta(quote.get("production_delta_pln")),
						format_money_delta(quote.get("tax_delta_pln")),
						format_money_delta(quote.get("investment_delta_pln")),
						format_money_delta(quote.get("daily_maintenance_delta_pln")),
						format_money_delta(quote.get("daily_available_funds_delta_pln"))]
					_quote.tooltip_text = "Prognoza zakłada niezmienioną populację i pozostałe warunki gospodarcze."
				else:
					_quote.text += "\nDodatkowe utrzymanie publiczne: %s\nZmiana netto środków: %s\nZmiana wpływu do puli inwestycyjnej: %s" % [
						format_money_delta(quote.get("daily_maintenance_delta_pln")),
						format_money_delta(quote.get("daily_available_funds_delta_pln")),
						format_money_delta(quote.get("investment_delta_pln"))]
		else:
			_quote_title.text = "Wycena niedostępna" if _compact_mode else ""
			_quote.text = _region_name
		if not quote.available:
			_quote.text += "\nInwestycja niedostępna: " + _reason(quote.reason)


func _reason(code: String) -> String:
	return {"insufficient_funds": "brak środków na wybraną skalę",
		"investment_in_progress": "w regionie trwa już inwestycja",
		"infrastructure_maximum": "region osiągnął limit infrastruktury",
		"effect_exceeds_maximum": "wybrana skala przekroczyłaby limit infrastruktury",
		"not_controlled": "państwo nie kontroluje regionu",
		"date_out_of_range": "termin zakończenia poza zakresem scenariusza"}.get(code, "nieprawidłowe dane")
