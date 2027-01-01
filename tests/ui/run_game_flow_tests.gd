extends SceneTree

const GameFlowScene = preload("res://scenes/game_flow.tscn")
const Fixture = preload("res://tests/map/map_fixture.gd")
const UserPreferencesScript = preload("res://scripts/settings/user_preferences.gd")
const MapModeControllerScript = preload("res://scripts/map/modes/map_mode_controller.gd")
const SCREENSHOT_DIR := "res://artifacts/pr-87-settings"

var _checks := 0
var _errors := 0
var _empty_save_directory := ""
var _test_directory := ""
var _settings_config_path := ""


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_errors += 1
		printerr("FAIL: ", message)


func _settle(frame_count: int = 4) -> void:
	for _frame in frame_count:
		await process_frame


func _capture_screen(file_name: String, size: Vector2i = Vector2i(1600, 900)) -> void:
	if not OS.get_cmdline_user_args().has("--capture") or DisplayServer.get_name() == "headless":
		return
	var previous_size := root.size
	root.size = size
	await _settle(2)
	var output_directory := ProjectSettings.globalize_path(SCREENSHOT_DIR)
	var output_path := output_directory.path_join(file_name)
	var dir_error := DirAccess.make_dir_recursive_absolute(output_directory)
	var image := root.get_texture().get_image()
	_check(dir_error == OK and not image.is_empty() and image.save_png(output_path) == OK,
		"capture UI screenshot " + file_name)
	root.size = previous_size
	await _settle(2)


