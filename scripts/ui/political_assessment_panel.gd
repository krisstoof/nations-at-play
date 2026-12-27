extends PanelContainer

signal close_requested
signal cancellation_requested(order_id: String)

const Money = preload("res://scripts/ui/finance_format.gd")
const PoliticalAssessment = preload("res://scripts/domain/politics/internal_policy_assessment.gd")

var _engine
var _catalog
var _body: VBoxContainer
var _content_scroll: ScrollContainer
var _feedback := Label.new()
var _close_button := Button.new()
var _layout_viewport_size := Vector2.ZERO
var _layout_ui_scale := 1.0
var _approve_button: Button
var _alternative_button: Button
var _cancel_button: Button
var _leave_unchanged_button: Button
var _refresh_queued := false


func _ready() -> void:
	custom_minimum_size = Vector2(640.0, 460.0)
	z_index = 35
	mouse_filter = Control.MOUSE_FILTER_STOP
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "Polityka i nastroje społeczne"
	title.theme_type_variation = &"Heading"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_close_button.text = "Zamknij"
	_close_button.pressed.connect(close_panel)
	header.add_child(_close_button)
	column.add_child(header)
	var scroll := ScrollContainer.new()
	scroll.name = "PoliticalAssessmentScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_scroll = scroll
	_body = VBoxContainer.new()
	_body.name = "PoliticalAssessmentContent"
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 9)
	scroll.add_child(_body)
	column.add_child(scroll)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.add_theme_color_override("font_color", Color("#E3B95F"))
	column.add_child(_feedback)
	add_child(margin)
	minimum_size_changed.connect(_queue_viewport_layout)
	visibility_changed.connect(_queue_viewport_layout)
	hide()


func configure(engine, catalog) -> void:
	_engine = engine
	_catalog = catalog
	if _engine != null and not _engine.political_assessment_changed.is_connected(_on_assessment_changed):
		_engine.political_assessment_changed.connect(_on_assessment_changed)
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
	if _body == null or _engine == null:
		return
	var previous_scroll := _content_scroll.scroll_vertical if _content_scroll != null else 0
	for child in _body.get_children():
		child.queue_free()
	_approve_button = null
	_alternative_button = null
	_cancel_button = null
	_leave_unchanged_button = null
	var state: Dictionary = _engine.get_internal_politics_state()
	if state.is_empty():
		_add_heading("Ocena społeczna niedostępna")
		_add_text("Do wyliczenia potrzebne są znane warunki mieszkaniowe w dwóch kontrolowanych regionach.")
		return
	_add_text("Skala demonstracyjna 0–100 pkt. Wagi grup są testowe i nie oznaczają rozkładu głosów ani sondażu. Odczyt zmienia się w krokach symulacji.")
	_add_text("Stan na dzień %s." % str(state.get("last_updated_date", "—")))
	_add_heading("Stan kraju")
	var metrics: Dictionary = state.get("metrics", {})
	_add_metric("Ocena rządu", metrics.get("government_approval", {}),
		"Średnia poparcia obu grup, z równą wagą.")
	_add_metric("Zaufanie", metrics.get("trust", {}),
		"Historia ukończonych zobowiązań administracyjnych.")
	_add_metric("Stabilność", metrics.get("stability", {}),
		"Zależy od rozmiaru i czasu utrzymywania się rozbieżności poparcia.")
	_add_heading("Grupy i źródła")
	for group: Dictionary in state.get("groups", []):
		_add_group(group)
	_add_heading("Decyzja administracyjna")
	var quote: Dictionary = _engine.quote_administrative_decision()
	var latest: Dictionary = _engine.get_last_administrative_decision()
	if latest.get("status") == "IN_PROGRESS":
		_add_active_decision(latest)
	elif quote.get("available", false):
		_add_decision_quote(quote)
	else:
		_add_text("Brak wykonalnej propozycji: " + _unavailable_reason(str(quote.get("reason", ""))))
	var history: Array[Dictionary] = _engine.get_administrative_decision_history()
	if not history.is_empty():
		_add_heading("Historia decyzji")
		for decision: Dictionary in history:
			_add_history(decision)
	if previous_scroll > 0:
		call_deferred("_restore_scroll_position", previous_scroll)


func _add_metric(title: String, metric: Dictionary, explanation: String) -> void:
	var score: float = float(metric.get("score", 0.0))
	_add_text("%s: %.1f / 100 pkt · %s" % [title, score, explanation])
	var source: String = str(metric.get("source", ""))
	if not source.is_empty():
		_add_text("Źródło: " + source)


