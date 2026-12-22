extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const PopulationState = preload("res://scripts/domain/population/population_state.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const WorldStateReader = preload("res://scripts/simulation/world_state_reader.gd")
const Planner = preload("res://scripts/simulation/migration_planner.gd")
const RegionInfoViewModel = preload("res://scripts/ui/region_info_view_model.gd")

var passed := 0
var failed := 0


func check(value: bool, label: String) -> void:
	if value:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func make_catalog(populations: Array) -> Catalog:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("T", "Państwo testowe", "T"))
	for index in populations.size():
		var id := "R%d" % index
		catalog.add_region(Region.new(id, id, "T", "T", 1, id,
			Geometry.new("fixture", id, "EPSG:2180", "2025-01-01")))
		if populations[index] != null:
			catalog.add_population_snapshot(Snapshot.new(id, populations[index], "fixture", "2024-12-31", true))
	return catalog


func make_engine(populations: Array, infrastructure: Dictionary, start_date := "2025-01-01",
		housing: Dictionary = {}) -> SimulationEngine:
	var engine := SimulationEngine.new()
	var config := {"scenario_id": "migration-test", "country_id": "T", "start_date": start_date,
		"admin_level": 1, "infrastructure_index": 25, "infrastructure_overrides": infrastructure,
		"housing_capacity_overrides": housing, "expected_region_count": populations.size()}
	var error: Error = engine.initialize(make_catalog(populations), config)
	check(error == OK, "engine initializes")
	return engine


func close_month(engine: SimulationEngine) -> Dictionary:
	var result: Dictionary = {}
	for day in 32:
		result = engine.step()
		if not result.success or result.month_closed:
			break
	return result


func test_reference_flow() -> void:
	var engine := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30})
	var reader = engine.get_reader()
	var changed: Array[String] = []
	engine.regions_changed.connect(func(ids: Array[String]): changed.assign(ids))
	check(reader.get_region_attractiveness("R1") == 30
		and reader.get_region_housing("R1").housing_capacity_people == 510_000,
		"attractiveness and initial housing capacity are exposed")
	var initial_panel: RegionInfoViewModel = RegionInfoViewModel.new(engine._catalog, "R0", reader)
	check(initial_panel.migration_text.contains("Brak zakończonego miesiąca"),
		"panel explains when no month has closed yet")
	var result := close_month(engine)
	check(result.success and result.month_closed, "month end step succeeds")
	check(reader.get_region_population("R0") == 999_500, "reference source loses 500 residents")
	check(reader.get_region_population("R1") == 500_500, "reference destination gains 500 residents")
	check(reader.aggregate_population("T").subtotal == 1_500_000, "internal migration conserves population")
	check(result.migration_summary.country.total_internal_migrants == 500, "country summary counts unique migrants")
	check(result.migration_summary.regions.R0.net_migration == -500
		and result.migration_summary.regions.R1.net_migration == 500, "regional net migration is reported")
	for id in engine.get_active_region_ids():
		var row: Dictionary = reader.get_last_region_migration(id)
		check(row.closing_population - row.opening_population == row.net_migration,
			"regional opening to closing population delta is the net migration")
	check(changed == ["R0", "R1"], "migration emits unique sorted changed region IDs")
	var updated_panel: RegionInfoViewModel = RegionInfoViewModel.new(engine._catalog, "R0", reader)
	check(updated_panel.migration_text.contains("Odpływ: -500")
		and updated_panel.migration_text.contains("Saldo: -500"), "panel presents signed monthly migration flows")
	var exposed: Dictionary = reader.get_last_country_migration("T")
	exposed.total_internal_migrants = -1
	check(reader.get_last_country_migration("T").total_internal_migrants == 500, "reader returns safe copies")
	check(engine._catalog.get_population_snapshot("R0").total_population == 1_000_000,
		"migration leaves the source snapshot immutable")


