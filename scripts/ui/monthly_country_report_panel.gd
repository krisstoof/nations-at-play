extends PanelContainer
class_name MonthlyCountryReportPanel

signal show_region_requested(region_id: String)

const Money = preload("res://scripts/ui/finance_format.gd")
const DateFormat = preload("res://scripts/ui/region_info_view_model.gd")

var _catalog
var _report: Dictionary = {}
var _content := VBoxContainer.new()
var _title := Label.new()
var _close_button := Button.new()
var _region_buttons: Array[Button] = []


func _ready() -> void:
	custom_minimum_size = Vector2(520, 460)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	var header := HBoxContainer.new()
	_title.text = "RAPORT PAŃSTWA"
	_title.theme_type_variation = &"Heading"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_close_button.text = "Zamknij"
	_close_button.pressed.connect(close_panel)
	header.add_child(_close_button)
	column.add_child(header)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 6)
	scroll.add_child(_content)
	column.add_child(scroll)
	margin.add_child(column)
	add_child(margin)
	hide()


func configure(report: Dictionary, catalog) -> void:
	_report = report.duplicate(true)
	_catalog = catalog
	_rebuild()


func open_panel() -> void:
	show()


func close_panel() -> void:
	hide()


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
	var actual_width := minf(660.0 * factor, available_width)
	var actual_height := minf(760.0 * factor, available_height)
	position = Vector2(margin, safe_top)
	var panel_size := Vector2(actual_width / factor, actual_height / factor)
	custom_minimum_size = Vector2(minf(520.0, panel_size.x), minf(460.0, panel_size.y))
	size = panel_size


func get_region_buttons() -> Array[Button]:
	return _region_buttons.duplicate()


func _rebuild() -> void:
	for child in _content.get_children():
		child.queue_free()
	_region_buttons.clear()
	var country_id := str(_report.get("country_id", ""))
	var country = _catalog.get_country(country_id) if _catalog != null else null
	_title.text = "RAPORT PAŃSTWA · %s" % (country.name if country != null else country_id)
	if _report.is_empty():
		_add_text("Brak zamkniętego miesiąca do pokazania.")
		return
	var start_date := str(_report.get("period_start_date", ""))
	var end_date := str(_report.get("end_date", ""))
	_add_text("%s – %s · %d dni" % [
		_format_date(start_date), _format_date(end_date), int(_report.get("days", 0))])
	_add_production_section()
	_add_migration_section()
	_add_project_section()
	_add_finance_section()


func _add_production_section() -> void:
	_add_section("Produkcja modelowa")
	var production: Variant = _report.get("production_pln")
	_add_pair("Produkcja w okresie", Money.exact(production) if production is int else "Brak danych")
	_add_pair("Pokrycie danych", "pełne" if _report.get("monthly_data_complete", false) else "częściowe")
	_add_text("Źródło: dzienne księgowanie modelu regionalnego. Zakończenia inwestycji pokazują osobne pomiary modelowe; ich współwystąpienie nie przypisuje im całej zmiany produkcji.")
	var comparison: Dictionary = _report.get("production_comparison", {})
	if not comparison.get("available", false):
		_add_text(_comparison_unavailable_text(str(comparison.get("reason", ""))))
		return
	_add_text("Zmiana oznacza różnicę średniej dziennej, dzięki czemu okresy o różnej liczbie dni można porównać.")
	_add_text("Porównanie: %s – %s" % [
		_format_date(str(comparison.get("previous_start_date", ""))),
		_format_date(str(comparison.get("previous_end_date", "")))])
	_add_ranked_production("Największe wzrosty", comparison.get("largest_increases", []))
	_add_ranked_production("Największe spadki", comparison.get("largest_decreases", []))
	if comparison.get("largest_increases", []).is_empty() \
			and comparison.get("largest_decreases", []).is_empty():
		_add_text("Średnia dzienna produkcja nie zmieniła się w porównywalnych regionach.")
	if not _report.get("regional_sum_matches_country", false):
		_add_text("Suma regionalna nie obejmuje pełnego okresu; porównania są niedostępne.")


func _add_ranked_production(title: String, rows: Array) -> void:
	_add_subsection(title)
	if rows.is_empty():
		_add_text("Brak zmian w tym kierunku.")
		return
	for row in rows.slice(0, 5):
		if not row is Dictionary:
			continue
		var change: int = row.get("change_pln_per_day", 0)
		_add_region_metric(str(row.get("region_id", "")),
			Money.exact(change, true) + "/dzień",
			"%s/dzień → %s/dzień" % [
				Money.exact(int(row.get("previous_average_daily_pln", 0))),
				Money.exact(int(row.get("current_average_daily_pln", 0)))])


