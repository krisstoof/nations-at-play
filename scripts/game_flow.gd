extends Control

const MainScene = preload("res://scenes/main.tscn")
const SaveRepository = preload("res://scripts/save/save_game_repository.gd")
const UserPreferencesScript = preload("res://scripts/settings/user_preferences.gd")

const MAIN_MENU_TITLE := "NATIONS AT PLAY"
const PROJECT_REPOSITORY := "https://github.com/krisstoof/nations-at-play"

var _audio := preload("res://scripts/audio/game_audio.gd").new()
var _globe := preload("res://scripts/ui/menu_globe.gd").new()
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
var _preferences := UserPreferencesScript.new()
var _saved_settings: Dictionary = {}
var _applied_settings: Dictionary = {}
var _edited_settings: Dictionary = {}
var _shortcut_capture_action := ""
var _display_preview_active := false
var _display_preview_remaining := 0
var _display_preview_mode := "windowed"
var _display_preview_resolution := UserPreferencesScript.DEFAULT_RESOLUTION
var _display_preview_previous_settings: Dictionary = {}
var _settings_leave_after_preview := false
var _settings_leave_action := ""

var _overlay: Control
var _page_center: CenterContainer
var _settings_tabs: TabContainer
var _settings_status: Label
var _settings_window_mode: OptionButton
var _settings_resolution: OptionButton
var _settings_shortcut_buttons: Dictionary = {}
var _settings_auto_pause_buttons: Dictionary = {}
var _settings_map_buttons: Dictionary = {}
var _settings_apply_button: Button
var _settings_cancel_button: Button
var _settings_restore_button: Button
var _display_preview_timer: Timer
var _display_preview_revert_button: Button
var _save_repository := SaveRepository.new()
var _continue_button: Button
var _exit_confirmation: ConfirmationDialog
var _discard_button: Button
var _load_confirmation: ConfirmationDialog
var _delete_confirmation: ConfirmationDialog
var _pending_delete_save_id := ""
var _save_before_load_button: Button
var _settings_leave_confirmation: ConfirmationDialog


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	_preferences.load_from_disk()
	_reset_settings_state_from_preferences()
	_preferences.apply_shortcuts(_applied_settings)
	add_child(_audio)
	_audio.configure(_applied_settings.audio)
	_audio.set_campaign(false)
	_apply_graphics_preferences(_applied_settings.graphics, true)
	_build_overlay()
	_build_confirmations()
	_build_display_preview_timer()
	_apply_menu_scale()
	_show_main_page()


func _build_overlay() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "MenuCanvas"
	canvas.layer = 10
	add_child(canvas)
	_globe.name = "MenuBackground"
	canvas.add_child(_globe)
	_overlay = Control.new()
	_overlay.name = "MenuOverlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	canvas.add_child(_overlay)
	_overlay.visibility_changed.connect(func(): _globe.visible = _overlay.visible)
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
	_overlay.resized.connect(_apply_menu_scale)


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

	_settings_leave_confirmation = ConfirmationDialog.new()
	_settings_leave_confirmation.title = "Niezastosowane ustawienia"
	_settings_leave_confirmation.dialog_text = "Masz zmiany ustawień, które nie zostały zastosowane."
	_settings_leave_confirmation.get_ok_button().text = "Zastosuj i wyjdź"
	_settings_leave_confirmation.get_cancel_button().text = "Zostań"
	_settings_leave_confirmation.add_button("Odrzuć zmiany", true, "discard")
	_settings_leave_confirmation.confirmed.connect(_apply_settings_before_leaving)
	_settings_leave_confirmation.custom_action.connect(_discard_settings_before_leaving)
	_settings_leave_confirmation.canceled.connect(_cancel_settings_leave)
	add_child(_settings_leave_confirmation)


func _reset_settings_state_from_preferences() -> void:
	_saved_settings = _preferences.get_settings()
	_applied_settings = _saved_settings.duplicate(true)
	_edited_settings = _saved_settings.duplicate(true)
	_display_preview_previous_settings.clear()
	_display_preview_active = false
	_settings_leave_after_preview = false
	_settings_leave_action = ""


func _settings_are_dirty() -> bool:
	return _edited_settings != _saved_settings or _applied_settings != _saved_settings


func _update_settings_action_buttons() -> void:
	if _settings_apply_button != null and is_instance_valid(_settings_apply_button):
		_settings_apply_button.disabled = not _display_preview_active and not _settings_are_dirty()
	if _settings_restore_button != null and is_instance_valid(_settings_restore_button):
		_settings_restore_button.disabled = _display_preview_active


func _show_page(title: String, subtitle: String, width: float = 680.0) -> VBoxContainer:
	for child in _page_center.get_children():
		child.queue_free()
	_page_center.anchor_right = 0.62 if _current_page == "main" else 1.0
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
		"Decyzje regionalne. Skutki w skali państwa.", 540.0)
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
	var cue := &"cancel" if node_name in ["BackButton", "MainMenuButton"] else &"select"
	if node_name in ["NewGameButton", "ContinueButton", "ResumeButton"]:
		cue = &"confirm"
	button.pressed.connect(_audio.play_effect.bind(cue))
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
	_audio.set_campaign(true)
	_main.set_shell_menu_open(false, false)
	_current_page = "game"
	_overlay.hide()
	_main.show_decision_guide_introduction()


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
	_audio.set_campaign(true)
	_main.set_shell_menu_open(false)
	_current_page = "game"
	_overlay.hide()


