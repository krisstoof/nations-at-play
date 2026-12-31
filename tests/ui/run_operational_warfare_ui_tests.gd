extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const OperationalWarfare = preload("res://scripts/simulation/operational_warfare_system.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const OperationalWarfarePanel = preload("res://scripts/ui/operational_warfare_panel.gd")
const TopBar = preload("res://scripts/ui/top_bar.gd")

const PLAYER_REGION := "PL-ADM1-01"
const TARGET_REGION := "CZ-ADM1-01"

var _checks := 0
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_errors += 1
		printerr("FAIL: ", message)


func _catalog() -> Catalog:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	catalog.add_country(Country.new("CZ", "Czechy", "CZ"))
	catalog.add_region(Region.new(PLAYER_REGION, "Region gracza", "PL", "PL", 1, "01",
		Geometry.new("fixture", "PL-01", "EPSG:4258", "2025-01-01")))
	catalog.add_region(Region.new(TARGET_REGION, "Region celu", "CZ", "CZ", 1, "01",
		Geometry.new("fixture", "CZ-01", "EPSG:4258", "2025-01-01")))
	return catalog


func _configuration(government_limit_pln: int = 1_000_000_000) -> Dictionary:
	return {"conflict_id": "test-border-conflict", "title": "Testowa obrona granicy",
		"opponent_country_id": "CZ", "theater_region_ids": [TARGET_REGION],
		"commanders": [{"id": "GEN-01", "name": "Gen. Testowy", "skill_bps": 10_000}],
		"force_profile": {"initial_personnel": 40_000,
			"equipment_bps": 8_000, "readiness_bps": 8_000, "training_bps": 7_000,
			"morale_bps": 8_000, "supply_person_days": 1_000_000,
			"cost_per_person_day_pln": 100, "supply_cost_per_person_day_pln": 25},
		"regions": {TARGET_REGION: {"terrain_id": "hills",
			"attack_modifier_bps": 10_000, "defense_modifier_bps": 10_000,
			"defender_personnel": 20_000, "defender_equipment_bps": 7_000,
			"defender_readiness_bps": 7_000, "defender_training_bps": 7_000,
			"defender_morale_bps": 7_000, "defense_rating_bps": 10_000}},
		"government_cost_limit_pln": government_limit_pln}


func _engine(government_limit_pln: int = 1_000_000_000) -> SimulationEngine:
	var engine := SimulationEngine.new()
	var configuration := {"scenario_id": "test-operational-warfare-ui", "country_id": "PL",
		"start_date": "2025-01-01", "admin_level": 1, "infrastructure_index": 25,
		"expected_region_count": 2, "active_region_ids": [PLAYER_REGION, TARGET_REGION],
		"operational_warfare": _configuration(government_limit_pln)}
	_check(engine.initialize(_catalog(), configuration) == OK,
		"the panel fixture initializes a configured two-country conflict")
	return engine


func _find_text(node: Node, fragment: String) -> bool:
	if node is Label and node.text.contains(fragment):
		return true
	for child in node.get_children():
		if _find_text(child, fragment):
			return true
	return false


func _run() -> void:
	var top_bar := TopBar.new()
	root.add_child(top_bar)
	var menu_event := {"requested": false}
	top_bar.operational_warfare_requested.connect(func() -> void: menu_event.requested = true)
	top_bar._on_navigation_menu_item_pressed(104)
	_check(top_bar.get_navigation_item_button(104) != null and menu_event.requested,
		"the country panels menu exposes and emits the operational warfare action")
	var peaceful_engine := SimulationEngine.new()
	_check(peaceful_engine.initialize(_catalog(), {"scenario_id": "test-no-conflict-ui",
		"country_id": "PL", "start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": 2,
		"active_region_ids": [PLAYER_REGION, TARGET_REGION]}) == OK,
		"a scenario without a conflict still initializes")
	var empty_panel := OperationalWarfarePanel.new()
	root.add_child(empty_panel)
	empty_panel.configure(peaceful_engine, _catalog())
	empty_panel.open_panel()
	await process_frame
	_check(_find_text(empty_panel, "Brak aktywnego konfliktu"),
		"a peaceful scenario explains that no operational front is configured")
	empty_panel.free()
	var engine := _engine()
	var panel := OperationalWarfarePanel.new()
	root.add_child(panel)
	panel.configure(engine, _catalog())
	panel.open_panel()
	await process_frame
	_check(panel.visible and panel.find_child("OperationalTargetSelect", true, false) != null
		and panel.find_child("OperationalCommanderSelect", true, false) != null,
		"the configured panel exposes target and commander choices")
	_check(panel.get_quote().get("available", false)
		and int(panel.get_quote().get("estimated_days", 0)) > 0
		and int(panel.get_quote().get("forecast_cost_pln", 0)) > 0,
		"the order form previews duration, logistics, and forecast cost")
	for viewport_size in [Vector2(1600, 900), Vector2(1920, 1080)]:
		panel.layout_in_viewport(viewport_size, 1.0)
		var panel_rect := Rect2(panel.position, panel.custom_minimum_size)
		_check(panel_rect.position.x >= 0.0 and panel_rect.position.y >= 0.0
			and panel_rect.end.x <= viewport_size.x and panel_rect.end.y <= viewport_size.y,
			"the operation panel stays within %dx%d" % [viewport_size.x, viewport_size.y])
	var start: Button = panel.find_child("StartOperationalOrder", true, false)
	_check(start != null and not start.disabled, "available aggregate forces enable the order action")
	var front_event := {"region_id": ""}
	panel.front_region_requested.connect(func(region_id: String) -> void:
		front_event.region_id = region_id)
	if start != null:
		start.pressed.emit()
	await process_frame
	var orders: Array[Dictionary] = engine.get_operational_warfare_orders()
	_check(orders.size() == 1 and orders[0].status == OperationalWarfare.STATUS_ACTIVE
		and orders[0].political_objective_id == "restore_control"
		and orders[0].commander_id == "GEN-01",
		"submitting the form persists the objective, aggregate force, and commander")
	var operation_id := str(orders[0].get("operation_id", "")) if not orders.is_empty() else "missing"
	_check(panel.find_child("OperationalProgress_" + operation_id, true, false) != null
		and panel.find_child("ShowOperationalFront_" + operation_id, true, false) != null,
		"the order card exposes progress and a map-front action")
	var show_front: Button = panel.find_child("ShowOperationalFront_" + operation_id, true, false)
	if show_front != null:
		show_front.pressed.emit()
	_check(front_event.region_id == TARGET_REGION, "the order card publishes the target region for map focus")
	var stop: Button = panel.find_child("StopOperationalOrder_" + operation_id, true, false)
	if stop != null:
		stop.pressed.emit()
	await process_frame
	_check(engine.get_operational_warfare_orders()[0].status == OperationalWarfare.STATUS_HALTED,
		"the player can stop an active operation from its order card")
	var ceasefire: Button = panel.find_child("SignOperationalCeasefire", true, false)
	if ceasefire != null:
		ceasefire.pressed.emit()
	await process_frame
	_check(engine.get_operational_warfare_state().ceasefire_signed
		and engine.get_operational_warfare_orders().size() == 1
		and engine.get_operational_front_orders().is_empty(),
		"the conflict action signs a truce, preserves order history, and removes stale fronts")
	panel.free()

	var rejection_engine := _engine(1)
	var rejection_panel := OperationalWarfarePanel.new()
	root.add_child(rejection_panel)
	rejection_panel.configure(rejection_engine, _catalog())
	rejection_panel.open_panel()
	await process_frame
	var rejection_start: Button = rejection_panel.find_child("StartOperationalOrder", true, false)
	if rejection_start != null:
		rejection_start.pressed.emit()
	await process_frame
	var rejection_orders: Array[Dictionary] = rejection_engine.get_operational_warfare_orders()
	if not rejection_orders.is_empty():
		var reject: Button = rejection_panel.find_child(
			"RejectOperationalCost_" + str(rejection_orders[0].operation_id), true, false)
		if reject != null:
			reject.pressed.emit()
	await process_frame
	_check(rejection_orders.size() == 1
		and rejection_engine.get_operational_warfare_orders()[0].status == OperationalWarfare.STATUS_HALTED
		and rejection_engine.get_operational_warfare_state().available_personnel == 40_000,
		"the government can reject an over-limit forecast and release its reserved forces")
	rejection_panel.free()

	var approval_engine := _engine(1)
	var approval_panel := OperationalWarfarePanel.new()
	root.add_child(approval_panel)
	approval_panel.configure(approval_engine, _catalog())
	approval_panel.open_panel()
	await process_frame
	var approval_start: Button = approval_panel.find_child("StartOperationalOrder", true, false)
	if approval_start != null:
		approval_start.pressed.emit()
	await process_frame
	var pending_orders: Array[Dictionary] = approval_engine.get_operational_warfare_orders()
	_check(pending_orders.size() == 1
		and pending_orders[0].status == OperationalWarfare.STATUS_AWAITING_GOVERNMENT,
		"a forecast above the configured limit waits for explicit government approval")
	if not pending_orders.is_empty():
		var approve: Button = approval_panel.find_child(
			"ApproveOperationalCost_" + str(pending_orders[0].operation_id), true, false)
		if approve != null:
			approve.pressed.emit()
	await process_frame
	_check(approval_engine.get_operational_warfare_orders()[0].status == OperationalWarfare.STATUS_ACTIVE,
		"the government action authorizes the displayed forecast and resumes the order")
	approval_panel.free()
	print("Operational warfare UI checks: %d passed, %d failed" % [_checks - _errors, _errors])
	quit(1 if _errors > 0 else 0)
