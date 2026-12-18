extends PanelContainer
class_name InvestmentCompletionReportPanel

const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const Report = preload("res://scripts/domain/world/investment_completion_report.gd")

signal show_region_requested(report: Dictionary)

var _title := Label.new()
var _details := Label.new()
var _table := GridContainer.new()
var _impact := Label.new()
var _list := ItemList.new()
var _show_region_button := Button.new()
var _reports: Array[Dictionary] = []
var _report_indices := {}
var _selected_report_id := ""
var _rendered_report_id := ""
var _table_cells: Array[Label] = []
var _catalog
var _list_rebuild_count := 0
var _detail_render_count := 0
var _table_cell_creation_count := 0
var _last_batch_update_usec := 0


func _ready() -> void:
	custom_minimum_size = Vector2(560, 0)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	_title.theme_type_variation = &"Heading"
	column.add_child(_title)
	_list.custom_minimum_size.y = 90
	_list.item_selected.connect(_on_report_selected)
	column.add_child(_list)
	visibility_changed.connect(_on_visibility_changed)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_details)
	_table.columns = 4
	_table.add_theme_constant_override("h_separation", 10)
	_table.add_theme_constant_override("v_separation", 6)
	column.add_child(_table)
	_build_table_cells()
	_impact.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_impact.theme_type_variation = &"Secondary"
	column.add_child(_impact)
	var buttons := HBoxContainer.new()
	_show_region_button.text = "Pokaż region"
	_show_region_button.pressed.connect(_show_region)
	buttons.add_child(_show_region_button)
	var close := Button.new()
	close.text = "Zamknij"
	close.pressed.connect(hide)
	buttons.add_child(close)
	column.add_child(buttons)
	add_child(margin)
	hide()
	_refresh_list()


func configure(catalog, reports: Array[Dictionary] = []) -> void:
	_catalog = catalog
	var previous_selection := _selected_report_id
	_reports.clear()
	_report_indices.clear()
	_list.clear()
	for report in reports:
		if not Report.is_valid(report):
			continue
		_append_report(report)
	_title.text = ""
	_details.text = ""
	_impact.text = ""
	_rendered_report_id = ""
	_selected_report_id = previous_selection if _report_indices.has(previous_selection) else ""
	if _selected_report_id.is_empty() and not _reports.is_empty():
		_selected_report_id = _reports.back().report_id
	_select_visible_report()


func add_report(report: Dictionary) -> void:
	var reports: Array[Dictionary] = [report]
	add_reports(reports)


## Add a completed simulation batch with one list update and at most one detail render.
func add_reports(reports: Array[Dictionary]) -> void:
	var started_usec := Time.get_ticks_usec()
	var selection_before := _selected_report_id
	var added := false
	for report in reports:
		if not Report.is_valid(report):
			continue
		added = _append_report(report) or added
	if not added:
		_last_batch_update_usec = Time.get_ticks_usec() - started_usec
		return
	if _selected_report_id.is_empty() or not _report_indices.has(_selected_report_id):
		_selected_report_id = _reports.back().report_id
	elif selection_before.is_empty() and not visible:
		_selected_report_id = _reports.back().report_id
	_select_visible_report()
	_last_batch_update_usec = Time.get_ticks_usec() - started_usec


func select_report(report_id: String) -> void:
	if not _report_indices.has(report_id):
		return
	_selected_report_id = report_id
	_select_visible_report()


func get_reports() -> Array[Dictionary]:
	return _reports.duplicate(true)


func has_reports() -> bool:
	return not _reports.is_empty()


func _refresh_list() -> void:
	if not is_node_ready():
		return
	_list_rebuild_count += 1
	_list.clear()
	_report_indices.clear()
	for report in _reports:
		_append_list_item(report)
	if not _reports.is_empty() and _selected_report_id.is_empty():
		_selected_report_id = _reports.back().report_id
	_select_visible_report()


func _on_report_selected(index: int) -> void:
	if index >= 0 and index < _reports.size():
		_selected_report_id = _reports[index].report_id
		_render_selected_report()