func _ensure_main_ready() -> bool:
	if _main != null and is_instance_valid(_main):
		if _main.is_campaign_ready():
			_apply_preferences_to_main()
			return true
		if _main_initialization_result is bool:
			if _main_initialization_result:
				_apply_preferences_to_main()
			return _main_initialization_result
		var pending_main = _main
		var initialized: bool = await pending_main.campaign_initialization_finished
		var ready: bool = initialized and is_instance_valid(pending_main) and pending_main.is_campaign_ready()
		if ready:
			_apply_preferences_to_main()
		return ready
	_main_initialization_result = null
	_main = MainScene.instantiate()
	_main.name = "CampaignMain"
	_main.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_main.game_menu_requested.connect(_open_pause_menu)
	_main.sound_requested.connect(_on_campaign_sound)
	_main.save_menu_visibility_changed.connect(_on_save_menu_visibility_changed)
	_main.user_preference_changed.connect(_on_main_user_preference_changed)
	_main.campaign_initialization_finished.connect(_on_main_initialization_finished)
	add_child(_main)
	var initialized: bool = await _main.campaign_initialization_finished
	if not initialized or not _main.is_campaign_ready():
		_discard_main()
		return false
	_apply_preferences_to_main()
	return true


func _on_campaign_sound(cue: StringName) -> void:
	if _campaign_active and _current_page == "game":
		_audio.play_effect(cue)


func _on_main_initialization_finished(success: bool) -> void:
	_main_initialization_result = success


func _on_main_user_preference_changed(section: String, key: String, value: Variant) -> void:
	var error := ERR_INVALID_PARAMETER
	if section == "map" and value is bool:
		error = _preferences.set_map_value(key, value)
	if error != OK:
		_set_settings_status("Nie udało się zapisać ustawienia mapy.", true)
	else:
		_reset_settings_state_from_preferences()


func _discard_main() -> void:
	if _main != null and is_instance_valid(_main):
		_main.queue_free()
	_main = null
	_campaign_active = false
	_audio.set_campaign(false)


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
	if _saved_settings.is_empty():
		_reset_settings_state_from_preferences()
	_current_page = "settings"
	_overlay.show()
	_render_settings_page()


