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
const PROJECT_TYPE_OPTIONS := ["TRANSPORT", "ECONOMIC_SITE", "HOUSING"]
const PROJECT_TYPE_NAMES := {
	"TRANSPORT": "Transport",
	"ECONOMIC_SITE": "Tereny inwestycyjne",
	"HOUSING": "Mieszkalnictwo",
}
const SCALE_NAMES := {"SMALL": "Mała", "MEDIUM": "Średnia", "LARGE": "Duża"}
const STATUS_GREEN := Color(0.36, 0.88, 0.58)
const STATUS_YELLOW := Color(0.96, 0.77, 0.32)
const STATUS_RED := Color(0.96, 0.38, 0.34)
const STATUS_BLUE := Color(0.43, 0.67, 1.0)

const COLUMN_WIDTHS := {
	"region_name": 170.0,
	"population_people": 90.0,
	"infrastructure_index": 90.0,
	"effect": 240.0,
	"quote": 150.0,
	"actions": 230.0,
}

var _reader
var _catalog
var _country_id := ""
var _rows: Array[Dictionary] = []
var _row_buttons: Dictionary = {}
var _investment_buttons: Dictionary = {}
var _details_buttons: Dictionary = {}
var _details_panels: Dictionary = {}
var _advisor_labels_by_region: Dictionary = {}
var _sort_buttons: Dictionary = {}
var _sort_key := "population_people"
var _ascending := false
var _advisor_priority := ViewModel.PRIORITY_PRODUCTION
var _advisor_scale := ViewModel.DEFAULT_SCALE
var _advisor_project_type_id := InvestmentConfig.DEFAULT_PROJECT_TYPE_ID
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
var _project_type_option := OptionButton.new()
var _scale_option := OptionButton.new()
var _program_context := Label.new()
var _advisor_summary := Label.new()
var _recommendation_title := Label.new()
var _recommendation_button := Button.new()
var _recommendation_region_button := Button.new()


func _ready() -> void:
	custom_minimum_size = Vector2(1040, 480)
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
	explanation.text = "Wybierz wspólny cel, typ i skalę. Porównanie korzysta z bieżących wycen silnika."
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	explanation.theme_type_variation = &"Secondary"
	column.add_child(explanation)
	var advisor_controls := HBoxContainer.new()
	advisor_controls.add_theme_constant_override("separation", 8)
	var priority_label := Label.new()
	priority_label.text = "Cel doradcy"
	priority_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	advisor_controls.add_child(priority_label)
	_priority_option.name = "AdvisorPriority"
	_priority_option.custom_minimum_size.x = 270
	_priority_option.add_item("Wzrost modelowej produkcji", 0)
	_priority_option.set_item_metadata(0, ViewModel.PRIORITY_PRODUCTION)
	_priority_option.add_item("Potencjał przyciągania mieszkańców", 1)
	_priority_option.set_item_metadata(1, ViewModel.PRIORITY_MIGRATION)
	_priority_option.add_item("Wyrównywanie infrastruktury", 2)
	_priority_option.set_item_metadata(2, ViewModel.PRIORITY_EQUALIZATION)
	_priority_option.item_selected.connect(_on_priority_selected)
	advisor_controls.add_child(_priority_option)
	var type_label := Label.new()
	type_label.text = "Projekt"
	type_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	advisor_controls.add_child(type_label)
	_project_type_option.name = "AdvisorProjectType"
	_project_type_option.custom_minimum_size.x = 260
	for index in PROJECT_TYPE_OPTIONS.size():
		var project_type_id: String = PROJECT_TYPE_OPTIONS[index]
		_project_type_option.add_item(PROJECT_TYPE_NAMES[project_type_id], index)
		_project_type_option.set_item_metadata(index, project_type_id)
	_project_type_option.item_selected.connect(_on_project_type_selected)
	advisor_controls.add_child(_project_type_option)
	var scale_label := Label.new()
	scale_label.text = "Skala"
	scale_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	advisor_controls.add_child(scale_label)
	_scale_option.name = "AdvisorScale"
	_scale_option.custom_minimum_size.x = 112
	for index in SCALE_OPTIONS.size():
		var scale: String = SCALE_OPTIONS[index]
		_scale_option.add_item(SCALE_NAMES[scale], index)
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
	_advisor_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var recommendation_card := PanelContainer.new()
	recommendation_card.name = "BestRecommendationCard"
	var recommendation_content := VBoxContainer.new()
	recommendation_content.add_theme_constant_override("separation", 5)
	recommendation_card.add_child(recommendation_content)
	_recommendation_title.name = "BestRecommendationTitle"
	_recommendation_title.text = "Najlepsza rekomendacja"
	_recommendation_title.theme_type_variation = &"Heading"
	recommendation_content.add_child(_recommendation_title)
	recommendation_content.add_child(_advisor_summary)
	var recommendation_actions := HBoxContainer.new()
	recommendation_actions.add_theme_constant_override("separation", 8)
	_recommendation_region_button.name = "ShowRecommendedRegionButton"
	_recommendation_region_button.text = "Pokaż województwo"
	_recommendation_region_button.pressed.connect(_show_recommended_region)
	recommendation_actions.add_child(_recommendation_region_button)
	_recommendation_button.name = "InvestRecommendedButton"
	_recommendation_button.text = "Inwestuj"
	_recommendation_button.pressed.connect(_open_recommended_investment)
	recommendation_actions.add_child(_recommendation_button)
	recommendation_content.add_child(recommendation_actions)
	column.add_child(recommendation_card)
	_period_label.theme_type_variation = &"Secondary"
	column.add_child(_period_label)
	var scroll := ScrollContainer.new()
	scroll.name = "ComparisonScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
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
	_update_advisor_summary()


