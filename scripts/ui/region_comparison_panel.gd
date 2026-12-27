extends PanelContainer
class_name RegionComparisonPanel

signal show_region_requested(region_id: String)
signal investment_requested(region_id: String, preferred_type_id: String, preferred_scale_id: String)

const ViewModel = preload("res://scripts/ui/region_comparison_view_model.gd")
const Money = preload("res://scripts/ui/finance_format.gd")
const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const Calendar = preload("res://scripts/simulation/simulation_calendar.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")

const SCALE_OPTIONS := ["SMALL", "MEDIUM", "LARGE"]
const STATUS_GREEN := Color(0.36, 0.88, 0.58)
const STATUS_YELLOW := Color(0.96, 0.77, 0.32)
const STATUS_RED := Color(0.96, 0.38, 0.34)
const STATUS_BLUE := Color(0.43, 0.67, 1.0)

const COLUMN_WIDTHS := {
	"region_name": 175.0,
	"population_people": 145.0,
	"infrastructure_index": 90.0,
	"daily_production_pln": 155.0,
	"production_per_capita_pln": 125.0,
	"daily_tax_revenue_pln": 125.0,
	"available_housing_people": 180.0,
	"last_month_net_migration": 135.0,
	"advisor": 420.0,
}

var _reader
var _catalog
var _country_id := ""
var _rows: Array[Dictionary] = []
var _row_buttons: Dictionary = {}
var _investment_buttons: Dictionary = {}
var _advisor_labels_by_region: Dictionary = {}
var _sort_buttons: Dictionary = {}
var _sort_key := "population_people"
var _ascending := false
var _advisor_priority := ViewModel.PRIORITY_PRODUCTION
var _advisor_scale := ViewModel.DEFAULT_SCALE
var _refresh_queued := false
var _data_dirty := true
var _refresh_count := 0
var _program_context_signature := ""
var _last_budget_affordable := false
var _budget_state_initialized := false
var _content := VBoxContainer.new()
var _comparison_scroll: ScrollContainer
var _table := VBoxContainer.new()
var _empty_message := Label.new()
var _period_label := Label.new()
var _priority_option := OptionButton.new()
var _scale_option := OptionButton.new()
var _program_context := Label.new()
var _advisor_summary := Label.new()