func test_capacity_partial_month_and_zero_population() -> void:
	var constrained := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30}, "2025-01-01",
		{"R1": 500_100})
	close_month(constrained)
	check(constrained.get_reader().get_region_population("R0") == 999_900
		and constrained.get_reader().get_region_population("R1") == 500_100, "housing caps shared arrivals")
	var partial := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30}, "2025-01-15")
	var result := close_month(partial)
	check(result.success and result.month_summary.days == 17, "first partial month records elapsed days")
	check(partial.get_reader().get_last_population_period() == {
		"start_date": "2025-01-15", "end_date": "2025-01-31"},
		"population comparison starts on the actual first day of a partial scenario month")
	var december := make_engine([100], {}, "2025-12-31")
	check(december.get_reader().get_last_population_period().is_empty(), "no previous period on a new campaign")
	close_month(december)
	check(december.get_current_date() == "2026-01-01"
		and december.get_reader().get_last_population_period() == {
			"start_date": "2025-12-31", "end_date": "2025-12-31"},
		"January reports the previous year's last day as the closed December period")
	close_month(december)
	check(december.get_reader().get_last_population_period() == {
		"start_date": "2026-01-01", "end_date": "2026-01-31"},
		"the next zero-change close advances the comparison period")
	check(partial.get_reader().get_region_population("R0") == 999_800, "first partial month prorates outflow")
	var zero_receiver := make_engine([0, 1_000_000], {"R0": 35, "R1": 30}, "2025-01-01",
		{"R0": 1_000})
	close_month(zero_receiver)
	check(zero_receiver.get_reader().get_region_population("R0") == 500
		and zero_receiver.get_reader().get_region_population("R1") == 999_500, "known zero population may receive migrants")


func test_missing_data_and_workforce() -> void:
	var missing := make_engine([1_000_000, null], {"R0": 25, "R1": 30})
	var result := close_month(missing)
	check(result.success and not result.migration_summary.country.data_complete,
		"unknown population remains unknown in migration summary")
	check(missing.get_reader().get_region_population("R1") == null
		and result.migration_summary.regions.R1.closing_population == null,
		"migration never turns missing data into zero")
	var workforce := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30})
	var reader = workforce.get_reader()
	var source: PopulationState = PopulationState.new(1_000_000, 450_000, 100_000, true)
	var target: PopulationState = PopulationState.new(500_000, 225_000, 0, true)
	check(workforce._world.update_population("R0", source) == OK
		and workforce._world.update_population("R1", target) == OK, "workforce fixture is valid")
	close_month(workforce)
	var migrated_source: PopulationState = reader.get_region_state("R0").population
	var migrated_target: PopulationState = reader.get_region_state("R1").population
	check(migrated_source.reserved_workforce == 100_000 and migrated_source.total_population == 999_500,
		"reserved source workforce is preserved")
	check(migrated_source.workforce_capacity + migrated_target.workforce_capacity == 675_000,
		"known workforce capacity moves without being created or destroyed")
	check(migrated_source.workforce_capacity == 449_806 and migrated_target.workforce_capacity == 225_194,
		"500 migrants transfer 194 workforce capacity with proportional floor rounding")
	var migration_summary: Dictionary = workforce.get_last_month_summary().migration
	check(migration_summary.regions.R0.workforce_capacity_delta == -194
		and migration_summary.regions.R1.workforce_capacity_delta == 194,
		"regional migration rows report workforce capacity deltas")
	check(migration_summary.flows == migration_summary.country.flows
		and migration_summary.flows[0].workforce_capacity == 194,
		"country and top-level flow reports include the same workforce transfer")