func _add_group(group: Dictionary) -> void:
	var region_id: String = str(group.get("region_id", ""))
	var region_name := _region_name(region_id)
	_add_text("%s · %s" % [str(group.get("name", "Grupa")), region_name])
	_add_text("Zadowolenie %.1f / 100 pkt · poparcie %.1f / 100 pkt" % [
		float(group.get("satisfaction", 0.0)), float(group.get("support", 50.0))])
	_add_text("Warunki: %s. Reakcja: %s" % [
		str(group.get("source", "brak źródła")), str(group.get("support_reason", "brak dodatkowej reakcji"))])


func _add_decision_quote(quote: Dictionary) -> void:
	var housing_quote: Dictionary = quote.get("housing_quote", {})
	var alternative_quote: Dictionary = quote.get("alternative_quote", {})
	var forecast: Dictionary = quote.get("forecast", {})
	var option_a: Dictionary = forecast.get("option_a", {})
	var option_b: Dictionary = forecast.get("option_b", {})
	var housing_name: String = str(quote.get("housing_region_name", quote.get("housing_region_id", "A")))
	var alternative_name: String = str(quote.get("alternative_region_name", quote.get("alternative_region_id", "B")))
	_add_text("Testowy wybór: mieszkania w %s albo zachowanie środków na transport w %s." % [
		housing_name, alternative_name])
	_add_text("A · mieszkania · %s · %s dni · ukończenie %s · pojemność +%d miejsc · saldo po wyborze %s" % [
		Money.exact(int(housing_quote.get("cost_pln", 0))),
		int(housing_quote.get("duration_days", 0)), str(housing_quote.get("end_date", "—")),
		int(housing_quote.get("housing_capacity_people", 0)),
		Money.exact(int(housing_quote.get("balance_after_pln", 0)))])
	_add_text("B · transport · %s · %s dni · ukończenie %s · infrastruktura +10 pkt · saldo po wyborze %s" % [
		Money.exact(int(alternative_quote.get("cost_pln", 0))),
		int(alternative_quote.get("duration_days", 0)), str(alternative_quote.get("end_date", "—")),
		Money.exact(int(alternative_quote.get("balance_after_pln", 0)))])
	_add_option_forecast("Prognoza po A", option_a)
	_add_option_forecast("Prognoza po B", option_b)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	_approve_button = Button.new()
	_approve_button.name = "ApproveHousingDecision"
	_approve_button.text = "Zatwierdź projekt A"
	_approve_button.pressed.connect(func() -> void: _commit_decision("A"))
	actions.add_child(_approve_button)
	_alternative_button = Button.new()
	_alternative_button.name = "ApproveTransportDecision"
	_alternative_button.text = "Zatwierdź projekt B"
	_alternative_button.pressed.connect(func() -> void: _commit_decision("B"))
	actions.add_child(_alternative_button)
	_leave_unchanged_button = Button.new()
	_leave_unchanged_button.name = "LeaveDecisionUnchanged"
	_leave_unchanged_button.text = "Zostaw bez zmian"
	_leave_unchanged_button.pressed.connect(func() -> void:
		_feedback.text = "Nie zatwierdzono projektu; budżet i historia decyzji pozostały bez zmian."
		_feedback.show())
	actions.add_child(_leave_unchanged_button)
	_body.add_child(actions)
	_add_text("Zatwierdzenie dowolnej opcji uruchamia istniejące polecenie inwestycji i księguje koszt raz. Anulowanie używa istniejącego wyliczenia zwrotu.")


func _add_option_forecast(title: String, forecast: Dictionary) -> void:
	_add_heading(title)
	_add_text("Ukończenie %s · ocena rządu %.1f pkt · zaufanie po ukończeniu %.1f pkt · stabilność po 7 dniach %.1f pkt." % [
		str(forecast.get("completion_date", "—")),
		float(forecast.get("approval_after_decision", 0.0)),
		float(forecast.get("trust_after_completion", 0.0)),
		float(forecast.get("stability_after_seven_tension_days", 0.0))])
	_add_text(" · ".join(_forecast_lines(forecast)))