func _add_migration_section() -> void:
	_add_section("Migracje wewnętrzne")
	_add_text("Źródło: plan migracji zapisany przy zamknięciu okresu. To wartości modelowe, nie oficjalne statystyki.")
	var migration: Dictionary = _report.get("migration", {})
	var country: Dictionary = migration.get("country", {})
	var incoming: int = int(country.get("total_incoming_people", 0))
	var outgoing: int = int(country.get("total_outgoing_people", 0))
	var component_keys := ["economic_incoming_people", "economic_outgoing_people",
		"economic_net_migration", "spontaneous_incoming_people",
		"spontaneous_outgoing_people", "spontaneous_net_migration"]
	var has_breakdown := true
	for key in component_keys:
		has_breakdown = has_breakdown and country.get(key) is int
	if has_breakdown:
		_add_pair("Migracja ekonomiczna · napływ",
			Money.exact(country.economic_incoming_people, true) + " osób")
		_add_pair("Migracja ekonomiczna · odpływ",
			Money.exact(-country.economic_outgoing_people, true) + " osób")
		_add_pair("Migracja ekonomiczna · saldo",
			Money.exact(country.economic_net_migration, true) + " osób")
		_add_pair("Migracja spontaniczna · napływ",
			Money.exact(country.spontaneous_incoming_people, true) + " osób")
		_add_pair("Migracja spontaniczna · odpływ",
			Money.exact(-country.spontaneous_outgoing_people, true) + " osób")
		_add_pair("Migracja spontaniczna · saldo",
			Money.exact(country.spontaneous_net_migration, true) + " osób")
		var spontaneous_min: Variant = country.get("spontaneous_min_bps")
		var spontaneous_max: Variant = country.get("spontaneous_max_bps")
		if spontaneous_min is int and spontaneous_max is int:
			_add_text("Stawka spontaniczna: %d–%d bps/miesiąc, deterministyczna dla regionu." % [
				spontaneous_min, spontaneous_max])
	else:
		_add_text("Starszy zapis nie zawiera historycznego rozbicia migracji.")
	_add_pair("Napływ brutto", Money.exact(incoming, true) + " osób")
	_add_pair("Odpływ brutto", Money.exact(-outgoing, true) + " osób")
	_add_pair("Saldo kraju", Money.exact(int(country.get("net_migration", 0)), true) + " osób")
	_add_pair("Migranci wewnętrzni", "%d osób" % int(country.get("total_internal_migrants", 0)))
	var highlights: Dictionary = _report.get("migration_highlights", {})
	var inflows: Array = highlights.get("largest_inflows", [])
	var outflows: Array = highlights.get("largest_outflows", [])
	_add_ranked_migration("Największy napływ", inflows, true)
	_add_ranked_migration("Największy odpływ", outflows, false)
	if inflows.is_empty() and outflows.is_empty():
		_add_text("W tym okresie nie odnotowano migracji między regionami.")


func _add_ranked_migration(title: String, rows: Array, is_inflow: bool) -> void:
	if rows.is_empty():
		return
	_add_subsection(title)
	for row in rows.slice(0, 5):
		if not row is Dictionary:
			continue
		var people: int = int(row.get("people", 0))
		var amount := Money.exact(people if is_inflow else -people, true) + " osób"
		_add_region_metric(str(row.get("region_id", "")), amount, "")


func _add_project_section() -> void:
	_add_section("Ukończone projekty")
	_add_text("Źródło: raporty ukończenia zapisane w okresie; wartości przed/po są lokalnym pomiarem modelu.")
	var projects: Array = _report.get("monthly_completed_projects", [])
	if not _report.get("monthly_data_complete", true):
		_add_text("Część danych z okresu jest niepełna; poniżej pokazano wyłącznie zapisane pomiary i zdarzenia.")
	if projects.is_empty():
		_add_text("Brak zakończonych projektów w tym okresie." if _report.get("monthly_data_complete", true)
			else "Dane o projektach z tego okresu są niepełne po wczytaniu starszego zapisu.")
		return
	for project in projects:
		if not project is Dictionary:
			continue
		var region_id := str(project.get("region_id", ""))
		var scale := _scale_label(str(project.get("investment_scale", "")))
		_add_region_metric(region_id,
			"%s · ukończono %s" % [scale, _format_date(str(project.get("completion_date", "")))],
			"Koszt: %s" % Money.exact(int(project.get("cost_pln", 0))))
		_add_text("Stały koszt publicznego utrzymania: %s/dzień → %s/dzień, od następnego dnia." % [
			Money.exact(int(project.get("maintenance_cost_before_pln", 0))),
			Money.exact(int(project.get("maintenance_cost_after_pln", 0)))])
		var before: Dictionary = project.get("economy_before", {})
		var after: Dictionary = project.get("economy_after", {})
		if before.has("daily_production_pln") and after.has("daily_production_pln"):
			_add_text("Zapisany pomiar modelu, produkcja dzienna: %s → %s." % [
				Money.exact(int(before.daily_production_pln)),
				Money.exact(int(after.daily_production_pln))])
		else:
			_add_text("Dla tego projektu brak porównywalnego pomiaru produkcji.")


