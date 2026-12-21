extends PopupPanel

signal menu_visibility_changed(is_open: bool)
signal game_loaded
signal game_saved

const Service = preload("res://scripts/save/save_game_service.gd")
const SLOTS := ["slot_01", "slot_02", "slot_03", "quicksave"]
const SLOT_NAMES := {"slot_01": "Slot 1", "slot_02": "Slot 2", "slot_03": "Slot 3", "quicksave": "Szybki zapis"}

var _service: Service
var _engine
var _clock
var _compatibility := {}
var _capture_view: Callable
var _restore_view: Callable
var _line_edit := LineEdit.new()
var _status := Label.new()
var _slot_rows := {}
var _confirm := ConfirmationDialog.new()
var _pending_action := ""
var _pending_slot := ""
var _resume_after_close := false
var _allow_resume := true
var _allow_load := true
var _protected_save_slot := ""
var _successful_load := false


func configure(service: Service, engine, clock, compatibility: Dictionary,
		capture_view: Callable, restore_view: Callable) -> void:
	_service = service
	_engine = engine
	_clock = clock
	_compatibility = compatibility.duplicate(true)
	_capture_view = capture_view
	_restore_view = restore_view
	_build()


func _build() -> void:
	size = Vector2i(530, 490)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)
	var menu_title := Label.new()
	menu_title.text = "MENU GRY"
	menu_title.theme_type_variation = &"SectionHeader"
	column.add_child(menu_title)
	var resume := Button.new()
	resume.text = "Wznów grę"
	resume.pressed.connect(hide_menu)
	column.add_child(resume)
	_line_edit.placeholder_text = "Nazwa kampanii"
	_line_edit.max_length = 80
	column.add_child(_line_edit)
	for slot in SLOTS:
		var row := HBoxContainer.new()
		var info := Label.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		var save_button := Button.new()
		save_button.text = "Zapisz"
		save_button.pressed.connect(func(): _request_save(slot))
		row.add_child(save_button)
		var load_button := Button.new()
		load_button.text = "Wczytaj"
		load_button.pressed.connect(func(): _request_load(slot))
		row.add_child(load_button)
		column.add_child(row)
		_slot_rows[slot] = {"info": info, "save": save_button, "load": load_button}
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)
	var close := Button.new()
	close.text = "Zamknij"
	close.pressed.connect(hide_menu)
	column.add_child(close)
	add_child(_confirm)
	_confirm.confirmed.connect(_confirm_pending)
	_confirm.canceled.connect(_on_confirmation_canceled)


func open_menu(allow_load: bool = true, protected_save_slot: String = "") -> void:
	_resume_after_close = _clock != null and not _clock.is_paused()
	_allow_resume = true
	_allow_load = allow_load
	_protected_save_slot = protected_save_slot
	_successful_load = false
	if _clock != null:
		_clock.set_paused(true)
	_refresh_slots()
	popup_centered(size)
	_line_edit.grab_focus()
	call_deferred("_focus_save_name")
	menu_visibility_changed.emit(true)


func blocks_simulation_input() -> bool:
	return visible or _confirm.visible


func has_visible_confirmation() -> bool:
	return _confirm.visible


func hide_menu() -> void:
	if _confirm.visible:
		_confirm.hide()
		_pending_action = ""
		get_viewport().set_input_as_handled()
		return
	hide()
	menu_visibility_changed.emit(false)
	if not _successful_load and _allow_resume and _resume_after_close and _clock != null:
		_clock.set_paused(false)


func on_focus_lost() -> void:
	_allow_resume = false
	if _clock != null:
		_clock.set_paused(true)


func handle_escape() -> bool:
	if _confirm.visible:
		_confirm.hide()
		_pending_action = ""
		_focus_save_name()
		return true
	if visible:
		hide_menu()
		return true
	return false


func quick_save() -> Dictionary:
	return _save("quicksave", true)


func quick_load() -> void:
	open_menu()
	_request_load("quicksave")


func _request_save(slot: String) -> void:
	if slot == _protected_save_slot and not _protected_save_slot.is_empty():
		_status.text = "Slot wybrany do wczytania jest chroniony przed nadpisaniem."
		return
	if _line_edit.text.strip_edges().is_empty():
		_status.text = "Wpisz nazwę kampanii."
		_line_edit.grab_focus()
		return
	_pending_slot = slot
	_pending_action = "save"
	var existing := _service.repository.slot_metadata(slot)
	if existing.get("available", false) or existing.get("corrupt", false):
		_show_confirmation("Potwierdź nadpisanie", _overwrite_confirmation_text(slot, existing), "Zastąp")
	else:
		_confirm_pending()


func _request_load(slot: String) -> void:
	var checked := _service.prepare_load(slot, _engine, _compatibility)
	if not checked.success:
		_status.text = "Nie można wczytać zapisu: %s." % _error_text(checked.error)
		return
	_pending_slot = slot
	_pending_action = "recover" if checked.get("recovery_required", false) else "load"
	if checked.get("recovery_required", false):
		if checked.get("main_state") == "missing":
			_show_confirmation("Odzyskaj kampanię",
				"Brak głównego zapisu. Czy wczytać ostatnią poprawną kopię bezpieczeństwa?", "Odzyskaj")
		else:
			_show_confirmation("Odzyskaj kampanię",
				"Główny zapis jest uszkodzony. Czy wczytać ostatnią poprawną kopię bezpieczeństwa?", "Odzyskaj")
	else:
		_show_confirmation("Wczytaj kampanię",
			"Wczytać kampanię? Bieżąca rozgrywka zostanie zastąpiona.", "Wczytaj")


