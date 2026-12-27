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
const MigrationConfig = preload("res://scripts/simulation/migration_config.gd")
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
		housing: Dictionary = {}, migration_config: Dictionary = {}) -> SimulationEngine:
	var engine := SimulationEngine.new()
	if migration_config.is_empty():
		migration_config = disabled_migration_config()
	var config := {"scenario_id": "migration-test", "country_id": "T", "start_date": start_date,
		"admin_level": 1, "infrastructure_index": 25, "infrastructure_overrides": infrastructure,
		"housing_capacity_overrides": housing, "expected_region_count": populations.size(),
		"migration": migration_config.duplicate(true)}
	var error: Error = engine.initialize(make_catalog(populations), config)
	check(error == OK, "engine initializes")
	return engine


func disabled_migration_config() -> Dictionary:
	var values := MigrationConfig.defaults()
	values["spontaneous_min_bps"] = 0
	values["spontaneous_max_bps"] = 0
	return values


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
	check(reader.get_region_attractiveness("R1") == 15
		and reader.get_region_housing("R1").housing_capacity_people == 510_000,
		"attractiveness and initial housing capacity are exposed")
	var initial_panel: RegionInfoViewModel = RegionInfoViewModel.new(engine._catalog, "R0", reader)
	check(initial_panel.migration_text.contains("Brak zakończonego miesiąca"),
		"panel explains when no month has closed yet")
	var result := close_month(engine)
	check(result.success and result.month_closed, "month end step succeeds")
	check(reader.get_region_population("R0") == 999_700, "reference source loses 300 residents")
	check(reader.get_region_population("R1") == 500_300, "reference destination gains 300 residents")
	check(reader.aggregate_population("T").subtotal == 1_500_000, "internal migration conserves population")
	check(result.migration_summary.country.total_internal_migrants == 300, "country summary counts unique migrants")
	check(result.migration_summary.regions.R0.net_migration == -300
		and result.migration_summary.regions.R1.net_migration == 300, "regional net migration is reported")
	for id in engine.get_active_region_ids():
		var row: Dictionary = reader.get_last_region_migration(id)
		check(row.closing_population - row.opening_population == row.net_migration,
			"regional opening to closing population delta is the net migration")
	check(changed == ["R0", "R1"], "migration emits unique sorted changed region IDs")
	var updated_panel: RegionInfoViewModel = RegionInfoViewModel.new(engine._catalog, "R0", reader)
	check(updated_panel.migration_text.contains("Odpływ: -300")
		and updated_panel.migration_text.contains("Saldo: -300")
		and updated_panel.migration_text.contains("Ekonomiczna")
		and updated_panel.migration_text.contains("Spontaniczna"),
		"panel presents signed monthly totals and both modelled migration components")
	var exposed: Dictionary = reader.get_last_country_migration("T")
	exposed.total_internal_migrants = -1
	check(reader.get_last_country_migration("T").total_internal_migrants == 300, "reader returns safe copies")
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
	check(partial.get_reader().get_region_population("R0") == 999_900, "first partial month prorates outflow")
	var zero_receiver := make_engine([0, 1_000_000], {"R0": 35, "R1": 30}, "2025-01-01",
		{"R0": 1_000})
	close_month(zero_receiver)
	check(zero_receiver.get_reader().get_region_population("R0") == 200
		and zero_receiver.get_reader().get_region_population("R1") == 999_800, "known zero population may receive migrants")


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
	check(migrated_source.reserved_workforce == 100_000 and migrated_source.total_population == 999_700,
		"reserved source workforce is preserved")
	check(migrated_source.workforce_capacity + migrated_target.workforce_capacity == 675_000,
		"known workforce capacity moves without being created or destroyed")
	check(migrated_source.workforce_capacity == 449_884 and migrated_target.workforce_capacity == 225_116,
		"300 migrants transfer 116 workforce capacity with proportional floor rounding")
	var migration_summary: Dictionary = workforce.get_last_month_summary().migration
	check(migration_summary.regions.R0.workforce_capacity_delta == -116
		and migration_summary.regions.R1.workforce_capacity_delta == 116,
		"regional migration rows report workforce capacity deltas")
	check(migration_summary.flows == migration_summary.country.flows
		and migration_summary.flows[0].workforce_capacity == 116,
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
	check(month_result.migration_summary.country.total_internal_migrants == 200,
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
	var competition := Planner.plan(shared_destination, disabled_migration_config(), 31, 31)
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
	var asymmetric_plan := Planner.plan(asymmetric_demand, disabled_migration_config(), 31, 31)
	check(asymmetric_plan.success and asymmetric_plan.flows.size() == 2
		and asymmetric_plan.flows[0].source_id == "A" and asymmetric_plan.flows[0].people == 50
		and asymmetric_plan.flows[1].source_id == "B" and asymmetric_plan.flows[1].people == 10,
		"destination capacity competition uses full demand before proportional allocation")
	shared_destination.reverse()
	var reordered := Planner.plan(shared_destination, disabled_migration_config(), 31, 31)
	check(reordered.success and reordered.flows == competition.flows,
		"plan is independent of snapshot insertion order")
	var no_better_destination: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_000_000, "infrastructure_index": 30,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "B", "country_id": "T", "population_known": true, "population": 500_000,
			"housing_capacity_people": 510_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0}]
	var lower_target := Planner.plan(no_better_destination, disabled_migration_config(), 31, 31)
	check(lower_target.success and lower_target.flows.is_empty(),
		"region with no more attractive destination has no outflow")
	var other_country: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "B", "country_id": "X", "population_known": true, "population": 500_000,
			"housing_capacity_people": 510_000, "infrastructure_index": 30,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0}]
	var cross_border := Planner.plan(other_country, disabled_migration_config(), 31, 31)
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
	var many_target_plan := Planner.plan(many_targets, disabled_migration_config(), 31, 31)
	check(many_target_plan.success and many_target_plan.flows.size() == 2
		and many_target_plan.country.total_internal_migrants == 1_000,
		"one source can allocate migrants across multiple eligible destinations")


