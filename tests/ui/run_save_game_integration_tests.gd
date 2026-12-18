extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const Fixture = preload("res://tests/map/map_fixture.gd")
const Repository = preload("res://scripts/save/save_game_repository.gd")

var _passed := 0
var _failed := 0


func _check(value: bool, message: String) -> void:
	if value:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: ", message)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var fixture := Fixture.new()
	var test_directory := "res://.godot/save-main-integration-%d" % Time.get_ticks_usec()
	if fixture.setup() != OK or fixture.load_mesh(fixture.source) != OK:
		printerr("Cannot prepare MapFixture")
		quit(1)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var main = MainScene.instantiate()
	main.data_directory = fixture.directory
	viewport.add_child(main)
	for _frame in 8:
		await process_frame
	if not main._data_initialized:
		printerr("main.tscn failed to initialize with MapFixture")
		quit(1)
		return
	main._save_service.repository = Repository.new(test_directory)
	var loader_metadata: Dictionary = fixture.data.get_metadata()
	_check(loader_metadata.get("schema_version") is float,
		"MapDataLoader exposes JSON schema version as float")
	_check(main._save_compatibility.get("dataset_schema_version") is int
		and main._save_compatibility.dataset_schema_version == 1,
		"main normalizes loader schema version for compatibility")
	var panel = main._save_panel
	var region_id: String = main.simulation_engine.get_active_region_ids()[0]
	_check(main.simulation_engine.execute_command({"type": "start_infrastructure_investment", "region_id": region_id, "scale": "SMALL"}).success, "start report load fixture")
	var finances_before: Dictionary = main.simulation_engine.get_current_month_finances("T")
	var top = main.get_node("TopBar")
	var summary_before: Array = [top._finance_values[0].text, top._finance_values[1].text, top._finance_values[2].text]
	_check(panel._save("slot_02", false).success, "save active campaign")
	for i in 30:
		main.simulation_engine.step()
	var continuous_finances: Dictionary = main.simulation_engine.get_current_month_finances("T")
	var continuous_last: Dictionary = main.simulation_engine.get_last_month_finances("T")
	var continuous_summary: Array = [top._finance_values[0].text, top._finance_values[1].text, top._finance_values[2].text]
	_check(panel._save("slot_03", false).success, "save campaign with report")
	main._investment_report_panel.show()
	panel.open_menu()
	panel._slot_rows["slot_02"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(main._investment_report_panel.get_reports().is_empty() and not main.get_node("TopBar")._investment_reports_button.visible
		and not main._investment_report_panel.visible, "actual load clears stale report")
	_check(main.simulation_engine.get_current_month_finances("T") == finances_before
		and [top._finance_values[0].text, top._finance_values[1].text, top._finance_values[2].text] == summary_before,
		"load during month restores finance ledger and displayed amounts")
	panel.open_menu()
	panel._slot_rows["slot_03"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(main._investment_report_panel.get_reports().size() == 1 and main.get_node("TopBar")._investment_reports_button.visible,
		"actual load restores completed reports")
	panel.open_menu()
	panel._slot_rows["slot_02"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	for i in 30:
		main.simulation_engine.step()
	_check(main._investment_report_panel.get_reports().size() == 1,
		"completing again after actual load does not duplicate report")
	_check(main.simulation_engine.get_current_month_finances("T") == continuous_finances
		and main.simulation_engine.get_last_month_finances("T") == continuous_last
		and [top._finance_values[0].text, top._finance_values[1].text, top._finance_values[2].text] == continuous_summary,
		"resumed month matches uninterrupted finances and HUD")
	panel._line_edit.text = "Rzeczywista scena"
	panel._slot_rows["slot_01"].save.pressed.emit()
	_check(FileAccess.file_exists(ProjectSettings.globalize_path(panel._service.repository.slot_path("slot_01"))),
		"manual save button writes from main.tscn service")
	var saved_step: int = main.simulation_engine.get_step_index()
	main.simulation_engine.step()
	panel.open_menu()
	panel._slot_rows["slot_01"].load.pressed.emit()
	_check(panel._confirm.visible, "manual load asks for confirmation")
	panel._confirm.get_ok_button().pressed.emit()
	_check(main.simulation_engine.get_step_index() == saved_step,
		"manual load restores the saved campaign")
	main.simulation_engine.step()
	_check(panel._save("slot_01", false).success, "manual second save creates previous-state backup")
	var invalid_main: Dictionary = panel._service.repository.load_document("slot_01",
		main._save_compatibility).document
	invalid_main.payload.simulation.regions[0].erase("housing_capacity_people")
	_check(panel._service.repository.save_document("slot_01", invalid_main).success,
		"integration fixture writes malformed domain main with a valid checksum")
	main.simulation_engine.step()
	panel.open_menu()
	var row: Dictionary = panel._slot_rows["slot_01"]
	_check(not row.load.disabled and row.info.text.contains("Rzeczywista scena")
		and row.info.text.contains("backup"), "UI exposes the valid backup and its metadata")
	row.load.pressed.emit()
	_check(panel._confirm.dialog_text == "Główny zapis jest uszkodzony. Czy wczytać ostatnią poprawną kopię bezpieczeństwa?",
		"UI explicitly warns before backup recovery")
	panel._confirm.get_cancel_button().pressed.emit()
	_check(main.simulation_engine.get_step_index() == saved_step + 2,
		"cancelling backup recovery leaves current game unchanged")
	row.load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(main.simulation_engine.get_step_index() == saved_step + 1,
		"actual UI load button recovers the backup")
	var quick_save := InputEventKey.new()
	quick_save.keycode = KEY_F5
	quick_save.pressed = true
	viewport.push_input(quick_save)
	await process_frame
	var quick_document: Dictionary = panel._service.repository.load_document("quicksave",
		main._save_compatibility).document
	var quick_step: int = quick_document.payload.simulation.step_index
	_check(quick_step == saved_step + 1, "F5 stores current main.tscn campaign")
	main.simulation_engine.step()
	main.simulation_engine.step()
	var quick_load := InputEventKey.new()
	quick_load.keycode = KEY_F9
	quick_load.pressed = true
	viewport.push_input(quick_load)
	await process_frame
	_check(panel.visible and panel._confirm.visible, "F9 opens quick-load confirmation")
	panel._confirm.get_ok_button().pressed.emit()
	_check(main.simulation_engine.get_step_index() == quick_step and panel._clock.is_paused(),
		"F9 restores quicksave and keeps the clock paused")
	var runner = main.simulation_runner
	var starting_step: int = main.simulation_engine.get_step_index()
	runner.clock.set_paused(false)
	panel.open_menu()
	runner.clock.set_paused(false)
	runner._process(1.0)
	var locked_speed: int = runner.clock.get_speed()
	for keycode in [KEY_SPACE, KEY_1, KEY_2, KEY_3, KEY_N]:
		var blocked_key := InputEventKey.new()
		blocked_key.keycode = keycode
		blocked_key.pressed = true
		viewport.push_input(blocked_key)
	_check(runner.clock.is_paused() and runner.clock.get_speed() == locked_speed
			and main.simulation_engine.get_step_index() == starting_step
			and main.get_node("TopBar")._pause.disabled
			and main.get_node("TopBar")._step.disabled,
		"menu blocks clock keys, step key and TopBar controls")
	for speed_button: Button in main.get_node("TopBar")._speeds.values():
		_check(speed_button.disabled, "menu disables TopBar speed buttons")
	main.get_node("TopBar")._speeds[1].pressed.emit()
	main.get_node("TopBar")._step.pressed.emit()
	main.get_node("TopBar")._pause.pressed.emit()
	_check(runner.clock.is_paused() and runner.clock.get_speed() == locked_speed
		and main.simulation_engine.get_step_index() == starting_step,
		"disabled TopBar signals cannot bypass menu input lock")
	var camera_zoom: float = main.camera.camera_state.zoom
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = main.camera.get_global_rect().get_center()
	wheel.global_position = wheel.position
	viewport.push_input(wheel, true)
	_check(is_equal_approx(main.camera.camera_state.zoom, camera_zoom),
		"menu blocks map input")
	main._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	viewport.push_input(escape)
	_check(not panel.visible and runner.clock.is_paused(),
		"Escape closes menu after focus loss without resuming time")
	runner.clock.set_paused(false)
	panel.open_menu()
	viewport.push_input(escape)
	_check(not panel.visible and not runner.clock.is_paused(),
		"Escape restores previous running state when focus was retained")
	_check(_failed == 0, "all main-scene save/load integration assertions pass")
	print("Save/load main integration: %d passed, %d failed" % [_passed, _failed])
	viewport.queue_free()
	await process_frame
	fixture.cleanup()
	var absolute_test_dir := ProjectSettings.globalize_path(test_directory)
	if DirAccess.dir_exists_absolute(absolute_test_dir):
		for filename in DirAccess.get_files_at(absolute_test_dir):
			DirAccess.remove_absolute(absolute_test_dir.path_join(filename))
		DirAccess.remove_absolute(absolute_test_dir)
	quit(0 if _failed == 0 else 1)
