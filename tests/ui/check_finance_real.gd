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
	if ids.size() < 16: fail("sixteen active regions required"); return
	var runner = main.simulation_runner
	runner.set_process(false)
	var clock = runner.clock
	clock.set_paused(true)
	var selection = main.selection_controller.get_selection_state()
	selection.select(ids[0])
	await process_frame
	var camera_before: Vector2 = main.camera.camera_state.position
	for region_id in [ids[0], ids[1]]:
		if not engine.execute_command({"type":"start_infrastructure_investment", "region_id":region_id, "scale":"SMALL"}).success:
			fail("investment"); return
	await process_frame
	var investment_panel = main._active_investment_panel
	if investment_panel.get_active_count() != 2 or not main.get_node("TopBar").get_navigation_item_button(202).text.contains("2 aktywne projekty"):
		fail("central panel shows both active projects"); return
	var active_orders: Array = engine.get_reader().get_active_investments("PL")
	if active_orders.size() != 2 or active_orders[0].end_date != active_orders[1].end_date:
		fail("central panel order source and shared deadline"); return
	var first_order_id: String = str(engine.get_reader().get_active_investment(ids[0]).order_id)
	var second_order_id: String = str(engine.get_reader().get_active_investment(ids[1]).order_id)
	investment_panel.open_panel()
	await process_frame
	_push_click(viewport, investment_panel.get_row_button(first_order_id).get_global_rect().get_center())
	await process_frame
	if main.region_management_panel.get_region_id() != ids[0]:
		fail("central row opens the first region's action window"); return
	main.region_info_controller.queue_refresh_selected_state()
	await process_frame
	if main.region_management_panel.get_region_id() != ids[0]:
		fail("selected-region refresh preserves the action window target"); return
	investment_panel.open_panel()
	await process_frame
	_push_click(viewport, investment_panel.get_row_button(second_order_id).get_global_rect().get_center())
	await process_frame
	if main.region_management_panel.get_region_id() != ids[1]:
		fail("central navigation targets a different region"); return
	var manage_a_button: Button = main.region_info_panel.get_node("Padding/Content/ManageInvestmentButton")
	if manage_a_button.disabled:
		fail("region A manage button remains enabled after navigating to region B"); return
	_push_click(viewport, manage_a_button.get_global_rect().get_center())
	await process_frame
	var managed_development_panel = main.region_management_panel.get_development_panel()
	if main.region_management_panel.get_region_id() != ids[0] or not main.region_management_panel.visible \
			or managed_development_panel._region_id != ids[0] or not managed_development_panel._progress.visible:
		fail("transition A to B to Manage A retargets the action window and shows A's active investment "
			+ "(selected=%s target=%s visible=%s infrastructure_region=%s progress=%s button_rect=%s action_rect=%s)" % [
			selection.get_selected_region_id(), main.region_management_panel.get_region_id(),
			str(main.region_management_panel.visible), managed_development_panel._region_id,
			str(managed_development_panel._progress.visible),
			str(manage_a_button.get_global_rect()), str(main.region_management_panel.get_global_rect())]); return
	investment_panel.open_panel()
	await process_frame
	_push_click(viewport, investment_panel.get_row_button(first_order_id).get_global_rect().get_center())
	await process_frame
	if main.region_management_panel.get_region_id() != ids[0]:
		fail("navigation returns the action window to the first region"); return
	if selection.get_selected_region_id() != ids[0]:
		fail("navigation between rows preserves map selection"); return
	if not main.camera.camera_state.position.is_equal_approx(camera_before):
		fail("navigation between rows preserves camera position"); return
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
	investment_panel.open_panel()
	await process_frame
	if investment_panel.get_active_count() != 0 or not investment_panel._empty_message.visible \
			or reports.size() != 2 or main._event_journal_panel.get_reports().size() != 2 \
			or not main.get_node("TopBar").get_navigation_item_button(301).visible \
			or selection.get_selected_region_id() != ids[0] or not main.camera.camera_state.position.is_equal_approx(camera_before):
		fail("concurrent reports or selection/camera"); return
	investment_panel.close_panel()
	await create_timer(4.2).timeout
	for frame in 5: await process_frame
	if main._investment_notice_scroll.visible or not main.get_node("TopBar").get_navigation_item_button(301).visible or main._event_journal_panel.get_reports().size() != 2:
		fail("reports remain available after notices expire"); return
	var restored: Dictionary = main._save_service.restore("slot_01",engine,clock,main._save_compatibility)
	if not restored.success:
		fail("restore"); return
	main._restore_view_state(restored.view)
	if main.region_management_panel.get_region_id() != ids[0]:
		fail("campaign load preserves the open action target"); return
	investment_panel.open_panel()
	await process_frame
	if investment_panel.get_active_count() != 2 or investment_panel.get_row_button(str(active_orders[0].order_id)) == null:
		fail("mid-order load replaces central panel rows"); return
	clock.set_paused(false)
	for day in 15:
		if not clock.advance(1.0 / float(clock.get_days_per_second())).success: fail("resumed half"); return
	await process_frame
	if engine.export_save_state() != continuous or engine.get_investment_completion_reports().size() != 2 \
			or investment_panel.get_active_count() != 0 or main._event_journal_panel.get_reports().size() != 2:
		fail("resumed run differs"); return
	investment_panel.close_panel()
	var prior_row_count: int = investment_panel._rows_container.get_child_count()
	var prior_creation_count: int = investment_panel.get_row_creation_count()
	for index in range(16):
		var result: Dictionary = engine.execute_command({"type":"start_infrastructure_investment",
			"region_id":ids[index], "scale":"SMALL"})
		if not result.success:
			fail("start 16-project speed regression at index %d" % index); return
	await process_frame
	if investment_panel.get_active_count() != 16 or not main.get_node("TopBar").get_navigation_item_button(202).text.contains("16 aktywnych projektów") \
			or investment_panel._rows_container.get_child_count() != prior_row_count \
			or investment_panel.get_row_creation_count() != prior_creation_count:
		fail("closed panel updates only the count for 16 active projects"); return
	investment_panel.open_panel()
	await process_frame
	if investment_panel._rows_container.get_child_count() != 16:
		fail("opening list synchronizes all 16 active investments"); return
	var first_live_order: Dictionary = engine.get_reader().get_active_investment(ids[0])
	var focused_row: Button = investment_panel.get_row_button(str(first_live_order.order_id))
	focused_row.grab_focus()
	await process_frame
	var focused_row_id := focused_row.get_instance_id()
	var row_creations_after_open: int = investment_panel.get_row_creation_count()
	clock.set_speed(4)
	clock.set_paused(false)
	if not is_equal_approx(clock.get_days_per_second(), 3.0):
		fail("maximum simulation speed is three days per second"); return
	for day in range(1, 4):
		var step: Dictionary = clock.advance(1.0 / 3.0)
		if not step.success or step.steps != 1:
			fail("advance day %d at three days per second" % day); return
		await process_frame
		await process_frame
		var current_row: Button = investment_panel.get_row_button(str(first_live_order.order_id))
		if current_row == null or current_row.get_instance_id() != focused_row_id \
				or viewport.gui_get_focus_owner() != focused_row \
				or investment_panel.get_row_creation_count() != row_creations_after_open:
			fail("16-row update preserves row identity and focus on day %d" % day); return
		if engine.get_reader().get_active_investments("PL").size() != 16 \
				or int(engine.get_reader().get_active_investment(ids[0]).completed_days) != day \
				or not current_row.get_node("OrderDetails/ProgressLabel").text.contains("%d/30 dni" % day):
			fail("16 active rows update progress on day %d" % day); return
	print("PASS real: same-day reports, protected action target, navigation, 16 active rows at 3 days/s, focus and incremental updates, mid-order load")
	viewport.queue_free()
	await process_frame
	quit()


func _push_click(viewport: Viewport, point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		viewport.push_input(event, true)
