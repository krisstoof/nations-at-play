extends RefCounted

const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const RegionDefinition = preload("res://scripts/domain/geography/region_definition.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")


func prepare(catalog: WorldCatalog, renderer: Node, reader = null) -> Dictionary:
	var colors := {}
	var rendered_ids: Array[String] = renderer.get_region_ids()
	var population_countries := {}
	var population_scope_ids: Array[String] = []
	var country_feature_count := 0
	var country_feature_unknown_count := 0
	var rendered_available := 0
	for region_id in rendered_ids:
		var region: RegionDefinition = catalog.get_region(region_id)
		if region == null:
			return {"ok": false}
		var is_country_feature := region.admin_level == 0 and region.administrative_unit_type == "country"
		if is_country_feature:
			country_feature_count += 1
		var snapshot: PopulationSnapshot = catalog.get_population_snapshot(region_id)
		var simulated_value: Variant = reader.get_region_population(region_id) if reader != null else null
		var value: Variant = simulated_value if simulated_value != null \
			else (snapshot.total_population if snapshot != null else null)
		colors[region_id] = PopulationScale.color_for(value)
		if value != null and PopulationScale.classify(value) >= 0:
			rendered_available += 1
		if region.admin_level == 1 and not is_country_feature:
			population_countries[region.country_id] = true
			population_scope_ids.append(region_id)
		elif is_country_feature and value == null:
			country_feature_unknown_count += 1

	var ambiguous_country := population_countries.size() > 1
	var country_id := str(population_countries.keys()[0]) if population_countries.size() == 1 else ""
	var legend := country_summary(catalog, country_id, reader)
	legend.merge({
		"classes": PopulationScale.get_classes(),
		"missing_color": PopulationScale.NO_DATA_COLOR,
		"missing_label": PopulationScale.NO_DATA_LABEL,
		"is_aggregate_ambiguous": ambiguous_country,
		"country_feature_count": country_feature_count,
		"country_feature_unknown_count": country_feature_unknown_count,
		"unit": "osoby",
	}, true)
	if population_scope_ids.is_empty() or ambiguous_country:
		legend.expected_count = rendered_ids.size()
		legend.available_count = rendered_available
	legend.has_data = legend.has_data or rendered_available > 0
	return {"ok": true, "colors": colors, "legend": legend}


static func country_summary(catalog: WorldCatalog, country_id: String, reader = null) -> Dictionary:
	var country := catalog.get_country(country_id)
	var country_name := country.name if country != null else ""
	var expected_ids := catalog.get_region_ids_at_level(country_id, 1)
	var available := 0
	var total := 0
	var source_ids := {}
	var source_names := {}
	var reference_dates := {}
	var synthetic_flags := {}
	var changed := false
	var simulated_available := 0
	for region_id in expected_ids:
		var snapshot: PopulationSnapshot = catalog.get_population_snapshot(region_id)
		var simulated_value: Variant = reader.get_region_population(region_id) if reader != null else null
		if simulated_value != null:
			simulated_available += 1
		var value: Variant = simulated_value if simulated_value != null \
			else (snapshot.total_population if snapshot != null else null)
		if value == null:
			continue
		if PopulationScale.classify(value) < 0:
			continue
		available += 1
		total += value
		if simulated_value != null and snapshot == null:
			changed = true
			continue
		changed = changed or (simulated_value != null and value != snapshot.total_population)
		source_ids[snapshot.source_id] = true
		source_names[snapshot.source_name if not snapshot.source_name.is_empty() else snapshot.source_id] = true
		reference_dates[snapshot.reference_date] = true
		synthetic_flags[snapshot.is_synthetic] = true

	var complete := not expected_ids.is_empty() and available == expected_ids.size()
	if reader != null and simulated_available == expected_ids.size():
		var aggregate: Dictionary = reader.aggregate_population(country_id)
		complete = aggregate.complete
		if complete:
			total = aggregate.total_population
	elif simulated_available > 0:
		complete = false
	var homogeneous := source_ids.size() <= 1 and source_names.size() <= 1 \
		and reference_dates.size() <= 1 and synthetic_flags.size() <= 1
	var aggregate_is_valid := complete and (homogeneous or changed) and not country_id.is_empty() and not country_name.is_empty()
	return {
		"available_count": available,
		"expected_count": expected_ids.size(),
		"has_data": available > 0,
		"is_complete": aggregate_is_valid,
		"total_population": total if aggregate_is_valid else null,
		"country_id": country_id,
		"country_name": country_name,
		"reference_date": reference_dates.keys()[0] if aggregate_is_valid and not changed and reference_dates.size() == 1 else "",
		"source": "Stan symulacji" if changed else (source_names.keys()[0] if aggregate_is_valid and source_names.size() == 1 else ""),
		"is_synthetic": synthetic_flags.keys()[0] if homogeneous and synthetic_flags.size() == 1 else false,
		"is_heterogeneous": not homogeneous and available > 0,
	}
