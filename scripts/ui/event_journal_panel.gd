extends PanelContainer
class_name EventJournalPanel

const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const ViewModel = preload("res://scripts/ui/event_journal_view_model.gd")
const Filter = preload("res://scripts/ui/event_journal_filter.gd")
const Report = preload("res://scripts/domain/world/investment_completion_report.gd")
const CancellationReport = preload("res://scripts/domain/world/investment_cancellation_report.gd")

signal show_region_requested(report: Dictionary)
signal monthly_report_requested
signal investment_requested(region_id: String, preferred_type_id: String, preferred_scale_id: String)

var _header := Label.new()
var _result_count := Label.new()
var _search := LineEdit.new()
var _region_filter := OptionButton.new()
var _scale_filter := OptionButton.new()
var _period_filter := OptionButton.new()
var _sort_filter := OptionButton.new()
var _clear_filters_button := Button.new()
var _list := ItemList.new()
var _empty_message := Label.new()
var _title := Label.new()
var _details := Label.new()
var _table := GridContainer.new()
var _impact := Label.new()
var _show_region_button := Button.new()
var _investment_button := Button.new()
var _previous_page_button := Button.new()
var _next_page_button := Button.new()
var _page_status := Label.new()
var _shown_range := Label.new()
var _close_button := Button.new()
var _monthly_report_button := Button.new()

var _view_model := ViewModel.new()
var _filter := Filter.new()
var _catalog
var _country_id := ""
var _active_region_ids: Array[String] = []
var _filtered_entries: Array[Dictionary] = []
var _page_entries: Array[Dictionary] = []
var _selected_event_id := ""
var _selected_report_id := ""
var _rendered_event_id := ""
var _current_page := 1
var _table_cells: Array[Label] = []
var _previous_focus: WeakRef
var _results_dirty := true
var _entry_content_dirty := false
var _updating_controls := false
var _list_rebuild_count := 0
var _detail_render_count := 0
var _table_cell_creation_count := 0
var _last_batch_update_usec := 0
var _results_refresh_queued := false
var _date_refresh_pending := false
var _pending_incremental_list_update := false
var _date_filter_refresh_count := 0
var _result_refresh_count := 0
var _last_date_filter_update_usec := 0
var _last_results_refresh_usec := 0
var _selection_visibility_request_id := 0
var _selection_visibility_queued := false
var _layout_viewport_size := Vector2.ZERO
var _layout_refresh_queued := false
var _layout_ui_scale := 1.0


func _ready() -> void:
	custom_minimum_size = Vector2(880, 560)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 9)
	margin.add_child(column)
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 12)
	_header.text = "Dziennik zdarzeń"
	_header.theme_type_variation = &"Heading"
	_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(_header)
	_result_count.theme_type_variation = &"Secondary"
	_result_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header_row.add_child(_result_count)
	_monthly_report_button.text = "Raport państwa"
	_monthly_report_button.tooltip_text = "Otwórz ostatni zamknięty raport miesięczny"
	_monthly_report_button.disabled = true
	_monthly_report_button.pressed.connect(func() -> void: monthly_report_requested.emit())
	header_row.add_child(_monthly_report_button)
	_close_button.text = "Zamknij"
	_close_button.pressed.connect(close_panel)
	header_row.add_child(_close_button)
	column.add_child(header_row)
	_build_filter_row(column)
	_build_content(column)
	_build_pagination_row(column)
	add_child(margin)
	_build_table_cells()
	visibility_changed.connect(_on_visibility_changed)
	minimum_size_changed.connect(_queue_viewport_layout)
	_search.text_changed.connect(_on_search_changed)
	_region_filter.item_selected.connect(_on_region_filter_selected)
	_scale_filter.item_selected.connect(_on_scale_filter_selected)
	_period_filter.item_selected.connect(_on_period_filter_selected)
	_sort_filter.item_selected.connect(_on_sort_filter_selected)
	_previous_page_button.pressed.connect(func() -> void: _change_page(_current_page - 1))
	_next_page_button.pressed.connect(func() -> void: _change_page(_current_page + 1))
	_set_option_items()
	_refresh_results(true)
	hide()


func configure(catalog, reports: Array[Dictionary] = [], country_id: String = "",
		active_region_ids: Array[String] = [], current_date: String = "",
		cancellation_reports: Array[Dictionary] = [],
		regional_signals: Array[Dictionary] = [],
		ai_decisions: Array[Dictionary] = []) -> void:
	if visible:
		close_panel()
	_catalog = catalog
	_country_id = country_id
	_active_region_ids = active_region_ids.duplicate()
	_active_region_ids.sort()
	_view_model.configure(reports, catalog, cancellation_reports, regional_signals, ai_decisions)
	_filter.clear()
	_filter.current_date = current_date
	_filtered_entries.clear()
	_page_entries.clear()
	_list.clear()
	_selected_event_id = ""
	_selected_report_id = ""
	_rendered_event_id = ""
	_current_page = 1
	_previous_focus = null
	_updating_controls = true
	_search.clear()
	_build_region_options()
	_sync_filter_controls()
	_updating_controls = false
	_results_dirty = true
	_entry_content_dirty = false
	_results_refresh_queued = false
	_date_refresh_pending = false
	_pending_incremental_list_update = false
	_last_date_filter_update_usec = 0
	_selection_visibility_request_id += 1
	_refresh_results(true, "", false)
	_render_empty_selection()


func set_monthly_report_available(available: bool) -> void:
	set_country_reports_available(available, false)


func set_country_reports_available(monthly_available: bool, annual_available: bool) -> void:
	var available := monthly_available or annual_available
	_monthly_report_button.disabled = not available
	_monthly_report_button.tooltip_text = "Otwórz ostatni zamknięty raport miesięczny lub roczny" \
		if available else "Raport będzie dostępny po zamknięciu pierwszego okresu."


func add_report(report: Dictionary) -> void:
	if CancellationReport.is_valid(report):
		add_reports([], [report])
	else:
		add_reports([report])


