extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const MigrationConfig = preload("res://scripts/simulation/migration_config.gd")
const SignalMonitor = preload("res://scripts/simulation/regional_problem_signal_monitor.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run()
	print("Regional problem signal tests: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _run() -> void:
	var config := SignalMonitor.defaults()
	_check(SignalMonitor.is_valid_config(config), "draft thresholds are explicit and valid")
	var invalid_config: Dictionary = config.duplicate(true)
	invalid_config.infrastructure_gap_points = 0
	_check(not SignalMonitor.is_valid_config(invalid_config),
		"invalid working thresholds are rejected")
	var snapshots := _snapshots()
	var january := _summary("2025-01-01", "2025-01-31", -20, 1_500)
	var initial := SignalMonitor.update(snapshots, january, "T", config, [])
	_check(initial.success and initial.active_signals.size() == 4,
		"one close can surface migration, housing, infrastructure, and country upkeep signals together")
	_check(initial.changes.size() == 4
		and initial.active_signals[0].get("condition_change") == "started",
		"each newly active condition creates one start transition")
	var first_migration := _find_signal(initial.active_signals,
		SignalMonitor.SIGNAL_NEGATIVE_MIGRATION)
	_check(first_migration.get("metric_value") == -20
		and first_migration.get("threshold") == 0
		and first_migration.get("period_start_date") == "2025-01-01"
		and first_migration.get("period_end_date") == "2025-01-31",
		"migration signal exposes its measured balance, threshold, and actual period")
	var housing_signal := _find_signal(initial.active_signals,
		SignalMonitor.SIGNAL_BLOCKED_HOUSING)
	_check(not housing_signal.is_empty()
		and str(housing_signal.get("context", "")).contains("To nie dowodzi"),
		"housing context reports the condition without claiming it caused migration")
	var infrastructure_signal := _find_signal(initial.active_signals,
		SignalMonitor.SIGNAL_INFRASTRUCTURE_GAP)
	_check(infrastructure_signal.get("metric_value", 0.0) >= 10.0
		and infrastructure_signal.get("threshold") == 10,
		"infrastructure signal compares known regions against the configured ten-point gap")
	var country_signal := _find_signal(initial.active_signals,
		SignalMonitor.SIGNAL_UNPAID_MAINTENANCE)
	_check(country_signal.get("scope") == "country" and country_signal.get("region_id") == ""
		and country_signal.get("region_name") == "Testowy kraj"
		and country_signal.get("metric_value") == 1_500,
		"unpaid upkeep remains a country signal because the ledger has no regional attribution")

	var february := _summary("2025-02-01", "2025-02-28", -22, 1_800)
	var ongoing := SignalMonitor.update(snapshots, february, "T", config,
		initial.active_signals)
	_check(ongoing.success and ongoing.active_signals.size() == 4 and ongoing.changes.is_empty(),
		"continuing conditions update without generating new transitions")
	var updated_migration := _find_signal(ongoing.active_signals,
		SignalMonitor.SIGNAL_NEGATIVE_MIGRATION)
	_check(updated_migration.get("metric_value") == -22
		and updated_migration.get("occurrence_date") == "2025-01-31"
		and updated_migration.get("event_id") == first_migration.get("event_id")
		and updated_migration.get("condition_change") == "persisted",
		"ongoing migration refreshes current context under the original occurrence ID")
	_check(ongoing.active_signals[0].get("period_end_date") == "2025-02-28",
		"month-boundary evaluation records February's close date")

	var resolved_snapshots := _snapshots(true)
	var resolved := SignalMonitor.update(resolved_snapshots,
		_summary("2025-03-01", "2025-03-31", 0, 0), "T", config,
		ongoing.active_signals)
	_check(resolved.success and resolved.active_signals.is_empty()
		and resolved.changes.size() == 4,
		"each signal is closed when its condition clears")
	for change: Dictionary in resolved.changes:
		_check(change.get("condition_change") == "resolved"
			and change.get("resolution_evaluation_date") == "2025-03-31"
			and change.get("resolution_period_start_date") == "2025-03-01"
			and change.get("resolution_period_end_date") == "2025-03-31"
			and change.get("resolution_context", "") != "",
			"resolved transition exposes the confirming measurement and period to campaign consumers")
	var resolved_migration := _find_signal(resolved.changes,
		SignalMonitor.SIGNAL_NEGATIVE_MIGRATION)
	_check(resolved_migration.get("metric_value") == -22
		and resolved_migration.get("context", "").contains("2025-02-01–2025-02-28")
		and resolved_migration.get("evaluation_date") == "2025-02-28"
		and resolved_migration.get("period_start_date") == "2025-02-01"
		and resolved_migration.get("period_end_date") == "2025-02-28"
		and resolved_migration.get("last_confirmed_metric_value") == -22
		and resolved_migration.get("last_confirmed_context") == resolved_migration.get("context"),
		"resolution keeps the last confirmed metric and its context tied to February")
	_check(resolved_migration.get("resolution_metric_value") == 0
		and resolved_migration.get("resolution_context", "").contains("2025-03-01–2025-03-31")
		and resolved_migration.get("resolution_evaluation_date") == "2025-03-31",
		"resolution stores March's confirming zero separately from the prior negative balance")
	var resolved_housing := _find_signal(resolved.changes,
		SignalMonitor.SIGNAL_BLOCKED_HOUSING)
	var resolved_infrastructure := _find_signal(resolved.changes,
		SignalMonitor.SIGNAL_INFRASTRUCTURE_GAP)
	var resolved_upkeep := _find_signal(resolved.changes,
		SignalMonitor.SIGNAL_UNPAID_MAINTENANCE)
	_check(resolved_housing.get("resolution_metric_value") == 50
		and resolved_housing.get("resolution_context", "").contains("Dostępne miejsca: 50")
		and absf(float(resolved_infrastructure.get("resolution_metric_value", 0.0)) - 3.3333) < 0.001
		and resolved_infrastructure.get("resolution_context", "").contains("średnia")
		and resolved_upkeep.get("resolution_metric_value") == 0
		and resolved_upkeep.get("resolution_context", "").contains("2025-03-01–2025-03-31"),
		"each resolved signal carries its own current-period confirming value and context")
	var returned := SignalMonitor.update(snapshots,
		_summary("2025-04-01", "2025-04-30", -5, 800), "T", config,
		resolved.active_signals)
	var returned_migration := _find_signal(returned.active_signals,
		SignalMonitor.SIGNAL_NEGATIVE_MIGRATION)
	_check(returned.active_signals.size() == 4
		and returned_migration.get("occurrence_date") == "2025-04-30"
		and returned_migration.get("event_id") != first_migration.get("event_id"),
		"a condition that returns after resolution creates one new occurrence")

	var unknown_summary := _summary("2025-05-01", "2025-05-31", null, null)
	var unknown := SignalMonitor.update(_unknown_snapshots(), unknown_summary, "T", config, [])
	_check(unknown.success and unknown.active_signals.is_empty(),
		"missing migration, housing, infrastructure, and upkeep data do not become false problems")
	var partial_housing_snapshots: Array[Dictionary] = [{
		"region_id": "R1", "country_id": "T", "region_name": "Mazowieckie",
		"infrastructure_index": 30, "attractiveness_score": 30,
		"available_housing_people": 0}]
	var partial_housing := SignalMonitor.update(partial_housing_snapshots,
		_summary("2025-05-01", "2025-05-31", null, null), "T", config, [housing_signal])
	var partial_housing_signal := _find_signal(partial_housing.active_signals,
		SignalMonitor.SIGNAL_BLOCKED_HOUSING)
	_check(partial_housing.active_signals.size() == 1 and partial_housing.changes.is_empty()
		and partial_housing_signal.get("evaluation_status") == "unavailable",
		"a missing regional comparison cannot confirm that a housing signal resolved")
	var temporarily_unknown := SignalMonitor.update(_unknown_snapshots(),
		_summary("2025-05-01", "2025-05-31", null, null), "T", config,
		ongoing.active_signals)
	_check(temporarily_unknown.success and temporarily_unknown.active_signals.size() == 4
		and temporarily_unknown.changes.is_empty(),
		"missing monthly data keeps existing signals active without emitting resolved transitions")
	var unavailable_migration := _find_signal(temporarily_unknown.active_signals,
		SignalMonitor.SIGNAL_NEGATIVE_MIGRATION)
	_check(unavailable_migration.get("event_id") == first_migration.get("event_id")
		and unavailable_migration.get("evaluation_status") == "unavailable"
		and unavailable_migration.get("metric_value") == -22
		and unavailable_migration.get("evaluation_unavailable_since_date") == "2025-05-31",
		"unknown evaluation preserves the occurrence and last confirmed measurement")
	var still_unknown := SignalMonitor.update(_unknown_snapshots(),
		_summary("2025-06-01", "2025-06-30", null, null), "T", config,
		temporarily_unknown.active_signals)
	_check(still_unknown.active_signals.size() == 4 and still_unknown.changes.is_empty()
		and _find_signal(still_unknown.active_signals,
			SignalMonitor.SIGNAL_NEGATIVE_MIGRATION).get("evaluation_unavailable_since_date")
			== "2025-05-31",
		"consecutive missing-data months keep the original unavailable date and deduplicate")
	_check(SignalMonitor.is_valid_active_signals(temporarily_unknown.active_signals, "T",
		["R1", "R2", "R3"], "2025-05-31"),
		"saved active signals accept the unavailable-evaluation status")
	var data_returned := SignalMonitor.update(snapshots,
		_summary("2025-07-01", "2025-07-31", -22, 1_800), "T", config,
		still_unknown.active_signals)
	var restored_migration := _find_signal(data_returned.active_signals,
		SignalMonitor.SIGNAL_NEGATIVE_MIGRATION)
	_check(data_returned.changes.is_empty()
		and restored_migration.get("event_id") == first_migration.get("event_id")
		and restored_migration.get("evaluation_status") == "confirmed"
		and not restored_migration.has("evaluation_unavailable_since_date"),
		"returning data confirms the same ongoing occurrence without a duplicate start")
	var unavailable_before_resolution := SignalMonitor.update(_unknown_snapshots(),
		_summary("2025-08-01", "2025-08-31", null, null), "T", config,
		data_returned.active_signals)
	var resolved_after_data_returns := SignalMonitor.update(_snapshots(true),
		_summary("2025-09-01", "2025-09-30", 0, 0), "T", config,
		unavailable_before_resolution.active_signals)
	_check(resolved_after_data_returns.active_signals.is_empty()
		and resolved_after_data_returns.changes.size() == 4,
		"a later complete evaluation confirms and emits each resolution exactly once")
	_check(not SignalMonitor.update(_snapshots(true),
		_summary("2025-10-01", "2025-10-31", 0, 0), "T", config,
		resolved_after_data_returns.active_signals).changes.size(),
		"confirmed resolutions do not repeat in subsequent months")

	_test_month_close_and_save()


func _test_month_close_and_save() -> void:
	var config := SignalMonitor.defaults()
	var source := _make_engine(config)
	var comparison_config := config.duplicate(true)
	comparison_config.negative_net_migration_threshold_people = -SignalMonitor.MAX_INT
	comparison_config.minimum_attractiveness_difference = 100
	comparison_config.infrastructure_gap_points = 100
	comparison_config.unpaid_maintenance_threshold_pln = SignalMonitor.MAX_INT
	var no_signals := _make_engine(comparison_config)
	_check(source != null and no_signals != null, "paired engines initialize with and without active thresholds")
	if source == null or no_signals == null:
		return
	var source_transition_count := {"count": 0}
	var restored_transition_count := {"count": 0}
	source.month_closed.connect(
		func(summary: Dictionary) -> void:
			var changes: Variant = summary.get("regional_problem_signal_changes", [])
			if changes is Array and not changes.is_empty():
				source_transition_count.count += 1)
	_check(_close_month(source).success and _close_month(no_signals).success,
		"first month closes in both paired engines")
	_check(source.get_regional_problem_signals().size() == 3
		and source.get_last_regional_problem_signal_changes().size() == 3,
		"monthly engine update publishes current active signal state and one-time transitions")
	var saved := source.export_save_state()
	var restored := _make_engine(config)
	_check(restored != null, "save target initializes")
	if restored == null:
		return
	var restore_result := restored.restore_save_state(saved)
	_check(restore_result == OK
		and restored.get_regional_problem_signals() == source.get_regional_problem_signals(),
		"save and restore retain only the active signal state needed for deduplication")
	if restore_result != OK:
		return
	restored.month_closed.connect(
		func(summary: Dictionary) -> void:
			var changes: Variant = summary.get("regional_problem_signal_changes", [])
			if changes is Array and not changes.is_empty():
				restored_transition_count.count += 1)
	_check(_close_month(source).success and _close_month(restored).success
		and _close_month(no_signals).success,
		"second month closes at regular simulation speed")
	_check(source.get_regional_problem_signals().size() == 3
		and source.get_last_regional_problem_signal_changes().is_empty()
		and source_transition_count.count == 1 and restored_transition_count.count == 0,
		"persistent issues do not notify again after a month boundary or load")
	_check(source.get_investment_budget("T") == no_signals.get_investment_budget("T")
		and source.get_reader().get_last_month_finances("T") == no_signals.get_reader().get_last_month_finances("T")
		and source.get_reader().get_last_country_migration("T") == no_signals.get_reader().get_last_country_migration("T"),
		"signals do not change budget, maintenance ledger, or migration results")
	_check(source.get_regional_problem_signals() == restored.get_regional_problem_signals()
		and source.export_save_state().regions == restored.export_save_state().regions,
		"restored month-close continuation matches uninterrupted signal and world state")
	_test_max_speed_deduplication(config)


func _test_max_speed_deduplication(config: Dictionary) -> void:
	var engine := _make_engine(config)
	var clock := Clock.new()
	var configure_result: Error = clock.configure(engine) if engine != null else ERR_INVALID_PARAMETER
	_check(configure_result == OK,
		"maximum-speed clock uses the regular simulation engine")
	if configure_result != OK:
		return
	var month_counts := {"closed": 0, "transitions": 0}
	engine.month_closed.connect(func(summary: Dictionary) -> void:
		month_counts.closed += 1
		var changes: Variant = summary.get("regional_problem_signal_changes", [])
		if changes is Array and not changes.is_empty():
			month_counts.transitions += 1)
	_check(clock.set_speed(4) == OK, "maximum simulation speed is available")
	clock.set_paused(false)
	var advance := clock.advance(70.0 / clock.get_days_per_second())
	for _batch in 20:
		if engine.get_step_index() >= 70 or not advance.get("success", false):
			break
		advance = clock.advance(0.0)
	_check(advance.get("success", false) and engine.get_step_index() == 70
			and month_counts.closed == 2 and month_counts.transitions == 1,
			"maximum speed closes two months but starts each persistent issue only once")


func _make_engine(signal_config: Dictionary) -> SimulationEngine:
	var catalog := Catalog.new()
	if catalog.add_country(Country.new("T", "Test country", "T")) != OK:
		return null
	var ids: Array[String] = ["R1", "R2", "R3"]
	for region_id in ids:
		var geometry := Geometry.new("regional-signals-test", region_id, "EPSG:4326", "2025-01-01")
		if catalog.add_region(Region.new(region_id, region_id, "T", "T", 1, region_id, geometry)) != OK:
			return null
	var snapshots: Array[Snapshot] = []
	for region_id in ids:
		snapshots.append(Snapshot.new(region_id, 1_000, "fixture", "2024-12-31", true))
	if catalog.add_population_snapshots(snapshots) != OK:
		return null
	var migration := MigrationConfig.defaults()
	migration.spontaneous_min_bps = 0
	migration.spontaneous_max_bps = 0
	var engine := SimulationEngine.new()
	var result: Error = engine.initialize(catalog, {"scenario_id": "regional-signals-test",
		"country_id": "T", "start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": 3,
		"infrastructure_overrides": {"R1": 30, "R2": 10, "R3": 30},
		"housing_capacity_overrides": {"R1": 1_000, "R2": 1_000, "R3": 1_000},
		"migration": migration, "regional_problem_signals": signal_config})
	return engine if result == OK else null


func _close_month(engine: SimulationEngine) -> Dictionary:
	var result: Dictionary = {}
	for _day in 32:
		result = engine.step()
		if not result.get("success", false) or result.get("month_closed", false):
			return result
	return result


func _snapshots(resolved := false) -> Array[Dictionary]:
	var result: Array[Dictionary] = [
		{"region_id": "R1", "country_id": "T", "region_name": "Mazowieckie",
			"infrastructure_index": 30, "attractiveness_score": 30,
			"available_housing_people": 50 if resolved else 0},
		{"region_id": "R2", "country_id": "T", "region_name": "Śląskie",
			"infrastructure_index": 10 if not resolved else 25,
			"attractiveness_score": 10 if not resolved else 25,
			"available_housing_people": 20},
		{"region_id": "R3", "country_id": "T", "region_name": "Wielkopolskie",
			"infrastructure_index": 30, "attractiveness_score": 30,
			"available_housing_people": 100},
	]
	return result


func _unknown_snapshots() -> Array[Dictionary]:
	return [{"region_id": "R1", "country_id": "T", "region_name": "R1",
		"infrastructure_index": null, "attractiveness_score": null,
		"available_housing_people": null}]


func _summary(start_date: String, end_date: String, net_migration: Variant,
		unpaid_maintenance: Variant) -> Dictionary:
	var regions := {}
	if net_migration is int:
		regions["R1"] = {"data_complete": true, "incoming_people": 5,
			"outgoing_people": 25 if net_migration < 0 else 5,
			"net_migration": net_migration}
	return {"country_id": "T", "country_name": "Testowy kraj",
		"period_start_date": start_date, "end_date": end_date,
		"migration": {"regions": regions},
		"infrastructure_maintenance_unpaid_pln": unpaid_maintenance}


func _find_signal(signals: Array[Dictionary], signal_type: String) -> Dictionary:
	for signal_record: Dictionary in signals:
		if signal_record.get("signal_type") == signal_type:
			return signal_record
	return {}


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)
