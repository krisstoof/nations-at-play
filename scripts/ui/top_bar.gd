extends PanelContainer

signal pause_requested
signal speed_adjust_requested(speed: int)
signal step_requested
signal event_requested
signal game_menu_requested
signal event_journal_requested
signal active_investments_requested
signal region_comparison_requested
signal development_program_requested
signal political_assessment_requested
signal diplomacy_requested
signal operational_warfare_requested
signal decision_guide_requested

const Money = preload("res://scripts/ui/finance_format.gd")
const DateFormat = preload("res://scripts/ui/region_info_view_model.gd")
const SpeedConfig = preload("res://scripts/simulation/simulation_speed_config.gd")
const DevelopmentProgram = preload("res://scripts/domain/world/development_program.gd")
const BRAND_LABEL_MIN_WIDTH := 1400.0
const COUNTRY_LABEL_MIN_WIDTH := 1320.0
const EVENT_STATUS_MIN_VIEWPORT_WIDTH := 1400.0
const EVENT_BRAND_COLLAPSE_WIDTH := 1800.0
const NAV_ITEM_DEVELOPMENT_PROGRAM := 101
const NAV_ITEM_POLITICAL_ASSESSMENT := 102
const NAV_ITEM_DIPLOMACY := 103
const NAV_ITEM_OPERATIONAL_WARFARE := 104
const NAV_ITEM_REGION_COMPARISON := 201
const NAV_ITEM_ACTIVE_INVESTMENTS := 202
const NAV_ITEM_EVENT_JOURNAL := 301
const NAV_ITEM_DECISION_GUIDE := 401

var _country := Label.new()
var _brand_title := Label.new()
var _date := Label.new()
var _finance_button := Button.new()
var _navigation_menu_button := Button.new()
var _navigation_menu := PanelContainer.new()
var _navigation_content := VBoxContainer.new()
var _navigation_items: Dictionary = {}
var _game_menu := Button.new()
var _finance_panel := PopupPanel.new()
var _finance_values: Array[Label] = []
var _finance_hints: Array[Label] = []
var _finance_rows: Dictionary = {}
var _finance_content := VBoxContainer.new()
var _finance_reader
var _finance_country := ""
var _finance_refresh_count := 0
var _pause := Button.new()
var _slower := Button.new()
var _speed_label := Label.new()
var _faster := Button.new()
var _current_speed := SpeedConfig.DEFAULT_LEVEL
var _step := Button.new()
var _event_button := Button.new()
var _event_status := Label.new()
var _enabled := false
var _paused := true
var _event_active := false
var _event_available := false
var _event_target: Dictionary = {}
var _event_region_name := ""
var _event_status_is_notice := false
var _event_status_timer := Timer.new()


