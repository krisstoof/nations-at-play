extends PanelContainer

const DiplomacySystem = preload("res://scripts/simulation/diplomacy_system.gd")
const Money = preload("res://scripts/ui/finance_format.gd")
const DateFormat = preload("res://scripts/ui/region_info_view_model.gd")

var _engine
var _catalog
var _body: VBoxContainer
var _control_keeper: Control
var _country_select := OptionButton.new()
var _cost_input := SpinBox.new()
var _duration_input := SpinBox.new()
var _notice_input := SpinBox.new()
var _feedback := Label.new()
var _close_button := Button.new()
var _layout_viewport_size := Vector2.ZERO
var _layout_ui_scale := 1.0
var _selected_country_id := ""
var _refreshing := false


func _ready() -> void:
	custom_minimum_size = Vector2(620.0, 500.0)
	z_index = 36
	mouse_filter = Control.MOUSE_FILTER_STOP
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "Dyplomacja i relacje międzypaństwowe"
	title.theme_type_variation = &"Heading"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_close_button.text = "Zamknij"
	_close_button.pressed.connect(close_panel)
	header.add_child(_close_button)
	column.add_child(header)
	var scroll := ScrollContainer.new()
	scroll.name = "DiplomacyScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body = VBoxContainer.new()
	_body.name = "DiplomacyContent"
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	scroll.add_child(_body)
	column.add_child(scroll)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.add_theme_color_override("font_color", Color("#E3B95F"))
	column.add_child(_feedback)
	add_child(margin)
	_country_select.name = "DiplomaticCountrySelect"
	_country_select.item_selected.connect(_on_country_selected)
	_cost_input.name = "DiplomaticCostPLN"
	_cost_input.min_value = 0
	_cost_input.max_value = DiplomacySystem.MAX_COST_PLN
	_cost_input.step = 10_000_000
	_cost_input.value = 250_000_000
	_duration_input.name = "DiplomaticDurationDays"
	_duration_input.min_value = DiplomacySystem.MIN_DURATION_DAYS
	_duration_input.max_value = DiplomacySystem.MAX_DURATION_DAYS
	_duration_input.step = 30
	_duration_input.value = 365
	_notice_input.name = "DiplomaticExitNoticeDays"
	_notice_input.min_value = 0
	_notice_input.max_value = DiplomacySystem.MAX_EXIT_NOTICE_DAYS
	_notice_input.step = 5
	_notice_input.value = 30
	_control_keeper = Control.new()
	_control_keeper.name = "DiplomacyControlKeeper"
	_control_keeper.hide()
	_control_keeper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(_control_keeper)
	for control: Control in [_country_select, _cost_input, _duration_input, _notice_input]:
		_control_keeper.add_child(control)
	minimum_size_changed.connect(_queue_viewport_layout)
	visibility_changed.connect(_queue_viewport_layout)
	hide()


func configure(engine, catalog) -> void:
	_engine = engine
	_catalog = catalog
	_populate_countries()
	if _engine != null and not _engine.diplomacy_changed.is_connected(_on_diplomacy_changed):
		_engine.diplomacy_changed.connect(_on_diplomacy_changed)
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
	for control: Control in [_country_select, _cost_input, _duration_input, _notice_input]:
		if control.get_parent() != null:
			control.get_parent().remove_child(control)
		_control_keeper.add_child(control)
	for child in _body.get_children():
		if child == _control_keeper:
			continue
		_body.remove_child(child)
		child.queue_free()
	var country_id := _selected_country_id
	if country_id.is_empty() or country_id == _engine.get_country_id():
		country_id = _first_foreign_country_id()
		_selected_country_id = country_id
	if country_id.is_empty():
		_add_heading("Brak kraju do nawiązania relacji")
		_add_text("Katalog kampanii nie zawiera państwa poza krajem gracza.")
		_refreshing = false
		return
	_country_select.select(_country_index(country_id))
	_add_country_picker()
	_add_relationship_section(country_id)
	_add_offer_form(country_id)
	_add_offer_history(country_id)
	_add_agreements_section()
	_refreshing = false
	_apply_viewport_layout()


