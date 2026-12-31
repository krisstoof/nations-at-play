extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const Fixture = preload("res://tests/map/map_fixture.gd")
const Repository = preload("res://scripts/save/save_game_repository.gd")
const Mode = preload("res://scripts/map/modes/map_mode_controller.gd").Mode
const SaveValidator = preload("res://scripts/save/save_game_validator.gd")
const EventJournalFilter = preload("res://scripts/ui/event_journal_filter.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")

class FailingAutosaveRepository:
	extends "res://scripts/save/save_game_repository.gd"

	func save_autosave_document(_document: Dictionary,
			_semantic_validator: Callable = Callable(), _capacity: int = 10,
			_encoded_text: String = "") -> Dictionary:
		return {"success": false, "error": "FILE_WRITE_FAILED"}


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
	var changes = main.map_change_overlay
	var region_id: String = main.simulation_engine.get_active_region_ids()[0]
	var top = main.get_node("TopBar")
	_check(panel._save("slot_03", false).success, "save campaign without investment")
	_check(main.simulation_engine.execute_command({"type": "start_infrastructure_investment", "region_id": region_id, "scale": "SMALL"}).success, "start report load fixture")
	await process_frame
	var runner = main.simulation_runner
	_check(not top._event_button.disabled and top._event_button.tooltip_text.contains("30 dni")
		and top._event_button.tooltip_text.contains("(E)"),
		"actual TopBar resolves the event date, 30-day countdown and E shortcut")
	top._faster.pressed.emit()
	top._faster.pressed.emit()
	top._faster.pressed.emit()
	_check(top._speed_label.text == "Pauza · 4" and top._faster.disabled
		and top._speed_label.tooltip_text.contains("3 dni/s")
		and runner.clock.get_speed() == 4 and runner.clock.is_paused(),
		"paused HUD shows the selected resume speed and the three-day limit")
	var region_name: String = main.simulation_engine.get_region_name(region_id)
	_check(not region_name.is_empty() and not region_name == region_id,
		"event regions have user-facing names in the catalog")
	runner._toggle_event_scroll()
	_check(top._event_status.text.contains("30 d.")
		and top._event_status.tooltip_text.contains(region_name)
		and not top._event_status.tooltip_text.contains(region_id),
		"real event status stays compact and exposes the catalog region name in its tooltip")
	runner.interrupt_event_scroll("Test status")
	_check(panel._save("slot_02", false).success, "save campaign with active investment")
	runner.clock.set_paused(false)
	runner._process(1.0 / float(runner.clock.get_days_per_second()))
	await process_frame
	_check(main.simulation_engine.get_step_index() == 1
		and top._event_button.tooltip_text.contains("29 dni"),
		"normal time passage refreshes the event countdown after one day")
	runner.clock.set_paused(true)
	runner._step()
	await process_frame
	_check(main.simulation_engine.get_step_index() == 2
		and top._event_button.tooltip_text.contains("28 dni"),
		"manual day step refreshes the event countdown")
	panel.open_menu()
	panel._slot_rows["slot_02"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(main.simulation_engine.get_step_index() == 0 and not top._event_button.disabled
		and top._event_button.tooltip_text.contains("30 dni")
		and not top._event_button.tooltip_text.contains("Sterowanie czasem niedostępne."),
		"menu load restores event availability and tooltip from the investment save")
	_check(not top._event_status.visible and top._event_status.text.is_empty(),
		"successful menu load clears stale scroll status")
	panel.open_menu()
	panel._slot_rows["slot_03"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(main.simulation_engine.get_active_investments("T").is_empty()
		and top._event_button.disabled
		and top._event_button.tooltip_text.contains("Brak aktywnych inwestycji"),
		"menu load disables the event button for a save without investment")
	panel.open_menu()
	panel._slot_rows["slot_02"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(not top._event_button.disabled and top._event_button.tooltip_text.contains("30 dni"),
		"menu load also restores availability in the no-investment to investment direction")
	_check(panel._save("quicksave", true).success, "prepare quicksave with an investment")
	# Prepare an empty quicksave and verify F9 removes the active target.
	panel.open_menu()
	panel._slot_rows["slot_03"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(panel._save("quicksave", true).success, "prepare quicksave without investment")
	panel.open_menu()
	panel._slot_rows["slot_02"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	panel._line_edit.release_focus()
	var quick_load_without := InputEventKey.new()
	quick_load_without.keycode = KEY_F9
	quick_load_without.pressed = true
	viewport.push_input(quick_load_without)
	await process_frame
	_check(panel._confirm.visible, "F9 opens quick-load confirmation for the empty save")
	panel._confirm.get_ok_button().pressed.emit()
	_check(main.simulation_engine.get_active_investments("T").is_empty()
		and top._event_button.disabled,
		"F9 quick load removes the previously visible investment target")
	var quick_load_without_release := InputEventKey.new()
	quick_load_without_release.keycode = KEY_F9
	quick_load_without_release.pressed = false
	viewport.push_input(quick_load_without_release)
	await process_frame
	# Prepare an investment quicksave, then make the current campaign empty.
	panel.open_menu()
	panel._slot_rows["slot_02"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(panel._save("quicksave", true).success, "replace quicksave with an investment")
	panel.open_menu()
	panel._slot_rows["slot_03"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	panel._line_edit.release_focus()
	var quick_load_with := InputEventKey.new()
	quick_load_with.keycode = KEY_F9
	quick_load_with.pressed = true
	viewport.push_input(quick_load_with)
	await process_frame
	_check(panel._confirm.visible, "F9 opens quick-load confirmation for empty save")
	panel._confirm.get_ok_button().pressed.emit()
	_check(not top._event_button.disabled and top._event_button.tooltip_text.contains("30 dni"),
		"F9 quick load restores event availability in the reverse direction")
	_check(not top._event_button.tooltip_text.contains("Sterowanie czasem niedostępne."),
		"closing quick-load menu restores the event button tooltip")
	_check(not top._event_status.visible and top._event_status.text.is_empty(),
		"successful quick load clears stale scroll status")

	runner.set_process(false)
	runner._toggle_event_scroll()
	runner._process(0.016)
	var before_escape_step: int = main.simulation_engine.get_step_index()
	var escape_event := InputEventKey.new()
	escape_event.keycode = KEY_ESCAPE
	escape_event.pressed = true
	viewport.push_input(escape_event)
	_check(not runner._event_active and runner.clock.is_paused() and not panel.visible
		and main.simulation_engine.get_step_index() == before_escape_step,
		"Escape stops event scrolling without opening the save menu or adding a day")
	runner.set_process(true)
	panel.open_menu()
	panel._slot_rows["slot_02"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	var long_region_name := "Województwo o wyjątkowo długiej nazwie testowej dla układu paska"
	runner.set_process(false)
	top.set_event_scroll(true, {"available": true, "target_date": "2025-01-31",
		"days_remaining": 30, "order_count": 1, "region_ids": [region_id]}, long_region_name)
	for resolution: Vector2i in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		await process_frame
		var status_rect: Rect2 = top._event_status.get_global_rect()
		_check(top.get_global_rect().encloses(status_rect)
			and not status_rect.intersects(top._finance_button.get_global_rect()),
			"long region name fits the TopBar status area at %dx%d" % [resolution.x, resolution.y])
	_check(not top._event_status.text.contains(long_region_name)
		and top._event_status.tooltip_text.contains(long_region_name),
		"long catalog region name stays in the tooltip while the status remains compact")
	viewport.size = Vector2i(1280, 720)
	await process_frame
	var narrow_layout_ok: bool = not top._event_status.visible \
		and top._event_button.tooltip_text.contains("31.01.2025") \
		and viewport.get_visible_rect().encloses(top.get_global_rect()) \
		and viewport.get_visible_rect().encloses(top._event_button.get_global_rect()) \
		and viewport.get_visible_rect().encloses(top._speed_label.get_global_rect())
	_check(narrow_layout_ok,
		"narrow TopBar keeps the stop and speed controls visible and moves event details to the tooltip")
	var completion_message := "2 raporty · 31.01.2025"
	top.set_event_scroll(false, {}, "", completion_message)
	runner._refresh_event_target(true)
	_check(top._event_status.visible and top._event_status.text.contains("2 raporty")
		and top._event_status.tooltip_text == completion_message and not top._event_button.visible
		and viewport.get_visible_rect().encloses(top._event_status.get_global_rect())
		and viewport.get_visible_rect().encloses(top._speed_label.get_global_rect()),
		"completion notice remains visible at 1280x720 after investment target refresh")
	var interruption_message := "Przewijanie zatrzymano."
	top.set_event_scroll(false, {}, "", interruption_message)
	runner._refresh_event_target(true)
	_check(top._event_status.visible and top._event_status.text == interruption_message
		and top._event_status.tooltip_text == interruption_message and not top._event_button.visible
		and viewport.get_visible_rect().encloses(top._event_status.get_global_rect())
		and viewport.get_visible_rect().encloses(top._speed_label.get_global_rect()),
		"interruption notice remains visible at 1280x720 after investment target refresh")
	top.clear_event_status()
	top.set_event_scroll(false)
	runner.synchronize_after_load()
	await process_frame

	var finances_before: Dictionary = main.simulation_engine.get_current_month_finances("T")
	var summary_before: Array = [top._finance_values[0].text, top._finance_values[1].text, top._finance_values[2].text]
	var report_batches_before_race: int = main._report_batch_count
	_check(panel._save("slot_02", false).success, "save active campaign")
	for i in 30:
		main.simulation_engine.step()
	_check(main._pending_investment_reports.size() == 1 and main._investment_report_batch_queued,
		"completion waits in the deferred report batch before HUD refresh")
	var abandoned_report_id: String = main._pending_investment_reports[0].report_id
	_check(main.simulation_engine.get_investment_completion_reports().size() == 1
		and get_nodes_in_group("investment_completion_notifications").size() == 1,
		"completion updates the domain and creates a notice before the HUD batch")
	panel.open_menu()
	panel._slot_rows["slot_03"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(main.simulation_engine.get_investment_completion_reports().is_empty()
		and main._pending_investment_reports.is_empty() and main._investment_report_batch_queued,
		"loading the earlier save clears stale reports but preserves the outstanding callback flag")
	_check(main._event_journal_panel.get_reports().is_empty()
		and top.get_navigation_item_button(301).visible and not main._event_journal_panel.visible
		and changes._effects.is_empty() and changes._outlines.is_empty()
		and not changes._effects.has(abandoned_report_id),
		"loading before the deferred callback leaves no stale report UI or markers")
	await process_frame
	_check(not main._investment_report_batch_queued and main._pending_investment_reports.is_empty()
		and main._report_batch_count == report_batches_before_race
		and main.simulation_engine.get_investment_completion_reports().is_empty()
		and main._event_journal_panel.get_reports().is_empty()
		and top.get_navigation_item_button(301).visible
		and changes._effects.is_empty() and changes._outlines.is_empty()
		and not changes._effects.has(abandoned_report_id)
		and get_nodes_in_group("investment_completion_notifications").is_empty(),
		"the old deferred callback drains safely without adding a report, marker or notice")
	_check(main.simulation_engine.get_step_index() == 0
		and main.simulation_engine.get_current_date() == "2025-01-01"
		and main.simulation_engine.get_active_investments("T").is_empty(),
		"race recovery restores the earlier no-investment campaign")
	_check(main.simulation_engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": region_id, "scale": "SMALL"}).success,
		"a new investment can start after stale callback cleanup")
	_check(panel._save("slot_02", false).success, "save the replacement active campaign")
	var report_batches_before_new_project: int = main._report_batch_count
	for i in 30:
		main.simulation_engine.step()
	await process_frame
	_check(main._report_batch_count == report_batches_before_new_project + 1
		and main.simulation_engine.get_investment_completion_reports().size() == 1
		and main._event_journal_panel.get_reports().size() == 1
		and top.get_navigation_item_button(301).visible
		and changes._effects.size() == 1 and changes._outlines.size() == 1
		and get_nodes_in_group("investment_completion_notifications").size() == 1,
		"the next investment produces exactly one report batch, marker and notice")
	_check(changes._effects.size() == 1, "an actual completion creates one map marker")
	var first_report: Dictionary = main.simulation_engine.get_investment_completion_reports()[0]
	var report_id: String = first_report.report_id
	_check(changes._effects[report_id].marker.text.begins_with("+2 pkt"),
		"map marker shows the actual infrastructure change")
	changes.show_report(first_report)
	_check(changes._effects.size() == 1, "repeated report event does not duplicate its marker")
	var continuous_finances: Dictionary = main.simulation_engine.get_current_month_finances("T")
	var continuous_last: Dictionary = main.simulation_engine.get_last_month_finances("T")
	var continuous_summary: Array = [top._finance_values[0].text, top._finance_values[1].text, top._finance_values[2].text]
	_check(panel._save("slot_03", false).success, "save campaign with report")
	var second_project_region_id: String = region_id
	_check(main.simulation_engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": second_project_region_id, "scale": "SMALL"}).success,
		"start a second completion while a different report history is saved")
	for i in 30:
		main.simulation_engine.step()
	_check(main._pending_investment_reports.size() == 1 and main._investment_report_batch_queued,
		"second completion is pending while the saved history contains another report")
	_check(main.simulation_engine.get_investment_completion_reports().size() == 2,
		"current simulation contains the saved report and the pending completion")
	panel.open_menu()
	panel._slot_rows["slot_03"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(main.simulation_engine.get_investment_completion_reports().size() == 1
		and main.simulation_engine.get_investment_completion_reports()[0].report_id == report_id
		and main._pending_investment_reports.is_empty() and main._investment_report_batch_queued,
		"loading a different report history discards the pending completion")
	_check(main._event_journal_panel.get_reports().size() == 1
		and main._event_journal_panel.get_reports()[0].report_id == report_id
		and top.get_navigation_item_button(301).visible and not main._event_journal_panel.visible,
		"the HUD immediately reflects only the report history from the loaded save")
	await process_frame
	_check(not main._investment_report_batch_queued and main._pending_investment_reports.is_empty()
		and main._report_batch_count == report_batches_before_new_project + 1
		and main.simulation_engine.get_investment_completion_reports().size() == 1
		and main._event_journal_panel.get_reports().size() == 1
		and changes._effects.is_empty() and changes._outlines.is_empty()
		and get_nodes_in_group("investment_completion_notifications").is_empty(),
		"the stale callback cannot append the abandoned completion to a different history")
	main._event_journal_panel.open_panel()
	var report_before_load: Dictionary = main._event_journal_panel.get_reports()[0]
	var region_before_load = main.simulation_engine._catalog.get_region(str(report_before_load.region_id))
	var journal_query := str(region_before_load.name).substr(0, 3)
	main._event_journal_panel._search.text = journal_query
	main._event_journal_panel._on_search_changed(journal_query)
	_check(main._event_journal_panel.get_result_count() == 1
		and main._event_journal_panel._selected_report_id == str(report_before_load.report_id),
		"selected report and active search remain available before loading another save")
	panel.open_menu()
	panel._slot_rows["slot_02"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(main._event_journal_panel.get_reports().is_empty() and main.get_node("TopBar").get_navigation_item_button(301).visible
		and not main._event_journal_panel.visible
		and main._event_journal_panel._selected_report_id.is_empty()
		and main._event_journal_panel._search.text.is_empty()
		and main._event_journal_panel.get_filter().period == EventJournalFilter.PERIOD_ALL,
		"actual load clears stale report selection, filters and search")
	_check(changes._effects.is_empty() and changes._outlines.is_empty(), "load removes markers and outlines")
	_check(main.simulation_engine.get_current_month_finances("T") == finances_before
		and [top._finance_values[0].text, top._finance_values[1].text, top._finance_values[2].text] == summary_before,
		"load during month restores finance ledger and displayed amounts")
	panel.open_menu()
	panel._slot_rows["slot_03"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(main._event_journal_panel.get_reports().size() == 1 and main.get_node("TopBar").get_navigation_item_button(301).visible,
		"actual load restores completed reports")
	_check(changes._effects.is_empty(), "loading report history does not replay its map effect")
	panel.open_menu()
	panel._slot_rows["slot_02"].load.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	for i in 30:
		main.simulation_engine.step()
	await process_frame
	_check(main._event_journal_panel.get_reports().size() == 1,
		"completing again after actual load does not duplicate report")
	_check(main.simulation_engine.get_current_month_finances("T") == continuous_finances
		and main.simulation_engine.get_last_month_finances("T") == continuous_last
		and [top._finance_values[0].text, top._finance_values[1].text, top._finance_values[2].text] == continuous_summary,
		"resumed month matches uninterrupted finances and HUD")
	var selector = main.map_mode_selector
	selector.get_mode_button(Mode.POPULATION_CHANGE).pressed.emit()
	var legend = selector.get_legend_panel()
	_check(legend._period_label.text == "Brak zamkniętego miesiąca do porównania.",
		"new layer shows a lack of comparison before the first close")
	main.simulation_engine.step()
	_check(legend._period_label.text == "Styczeń 2025\n01.01.2025 – 31.01.2025"
		and legend._unit_label.text == "Jednostka: osoby",
		"layer refreshes on close even without changed population")
	main.selection_controller.get_selection_state().select(region_id)
	selector._animations.toggled.emit(false)
	# Replay from history while the clock is paused and a different layer is active.
	top.get_navigation_item_button(301).pressed.emit()
	main._event_journal_panel.select_report(report_id)
	main._event_journal_panel._show_region_button.pressed.emit()
	_check(changes._effects[report_id].marker.modulate.a == 1.0 and panel._clock.is_paused(),
		"history plays the effect statically with animation disabled and clock paused")
	var second_report := first_report.duplicate(true)
	second_report.report_id = "second-test-report"
	second_report.order_id = second_report.report_id
	second_report.infrastructure_after += 3
	changes.show_report(second_report)
	_check(changes._effects.size() == 2 and changes._outlines.size() == 1
		and changes._effects[second_report.report_id].marker.text.begins_with("+5 pkt"),
		"different reports for one region use distinct values and share the outline")
	selector.get_mode_button(Mode.ADMINISTRATIVE).pressed.emit()
	_check(changes._effects.size() == 2, "changing modes during an effect preserves it")
	# A clock reading of 2.002 s makes (start + lifetime) - start round below 6 s.
	changes._effects[report_id].started = 2.001
	changes._effects[second_report.report_id].started = 2.002
	var expiry: float = changes._effects[second_report.report_id].started + changes.LIFETIME_SECONDS
	changes._update_effects(expiry)
	_check(changes._effects.is_empty() and changes._outlines.is_empty()
		and main.renderer.get_region(region_id).is_selected(), "expiry preserves the selected region")
	_check(top.get_navigation_item_button(301).visible, "expired marker remains accessible via report history")
	top.get_navigation_item_button(301).pressed.emit()
	main._event_journal_panel.select_report(report_id)
	main._event_journal_panel.add_report(second_report)
	main._event_journal_panel._show_region_button.pressed.emit()
	_check(changes._effects.has(report_id) and not changes._effects.has(second_report.report_id),
		"a new report for the same region does not replace the historical report being viewed")
	var connections_before: int = main.camera.transform_changed.get_connections().size()
	var cached_before: int = main.renderer.get_selection_overlay().get_cached_region_count()
	for cycle in 5:
		changes.show_report(first_report, true)
		changes.clear_reports()
	await process_frame
	_check(changes.get_child_count() == 0 and changes._outlines.is_empty() and not changes.is_processing()
		and main.camera.transform_changed.get_connections().size() == connections_before
		and main.renderer.get_selection_overlay().get_cached_region_count() == cached_before,
		"repeated replay and cleanup leave no accumulating markers, outline meshes or connections")
	await _test_zoom_label_layout(main, changes, region_id)
	await _test_zoom_collision_layout(main, changes, region_id)
	selector.get_mode_button(Mode.POPULATION_CHANGE).pressed.emit()
	panel._line_edit.text = "Rzeczywista scena"
	panel._slot_rows["slot_01"].save.pressed.emit()
	_check(FileAccess.file_exists(ProjectSettings.globalize_path(panel._service.repository.slot_path("slot_01"))),
		"manual save button writes from main.tscn service")
	var saved_step: int = main.simulation_engine.get_step_index()
	var saved_document: Dictionary = panel._service.repository.load_document("slot_01",
		main._save_compatibility).document
	_check(saved_document.payload.view.map_mode == Mode.POPULATION_CHANGE, "save records the new mode ID")
	var invalid_view := saved_document.duplicate(true)
	invalid_view.payload.view.map_mode = 4
	_check(SaveValidator.validate_document(invalid_view).error == "INVALID_VIEW_STATE", "unknown mode ID is rejected")
	var control_mode_view := saved_document.duplicate(true)
	control_mode_view.payload.view.map_mode = Mode.TERRITORIAL_CONTROL
	_check(SaveValidator.validate_document(control_mode_view).success,
		"save validator accepts the territorial-control map mode")
	selector.get_mode_button(Mode.ADMINISTRATIVE).pressed.emit()
	main.simulation_engine.step()
	panel.open_menu()
	panel._slot_rows["slot_01"].load.pressed.emit()
	_check(panel._confirm.visible, "manual load asks for confirmation")
	panel._confirm.get_ok_button().pressed.emit()
	_check(main.simulation_engine.get_step_index() == saved_step,
		"manual load restores the saved campaign")
	_check(main.map_mode_controller.get_current_mode() == Mode.POPULATION_CHANGE
			and legend._period_label.text == "Styczeń 2025\n01.01.2025 – 31.01.2025"
		and changes._effects.is_empty(), "load restores the saved comparison, without report effects")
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
	for speed_button: Button in [top._slower, top._faster]:
		_check(speed_button.disabled, "menu disables TopBar speed buttons")
	top._faster.pressed.emit()
	top._slower.pressed.emit()
	top._step.pressed.emit()
	top._pause.pressed.emit()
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
	await _test_save_overwrite_flow(panel, main, viewport)
	await _test_named_save_catalog(panel, main, viewport)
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


func _test_save_overwrite_flow(panel, main, viewport: SubViewport) -> void:
	var repository = panel._service.repository
	var engine = main.simulation_engine
	var clock = panel._clock
	var compatibility: Dictionary = main._save_compatibility
	var original_viewport_size: Vector2i = viewport.size
	var country_id: String = engine.get_country_id()
	clock.set_paused(true)
	var other_slots := ["slot_02", "slot_03", "quicksave"]
	var other_metadata := {}
	for slot: String in other_slots:
		_check(panel._service.save(slot, engine, clock, "Untouched " + slot,
			compatibility).success, "prepare independent campaign in " + slot)
		other_metadata[slot] = repository.slot_metadata(slot)
	var state_a: Dictionary = engine.export_save_state()
	var date_a: String = engine.get_current_date()
	_check(panel._service.save("slot_01", engine, clock, "Campaign A", compatibility).success,
		"save the original campaign to the occupied slot fixture")
	var existing_regions := []
	for investment: Dictionary in engine.get_active_investments(country_id):
		existing_regions.append(investment.get("region_id", ""))
	var investment_region := ""
	for candidate: String in engine.get_active_region_ids():
		if candidate not in existing_regions:
			investment_region = candidate
			break
	_check(not investment_region.is_empty(), "replacement fixture has a free region for a new construction")
	var started: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": investment_region, "scale": "SMALL"}) if not investment_region.is_empty() else {"success": false}
	_check(started.get("success", false), "prepare a replacement campaign with active construction")
	if started.get("success", false):
		for _day in 3:
			engine.step()
	var expected_b_state: Dictionary = engine.export_save_state()
	var expected_b_date: String = engine.get_current_date()
	var expected_b_budget: int = engine.get_investment_budget(country_id)
	var expected_b_investments: Array = engine.get_active_investments(country_id)
	_check(expected_b_date != date_a and not expected_b_investments.is_empty(),
		"replacement fixture has a later date and construction progress")

	panel._line_edit.text = ""
	var escape_release := InputEventKey.new()
	escape_release.keycode = KEY_ESCAPE
	escape_release.pressed = false
	viewport.push_input(escape_release)
	await process_frame
	panel.open_menu()
	await process_frame
	_check(panel._line_edit.has_focus(), "opening the save menu focuses the campaign name field")
	viewport.size = Vector2i(1600, 900)
	await process_frame
	_capture_overwrite_screenshot(panel, "save-menu.png")
	panel._slot_rows["slot_01"].save.pressed.emit()
	_check(not panel._confirm.visible and panel._status.text == "Wpisz nazwę kampanii."
		and panel._line_edit.has_focus(),
		"blank campaign name explains the blocked save and returns keyboard focus to the field")
	_check(repository.slot_metadata("slot_01").main_metadata.save_name == "Campaign A",
		"blank name does not replace the existing campaign")

	panel._line_edit.text = "Cancelled campaign"
	panel._slot_rows["slot_01"].save.pressed.emit()
	_check(panel._confirm.visible and panel._confirm.dialog_text.contains("Campaign A")
		and panel._confirm.dialog_text.contains(date_a)
		and panel._confirm.get_ok_button().has_focus(),
		"overwrite confirmation identifies the save name and date being replaced")
	await process_frame
	_capture_overwrite_screenshot(panel._confirm, "overwrite-confirmation.png")
	panel._confirm.get_cancel_button().pressed.emit()
	await process_frame
	_check(not panel._confirm.visible and panel._line_edit.has_focus()
		and repository.slot_metadata("slot_01").main_metadata.save_name == "Campaign A",
		"Cancel returns focus to the name field and keeps the old campaign available")
	panel._line_edit.text = "Escape cancelled campaign"
	panel._slot_rows["slot_01"].save.pressed.emit()
	_check(panel.handle_escape() and not panel._confirm.visible
		and repository.slot_metadata("slot_01").main_metadata.save_name == "Campaign A",
		"Escape cancels the overwrite confirmation without changing the old campaign")

	panel._line_edit.text = "Campaign B"
	panel._slot_rows["slot_01"].save.pressed.emit()
	_check(panel._confirm.visible, "named overwrite asks for confirmation")
	panel._confirm.get_ok_button().pressed.emit()
	await process_frame
	var replaced: Dictionary = repository.read_slot_candidates("slot_01", compatibility)
	_check(replaced.main.success and replaced.backup.success
		and replaced.main.document.metadata.save_name == "Campaign B"
		and replaced.main.document.metadata.game_date == expected_b_date
		and replaced.main.document.payload.simulation == expected_b_state,
		"confirmed overwrite writes the changed campaign state")
	_check(clock.is_paused(), "manual overwrite succeeds while the campaign is paused")
	_check(replaced.backup.document.metadata.save_name == "Campaign A"
		and replaced.backup.document.metadata.game_date == date_a
		and replaced.backup.document.payload.simulation == state_a,
		"confirmed overwrite keeps the previous campaign in .bak")
	panel._confirm.get_ok_button().pressed.emit()
	var after_repeat: Dictionary = repository.read_slot_candidates("slot_01", compatibility)
	_check(after_repeat.main.document.metadata.save_name == "Campaign B"
		and after_repeat.backup.document.metadata.save_name == "Campaign A",
		"a repeated confirmation callback cannot overwrite the backup again")

	engine.step()
	await process_frame
	panel._slot_rows["slot_01"].load.pressed.emit()
	_check(panel._confirm.visible, "loading the replacement campaign asks for confirmation")
	panel._confirm.get_ok_button().pressed.emit()
	await process_frame
	_check(engine.get_current_date() == expected_b_date
		and engine.get_investment_budget(country_id) == expected_b_budget
		and engine.get_active_investments(country_id) == expected_b_investments,
		"reading Campaign B restores the date, budget and construction progress")

	panel.open_menu()
	var temporary_path := ProjectSettings.globalize_path(repository.slot_path("slot_01") + ".tmp")
	_check(DirAccess.make_dir_absolute(temporary_path) == OK,
		"prepare a controlled temporary-file failure without touching player saves")
	panel._line_edit.text = "Campaign C"
	panel._slot_rows["slot_01"].save.pressed.emit()
	if panel._confirm.visible:
		panel._confirm.get_ok_button().pressed.emit()
	_check(panel._status.text == "Nie udało się zapisać gry: błąd zapisu."
		and repository.slot_metadata("slot_01").main_metadata.save_name == "Campaign B",
		"write failure is distinct from name validation and preserves Campaign B")
	await process_frame
	_capture_overwrite_screenshot(panel, "write-error.png")
	var after_failure: Dictionary = repository.read_slot_candidates("slot_01", compatibility)
	_check(after_failure.main.success and after_failure.backup.success
		and after_failure.main.document.metadata.save_name == "Campaign B"
		and after_failure.backup.document.metadata.save_name == "Campaign A",
		"failed overwrite leaves the main campaign and its backup accessible")
	for slot: String in other_slots:
		var current: Dictionary = repository.slot_metadata(slot)
		_check(current.main_metadata == other_metadata[slot].main_metadata
			and current.backup_metadata == other_metadata[slot].backup_metadata,
			"overwrite attempt leaves " + slot + " unchanged")
	DirAccess.remove_absolute(temporary_path)
	viewport.size = original_viewport_size


func _capture_overwrite_screenshot(source: Viewport, filename: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var absolute_directory := ProjectSettings.globalize_path("res://artifacts/pr-86-save-catalog")
	var directory_error := DirAccess.make_dir_recursive_absolute(absolute_directory)
	_check(directory_error == OK or directory_error == ERR_ALREADY_EXISTS,
		"create save overwrite screenshot directory")
	if directory_error != OK and directory_error != ERR_ALREADY_EXISTS:
		return
	var texture := source.get_texture()
	if texture == null:
		return
	var image := texture.get_image()
	_check(image.save_png(absolute_directory.path_join(filename)) == OK,
		"save overwrite UI screenshot " + filename)


func _capture_save_catalog_screenshot(viewport: SubViewport, panel: Window, filename: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var background_texture: ViewportTexture = viewport.get_texture()
	var panel_texture: ViewportTexture = panel.get_texture()
	if background_texture == null or panel_texture == null:
		_check(false, "render full-screen save catalog screenshot " + filename)
		return
	var image: Image = background_texture.get_image()
	var popup: Image = panel_texture.get_image()
	var position := Vector2i((image.get_width() - popup.get_width()) / 2,
		(image.get_height() - popup.get_height()) / 2)
	image.blend_rect(popup, Rect2i(Vector2i.ZERO, popup.get_size()), position)
	var absolute_directory := ProjectSettings.globalize_path("res://artifacts/pr-86-save-catalog")
	var directory_error := DirAccess.make_dir_recursive_absolute(absolute_directory)
	_check(directory_error == OK or directory_error == ERR_ALREADY_EXISTS,
		"create full-screen save catalog screenshot directory")
	_check(image.get_size() == viewport.size
		and image.save_png(absolute_directory.path_join(filename)) == OK,
		"save full-screen save catalog screenshot " + filename)


func _test_named_save_catalog(panel, main, viewport: SubViewport) -> void:
	var repository = panel._service.repository
	var legacy_save: Dictionary = panel._save("slot_01", true)
	_check(legacy_save.get("success", false)
		and repository.find_save("legacy-slot_01").get("available", false),
		"legacy slot is available under its catalog ID before save-before-load protection")
	panel.open_menu(false, "slot_01")
	var protected_legacy_row: Dictionary = panel._record_rows.get("legacy-slot_01", {})
	var protected_legacy_delete: Button = protected_legacy_row.get("delete")
	_check(protected_legacy_delete != null and protected_legacy_delete.disabled,
		"save-before-load disables delete for the protected legacy catalog ID")
	if protected_legacy_delete != null:
		protected_legacy_delete.pressed.emit()
	_check(not panel._confirm.visible and repository.find_save("legacy-slot_01").get("available", false),
		"protected legacy campaign remains after a direct delete request")
	var name := "Polska — #86"
	if panel.visible:
		panel.hide_menu()
		await process_frame
	panel.open_menu()
	panel._line_edit.text = name
	var create_button: Button = panel.find_child("CreateNamedSaveButton", true, false)
	create_button.pressed.emit()
	var first_records: Array[Dictionary] = repository.list_saves("manual")
	var named_records: Array[Dictionary] = first_records.filter(
		func(record: Dictionary) -> bool:
			return record.get("save_name", "") == name)
	_check(named_records.size() == 1 and panel._record_rows.has(named_records[0].save_id),
		"visible create action adds a named campaign to the manual catalog")
	if named_records.is_empty():
		return
	var first_id := str(named_records[0].save_id)
	var first_row: Dictionary = panel._record_rows[first_id]
	_check(first_row.title.text == name and first_row.details.text.contains("data gry")
		and first_row.thumbnail.texture != null,
		"catalog row shows campaign metadata and a saved or fallback thumbnail")
	panel._line_edit.text = name
	create_button.pressed.emit()
	var duplicates: Array[Dictionary] = repository.list_saves("manual").filter(
		func(record: Dictionary) -> bool:
			return record.get("save_name", "") == name)
	_check(duplicates.size() == 2 and duplicates[0].save_id != duplicates[1].save_id,
		"manual save catalog accepts duplicate display names with separate stable IDs")

	panel._line_edit.text = "Polska — nadpisana #86"
	first_row = panel._record_rows[first_id]
	first_row.overwrite.pressed.emit()
	_check(panel._confirm.visible and panel._confirm.dialog_text.contains(name),
		"overwriting a named campaign asks which existing save will be replaced")
	panel._confirm.get_cancel_button().pressed.emit()
	await process_frame
	_check(not panel._confirm.visible and repository.find_save(first_id).save_name == name,
		"canceling named overwrite preserves the original save")
	first_row = panel._record_rows[first_id]
	first_row.overwrite.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	var overwritten: Dictionary = repository.find_save(first_id)
	_check(overwritten.get("save_name", "") == "Polska — nadpisana #86"
		and overwritten.get("backup_available", false),
		"confirmed named overwrite preserves a valid backup")

	var duplicate_id := ""
	for record in duplicates:
		if str(record.save_id) != first_id:
			duplicate_id = str(record.save_id)
	var duplicate_thumbnail := ProjectSettings.globalize_path(repository.thumbnail_path(duplicate_id))
	if FileAccess.file_exists(duplicate_thumbnail):
		DirAccess.remove_absolute(duplicate_thumbnail)
	panel._refresh_slots()
	var duplicate_row: Dictionary = panel._record_rows.get(duplicate_id, {})
	_check(not duplicate_row.is_empty()
		and duplicate_row.thumbnail.tooltip_text.contains("zastępczego"),
		"missing campaign thumbnail displays a labeled fallback")

	panel.open_menu()
	viewport.size = Vector2i(1600, 900)
	await process_frame
	_capture_save_catalog_screenshot(viewport, panel, "manual-save-catalog-1600.png")
	viewport.size = Vector2i(1920, 1080)
	await process_frame
	_capture_save_catalog_screenshot(viewport, panel, "manual-save-catalog-1920.png")

	duplicate_row = panel._record_rows.get(duplicate_id, {})
	duplicate_row.delete.pressed.emit()
	_check(panel._confirm.visible and panel._confirm.dialog_text.contains(name),
		"deleting a named campaign asks for confirmation")
	panel._confirm.get_cancel_button().pressed.emit()
	await process_frame
	_check(not panel._confirm.visible and not repository.find_save(duplicate_id).is_empty(),
		"canceling named deletion leaves the save on disk")
	duplicate_row = panel._record_rows.get(duplicate_id, {})
	duplicate_row.delete.pressed.emit()
	panel._confirm.get_ok_button().pressed.emit()
	_check(repository.find_save(duplicate_id).is_empty(),
		"confirmed named deletion removes only the selected campaign")
	await _test_monthly_autosave_lifecycle(panel, main, viewport)


func _test_monthly_autosave_lifecycle(panel, main, viewport: SubViewport) -> void:
	const QUICK_SAVE_ID := "legacy-quicksave"
	var service = panel._service
	var original_repository = service.repository
	var engine = main.simulation_engine
	var runner = main.simulation_runner
	var clock = runner.clock
	var runner_was_processing: bool = runner.is_processing()
	clock.set_paused(true)
	runner.set_process(false)
	var country_id: String = engine.get_country_id()
	var existing_investments: Array = engine.get_active_investments(country_id)
	var days_to_finish := 0
	for investment: Dictionary in existing_investments:
		days_to_finish = maxi(days_to_finish,
			int(investment.get("duration_days", 0)) - int(investment.get("completed_days", 0)))
	for _day in days_to_finish:
		var cleanup_step: Dictionary = clock.advance_one_day()
		if not cleanup_step.get("success", false):
			_check(false, "monthly autosave fixture finishes previous investments")
			service.repository = original_repository
			runner.set_process(runner_was_processing)
			return
		await process_frame
	while not engine.get_current_date().ends_with("-15"):
		var normalization_step: Dictionary = clock.advance_one_day()
		if not normalization_step.get("success", false):
			_check(false, "monthly autosave fixture reaches the middle of a month")
			service.repository = original_repository
			runner.set_process(runner_was_processing)
			return
		await process_frame

	var monthly_repository := Repository.new(str(original_repository.directory).path_join("monthly-lifecycle"))
	service.repository = monthly_repository
	var active_regions := {}
	for investment: Dictionary in engine.get_active_investments(country_id):
		active_regions[str(investment.get("region_id", ""))] = true
	var investment_region := ""
	for candidate: String in engine.get_active_region_ids():
		if not active_regions.has(candidate):
			investment_region = candidate
			break
	var started: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": investment_region, "scale": "LARGE"}) if not investment_region.is_empty() else {"success": false}
	_check(started.get("success", false), "monthly autosave lifecycle has an active long investment")
	if not started.get("success", false):
		service.repository = original_repository
		runner.set_process(runner_was_processing)
		return

	clock.set_speed(2)
	var manual_result: Dictionary = service.save_named("", engine, clock, "Manual #145",
		main._save_compatibility, {}, true)
	var manual_id := str(manual_result.get("save_id", ""))
	var manual_state: Dictionary = engine.export_save_state()
	var manual_budget: int = engine.get_investment_budget(country_id)
	var manual_investments: Array = engine.get_active_investments(country_id)
	_check(manual_result.get("success", false) and not manual_id.is_empty()
		and manual_investments.size() >= 1 and manual_investments[0].completed_days == 0,
		"manual snapshot captures the budget and an active investment before time advances")

	var days_to_close := _days_until_month_close(engine)
	clock.set_paused(false)
	var partial_update := _advance_clock_days(clock, float(days_to_close) / 2.0)
	clock.set_paused(true)
	await process_frame
	var quick_result: Dictionary = service.save("quicksave", engine, clock, "Quick #145",
		main._save_compatibility, {}, true)
	var quick_state: Dictionary = engine.export_save_state()
	var quick_budget: int = engine.get_investment_budget(country_id)
	var quick_investments: Array = engine.get_active_investments(country_id)
	var quick_day := int(engine.get_current_date().split("-")[2])
	_check(partial_update.get("success", false) and quick_day >= 15
		and quick_result.get("success", false) and quick_investments[0].completed_days > 0,
		"quick save captures a paused mid-month investment after the player pauses and resumes time")

	await _load_save_from_catalog(panel, main, QUICK_SAVE_ID, quick_state, quick_budget,
		quick_investments, "quick save reloads the mid-month checkpoint without a restart")
	var first_run: Array[Dictionary] = await _advance_months_and_check_autosaves(
		main, monthly_repository, 3, "resumed quick save")
	_check(first_run.size() == 3, "three resumed month closures each create one autosave")

	var autosaves_before_failure: Array[Dictionary] = monthly_repository.list_saves("autosave")
	service.repository = FailingAutosaveRepository.new()
	_check(service.repository != null, "monthly failure fixture rejects the repository write")
	clock.set_paused(false)
	var failed_close: Dictionary = _advance_to_month_close(engine, clock)
	clock.set_paused(true)
	await process_frame
	var preserved_after_failure: Array[Dictionary] = monthly_repository.list_saves("autosave")
	var every_previous_autosave_preserved := preserved_after_failure.size() == autosaves_before_failure.size()
	for record in autosaves_before_failure:
		every_previous_autosave_preserved = every_previous_autosave_preserved \
			and preserved_after_failure.any(func(candidate: Dictionary) -> bool:
				return candidate.save_id == record.save_id and candidate.available)
	_check(failed_close.get("success", false) and every_previous_autosave_preserved
		and not main._month_autosave_pending,
		"failed monthly autosave preserves all previous files and clears the pending month")
	_check(main.status.is_warning() and main.status._message.text.contains("FILE_WRITE_FAILED")
		and main.status._message.tooltip_text.contains("write_verify"),
		"failed monthly autosave shows its error code and write/verify stage")
	service.repository = monthly_repository
	clock.set_paused(false)
	var retry_close: Dictionary = _advance_to_month_close(engine, clock)
	clock.set_paused(true)
	await process_frame
	var after_retry: Array[Dictionary] = monthly_repository.list_saves("autosave")
	_check(retry_close.get("success", false)
		and after_retry.size() == preserved_after_failure.size() + 1
		and not main._month_autosave_pending,
		"the month after a failed write creates one new autosave")

	panel.open_menu()
	await process_frame
	_check(panel._record_rows.has(manual_id) and panel._record_rows.has(QUICK_SAVE_ID)
		and first_run.size() == 3 and panel._record_rows.has(first_run[0].save_id),
		"manual, quick and automatic saves are visible together in the live catalog")
	await _capture_monthly_autosave_screenshots(viewport, panel)

	await _load_save_from_catalog(panel, main, manual_id, manual_state, manual_budget,
		manual_investments, "manual save reloads its own date, budget and investment progress")
	await _load_save_from_catalog(panel, main, QUICK_SAVE_ID, quick_state, quick_budget,
		quick_investments, "quick save reloads its own date, budget and investment progress")
	var first_auto_state: Dictionary = first_run[0].state
	await _load_save_from_catalog(panel, main, str(first_run[0].save_id), first_auto_state,
		int(first_run[0].budget), first_run[0].investments,
		"autosave reloads its own monthly snapshot")
	await _load_save_from_catalog(panel, main, QUICK_SAVE_ID, quick_state, quick_budget,
		quick_investments, "mid-month quick save can be loaded again to replay the same boundaries")
	var second_run: Array[Dictionary] = await _advance_months_and_check_autosaves(
		main, monthly_repository, 3, "replayed quick save")
	_check(second_run.size() == 3 and monthly_repository.list_saves("autosave").size() == 7,
		"loading the same mid-month snapshot repeats three later closes without missed or duplicate saves")
	for record in second_run:
		_check(not str(record.get("game_date", "")).is_empty() and record.get("available", false),
			"replayed monthly autosave is valid and catalogued at " + str(record.get("game_date", "")))

	await _load_save_from_catalog(panel, main, QUICK_SAVE_ID, quick_state, quick_budget,
		quick_investments, "event jump starts from the same paused mid-month checkpoint")
	var ids_before_event := {}
	for record in monthly_repository.list_saves("autosave"):
		ids_before_event[record.save_id] = true
	var event_month_closes := {"count": 0}
	var count_event_month := func(_summary: Dictionary) -> void: event_month_closes.count += 1
	engine.month_closed.connect(count_event_month)
	runner._toggle_event_scroll()
	var event_frames := 0
	var event_saved_count := 0
	var rotation_checked := false
	var observed_event_ids := ids_before_event.duplicate()
	while runner._event_active and event_frames < 100:
		var closes_before_frame: int = event_month_closes.count
		runner._process(0.0)
		await process_frame
		event_frames += 1
		var records_after_frame: Array[Dictionary] = monthly_repository.list_saves("autosave")
		var added_this_frame: Array[Dictionary] = records_after_frame.filter(
			func(record: Dictionary) -> bool: return not observed_event_ids.has(record.save_id))
		var closes_this_frame: int = event_month_closes.count - closes_before_frame
		_check(closes_this_frame <= 1 and added_this_frame.size() == closes_this_frame,
			"one rendered event-scroll frame creates one autosave per crossed month")
		event_saved_count += added_this_frame.size()
		for record in records_after_frame:
			observed_event_ids[record.save_id] = true
		if event_saved_count == 4 and not rotation_checked:
			rotation_checked = true
			_check(records_after_frame.size() == Repository.AUTOSAVE_LIMIT
				and monthly_repository.find_save(manual_id).get("available", false)
				and monthly_repository.find_save(QUICK_SAVE_ID).get("available", false),
				"the eleventh successful monthly save keeps ten autosaves and the manual and quick saves")
	await process_frame
	engine.month_closed.disconnect(count_event_month)
	var after_event: Array[Dictionary] = monthly_repository.list_saves("autosave")
	_check(not runner._event_active and clock.is_paused() and event_month_closes.count >= 5
		and event_saved_count == event_month_closes.count,
		"event scrolling writes exactly one autosave for each month boundary it passes")
	_check(after_event.size() == Repository.AUTOSAVE_LIMIT
		and monthly_repository.find_save(manual_id).get("available", false)
		and monthly_repository.find_save(QUICK_SAVE_ID).get("available", false),
		"event-scroll autosaves stay within the ten-save limit and preserve manual and quick saves")
	_check(_catalog_document(monthly_repository, manual_id).checksum.value == manual_result.document.checksum.value
		and _catalog_document(monthly_repository, QUICK_SAVE_ID).checksum.value == quick_result.document.checksum.value,
		"autosave rotation leaves the manual and quick save bytes unchanged")

	await _load_save_from_catalog(panel, main, manual_id, manual_state, manual_budget,
		manual_investments, "rotated catalog still loads the manual snapshot")
	await _load_save_from_catalog(panel, main, QUICK_SAVE_ID, quick_state, quick_budget,
		quick_investments, "rotated catalog still loads the quick snapshot")
	var latest_auto: Dictionary = after_event[0]
	var latest_auto_document: Dictionary = _catalog_document(monthly_repository, str(latest_auto.save_id))
	var latest_auto_state: Dictionary = latest_auto_document.payload.simulation
	var latest_auto_investments: Array = latest_auto_state.get("orders", []).duplicate(true)
	latest_auto_investments.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		return str(left.get("region_id", "")) < str(right.get("region_id", "")))
	await _load_save_from_catalog(panel, main, str(latest_auto.save_id),
		latest_auto_state, int(latest_auto_state.budget_pln), latest_auto_investments,
		"rotated catalog loads its newest automatic snapshot")

	if panel.visible:
		panel.hide_menu()
		await process_frame
	service.repository = original_repository
	runner.set_process(runner_was_processing)


func _advance_months_and_check_autosaves(main, repository, count: int, label: String) -> Array[Dictionary]:
	var engine = main.simulation_engine
	var clock = main.simulation_runner.clock
	var created_records: Array[Dictionary] = []
	var initial_count: int = repository.list_saves("autosave").size()
	for month_index in count:
		clock.set_paused(false)
		var pause_after_days := minf(1.5, float(_days_until_month_close(engine)) / 2.0)
		var partial_update := _advance_clock_days(clock, pause_after_days)
		clock.set_paused(true)
		await process_frame
		var before: Array[Dictionary] = repository.list_saves("autosave")
		_check(partial_update.get("success", false)
			and before.size() == initial_count + created_records.size(),
			label + " pause before month close does not add an autosave")
		clock.set_paused(false)
		var boundary: Dictionary = _advance_to_month_close(engine, clock)
		clock.set_paused(true)
		var expected_state: Dictionary = engine.export_save_state()
		var expected_budget: int = engine.get_investment_budget(engine.get_country_id())
		var expected_investments: Array = engine.get_active_investments(engine.get_country_id())
		await process_frame
		var after: Array[Dictionary] = repository.list_saves("autosave")
		var before_ids := {}
		for record in before:
			before_ids[record.save_id] = true
		var added: Array[Dictionary] = after.filter(func(record: Dictionary) -> bool:
			return not before_ids.has(record.save_id))
		var valid_snapshot := false
		var saved_file_exists := false
		var catalog_load_available := false
		if added.size() == 1:
			var document: Dictionary = _catalog_document(repository, str(added[0].save_id))
			valid_snapshot = not document.is_empty() \
				and document.payload.simulation == expected_state \
				and document.metadata.game_date == engine.get_current_date() \
				and document.payload.clock.paused
			saved_file_exists = FileAccess.file_exists(ProjectSettings.globalize_path(str(added[0].path)))
			main._save_panel._refresh_catalog()
			var row: Dictionary = main._save_panel._record_rows.get(str(added[0].save_id), {})
			var load_button: Button = row.get("load")
			catalog_load_available = load_button != null and not load_button.disabled
		_check(boundary.get("success", false) and boundary.get("steps", 0) >= 1
			and after.size() == before.size() + 1 and added.size() == 1 and valid_snapshot
			and saved_file_exists and catalog_load_available
			and not main._month_autosave_pending,
			label + " month %d saves one post-clock file (%s) and exposes it in the live catalog" % [
				month_index + 1, engine.get_current_date()])
		if added.size() == 1:
			print("Monthly autosave date: %s" % str(added[0].game_date))
			created_records.append({"save_id": added[0].save_id, "game_date": added[0].game_date,
				"available": added[0].available, "state": expected_state,
				"budget": expected_budget, "investments": expected_investments})
	return created_records


func _advance_to_month_close(engine, clock) -> Dictionary:
	var before_date: String = engine.get_current_date()
	var state: Dictionary = clock.export_save_state()
	var day_usec: int = int(state.get("day_usec", 0))
	if day_usec < 1 or clock.get_days_per_second() <= 0.0:
		return {"success": false, "steps": 0}
	var accumulated: float = float(clock.get_accumulated_usec()) + float(clock.get_fractional_usec())
	var days_to_close: float = float(_days_until_month_close(engine)) - accumulated / float(day_usec)
	var update: Dictionary = _advance_clock_days(clock, days_to_close)
	var parts: PackedStringArray = engine.get_current_date().split("-")
	var before_parts: PackedStringArray = before_date.split("-")
	return {"success": update.get("success", false)
		and (parts[0] != before_parts[0] or parts[1] != before_parts[1])
		and int(parts[2]) == 1, "steps": update.get("steps", 0), "date": engine.get_current_date()}


func _advance_clock_days(clock, days: float) -> Dictionary:
	if days < 0.0 or clock.get_days_per_second() <= 0.0:
		return {"success": false, "steps": 0}
	var result: Dictionary = clock.advance(days / float(clock.get_days_per_second()))
	var steps := int(result.get("steps", 0))
	if not result.get("success", false):
		return {"success": false, "steps": steps}
	var day_usec: int = int(clock.export_save_state().get("day_usec", 0))
	for _attempt in 32:
		if day_usec < 1 or clock.get_accumulated_usec() < day_usec:
			break
		var catch_up: Dictionary = clock.advance(0.0)
		if not catch_up.get("success", false):
			return {"success": false, "steps": steps}
		steps += int(catch_up.get("steps", 0))
	return {"success": true, "steps": steps}


func _days_until_month_close(engine) -> int:
	var parts: PackedStringArray = engine.get_current_date().split("-")
	return DomainDate.days_in_month(int(parts[0]), int(parts[1])) - int(parts[2]) + 1


func _catalog_document(repository, save_id: String) -> Dictionary:
	var record: Dictionary = repository.find_save(save_id)
	if record.is_empty() or not record.get("available", false):
		return {}
	var candidates: Dictionary = repository.read_path_candidates(str(record.path))
	if not candidates.get("success", false):
		return {}
	var main: Dictionary = candidates.get("main", {})
	if not main.get("success", false):
		main = candidates.get("backup", {})
	return main.get("document", {}) if main.get("success", false) else {}


func _load_save_from_catalog(panel, main, save_id: String, expected_state: Dictionary,
		expected_budget: int, expected_investments: Array, label: String) -> void:
	if panel.visible:
		panel.hide_menu()
		await process_frame
	panel.open_menu()
	await process_frame
	var row: Dictionary = panel._record_rows.get(save_id, {})
	var load_button: Button = row.get("load")
	_check(not row.is_empty() and load_button != null and not load_button.disabled,
		label + " is visible and available in the catalog")
	if load_button == null or load_button.disabled:
		return
	load_button.pressed.emit()
	_check(panel._confirm.visible, label + " requests confirmation through its catalog row")
	if panel._confirm.visible:
		panel._confirm.get_ok_button().pressed.emit()
	await process_frame
	var engine = main.simulation_engine
	var country_id: String = engine.get_country_id()
	_check(engine.export_save_state() == expected_state
		and engine.get_current_date() == str(expected_state.get("current_date", ""))
		and engine.get_investment_budget(country_id) == expected_budget
		and engine.get_active_investments(country_id) == expected_investments,
		label + " restores the exact date, budget and investment progress")


func _capture_monthly_autosave_screenshots(viewport: SubViewport, panel: Window) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var scroll_node = panel.find_child("SaveCatalogScroll", true, false)
	for screenshot_index in 2:
		var size: Vector2i = Vector2i(1600, 900) if screenshot_index == 0 else Vector2i(1920, 1080)
		if scroll_node is ScrollContainer:
			var scroll: ScrollContainer = scroll_node
			scroll.scroll_vertical = 0 if screenshot_index == 0 else int(scroll.get_v_scroll_bar().max_value)
		viewport.size = size
		await process_frame
		await process_frame
		var background_texture: ViewportTexture = viewport.get_texture()
		var panel_texture: ViewportTexture = panel.get_texture()
		if background_texture == null or panel_texture == null:
			_check(false, "render monthly autosave catalog at %dx%d" % [size.x, size.y])
			continue
		var image: Image = background_texture.get_image()
		var popup: Image = panel_texture.get_image()
		var position := Vector2i((image.get_width() - popup.get_width()) / 2,
			(image.get_height() - popup.get_height()) / 2)
		image.blend_rect(popup, Rect2i(Vector2i.ZERO, popup.get_size()), position)
		var absolute_directory := ProjectSettings.globalize_path("res://artifacts/pr-145-monthly-autosaves")
		var directory_error := DirAccess.make_dir_recursive_absolute(absolute_directory)
		_check(directory_error == OK or directory_error == ERR_ALREADY_EXISTS,
			"create monthly autosave screenshot directory")
		_check(image.get_size() == size and image.save_png(absolute_directory.path_join(
			"autosave-catalog-%s-%dx%d.png" % ["top" if screenshot_index == 0 else "bottom", size.x, size.y])) == OK,
			"save monthly autosave catalog screenshot at %dx%d" % [size.x, size.y])
	viewport.size = Vector2i(1280, 720)
	await process_frame


func _test_zoom_label_layout(main, changes, region_id: String) -> void:
	changes.clear_reports()
	var previous_position: Vector2 = main.camera.camera_state.position
	var previous_zoom: float = main.camera.camera_state.zoom
	var panel_was_visible: bool = main.region_info_panel.visible
	var overlay_was_visible: bool = changes.visible
	main.region_info_panel.hide()
	changes.show()
	var state = main.camera.camera_state
	var anchor: Vector2 = changes.get_region_anchor(region_id)
	var target: Vector2 = state.fit_rect.get_center()
	main.camera.restore_view(target - anchor * state.base_scale * 3.2, 3.2)
	var label_definition := {region_id: {
		"text": "▲ +3 255 os.", "compact_text": "▲ +3,3 tys.", "priority": 2}}
	for zoom in [2.9, 3.0, 2.99, 3.1, 2.86, 3.2, 2.999, 3.0]:
		var zoom_value := float(zoom)
		state = main.camera.camera_state
		target = state.fit_rect.get_center()
		main.camera.restore_view(target - anchor * state.base_scale * zoom_value, zoom_value)
		await process_frame
		await process_frame
		changes.show()
		changes.set_population_labels(label_definition)
		var marker: Label = changes._population[region_id].marker
		var detailed := zoom_value > 3.15
		var expected_text := "▲ +3 255 os." if detailed else "▲ +3,3 tys."
		_check(marker.text == expected_text, "overlay switches detail at zoom %.3f" % zoom_value)
		var rects: Array[Rect2] = changes.get_label_rects()
		var size: Vector2 = marker.get_combined_minimum_size()
		_check(rects.size() == 1 and rects[0].size.is_equal_approx(size)
			and marker.size.is_equal_approx(size)
			and rects[0].position.is_equal_approx(marker.position),
			"overlay recomputes label size and collision rect at zoom %.3f" % zoom_value)
		_check(marker.text == expected_text,
			"full exact value is preserved after zoom transition at %.3f" % zoom_value)
	main.camera.restore_view(previous_position, previous_zoom)
	main.region_info_panel.visible = panel_was_visible
	main.map_mode_controller.refresh()
	changes.set_population_labels(main.map_mode_controller.get_change_labels())
	changes.visible = overlay_was_visible


func _test_zoom_collision_layout(main, changes, region_id: String) -> void:
	var second_region_id := region_id + "-collision-test"
	var first_anchor: Vector2 = changes.get_region_anchor(region_id)
	var had_second_anchor: bool = changes._anchors.has(second_region_id)
	var second_anchor: Vector2 = changes._anchors.get(second_region_id, Vector2.ZERO)
	var previous_position: Vector2 = main.camera.camera_state.position
	var previous_zoom: float = main.camera.camera_state.zoom
	var panel_was_visible: bool = main.region_info_panel.visible
	var overlay_was_visible: bool = changes.visible
	main.region_info_panel.hide()
	changes.show()
	var state = main.camera.camera_state
	var center_map: Vector2 = main.camera.screen_to_map(state.fit_rect.get_center())
	main.camera.restore_view(state.fit_rect.get_center() - center_map * state.base_scale * 3.2, 3.2)
	var label_definitions := {
		region_id: {"text": "Population increased by +3,255 people", "compact_text": "+3.3k", "priority": 2},
		second_region_id: {"text": "Population decreased by -3,264 people", "compact_text": "-3.3k", "priority": 2},
	}
	changes.set_population_labels(label_definitions)
	var markers: Array[Label] = [changes._population[region_id].marker,
		changes._population[second_region_id].marker]
	var compact_total := 0.0
	var detailed_total := 0.0
	for marker: Label in markers:
		marker.set_detail_zoom(false)
		compact_total += marker.get_combined_minimum_size().x
		marker.set_detail_zoom(true)
		detailed_total += marker.get_combined_minimum_size().x
		marker.set_detail_zoom(false)
	var compact_clearance := compact_total * 0.5 + 3.0
	var detailed_overlap := detailed_total * 0.5 + 3.0
	_check(compact_clearance < detailed_overlap,
		"detailed strings expand the horizontal collision boundary")
	var anchor_distance := (compact_clearance + detailed_overlap) * 0.5
	var screen_center: Vector2 = main.camera.camera_state.fit_rect.get_center()
	for zoom in [2.9, 3.0, 2.99, 3.1, 2.86, 3.2, 2.999, 3.0]:
		var zoom_value := float(zoom)
		state = main.camera.camera_state
		center_map = main.camera.screen_to_map(screen_center)
		main.camera.restore_view(screen_center - center_map * state.base_scale * zoom_value,
			zoom_value)
		changes.show()
		changes.set_population_labels(label_definitions)
		var first_test_anchor: Vector2 = main.camera.screen_to_map(
			screen_center - Vector2(anchor_distance * 0.5, 0.0))
		var second_test_anchor: Vector2 = main.camera.screen_to_map(
			screen_center + Vector2(anchor_distance * 0.5, 0.0))
		changes._anchors[region_id] = first_test_anchor
		changes._anchors[second_region_id] = second_test_anchor
		changes._population[region_id].anchor = first_test_anchor
		changes._population[second_region_id].anchor = second_test_anchor
		markers = [changes._population[region_id].marker,
			changes._population[second_region_id].marker]
		changes.refresh_layout()
		await process_frame
		await process_frame
		var detailed := zoom_value > 3.15
		var expected_texts := ["Population increased by +3,255 people", "Population decreased by -3,264 people"] \
			if detailed else ["+3.3k", "-3.3k"]
		for i in markers.size():
			_check(markers[i].text == expected_texts[i],
				"collision fixture text changes at zoom %.3f" % zoom_value)
		var rects: Array[Rect2] = changes.get_label_rects()
		var expected_visible_count := 2 if not detailed else 1
		var visible_count := 0
		for marker: Label in markers:
			if not marker.visible:
				continue
			visible_count += 1
			var marker_rect := Rect2(marker.position, marker.size)
			var found_rect := false
			for rect: Rect2 in rects:
				found_rect = found_rect or rect.is_equal_approx(marker_rect)
			_check(found_rect and marker.size.is_equal_approx(marker.get_combined_minimum_size()),
				"collision bounds match current text at zoom %.3f" % zoom_value)
		_check(rects.size() == expected_visible_count and visible_count == expected_visible_count,
			"collision solver shows %d labels at zoom %.3f" % [expected_visible_count, zoom_value])
		for i in rects.size():
			for j in range(i + 1, rects.size()):
				_check(not rects[i].intersects(rects[j]),
					"collision rectangles do not overlap at zoom %.3f" % zoom_value)
	main.camera.restore_view(previous_position, previous_zoom)
	changes._anchors[region_id] = first_anchor
	if had_second_anchor:
		changes._anchors[second_region_id] = second_anchor
	else:
		changes._anchors.erase(second_region_id)
	main.region_info_panel.visible = panel_was_visible
	main.map_mode_controller.refresh()
	changes.set_population_labels(main.map_mode_controller.get_change_labels())
	changes.visible = overlay_was_visible
