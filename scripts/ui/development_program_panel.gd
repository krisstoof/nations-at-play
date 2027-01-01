extends PanelContainer

const DevelopmentProgram = preload("res://scripts/domain/world/development_program.gd")
const DateFormat = preload("res://scripts/ui/region_info_view_model.gd")
const Money = preload("res://scripts/ui/finance_format.gd")
const GeographicNameResolver = preload("res://scripts/data/geographic_name_resolver.gd")

var _engine
var _catalog
var _body: VBoxContainer
var _feedback := Label.new()
var _close_button := Button.new()
var _layout_viewport_size := Vector2.ZERO
var _layout_ui_scale := 1.0
var _rendered_mode := ""
var _rendered_program_id := ""
var _rendered_program_type := ""
var _summary_widgets := {}
var _region_widgets: Array[Label] = []
var _choice_widgets := {}
var _rebuild_count := 0
var _dirty := true


func _ready() -> void:
	custom_minimum_size = Vector2(560.0, 420.0)
	z_index = 34
	mouse_filter = Control.MOUSE_FILTER_STOP
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	var title := Label.new()
	title.text = "Program rozwoju kraju"
	title.theme_type_variation = &"Heading"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_close_button.text = "Zamknij"
	_close_button.pressed.connect(close_panel)
	header.add_child(_close_button)
	column.add_child(header)
	var scroll := ScrollContainer.new()
	scroll.name = "DevelopmentProgramScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body = VBoxContainer.new()
	_body.name = "DevelopmentProgramContent"
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 12)
	scroll.add_child(_body)
	column.add_child(scroll)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.add_theme_color_override("font_color", Color("#E3B95F"))
	column.add_child(_feedback)
	add_child(margin)
	minimum_size_changed.connect(_queue_viewport_layout)
	visibility_changed.connect(_queue_viewport_layout)
	hide()


func configure(engine, catalog) -> void:
	_engine = engine
	_catalog = catalog
	if _engine != null and not _engine.development_program_changed.is_connected(_on_program_changed):
		_engine.development_program_changed.connect(_on_program_changed)
	_dirty = true
	refresh()


func layout_in_viewport(viewport_size: Vector2, ui_scale: float = 1.0) -> void:
	_layout_viewport_size = viewport_size
	_layout_ui_scale = maxf(ui_scale, 0.01)
	_apply_viewport_layout()


func open_panel() -> void:
	show()
	_apply_viewport_layout()
	refresh()
	_close_button.grab_focus()


func close_panel() -> void:
	hide()


func refresh() -> void:
	if _body == null or _engine == null:
		return
	if not visible:
		_dirty = true
		return
	var program: Dictionary = _engine.get_development_program()
	var mode := "intro" if program.is_empty() else ("active" \
		if program.get("status", "") == DevelopmentProgram.STATUS_ACTIVE else "terminal")
	var program_id := str(program.get("program_id", ""))
	var program_type := str(program.get("type", ""))
	if mode != _rendered_mode or program_id != _rendered_program_id \
			or program_type != _rendered_program_type:
		_rebuild_content(program, mode)
		_rendered_mode = mode
		_rendered_program_id = program_id
		_rendered_program_type = program_type
		_feedback.text = ""
		_rebuild_count += 1
	_update_content(program, mode)
	_dirty = false
	_apply_viewport_layout()


func refresh_for_date() -> void:
	refresh()


func _rebuild_content(program: Dictionary, mode: String) -> void:
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_summary_widgets.clear()
	_region_widgets.clear()
	_choice_widgets.clear()
	if mode == "intro":
		_summary_widgets["intro"] = _add_text(
			"Nie musisz wybierać programu. Możesz rozpocząć jeden dobrowolny cel na najbliższe 24 miesiące.")
	else:
		_build_program_summary(program, mode)
	if mode != "active":
		_add_heading("Dostępne programy")
		_build_program_choices()


func _build_program_summary(program: Dictionary, mode: String) -> void:
	_summary_widgets["title"] = _add_heading(DevelopmentProgram.template_name(
		str(program.get("type", ""))))
	var status_label := _add_text("")
	status_label.theme_type_variation = &"Secondary"
	_summary_widgets["status"] = status_label
	_summary_widgets["dates"] = _add_text("")
	_summary_widgets["time"] = _add_text("")
	_summary_widgets["progress"] = _add_text("")
	var bar := ProgressBar.new()
	bar.max_value = DevelopmentProgram.FULL_PROGRESS_BASIS_POINTS
	bar.show_percentage = false
	_body.add_child(bar)
	_summary_widgets["progress_bar"] = bar
	match program.get("type", ""):
		DevelopmentProgram.TYPE_COUNTRY_PRODUCTION:
			_summary_widgets["production"] = _add_text("")
			_summary_widgets["baseline"] = _add_text("")
		DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT:
			_add_text("Średnia postępu to średnia trzech osobnych, znormalizowanych celów infrastruktury.")
			for _target in program.get("region_targets", []):
				_region_widgets.append(_add_text(""))
		DevelopmentProgram.TYPE_POSITIVE_MONTHLY_NET:
			_summary_widgets["monthly_goal"] = _add_text("")
			var last_month := _add_text("")
			last_month.visible = false
			_summary_widgets["last_month"] = last_month
	if mode == "active":
		var cancel_button := Button.new()
		cancel_button.name = "CancelDevelopmentProgram"
		cancel_button.text = "Anuluj program"
		cancel_button.pressed.connect(_cancel_program.bind(str(program.get("program_id", ""))))
		_body.add_child(cancel_button)
	else:
		_summary_widgets["result"] = _add_text("")


