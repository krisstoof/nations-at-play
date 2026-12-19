extends SceneTree

func _initialize() -> void: _run.call_deferred()
func fail(message: String) -> void:
	printerr("FAIL: ", message)
	quit(1)

func _run() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280,720)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var main = load("res://scenes/main.tscn").instantiate()
	viewport.add_child(main)
	for frame in 20: await process_frame
	if not main._data_initialized: fail("initialization"); return
	var engine = main.simulation_engine
	var ids = engine.get_active_region_ids()
	if ids.size() < 3: fail("three regions required"); return
	var runner = main.simulation_runner
	runner.set_process(false)
	var clock = runner.clock
	clock.set_paused(true)
	var selection = main.selection_controller.get_selection_state()
	selection.select(ids[2])
	var camera_before: Vector2 = main.camera.camera_state.position
	for region_id in [ids[0], ids[1]]:
		if not engine.execute_command({"type":"start_infrastructure_investment", "region_id":region_id, "scale":"SMALL"}).success:
			fail("investment"); return
	await process_frame
	var investment_panel = main._active_investment_panel
	if investment_panel.get_active_count() != 2 or main.get_node("TopBar")._active_investments_button.text != "Inwestycje (2)":
		fail("central panel shows both active projects"); return
	var active_orders: Array = engine.get_reader().get_active_investments("PL")
	if active_orders.size() != 2 or active_orders[0].end_date != active_orders[1].end_date:
		fail("central panel order source and shared deadline"); return
	var paused_refresh_count: int = investment_panel.get_refresh_count()
	for frame in 5: await process_frame
	if not clock.is_paused() or investment_panel.get_refresh_count() != paused_refresh_count:
		fail("paused active list does not poll per frame"); return
	var finance: Dictionary = engine.get_current_month_finances("PL")
	if finance.investment_expenses_pln != 100000000 or engine.get_investment_budget("PL") != 4900000000:
		fail("two costs while paused"); return
	clock.set_speed(3)
	clock.set_paused(false)
	for day in 11:
		if not clock.advance(1.0 / float(clock.get_days_per_second())).success: fail("first half"); return
	var skipped: Dictionary = clock.advance_event_days(4)
	if not skipped.success or skipped.steps != 4:
		fail("event skip while projects are active"); return
	await process_frame
	if investment_panel.get_active_count() != 2:
		fail("maximum speed and skip retain active rows"); return
	var repo = load("res://scripts/save/save_game_repository.gd").new("res://.godot/finance-real-saves-%d" % Time.get_ticks_usec())
	main._save_service.repository = repo
	if not main._save_service.save("slot_01",engine,clock,"Finance test",main._save_compatibility).success:
		fail("save"); return
	for day in 15:
		if not clock.advance(1.0 / float(clock.get_days_per_second())).success: fail("second half"); return
	await process_frame
	var continuous: Dictionary = engine.export_save_state()
	var reports: Array = engine.get_investment_completion_reports()
	if investment_panel.get_active_count() != 0 or not investment_panel._empty_message.visible \
			or reports.size() != 2 or main._event_journal_panel.get_reports().size() != 2 \
			or not main.get_node("TopBar")._event_journal_button.visible \
			or selection.get_selected_region_id() != ids[2] or not main.camera.camera_state.position.is_equal_approx(camera_before):
		fail("concurrent reports or selection/camera"); return
	await create_timer(4.2).timeout
	for frame in 5: await process_frame
	if main._investment_notice_scroll.visible or not main.get_node("TopBar")._event_journal_button.visible or main._event_journal_panel.get_reports().size() != 2:
		fail("reports remain available after notices expire"); return
	var restored: Dictionary = main._save_service.restore("slot_01",engine,clock,main._save_compatibility)
	if not restored.success:
		fail("restore"); return
	main._restore_view_state(restored.view)
	if investment_panel.get_active_count() != 2 or investment_panel.get_row_button(str(active_orders[0].order_id)) == null:
		fail("mid-order load replaces central panel rows"); return
	clock.set_paused(false)
	for day in 15:
		if not clock.advance(1.0 / float(clock.get_days_per_second())).success: fail("resumed half"); return
	await process_frame
	if engine.export_save_state() != continuous or engine.get_investment_completion_reports().size() != 2 \
			or investment_panel.get_active_count() != 0 or main._event_journal_panel.get_reports().size() != 2:
		fail("resumed run differs"); return
	print("PASS real: two same-day projects, central list, 7 days/s, event skip, other region, camera, mid-order save/load and exact continuation")
	viewport.queue_free()
	await process_frame
	quit()
