extends RefCounted

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const TerritorialControl = preload("res://scripts/domain/politics/territorial_control.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")

const COUNTRY_ID := "T"
const ZERO_REGION := "TEST-00"
const INVESTMENT_REGION := "TEST-01"
const UNKNOWN_REGION := "TEST-02"
const CHILD_REGION := "TEST-ADM2-01"


static func make_catalog(reverse_registration := false) -> RefCounted:
	var catalog = Catalog.new()
	catalog.add_country(Country.new(COUNTRY_ID, "Synthetic test country", "T"))
	var ids: Array[String] = [ZERO_REGION, INVESTMENT_REGION, UNKNOWN_REGION]
	if reverse_registration:
		ids.reverse()
	for id in ids:
		var geometry := Geometry.new("m2-fixture", id, "EPSG:2180", "2025-01-01")
		var region_id: String = id
		var region := Region.new(region_id, region_id, COUNTRY_ID, COUNTRY_ID, 1, id, geometry)
		if catalog.add_region(region) != OK:
			return null
	var child_geometry := Geometry.new("m2-fixture", "child", "EPSG:2180", "2025-01-01")
	if catalog.add_region(Region.new(CHILD_REGION, "Synthetic ADM2", COUNTRY_ID,
		INVESTMENT_REGION, 2, "01", child_geometry, "land_county")) != OK:
		return null
	var snapshots := [
		Snapshot.new(ZERO_REGION, 0, "fixture", "2024-12-31", true),
		Snapshot.new(INVESTMENT_REGION, 100_000, "fixture", "2024-12-31", true),
	]
	if reverse_registration:
		snapshots.reverse()
	if catalog.add_population_snapshots(snapshots) != OK:
		return null
	return catalog


static func make_engine(reverse_registration := false, start_date := "2025-01-01") -> SimulationEngine:
	var catalog = make_catalog(reverse_registration)
	if catalog == null:
		return null
	var engine = SimulationEngine.new()
	var result: Error = engine.initialize(catalog, {
		"scenario_id": "m2-deterministic-fixture",
		"country_id": COUNTRY_ID,
		"start_date": start_date,
		"admin_level": 1,
		"infrastructure_index": 25,
		"expected_region_count": 3,
		"housing_capacity_overrides": {ZERO_REGION: 20_000},
	})
	if result != OK:
		return null
	var infrastructure := {ZERO_REGION: 35, INVESTMENT_REGION: 25, UNKNOWN_REGION: 45}
	for id in infrastructure:
		var old_state = engine._world.get_region_state(id)
		var replacement = RegionState.new(id, old_state.territorial_control,
			infrastructure[id], old_state.population, old_state.active_order_ids)
		if engine._world.replace_region_state(replacement) != OK:
			return null
	return engine
