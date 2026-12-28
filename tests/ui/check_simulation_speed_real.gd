extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const SpeedConfig = preload("res://scripts/simulation/simulation_speed_config.gd")
const CAPTURES := "res://artifacts/pr-181-simulation-tempo"

var failures := 0
var viewport := SubViewport.new()


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)


func _settle() -> void:
	for _frame in 5:
		await process_frame


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var resolution := Vector2i(1600, 900) if "--1600" in args else Vector2i(1920, 1080)
	viewport.size = resolution
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var main = MainScene.instantiate()
	viewport.add_child(main)
	await _settle()
	if not main._data_initialized or main.simulation_engine.get_active_region_ids().size() < 2:
		printerr("FAIL: generated composite map did not initialize at %s" % resolution)
		quit(1)
		return
	var engine = main.simulation_engine
	var runner = main.simulation_runner
	var clock = runner.clock
	var top = main.get_node("TopBar")
	runner.set_process(false)
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CAPTURES)) != OK:
		printerr("FAIL: could not create %s" % CAPTURES)
		quit(1)
		return
	var prefix := "%dx%d" % [resolution.x, resolution.y]
	_check(clock.is_paused() and clock.get_speed() == SpeedConfig.DEFAULT_LEVEL
		and is_equal_approx(clock.get_days_per_second(), 0.25)
		and top._speed_label.text == "Pauza · 1"
		and top._speed_label.tooltip_text.contains("0,25 dnia/s"),
		"new campaign starts paused at level one and shows its rate in a tooltip")
	_check(top._event_button.disabled and top._event_button.tooltip_text.contains("Brak aktywnych inwestycji"),
		"event button explains when there are no active investments")
	_check(_top_bar_fits(viewport, top), "paused TopBar fits %s" % prefix)
	await _capture(viewport, "01-paused-no-events-%s" % prefix)

	top._slower.pressed.emit()
	await _settle()
	_check(clock.get_speed() == 1 and clock.is_paused()
		and top._slower.disabled and top._speed_label.text == "Pauza · 1"
		and top._speed_label.tooltip_text.contains("0,25 dnia/s"),
		"level one is the slow boundary and its tooltip shows quarter-day speed")
	await _capture(viewport, "02-speed-0.25-%s" % prefix)
	top._faster.pressed.emit()
	await _settle()
	_check(clock.get_speed() == 2 and clock.is_paused()
		and top._speed_label.text == "Pauza · 2"
		and top._speed_label.tooltip_text.contains("0,5 dnia/s"),
		"level two shows the half-day rate in a tooltip while paused")
	await _capture(viewport, "03-speed-0.5-%s" % prefix)
	top._faster.pressed.emit()
	await _settle()
	_check(clock.get_speed() == 3 and clock.is_paused()
		and top._speed_label.text == "Pauza · 3"
		and top._speed_label.tooltip_text.contains("1 dzień/s"),
		"level three shows the one-day rate in a tooltip while paused")
	await _capture(viewport, "04-speed-1-%s" % prefix)
	top._faster.pressed.emit()
	await _settle()
	_check(clock.get_speed() == 4 and clock.is_paused()
		and top._speed_label.text == "Pauza · 4"
		and top._speed_label.tooltip_text.contains("3 dni/s"),
		"level four shows the fastest rate in a tooltip while paused")
	top._pause.pressed.emit()
	await _settle()
	_check(clock.get_speed() == 4 and not clock.is_paused()
		and is_equal_approx(clock.get_days_per_second(), 3.0),
		"fastest control starts the clock at three days per second")
	await _capture(viewport, "05-speed-3-%s" % prefix)
	clock.set_paused(true)
	await _settle()
	_check(clock.get_speed() == 4 and clock.is_paused(), "fastest rate stays selected while paused")
	await _capture(viewport, "06-speed-3-paused-%s" % prefix)

	var regions: Array[String] = engine.get_active_region_ids()
	var selected_region: String = regions[2]
	main.selection_controller.get_selection_state().select(selected_region)
	await _settle()
	var selected_before: String = main.selection_controller.get_selected_region_id()
	var camera_position_before: Vector2 = main.camera.camera_state.position
	var camera_zoom_before: float = main.camera.camera_state.zoom
	var map_mode_before: int = main.map_mode_controller.get_current_mode()
	var start_step: int = engine.get_step_index()
	for region_id in regions.slice(0, 2):
		var result: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": region_id, "scale": "SMALL"})
		_check(result.success, "start concurrent project in %s" % region_id)
	await _settle()
	_check(not top._event_button.disabled, "event target appears after new investments start")
	var plural_status: String = top._event_description({"target_date": "2025-01-31", "days_remaining": 22,
		"order_count": 22, "region_ids": ["R1", "R2"]}, "")
	_check(plural_status.contains("2 regiony") and plural_status.contains("22 projekty"),
		"multi-region status names its regions and formats Polish counts")
	var expected_region_names: Array[String] = []
	for region_id in regions.slice(0, 2):
		expected_region_names.append(engine.get_region_name(region_id))
	top._event_button.pressed.emit()
	# Keep this visual check deterministic: drive the first event frame manually.
	runner.set_process(false)
	runner._process(0.016)
	await _settle()
	var first_frame_steps: int = engine.get_step_index() - start_step
	_check(runner._event_active and first_frame_steps >= 1 and first_frame_steps <= 8
		and top._event_status.visible and top._event_status.text.contains("22 d.")
		and top._event_status.text.contains("2 proj.")
		and top._event_status.tooltip_text.contains(expected_region_names[0])
		and top._event_status.tooltip_text.contains(expected_region_names[1])
		and top._event_status.tooltip_text.contains("2 projekty"),
		"scrolling status uses catalog names for concurrent projects and remains frame bounded")
	_check(_top_bar_fits(viewport, top), "scrolling TopBar fits %s" % prefix)
	await _capture(viewport, "04-concurrent-scrolling-%s" % prefix)
	var frame_count := 0
	while runner._event_active and frame_count < 20:
		runner._process(0.016)
		frame_count += 1
		await process_frame
	_check(not runner._event_active and clock.is_paused() and clock.get_speed() == 4,
		"auto completion pauses and retains selected normal speed")
	_check(engine.get_step_index() == start_step + 30 and engine.get_current_date() == "2025-01-31"
		and engine.get_investment_completion_reports().size() == 2,
		"both reports exist on target date without an extra simulation day")
	_check(main.selection_controller.get_selected_region_id() == selected_before and main.region_info_panel.visible
		and main.camera.camera_state.position.is_equal_approx(camera_position_before)
		and is_equal_approx(main.camera.camera_state.zoom, camera_zoom_before)
		and main.map_mode_controller.get_current_mode() == map_mode_before,
		"event scroll preserves selected region, open panel, camera and map mode")
	_check(top._event_status.visible and top._event_status.text.contains("2 raporty"),
		"automatic stop gives a non-modal report message")
	await _capture(viewport, "05-auto-stop-two-reports-%s" % prefix)

	main.selection_controller.get_selection_state().select(regions[0])
	await _settle()
	_check(main.region_info_panel.visible, "region panel opens alongside the simulation controls")
	await _capture(viewport, "06-region-panel-%s" % prefix)
	top._finance_button.pressed.emit()
	await _settle()
	_check(top._finance_panel.visible, "finance panel opens after event completion")
	await RenderingServer.frame_post_draw
	var finance_image: Image = top._finance_panel.get_texture().get_image()
	_check(finance_image.get_size() == top._finance_panel.size,
		"finance popup renders at its configured size")
	var finance_path := "%s/07-finance-popup-%s.png" % [CAPTURES, prefix]
	_check(finance_image.save_png(finance_path) == OK, "finance popup screenshot saved")
	top.close_finances()
	var long_region_name := "Województwo o wyjątkowo długiej nazwie testowej dla układu paska"
	top.set_event_scroll(true, {"available": true, "target_date": "2025-01-31",
		"days_remaining": 12, "order_count": 4, "region_ids": [regions[0]]}, long_region_name)
	await _settle()
	_check(_top_bar_fits(viewport, top)
		and top._event_status.tooltip_text.contains(long_region_name),
		"long catalog region name remains readable through the tooltip at %s" % prefix)
	await _capture(viewport, "08-long-region-name-%s" % prefix)
	runner.synchronize_after_load()
	print("Simulation speed visual check %s: %d failures; %d event frames" % [prefix, failures, frame_count])
	viewport.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)


