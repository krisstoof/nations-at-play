extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const Fixture = preload("res://tests/map/map_fixture.gd")
const Formatter = preload("res://scripts/ui/region_info_view_model.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)


func _settle() -> void:
	for _frame in 6:
		await process_frame


func _read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	return parsed if parsed is Dictionary else {}


func _write_json(path: String, data: Dictionary) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(data))
	file.close()
	return true


func _shift_ring(points: Array, amount: float) -> Array:
	for index in points.size():
		var point: Variant = points[index]
		if point is Array and point.size() == 2:
			point[0] = float(point[0]) + amount
			points[index] = point
	return points


func _shift_flat_vertices(points: Array, amount: float) -> Array:
	for index in range(0, points.size(), 2):
		points[index] = float(points[index]) + amount
	return points


func _make_two_region_fixture(fixture) -> Error:
	var status: Error = fixture.setup()
	if status != OK:
		return status
	status = fixture.load_mesh(fixture.source)
	if status != OK:
		return status
	fixture.remove_map_labels()
	var catalog_path: String = fixture.directory.path_join("region_catalog.json")
	var geometry_path: String = fixture.directory.path_join("map_geometry.json")
	var meshes_path: String = fixture.directory.path_join("map_meshes.json")
	var catalog := _read_json(catalog_path)
	var geometry := _read_json(geometry_path)
	var meshes := _read_json(meshes_path)
	if not catalog.get("regions") is Array or catalog.regions.size() != 1 \
			or not geometry.get("regions") is Array or geometry.regions.size() != 1 \
			or not meshes.get("regions") is Array or meshes.regions.size() != 1:
		return ERR_INVALID_DATA
	var second_catalog_region: Dictionary = catalog.regions[0].duplicate(true)
	second_catalog_region["id"] = "TEST-02"
	second_catalog_region["name"] = "Fixture Two"
	second_catalog_region["source_code"] = "02"
	second_catalog_region["geometry_reference"]["feature_id"] = "02"
	catalog.regions.append(second_catalog_region)
	var second_geometry_region: Dictionary = geometry.regions[0].duplicate(true)
	second_geometry_region["region_id"] = "TEST-02"
	second_geometry_region["bbox"] = [8, 0, 16, 4]
	var polygons: Array = second_geometry_region.get("polygons", [])
	for polygon_index in polygons.size():
		var polygon_value: Variant = polygons[polygon_index]
		if not polygon_value is Dictionary:
			return ERR_INVALID_DATA
		var polygon: Dictionary = polygon_value
		polygon["exterior"] = _shift_ring(polygon.get("exterior", []), 8.0)
		var holes: Array = polygon.get("holes", [])
		for hole_index in holes.size():
			holes[hole_index] = _shift_ring(holes[hole_index], 8.0)
		polygon["holes"] = holes
		polygons[polygon_index] = polygon
	second_geometry_region["polygons"] = polygons
	geometry["map_bounds"] = [0, 0, 16, 4]
	geometry.regions.append(second_geometry_region)
	var second_mesh_region: Dictionary = meshes.regions[0].duplicate(true)
	second_mesh_region["region_id"] = "TEST-02"
	for component_value: Variant in second_mesh_region.get("components", []):
		if not component_value is Dictionary:
			return ERR_INVALID_DATA
		var component: Dictionary = component_value
		component["vertices"] = _shift_flat_vertices(component.get("vertices", []), 8.0)
	meshes.regions.append(second_mesh_region)
	if not _write_json(catalog_path, catalog) or not _write_json(geometry_path, geometry):
		return ERR_CANT_CREATE
	meshes["map_bounds"] = geometry.map_bounds
	meshes["source_geometry_sha256"] = FileAccess.get_sha256(geometry_path)
	if not _write_json(meshes_path, meshes):
		return ERR_CANT_CREATE
	return OK