func _render_report(report: Dictionary) -> void:
	if not is_visible_in_tree() or _rendered_report_id == report.report_id:
		return
	_detail_render_count += 1
	var definition = _catalog.get_region(report.region_id) if _catalog != null else null
	var region_name: String = definition.name if definition != null else report.region_id
	_title.text = "Ukończono inwestycję · %s" % region_name
	var scale_names := {"SMALL": "Mała inwestycja", "MEDIUM": "Średnia inwestycja", "LARGE": "Duża inwestycja"}
	_details.text = "%s\nData rozpoczęcia: %s\nData ukończenia: %s\nKoszt poniesiony przy zleceniu: %s zł" % [
		scale_names.get(report.investment_scale, report.investment_scale),
		Formatter.format_date(report.start_date), Formatter.format_date(report.completion_date), Formatter.format_population(report.cost_pln)]
	var rows: Array[Array] = [["Wskaźnik", "Przed", "Po", "Zmiana"],
		["Infrastruktura", "%s pkt" % Formatter.format_population(report.infrastructure_before),
			"%s pkt" % Formatter.format_population(report.infrastructure_after),
			_signed(report.infrastructure_after - report.infrastructure_before) + " pkt"]]
	var explanation := "Przy stałej populacji %s osób; populacja do obliczeń nie zawiera zmian migracji z dnia ukończenia." % Formatter.format_population(report.population_people) if report.population_people != null else "Brak danych populacyjnych; wpływ gospodarczy pozostaje nieznany."
	if report.economy_before.is_empty() or report.economy_after.is_empty():
		for label in ["Produkcja dzienna", "Podatki dzienne", "Środki na inwestycje dziennie"]:
			rows.append([label, "Brak danych", "Brak danych", "Brak danych"])
		_impact.text = explanation + " Wpływ infrastruktury na gospodarkę zaczyna się w rozliczeniu następnego dnia."
	else:
		for metric in [
			["Produkcja dzienna", "daily_production_pln"],
			["Podatki dzienne", "daily_tax_revenue_pln"],
			["Środki na inwestycje dziennie", "daily_investment_contribution_pln"]]:
			var before: int = report.economy_before[metric[1]]
			var after: int = report.economy_after[metric[1]]
			rows.append([metric[0], "%s zł/d" % Formatter.format_population(before),
				"%s zł/d" % Formatter.format_population(after),
				"%s zł/d" % _signed(after - before)])
		var production_delta: int = report.economy_after.daily_production_pln - report.economy_before.daily_production_pln
		var contribution_delta: int = report.economy_after.daily_investment_contribution_pln - report.economy_before.daily_investment_contribution_pln
		_impact.text = "Zmiana wynika z poziomu infrastruktury przy niezmienionej populacji. Produkcja: %s zł/d; wkład do budżetu inwestycyjnego: %s zł/d. To wpływ modelowy, nie gwarantowany przyszły dochód. Rozliczenie zaczyna się następnego dnia.\n%s" % [
			_signed(production_delta), _signed(contribution_delta), explanation]
	_fill_table(rows)
	_rendered_report_id = report.report_id


func _fill_table(rows: Array[Array]) -> void:
	for row_index in rows.size():
		for column_index in 4:
			var cell: Label = _table_cells[row_index * 4 + column_index]
			cell.text = rows[row_index][column_index]
			cell.theme_type_variation = &"Secondary" if row_index == 0 else &""
			cell.remove_theme_color_override("font_color")
			if row_index > 0 and column_index == 3:
				var change_text: String = rows[row_index][3]
				var is_nonzero: bool = change_text.begins_with("+") or change_text.begins_with("−") or change_text.begins_with("-")
				if is_nonzero:
					cell.add_theme_color_override("font_color", Color("7bc49a") if change_text.begins_with("+") else Color("e07a78"))
				else:
					cell.add_theme_color_override("font_color", Color("aab2bd"))


func _build_table_cells() -> void:
	for row_index in 5:
		for column_index in 4:
			var cell := Label.new()
			cell.theme_type_variation = &"Secondary" if row_index == 0 else &""
			_table.add_child(cell)
			_table_cells.append(cell)
			_table_cell_creation_count += 1


func _append_report(report: Dictionary) -> bool:
	if _report_indices.has(report.report_id):
		return false
	var copy := report.duplicate(true)
	var index := _reports.size()
	_reports.append(copy)
	_report_indices[copy.report_id] = index
	if is_node_ready():
		_append_list_item(copy)
	return true


func _append_list_item(report: Dictionary) -> void:
	var definition = _catalog.get_region(report.region_id) if _catalog != null else null
	var region_name: String = definition.name if definition != null else report.region_id
	var index := _list.add_item("%s · %s" % [Formatter.format_date(report.completion_date), region_name])
	_report_indices[report.report_id] = index


func _select_visible_report() -> void:
	if _selected_report_id.is_empty() or not _report_indices.has(_selected_report_id):
		return
	_list.select(_report_indices[_selected_report_id])
	_render_selected_report()


func _render_selected_report() -> void:
	if not is_visible_in_tree() or not _report_indices.has(_selected_report_id):
		return
	_render_report(_reports[_report_indices[_selected_report_id]])


func _on_visibility_changed() -> void:
	if visible and is_inside_tree():
		_render_selected_report()


func _signed(value: int) -> String:
	return ("+" if value > 0 else "" if value == 0 else "−") + Formatter.format_population(absi(value))


func _show_region() -> void:
	var selected := _list.get_selected_items()
	if selected.is_empty() or selected[0] >= _reports.size():
		return
	show_region_requested.emit(_reports[selected[0]].duplicate(true))