func test_month_boundary_investment_and_planner_edges() -> void:
	var engine := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30}, "2025-01-01")
	var accepted: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R0", "scale": "SMALL"})
	check(accepted.success, "investment starts before month boundary")
	var month_result := {}
	for day in 31:
		month_result = engine.step()
	check(month_result.success and month_result.month_closed, "investment completes atomically on boundary")
	check(engine.get_reader().get_infrastructure_index("R0") == 27,
		"completed infrastructure is visible before monthly attractiveness")
	check(month_result.migration_summary.country.total_internal_migrants == 300,
		"month end migration uses completed investment attractiveness")
	var shared_destination: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25},
		{"region_id": "B", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25},
		{"region_id": "C", "country_id": "T", "population_known": true, "population": 500_000,
			"housing_capacity_people": 500_010, "infrastructure_index": 30}]
	for snapshot in shared_destination:
		snapshot["workforce_known"] = false
		snapshot["workforce_capacity"] = 0
		snapshot["reserved_workforce"] = 0
	var competition := Planner.plan(shared_destination, {
		"initial_housing_reserve_bps": 200, "max_monthly_outflow_bps": 10,
		"minimum_attractiveness_difference": 1, "migration_bps_per_attractiveness_point": 1}, 31, 31)
	check(competition.success and competition.country.total_internal_migrants == 10,
		"competing sources share fixed destination capacity")
	check(competition.flows.size() == 2 and competition.flows[0].people == 5
		and competition.flows[1].people == 5, "source competition ties resolve by stable region ID")
	var asymmetric_demand: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "B", "country_id": "T", "population_known": true, "population": 200_000,
			"housing_capacity_people": 204_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "C", "country_id": "T", "population_known": true, "population": 500_000,
			"housing_capacity_people": 500_060, "infrastructure_index": 30,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0}]
	var asymmetric_plan := Planner.plan(asymmetric_demand, {
		"initial_housing_reserve_bps": 200, "max_monthly_outflow_bps": 10,
		"minimum_attractiveness_difference": 1, "migration_bps_per_attractiveness_point": 1}, 31, 31)
	check(asymmetric_plan.success and asymmetric_plan.flows.size() == 2
		and asymmetric_plan.flows[0].source_id == "A" and asymmetric_plan.flows[0].people == 50
		and asymmetric_plan.flows[1].source_id == "B" and asymmetric_plan.flows[1].people == 10,
		"destination capacity competition uses full demand before proportional allocation")
	shared_destination.reverse()
	var reordered := Planner.plan(shared_destination, {
		"initial_housing_reserve_bps": 200, "max_monthly_outflow_bps": 10,
		"minimum_attractiveness_difference": 1, "migration_bps_per_attractiveness_point": 1}, 31, 31)
	check(reordered.success and reordered.flows == competition.flows,
		"plan is independent of snapshot insertion order")
	var no_better_destination: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_000_000, "infrastructure_index": 30,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "B", "country_id": "T", "population_known": true, "population": 500_000,
			"housing_capacity_people": 510_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0}]
	var lower_target := Planner.plan(no_better_destination, {
		"initial_housing_reserve_bps": 200, "max_monthly_outflow_bps": 10,
		"minimum_attractiveness_difference": 1, "migration_bps_per_attractiveness_point": 1}, 31, 31)
	check(lower_target.success and lower_target.flows.is_empty(),
		"region with no more attractive destination has no outflow")
	var other_country: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "B", "country_id": "X", "population_known": true, "population": 500_000,
			"housing_capacity_people": 510_000, "infrastructure_index": 30,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0}]
	var cross_border := Planner.plan(other_country, {
		"initial_housing_reserve_bps": 200, "max_monthly_outflow_bps": 10,
		"minimum_attractiveness_difference": 1, "migration_bps_per_attractiveness_point": 1}, 31, 31)
	check(cross_border.success and cross_border.flows.is_empty(), "migration never crosses country borders")
	var many_targets: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 0},
		{"region_id": "B", "country_id": "T", "population_known": true, "population": 0,
			"housing_capacity_people": 20_000, "infrastructure_index": 50},
		{"region_id": "C", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 100}]
	for snapshot in many_targets:
		snapshot["workforce_known"] = false
		snapshot["workforce_capacity"] = 0
		snapshot["reserved_workforce"] = 0
	var many_target_plan := Planner.plan(many_targets, {
		"initial_housing_reserve_bps": 200, "max_monthly_outflow_bps": 10,
		"minimum_attractiveness_difference": 1, "migration_bps_per_attractiveness_point": 1}, 31, 31)
	check(many_target_plan.success and many_target_plan.flows.size() == 2
		and many_target_plan.country.total_internal_migrants == 1_000,
		"one source can allocate migrants across multiple eligible destinations")