func _ready() -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	add_child(row)
	var globe := TextureRect.new()
	globe.texture = preload("res://assets/ui/globe.svg")
	globe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	globe.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(globe)
	_brand_title.text = "NATIONS AT PLAY"
	_brand_title.theme_type_variation = &"Brand"
	row.add_child(_brand_title)
	_country.theme_type_variation = &"Secondary"
	row.add_child(_country)
	_navigation_menu_button.text = "Panele"
	_navigation_menu_button.toggle_mode = true
	_navigation_menu_button.add_theme_font_size_override("font_size", 15)
	_navigation_menu_button.icon = preload("res://assets/ui/navigation.svg")
	_navigation_menu_button.tooltip_text = "Panele kraju, regionów i raportów"
	_navigation_menu.name = "NavigationMenu"
	_navigation_menu.z_index = 40
	_navigation_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	_navigation_menu.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_navigation_content.add_theme_constant_override("separation", 3)
	_navigation_content.custom_minimum_size.x = 316
	_navigation_menu.add_child(_navigation_content)
	_build_navigation_menu()
	_navigation_menu.hide()
	_navigation_menu_button.pressed.connect(_toggle_navigation_menu)
	row.add_child(_navigation_menu_button)
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_date.tooltip_text = "Data scenariusza"
	_date.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(_date)
	_pause.text = "▶ Wznów"
	_pause.custom_minimum_size = Vector2(88, 40)
	_pause.add_theme_font_size_override("font_size", 14)
	_pause.pressed.connect(func() -> void:
		if _enabled:
			pause_requested.emit()
	)
	row.add_child(_pause)
	_step.text = "+1 dzień"
	_step.custom_minimum_size.x = 70
	_step.add_theme_font_size_override("font_size", 12)
	_step.pressed.connect(func() -> void:
		if _enabled:
			step_requested.emit()
	)
	row.add_child(_step)
	_slower.text = "−"
	_slower.custom_minimum_size.x = 22
	_slower.pressed.connect(func() -> void:
		if _enabled and _current_speed > 1:
			speed_adjust_requested.emit(_current_speed - 1)
	)
	row.add_child(_slower)
	_speed_label.text = "Pauza · %d" % SpeedConfig.DEFAULT_LEVEL
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speed_label.custom_minimum_size.x = 100
	_speed_label.add_theme_font_size_override("font_size", 10)
	_speed_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_speed_label.theme_type_variation = &"Brand"
	row.add_child(_speed_label)
	_faster.text = "+"
	_faster.custom_minimum_size.x = 22
	_faster.pressed.connect(func() -> void:
		if _enabled and _current_speed < SpeedConfig.MAX_LEVEL:
			speed_adjust_requested.emit(_current_speed + 1)
	)
	row.add_child(_faster)
	_event_button.text = "Do wydarzenia"
	_event_button.toggle_mode = true
	_event_button.pressed.connect(func() -> void:
		if _enabled:
			event_requested.emit()
	)
	row.add_child(_event_button)
	_event_status.custom_minimum_size.x = 220
	_event_status.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_event_status.clip_text = true
	_event_status.add_theme_font_size_override("font_size", 12)
	_event_status.hide()
	row.add_child(_event_status)
	_finance_button.custom_minimum_size = Vector2(310, 46)
	_finance_button.pressed.connect(_toggle_finance_panel)
	row.add_child(_finance_button)
	var game_menu := _game_menu
	game_menu.text = "Menu gry"
	game_menu.custom_minimum_size.x = 92
	game_menu.add_theme_font_size_override("font_size", 14)
	game_menu.tooltip_text = "Menu gry, zapisy i ustawienia kampanii"
	game_menu.icon = preload("res://assets/ui/game_menu.svg")
	game_menu.pressed.connect(func() -> void: game_menu_requested.emit())
	row.add_child(game_menu)
	_navigation_menu_button.add_child(_navigation_menu)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 2)
	columns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	columns.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_finance_button.add_child(columns)
	columns.position = Vector2(6, 0)
	for title_text in ["Dostępne", "Wynik miesiąca", "Prognoza netto"]:
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL | Control.SIZE_SHRINK_BEGIN
		column.mouse_filter = Control.MOUSE_FILTER_PASS
		columns.add_child(column)
		var caption := Label.new()
		caption.text = title_text
		caption.add_theme_font_size_override("font_size", 11)
		caption.mouse_filter = Control.MOUSE_FILTER_PASS
		column.add_child(caption)
		var value := Label.new()
		value.text = "—"
		value.mouse_filter = Control.MOUSE_FILTER_PASS
		column.add_child(value)
		_finance_hints.append(caption)
		_finance_values.append(value)
	columns.minimum_size_changed.connect(func() -> void:
		_finance_button.custom_minimum_size.x = maxf(
			310.0,
			columns.get_combined_minimum_size().x + 12.0
		)
	)
	_finance_panel.size = Vector2i(500, 600)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_finance_panel.add_child(scroll)
	_finance_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_finance_content)
	_build_finance_panel()
	add_child(_finance_panel)
	_event_status_timer.one_shot = true
	_event_status_timer.timeout.connect(_hide_event_status)
	add_child(_event_status_timer)
	set_paused(true)
	set_speed(SpeedConfig.DEFAULT_LEVEL)
	set_time_controls_enabled(false)
	get_viewport().size_changed.connect(_resize_finance_popup)
	get_viewport().size_changed.connect(_update_responsive_layout)
	_update_responsive_layout()


func _update_responsive_layout() -> void:
	if get_viewport() == null:
		return
	var viewport_width: float = get_viewport_rect().size.x
	var narrow_notice := _event_status_is_notice and viewport_width < EVENT_STATUS_MIN_VIEWPORT_WIDTH
	_event_status.custom_minimum_size.x = 168.0 if narrow_notice else 220.0
	_event_status.visible = not _event_status.text.is_empty() \
		and (viewport_width >= EVENT_STATUS_MIN_VIEWPORT_WIDTH or narrow_notice)
	_event_button.visible = not narrow_notice
	var collapse_brand_for_event := _event_status.visible and viewport_width < EVENT_BRAND_COLLAPSE_WIDTH
	_brand_title.visible = viewport_width >= BRAND_LABEL_MIN_WIDTH and not collapse_brand_for_event
	_country.visible = viewport_width >= COUNTRY_LABEL_MIN_WIDTH


