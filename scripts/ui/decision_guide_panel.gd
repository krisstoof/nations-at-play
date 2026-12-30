extends PanelContainer

signal compare_regions_requested
signal investment_quote_requested(region_id: String, type_id: String, scale_id: String)
signal active_investments_requested
signal event_journal_requested
signal monthly_report_requested

const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const STEP_TITLES: Array[String] = [
	"Stan kraju i regionu",
	"Sygnały i potrzeby",
	"Wycena i alternatywy",
	"Decyzja i postęp",
	"Rozliczenie i kolejny ruch",
]

var _context: Dictionary = {}
var _step := 0
var _intro := false
var _step_label: Label
var _heading: Label
var _body: Label
var _action_button: Button
var _previous_button: Button
var _next_button: Button
var _dismiss_button: Button
var _action_kind := ""


func _ready() -> void:
	name = "DecisionGuidePanel"
	z_index = 36
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.x = 280.0
	_build_panel()
	hide()


func _build_panel() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "Pierwsze decyzje"
	title.theme_type_variation = &"Heading"
	title.add_theme_font_size_override("font_size", 19)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := Button.new()
	close_button.name = "CloseDecisionGuideButton"
	close_button.text = "×"
	close_button.tooltip_text = "Zamknij pomoc. Czas gry działa dalej."
	close_button.custom_minimum_size = Vector2(40, 40)
	close_button.pressed.connect(close_panel)
	header.add_child(close_button)

	_step_label = Label.new()
	_step_label.theme_type_variation = &"Secondary"
	_step_label.add_theme_font_size_override("font_size", 13)
	_step_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_step_label)

	_heading = Label.new()
	_heading.add_theme_font_size_override("font_size", 17)
	_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_heading)

	var scroll := ScrollContainer.new()
	scroll.name = "DecisionGuideBodyScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	_body = Label.new()
	_body.name = "DecisionGuideBody"
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_font_size_override("font_size", 14)
	scroll.add_child(_body)

	_action_button = Button.new()
	_action_button.name = "DecisionGuideActionButton"
	_action_button.custom_minimum_size.y = 42.0
	_action_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_action_button.pressed.connect(_on_action_pressed)
	column.add_child(_action_button)

	var navigation := HBoxContainer.new()
	navigation.add_theme_constant_override("separation", 6)
	column.add_child(navigation)
	_previous_button = Button.new()
	_previous_button.name = "DecisionGuidePreviousButton"
	_previous_button.text = "Wstecz"
	_previous_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_previous_button.pressed.connect(_go_previous)
	navigation.add_child(_previous_button)
	_next_button = Button.new()
	_next_button.name = "DecisionGuideNextButton"
	_next_button.text = "Dalej"
	_next_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_next_button.pressed.connect(_go_next)
	navigation.add_child(_next_button)

	_dismiss_button = Button.new()
	_dismiss_button.name = "DecisionGuideDismissButton"
	_dismiss_button.text = "Pomiń pomoc"
	_dismiss_button.tooltip_text = "Zamknij pomoc; możesz otworzyć ją ponownie z menu Panele."
	_dismiss_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dismiss_button.pressed.connect(close_panel)
	column.add_child(_dismiss_button)


func show_introduction(context: Dictionary) -> void:
	_context = context.duplicate(true)
	_step = 0
	_intro = true
	_refresh()
	show()


func open_help(context: Dictionary = {}, reset_to_start: bool = false) -> void:
	if not context.is_empty():
		_context = context.duplicate(true)
	_intro = false
	if reset_to_start:
		_step = 0
	_refresh()
	show()


func set_context(context: Dictionary) -> void:
	_context = context.duplicate(true)
	if visible:
		_refresh()


func close_panel() -> void:
	hide()


func get_step_index() -> int:
	return _step


func is_introduction() -> bool:
	return _intro


func get_body_text() -> String:
	return _body.text if _body != null else ""


func get_action_button() -> Button:
	return _action_button


func get_dismiss_button() -> Button:
	return _dismiss_button


func _refresh() -> void:
	if _intro:
		_step_label.text = "Opcjonalne wprowadzenie"
		_heading.text = "Zobacz drogę od sygnału do kolejnej decyzji"
		_body.text = "Pomoc czyta dane bieżącej kampanii. Nie wybiera regionu, typu ani skali i nie zatwierdza wydatku. Nie zmienia też pauzy ani tempa. Możesz ją pominąć i wrócić do niej później przez Panele → Pierwsze decyzje."
		_action_kind = "begin"
		_action_button.text = "Pokaż przewodnik"
		_action_button.show()
		_previous_button.hide()
		_next_button.hide()
		_dismiss_button.text = "Pomiń wprowadzenie"
		return

	_previous_button.show()
	_next_button.show()
	_step_label.text = "Krok %d z %d" % [_step + 1, STEP_TITLES.size()]
	_heading.text = STEP_TITLES[_step]
	_body.text = _step_body(_step)
	_previous_button.disabled = _step == 0
	_next_button.text = "Od początku" if _step == STEP_TITLES.size() - 1 else "Dalej"
	_dismiss_button.text = "Zamknij pomoc"
	_configure_action()