func _render_settings_page(notice: String = "") -> void:
	_settings_status = null
	_settings_shortcut_buttons.clear()
	_settings_auto_pause_buttons.clear()
	_settings_map_buttons.clear()
	var column := _show_page("USTAWIENIA",
		"Ustawienia zmieniają się dopiero po ich zastosowaniu. Zapis ekranu wymaga potwierdzenia.", 840.0)
	var settings: Dictionary = _edited_settings
	var graphics: Dictionary = settings.graphics
	var applied_graphics: Dictionary = _applied_settings.graphics
	var ui_scale := clampf(float(applied_graphics.get("ui_scale", 1.0)), 0.8, 1.2)
	_settings_tabs = TabContainer.new()
	_settings_tabs.name = "SettingsTabs"
	_settings_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_tabs.custom_minimum_size.y = minf(540.0,
		maxf(180.0, get_viewport_rect().size.y * 0.48 / ui_scale))
	column.add_child(_settings_tabs)
	var screen_content := _add_settings_tab("Ekran")
	var map_content := _add_settings_tab("Mapa")
	var shortcut_content := _add_settings_tab("Sterowanie")
	var pause_content := _add_settings_tab("Pauzy")
	var audio_section := _add_settings_section(_add_settings_tab("Dźwięk"), "GŁOŚNOŚĆ",
		"Ustaw 0%, aby wyciszyć wybrany kanał. Zmiany usłyszysz po zastosowaniu.")
	_add_volume_slider(audio_section, "Muzyka", "music")
	_add_volume_slider(audio_section, "Efekty dźwiękowe", "effects")
	_add_note(screen_content, "Po zastosowaniu tryb ekranu będzie można zachować przez 15 s. Bez potwierdzenia wróci poprzedni widok.")
	_add_note(screen_content, "W oknie rozdzielczość określa rozmiar okna. Bez ramek i pełny ekran dopasowują się do monitora, a wybrana rozdzielczość określa bazowy rozmiar treści.")
	var display_section := _add_settings_section(screen_content, "EKRAN I GRAFIKA",
		"Renderer GL Compatibility udostępnia liniowe lub pikselowe filtrowanie tekstur. Wygładzanie MSAA 2D nie jest dostępne w tym rendererze.")
	_settings_window_mode = OptionButton.new()
	for mode in UserPreferencesScript.WINDOW_MODES:
		_settings_window_mode.add_item(_window_mode_label(mode))
		_settings_window_mode.set_item_metadata(_settings_window_mode.item_count - 1, mode)
	_select_option_metadata(_settings_window_mode, graphics.window_mode)
	_settings_window_mode.item_selected.connect(_on_settings_window_mode_selected)
	_settings_window_mode.disabled = _display_preview_active
	_add_settings_row(display_section, "Tryb okna", _settings_window_mode)

	_settings_resolution = OptionButton.new()
	var current_resolution: Vector2i = graphics.resolution
	for resolution in _available_resolutions(current_resolution):
		_settings_resolution.add_item(_resolution_label(resolution))
		_settings_resolution.set_item_metadata(_settings_resolution.item_count - 1, resolution)
	_select_option_metadata(_settings_resolution, current_resolution)
	_settings_resolution.item_selected.connect(_on_settings_resolution_selected)
	_add_settings_row(display_section, "Rozdzielczość", _settings_resolution)
	_settings_resolution.disabled = _display_preview_active

	_add_boolean_settings_row(display_section, "VSync", bool(graphics.vsync),
		func(enabled: bool): _set_graphics_preference("vsync", enabled), "VSyncToggle")

	var fps_option := OptionButton.new()
	for limit in UserPreferencesScript.FPS_LIMITS:
		fps_option.add_item("Bez limitu" if limit == 0 else "%d FPS" % limit)
		fps_option.set_item_metadata(fps_option.item_count - 1, limit)
	_select_option_metadata(fps_option, int(graphics.fps_limit))
	fps_option.item_selected.connect(func(index: int):
		_set_graphics_preference("fps_limit", int(fps_option.get_item_metadata(index))))
	_add_settings_row(display_section, "Limit klatek", fps_option)

	var scale_option := OptionButton.new()
	for scale_value in UserPreferencesScript.UI_SCALE_VALUES:
		scale_option.add_item("%d%%" % roundi(float(scale_value) * 100.0))
		scale_option.set_item_metadata(scale_option.item_count - 1, scale_value)
	_select_option_metadata(scale_option, float(graphics.ui_scale))
	scale_option.item_selected.connect(func(index: int):
		_set_graphics_preference("ui_scale", float(scale_option.get_item_metadata(index))))
	_add_settings_row(display_section, "Skala interfejsu", scale_option)

	var filter_option := OptionButton.new()
	for filter_value in UserPreferencesScript.TEXTURE_FILTERS:
		filter_option.add_item("Liniowe" if filter_value == "linear" else "Najbliższy piksel")
		filter_option.set_item_metadata(filter_option.item_count - 1, filter_value)
	_select_option_metadata(filter_option, str(graphics.texture_filter))
	filter_option.item_selected.connect(func(index: int):
		_set_graphics_preference("texture_filter", str(filter_option.get_item_metadata(index))))
	_add_settings_row(display_section, "Filtrowanie tekstur", filter_option)

	_add_boolean_settings_row(display_section, "Animowane tło menu", graphics.animate_menu,
		func(enabled: bool): _set_graphics_preference("animate_menu", enabled), "AnimateMenu")

	var map_settings: Dictionary = settings.map
	var map_section := _add_settings_section(map_content, "MAPA", "Ustawienia zmieniają wyłącznie warstwy prezentacji mapy.")
	_add_boolean_settings_row(map_section, "Etykiety geograficzne", bool(map_settings.labels),
		func(enabled: bool): _set_map_preference("labels", enabled), "MapLabelsToggle")
	_add_boolean_settings_row(map_section, "Cieniowanie terenu", bool(map_settings.terrain_relief),
		func(enabled: bool): _set_map_preference("terrain_relief", enabled), "TerrainReliefToggle")
	_add_boolean_settings_row(map_section, "Wskaźniki zmian i efekty mapy", bool(map_settings.effects),
		func(enabled: bool): _set_map_preference("effects", enabled), "MapEffectsToggle")
	_add_boolean_settings_row(map_section, "Animuj efekty", bool(map_settings.animate_effects),
		func(enabled: bool): _set_map_preference("animate_effects", enabled), "MapAnimationToggle")

	var shortcut_section := _add_settings_section(shortcut_content, "STEROWANIE",
		"Wybierz działanie i naciśnij wolny klawisz. Konflikt anuluje przypisanie; Escape anuluje przechwytywanie.")
	for definition in UserPreferencesScript.SHORTCUT_DEFINITIONS:
		var button := Button.new()
		button.name = "Shortcut_" + str(definition.id)
		button.custom_minimum_size.y = 38.0
		button.pressed.connect(_begin_shortcut_capture.bind(str(definition.id)))
		_settings_shortcut_buttons[str(definition.id)] = button
		_add_settings_row(shortcut_section, str(definition.label), button)
	_refresh_shortcut_buttons()
	var reset_shortcuts := Button.new()
	reset_shortcuts.name = "RestoreDefaultShortcutsButton"
	reset_shortcuts.text = "Przywróć domyślne skróty"
	reset_shortcuts.custom_minimum_size.y = 38.0
	reset_shortcuts.pressed.connect(_restore_default_shortcuts)
	shortcut_section.add_child(reset_shortcuts)

	var pause_section := _add_settings_section(pause_content, "AUTOMATYCZNE PAUZY",
		"Dostępne zdarzenia są obsługiwane przez bieżącą symulację.")
	var auto_pause: Dictionary = settings.auto_pause
	for definition in UserPreferencesScript.AUTO_PAUSE_DEFINITIONS:
		var action_id: String = definition.id
		var toggle := _add_boolean_settings_row(pause_section, str(definition.label),
			bool(auto_pause.get(action_id, definition.default)),
			func(enabled: bool): _set_auto_pause_preference(action_id, enabled),
			"AutoPause_" + action_id)
		_settings_auto_pause_buttons[action_id] = toggle

	if _display_preview_active:
		_settings_tabs.current_tab = 0
		_set_settings_tab_controls_disabled(_settings_tabs, true)
		_settings_status = _add_note(column,
			"Zachowaj nowy widok w ciągu %d s. Po upływie czasu poprzedni tryb ekranu i rozdzielczość wrócą." % _display_preview_remaining,
			true)
	else:
		var status_text := notice if not notice.is_empty() else _preferences.load_warning
		if status_text.is_empty() and _settings_are_dirty():
			status_text = "Masz niezastosowane zmiany."
		_settings_status = _add_note(column, status_text, not _preferences.load_warning.is_empty())

	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 8)
	column.add_child(action_row)
	_settings_cancel_button = Button.new()
	_settings_cancel_button.name = "CancelSettingsButton"
	_settings_cancel_button.text = "Anuluj"
	_settings_cancel_button.custom_minimum_size.y = 42.0
	_settings_cancel_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_cancel_button.pressed.connect(_cancel_settings_and_leave)
	action_row.add_child(_settings_cancel_button)
	_settings_restore_button = Button.new()
	_settings_restore_button.name = "RestoreSettingsButton"
	_settings_restore_button.text = "Przywróć domyślne"
	_settings_restore_button.custom_minimum_size.y = 42.0
	_settings_restore_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_restore_button.disabled = _display_preview_active
	_settings_restore_button.pressed.connect(_restore_default_settings_draft)
	action_row.add_child(_settings_restore_button)
	if _display_preview_active:
		_display_preview_revert_button = Button.new()
		_display_preview_revert_button.name = "RevertDisplayButton"
		_display_preview_revert_button.text = "Cofnij teraz"
		_display_preview_revert_button.custom_minimum_size.y = 42.0
		_display_preview_revert_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_display_preview_revert_button.pressed.connect(_rollback_display_preview.bind("Przywrócono poprzedni tryb ekranu."))
		action_row.add_child(_display_preview_revert_button)
	_settings_apply_button = Button.new()
	_settings_apply_button.name = "ApplySettingsButton"
	_settings_apply_button.text = "Zachowaj" if _display_preview_active else "Zastosuj"
	_settings_apply_button.custom_minimum_size.y = 42.0
	_settings_apply_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _display_preview_active:
		_settings_apply_button.pressed.connect(_confirm_display_preview)
	else:
		_settings_apply_button.pressed.connect(_apply_edited_settings)
	action_row.add_child(_settings_apply_button)
	_update_settings_action_buttons()
	_add_menu_button(column, "Wróć", Callable(self, "_back_from_information_page"), false, "BackButton")