func _ready() -> void:
	custom_minimum_size = Vector2(1120, 480)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	var heading := HBoxContainer.new()
	var title := Label.new()
	title.text = "PORÓWNAJ WOJEWÓDZTWA"
	title.theme_type_variation = &"Heading"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	var close_button := Button.new()
	close_button.text = "Zamknij"
	close_button.pressed.connect(close_panel)
	heading.add_child(close_button)
	column.add_child(heading)
	var explanation := Label.new()
	explanation.text = "Gospodarka jest modelem scenariusza, nie PKB ani danymi o realnym bezrobociu. Zmiany ludności i produkcji pochodzą z zamkniętych miesięcy."
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	explanation.theme_type_variation = &"Secondary"
	column.add_child(explanation)
	var advisor_controls := HBoxContainer.new()
	advisor_controls.add_theme_constant_override("separation", 8)
	var priority_label := Label.new()
	priority_label.text = "Priorytet doradcy"
	priority_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	advisor_controls.add_child(priority_label)
	_priority_option.name = "AdvisorPriority"
	_priority_option.custom_minimum_size.x = 280
	_priority_option.add_item("Wzrost modelowej produkcji", 0)
	_priority_option.set_item_metadata(0, ViewModel.PRIORITY_PRODUCTION)
	_priority_option.add_item("Potencjał przyciągania mieszkańców", 1)
	_priority_option.set_item_metadata(1, ViewModel.PRIORITY_MIGRATION)
	_priority_option.add_item("Wyrównywanie infrastruktury", 2)
	_priority_option.set_item_metadata(2, ViewModel.PRIORITY_EQUALIZATION)
	_priority_option.item_selected.connect(_on_priority_selected)
	advisor_controls.add_child(_priority_option)
	var scale_label := Label.new()
	scale_label.text = "Skala"
	scale_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	advisor_controls.add_child(scale_label)
	_scale_option.name = "AdvisorScale"
	_scale_option.custom_minimum_size.x = 120
	for index in SCALE_OPTIONS.size():
		var scale: String = SCALE_OPTIONS[index]
		_scale_option.add_item(scale, index)
		_scale_option.set_item_metadata(index, scale)
	_scale_option.item_selected.connect(_on_scale_selected)
	advisor_controls.add_child(_scale_option)
	column.add_child(advisor_controls)
	_program_context.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_program_context.theme_type_variation = &"Secondary"
	_program_context.name = "AdvisorProgramContext"
	column.add_child(_program_context)
	_advisor_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_advisor_summary.name = "AdvisorSummary"
	column.add_child(_advisor_summary)
	_period_label.theme_type_variation = &"Secondary"
	column.add_child(_period_label)
	var scroll := ScrollContainer.new()
	scroll.name = "ComparisonScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 5)
	_content.add_child(_make_header())
	_table.add_theme_constant_override("separation", 3)
	_content.add_child(_table)
	_empty_message.text = "Brak aktywnych województw do porównania."
	_empty_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_message.hide()
	_content.add_child(_empty_message)
	scroll.add_child(_content)
	_comparison_scroll = scroll
	column.add_child(scroll)
	margin.add_child(column)
	add_child(margin)
	hide()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventMouseButton:
		return
	var wheel := event as InputEventMouseButton
	if wheel.button_index != MOUSE_BUTTON_WHEEL_UP \
			and wheel.button_index != MOUSE_BUTTON_WHEEL_DOWN:
		return
	if not wheel.pressed:
		return
	var hovered_control := get_viewport().gui_get_hovered_control()
	if hovered_control == null \
			or (hovered_control != self and not is_ancestor_of(hovered_control)) \
			or not get_global_rect().has_point(wheel.position):
		return
	if _comparison_scroll != null \
			and _comparison_scroll.get_global_rect().has_point(wheel.position):
		var scroll_bar: ScrollBar = _comparison_scroll.get_h_scroll_bar() \
			if wheel.shift_pressed else _comparison_scroll.get_v_scroll_bar()
		var minimum := scroll_bar.min_value
		var maximum := maxf(minimum, scroll_bar.max_value - scroll_bar.page)
		if maximum > minimum:
			var direction := -1.0 if wheel.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
			var step := maxf(24.0, scroll_bar.page * 0.1) * maxf(wheel.factor, 0.1)
			scroll_bar.value = clampf(scroll_bar.value + direction * step, minimum, maximum)
	get_viewport().set_input_as_handled()


func configure(reader, catalog, country_id: String) -> void:
	_reader = reader
	_catalog = catalog
	_country_id = country_id
	_data_dirty = true
	if is_visible_in_tree():
		queue_reader_refresh()


func open_panel() -> void:
	if _data_dirty:
		_rebuild_rows_from_reader()
	show()


func close_panel() -> void:
	hide()


func queue_reader_refresh() -> void:
	_data_dirty = true
	if _refresh_queued or not is_inside_tree() or not is_visible_in_tree():
		return
	_refresh_queued = true
	call_deferred("_flush_reader_refresh")


func refresh_from_reader() -> void:
	queue_reader_refresh()


func on_date_changed(current_date: String) -> void:
	if not is_visible_in_tree():
		_data_dirty = true
		return
	if not DomainDate.is_valid(current_date):
		return
	for index in _rows.size():
		var row: Dictionary = _rows[index]
		var quote: Dictionary = row.get("investment_quote", {})
		var duration: Variant = quote.get("duration_days")
		if not duration is int or duration < 1:
			continue
		var end_date := current_date
		for _day in duration:
			end_date = Calendar.next_day(end_date)
			if end_date.is_empty():
				break
		if quote.get("end_date", "") == end_date:
			continue
		quote["end_date"] = end_date
		row["investment_quote"] = quote
		_rows[index] = row
		var advisor_label: Variant = _advisor_labels_by_region.get(str(row.get("region_id", "")))
		if is_instance_valid(advisor_label):
			advisor_label.text = _format_advisor_details(row)
		var button: Variant = _row_buttons.get(str(row.get("region_id", "")))
		if is_instance_valid(button):
			button.tooltip_text = _row_tooltip_text(row)