func _step_body(step: int) -> String:
	match step:
		0:
			return _country_and_region_text()
		1:
			return _signals_text()
		2:
			return _quote_text()
		3:
			return _decision_and_progress_text()
		_:
			return _monthly_result_text()


func _country_and_region_text() -> String:
	var country_name := _text_value("country_name", "Bieżące państwo")
	var current_date := _text_value("current_date", "Brak daty")
	var budget: Variant = _context.get("investment_budget_pln")
	var lines: Array[String] = [
		"Państwo: %s · data scenariusza: %s." % [country_name, current_date],
		"Dostępna pula inwestycyjna: %s." % _money_text(budget),
		"Region, projekt, skala i moment decyzji należą do Ciebie.",
	]
	var region_name := _text_value("region_name", "")
	if region_name.is_empty():
		lines.append("Nie wybrano regionu. Kliknięcie regionu pokazuje jego dane i samo nie wydaje środków.")
		lines.append("Możesz też porównać regiony. Jeśli wybrany obszar nie ma danych, nie traktuj braku jako zera.")
		return "\n".join(lines)

	lines.append("Zaznaczenie: %s." % region_name)
	var summary := _text_value("region_summary", "")
	if summary.is_empty():
		lines.append("Brak danych do podsumowania tego obszaru. Możesz wybrać inny region albo sprawdzić dane kraju.")
	else:
		lines.append(summary)
	if not bool(_context.get("region_manageable", false)):
		lines.append("Ten obszar nie jest dostępny do zarządzania w tej kampanii. Porównanie regionów pokaże dostępne cele.")
	return "\n".join(lines)


func _signals_text() -> String:
	var lines: Array[String] = []
	var signals: Variant = _context.get("regional_signals", [])
	if signals is Array and not signals.is_empty():
		lines.append("Bieżące sygnały z gry:")
		for signal_text: Variant in signals:
			if signal_text is String and not signal_text.strip_edges().is_empty():
				lines.append("• " + signal_text)
		lines.append("Sygnał opisuje wykryty warunek. Nie wybiera projektu ani nie dowodzi przyczyny.")
	else:
		lines.append("Brak aktywnego sygnału powiązanego z aktualnym wyborem. To samo w sobie nie oznacza braku potrzeb.")
		lines.append("Porównaj dostępne wskaźniki lub wróć później. Nie musisz czekać na zamknięcie miesiąca.")
	lines.append("Cel dalszych działań wybierasz sam; sygnał jest odczytem stanu, nie poleceniem.")
	if bool(_context.get("region_missing_data", false)):
		lines.append("Dla części danych regionu widnieje „Brak danych”. Nie zastępuj tej informacji wartością zero ani domyśloną przyczyną.")
	lines.append(_political_group_reactions_text())
	return "\n".join(lines)


func _political_group_reactions_text() -> String:
	var groups: Variant = _context.get("political_groups", [])
	if not groups is Array or groups.is_empty():
		return "Ocena reakcji grup społecznych: brak danych w tej kampanii."
	var lines: Array[String] = ["Reakcje społeczne z bieżącego modelu:"]
	var has_reaction := false
	for group_value: Variant in groups:
		if not group_value is Dictionary:
			continue
		var group: Dictionary = group_value
		var group_name := str(group.get("name", "Grupa społeczna"))
		var region_name := str(group.get("region_name", ""))
		var identity := group_name if region_name.is_empty() \
			else "%s · %s" % [group_name, region_name]
		var reason := str(group.get("support_reason", "")).strip_edges()
		if reason.is_empty():
			reason = str(group.get("support_source", group.get("source", ""))).strip_edges()
		if reason.is_empty():
			continue
		var label := "Bez dodatkowej reakcji na wybór"
		if reason.contains("+6 pkt"):
			label = "Zyskują w modelu"
		elif reason.contains("blokuje") or reason.contains("-6 pkt") or reason.contains("−6 pkt"):
			label = "Mogą być niezadowoleni w modelu"
		lines.append("%s: %s · %s" % [label, identity, reason])
		has_reaction = true
	if not has_reaction:
		return "Ocena reakcji grup społecznych: brak danych w tej kampanii."
	lines.append("Ocena modelowa, nie sondaż.")
	return "\n".join(lines)


