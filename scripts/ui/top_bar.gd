extends PanelContainer

signal pause_requested
signal speed_requested(speed: int)

const DateFormat = preload("res://scripts/ui/region_info_view_model.gd")

@export var scenario_start_date := "2025-01-01"
var _country := Label.new()
var _date := Label.new()
var _pause := Button.new()
var _speeds: Dictionary = {}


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
	for speed in [1, 2, 4]:
		var button := Button.new()
		button.text = "%d×" % speed
		button.pressed.connect(func() -> void: speed_requested.emit(speed))
		_speeds[speed] = button
		row.add_child(button)
	set_game_date(scenario_start_date)
	set_paused(true)
	set_speed(1)
	set_time_controls_enabled(false)


func set_country(country_name: String) -> void:
	_country.text = country_name


func set_game_date(iso_date: String) -> void:
	_date.text = DateFormat.format_date(iso_date)


func set_paused(paused: bool) -> void:
	_pause.set_pressed_no_signal(paused)


func set_speed(speed: int) -> void:
	for candidate in _speeds:
		_speeds[candidate].theme_type_variation = &"SelectedButton" if candidate == speed else &""


func set_time_controls_enabled(enabled: bool) -> void:
	var tooltip := "" if enabled else "Sterowanie czasem będzie dostępne po wdrożeniu zegara."
	_pause.disabled = not enabled
	_pause.tooltip_text = tooltip
	for button: Button in _speeds.values():
		button.disabled = not enabled
		button.tooltip_text = tooltip