func set_country(country_name: String) -> void:
	_country.text = country_name


func set_active_investment_count(count: int) -> void:
	var safe_count := maxi(0, count)
	_navigation_menu_button.text = "Panele (%d)" % safe_count if safe_count > 0 else "Panele"
	_navigation_menu_button.tooltip_text = "Panele kraju, regionów i raportów"
	var investment_item := get_navigation_item_button(NAV_ITEM_ACTIVE_INVESTMENTS)
	if investment_item != null:
		var project_count := _count_word(safe_count, "aktywny projekt", "aktywne projekty", "aktywnych projektów")
		var count_text := "Inwestycje · %d %s" % [safe_count, project_count] \
			if safe_count > 0 else "Inwestycje · brak aktywnych projektów"
		investment_item.text = count_text
		investment_item.tooltip_text = "Przejrzyj %d aktywnych inwestycji" % safe_count \
			if safe_count > 0 else "Otwórz listę inwestycji kraju"
		_navigation_menu_button.tooltip_text = "Panele kraju, regionów i raportów · %d %s" % [
			safe_count, _count_word(safe_count, "aktywna inwestycja", "aktywne inwestycje",
				"aktywnych inwestycji")] if safe_count > 0 else "Panele kraju, regionów i raportów"


func set_development_program(program: Dictionary) -> void:
	var program_item := get_navigation_item_button(NAV_ITEM_DEVELOPMENT_PROGRAM)
	if program_item == null:
		return
	if program.is_empty():
		program_item.text = "Cele rozwoju"
		program_item.tooltip_text = "Opcjonalny program rozwoju kraju"
		return
	var status := "w toku"
	match program.get("status", ""):
		DevelopmentProgram.STATUS_SUCCEEDED:
			status = "osiągnięty"
		DevelopmentProgram.STATUS_EXPIRED:
			status = "termin minął"
		DevelopmentProgram.STATUS_CANCELLED:
			status = "anulowany"
	var title := DevelopmentProgram.template_name(str(program.get("type", "")))
	var progress: float = float(program.get("progress_basis_points", 0)) / 100.0
	program_item.text = "Cele rozwoju · %s" % status
	program_item.tooltip_text = "%s · %s · %.2f%%" % [title, status, progress]


func set_political_assessment(assessment: Dictionary) -> void:
	var metrics: Dictionary = assessment.get("metrics", {})
	var approval: Dictionary = metrics.get("government_approval", {})
	var score: float = float(approval.get("score", 50.0))
	var assessment_item := get_navigation_item_button(NAV_ITEM_POLITICAL_ASSESSMENT)
	if assessment_item != null:
		assessment_item.tooltip_text = \
			"Ocena rządu %.1f/100 pkt · poparcie grup, zaufanie i stabilność" % score


func _build_navigation_menu() -> void:
	_add_navigation_heading("PAŃSTWO")
	_add_navigation_item("res://assets/ui/globe.svg", "Cele rozwoju",
		NAV_ITEM_DEVELOPMENT_PROGRAM, "Program rozwoju kraju")
	_add_navigation_item("res://assets/ui/government.svg", "Ocena polityki",
		NAV_ITEM_POLITICAL_ASSESSMENT, "Poparcie grup, ocena rządu, zaufanie i stabilność")
	_add_navigation_item("res://assets/ui/globe.svg", "Dyplomacja",
		NAV_ITEM_DIPLOMACY, "Relacje bilateralne, oferty i sojusze")
	_add_navigation_item("res://assets/ui/government.svg", "Wojna i generałowie",
		NAV_ITEM_OPERATIONAL_WARFARE, "Rozkazy operacyjne, front, straty i zaopatrzenie")
	_add_navigation_item("res://assets/ui/investment.svg", "Inwestycje · brak aktywnych projektów",
		NAV_ITEM_ACTIVE_INVESTMENTS, "Aktywne projekty w kraju")
	_add_navigation_heading("REGIONY")
	_add_navigation_item("res://assets/ui/administrative.svg", "Porównanie regionów",
		NAV_ITEM_REGION_COMPARISON, "Porównaj wskaźniki województw")
	_add_navigation_heading("RAPORTY")
	_add_navigation_item("res://assets/ui/journal.svg", "Dziennik i raporty",
		NAV_ITEM_EVENT_JOURNAL, "Historia zdarzeń i raporty inwestycji (J)")
	_add_navigation_heading("POMOC")
	_add_navigation_item("res://assets/ui/help.svg", "Pierwsze decyzje",
		NAV_ITEM_DECISION_GUIDE, "Otwórz ponownie przewodnik po decyzjach kampanii")