func _show_confirmation(window_title: String, message: String, accept_label: String) -> void:
	_confirm.title = window_title
	_confirm.dialog_text = message
	_confirm.get_ok_button().text = accept_label
	_confirm.get_cancel_button().text = "Anuluj"
	_confirm.popup_centered()
	_confirm.get_ok_button().grab_focus()


func _overwrite_confirmation_text(slot: String, existing: Dictionary) -> String:
	var metadata: Dictionary = existing.get("metadata", {})
	var save_name: String = str(metadata.get("save_name", "")).strip_edges()
	var save_date: String = str(metadata.get("game_date", "")).strip_edges()
	var replaced_save := "nieczytelny zapis"
	if not save_name.is_empty():
		replaced_save = "„%s”" % save_name
		if not save_date.is_empty():
			replaced_save += " z dnia %s" % save_date
	if existing.get("recovery_available", false):
		replaced_save += " (z kopii bezpieczeństwa)"
	return "Zastąpić %s w %s?" % [replaced_save, SLOT_NAMES[slot]]


func _on_confirmation_canceled() -> void:
	_pending_action = ""
	call_deferred("_focus_save_name")


func _focus_save_name() -> void:
	if visible and not _confirm.visible:
		_line_edit.grab_focus()


func _confirm_pending() -> void:
	var action := _pending_action
	_pending_action = ""
	_confirm.hide()
	if action == "save":
		_save(_pending_slot, false)
		_focus_save_name()
	elif action in ["load", "recover"]:
		var result: Dictionary = _service.restore(_pending_slot, _engine, _clock,
			_compatibility, action == "recover")
		if not result.success:
			_status.text = "Nie można wczytać zapisu: %s." % _error_text(result.error)
			return
		if not _restore_view.is_null():
			_restore_view.call(result.view)
		game_loaded.emit()
		_successful_load = true
		_status.text = "Gra została wczytana z kopii bezpieczeństwa." if result.get("recovered_from_backup", false) else "Gra została wczytana."
		_refresh_slots()
		hide()
		menu_visibility_changed.emit(false)


func _save(slot: String, quiet: bool) -> Dictionary:
	var view: Dictionary = _capture_view.call() if not _capture_view.is_null() else {}
	var name := _line_edit.text.strip_edges()
	if name.is_empty():
		name = "Szybki zapis" if slot == "quicksave" else "Kampania"
	var result: Dictionary = _service.save(slot, _engine, _clock, name, _compatibility, view,
		_resume_after_close)
	_status.text = "Gra została zapisana." if result.success else "Nie udało się zapisać gry: %s." % _error_text(result.error)
	if result.get("success", false):
		game_saved.emit()
	if not quiet:
		_refresh_slots()
	return result


func _refresh_slots() -> void:
	for slot in SLOTS:
		var state: Dictionary = _service.prepare_load(slot, _engine, _compatibility)
		var row: Dictionary = _slot_rows[slot]
		var save_button: Button = row.save
		var save_is_protected: bool = slot == _protected_save_slot and not _protected_save_slot.is_empty()
		save_button.disabled = save_is_protected
		save_button.tooltip_text = "Slot wybrany do wczytania jest chroniony przed nadpisaniem." \
			if save_is_protected else ""
		var load_button: Button = row.load
		load_button.visible = _allow_load
		load_button.disabled = not state.get("success", false)
		if state.get("success", false):
			var metadata: Dictionary = state.document.metadata
			var label := "%s — %s, %s, %s · %s" % [SLOT_NAMES[slot], metadata.get("save_name", ""),
				metadata.get("country_id", ""), metadata.get("game_date", ""), metadata.get("modified_utc", "")]
			if state.get("recovery_required", false):
				label += " — dostępny poprawny backup"
			row.info.text = label
		elif state.get("main_state") == "missing" and state.get("backup_state") == "missing":
			row.info.text = "%s — pusty" % SLOT_NAMES[slot]
		elif state.get("main_state") in ["corrupt", "invalid"]:
			row.info.text = "%s — zapis uszkodzony, brak poprawnego backupu" % SLOT_NAMES[slot]
		else:
			row.info.text = "%s — zapis niezgodny" % SLOT_NAMES[slot]


func _error_text(code: String) -> String:
	return {"FILE_NOT_FOUND": "brak pliku", "CHECKSUM_MISMATCH": "zapis jest uszkodzony",
		"INVALID_JSON": "nieprawidłowy plik", "UNSUPPORTED_VERSION": "nieobsługiwana wersja",
		"INCOMPATIBLE_DATASET": "niezgodny zestaw danych", "RESTORE_FAILED": "niezgodny stan gry",
		"FILE_WRITE_FAILED": "błąd zapisu"}.get(code, "nieprawidłowe dane")


