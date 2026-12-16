extends PanelContainer

signal pause_requested
signal speed_requested(speed: int)
signal step_requested

const DateFormat = preload("res://scripts/ui/region_info_view_model.gd")

var _country := Label.new()
var _date := Label.new()
var _budget := Label.new()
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
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	row.add_child(_budget)
	_date.tooltip_text = "Data scenariusza"
	_date.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(_date)
	_pause.text = "Pauza"
	_pause.toggle_mode = true
	_pause.pressed.connect(func() -> void:
		set_paused(not _pause.button_pressed)
		pause_requested.emit()
	)
	row.add_child(_pause)
	_step.text = "+1 dzień"
	_step.pressed.connect(func() -> void: step_requested.emit())
	row.add_child(_step)
	for speed in [1, 2, 4]:
		var button := Button.new()
		button.text = "%d×" % speed
		button.pressed.connect(func() -> void: speed_requested.emit(speed))
		_speeds[speed] = button
		row.add_child(button)
	set_paused(true)
	set_speed(1)
	set_time_controls_enabled(false)


func set_country(country_name: String) -> void:
	_country.text = country_name


func set_investment_budget(_country_id: String, amount: int) -> void:
	_budget.text = "Inwestycje: %s zł" % DateFormat.format_population(amount)
	_budget.tooltip_text = "Budżet inwestycyjny: %s zł" % DateFormat.format_population(amount)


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
