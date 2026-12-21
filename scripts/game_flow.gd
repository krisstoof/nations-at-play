extends Control

const MainScene = preload("res://scenes/main.tscn")
const SaveRepository = preload("res://scripts/save/save_game_repository.gd")

const MAIN_MENU_TITLE := "NATIONS AT PLAY"
const PROJECT_REPOSITORY := "https://github.com/krisstoof/nations-at-play"

var _main
var _main_initialization_result: Variant = null
var _campaign_active := false
var _current_page := "main"
var _load_return_page := "main"
var _save_return_page := ""
var _resume_after_pause_menu := false
var _pending_unsaved_action := ""
var _pending_load_slot := ""
var _pending_load_recovery := false

var _overlay: Control
var _page_center: CenterContainer
var _save_repository := SaveRepository.new()
var _continue_button: Button
var _exit_confirmation: ConfirmationDialog
var _discard_button: Button
var _load_confirmation: ConfirmationDialog
var _delete_confirmation: ConfirmationDialog
var _pending_delete_save_id := ""
var _save_before_load_button: Button


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	_build_overlay()
	_build_confirmations()
	_show_main_page()


func _build_overlay() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "MenuCanvas"
	canvas.layer = 10
	add_child(canvas)
	_overlay = Control.new()
	_overlay.name = "MenuOverlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	canvas.add_child(_overlay)
	var background := ColorRect.new()
	background.name = "MenuBackground"
	background.color = Color("#091321")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.add_child(background)
	var accent := ColorRect.new()
	accent.name = "GoldAccent"
	accent.color = Color("#c7a15a")
	accent.anchor_right = 0.0
	accent.anchor_bottom = 1.0
	accent.offset_right = 6.0
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(accent)
	_page_center = CenterContainer.new()
	_page_center.name = "MenuPage"
	_page_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page_center.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.add_child(_page_center)


func _build_confirmations() -> void:
	_exit_confirmation = ConfirmationDialog.new()
	_exit_confirmation.title = "Niezapisane zmiany"
	_exit_confirmation.dialog_text = "Masz niezapisane zmiany w kampanii."
	_exit_confirmation.get_ok_button().text = "Zapisz i wyjdź"
	_exit_confirmation.get_cancel_button().text = "Anuluj"
	_discard_button = _exit_confirmation.add_button("Wyjdź bez zapisu", true, "discard")
	_exit_confirmation.confirmed.connect(_on_unsaved_save_confirmed)
	_exit_confirmation.custom_action.connect(_on_unsaved_custom_action)
	_exit_confirmation.canceled.connect(_on_unsaved_canceled)
	add_child(_exit_confirmation)

	_load_confirmation = ConfirmationDialog.new()
	_load_confirmation.title = "Wczytaj kampanię"
	_load_confirmation.get_ok_button().text = "Wczytaj"
	_load_confirmation.get_cancel_button().text = "Anuluj"
	_load_confirmation.confirmed.connect(_confirm_load)
	_save_before_load_button = _load_confirmation.add_button("Zapisz przed wczytaniem", true,
		"save_before_load")
	_save_before_load_button.name = "SaveBeforeLoadButton"
	_load_confirmation.custom_action.connect(_on_load_custom_action)
	_load_confirmation.canceled.connect(_on_load_canceled)
	add_child(_load_confirmation)

	_delete_confirmation = ConfirmationDialog.new()
	_delete_confirmation.title = "Usuń zapis"
	_delete_confirmation.get_ok_button().text = "Usuń"
	_delete_confirmation.get_cancel_button().text = "Anuluj"
	_delete_confirmation.confirmed.connect(_confirm_delete_save)
	_delete_confirmation.canceled.connect(func(): _pending_delete_save_id = "")
	add_child(_delete_confirmation)


func _show_page(title: String, subtitle: String, width: float = 680.0) -> VBoxContainer:
	for child in _page_center.get_children():
		child.queue_free()
	var card := PanelContainer.new()
	card.name = "MenuCard"
	card.custom_minimum_size = Vector2(width, 0.0)
	card.add_theme_stylebox_override("panel", _card_style())
	_page_center.add_child(card)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 34)
	margin.add_theme_constant_override("margin_right", 34)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	card.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	var heading := Label.new()
	heading.text = title
	heading.add_theme_font_size_override("font_size", 34)
	heading.add_theme_color_override("font_color", Color("#e1bd79"))
	column.add_child(heading)
	var description := Label.new()
	description.text = subtitle
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_color_override("font_color", Color("#b5c1d0"))
	description.add_theme_font_size_override("font_size", 15)
	column.add_child(description)
	var divider := HSeparator.new()
	divider.add_theme_color_override("color", Color("#344356"))
	column.add_child(divider)
	return column


