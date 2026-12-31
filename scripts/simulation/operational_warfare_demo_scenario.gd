extends RefCounted

const SCENARIO_ID := "operational-warfare-demo"


static func requested_scenario_id(user_args: PackedStringArray,
		environment_id: String = "") -> String:
	if not environment_id.strip_edges().is_empty():
		return environment_id.strip_edges()
	for index in user_args.size():
		var argument: String = user_args[index]
		if argument.begins_with("--scenario="):
			return argument.trim_prefix("--scenario=").strip_edges()
		if argument == "--scenario" and index + 1 < user_args.size():
			return user_args[index + 1].strip_edges()
	return ""


static func build(catalog, base_config: Dictionary) -> Dictionary:
	if catalog == null or catalog.get_country("PL") == null or catalog.get_country("CZ") == null:
		return {"success": false, "reason": "demo_requires_poland_and_czechia"}
	if int(base_config.get("admin_level", 0)) != 1:
		return {"success": false, "reason": "demo_requires_adm1"}
	var player_regions: Array[String] = catalog.get_region_ids_at_level("PL", 1)
	var opponent_regions: Array[String] = catalog.get_region_ids_at_level("CZ", 1)
	if player_regions.is_empty() or opponent_regions.is_empty():
		return {"success": false, "reason": "demo_requires_polish_and_czech_regions"}
	player_regions.sort()
	opponent_regions.sort()
	var target_region_id := "PL-ADM1-14" if player_regions.has("PL-ADM1-14") else player_regions[0]
	var active_region_ids: Array[String] = player_regions.duplicate()
	active_region_ids.append(opponent_regions[0])
	active_region_ids.sort()
	var configuration: Dictionary = base_config.duplicate(true)
	configuration["scenario_id"] = SCENARIO_ID
	configuration["country_id"] = "PL"
	configuration["expected_region_count"] = active_region_ids.size()
	configuration["active_region_ids"] = active_region_ids
	configuration["initial_controller_by_region"] = {target_region_id: "CZ"}
	configuration["operational_warfare"] = {
		"conflict_id": "poland-czechia-border-crisis-demo",
		"title": "Kryzys graniczny: odzyskanie kontroli",
		"opponent_country_id": "CZ",
		"theater_region_ids": [target_region_id],
		"commanders": [{"id": "GEN-PL-01", "name": "Gen. Anna Nowak", "skill_bps": 10_500}],
		"force_profile": {"initial_personnel": 80_000,
			"equipment_bps": 9_000, "readiness_bps": 9_000, "training_bps": 8_500,
			"morale_bps": 9_000, "supply_person_days": 3_200_000,
			"cost_per_person_day_pln": 120, "supply_cost_per_person_day_pln": 30},
		"regions": {target_region_id: {"terrain_id": "borderland",
			"attack_modifier_bps": 10_500, "defense_modifier_bps": 9_500,
			"defender_personnel": 30_000, "defender_equipment_bps": 8_000,
			"defender_readiness_bps": 8_500, "defender_training_bps": 8_000,
			"defender_morale_bps": 8_500, "defense_rating_bps": 11_000}},
		"government_cost_limit_pln": 1_000_000}
	return {"success": true, "configuration": configuration,
		"target_region_id": target_region_id}
