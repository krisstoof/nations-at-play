extends VBoxContainer

const Formatter = preload("res://scripts/ui/region_info_view_model.gd")

var _engine
var _region_id := ""
var _region_name := ""
var _form_open := false
var _refresh_queued := false
var _refresh_count := 0
var _heading := Label.new()
var _index := Label.new()
var _level := ProgressBar.new()
var _open := Button.new()
var _form := VBoxContainer.new()
var _scale := OptionButton.new()
var _quote := Label.new()
var _confirm := Button.new()
var _progress := Label.new()
var _progress_bar := ProgressBar.new()


func _ready() -> void:
	_heading.text = "INFRASTRUKTURA"
	add_child(_heading)
	add_child(_index)
	_level.max_value = 100
	_level.show_percentage = false
	add_child(_level)
	_open.text = "Zleć inwestycję"
	_open.pressed.connect(func(): _form_open = true; refresh())
	add_child(_open)
	add_child(_progress)
	add_child(_progress_bar)
	add_child(_form)
	for name in ["Mała", "Średnia", "Duża"]:
		_scale.add_item(name)
	_scale.item_selected.connect(func(_value): refresh())
	_form.add_child(_scale)
	_quote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_form.add_child(_quote)
	_confirm.text = "Zatwierdź"
	_confirm.pressed.connect(_submit)
	_form.add_child(_confirm)
	var cancel := Button.new()
	cancel.text = "Anuluj"
	cancel.pressed.connect(func(): _form_open = false; refresh())
	_form.add_child(cancel)
	refresh()


func configure(engine) -> void:
	_engine = engine
	_engine.investment_progressed.connect(_on_investment_changed)
	_engine.investment_started.connect(_on_investment_changed)
	_engine.investment_completed.connect(_on_investment_changed)
	_engine.investment_budget_changed.connect(func(_country, _budget):
		if _form_open and is_visible_in_tree():
			_queue_refresh())
	_engine.date_changed.connect(func(_date):
		if _form_open and is_visible_in_tree():
			_queue_refresh())


func _on_investment_changed(order: Dictionary) -> void:
	if order.region_id == _region_id and is_visible_in_tree():
		_queue_refresh()


func _queue_refresh() -> void:
	if _refresh_queued or not is_inside_tree():
		return
	_refresh_queued = true
	call_deferred("_flush_queued_refresh")


func _flush_queued_refresh() -> void:
	_refresh_queued = false
	if is_inside_tree() and is_visible_in_tree():
		refresh()



func set_region(id: String, region_name: String, force_refresh := true) -> void:
	var changed := id != _region_id or region_name != _region_name
	if id != _region_id:
		_form_open = false
	_region_id = id
	_region_name = region_name
	if force_refresh or changed:
		refresh()


func is_form_open() -> bool:
	return _form_open and _form.visible and is_visible_in_tree()


func open_form() -> bool:
	if _engine == null or _region_id.is_empty() or not is_visible_in_tree():
		return false
	var reader = _engine.get_reader()
	if not reader.get_active_investment(_region_id).is_empty():
		_form_open = false
		refresh()
		return false
	_form_open = true
	refresh()
	return _form.visible


func close_form() -> bool:
	if not is_form_open():
		return false
	_form_open = false
	refresh()
	return true


func _command() -> Dictionary:
	return {"type": "start_infrastructure_investment", "region_id": _region_id,
		"scale": ["SMALL", "MEDIUM", "LARGE"][_scale.selected]}


func _submit() -> void:
	if _engine != null:
		var result: Dictionary = _engine.execute_command(_command())
		if result.success:
			_form_open = false
	refresh()


func refresh() -> void:
	if not is_node_ready():
		return
	_refresh_count += 1
	var reader = _engine.get_reader() if _engine != null else null
	var value = reader.get_infrastructure_index(_region_id) if reader != null else null
	visible = value != null
	if value == null:
		return
	_index.text = "%d / 100" % value
	_level.value = value
	var order: Dictionary = reader.get_active_investment(_region_id)
	_heading.visible = not _form_open
	_index.visible = not _form_open
	_level.visible = not _form_open
	_open.visible = order.is_empty() and not _form_open
	_form.visible = order.is_empty() and _form_open
	_progress.visible = not order.is_empty()
	_progress_bar.visible = not order.is_empty()
	if not order.is_empty():
		_progress.text = "Inwestycja infrastrukturalna\nSkala: %s\nPostęp: %d/%d dni\nPozostało: %d dni\nPlanowane zakończenie: %s\nEfekt: %d → %d" % [
			{"SMALL": "Mała", "MEDIUM": "Średnia", "LARGE": "Duża"}[order.investment_scale],
			order.completed_days, order.duration_days, order.duration_days - order.completed_days,
			Formatter.format_date(order.end_date), value, value + order.infrastructure_gain]
		_progress_bar.max_value = order.duration_days
		_progress_bar.value = order.completed_days
	elif _form_open:
		var quote: Dictionary = _engine.quote_infrastructure_investment(_command())
		_confirm.disabled = not quote.available
		if quote.has("cost_pln"):
			_quote.text = "%s\nKoszt: %s zł\nCzas: %d dni\nZakończenie: %s\nInfrastruktura: %d → %d\nBudżet: %s zł\nSaldo: %s zł" % [
				_region_name, Formatter.format_population(quote.cost_pln), quote.duration_days,
				Formatter.format_date(quote.end_date), quote.current_index, quote.predicted_index,
				Formatter.format_population(quote.budget_pln), Formatter.format_population(quote.balance_after_pln)]
			if quote.has("production_delta_pln"):
				_quote.text += "\nPrognoza dzienna (przy stałej populacji):\nProdukcja +%s zł · Podatki +%s zł\nNa inwestycje +%s zł" % [
					Formatter.format_population(quote.production_delta_pln),
					Formatter.format_population(quote.tax_delta_pln),
					Formatter.format_population(quote.investment_delta_pln)]
				_quote.tooltip_text = "Prognoza zakłada niezmienioną populację i pozostałe warunki gospodarcze."
			else:
				_quote.text += "\nBrak danych do prognozy ekonomicznej."
		else:
			_quote.text = _region_name
		if not quote.available:
			_quote.text += "\nInwestycja niedostępna: " + _reason(quote.reason)


func _reason(code: String) -> String:
	return {"insufficient_funds": "brak środków na wybraną skalę",
		"investment_in_progress": "w regionie trwa już inwestycja",
		"infrastructure_maximum": "region osiągnął limit infrastruktury",
		"effect_exceeds_maximum": "wybrana skala przekroczyłaby limit infrastruktury",
		"not_controlled": "państwo nie kontroluje regionu",
		"date_out_of_range": "termin zakończenia poza zakresem scenariusza"}.get(code, "nieprawidłowe dane")