func _push_embedder_click(viewport: Viewport, point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		viewport.push_input(event, false)


func _push_embedder_wheel(viewport: Viewport, point: Vector2,
		button_index: MouseButton) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	viewport.push_input(motion, false)
	await _settle(2)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button_index
		event.pressed = pressed
		event.factor = 1.0
		event.position = point
		event.global_position = point
		viewport.push_input(event, false)
		await _settle(2)


func _find_readable_map_label(main, viewport_rect: Rect2, top_bar_rect: Rect2) -> String:
	for label_id in main.map_label_layer.get_visible_label_ids():
		var label: Label = main.map_label_layer._labels[label_id]
		if label.text.strip_edges().is_empty() or label.get_theme_font_size("font_size") < 12:
			continue
		var label_rect: Rect2 = main.map_label_layer.get_label_rect(label_id)
		if not viewport_rect.encloses(label_rect) or top_bar_rect.intersects(label_rect):
			continue
		var overlaps_map_overlay := false
		for exclusion in main.map_label_layer._active_exclusions:
			if exclusion.intersects(label_rect):
				overlaps_map_overlay = true
				break
		if not overlaps_map_overlay:
			return label_id
	return ""


func _rendered_label_has_text_pixels(image: Image, label_rect: Rect2,
		rendered_label_rect: Rect2, occlusions: Array[Rect2]) -> bool:
	if image.is_empty():
		return false
	var label_scan_rect := Rect2(label_rect.position - Vector2(32.0, 192.0),
		label_rect.size + Vector2(64.0, 384.0))
	var rendered_scan_rect := Rect2(rendered_label_rect.position - Vector2(32.0, 192.0),
		rendered_label_rect.size + Vector2(64.0, 384.0))
	var scan_rect := label_scan_rect.merge(rendered_scan_rect).intersection(
		Rect2(Vector2.ZERO, Vector2(image.get_size())))
	if not scan_rect.has_area():
		return false
	var text_pixel_count := 0
	for y in range(floori(scan_rect.position.y), ceili(scan_rect.end.y)):
		for x in range(floori(scan_rect.position.x), ceili(scan_rect.end.x)):
			var pixel_position := Vector2(x + 0.5, y + 0.5)
			var occluded := false
			for exclusion in occlusions:
				if exclusion.has_point(pixel_position):
					occluded = true
					break
			if occluded:
				continue
			var pixel := image.get_pixel(x, y)
			if pixel.r >= 0.72 and pixel.g >= 0.72 and pixel.b >= 0.72:
				text_pixel_count += 1
	return text_pixel_count >= 4


func _run() -> void:
	var flow = GameFlowScene.instantiate()
	flow._audio.playback_enabled = true
	_empty_save_directory = "res://.godot/game-flow-empty-%d" % Time.get_ticks_usec()
	flow._save_repository.directory = _empty_save_directory
	root.add_child(flow)
	await _settle()
	_check(flow._current_page == "main" and flow._overlay.visible,
		"application opens on the title screen")
	_check(flow._continue_button != null and flow._continue_button.text == "Kontynuuj"
		and flow._continue_button.disabled
		and _page_text(flow).contains("Brak poprawnego zapisu"),
		"clean installation explains that Continue is unavailable")
	_check(flow._page_center.get_child_count() == 1,
		"title screen has one active card")
	_check(flow._audio.title.playing and not flow._audio.campaign.playing,
		"only the title track starts on launch")
	_check(flow._globe.visible and flow._globe.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and flow._globe.is_processing() and flow._globe._angle > 0.0,
		"menu globe animates without intercepting input")
	await _capture_screen("start-menu-1600.png")

	for size in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		root.size = size
		await _settle(2)
		var card: Control = flow._page_center.get_child(0)
		var rect := card.get_global_rect()
		_check(rect.position.x >= 0.0 and rect.position.y >= 0.0
			and rect.end.x <= size.x and rect.end.y <= size.y,
			"title card stays inside the %dx%d viewport" % [size.x, size.y])

	_settings_config_path = "res://.godot/game-flow-preferences-%d.cfg" % Time.get_ticks_usec()
	flow._preferences = UserPreferencesScript.new(_settings_config_path)
	flow._preferences.load_from_disk()
	flow._reset_settings_state_from_preferences()
	flow._preferences.apply_shortcuts(flow._applied_settings)
	flow._apply_graphics_preferences(flow._preferences.get_graphics(), true)
	flow.open_settings_page()
	await _settle()
	var settings_tab_titles := []
	for index in flow._settings_tabs.get_tab_count():
		settings_tab_titles.append(flow._settings_tabs.get_tab_title(index))
	_check(flow._current_page == "settings"
		and settings_tab_titles == ["Ekran", "Mapa", "Sterowanie", "Pauzy", "Dźwięk"],
		"settings include dedicated audio controls")
	_check(flow.find_child("Shortcut_time_pause", true, false) != null
		and flow.find_child("AutoPause_month_changed", true, false) != null,
		"shortcut and automatic pause controls are present in their tabs")
	for tab_index in flow._settings_tabs.get_tab_count():
		flow._settings_tabs.current_tab = tab_index
		_check(flow.find_child("ApplySettingsButton", true, false) != null
			and flow.find_child("CancelSettingsButton", true, false) != null
			and flow.find_child("RestoreSettingsButton", true, false) != null,
			"settings actions stay available from tab %d" % tab_index)
	flow._settings_tabs.current_tab = 4
	flow.find_child("Volume_music", true, false).value = 0
	flow.find_child("Volume_effects", true, false).value = 25
	flow.find_child("AnimateMenu", true, false).button_pressed = false
	_check(flow._settings_are_dirty() and flow._audio.title.volume_linear > 0.0,
		"audio levels are drafts until applied")
	flow._apply_edited_settings()
	await _settle()
	_check(is_zero_approx(flow._audio.title.volume_linear)
		and is_equal_approx(flow._audio.interface_sound.volume_linear, 0.25)
		and not flow._globe.is_processing(), "music can be muted independently and the globe paused")
	flow._restore_default_settings_draft()
	flow._apply_edited_settings()
	await _settle()
	_check(flow._globe.is_processing() and flow._audio.title.volume_linear > 0.0,
		"restoring defaults resumes animation and music")
	await _test_settings_scale_layout()
	_check(flow._preferences.set_graphics_value("ui_scale", 1.0) == OK,
		"restore default UI scale after settings matrix")
	flow._reset_settings_state_from_preferences()
	root.size = Vector2i(1600, 900)
	await _settle(2)
	flow.open_settings_page()
	await _settle()
	for mode_index in flow._settings_window_mode.item_count:
		flow._settings_window_mode.select(mode_index)
		flow._on_settings_window_mode_selected(mode_index)
		_check(not flow._settings_resolution.disabled
			and flow._edited_settings.graphics.window_mode == flow._settings_window_mode.get_item_metadata(mode_index),
			"resolution selection stays enabled for display mode %s" % flow._settings_window_mode.get_item_metadata(mode_index))
	flow._reset_settings_state_from_preferences()
	flow._render_settings_page()
	flow._settings_tabs.current_tab = 0
	await _settle(2)
	await _capture_screen("settings-display-1600.png")
	await _capture_screen("settings-display-1920.png", Vector2i(1920, 1080))
	flow._settings_tabs.current_tab = 2
	await _settle()
	await _capture_screen("settings-controls-1600.png")
	await _capture_screen("settings-controls-1920.png", Vector2i(1920, 1080))
	flow.open_credits_page()
	await _settle()
	_check(flow._current_page == "credits"
		and _page_text(flow).contains("GUGiK")
		and _page_text(flow).contains("Natural Earth"),
		"credits page lists data sources")
	flow._back_from_information_page()
	await _settle()
	_check(flow._current_page == "main", "information pages return to the title screen")

	var fixture := Fixture.new()
	var fixture_error: Error = fixture.setup()
	if fixture_error == OK:
		fixture_error = fixture.load_mesh(fixture.source)
	_check(fixture_error == OK, "synthetic map fixture is ready for New Game")
	if fixture_error != OK:
		fixture.cleanup()
		quit(1)
		return
	OS.set_environment("NATIONS_GAME_MAP_DIR", fixture.directory)
	var new_game_button: Button = flow._page_center.get_child(0).find_child("NewGameButton", true, false)
	new_game_button.pressed.emit()
	new_game_button.pressed.emit()
	var startup_frames := 0
	while not flow._campaign_active and startup_frames < 180:
		await process_frame
		startup_frames += 1
	await _settle()
	_check(flow._campaign_active and flow._current_page == "game" and not flow._overlay.visible,
		"New Game enters a fresh campaign")
	if not flow._campaign_active or flow._main == null:
		fixture.cleanup()
		flow.queue_free()
		quit(1)
		return
	var main = flow._main
	_check(flow._audio.campaign.playing and not flow._globe.is_processing(),
		"campaign player starts and background stops while hidden")
	main._open_event_journal()
	_check(flow._audio.interface_sound.stream == flow._audio.EFFECTS[&"report"],
		"opening the journal routes a report sound to the interface channel")
	main._event_journal_panel.close_panel()
	flow._audio.campaign.finished.emit()
	_check(flow._audio.campaign.stream == flow._audio.CAMPAIGN[1], "campaign playlist advances")
	flow._audio.campaign.finished.emit()
	_check(flow._audio.campaign.stream == flow._audio.CAMPAIGN[0], "campaign playlist wraps")
	_check(main.simulation_engine.get_current_date() == "2025-01-01"
		and main._pending_investment_reports.is_empty()
		and main._event_journal_panel.get_reports().is_empty(),
		"fresh campaign starts on scenario date with no inherited reports")
	_check(main.simulation_runner.clock.is_paused(), "new campaign starts paused")
	var guide = main._decision_guide_panel
	var initial_speed: int = main.simulation_runner.clock.get_speed()
	_check(guide.visible and guide.is_introduction()
		and guide.get_dismiss_button().text == "Pomiń wprowadzenie",
		"new campaign offers an optional introduction with an explicit skip")
	guide.get_action_button().pressed.emit()
	await _settle()
	_check(guide.visible and not guide.is_introduction()
		and guide.get_body_text().contains("należą do Ciebie")
		and main.simulation_runner.clock.is_paused()
		and main.simulation_runner.clock.get_speed() == initial_speed,
		"guide opens without changing campaign pause or speed and leaves choices to the player")
	guide.get_dismiss_button().pressed.emit()
	await _settle()
	_check(not guide.visible, "guide can be skipped and closed")
	main.get_node("TopBar")._toggle_navigation_menu()
	main.get_node("TopBar").get_navigation_item_button(401).pressed.emit()
	await _settle()
	_check(guide.visible and not guide.is_introduction(),
		"a skipped guide can be reopened from Panels")
	guide.close_panel()
	main.get_node("TopBar").close_navigation_menu()
	await _settle()
	await _test_actual_display_rendering(flow, main)
	await _capture_screen("game-hud-1600.png")
	await _capture_screen("game-hud-1920.png", Vector2i(1920, 1080))

	flow._open_pause_menu()
	_check(flow._audio.campaign.playing and flow._globe.is_processing(),
		"pause reopens the globe without changing tracks")
	_check(flow._current_page == "pause" and main.simulation_runner.clock.is_paused()
		and main._blocks_simulation_input(), "pause menu pauses the clock and blocks campaign input")
	_check(flow.get_node("MenuCanvas").layer > 0,
		"pause menu canvas renders above the in-game map and HUD")
	var pause_rect: Rect2 = flow._page_center.get_child(0).get_global_rect()
	_check(pause_rect.position.x >= 0.0 and pause_rect.position.y >= 0.0
		and pause_rect.end.x <= root.size.x and pause_rect.end.y <= root.size.y,
		"pause menu stays inside the 1920x1080 viewport")
	await _capture_screen("pause-menu-1600.png")
	flow.open_settings_page()
	await _settle()
	var committed_display: Dictionary = flow._preferences.get_graphics()
	var saved_before_display: Dictionary = flow._saved_settings.duplicate(true)
	var preview_resolution := Vector2i(1280, 720)
	var root_window := root as Window
	for mode in UserPreferencesScript.WINDOW_MODES:
		flow._apply_display_window(str(mode), preview_resolution)
		_check(root_window.content_scale_size == preview_resolution,
			"display mode %s uses the selected base resolution" % mode)
		if DisplayServer.get_name() != "headless":
			var expected_mode := DisplayServer.WINDOW_MODE_WINDOWED
			if mode == "fullscreen":
				expected_mode = DisplayServer.WINDOW_MODE_FULLSCREEN
			var window_mode_matches: bool = DisplayServer.window_get_mode() == expected_mode
			var borderless_matches: bool = mode == "fullscreen" or \
				DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS) == (mode == "borderless")
			_check(window_mode_matches and borderless_matches,
				"display mode %s reaches its requested native window state (mode %d)" % [
					mode, DisplayServer.window_get_mode()])
	flow._apply_display_preferences(committed_display)
	flow._edited_settings.graphics.resolution = preview_resolution
	flow._render_settings_page()
	flow._settings_apply_button.pressed.emit()
	_check(flow._display_preview_active and flow._display_preview_remaining == 15
		and flow._display_preview_timer.process_mode == Node.PROCESS_MODE_ALWAYS
		and flow._settings_window_mode.disabled
		and flow._settings_apply_button.text == "Zachowaj"
		and flow.find_child("RevertDisplayButton", true, false) != null
		and flow._applied_settings.graphics.resolution == preview_resolution
		and flow._saved_settings.graphics.resolution == saved_before_display.graphics.resolution
		and main.simulation_runner.clock.is_paused(),
		"applying display changes starts a 15-second confirmation without changing saved settings (%s / %s / %s / %s / %s)" % [
			flow._settings_window_mode.disabled,
			flow._settings_apply_button.text,
			flow.find_child("RevertDisplayButton", true, false) != null,
			flow._applied_settings.graphics.resolution,
			flow._saved_settings.graphics.resolution])
	flow._settings_tabs.current_tab = 2
	_check(flow._settings_apply_button.text == "Zachowaj"
		and not flow._settings_apply_button.disabled
		and flow.find_child("RevertDisplayButton", true, false) != null,
		"display confirmation actions stay visible from another settings tab")
	var attempted_mode_index := 0
	for index in flow._settings_window_mode.item_count:
		if flow._settings_window_mode.get_item_metadata(index) == "borderless":
			attempted_mode_index = index
	flow._settings_window_mode.select(attempted_mode_index)
	flow._on_settings_window_mode_selected(attempted_mode_index)
	_check(flow._settings_window_mode.disabled
		and flow._settings_window_mode.get_item_metadata(flow._settings_window_mode.selected) == "windowed"
		and flow._display_preview_mode == "windowed",
		"window mode stays locked to the displayed preview until it is confirmed or reverted")
	flow._rollback_display_preview("Testowe cofnięcie podglądu.")
	_check(not flow._display_preview_active
		and flow._preferences.get_graphics().resolution == committed_display.resolution
		and flow._preferences.get_graphics().window_mode == committed_display.window_mode
		and flow._applied_settings.graphics.resolution == committed_display.resolution
		and flow._edited_settings.graphics.resolution == preview_resolution
		and main.simulation_runner.clock.is_paused(),
		"canceling the display preview restores applied settings and keeps the draft for another apply")
	flow._settings_apply_button.pressed.emit()
	for _tick in 14:
		flow._on_display_preview_tick()
	_check(flow._display_preview_active and flow._display_preview_remaining == 1,
		"display preview remains available until the final confirmation second")
	flow._on_display_preview_tick()
	_check(not flow._display_preview_active
		and flow._preferences.get_graphics().resolution == committed_display.resolution
		and flow._preferences.get_graphics().window_mode == committed_display.window_mode
		and flow._applied_settings.graphics.resolution == committed_display.resolution
		and main.simulation_runner.clock.is_paused(),
		"unconfirmed display preview rolls back after 15 seconds without advancing simulation")
	flow._settings_apply_button.pressed.emit()
	flow._settings_apply_button.pressed.emit()
	_check(not flow._display_preview_active
		and flow._preferences.get_graphics().resolution == preview_resolution
		and flow._saved_settings.graphics.resolution == preview_resolution
		and flow._preferences.get_graphics().window_mode == "windowed"
		and main.simulation_runner.clock.is_paused(),
		"confirming a display preview persists it while the campaign remains paused")
	if committed_display.resolution != preview_resolution:
		_check(flow._preferences.commit_display(str(committed_display.window_mode),
			committed_display.resolution) == OK,
			"restore isolated display preference after confirmation test")
		flow._reset_settings_state_from_preferences()
		flow._apply_graphics_preferences(flow._preferences.get_graphics(), true)
	_check(flow._preferences.set_map_value("labels", false) == OK
		and flow._preferences.set_shortcut_value("time_step", KEY_P).get("success", false),
		"create custom saved settings for the restore-defaults regression")
	flow._reset_settings_state_from_preferences()
	flow._preferences.apply_shortcuts(flow._applied_settings)
	flow._render_settings_page()
	flow._settings_restore_button.pressed.emit()
	_check(flow._edited_settings == UserPreferencesScript.default_settings()
		and not flow._saved_settings.map.labels
		and not flow._applied_settings.map.labels
		and InputMap.action_get_events("time_step")[0].physical_keycode == KEY_P,
		"restore defaults changes only the draft before Apply")
	flow._apply_edited_settings()
	_check(flow._preferences.get_settings() == UserPreferencesScript.default_settings()
		and flow._saved_settings == UserPreferencesScript.default_settings()
		and InputMap.action_get_events("time_step")[0].physical_keycode == KEY_N,
		"Apply saves defaults and updates active shortcuts")
	flow._set_map_preference("labels", false)
	flow._back_from_information_page()
	_check(flow._settings_leave_confirmation.visible and flow._current_page == "settings",
		"leaving settings with unapplied changes asks what to do")
	flow._settings_leave_confirmation.get_cancel_button().pressed.emit()
	flow._settings_leave_confirmation.hide()
	flow._cancel_settings_leave()
	_check(flow._current_page == "settings" and flow._saved_settings.map.labels,
		"staying in settings preserves the draft without saving it")
	flow._back_from_information_page()
	flow._settings_leave_confirmation.get_ok_button().pressed.emit()
	_check(flow._current_page == "pause" and main.simulation_runner.clock.is_paused(),
		"applying from the leave confirmation saves the draft and returns to the paused campaign")
	_check(not flow._saved_settings.map.labels and not flow._applied_settings.map.labels,
		"leave confirmation applies and persists non-display settings")
	flow.open_settings_page()
	flow._set_map_preference("labels", true)
	flow._settings_cancel_button.pressed.emit()
	_check(flow._current_page == "pause" and not flow._saved_settings.map.labels
		and not flow._applied_settings.map.labels,
		"Anuluj discards the edited settings and leaves the prior saved value active")
	var escape_key := InputEventKey.new()
	escape_key.keycode = KEY_ESCAPE
	escape_key.pressed = true
	flow._input(escape_key)
	_check(flow._current_page == "game" and not flow._overlay.visible
		and main.simulation_runner.clock.is_paused(),
		"Escape returns to an already paused campaign")
	_test_directory = "res://.godot/game-flow-tests-%d" % Time.get_ticks_usec()
	main._save_service.repository.directory = _test_directory
	flow._open_pause_menu()
	await flow.open_load_page()
	await _settle()
	_check(flow._current_page == "load" and _page_text(flow).contains("Nie ma jeszcze zapisanych kampanii."),
		"Load explains that a clean campaign has no saved campaigns")
	await _capture_screen("save-catalog-empty-1600.png")
	flow._input(escape_key)
	_check(flow._current_page == "pause" and main.simulation_runner.clock.is_paused(),
		"Escape leaves Load without changing the campaign")
	flow.resume_campaign()
	var campaign_clock = main.simulation_runner.clock
	campaign_clock.set_speed(4)
	campaign_clock.set_paused(false)
	var speed_before_pause: int = campaign_clock.get_speed()
	var date_before_pause: String = main.simulation_engine.get_current_date()
	var maximum_speed_advance: Dictionary = campaign_clock.advance(1.0)
	var maximum_speed_steps: int = maximum_speed_advance.get("steps", 0)
	var day_duration_usec: int = int(campaign_clock.export_save_state().get("day_usec", 0))
	for _attempt in 8:
		if day_duration_usec < 1 or campaign_clock.get_accumulated_usec() < day_duration_usec:
			break
		var catch_up: Dictionary = campaign_clock.advance(0.0)
		if not catch_up.get("success", false):
			break
		maximum_speed_steps += int(catch_up.get("steps", 0))
	var date_after_maximum_speed: String = main.simulation_engine.get_current_date()
	var menu_button: Button = main.get_node("TopBar")._game_menu
	_push_embedder_click(root, menu_button.get_global_rect().get_center())
	await _settle(2)
	_check(maximum_speed_advance.get("success", false)
		and maximum_speed_steps == 3
		and main.simulation_engine.get_current_date() != date_before_pause,
		"maximum speed advances three days before the menu is requested")
	_check(flow._current_page == "pause" and main._shell_menu_open
		and campaign_clock.is_paused() and campaign_clock.get_speed() == 4,
		"TopBar Menu opens and pauses the campaign at maximum speed")
	var blocked_advance: Dictionary = campaign_clock.advance(1.0)
	_check(blocked_advance.get("steps", -1) == 0
		and main.simulation_engine.get_current_date() == date_after_maximum_speed,
		"campaign time does not advance while the pause menu is open")
	flow.resume_campaign()
	_check(not campaign_clock.is_paused()
		and campaign_clock.get_speed() == speed_before_pause,
		"pause menu resumes a previously running campaign without changing speed")
	flow._open_pause_menu()
	flow.resume_campaign()
	_check(not main.simulation_runner.clock.is_paused()
		and main.simulation_engine.get_current_date() == date_after_maximum_speed,
		"repeated pause cycles do not add simulation days")

	var service = main._save_service
	var scroll_save_ids: Array[String] = []
	var first_document: Dictionary = service.create_document(main.simulation_engine,
		main.simulation_runner.clock, "Starsza kampania", main._save_compatibility,
		main._capture_view_state())
	var advanced_for_newer_save: Dictionary = main.simulation_engine.step()
	var second_document: Dictionary = service.create_document(main.simulation_engine,
		main.simulation_runner.clock, "Nowsza kampania", main._save_compatibility,
		main._capture_view_state())
	var advanced_for_incompatible_save: Dictionary = main.simulation_engine.step()
	var incompatible_document: Dictionary = service.create_document(main.simulation_engine,
		main.simulation_runner.clock, "Niezgodna kampania", main._save_compatibility,
		main._capture_view_state())
	_check(first_document.get("success", false) and second_document.get("success", false)
		and advanced_for_newer_save.get("success", false)
		and advanced_for_incompatible_save.get("success", false)
		and incompatible_document.get("success", false),
		"valid and incompatible campaign documents can be prepared for Continue testing")
	if first_document.get("success", false) and second_document.get("success", false) \
			and advanced_for_newer_save.get("success", false) \
			and advanced_for_incompatible_save.get("success", false) \
			and incompatible_document.get("success", false):
		first_document.document.metadata.modified_utc = "2025-01-01T00:00:00Z"
		first_document.document.metadata.erase("modified_utc_usec")
		second_document.document.metadata.modified_utc = "2025-01-01T00:00:00Z"
		second_document.document.metadata.modified_utc_usec = str(2).pad_zeros(20)
		incompatible_document.document.metadata.modified_utc = "2025-01-01T00:00:00Z"
		incompatible_document.document.metadata.modified_utc_usec = str(3).pad_zeros(20)
		incompatible_document.document.compatibility.simulation_rules_version = "obsolete-rules"
		var first_saved: Dictionary = service.repository.save_document("slot_01",
			first_document.document)
		var second_saved: Dictionary = service.repository.save_document("slot_02",
			second_document.document)
		var incompatible_saved: Dictionary = service.repository.save_document("slot_03",
			incompatible_document.document)
		var saves_written: bool = bool(first_saved.get("success", false)) \
			and bool(second_saved.get("success", false)) \
			and bool(incompatible_saved.get("success", false))
		_check(saves_written,
			"older, newer, and incompatible save slots are written to an isolated test directory (%s / %s / %s)" %
			[str(first_saved), str(second_saved), str(incompatible_saved)])
		if not saves_written:
			fixture.cleanup()
			_cleanup_user_data()
			print("Game-flow tests: %d passed, %d failed" % [_checks - _errors, _errors])
			quit(1)
			return
		_check(service.repository.slot_metadata("slot_03").available,
			"the newer incompatible save passes structural validation")
		var same_second_records: Array[Dictionary] = main.get_save_records().filter(
			func(record: Dictionary) -> bool:
				return record.get("modified_utc", "") == "2025-01-01T00:00:00Z"
		)
		var same_second_names: Array = same_second_records.map(
			func(record: Dictionary) -> String: return str(record.get("save_name", "")))
		_check(same_second_names == ["Niezgodna kampania", "Nowsza kampania", "Starsza kampania"]
			and not service.repository.load_document("slot_01").document.metadata.has("modified_utc_usec"),
			"same-second ordering keeps legacy saves readable and places the precise newer saves first")
		var latest: Dictionary = main.find_latest_valid_save()
		_check(latest.get("metadata", {}).get("save_name", "") == "Nowsza kampania",
			"Continue rejects the newer incompatible save and selects the latest compatible save")
		flow._save_repository.directory = service.repository.directory
		flow._show_main_page()
		await _settle()
		_check(flow._continue_button != null and not flow._continue_button.disabled,
			"Continue is available for the latest compatible save after same-second ordering")
		if flow._continue_button != null and not flow._continue_button.disabled:
			flow._continue_button.pressed.emit()
			await _settle()
		_check(flow._campaign_active and main.simulation_engine.get_current_date()
			== str(second_document.document.metadata.game_date)
			and main.simulation_engine.get_current_date() != str(first_document.document.metadata.game_date),
			"the actual Continue button restores the newest compatible same-second save")
		var extra_saves_written := true
		for index in 3:
			var extra_save: Dictionary = service.save_named("", main.simulation_engine,
				main.simulation_runner.clock, "Lista przewijania %02d" % index,
				main._save_compatibility, main._capture_view_state())
			extra_saves_written = extra_saves_written and bool(extra_save.get("success", false))
			if extra_save.get("success", false):
				scroll_save_ids.append(str(extra_save.get("save_id", "")))
		_check(extra_saves_written,
			"isolated catalog has enough valid rows to scroll beneath the open region table")
		var region_panel = main._region_comparison_panel
		var top_bar: Control = main.get_node("TopBar")
		_push_embedder_click(root, top_bar._navigation_menu_button.get_global_rect().get_center())
		await _settle(3)
		var region_button: Button = top_bar.get_navigation_item_button(201)
		_push_embedder_click(root, region_button.get_global_rect().get_center())
		await _settle(3)
		_check(region_panel.visible,
			"open the region comparison before navigating through the game menu")
		_push_embedder_click(root, menu_button.get_global_rect().get_center())
		await _settle(3)
		_check(flow._current_page == "pause" and region_panel.visible,
			"TopBar Menu opens over the still-open region comparison")
		var load_button := flow._page_center.find_child("LoadButton", true, false) as Button
		var load_button_found := load_button != null
		if load_button != null:
			_push_embedder_click(root, load_button.get_global_rect().get_center())
		await _settle(6)
		_check(_page_text(flow).contains("Starsza kampania")
			and _page_text(flow).contains("Nowsza kampania")
			and _page_text(flow).contains("Niezgodna kampania")
			and _page_text(flow).contains("Lista przewijania"),
			"Load lists metadata for valid and incompatible saves without loading them")
		var load_scroll_nodes: Array[Node] = flow._page_center.find_children(
			"*", "ScrollContainer", true, false)
		var load_scroll: ScrollContainer
		if not load_scroll_nodes.is_empty():
			load_scroll = load_scroll_nodes[0] as ScrollContainer
		_check(load_button_found and flow._current_page == "load"
			and load_scroll != null,
			"the game menu opens a scrollable save list while regions remain open")
		var region_scroll := region_panel.find_child("ComparisonScroll", true, false) as ScrollContainer
		if load_scroll != null and region_scroll != null:
			await _settle(3)
			var load_scroll_max := load_scroll.get_v_scroll_bar().max_value \
				- load_scroll.get_v_scroll_bar().page
			_check(load_scroll_max > 0.0,
				"the save catalog has a vertical range while the region comparison is open")
			var overlap := load_scroll.get_global_rect().intersection(region_panel.get_global_rect())
			_check(overlap.size.x > 0.0 and overlap.size.y > 0.0,
				"the save-list scroll target overlaps the underlying region comparison")
			if load_scroll_max > 0.0 and overlap.size.x > 0.0 and overlap.size.y > 0.0:
				load_scroll.scroll_vertical = 0
				var region_scroll_before := region_scroll.scroll_vertical
				await _push_embedder_wheel(root, overlap.get_center(), MOUSE_BUTTON_WHEEL_DOWN)
				_check(load_scroll.scroll_vertical > 0.0,
					"wheel over the save list scrolls it when the region table is still open")
				_check(region_scroll.scroll_vertical == region_scroll_before,
					"save-list wheel input does not scroll the underlying region table")
		await _capture_screen("save-catalog-1600.png", Vector2i(1600, 900))
		await _capture_screen("save-catalog-1920.png", Vector2i(1920, 1080))
		flow._input(escape_key)
		region_panel.close_panel()
		for save_id in scroll_save_ids:
			service.repository.delete_save(save_id)
		var latest_record: Dictionary = main.get_save_records().filter(
			func(record: Dictionary) -> bool:
				return record.get("save_name", "") == "Nowsza kampania")[0]
		flow._open_pause_menu()
		await flow.open_load_page()
		flow._request_delete_save(str(latest_record.save_id))
		_check(flow._delete_confirmation.visible
			and flow._delete_confirmation.dialog_text.contains("Nowsza kampania"),
			"deleting a campaign asks for confirmation and names the selected save")
		flow._delete_confirmation.get_cancel_button().pressed.emit()
		await _settle()
		_check(not flow._delete_confirmation.visible
			and not main._save_service.repository.find_save(str(latest_record.save_id)).is_empty(),
			"canceling delete confirmation preserves the selected save")
		flow._input(escape_key)
		var corrupt_file := FileAccess.open(service.repository.slot_path("slot_02"), FileAccess.WRITE)
		if corrupt_file != null:
			corrupt_file.store_string("{broken save")
			corrupt_file.close()
		var fallback: Dictionary = main.find_latest_valid_save()
		_check(fallback.get("metadata", {}).get("save_name", "") == "Starsza kampania",
			"Continue skips the corrupt newer save and finds the older compatible save")
		_check(FileAccess.file_exists(service.repository.slot_path("slot_02")),
			"corrupt save remains on disk after Continue selection")
		var map_preference_saved: bool = flow._preferences.set_map_value("labels", false) == OK
		var scale_preference_saved: bool = flow._preferences.set_graphics_value("ui_scale", 1.1) == OK
		flow._reset_settings_state_from_preferences()
		flow._preferences.apply_shortcuts(flow._applied_settings)
		flow._apply_graphics_preferences(flow._preferences.get_graphics(), false)
		flow._apply_preferences_to_main(flow._applied_settings)
		await flow.continue_latest_save()
		_check(flow._campaign_active and flow._current_page == "game"
			and main.simulation_engine.get_current_date() == date_after_maximum_speed,
			"Continue restores the older valid campaign")
		_check(map_preference_saved and scale_preference_saved
			and not flow._preferences.get_settings().map.labels
			and is_equal_approx(float(flow._preferences.get_graphics().ui_scale), 1.1)
			and not main._user_preferences.map.labels
			and is_equal_approx(main._user_ui_scale, 1.1),
			"loading another campaign preserves confirmed preferences and reapplies them to the HUD")
		flow._preferences.reset_to_defaults()
		flow._reset_settings_state_from_preferences()
		flow._preferences.apply_shortcuts(flow._applied_settings)
		flow._apply_graphics_preferences(flow._preferences.get_graphics(), false)
		flow._apply_preferences_to_main(flow._applied_settings)
		_check(FileAccess.file_exists(service.repository.slot_path("slot_02")),
			"Continue does not delete a corrupt save")
	_check(FileAccess.file_exists(service.repository.slot_path("slot_03")),
		"Continue does not delete the structurally valid but incompatible save")

	main.simulation_runner.clock.set_paused(false)
	main.simulation_runner.clock.advance(1.0)
	main.simulation_runner.clock.set_paused(true)
	await _settle()
	var unsaved_date: String = main.simulation_engine.get_current_date()
	_check(main.has_unsaved_changes() and unsaved_date != "2025-01-01",
		"advancing a loaded campaign creates detectable unsaved progress")
	var target_before: Dictionary = service.repository.load_document("slot_01")
	var target_before_document: Dictionary = target_before.get("document", {})
	var target_before_checksum: Dictionary = target_before_document.get("checksum", {})
	var protected_checksum: String = str(target_before_checksum.get("value", ""))
	_check(target_before.get("success", false) and not protected_checksum.is_empty(),
		"selected load target is available before opening the save panel")
	flow._open_pause_menu()
	await flow.open_load_page()
	flow._request_load("slot_01", false)
	await _settle()
	_check(flow._load_confirmation.visible
		and flow._load_confirmation.title == "Niezapisane zmiany"
		and flow._load_confirmation.dialog_text.contains("wszystkie niezapisane zmiany")
		and flow._load_confirmation.get_ok_button().text == "Wczytaj bez zapisu"
		and flow._save_before_load_button.visible,
		"loading over unsaved progress warns and offers save, discard, and cancel")
	await _capture_screen("unsaved-load-warning-1600.png")
	flow._load_confirmation.hide()
	flow._on_load_canceled()
	_check(flow._campaign_active and main.has_unsaved_changes()
		and main.simulation_engine.get_current_date() == unsaved_date,
		"canceling the load warning preserves the active campaign")

	flow._request_load("slot_01", false)
	flow._save_before_load_button.pressed.emit()
	await _settle()
	_check(flow._current_page == "save" and main._save_panel.visible,
		"save-before-load opens the existing save panel")
	_check(not main._save_panel._slot_rows["slot_01"].load.visible
		and not main._save_panel._slot_rows["quicksave"].load.visible,
		"save-before-load hides alternate load actions until the warning is resolved")
	main._save_panel._line_edit.text = "Zapis przed zmianą kampanii"
	var protected_save_button: Button = main._save_panel._slot_rows["slot_01"].save
	_check(protected_save_button.disabled,
		"save panel disables the slot selected as the pending load target")
	protected_save_button.pressed.emit()
	await _settle()
	var target_after_attempt: Dictionary = service.repository.load_document("slot_01")
	var target_after_document: Dictionary = target_after_attempt.get("document", {})
	var target_after_checksum: Dictionary = target_after_document.get("checksum", {})
	_check(target_after_attempt.get("success", false)
		and str(target_after_checksum.get("value", "")) == protected_checksum
		and main.has_unsaved_changes(),
		"attempting to save the protected slot leaves it and the dirty campaign unchanged")
	main._save_panel._slot_rows["quicksave"].save.pressed.emit()
	await _settle()
	var saved_progress: Dictionary = service.prepare_load("quicksave", main.simulation_engine,
		main._save_compatibility)
	_check(saved_progress.get("success", false)
		and saved_progress.document.metadata.game_date == unsaved_date
		and not main.has_unsaved_changes(),
		"saving before load stores the current campaign and clears its dirty state")
	main._save_panel.hide_menu()
	await _settle()
	_check(flow._current_page == "load" and flow._load_confirmation.visible
		and not flow._save_before_load_button.visible
		and flow._pending_load_slot == "slot_01",
		"closing Save returns to the pending load without repeating the dirty warning")
	flow._confirm_load()
	flow._load_confirmation.hide()
	await _settle()
	_check(flow._campaign_active and main.simulation_engine.get_current_date() == date_after_maximum_speed
		and FileAccess.file_exists(service.repository.slot_path("quicksave")),
		"confirmed load replaces the campaign after the previous state was saved")

	main.simulation_runner.clock.set_paused(false)
	main.simulation_runner.clock.advance(1.0)
	main.simulation_runner.clock.set_paused(true)
	await _settle()
	flow._open_pause_menu()
	await flow.open_load_page()
	flow._request_load("quicksave", false)
	_check(flow._load_confirmation.get_ok_button().text == "Wczytaj bez zapisu",
		"discard action stays explicit while campaign progress is unsaved")
	flow._confirm_load()
	flow._load_confirmation.hide()
	await _settle()
	_check(main.simulation_engine.get_current_date() == unsaved_date,
		"explicit Wczytaj bez zapisu restores the selected saved campaign")

	var quicksave_key := InputEventKey.new()
	quicksave_key.keycode = KEY_F5
	quicksave_key.pressed = true
	main._campaign_dirty = true
	main._input(quicksave_key)
	_check(not main.has_unsaved_changes(), "successful F5 quicksave clears unsaved campaign state")
	var clean_paused_save: Dictionary = main.save_campaign_for_exit()
	_check(clean_paused_save.get("success", false) and main.is_clock_paused()
		and not main.has_unsaved_changes(),
		"saving the paused campaign clears the dirty state before a mandate change")
	main.simulation_engine.ai_mandate_changed.emit({"status": "PENDING",
		"mandate_id": "ai-mandate-test"})
	_check(main.is_clock_paused() and main.has_unsaved_changes(),
		"delegating while paused marks the saved campaign as modified")
	var saved_paused_mandate: Dictionary = main.save_campaign_for_exit()
	_check(saved_paused_mandate.get("success", false) and main.is_clock_paused()
		and not main.has_unsaved_changes(),
		"saving the paused mandate clears the campaign dirty state")
	main.simulation_engine.ai_mandate_changed.emit({"status": "CANCELLED",
		"mandate_id": "ai-mandate-test"})
	_check(main.is_clock_paused() and main.has_unsaved_changes(),
		"revoking a mandate while paused marks the saved campaign as modified")
	var saved_after_revocation: Dictionary = main.save_campaign_for_exit()
	_check(saved_after_revocation.get("success", false) and main.is_clock_paused()
		and not main.has_unsaved_changes(),
		"saving after a paused mandate revocation clears the campaign dirty state")
	var recorded_ai_decision: Dictionary = main.simulation_engine._append_strategic_ai_decision(
		main.simulation_engine.get_country_id(), "social_stability", {"action_id": "wait"},
		"WAITED", "Paused test decision", {}, 0, 50, 1, 1)
	main.simulation_engine.ai_decision_recorded.emit(recorded_ai_decision)
	_check(not recorded_ai_decision.is_empty() and main.is_clock_paused()
		and main.has_unsaved_changes(),
		"recording an AI decision while paused marks the saved campaign as modified")
	var saved_after_ai_decision: Dictionary = main.save_campaign_for_exit()
	_check(saved_after_ai_decision.get("success", false) and main.is_clock_paused()
		and not main.has_unsaved_changes()
		and main.simulation_engine.get_strategic_ai_decision_history().size() == 1,
		"saving a paused AI decision clears dirty state and preserves its history")

	await _test_hud_scale_layout(main)
	await _test_unsaved_exit(flow, main)

	_check(flow._audio.title.playing and flow._globe.is_processing(),
		"returning to the title menu restores title music and animation")
	_cleanup_user_data()
	flow.queue_free()
	await _settle()
	# The audio mixer releases stopped streams on a separate thread.
	await create_timer(0.15).timeout
	fixture.cleanup()
	print("Game-flow tests: %d passed, %d failed" % [_checks - _errors, _errors])
	quit(1 if _errors else 0)