## Accept one already-batched simulation update. Existing entries are never copied or rebuilt one at a time.
func add_reports(reports: Array[Dictionary],
		cancellation_reports: Array[Dictionary] = []) -> void:
	var started_usec := Time.get_ticks_usec()
	if reports.is_empty() and cancellation_reports.is_empty():
		_last_batch_update_usec = Time.get_ticks_usec() - started_usec
		return
	var previous_revision := _view_model.get_revision()
	var added_report_ids: Array[String] = []
	var seen_report_ids: Dictionary = {}
	for report: Dictionary in reports + cancellation_reports:
		if not Report.is_valid(report) and not CancellationReport.is_valid(report):
			continue
		var report_id := str(report.report_id)
		if seen_report_ids.has(report_id) or not _view_model.get_entry_by_report_id(report_id).is_empty():
			continue
		seen_report_ids[report_id] = true
		added_report_ids.append(report_id)
	var changed := _view_model.add_reports(reports, cancellation_reports)
	if not changed:
		_last_batch_update_usec = Time.get_ticks_usec() - started_usec
		return
	var added_entries: Array[Dictionary] = []
	for report_id: String in added_report_ids:
		var entry := _view_model.get_entry_by_report_id(report_id)
		if not entry.is_empty():
			added_entries.append(entry)
	_filter.add_entries_to_cache(added_entries, previous_revision, _view_model.get_revision())
	_results_dirty = true
	if visible:
		_pending_incremental_list_update = true
		_queue_results_refresh()
	else:
		_refresh_results(false, _selected_event_id, true, true)
	_last_batch_update_usec = Time.get_ticks_usec() - started_usec


func add_ai_decision(decision: Dictionary) -> void:
	var previous_revision := _view_model.get_revision()
	var entry := _view_model.add_ai_decision(decision)
	if entry.is_empty():
		return
	_filter.add_entries_to_cache([entry], previous_revision, _view_model.get_revision())
	_results_dirty = true
	if visible:
		_queue_results_refresh()
	else:
		_refresh_results(false, _selected_event_id)


func set_regional_signals(signals: Array[Dictionary]) -> void:
	var selected_before := _view_model.get_entry_by_event_id(_selected_event_id).duplicate(true)
	if not _view_model.set_regional_signals(signals):
		return
	var selected_after := _view_model.get_entry_by_event_id(_selected_event_id)
	_entry_content_dirty = true
	if not selected_before.is_empty() and selected_before != selected_after:
		_rendered_event_id = ""
	_results_dirty = true
	if visible:
		_queue_results_refresh()
	else:
		_refresh_results(false, _selected_event_id)


func set_current_date(current_date: String) -> void:
	if not _filter.set_current_date(current_date):
		return
	_results_dirty = true
	if visible:
		_date_refresh_pending = true
		_last_date_filter_update_usec = 0
		_queue_results_refresh()


func open_panel() -> void:
	if visible:
		_queue_selected_item_visibility()
		return
	var viewport := get_viewport()
	var focus_owner = viewport.gui_get_focus_owner() if viewport != null else null
	_previous_focus = weakref(focus_owner) if focus_owner != null else null
	if _results_dirty:
		_refresh_results(false, _selected_event_id)
		_date_refresh_pending = false
		_results_refresh_queued = false
	show()
	move_to_front()
	_search.grab_focus()
	_render_selected_report()
	_queue_selected_item_visibility()


func close_panel() -> void:
	if not visible:
		return
	hide()
	var focus_owner = _previous_focus.get_ref() if _previous_focus != null else null
	_previous_focus = null
	if is_instance_valid(focus_owner) and focus_owner is Control \
			and focus_owner.is_visible_in_tree() and focus_owner.focus_mode != Control.FOCUS_NONE:
		focus_owner.grab_focus()
	else:
		_search.release_focus()


func toggle_panel() -> void:
	if visible:
		close_panel()
	else:
		open_panel()


func select_report(report_id: String) -> bool:
	var entry := _view_model.get_entry_by_report_id(report_id)
	if entry.is_empty():
		return false
	return select_event(str(entry.get("event_id", "")))


func select_event(event_id: String) -> bool:
	var entry := _view_model.get_entry_by_event_id(event_id)
	if entry.is_empty():
		return false
	if _results_dirty:
		_refresh_pending_results_now()
	var result_index := _find_event_index(_filtered_entries, event_id)
	if result_index < 0:
		_filter.clear()
		_updating_controls = true
		_search.clear()
		_sync_filter_controls()
		_updating_controls = false
		_results_dirty = true
		_refresh_results(true)
		result_index = _find_event_index(_filtered_entries, event_id)
	if result_index < 0:
		return false
	_current_page = result_index / Filter.PAGE_SIZE + 1
	_selected_event_id = event_id
	_selected_report_id = str(entry.get("report_id", ""))
	_refresh_page(true, false, true)
	return true


func get_reports() -> Array[Dictionary]:
	return _view_model.get_report_dictionaries()


func get_entries() -> Array[Dictionary]:
	return _view_model.get_entries()


func has_reports() -> bool:
	return not _view_model.get_entries().is_empty()


func get_result_count() -> int:
	return _filtered_entries.size()


func get_page_count() -> int:
	return Filter.page_count(_filtered_entries.size())


func get_page_entries() -> Array[Dictionary]:
	return _page_entries.duplicate()


func get_filter() -> EventJournalFilter:
	return _filter


func get_last_date_filter_update_usec() -> int:
	return _last_date_filter_update_usec


func get_last_results_refresh_usec() -> int:
	return _last_results_refresh_usec