func _add_navigation_heading(label_text: String) -> void:
	var heading := Label.new()
	heading.text = label_text
	heading.theme_type_variation = &"Heading"
	heading.add_theme_font_size_override("font_size", 12)
	heading.custom_minimum_size = Vector2(300, 22)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_navigation_content.add_child(heading)


func _add_navigation_item(icon_path: String, label: String, item_id: int,
		tooltip: String) -> void:
	var item := Button.new()
	item.name = "NavigationItem%d" % item_id
	item.text = label
	item.icon = load(icon_path)
	item.tooltip_text = tooltip
	item.custom_minimum_size = Vector2(300, 40)
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item.add_theme_font_size_override("font_size", 15)
	item.alignment = HORIZONTAL_ALIGNMENT_LEFT
	item.pressed.connect(_on_navigation_menu_item_pressed.bind(item_id))
	_navigation_content.add_child(item)
	_navigation_items[item_id] = item


func get_navigation_item_button(item_id: int) -> Button:
	return _navigation_items.get(item_id) as Button


func _sync_journal_navigation_badge() -> void:
	var journal_item := get_navigation_item_button(NAV_ITEM_EVENT_JOURNAL)
	if journal_item == null:
		return
	journal_item.text = "Dziennik i raporty"
	journal_item.tooltip_text = "Historia zdarzeń i raporty inwestycji (J)"
	if not _event_available:
		return
	var count := int(_event_target.get("order_count", 0))
	if count > 0:
		journal_item.text = "Dziennik i raporty · %d" % count
		journal_item.tooltip_text = "Nadchodzące zakończenia aktywnych inwestycji: %d · %s" % [
			count, DateFormat.format_date(str(_event_target.get("target_date", "")))]
	else:
		journal_item.text = "Dziennik i raporty · wydarzenie"
		journal_item.tooltip_text = "Dostępne jest nadchodzące wydarzenie inwestycyjne"


func _on_navigation_menu_item_pressed(item_id: int) -> void:
	close_navigation_menu()
	match item_id:
		NAV_ITEM_DEVELOPMENT_PROGRAM:
			development_program_requested.emit()
		NAV_ITEM_POLITICAL_ASSESSMENT:
			political_assessment_requested.emit()
		NAV_ITEM_DIPLOMACY:
			diplomacy_requested.emit()
		NAV_ITEM_OPERATIONAL_WARFARE:
			operational_warfare_requested.emit()
		NAV_ITEM_REGION_COMPARISON:
			region_comparison_requested.emit()
		NAV_ITEM_ACTIVE_INVESTMENTS:
			active_investments_requested.emit()
		NAV_ITEM_EVENT_JOURNAL:
			event_journal_requested.emit()
		NAV_ITEM_DECISION_GUIDE:
			decision_guide_requested.emit()


func close_navigation_menu() -> bool:
	if not _navigation_menu.visible:
		return false
	_navigation_menu.hide()
	_navigation_menu_button.set_pressed_no_signal(false)
	return true


func _toggle_navigation_menu() -> void:
	if close_navigation_menu():
		return
	close_finances()
	_layout_navigation_menu()
	_navigation_menu.show()
	_navigation_menu_button.set_pressed_no_signal(true)


func _layout_navigation_menu() -> void:
	_navigation_menu.size = _navigation_menu.get_combined_minimum_size()
	var menu_top := _navigation_menu_button.size.y + 4.0
	_navigation_menu.offset_left = 0.0
	_navigation_menu.offset_top = menu_top
	_navigation_menu.offset_right = _navigation_menu.size.x
	_navigation_menu.offset_bottom = menu_top + _navigation_menu.size.y


func navigation_menu_is_open() -> bool:
	return _navigation_menu.visible


func navigation_menu_contains_point(point: Vector2) -> bool:
	return _navigation_menu.visible and (_navigation_menu.get_global_rect().has_point(point)
		or _navigation_menu_button.get_global_rect().has_point(point))


func configure_finances(reader, country_id: String) -> void:
	_finance_reader = reader
	_finance_country = country_id
	_refresh_finances()


func _toggle_finance_panel() -> void:
	if _finance_panel.visible:
		_finance_panel.hide()
	else:
		_resize_finance_popup()
		_finance_panel.popup(Rect2i(Vector2i(16, 68), _finance_panel.size))
	_refresh_finances()


