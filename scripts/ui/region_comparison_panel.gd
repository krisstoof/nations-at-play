extends PanelContainer
class_name RegionComparisonPanel

signal show_region_requested(region_id: String)

const ViewModel = preload("res://scripts/ui/region_comparison_view_model.gd")
const Money = preload("res://scripts/ui/finance_format.gd")
const Formatter = preload("res://scripts/ui/region_info_view_model.gd")

const COLUMN_WIDTHS := {
	"region_name": 210.0,
	"population_people": 210.0,
	"infrastructure_index": 95.0,
	"daily_production_pln": 215.0,
	"production_per_capita_pln": 165.0,
	"daily_tax_revenue_pln": 160.0,
	"available_housing_people": 250.0,
	"last_month_net_migration": 165.0,
}

var _reader
var _catalog
var _country_id := ""
var _rows: Array[Dictionary] = []
var _row_buttons: Dictionary = {}
var _sort_buttons: Dictionary = {}
var _sort_key := "population_people"
var _ascending := false
var _refresh_queued := false
var _data_dirty := true
var _refresh_count := 0
var _content := VBoxContainer.new()
var _table := VBoxContainer.new()
var _empty_message := Label.new()
var _period_label := Label.new()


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
	column.add_child(scroll)
	margin.add_child(column)
	add_child(margin)
	hide()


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


func _rebuild_rows_from_reader() -> void:
	_rows = ViewModel.build_rows(_reader, _catalog, _country_id)
	_refresh_count += 1
	_period_label.text = _period_text()
	_rebuild_rows()
	_data_dirty = false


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


func _flush_reader_refresh() -> void:
	_refresh_queued = false
	if not _data_dirty or not is_visible_in_tree():
		return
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
	var sorted := ViewModel.sort_rows(_rows, _sort_key, _ascending)
	for row in sorted:
		var region_id := str(row.get("region_id", ""))
		var button := Button.new()
		button.name = "RegionRow_" + region_id
		button.custom_minimum_size = Vector2(0, 38)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = "Wybierz województwo i otwórz jego panel bez przesuwania mapy.\n%s" \
			% str(row.get("migration_tooltip", ""))
		button.tooltip_text += _regional_signal_tooltip(row)
		button.pressed.connect(func() -> void: show_region_requested.emit(region_id))
		var cells := HBoxContainer.new()
		cells.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cells.add_theme_constant_override("separation", 6)
		_add_plain_cell(cells, _format_region_label(row, region_id),
			COLUMN_WIDTHS.region_name, HORIZONTAL_ALIGNMENT_LEFT)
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