func _rebuild_rows_from_reader() -> void:
	var next_rows := ViewModel.build_rows(
		_reader, _catalog, _country_id, _advisor_priority, _advisor_scale,
		_advisor_project_type_id)
	var next_program_context := ViewModel.program_context_text(
		_reader, _catalog, next_rows, _advisor_scale, _advisor_project_type_id)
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


func get_project_type_option() -> OptionButton:
	return _project_type_option


func get_advisor_summary() -> String:
	return _advisor_summary.text


func get_program_context() -> String:
	return _program_context.text


func get_advisor_priority() -> String:
	return _advisor_priority


func get_advisor_scale() -> String:
	return _advisor_scale


func get_advisor_project_type_id() -> String:
	return _advisor_project_type_id


func get_recommendation_button() -> Button:
	return _recommendation_button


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
	var tie_note := "Remis rozstrzyga rosnące, stabilne ID regionu."
	for row in _rows:
		if row.get("advisor_suggested", false):
			var region_id := str(row.get("region_id", ""))
			_recommendation_title.text = "Najlepsza rekomendacja · %s · %s · skala %s" % [
				str(row.get("region_name", region_id)),
			PROJECT_TYPE_NAMES.get(_advisor_project_type_id, _advisor_project_type_id),
			SCALE_NAMES.get(_advisor_scale, _advisor_scale)]
			_advisor_summary.text = _format_advisor_details(row) + "\n" + tie_note
			_recommendation_button.visible = true
			_recommendation_region_button.visible = true
			_recommendation_button.set_meta("region_id", region_id)
			_recommendation_button.set_meta("project_type_id", _advisor_project_type_id)
			_recommendation_button.set_meta("scale_id", _advisor_scale)
			_recommendation_button.tooltip_text = "Otwórz wspólne okno inwestycji. Wycena zostanie ponownie sprawdzona, a zatwierdzenie pozostaje po stronie gracza."
			_recommendation_region_button.set_meta("region_id", region_id)
			return
	_recommendation_title.text = "Brak rekomendacji · %s · skala %s" % [
		PROJECT_TYPE_NAMES.get(_advisor_project_type_id, _advisor_project_type_id),
		SCALE_NAMES.get(_advisor_scale, _advisor_scale)]
	var reason := "Wszystkie projekty są niedostępne albo nie realizują wybranego celu."
	for row in _rows:
		if not str(row.get("advisor_reason", "")).is_empty():
			reason = str(row.get("advisor_reason", ""))
			break
	_advisor_summary.text = reason + "\n" + tie_note
	_recommendation_button.visible = false
	_recommendation_region_button.visible = false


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