func _show_main_page(notice: String = "") -> void:
	_current_page = "main"
	_overlay.show()
	var column := _show_page(MAIN_MENU_TITLE,
		"Decyzje regionalne. Skutki w skali państwa.", 700.0)
	_continue_button = _add_menu_button(column, "Kontynuuj", Callable(self, "continue_latest_save"),
		not _has_save_candidate(), "ContinueButton")
	_add_menu_button(column, "Nowa gra", Callable(self, "start_new_game"), false, "NewGameButton")
	_add_menu_button(column, "Wczytaj", Callable(self, "open_load_page"), false, "LoadButton")
	_add_menu_button(column, "Ustawienia", Callable(self, "open_settings_page"), false, "SettingsButton")
	_add_menu_button(column, "Autorzy i źródła", Callable(self, "open_credits_page"), false, "CreditsButton")
	_add_menu_button(column, "Wyjście", Callable(self, "_request_quit"), false, "ExitButton")
	var note := notice
	if note.is_empty():
		if _continue_button.disabled:
			note = "Brak poprawnego zapisu kampanii. Kontynuuj jest niedostępne."
		else:
			note = "Kontynuuj sprawdzi pełną zgodność kampanii i wybierze najnowszy zgodny zapis. Uszkodzone i niezgodne pliki pozostaną zachowane."
	_add_note(column, note)


func _show_pause_page(notice: String = "") -> void:
	if not _campaign_active or _main == null:
		return
	_current_page = "pause"
	_overlay.show()
	var column := _show_page("MENU GRY",
		"Symulacja jest zatrzymana. Wznowienie przywróci wcześniejszy stan pauzy.", 640.0)
	_add_menu_button(column, "Wznów grę", Callable(self, "resume_campaign"), false, "ResumeButton")
	_add_menu_button(column, "Zapisz", Callable(self, "_open_save_menu"), false, "SaveButton")
	_add_menu_button(column, "Wczytaj", Callable(self, "open_load_page"), false, "LoadButton")
	_add_menu_button(column, "Ustawienia", Callable(self, "open_settings_page"), false, "SettingsButton")
	_add_menu_button(column, "Autorzy i źródła", Callable(self, "open_credits_page"), false, "CreditsButton")
	_add_menu_button(column, "Do menu głównego", Callable(self, "return_to_main_menu"), false, "MainMenuButton")
	_add_menu_button(column, "Wyjście", Callable(self, "_request_quit"), false, "ExitButton")
	if not notice.is_empty():
		_add_note(column, notice, true)


func _add_menu_button(column: VBoxContainer, text: String, action: Callable,
		disabled: bool = false, node_name: String = "") -> Button:
	var button := Button.new()
	button.text = text
	button.name = node_name if not node_name.is_empty() else text.replace(" ", "") + "Button"
	button.custom_minimum_size = Vector2(0.0, 48.0)
	button.disabled = disabled
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 17)
	button.add_theme_color_override("font_color", Color("#eef2f5"))
	button.add_theme_color_override("font_hover_color", Color("#fff9ed"))
	button.add_theme_color_override("font_pressed_color", Color("#e1bd79"))
	button.add_theme_color_override("font_disabled_color", Color("#738094"))
	button.add_theme_stylebox_override("normal", _button_style(Color("#18283c"), Color("#2c4059")))
	button.add_theme_stylebox_override("hover", _button_style(Color("#223751"), Color("#c7a15a")))
	button.add_theme_stylebox_override("pressed", _button_style(Color("#0f1b2b"), Color("#c7a15a")))
	button.add_theme_stylebox_override("disabled", _button_style(Color("#121c29"), Color("#293441")))
	button.pressed.connect(action)
	column.add_child(button)
	return button


func _add_note(column: VBoxContainer, text: String, is_error: bool = false) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color("#e39a8b") if is_error else Color("#aab8ca"))
	column.add_child(label)
	return label


func _card_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#111e2f")
	style.border_color = Color("#3a4b60")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	return style


func _button_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	return style


func _has_save_candidate() -> bool:
	for record in _save_repository.list_saves():
		if record.get("available", false):
			return true
	return false