func layout_in_viewport(viewport_size: Vector2, ui_scale: float = 1.0) -> void:
	_layout_viewport_size = viewport_size
	_layout_ui_scale = maxf(ui_scale, 0.01)
	_apply_viewport_layout()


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
		var scale_overlay := parent.get_node_or_null("MapScaleOverlay") as Control
		if is_instance_valid(scale_overlay) and scale_overlay.visible:
			safe_bottom = minf(safe_bottom, scale_overlay.get_global_rect().position.y - 8.0)
	var available_height := maxf(0.0, safe_bottom - safe_top)
	var available_width := maxf(0.0, viewport_size.x - 56.0)
	var panel_size := Vector2(minf(1380.0, available_width / _layout_ui_scale),
		minf(780.0, available_height / _layout_ui_scale))
	panel_size.x = maxf(0.0, panel_size.x)
	panel_size.y = maxf(0.0, panel_size.y)
	custom_minimum_size = panel_size
	size = panel_size
	position = Vector2((viewport_size.x - panel_size.x * _layout_ui_scale) * 0.5,
		safe_top + (available_height - panel_size.y * _layout_ui_scale) * 0.5)


func _queue_viewport_layout() -> void:
	if _layout_viewport_size == Vector2.ZERO or _layout_refresh_queued:
		return
	_layout_refresh_queued = true
	get_tree().process_frame.connect(_apply_deferred_viewport_layout, CONNECT_ONE_SHOT)


func _apply_deferred_viewport_layout() -> void:
	_layout_refresh_queued = false
	if is_inside_tree():
		call_deferred("_apply_viewport_layout")


func _build_filter_row(column: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_search.placeholder_text = "Szukaj regionu…"
	_search.clear_button_enabled = true
	_search.custom_minimum_size.x = 180
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_search)
	_region_filter.tooltip_text = "Region aktywnego państwa"
	_region_filter.custom_minimum_size.x = 150
	row.add_child(_region_filter)
	_scale_filter.tooltip_text = "Skala inwestycji"
	_scale_filter.custom_minimum_size.x = 145
	row.add_child(_scale_filter)
	_period_filter.tooltip_text = "Okres względem daty symulacji"
	_period_filter.custom_minimum_size.x = 145
	row.add_child(_period_filter)
	_sort_filter.tooltip_text = "Kolejność wydarzeń"
	_sort_filter.custom_minimum_size.x = 135
	row.add_child(_sort_filter)
	_clear_filters_button.text = "Wyczyść filtry"
	_clear_filters_button.pressed.connect(_clear_filters)
	row.add_child(_clear_filters_button)
	column.add_child(row)


func _build_content(column: VBoxContainer) -> void:
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.split_offset = -400
	_list.custom_minimum_size = Vector2(420, 280)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.max_columns = 1
	_list.max_text_lines = 2
	_list.select_mode = ItemList.SELECT_SINGLE
	_list.allow_reselect = true
	_list.item_selected.connect(_on_event_selected)
	var list_column := VBoxContainer.new()
	list_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_message.text = "Brak wydarzeń. Tutaj pojawią się wyniki ukończonych inwestycji."
	_empty_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_message.theme_type_variation = &"Secondary"
	_empty_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_message.hide()
	list_column.add_child(_empty_message)
	var list_viewport := Control.new()
	list_viewport.custom_minimum_size = Vector2(420, 280)
	list_viewport.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_viewport.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_viewport.clip_contents = true
	_list.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	list_viewport.add_child(_list)
	list_column.add_child(list_viewport)
	split.add_child(list_column)
	var detail_scroll := ScrollContainer.new()
	detail_scroll.custom_minimum_size = Vector2(390, 280)
	detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var detail_column := VBoxContainer.new()
	detail_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_column.add_theme_constant_override("separation", 8)
	_title.theme_type_variation = &"Heading"
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_column.add_child(_title)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_column.add_child(_details)
	_table.columns = 4
	_table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_table.add_theme_constant_override("h_separation", 8)
	_table.add_theme_constant_override("v_separation", 6)
	detail_column.add_child(_table)
	_impact.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_impact.theme_type_variation = &"Secondary"
	detail_column.add_child(_impact)
	_show_region_button.text = "Pokaż region"
	_show_region_button.pressed.connect(_show_region)
	detail_column.add_child(_show_region_button)
	_investment_button.name = "OpenInvestmentFromSignalButton"
	_investment_button.text = "Sprawdź inwestycje"
	_investment_button.pressed.connect(_open_signal_investment)
	detail_column.add_child(_investment_button)
	detail_scroll.add_child(detail_column)
	var details_viewport := Control.new()
	details_viewport.custom_minimum_size = Vector2(390, 280)
	details_viewport.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details_viewport.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details_viewport.clip_contents = true
	detail_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	details_viewport.add_child(detail_scroll)
	split.add_child(details_viewport)
	column.add_child(split)


func _build_pagination_row(column: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_shown_range.theme_type_variation = &"Secondary"
	_shown_range.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_shown_range)
	_previous_page_button.text = "Poprzednia"
	row.add_child(_previous_page_button)
	_page_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(_page_status)
	_next_page_button.text = "Następna"
	row.add_child(_next_page_button)
	column.add_child(row)


func _build_table_cells() -> void:
	for row_index in 5:
		for column_index in 4:
			var cell := Label.new()
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cell.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cell.theme_type_variation = &"Secondary" if row_index == 0 else &""
			_table.add_child(cell)
			_table_cells.append(cell)
			_table_cell_creation_count += 1


func _set_option_items() -> void:
	_scale_filter.clear()
	_scale_filter.add_item("Wszystkie skale")
	for pair: Array in [
		["SMALL", "Mała"], ["MEDIUM", "Średnia"], ["LARGE", "Duża"],
	]:
		_scale_filter.add_item(pair[1])
		_scale_filter.set_item_metadata(_scale_filter.item_count - 1, pair[0])
	_period_filter.clear()
	for pair: Array in [
		[Filter.PERIOD_ALL, "Cała historia"],
		[Filter.PERIOD_30_DAYS, "Ostatnie 30 dni"],
		[Filter.PERIOD_90_DAYS, "Ostatnie 90 dni"],
		[Filter.PERIOD_365_DAYS, "Ostatnie 365 dni"],
		[Filter.PERIOD_CURRENT_YEAR, "Bieżący rok"],
	]:
		_period_filter.add_item(pair[1])
		_period_filter.set_item_metadata(_period_filter.item_count - 1, pair[0])
	_sort_filter.clear()
	_sort_filter.add_item("Najnowsze")
	_sort_filter.set_item_metadata(0, Filter.SORT_NEWEST)
	_sort_filter.add_item("Najstarsze")
	_sort_filter.set_item_metadata(1, Filter.SORT_OLDEST)


