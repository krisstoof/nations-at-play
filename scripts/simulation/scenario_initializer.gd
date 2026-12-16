extends RefCounted

const WorldState = preload("res://scripts/domain/world/world_state.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const PopulationState = preload("res://scripts/domain/population/population_state.gd")
const TerritorialControl = preload("res://scripts/domain/politics/territorial_control.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")


static func create(catalog, config: Dictionary) -> Dictionary:
	if not catalog is WorldCatalog:
		return {"error": ERR_INVALID_PARAMETER}
	var scenario_id: Variant = config.get("scenario_id")
	var country_id: Variant = config.get("country_id")
	var start_date: Variant = config.get("start_date")
	var level: Variant = config.get("admin_level")
	var infrastructure: Variant = config.get("infrastructure_index")
	var expected: Variant = config.get("expected_region_count", 0)
	if not scenario_id is String or scenario_id.strip_edges().is_empty() \
			or not country_id is String or not start_date is String \
			or not level is int or not infrastructure is int or not expected is int:
		return {"error": ERR_INVALID_PARAMETER}
	if catalog.get_country(country_id) == null or not DomainDate.is_valid(start_date) \
			or level < 1 or infrastructure < 0 or infrastructure > 100 or expected < 0:
		return {"error": ERR_INVALID_PARAMETER}
	var ids: Array[String] = catalog.get_region_ids_at_level(country_id, level)
	if ids.is_empty() or (expected > 0 and ids.size() != expected):
		return {"error": ERR_INVALID_DATA}
	var states: Array[RegionState] = []
	for id in ids:
		var snapshot = catalog.get_population_snapshot(id)
		var population = PopulationState.new(snapshot.total_population) if snapshot != null else null
		states.append(RegionState.new(id, TerritorialControl.new(country_id, country_id), infrastructure, population))
	var world := WorldState.new()
	var error := world.initialize(catalog, ids, states)
	if error != OK:
		return {"error": error}
	return {"error": OK, "world": world}