func _add_finance_section() -> void:
	_add_section("Środki inwestycyjne")
	_add_text("Źródło: księga finansowa zamkniętego okresu.")
	for pair in [["Stan początkowy", "opening_balance_pln"],
		["Środki przekazane", "investment_income_pln"],
		["Zwroty inwestycyjne", "investment_refunds_pln"],
		["Wydatki inwestycyjne", "investment_expenses_pln"],
		["Utrzymanie należne", "infrastructure_maintenance_due_pln"],
		["Utrzymanie zapłacone", "infrastructure_maintenance_paid_pln"],
		["Niedobór utrzymania", "infrastructure_maintenance_unpaid_pln"],
		["Wynik netto", "net_change_pln"],
		["Stan końcowy", "closing_balance_pln"]]:
		var signed: bool = pair[1] == "net_change_pln"
		var value: Variant = _report.get(pair[1], 0 if pair[1] == "investment_refunds_pln" else null)
		_add_pair(pair[0], Money.exact(value, signed) if value is int else "Brak danych")
	_add_text("Niedobór utrzymania dotyczy wyłącznie tego okresu; nie przechodzi dalej jako dług.")
	_add_pair("Uzgodnienie", "stan początkowy + wpływy + zwroty − budowa − zapłacone utrzymanie = stan końcowy"
		if _report.get("finance_reconciled", false) else "niezgodne")
	_add_pair("Wpływy podatkowe", Money.exact(int(_report.tax_revenue_pln))
		if _report.has("tax_revenue_pln") else "Brak danych")


func _add_section(title: String) -> void:
	_content.add_child(HSeparator.new())
	var label := Label.new()
	label.text = title
	label.theme_type_variation = &"Heading"
	_content.add_child(label)


func _add_subsection(title: String) -> void:
	var label := Label.new()
	label.text = title
	label.theme_type_variation = &"Secondary"
	_content.add_child(label)


func _add_pair(title: String, value: String) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var value_label := Label.new()
	value_label.text = value
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	value_label.custom_minimum_size.x = 160
	row.add_child(value_label)
	_content.add_child(row)


func _add_text(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(label)


func _add_region_metric(region_id: String, value: String, detail: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var button := Button.new()
	button.text = _region_name(region_id)
	button.tooltip_text = "Otwórz region %s" % region_id
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(func() -> void: show_region_requested.emit(region_id))
	row.add_child(button)
	_region_buttons.append(button)
	var text := value
	if not detail.is_empty():
		text += "\n" + detail
	var metric := Label.new()
	metric.text = text
	metric.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	metric.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	metric.custom_minimum_size.x = 220
	metric.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	row.add_child(metric)
	_content.add_child(row)


func _region_name(region_id: String) -> String:
	var definition = _catalog.get_region(region_id) if _catalog != null else null
	return definition.name if definition != null else region_id


func _format_date(value: String) -> String:
	return DateFormat.format_date(value) if value.length() == 10 else "Brak daty"


func _comparison_unavailable_text(reason: String) -> String:
	match reason:
		"no_previous_period":
			return "Brak wcześniejszego zamkniętego okresu do porównania."
		"current_period_incomplete":
			return "Brakuje regionalnych pomiarów za cały bieżący okres."
		"previous_period_unavailable":
			return "Zapis poprzedniego okresu nie zawiera pełnej migawki regionalnej."
		"no_comparable_regions":
			return "Brak regionów z kompletnymi danymi w obu okresach."
		_:
			return "Brak porównywalnych danych produkcji."


func _scale_label(value: String) -> String:
	match value:
		"SMALL":
			return "Mały projekt"
		"MEDIUM":
			return "Średni projekt"
		"LARGE":
			return "Duży projekt"
		_:
			return value if not value.is_empty() else "Projekt"
