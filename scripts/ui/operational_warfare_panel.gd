extends PanelContainer

signal front_region_requested(region_id: String)

const Money = preload("res://scripts/ui/finance_format.gd")
const STATUS_AWAITING := "awaiting_government_decision"
const STATUS_ACTIVE := "active"
const STATUS_HALTED := "halted"
const STATUS_COMPLETED := "completed"

var _engine
var _catalog
var _body: VBoxContainer
var _control_keeper: Control
var _target_select := OptionButton.new()
var _commander_select := OptionButton.new()
var _force_input := SpinBox.new()
var _supply_input := SpinBox.new()
var _loss_input := SpinBox.new()
var _morale_input := SpinBox.new()
var _halt_on_supply := CheckBox.new()
var _quote_label := Label.new()
var _feedback := Label.new()
var _close_button := Button.new()
var _selected_target_id := ""
var _selected_commander_id := ""
var _refreshing := false
var _layout_viewport_size := Vector2.ZERO
var _layout_ui_scale := 1.0


func _ready() -> void:
	custom_minimum_size = Vector2(600.0, 620.0)
	z_index = 37
	mouse_filter = Control.MOUSE_FILTER_STOP
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 9)
	margin.add_child(column)
	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "Operacje wojskowe"
	title.theme_type_variation = &"Heading"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_close_button.text = "Zamknij"
	_close_button.pressed.connect(close_panel)
	header.add_child(_close_button)
	column.add_child(header)
	var scroll := ScrollContainer.new()
	scroll.name = "OperationalWarfareScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body = VBoxContainer.new()
	_body.name = "OperationalWarfareContent"
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 8)
	scroll.add_child(_body)
	column.add_child(scroll)
	_feedback.name = "OperationalWarfareFeedback"
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.add_theme_color_override("font_color", Color("#E3B95F"))
	column.add_child(_feedback)
	add_child(margin)
	_configure_form_controls()
	minimum_size_changed.connect(_queue_viewport_layout)
	visibility_changed.connect(_queue_viewport_layout)
	hide()


func _configure_form_controls() -> void:
	_target_select.name = "OperationalTargetSelect"
	_target_select.item_selected.connect(_on_form_changed)
	_commander_select.name = "OperationalCommanderSelect"
	_commander_select.item_selected.connect(_on_form_changed)
	_force_input.name = "OperationalForcePeople"
	_force_input.min_value = 1
	_force_input.max_value = 10_000_000
	_force_input.step = 100
	_force_input.value = 10_000
	_supply_input.name = "OperationalSupplyPersonDays"
	_supply_input.min_value = 0
	_supply_input.max_value = 3_650_000_000
	_supply_input.step = 10_000
	_supply_input.value = 1_000_000
	_loss_input.name = "OperationalMaximumLosses"
	_loss_input.min_value = 1
	_loss_input.max_value = 10_000_000
	_loss_input.step = 100
	_loss_input.value = 1_000
	_morale_input.name = "OperationalMinimumMorale"
	_morale_input.min_value = 0
	_morale_input.max_value = 100
	_morale_input.step = 1
	_morale_input.suffix = "%"
	_morale_input.value = 20
	_halt_on_supply.name = "OperationalHaltOnSupplyExhaustion"
	_halt_on_supply.text = "Zatrzymaj operację po wyczerpaniu przydzielonych zapasów"
	_halt_on_supply.button_pressed = true
	_halt_on_supply.toggled.connect(_on_form_changed)
	_quote_label.name = "OperationalOrderQuote"
	_quote_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for input: SpinBox in [_force_input, _supply_input, _loss_input, _morale_input]:
		input.value_changed.connect(_on_form_changed)
	_control_keeper = Control.new()
	_control_keeper.name = "OperationalWarfareControlKeeper"
	_control_keeper.hide()
	_control_keeper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(_control_keeper)


func configure(engine, catalog) -> void:
	_engine = engine
	_catalog = catalog
	if _engine != null and not _engine.operational_warfare_changed.is_connected(_on_warfare_changed):
		_engine.operational_warfare_changed.connect(_on_warfare_changed)
	refresh()


func layout_in_viewport(viewport_size: Vector2, ui_scale: float = 1.0) -> void:
	_layout_viewport_size = viewport_size
	_layout_ui_scale = maxf(ui_scale, 0.01)
	_apply_viewport_layout()


func open_panel() -> void:
	show()
	_apply_viewport_layout()
	refresh()
	_close_button.grab_focus()


