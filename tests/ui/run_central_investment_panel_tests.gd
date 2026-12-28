extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const Fixture = preload("res://tests/map/map_fixture.gd")
const PanelScript = preload("res://scripts/ui/central_investment_panel.gd")
const Repository = preload("res://scripts/save/save_game_repository.gd")
const Money = preload("res://scripts/ui/finance_format.gd")
const ViewModel = preload("res://scripts/ui/region_info_view_model.gd")

const SCREENSHOTS := "res://artifacts/pr-119-active-investments"
const CANCELLATION_SCREENSHOTS := "res://artifacts/pr-121-investment-cancellation"

class FakeReader extends RefCounted:
	var orders: Array = []
	var read_count := 0

	func get_active_investments(_country_id: String) -> Array:
		read_count += 1
		return orders.duplicate(true)


class FakeCatalog extends RefCounted:
	var names := {}

	func get_region(region_id: String):
		if not names.has(region_id):
			return null
		return {"name": names[region_id]}


var _checks := 0
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_errors += 1
		printerr("FAIL: ", message)


func _settle() -> void:
	for _frame in 3:
		await process_frame


func _order(order_id: String, region_id: String, end_date: String, completed := 0) -> Dictionary:
	return {"order_id": order_id, "region_id": region_id, "country_id": "T",
		"investment_scale": "SMALL", "cost_pln": 50_000_000,
		"duration_days": 30, "completed_days": completed,
		"start_date": "2030-01-01", "end_date": end_date, "status": "IN_PROGRESS"}


