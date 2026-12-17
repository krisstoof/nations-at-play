extends RefCounted

const Snapshot = preload("res://scripts/save/save_game_snapshot.gd")
const Codec = preload("res://scripts/save/save_game_codec.gd")
const Validator = preload("res://scripts/save/save_game_validator.gd")
const Repository = preload("res://scripts/save/save_game_repository.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const EconomyConfig = preload("res://scripts/simulation/economy_config.gd")
const MigrationConfig = preload("res://scripts/simulation/migration_config.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const FORMAT_VERSION := 1
const SIMULATION_RULES_VERSION := "m2-2026-12-17"

var repository := Repository.new()


func create_document(engine, clock, save_name: String, compatibility: Dictionary,
		view_state: Dictionary = {}, existing_metadata: Dictionary = {}) -> Dictionary:
	if save_name.strip_edges().is_empty() or save_name.length() > 80:
		return {"success": false, "error": "INVALID_NAME"}
	var clock_state: Dictionary = clock.export_save_state() if clock != null else {}
	var capture := Snapshot.capture(engine, clock_state, view_state)
	if not capture.success:
		return capture
	var simulation: Dictionary = capture.simulation
	var now := Time.get_datetime_string_from_system(true)
	var metadata := existing_metadata.duplicate(true)
	metadata.merge({"save_id": metadata.get("save_id", "save-%s-%d" % [now.replace(":", "-").replace("T", "_"), simulation.step_index]),
		"save_name": save_name, "format_version": FORMAT_VERSION,
		"app_version": ProjectSettings.get_setting("application/config/version", "unknown"),
		"scenario_id": simulation.scenario_id, "country_id": simulation.country_id,
		"game_date": simulation.current_date, "step_index": simulation.step_index,
		"created_utc": metadata.get("created_utc", now), "modified_utc": now}, true)
	var normalized_view := view_state.duplicate(true)
	for key in {"camera_x": 0.0, "camera_y": 0.0, "zoom": 1.0, "map_mode": 0,
			"selected_region_id": "", "legend_expanded": false}:
		if not normalized_view.has(key):
			normalized_view[key] = {"camera_x": 0.0, "camera_y": 0.0, "zoom": 1.0,
			"map_mode": 0, "selected_region_id": "", "legend_expanded": false}[key]
	capture.view = normalized_view
	var document := {"format_version": FORMAT_VERSION, "metadata": metadata,
		"compatibility": compatibility.duplicate(true), "payload": capture}
	var encoded := Codec.encode(document)
	if not encoded.success:
		return encoded
	var validated := Validator.validate_document(document)
	if not validated.success:
		return validated
	return {"success": true, "document": document}


func save(slot: String, engine, clock, save_name: String,
		compatibility: Dictionary, view_state: Dictionary = {},
		saved_pause_state: Variant = null) -> Dictionary:
	var existing := repository.slot_metadata(slot)
	var metadata: Dictionary = existing.get("metadata", {})
	var created := create_document(engine, clock, save_name, compatibility, view_state, metadata)
	if not created.success:
		return created
	if saved_pause_state is bool:
		created.document.payload.clock.paused = saved_pause_state
	return repository.save_document(slot, created.document)


func load_slot(slot: String, expected_compatibility: Dictionary = {}) -> Dictionary:
	var loaded := repository.load_document(slot, expected_compatibility)
	if not loaded.success:
		return loaded
	var valid := Validator.validate_document(loaded.document, expected_compatibility)
	if not valid.success:
		return valid
	return loaded


func restore(slot: String, engine, clock, expected_compatibility: Dictionary = {}) -> Dictionary:
	var loaded: Dictionary = load_slot(slot, expected_compatibility)
	if not loaded.success:
		return loaded
	var payload: Dictionary = loaded.document.payload
	var simulation: Dictionary = payload.simulation
	if clock != null and not Clock.is_valid_save_state(payload.clock):
		return {"success": false, "error": "INVALID_CLOCK"}
	# Engine validates all region/order/finance invariants before committing its
	# batched world replacement. Keep the current clock untouched until then.
	var error: Error = engine.restore_save_state(simulation)
	if error != OK:
		return {"success": false, "error": "RESTORE_FAILED"}
	if clock != null:
		error = clock.restore_save_state(payload.clock)
		assert(error == OK, "Clock prevalidation must make commit infallible")
	return {"success": true, "metadata": loaded.document.metadata.duplicate(true),
		"view": payload.view.duplicate(true), "backup_available": loaded.get("backup_available", false)}


static func build_compatibility(engine, catalog, dataset_metadata: Dictionary = {},
		population_dataset_id: String = "") -> Dictionary:
	if engine == null or catalog == null or not engine.is_initialized():
		return {}
	var ids: Array[String] = engine.get_active_region_ids()
	var signature := {"scenario_id": engine.get_scenario_id(),
		"country_id": catalog.get_region(ids[0]).country_id if not ids.is_empty() else "",
		"dataset_id": dataset_metadata.get("dataset_id", "unknown"),
		"dataset_schema_version": dataset_metadata.get("schema_version", 0),
		"administrative_reference_date": dataset_metadata.get("administrative_reference_date", "unknown"),
		"population_dataset_id": population_dataset_id,
		"simulation_rules_version": SIMULATION_RULES_VERSION,
		"active_region_ids": ids}
	signature["rules_fingerprint"] = Codec._sha256(Codec._canonical_json({
		"economy": EconomyConfig.defaults(), "migration": MigrationConfig.defaults(),
		"investments": InvestmentConfig.SCALES}))
	var population_baseline: Array[Dictionary] = []
	for id in ids:
		var source = catalog.get_population_snapshot(id)
		population_baseline.append({"region_id": id,
			"known": source != null,
			"population": source.total_population if source != null else null,
			"source_id": source.source_id if source != null else "",
			"synthetic": source.is_synthetic if source != null else false,
			"reference_date": source.reference_date if source != null else ""})
	signature["population_baseline_sha256"] = Codec._sha256(Codec._canonical_json(population_baseline))
	var canonical := Codec._canonical_json(signature)
	signature["fingerprint"] = Codec._sha256(canonical)
	return signature