func close_panel() -> void:
	hide()


func refresh() -> void:
	if _body == null or _engine == null or _refreshing:
		return
	_refreshing = true
	for control: Control in [_target_select, _commander_select, _force_input,
			_supply_input, _loss_input, _morale_input, _halt_on_supply, _quote_label]:
		if control.get_parent() != null and control.get_parent() != _control_keeper:
			control.get_parent().remove_child(control)
		if control.get_parent() == null:
			_control_keeper.add_child(control)
	for child in _body.get_children():
		if child == _control_keeper:
			continue
		_body.remove_child(child)
		child.queue_free()
	var configuration: Dictionary = _engine.get_operational_warfare_configuration()
	if not bool(configuration.get("configured", false)):
		_add_heading("Brak aktywnego konfliktu")
		_add_text("Ten scenariusz nie zawiera teatru działań ani przydzielonych sił. Rozkazy operacyjne pojawią się po skonfigurowaniu konfliktu.")
		_refreshing = false
		_apply_viewport_layout()
		return
	_add_heading(str(configuration.get("title", "Konflikt")))
	_add_text("%s · przeciwnik: %s" % [
		str(configuration.get("player_country_name", "Gracz")),
		str(configuration.get("opponent_country_name", "Przeciwnik"))])
	_add_text("Zasoby zbiorcze: %s żołnierzy · %s osobodni zapasów · limit rządu %s." % [
		_format_number(int(configuration.get("available_personnel", 0))),
		_format_number(int(configuration.get("available_supply_person_days", 0))),
		Money.exact(int(configuration.get("government_cost_limit_pln", 0)))])
	_add_front_legend()
	_add_order_history(_engine.get_operational_warfare_orders(), configuration)
	_add_order_form(configuration)
	_refreshing = false
	_apply_viewport_layout()


func get_quote() -> Dictionary:
	if _engine == null:
		return {"available": false, "reason": "uninitialized"}
	return _engine.quote_operational_order(_command_from_form())


func _add_order_form(configuration: Dictionary) -> void:
	_add_heading("Nowy rozkaz: przywrócenie kontroli")
	_add_text("Oddziały są liczone zbiorczo. Teren, obrona, morale, wyszkolenie, gotowość, wyposażenie, dowódca i zaopatrzenie wpływają na tempo i straty.")
	_target_select.clear()
	for target: Dictionary in configuration.get("targets", []):
		_target_select.add_item("%s · %s" % [str(target.get("name", target.get("region_id", ""))),
			str(target.get("terrain_id", "teren nieznany"))])
		_target_select.set_item_metadata(_target_select.item_count - 1, str(target.get("region_id", "")))
		if str(target.get("region_id", "")) == _selected_target_id:
			_target_select.select(_target_select.item_count - 1)
	if _target_select.item_count > 0 and _target_select.selected < 0:
		_target_select.select(0)
	_selected_target_id = _selected_option_id(_target_select)
	_commander_select.clear()
	for commander: Dictionary in configuration.get("commanders", []):
		_commander_select.add_item("%s · umiejętności %d/200" % [
			str(commander.get("name", "Dowódca")), int(commander.get("skill_bps", 0)) / 100])
		_commander_select.set_item_metadata(_commander_select.item_count - 1,
			str(commander.get("id", "")))
		if str(commander.get("id", "")) == _selected_commander_id:
			_commander_select.select(_commander_select.item_count - 1)
	if _commander_select.item_count > 0 and _commander_select.selected < 0:
		_commander_select.select(0)
	_selected_commander_id = _selected_option_id(_commander_select)
	var force_available := int(configuration.get("available_personnel", 0))
	_force_input.max_value = maxf(1.0, float(force_available))
	_force_input.value = clampf(_force_input.value, 1.0, maxf(1.0, float(force_available)))
	_supply_input.max_value = float(configuration.get("available_supply_person_days", 0))
	_supply_input.value = minf(_supply_input.value, _supply_input.max_value)
	_loss_input.max_value = maxf(1.0, _force_input.value)
	_loss_input.value = clampf(_loss_input.value, 1.0, _loss_input.max_value)
	var form := GridContainer.new()
	form.name = "OperationalOrderForm"
	form.columns = 2
	form.add_theme_constant_override("h_separation", 10)
	form.add_theme_constant_override("v_separation", 6)
	_add_form_field(form, "Cel / region ADM1", _target_select)
	_add_form_field(form, "Dowódca", _commander_select)
	_add_form_field(form, "Przydzielone osoby", _force_input)
	_add_form_field(form, "Zapas (osobodni)", _supply_input)
	_add_form_field(form, "Limit strat własnych", _loss_input)
	_add_form_field(form, "Minimalne morale", _morale_input)
	var stop_row := HBoxContainer.new()
	_move_control(_halt_on_supply, stop_row)
	form.add_child(Label.new())
	form.add_child(stop_row)
	_body.add_child(form)
	_move_control(_quote_label, _body)
	var start := Button.new()
	start.name = "StartOperationalOrder"
	start.text = "Wydaj rozkaz operacyjny"
	start.disabled = bool(configuration.get("ceasefire_signed", false)) \
		or force_available <= 0 or _target_select.item_count == 0 \
		or _commander_select.item_count == 0
	start.pressed.connect(_start_order)
	_body.add_child(start)
	_update_quote_text()