func _run() -> void:
	var fixture = Fixture.new()
	if fixture.setup() != OK or fixture.load_mesh(fixture.source) != OK:
		printerr("Cannot prepare central investment panel fixture")
		quit(1)
		return
	fixture.remove_map_labels()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1600, 900)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var main = MainScene.instantiate()
	main.data_directory = fixture.directory
	viewport.add_child(main)
	for _frame in 20:
		await process_frame
	if not main._data_initialized:
		printerr("HUD fixture did not initialize")
		quit(1)
		return

	var panel = main._active_investment_panel
	var top = main.get_node("TopBar")
	_check(top.get_navigation_item_button(202).visible
		and top.get_navigation_item_button(202).text.contains("brak aktywnych projektów"),
		"investment menu row starts with a clear empty state")
	top.get_navigation_item_button(202).pressed.emit()
	_check(panel.visible and panel._empty_message.visible and panel.get_active_count() == 0,
		"empty panel explains that there are no active investments")
	top.get_navigation_item_button(202).pressed.emit()
	_check(not panel.visible, "investment menu action toggles the central panel closed")

	var fake_reader := FakeReader.new()
	var fake_catalog := FakeCatalog.new()
	fake_catalog.names = {"region-a": "Region A", "region-b": "Region B", "region-z": "Region Z"}
	var single := _order("investment-single", "region-a", "2030-02-01", 7)
	fake_reader.orders = [single]
	panel.configure(fake_reader, fake_catalog, "T")
	_check(panel.get_active_count() == 1 and panel._rows_container.get_child_count() == 0
		and panel.get_row_creation_count() == 0,
		"closed panel reads the active count without creating list rows")
	var closed_creation_count: int = panel.get_row_creation_count()
	panel.queue_reader_refresh()
	await _settle()
	_check(panel.get_active_count() == 1 and panel._rows_container.get_child_count() == 0
		and panel.get_row_creation_count() == closed_creation_count,
		"closed panel refresh changes the count only")
	panel.open_panel()
	await _settle()
	_check(panel.get_displayed_order_ids() == ["investment-single"], "one active order appears once when opened")
	var single_row: Button = panel.get_row_button("investment-single")
	_check(single_row.get_node("OrderDetails/IdentityRow/RegionName").text == "Region A"
		and single_row.get_node("OrderDetails/IdentityRow/ProjectType").text == "Infrastruktura · Mała"
		and single_row.get_node("OrderDetails/CostLabel").text.contains(ViewModel.format_population(50_000_000))
		and single_row.get_node("OrderDetails/ProgressLabel").text.contains("7/30 dni")
		and single_row.get_node("OrderDetails/ProgressLabel").text.contains("pozostało 23 dni"),
		"order row shows region, scale, paid cost, progress and remaining time")

	var orders: Array = [
		_order("investment-same-region-002", "region-a", "2030-02-01"),
		_order("investment-earliest", "region-z", "2030-01-31"),
		_order("investment-same-region-001", "region-a", "2030-02-01"),
		_order("investment-region-b", "region-b", "2030-02-01"),
	]
	for index in range(1, 13):
		var region_id := "region-%02d" % index
		fake_catalog.names[region_id] = "Region %02d" % index
		orders.append(_order("project-%02d" % index, region_id, "2030-02-02"))
	fake_reader.orders = orders
	panel.configure(fake_reader, fake_catalog, "T")
	var expected_ids: Array[String] = ["investment-earliest", "investment-same-region-001",
		"investment-same-region-002", "investment-region-b"]
	for index in range(1, 13):
		expected_ids.append("project-%02d" % index)
	_check(panel.get_active_count() == 16 and panel.get_displayed_order_ids() == expected_ids,
		"sixteen active orders sort by deadline, visible region name and stable order ID")
	_check(panel._rows_container.get_child_count() == 16
		and top.get_navigation_item_button(202).text.contains("16 aktywnych projektów"),
		"all rows remain available through a scroll list and the HUD count updates")
	var focus_row: Button = panel.get_row_button("investment-region-b")
	focus_row.grab_focus()
	await process_frame
	var focus_row_instance_id := focus_row.get_instance_id()
	var row_updates_before: int = panel.get_row_update_count()
	var changed_orders: Array = fake_reader.orders.duplicate(true)
	for index in changed_orders.size():
		if str(changed_orders[index].get("order_id", "")) == "investment-region-b":
			changed_orders[index]["completed_days"] = 4
	fake_reader.orders = changed_orders
	panel.refresh_from_reader()
	await _settle()
	_check(panel.get_row_button("investment-region-b").get_instance_id() == focus_row_instance_id
		and viewport.gui_get_focus_owner() == focus_row
		and panel.get_row_update_count() == row_updates_before + 1
		and focus_row.get_node("OrderDetails/ProgressLabel").text.contains("4/30 dni"),
		"updating by investment ID preserves the row instance and keyboard focus")
	var selected := {"order_id": "", "region_id": ""}
	panel.order_selected.connect(func(order_id: String, region_id: String) -> void:
		selected.order_id = order_id
		selected.region_id = region_id)
	panel.open_panel()
	await _settle()
	var synthetic_row: Button = panel.get_row_button("investment-region-b")
	_push_click(viewport, synthetic_row.get_global_rect().get_center())
	await _settle()
	_check(selected.order_id == "investment-region-b" and selected.region_id == "region-b",
		"mouse click emits the selected row's stable order and region IDs")
	panel.close_panel()
	var closed_row_count: int = panel._rows_container.get_child_count()
	var closed_update_count: int = panel.get_row_update_count()
	var closed_row_creation_count: int = panel.get_row_creation_count()
	fake_reader.orders.pop_back()
	panel.queue_reader_refresh()
	await _settle()
	_check(panel.get_active_count() == 15
		and top.get_navigation_item_button(202).text.contains("15 aktywnych projektów")
		and panel._rows_container.get_child_count() == closed_row_count
		and panel.get_row_update_count() == closed_update_count
		and panel.get_row_creation_count() == closed_row_creation_count,
		"closed list updates its count without updating, removing, or creating row controls")
	panel.open_panel()
	await _settle()
	_check(panel._rows_container.get_child_count() == 15 and panel.get_row_button("project-12") == null,
		"opening the panel synchronizes changed rows by order ID")

	viewport.size = Vector2i(1920, 1080)
	panel.layout_in_viewport(viewport.size)
	await _settle()
	_check(viewport.get_visible_rect().encloses(panel.get_global_rect()),
		"panel stays readable and inside the 1920×1080 viewport")
	viewport.size = Vector2i(1600, 900)
	panel.layout_in_viewport(viewport.size)
	await _settle()
	_check(viewport.get_visible_rect().encloses(panel.get_global_rect()),
		"panel stays readable and inside the 1600×900 viewport")
	if "--capture" in OS.get_cmdline_user_args():
		main.status.hide()
		await _capture(viewport, panel, Vector2i(1600, 900))
		await _capture(viewport, panel, Vector2i(1920, 1080))
	viewport.size = Vector2i(1600, 900)
	panel.layout_in_viewport(viewport.size)
	await _settle()
	_check(viewport.get_visible_rect().encloses(panel.get_global_rect()),
		"panel stays readable and inside the 1600×900 viewport")

	var engine = main.simulation_engine
	var country_id: String = engine.get_country_id()
	var clock = main.simulation_runner.clock
	main.simulation_runner.set_process(false)
	var repository = Repository.new("res://.godot/active-investment-panel-tests-%d" % Time.get_ticks_usec())
	main._save_service.repository = repository
	var empty_save: Dictionary = main._save_service.save("slot_01", engine, clock, "Empty campaign",
		main._save_compatibility, main._capture_view_state())
	_check(empty_save.success, "empty campaign can be saved before a project starts")

	panel.close_panel()
	panel.configure(engine.get_reader(), engine._catalog, country_id)
	var region_id: String = engine.get_active_region_ids()[0]
	var rows_before_start: int = panel._rows_container.get_child_count()
	var started: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": region_id, "scale": "SMALL"})
	_check(started.success, "fixture accepts a standard infrastructure order")
	await _settle()
	var order_id := str(started.order.order_id)
	_check(panel.get_active_count() == 1
		and top.get_navigation_item_button(202).text.contains("1 aktywny projekt"),
		"start event refreshes the reader-backed order list and count")
	_check(panel._rows_container.get_child_count() == rows_before_start,
		"a closed live panel keeps its existing row controls untouched")
	panel.open_panel()
	await _settle()
	var order_row: Button = panel.get_row_button(order_id)
	_check(order_row != null and order_row.get_node("OrderDetails/CostLabel").text.contains(
		ViewModel.format_population(int(started.order.cost_pln))),
		"the live row reports the exact amount already paid at order start")

	var camera_position: Vector2 = main.camera.camera_state.position
	var camera_zoom: float = main.camera.camera_state.zoom
	var selection_id: String = main.selection_controller.get_selected_region_id()
	panel.open_panel()
	await _settle()
	order_row = panel.get_row_button(order_id)
	_push_click(viewport, order_row.get_global_rect().get_center())
	await _settle()
	_check(main.region_management_panel.visible and main.region_management_panel.get_region_id() == region_id,
		"row opens the action window for its region")
	_check(main.selection_controller.get_selected_region_id() == selection_id
		and main.camera.camera_state.position.is_equal_approx(camera_position)
		and is_equal_approx(main.camera.camera_state.zoom, camera_zoom),
		"row navigation preserves selection and camera")
	_check(not panel.visible, "row navigation closes the central list after opening the action window")
	var other_region_id := ""
	for active_region_id in engine.get_active_region_ids():
		if active_region_id != region_id:
			other_region_id = active_region_id
			break
	main.region_info_controller.queue_refresh_selected_state()
	await _settle()
	_check(main.region_management_panel.get_region_id() == region_id,
		"refreshing the selected region does not retarget an action window opened from the central list")

	var refresh_count: int = panel.get_refresh_count()
	for _frame in 5:
		await process_frame
	_check(clock.is_paused() and panel.get_refresh_count() == refresh_count,
		"pause leaves progress unchanged and the list does not rebuild every frame")
	var paused_row_updates: int = panel.get_row_update_count()
	top._step.pressed.emit()
	await _settle()
	_check(engine.get_reader().get_active_investment(region_id).completed_days == 1
		and panel.get_row_update_count() == paused_row_updates,
		"manual paused step updates the count only while the list is closed")
	panel.open_panel()
	await _settle()
	_check(panel.get_row_button(order_id).get_node("OrderDetails/ProgressLabel").text.contains("1/30 dni"),
		"opening the panel synchronizes progress accumulated while it was closed")
	var row_updates_after_manual_step: int = panel.get_row_update_count()
	panel.close_panel()
	top._faster.pressed.emit()
	top._faster.pressed.emit()
	top._faster.pressed.emit()
	clock.set_paused(false)
	var fast_step: Dictionary = clock.advance(1.0 / float(clock.get_days_per_second()))
	_check(fast_step.success and fast_step.steps == 1 and clock.get_speed() == 4,
		"maximum speed advances a day and refreshes the active project")
	var skipped: Dictionary = clock.advance_event_days(3)
	_check(skipped.success and skipped.steps == 3,
		"event skip advances multiple days through the same day update path")
	await _settle()
	_check(engine.get_reader().get_active_investment(region_id).completed_days == 5
		and panel.get_row_update_count() == row_updates_after_manual_step,
		"day and skip events update only the count while the list is closed")

	var mid_order_view: Dictionary = main._capture_view_state()
	mid_order_view["selected_region_id"] = other_region_id
	var mid_order_save: Dictionary = main._save_service.save("slot_02", engine, clock, "Active campaign",
		main._save_compatibility, mid_order_view)
	_check(mid_order_save.success, "active project save is valid")
	var extra_days: Dictionary = clock.advance_event_days(4)
	_check(extra_days.success and extra_days.steps == 4, "campaign can advance beyond its save")
	await _settle()
	var restored_empty: Dictionary = main._save_service.restore("slot_01", engine, clock, main._save_compatibility)
	_check(restored_empty.success, "empty campaign reloads")
	main._restore_view_state(restored_empty.view)
	_check(main.region_management_panel.visible and main.region_management_panel.get_region_id() == region_id,
		"loading a campaign with another selection preserves the open action target")
	_check(panel.get_active_count() == 0
		and top.get_navigation_item_button(202).text.contains("brak aktywnych projektów"),
		"campaign replacement updates the count while leaving closed rows untouched")
	panel.open_panel()
	await _settle()
	_check(panel._empty_message.visible and panel._rows_container.get_child_count() == 0,
		"opening the empty campaign clears rows from the previous campaign")
	panel.close_panel()
	var restored_active: Dictionary = main._save_service.restore("slot_02", engine, clock, main._save_compatibility)
	_check(restored_active.success, "active campaign reloads")
	main._restore_view_state(restored_active.view)
	_check(main.region_management_panel.get_region_id() == region_id
		and main.selection_controller.get_selected_region_id() == other_region_id,
		"campaign restore preserves the action target independently from the restored selection")
	panel.open_panel()
	await _settle()
	_check(panel.get_active_count() == 1 and panel.get_row_button(order_id) != null
		and panel.get_row_button(order_id).get_node("OrderDetails/ProgressLabel").text.contains("5/30 dni"),
		"mid-order reload replaces the list with reader state at its saved progress")

	var started_order_count := 1
	var active_region_ids: Array[String] = engine.get_active_region_ids()
	if active_region_ids.size() > 2:
		var second_region_id: String = active_region_ids[2]
		var second_started: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": second_region_id, "scale": "SMALL"})
		_check(second_started.success, "second active order starts in a different region")
		if second_started.success:
			started_order_count = 2
			await _settle()
			var second_order_id := str(second_started.order.order_id)
			panel.open_panel()
			await _settle()
			_push_click(viewport, panel.get_row_button(second_order_id).get_global_rect().get_center())
			await _settle()
			_check(main.region_management_panel.get_region_id() == second_region_id,
				"clicking a row in another region retargets the action window to that investment")
			panel.open_panel()
			await _settle()
			_push_click(viewport, panel.get_row_button(order_id).get_global_rect().get_center())
			await _settle()
			_check(main.region_management_panel.get_region_id() == region_id,
				"central panel navigation switches back to the first region without stale target data")

	clock.set_paused(false)
	var remaining := 30
	while remaining > 0 and not engine.get_reader().get_active_investments(country_id).is_empty():
		var result: Dictionary = clock.advance_event_days(mini(remaining, 8))
		if not result.success or result.steps < 1:
			_errors += 1
			printerr("FAIL: restored campaign completes through event-day advancement")
			break
		remaining -= result.steps
	await _settle()
	panel.open_panel()
	await _settle()
	_check(engine.get_reader().get_active_investments(country_id).is_empty()
		and panel.get_active_count() == 0 and panel._empty_message.visible,
		"completed orders disappear from the active list")
	_check(engine.get_investment_completion_reports().size() == started_order_count
		and main._event_journal_panel.get_reports().size() == started_order_count,
		"completions remain available through the existing journal without duplicate history")

	panel.open_panel()
	await _settle()
	_check(viewport.get_visible_rect().encloses(panel.get_global_rect()),
		"empty state after completion fits the campaign viewport")
	panel.close_panel()
	clock.set_paused(true)
	var index_before_cancel: int = engine.get_reader().get_infrastructure_index(region_id)
	var cancellation_start: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": region_id, "scale": "SMALL"})
	_check(cancellation_start.success, "a new project starts for cancellation confirmation coverage")
	await _settle()
	var cancellation_order_id := str(cancellation_start.get("order", {}).get("order_id", ""))
	var cancellation_quote: Dictionary = engine.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment", "order_id": cancellation_order_id})
	var budget_after_start: int = engine.get_investment_budget(country_id)
	var cancellation_dialog = main._investment_cancellation_confirmation
	main._open_investment_dialog(region_id)
	main._investment_dialog.get_investment_panel()._cancel_order.pressed.emit()
	await _settle()
	_check(cancellation_dialog.visible and cancellation_dialog.get_pending_order_id() == cancellation_order_id,
		"region action panel opens the same cancellation confirmation")
	cancellation_dialog.get_cancel_button().pressed.emit()
	await _settle()
	_check(not cancellation_dialog.visible and not engine.get_active_investment(region_id).is_empty()
		and engine.get_investment_budget(country_id) == budget_after_start,
		"region action cancellation prompt can be dismissed without applying the command")
	panel.open_panel()
	await _settle()
	panel.get_cancel_button(cancellation_order_id).pressed.emit()
	await _settle()
	_check(cancellation_dialog.visible
		and cancellation_dialog.dialog_text.contains(ViewModel.format_population(cancellation_quote.cost_pln))
		and cancellation_dialog.dialog_text.contains(ViewModel.format_population(cancellation_quote.refund_pln))
		and cancellation_dialog.dialog_text.contains(ViewModel.format_population(cancellation_quote.net_cost_pln)),
		"central panel opens a confirmation with paid cost, progress refund and net cost")
	var refund_before_dialog_progress: int = cancellation_quote.refund_pln
	var progressed_while_confirming: Dictionary = engine.step()
	await _settle()
	cancellation_quote = engine.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment", "order_id": cancellation_order_id})
	budget_after_start = engine.get_investment_budget(country_id)
	_check(progressed_while_confirming.success and cancellation_dialog.visible
		and cancellation_dialog.dialog_text.contains("1/30 dni")
		and cancellation_dialog.dialog_text.contains(ViewModel.format_population(cancellation_quote.refund_pln))
		and cancellation_quote.refund_pln < refund_before_dialog_progress,
		"open cancellation confirmation refreshes its progress and refund after a simulation day")
	if "--capture-cancellation" in OS.get_cmdline_user_args() \
			and DisplayServer.get_name() != "headless":
		await _capture_cancellation_confirmation(viewport, panel, cancellation_dialog, Vector2i(1600, 900))
		await _capture_cancellation_confirmation(viewport, panel, cancellation_dialog, Vector2i(1920, 1080))
		await _capture_cancellation_confirmation(viewport, panel, cancellation_dialog, Vector2i(1600, 900))
	cancellation_dialog.get_cancel_button().pressed.emit()
	await _settle()
	_check(not cancellation_dialog.visible
		and not engine.get_active_investment(region_id).is_empty()
		and engine.get_investment_budget(country_id) == budget_after_start,
		"dismissing the cancellation prompt preserves the active order and budget")
	panel.get_cancel_button(cancellation_order_id).pressed.emit()
	await _settle()
	cancellation_dialog.get_ok_button().pressed.emit()
	await _settle()
	top._finance_button.pressed.emit()
	_check(engine.get_active_investment(region_id).is_empty()
		and engine.get_reader().get_infrastructure_index(region_id) == index_before_cancel
		and engine.get_investment_budget(country_id) == budget_after_start + cancellation_quote.refund_pln
		and top._finance_rows["Zwroty inwestycyjne"].text == Money.exact(cancellation_quote.refund_pln)
		and engine.get_investment_cancellation_reports().size() == 1,
		"confirmed cancellation refunds once, leaves infrastructure unchanged and updates the finance ledger: active=%s index=%s expected_index=%s budget=%s expected_budget=%s refund=%s ledger=%s reports=%s" % [
			not engine.get_active_investment(region_id).is_empty(),
			engine.get_reader().get_infrastructure_index(region_id), index_before_cancel,
			engine.get_investment_budget(country_id), budget_after_start + cancellation_quote.refund_pln,
			cancellation_quote.refund_pln, top._finance_rows["Zwroty inwestycyjne"].text,
			engine.get_investment_cancellation_reports().size()])
	top._finance_panel.hide()
	_check(main._event_journal_panel.get_reports().size() == started_order_count + 1
		and main._event_journal_panel._view_model.get_entries().any(
			func(entry: Dictionary) -> bool: return entry.get("event_type") == "INVESTMENT_CANCELLED"),
		"confirmed cancellation remains available in the event journal")
	var cancellation_report: Dictionary = engine.get_investment_cancellation_reports()[0]
	main._event_journal_panel.open_panel()
	_check(main._event_journal_panel.select_report(cancellation_report.report_id),
		"cancellation report can be selected in the journal")
	await _settle()
	_check(main._event_journal_panel._details.text.contains("Data anulowania")
		and main._event_journal_panel._details.text.contains(ViewModel.format_date(cancellation_report.cancellation_date))
		and main._event_journal_panel._table_cells[9].text.contains(ViewModel.format_population(cancellation_report.refund_pln))
		and main._event_journal_panel._table_cells[13].text.contains(ViewModel.format_population(cancellation_report.net_cost_pln))
		and main._event_journal_panel._impact.text.contains("zastosowany"),
		"journal details show cancellation date, refund, net cost and absence of an effect: details=%s refund=%s net=%s impact=%s" % [
			main._event_journal_panel._details.text,
			main._event_journal_panel._table_cells[9].text,
			main._event_journal_panel._table_cells[13].text,
			main._event_journal_panel._impact.text])
	var map_effect_count: int = main.map_change_overlay._effects.size()
	main._event_journal_panel._show_region_button.pressed.emit()
	await _settle()
	_check(main.map_change_overlay._effects.size() == map_effect_count,
		"cancellation navigation does not draw a completion-effect marker")
	panel.close_panel()
	main.queue_free()
	viewport.queue_free()
	fixture.cleanup()
	await process_frame
	print("Central investment panel tests: %d passed, %d failed" % [_checks - _errors, _errors])
	quit(0 if _errors == 0 else 1)