func _set_settings_tab_controls_disabled(parent: Node, disabled: bool) -> void:
	for child in parent.get_children():
		if child is BaseButton:
			(child as BaseButton).disabled = disabled
		_set_settings_tab_controls_disabled(child, disabled)


func _add_settings_tab(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_settings_tabs.add_child(scroll)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	return content


func _add_settings_section(parent: VBoxContainer, title: String, description: String) -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 6)
	parent.add_child(section)
	var heading := Label.new()
	heading.text = title
	heading.add_theme_font_size_override("font_size", 18)
	heading.add_theme_color_override("font_color", Color("#e1bd79"))
	section.add_child(heading)
	if not description.is_empty():
		_add_note(section, description)
	return section


func _add_settings_row(parent: VBoxContainer, title: String, control: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var label := Label.new()
	label.text = title
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	control.custom_minimum_size.x = 230.0
	control.size_flags_horizontal = Control.SIZE_SHRINK_END
	row.add_child(control)
	parent.add_child(row)


func _add_volume_slider(parent: VBoxContainer, title: String, key: String) -> void:
	var row := HBoxContainer.new()
	var slider := HSlider.new()
	slider.name = "Volume_" + key
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.max_value = 100
	slider.step = 1
	slider.value = _edited_settings.audio[key]
	slider.editable = not _display_preview_active
	var label := Label.new()
	label.custom_minimum_size.x = 56
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.text = "%d%%" % slider.value
	slider.value_changed.connect(func(value: float):
		_edited_settings.audio[key] = int(value)
		label.text = "%d%%" % value
		_update_settings_action_buttons()
		_set_settings_status("Masz niezastosowane zmiany."))
	row.add_child(slider)
	row.add_child(label)
	_add_settings_row(parent, title, row)


func _add_boolean_settings_row(parent: VBoxContainer, title: String, value: bool,
		changed: Callable, node_name: String = "") -> CheckButton:
	var toggle := CheckButton.new()
	toggle.name = node_name
	toggle.button_pressed = value
	toggle.text = "Włączone"
	toggle.toggled.connect(changed)
	_add_settings_row(parent, title, toggle)
	return toggle


func _window_mode_label(mode: String) -> String:
	match mode:
		"borderless": return "Bezramkowy"
		"fullscreen": return "Pełny ekran"
	return "Okno"


func _resolution_label(resolution: Vector2i) -> String:
	return "%d × %d" % [resolution.x, resolution.y]


func _available_resolutions(selected: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var screen := DisplayServer.window_get_current_screen()
	var screen_size := DisplayServer.screen_get_size(screen)
	var presets: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1366, 768),
		Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)]
	for resolution in presets:
		if resolution.x <= screen_size.x and resolution.y <= screen_size.y:
			result.append(resolution)
	if screen_size.x >= 640 and screen_size.y >= 480 and not result.has(screen_size):
		result.append(screen_size)
	var window_size := DisplayServer.window_get_size()
	if result.is_empty() and window_size.x >= 640 and window_size.y >= 480:
		result.append(window_size)
	if selected.x >= 640 and selected.y >= 480 and not result.has(selected):
		result.append(selected)
	if result.is_empty():
		result.append(UserPreferencesScript.DEFAULT_RESOLUTION)
	result.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x * a.y < b.x * b.y)
	return result