func _add_order_history(orders: Array[Dictionary], configuration: Dictionary) -> void:
	_add_heading("Stan konfliktu")
	if bool(configuration.get("ceasefire_signed", false)):
		_add_text("Rozejm obowiązuje od %s · wynik polityczny: %s." % [
			str(configuration.get("ceasefire_date", "")),
			_political_status_name(str(configuration.get("political_status", "unresolved")))])
	else:
		var ceasefire := Button.new()
		ceasefire.name = "SignOperationalCeasefire"
		ceasefire.text = "Podpisz rozejm dla konfliktu"
		ceasefire.pressed.connect(_run_operation_command.bind({
			"type": "sign_operational_ceasefire"}))
		_body.add_child(ceasefire)
	_add_heading("Operacje i sytuacja na froncie")
	if orders.is_empty():
		_add_text("Nie wydano jeszcze rozkazów operacyjnych.")
		return
	for order: Dictionary in orders:
		var card := VBoxContainer.new()
		card.name = "OperationalOrderCard_" + str(order.get("operation_id", ""))
		card.add_theme_constant_override("separation", 4)
		var region_id := str(order.get("target_region_id", ""))
		var target_name := region_id
		for target: Dictionary in configuration.get("targets", []):
			if str(target.get("region_id", "")) == region_id:
				target_name = str(target.get("name", region_id))
				break
		var commander_name := str(order.get("commander_id", ""))
		for commander: Dictionary in configuration.get("commanders", []):
			if str(commander.get("id", "")) == commander_name:
				commander_name = str(commander.get("name", commander_name))
				break
		var status := str(order.get("status", ""))
		var line := _add_text_to(card, "%s · %s · dowódca: %s" % [
			_status_name(status), target_name, commander_name])
		line.name = "OperationalOrderSummary_" + str(order.get("operation_id", ""))
		var progress := ProgressBar.new()
		progress.name = "OperationalProgress_" + str(order.get("operation_id", ""))
		progress.min_value = 0
		progress.max_value = 10_000
		progress.value = int(order.get("progress_basis_points", 0))
		progress.show_percentage = false
		progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_child(progress)
		_add_text_to(card, "Postęp %s%% · straty własne %s · straty obrońców %s · morale %s%%." % [
			("%.1f" % (float(order.get("progress_basis_points", 0)) / 100.0)).replace(".", ","),
			_format_number(int(order.get("attacker_losses_people", 0))),
			_format_number(int(order.get("defender_losses_people", 0))),
			("%.1f" % (float(order.get("current_morale_bps", 0)) / 100.0)).replace(".", ",")])
		var force_people := maxi(1, int(order.get("force_people", 1)))
		var supply_days := int(floor(float(order.get("supply_person_days_remaining", 0)) \
			/ float(force_people)))
		_add_text_to(card, "Siły %s osób · zapasy na ok. %d dni · koszt %s z prognozy %s." % [
			_format_number(force_people), supply_days,
			Money.exact(int(order.get("cost_incurred_pln", 0))),
			Money.exact(int(order.get("forecast_cost_pln", 0)))])
		var political := str(order.get("political_status", "unresolved"))
		_add_text_to(card, "Cel: %s · politycznie: %s%s" % [
			"kontrola przywrócona" if bool(order.get("objective_complete", false)) else "przywrócenie kontroli",
			_political_status_name(political),
			" · zatrzymanie: " + _halt_reason_name(str(order.get("halt_reason", ""))) \
			if not str(order.get("halt_reason", "")).is_empty() and status != STATUS_ACTIVE else ""])
		var actions := HBoxContainer.new()
		var show_front := Button.new()
		show_front.name = "ShowOperationalFront_" + str(order.get("operation_id", ""))
		show_front.text = "Pokaż front"
		show_front.disabled = bool(configuration.get("ceasefire_signed", false))
		show_front.pressed.connect(func() -> void: front_region_requested.emit(region_id))
		actions.add_child(show_front)
		if status == STATUS_ACTIVE:
			var stop := Button.new()
			stop.name = "StopOperationalOrder_" + str(order.get("operation_id", ""))
			stop.text = "Zatrzymaj operację"
			stop.pressed.connect(_run_operation_command.bind({"type": "stop_operational_order",
				"operation_id": str(order.get("operation_id", ""))}))
			actions.add_child(stop)
		elif status == STATUS_AWAITING:
			var approve := Button.new()
			approve.name = "ApproveOperationalCost_" + str(order.get("operation_id", ""))
			approve.text = "Zatwierdź koszt prognozy"
			approve.pressed.connect(_run_operation_command.bind({
				"type": "approve_operational_cost_overrun",
				"operation_id": str(order.get("operation_id", "")),
				"approved_limit_pln": int(order.get("forecast_cost_pln", 0))}))
			actions.add_child(approve)
			var reject := Button.new()
			reject.name = "RejectOperationalCost_" + str(order.get("operation_id", ""))
			reject.text = "Odrzuć koszt prognozy"
			reject.pressed.connect(_run_operation_command.bind({
				"type": "reject_operational_cost_overrun",
				"operation_id": str(order.get("operation_id", ""))}))
			actions.add_child(reject)
		card.add_child(actions)
		_body.add_child(card)