func _populate_countries() -> void:
	if _engine == null or _catalog == null:
		return
	_country_select.clear()
	var player_country_id: String = _engine.get_country_id()
	for country_id in _catalog.get_country_ids():
		if country_id == player_country_id:
			continue
		var country = _catalog.get_country(country_id)
		_country_select.add_item("%s (%s)" % [country.name, country_id] if country != null else country_id)
		_country_select.set_item_metadata(_country_select.item_count - 1, country_id)
	if _country_index(_selected_country_id) < 0:
		_selected_country_id = _first_foreign_country_id()


func _add_country_picker() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var caption := Label.new()
	caption.text = "Relacja z państwem"
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(caption)
	_country_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_move_control(_country_select, row)
	_body.add_child(row)


func _add_relationship_section(country_id: String) -> void:
	_add_heading("Relacja bilateralna")
	var relationship: Dictionary = _engine.get_diplomatic_relationship(
		_engine.get_country_id(), country_id)
	for metric in [
		{"key": "trust", "label": "Zaufanie"},
		{"key": "economic_cooperation", "label": "Współpraca gospodarcza"},
		{"key": "security", "label": "Bezpieczeństwo"},
	]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var label := Label.new()
		label.text = metric.label
		label.custom_minimum_size.x = 170.0
		row.add_child(label)
		var bar := ProgressBar.new()
		bar.name = "DiplomaticMetric_" + metric.key
		bar.min_value = 0
		bar.max_value = 100
		bar.value = int(relationship.get(metric.key, 50))
		bar.show_percentage = false
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(bar)
		var value := Label.new()
		value.text = "%d / 100" % int(relationship.get(metric.key, 50))
		value.custom_minimum_size.x = 58.0
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(value)
		_body.add_child(row)
	var history: Array[Dictionary] = _engine.get_diplomatic_relationship_history(
		_engine.get_country_id(), country_id)
	_add_heading("Historia relacji")
	if history.is_empty():
		_add_text("Brak zapisanych zmian relacji.")
	else:
		for entry: Dictionary in history:
			var history_line := Label.new()
			history_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			history_line.text = "%s · %s · zaufanie %d, gospodarka %d, bezpieczeństwo %d" % [
				DateFormat.format_date(str(entry.get("date", ""))),
				_reason_name(str(entry.get("reason_id", "scenario_baseline"))),
				int(entry.get("trust", relationship.get("trust", 50))),
				int(entry.get("economic_cooperation", relationship.get("economic_cooperation", 50))),
				int(entry.get("security", relationship.get("security", 50)))]
			_body.add_child(history_line)


func _add_offer_form(country_id: String) -> void:
	_add_heading("Oferta paktu obronnego")
	_add_text("AI ocenia koszt, zaufanie i korzyść bezpieczeństwa. Może przyjąć, odrzucić albo przedstawić warunki do zmiany.")
	var form := GridContainer.new()
	form.columns = 2
	form.add_theme_constant_override("h_separation", 10)
	form.add_theme_constant_override("v_separation", 6)
	_add_form_field(form, "Koszt jednorazowy (PLN)", _cost_input)
	_add_form_field(form, "Czas obowiązywania (dni)", _duration_input)
	_add_form_field(form, "Okres wypowiedzenia (dni)", _notice_input)
	_body.add_child(form)
	var send := Button.new()
	send.name = "SendDiplomaticOffer"
	send.text = "Wyślij ofertę i poproś o odpowiedź AI"
	send.pressed.connect(_send_offer.bind(country_id))
	_body.add_child(send)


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


func _send_offer(country_id: String) -> void:
	var terms := _terms_from_form()
	var created: Dictionary = _engine.create_diplomatic_offer(country_id, terms)
	if not created.get("success", false):
		_feedback.text = _failure_name(str(created.get("reason", "")))
		refresh()
		return
	var offer: Dictionary = created.get("offer", {})
	var response: Dictionary = _engine.resolve_diplomatic_offer_for_ai(str(offer.get("offer_id", "")))
	if not response.get("success", false):
		_feedback.text = "Oferta zapisana, ale nie udało się rozstrzygnąć odpowiedzi AI: %s." % \
			_failure_name(str(response.get("reason", "")))
	else:
		_feedback.text = _response_summary(str(response.get("response", "")), response)
	refresh()