func _on_project_type_selected(index: int) -> void:
	if index < 0 or index >= _project_type_option.item_count:
		return
	_advisor_project_type_id = str(_project_type_option.get_item_metadata(index))
	_data_dirty = true
	if is_inside_tree() and is_visible_in_tree():
		_rebuild_rows_from_reader()


func _open_recommended_investment() -> void:
	if not _recommendation_button.has_meta("region_id"):
		return
	investment_requested.emit(str(_recommendation_button.get_meta("region_id")),
		str(_recommendation_button.get_meta("project_type_id")),
		str(_recommendation_button.get_meta("scale_id")))


func _show_recommended_region() -> void:
	if _recommendation_region_button.has_meta("region_id"):
		show_region_requested.emit(str(_recommendation_region_button.get_meta("region_id")))


func _make_header() -> HBoxContainer:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 5)
	_add_header_button(header, "region_name", "Województwo", COLUMN_WIDTHS.region_name)
	_add_header_button(header, "population_people", "Ludność", COLUMN_WIDTHS.population_people)
	_add_header_button(header, "infrastructure_index", "Infrastruktura", COLUMN_WIDTHS.infrastructure_index)
	_add_column_heading(header, "Efekt dla wybranego celu", COLUMN_WIDTHS.effect)
	_add_column_heading(header, "Koszt · czas", COLUMN_WIDTHS.quote)
	_add_column_heading(header, "Działanie", COLUMN_WIDTHS.actions)
	return header


