extends PopupPanel

signal menu_visibility_changed(is_open: bool)
signal game_loaded
signal game_saved

const Service = preload("res://scripts/save/save_game_service.gd")
const LEGACY_SLOTS := ["slot_01", "slot_02", "slot_03", "quicksave"]
const LEGACY_NAMES := {"slot_01": "Zapis ręczny 1", "slot_02": "Zapis ręczny 2",
	"slot_03": "Zapis ręczny 3", "quicksave": "Szybki zapis"}

var _service: Service
var _engine
var _clock
var _compatibility := {}
var _capture_view: Callable
var _restore_view: Callable
var _capture_thumbnail: Callable
var _line_edit := LineEdit.new()
var _status := Label.new()
var _slot_rows := {}
var _record_rows := {}
var _catalog_list: VBoxContainer
var _confirm := ConfirmationDialog.new()
var _pending_action := ""
var _pending_slot := ""
var _pending_save_id := ""
var _resume_after_close := false
var _allow_resume := true
var _allow_load := true
var _protected_save_slot := ""
var _successful_load := false
var _fallback_thumbnail: Texture2D
var _menu_thumbnail: Image


func configure(service: Service, engine, clock, compatibility: Dictionary,
		capture_view: Callable, restore_view: Callable,
		capture_thumbnail: Callable = Callable()) -> void:
	_service = service
	_engine = engine
	_clock = clock
	_compatibility = compatibility.duplicate(true)
	_capture_view = capture_view
	_restore_view = restore_view
	_capture_thumbnail = capture_thumbnail
	_build()


func _build() -> void:
	size = Vector2i(890, 650)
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
	menu_title.text = "ZAPISY KAMPANII"
	menu_title.add_theme_color_override("font_color", Color("#f0d7a4"))
	menu_title.add_theme_font_size_override("font_size", 20)
	column.add_child(menu_title)
	var resume := Button.new()
	resume.text = "Wznów grę"
	resume.pressed.connect(hide_menu)
	column.add_child(resume)
	var create_row := HBoxContainer.new()
	create_row.add_theme_constant_override("separation", 8)
	_line_edit.placeholder_text = "Nazwa kampanii"
	_line_edit.max_length = 80
	_line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	create_row.add_child(_line_edit)
	var create_button := Button.new()
	create_button.name = "CreateNamedSaveButton"
	create_button.text = "Zapisz jako nowy"
	create_button.pressed.connect(_request_new_save)
	create_row.add_child(create_button)
	column.add_child(create_row)
	var help := Label.new()
	help.text = "Zapisy ręczne nie mają limitu. Szybki zapis jest osobny; zachowujemy do 10 autosave’ów."
	help.add_theme_color_override("font_color", Color("#aab8ca"))
	column.add_child(help)
	var scroll_frame := Control.new()
	scroll_frame.name = "SaveCatalogViewport"
	scroll_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll_frame.custom_minimum_size = Vector2(0, 360)
	column.add_child(scroll_frame)
	var scroll := ScrollContainer.new()
	scroll.name = "SaveCatalogScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll_frame.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_catalog_list = VBoxContainer.new()
	_catalog_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_catalog_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_catalog_list)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)
	var close := Button.new()
	close.text = "Zamknij"
	close.pressed.connect(hide_menu)
	column.add_child(close)
	var hidden_legacy_rows := VBoxContainer.new()
	hidden_legacy_rows.name = "LegacySaveControls"
	hidden_legacy_rows.hide()
	column.add_child(hidden_legacy_rows)
	for slot in LEGACY_SLOTS:
		var legacy_row := HBoxContainer.new()
		var info := Label.new()
		legacy_row.add_child(info)
		var save_button := Button.new()
		save_button.text = "Zapisz"
		save_button.pressed.connect(func(): _request_save(slot))
		legacy_row.add_child(save_button)
		var load_button := Button.new()
		load_button.text = "Wczytaj"
		load_button.pressed.connect(func(): _request_load(slot))
		legacy_row.add_child(load_button)
		hidden_legacy_rows.add_child(legacy_row)
		_slot_rows[slot] = {"info": info, "save": save_button, "load": load_button}
	add_child(_confirm)
	_confirm.confirmed.connect(_confirm_pending)
	_confirm.canceled.connect(_on_confirmation_canceled)