func test_zero_migration_diagnosis_reproduction() -> void:
	var populations: Array = []
	var infrastructure := {}
	var housing := {}
	for index in 16:
		var region_id := "R%d" % index
		populations.append(1_000_000)
		infrastructure[region_id] = 45 if index == 0 else (30 if index == 1 else 25)
		housing[region_id] = 1_000_000 if index < 2 else 1_020_000
	var engine := make_engine(populations, infrastructure, "2026-01-01", housing)
	var reader = engine.get_reader()
	var january := close_month(engine)
	var january_summary: Dictionary = january.month_summary
	var january_migration: Dictionary = january_summary.migration
	var low_region: Dictionary = january_migration.regions.R2
	var top_region: Dictionary = january_migration.regions.R0
	check(january.success and january.month_closed
		and january_summary.period_start_date == "2026-01-01"
		and january_summary.end_date == "2026-01-31",
		"synthetic 16-region reproduction records the January close period")
	check(january_migration.country.total_internal_migrants == 0
		and january_migration.country.net_migration == 0 and january_migration.flows.is_empty(),
		"two full attractive regions and fourteen equal regions produce a true zero-flow month")
	check(low_region.attractiveness_score == 25
		and low_region.housing_capacity_people == 1_020_000
		and low_region.opening_available_housing_people == 20_000
		and low_region.available_housing_people == 20_000
		and low_region.incoming_people == 0 and low_region.outgoing_people == 0
		and low_region.net_migration == 0
		and low_region.eligible_destination_count == 0,
		"a lower-attraction region has capacity but no eligible higher destination")
	check(top_region.attractiveness_score == 45
		and top_region.opening_available_housing_people == 0
		and top_region.available_housing_people == 0
		and top_region.incoming_people == 0 and top_region.outgoing_people == 0
		and top_region.net_migration == 0,
		"the most attractive region is full and has no migration flow")
	var january_explanation: Dictionary = Planner.explain_region(january_summary, "R2")
	check(january_explanation.status == "zero_flows"
		and january_explanation.message.contains("01.01.2026–31.01.2026")
		and january_explanation.message.contains("atrakcyjniejsze regiony nie miały wolnych miejsc"),
		"closed-month explanation attributes zero flows to full attractive destinations")
	check(reader.aggregate_population("T").subtotal == 16_000_000,
		"zero-flow month preserves the synthetic country population")

	var accepted: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R2", "scale": "SMALL"})
	var february := close_month(engine)
	var february_summary: Dictionary = february.month_summary
	var february_migration: Dictionary = february_summary.migration
	var active_order: Dictionary = reader.get_active_investment("R2")
	var february_explanation: Dictionary = Planner.explain_region(
		february_summary, "R2", not active_order.is_empty())
	check(accepted.success and february.success and february_summary.days == 28
		and not active_order.is_empty() and active_order.completed_days < active_order.duration_days,
		"a project remains active through the next short month")
	check(reader.get_infrastructure_index("R2") == 25
		and february_migration.regions.R2.attractiveness_score == 25
		and february_migration.regions.R2.housing_capacity_people == 1_020_000
		and february_migration.regions.R2.opening_available_housing_people == 20_000
		and february_migration.regions.R2.available_housing_people == 20_000
		and february_migration.regions.R2.incoming_people == 0
		and february_migration.regions.R2.outgoing_people == 0
		and february_migration.regions.R2.net_migration == 0
		and february_migration.country.total_internal_migrants == 0
		and february_migration.country.net_migration == 0 and february_migration.flows.is_empty(),
		"an active investment leaves attraction and migration unchanged until completion")
	check(february_explanation.message.contains("01.02.2026–28.02.2026")
		and february_explanation.current_note.contains("Obecnie trwa inwestycja")
		and february_explanation.current_note.contains("po ukończeniu"),
		"active construction is labelled current and separated from the February cause")
	var february_saved_state: Dictionary = engine.export_save_state()

	var march := close_month(engine)
	var march_summary: Dictionary = march.month_summary
	var march_migration: Dictionary = march_summary.migration
	var completed_region: Dictionary = march_migration.regions.R2
	check(march.success and march_summary.period_start_date == "2026-03-01"
		and march_summary.end_date == "2026-03-31"
		and reader.get_active_investment("R2").is_empty(),
		"March is the first closed month after the investment completes")
	check(reader.get_infrastructure_index("R2") == 27
		and completed_region.attractiveness_score == 27
		and completed_region.housing_capacity_people == 1_020_000
		and completed_region.opening_available_housing_people == 20_000
		and completed_region.available_housing_people == 17_400
		and completed_region.incoming_people > 0
		and completed_region.outgoing_people == 0 and completed_region.net_migration == 2_600
		and march_migration.country.total_internal_migrants == 2_600
		and march_migration.country.net_migration == 0 and march_migration.flows.size() == 13,
		"migration resumes after the completed investment makes the region more attractive")
	check(reader.aggregate_population("T").subtotal == 16_000_000
		and completed_region.closing_population - completed_region.opening_population == completed_region.net_migration,
		"post-completion arrivals conserve country population and match the regional balance")
	var saved_state: Dictionary = engine.export_save_state()
	var restored := make_engine(populations, infrastructure, "2026-01-01", housing)
	check(restored.restore_save_state(saved_state) == OK
		and restored.get_reader().get_last_month_summary() == march_summary,
		"save and restore retain period-specific migration diagnostic data")
	var legacy_state: Dictionary = february_saved_state.duplicate(true)
	var legacy_regions: Dictionary = legacy_state.last_month_summary.migration.regions
	for region_id in legacy_regions:
		for key in ["opening_available_housing_people", "eligible_destination_count",
				"potential_outflow_before_reserve_people", "potential_outflow_people",
				"eligible_incoming_source_count", "potential_incoming_source_count"]:
			legacy_regions[region_id].erase(key)
	var legacy_engine := make_engine(populations, infrastructure, "2026-01-01", housing)
	check(legacy_engine.restore_save_state(legacy_state) == OK,
		"older migration summaries remain compatible when diagnostic fields are absent")
	var legacy_explanation: Dictionary = Planner.explain_region(
		legacy_engine.get_reader().get_last_month_summary(), "R2")
	check(legacy_explanation.status == "missing_diagnostic_data"
		and legacy_explanation.message.contains("nie zawiera szczegółów"),
		"older saves report unavailable historical explanation without guessing a cause")

	var empty_region_engine := make_engine([0, 1_000_000], {"R0": 25, "R1": 30},
		"2026-01-01", {"R0": 0, "R1": 1_000_000})
	var empty_region_close := close_month(empty_region_engine)
	var empty_region_explanation: Dictionary = Planner.explain_region(
		empty_region_close.month_summary, "R0")
	check(empty_region_explanation.message.contains("region nie miał mieszkańców")
		and not empty_region_explanation.message.contains("nie było atrakcyjniejszego regionu"),
		"zero population is not misattributed to a missing attractive destination")


