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
	var infrastructure_overrides: Variant = config.get("infrastructure_overrides", {})
	var configured_active_ids: Variant = config.get("active_region_ids", null)
	var configured_controllers: Variant = config.get("initial_controller_by_region", {})
	var expected: Variant = config.get("expected_region_count", 0)
	if not scenario_id is String or scenario_id.strip_edges().is_empty() \
			or not country_id is String or not start_date is String \
			or not level is int or not infrastructure is int or not infrastructure_overrides is Dictionary \
			or (configured_active_ids != null and not configured_active_ids is Array) \
			or not configured_controllers is Dictionary or not expected is int:
		return {"error": ERR_INVALID_PARAMETER}
	if catalog.get_country(country_id) == null or not DomainDate.is_valid(start_date) \
			or level < 1 or infrastructure < 0 or infrastructure > 100 or expected < 0:
		return {"error": ERR_INVALID_PARAMETER}
	var ids: Array[String] = catalog.get_region_ids_at_level(country_id, level)
	if configured_active_ids is Array:
		if configured_active_ids.is_empty():
			return {"error": ERR_INVALID_PARAMETER}
		ids.clear()
		var seen_ids := {}
		for region_id_value in configured_active_ids:
			if not region_id_value is String or seen_ids.has(region_id_value):
				return {"error": ERR_INVALID_PARAMETER}
			var definition = catalog.get_region(region_id_value)
			if definition == null or definition.admin_level != level:
				return {"error": ERR_INVALID_PARAMETER}
			seen_ids[region_id_value] = true
			ids.append(region_id_value)
		ids.sort()
	if ids.is_empty() or (expected > 0 and ids.size() != expected):
		return {"error": ERR_INVALID_DATA}
	for region_id in configured_controllers:
		if not region_id is String or not ids.has(region_id) \
				or not configured_controllers[region_id] is String \
				or catalog.get_country(configured_controllers[region_id]) == null:
			return {"error": ERR_INVALID_PARAMETER}
	for override_id in infrastructure_overrides:
		if not override_id is String or not ids.has(override_id) \
				or not infrastructure_overrides[override_id] is int \
				or infrastructure_overrides[override_id] < 0 or infrastructure_overrides[override_id] > 100:
			return {"error": ERR_INVALID_PARAMETER}
	var states: Array[RegionState] = []
	for id in ids:
		var definition = catalog.get_region(id)
		var snapshot = catalog.get_population_snapshot(id)
		var population = PopulationState.new(snapshot.total_population) if snapshot != null else null
		var region_infrastructure: int = infrastructure_overrides.get(id, infrastructure)
		var controller_country_id: String = str(configured_controllers.get(id, definition.country_id))
		states.append(RegionState.new(id,
			TerritorialControl.new(definition.country_id, controller_country_id),
			region_infrastructure, population))
	var world := WorldState.new()
	var error := world.initialize(catalog, ids, states)
	if error != OK:
		return {"error": error}
	return {"error": OK, "world": world}
