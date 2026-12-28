extends SceneTree

## Run with a graphical Godot using the generated scenario. The simulation
## advances through the actual clock and renders the actual main scene.
const MainScene = preload("res://scenes/main.tscn")
const Repository = preload("res://scripts/save/save_game_repository.gd")
const Mode = preload("res://scripts/map/modes/map_mode_controller.gd").Mode
const CAPTURES := "res://artifacts/pr-79-map-changes"

var _failed := 0
var _viewport := SubViewport.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var size := Vector2i(1600, 900) if "--1600" in args else Vector2i(1920, 1080)
	_viewport.size = size
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)
	var main = MainScene.instantiate()
	_viewport.add_child(main)
	await _settle()
	if not main._data_initialized or main.simulation_engine.get_active_region_ids().size() < 3:
		printerr("FAIL: generated scenario needs at least three simulated regions")
		quit(1)
		return
	var engine = main.simulation_engine
	var clock = main.simulation_runner.clock
	var ids: Array[String] = engine.get_active_region_ids()
	var top = main.get_node("TopBar")
	var overlay = main.map_change_overlay
	var selection = main.selection_controller.get_selection_state()
	var selector = main.map_mode_selector
	main.simulation_runner.set_process(false)
	if "--capture" in args:
		DirAccess.make_dir_recursive_absolute(CAPTURES)
	var save_dir := "res://.godot/map-changes-real-%d" % Time.get_ticks_usec()
	main._save_service.repository = Repository.new(save_dir)

	selector.get_mode_button(Mode.POPULATION_CHANGE).pressed.emit()
	var legend = selector.get_legend_panel()
	_check(legend._period_label.text == "Brak zamkniętego miesiąca do porównania.", "no initial comparison")
	await _capture("01-before-first-close")
	selector.get_mode_button(Mode.ADMINISTRATIVE).pressed.emit()
	for id in [ids[0], ids[1]]:
		var result: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": id, "scale": "SMALL"})
		_check(result.success, "start a project while paused")
	selection.select(ids[0])
	await _settle()
	main.region_info_panel.select_investment_tab()
	var region_scroll: ScrollContainer = main.region_management_panel.get_node("Padding/Content/ManagementTabs/Development")
	region_scroll.ensure_control_visible(main.region_info_controller._development_panel)
	await _capture("02-before-completion")
	main.region_management_panel.close_panel()
	selection.select(ids[2])
	await _settle()
	var camera_before: Vector2 = main.camera.camera_state.position
	var zoom_before: float = main.camera.camera_state.zoom
	selector.get_mode_button(Mode.ADMINISTRATIVE).grab_focus()
	var focus_before := _viewport.gui_get_focus_owner()
	top._faster.pressed.emit()
	top._faster.pressed.emit()
	var speed_before_completions: int = clock.get_speed()
	clock.set_paused(false)
	_advance(clock, 15)
	_check(main._save_service.save("slot_01", engine, clock,
		"Map effects test", main._save_compatibility, main._capture_view_state()).success,
		"save halfway through two projects")
	_advance(clock, 15)
	await _settle()
	var reports: Array = engine.get_investment_completion_reports()
	_check(reports.size() == 2 and overlay._effects.size() == 2,
		"both projects complete with separate markers (reports=%d markers=%d pending=%d)" % [
		reports.size(), overlay._effects.size(), main._pending_investment_reports.size()])
	_check(selection.get_selected_region_id() == ids[2] and main.region_info_controller.is_open()
		and main.camera.camera_state.position.is_equal_approx(camera_before)
		and is_equal_approx(main.camera.camera_state.zoom, zoom_before)
		and _viewport.gui_get_focus_owner() == focus_before and clock.get_speed() == speed_before_completions and not clock.is_paused()
		and main.map_mode_controller.get_current_mode() == Mode.ADMINISTRATIVE,
		"automatic completion preserves selection, panel, camera, focus, speed and layer (selected=%s open=%s camera=%s/%s zoom=%.3f/%.3f focus=%s/%s speed=%d paused=%s mode=%s)" % [
		selection.get_selected_region_id(), str(main.region_info_controller.is_open()),
		str(main.camera.camera_state.position), str(camera_before), main.camera.camera_state.zoom,
		zoom_before, str(_viewport.gui_get_focus_owner()), str(focus_before), clock.get_speed(),
		str(clock.is_paused()), str(main.map_mode_controller.get_current_mode())])
	clock.set_paused(true)
	await create_timer(0.3).timeout
	_check(overlay.get_label_rects().size() == 2, "both concurrent project captions fit")
	await _capture("03-concurrent-completions")
	main.region_info_panel.close_requested.emit()
	selector.get_mode_button(Mode.POPULATION_CHANGE).pressed.emit()
	_check(clock.advance_one_day().success, "close January while paused")
	await _settle()
	var period_text: String = legend._period_label.text
	_check(period_text == "Styczeń 2025\n01.01.2025 – 31.01.2025", "January period after first close")
	_check(overlay._effects.size() == 2, "active effects survive switching the layer and closing the month")
	await _capture("04-population-and-investments")
	var continuous: Dictionary = engine.export_save_state()
	_check(main._save_service.save("slot_02", engine, clock,
		"Closed January", main._save_compatibility, main._capture_view_state()).success,
		"save population-change view after January")
	await create_timer(overlay.LIFETIME_SECONDS, true, false, true).timeout
	_check(overlay._effects.is_empty() and not main._investment_notice_scroll.visible
		and top.get_navigation_item_button(301).visible, "effects expire in pause and history stays accessible")
	await _capture("05-population-month")
	await _capture_zoom_label_threshold(main, overlay, main.map_mode_controller.get_change_labels())
	if reports.size() == 2:
		top.get_navigation_item_button(301).pressed.emit()
		main._event_journal_panel.select_report(reports[0].report_id)
		await _capture("06-historical-report")
		main._event_journal_panel._show_region_button.pressed.emit()
		await create_timer(0.3).timeout
		_check(selection.get_selected_region_id() == reports[0].region_id
			and main.region_info_controller.is_open() and overlay._effects.has(reports[0].report_id)
			and overlay.get_label_rects().size() > 0, "chosen historical report reveals region and replays its own marker")
		await _capture("07-show-region")
		var anchor: Vector2 = overlay.get_region_anchor(reports[0].region_id)
		main.camera.zoom_at(main.camera.map_to_screen(anchor), 1.65)
		main.camera._process(2.0)
		main.camera.pan_by(Vector2(30, 0))
		await _settle()
		_check(main.camera.get_visible_map_rect().has_point(anchor), "region remains in view after zoom and pan")
		_check(overlay._effects[reports[0].report_id].marker.visible, "historical marker follows the camera")
		await _capture("08-zoomed-with-region-panel")

	var restored: Dictionary = main._save_service.restore("slot_01", engine, clock, main._save_compatibility)
	_check(restored.success, "restore both active projects")
	if restored.success:
		main._restore_view_state(restored.view)
		_check(overlay._effects.is_empty(), "load clears effects from the previous campaign")
		await _settle()
		main.camera.zoom_at(main.camera.size / 2.0, 16.0)
		main.camera._process(2.0)
		main.camera.pan_by(Vector2(-100000, -100000))
		var remote_anchor: Vector2 = overlay.get_region_anchor(ids[0])
		var remote_view: Rect2 = main.camera.get_visible_map_rect()
		_check(not remote_view.has_point(remote_anchor), "first project is outside the viewport")
		clock.set_paused(false)
		_advance(clock, 16)
		_check(engine.export_save_state() == continuous, "mid-project reload matches continuous run including both costs")
		_check(main.camera.get_visible_map_rect().is_equal_approx(remote_view) and top.get_navigation_item_button(301).visible,
			"offscreen completion preserves the view and can be found through history")
	restored = main._save_service.restore("slot_02", engine, clock, main._save_compatibility)
	_check(restored.success, "restore save after January close")
	if restored.success:
		main._restore_view_state(restored.view)
		_check(legend._period_label.text == period_text
			and main.map_mode_controller.get_current_mode() == Mode.POPULATION_CHANGE
			and overlay._effects.is_empty(), "load restores comparison and report history without replay")

	_viewport.queue_free()
	await process_frame
	for file in DirAccess.get_files_at(save_dir):
		DirAccess.remove_absolute(save_dir.path_join(file))
	DirAccess.remove_absolute(save_dir)
	print("Map changes real %s: %d failed" % [str(size), _failed])
	quit(0 if _failed == 0 else 1)