func _command_from_form() -> Dictionary:
	return {"type": "start_operational_order", "political_objective_id": "restore_control",
		"target_region_id": _selected_option_id(_target_select),
		"commander_id": _selected_option_id(_commander_select),
		"force_people": int(_force_input.value),
		"supply_person_days": int(_supply_input.value),
		"stop_conditions": {"max_losses_people": int(_loss_input.value),
			"minimum_morale_bps": int(round(_morale_input.value * 100.0)),
			"halt_on_supply_exhaustion": _halt_on_supply.button_pressed}}


func _start_order() -> void:
	var quote := get_quote()
	if not quote.get("available", false):
		_feedback.text = _failure_name(str(quote.get("reason", "")))
		return
	var result: Dictionary = _engine.execute_command(_command_from_form())
	if not result.get("success", false):
		_feedback.text = _failure_name(str(result.get("reason", "")))
	else:
		_feedback.text = "Rozkaz zapisany. Prognoza: %s; szacowany czas: %d dni." % [
			Money.exact(int(quote.get("forecast_cost_pln", 0))), int(quote.get("estimated_days", 0))]
	refresh()


func _run_operation_command(command: Dictionary) -> void:
	var result: Dictionary = _engine.execute_command(command)
	_feedback.text = "Rozkaz zaktualizowany." if result.get("success", false) \
		else _failure_name(str(result.get("reason", "")))
	refresh()


func _update_quote_text() -> void:
	if _quote_label == null or _engine == null or not _engine.get_operational_warfare_configuration().get("configured", false):
		return
	var quote := get_quote()
	if not quote.get("available", false):
		_quote_label.text = "Wycena niedostępna: %s" % _failure_name(str(quote.get("reason", "")))
		return
	_quote_label.text = "Prognoza: %s · ok. %d dni · zaopatrzenie na %d dni · tempo %s%% dziennie · limit rządu %s%s" % [
		Money.exact(int(quote.get("forecast_cost_pln", 0))),
		int(quote.get("estimated_days", 0)), int(quote.get("supply_coverage_days", 0)),
		("%.2f" % (float(quote.get("progress_per_day_bps", 0)) / 100.0)).replace(".", ","),
		Money.exact(int(quote.get("government_cost_limit_pln", 0))),
		" · wymaga zgody rządu" if bool(quote.get("requires_government_decision", false)) else ""]


func _on_form_changed(_value = null) -> void:
	if _refreshing:
		return
	_selected_target_id = _selected_option_id(_target_select)
	_selected_commander_id = _selected_option_id(_commander_select)
	_loss_input.max_value = maxf(1.0, _force_input.value)
	_loss_input.value = clampf(_loss_input.value, 1.0, _loss_input.max_value)
	_update_quote_text()


func _on_warfare_changed(_state: Dictionary) -> void:
	if visible:
		refresh()