func _add_offer_history(country_id: String) -> void:
	_add_heading("Oferty i historia odpowiedzi")
	var offers: Array[Dictionary] = _engine.get_diplomatic_offers()
	var visible_count := 0
	for offer: Dictionary in offers:
		if not _is_between(offer, _engine.get_country_id(), country_id):
			continue
		visible_count += 1
		_add_offer_card(offer)
	if visible_count == 0:
		_add_text("Nie wysłano jeszcze oferty temu państwu.")


func _add_offer_card(offer: Dictionary) -> void:
	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 4)
	card.add_theme_constant_override("margin_left", 8)
	card.add_theme_constant_override("margin_right", 8)
	card.add_theme_constant_override("margin_top", 6)
	card.add_theme_constant_override("margin_bottom", 6)
	var cost := int(offer.get("terms", {}).get("cost_pln", 0))
	var status := str(offer.get("status", ""))
	var status_line := Label.new()
	status_line.text = "%s · %s · %s" % [
		_status_name(status),
		DateFormat.format_date(str(offer.get("created_date", ""))),
		Money.exact(cost)]
	status_line.theme_type_variation = &"Heading"
	status_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_child(status_line)
	var details := Label.new()
	var terms: Dictionary = offer.get("terms", {})
	details.text = "Czas: %d dni · wypowiedzenie: %d dni · nadawca: %s" % [
		int(terms.get("duration_days", 0)), int(terms.get("exit_notice_days", 0)),
		_country_name(str(offer.get("sender_country_id", "")))]
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_child(details)
	var explanation := Label.new()
	explanation.text = "Odpowiedź: %s" % _reason_name(str(offer.get("response_reason_id", ""))) \
		if not str(offer.get("response_reason_id", "")).is_empty() else "Oczekuje na odpowiedź."
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_child(explanation)
	var obligations: Array = terms.get("obligations", [])
	if not obligations.is_empty():
		var obligation_texts: Array[String] = []
		for obligation in obligations:
			obligation_texts.append(_obligation_name(str(obligation)))
		var obligations_label := Label.new()
		obligations_label.text = "Zobowiązania: %s" % "; ".join(obligation_texts)
		obligations_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.add_child(obligations_label)
	if status == DiplomacySystem.OFFER_PENDING \
			and str(offer.get("sender_country_id", "")) == _engine.get_country_id():
		var resolve_outgoing := Button.new()
		resolve_outgoing.name = "ResolveOutgoingDiplomaticOffer_" + str(offer.offer_id)
		resolve_outgoing.text = "Poproś AI o odpowiedź"
		resolve_outgoing.pressed.connect(_resolve_outgoing_offer.bind(str(offer.offer_id)))
		card.add_child(resolve_outgoing)
	if status == DiplomacySystem.OFFER_PENDING \
			and str(offer.get("recipient_country_id", "")) == _engine.get_country_id():
		var actions := HBoxContainer.new()
		var accept := Button.new()
		accept.name = "AcceptDiplomaticOffer_" + str(offer.offer_id)
		accept.text = "Przyjmij"
		accept.pressed.connect(_respond_to_offer.bind(str(offer.offer_id), DiplomacySystem.OFFER_ACCEPTED))
		actions.add_child(accept)
		var reject := Button.new()
		reject.name = "RejectDiplomaticOffer_" + str(offer.offer_id)
		reject.text = "Odrzuć"
		reject.pressed.connect(_respond_to_offer.bind(str(offer.offer_id), DiplomacySystem.OFFER_REJECTED))
		actions.add_child(reject)
		var counter := Button.new()
		counter.name = "CounterDiplomaticOffer_" + str(offer.offer_id)
		counter.text = "Zaproponuj warunki z formularza"
		counter.pressed.connect(_respond_to_offer.bind(str(offer.offer_id), "COUNTEROFFER"))
		actions.add_child(counter)
		card.add_child(actions)
	_body.add_child(card)


func _respond_to_offer(offer_id: String, response: String) -> void:
	var counter_terms := _terms_from_form() if response == "COUNTEROFFER" else {}
	var result: Dictionary = _engine.respond_to_diplomatic_offer(offer_id, response, counter_terms)
	if not result.get("success", false):
		_feedback.text = _failure_name(str(result.get("reason", "")))
	else:
		var response_text := _response_summary(response, result)
		var ai_response: Dictionary = result.get("recipient_response", {})
		if not ai_response.is_empty():
			response_text += " AI: " + _response_summary(str(ai_response.get("response", "")), ai_response)
		_feedback.text = response_text
	refresh()


