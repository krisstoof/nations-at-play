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
	panel.close_panel()
	panel.free()
	top_bar.free()
	print("Diplomacy UI tests: %d passed, %d failed" % [_checks - _errors, _errors])
	quit(0 if _errors == 0 else 1)
