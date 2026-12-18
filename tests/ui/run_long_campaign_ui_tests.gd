extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const Modes = preload("res://scripts/map/modes/map_mode_controller.gd")

const STRESS_BUDGET := 45_000_000_000
const REGION_COUNT := 16
const LARGE_COST := 500_000_000

var failures := 0
var _main
var _max_normal_frame_usec := 0
var _max_event_frame_usec := 0
var _event_frame_count := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if "--real" not in OS.get_cmdline_user_args():
		print("SKIP long PRG UI campaign (rerun with --real and local generated data)")
		quit(0)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1600, 900)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	_main = MainScene.instantiate()
	viewport.add_child(_main)
	await _settle(8)
	if not _main._data_initialized:
		_fail("real Europe/PRG game did not initialize")
		viewport.queue_free()
		await _settle(2)
		quit(1)
		return
	var engine = _main.simulation_engine
	var regions: Array[String] = engine.get_active_region_ids()
	_check(regions.size() == REGION_COUNT, "real campaign loads all sixteen active ADM1 regions")
	_check(engine.get_reader().aggregate_population("PL").total_population == 37_489_087,
		"real PRG scenario has the expected dated Polish population aggregate")
	_main.simulation_runner.set_process(false)
	engine.set_performance_diagnostics_enabled(true)
	var clean_campaign: Dictionary = engine.export_save_state()
	var normal_accepted := 0
	for region_id in regions:
		var result: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": region_id, "scale": "LARGE"})
		if result.success:
			normal_accepted += 1
	_check(normal_accepted == 10 and engine.get_investment_budget("PL") == 0,
		"normal five-billion campaign budget starts ten large projects without balance changes")
	_check(engine.restore_save_state(clean_campaign) == OK,
		"normal-budget verification restores the pristine real-data campaign")
	_main._sync_investment_reports()
	_main.simulation_runner.synchronize_after_load()
	_set_stress_budget(engine, STRESS_BUDGET)
	engine.investment_budget_changed.emit("PL", STRESS_BUDGET)
	engine.economy_changed.emit("PL")
	await process_frame
	var baseline_nodes := _node_count(viewport)
	var baseline_orphans := _orphan_count()
	var baseline_connections := _connection_counts(engine)
	print("LONG_UI_DIAG stage=baseline date=%s step=%d static_memory=%d nodes=%d orphans=%d gpu_video_memory=%s" % [
		engine.get_current_date(), engine.get_step_index(), OS.get_static_memory_usage(), baseline_nodes,
		baseline_orphans, _gpu_memory_text()])
	var report_panel = _main._investment_report_panel
	var report_id_count_before: int = report_panel.get_reports().size()
	var map_modes := [Modes.Mode.ADMINISTRATIVE, Modes.Mode.POPULATION,
		Modes.Mode.POPULATION_CHANGE, Modes.Mode.ADMINISTRATIVE, Modes.Mode.POPULATION]
	var region_panel_open := [false, true, true, false, false]
	var report_panel_open := [false, true, false, true, false]
	for cycle in 5:
		_main.map_mode_selector.get_mode_button(map_modes[cycle]).pressed.emit()
		if region_panel_open[cycle]:
			_main.selection_controller.get_selection_state().select(regions[0])
		else:
			_main.selection_controller.get_selection_state().clear()
		report_panel.visible = report_panel_open[cycle]
		await _settle(1)
		var profile_before := _capture_profile(_main)
		engine.reset_performance_diagnostics()
		var event_reports := 0
		if cycle == 0:
			for index in 8:
				if not _start_large(engine, regions[index]):
					break
			await process_frame
			var normal_days := await _run_normal_speed_second(_main.simulation_runner, engine)
			_check(normal_days == 30,
				"highest normal speed advances exactly thirty days through SimulationRunner")
			for index in range(8, REGION_COUNT):
				if not _start_large(engine, regions[index]):
					break
			await process_frame
			_check(await _scroll_to_event(_main.simulation_runner, engine),
				"first staggered group reaches the correct completion date")
			event_reports += 8
			_check(await _scroll_to_event(_main.simulation_runner, engine),
				"second staggered group reaches its later completion date")
			event_reports += 8
		else:
			for region_id in regions:
				if not _start_large(engine, region_id):
					break
			await process_frame
			_check(await _scroll_to_event(_main.simulation_runner, engine),
				"simultaneous completion group reaches the first target day")
			event_reports = REGION_COUNT
		await process_frame
		var profile_after := _capture_profile(_main)
		var step_profile: Dictionary = engine.get_performance_diagnostics()
		var report_count: int = engine.get_investment_completion_reports().size()
		_check(report_count == (cycle + 1) * REGION_COUNT,
			"real campaign preserves every completion report after batch %d" % (cycle + 1))
		_check(report_panel.get_reports().size() == report_count
			and report_panel._list.get_item_count() == report_count,
			"report UI incrementally retains the complete history after batch %d" % (cycle + 1))
		_check(report_panel._table.get_child_count() == 20
			and report_panel._table_cell_creation_count == 20,
			"report detail table has a fixed twenty-cell control set")
		var expected_frame_count: int = _event_frame_count + (30 if cycle == 0 else 0)
		_check(profile_after.topbar_finances - profile_before.topbar_finances <= expected_frame_count + 2,
			"finance HUD refreshes are coalesced within simulation frames")
		_check(profile_after.report_list_rebuilds == profile_before.report_list_rebuilds,
			"report list is not rebuilt when a completion batch arrives")
		var expected_report_batches := 2 if cycle == 0 else 1
		_check(profile_after.report_batches - profile_before.report_batches == expected_report_batches,
			"same-day report signals are aggregated into one UI update")
		_check(profile_after.report_detail_renders - profile_before.report_detail_renders <= 1,
			"a report batch renders the selected details at most once")
		if region_panel_open[cycle]:
			_check(profile_after.region_refreshes - profile_before.region_refreshes <= _event_frame_count + 3,
				"selected region details refresh at most once per event frame")
			_check(profile_after.infrastructure_refreshes - profile_before.infrastructure_refreshes <= _event_frame_count + 4,
				"investment progress refreshes are coalesced within event frames")
		_check(_connection_counts(engine) == baseline_connections,
			"simulation and map signal connection counts stay stable")
		_check(_orphan_count() <= baseline_orphans + 2,
			"orphan-node count remains stable after completion batch %d" % (cycle + 1))
		var visible_effects: int = _main.map_change_overlay._effects.size()
		_check(visible_effects <= report_count and _main.map_change_overlay._outlines.size() <= REGION_COUNT,
			"temporary map effects stay bounded by reports and regions")
		print("LONG_UI_DIAG stage=batch_%d date=%s step=%d new_reports=%d total_reports=%d event_reports=%d mean_simulation_step_us=%.1f max_simulation_step_us=%d normal_frame_max_ms=%.3f event_frame_max_ms=%.3f event_frame_count=%d static_memory=%d nodes=%d orphans=%d markers=%d outlines=%d notices=%d table_cells=%d list_items=%d finance_refreshes=%d region_refreshes=%d infrastructure_refreshes=%d overlay_layouts=%d report_batches=%d list_rebuilds=%d report_renders=%d legend_refreshes=%d map_refreshes=%d map_label_layouts=%d fps=%d gpu_video_memory=%s" % [
			cycle + 1, engine.get_current_date(), engine.get_step_index(), report_count - report_id_count_before,
			report_count, event_reports, step_profile.mean_step_usec, step_profile.max_step_usec,
			float(_max_normal_frame_usec) / 1000.0,
			float(_max_event_frame_usec) / 1000.0, _event_frame_count,
			OS.get_static_memory_usage(), _node_count(viewport), _orphan_count(),
			_main.map_change_overlay._effects.size(), _main.map_change_overlay._outlines.size(),
			_main.get_tree().get_nodes_in_group("investment_completion_notifications").size(),
			report_panel._table.get_child_count(), report_panel._list.get_item_count(),
			profile_after.topbar_finances - profile_before.topbar_finances,
			profile_after.region_refreshes - profile_before.region_refreshes,
			profile_after.infrastructure_refreshes - profile_before.infrastructure_refreshes,
			profile_after.overlay_layouts - profile_before.overlay_layouts,
			profile_after.report_batches - profile_before.report_batches,
			profile_after.report_list_rebuilds - profile_before.report_list_rebuilds,
			profile_after.report_detail_renders - profile_before.report_detail_renders,
			profile_after.legend_refreshes - profile_before.legend_refreshes,
			profile_after.map_refreshes - profile_before.map_refreshes,
			profile_after.map_label_layouts - profile_before.map_label_layouts,
			Engine.get_frames_per_second(), _gpu_memory_text()])
		report_id_count_before = report_count
		_max_event_frame_usec = 0
		_event_frame_count = 0
	_check(report_panel.get_reports().size() == 80, "real campaign finishes five large projects in each region")
	_check(engine.has_all_investment_completion_reports(_all_order_ids(engine), engine.get_current_date()) == false,
		"completed report history keeps date-specific completion lookup scoped")
	var latest_report: Dictionary = engine.get_investment_completion_reports().back()
	_main.map_mode_selector.get_mode_button(Modes.Mode.ADMINISTRATIVE).pressed.emit()
	_main.map_change_overlay.show_report(latest_report, true)
	report_panel.select_report(latest_report.report_id)
	report_panel.show()
	for notice in _main._investment_notice.get_children():
		notice.queue_free()
	_main._investment_notice_scroll.hide()
	await _settle(2)
	var evidence_directory: String = ProjectSettings.globalize_path("res://artifacts/pr-80-simulation-speed")
	DirAccess.make_dir_recursive_absolute(evidence_directory)
	for resolution in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		await _settle(3)
		var report_rect: Rect2 = report_panel.get_global_rect()
		_check(viewport.get_visible_rect().encloses(report_rect),
			"report panel remains fully visible at %s" % resolution)
		_check(not report_rect.intersects(_main.get_node("TopBar").get_global_rect())
			and not report_rect.intersects(_main.get_node("BottomBar").get_global_rect()),
			"report details do not overlap time controls at %s" % resolution)
		_check(report_panel._table.get_child_count() == 20 and report_panel._list.get_item_count() == 80,
			"eighty-report history layout remains bounded at %s" % resolution)
		await _settle(2)
		if "--capture" in OS.get_cmdline_user_args():
			var screenshot_path: String = evidence_directory.path_join("long-campaign-reports-%dx%d.png" % [resolution.x, resolution.y])
			var texture: ViewportTexture = viewport.get_texture()
			if texture == null:
				_fail("this renderer cannot capture a SubViewport texture at %s" % resolution)
			else:
				_check(texture.get_image().save_png(screenshot_path) == OK,
					"capture real PRG long-campaign report view at %s" % resolution)
	report_panel.hide()
	await create_timer(6.5).timeout
	await _settle(2)
	_main.map_mode_selector.get_mode_button(Modes.Mode.ADMINISTRATIVE).pressed.emit()
	await _settle(2)
	var expired_nodes := _node_count(viewport)
	var expired_orphans := _orphan_count()
	_check(_main.map_change_overlay._effects.is_empty()
		and _main.map_change_overlay._outlines.is_empty(),
		"all investment markers and outline controls expire after their lifetime")
	_check(_main.get_tree().get_nodes_in_group("investment_completion_markers").is_empty(),
		"investment marker controls are released after expiration")
	_check(_main.get_tree().get_nodes_in_group("investment_completion_notifications").is_empty()
		and _main._investment_notice.get_child_count() == 0,
		"notification labels and their child timers are released after expiration")
	_check(report_panel.get_reports().size() == 80 and report_panel._table.get_child_count() == 20,
		"expiring map feedback preserves the complete report history")
	_check(expired_nodes <= baseline_nodes + 8 and expired_orphans <= baseline_orphans + 2,
		"temporary node and orphan counts return to a stable level after expiry")
	print("LONG_UI_DIAG stage=expired date=%s step=%d reports=%d static_memory=%d nodes=%d baseline_nodes=%d orphans=%d baseline_orphans=%d fps=%d gpu_video_memory=%s" % [
		engine.get_current_date(), engine.get_step_index(), report_panel.get_reports().size(),
		OS.get_static_memory_usage(), expired_nodes, baseline_nodes, expired_orphans,
		baseline_orphans, Engine.get_frames_per_second(), _gpu_memory_text()])
	viewport.queue_free()
	await _settle(5)
	print("LONG_UI_DIAG stage=scene-freed")
	print("Long campaign UI tests: %d failures" % failures)
	quit(1 if failures else 0)