func _resize_finance_popup() -> void:
	var viewport_size := get_viewport_rect().size
	_finance_panel.size = Vector2i(mini(500, int(viewport_size.x) - 32), mini(600, int(viewport_size.y) - 70))


func _build_finance_panel() -> void:
	var heading := HBoxContainer.new()
	_finance_content.add_child(heading)
	var title := Label.new()
	title.text = "FINANSE PAŃSTWA"
	title.theme_type_variation = &"Heading"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	var close := Button.new()
	close.text = "Zamknij"
	close.pressed.connect(close_finances)
	heading.add_child(close)
	_add_section("Podsumowanie")
	for key in ["Kraj i okres", "Dostępne środki", "Wynik miesiąca", "Prognozowane wpływy dzienne",
			"Utrzymanie infrastruktury", "Prognozowany bilans ekonomiczny",
			"Zmiana salda po rozliczeniu", "Niedobór utrzymania w prognozie"]:
		_add_finance_row(key)
	_add_section("Bieżący miesiąc")
	for key in ["Stan początkowy", "Środki na inwestycje", "Zwroty inwestycyjne", "Wydatki inwestycyjne",
			"Koszty dyplomatyczne",
			"Utrzymanie należne", "Utrzymanie zapłacone", "Niedobór utrzymania", "Wynik netto",
			"Stan bieżący", "Rozliczone dni", "Rozliczenie"]:
		_add_finance_row(key)
	_add_section("Dochody państwa")
	for key in ["Wpływy podatkowe", "Przekazano na inwestycje", "Prognoza na dzień", "Kompletność danych"]:
		_add_finance_row(key)
	var explanation := Label.new()
	explanation.text = "Do budżetu inwestycyjnego trafia część podatków. Prognoza nie jest zaksięgowanym wpływem. Niedobór utrzymania nie staje się długiem."
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_finance_content.add_child(explanation)
	_add_section("Poprzedni miesiąc")
	for key in ["Okres", "Poprzedni stan początkowy", "Poprzednie wpływy", "Poprzednie zwroty",
			"Poprzednie wydatki inwestycyjne", "Poprzednie koszty dyplomatyczne",
			"Poprzednie utrzymanie należne",
			"Poprzednie utrzymanie zapłacone", "Poprzedni niedobór utrzymania", "Poprzedni wynik",
			"Poprzedni stan końcowy", "Poprzednie podatki", "Poprzednie dni", "Poprzednia kompletność"]:
		_add_finance_row(key)


func _add_section(title: String) -> void:
	_finance_content.add_child(HSeparator.new())
	var label := Label.new()
	label.text = title
	label.theme_type_variation = &"Heading"
	_finance_content.add_child(label)


func _add_finance_row(key: String) -> void:
	var row := HBoxContainer.new()
	_finance_content.add_child(row)
	var label := Label.new()
	label.text = key
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var value := Label.new()
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if key == "Dostępne środki":
		value.add_theme_font_size_override("font_size", 19)
	if key == "Kompletność danych":
		value.custom_minimum_size.x = 200
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(value)
	_finance_rows[key] = value


func _row(key: String, value: String) -> void:
	_finance_rows[key].text = value


func _amount(data: Dictionary, key: String, signed: bool = false) -> String:
	return Money.exact(data[key], signed) if data.has(key) else "Brak danych"