func _build_region_options() -> void:
	_region_filter.clear()
	_region_filter.add_item("Wszystkie regiony")
	_region_filter.set_item_metadata(0, "")
	var options: Array[Dictionary] = []
	if _catalog == null:
		return
	var seen: Dictionary = {}
	for region_id: String in _active_region_ids:
		var definition = _catalog.get_region(region_id)
		if definition == null or definition.country_id != _country_id or seen.has(region_id):
			continue
		seen[region_id] = true
		var name := str(definition.name).strip_edges()
		options.append({"id": region_id, "name": name if not name.is_empty() else "Nieznany region"})
	options.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_name := Filter.normalize_search(str(a.name))
		var b_name := Filter.normalize_search(str(b.name))
		return a_name < b_name if a_name != b_name else str(a.id) < str(b.id)
	)
	for option: Dictionary in options:
		_region_filter.add_item(str(option.name))
		_region_filter.set_item_metadata(_region_filter.item_count - 1, str(option.id))


func _sync_filter_controls() -> void:
	for index in _region_filter.item_count:
		if str(_region_filter.get_item_metadata(index)) == _filter.region_id:
			_region_filter.select(index)
			break
	_scale_filter.select(0)
	for index in range(1, _scale_filter.item_count):
		if str(_scale_filter.get_item_metadata(index)) == _filter.investment_scale:
			_scale_filter.select(index)
			break
	for index in _period_filter.item_count:
		if str(_period_filter.get_item_metadata(index)) == _filter.period:
			_period_filter.select(index)
			break
	_sort_filter.select(1 if _filter.sort_order == Filter.SORT_OLDEST else 0)


func _refresh_results(reset_page: bool, preferred_event_id: String = "",
		select_first_if_needed: bool = true, incremental_list_update: bool = false) -> void:
	var started_usec := Time.get_ticks_usec()
	var old_page := _current_page
	var old_selected := _selected_event_id
	_filtered_entries = _filter.filter_entries(
		_view_model.get_sorted_entries(_filter.sort_order), _view_model.get_revision())
	var selected_to_keep := preferred_event_id if not preferred_event_id.is_empty() else old_selected
	if not _filter.result_set_changed and not reset_page and selected_to_keep == old_selected \
			and not _entry_content_dirty:
		_results_dirty = false
		_pending_incremental_list_update = false
		_last_results_refresh_usec = Time.get_ticks_usec() - started_usec
		_record_date_filter_refresh(started_usec)
		return
	_result_refresh_count += 1
	var selected_index := _find_event_index(_filtered_entries, selected_to_keep)
	if selected_index >= 0:
		_current_page = selected_index / Filter.PAGE_SIZE + 1
	elif reset_page:
		_current_page = 1
	else:
		_current_page = clampi(old_page, 1, Filter.page_count(_filtered_entries.size()))
	_refresh_page(select_first_if_needed and selected_index < 0, incremental_list_update)
	_results_dirty = false
	_entry_content_dirty = false
	_pending_incremental_list_update = false
	_record_date_filter_refresh(started_usec)
	if visible and (old_selected != _selected_event_id or _rendered_event_id != _selected_event_id):
		_render_selected_report()
	_last_results_refresh_usec = Time.get_ticks_usec() - started_usec


func _refresh_page(select_first_if_needed: bool, incremental_list_update: bool = false,
		ensure_selected_visible: bool = false) -> void:
	var paging := Filter.pagination(_filtered_entries.size(), _current_page)
	_current_page = int(paging.page)
	var new_page := Filter.page_entries(_filtered_entries, _current_page)
	var previous_page := _page_entries
	var page_changed := not _same_event_ids(previous_page, new_page) \
		or not _list_matches_entries(previous_page)
	_page_entries = new_page
	if page_changed and incremental_list_update and _can_insert_page_entries(previous_page, new_page):
		var existing_ids: Dictionary = {}
		var list_ids: Array[String] = []
		for old_entry: Dictionary in previous_page:
			var old_id := str(old_entry.event_id)
			existing_ids[old_id] = true
			list_ids.append(old_id)
		for index in new_page.size():
			var entry: Dictionary = new_page[index]
			var event_id := str(entry.event_id)
			if existing_ids.has(event_id):
				continue
			var appended_index := _list.add_item(_list_text(entry))
			_list.set_item_tooltip(appended_index, _list_tooltip(entry))
			_list.set_item_metadata(appended_index, event_id)
			list_ids.append(event_id)
			existing_ids[event_id] = true
		for index in new_page.size():
			var desired_event_id := str(new_page[index].event_id)
			var current_index := list_ids.find(desired_event_id)
			if current_index < 0 or current_index == index:
				continue
			_list.move_item(current_index, index)
			list_ids.remove_at(current_index)
			list_ids.insert(index, desired_event_id)
		page_changed = false
	if page_changed:
		_list.clear()
		for entry: Dictionary in _page_entries:
			var index := _list.add_item(_list_text(entry))
			_list.set_item_tooltip(index, _list_tooltip(entry))
			_list.set_item_metadata(index, str(entry.event_id))
		_list_rebuild_count += 1
	elif _entry_content_dirty and _list_matches_entries(_page_entries):
		for index in _page_entries.size():
			var entry: Dictionary = _page_entries[index]
			var item_text := _list_text(entry)
			var item_tooltip := _list_tooltip(entry)
			if _list.get_item_text(index) != item_text:
				_list.set_item_text(index, item_text)
			if _list.get_item_tooltip(index) != item_tooltip:
				_list.set_item_tooltip(index, item_tooltip)
	var selected_index := _find_event_index(_page_entries, _selected_event_id)
	if selected_index < 0 and select_first_if_needed and not _page_entries.is_empty():
		selected_index = 0
		_selected_event_id = str(_page_entries[0].event_id)
		_selected_report_id = str(_page_entries[0].report_id)
	if selected_index >= 0:
		_list.select(selected_index)
		if ensure_selected_visible:
			_queue_selected_item_visibility()
	else:
		_selected_event_id = ""
		_selected_report_id = ""
		_list.deselect_all()
	_result_count.text = "%d %s" % [_filtered_entries.size(), _event_word(_filtered_entries.size())]
	_shown_range.text = "Wyświetlono %d–%d z %d %s" % [
		paging.first, paging.last, paging.total, _event_word(int(paging.total))]
	_page_status.text = "Strona %d z %d" % [paging.page, paging.page_count]
	_previous_page_button.disabled = paging.page <= 1
	_next_page_button.disabled = paging.page >= paging.page_count
	_empty_message.text = "Brak wydarzeń. Tutaj pojawią się wyniki ukończonych inwestycji." \
		if _view_model.get_entries().is_empty() else "Brak wydarzeń spełniających wybrane kryteria."
	_empty_message.visible = _filtered_entries.is_empty()
	if _filtered_entries.is_empty():
		_render_empty_selection()
	elif visible and _rendered_event_id != _selected_event_id:
		_render_selected_report()