func _start_large(engine, region_id: String) -> bool:
	var result: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": region_id, "scale": "LARGE"})
	if not result.success:
		_fail("real large project failed in %s: %s" % [region_id, str(result.error)])
		return false
	return true


func _run_normal_speed_second(runner, engine) -> int:
	var before: int = engine.get_step_index()
	runner.clock.set_speed(5)
	runner.clock.set_paused(false)
	for _day in 30:
		var started_usec := Time.get_ticks_usec()
		runner._process(1.0 / 30.0)
		_max_normal_frame_usec = maxi(_max_normal_frame_usec, Time.get_ticks_usec() - started_usec)
		await process_frame
	runner.clock.set_paused(true)
	return engine.get_step_index() - before


func _scroll_to_event(runner, engine) -> bool:
	var before: int = engine.get_step_index()
	var reports_before: int = engine.get_investment_completion_reports().size()
	runner._toggle_event_scroll()
	if not runner._event_active:
		_fail("event scroll did not start at %s" % engine.get_current_date())
		return false
	var frames := 0
	while runner._event_active and frames < 500:
		var started_usec := Time.get_ticks_usec()
		runner._process(1.0 / 60.0)
		_max_event_frame_usec = maxi(_max_event_frame_usec, Time.get_ticks_usec() - started_usec)
		_event_frame_count += 1
		frames += 1
		await process_frame
	if runner._event_active or not runner.clock.is_paused() \
			or engine.get_step_index() <= before \
			or engine.get_investment_completion_reports().size() <= reports_before:
		_fail("event scroll did not finish and pause on its completion date")
		return false
	return true