func _run() -> void:
	var fixture := Fixture.new()
	var fixture_error: Error = _make_two_region_fixture(fixture)
	_check(fixture_error == OK, "two-region synthetic campaign fixture is ready")
	if fixture_error != OK:
		fixture.cleanup()
		quit(1)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var main = MainScene.instantiate()
	main.data_directory = fixture.directory
	viewport.add_child(main)
	await _settle()
	_check(main._data_initialized, "main campaign loads the two-region fixture")
	if not main._data_initialized:
		main.queue_free()
		viewport.queue_free()
		fixture.cleanup()
		quit(1)
		return
	var engine = main.simulation_engine
	var country_id: String = engine.get_country_id()
	var selection = main.selection_controller.get_selection_state()
	selection.select(Fixture.ID)
	await _settle()
	var guide = main._decision_guide_panel
	guide.open_help(main._build_decision_guide_context(), true)
	var next_button: Button = guide.find_child("DecisionGuideNextButton", true, false)
	next_button.pressed.emit()
	next_button.pressed.emit()
	await _settle()
	var paused_before: bool = main.simulation_runner.clock.is_paused()
	var speed_before: int = main.simulation_runner.clock.get_speed()
	var date_before: String = engine.get_current_date()
	var budget_before: int = engine.get_investment_budget(country_id)
	guide.get_action_button().pressed.emit()
	await _settle()
	var dialog = main._investment_dialog
	var investment_panel = dialog.get_investment_panel()
	_check(not guide.visible and dialog.visible and dialog.get_region_id() == Fixture.ID,
		"guide action opens the real investment window for its selected region")
	_check(investment_panel.is_form_open(), "the investment window opens the quote form")
	if investment_panel._type_buttons.size() == 3 and investment_panel._scale_buttons.size() == 3:
		investment_panel._type_buttons[1].pressed.emit()
		investment_panel._scale_buttons[1].pressed.emit()
	await _settle()
	var quote_snapshot: Dictionary = investment_panel.get_current_quote_snapshot()
	_check(quote_snapshot.get("region_id") == Fixture.ID
		and quote_snapshot.get("project_type_id") == "ECONOMIC_SITE"
		and quote_snapshot.get("scale_id") == "MEDIUM"
		and quote_snapshot.get("quote") is Dictionary,
		"actual project-type and scale controls produce the displayed variant quote")
	var quote: Dictionary = quote_snapshot.get("quote", {})
	dialog.close_dialog()
	await _settle()
	var returned_context: Dictionary = main._build_decision_guide_context()
	var displayed_body: String = guide.get_body_text()
	var cost_text := Formatter.format_population(int(quote.get("cost_pln", 0)))
	_check(guide.visible and guide.get_step_index() == 2
		and returned_context.get("quote_snapshot", {}) == quote_snapshot
		and displayed_body.contains("Tereny inwestycyjne")
		and displayed_body.contains(str(quote_snapshot.get("scale_name", "")))
		and displayed_body.contains(cost_text)
		and displayed_body.contains(str(quote.get("duration_days", ""))),
		"closing investment returns to the guide with the real last-viewed quote")
	_check(engine.get_investment_budget(country_id) == budget_before
		and engine.get_reader().get_active_investments(country_id).is_empty()
		and engine.get_current_date() == date_before
		and main.simulation_runner.clock.is_paused() == paused_before
		and main.simulation_runner.clock.get_speed() == speed_before,
		"viewing a quote does not spend, start, advance, pause, or change simulation speed")

	selection.select("TEST-02")
	await _settle()
	var changed_region_context: Dictionary = main._build_decision_guide_context()
	_check(changed_region_context.get("region_id") == "TEST-02"
		and changed_region_context.get("quote_snapshot", {}).is_empty(),
		"selecting another region invalidates the previously viewed quote")
	engine._budget = 0
	engine.investment_budget_changed.emit(country_id, 0)
	await _settle()
	_check(main._build_decision_guide_context().get("quote_snapshot", {}).is_empty(),
		"a campaign budget change invalidates the cached quote")
	guide.get_action_button().pressed.emit()
	await _settle()
	if investment_panel._type_buttons.size() == 3 and investment_panel._scale_buttons.size() == 3:
		investment_panel._type_buttons[0].pressed.emit()
		investment_panel._scale_buttons[1].pressed.emit()
	await _settle()
	var no_funds_snapshot: Dictionary = investment_panel.get_current_quote_snapshot()
	_check(not no_funds_snapshot.get("quote", {}).get("available", true)
		and no_funds_snapshot.get("quote", {}).get("reason") == "insufficient_funds",
		"the real investment quote exposes insufficient funds for the selected scale")
	dialog.close_dialog()
	await _settle()
	_check(guide.visible
		and guide.get_body_text().contains(str(no_funds_snapshot.get("reason_text", ""))),
		"the returned guide explains the actual insufficient-funds blocker")

	engine._budget = budget_before
	engine.investment_budget_changed.emit(country_id, budget_before)
	await _settle()
	guide.get_action_button().pressed.emit()
	await _settle()
	if investment_panel._type_buttons.size() == 3 and investment_panel._scale_buttons.size() == 3:
		investment_panel._type_buttons[0].pressed.emit()
		investment_panel._scale_buttons[1].pressed.emit()
	await _settle()
	var confirm_quote: Dictionary = investment_panel.get_current_quote_snapshot()
	var confirm_cost: int = int(confirm_quote.get("quote", {}).get("cost_pln", 0))
	_check(confirm_quote.get("quote", {}).get("available", false)
		and engine.get_investment_budget(country_id) == budget_before
		and engine.get_reader().get_active_investments(country_id).is_empty(),
		"a fresh quote remains uncommitted until the player confirms it")
	investment_panel._confirm.pressed.emit()
	await _settle()
	_check(not engine.get_reader().get_active_investment("TEST-02").is_empty()
		and engine.get_investment_budget(country_id) == budget_before - confirm_cost
		and main._build_decision_guide_context().get("quote_snapshot", {}).is_empty(),
		"starting an investment spends once and invalidates the displayed quote")
	dialog.close_dialog()
	await _settle()
	next_button.pressed.emit()
	await _settle()
	_check(guide.visible and guide.get_step_index() == 3
		and guide.get_body_text().contains("0/")
		and guide.get_body_text().contains("Transport"),
		"after return the guide reads actual active-investment progress")

	main._open_guide_active_investments()
	await _settle()
	main._open_guide_active_investments()
	await _settle()
	_check(main._active_investment_panel.visible,
		"a repeated request to open the visible active-investments panel keeps it open")
	main._open_guide_region_comparison()
	await _settle()
	main._open_guide_region_comparison()
	await _settle()
	_check(main._region_comparison_panel.visible,
		"a repeated request to open the visible region-comparison panel keeps it open")
	main._open_guide_event_journal()
	await _settle()
	main._open_guide_event_journal()
	await _settle()
	_check(main._event_journal_panel.visible,
		"a repeated request to open the visible event journal keeps it open")

	main.queue_free()
	viewport.queue_free()
	await _settle()
	fixture.cleanup()
	print("Decision guide integration: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures else 0)