func _queue_results_refresh() -> void:
	if _results_refresh_queued or not is_inside_tree():
		return
	_results_refresh_queued = true
	call_deferred("_flush_queued_results_refresh")


func _flush_queued_results_refresh() -> void:
	_results_refresh_queued = false
	if not visible or not _results_dirty:
		return
	_refresh_pending_results_now()


func _refresh_pending_results_now() -> void:
	_results_refresh_queued = false
	if not _results_dirty:
		return
	_refresh_results(false, _selected_event_id, true, _pending_incremental_list_update)


func _record_date_filter_refresh(started_usec: int) -> void:
	if not _date_refresh_pending:
		return
	_last_date_filter_update_usec = Time.get_ticks_usec() - started_usec
	_date_filter_refresh_count += 1
	_date_refresh_pending = false


func _queue_selected_item_visibility() -> void:
	_selection_visibility_request_id += 1
	if _selection_visibility_queued:
		return
	_selection_visibility_queued = true
	get_tree().process_frame.connect(_queue_deferred_selected_item_visibility, CONNECT_ONE_SHOT)


func _queue_deferred_selected_item_visibility() -> void:
	_selection_visibility_queued = false
	call_deferred("_ensure_selected_item_visible_after_layout", _selection_visibility_request_id)


func _ensure_selected_item_visible_after_layout(request_id: int) -> void:
	if request_id != _selection_visibility_request_id or not is_visible_in_tree():
		return
	var selected_index := _find_event_index(_page_entries, _selected_event_id)
	if selected_index < 0 or selected_index >= _list.get_item_count():
		return
	_list.force_update_list_size()
	_list.ensure_current_is_visible()


func _list_text(entry: Dictionary) -> String:
	if str(entry.get("event_type", "")) == ViewModel.EVENT_REGIONAL_PROBLEM:
		return "%s · %s · %s" % [
			Formatter.format_date(str(entry.get("occurrence_date", ""))),
			str(entry.get("region_name", "Nieznany region")),
			str(entry.get("short_title", "Sygnał regionalny"))]
	if str(entry.get("event_type", "")) == ViewModel.EVENT_AI_DECISION:
		return "%s · %s · %s" % [
			Formatter.format_date(str(entry.get("occurrence_date", ""))),
			str(entry.get("country_id", "Kraj")),
			str(entry.get("short_title", "Decyzja AI"))]
	var short_scale: String = {
		"SMALL": "Mała", "MEDIUM": "Średnia", "LARGE": "Duża",
	}.get(str(entry.investment_scale), "Inwestycja")
	if str(entry.get("event_type", "")) == ViewModel.EVENT_INVESTMENT_CANCELLED:
		return "%s · %s · anulowano · zwrot %s zł" % [
			Formatter.format_date(str(entry.occurrence_date)), entry.region_name,
			Formatter.format_population(int(entry.get("refund_pln", 0)))]
	return "%s · %s · %s · %s · %s" % [
		Formatter.format_date(str(entry.occurrence_date)), entry.region_name,
		short_scale, str(entry.get("project_type_name", "Inwestycja")),
		str(entry.get("project_effect_text", "Brak danych o efekcie projektu"))]


func _list_tooltip(entry: Dictionary) -> String:
	return "%s\n%s" % [entry.get("short_title", "Wydarzenie"),
		entry.get("summary", "")]


func _can_insert_page_entries(previous: Array[Dictionary], updated: Array[Dictionary]) -> bool:
	if not _list_matches_entries(previous):
		return false
	var updated_ids: Dictionary = {}
	for entry: Dictionary in updated:
		updated_ids[str(entry.event_id)] = true
	for entry: Dictionary in previous:
		if not updated_ids.has(str(entry.event_id)):
			return false
	return true


func _list_matches_entries(entries: Array[Dictionary]) -> bool:
	if _list.get_item_count() != entries.size():
		return false
	for index in entries.size():
		if str(_list.get_item_metadata(index)) != str(entries[index].event_id):
			return false
	return true


func _same_event_ids(a: Array[Dictionary], b: Array[Dictionary]) -> bool:
	if a.size() != b.size():
		return false
	for index in a.size():
		if str(a[index].get("event_id", "")) != str(b[index].get("event_id", "")):
			return false
	return true


func _change_page(page: int) -> void:
	_current_page = clampi(page, 1, Filter.page_count(_filtered_entries.size()))
	_selected_event_id = ""
	_selected_report_id = ""
	_rendered_event_id = ""
	_refresh_page(true)
	_render_selected_report()


func _on_search_changed(value: String) -> void:
	if _updating_controls:
		return
	_filter.search_text = value
	_results_dirty = true
	_refresh_results(true)


func _on_region_filter_selected(index: int) -> void:
	if _updating_controls:
		return
	_filter.region_id = str(_region_filter.get_item_metadata(index))
	_results_dirty = true
	_refresh_results(true)


