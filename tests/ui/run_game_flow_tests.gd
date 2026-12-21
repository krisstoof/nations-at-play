extends SceneTree

const GameFlowScene = preload("res://scenes/game_flow.tscn")
const Fixture = preload("res://tests/map/map_fixture.gd")
const SCREENSHOT_DIR := "res://artifacts/pr-86-save-catalog"

var _checks := 0
var _errors := 0
var _empty_save_directory := ""
var _test_directory := ""
var _blocking_file := ""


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


func _run() -> void:
	var flow = GameFlowScene.instantiate()
	_empty_save_directory = "user://game-flow-empty-%d" % Time.get_ticks_usec()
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
	await _capture_screen("start-menu-1600.png")

	for size in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		root.size = size
		await _settle(2)
		var card: Control = flow._page_center.get_child(0)
		var rect := card.get_global_rect()
		_check(rect.position.x >= 0.0 and rect.position.y >= 0.0
			and rect.end.x <= size.x and rect.end.y <= size.y,
			"title card stays inside the %dx%d viewport" % [size.x, size.y])

	flow.open_settings_page()
	await _settle()
	_check(flow._current_page == "settings"
		and _page_text(flow).contains("#87"),
		"settings route clearly identifies the follow-up settings issue")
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
	_check(main.simulation_engine.get_current_date() == "2025-01-01"
		and main._pending_investment_reports.is_empty()
		and main._event_journal_panel.get_reports().is_empty(),
		"fresh campaign starts on scenario date with no inherited reports")
	_check(main.simulation_runner.clock.is_paused(), "new campaign starts paused")

	flow._open_pause_menu()
	_check(flow._current_page == "pause" and main.simulation_runner.clock.is_paused()
		and main._blocks_simulation_input(), "pause menu pauses the clock and blocks campaign input")
	var pause_rect: Rect2 = flow._page_center.get_child(0).get_global_rect()
	_check(pause_rect.position.x >= 0.0 and pause_rect.position.y >= 0.0
		and pause_rect.end.x <= root.size.x and pause_rect.end.y <= root.size.y,
		"pause menu stays inside the 1920x1080 viewport")
	await _capture_screen("pause-menu-1600.png")
	var escape_key := InputEventKey.new()
	escape_key.keycode = KEY_ESCAPE
	escape_key.pressed = true
	flow._input(escape_key)
	_check(flow._current_page == "game" and not flow._overlay.visible
		and main.simulation_runner.clock.is_paused(),
		"Escape returns to an already paused campaign")
	_test_directory = "user://game-flow-tests-%d" % Time.get_ticks_usec()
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
	main.simulation_runner.clock.set_paused(false)
	var speed_before_pause: int = main.simulation_runner.clock.get_speed()
	var date_before_pause: String = main.simulation_engine.get_current_date()
	flow._open_pause_menu()
	var blocked_advance: Dictionary = main.simulation_runner.clock.advance(1.0)
	_check(blocked_advance.get("steps", -1) == 0
		and main.simulation_engine.get_current_date() == date_before_pause,
		"campaign time does not advance while the pause menu is open")
	flow.resume_campaign()
	_check(not main.simulation_runner.clock.is_paused()
		and main.simulation_runner.clock.get_speed() == speed_before_pause,
		"pause menu resumes a previously running campaign without changing speed")
	flow._open_pause_menu()
	flow.resume_campaign()
	_check(not main.simulation_runner.clock.is_paused()
		and main.simulation_engine.get_current_date() == date_before_pause,
		"repeated pause cycles do not add simulation days")

	var service = main._save_service
	var first_document: Dictionary = service.create_document(main.simulation_engine,
		main.simulation_runner.clock, "Starsza kampania", main._save_compatibility,
		main._capture_view_state())
	var second_document: Dictionary = service.create_document(main.simulation_engine,
		main.simulation_runner.clock, "Nowsza kampania", main._save_compatibility,
		main._capture_view_state())
	var incompatible_document: Dictionary = service.create_document(main.simulation_engine,
		main.simulation_runner.clock, "Niezgodna kampania", main._save_compatibility,
		main._capture_view_state())
	_check(first_document.get("success", false) and second_document.get("success", false)
		and incompatible_document.get("success", false),
		"valid and incompatible campaign documents can be prepared for Continue testing")
	if first_document.get("success", false) and second_document.get("success", false) \
			and incompatible_document.get("success", false):
		first_document.document.metadata.modified_utc = "2025-01-01T00:00:00Z"
		second_document.document.metadata.modified_utc = "2025-01-02T00:00:00Z"
		incompatible_document.document.metadata.modified_utc = "2025-01-03T00:00:00Z"
		incompatible_document.document.compatibility.simulation_rules_version = "obsolete-rules"
		var first_saved: Dictionary = service.repository.save_document("slot_01",
			first_document.document)
		var second_saved: Dictionary = service.repository.save_document("slot_02",
			second_document.document)
		var incompatible_saved: Dictionary = service.repository.save_document("slot_03",
			incompatible_document.document)
		_check(first_saved.get("success", false) and second_saved.get("success", false)
			and incompatible_saved.get("success", false),
			"older, newer, and incompatible save slots are written to an isolated test directory")
		_check(service.repository.slot_metadata("slot_03").available,
			"the newer incompatible save passes structural validation")
		var latest: Dictionary = main.find_latest_valid_save()
		_check(latest.get("metadata", {}).get("save_name", "") == "Nowsza kampania",
			"Continue rejects the newer incompatible save and selects the latest compatible save")
		flow._open_pause_menu()
		await flow.open_load_page()
		await _settle()
		_check(_page_text(flow).contains("Starsza kampania")
			and _page_text(flow).contains("Nowsza kampania")
			and _page_text(flow).contains("Niezgodna kampania"),
			"Load lists metadata for valid and incompatible saves without loading them")
		await _capture_screen("save-catalog-1600.png", Vector2i(1600, 900))
		await _capture_screen("save-catalog-1920.png", Vector2i(1920, 1080))
		flow._input(escape_key)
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
		await flow.continue_latest_save()
		_check(flow._campaign_active and flow._current_page == "game"
			and main.simulation_engine.get_current_date() == "2025-01-01",
			"Continue restores the older valid campaign")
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
	_check(flow._campaign_active and main.simulation_engine.get_current_date() == "2025-01-01"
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

	main._campaign_dirty = true
	flow.return_to_main_menu()
	await _settle()
	_check(flow._exit_confirmation.visible and flow._main == main
		and flow._campaign_active, "return to title prompts before discarding unsaved changes")
	flow._exit_confirmation.hide()
	flow._on_unsaved_canceled()
	_check(flow._campaign_active and flow._main == main and main.has_unsaved_changes(),
		"cancel keeps the unsaved campaign active")

	_blocking_file = "user://game-flow-blocking-file-%d" % Time.get_ticks_usec()
	var blocker := FileAccess.open(_blocking_file, FileAccess.WRITE)
	if blocker != null:
		blocker.store_string("block directory creation")
		blocker.close()
	main._save_service.repository.directory = _blocking_file
	flow.return_to_main_menu()
	flow._exit_confirmation.hide()
	flow._on_unsaved_save_confirmed()
	await _settle()
	_check(flow._campaign_active and flow._main == main and main.has_unsaved_changes(),
		"failed exit save keeps the campaign and unsaved changes")

	main._save_service.repository.directory = "user://saves"
	_cleanup_user_data()
	flow.queue_free()
	await _settle()
	fixture.cleanup()
	print("Game-flow tests: %d passed, %d failed" % [_checks - _errors, _errors])
	quit(1 if _errors else 0)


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
	if not _blocking_file.is_empty():
		var path := ProjectSettings.globalize_path(_blocking_file)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