func _refresh_finances() -> void:
	if _finance_reader == null:
		return
	_finance_refresh_count += 1
	var current: Dictionary = _finance_reader.get_current_month_finances(_finance_country)
	var last: Dictionary = _finance_reader.get_last_month_finances(_finance_country)
	var state: Dictionary = _finance_reader.get_country_finances(_finance_country)
	var forecast_available: bool = state.get("forecast_success", false) and (state.get("known_regions", 0) > 0 or state.get("forecast_complete", false))
	var partial: bool = forecast_available and not state.get("forecast_complete", false)
	var forecast: int = state.get("daily_investment_forecast_pln", 0)
	var economic_forecast: Variant = state.get("daily_economic_balance_delta_pln",
		state.get("daily_available_funds_delta_pln"))
	var actual_balance_delta: Variant = state.get("daily_actual_balance_delta_pln")
	var unpaid_maintenance: Variant = state.get("daily_unpaid_maintenance_forecast_pln")
	var budget: Variant = state.get("investment_budget_pln")
	var net: Variant = current.get("net_change_pln")
	_finance_values[0].text = Money.short(budget) if budget != null else "—"
	_finance_values[1].text = Money.short(net, true) if net != null else "—"
	_finance_values[2].text = (Money.short(economic_forecast, true) + "/d" + ("*" if partial else "")) \
		if forecast_available and economic_forecast is int else "—"
	for i in [1, 2]:
		var number: Variant = net if i == 1 else (economic_forecast if forecast_available else null)
		var color := Color("a0a9b5") if number == null else (Color("80c99b") if number > 0 else (Color("ed8585") if number < 0 else Color("e4e6eb")))
		_finance_values[i].add_theme_color_override("font_color", color)
	var coverage := "Dane kompletne" if state.get("forecast_complete", false) else "Prognoza częściowa – dostępne dane dla %d z %d regionów." % [state.get("known_regions", 0), state.get("known_regions", 0) + state.get("unknown_regions", 0)]
	if not forecast_available:
		coverage = "Brak możliwości wyliczenia prognozy."
	var economic_forecast_text: String = Money.exact(economic_forecast, true) + "/d" if economic_forecast is int else "Brak danych"
	var actual_balance_text: String = Money.exact(actual_balance_delta, true) + "/d" if actual_balance_delta is int else "Brak danych"
	var unpaid_maintenance_text: String = Money.exact(unpaid_maintenance) + "/d" if unpaid_maintenance is int else "Brak danych"
	var hints := [
		"Kwota, którą możesz obecnie przeznaczyć na nowe inwestycje.\n%s" % _amount(state, "investment_budget_pln"),
		"Różnica między środkami przekazanymi na inwestycje a wydatkami od początku miesiąca.\n%s" % _amount(current, "net_change_pln", true),
		"Prognozowany bilans ekonomiczny to dzienne wpływy inwestycyjne minus pełne należne utrzymanie infrastruktury.\n%s\nZmiana salda po rozliczeniu, przy obecnie dostępnych środkach: %s\nNiedobór utrzymania przy obecnie dostępnych środkach: %s\n%s" % [
			economic_forecast_text, actual_balance_text, unpaid_maintenance_text, coverage]]
	_finance_button.tooltip_text = "\n".join(hints)
	for i in 3:
		_finance_hints[i].tooltip_text = hints[i]
		_finance_values[i].tooltip_text = hints[i]
	_finance_values[0].add_theme_color_override("font_color", Color("a0a9b5") if budget == null else Color("e4e6eb"))
	var current_period := "Brak danych"
	if current.has("month") and current.has("year"):
		current_period = "%s \u00b7 %02d.%04d" % [_country.text, current.month, current.year]
	_row("Kraj i okres", current_period)
	_row("Dostępne środki", _amount(state, "investment_budget_pln"))
	_row("Wynik miesiąca", _amount(current, "net_change_pln", true))
	_row("Prognozowane wpływy dzienne", Money.exact(forecast, true) + "/d" if forecast_available else "Brak danych")
	var maintenance_forecast: Variant = state.get("daily_infrastructure_maintenance_pln")
	_row("Utrzymanie infrastruktury", Money.exact(maintenance_forecast) + "/d" if maintenance_forecast is int else "Brak danych")
	_row("Prognozowany bilans ekonomiczny", Money.exact(economic_forecast, true) + "/d" if economic_forecast is int else "Brak danych")
	_row("Zmiana salda po rozliczeniu", Money.exact(actual_balance_delta, true) + "/d" if actual_balance_delta is int else "Brak danych")
	_row("Niedobór utrzymania w prognozie", Money.exact(unpaid_maintenance) + "/d" if unpaid_maintenance is int else "Brak danych")
	_row("Stan początkowy", _amount(current, "opening_balance_pln"))
	_row("Środki na inwestycje", _amount(current, "investment_income_pln"))
	_row("Zwroty inwestycyjne", _amount(current, "investment_refunds_pln"))
	_row("Wydatki inwestycyjne", _amount(current, "investment_expenses_pln"))
	_row("Koszty dyplomatyczne", _amount(current, "diplomatic_expenses_pln"))
	_row("Utrzymanie należne", _amount(current, "infrastructure_maintenance_due_pln"))
	_row("Utrzymanie zapłacone", _amount(current, "infrastructure_maintenance_paid_pln"))
	_row("Niedobór utrzymania", _amount(current, "infrastructure_maintenance_unpaid_pln"))
	_row("Wynik netto", _amount(current, "net_change_pln", true))
	_row("Stan bieżący", _amount(state, "investment_budget_pln"))
	_row("Rozliczone dni", str(current.get("days", "—")))
	_row("Rozliczenie", ("kompletne" if current.get("complete", false) else "niekompletne") if not current.is_empty() else "Brak danych")
	_row("Wpływy podatkowe", _amount(current, "tax_revenue_pln"))
	_row("Przekazano na inwestycje", _amount(current, "investment_income_pln"))
	_row("Prognoza na dzień", Money.exact(forecast, true) + "/d" if forecast_available else "Brak danych")
	_row("Kompletność danych", coverage)
	_row("Okres", "%02d.%04d" % [last.month, last.year] if not last.is_empty() else "Brak zakończonego miesiąca.")
	for pair in [["Poprzedni stan początkowy", "opening_balance_pln"],
		["Poprzednie wpływy", "investment_income_pln"],
		["Poprzednie zwroty", "investment_refunds_pln"],
		["Poprzednie wydatki inwestycyjne", "investment_expenses_pln"],
		["Poprzednie koszty dyplomatyczne", "diplomatic_expenses_pln"],
		["Poprzednie utrzymanie należne", "infrastructure_maintenance_due_pln"],
		["Poprzednie utrzymanie zapłacone", "infrastructure_maintenance_paid_pln"],
		["Poprzedni niedobór utrzymania", "infrastructure_maintenance_unpaid_pln"],
		["Poprzedni wynik", "net_change_pln"], ["Poprzedni stan końcowy", "closing_balance_pln"],
		["Poprzednie podatki", "tax_revenue_pln"]]:
		_row(pair[0], _amount(last, pair[1], pair[1] == "net_change_pln"))
	_row("Poprzednie dni", str(last.get("days", "—")))
	_row("Poprzednia kompletność", ("kompletne" if last.get("complete", false) else "niekompletne") if not last.is_empty() else "—")


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.keycode != KEY_ESCAPE:
		return
	if close_navigation_menu() or close_finances():
		get_viewport().set_input_as_handled()