func _on_scale_filter_selected(index: int) -> void:
	if _updating_controls:
		return
	_filter.investment_scale = str(_scale_filter.get_item_metadata(index)) if index > 0 else ""
	_results_dirty = true
	_refresh_results(true)


func _on_period_filter_selected(index: int) -> void:
	if _updating_controls:
		return
	_filter.period = str(_period_filter.get_item_metadata(index))
	_results_dirty = true
	_refresh_results(true)


func _on_sort_filter_selected(index: int) -> void:
	if _updating_controls:
		return
	_filter.sort_order = str(_sort_filter.get_item_metadata(index))
	_results_dirty = true
	_refresh_results(false, _selected_event_id)


func _clear_filters() -> void:
	var selected_event := _selected_event_id
	_filter.clear()
	_updating_controls = true
	_search.clear()
	_sync_filter_controls()
	_updating_controls = false
	_results_dirty = true
	_refresh_results(false, selected_event)


func _on_event_selected(index: int) -> void:
	if index < 0 or index >= _page_entries.size():
		return
	var entry: Dictionary = _page_entries[index]
	_selected_event_id = str(entry.event_id)
	_selected_report_id = str(entry.report_id)
	_rendered_event_id = ""
	_render_selected_report()


func _render_selected_report() -> void:
	if not is_visible_in_tree():
		return
	var entry := _view_model.get_entry_by_event_id(_selected_event_id)
	if entry.is_empty():
		_render_empty_selection()
		return
	_render_report(entry)


func _render_report(entry: Dictionary) -> void:
	if not is_visible_in_tree() or _rendered_event_id == str(entry.event_id):
		return
	_investment_button.hide()
	if str(entry.get("event_type", "")) == ViewModel.EVENT_REGIONAL_PROBLEM:
		_render_regional_problem(entry)
		_rendered_event_id = str(entry.event_id)
		return
	if str(entry.get("event_type", "")) == ViewModel.EVENT_AI_DECISION:
		_render_ai_decision(entry)
		_rendered_event_id = str(entry.event_id)
		return
	var report: Dictionary = entry.report
	_detail_render_count += 1
	_title.text = str(entry.short_title)
	if str(entry.get("event_type", "")) == ViewModel.EVENT_INVESTMENT_CANCELLED:
		_render_cancellation_report(entry, report)
		_rendered_event_id = str(entry.event_id)
		return
	_details.text = "%s · %s\nData rozpoczęcia: %s\nData ukończenia: %s\nKoszt poniesiony przy zleceniu: %s zł" % [
		entry.scale_name, str(entry.get("project_type_name", "Inwestycja")),
		Formatter.format_date(str(report.start_date)),
		Formatter.format_date(str(report.completion_date)), Formatter.format_population(int(report.cost_pln))]
	var rows: Array[Array] = [["Wskaźnik", "Przed", "Po", "Zmiana"]]
	var type_id := str(report.get("investment_type_id", "TRANSPORT"))
	var effect_context := ""
	if type_id == "TRANSPORT":
		rows.append(["Infrastruktura", "%s pkt" % Formatter.format_population(int(report.infrastructure_before)),
			"%s pkt" % Formatter.format_population(int(report.infrastructure_after)),
			_signed(int(report.infrastructure_after) - int(report.infrastructure_before)) + " pkt"])
		var maintenance_before: int = int(report.get("maintenance_cost_before_pln", 0))
		var maintenance_after: int = int(report.get("maintenance_cost_after_pln", 0))
		rows.append(["Utrzymanie infrastruktury", "%s zł/d" % Formatter.format_population(maintenance_before),
			"%s zł/d" % Formatter.format_population(maintenance_after),
			_signed(maintenance_after - maintenance_before) + " zł/d"])
		effect_context = "Transport zmienia produktywność i koszt utrzymania; rozliczenie nowych wartości zaczyna się następnego dnia."
	elif type_id == "ECONOMIC_SITE":
		var bonus_before: int = int(report.get("employment_bonus_before_bps", 0))
		var bonus_after: int = int(report.get("employment_bonus_after_bps", bonus_before))
		rows.append(["Bonus zatrudnienia", "%s pb" % Formatter.format_population(bonus_before),
			"%s pb" % Formatter.format_population(bonus_after),
			_signed(bonus_after - bonus_before) + " pb"])
		effect_context = "Bonus może zwiększyć modelowaną liczbę pracujących w granicach dostępnej zdolności zatrudnienia."
	elif type_id == "HOUSING":
		var housing_before: Variant = report.get("housing_capacity_before_people")
		var housing_after: Variant = report.get("housing_capacity_after_people")
		if housing_before is int and housing_after is int:
			rows.append(["Pojemność mieszkaniowa", Formatter.format_population(housing_before),
				Formatter.format_population(housing_after),
				_signed(housing_after - housing_before) + " miejsc"])
		else:
			rows.append(["Pojemność mieszkaniowa", "Brak danych", "Brak danych", "Brak danych"])
		effect_context = "Projekt zwiększa pojemność, ale nie tworzy ludności. Migracje korzystają z nowych miejsc przy zamknięciu miesiąca."
	if report.get("attractiveness_before") is int and report.get("attractiveness_after") is int:
		rows.append(["Atrakcyjność migracyjna", "%s/100" % report.attractiveness_before,
			"%s/100" % report.attractiveness_after,
			_signed(int(report.attractiveness_after) - int(report.attractiveness_before))])
	var explanation := "Porównanie przy stałej populacji %s osób. Zmiany ludności po ukończeniu nie są przypisywane projektowi." % Formatter.format_population(int(report.population_people)) \
		if report.population_people != null else "Brak danych populacyjnych; wpływ gospodarczy pozostaje nieznany."
	if report.economy_before.is_empty() or report.economy_after.is_empty():
		for label in ["Produkcja dzienna", "Podatki dzienne", "Środki na inwestycje dziennie"]:
			rows.append([label, "Brak danych", "Brak danych", "Brak danych"])
		_impact.text = effect_context + " " + explanation
	else:
		for metric: Array in [
			["Produkcja dzienna", "daily_production_pln"],
			["Podatki dzienne", "daily_tax_revenue_pln"],
			["Środki na inwestycje dziennie", "daily_investment_contribution_pln"],
		]:
			var before: int = report.economy_before[metric[1]]
			var after: int = report.economy_after[metric[1]]
			rows.append([str(metric[0]), "%s zł/d" % Formatter.format_population(before),
				"%s zł/d" % Formatter.format_population(after), "%s zł/d" % _signed(after - before)])
		var production_delta: int = report.economy_after.daily_production_pln - report.economy_before.daily_production_pln
		var contribution_delta: int = report.economy_after.daily_investment_contribution_pln - report.economy_before.daily_investment_contribution_pln
		_impact.text = "%s Produkcja modelowa: %s zł/d; wkład do budżetu inwestycyjnego: %s zł/d. Są to wartości modelu, nie gwarantowany dochód firm.\n%s" % [
			effect_context, _signed(production_delta), _signed(contribution_delta), explanation]
	_fill_table(rows)
	_show_region_button.disabled = not _can_navigate(entry)
	_rendered_event_id = str(entry.event_id)