func _add_form_field(container: GridContainer, label_text: String, input: Control) -> void:
	var label := Label.new()
	label.text = label_text
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	container.add_child(label)
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_move_control(input, container)


func _move_control(control: Control, parent: Control) -> void:
	if control.get_parent() != null:
		control.get_parent().remove_child(control)
	parent.add_child(control)


func _add_heading(value: String) -> void:
	var label := Label.new()
	label.text = value
	label.theme_type_variation = &"Heading"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(label)


func _add_text(value: String) -> Label:
	return _add_text_to(_body, value)


func _add_text_to(parent: Control, value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label


func _add_front_legend() -> void:
	_add_heading("Legenda mapy")
	_add_text("Czerwony — operacja aktywna · złoty — decyzja rządu · pomarańczowy — zatrzymany rozkaz.")


func _selected_option_id(option: OptionButton) -> String:
	if option == null or option.selected < 0 or option.selected >= option.item_count:
		return ""
	return str(option.get_item_metadata(option.selected))


func _format_number(value: int) -> String:
	if value < 0:
		return "−" + _grouped_number(absi(value))
	return _grouped_number(value)


func _grouped_number(value: int) -> String:
	var digits := str(value)
	var grouped := ""
	while digits.length() > 3:
		grouped = " " + digits.right(3) + grouped
		digits = digits.left(digits.length() - 3)
	return digits + grouped


func _status_name(status: String) -> String:
	match status:
		STATUS_AWAITING:
			return "oczekuje na decyzję rządu"
		STATUS_ACTIVE:
			return "operacja aktywna"
		STATUS_HALTED:
			return "operacja zatrzymana"
		STATUS_COMPLETED:
			return "cel operacyjny osiągnięty"
	return "nieznany status"


func _political_status_name(status: String) -> String:
	match status:
		"success":
			return "sukces po zawieszeniu broni"
		"ceasefire_without_objective":
			return "zawieszenie broni bez osiągnięcia celu"
	return "nierozstrzygnięte"


func _halt_reason_name(reason: String) -> String:
	match reason:
		"maximum_losses_reached":
			return "przekroczono limit strat"
		"minimum_morale_reached":
			return "morale spadło do progu zatrzymania"
		"supply_exhausted":
			return "wyczerpano zapasy"
		"player_ordered_stop":
			return "decyzja gracza"
		"forecast_exceeds_government_limit":
			return "prognoza przekroczyła limit rządu"
		"objective_achieved":
			return "osiągnięto cel operacyjny"
		"ceasefire_signed_before_objective":
			return "zawieszenie broni przed osiągnięciem celu"
	return reason.replace("_", " ")


func _failure_name(reason: String) -> String:
	match reason:
		"target_not_in_theater":
			return "Ten region nie należy do teatru działań."
		"target_not_enemy_controlled":
			return "Region nie jest kontrolowany przez przeciwnika."
		"unknown_commander":
			return "Wybierz dostępnego dowódcę."
		"commander_already_assigned":
			return "Ten dowódca prowadzi już inną operację."
		"insufficient_available_forces":
			return "Dostępna liczba żołnierzy jest mniejsza niż przydział."
		"insufficient_supplies":
			return "Przydzielono więcej zapasów niż jest dostępnych."
		"another_operation_is_in_progress":
			return "Najpierw zakończ albo zatrzymaj trwającą operację."
		"invalid_stop_conditions":
			return "Sprawdź warunki zatrzymania i limit strat."
		"conflict_not_configured":
			return "Brak skonfigurowanego konfliktu."
	return "Nie można wykonać rozkazu (%s)." % reason.replace("_", " ")


func _queue_viewport_layout() -> void:
	if _layout_viewport_size == Vector2.ZERO or not is_inside_tree():
		return
	_apply_viewport_layout()


func _apply_viewport_layout() -> void:
	if _layout_viewport_size == Vector2.ZERO:
		return
	var scale_factor := clampf(_layout_ui_scale, 0.75, 1.4)
	var panel_width := minf(650.0 * scale_factor, _layout_viewport_size.x - 24.0)
	var panel_height := minf(760.0 * scale_factor, _layout_viewport_size.y - 100.0)
	custom_minimum_size = Vector2(maxf(320.0, panel_width), maxf(300.0, panel_height))
	position = Vector2(18.0, 76.0)
	if _layout_viewport_size.x < 700.0:
		position.x = 8.0
		custom_minimum_size.x = _layout_viewport_size.x - 16.0