func _select_option_metadata(option: OptionButton, value: Variant) -> void:
	for index in range(option.item_count):
		if option.get_item_metadata(index) == value:
			option.select(index)
			return


func _on_settings_window_mode_selected(index: int) -> void:
	if _display_preview_active:
		_select_option_metadata(_settings_window_mode, _display_preview_mode)
		_settings_window_mode.disabled = true
		return
	_display_preview_mode = str(_settings_window_mode.get_item_metadata(index))
	_edited_settings.graphics.window_mode = _display_preview_mode
	_settings_resolution.disabled = false
	_update_settings_action_buttons()
	_set_settings_status("Masz niezastosowane zmiany.")


func _on_settings_resolution_selected(index: int) -> void:
	if _display_preview_active:
		_select_option_metadata(_settings_resolution, _display_preview_resolution)
		return
	var value: Variant = _settings_resolution.get_item_metadata(index)
	if value is Vector2i and _preferences.is_valid_graphics_value("resolution", value):
		_display_preview_resolution = value
		_edited_settings.graphics.resolution = value
		_update_settings_action_buttons()
		_set_settings_status("Masz niezastosowane zmiany.")


func _set_graphics_preference(key: String, value: Variant) -> void:
	if not _preferences.is_valid_graphics_value(key, value):
		_set_settings_status("Nieprawidłowa wartość ustawienia grafiki.", true)
		return
	_edited_settings.graphics[key] = value
	_update_settings_action_buttons()
	_set_settings_status("Masz niezastosowane zmiany.")


func _set_map_preference(key: String, enabled: bool) -> void:
	if not _edited_settings.map.has(key):
		_set_settings_status("Nieznane ustawienie mapy.", true)
		return
	_edited_settings.map[key] = enabled
	_update_settings_action_buttons()
	_set_settings_status("Masz niezastosowane zmiany.")


func _set_auto_pause_preference(key: String, enabled: bool) -> void:
	if not _edited_settings.auto_pause.has(key):
		_set_settings_status("Nieznane ustawienie pauzy.", true)
		return
	_edited_settings.auto_pause[key] = enabled
	_update_settings_action_buttons()
	_set_settings_status("Masz niezastosowane zmiany.")


func _set_settings_status(message: String, is_error: bool = false) -> void:
	if _settings_status == null or not is_instance_valid(_settings_status):
		return
	_settings_status.text = message
	_settings_status.add_theme_color_override("font_color", Color("#e39a8b") if is_error else Color("#aab8ca"))


func _refresh_shortcut_buttons() -> void:
	var settings: Dictionary = _edited_settings
	for definition in UserPreferencesScript.SHORTCUT_DEFINITIONS:
		var action_id: String = definition.id
		var button: Button = _settings_shortcut_buttons.get(action_id)
		if button == null:
			continue
		button.text = "Naciśnij klawisz…" if _shortcut_capture_action == action_id \
			else UserPreferencesScript.shortcut_label(action_id, int(settings.shortcuts.get(action_id, definition.default)))


func _begin_shortcut_capture(action_id: String) -> void:
	_shortcut_capture_action = action_id
	_refresh_shortcut_buttons()
	_set_settings_status("Naciśnij nowy klawisz. Escape anuluje zmianę.")


func _restore_default_shortcuts() -> void:
	_edited_settings.shortcuts = UserPreferencesScript.default_shortcuts()
	_shortcut_capture_action = ""
	_refresh_shortcut_buttons()
	_update_settings_action_buttons()
	_set_settings_status("Przywrócono domyślne skróty. Zastosuj zmiany, aby ich użyć.")


func _restore_default_settings_draft() -> void:
	if _display_preview_active:
		return
	_edited_settings = UserPreferencesScript.default_settings()
	_shortcut_capture_action = ""
	_refresh_shortcut_buttons()
	_update_settings_action_buttons()
	_render_settings_page("Przywrócono domyślne wartości w edytowanych ustawieniach. Zastosuj, aby je zapisać.")


