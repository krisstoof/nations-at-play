extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const DiplomacySystem = preload("res://scripts/simulation/diplomacy_system.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const DiplomacyPanel = preload("res://scripts/ui/diplomacy_panel.gd")
const TopBar = preload("res://scripts/ui/top_bar.gd")

var _checks := 0
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_errors += 1
		printerr("FAIL: ", message)


func _find_text(node: Node, fragment: String) -> bool:
	if node is Label and node.text.contains(fragment):
		return true
	if node is Button and node.text.contains(fragment):
		return true
	for child in node.get_children():
		if _find_text(child, fragment):
			return true
	return false


func _collect_controls(node: Node) -> Array[Control]:
	var result: Array[Control] = []
	if node is Control:
		result.append(node)
	for child in node.get_children():
		result.append_array(_collect_controls(child))
	return result


func _run() -> void:
	var top_bar := TopBar.new()
	root.add_child(top_bar)
	var menu_event := {"requested": false}
	top_bar.diplomacy_requested.connect(func() -> void: menu_event.requested = true)
	top_bar._on_navigation_menu_item_pressed(103)
	_check(top_bar.get_navigation_item_button(103) != null and menu_event.requested,
		"the country panels menu exposes and emits the diplomacy action")
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	catalog.add_country(Country.new("CZ", "Czechy", "CZ"))
	var region := Region.new("PL-ADM1-01", "Region testowy", "PL", "PL", 1, "01",
		Geometry.new("fixture", "01", "EPSG:4258", "2025-01-01"))
	_check(catalog.add_region(region) == OK, "the UI fixture registers a controlled region")
	var engine := SimulationEngine.new()
	_check(engine.initialize(catalog, {"scenario_id": "test-diplomacy-ui", "country_id": "PL",
		"start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": 1}) == OK,
		"the UI fixture initializes the shared diplomacy engine")
	var panel := DiplomacyPanel.new()
	root.add_child(panel)
	panel.configure(engine, catalog)
	panel.open_panel()
	await process_frame
	_check(panel.visible and panel.find_child("DiplomaticCountrySelect", true, false) != null
		and panel._country_select.item_count == 1
		and str(panel._country_select.get_item_metadata(0)) == "CZ",
		"the panel offers only a foreign country and shows the bilateral controls")
	_check(_find_text(panel, "Relacja bilateralna")
		and _find_text(panel, "Współpraca gospodarcza")
		and _find_text(panel, "Historia relacji"),
		"the panel explains separate relationship metrics and their history")
	var send: Button = panel.find_child("SendDiplomaticOffer", true, false)
	_check(send != null, "the offer form exposes its send action")
	if send != null:
		send.pressed.emit()
	await process_frame
	var offers: Array[Dictionary] = engine.get_diplomatic_offers()
	_check(offers.size() == 2 and offers[0].status == DiplomacySystem.OFFER_COUNTERED
		and offers[1].status == DiplomacySystem.OFFER_PENDING,
		"sending an offer immediately records the AI counteroffer in the panel flow")
	_check(_find_text(panel, "AI proponuje"),
		"the panel shows the AI's counteroffer reason")
	_check(_find_text(panel, "Zaproponuj warunki z formularza"),
		"the panel lets the player counter with the displayed form terms")
	if offers.size() == 2:
		var accept_name := "AcceptDiplomaticOffer_" + str(offers[1].offer_id)
		var accept: Button = panel.find_child(accept_name, true, false)
		_check(accept != null, "the player can accept a pending counteroffer")
		if accept != null:
			var starting_budget: int = engine.get_investment_budget("PL")
			accept.pressed.emit()
			await process_frame
			_check(engine.get_active_diplomatic_agreements().size() == 1
				and engine.get_investment_budget("PL") == starting_budget - 100_000_000
				and _find_text(panel, "Umowa weszła w życie"),
				"accepting the counteroffer updates the agreement, budget, and player feedback")
			_check(_find_text(panel, "konsultacje bezpieczeństwa")
				and _find_text(panel, "konsultacja przed działaniem obronnym"),
				"the agreement view names its obligations and exit notice")
	var pending_engine := SimulationEngine.new()
	_check(pending_engine.initialize(catalog, {"scenario_id": "test-diplomacy-pending",
		"country_id": "PL", "start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": 1}) == OK,
		"the pending-offer fixture initializes a fresh campaign")
	var pending_terms := {"agreement_type": DiplomacySystem.AGREEMENT_DEFENSE_PACT,
		"cost_pln": 50_000_000, "duration_days": 180, "exit_notice_days": 30,
		"obligations": DiplomacySystem.obligations_for_type(
			DiplomacySystem.AGREEMENT_DEFENSE_PACT)}
	var pending_creation: Dictionary = pending_engine.create_diplomatic_offer("CZ", pending_terms)
	var pending_offer_id := str(pending_creation.get("offer", {}).get("offer_id", ""))
	var pending_snapshot := pending_engine.export_save_state()
	var loaded_pending_engine := SimulationEngine.new()
	_check(loaded_pending_engine.initialize(catalog, {"scenario_id": "test-diplomacy-pending",
		"country_id": "PL", "start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": 1}) == OK
		and loaded_pending_engine.restore_save_state(pending_snapshot) == OK,
		"loading preserves an unresolved outgoing diplomatic offer")
	var resumed_panel := DiplomacyPanel.new()
	root.add_child(resumed_panel)
	resumed_panel.configure(loaded_pending_engine, catalog)
	resumed_panel.open_panel()
	await process_frame
	var resolve_outgoing: Button = resumed_panel.find_child(
		"ResolveOutgoingDiplomaticOffer_" + pending_offer_id, true, false)
	_check(resolve_outgoing != null,
		"the reopened diplomacy panel offers to resolve a pending outgoing offer")
	if resolve_outgoing != null:
		resolve_outgoing.pressed.emit()
		await process_frame
		_check(loaded_pending_engine.get_diplomatic_offers()[0].status == DiplomacySystem.OFFER_ACCEPTED
			and loaded_pending_engine.get_active_diplomatic_agreements().size() == 1,
			"the player can resume the recipient AI response after loading")
	var resumed_controls := _collect_controls(resumed_panel)
	var resumed_form_controls: Array[Control] = [resumed_panel._country_select,
		resumed_panel._cost_input, resumed_panel._duration_input, resumed_panel._notice_input]
	resumed_panel.free()
	var resumed_released := true
	for control: Control in resumed_controls + resumed_form_controls:
		resumed_released = resumed_released and not is_instance_valid(control)
	_check(resumed_released, "the resumed panel releases every generated and form control")
	var solo_catalog := Catalog.new()
	_check(solo_catalog.add_country(Country.new("PL", "Polska", "PL")) == OK,
		"the single-country fixture registers the player country")
	var solo_region := Region.new("PL-ADM1-01", "Region testowy", "PL", "PL", 1, "01",
		Geometry.new("fixture", "01", "EPSG:4258", "2025-01-01"))
	_check(solo_catalog.add_region(solo_region) == OK,
		"the single-country fixture registers a controlled region")
	var solo_engine := SimulationEngine.new()
	_check(solo_engine.initialize(solo_catalog, {"scenario_id": "test-diplomacy-solo",
		"country_id": "PL", "start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": 1}) == OK,
		"the single-country campaign initializes")
	var solo_panel := DiplomacyPanel.new()
	root.add_child(solo_panel)
	solo_panel.configure(solo_engine, solo_catalog)
	await process_frame
	_check(_find_text(solo_panel, "Brak kraju do nawiązania relacji"),
		"the panel explains when the catalog contains no foreign country")
	var solo_controls := _collect_controls(solo_panel)
	var solo_form_controls: Array[Control] = [solo_panel._country_select,
		solo_panel._cost_input, solo_panel._duration_input, solo_panel._notice_input]
	var solo_fields_owned := true
	for control: Control in solo_form_controls:
		solo_fields_owned = solo_fields_owned and control.get_parent() != null
	_check(solo_fields_owned, "the single-country panel still owns every form control")
	solo_panel.free()
	var solo_released := true
	for control: Control in solo_controls + solo_form_controls:
		solo_released = solo_released and not is_instance_valid(control)
	_check(solo_released, "the single-country panel frees every form and message control")
	var panel_controls := _collect_controls(panel)
	var panel_form_controls: Array[Control] = [panel._country_select,
		panel._cost_input, panel._duration_input, panel._notice_input]
	panel.close_panel()
	panel.free()
	var panel_released := true
	for control: Control in panel_controls + panel_form_controls:
		panel_released = panel_released and not is_instance_valid(control)
	_check(panel_released, "the populated panel frees all generated and form controls")
	top_bar.free()
	print("Diplomacy UI tests: %d passed, %d failed" % [_checks - _errors, _errors])
	quit(0 if _errors == 0 else 1)