func test_boundaries_and_daily_behavior() -> void:
	var daily := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30})
	var daily_result := daily.step()
	check(daily_result.success and daily.get_reader().get_region_population("R0") == 1_000_000
		and daily.get_reader().get_last_country_migration("T").is_empty(),
		"ordinary day does not run migration")
	var same_attraction := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 25})
	var same_month := close_month(same_attraction)
	check(same_month.success and same_month.migration_summary.country.total_internal_migrants == 0,
		"equal attractiveness does not create flows")
	var no_capacity := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30}, "2025-01-01",
		{"R1": 500_000})
	var no_capacity_result := close_month(no_capacity)
	check(no_capacity_result.success and no_capacity_result.migration_summary.country.total_internal_migrants == 0,
		"full destination cannot receive migrants")
	var max_outflow := make_engine([1_000_000, 500_000], {"R0": 0, "R1": 100})
	max_outflow._migration_config.migration_bps_per_attractiveness_point = 10_000
	var capped := close_month(max_outflow)
	check(capped.success and max_outflow.get_reader().get_region_population("R0") == 999_000,
		"monthly outflow respects the configured maximum")
	var leap := make_engine([1_000_000], {}, "2024-02-01")
	var leap_month := close_month(leap)
	check(leap_month.success and leap.get_current_date() == "2024-03-01"
		and leap_month.migration_summary.country.month == 2, "leap February closes after 29 days")
	var new_year := make_engine([1_000_000], {}, "2024-12-01")
	var december := close_month(new_year)
	check(december.success and new_year.get_current_date() == "2025-01-01"
		and december.migration_summary.country.year == 2024, "December closes into the next year")
	var active := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 25}, "2025-01-31")
	var accepted := active.execute_command({"type": "start_infrastructure_investment",
		"region_id": "R0", "scale": "SMALL"})
	var active_boundary := active.step()
	check(accepted.success and active_boundary.success
		and active.get_reader().get_active_investment("R0").completed_days == 1
		and active.get_reader().get_region_state("R0").active_order_ids.size() == 1,
		"monthly migration preserves a progressing investment order")