func _build_program_choices() -> void:
	for program_type in DevelopmentProgram.template_types():
		var card := VBoxContainer.new()
		card.add_theme_constant_override("separation", 5)
		_body.add_child(card)
		var title := Label.new()
		title.text = DevelopmentProgram.template_name(program_type)
		title.theme_type_variation = &"Heading"
		card.add_child(title)
		var description := Label.new()
		description.text = DevelopmentProgram.template_description(program_type)
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.add_child(description)
		var details := Label.new()
		details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		details.theme_type_variation = &"Secondary"
		card.add_child(details)
		var choose := Button.new()
		choose.name = "StartDevelopmentProgram_" + program_type
		choose.text = "Wybierz program"
		choose.pressed.connect(_start_program.bind(program_type))
		card.add_child(choose)
		_choice_widgets[program_type] = {"details": details, "button": choose}


func _update_content(program: Dictionary, mode: String) -> void:
	if not program.is_empty():
		_update_program_summary(program, mode)
	if mode != "active":
		_update_program_choices()


func _update_program_summary(program: Dictionary, mode: String) -> void:
	var status: String = str(program.get("status", ""))
	_summary_widgets.title.text = DevelopmentProgram.template_name(str(program.get("type", "")))
	_summary_widgets.status.text = "Status: %s" % _status_name(status)
	_summary_widgets.dates.text = "Start: %s · termin: %s" % [
		DateFormat.format_date(str(program.get("start_date", ""))),
		DateFormat.format_date(str(program.get("deadline_date", "")))]
	if mode == "active":
		_summary_widgets.time.text = "Pozostało %d dni czasu gry" % \
			DevelopmentProgram.remaining_days(program, _engine.get_current_date())
	else:
		_summary_widgets.time.text = "Zakończono: %s" % \
			DateFormat.format_date(str(program.get("end_date", "")))
	var progress: int = int(program.get("progress_basis_points", 0))
	_summary_widgets.progress.text = "Postęp: %.2f%%" % (float(progress) / 100.0)
	_summary_widgets.progress_bar.value = progress
	match program.get("type", ""):
		DevelopmentProgram.TYPE_COUNTRY_PRODUCTION:
			_summary_widgets.production.text = "Produkcja modelowa: %s PLN/dzień · cel: %s PLN/dzień" % [
				_number(program.get("current_value", 0)), _number(program.get("target_value", 0))]
			_summary_widgets.baseline.text = "Baza przy wyborze: %s PLN/dzień" % \
				_number(program.get("baseline_value", 0))
		DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT:
			var targets: Array = program.get("region_targets", [])
			for index in mini(_region_widgets.size(), targets.size()):
				var target: Dictionary = targets[index]
				var region_id: String = str(target.get("region_id", ""))
				var region = _catalog.get_region(region_id) if _catalog != null else null
				var region_name: String = GeographicNameResolver.region_name(region) if region != null else region_id
				_region_widgets[index].text = "%s: %d → %d punktów · obecnie %d · %.2f%%" % [
					region_name, int(target.get("baseline_value", 0)),
					int(target.get("target_value", 0)), int(target.get("current_value", 0)),
					float(target.get("progress_basis_points", 0)) / 100.0]
		DevelopmentProgram.TYPE_POSITIVE_MONTHLY_NET:
			_summary_widgets.monthly_goal.text = "Kolejne miesiące z wynikiem netto ≥ 0: %d z %d" % [
				int(program.get("consecutive_months", 0)), DevelopmentProgram.MONTHLY_NET_TARGET]
			var last_counted: String = str(program.get("last_counted_month_end_date", ""))
			var last_month: Label = _summary_widgets.last_month
			last_month.visible = not last_counted.is_empty()
			if last_month.visible:
				last_month.text = "Ostatnio rozliczono miesiąc kończący się %s" % \
					DateFormat.format_date(last_counted)
	if mode == "terminal":
		_summary_widgets.result.text = _result_text(status)


func _update_program_choices() -> void:
	for program_type in _choice_widgets:
		var quote: Dictionary = _engine.quote_development_program({
			"type": "start_development_program", "program_type": program_type})
		var widgets: Dictionary = _choice_widgets[program_type]
		var details: Label = widgets.details
		var choose: Button = widgets.button
		details.text = _quote_text(program_type, quote)
		choose.disabled = not quote.get("available", false)