func _advance(clock, days: int) -> void:
	for day in days:
		var result: Dictionary = clock.advance(1.0 / float(clock.get_days_per_second()))
		_check(result.success and result.steps == 1, "one simulation day at 4x")


func _capture(name: String) -> void:
	await _settle()
	var main = _viewport.get_child(0)
	var area := Rect2(Vector2.ZERO, main.camera.size)
	for rect: Rect2 in main.map_change_overlay.get_label_rects():
		_check(area.encloses(rect), "map label fits the viewport in " + name)
		for excluded: Rect2 in main.get_map_exclusion_rects():
			_check(not excluded.intersects(rect), "map label clears HUD in " + name)
	if "--capture" not in OS.get_cmdline_user_args():
		return
	await RenderingServer.frame_post_draw
	var path := "%s/%s-%dx%d.png" % [CAPTURES, name, _viewport.size.x, _viewport.size.y]
	_check(_viewport.get_texture().get_image().save_png(path) == OK, "screenshot " + name)


func _settle() -> void:
	for frame in 8:
		await process_frame


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failed += 1
		printerr("FAIL: ", message)


func _capture_zoom_label_threshold(main, overlay, labels: Dictionary) -> void:
	var target_id := ""
	var largest_width_change := 0
	for id: String in labels:
		var value_change: Dictionary = labels[id]
		var width_change: int = value_change.text.length() - value_change.compact_text.length()
		if width_change > largest_width_change:
			target_id = id
			largest_width_change = width_change
	_check(not target_id.is_empty(), "real data has a value whose detailed label differs from compact text")
	if target_id.is_empty():
		return
	var previous_position: Vector2 = main.camera.camera_state.position
	var previous_zoom: float = main.camera.camera_state.zoom
	var panel_was_visible: bool = main.region_info_panel.visible
	main.region_info_panel.hide()
	var anchor: Vector2 = overlay.get_region_anchor(target_id)
	overlay.set_population_labels({target_id: labels[target_id]})
	for zoom in [2.99, 3.0]:
		var zoom_value := float(zoom)
		var center: Vector2 = main.camera.camera_state.fit_rect.get_center()
		var state = main.camera.camera_state
		main.camera.restore_view(center - anchor * state.base_scale * zoom_value, zoom_value)
		await _settle()
		var detailed: bool = zoom_value >= 3.0
		var expected_text: String = labels[target_id].text if detailed else labels[target_id].compact_text
		var marker: Label = overlay._population[target_id].marker
		_check(marker.text == expected_text, "real map uses expected label at zoom %.2f" % zoom_value)
		var marker_rect := Rect2(marker.position, marker.size)
		var rect_found := false
		for rect: Rect2 in overlay.get_label_rects():
			rect_found = rect_found or marker_rect.is_equal_approx(rect)
		_check(marker.visible and rect_found
			and marker.size.is_equal_approx(marker.get_combined_minimum_size()),
			"real map recalculates visible label bounds at zoom %.2f" % zoom_value)
		await _capture("09-population-compact-zoom" if not detailed else "10-population-detailed-zoom")
	main.camera.restore_view(previous_position, previous_zoom)
	main.region_info_panel.visible = panel_was_visible
	overlay.set_population_labels(labels)
	await _settle()