func test_atomicity_tax_timing_and_long_run() -> void:
	var failing := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30}, "2025-01-31")
	var reader = failing.get_reader()
	var old_budget: int = failing.get_investment_budget("T")
	var old_finances: Dictionary = failing.get_current_month_finances("T")
	var emitted := 0
	failing.regions_changed.connect(func(_ids): emitted += 1)
	failing.migration_changed.connect(func(_summary): emitted += 1)
	failing._migration_config = {}
	var rejected := failing.step()
	check(not rejected.success and failing.get_current_date() == "2025-01-31"
		and failing.get_step_index() == 0 and failing.get_investment_budget("T") == old_budget,
		"failed migration preserves date, step and budget")
	check(reader.get_region_population("R0") == 1_000_000
		and failing.get_current_month_finances("T") == old_finances and emitted == 0,
		"failed migration preserves populations, finance and success signals")
	var with_migration := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30})
	var without_migration := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30})
	without_migration._migration_config.max_monthly_outflow_bps = 0
	var migrated_month := close_month(with_migration)
	var unchanged_month := close_month(without_migration)
	check(migrated_month.month_summary.tax_revenue_pln == unchanged_month.month_summary.tax_revenue_pln,
		"month-end migration does not change taxes retroactively")
	check(with_migration.get_reader().get_country_economy("T").daily_tax_revenue_pln
		> without_migration.get_reader().get_country_economy("T").daily_tax_revenue_pln,
		"new population changes the next day's economic forecast")
	var long_run := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30})
	for day in 3_652:
		var result: Dictionary = long_run.step()
		if not result.success:
			check(false, "10-year simulation completes without step failure")
			return
	var long_reader = long_run.get_reader()
	var source_population: int = long_reader.get_region_population("R0")
	var target_population: int = long_reader.get_region_population("R1")
	check(source_population >= 0 and target_population >= 0
		and source_population + target_population == 1_500_000,
		"10-year simulation preserves nonnegative population balance")
	check(target_population <= long_reader.get_region_housing("R1").housing_capacity_people,
		"10-year simulation never exceeds destination capacity")
	for day in 32_872:
		var result: Dictionary = long_run.step()
		if not result.success:
			check(false, "100-year simulation completes without step failure")
			return
	source_population = long_reader.get_region_population("R0")
	target_population = long_reader.get_region_population("R1")
	check(source_population >= 0 and target_population >= 0
		and source_population + target_population == 1_500_000
		and target_population <= long_reader.get_region_housing("R1").housing_capacity_people,
		"100-year simulation preserves population and housing invariants")
	var poland_populations: Array = [2_359_087]
	for index in 15:
		poland_populations.append(2_342_000)
	var poland_infrastructure := {}
	for index in 16:
		poland_infrastructure["R%d" % index] = 25
	var poland := make_engine(poland_populations, poland_infrastructure)
	var poland_month := close_month(poland)
	check(poland_month.success and poland.get_reader().aggregate_population("T").subtotal == 37_489_087,
		"equal-attractiveness scenario preserves the Poland starting population")
	var huge: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true,
			"population": 4_611_686_018_427_387_904, "housing_capacity_people": 4_611_686_018_427_387_904,
			"infrastructure_index": 25, "workforce_known": false,
			"workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "B", "country_id": "T", "population_known": true,
			"population": 4_611_686_018_427_387_904, "housing_capacity_people": 4_611_686_018_427_387_904,
			"infrastructure_index": 30, "workforce_known": false,
			"workforce_capacity": 0, "reserved_workforce": 0}]
	var overflow_plan := Planner.plan(huge, {
		"initial_housing_reserve_bps": 200, "max_monthly_outflow_bps": 10,
		"minimum_attractiveness_difference": 1, "migration_bps_per_attractiveness_point": 1}, 31, 31)
	check(not overflow_plan.success and overflow_plan.error == "overflow",
		"planner reports int64 overflow instead of wrapping population summaries")
	var orphaned_reader = create_orphaned_reader()
	check(orphaned_reader.get_current_date() == null
		and orphaned_reader.get_last_country_migration("T").is_empty(),
		"reader safely handles engine release")
	check(orphaned_reader.get_region_population("R0") == 1_000_000,
		"reader retains immutable world access after engine release")


func create_orphaned_reader() -> WorldStateReader:
	var engine := make_engine([1_000_000], {})
	return engine.get_reader()


func _initialize() -> void:
	test_reference_flow()
	test_capacity_partial_month_and_zero_population()
	test_missing_data_and_workforce()
	test_month_boundary_investment_and_planner_edges()
	test_zero_migration_diagnosis_reproduction()
	test_boundaries_and_daily_behavior()
	test_atomicity_tax_timing_and_long_run()
	print("Migration tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
