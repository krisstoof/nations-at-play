extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const MigrationConfig = preload("res://scripts/simulation/migration_config.gd")
const Planner = preload("res://scripts/simulation/migration_planner.gd")


func make_engine(count: int, migration_enabled: bool, constrained: bool = false,
		spontaneous_enabled: bool = true) -> SimulationEngine:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("T", "Benchmark", "T"))
	var infrastructure := {}
	var housing := {}
	for index in count:
		var id := "R%04d" % index
		catalog.add_region(Region.new(id, id, "T", "T", 1, id,
			Geometry.new("benchmark", id, "EPSG:2180", "2025-01-01")))
		catalog.add_population_snapshot(Snapshot.new(id, 1_000_000, "benchmark", "2024-12-31", true))
		infrastructure[id] = 30 if migration_enabled and index > 0 else 25
		if constrained and index > 0:
			housing[id] = 1_000_001 if index == 1 else 1_000_000
	var migration_config := MigrationConfig.defaults()
	if not spontaneous_enabled:
		migration_config["spontaneous_min_bps"] = 0
		migration_config["spontaneous_max_bps"] = 0
	var engine := SimulationEngine.new()
	var error: Error = engine.initialize(catalog, {"scenario_id": "migration-benchmark",
		"country_id": "T", "start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "infrastructure_overrides": infrastructure,
		"housing_capacity_overrides": housing, "expected_region_count": count,
		"migration": migration_config})
	if error != OK:
		push_error("benchmark initialization failed: %d" % error)
	return engine


func close_month(engine: SimulationEngine) -> Dictionary:
	var result: Dictionary = {}
	var start := Time.get_ticks_usec()
	for day in 31:
		result = engine.step()
		if not result.success:
			push_error("benchmark step failed: %s" % result.get("reason", result.error))
			break
	var elapsed := Time.get_ticks_usec() - start
	return {"result": result, "elapsed_us": elapsed}


func planner_snapshots(count: int) -> Array[Dictionary]:
	var snapshots: Array[Dictionary] = []
	for index in count:
		snapshots.append({"region_id": "R%04d" % index, "country_id": "T",
			"population_known": true, "population": 1_000_000,
			"housing_capacity_people": 1_020_000,
			"infrastructure_index": 30 if index > 0 else 25,
			"workforce_known": false, "workforce_capacity": 0, "reserved_workforce": 0})
	return snapshots


func _initialize() -> void:
	for count in [16, 380, 1000]:
		var daily := make_engine(count, false, false, false)
		var day_start := Time.get_ticks_usec()
		daily.step()
		var day_us := Time.get_ticks_usec() - day_start
		var quiet := close_month(make_engine(count, false, false, false))
		var economic_only := close_month(make_engine(count, true, false, false))
		var migration := close_month(make_engine(count, true))
		var constrained := close_month(make_engine(count, true, true))
		var planner_start := Time.get_ticks_usec()
		var plan: Dictionary = Planner.plan(planner_snapshots(count), MigrationConfig.defaults(), 31, 31)
		var planner_us := Time.get_ticks_usec() - planner_start
		print("BENCH migration regions=%d ordinary_day_us=%d quiet_month_us=%d economic_only_month_us=%d migration_month_us=%d constrained_month_us=%d planner_us=%d economic_only_migrants=%d migrants=%d constrained_migrants=%d planner_ok=%s" % [
			count, day_us, quiet.elapsed_us, economic_only.elapsed_us, migration.elapsed_us, constrained.elapsed_us,
			planner_us, economic_only.result.get("migration_summary", {}).get("country", {}).get("total_internal_migrants", 0),
			migration.result.get("migration_summary", {}).get("country", {}).get("total_internal_migrants", 0),
			constrained.result.get("migration_summary", {}).get("country", {}).get("total_internal_migrants", 0), plan.success])
	quit()
