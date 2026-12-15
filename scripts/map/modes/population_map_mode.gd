extends RefCounted

const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const RegionDefinition = preload("res://scripts/domain/geography/region_definition.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")


func prepare(catalog: WorldCatalog, renderer: Node) -> Dictionary:
	var colors := {}
	var expected_ids: Array[String] = []
	var fallback_ids: Array[String] = []
	var fallback_country := ""
	var fallback_is_single_country := true
	for region_id in renderer.get_region_ids():
		var region: RegionDefinition = catalog.get_region(region_id)
		if region == null:
			return {"ok": false}
		if region.country_id == "PL" and region.admin_level == 1:
			expected_ids.append(region_id)
		if region.admin_level == 1:
			fallback_ids.append(region_id)
			if fallback_country.is_empty():
				fallback_country = region.country_id
			elif fallback_country != region.country_id:
				fallback_is_single_country = false
		var snapshot: PopulationSnapshot = catalog.get_population_snapshot(region_id)
		var value: Variant = snapshot.total_population if snapshot != null else null
		colors[region_id] = PopulationScale.color_for(value)
	if expected_ids.is_empty():
		# Synthetic and future single-country scenes use their rendered ADM1 set.
		# Never aggregate arbitrary countries together as one national population.
		if fallback_is_single_country and not fallback_ids.is_empty():
			expected_ids = fallback_ids

	var available := 0
	var total := 0
	var source_ids := {}
	var source_names := {}
	var reference_dates := {}
	var synthetic_flags := {}
	for region_id in expected_ids:
		var snapshot: PopulationSnapshot = catalog.get_population_snapshot(region_id)
		if snapshot == null:
			continue
		if PopulationScale.classify(snapshot.total_population) < 0:
			continue
		available += 1
		total += snapshot.total_population
		source_ids[snapshot.source_id] = true
		source_names[snapshot.source_name if not snapshot.source_name.is_empty() else snapshot.source_id] = true
		reference_dates[snapshot.reference_date] = true
		synthetic_flags[snapshot.is_synthetic] = true

	var complete := not expected_ids.is_empty() and available == expected_ids.size()
	var homogeneous := source_ids.size() <= 1 and source_names.size() <= 1 \
		and reference_dates.size() <= 1 and synthetic_flags.size() <= 1
	var legend := {
		"classes": PopulationScale.get_classes(),
		"missing_color": PopulationScale.NO_DATA_COLOR,
		"missing_label": PopulationScale.NO_DATA_LABEL,
		"available_count": available,
		"expected_count": expected_ids.size(),
		"has_data": available > 0,
		"is_complete": complete and homogeneous,
		"total_population": total if complete and homogeneous else null,
		"reference_date": reference_dates.keys()[0] if homogeneous and reference_dates.size() == 1 else "",
		"source": source_names.keys()[0] if homogeneous and source_names.size() == 1 else "",
		"is_synthetic": synthetic_flags.keys()[0] if homogeneous and synthetic_flags.size() == 1 else false,
		"is_heterogeneous": not homogeneous,
		"unit": "osoby",
	}
	return {"ok": true, "colors": colors, "legend": legend}