func _rebuild_rows_from_reader() -> void:
	var next_rows := ViewModel.build_rows(
		_reader, _catalog, _country_id, _advisor_priority, _advisor_scale)
	var next_program_context := ViewModel.program_context_text(
		_reader, _catalog, next_rows, _advisor_scale)
	var program: Dictionary = _reader.get_development_program() \
		if _reader != null and _reader.has_method("get_development_program") else {}
	_program_context_signature = ViewModel.program_context_signature(program)
	var rows_changed := next_rows != _rows or next_program_context != _program_context.text
	_rows = next_rows
	_program_context.text = next_program_context
	_period_label.text = _period_text()
	_update_advisor_summary()
	_data_dirty = false
	_update_budget_affordability()
	if rows_changed:
		_refresh_count += 1
		_rebuild_rows()


func layout_in_viewport(viewport_size: Vector2, ui_scale: float = 1.0) -> void:
	var margin := 16.0
	var factor := maxf(ui_scale, 0.01)
	var safe_top := margin
	var safe_bottom := viewport_size.y - margin
	var parent := get_parent()
	if parent != null:
		var top_bar := parent.get_node_or_null("TopBar") as Control
		if is_instance_valid(top_bar) and top_bar.visible:
			safe_top = maxf(safe_top, top_bar.get_global_rect().end.y + 8.0)
		var scale_overlay := parent.get_node_or_null("MapScaleOverlay") as Control
		if is_instance_valid(scale_overlay) and scale_overlay.visible:
			safe_bottom = minf(safe_bottom, scale_overlay.get_global_rect().position.y - 8.0)
	var available_width := maxf(0.0, viewport_size.x - margin * 2.0)
	var available_height := maxf(0.0, safe_bottom - safe_top)
	var actual_width := minf(1600.0 * factor, available_width)
	var actual_height := minf(820.0 * factor, available_height)
	position = Vector2((viewport_size.x - actual_width) * 0.5, safe_top)
	var panel_size := Vector2(actual_width / factor, actual_height / factor)
	custom_minimum_size = Vector2(minf(1120.0, panel_size.x), minf(480.0, panel_size.y))
	size = panel_size


func get_rows() -> Array[Dictionary]:
	return _rows.duplicate(true)


func get_row_buttons() -> Array[Button]:
	var result: Array[Button] = []
	for value in _row_buttons.values():
		if is_instance_valid(value):
			result.append(value)
	return result


func get_row_button(region_id: String) -> Button:
	return _row_buttons.get(region_id) as Button


func get_sort_button(key: String) -> Button:
	return _sort_buttons.get(key) as Button


func get_refresh_count() -> int:
	return _refresh_count


func is_data_dirty() -> bool:
	return _data_dirty


func get_sort_key() -> String:
	return _sort_key


func is_sort_ascending() -> bool:
	return _ascending


func get_priority_option() -> OptionButton:
	return _priority_option


func get_scale_option() -> OptionButton:
	return _scale_option


func get_advisor_summary() -> String:
	return _advisor_summary.text


func get_program_context() -> String:
	return _program_context.text


func get_advisor_priority() -> String:
	return _advisor_priority


func get_advisor_scale() -> String:
	return _advisor_scale


func on_investment_budget_changed(country_id: String, budget: int) -> void:
	if country_id != _country_id:
		return
	var scale_data: Dictionary = InvestmentConfig.get_scale(_advisor_scale)
	if scale_data.is_empty():
		return
	var can_afford := budget >= int(scale_data.get("cost_pln", 0))
	if not _budget_state_initialized:
		_last_budget_affordable = can_afford
		_budget_state_initialized = true
		return
	if can_afford == _last_budget_affordable:
		return
	_last_budget_affordable = can_afford
	queue_reader_refresh()