func _click_exit_dialog_button(dialog: Window, button: Button) -> void:
	_push_embedder_click(root, Vector2(dialog.position) + button.get_global_rect().get_center())


func _test_unsaved_exit(flow, main) -> void:
	var dialog: ConfirmationDialog = flow._exit_confirmation
	var repository = main._save_service.repository
	var quicksave_path: String = repository.slot_path("quicksave")
	var backup_path := quicksave_path + ".bak"
	var main_hash := FileAccess.get_sha256(quicksave_path)
	var backup_hash := FileAccess.get_sha256(backup_path)
	_check(not main_hash.is_empty() and not backup_hash.is_empty(),
		"exit regression starts with an existing quicksave and backup")

	var engine = main.simulation_engine
	var clock = main.simulation_runner.clock
	var started: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": Fixture.ID, "scale": "SMALL"})
	clock.set_speed(4)
	clock.set_paused(false)
	clock.advance(1.0)
	flow._open_pause_menu()
	var clock_state: Dictionary = clock.export_save_state()
	clock_state.fractional_usec = -2.1827872842550278e-11
	_check(clock.restore_save_state(clock_state) == OK,
		"exit fixture restores the signed clock remainder observed in the failed save")
	var expected_date: String = engine.get_current_date()
	var expected_budget: int = engine.get_investment_budget("T")
	var expected_orders: Array = engine.get_active_investments("T")
	_check(flow._audio.notification.stream == flow._audio.EFFECTS[&"start"],
		"a successful investment triggers the construction cue")
	_check(started.success and not expected_orders.is_empty()
		and expected_orders[0].completed_days > 0 and main.has_unsaved_changes(),
		"exit fixture has unsaved construction progress")

	flow.return_to_main_menu()
	await _settle()
	_check(dialog.visible and dialog.get_ok_button().text == "Zapisz i wróć",
		"return to title offers to save the campaign")
	_click_exit_dialog_button(dialog, dialog.get_cancel_button())
	await _settle()
	_check(not dialog.visible and flow._campaign_active and main.has_unsaved_changes(),
		"cancel keeps the unsaved campaign active")

	var temporary_path := ProjectSettings.globalize_path(quicksave_path + ".tmp")
	var blocked := DirAccess.make_dir_absolute(temporary_path) == OK
	_check(blocked, "block output at the real quicksave destination")
	if not blocked:
		return
	flow.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await _settle()
	_check(dialog.visible and dialog.get_ok_button().text == "Zapisz i wyjdź",
		"window close offers to save before quitting")
	_click_exit_dialog_button(dialog, dialog.get_ok_button())
	await _settle()
	_check(not dialog.visible and flow._campaign_active and flow._main == main
		and main.has_unsaved_changes() and engine.get_current_date() == expected_date
		and _page_text(flow).contains("FILE_WRITE_FAILED"),
		"failed exit save keeps the paused campaign and exposes the save error")
	_check(FileAccess.get_sha256(quicksave_path) == main_hash
		and FileAccess.get_sha256(backup_path) == backup_hash,
		"failed exit save preserves quicksave and backup byte for byte")
	_check(DirAccess.remove_absolute(temporary_path) == OK, "remove the write blocker")
	_check(flow._pending_unsaved_action.is_empty(),
		"the failed confirmation has been consumed and must be requested again")
	flow.return_to_main_menu()
	await _settle()
	_click_exit_dialog_button(dialog, dialog.get_ok_button())
	await _settle()
	_check(not dialog.visible and not flow._campaign_active and flow._current_page == "main",
		"clicking Save and Return retries the save and returns to title")
	_check(FileAccess.get_sha256(quicksave_path) != main_hash
		and FileAccess.get_sha256(backup_path) == main_hash,
		"the retry writes one snapshot and rotates the previous quicksave to backup")

	flow._save_repository.directory = _test_directory
	if not await flow._ensure_main_ready():
		_check(false, "initialize a fresh campaign for Continue")
		return
	flow._main._save_service.repository.directory = _test_directory
	await flow.continue_latest_save()
	if not flow._campaign_active:
		_check(false, "Continue activates the saved campaign")
		return
	engine = flow._main.simulation_engine
	_check(engine.get_current_date() == expected_date
		and engine.get_investment_budget("T") == expected_budget
		and engine.get_active_investments("T") == expected_orders,
		"Continue restores date, budget and investment progress without charging again")
	var saved_hash := FileAccess.get_sha256(quicksave_path)
	flow._main._campaign_dirty = true
	flow._open_pause_menu()
	flow.return_to_main_menu()
	await _settle()
	_click_exit_dialog_button(dialog, flow._discard_button)
	await _settle()
	_check(not dialog.visible and flow._current_page == "main" and not flow._campaign_active
		and FileAccess.get_sha256(quicksave_path) == saved_hash
		and FileAccess.get_sha256(backup_path) == main_hash,
		"discard returns to title without writing a save")