func close_finances() -> bool:
	if not _finance_panel.visible:
		return false
	_finance_panel.hide()
	return true




func set_game_date(iso_date: String) -> void:
	_date.text = DateFormat.format_date(iso_date)


func set_paused(paused: bool) -> void:
	_paused = paused
	_pause.text = "▶ Wznów" if paused else "Ⅱ Wstrzymaj"
	_pause.tooltip_text = _pause_action_tooltip() if _enabled else ""
	_step.disabled = not _enabled or not paused
	_refresh_clock_status()


func set_speed(speed: int) -> void:
	if not SpeedConfig.is_valid_level(speed):
		return
	_current_speed = speed
	_refresh_clock_status()
	_slower.disabled = not _enabled or speed <= 1
	_faster.disabled = not _enabled or speed >= SpeedConfig.MAX_LEVEL
	_slower.tooltip_text = "Wolniej · %s" % _speed_tooltip(maxi(1, speed - 1))
	_faster.tooltip_text = "Szybciej · %s" % _speed_tooltip(mini(SpeedConfig.MAX_LEVEL, speed + 1))


func _refresh_clock_status() -> void:
	_speed_label.text = "Pauza · %d" % _current_speed if _paused else "Tempo · %d" % _current_speed
	_speed_label.tooltip_text = _speed_tooltip(_current_speed)


func set_event_target(target: Dictionary, region_name: String = "") -> void:
	_event_target = target.duplicate(true)
	_event_region_name = region_name
	_event_available = bool(target.get("available", false))
	_sync_journal_navigation_badge()
	_sync_event_button()


func set_event_scroll(active: bool, target: Dictionary = {}, region_name: String = "",
		message: String = "") -> void:
	_event_active = active
	if active:
		_event_status_is_notice = false
		_event_status_timer.stop()
		_event_target = target.duplicate(true)
		_event_region_name = region_name
		_event_available = bool(target.get("available", false))
		_sync_journal_navigation_badge()
		_sync_event_button()
		_event_status.text = _event_scroll_status(target)
		_event_status.tooltip_text = _event_description(target, region_name)
		_event_status.visible = get_viewport_rect().size.x >= EVENT_STATUS_MIN_VIEWPORT_WIDTH
		_update_responsive_layout()
		return
	_sync_event_button()
	if not message.is_empty():
		_event_status_is_notice = true
		_event_status.text = message
		_event_status.tooltip_text = message
		_event_status.visible = get_viewport_rect().size.x >= EVENT_STATUS_MIN_VIEWPORT_WIDTH
		if not _event_status.visible:
			_event_button.tooltip_text = message
		_update_responsive_layout()
		_event_status_timer.start(4.0)
	else:
		clear_event_status()


func clear_event_status() -> void:
	_event_status_timer.stop()
	_event_status_is_notice = false
	_event_status.text = ""
	_event_status.tooltip_text = ""
	_event_status.hide()
	_update_responsive_layout()


