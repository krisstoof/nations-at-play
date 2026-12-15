extends RefCounted

const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const RegionDefinition = preload("res://scripts/domain/geography/region_definition.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")


func prepare(catalog: WorldCatalog, renderer: Node) -> Dictionary:
	var colors := {}
	var rendered_ids: Array[String] = renderer.get_region_ids()
	var rendered_countries := {}
	var rendered_levels := {}
	var rendered_available := 0
	for region_id in rendered_ids:
		var region: RegionDefinition = catalog.get_region(region_id)
		if region == null:
			return {"ok": false}
		rendered_countries[region.country_id] = true
		rendered_levels[region.admin_level] = true
		var snapshot: PopulationSnapshot = catalog.get_population_snapshot(region_id)
		var value: Variant = snapshot.total_population if snapshot != null else null
		colors[region_id] = PopulationScale.color_for(value)
		if snapshot != null and PopulationScale.classify(value) >= 0:
			rendered_available += 1

	# A single rendered country's ADM1 snapshots define its national total. The
	# complete aggregation set comes from WorldCatalog, never from renderer IDs.
	var country_id := ""
	var country_name := ""
	var expected_ids: Array[String] = []
	var ambiguous_country := rendered_countries.size() > 1
	var has_rendered_adm1 := rendered_levels.has(1)
	if rendered_countries.size() == 1 and has_rendered_adm1:
		country_id = str(rendered_countries.keys()[0])
		expected_ids = catalog.get_region_ids_at_level(country_id, 1)
		var country := catalog.get_country(country_id)
		if country != null:
			country_name = country.name
	else:
		country_id = ""
		country_name = ""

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
	var aggregate_is_valid := complete and homogeneous and not country_id.is_empty() and not country_name.is_empty()
	var legend := {
		"classes": PopulationScale.get_classes(),
		"missing_color": PopulationScale.NO_DATA_COLOR,
		"missing_label": PopulationScale.NO_DATA_LABEL,
		"available_count": available if not ambiguous_country else rendered_available,
		"expected_count": expected_ids.size() if has_rendered_adm1 and not ambiguous_country else rendered_ids.size(),
		"has_data": rendered_available > 0 or available > 0,
		"is_complete": aggregate_is_valid,
		"total_population": total if aggregate_is_valid else null,
		"country_id": country_id if not ambiguous_country else "",
		"country_name": country_name if not ambiguous_country else "",
		"reference_date": reference_dates.keys()[0] if aggregate_is_valid and reference_dates.size() == 1 else "",
		"source": source_names.keys()[0] if aggregate_is_valid and source_names.size() == 1 else "",
		"is_synthetic": synthetic_flags.keys()[0] if homogeneous and synthetic_flags.size() == 1 else false,
		"is_heterogeneous": not homogeneous and available > 0,
		"is_aggregate_ambiguous": ambiguous_country,
		"unit": "osoby",
	}
	return {"ok": true, "colors": colors, "legend": legend}