func _add_column_heading(parent: HBoxContainer, text: String, width: float) -> void:
	var label := Label.new()
	label.custom_minimum_size.x = width
	label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.theme_type_variation = &"Heading"
	label.add_theme_font_size_override("font_size", 13)
	parent.add_child(label)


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
	_details_buttons.clear()
	_details_panels.clear()
	_advisor_labels_by_region.clear()
	var sorted := ViewModel.sort_rows(_rows, _sort_key, _ascending)
	for row in sorted:
		var region_id := str(row.get("region_id", ""))
		var item := PanelContainer.new()
		item.name = "ComparisonRow_" + region_id
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var item_content := VBoxContainer.new()
		item_content.add_theme_constant_override("separation", 4)
		item.add_child(item_content)
		var cells := HBoxContainer.new()
		cells.add_theme_constant_override("separation", 5)
		var region_button := Button.new()
		region_button.name = "RegionRow_" + region_id
		region_button.text = str(row.get("region_name", region_id))
		region_button.tooltip_text = _row_tooltip_text(row)
		region_button.custom_minimum_size = Vector2(COLUMN_WIDTHS.region_name, 44)
		region_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		region_button.pressed.connect(func() -> void: show_region_requested.emit(region_id))
		_apply_row_status_style(region_button, row)
		cells.add_child(region_button)
		_add_plain_cell(cells, _format_people(row.get("population_people"), " osób"),
			COLUMN_WIDTHS.population_people, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_plain_cell(cells, _format_index(row.get("infrastructure_index")),
			COLUMN_WIDTHS.infrastructure_index, HORIZONTAL_ALIGNMENT_RIGHT)
		var effect_label := Label.new()
		effect_label.name = "AdvisorEffect_" + region_id
		effect_label.custom_minimum_size.x = COLUMN_WIDTHS.effect
		effect_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		effect_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		effect_label.text = _format_compact_effect(row)
		effect_label.tooltip_text = str(row.get("advisor_explanation", row.get("advisor_reason", "")))
		cells.add_child(effect_label)
		_add_plain_cell(cells, _format_quote_summary(row), COLUMN_WIDTHS.quote,
			HORIZONTAL_ALIGNMENT_LEFT)
		var actions := HBoxContainer.new()
		actions.custom_minimum_size.x = COLUMN_WIDTHS.actions
		actions.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		actions.add_theme_constant_override("separation", 6)
		var details_button := Button.new()
		details_button.name = "ShowInvestmentDetailsButton_" + region_id
		details_button.text = "Szczegóły"
		details_button.custom_minimum_size = Vector2(104, 40)
		actions.add_child(details_button)
		var investment_button := Button.new()
		investment_button.name = "OpenInvestmentDialogButton_" + region_id
		investment_button.text = "Inwestuj" if row.get("investment_quote", {}).get("available", false) else "Sprawdź"
		investment_button.custom_minimum_size = Vector2(104, 40)
		investment_button.tooltip_text = "Otwórz wspólne okno z tym samym typem i skalą. Wycena zostanie ponownie sprawdzona."
		investment_button.pressed.connect(func() -> void:
			investment_requested.emit(region_id, _advisor_project_type_id, _advisor_scale))
		actions.add_child(investment_button)
		cells.add_child(actions)
		item_content.add_child(cells)
		var details := Label.new()
		details.name = "InvestmentDetails_" + region_id
		details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		details.text = _format_advisor_details(row)
		details.hide()
		item_content.add_child(details)
		details_button.pressed.connect(func() -> void:
			details.visible = not details.visible
			details_button.text = "Ukryj" if details.visible else "Szczegóły")
		_table.add_child(item)
		_row_buttons[region_id] = region_button
		_investment_buttons[region_id] = investment_button
		_details_buttons[region_id] = details_button
		_details_panels[region_id] = details
		_advisor_labels_by_region[region_id] = details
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


func get_investment_button(region_id: String) -> Button:
	return _investment_buttons.get(region_id) as Button


func _scale_name(scale_id: String) -> String:
	return SCALE_NAMES.get(scale_id, "Mała")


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
	var type_id := str(row.get("advisor_project_type_id", _advisor_project_type_id))
	var scale_id := str(row.get("advisor_scale", _advisor_scale))
	var lines: Array[String] = ["Typ: %s · skala: %s" % [
		PROJECT_TYPE_NAMES.get(type_id, type_id), SCALE_NAMES.get(scale_id, scale_id)]]
	var cost: Variant = quote.get("cost_pln")
	var duration: Variant = quote.get("duration_days")
	var end_date := str(quote.get("end_date", ""))
	if cost is int and duration is int:
		var date_text := "" if end_date.is_empty() else " · termin " + Formatter.format_date(end_date)
		lines.append("Koszt: %s · czas: %d dni%s" % [Money.short(cost), duration, date_text])
	if quote.get("available", false):
		lines.append("Efekt: " + _format_project_effect(type_id, quote))
		var current_housing: Variant = row.get("available_housing_people")
		if current_housing is int:
			lines.append("wolne miejsca teraz: %s osób" % _format_people(current_housing, ""))
		if type_id == "ECONOMIC_SITE":
			lines.append(_format_workforce_detail(quote))
		if type_id == "HOUSING":
			lines.append("Dodatkowe miejsca: %s · to pojemność, nie prognoza liczby migrantów." %
				_format_people(quote.get("housing_capacity_people"), " osób"))
		var financial_keys := ["production_delta_pln", "tax_delta_pln", "investment_delta_pln",
			"daily_maintenance_delta_pln", "daily_available_funds_delta_pln"]
		var financial_complete := true
		for key in financial_keys:
			financial_complete = financial_complete and quote.get(key) is int
		if financial_complete:
			lines.append("Produkcja: %s/dzień · podatki: %s/dzień · wpływ do puli inwestycyjnej: %s/dzień" % [
				Money.short(quote.production_delta_pln, true),
				Money.short(quote.tax_delta_pln, true),
				Money.short(quote.investment_delta_pln, true)])
			var net: int = quote.daily_available_funds_delta_pln
			var net_text := Money.short(net, true) + "/dzień"
			if net < 0:
				net_text = "Uwaga: saldo netto maleje o " + Money.short(-net, true) + "/dzień"
			lines.append("Dodatkowe utrzymanie: %s/dzień · zmiana netto po utrzymaniu: %s" % [
				Money.short(quote.daily_maintenance_delta_pln, true), net_text])
		else:
			var maintenance: Variant = quote.get("daily_maintenance_delta_pln")
			var maintenance_text := "brak danych" if not maintenance is int else Money.short(maintenance, true) + "/dzień"
			lines.append("Produkcja, podatki i zmiana puli: brak kompletnej prognozy. Dodatkowe utrzymanie: %s; zmiana netto: brak danych." % maintenance_text)
		var migration: Dictionary = row.get("migration_potential", {})
		if row.get("advisor_priority", "") == ViewModel.PRIORITY_MIGRATION:
			if migration.get("available", false):
				lines.append("Model migracji: %d zgodnych źródeł ekonomicznych · %s wolnych miejsc po projekcie. Nie jest to prognoza napływu." % [
					int(migration.get("potential_source_regions", 0)),
					_format_people(migration.get("available_housing_people"), " osób")])
			else:
				lines.append("Model migracji niedostępny: %s" % row.get("advisor_reason", migration.get("reason", "brak danych")))
		var explanation := str(row.get("advisor_explanation", ""))
		if not explanation.is_empty():
			lines.append("Uzasadnienie: " + explanation)
		var advisor_reason := str(row.get("advisor_reason", ""))
		if not advisor_reason.is_empty():
			lines.append("Cel lub ograniczenie: " + advisor_reason)
	elif not str(row.get("advisor_reason", "")).is_empty():
		lines.append("Niedostępny: " + str(row.get("advisor_reason", "")))
	return "\n".join(lines)


func _format_compact_effect(row: Dictionary) -> String:
	var quote: Dictionary = row.get("investment_quote", {})
	var reason := str(row.get("advisor_reason", ""))
	if not quote.get("available", false):
		return "Niedostępny · " + reason
	if not row.get("advisor_suggested", false) and not reason.is_empty():
		return reason
	match str(row.get("advisor_priority", "")):
		ViewModel.PRIORITY_PRODUCTION:
			var delta: Variant = quote.get("production_delta_pln")
			return "Produkcja %s/dzień" % Money.short(delta, true) if delta is int else "Brak danych o produkcji"
		ViewModel.PRIORITY_MIGRATION:
			var migration: Dictionary = row.get("migration_potential", {})
			if not migration.get("available", false):
				return str(migration.get("reason", "Brak danych modelu migracji"))
			return "Potencjał · %d zgodnych źródeł · %s wolnych miejsc" % [
				int(migration.get("potential_source_regions", 0)),
				_format_people(migration.get("available_housing_people"), " osób")]
		ViewModel.PRIORITY_EQUALIZATION:
			return "Infrastruktura %d → %d/100" % [
				int(quote.get("current_index", 0)), int(quote.get("predicted_index", 0))]
	return reason if not reason.is_empty() else "Projekt dostępny"


func _format_quote_summary(row: Dictionary) -> String:
	var quote: Dictionary = row.get("investment_quote", {})
	var cost: Variant = quote.get("cost_pln")
	var duration: Variant = quote.get("duration_days")
	if not cost is int or not duration is int:
		return "Brak wyceny"
	return "%s\n%d dni" % [Money.short(cost), duration]


func _format_project_effect(type_id: String, quote: Dictionary) -> String:
	match type_id:
		"TRANSPORT":
			return "infrastruktura %s → %s/100 (+%d pkt)" % [
				str(quote.get("current_index", "brak danych")),
				str(quote.get("predicted_index", "brak danych")),
				int(quote.get("infrastructure_gain", 0))]
		"ECONOMIC_SITE":
			return "bonus zatrudnienia %s → %s pb" % [
				str(quote.get("current_employment_bonus_bps", "brak danych")),
				str(quote.get("predicted_employment_bonus_bps", "brak danych"))]
		"HOUSING":
			return "pojemność mieszkaniowa %s → %s osób" % [
				_format_people(quote.get("current_housing_capacity_people"), ""),
				_format_people(quote.get("predicted_housing_capacity_people"), "")]
	return "brak danych o efekcie"


func _format_workforce_detail(quote: Dictionary) -> String:
	var current: Variant = quote.get("current_employed_people")
	var predicted: Variant = quote.get("predicted_employed_people")
	var available: Variant = quote.get("available_workforce_people")
	if not current is int or not predicted is int:
		return "Pracujący modelowo: brak danych · dostępna siła robocza: brak danych"
	var workforce_text := _format_people(available, " osób") if available is int else "brak danych"
	return "Pracujący modelowo: %s → %s osób · dostępna siła robocza: %s" % [
		_format_people(current, ""), _format_people(predicted, ""), workforce_text]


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