func _render_regional_problem(entry: Dictionary) -> void:
	_detail_render_count += 1
	_title.text = str(entry.get("short_title", "Sygnał regionalny"))
	var period_start := str(entry.get("period_start_date", ""))
	var period_end := str(entry.get("period_end_date", ""))
	var evaluation_date := str(entry.get("evaluation_date", period_end))
	var evaluation_status := str(entry.get("evaluation_status", "confirmed"))
	var place := str(entry.get("region_name", "Nieznany region"))
	var place_type := "Region" if not str(entry.get("region_id", "")).is_empty() else "Kraj"
	_details.text = "%s: %s\nAktywny od: %s\nOstatnia ocena: %s\nOkres danych: %s–%s" % [
		place_type, place, Formatter.format_date(str(entry.get("occurrence_date", ""))),
		Formatter.format_date(evaluation_date), Formatter.format_date(period_start),
		Formatter.format_date(period_end)]
	var condition_status := "Dane potwierdzają problem"
	if evaluation_status == "unavailable":
		var unavailable_since := str(entry.get("evaluation_unavailable_since_date", ""))
		condition_status = "Brak danych do oceny od %s" % Formatter.format_date(unavailable_since)
		_details.text += "\nBrak danych od: %s; zachowano ostatni znany pomiar." % \
			Formatter.format_date(unavailable_since)
	var metric_value: Variant = entry.get("metric_value")
	var metric_text := str(metric_value)
	if metric_value is float:
		metric_text = "%.1f" % metric_value
	var rows: Array[Array] = [
		["Metryka", "Wartość", "Próg", ""],
		[str(entry.get("metric_label", "Sygnał")), metric_text,
			str(entry.get("threshold_label", entry.get("threshold", ""))), ""],
		["Status warunku", condition_status, "", ""],
	]
	_fill_table(rows)
	_impact.text = str(entry.get("summary", entry.get("context", "")))
	_show_region_button.disabled = not _can_navigate(entry)
	var signal_type := str(entry.get("signal_type", ""))
	var preferred_type := _recommended_type_for_signal(signal_type)
	_investment_button.visible = not str(entry.get("region_id", "")).is_empty()
	_investment_button.disabled = not _can_navigate(entry) \
		or str(entry.get("evaluation_status", "confirmed")) == "unavailable"
	if signal_type == "blocked_housing_capacity":
		_investment_button.text = "Sprawdź mieszkalnictwo"
		_investment_button.tooltip_text = "Brak wolnych miejsc jest potwierdzony. Projekt zwiększa pojemność, ale nie gwarantuje napływu; migracje rozliczają się co miesiąc."
	elif signal_type == "infrastructure_gap":
		_investment_button.text = "Sprawdź transport"
		_investment_button.tooltip_text = "Sygnał pokazuje lukę infrastruktury. Wybór i wycena nie zlecają projektu."
	elif signal_type == "negative_net_migration":
		_investment_button.text = "Otwórz wybór inwestycji"
		_investment_button.tooltip_text = "Ujemne saldo samo nie rozstrzyga przyczyny. Formularz pokaże dostępne typy i ograniczenia bez automatycznego zlecenia."
	else:
		_investment_button.text = "Brak działania regionalnego"
		_investment_button.tooltip_text = "Sygnał dotyczy kraju lub nie wskazuje obsługiwanego działania regionalnego."
	if str(entry.get("evaluation_status", "confirmed")) == "unavailable":
		_investment_button.text = "Brak świeżych danych"
		_investment_button.tooltip_text = "Nie ma bieżących danych do potwierdzenia działania. Zachowano ostatni znany pomiar."
	if not _can_navigate(entry):
		_investment_button.tooltip_text = "Region nie jest dostępny w tej kampanii."
	_investment_button.set_meta("preferred_type_id", preferred_type)


func _render_ai_decision(entry: Dictionary) -> void:
	_detail_render_count += 1
	var decision: Dictionary = entry.get("ai_decision", {})
	_title.text = str(entry.get("short_title", "Decyzja AI"))
	var action_id := str(decision.get("action_id", ""))
	var action_names := {"policy_housing": "Projekt mieszkaniowy",
		"policy_transport": "Projekt transportowy", "diplomacy_accept": "Przyjęcie oferty",
		"diplomacy_reject": "Odrzucenie oferty", "diplomacy_counter": "Kontrpropozycja",
		"wait": "Oczekiwanie"}
	_details.text = "Państwo: %s\nData decyzji: %s\nRegion: %s\nWynik: %s" % [
		str(decision.get("country_id", entry.get("country_id", ""))),
		Formatter.format_date(str(decision.get("date", ""))),
		str(entry.get("region_name", "Kraj")), _ai_outcome_name(str(decision.get("outcome", "")))]
	var rejected: Dictionary = decision.get("rejected_alternative", {})
	var rows: Array[Array] = [
		["Pole", "Wartość", "", ""],
		["Cel", str(decision.get("goal_id", "")).replace("_", " "), "", ""],
		["Działanie", str(action_names.get(action_id, action_id)), "", ""],
		["Koszt", "%s zł" % Formatter.format_population(int(decision.get("cost_pln", 0))), "", ""],
		["Alternatywa odrzucona", str(rejected.get("action_id", "brak")).replace("_", " ") \
			+ (" · " + str(rejected.get("reason", "")) if rejected.has("reason") else ""), "", ""],
	]
	_fill_table(rows)
	_impact.text = str(decision.get("rationale", "Brak zapisanego uzasadnienia."))
	_show_region_button.disabled = not _can_navigate(entry)
	_investment_button.hide()


