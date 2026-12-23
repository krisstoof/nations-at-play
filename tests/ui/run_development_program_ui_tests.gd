extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const Fixture = preload("res://tests/map/map_fixture.gd")
const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const DevelopmentProgram = preload("res://scripts/domain/world/development_program.gd")
const DevelopmentProgramPanel = preload("res://scripts/ui/development_program_panel.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")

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
	for _frame in 5:
		await process_frame


func _make_regional_engine() -> Dictionary:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for index in 3:
		var region_id := "R%02d" % index
		catalog.add_region(Region.new(region_id, "Region %d" % (index + 1), "PL", "PL", 1,
			region_id, Geometry.new("fixture", region_id, "EPSG:2180", "2025-01-01")))
	var config := {"scenario_id": "program-ui", "country_id": "PL",
		"start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": 3}
	var engine := SimulationEngine.new()
	_check(engine.initialize(catalog, config) == OK, "regional panel engine initializes")
	return {"engine": engine, "catalog": catalog}


func _run() -> void:
	var fixture := Fixture.new()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var main = MainScene.instantiate()
	if main.get_script() == null or fixture.setup() != OK \
			or fixture.load_mesh(fixture.source) != OK:
		printerr("Cannot prepare development program UI fixture")
		quit(1)
		return
	fixture.remove_map_labels()
	main.data_directory = fixture.directory
	viewport.add_child(main)
	await _settle()
	if not main._data_initialized:
		printerr("Development program UI fixture did not initialize")
		quit(1)
		return
	var top: Control = main.get_node("TopBar")
	var panel = main._development_program_panel
	_check(panel != null and not panel.visible and top._development_program_button.visible,
		"development program opens from the HUD")
	top._development_program_button.pressed.emit()
	await _settle()
	_check(panel.visible and panel._body.find_child(
		"StartDevelopmentProgram_COUNTRY_PRODUCTION_GROWTH", true, false) != null
		and panel._body.find_child("StartDevelopmentProgram_REGIONAL_DEVELOPMENT", true, false) != null
		and panel._body.find_child("StartDevelopmentProgram_POSITIVE_NET_SIX_MONTHS", true, false) != null,
		"panel shows all three optional program templates")
	var regional_button: Button = panel._body.find_child(
		"StartDevelopmentProgram_REGIONAL_DEVELOPMENT", true, false)
	var net_button: Button = panel._body.find_child(
		"StartDevelopmentProgram_POSITIVE_NET_SIX_MONTHS", true, false)
	_check(regional_button.disabled and not net_button.disabled
		and net_button.text == "Wybierz program",
		"panel disables regional selection when the map has fewer than three regions")
	main.simulation_runner.clock.set_paused(false)
	net_button.pressed.emit()
	await _settle()
	var program: Dictionary = main.simulation_engine.get_development_program()
	_check(program.status == DevelopmentProgram.STATUS_ACTIVE
		and program.type == DevelopmentProgram.TYPE_POSITIVE_MONTHLY_NET,
		"choosing a template shows its active status and objective")
	_check(not main.simulation_runner.clock.is_paused(),
		"starting a program does not pause the game")
	var monthly_goal_visible := false
	for child in panel._body.get_children():
		if child is Label and child.text.contains("Kolejne miesiące z wynikiem netto"):
			monthly_goal_visible = true
	_check(monthly_goal_visible and top._development_program_button.tooltip_text.contains("%"),
		"panel shows monthly progress and updates the HUD status")
	var cancel_button: Button = panel._body.find_child("CancelDevelopmentProgram", true, false)
	_check(cancel_button != null, "active program has an explicit cancel action")
	if cancel_button != null:
		cancel_button.pressed.emit()
	await _settle()
	var next_net_button: Button = panel._body.find_child(
		"StartDevelopmentProgram_POSITIVE_NET_SIX_MONTHS", true, false)
	_check(main.simulation_engine.get_development_program().status == DevelopmentProgram.STATUS_CANCELLED
		and next_net_button != null and not next_net_button.disabled,
		"cancellation freezes the result and leaves the next program choices available")
	_check(not main.simulation_runner.clock.is_paused(),
		"cancelling a program does not force a pause")
	main.simulation_runner.clock.set_paused(true)
	panel.close_panel()
	main.queue_free()
	await process_frame

	var regional_fixture := _make_regional_engine()
	var regional_panel := DevelopmentProgramPanel.new()
	root.add_child(regional_panel)
	regional_panel.configure(regional_fixture.engine, regional_fixture.catalog)
	for viewport_size in [Vector2(1280, 720), Vector2(1600, 900), Vector2(1920, 1080)]:
		regional_panel.layout_in_viewport(viewport_size)
		var panel_rect := regional_panel.get_rect()
		_check(panel_rect.position.x >= 0.0 and panel_rect.position.y >= 0.0
			and panel_rect.end.x <= viewport_size.x and panel_rect.end.y <= viewport_size.y,
			"development panel stays inside viewport %s" % viewport_size)
	regional_panel.open_panel()
	var regional_start: Button = regional_panel._body.find_child(
		"StartDevelopmentProgram_REGIONAL_DEVELOPMENT", true, false)
	_check(regional_start != null and not regional_start.disabled,
		"regional program is available with three controlled regions")
	if regional_start != null:
		regional_start.pressed.emit()
	await _settle()
	var regional_program: Dictionary = regional_fixture.engine.get_development_program()
	var regional_lines := 0
	for child in regional_panel._body.get_children():
		if child is Label and child.text.contains("punktów · obecnie"):
			regional_lines += 1
	_check(regional_program.status == DevelopmentProgram.STATUS_ACTIVE
		and regional_lines == DevelopmentProgram.REGIONAL_TARGET_COUNT,
		"regional panel lists every frozen baseline, target, and current value")
	regional_panel.queue_free()
	print("DEVELOPMENT_PROGRAM_UI_CHECKS %d" % _checks)
	print("DEVELOPMENT_PROGRAM_UI_ERRORS %d" % _errors)
	quit(0 if _errors == 0 else 1)