func open_menu(allow_load: bool = true, protected_save_slot: String = "") -> void:
	_menu_thumbnail = null
	if not _capture_thumbnail.is_null():
		var captured: Variant = _capture_thumbnail.call()
		if captured is Image and not captured.is_empty():
			_menu_thumbnail = captured
	_resume_after_close = _clock != null and not _clock.is_paused()
	_allow_resume = true
	_allow_load = allow_load
	_protected_save_slot = protected_save_slot
	_successful_load = false
	if _clock != null:
		_clock.set_paused(true)
	_refresh_slots()
	popup_centered_clamped(size, 0.75)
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
	_menu_thumbnail = null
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


func _request_new_save() -> void:
	if _line_edit.text.strip_edges().is_empty():
		_status.text = "Wpisz nazwę kampanii."
		_line_edit.grab_focus()
		return
	_save_named("", false)


func _request_overwrite(save_id: String) -> void:
	if _is_protected_save(save_id):
		_status.text = "Zapis wybrany do wczytania jest chroniony przed nadpisaniem."
		return
	if _line_edit.text.strip_edges().is_empty():
		_status.text = "Wpisz nazwę kampanii."
		_line_edit.grab_focus()
		return
	var record := _service.repository.find_save(save_id)
	if record.is_empty():
		_status.text = "Nie znaleziono zapisu. Odświeżono listę kampanii."
		_refresh_slots()
		return
	_pending_save_id = save_id
	_pending_action = "save_named"
	_show_confirmation("Potwierdź nadpisanie", _overwrite_confirmation_text("", record), "Zastąp")


func _is_protected_save(save_id: String) -> bool:
	if _protected_save_slot.is_empty():
		return false
	return save_id == _protected_save_slot \
		or save_id == "legacy-" + _protected_save_slot \
		or _protected_save_slot == "legacy-" + save_id


func _request_delete(save_id: String) -> void:
	if _is_protected_save(save_id):
		_status.text = "Zapis wybrany do wczytania jest chroniony przed usunięciem."
		return
	var record := _service.repository.find_save(save_id)
	if record.is_empty():
		_status.text = "Nie znaleziono zapisu. Odświeżono listę kampanii."
		_refresh_slots()
		return
	_pending_save_id = save_id
	_pending_action = "delete"
	var metadata: Dictionary = record.get("metadata", {})
	var save_name := str(metadata.get("save_name", record.get("save_name", "Kampania")))
	var save_date := str(metadata.get("game_date", record.get("game_date", "")))
	var detail := "Usunąć zapis „%s”" % save_name
	if not save_date.is_empty():
		detail += " z dnia %s" % save_date
	_show_confirmation("Potwierdź usunięcie", detail + "? Tej czynności nie można cofnąć.", "Usuń")


func _request_save(slot: String) -> void:
	if _is_protected_save(slot):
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
		var recovery_message := "Główny zapis jest uszkodzony. Czy wczytać ostatnią poprawną kopię bezpieczeństwa?"
		if checked.get("main_state") == "missing":
			recovery_message = "Brak głównego zapisu. Czy wczytać ostatnią poprawną kopię bezpieczeństwa?"
		elif checked.get("main_state") == "invalid":
			recovery_message = "Główny zapis jest niezgodny. Czy wczytać ostatnią poprawną kopię bezpieczeństwa?"
		_show_confirmation("Odzyskaj kampanię", recovery_message, "Odzyskaj")
	else:
		_show_confirmation("Wczytaj kampanię",
			"Wczytać kampanię? Bieżąca rozgrywka zostanie zastąpiona.", "Wczytaj")


func _request_load_save(save_id: String) -> void:
	var checked := _service.prepare_load_save(save_id, _engine, _compatibility)
	if not checked.success:
		_status.text = "Nie można wczytać zapisu: %s." % _error_text(checked.error)
		_refresh_slots()
		return
	_pending_save_id = save_id
	_pending_action = "recover_save" if checked.get("recovery_required", false) else "load_save"
	var metadata: Dictionary = checked.document.get("metadata", {})
	var save_name := str(metadata.get("save_name", "Kampania"))
	if checked.get("recovery_required", false):
		_show_confirmation("Odzyskaj kampanię",
			"Główny zapis „%s” jest uszkodzony lub niezgodny. Wczytać poprawną kopię bezpieczeństwa?" % save_name,
			"Odzyskaj")
	else:
		_show_confirmation("Wczytaj kampanię",
			"Wczytać kampanię „%s”? Bieżąca rozgrywka zostanie zastąpiona." % save_name,
			"Wczytaj")