func _apply_edited_settings() -> void:
	if _display_preview_active or not _settings_are_dirty():
		return
	var candidate := _edited_settings.duplicate(true)
	var current_graphics: Dictionary = _applied_settings.graphics
	var next_graphics: Dictionary = candidate.graphics
	var display_changed: bool = current_graphics.window_mode != next_graphics.window_mode \
		or current_graphics.resolution != next_graphics.resolution
	if display_changed:
		_start_display_preview(candidate)
		return
	_commit_settings(candidate)


func _commit_settings(candidate: Dictionary) -> void:
	var previous_settings := _applied_settings.duplicate(true)
	_applied_settings = candidate.duplicate(true)
	_preferences.apply_shortcuts(_applied_settings)
	_apply_graphics_preferences(_applied_settings.graphics, false)
	_apply_preferences_to_main(_applied_settings)
	var error := _preferences.persist_settings(_applied_settings)
	if error != OK:
		_applied_settings = previous_settings
		_preferences.apply_shortcuts(_applied_settings)
		_apply_graphics_preferences(_applied_settings.graphics, false)
		_apply_preferences_to_main(_applied_settings)
		_set_settings_status("Nie udało się zapisać ustawień. Zmiany pozostają edytowane.", true)
		return
	_saved_settings = _preferences.get_settings()
	_applied_settings = _saved_settings.duplicate(true)
	_edited_settings = _saved_settings.duplicate(true)
	var leave_action := _settings_leave_action
	_settings_leave_action = ""
	if not leave_action.is_empty():
		_finish_settings_leave(leave_action)
	else:
		_render_settings_page("Ustawienia zastosowano i zapisano.")


func _cancel_settings_and_leave() -> void:
	if _display_preview_active:
		_rollback_display_preview("Przywrócono zapisane ustawienia.")
	_restore_saved_settings()
	_finish_settings_leave("back")


func _restore_saved_settings() -> void:
	_applied_settings = _saved_settings.duplicate(true)
	_edited_settings = _saved_settings.duplicate(true)
	_shortcut_capture_action = ""
	_settings_leave_after_preview = false
	_settings_leave_action = ""
	_preferences.apply_shortcuts(_applied_settings)
	_apply_graphics_preferences(_applied_settings.graphics, true)
	_apply_preferences_to_main(_applied_settings)


func _request_settings_leave(action: String) -> void:
	if _display_preview_active:
		_rollback_display_preview("Przywrócono poprzedni widok ekranu.")
	if not _settings_are_dirty():
		_finish_settings_leave(action)
		return
	_settings_leave_action = action
	_settings_leave_confirmation.title = "Zamknąć grę?" if action == "quit" else "Opuścić ustawienia?"
	_settings_leave_confirmation.dialog_text = "Masz niezapisane zmiany ustawień. Możesz je zastosować, odrzucić albo wrócić do edycji."
	_settings_leave_confirmation.get_ok_button().text = "Zastosuj i wyjdź"
	_settings_leave_confirmation.get_cancel_button().text = "Zostań"
	_settings_leave_confirmation.popup_centered()
	_settings_leave_confirmation.get_ok_button().grab_focus()


func _apply_settings_before_leaving() -> void:
	_apply_edited_settings()
	if _display_preview_active:
		_settings_leave_after_preview = true


func _discard_settings_before_leaving(action: StringName) -> void:
	if action != &"discard":
		return
	var leave_action := _settings_leave_action
	_restore_saved_settings()
	_finish_settings_leave(leave_action)


func _cancel_settings_leave() -> void:
	_settings_leave_action = ""


func _finish_settings_leave(action: String) -> void:
	_settings_leave_action = ""
	if action == "quit":
		_request_quit()
		return
	if _campaign_active:
		_show_pause_page()
	else:
		_show_main_page()


func _begin_display_preview(window_mode: String, resolution: Vector2i,
		reset_after_confirmation: bool = false) -> void:
	if _display_preview_active or window_mode not in UserPreferencesScript.WINDOW_MODES \
			or resolution.x < 640 or resolution.y < 480:
		return
	var candidate: Dictionary = UserPreferencesScript.default_settings() if reset_after_confirmation \
		else _edited_settings.duplicate(true)
	candidate.graphics.window_mode = window_mode
	candidate.graphics.resolution = resolution
	_edited_settings = candidate.duplicate(true)
	_start_display_preview(candidate)


func _start_display_preview(candidate: Dictionary) -> void:
	_display_preview_previous_settings = _applied_settings.duplicate(true)
	_display_preview_active = true
	_display_preview_mode = str(candidate.graphics.window_mode)
	_display_preview_resolution = candidate.graphics.resolution
	_display_preview_remaining = 15
	_applied_settings = candidate.duplicate(true)
	_preferences.apply_shortcuts(_applied_settings)
	_apply_graphics_preferences(_applied_settings.graphics, true)
	_apply_preferences_to_main(_applied_settings)
	_display_preview_timer.start()
	_render_settings_page()
	_set_settings_status("Potwierdź tryb ekranu w ciągu 15 s. W przeciwnym razie wróci poprzedni widok.", true)


