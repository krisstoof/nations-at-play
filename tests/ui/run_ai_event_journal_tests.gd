extends SceneTree

const EventJournalPanel = preload("res://scripts/ui/event_journal_panel.gd")

var _checks := 0
var _failures := 0


class RegionDefinition:
	extends RefCounted
	var id := ""
	var name := ""
	var country_id := ""

	func _init(region_id: String, region_name: String, country: String) -> void:
		id = region_id
		name = region_name
		country_id = country


class Catalog:
	extends RefCounted
	var regions: Dictionary = {}

	func _init() -> void:
		regions["R1"] = RegionDefinition.new("R1", "Region jeden", "PL")

	func get_region(region_id: String):
		return regions.get(region_id)


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)


func _run() -> void:
	var panel := EventJournalPanel.new()
	root.add_child(panel)
	await process_frame
	var record := {"decision_id": "ai-decision-00000001", "date": "2025-03-02",
		"country_id": "PL", "goal_id": "diplomatic_security",
		"action_id": "diplomacy_counter", "region_id": "R1",
		"rationale": "AI chose a counteroffer using visible terms and bilateral relations.",
		"rejected_alternative": {"action_id": "wait", "reason": "lower_score_than_wait"},
		"cost_pln": 0, "outcome": "EXECUTED", "mandate_id": "",
		"selected_score": 72, "rng_state_before": 123, "rng_state_after": 123,
		"source_id": "offer-00000001"}
	var no_reports: Array[Dictionary] = []
	var regions: Array[String] = ["R1"]
	var records: Array[Dictionary] = [record]
	panel.configure(Catalog.new(), no_reports, "PL", regions, "2025-03-02",
		no_reports, no_reports, records)
	panel.open_panel()
	if panel._list.get_item_count() > 0:
		panel._on_event_selected(0)
	await process_frame
	await process_frame
	var table_text := ""
	for cell: Label in panel._table_cells:
		table_text += cell.text + " "
	_check(panel.get_result_count() == 1
		and panel._title.text.contains("Kontrpropozycja")
		and panel._details.text.contains("2025")
		and panel._details.text.contains("PL")
		and panel._details.text.contains("Region jeden")
		and table_text.contains("bezpieczeństwo dyplomatyczne")
		and table_text.contains("ocena niższa od oczekiwania")
		and not table_text.contains("diplomatic_security")
		and not table_text.contains("lower_score_than_wait")
		and panel._impact.text.contains("visible terms")
		and not panel._show_region_button.disabled,
		"the journal renders a diplomatic AI event, source rationale, and navigable scope")
	print("AI event journal tests: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