func _test_actual_display_rendering(flow, main) -> void:
	var window := root as Window
	var original_graphics: Dictionary = flow._preferences.get_graphics()
	var original_map_mode: int = main.map_mode_controller.get_current_mode()
	var original_label_country_view: bool = main.map_label_layer._country_view
	var original_camera_position: Vector2 = main.camera.camera_state.position
	var original_camera_zoom: float = main.camera.camera_state.zoom
	var render_resolutions: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1366, 768),
		Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)]
	var display_modes: Array[String] = ["borderless", "fullscreen"]
	for display_mode in display_modes:
		for render_resolution in render_resolutions:
			flow._apply_display_window(display_mode, render_resolution)
			await _settle(4)
			await create_timer(0.2).timeout
			var render_texture: ViewportTexture = window.get_texture()
			var rendered_image: Image
			var actual_render_size: Vector2i = render_texture.get_size()
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				rendered_image = render_texture.get_image()
				actual_render_size = rendered_image.get_size()
			var expected_scale_mode := Window.CONTENT_SCALE_MODE_VIEWPORT \
				if display_mode in ["borderless", "fullscreen"] \
				else Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
			_check(window.content_scale_mode == expected_scale_mode
				and actual_render_size == render_resolution
				and (DisplayServer.get_name() == "headless" or not rendered_image.is_empty()),
				"%s renders an actual %dx%d frame with scale mode %d (frame=%s)" % [
					display_mode, render_resolution.x, render_resolution.y,
					window.content_scale_mode, actual_render_size])
			var map_center_for_fit: Vector2 = main.renderer.get_map_bounds().get_center()
			var fit_center: Vector2 = main.camera.camera_state.fit_rect.get_center()
			var fit_zoom := original_camera_zoom
			main.camera.restore_view(fit_center - map_center_for_fit \
				* main.camera.camera_state.base_scale * fit_zoom, fit_zoom)

			var viewport_rect := Rect2(Vector2.ZERO, Vector2(render_resolution))
			var top_bar_rect: Rect2 = main._main_local_rect(main.get_node("TopBar"))
			for hud_control in [main.get_node("TopBar"), main.map_mode_selector,
					main.get_node("MapScaleOverlay"), main.region_info_panel]:
				var hud_rect: Rect2 = main._main_local_rect(hud_control)
				_check(viewport_rect.encloses(hud_rect),
					"%s HUD remains inside the %dx%d rendered frame (%s)" % [
						display_mode, render_resolution.x, render_resolution.y, hud_rect])
			var readable_label_id := _find_readable_map_label(main, viewport_rect, top_bar_rect)
			if readable_label_id.is_empty():
				var map_center: Vector2 = main.renderer.get_map_bounds().get_center()
				var label_zoom := 1.6
				main.map_label_layer.set_country_view(false)
				main.camera.restore_view(fit_center - map_center \
					* main.camera.camera_state.base_scale * label_zoom, label_zoom)
				await _settle(2)
				await create_timer(0.2).timeout
				main.map_label_layer.refresh_layout()
				readable_label_id = _find_readable_map_label(main, viewport_rect, top_bar_rect)
			_check(main.map_label_layer.visible and not readable_label_id.is_empty(),
				"a map label stays visible outside HUD overlays at %s %dx%d" % [
					display_mode, render_resolution.x, render_resolution.y])
			if not readable_label_id.is_empty():
				var map_label: Label = main.map_label_layer._labels[readable_label_id]
				var map_label_rect: Rect2 = main.map_label_layer.get_label_rect(readable_label_id)
				_check(not map_label.text.strip_edges().is_empty()
					and viewport_rect.encloses(map_label_rect)
					and map_label.get_theme_font_size("font_size") >= 12,
					"visible map label text and placement remain legible at %s %dx%d" % [
						display_mode, render_resolution.x, render_resolution.y])

			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				rendered_image = render_texture.get_image()
				_check(rendered_image.get_size() == render_resolution and not rendered_image.is_empty(),
					"rendered image retains the requested dimensions after map-label layout")
				if not readable_label_id.is_empty():
					var pixel_rect: Rect2 = main.map_label_layer.get_label_rect(readable_label_id)
					var rendered_label_rect: Rect2 = (main.map_label_layer._labels[readable_label_id] as Label).get_global_rect()
					var hud_occlusions: Array[Rect2] = []
					for hud_control in [main.get_node("TopBar"), main.map_mode_selector,
							main.get_node("MapScaleOverlay"), main.region_info_panel,
							main.status, main.region_management_panel, main._event_journal_panel,
							main._monthly_country_report_panel, main._active_investment_panel]:
						if is_instance_valid(hud_control) and hud_control.is_visible_in_tree():
							hud_occlusions.append(main._main_local_rect(hud_control))
					var has_label_pixels := _rendered_label_has_text_pixels(rendered_image,
						pixel_rect, rendered_label_rect, hud_occlusions)
					_check(has_label_pixels,
						"map-label glyphs appear in the rendered %s %dx%d image" % [
							display_mode, render_resolution.x, render_resolution.y])
			if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless" \
					and display_mode in ["borderless", "fullscreen"]:
				var output_directory := ProjectSettings.globalize_path(SCREENSHOT_DIR)
				var filename := "game-hud-render-%s-%dx%d.png" % [
					display_mode, render_resolution.x, render_resolution.y]
				var output_path := output_directory.path_join(filename)
				var directory_error := DirAccess.make_dir_recursive_absolute(output_directory)
				_check(directory_error == OK and rendered_image.save_png(output_path) == OK,
					"capture actual %s render at %dx%d" % [
						display_mode, render_resolution.x, render_resolution.y])

			var population_button: Button = main.map_mode_selector.get_mode_button(
				MapModeControllerScript.Mode.POPULATION)
			var population_button_position: Vector2 = window.get_final_transform() \
				* population_button.get_global_rect().get_center()
			_push_embedder_click(window, population_button_position)
			await _settle(2)
			_check(main.map_mode_controller.get_current_mode() == MapModeControllerScript.Mode.POPULATION,
				"mouse reaches the map mode button through %s viewport scaling" % display_mode)
			var administrative_button: Button = main.map_mode_selector.get_mode_button(
				MapModeControllerScript.Mode.ADMINISTRATIVE)
			var administrative_button_position: Vector2 = window.get_final_transform() \
				* administrative_button.get_global_rect().get_center()
			_push_embedder_click(window, administrative_button_position)
			await _settle(2)
			_check(main.map_mode_controller.get_current_mode() == MapModeControllerScript.Mode.ADMINISTRATIVE,
				"mouse returns to the administrative map through %s viewport scaling" % display_mode)

			var map_local_point: Vector2 = main.camera.size * 0.5
			var hit_tester: RegionHitTester = main.selection_controller.get_hit_tester()
			var expected_region_id: String = hit_tester.find_region(
				main.camera.screen_to_map(map_local_point))
			# Some fits put the center inside the fixture's hole. Keep the viewport
			# and zoom under test and use an interior point of a visible region.
			if expected_region_id.is_empty():
				var exclusions: Array[Rect2] = main.get_camera_exclusion_rects()
				for region_id: String in main.renderer.get_region_ids():
					var anchor: Vector2 = main.renderer.get_region(region_id).get_interior_anchor()
					var point: Vector2 = main.camera.map_to_screen(anchor)
					if not main.camera.camera_state.fit_rect.has_point(point) \
							or exclusions.any(func(rect: Rect2) -> bool: return rect.has_point(point)):
						continue
					expected_region_id = hit_tester.find_region(anchor)
					if not expected_region_id.is_empty():
						map_local_point = point
						break
			if main.renderer.is_country_view() and not expected_region_id.is_empty():
				var country_id: String = hit_tester.get_region_country_id(expected_region_id)
				expected_region_id = "ADM0-" + country_id
			var map_viewport_point: Vector2 = main.camera.get_global_transform_with_canvas() * map_local_point
			var map_embedder_point: Vector2 = window.get_final_transform() * map_viewport_point
			_push_embedder_click(window, map_embedder_point)
			await _settle(2)
			_check(not expected_region_id.is_empty()
				and main.selection_controller.get_selected_region_id() == expected_region_id,
				"map selection follows the scaled mouse position in %s mode" % display_mode)
			main.selection_controller.get_selection_state().clear()
			await _settle(1)

	flow._apply_display_preferences(original_graphics)
	main.map_mode_controller.set_mode(original_map_mode)
	main.map_label_layer.set_country_view(original_label_country_view)
	main.camera.restore_view(original_camera_position, original_camera_zoom)
	await _settle(3)


