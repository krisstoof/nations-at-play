extends PanelContainer
class_name InvestmentCompletionReportPanel

const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const Report = preload("res://scripts/domain/world/investment_completion_report.gd")

signal show_region_requested(region_id: String)

var _title := Label.new()
var _details := Label.new()
var _table := GridContainer.new()
var _impact := Label.new()
var _list := ItemList.new()
var _show_region_button := Button.new()
var _reports: Array[Dictionary] = []
var _catalog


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
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_details)
	_table.columns = 4
	_table.add_theme_constant_override("h_separation", 10)
	_table.add_theme_constant_override("v_separation", 6)
	column.add_child(_table)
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


func configure(catalog, reports: Array[Dictionary] = []) -> void:
	_catalog = catalog
	_reports = reports.duplicate(true)
	_refresh_list()


func add_report(report: Dictionary) -> void:
	if not Report.is_valid(report):
		return
	for existing in _reports:
		if existing.report_id == report.report_id:
			return
	_reports.append(report.duplicate(true))
	_refresh_list()
	select_report(report.report_id)


func select_report(report_id: String) -> void:
	for index in _reports.size():
		if _reports[index].report_id == report_id:
			_list.select(index)
			_render_report(_reports[index])
			return


func get_reports() -> Array[Dictionary]:
	return _reports.duplicate(true)


func _refresh_list() -> void:
	if not is_node_ready():
		return
	_list.clear()
	for report in _reports:
		var definition = _catalog.get_region(report.region_id) if _catalog != null else null
		var region_name: String = definition.name if definition != null else report.region_id
		_list.add_item("%s · %s" % [Formatter.format_date(report.completion_date), region_name])
	if not _reports.is_empty() and _list.get_selected_items().is_empty():
		select_report(_reports[_reports.size() - 1].report_id)


func _on_report_selected(index: int) -> void:
	if index >= 0 and index < _reports.size():
		_render_report(_reports[index])


func _render_report(report: Dictionary) -> void:
	var definition = _catalog.get_region(report.region_id) if _catalog != null else null
	var region_name: String = definition.name if definition != null else report.region_id
	_title.text = "Ukończono inwestycję · %s" % region_name
	var scale_names := {"SMALL": "Mała inwestycja", "MEDIUM": "Średnia inwestycja", "LARGE": "Duża inwestycja"}
	_details.text = "%s\nData ukończenia: %s\nKoszt poniesiony przy zleceniu: %s zł" % [
		scale_names.get(report.investment_scale, report.investment_scale),
		Formatter.format_date(report.completion_date), Formatter.format_population(report.cost_pln)]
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


func _format_row(label: String, before: int, after: int, unit: String) -> String:
	var delta := after - before
	var color := Color("7bc49a") if delta > 0 else Color("e07a78") if delta < 0 else Color("aab2bd")
	return "%s · %s %s · %s %s · [color=#%s]%s %s[/color]" % [label,
		Formatter.format_population(before), unit, Formatter.format_population(after), unit,
		color.to_html(false), _signed(delta), unit]


func _fill_table(rows: Array[Array]) -> void:
	for child in _table.get_children():
		child.queue_free()
	for row_index in rows.size():
		for column_index in 4:
			var cell := Label.new()
			cell.text = rows[row_index][column_index]
			if row_index == 0:
				cell.theme_type_variation = &"Secondary"
			elif column_index == 3:
				var change_text: String = rows[row_index][3]
				var is_nonzero: bool = change_text.begins_with("+") or change_text.begins_with("−") or change_text.begins_with("-")
				if is_nonzero:
					cell.add_theme_color_override("font_color", Color("7bc49a") if change_text.begins_with("+") else Color("e07a78"))
				else:
					cell.add_theme_color_override("font_color", Color("aab2bd"))
			_table.add_child(cell)


func _signed(value: int) -> String:
	return ("+" if value > 0 else "" if value == 0 else "−") + Formatter.format_population(absi(value))


func _show_region() -> void:
	var selected := _list.get_selected_items()
	if selected.is_empty() or selected[0] >= _reports.size():
		return
	show_region_requested.emit(_reports[selected[0]].region_id)