func _show_confirmation(window_title: String, message: String, accept_label: String) -> void:
	_confirm.title = window_title
	_confirm.dialog_text = message
	_confirm.get_ok_button().text = accept_label
	_confirm.get_cancel_button().text = "Anuluj"
	_confirm.popup_centered()
	_confirm.get_ok_button().grab_focus()


func _overwrite_confirmation_text(slot: String, existing: Dictionary) -> String:
	var metadata: Dictionary = existing.get("metadata", {})
	if metadata.is_empty():
		metadata = existing
	var save_name: String = str(metadata.get("save_name", "")).strip_edges()
	var save_date: String = str(metadata.get("game_date", "")).strip_edges()
	var replaced_save := "nieczytelny zapis"
	if not save_name.is_empty():
		replaced_save = "„%s”" % save_name
		if not save_date.is_empty():
			replaced_save += " z dnia %s" % save_date
	if existing.get("recovery_available", false):
		replaced_save += " (z kopii bezpieczeństwa)"
	var slot_name := str(LEGACY_NAMES.get(slot, "kampanię"))
	return "Zastąpić %s w %s?" % [replaced_save, slot_name]


func _on_confirmation_canceled() -> void:
	_pending_action = ""
	_pending_slot = ""
	_pending_save_id = ""
	call_deferred("_focus_save_name")


func _focus_save_name() -> void:
	if visible and not _confirm.visible:
		_line_edit.grab_focus()


func _confirm_pending() -> void:
	var action := _pending_action
	var slot := _pending_slot
	var save_id := _pending_save_id
	_pending_action = ""
	_pending_slot = ""
	_pending_save_id = ""
	_confirm.hide()
	if action == "delete" and _is_protected_save(save_id):
		_status.text = "Zapis wybrany do wczytania jest chroniony przed usunięciem."
		_refresh_slots()
		_focus_save_name()
		return
	if action == "save":
		_save(slot, false)
		_focus_save_name()
	elif action == "save_named":
		_save_named(save_id, false)
		_focus_save_name()
	elif action == "delete":
		var deleted := _service.delete_save(save_id)
		_status.text = "Zapis został usunięty." if deleted.get("success", false) \
			else "Nie udało się usunąć zapisu: %s." % _error_text(deleted.get("error", ""))
		_refresh_slots()
		_focus_save_name()
	elif action in ["load", "recover"]:
		var result: Dictionary = _service.restore(slot, _engine, _clock,
			_compatibility, action == "recover")
		_finish_load(result)
	elif action in ["load_save", "recover_save"]:
		var result: Dictionary = _service.restore_save(save_id, _engine, _clock,
			_compatibility, action == "recover_save")
		_finish_load(result)


func _finish_load(result: Dictionary) -> void:
	if not result.success:
		_status.text = "Nie można wczytać zapisu: %s." % _error_text(result.error)
		_refresh_slots()
		return
	if not _restore_view.is_null():
		_restore_view.call(result.view)
	game_loaded.emit()
	_successful_load = true
	_menu_thumbnail = null
	_status.text = "Gra została wczytana z kopii bezpieczeństwa." if result.get("recovered_from_backup", false) else "Gra została wczytana."
	_refresh_slots()
	hide()
	menu_visibility_changed.emit(false)


func _save(slot: String, quiet: bool) -> Dictionary:
	var view: Dictionary = _capture_view.call() if not _capture_view.is_null() else {}
	var name := _line_edit.text.strip_edges()
	if name.is_empty():
		name = "Szybki zapis" if slot == "quicksave" else "Kampania"
	var result: Dictionary = _service.save(slot, _engine, _clock, name, _compatibility,
		view, _resume_after_close, _capture_thumbnail_image())
	_status.text = "Gra została zapisana." if result.success else "Nie udało się zapisać gry: %s." % _error_text(result.error)
	if result.get("success", false):
		game_saved.emit()
	if not quiet:
		_refresh_slots()
	return result