func _page_text(flow) -> String:
	var text := ""
	if flow._page_center.get_child_count() == 0:
		return text
	var pending: Array[Node] = [flow._page_center.get_child(0)]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node is Label:
			text += node.text + "\n"
		for child in node.get_children():
			pending.append(child)
	return text


func _test_settings_scale_layout() -> void:
	var test_viewport := SubViewport.new()
	test_viewport.size = Vector2i(1280, 720)
	test_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(test_viewport)
	var flow = GameFlowScene.instantiate()
	test_viewport.add_child(flow)
	await _settle(2)
	var settings_path := "res://.godot/game-flow-scale-preferences-%d.cfg" % Time.get_ticks_usec()
	flow._preferences = UserPreferencesScript.new(settings_path)
	_check(flow._preferences.load_from_disk() == OK,
		"isolated scale preferences load defaults")
	var resolutions: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1366, 768),
		Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)]
	for resolution in resolutions:
		test_viewport.size = resolution
		await _settle(1)
		for scale_value in UserPreferencesScript.UI_SCALE_VALUES:
			_check(flow._preferences.set_graphics_value("ui_scale", scale_value) == OK,
				"UI scale %d%% persists" % roundi(float(scale_value) * 100.0))
			flow._reset_settings_state_from_preferences()
			flow._apply_graphics_preferences(flow._preferences.get_graphics(), false)
			flow.open_settings_page()
			await _settle(1)
			var settings_card: Control = flow._page_center.get_child(0)
			var settings_rect := settings_card.get_global_rect()
			var viewport_rect := Rect2(Vector2.ZERO, test_viewport.size)
			_check(viewport_rect.encloses(settings_rect),
				"settings card stays inside %dx%d at %d%% UI scale" % [resolution.x, resolution.y,
					roundi(float(scale_value) * 100.0)])
	flow.queue_free()
	test_viewport.queue_free()
	await _settle(2)
	var absolute_path := ProjectSettings.globalize_path(settings_path)
	if FileAccess.file_exists(absolute_path):
		_check(DirAccess.remove_absolute(absolute_path) == OK,
			"remove isolated UI scale preferences")