func _capture(viewport: SubViewport, panel: Control, target_size: Vector2i) -> void:
	viewport.size = target_size
	panel.layout_in_viewport(target_size)
	await _settle()
	await process_frame
	var output_directory := ProjectSettings.globalize_path(SCREENSHOTS)
	if DirAccess.make_dir_recursive_absolute(output_directory) != OK:
		_check(false, "create UI screenshot directory")
		return
	var output_path := output_directory.path_join("%dx%d.png" % [target_size.x, target_size.y])
	_check(viewport.get_texture().get_image().save_png(output_path) == OK,
		"capture active investment panel at %dx%d" % [target_size.x, target_size.y])


func _capture_cancellation_confirmation(viewport: SubViewport, panel: Control,
		dialog: ConfirmationDialog, target_size: Vector2i) -> void:
	viewport.size = target_size
	panel.layout_in_viewport(target_size)
	dialog.popup_centered()
	dialog.position = (target_size - dialog.size) / 2
	await _settle()
	var dialog_rect := Rect2i(dialog.position, dialog.size)
	var viewport_rect := Rect2i(Vector2i.ZERO, target_size)
	_check(viewport_rect.encloses(dialog_rect),
		"cancellation confirmation fits the %dx%d viewport" % [target_size.x, target_size.y])
	var output_directory := ProjectSettings.globalize_path(CANCELLATION_SCREENSHOTS)
	if DirAccess.make_dir_recursive_absolute(output_directory) != OK:
		_check(false, "create cancellation confirmation screenshot directory")
		return
	var output_path := output_directory.path_join("confirmation-%dx%d.png" % [target_size.x, target_size.y])
	var image: Image = viewport.get_texture().get_image()
	var dialog_image: Image = dialog.get_texture().get_image()
	if image != null and dialog_image != null and not image.is_empty() and not dialog_image.is_empty():
		image.blit_rect(dialog_image, Rect2i(Vector2i.ZERO, dialog_image.get_size()), dialog.position)
	_check(image != null and not image.is_empty() and image.save_png(output_path) == OK,
		"capture cancellation confirmation at %dx%d" % [target_size.x, target_size.y])


func _push_click(viewport: Viewport, point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		viewport.push_input(event, true)