func _save_named(save_id: String, quiet: bool) -> Dictionary:
	var view: Dictionary = _capture_view.call() if not _capture_view.is_null() else {}
	var result: Dictionary = _service.save_named(save_id, _engine, _clock,
		_line_edit.text.strip_edges(), _compatibility, view, _resume_after_close,
		_capture_thumbnail_image())
	_status.text = "Gra została zapisana." if result.success else "Nie udało się zapisać gry: %s." % _error_text(result.error)
	if result.get("success", false):
		game_saved.emit()
	if not quiet:
		_refresh_slots()
	return result


func _capture_thumbnail_image() -> Image:
	if _menu_thumbnail != null and not _menu_thumbnail.is_empty():
		return _menu_thumbnail.duplicate()
	if _capture_thumbnail.is_null():
		return null
	var captured: Variant = _capture_thumbnail.call()
	return captured if captured is Image and not captured.is_empty() else null


func _refresh_slots() -> void:
	for slot in LEGACY_SLOTS:
		var state: Dictionary = _service.prepare_load(slot, _engine, _compatibility)
		var row: Dictionary = _slot_rows[slot]
		var save_button: Button = row.save
		var save_is_protected: bool = _is_protected_save(slot)
		save_button.disabled = save_is_protected
		save_button.tooltip_text = "Slot wybrany do wczytania jest chroniony przed nadpisaniem." \
			if save_is_protected else ""
		var load_button: Button = row.load
		load_button.visible = _allow_load
		load_button.disabled = not state.get("success", false)
		row.info.text = _legacy_slot_label(slot, state)
	_refresh_catalog()


func _legacy_slot_label(slot: String, state: Dictionary) -> String:
	if state.get("success", false):
		var metadata: Dictionary = state.document.metadata
		var label := "%s — %s, %s, %s" % [LEGACY_NAMES[slot], metadata.get("save_name", ""),
			metadata.get("country_id", ""), metadata.get("game_date", "")]
		if state.get("recovery_required", false) or state.get("backup_available", false):
			label += " — dostępny poprawny backup"
		return label
	if state.get("main_state") == "missing" and state.get("backup_state") == "missing":
		return "%s — pusty" % LEGACY_NAMES[slot]
	if state.get("main_state") in ["corrupt", "invalid"]:
		return "%s — zapis uszkodzony" % LEGACY_NAMES[slot]
	return "%s — brak zgodnego zapisu" % LEGACY_NAMES[slot]


func _refresh_catalog() -> void:
	_record_rows.clear()
	for child in _catalog_list.get_children():
		_catalog_list.remove_child(child)
		child.queue_free()
	var records: Array[Dictionary] = _service.repository.list_saves()
	_add_save_group("ZAPISY RĘCZNE", "Brak zapisów ręcznych.",
		_records_of_kind(records, "manual"))
	_add_save_group("SZYBKI ZAPIS", "Brak szybkiego zapisu.",
		_records_of_kind(records, "quick"))
	_add_save_group("AUTOSAVE’Y", "Brak autosave’ów.",
		_records_of_kind(records, "autosave"))


func _records_of_kind(records: Array[Dictionary], kind: String) -> Array[Dictionary]:
	var filtered: Array[Dictionary] = []
	for record in records:
		if record.get("kind", "") == kind:
			filtered.append(record)
	return filtered


func _add_save_group(title: String, empty_text: String,
		records: Array[Dictionary]) -> void:
	var heading := Label.new()
	heading.text = title
	heading.add_theme_color_override("font_color", Color("#f0d7a4"))
	heading.add_theme_font_size_override("font_size", 14)
	_catalog_list.add_child(heading)
	if records.is_empty():
		var empty := Label.new()
		empty.text = empty_text
		empty.add_theme_color_override("font_color", Color("#8797ab"))
		_catalog_list.add_child(empty)
		return
	for record in records:
		_create_save_row(record)