func start_new_game() -> void:
	if not await _ensure_main_ready():
		_show_main_page("Nie udało się uruchomić kampanii. Sprawdź dostępność danych mapy.")
		return
	_campaign_active = true
	_main.set_shell_menu_open(false, false)
	_current_page = "game"
	_overlay.hide()


func continue_latest_save() -> void:
	if not await _ensure_main_ready():
		_show_main_page("Nie udało się przygotować kampanii do wczytania.")
		return
	_main.set_shell_menu_open(true)
	var latest: Dictionary = _main.find_latest_valid_save()
	if latest.is_empty():
		_discard_main()
		_show_main_page("Nie znaleziono poprawnego i zgodnego zapisu. Żaden plik nie został zmieniony.")
		return
	if latest.get("recovery_required", false):
		_show_load_page()
		_request_load(str(latest.save_id), true)
		return
	var result: Dictionary = _main.restore_campaign(str(latest.save_id), false)
	if not result.get("success", false):
		_discard_main()
		_show_main_page("Nie udało się wczytać kampanii. Istniejące zapisy pozostały bez zmian.")
		return
	_activate_loaded_campaign()


func open_load_page() -> void:
	if not await _ensure_main_ready():
		if _campaign_active:
			_show_pause_page("Nie udało się otworzyć listy zapisów.")
		else:
			_show_main_page("Nie udało się otworzyć listy zapisów.")
		return
	_load_return_page = "pause" if _campaign_active else "main"
	_main.set_shell_menu_open(true)
	_show_load_page()


func _show_load_page(notice: String = "") -> void:
	_current_page = "load"
	_overlay.show()
	var column := _show_page("WCZYTAJ KAMPANIĘ",
		"Wybierz kampanię. Szczegóły listy pochodzą z metadanych zapisów.", 860.0)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 400)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	var records_column := VBoxContainer.new()
	records_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	records_column.add_theme_constant_override("separation", 8)
	scroll.add_child(records_column)
	var records: Array[Dictionary] = _main.get_save_records()
	if records.is_empty():
		_add_note(records_column, "Nie ma jeszcze zapisanych kampanii.")
	for record in records:
		var card := PanelContainer.new()
		card.custom_minimum_size.y = 92.0
		card.add_theme_stylebox_override("panel", _button_style(Color("#111e2f"), Color("#34475f")))
		records_column.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		card.add_child(row)
		var thumbnail := TextureRect.new()
		thumbnail.custom_minimum_size = Vector2(136, 76)
		thumbnail.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumbnail.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		row.add_child(thumbnail)
		var image: Image = _main.get_save_thumbnail(str(record.save_id))
		var has_thumbnail := image != null and not image.is_empty()
		thumbnail.texture = ImageTexture.create_from_image(image) if has_thumbnail else _fallback_save_thumbnail()
		thumbnail.tooltip_text = "Miniatura zapisu" if has_thumbnail else "Miniatura niedostępna — podgląd zastępczy"
		var fallback_label := Label.new()
		fallback_label.text = "PODGLĄD MAPY"
		fallback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fallback_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		fallback_label.add_theme_font_size_override("font_size", 11)
		fallback_label.visible = not has_thumbnail
		thumbnail.add_child(fallback_label)
		fallback_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var info := Label.new()
		info.text = _save_state_label(record)
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		var load_button := Button.new()
		load_button.text = "Wczytaj"
		load_button.disabled = not record.get("available", false)
		load_button.custom_minimum_size = Vector2(100.0, 42.0)
		load_button.pressed.connect(_request_load.bind(str(record.save_id), bool(record.get("recovery_available", false))))
		row.add_child(load_button)
		var delete_button := Button.new()
		delete_button.text = "Usuń"
		delete_button.custom_minimum_size = Vector2(72.0, 42.0)
		delete_button.pressed.connect(_request_delete_save.bind(str(record.save_id)))
		row.add_child(delete_button)
	if not notice.is_empty():
		_add_note(column, notice, true)
	_add_note(column, "Wersja, państwo, data gry i miniatura są odczytywane bez odtwarzania kampanii.")
	_add_menu_button(column, "Wróć", Callable(self, "_back_from_load_page"), false, "BackButton")


func _fallback_save_thumbnail() -> Texture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color("#142338"))
	gradient.set_color(1, Color("#31465b"))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 320
	texture.height = 180
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(1.0, 1.0)
	return texture