func _resolve_outgoing_offer(offer_id: String) -> void:
	var result: Dictionary = _engine.resolve_diplomatic_offer_for_ai(offer_id)
	if not result.get("success", false):
		_feedback.text = _failure_name(str(result.get("reason", "")))
	else:
		_feedback.text = _response_summary(str(result.get("response", "")), result)
	refresh()


func _terms_from_form() -> Dictionary:
	return {
		"agreement_type": DiplomacySystem.AGREEMENT_DEFENSE_PACT,
		"cost_pln": int(_cost_input.value),
		"duration_days": int(_duration_input.value),
		"exit_notice_days": int(_notice_input.value),
		"obligations": DiplomacySystem.obligations_for_type(DiplomacySystem.AGREEMENT_DEFENSE_PACT),
	}


func _add_agreements_section() -> void:
	_add_heading("Umowy i sojusze")
	var agreements: Array[Dictionary] = _engine.get_diplomatic_agreements()
	if agreements.is_empty():
		_add_text("Nie zawarto jeszcze umowy dyplomatycznej.")
		return
	for agreement: Dictionary in agreements:
		var line := Label.new()
		var party_a := _country_name(str(agreement.get("country_a_id", "")))
		var party_b := _country_name(str(agreement.get("country_b_id", "")))
		line.text = "%s · %s — %s · %s → %s · koszt %s" % [
			"Aktywna" if agreement.get("status", "") == DiplomacySystem.AGREEMENT_ACTIVE else "Wygasła",
			party_a, party_b,
			DateFormat.format_date(str(agreement.get("start_date", ""))),
			DateFormat.format_date(str(agreement.get("end_date", ""))),
			Money.exact(int(agreement.get("cost_pln", 0)))]
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_body.add_child(line)
		var notice := Label.new()
		notice.text = "Wypowiedzenie: %d dni · Zobowiązania: %s" % [
			int(agreement.get("exit_notice_days", 0)),
			"; ".join(_obligation_names(agreement.get("obligations", [])))]
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_body.add_child(notice)


func _obligation_names(obligations: Variant) -> Array[String]:
	var result: Array[String] = []
	if obligations is Array:
		for obligation in obligations:
			result.append(_obligation_name(str(obligation)))
	return result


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


func _obligation_name(value: String) -> String:
	match value:
		"annual_security_consultation":
			return "coroczne konsultacje bezpieczeństwa"
		"consult_before_defensive_action":
			return "konsultacja przed działaniem obronnym"
	return value


func _response_summary(response: String, data: Dictionary) -> String:
	match response:
		DiplomacySystem.OFFER_ACCEPTED:
			return "Oferta przyjęta. Umowa weszła w życie; koszt %s został pobrany." % \
				Money.exact(int(data.get("cost_pln", 0)))
		DiplomacySystem.OFFER_REJECTED:
			return "Oferta odrzucona. Zaufanie spadło o 2 punkty."
		"COUNTEROFFER":
			var counter: Dictionary = data.get("counter_offer", {})
			var terms: Dictionary = counter.get("terms", {})
			return "Nadeszła kontrpropozycja: koszt %s, %d dni, wypowiedzenie %d dni. Sprawdź uzasadnienie i odpowiedz poniżej." % [
				Money.exact(int(terms.get("cost_pln", 0))),
				int(terms.get("duration_days", 0)), int(terms.get("exit_notice_days", 0))]
	return "Odpowiedź zapisana."


func _status_name(status: String) -> String:
	match status:
		DiplomacySystem.OFFER_PENDING:
			return "Oczekuje"
		DiplomacySystem.OFFER_COUNTERED:
			return "Skontrowana"
		DiplomacySystem.OFFER_ACCEPTED:
			return "Przyjęta"
		DiplomacySystem.OFFER_REJECTED:
			return "Odrzucona"
	return "Nieznany status"