func _capture_profile(main) -> Dictionary:
	return {"topbar_finances": main.get_node("TopBar")._finance_refresh_count,
		"region_refreshes": main.region_info_controller._state_refresh_count,
		"infrastructure_refreshes": main.region_info_controller._infrastructure_panel._refresh_count,
		"overlay_layouts": main.map_change_overlay._layout_refresh_count,
		"report_batches": main._report_batch_count,
		"report_list_rebuilds": main._investment_report_panel._list_rebuild_count,
		"report_detail_renders": main._investment_report_panel._detail_render_count,
		"legend_refreshes": main.map_mode_selector._legend_refresh_count,
		"map_refreshes": main.map_mode_controller._mode_refresh_count,
		"map_label_layouts": main.map_label_layer._layout_refresh_count if main.map_label_layer != null else 0}


func _connection_counts(engine) -> Dictionary:
	return {"date": engine.get_signal_connection_list("date_changed").size(),
		"report": engine.get_signal_connection_list("investment_report_created").size(),
		"complete": engine.get_signal_connection_list("investment_completed").size()}


func _node_count(node: Node) -> int:
	return node.find_children("*", "Node", true, false).size() + 1


func _orphan_count() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _gpu_memory_text() -> String:
	var bytes: int = int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	return str(bytes) if bytes > 0 else "unavailable"


func _set_stress_budget(engine, value: int) -> void:
	var delta: int = value - engine.get_investment_budget("PL")
	engine._budget = value
	engine._month_finances.opening_balance_pln += delta
	engine._month_finances.closing_balance_pln += delta


func _all_order_ids(engine) -> Array[String]:
	var result: Array[String] = []
	for report in engine.get_investment_completion_reports():
		result.append(report.order_id)
	return result


func _settle(frames: int) -> void:
	for _frame in frames:
		await process_frame


func _check(condition: bool, message: String) -> void:
	if not condition:
		_fail(message)


func _fail(message: String) -> void:
	failures += 1
	printerr("FAIL: ", message)