func _save_state_label(state: Dictionary) -> String:
	var metadata: Dictionary = state.get("metadata", {})
	var kind_names := {"manual": "Zapis ręczny", "quick": "Szybki zapis", "autosave": "Autosave"}
	var details := "%s — %s · państwo %s · data gry %s · wersja %s · format %s" % [
		str(kind_names.get(state.get("kind", "manual"), "Zapis")),
		str(state.get("save_name", metadata.get("save_name", "Kampania"))),
		str(state.get("country_id", metadata.get("country_id", "—"))),
		str(state.get("game_date", metadata.get("game_date", "—"))),
		str(state.get("app_version", metadata.get("app_version", "unknown"))),
		str(state.get("format_version", metadata.get("format_version", "1")))]
	if state.get("recovery_available", false):
		details += " · dostępna kopia .bak"
	elif not state.get("available", false):
		details += " · zapis uszkodzony"
	var modified := str(state.get("modified_utc", metadata.get("modified_utc", "")))
	if not modified.is_empty():
		details += " · zapis %s" % modified
	return details


func _request_load(slot: String, recovery_required: bool) -> void:
	var prepared: Dictionary = _main.prepare_campaign_load(slot)
	if not prepared.get("success", false):
		_show_load_page("Nie można przygotować zapisu. Pozostałe kampanie są nadal dostępne.")
		return
	recovery_required = bool(prepared.get("recovery_required", false))
	_pending_load_slot = slot
	_pending_load_recovery = recovery_required
	var has_unsaved_changes: bool = _campaign_active and _main != null and _main.has_unsaved_changes()
	_save_before_load_button.visible = has_unsaved_changes
	if has_unsaved_changes:
		_load_confirmation.title = "Niezapisane zmiany"
		_load_confirmation.dialog_text = "Wczytanie innej kampanii zastąpi bieżącą i odrzuci\nwszystkie niezapisane zmiany.\n\nZapisz bieżącą kampanię przed wczytaniem albo wybierz\n„Wczytaj bez zapisu”."
		_load_confirmation.get_ok_button().text = "Wczytaj bez zapisu"
	else:
		_load_confirmation.title = "Odzyskaj kampanię" if recovery_required else "Wczytaj kampanię"
		_load_confirmation.dialog_text = "Główny zapis jest uszkodzony lub niezgodny. Wczytać poprawną kopię bezpieczeństwa? Uszkodzony plik pozostanie zachowany." if recovery_required else "Wczytać wybraną kampanię? W razie błędu bieżący stan pozostanie bez zmian."
		_load_confirmation.get_ok_button().text = "Odzyskaj" if recovery_required else "Wczytaj"
	if has_unsaved_changes and recovery_required:
		_load_confirmation.dialog_text += "\n\nGłówny zapis jest uszkodzony lub niezgodny. Wczytana zostanie poprawna kopia bezpieczeństwa."
	if has_unsaved_changes:
		_load_confirmation.popup_centered(Vector2i(760, 250))
	else:
		_load_confirmation.popup_centered()
	if has_unsaved_changes:
		_save_before_load_button.grab_focus()
	else:
		_load_confirmation.get_ok_button().grab_focus()


func _request_delete_save(save_id: String) -> void:
	var repository = _main._save_service.repository if _main != null else _save_repository
	var record: Dictionary = repository.find_save(save_id)
	if record.is_empty():
		_show_load_page("Nie znaleziono zapisu. Lista została odświeżona.")
		return
	var metadata: Dictionary = record.get("metadata", {})
	var save_name := str(metadata.get("save_name", record.get("save_name", "Kampania")))
	var save_date := str(metadata.get("game_date", record.get("game_date", "")))
	_pending_delete_save_id = save_id
	var detail := "Usunąć zapis „%s”" % save_name
	if not save_date.is_empty():
		detail += " z dnia %s" % save_date
	if record.get("backup_available", false):
		detail += " wraz z kopią .bak"
	_delete_confirmation.dialog_text = detail + "?"
	_delete_confirmation.popup_centered()
	_delete_confirmation.get_ok_button().grab_focus()


func _confirm_delete_save() -> void:
	var save_id := _pending_delete_save_id
	_pending_delete_save_id = ""
	if save_id.is_empty():
		return
	var repository = _main._save_service.repository if _main != null else _save_repository
	var result: Dictionary = repository.delete_save(save_id)
	_show_load_page("Zapis usunięto." if result.get("success", false) \
		else "Nie udało się usunąć zapisu.")