func _reason_name(reason: String) -> String:
	match reason:
		"scenario_baseline":
			return "wartość początkowa scenariusza"
		"offer_sent":
			return "wysłano ofertę"
		"cost_or_duration_needs_revision":
			return "AI proponuje niższy koszt, krótszy czas lub krótsze wypowiedzenie"
		"mutual_security_benefit":
			return "oczekiwane wzajemne korzyści bezpieczeństwa"
		"insufficient_trust_or_security":
			return "zaufanie lub współpraca bezpieczeństwa są zbyt niskie"
		"cost_exceeds_diplomatic_limit":
			return "koszt przekracza limit akceptowany przez AI"
		"counteroffer_received":
			return "AI przedstawiła kontrpropozycję"
		"agreement_entered_into_force":
			return "umowa weszła w życie"
		"term_completed":
			return "upłynął czas obowiązywania umowy"
		"offer_rejected":
			return "odrzucenie oferty obniżyło zaufanie"
		"responded_by_player":
			return "decyzja gracza"
		"accepted_by_recipient":
			return "przyjęto warunki partnera"
		"rejected_by_recipient":
			return "odrzucono warunki partnera"
		"terms_proposed_for_revision":
			return "zaproponowano zmianę warunków"
	return "odpowiedź: " + reason.replace("_", " ") if not reason.is_empty() else "brak szczegółów"


func _failure_name(reason: String) -> String:
	match reason:
		"invalid_parties":
			return "Nie można wysłać oferty do tego państwa."
		"invalid_terms", "invalid_counter_terms":
			return "Sprawdź koszt, czas trwania i okres wypowiedzenia."
		"insufficient_funds":
			return "Budżet kraju nie wystarcza na ten koszt."
		"already_in_force":
			return "Umowa tego typu już obowiązuje."
		"offer_not_pending":
			return "Na tę ofertę odpowiedziano już wcześniej."
		"not_recipient":
			return "Kraj gracza nie jest adresatem tej oferty."
	return "Operacja dyplomatyczna nie powiodła się (%s)." % reason.replace("_", " ")


func _country_index(country_id: String) -> int:
	for index in _country_select.item_count:
		if str(_country_select.get_item_metadata(index)) == country_id:
			return index
	return -1


func _first_foreign_country_id() -> String:
	return str(_country_select.get_item_metadata(0)) if _country_select.item_count > 0 else ""


func _country_name(country_id: String) -> String:
	var country = _catalog.get_country(country_id) if _catalog != null else null
	return country.name if country != null else country_id


func _is_between(offer: Dictionary, country_a_id: String, country_b_id: String) -> bool:
	return (offer.get("sender_country_id") == country_a_id \
		and offer.get("recipient_country_id") == country_b_id) \
		or (offer.get("sender_country_id") == country_b_id \
		and offer.get("recipient_country_id") == country_a_id)


func _on_country_selected(index: int) -> void:
	if _refreshing:
		return
	_selected_country_id = str(_country_select.get_item_metadata(index))
	_feedback.text = ""
	refresh()


func _on_diplomacy_changed(_state: Dictionary) -> void:
	if visible:
		refresh()


func _queue_viewport_layout() -> void:
	if _layout_viewport_size == Vector2.ZERO or not is_inside_tree():
		return
	call_deferred("_apply_viewport_layout")


func _apply_viewport_layout() -> void:
	if _layout_viewport_size == Vector2.ZERO:
		return
	var safe_top := 8.0
	var safe_bottom := _layout_viewport_size.y - 8.0
	var parent := get_parent()
	if parent != null:
		var top_bar := parent.get_node_or_null("TopBar") as Control
		if is_instance_valid(top_bar) and top_bar.visible:
			safe_top = maxf(safe_top, top_bar.get_global_rect().end.y + 8.0)
		var map_scale := parent.get_node_or_null("MapScaleOverlay") as Control
		if is_instance_valid(map_scale) and map_scale.visible:
			safe_bottom = minf(safe_bottom, map_scale.get_global_rect().position.y - 8.0)
	var factor := maxf(_layout_ui_scale, 0.01)
	var available_height := maxf(0.0, safe_bottom - safe_top)
	var available_width := maxf(0.0, _layout_viewport_size.x - 32.0)
	var panel_size := Vector2(minf(760.0, available_width / factor),
		minf(780.0, available_height / factor))
	position = Vector2((_layout_viewport_size.x - panel_size.x * factor) / 2.0,
		safe_top + (available_height - panel_size.y * factor) / 2.0)
	size = panel_size