func _confirm_display_preview() -> void:
	if not _display_preview_active:
		return
	var error := _preferences.persist_settings(_applied_settings)
	if error != OK:
		_rollback_display_preview("Nie udało się zapisać ustawień. Przywrócono poprzedni widok.")
		return
	_display_preview_timer.stop()
	_display_preview_active = false
	_saved_settings = _preferences.get_settings()
	_applied_settings = _saved_settings.duplicate(true)
	_edited_settings = _saved_settings.duplicate(true)
	_display_preview_previous_settings.clear()
	_preferences.apply_shortcuts(_applied_settings)
	_apply_graphics_preferences(_applied_settings.graphics, false)
	_apply_preferences_to_main(_applied_settings)
	var leave_action := _settings_leave_action if _settings_leave_after_preview else ""
	_settings_leave_after_preview = false
	_settings_leave_action = ""
	if not leave_action.is_empty():
		_finish_settings_leave(leave_action)
	else:
		_render_settings_page("Ustawienia zastosowano i zapisano.")


func _rollback_display_preview(notice: String) -> void:
	if not _display_preview_active:
		return
	_display_preview_timer.stop()
	_display_preview_active = false
	_applied_settings = _display_preview_previous_settings.duplicate(true)
	_display_preview_previous_settings.clear()
	_settings_leave_after_preview = false
	_settings_leave_action = ""
	_preferences.apply_shortcuts(_applied_settings)
	_apply_graphics_preferences(_applied_settings.graphics, true)
	_apply_preferences_to_main(_applied_settings)
	if _current_page == "settings":
		_render_settings_page(notice)


func _build_display_preview_timer() -> void:
	_display_preview_timer = Timer.new()
	_display_preview_timer.name = "DisplayPreviewTimer"
	_display_preview_timer.wait_time = 1.0
	_display_preview_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_display_preview_timer.timeout.connect(_on_display_preview_tick)
	add_child(_display_preview_timer)


func _on_display_preview_tick() -> void:
	if not _display_preview_active:
		_display_preview_timer.stop()
		return
	_display_preview_remaining -= 1
	if _display_preview_remaining <= 0:
		_rollback_display_preview("Czas potwierdzenia minął. Przywrócono poprzedni tryb ekranu.")
		return
	_set_settings_status("Potwierdź nowy widok w ciągu %d s." % _display_preview_remaining, true)


func _apply_graphics_preferences(graphics: Dictionary, apply_display: bool) -> void:
	_globe.animated = graphics.get("animate_menu", true)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(graphics.get("vsync", true)) \
		else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = int(graphics.get("fps_limit", 0))
	var viewport := get_viewport()
	if viewport != null:
		viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR \
			if str(graphics.get("texture_filter", "linear")) == "linear" \
			else Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	if apply_display:
		_apply_display_preferences(graphics)
	_apply_menu_scale()


func _apply_display_preferences(graphics: Dictionary) -> void:
	var resolution: Variant = graphics.get("resolution", UserPreferencesScript.DEFAULT_RESOLUTION)
	if resolution is Vector2i:
		_apply_display_window(str(graphics.get("window_mode", "windowed")), resolution)


func _apply_display_window(window_mode: String, resolution: Vector2i) -> void:
	var screen := DisplayServer.window_get_current_screen()
	if screen < 0 or screen >= DisplayServer.get_screen_count():
		screen = 0
	DisplayServer.window_set_current_screen(screen)
	var root_window := get_tree().root
	if root_window != null:
		root_window.content_scale_size = resolution
		root_window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT \
			if window_mode in ["borderless", "fullscreen"] \
			else Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	if window_mode == "fullscreen":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, window_mode == "borderless")
	var screen_position := DisplayServer.screen_get_position(screen)
	if window_mode == "borderless":
		DisplayServer.window_set_size(DisplayServer.screen_get_size(screen))
		DisplayServer.window_set_position(screen_position)
		return
	var usable_rect := DisplayServer.screen_get_usable_rect(screen)
	var size := Vector2i(mini(resolution.x, usable_rect.size.x), mini(resolution.y, usable_rect.size.y))
	DisplayServer.window_set_size(size)
	DisplayServer.window_set_position(usable_rect.position + (usable_rect.size - size) / 2)


func _apply_menu_scale() -> void:
	if _overlay == null or not is_instance_valid(_overlay):
		return
	var graphics: Dictionary = _applied_settings.get("graphics", _preferences.get_graphics())
	var factor := float(graphics.get("ui_scale", 1.0))
	_overlay.pivot_offset = _overlay.size * 0.5
	_overlay.scale = Vector2.ONE * factor


func _apply_preferences_to_main(settings: Dictionary = {}) -> void:
	var active_settings := settings
	if active_settings.is_empty():
		active_settings = _applied_settings if not _applied_settings.is_empty() else _preferences.get_settings()
	_audio.configure(active_settings.audio)
	if _main != null and is_instance_valid(_main) and _main.has_method("apply_user_preferences"):
		_main.apply_user_preferences(active_settings)