func _confirm_load() -> void:
	if _main == null or _pending_load_slot.is_empty():
		return
	var slot := _pending_load_slot
	var allow_recovery := _pending_load_recovery
	_pending_load_slot = ""
	_pending_load_recovery = false
	var result: Dictionary = _main.restore_campaign(slot, allow_recovery)
	if not result.get("success", false):
		_show_load_page("Nie udało się wczytać kampanii. Bieżący stan i pliki pozostały bez zmian.")
		return
	_activate_loaded_campaign()


func _on_load_custom_action(action: StringName) -> void:
	if action != &"save_before_load":
		return
	if _main == null or not _campaign_active or _pending_load_slot.is_empty():
		_on_load_canceled()
		return
	_load_confirmation.hide()
	_open_save_menu(true, _pending_load_slot)


func _on_load_canceled() -> void:
	_pending_load_slot = ""
	_pending_load_recovery = false


func _back_from_load_page() -> void:
	if _load_return_page == "pause" and _campaign_active:
		_show_pause_page()
		return
	if _main != null:
		_main.set_shell_menu_open(false, false)
	_discard_main()
	_show_main_page()


func _activate_loaded_campaign() -> void:
	_campaign_active = true
	_main.set_shell_menu_open(false)
	_current_page = "game"
	_overlay.hide()


func _ensure_main_ready() -> bool:
	if _main != null and is_instance_valid(_main):
		if _main.is_campaign_ready():
			return true
		if _main_initialization_result is bool:
			return _main_initialization_result
		var pending_main = _main
		var initialized: bool = await pending_main.campaign_initialization_finished
		return initialized and is_instance_valid(pending_main) and pending_main.is_campaign_ready()
	_main_initialization_result = null
	_main = MainScene.instantiate()
	_main.name = "CampaignMain"
	_main.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_main.game_menu_requested.connect(_open_pause_menu)
	_main.save_menu_visibility_changed.connect(_on_save_menu_visibility_changed)
	_main.campaign_initialization_finished.connect(_on_main_initialization_finished)
	add_child(_main)
	var initialized: bool = await _main.campaign_initialization_finished
	if not initialized or not _main.is_campaign_ready():
		_discard_main()
		return false
	return true


func _on_main_initialization_finished(success: bool) -> void:
	_main_initialization_result = success


func _discard_main() -> void:
	if _main != null and is_instance_valid(_main):
		_main.queue_free()
	_main = null
	_campaign_active = false


func _open_pause_menu() -> void:
	if not _campaign_active or _main == null or _current_page == "pause":
		return
	_resume_after_pause_menu = not _main.is_clock_paused()
	_main.set_shell_menu_open(true)
	_show_pause_page()


func resume_campaign() -> void:
	if not _campaign_active or _main == null:
		return
	_main.set_shell_menu_open(false, _resume_after_pause_menu)
	_current_page = "game"
	_overlay.hide()


func _open_save_menu(save_only: bool = false, protected_save_slot: String = "") -> void:
	if not _campaign_active or _main == null:
		return
	_main.open_save_menu(save_only, protected_save_slot)


func _on_save_menu_visibility_changed(is_open: bool) -> void:
	if is_open and _current_page in ["pause", "load"]:
		_save_return_page = _current_page
		_current_page = "save"
		_overlay.hide()
	elif not is_open and _current_page == "save" and _campaign_active:
		var return_page := _save_return_page
		_save_return_page = ""
		if return_page == "load":
			_show_load_page()
			if not _pending_load_slot.is_empty():
				_request_load(_pending_load_slot, _pending_load_recovery)
		else:
			_show_pause_page()


func return_to_main_menu() -> void:
	if not _campaign_active or _main == null:
		return
	if _main.has_unsaved_changes():
		_show_unsaved_confirmation("main_menu")
	else:
		_finish_return_to_main_menu()


func _finish_return_to_main_menu() -> void:
	if _main != null:
		_main.set_shell_menu_open(false, false)
	_discard_main()
	_show_main_page()


func open_settings_page() -> void:
	_current_page = "settings"
	_overlay.show()
	var column := _show_page("USTAWIENIA",
		"Menu i kampania korzystają z tego samego miejsca na konfigurację.", 620.0)
	_add_note(column, "Opcje ekranu, mapy, skrótów i automatycznych pauz nie są jeszcze dostępne. Zostaną dodane w zadaniu #87.")
	_add_menu_button(column, "Wróć", Callable(self, "_back_from_information_page"), false, "BackButton")