func test_spontaneous_migration() -> void:
	var populations: Array = []
	for _index in 16:
		populations.append(1_000_000)
	var spontaneous_config := MigrationConfig.defaults()
	check(spontaneous_config.get("spontaneous_min_bps") == 1
		and spontaneous_config.get("spontaneous_max_bps") == 2,
		"default spontaneous migration uses a model rate of one to two basis points")
	var legacy_config := {"initial_housing_reserve_bps": 200,
		"max_monthly_outflow_bps": 10, "minimum_attractiveness_difference": 1,
		"migration_bps_per_attractiveness_point": 1}
	var normalized_legacy_config: Dictionary = MigrationConfig.normalize(legacy_config)
	check(normalized_legacy_config.get("config_version") == MigrationConfig.CONFIG_VERSION
		and normalized_legacy_config.get("spontaneous_min_bps") == 1
		and normalized_legacy_config.get("spontaneous_max_bps") == 2,
		"legacy migration settings normalize to versioned spontaneous defaults")
	var invalid_range_config := spontaneous_config.duplicate(true)
	invalid_range_config["spontaneous_min_bps"] = 3
	check(MigrationConfig.normalize(invalid_range_config).is_empty(),
		"spontaneous configuration rejects an inverted rate range")
	var engine := make_engine(populations, {}, "2026-01-01", {}, spontaneous_config)
	var monthly_totals: Array[int] = []
	var all_regions_have_variation := false
	for _month in 12:
		var result := close_month(engine)
		check(result.success and result.month_closed, "spontaneous month closes successfully")
		if not result.success:
			break
		var migration: Dictionary = result.migration_summary
		var country: Dictionary = migration.country
		check(migration.get("schema_version") == Planner.REPORT_SCHEMA_VERSION,
			"closed report records the current migration schema version")
		var spontaneous_total: int = 0
		var economic_total: int = 0
		var net_total: int = 0
		var positive_region := false
		var negative_region := false
		for id in migration.regions:
			var row: Dictionary = migration.regions[id]
			spontaneous_total += row.spontaneous_incoming_people
			economic_total += row.economic_incoming_people
			net_total += row.net_migration
			positive_region = positive_region or row.net_migration > 0
			negative_region = negative_region or row.net_migration < 0
		check(spontaneous_total > 0 and economic_total == 0,
			"equal-attractiveness regions receive only spontaneous flows")
		check(country.total_internal_migrants == spontaneous_total
			and country.net_migration == 0 and net_total == 0,
			"spontaneous flows conserve national population exactly")
		all_regions_have_variation = all_regions_have_variation or (positive_region and negative_region)
		monthly_totals.append(country.total_internal_migrants)
		var pair_keys := {}
		var spontaneous_flow_counts := {}
		for flow in migration.flows:
			var pair := "%s>%s" % [flow.source_id, flow.target_id]
			check(not pair_keys.has(pair), "a source and destination pair appears once")
			pair_keys[pair] = true
			check(flow.people == flow.economic_people + flow.spontaneous_people,
				"reported pair total equals its component flows")
			if flow.spontaneous_people > 0:
				spontaneous_flow_counts[flow.source_id] = spontaneous_flow_counts.get(flow.source_id, 0) + 1
		var bounded_target_count := true
		for source_id in spontaneous_flow_counts:
			bounded_target_count = bounded_target_count and spontaneous_flow_counts[source_id] <= \
				Planner.SPONTANEOUS_TARGET_SAMPLE_SIZE
		check(bounded_target_count, "spontaneous source fan-out stays within the stable target sample")
	var different_month_totals := false
	for total in monthly_totals:
		different_month_totals = different_month_totals or total != monthly_totals[0]
	check(monthly_totals.size() == 12 and different_month_totals,
		"stable period-based variation changes monthly spontaneous totals")
	check(all_regions_have_variation, "equal-attractiveness regions develop net population fluctuations")
	var snapshots: Array[Dictionary] = []
	for index in 16:
		snapshots.append({"region_id": "R%02d" % index, "country_id": "T",
			"population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0})
	var ordered_plan := Planner.plan(snapshots, spontaneous_config, 28, 28, "scenario-165", "2026-02")
	var reversed_snapshots := snapshots.duplicate(true)
	reversed_snapshots.reverse()
	var reversed_plan := Planner.plan(reversed_snapshots, spontaneous_config, 28, 28,
		"scenario-165", "2026-02")
	var repeated_plan := Planner.plan(snapshots, spontaneous_config, 28, 28, "scenario-165", "2026-02")
	check(ordered_plan.success and reversed_plan.success and repeated_plan.success
		and ordered_plan.flows == reversed_plan.flows and ordered_plan.flows == repeated_plan.flows,
		"stable identifiers and YYYY-MM produce repeatable flows independent of region order")

	var economic_limit_config := spontaneous_config.duplicate(true)
	economic_limit_config["spontaneous_min_bps"] = 10
	economic_limit_config["spontaneous_max_bps"] = 10
	var economic_priority_snapshots: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "B", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 30,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0}]
	var priority_plan := Planner.plan(economic_priority_snapshots, economic_limit_config,
		31, 31, "scenario-165", "2026-01")
	var priority_source: Dictionary = priority_plan.regions.A
	check(priority_plan.success and priority_source.economic_outgoing_people == 300
		and priority_source.spontaneous_outgoing_people == 700
		and priority_source.outgoing_people == 1_000,
		"economic allocation is preserved before spontaneous flow uses remaining monthly capacity")

	var partial_config := spontaneous_config.duplicate(true)
	partial_config["spontaneous_min_bps"] = 2
	partial_config["spontaneous_max_bps"] = 2
	var partial_snapshots: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "B", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0}]
	var partial_plan := Planner.plan(partial_snapshots, partial_config, 15, 30, "scenario-165", "2026-02")
	check(partial_plan.success and partial_plan.regions.A.outgoing_people == 100
		and partial_plan.regions.B.outgoing_people == 100,
		"spontaneous outflow follows the elapsed-day proportion for partial periods")

	var no_reuse_config := spontaneous_config.duplicate(true)
	no_reuse_config["spontaneous_min_bps"] = 2
	no_reuse_config["spontaneous_max_bps"] = 2
	no_reuse_config["minimum_attractiveness_difference"] = 10
	var no_reuse_snapshots: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 30,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "X", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_000_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "Y", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_001_000, "infrastructure_index": 45,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0}]
	var no_reuse_plan := Planner.plan(no_reuse_snapshots, no_reuse_config, 31, 31,
		"scenario-165", "2026-01")
	var x_to_y: Dictionary = {}
	for flow in no_reuse_plan.get("flows", []):
		if flow.source_id == "X" and flow.target_id == "Y":
			x_to_y = flow
	check(no_reuse_plan.success and x_to_y.get("economic_people", 0) == 1_000
		and no_reuse_plan.regions.A.spontaneous_outgoing_people == 0
		and no_reuse_plan.regions.X.spontaneous_incoming_people == 0
		and no_reuse_plan.regions.Y.spontaneous_incoming_people == 0,
		"spontaneous planning does not recycle opening capacity filled by arrivals or freed by outflows")

	var reserved_snapshots: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": true, "workforce_capacity": 1_000_000, "reserved_workforce": 999_950},
		{"region_id": "B", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": true, "workforce_capacity": 1_000_000, "reserved_workforce": 0}]
	var reserved_plan := Planner.plan(reserved_snapshots, spontaneous_config, 31, 31,
		"scenario-165", "2026-01")
	check(reserved_plan.success and reserved_plan.regions.A.outgoing_people <= 50,
		"spontaneous outflow respects the source workforce reserve")
	var incompatible_snapshots: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": true, "workforce_capacity": 500_000, "reserved_workforce": 0},
		{"region_id": "B", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0}]
	var incompatible_plan := Planner.plan(incompatible_snapshots, spontaneous_config, 31, 31,
		"scenario-165", "2026-01")
	check(incompatible_plan.success and incompatible_plan.flows.is_empty(),
		"spontaneous flows require compatible workforce data on both regions")

	var known_and_unknown: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "U", "country_id": "T", "population_known": false,
			"housing_capacity_people": null, "infrastructure_index": 25,
			"employment_bonus_bps": 200,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "Z", "country_id": "T", "population_known": true, "population": 0,
			"housing_capacity_people": 10_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0}]
	var known_data_plan := Planner.plan(known_and_unknown, spontaneous_config, 31, 31,
		"scenario-165", "2026-01")
	check(known_data_plan.success and known_data_plan.flows.size() == 1
		and known_data_plan.flows[0].source_id == "A" and known_data_plan.flows[0].target_id == "Z"
		and known_data_plan.regions.U.attractiveness_score == 22,
		"zero population may receive a feasible flow while unknown population stays excluded and reports its complete attractiveness")

	var old_config := disabled_migration_config()
	var economic_snapshots: Array[Dictionary] = [
		{"region_id": "A", "country_id": "T", "population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000, "infrastructure_index": 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0},
		{"region_id": "B", "country_id": "T", "population_known": true, "population": 500_000,
			"housing_capacity_people": 510_000, "infrastructure_index": 30,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0}]
	var disabled_plan := Planner.plan(economic_snapshots, old_config, 31, 31, "scenario-165", "2026-01")
	check(disabled_plan.success and disabled_plan.flows.size() == 1
		and disabled_plan.flows[0].people == 300
		and disabled_plan.flows[0].economic_people == 300
		and disabled_plan.flows[0].spontaneous_people == 0,
		"zero spontaneous rates preserve the existing economic migration amount")
	var full_snapshots := economic_snapshots.duplicate(true)
	for snapshot in full_snapshots:
		snapshot["housing_capacity_people"] = snapshot.population
	var no_capacity := Planner.plan(full_snapshots, spontaneous_config, 31, 31, "scenario-165", "2026-01")
	check(no_capacity.success and no_capacity.flows.is_empty(),
		"spontaneous migration sends no residents when every destination is full")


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
	check(low_region.attractiveness_score == 12
		and low_region.housing_capacity_people == 1_020_000
		and low_region.opening_available_housing_people == 20_000
		and low_region.available_housing_people == 20_000
		and low_region.incoming_people == 0 and low_region.outgoing_people == 0
		and low_region.net_migration == 0
		and low_region.eligible_destination_count == 0,
		"a lower-attraction region has capacity but no eligible higher destination")
	check(top_region.attractiveness_score == 22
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
		and february_migration.regions.R2.attractiveness_score == 12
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
		and february_explanation.current_note.contains("Obecnie trwa projekt")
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
		and completed_region.attractiveness_score == 13
		and completed_region.housing_capacity_people == 1_020_000
		and completed_region.opening_available_housing_people == 20_000
		and completed_region.available_housing_people == 18_700
		and completed_region.incoming_people == 1_300
		and completed_region.outgoing_people == 0 and completed_region.net_migration == 1_300
		and march_migration.country.total_internal_migrants == 1_300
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
	for key in ["config_version", "spontaneous_min_bps", "spontaneous_max_bps"]:
		legacy_state.migration_config.erase(key)
	var legacy_migration: Dictionary = legacy_state.last_month_summary.migration
	legacy_migration.erase("schema_version")
	for key in ["economic_incoming_people", "economic_outgoing_people", "economic_net_migration",
			"spontaneous_incoming_people", "spontaneous_outgoing_people", "spontaneous_net_migration",
			"spontaneous_min_bps", "spontaneous_max_bps"]:
		legacy_migration.country.erase(key)
	for flow in legacy_migration.flows:
		flow.erase("economic_people")
		flow.erase("spontaneous_people")
	var legacy_regions: Dictionary = legacy_migration.regions
	for region_id in legacy_regions:
		for key in ["opening_available_housing_people", "eligible_destination_count",
				"potential_outflow_before_reserve_people", "potential_outflow_people",
				"eligible_incoming_source_count", "potential_incoming_source_count",
				"economic_incoming_people", "economic_outgoing_people", "economic_net_migration",
				"spontaneous_incoming_people", "spontaneous_outgoing_people", "spontaneous_net_migration",
				"spontaneous_rate_bps", "spontaneous_potential_outflow_people",
				"spontaneous_remaining_outflow_capacity_people", "spontaneous_eligible_destination_count",
				"spontaneous_compatible_destination_count",
				"spontaneous_available_destination_capacity_people",
				"spontaneous_eligible_incoming_source_count",
				"spontaneous_potential_incoming_source_count",
				"spontaneous_sampled_incoming_source_count"]:
			legacy_regions[region_id].erase(key)
	var legacy_engine := make_engine(populations, infrastructure, "2026-01-01", housing)
	check(legacy_engine.restore_save_state(legacy_state) == OK,
		"older migration summaries remain compatible when diagnostic fields are absent")
	var restored_legacy_migration: Dictionary = legacy_engine.get_reader().get_last_month_summary().migration
	check(legacy_engine._migration_config.spontaneous_min_bps == 1
		and legacy_engine._migration_config.spontaneous_max_bps == 2
		and restored_legacy_migration.get("schema_version") == null
		and restored_legacy_migration.regions == legacy_migration.regions,
		"legacy migration configuration gains defaults for the next close without rewriting history")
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


func test_zero_migration_component_diagnostics() -> void:
	var no_economic_targets := make_engine([1_000_000, 1_000_000], {"R0": 25, "R1": 25},
		"2026-03-01", {}, disabled_migration_config())
	var no_targets_close := close_month(no_economic_targets)
	var no_targets_explanation := Planner.explain_region(no_targets_close.month_summary, "R0")
	check(no_targets_explanation.message.contains("brak kwalifikującego się atrakcyjniejszego celu")
		and not no_targets_explanation.message.contains("limit ekonomiczny i proporcja dni dały 0"),
		"missing economic destinations are diagnosed before the zero outflow limit")

	var no_source_capacity_config := MigrationConfig.defaults()
	no_source_capacity_config["max_monthly_outflow_bps"] = 0
	var no_source_capacity := make_engine([1_000_000, 1_000_000], {"R0": 25, "R1": 25},
		"2026-03-01", {"R0": 1_000_000, "R1": 1_020_000}, no_source_capacity_config)
	var no_source_capacity_close := close_month(no_source_capacity)
	var capacity_explanation := Planner.explain_region(no_source_capacity_close.month_summary, "R0")
	check(capacity_explanation.message.contains("zdolność odpływu źródła")
		and capacity_explanation.message.contains("cel nie miał wolnych miejsc"),
		"source outflow capacity and this region's capacity as a destination are diagnosed separately")

	var full_regions_config := MigrationConfig.defaults()
	full_regions_config["max_monthly_outflow_bps"] = 1_000
	var full_regions := make_engine([1_000_000, 1_000_000], {"R0": 25, "R1": 30},
		"2026-03-01", {"R0": 1_000_000, "R1": 1_000_000}, full_regions_config)
	var full_regions_close := close_month(full_regions)
	var full_regions_explanation := Planner.explain_region(full_regions_close.month_summary, "R0")
	check(full_regions_explanation.message.contains("zgodne regiony docelowe nie miały miejsc")
		and not full_regions_explanation.message.contains("zdolność odpływu źródła wyniosła 0")
		and not full_regions_explanation.message.contains("stawka i proporcja dni dały 0 osób"),
		"full regions are diagnosed before the positive monthly outflow limit")

	var sample_snapshots: Array[Dictionary] = [{"region_id": "SOURCE", "country_id": "T",
		"population_known": true, "population": 1_000_000, "housing_capacity_people": 1_000_000,
		"infrastructure_index": 25, "workforce_known": false,
		"workforce_capacity": 0, "reserved_workforce": 0}]
	for index in 9:
		sample_snapshots.append({"region_id": "TARGET-%02d" % index, "country_id": "T",
			"population_known": true, "population": 0, "housing_capacity_people": 10_000,
			"infrastructure_index": 25, "workforce_known": false,
			"workforce_capacity": 0, "reserved_workforce": 0})
	var sample_plan := Planner.plan(sample_snapshots, MigrationConfig.defaults(),
		31, 31, "sample-diagnostic-test", "2026-03")
	var unselected_target_id := ""
	for target_index in 9:
		var target_id := "TARGET-%02d" % target_index
		var target_row: Dictionary = sample_plan.regions[target_id]
		if target_row.get("spontaneous_sampled_incoming_source_count", -1) == 0:
			unselected_target_id = target_id
			break
	var sample_summary := {"period_start_date": "2026-03-01", "end_date": "2026-03-31",
		"migration": {"schema_version": sample_plan.schema_version,
			"country": sample_plan.country, "regions": sample_plan.regions, "flows": sample_plan.flows}}
	var unselected_explanation := Planner.explain_region(sample_summary, unselected_target_id) \
		if not unselected_target_id.is_empty() else {"message": ""}
	check(not unselected_target_id.is_empty()
		and unselected_explanation.message.contains("żadne źródło nie wybrało tego celu do próbki 8 regionów")
		and not unselected_explanation.message.contains("konkurencja o pojemność"),
		"a destination outside every eight-region sample is not blamed on capacity competition")
	var selected_target_id := ""
	for target_index in 9:
		var target_id := "TARGET-%02d" % target_index
		if sample_plan.regions[target_id].get("spontaneous_sampled_incoming_source_count", 0) > 0:
			selected_target_id = target_id
			break
	if not selected_target_id.is_empty():
		var selected_without_flow := sample_summary.duplicate(true)
		var selected_row: Dictionary = selected_without_flow.migration.regions[selected_target_id]
		selected_row.incoming_people = 0
		selected_row.outgoing_people = 0
		selected_row.net_migration = 0
		selected_row.economic_incoming_people = 0
		selected_row.economic_outgoing_people = 0
		selected_row.economic_net_migration = 0
		selected_row.spontaneous_incoming_people = 0
		selected_row.spontaneous_outgoing_people = 0
		selected_row.spontaneous_net_migration = 0
		var selected_explanation := Planner.explain_region(selected_without_flow, selected_target_id)
		check(selected_explanation.message.contains("brak danych o przyczynie")
			and not selected_explanation.message.contains("konkurencja o pojemność"),
			"a sampled target with no recorded inflow is reported as an unknown cause")
	if not unselected_target_id.is_empty():
		var missing_sample_data := sample_summary.duplicate(true)
		missing_sample_data.migration.regions[unselected_target_id].erase(
			"spontaneous_sampled_incoming_source_count")
		var unknown_sample_explanation := Planner.explain_region(missing_sample_data, unselected_target_id)
		check(unknown_sample_explanation.message.contains("brak danych o próbce 8 celów")
			and not unknown_sample_explanation.message.contains("konkurencja o pojemność"),
			"reports without sample diagnostics state that the no-inflow cause is unknown")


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
	var overflow_plan := Planner.plan(huge, disabled_migration_config(), 31, 31)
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
	test_spontaneous_migration()
	test_zero_migration_diagnosis_reproduction()
	test_zero_migration_component_diagnostics()
	test_boundaries_and_daily_behavior()
	test_atomicity_tax_timing_and_long_run()
	print("Migration tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
