extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const PopulationState = preload("res://scripts/domain/population/population_state.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Planner = preload("res://scripts/simulation/migration_planner.gd")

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
	var result := close_month(engine)
	var reader = engine.get_reader()
	check(result.success and result.month_closed, "month end step succeeds")
	check(reader.get_region_population("R0") == 999_500, "reference source loses 500 residents")
	check(reader.get_region_population("R1") == 500_500, "reference destination gains 500 residents")
	check(reader.aggregate_population("T").subtotal == 1_500_000, "internal migration conserves population")
	check(result.migration_summary.country.total_internal_migrants == 500, "country summary counts unique migrants")
	check(result.migration_summary.regions.R0.net_migration == -500
		and result.migration_summary.regions.R1.net_migration == 500, "regional net migration is reported")
	var exposed: Dictionary = reader.get_last_country_migration("T")
	exposed.total_internal_migrants = -1
	check(reader.get_last_country_migration("T").total_internal_migrants == 500, "reader returns safe copies")


func test_capacity_partial_month_and_zero_population() -> void:
	var constrained := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30}, "2025-01-01",
		{"R1": 500_100})
	close_month(constrained)
	check(constrained.get_reader().get_region_population("R0") == 999_900
		and constrained.get_reader().get_region_population("R1") == 500_100, "housing caps shared arrivals")
	var partial := make_engine([1_000_000, 500_000], {"R0": 25, "R1": 30}, "2025-01-15")
	var result := close_month(partial)
	check(result.success and result.month_summary.days == 17, "first partial month records elapsed days")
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


func _initialize() -> void:
	test_reference_flow()
	test_capacity_partial_month_and_zero_population()
	test_missing_data_and_workforce()
	test_month_boundary_investment_and_planner_edges()
	print("Migration tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