func _forecast_lines(forecast: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	for group: Dictionary in forecast.get("groups", []):
		var group_name := "Grupa"
		if group.group_id == PoliticalAssessment.HOUSING_GROUP_ID:
			group_name = "Mieszkańcy szukający lokum"
		elif group.group_id == PoliticalAssessment.REGIONAL_GROUP_ID:
			group_name = "Dojazdy i firmy"
		var support_after := float(group.get("forecast_support", 0.0))
		lines.append("%s: poparcie po wyborze %.1f pkt; %s" % [group_name,
			support_after, str(group.get("reason", ""))])
	return lines


func _add_active_decision(decision: Dictionary) -> void:
	var selected_option: String = str(decision.get("selected_option", "A"))
	var project_name := "A · mieszkania" if selected_option == "A" else "B · transport"
	var alternative_name := "B · transport" if selected_option == "A" else "A · mieszkania"
	var order_id: String = str(decision.get("investment_order_id", ""))
	var alternative_status: String = _alternative_status_text(decision)
	_add_text("Projekt %s w toku · rozpoczęto %s · koszt %s · ukończenie %s." % [
		project_name,
		str(decision.get("date", "—")), Money.exact(int(decision.get("cost_pln", 0))),
		str(decision.get("expected_completion_date", "—"))])
	_add_text("Alternatywa %s: %s · blokada przypisana tej decyzji: %d dni." % [
		alternative_name, alternative_status, int(decision.get("alternative_delay_days", 0))])
	if not str(decision.get("alternative_order_id", "")).is_empty():
		_add_text("ID alternatywy %s · rozpoczęto %s · planowane ukończenie %s." % [
			str(decision.alternative_order_id), str(decision.get("alternative_start_date", "—")),
			str(decision.get("alternative_expected_completion_date", "—"))])
	if not str(decision.get("alternative_result_date", "")).is_empty():
		_add_text("Wynik alternatywy: %s · zwrot %s · koszt netto %s." % [
			str(decision.alternative_result_date),
			Money.exact(int(decision.get("alternative_actual_refund_pln", 0))),
			Money.exact(int(decision.get("alternative_net_cost_pln", 0)))])
	var cancellation_quote: Dictionary = _engine.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment", "order_id": order_id})
	if cancellation_quote.get("available", false):
		_add_text("Jeśli anulujesz teraz, faktyczny zwrot wyniesie %s; efekt projektu nie zostanie zastosowany." %
			Money.exact(int(cancellation_quote.get("refund_pln", 0))))
		_cancel_button = Button.new()
		_cancel_button.name = "CancelAdministrativeDecision"
		_cancel_button.text = "Anuluj projekt %s" % selected_option
		_cancel_button.pressed.connect(func() -> void: cancellation_requested.emit(order_id))
		_body.add_child(_cancel_button)


func _add_history(decision: Dictionary) -> void:
	var result_name := _decision_status_name(str(decision.get("status", "")))
	_add_text("Wybór %s · %s · autor: gracz · region: %s · koszt: %s · alternatywa: %s · wynik: %s · źródło: istniejąca komenda inwestycji." % [
		str(decision.get("selected_option", "A")),
		str(decision.get("date", "—")),
		_region_name(str(decision.get("region_id", ""))),
		Money.exact(int(decision.get("cost_pln", 0))),
		_region_name(str(decision.get("alternative_region_id", ""))), result_name])
	_add_text("Stan alternatywy: %s." % _alternative_status_text(decision))
	if not str(decision.get("alternative_order_id", "")).is_empty():
		_add_text("ID alternatywy %s · rozpoczęto %s · planowane ukończenie %s." % [
			str(decision.alternative_order_id), str(decision.get("alternative_start_date", "—")),
			str(decision.get("alternative_expected_completion_date", "—"))])
	if not str(decision.get("alternative_result_date", "")).is_empty():
		_add_text("Wynik alternatywy: %s · faktyczny zwrot %s · koszt netto %s." % [
			str(decision.alternative_result_date),
			Money.exact(int(decision.get("alternative_actual_refund_pln", 0))),
			Money.exact(int(decision.get("alternative_net_cost_pln", 0)))])
	if decision.get("status") == "CANCELLED":
		_add_text("Anulowano %s · faktyczny zwrot %s · koszt netto %s." % [
			str(decision.get("result_date", "—")),
			Money.exact(int(decision.get("actual_refund_pln", 0))),
			Money.exact(int(decision.get("net_cost_pln", decision.get("cost_pln", 0))))])
	elif decision.get("status") == "COMPLETED":
		_add_text("Ukończono %s · wynik pochodzi z raportu inwestycji." %
			str(decision.get("result_date", "—")))
	if int(decision.get("alternative_delay_days", 0)) > 0:
		var delayed_option := "B" if decision.get("selected_option", "A") == "A" else "A"
		_add_text("Projekt %s był zablokowany przez %d dni; opóźnienie dotyczy wyłącznie faktycznego braku środków." % [
			delayed_option, int(decision.alternative_delay_days)])


func _commit_decision(option_id: String) -> void:
	var result: Dictionary = _engine.execute_command({
		"type": "commit_administrative_decision",
		"decision_id": PoliticalAssessment.DECISION_ID, "option_id": option_id})
	_feedback.text = "Projekt %s zatwierdzony." % option_id if result.get("success", false) \
		else _unavailable_reason(str(result.get("reason", "")))


func _region_name(region_id: String) -> String:
	var definition = _catalog.get_region(region_id) if _catalog != null else null
	return str(definition.name) if definition != null else region_id


func _add_heading(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.theme_type_variation = &"Heading"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(label)
	return label


func _add_text(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(label)
	return label


func _alternative_status_name(status: String) -> String:
	match status:
		"AVAILABLE":
			return "dostępna"
		"DELAYED_BUDGET":
			return "czasowo niedostępna z powodu środków"
		"IN_PROGRESS":
			return "w realizacji"
		"COMPLETED":
			return "ukończona"
		"CANCELLED":
			return "anulowana"
		"UNAVAILABLE":
			return "niedostępna z innego powodu"
	return "brak danych"


func _alternative_status_text(decision: Dictionary) -> String:
	var status: String = str(decision.get("alternative_status", ""))
	if status == "UNAVAILABLE":
		match str(decision.get("alternative_unavailable_reason", "")):
			"insufficient_funds_unrelated":
				return "brak środków po późniejszym, niezwiązanym wydatku"
			"investment_in_progress":
				return "inny projekt zajmuje region alternatywy"
	return _alternative_status_name(status)


func _decision_status_name(status: String) -> String:
	match status:
		"IN_PROGRESS":
			return "w realizacji"
		"COMPLETED":
			return "ukończony"
		"CANCELLED":
			return "anulowany"
	return "brak wyniku"


func _unavailable_reason(reason: String) -> String:
	if reason.begins_with("alternative_unavailable:"):
		return "Projekt B nie jest teraz dostępny: " + _unavailable_reason(reason.trim_prefix("alternative_unavailable:"))
	match reason:
		"decision_in_progress":
			return "Decyzja pozostaje w realizacji."
		"insufficient_funds":
			return "Brak środków na istniejący projekt."
		"investment_in_progress":
			return "W regionie trwa już inwestycja."
		"regional_data_unavailable":
			return "Brakuje wymaganych danych regionalnych."
		"housing_capacity_unknown":
			return "Pojemność mieszkaniowa nie jest znana."
		"":
			return "Decyzja jest obecnie niedostępna."
	return reason.replace("_", " ")


func _on_assessment_changed(_assessment: Dictionary) -> void:
	if visible and not _refresh_queued:
		_refresh_queued = true
		call_deferred("_refresh_after_assessment_change")


func _refresh_after_assessment_change() -> void:
	_refresh_queued = false
	if visible:
		refresh()


func _restore_scroll_position(scroll_position: int) -> void:
	if _content_scroll != null and is_instance_valid(_content_scroll):
		_content_scroll.scroll_vertical = scroll_position


func _queue_viewport_layout() -> void:
	if _layout_viewport_size == Vector2.ZERO or not is_inside_tree():
		return
	call_deferred("_apply_viewport_layout")


func _apply_viewport_layout() -> void:
	if _layout_viewport_size == Vector2.ZERO:
		return
	var viewport_size := _layout_viewport_size
	var safe_top := 8.0
	var safe_bottom := viewport_size.y - 8.0
	var parent := get_parent()
	if parent != null:
		var top_bar := parent.get_node_or_null("TopBar") as Control
		if is_instance_valid(top_bar) and top_bar.visible:
			safe_top = maxf(safe_top, top_bar.get_global_rect().end.y + 8.0)
	var factor := maxf(_layout_ui_scale, 0.01)
	var available_height := maxf(0.0, safe_bottom - safe_top)
	var available_width := maxf(0.0, viewport_size.x - 32.0)
	var panel_size := Vector2(minf(760.0, available_width / factor),
		minf(720.0, available_height / factor))
	position = Vector2((viewport_size.x - panel_size.x * factor) / 2.0,
		safe_top + (available_height - panel_size.y * factor) / 2.0)
	size = panel_size