func open_credits_page() -> void:
	_current_page = "credits"
	_overlay.show()
	var column := _show_page("AUTORZY I ŹRÓDŁA",
		"Projekt i opracowanie danych są częścią Nations at Play.", 720.0)
	_add_note(column, "Granice Polski — GUGiK, Państwowy Rejestr Granic (PRG), stan na 01.01.2025. Dane zostały przekształcone i przygotowane do mapy gry.")
	_add_note(column, "Ludność województw — Główny Urząd Statystyczny, stan na 31.12.2024.")
	_add_note(column, "Nazwy i pozycje miast — GUGiK, Państwowy Rejestr Nazw Geograficznych (PRNG). Mapa państw korzysta również z danych Natural Earth.")
	_add_note(column, "Muzyka — Południk, Gabinet i Porozumienie. Wygenerowano w OpenAI Sound. Efekty zsyntetyzowano na potrzeby gry.")
	_add_note(column, "Silnik gry — Godot Engine, MIT. Warunki źródeł i oprogramowania są opisane w dokumentacji projektu.")
	_add_menu_button(column, "Otwórz informacje o danych", Callable(self, "_open_attributions"), false, "AttributionsButton")
	_add_menu_button(column, "Otwórz informacje o licencjach", Callable(self, "_open_software_notices"), false, "LicensesButton")
	_add_menu_button(column, "Wróć", Callable(self, "_back_from_information_page"), false, "BackButton")


func _open_attributions() -> void:
	OS.shell_open(PROJECT_REPOSITORY + "/blob/main/ATTRIBUTIONS.md")


func _open_software_notices() -> void:
	OS.shell_open(PROJECT_REPOSITORY + "/blob/main/THIRD_PARTY_NOTICES.md")


func _back_from_information_page() -> void:
	if _current_page == "settings":
		_request_settings_leave("back")
	elif _campaign_active:
		_show_pause_page()
	else:
		_show_main_page()


func _request_quit() -> void:
	if _current_page == "settings" and _settings_are_dirty():
		_request_settings_leave("quit")
		return
	if _main != null and _campaign_active and _main.has_unsaved_changes():
		if _current_page != "pause":
			_open_pause_menu()
		_show_unsaved_confirmation("quit")
		return
	_quit_after_audio_stops()


func _quit_after_audio_stops() -> void:
	if _audio.playback_enabled:
		_audio.stop_all()
		# Let the mixer release its playback buffers before closing the engine.
		await get_tree().create_timer(0.15, true, false, true).timeout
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
	if _pending_unsaved_action.is_empty() or _main == null or not _campaign_active:
		return
	var action := _pending_unsaved_action
	_pending_unsaved_action = ""
	var result: Dictionary = _main.save_campaign_for_exit()
	if not result.get("success", false):
		var error_code := str(result.get("error", "UNKNOWN"))
		push_warning("Campaign exit save failed (%s): %s" % [action, error_code])
		var retry_hint := "Spróbuj zapisać ponownie."
		if error_code == "FILE_WRITE_FAILED":
			retry_hint = "Sprawdź wolne miejsce i dostęp do katalogu zapisów, a potem ponów próbę."
		_show_pause_page("Nie udało się zapisać kampanii (%s). Zmiany nadal są w grze. %s" %
			[error_code, retry_hint])
		return
	_finish_unsaved_action(action)


func _on_unsaved_custom_action(action: StringName) -> void:
	if action != &"discard" or _pending_unsaved_action.is_empty():
		return
	var pending_action := _pending_unsaved_action
	_pending_unsaved_action = ""
	_exit_confirmation.hide()
	_finish_unsaved_action(pending_action)


func _finish_unsaved_action(action: String) -> void:
	if action == "main_menu":
		_finish_return_to_main_menu()
	elif action == "quit":
		_quit_after_audio_stops()


func _on_unsaved_canceled() -> void:
	_pending_unsaved_action = ""


func _input(event: InputEvent) -> void:
	if not _shortcut_capture_action.is_empty():
		if event is InputEventKey and event.pressed and not event.echo:
			var key := event as InputEventKey
			if key.keycode == KEY_ESCAPE:
				_shortcut_capture_action = ""
				_refresh_shortcut_buttons()
				_set_settings_status("Zmiana skrótu anulowana.")
			else:
				var keycode := key.physical_keycode if key.physical_keycode > 0 else key.keycode
				var result: Dictionary = _preferences.validate_shortcut_value(
					_shortcut_capture_action, keycode, _edited_settings)
				var action_id := _shortcut_capture_action
				_shortcut_capture_action = ""
				if result.get("success", false):
					_edited_settings.shortcuts[action_id] = keycode
					_refresh_shortcut_buttons()
					_update_settings_action_buttons()
					_set_settings_status("Skrót zmieniono. Zastosuj, aby go użyć.")
				else:
					_refresh_shortcut_buttons()
					if result.get("error") == "KEY_CONFLICT":
						_set_settings_status("Konflikt z działaniem „%s”. Wybierz inny klawisz." % result.conflict_label, true)
					else:
						_set_settings_status("Tego klawisza nie można przypisać.", true)
			get_viewport().set_input_as_handled()
		return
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
	if _settings_leave_confirmation.visible:
		_settings_leave_confirmation.hide()
		_cancel_settings_leave()
		get_viewport().set_input_as_handled()
		return
	if _current_page in ["settings", "credits"]:
		if _display_preview_active:
			_rollback_display_preview("Przywrócono poprzedni tryb ekranu.")
			get_viewport().set_input_as_handled()
			return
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
