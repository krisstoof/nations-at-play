extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const PoliticalAssessmentPanel = preload("res://scripts/ui/political_assessment_panel.gd")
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


func _settle() -> void:
	for _frame in 3:
		await process_frame


func _collect_text(node: Node) -> String:
	var result := ""
	if node is Label:
		result += node.text + "\n"
	for child in node.get_children():
		result += _collect_text(child)
	return result


func _find_button_by_text(node: Node, value: String) -> Button:
	if node is Button and node.text == value:
		return node
	for child in node.get_children():
		var found := _find_button_by_text(child, value)
		if found != null:
			return found
	return null


func _run() -> void:
	var catalog := Catalog.new()
	_check(catalog.add_country(Country.new("PL", "Polska", "PL")) == OK,
		"fixture country registers")
	for index in 16:
		var region_id := "R%02d" % index
		_check(catalog.add_region(Region.new(region_id, "Region %d" % (index + 1), "PL", "PL",
			1, region_id, Geometry.new("fixture", region_id, "EPSG:2180", "2025-01-01"))) == OK,
			"fixture region %s registers" % region_id)
		var population := 1_000_000 if index == 0 else (100_000 if index == 1 else 40_000)
		_check(catalog.add_population_snapshot(PopulationSnapshot.new(region_id, population,
			"fixture", "2024-12-31", true)) == OK,
			"fixture population %s registers" % region_id)
	var config := {"scenario_id": "test-political-assessment-panel", "country_id": "PL",
		"start_date": "2025-01-01", "admin_level": 1, "infrastructure_index": 25,
		"expected_region_count": 16, "infrastructure_overrides": {"R00": 40, "R01": 20},
		"housing_capacity_overrides": {"R00": 1_000_000, "R01": 110_000}}
	var engine := SimulationEngine.new()
	_check(engine.initialize(catalog, config) == OK, "panel engine initializes")
	var top_bar := TopBar.new()
	root.add_child(top_bar)
	await _settle()
	_check(top_bar.get_navigation_item_button(102).visible
		and top_bar.get_navigation_item_button(102).text == "Ocena polityki",
		"political assessment is reachable from the first-session HUD")
	top_bar.set_political_assessment(engine.get_internal_politics_state())
	_check(top_bar.get_navigation_item_button(102).tooltip_text.contains("Ocena rządu"),
		"HUD entry shows the live approval summary")
	var panel := PoliticalAssessmentPanel.new()
	root.add_child(panel)
	panel.configure(engine, catalog)
	await _settle()
	panel.layout_in_viewport(Vector2(1280.0, 720.0))
	panel.open_panel()
	await _settle()
	var text := _collect_text(panel)
	var approve_button: Button = panel.find_child("ApproveHousingDecision", true, false)
	var alternative_button: Button = panel.find_child("ApproveTransportDecision", true, false)
	var unchanged_button: Button = panel.find_child("LeaveDecisionUnchanged", true, false)
	_check(panel.visible and approve_button != null and alternative_button != null
		and unchanged_button != null,
		"first-session panel exposes approval, transport, and wait actions")
	_check(text.contains("Ocena rządu") and text.contains("Zaufanie")
		and text.contains("Stabilność") and text.contains("Źródło:")
		and text.contains("0–100 pkt") and text.contains("ukończenie"),
		"panel shows separate bounded measures, source, and dated forecast")
	var delegate_button: Button = _find_button_by_text(panel, "Deleguj zadanie")
	var mandate_region: OptionButton = panel.find_child("AiMandateRegion", true, false)
	var mandate_executor: OptionButton = panel.find_child("AiMandateExecutor", true, false)
	var mandate_limit: SpinBox = panel.find_child("AiMandateLimitPln", true, false)
	var mandate_deadline: LineEdit = panel.find_child("AiMandateDeadline", true, false)
	_check(delegate_button != null and mandate_region != null and mandate_executor != null
		and mandate_limit != null and mandate_deadline != null,
		"panel exposes goal, region, executor, spending limit, and deadline for delegation")
	var delegation_budget: int = engine.get_investment_budget("PL")
	if delegate_button != null:
		delegate_button.pressed.emit()
	var delegated_mandate: Dictionary = engine.get_strategic_ai_mandate()
	_check(delegated_mandate.get("status") == "PENDING"
		and delegated_mandate.get("region_id") == "R00"
		and delegated_mandate.get("executor_id") == "housing_ministry"
		and engine.get_investment_budget("PL") == delegation_budget,
		"the visible delegate button saves its selected scope without spending")
	await _settle()
	var active_mandate_text := _collect_text(panel)
	_check(active_mandate_text.contains("stabilność społeczna")
		and not active_mandate_text.contains("social_stability"),
		"an active mandate displays a readable goal name instead of its internal identifier")
	engine.cancel_strategic_ai_mandate()
	await _settle()
	approve_button = panel.find_child("ApproveHousingDecision", true, false)
	alternative_button = panel.find_child("ApproveTransportDecision", true, false)
	unchanged_button = panel.find_child("LeaveDecisionUnchanged", true, false)
	var before := engine.export_save_state()
	var budget_before: int = engine.get_investment_budget("PL")
	unchanged_button.pressed.emit()
	_check(engine.export_save_state() == before
		and engine.get_investment_budget("PL") == budget_before,
		"leaving the decision open changes only panel feedback")
	var quote: Dictionary = engine.quote_administrative_decision()
	alternative_button.pressed.emit()
	await _settle()
	var decision: Dictionary = engine.get_last_administrative_decision()
	_check(decision.get("status") == "IN_PROGRESS"
		and decision.get("selected_option") == "B"
		and decision.get("region_id") == quote.get("alternative_region_id")
		and engine.get_investment_budget("PL") == budget_before - quote.alternative_quote.cost_pln
		and engine.get_current_month_finances("PL").investment_expenses_pln
			== quote.alternative_quote.cost_pln,
		"transport action enters the existing investment ledger exactly once")
	var cancel_button: Button = panel.find_child("CancelAdministrativeDecision", true, false)
	var cancel_requests: Array[String] = []
	panel.cancellation_requested.connect(func(order_id: String) -> void:
		cancel_requests.append(order_id))
	var cancellation_quote: Dictionary = engine.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment",
		"order_id": str(decision.get("investment_order_id", ""))})
	_check(cancel_button != null, "active decision shows cancellation when the existing refund quote is available (decision=%s, quote_available=%s, quote_reason=%s)" % [
		str(decision.get("status", "")), str(cancellation_quote.get("available", false)),
		str(cancellation_quote.get("reason", ""))])
	if cancel_button != null:
		cancel_button.pressed.emit()
	_check(cancel_requests.has(str(decision.get("investment_order_id", ""))),
		"active decision emits the existing order ID for its actual-refund cancellation route")
	var alternative_start := engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": quote.housing_region_id, "investment_type_id": "HOUSING", "scale": "MEDIUM"})
	await _settle()
	var active_alternative_text := _collect_text(panel)
	_check(alternative_start.success
		and active_alternative_text.contains(str(alternative_start.order.order_id))
		and active_alternative_text.contains("planowane ukończenie"),
		"the panel shows the alternative project's ID and actual expected completion date")
	var unrelated_budget_state := engine.get_last_administrative_decision().duplicate(true)
	unrelated_budget_state.alternative_status = "UNAVAILABLE"
	unrelated_budget_state.alternative_unavailable_reason = "insufficient_funds_unrelated"
	_check(panel._alternative_status_text(unrelated_budget_state)
		== "brak środków po późniejszym, niezwiązanym wydatku",
		"the panel distinguishes unrelated spending from a decision-caused lock")
	var delayed_history_entry := decision.duplicate(true)
	delayed_history_entry.alternative_delay_days = 4
	panel._add_history(delayed_history_entry)
	_check(_collect_text(panel).contains("Projekt A był zablokowany przez 4 dni"),
		"history labels the blocked opposite project for a transport decision")

	if _errors == 0:
		print("Political assessment panel tests: %d checks passed" % _checks)
	else:
		printerr("Political assessment panel tests: %d checks, %d failures" % [_checks, _errors])
	quit(0 if _errors == 0 else 1)