func _ai_outcome_name(outcome: String) -> String:
	match outcome:
		"EXECUTED":
			return "Wykonano"
		"WAITED":
			return "Oczekiwanie"
		"ESCALATED":
			return "Przekazano graczowi"
		"EXPIRED":
			return "Wygasło"
		"BLOCKED":
			return "Zablokowano"
	return "Brak wyniku"


func _render_cancellation_report(entry: Dictionary, report: Dictionary) -> void:
	_details.text = "%s\nData rozpoczęcia: %s\nData anulowania: %s\nKoszt poniesiony przy zleceniu: %s zł" % [
		entry.scale_name, Formatter.format_date(str(report.start_date)),
		Formatter.format_date(str(report.cancellation_date)), Formatter.format_population(int(report.cost_pln))]
	var rows: Array[Array] = [
		["Pozycja", "Kwota", "", ""],
		["Koszt przed anulowaniem", "%s zł" % Formatter.format_population(int(report.cost_pln)), "", ""],
		["Zwrot ujęty w księdze", "%s zł" % Formatter.format_population(int(report.refund_pln)), "", ""],
		["Koszt netto", "%s zł" % Formatter.format_population(int(report.net_cost_pln)), "", ""],
		["Postęp", "%d/%d dni · pozostało %d" % [int(report.completed_days),
			int(report.duration_days), int(report.remaining_days)], "", ""],
	]
	_fill_table(rows)
	_impact.text = "Częściowy zwrot został doliczony do dostępnych środków w dniu anulowania i zapisany jako osobna pozycja księgi. Ukończony efekt infrastruktury nie został zastosowany."
	_show_region_button.disabled = not _can_navigate(entry)


func _fill_table(rows: Array[Array]) -> void:
	for row_index in 5:
		for column_index in 4:
			var cell: Label = _table_cells[row_index * 4 + column_index]
			cell.text = str(rows[row_index][column_index]) \
				if row_index < rows.size() and column_index < rows[row_index].size() else ""
			cell.theme_type_variation = &"Secondary" if row_index == 0 else &""
			cell.remove_theme_color_override("font_color")
			if row_index > 0 and column_index == 3:
				var change_text: String = cell.text
				if change_text.begins_with("+") or change_text.begins_with("−") or change_text.begins_with("-"):
					cell.add_theme_color_override("font_color", Color("7bc49a") if change_text.begins_with("+") else Color("e07a78"))
				elif not change_text.begins_with("Brak danych"):
					cell.add_theme_color_override("font_color", Color("aab2bd"))


func _render_empty_selection() -> void:
	_title.text = ""
	_details.text = "Wybierz wydarzenie, aby zobaczyć szczegóły raportu." \
		if not _view_model.get_entries().is_empty() else "Brak raportu do wyświetlenia."
	_impact.text = ""
	_show_region_button.disabled = true
	_investment_button.hide()
	_rendered_event_id = ""
	for cell: Label in _table_cells:
		cell.text = ""


func _can_navigate(entry: Dictionary) -> bool:
	var region_id := str(entry.get("region_id", ""))
	if _catalog == null or not _active_region_ids.has(region_id):
		return false
	return _catalog.get_region(region_id) != null


func _show_region() -> void:
	var entry := _view_model.get_entry_by_event_id(_selected_event_id)
	if entry.is_empty() or not _can_navigate(entry):
		return
	var navigation_report: Dictionary
	if str(entry.get("event_type", "")) == ViewModel.EVENT_REGIONAL_PROBLEM:
		navigation_report = entry.duplicate(true)
	elif str(entry.get("event_type", "")) == ViewModel.EVENT_AI_DECISION:
		navigation_report = entry.duplicate(true)
	else:
		navigation_report = entry.report.duplicate(true)
	navigation_report["event_type"] = entry.event_type
	show_region_requested.emit(navigation_report)


func _open_signal_investment() -> void:
	var entry := _view_model.get_entry_by_event_id(_selected_event_id)
	if entry.is_empty() or str(entry.get("event_type", "")) != ViewModel.EVENT_REGIONAL_PROBLEM \
			or not _can_navigate(entry) or _investment_button.disabled:
		return
	investment_requested.emit(str(entry.region_id),
		str(_investment_button.get_meta("preferred_type_id", "")), "")


func _recommended_type_for_signal(signal_type: String) -> String:
	match signal_type:
		"blocked_housing_capacity":
			return "HOUSING"
		"infrastructure_gap":
			return "TRANSPORT"
	return ""


func _find_event_index(entries: Array[Dictionary], event_id: String) -> int:
	if event_id.is_empty():
		return -1
	for index in entries.size():
		if str(entries[index].get("event_id", "")) == event_id:
			return index
	return -1


func _event_word(count: int) -> String:
	if count == 1:
		return "wydarzenie"
	var last_two := posmod(count, 100)
	return "wydarzenia" if posmod(count, 10) in [2, 3, 4] and last_two not in [12, 13, 14] else "wydarzeń"


func _signed(value: int) -> String:
	return ViewModel.signed_number(value)


func _on_visibility_changed() -> void:
	if visible and is_inside_tree():
		if _results_dirty:
			_refresh_results(false, _selected_event_id)
		_render_selected_report()