func on_development_program_changed(program: Dictionary) -> void:
	var next_signature := ViewModel.program_context_signature(program)
	if next_signature == _program_context_signature:
		return
	_program_context_signature = next_signature
	queue_reader_refresh()


func _flush_reader_refresh() -> void:
	_refresh_queued = false
	if not _data_dirty or not is_visible_in_tree():
		return
	_rebuild_rows_from_reader()


func _update_budget_affordability() -> void:
	if _reader == null or not _reader.has_method("get_investment_budget"):
		return
	var budget: Variant = _reader.get_investment_budget(_country_id)
	var scale_data: Dictionary = InvestmentConfig.get_scale(_advisor_scale)
	if not budget is int or scale_data.is_empty():
		return
	_last_budget_affordable = budget >= int(scale_data.get("cost_pln", 0))
	_budget_state_initialized = true


func _update_advisor_summary() -> void:
	var tie_note := "Przy remisie wybierany jest region o pierwszym ID w porządku leksykograficznym."
	for row in _rows:
		if row.get("advisor_suggested", false):
			_advisor_summary.text = str(row.get("advisor_explanation", "")) + "\n" + tie_note
			return
	_advisor_summary.text = "Brak rekomendacji dla wybranego priorytetu i skali. Zobacz żółte oznaczenia ograniczeń przy regionach.\n" + tie_note


func _on_priority_selected(index: int) -> void:
	if index < 0 or index >= _priority_option.item_count:
		return
	_advisor_priority = str(_priority_option.get_item_metadata(index))
	_data_dirty = true
	if is_inside_tree() and is_visible_in_tree():
		_rebuild_rows_from_reader()


func _on_scale_selected(index: int) -> void:
	if index < 0 or index >= _scale_option.item_count:
		return
	_advisor_scale = str(_scale_option.get_item_metadata(index))
	_data_dirty = true
	if is_inside_tree() and is_visible_in_tree():
		_rebuild_rows_from_reader()


func _make_header() -> HBoxContainer:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	_add_header_button(header, "region_name", "Województwo", COLUMN_WIDTHS.region_name)
	_add_header_pair(header, "population_people", "Ludność", "population_delta_people",
		COLUMN_WIDTHS.population_people)
	_add_header_button(header, "infrastructure_index", "Infrastruktura", COLUMN_WIDTHS.infrastructure_index)
	_add_header_pair(header, "daily_production_pln", "Produkcja / dzień",
		"daily_production_delta_pln", COLUMN_WIDTHS.daily_production_pln)
	_add_header_button(header, "production_per_capita_pln", "Produkcja / osobę",
		COLUMN_WIDTHS.production_per_capita_pln)
	_add_header_button(header, "daily_tax_revenue_pln", "Podatki / dzień",
		COLUMN_WIDTHS.daily_tax_revenue_pln)
	_add_header_button(header, "available_housing_people", "Wolne miejsca dla mieszkańców",
		COLUMN_WIDTHS.available_housing_people)
	_add_header_button(header, "last_month_net_migration", "Saldo migracji",
		COLUMN_WIDTHS.last_month_net_migration)
	var advisor_header := Label.new()
	advisor_header.custom_minimum_size.x = COLUMN_WIDTHS.advisor
	advisor_header.text = "Doradca · wybrana skala projektu"
	advisor_header.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	advisor_header.theme_type_variation = &"Heading"
	header.add_child(advisor_header)
	return header


func _add_header_button(parent: HBoxContainer, key: String, label: String, width: float) -> void:
	var button := Button.new()
	button.custom_minimum_size = Vector2(width, 38)
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.text = label
	button.add_theme_font_size_override("font_size", 12)
	button.pressed.connect(_sort_by.bind(key))
	_sort_buttons[key] = button
	parent.add_child(button)