func _quote_text() -> String:
	var snapshot := _quote_snapshot()
	if snapshot.is_empty():
		if bool(_context.get("region_manageable", false)):
			return "W oknie Inwestycje możesz porównać Transport, Tereny inwestycyjne i Mieszkalnictwo w skalach Mała, Średnia i Duża. Każdy wariant ma własną wycenę kosztu, terminu, efektu, utrzymania i zmiany netto. Otwórz wycenę zaznaczonego regionu; szczegółowe rozbicie jest opcjonalne."
		return "Wybierz region dostępny w tej kampanii, a potem otwórz Inwestycje. Jeśli brakuje danych lub region nie podlega zarządzaniu, porównaj inny region albo pomiń ten krok."

	var quote: Dictionary = snapshot.get("quote", {})
	var lines: Array[String] = [
		"Wycena: %s · skala %s." % [
			_text_value_from(snapshot, "project_type_name", "Projekt"),
			_text_value_from(snapshot, "scale_name", "Brak skali")],
		"Pozostałe typy i skale możesz porównać w tym samym oknie; pomoc nie podmienia wariantu.",
		"Koszt jednorazowy: %s." % _money_text(quote.get("cost_pln")),
		"Termin: %s (%s dni)." % [
			_date_text(str(quote.get("end_date", ""))),
			str(quote.get("duration_days", "Brak danych"))],
		"Efekt po ukończeniu: %s." % _text_value_from(snapshot, "effect_text", "Brak danych"),
		"Zmiana dzienna: produkcja %s · podatki %s · wpływ do puli %s." % [
			_daily_money_delta_text(quote.get("production_delta_pln")),
			_daily_money_delta_text(quote.get("tax_delta_pln")),
			_daily_money_delta_text(quote.get("investment_delta_pln"))],
		"Dodatkowe utrzymanie: %s · prognozowana zmiana dostępnych środków: %s." % [
			_daily_money_delta_text(quote.get("daily_maintenance_delta_pln")),
			_daily_money_delta_text(quote.get("daily_available_funds_delta_pln"))],
	]
	if quote.get("budget_pln") is int:
		lines.append("Dostępna pula inwestycyjna przed zleceniem: %s." % _money_text(quote.get("budget_pln")))
	if quote.get("balance_after_pln") is int:
		lines.append("Dostępne środki po zleceniu: %s." % _money_text(quote.get("balance_after_pln")))
	if bool(quote.get("available", false)):
		lines.append("Ta wycena jest dostępna. Szczegóły prognozy możesz rozwinąć w tym samym oknie.")
	else:
		var reason := _text_value_from(snapshot, "reason_text", "nieprawidłowe dane")
		lines.append("Ta wycena jest niedostępna: %s. Możesz wybrać inną skalę lub region albo zrezygnować." % reason)
	return "\n".join(lines)


func _decision_and_progress_text() -> String:
	var snapshot := _quote_snapshot()
	if not snapshot.is_empty():
		var quote: Dictionary = snapshot.get("quote", {})
		if bool(quote.get("available", false)):
			return "Kliknięcie „Rozpocznij inwestycję” wysyła istniejące polecenie i ponownie sprawdza warunki. Zamknięcie okna niczego nie zleca. Możesz zatwierdzić, wrócić do porównania albo nie podejmować teraz działania."
		return "Nie można zlecić tego wariantu: %s. Zmień skalę lub region, wróć do porównania albo pomiń krok. Pomoc nie podmienia wyboru." % _text_value_from(snapshot, "reason_text", "brak dostępnej wyceny")

	var orders: Array = _active_orders()
	if orders.is_empty():
		return "Nie ma aktywnego zlecenia. Możesz otworzyć wycenę, jeśli chcesz zdecydować o projekcie, albo pominąć ten krok. Nie trzeba uruchamiać zegara ani wydawać środków."

	var lines: Array[String] = ["Postęp pochodzi z bieżących zleceń kampanii:"]
	for index in mini(orders.size(), 3):
		var order: Dictionary = orders[index]
		var region_name := _text_value_from(order, "region_name", "Region")
		var scale_name := _order_scale_name(str(order.get("investment_scale", "")))
		var completed := int(order.get("completed_days", 0))
		var duration := int(order.get("duration_days", 0))
		var remaining := maxi(0, duration - completed)
		lines.append("• %s · %s · %d/%d dni, pozostało %d · koniec %s." % [
			region_name, "%s · %s skala" % [
				_order_type_name(str(order.get("investment_type_id", ""))), scale_name],
			completed, duration, remaining,
			_date_text(str(order.get("end_date", "")))])
	lines.append("Panel Inwestycje i dziennik pokazują aktualny postęp oraz wynik po ukończeniu.")
	return "\n".join(lines)