func _create_save_row(record: Dictionary) -> void:
	var save_id: String = str(record.get("save_id", ""))
	var card := PanelContainer.new()
	card.custom_minimum_size.y = 92.0
	card.add_theme_stylebox_override("panel", _save_card_style())
	_catalog_list.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var thumbnail := TextureRect.new()
	thumbnail.custom_minimum_size = Vector2(136, 76)
	thumbnail.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumbnail.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	row.add_child(thumbnail)
	var image := _service.repository.load_thumbnail(save_id)
	if image != null and not image.is_empty():
		thumbnail.texture = ImageTexture.create_from_image(image)
		thumbnail.tooltip_text = "Miniatura mapy zapisanej kampanii"
	else:
		thumbnail.texture = _get_fallback_thumbnail()
		thumbnail.tooltip_text = "Miniatura niedostępna — użyto podglądu zastępczego"
		var fallback_label := Label.new()
		fallback_label.text = "PODGLĄD MAPY"
		fallback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fallback_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		fallback_label.add_theme_font_size_override("font_size", 11)
		thumbnail.add_child(fallback_label)
		fallback_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 2)
	row.add_child(details)
	var title := Label.new()
	title.text = str(record.get("save_name", "Kampania"))
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.add_theme_color_override("font_color", Color("#f0d7a4"))
	title.add_theme_font_size_override("font_size", 16)
	details.add_child(title)
	var detail := Label.new()
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.text = "Państwo %s · data gry %s · wersja %s · format %s" % [
		str(record.get("country_id", "—")), str(record.get("game_date", "—")),
		str(record.get("app_version", "unknown")), str(record.get("format_version", "1"))]
	if not str(record.get("modified_utc", "")).is_empty():
		detail.text += " · zapis %s" % str(record.modified_utc)
	if record.get("recovery_available", false):
		detail.text += " · dostępna kopia .bak"
	elif not record.get("available", false):
		detail.text += " · plik uszkodzony"
	details.add_child(detail)
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	row.add_child(actions)
	var load_button := Button.new()
	load_button.text = "Wczytaj"
	load_button.disabled = not _allow_load or not record.get("available", false)
	load_button.pressed.connect(_request_load_save.bind(save_id))
	actions.add_child(load_button)
	var overwrite_button: Button
	if record.get("kind") == "manual":
		overwrite_button = Button.new()
		overwrite_button.text = "Nadpisz"
		overwrite_button.disabled = _is_protected_save(save_id)
		overwrite_button.pressed.connect(_request_overwrite.bind(save_id))
		actions.add_child(overwrite_button)
	var delete_button := Button.new()
	delete_button.text = "Usuń"
	delete_button.disabled = _is_protected_save(save_id)
	delete_button.tooltip_text = "Zapis wybrany do wczytania jest chroniony przed usunięciem." \
		if delete_button.disabled else ""
	delete_button.pressed.connect(_request_delete.bind(save_id))
	actions.add_child(delete_button)
	_record_rows[save_id] = {"card": card, "thumbnail": thumbnail, "title": title,
		"details": detail, "load": load_button, "overwrite": overwrite_button,
		"delete": delete_button, "record": record.duplicate(true)}


func _get_fallback_thumbnail() -> Texture2D:
	if _fallback_thumbnail != null:
		return _fallback_thumbnail
	var gradient := Gradient.new()
	gradient.set_color(0, Color("#142338"))
	gradient.set_color(1, Color("#31465b"))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 320
	texture.height = 180
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(1.0, 1.0)
	_fallback_thumbnail = texture
	return _fallback_thumbnail


func _save_card_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#111e2f")
	style.border_color = Color("#34475f")
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style


func _error_text(code: String) -> String:
	return {"FILE_NOT_FOUND": "brak pliku", "CHECKSUM_MISMATCH": "zapis jest uszkodzony",
		"INVALID_JSON": "nieprawidłowy plik", "UNSUPPORTED_VERSION": "nieobsługiwana wersja",
		"INCOMPATIBLE_DATASET": "niezgodny zestaw danych", "RESTORE_FAILED": "niezgodny stan gry",
		"FILE_WRITE_FAILED": "błąd zapisu", "INVALID_NAME": "nieprawidłowa nazwa",
		"INVALID_SAVE_ID": "nieprawidłowe ID zapisu"}.get(code, "nieprawidłowe dane")