func _hide_event_status() -> void:
	if not _event_active and is_instance_valid(_event_status):
		_event_status_is_notice = false
		_event_status.hide()
		_event_status.text = ""
		_event_status.tooltip_text = ""
		_update_responsive_layout()


func _event_description(target: Dictionary, region_name: String, compact: bool = false) -> String:
	var region := region_name if not region_name.is_empty() else str(target.get("region_id", ""))
	var region_ids: Array = target.get("region_ids", [])
	if region.is_empty():
		if region_ids.size() == 1:
			region = str(region_ids[0])
		elif region_ids.size() > 1:
			var region_word := "reg." if compact else _count_word(region_ids.size(), "region", "regiony", "regionów")
			region = "%d %s" % [region_ids.size(), region_word]
	var date: String = DateFormat.format_date(str(target.get("target_date", "")))
	var days := int(target.get("days_remaining", 0))
	var count := int(target.get("order_count", 0))
	var project_text := "proj." if compact else _count_word(count, "projekt", "projekty", "projektów")
	var days_text := "%d d." % days if compact else "%d dni" % days
	var location := "%s · " % region if not region.is_empty() else ""
	return "%s%s · %s · %d %s" % [location, date, days_text, count, project_text]


func _event_scroll_status(target: Dictionary) -> String:
	var date: String = DateFormat.format_date(str(target.get("target_date", "")))
	var days := int(target.get("days_remaining", 0))
	var count := int(target.get("order_count", 0))
	return "%s · %d d. · %d proj." % [date, days, count]


func _count_word(count: int, singular: String, few: String, many: String) -> String:
	if count == 1:
		return singular
	var last_two_digits := posmod(count, 100)
	return few if posmod(count, 10) in [2, 3, 4] and last_two_digits not in [12, 13, 14] else many


func set_time_controls_enabled(enabled: bool) -> void:
	_enabled = enabled
	var tooltip := "" if enabled else "Sterowanie czasem niedostępne."
	_pause.disabled = not enabled
	_pause.tooltip_text = _pause_action_tooltip() if enabled else tooltip
	_step.disabled = not enabled or not _paused
	_step.tooltip_text = "Następny dzień (N)" if enabled else tooltip
	_slower.disabled = not enabled or _current_speed <= 1
	_faster.disabled = not enabled or _current_speed >= SpeedConfig.MAX_LEVEL
	_slower.tooltip_text = "Wolniej · %s" % _speed_tooltip(maxi(1, _current_speed - 1)) if enabled else tooltip
	_faster.tooltip_text = "Szybciej · %s" % _speed_tooltip(mini(SpeedConfig.MAX_LEVEL, _current_speed + 1)) if enabled else tooltip
	_refresh_clock_status()
	_speed_label.tooltip_text = _speed_tooltip(_current_speed) if enabled else tooltip
	_sync_event_button()


func _pause_action_tooltip() -> String:
	return "Wznów symulację (Space)" if _paused else "Wstrzymaj symulację (Space)"


func _speed_tooltip(speed: int) -> String:
	return SpeedConfig.tooltip(speed, _speed_shortcut_label(speed))


func _speed_shortcut_label(speed: int) -> String:
	var action_id := "time_speed_%d" % speed
	if not InputMap.has_action(action_id):
		return ""
	for event in InputMap.action_get_events(action_id):
		if event is InputEventKey:
			var key_event := event as InputEventKey
			var keycode: int = key_event.physical_keycode if key_event.physical_keycode > 0 else key_event.keycode
			if keycode > 0:
				return OS.get_keycode_string(keycode)
	return ""


func _sync_event_button() -> void:
	_event_button.disabled = not _enabled or not (_event_available or _event_active)
	_event_button.button_pressed = _event_active
	_event_button.theme_type_variation = &"SelectedButton" if _event_active else &"Button"
	if _event_active:
		_event_button.text = "Zatrzymaj"
		_event_button.tooltip_text = "Zatrzymaj przewijanie do wydarzenia (E lub Escape): %s" % \
			_event_description(_event_target, _event_region_name)
	elif _event_available:
		_event_button.text = "Do wydarzenia"
		_event_button.tooltip_text = "Przewiń do najbliższego ukończenia (E): %s" % \
			_event_description(_event_target, _event_region_name)
	else:
		_event_button.text = "Do wydarzenia"
		_event_button.tooltip_text = "Brak aktywnych inwestycji do ukończenia (E)." if _enabled \
			else "Sterowanie czasem niedostępne."