func _add_header_pair(parent: HBoxContainer, key: String, label: String,
		delta_key: String, width: float) -> void:
	var group := HBoxContainer.new()
	group.custom_minimum_size.x = width
	group.add_theme_constant_override("separation", 3)
	var current := Button.new()
	current.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	current.custom_minimum_size.y = 38
	current.text = label
	current.add_theme_font_size_override("font_size", 12)
	current.pressed.connect(_sort_by.bind(key))
	_sort_buttons[key] = current
	group.add_child(current)
	var delta := Button.new()
	delta.custom_minimum_size = Vector2(34, 38)
	delta.text = "Δ"
	delta.tooltip_text = "Sortuj według zmiany w zamkniętym miesiącu"
	delta.pressed.connect(_sort_by.bind(delta_key))
	_sort_buttons[delta_key] = delta
	group.add_child(delta)
	parent.add_child(group)


func _rebuild_rows() -> void:
	for child in _table.get_children():
		_table.remove_child(child)
		child.queue_free()
	_row_buttons.clear()
	_investment_buttons.clear()
	_advisor_labels_by_region.clear()
	var sorted := ViewModel.sort_rows(_rows, _sort_key, _ascending)
	for row in sorted:
		var region_id := str(row.get("region_id", ""))
		var button := Button.new()
		button.name = "RegionRow_" + region_id
		button.custom_minimum_size = Vector2(0, 58)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = _row_tooltip_text(row)
		button.pressed.connect(func() -> void: show_region_requested.emit(region_id))
		var cells := HBoxContainer.new()
		cells.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cells.add_theme_constant_override("separation", 6)
		_add_region_cell(cells, row, region_id)
		_add_value_pair(cells, _format_people(row.get("population_people"), " osób"),
			_format_delta_people(row.get("population_delta_people")),
			COLUMN_WIDTHS.population_people)
		_add_plain_cell(cells, _format_index(row.get("infrastructure_index")),
			COLUMN_WIDTHS.infrastructure_index, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_value_pair(cells, _format_money_per_day(row.get("daily_production_pln")),
			_format_money_delta(row.get("daily_production_delta_pln")),
			COLUMN_WIDTHS.daily_production_pln)
		_add_plain_cell(cells, _format_per_capita(row),
			COLUMN_WIDTHS.production_per_capita_pln, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_plain_cell(cells, _format_money_per_day(row.get("daily_tax_revenue_pln")),
			COLUMN_WIDTHS.daily_tax_revenue_pln, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_plain_cell(cells, _format_people(row.get("available_housing_people"), " osób"),
			COLUMN_WIDTHS.available_housing_people, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_plain_cell(cells, _format_people(row.get("last_month_net_migration"), " osób", true),
			COLUMN_WIDTHS.last_month_net_migration, HORIZONTAL_ALIGNMENT_RIGHT)
		_advisor_labels_by_region[region_id] = _add_advisor_cell(cells, row, region_id)
		_apply_row_status_style(button, row)
		button.add_child(cells)
		_table.add_child(button)
		_row_buttons[region_id] = button
	_empty_message.visible = sorted.is_empty()
	_update_sort_labels()


func _add_plain_cell(parent: HBoxContainer, text: String, width: float, alignment: HorizontalAlignment) -> void:
	var label := Label.new()
	label.custom_minimum_size.x = width
	label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	label.horizontal_alignment = alignment
	label.text = text
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)


func _add_value_pair(parent: HBoxContainer, value: String, delta: String, width: float) -> void:
	var cell := VBoxContainer.new()
	cell.custom_minimum_size.x = width
	cell.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	cell.add_theme_constant_override("separation", 0)
	var current := Label.new()
	current.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	current.text = value
	current.clip_text = true
	current.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(current)
	var change := Label.new()
	change.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	change.text = delta
	change.add_theme_font_size_override("font_size", 11)
	change.theme_type_variation = &"Secondary"
	change.clip_text = true
	change.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(change)
	parent.add_child(cell)


func _add_region_cell(parent: HBoxContainer, row: Dictionary, region_id: String) -> void:
	var cell := VBoxContainer.new()
	cell.custom_minimum_size.x = COLUMN_WIDTHS.region_name
	cell.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	cell.add_theme_constant_override("separation", 1)
	var name := Label.new()
	name.text = str(row.get("region_name", region_id))
	name.clip_text = true
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(name)
	var badges := HBoxContainer.new()
	badges.add_theme_constant_override("separation", 5)
	badges.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if row.get("advisor_suggested", false):
		_add_status_badge(badges, "★ Sugerowany", STATUS_GREEN)
	var confirmed_signal_count := _confirmed_signal_count(row)
	if confirmed_signal_count > 0:
		_add_status_badge(badges, "● Problem: %d" % confirmed_signal_count, STATUS_RED)
	if row.get("investment_in_progress", false):
		_add_status_badge(badges, "■ Projekt aktywny", STATUS_BLUE)
	if row.get("advisor_status", "") == "limited":
		_add_status_badge(badges, "⚠ Ograniczenie", STATUS_YELLOW)
	if badges.get_child_count() == 0:
		_add_status_badge(badges, "Projekt dostępny", get_theme_color("font_color", "Label"))
	cell.add_child(badges)
	parent.add_child(cell)


func _add_status_badge(parent: HBoxContainer, text: String, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", 10)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)


func _add_advisor_cell(parent: HBoxContainer, row: Dictionary, region_id: String) -> Label:
	var advisor_cell := HBoxContainer.new()
	advisor_cell.name = "AdvisorCell_" + region_id
	advisor_cell.custom_minimum_size.x = COLUMN_WIDTHS.advisor
	advisor_cell.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	advisor_cell.add_theme_constant_override("separation", 8)
	advisor_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.custom_minimum_size.x = COLUMN_WIDTHS.advisor - 112.0
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 11)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = _format_advisor_details(row)
	advisor_cell.add_child(label)
	var investment_button := Button.new()
	investment_button.name = "OpenInvestmentDialogButton_" + region_id
	investment_button.text = "Inwestycje"
	investment_button.tooltip_text = "Doradca porównuje skutki transportu przy skali %s. Otwórz wspólny formularz. Zlecenie wymaga osobnego zatwierdzenia." % _scale_name(_advisor_scale)
	investment_button.custom_minimum_size = Vector2(104, 46)
	investment_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	investment_button.add_theme_font_size_override("font_size", 12)
	investment_button.pressed.connect(func() -> void:
		investment_requested.emit(region_id, "TRANSPORT", _advisor_scale))
	advisor_cell.add_child(investment_button)
	_investment_buttons[region_id] = investment_button
	parent.add_child(advisor_cell)
	return label


func get_investment_button(region_id: String) -> Button:
	return _investment_buttons.get(region_id) as Button


func _scale_name(scale_id: String) -> String:
	return {"SMALL": "Mała", "MEDIUM": "Średnia", "LARGE": "Duża"}.get(scale_id, "Mała")


func _row_tooltip_text(row: Dictionary) -> String:
	var tooltip := "Wybierz województwo i otwórz jego panel bez przesuwania mapy.\n%s" \
		% str(row.get("migration_tooltip", ""))
	var advisor_explanation := str(row.get("advisor_explanation", ""))
	if not advisor_explanation.is_empty():
		tooltip += "\n" + advisor_explanation
	var advisor_reason := str(row.get("advisor_reason", ""))
	if not advisor_reason.is_empty():
		tooltip += "\n" + advisor_reason
	tooltip += "\n" + _investment_details_tooltip(row)
	tooltip += _regional_signal_tooltip(row)
	return tooltip


func _format_advisor_details(row: Dictionary) -> String:
	var quote: Dictionary = row.get("investment_quote", {})
	if quote.is_empty():
		return str(row.get("advisor_reason", "Brak wyceny projektu."))
	var lines: Array[String] = []
	if not quote.get("available", false):
		lines.append(str(row.get("advisor_reason", "Projekt jest niedostępny.")))
	else:
		match str(row.get("advisor_priority", "")):
			ViewModel.PRIORITY_PRODUCTION:
				var financial_data_complete := quote.get("production_delta_pln") is int
				for key in ["tax_delta_pln", "investment_delta_pln", "daily_maintenance_delta_pln",
						"daily_available_funds_delta_pln"]:
					financial_data_complete = financial_data_complete and quote.get(key) is int
				if financial_data_complete:
					lines.append("Produkcja %s/d · podatki %s/d · pula inwestycyjna %s/d" % [
						Money.short(quote.production_delta_pln, true),
						Money.short(int(quote.get("tax_delta_pln", 0)), true),
						Money.short(int(quote.get("investment_delta_pln", 0)), true)])
					var net: int = int(quote.get("daily_available_funds_delta_pln", 0))
					var net_label := "prognozowane saldo netto %s/d" % Money.short(net, true)
					if net < 0:
						net_label = "Uwaga: saldo netto maleje o %s/d" % Money.short(-net, true)
					lines.append("Utrzymanie %s/d · %s" % [
						Money.short(int(quote.get("daily_maintenance_delta_pln", 0)), true),
						net_label])
				else:
					lines.append("Brak kompletnych danych do prognozy produkcji i finansów.")
			ViewModel.PRIORITY_MIGRATION:
				var migration: Dictionary = row.get("migration_potential", {})
				var current: Variant = row.get("infrastructure_index")
				var predicted: Variant = quote.get("predicted_index")
				var sources: int = int(migration.get("potential_source_regions", 0))
				var source_count_text := str(sources) if migration.get("available", false) else "brak danych"
				lines.append("Atrakcyjność %s → %s · wolne miejsca: %s · zgodne źródła ekonomiczne: %s" % [
					str(current) if current is int else "brak danych",
					str(predicted) if predicted is int else "brak danych",
					_format_people(row.get("available_housing_people"), " osób"), source_count_text])
				if not migration.get("available", false) or sources == 0:
					lines.append(str(row.get("advisor_reason", "Brak kompletnych danych migracyjnych.")))
				lines.append("Nie prognozuje liczby ani salda migracji; przepływy spontaniczne są osobnym składnikiem, nie efektem projektu.")
			ViewModel.PRIORITY_EQUALIZATION:
				var target: Dictionary = row.get("development_program_target", {})
				var program_text := ""
				if not target.is_empty():
					program_text = " · program #109: wkład +%d z %d pkt" % [
						int(target.get("possible_contribution", 0)),
						int(target.get("remaining_points", 0))]
				lines.append("Infrastruktura %s → %s · +%d pkt%s" % [
					str(quote.get("current_index", "?")), str(quote.get("predicted_index", "?")),
					int(quote.get("infrastructure_gain", 0)), program_text])
	var cost: Variant = quote.get("cost_pln")
	var duration: Variant = quote.get("duration_days")
	var end_date := str(quote.get("end_date", ""))
	if cost is int and duration is int:
		var date_text := "" if end_date.is_empty() else " · termin " + Formatter.format_date(end_date)
		lines.append("Koszt %s · %d dni%s" % [Money.short(cost), duration, date_text])
	return "\n".join(lines)


func _investment_details_tooltip(row: Dictionary) -> String:
	return "Wycena wybranego projektu:\n" + _format_advisor_details(row)


func _apply_row_status_style(button: Button, row: Dictionary) -> void:
	var color := Color(0.35, 0.39, 0.45)
	if row.get("advisor_suggested", false):
		color = STATUS_GREEN
	elif _confirmed_signal_count(row) > 0:
		color = STATUS_RED
	elif row.get("investment_in_progress", false):
		color = STATUS_BLUE
	elif row.get("advisor_status", "") == "limited":
		color = STATUS_YELLOW
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(color.r * 0.13, color.g * 0.13, color.b * 0.13, 0.94)
	normal.border_color = color
	normal.set_border_width_all(1)
	normal.border_width_left = 3
	normal.set_corner_radius_all(4)
	normal.set_content_margin_all(4)
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(color.r * 0.21, color.g * 0.21, color.b * 0.21, 0.98)
	button.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(color.r * 0.28, color.g * 0.28, color.b * 0.28, 1.0)
	button.add_theme_stylebox_override("pressed", pressed)


func _confirmed_signal_count(row: Dictionary) -> int:
	var count := 0
	var signals: Variant = row.get("regional_problem_signals", [])
	if not signals is Array:
		return count
	for signal_record in signals:
		if signal_record is Dictionary \
				and str(signal_record.get("evaluation_status", "confirmed")) == "confirmed":
			count += 1
	return count


func _format_region_label(row: Dictionary, region_id: String) -> String:
	var name := str(row.get("region_name", region_id))
	var signals: Variant = row.get("regional_problem_signals", [])
	if signals is Array and not signals.is_empty():
		return "%s · sygnały: %d" % [name, signals.size()]
	return name


func _regional_signal_tooltip(row: Dictionary) -> String:
	var signals: Variant = row.get("regional_problem_signals", [])
	if not signals is Array or signals.is_empty():
		return ""
	var lines: Array[String] = ["\nSygnały regionalne:"]
	for signal_record in signals:
		if not signal_record is Dictionary:
			continue
		lines.append("%s · %s · próg: %s\n%s" % [
			str(signal_record.get("short_title", signal_record.get("title", "Sygnał"))),
			str(signal_record.get("metric_label", "")),
			str(signal_record.get("threshold_label", signal_record.get("threshold", ""))),
			str(signal_record.get("context", ""))])
		if str(signal_record.get("evaluation_status", "confirmed")) == "unavailable":
			var unavailable_since := str(signal_record.get("evaluation_unavailable_since_date", ""))
			var unavailable_line := "Niepotwierdzony: brak aktualnych danych do oceny."
			if not unavailable_since.is_empty():
				unavailable_line += " Brak danych od %s." % unavailable_since
			lines.append(unavailable_line)
	return "\n".join(lines)


func _format_people(value: Variant, suffix: String, signed := false) -> String:
	if not value is int:
		return "Brak danych"
	var magnitude := Formatter.format_population(absi(value))
	var sign := "−" if value < 0 else ("+" if signed and value > 0 else "")
	return sign + magnitude + suffix


func _format_delta_people(value: Variant) -> String:
	return "Zmiana: brak porównania" if not value is int \
		else "Zmiana: %s" % _format_people(value, " osób", true)


func _format_index(value: Variant) -> String:
	return "Brak danych" if not value is int else "%d / 100" % value


func _format_money_per_day(value: Variant) -> String:
	return "Brak danych" if not value is int else Money.short(value) + "/dzień"


func _format_money_delta(value: Variant) -> String:
	return "Zmiana: brak porównania" if not value is int \
		else "Zmiana m/m: %s/dzień" % Money.short(value, true)


func _format_per_capita(row: Dictionary) -> String:
	var value: Variant = row.get("production_per_capita_pln")
	if value is float or value is int:
		return Formatter.format_decimal(float(value), 1) + " zł/os./dzień"
	if row.get("production_per_capita_reason") == "zero_population":
		return "Niedostępna (0 osób)"
	return "Brak danych"


func _period_text() -> String:
	if _reader == null:
		return "Brak zamkniętego miesiąca."
	var report: Dictionary = _reader.get_last_month_summary()
	var end_date := str(report.get("end_date", ""))
	if end_date.is_empty():
		return "Brak zamkniętego miesiąca."
	return "Saldo migracji i zmiany produkcji odnoszą się do ostatniego zamkniętego miesiąca do %s." \
		% Formatter.format_date(end_date)


func _sort_by(key: String) -> void:
	if _sort_key == key:
		_ascending = not _ascending
	else:
		_sort_key = key
		_ascending = key == "region_name"
	_rebuild_rows()


func _update_sort_labels() -> void:
	for key in _sort_buttons:
		var button := _sort_buttons[key] as Button
		var base := str(button.get_meta("base_text", button.text))
		if not button.has_meta("base_text"):
			button.set_meta("base_text", button.text)
		if key == _sort_key:
			button.text = base + (" ↑" if _ascending else " ↓")
		else:
			button.text = base