func _top_bar_fits(target_viewport: SubViewport, top: Control) -> bool:
	var bounds: Rect2 = target_viewport.get_visible_rect()
	if not bounds.encloses(top.get_global_rect()):
		printerr("TOP BAR OUT OF BOUNDS rect=%s viewport=%s" % [str(top.get_global_rect()), str(bounds)])
		for control in top.get_child(0).get_children():
			printerr("TOP ITEM name=%s text=%s rect=%s minimum=%s custom=%s" % [
				control.name, str(control.get("text")), str(control.get_global_rect()),
				str(control.get_combined_minimum_size()), str(control.custom_minimum_size)])
		return false
	var controls: Array[Control] = [top._game_menu, top._navigation_menu_button,
		top._date, top._pause, top._step, top._slower,
		top._speed_label, top._faster, top._event_button, top._finance_button]
	if top._event_status.visible:
		controls.append(top._event_status)
	for control in controls:
		if control.visible and not bounds.encloses(control.get_global_rect()):
			printerr("OUT OF BOUNDS %s %s" % [control.name, str(control.get_global_rect())])
			return false
	for index in controls.size():
		var first: Control = controls[index]
		if not first.visible:
			continue
		for second_index in range(index + 1, controls.size()):
			var second: Control = controls[second_index]
			if second.visible and first.get_global_rect().intersects(second.get_global_rect()):
				printerr("OVERLAP %s %s" % [first.name, second.name])
				return false
	return true


func _capture(target_viewport: SubViewport, name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "%s/%s.png" % [CAPTURES, name]
	_check(target_viewport.get_texture().get_image().save_png(path) == OK, "%s screenshot saved" % name)