func _monthly_result_text() -> String:
	var lines: Array[String] = []
	if bool(_context.get("monthly_report_available", false)):
		var end_date := _text_value("month_end_date", "ostatnie rozliczenie")
		lines.append("Dostępny jest raport po zamknięciu miesiąca kończącego się %s." % end_date)
		lines.append("Porównaj wynik z wcześniejszą wyceną. Zmiana kraju może obejmować też podatki, migrację i inne zlecenia; raport rozdziela dostępne składowe.")
	else:
		lines.append("Nie ma jeszcze zamkniętego miesiąca w tej kampanii. Raport pojawi się po rozliczeniu miesiąca.")
		lines.append("Nie musisz czekać ani zmieniać tempa. Możesz przejść do porównania regionów lub zamknąć pomoc.")
	var completion := _text_value("latest_completion_text", "")
	if not completion.is_empty():
		lines.append("Ostatni wynik projektu: %s." % completion)
	return "\n".join(lines)


func _configure_action() -> void:
	_action_kind = ""
	_action_button.hide()
	match _step:
		0, 1:
			_set_action("Porównaj regiony", "compare")
		2:
			if bool(_context.get("region_manageable", false)):
				_set_action("Otwórz wycenę", "quote")
			else:
				_set_action("Porównaj regiony", "compare")
		3:
			if not _active_orders().is_empty():
				_set_action("Otwórz aktywne inwestycje", "active")
			elif bool(_context.get("region_manageable", false)):
				_set_action("Otwórz wycenę", "quote")
			else:
				_set_action("Otwórz dziennik", "journal")
		4:
			if bool(_context.get("monthly_report_available", false)):
				_set_action("Otwórz raport miesięczny", "monthly")
			else:
				_set_action("Otwórz dziennik", "journal")


func _set_action(label: String, kind: String) -> void:
	_action_kind = kind
	_action_button.text = label
	_action_button.show()


func _on_action_pressed() -> void:
	var kind := _action_kind
	var region_id := _text_value("region_id", "")
	var quote_snapshot := _quote_snapshot()
	hide()
	match kind:
		"begin":
			_intro = false
			_step = 0
			_refresh()
			show()
		"compare":
			compare_regions_requested.emit()
		"quote":
			investment_quote_requested.emit(region_id,
				_text_value_from(quote_snapshot, "project_type_id", ""),
				_text_value_from(quote_snapshot, "scale_id", ""))
		"active":
			active_investments_requested.emit()
		"journal":
			event_journal_requested.emit()
		"monthly":
			monthly_report_requested.emit()
		_:
			show()


func _go_previous() -> void:
	_intro = false
	_step = maxi(0, _step - 1)
	_refresh()


func _go_next() -> void:
	_intro = false
	_step = (_step + 1) % STEP_TITLES.size()
	_refresh()


func _quote_snapshot() -> Dictionary:
	var value: Variant = _context.get("quote_snapshot", {})
	return value if value is Dictionary else {}


func _active_orders() -> Array:
	var value: Variant = _context.get("active_orders", [])
	return value if value is Array else []


func _money_text(value: Variant) -> String:
	return "%s zł" % Formatter.format_population(value) if value is int else "Brak danych"


func _daily_money_delta_text(value: Variant) -> String:
	if not value is int:
		return "Brak danych"
	var amount := Formatter.format_population(value)
	if value > 0:
		amount = "+" + amount
	return "%s zł/d" % amount


func _date_text(value: String) -> String:
	var formatted := Formatter.format_date(value)
	return formatted if not formatted.is_empty() else "Brak danych"


func _text_value(key: String, fallback: String) -> String:
	return _text_value_from(_context, key, fallback)


func _text_value_from(source: Dictionary, key: String, fallback: String) -> String:
	var value := str(source.get(key, fallback)).strip_edges()
	return value if not value.is_empty() else fallback


func _order_type_name(type_id: String) -> String:
	return {
		"TRANSPORT": "Transport",
		"ECONOMIC_SITE": "Tereny inwestycyjne",
		"HOUSING": "Mieszkalnictwo",
	}.get(type_id, "Inwestycja")


func _order_scale_name(scale_id: String) -> String:
	return {"SMALL": "Mała", "MEDIUM": "Średnia", "LARGE": "Duża"}.get(scale_id, "Nieznana")