func _quote_text(program_type: String, quote: Dictionary) -> String:
	if not quote.get("available", false):
		return _unavailable_reason(str(quote.get("reason", "")))
	if program_type == DevelopmentProgram.TYPE_COUNTRY_PRODUCTION:
		return "Baza: %s PLN/dzień · cel: %s PLN/dzień · 24 miesiące" % [
			_number(quote.get("baseline_value", 0)), _number(quote.get("target_value", 0))]
	if program_type == DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT:
		var names: Array[String] = []
		for target in quote.get("region_targets", []):
			var region = _catalog.get_region(str(target.region_id)) if _catalog != null else null
			names.append(GeographicNameResolver.region_name(region) if region != null else str(target.region_id))
		return "%s · wzrost do 10 punktów, maksymalnie 100 · 24 miesiące" % ", ".join(names)
	return "6 kolejnych zamkniętych miesięcy z wynikiem netto ≥ 0 · 24 miesiące"


func _start_program(program_type: String) -> void:
	var result: Dictionary = _engine.execute_command({
		"type": "start_development_program", "program_type": program_type})
	if not result.get("success", false):
		refresh()
	_feedback.text = "Program rozpoczęty." if result.get("success", false) \
		else _unavailable_reason(str(result.get("reason", "")))


func _cancel_program(program_id: String) -> void:
	var result: Dictionary = _engine.execute_command({
		"type": "cancel_development_program", "program_id": program_id})
	if not result.get("success", false):
		refresh()
	_feedback.text = "Program anulowany; jego wynik pozostał zapisany." \
		if result.get("success", false) else "Nie udało się anulować programu."


func _add_heading(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.theme_type_variation = &"Heading"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(label)
	return label


func _add_intro(value: String) -> void:
	_add_text(value)


func _add_text(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(label)
	return label


func _number(value: Variant) -> String:
	return Money.exact(int(value)).trim_suffix(" zł")


func _status_name(status: String) -> String:
	match status:
		DevelopmentProgram.STATUS_ACTIVE:
			return "w toku"
		DevelopmentProgram.STATUS_SUCCEEDED:
			return "osiągnięty"
		DevelopmentProgram.STATUS_EXPIRED:
			return "termin minął"
		DevelopmentProgram.STATUS_CANCELLED:
			return "anulowany"
	return "nieznany"


func _result_text(status: String) -> String:
	match status:
		DevelopmentProgram.STATUS_SUCCEEDED:
			return "Cel osiągnięto w terminie. Nie przyznano ani nie pobrano dodatkowych środków."
		DevelopmentProgram.STATUS_EXPIRED:
			return "Termin minął. Wynik pozostał zamrożony; możesz wybrać kolejny program."
		DevelopmentProgram.STATUS_CANCELLED:
			return "Program anulowano bez kosztu lub kary. Możesz wybrać kolejny program."
	return ""


func _unavailable_reason(reason: String) -> String:
	match reason:
		"program_already_active":
			return "Najpierw zakończ albo anuluj aktywny program."
		"country_production_unavailable":
			return "Brak kompletnych danych produkcji krajowej do wyznaczenia bazy."
		"country_production_target_unreachable":
			return "Nawet przy maksymalnym poziomie infrastruktury modelowana produkcja nie osiągnie celu."
		"regional_data_unavailable":
			return "Potrzeba co najmniej trzech kontrolowanych regionów z danymi infrastruktury."
		"all_regions_at_maximum":
			return "Wszystkie regiony osiągnęły poziom 100."
		"deadline_out_of_range":
			return "Nie można wyznaczyć terminu dla tej daty."
		"unknown_program_type":
			return "Nieznany typ programu."
	return "Program jest niedostępny z powodu brakujących danych."


func _on_program_changed(_program: Dictionary) -> void:
	refresh()


func _queue_viewport_layout() -> void:
	if _layout_viewport_size == Vector2.ZERO or not is_inside_tree():
		return
	call_deferred("_apply_viewport_layout")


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
		var map_scale := parent.get_node_or_null("MapScaleOverlay") as Control
		if is_instance_valid(map_scale) and map_scale.visible:
			safe_bottom = minf(safe_bottom, map_scale.get_global_rect().position.y - 8.0)
	var factor := maxf(_layout_ui_scale, 0.01)
	var available_height := maxf(0.0, safe_bottom - safe_top)
	var available_width := maxf(0.0, viewport_size.x - 32.0)
	var panel_size := Vector2(minf(680.0, available_width / factor),
		minf(700.0, available_height / factor))
	position = Vector2((viewport_size.x - panel_size.x * factor) / 2.0,
		safe_top + (available_height - panel_size.y * factor) / 2.0)
	size = panel_size