func open_credits_page() -> void:
	_current_page = "credits"
	_overlay.show()
	var column := _show_page("AUTORZY I ŹRÓDŁA",
		"Projekt i opracowanie danych są częścią Nations at Play.", 720.0)
	_add_note(column, "Granice Polski — GUGiK, Państwowy Rejestr Granic (PRG), stan na 01.01.2025. Dane zostały przekształcone i przygotowane do mapy gry.")
	_add_note(column, "Ludność województw — Główny Urząd Statystyczny, stan na 31.12.2024.")
	_add_note(column, "Nazwy i pozycje miast — GUGiK, Państwowy Rejestr Nazw Geograficznych (PRNG). Mapa państw korzysta również z danych Natural Earth.")
	_add_note(column, "Silnik gry — Godot Engine, MIT. Warunki źródeł i oprogramowania są opisane w dokumentacji projektu.")
	_add_menu_button(column, "Otwórz informacje o danych", Callable(self, "_open_attributions"), false, "AttributionsButton")
	_add_menu_button(column, "Otwórz informacje o licencjach", Callable(self, "_open_software_notices"), false, "LicensesButton")
	_add_menu_button(column, "Wróć", Callable(self, "_back_from_information_page"), false, "BackButton")


func _open_attributions() -> void:
	OS.shell_open(PROJECT_REPOSITORY + "/blob/main/ATTRIBUTIONS.md")


func _open_software_notices() -> void:
	OS.shell_open(PROJECT_REPOSITORY + "/blob/main/THIRD_PARTY_NOTICES.md")


func _back_from_information_page() -> void:
	if _campaign_active:
		_show_pause_page()
	else:
		_show_main_page()


func _request_quit() -> void:
	if _main != null and _campaign_active and _main.has_unsaved_changes():
		if _current_page != "pause":
			_open_pause_menu()
		_show_unsaved_confirmation("quit")
		return
	get_tree().quit()


func _show_unsaved_confirmation(action: String) -> void:
	_pending_unsaved_action = action
	if action == "main_menu":
		_exit_confirmation.title = "Wrócić do menu głównego?"
		_exit_confirmation.dialog_text = "Masz niezapisane zmiany. Zapisz je przed opuszczeniem kampanii."
		_exit_confirmation.get_ok_button().text = "Zapisz i wróć"
		_discard_button.text = "Wróć bez zapisu"
	else:
		_exit_confirmation.title = "Zamknąć grę?"
		_exit_confirmation.dialog_text = "Masz niezapisane zmiany. Zapisz je przed zamknięciem gry."
		_exit_confirmation.get_ok_button().text = "Zapisz i wyjdź"
		_discard_button.text = "Wyjdź bez zapisu"
	_exit_confirmation.popup_centered()
	_exit_confirmation.get_ok_button().grab_focus()


func _on_unsaved_save_confirmed() -> void:
	if _main == null or not _campaign_active:
		return
	var action := _pending_unsaved_action
	var result: Dictionary = _main.save_campaign_for_exit()
	if not result.get("success", false):
		_show_pause_page("Nie udało się zapisać kampanii. Pozostajesz w grze, a zmiany nie zostały usunięte.")
		return
	if action == "main_menu":
		_finish_return_to_main_menu()
	else:
		get_tree().quit()


func _on_unsaved_custom_action(action: StringName) -> void:
	if action != &"discard":
		return
	if _pending_unsaved_action == "main_menu":
		_finish_return_to_main_menu()
	else:
		get_tree().quit()


func _on_unsaved_canceled() -> void:
	_pending_unsaved_action = ""


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.keycode != KEY_ESCAPE:
		return
	if _main != null and _main.is_save_menu_visible():
		return
	if _load_confirmation.visible:
		_load_confirmation.hide()
		_on_load_canceled()
		get_viewport().set_input_as_handled()
		return
	if _exit_confirmation.visible:
		_exit_confirmation.hide()
		_on_unsaved_canceled()
		get_viewport().set_input_as_handled()
		return
	if _current_page in ["settings", "credits"]:
		_back_from_information_page()
		get_viewport().set_input_as_handled()
	elif _current_page == "load":
		_back_from_load_page()
		get_viewport().set_input_as_handled()
	elif _current_page == "pause":
		resume_campaign()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_request_quit()