func _test_hud_scale_layout(main) -> void:
	var original_preferences: Dictionary = main._user_preferences.duplicate(true)
	var original_camera_state = main.camera.get_camera_state()
	var original_offsets := Vector4(main.offset_left, main.offset_top, main.offset_right, main.offset_bottom)
	main.region_management_panel.show()
	main._event_journal_panel.show()
	main._monthly_country_report_panel.show()
	main._active_investment_panel.show()
	var resolutions: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1366, 768),
		Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)]
	var hud_controls: Array[Control] = [main.get_node("TopBar"), main.atlas_overlay,
		main.map_mode_selector, main.get_node("MapScaleOverlay"), main.region_info_panel,
		main.region_management_panel, main._event_journal_panel,
		main._monthly_country_report_panel, main._active_investment_panel]
	var control_names := ["TopBar", "AtlasOverlay", "MapModeSelector", "MapScaleOverlay",
		"RegionInfoPanel", "RegionManagementPanel", "EventJournalPanel",
		"MonthlyCountryReportPanel", "ActiveInvestmentPanel"]
	for resolution in resolutions:
		main.offset_left = 0.0
		main.offset_top = 0.0
		main.offset_right = float(resolution.x - root.size.x)
		main.offset_bottom = float(resolution.y - root.size.y)
		main._on_main_resized()
		await _settle(1)
		for scale_value in UserPreferencesScript.UI_SCALE_VALUES:
			var settings := original_preferences.duplicate(true)
			settings.graphics.ui_scale = scale_value
			main.apply_user_preferences(settings)
			main.map_mode_selector._fit_to_visible_content()
			main._position_scale_overlay()
			main._apply_panel_layout(false, false)
			main._layout_management_panel()
			var viewport_rect := Rect2(Vector2.ZERO, Vector2(resolution))
			for index in hud_controls.size():
				var rect: Rect2 = main._main_local_rect(hud_controls[index])
				var is_inside_viewport := rect.position.x >= -0.5 and rect.position.y >= -0.5 \
					and rect.end.x <= viewport_rect.end.x + 0.5 \
					and rect.end.y <= viewport_rect.end.y + 0.5
				_check(is_inside_viewport,
					"%s stays inside %dx%d at %d%% UI scale (rect=%s main=%s)" % [control_names[index],
						resolution.x, resolution.y, roundi(float(scale_value) * 100.0), rect, main.size])
			var atlas_rect: Rect2 = main._main_local_rect(main.atlas_overlay)
			var atlas_covers_viewport: bool = atlas_rect.position.length() <= 0.5 \
				and absf(atlas_rect.size.x - resolution.x) <= 0.5 \
				and absf(atlas_rect.size.y - resolution.y) <= 0.5
			_check(atlas_covers_viewport,
				"AtlasOverlay fills %dx%d at %d%% UI scale (rect=%s)" % [resolution.x, resolution.y,
					roundi(float(scale_value) * 100.0), atlas_rect])
	main._event_journal_panel.hide()
	main._monthly_country_report_panel.hide()
	main._active_investment_panel.hide()
	main.region_management_panel.hide()
	main.offset_left = original_offsets.x
	main.offset_top = original_offsets.y
	main.offset_right = original_offsets.z
	main.offset_bottom = original_offsets.w
	main.apply_user_preferences(original_preferences)
	main._apply_panel_layout(false, false)
	main.camera.restore_view(original_camera_state.position, original_camera_state.zoom)
	await _settle(2)


func _cleanup_user_data() -> void:
	if not _empty_save_directory.is_empty():
		var empty_directory_path := ProjectSettings.globalize_path(_empty_save_directory)
		if DirAccess.dir_exists_absolute(empty_directory_path):
			DirAccess.remove_absolute(empty_directory_path)
	if not _test_directory.is_empty():
		for slot in ["slot_01", "slot_02", "slot_03", "quicksave"]:
			for suffix in [".napsave", ".napsave.bak", ".napsave.tmp"]:
				var path := ProjectSettings.globalize_path(_test_directory.path_join(slot + suffix))
				if FileAccess.file_exists(path):
					DirAccess.remove_absolute(path)
		var directory_path := ProjectSettings.globalize_path(_test_directory)
		if DirAccess.dir_exists_absolute(directory_path):
			DirAccess.remove_absolute(directory_path)
	if not _settings_config_path.is_empty():
		var settings_path := ProjectSettings.globalize_path(_settings_config_path)
		if FileAccess.file_exists(settings_path):
			DirAccess.remove_absolute(settings_path)
