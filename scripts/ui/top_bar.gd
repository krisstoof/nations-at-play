extends PanelContainer

signal pause_requested
signal speed_requested(speed: int)
signal step_requested
signal game_menu_requested
signal investment_reports_requested

const DateFormat = preload("res://scripts/ui/region_info_view_model.gd")

var _country := Label.new()
var _date := Label.new()
var _finance_button := Button.new()
var _investment_reports_button := Button.new()
var _game_menu := Button.new()
var _finance_panel := PopupPanel.new()
var _finance_text := Label.new()
var _finance_reader
var _finance_country := ""
var _pause := Button.new()
var _speeds: Dictionary = {}
var _step := Button.new()
var _enabled := false
var _paused := true


func _ready() -> void:
	var row := HBoxContainer.new()
	add_child(row)
	var globe := TextureRect.new()
	globe.texture = preload("res://assets/ui/globe.svg")
	globe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	globe.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(globe)
	var title := Label.new()
	title.text = "NATIONS AT PLAY"
	title.theme_type_variation = &"Brand"
	row.add_child(title)
	_country.theme_type_variation = &"Secondary"
	row.add_child(_country)
	var game_menu := _game_menu
	game_menu.text = "Menu"
	game_menu.tooltip_text = "Zapis i odczyt gry"
	game_menu.pressed.connect(func() -> void: game_menu_requested.emit())
	row.add_child(game_menu)
	_investment_reports_button.text = "Wyniki inwestycji"
	_investment_reports_button.pressed.connect(func() -> void: investment_reports_requested.emit())
	row.add_child(_investment_reports_button)
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_finance_button.text = "Finanse"
	_finance_button.pressed.connect(_toggle_finance_panel)
	_finance_button.tooltip_text = "Otwórz finanse państwa"
	row.add_child(_finance_button)
	_date.tooltip_text = "Data scenariusza"
	_date.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(_date)
	_finance_panel.size = Vector2i(360, 340)
	_finance_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_finance_text.custom_minimum_size = Vector2(336, 300)
	_finance_panel.add_child(_finance_text)
	add_child(_finance_panel)
	_pause.text = "Pauza"
	_pause.toggle_mode = true
	_pause.pressed.connect(func() -> void:
		if not _enabled:
			_pause.set_pressed_no_signal(_paused)
			return
		set_paused(not _pause.button_pressed)
		pause_requested.emit()
	)
	row.add_child(_pause)
	_step.text = "+1 dzień"
	_step.pressed.connect(func() -> void:
		if _enabled:
			step_requested.emit()
	)
	row.add_child(_step)
	for speed in [1, 2, 4]:
		var button := Button.new()
		button.text = "%d×" % speed
		button.pressed.connect(func() -> void:
			if _enabled:
				speed_requested.emit(speed)
		)
		_speeds[speed] = button
		row.add_child(button)
	set_paused(true)
	set_speed(1)
	set_time_controls_enabled(false)


func set_country(country_name: String) -> void:
	_country.text = country_name


func set_investment_reports_visible(visible: bool) -> void:
	_investment_reports_button.visible = visible


func set_investment_budget(_country_id: String, amount: int) -> void:
	_finance_button.text = "Inwestycje %s zł" % _short_money(amount)
	_finance_button.tooltip_text = "Saldo: %s zł" % DateFormat.format_population(amount)
	if _finance_reader != null:
		_refresh_finances()


func configure_finances(reader, country_id: String) -> void:
	_finance_reader = reader
	_finance_country = country_id
	_refresh_finances()


func _toggle_finance_panel() -> void:
	if _finance_panel.visible:
		_finance_panel.hide()
	else:
		_finance_panel.popup(Rect2i(Vector2i(16, 68), _finance_panel.size))
	_refresh_finances()


func _refresh_finances() -> void:
	if _finance_reader == null:
		return
	var current: Dictionary = _finance_reader.get_current_month_finances(_finance_country)
	var last: Dictionary = _finance_reader.get_last_month_finances(_finance_country)
	var state: Dictionary = _finance_reader.get_country_finances(_finance_country)
	var forecast: int = state.get("daily_investment_forecast_pln", 0)
	_finance_button.text = "Inwestycje %s zł · +%s/d" % [
		_short_money(state.get("investment_budget_pln", 0)), _short_money(forecast)]
	_finance_button.tooltip_text = "Saldo: %s zł\nPrognozowany wpływ: %s zł / dzień" % [
		DateFormat.format_population(state.get("investment_budget_pln", 0)), DateFormat.format_population(forecast)]
	var summary := "FINANSE PAŃSTWA\nBieżący miesiąc (%d dni):\nSaldo otwarcia: %s zł\nWpływy podatkowe: %s zł\nNa inwestycje: %s zł\nWydatki inwestycyjne: %s zł\nZmiana netto: %s zł\nSaldo aktualne: %s zł" % [current.get("days", 0),
		DateFormat.format_population(current.get("opening_balance_pln", 0)),
		DateFormat.format_population(current.get("tax_revenue_pln", 0)),
		DateFormat.format_population(current.get("investment_income_pln", 0)),
		DateFormat.format_population(current.get("investment_expenses_pln", 0)),
		DateFormat.format_population(current.get("net_change_pln", 0)),
		DateFormat.format_population(current.get("closing_balance_pln", 0))]
	if last.is_empty():
		summary += "\n\nOstatni zakończony miesiąc: brak podsumowania."
	else:
		summary += "\n\nOstatni miesiąc (%d dni):\nWpływy podatkowe: %s zł\nNa inwestycje: %s zł · Wydatki: %s zł\nZmiana netto: %s zł\nSaldo: %s → %s zł\nDane: %s" % [
			last.get("days", 0), DateFormat.format_population(last.get("tax_revenue_pln", 0)),
			DateFormat.format_population(last.get("investment_income_pln", 0)),
			DateFormat.format_population(last.get("investment_expenses_pln", 0)),
			DateFormat.format_population(last.get("net_change_pln", 0)),
			DateFormat.format_population(last.get("opening_balance_pln", 0)),
			DateFormat.format_population(last.get("closing_balance_pln", 0)),
			"kompletne" if last.get("complete", false) else "niekompletne"]
	_finance_text.text = summary


func _short_money(amount: int) -> String:
	if amount >= 1_000_000_000:
		return "%.1f mld" % (float(amount) / 1_000_000_000.0)
	if amount >= 1_000_000:
		return "%.1f mln" % (float(amount) / 1_000_000.0)
	return DateFormat.format_population(amount)


func _unhandled_key_input(event: InputEvent) -> void:
	if _finance_panel.visible and event is InputEventKey and event.pressed \
			and not event.echo and event.keycode == KEY_ESCAPE:
		close_finances()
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
	_pause.set_pressed_no_signal(paused)
	_step.disabled = not _enabled or not paused


func set_speed(speed: int) -> void:
	for candidate in _speeds:
		_speeds[candidate].theme_type_variation = &"SelectedButton" if candidate == speed else &""


func set_time_controls_enabled(enabled: bool) -> void:
	_enabled = enabled
	var tooltip := "" if enabled else "Sterowanie czasem niedostępne."
	_pause.disabled = not enabled
	_pause.tooltip_text = "Pauza / wznowienie (Space)" if enabled else tooltip
	_step.disabled = not enabled or not _paused
	_step.tooltip_text = "Następny dzień (N)" if enabled else tooltip
	for button: Button in _speeds.values():
		button.disabled = not enabled
		button.tooltip_text = "Prędkość (1, 2, 3)" if enabled else tooltip
