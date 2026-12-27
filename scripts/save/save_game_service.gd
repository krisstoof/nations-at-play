extends RefCounted

const Snapshot = preload("res://scripts/save/save_game_snapshot.gd")
const Codec = preload("res://scripts/save/save_game_codec.gd")
const Validator = preload("res://scripts/save/save_game_validator.gd")
const Repository = preload("res://scripts/save/save_game_repository.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const EconomyConfig = preload("res://scripts/simulation/economy_config.gd")
const MaintenanceConfig = preload("res://scripts/simulation/infrastructure_maintenance_config.gd")
const MigrationConfig = preload("res://scripts/simulation/migration_config.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const FORMAT_VERSION := 1
const SIMULATION_RULES_VERSION := "m3-2026-12-27"
const PREVIOUS_M3_SIMULATION_RULES_VERSION := "m3-2026-12-26"
const LEGACY_SIMULATION_RULES_VERSION := "m2-2026-12-17"
const AUTOSAVE_LIMIT := Repository.AUTOSAVE_LIMIT

var repository := Repository.new()
var _last_modified_utc_usec := 0


func create_document(engine, clock, save_name: String, compatibility: Dictionary,
		view_state: Dictionary = {}, existing_metadata: Dictionary = {},
		save_id: String = "", save_kind: String = "manual",
		saved_pause_state: Variant = null, include_encoded: bool = false) -> Dictionary:
	if save_name.strip_edges().is_empty() or save_name.length() > 80:
		return {"success": false, "error": "INVALID_NAME"}
	var clock_state: Dictionary = clock.export_save_state() if clock != null else {}
	var capture := Snapshot.capture(engine, clock_state, view_state)
	if not capture.success:
		return capture
	if saved_pause_state is bool:
		capture.clock.paused = saved_pause_state
	var simulation: Dictionary = capture.simulation
	var now := Time.get_datetime_string_from_system(true)
	var modified_utc_usec := maxi(int(round(Time.get_unix_time_from_system() * 1_000_000.0)),
		_last_modified_utc_usec + 1)
	_last_modified_utc_usec = modified_utc_usec
	var metadata := existing_metadata.duplicate(true)
	var stable_id := save_id if not save_id.is_empty() else str(metadata.get("save_id", ""))
	if stable_id.is_empty():
		stable_id = _new_save_id()
	var app_version := str(ProjectSettings.get_setting("application/config/version", "unknown")).strip_edges()
	if app_version.is_empty():
		app_version = "unknown"
	metadata.merge({"save_id": stable_id, "save_kind": save_kind,
		"thumbnail_path": "thumbnails/%s.png" % stable_id,
		"save_name": save_name, "format_version": FORMAT_VERSION,
		"app_version": app_version,
		"scenario_id": simulation.scenario_id, "country_id": simulation.country_id,
		"game_date": simulation.current_date, "step_index": simulation.step_index,
		"created_utc": metadata.get("created_utc", now), "modified_utc": now,
		"modified_utc_usec": str(modified_utc_usec).pad_zeros(20)}, true)
	var normalized_view := view_state.duplicate(true)
	for key in {"camera_x": 0.0, "camera_y": 0.0, "zoom": 1.0, "map_mode": 0,
			"selected_region_id": "", "legend_expanded": false}:
		if not normalized_view.has(key):
			normalized_view[key] = {"camera_x": 0.0, "camera_y": 0.0, "zoom": 1.0,
			"map_mode": 0, "selected_region_id": "", "legend_expanded": false}[key]
	capture.view = normalized_view
	var persisted_compatibility := compatibility.duplicate(true)
	persisted_compatibility.erase(Validator.LEGACY_COMPATIBILITY_KEY)
	var document := {"format_version": FORMAT_VERSION, "metadata": metadata,
		"compatibility": persisted_compatibility, "payload": capture}
	var encoded := Codec.encode(document)
	if not encoded.success:
		return encoded
	var validated := Validator.validate_document(document, compatibility)
	if not validated.success:
		return validated
	var result := {"success": true, "document": document}
	if include_encoded:
		result["encoded_text"] = encoded.text
	return result


func save(slot: String, engine, clock, save_name: String,
		compatibility: Dictionary, view_state: Dictionary = {},
		saved_pause_state: Variant = null, thumbnail: Image = null) -> Dictionary:
	var existing := repository.slot_metadata(slot)
	var metadata: Dictionary = existing.get("metadata", {})
	var save_kind := "quick" if slot == "quicksave" else "manual"
	var save_id := str(metadata.get("save_id", ""))
	if slot in Repository.MANUAL_SLOTS or slot == Repository.QUICK_SAVE_SLOT:
		save_id = "legacy-" + slot
	return _save_to_path(repository.slot_path(slot), save_id,
		save_kind, engine, clock, save_name, compatibility, view_state,
		metadata, saved_pause_state, thumbnail)


func save_named(save_id: String, engine, clock, save_name: String,
		compatibility: Dictionary, view_state: Dictionary = {},
		saved_pause_state: Variant = null, thumbnail: Image = null) -> Dictionary:
	var target_id := save_id if not save_id.is_empty() else _new_save_id()
	var existing: Dictionary = repository.find_save(target_id)
	if not existing.is_empty() and existing.get("kind", "manual") != "manual":
		return {"success": false, "error": "INVALID_SAVE_KIND"}
	var target := str(existing.get("path", repository.manual_path(target_id)))
	if target.is_empty():
		return {"success": false, "error": "INVALID_SAVE_ID"}
	var metadata: Dictionary = existing.get("metadata", {})
	return _save_to_path(target, target_id, "manual", engine, clock, save_name,
		compatibility, view_state, metadata, saved_pause_state, thumbnail)


func save_autosave(engine, clock, save_name: String, compatibility: Dictionary,
		view_state: Dictionary = {}, saved_pause_state: Variant = null,
		thumbnail: Image = null, capacity: int = AUTOSAVE_LIMIT) -> Dictionary:
	var save_id := _new_save_id()
	var created := create_document(engine, clock, save_name, compatibility,
		view_state, {}, save_id, "autosave", saved_pause_state, true)
	if not created.success:
		created["stage"] = "snapshot"
		return created
	if not _payload_is_restorable(created.document, engine):
		return {"success": false, "error": "INVALID_SAVE_STATE", "stage": "restorability"}
	var validator := Callable(self, "_document_passes_domain_validation").bind(engine, compatibility)
	var saved := repository.save_autosave_document(created.document, validator, capacity,
		str(created.get("encoded_text", "")))
	if not saved.get("success", false):
		saved["stage"] = "write_verify"
	elif not str(saved.get("rotation_warning", "")).is_empty():
		saved["stage"] = "rotation"
	else:
		saved["stage"] = "complete"
	if saved.success:
		saved["save_id"] = save_id
		if thumbnail != null:
			saved["thumbnail_saved"] = repository.save_thumbnail(save_id, thumbnail)
	return saved


func delete_save(save_id: String) -> Dictionary:
	return repository.delete_save(save_id)


func _save_to_path(target: String, save_id: String, save_kind: String,
		engine, clock, save_name: String, compatibility: Dictionary,
		view_state: Dictionary, existing_metadata: Dictionary,
		saved_pause_state: Variant, thumbnail: Image) -> Dictionary:
	if target.is_empty():
		return {"success": false, "error": "INVALID_SLOT"}
	var created := create_document(engine, clock, save_name, compatibility,
		view_state, existing_metadata, save_id, save_kind, saved_pause_state, true)
	if not created.success:
		return created
	if not _payload_is_restorable(created.document, engine):
		return {"success": false, "error": "INVALID_SAVE_STATE"}
	var validator := Callable(self, "_document_passes_domain_validation").bind(engine, compatibility)
	var saved := repository.save_document_at(target, created.document, validator,
		str(created.get("encoded_text", "")))
	if saved.success:
		saved["save_id"] = str(created.document.metadata.save_id)
		if thumbnail != null:
			saved["thumbnail_saved"] = repository.save_thumbnail(saved.save_id, thumbnail)
	return saved


func load_slot(slot: String, expected_compatibility: Dictionary = {}) -> Dictionary:
	var loaded := repository.load_document(slot, expected_compatibility)
	if not loaded.success:
		return loaded
	var valid := Validator.validate_document(loaded.document, expected_compatibility)
	if not valid.success:
		return valid
	return loaded


func prepare_load(slot: String, engine, expected_compatibility: Dictionary = {}) -> Dictionary:
	var candidates := repository.read_slot_candidates(slot, expected_compatibility)
	if not candidates.success:
		return candidates
	return _prepare_candidates(candidates, engine, expected_compatibility)


func prepare_load_save(save_id: String, engine,
		expected_compatibility: Dictionary = {}) -> Dictionary:
	var record := repository.find_save(save_id)
	if record.is_empty():
		return {"success": false, "error": "FILE_NOT_FOUND"}
	var candidates := repository.read_path_candidates(str(record.path), expected_compatibility)
	if not candidates.success:
		return candidates
	var prepared := _prepare_candidates(candidates, engine, expected_compatibility)
	prepared["save_id"] = save_id
	prepared["kind"] = record.kind
	return prepared


func _prepare_candidates(candidates: Dictionary, engine,
		expected_compatibility: Dictionary) -> Dictionary:
	var main: Dictionary = candidates.main
	var backup: Dictionary = candidates.backup
	var main_valid: bool = main.success and _document_is_restorable(main.document, engine, expected_compatibility)
	var backup_valid: bool = backup.success and _document_is_restorable(backup.document, engine, expected_compatibility)
	if main_valid:
		main["backup_available"] = backup_valid
		main["recovery_required"] = false
		return main
	if backup_valid:
		backup["backup_available"] = true
		backup["recovery_required"] = true
		backup["main_state"] = main.get("state", "invalid")
		backup["main_error"] = main.get("error", "INVALID_SAVE_STATE") \
			if not main.success else "INVALID_SAVE_STATE"
		backup["recovered_from_backup"] = true
		return backup
	var error: String = main.get("error", "INVALID_SAVE_STATE") if main.success \
			else main.get("error", "FILE_NOT_FOUND")
	return {"success": false, "error": error,
		"main_state": main.get("state", "missing"),
		"backup_state": backup.get("state", "missing"),
		"backup_error": backup.get("error", "")}


func restore(slot: String, engine, clock, expected_compatibility: Dictionary = {},
		allow_backup_recovery: bool = false) -> Dictionary:
	var loaded: Dictionary = prepare_load(slot, engine, expected_compatibility)
	if not loaded.success:
		return loaded
	return _restore_loaded(loaded, engine, clock, allow_backup_recovery)


func restore_save(save_id: String, engine, clock,
		expected_compatibility: Dictionary = {},
		allow_backup_recovery: bool = false) -> Dictionary:
	var loaded := prepare_load_save(save_id, engine, expected_compatibility)
	if not loaded.success:
		return loaded
	return _restore_loaded(loaded, engine, clock, allow_backup_recovery)


func _restore_loaded(loaded: Dictionary, engine, clock,
		allow_backup_recovery: bool) -> Dictionary:
	if loaded.get("recovery_required", false) and not allow_backup_recovery:
		return {"success": false, "error": "BACKUP_CONFIRMATION_REQUIRED"}
	var payload: Dictionary = loaded.document.payload
	var simulation: Dictionary = payload.simulation
	if clock != null and not clock.can_restore_save_state(payload.clock):
		return {"success": false, "error": "INVALID_CLOCK"}
	# Capture a rollback point so an unexpected clock commit error cannot report
	# success after only the simulation world was restored.
	var engine_before: Dictionary = engine.export_save_state()
	var clock_before: Dictionary = clock.export_save_state() if clock != null else {}
	var error: Error = engine.restore_save_state(simulation)
	if error != OK:
		return {"success": false, "error": "RESTORE_FAILED"}
	if clock != null:
		error = clock.restore_save_state(payload.clock)
		if error != OK:
			engine.restore_save_state(engine_before)
			clock.restore_save_state(clock_before)
			clock.set_paused(clock_before.paused)
			return {"success": false, "error": "RESTORE_FAILED"}
	return {"success": true, "metadata": loaded.document.metadata.duplicate(true),
		"view": payload.view.duplicate(true), "backup_available": loaded.get("backup_available", false),
		"recovered_from_backup": loaded.get("recovered_from_backup", false),
		"save_id": str(loaded.document.metadata.get("save_id", ""))}


func _new_save_id() -> String:
	return "save-%d-%d" % [int(Time.get_unix_time_from_system()), Time.get_ticks_usec()]


func _document_is_restorable(document: Dictionary, engine, expected_compatibility: Dictionary) -> bool:
	if engine == null or not Validator.validate_document(document, expected_compatibility).success:
		return false
	return _payload_is_restorable(document, engine)


func _payload_is_restorable(document: Dictionary, engine) -> bool:
	if engine == null or not document.get("payload") is Dictionary:
		return false
	var payload: Dictionary = document.payload
	return Clock.is_valid_save_state(payload.clock) \
		and engine.validate_save_state(payload.simulation) == OK


func _document_passes_domain_validation(document: Dictionary, engine,
		expected_compatibility: Dictionary) -> bool:
	if not document.get("compatibility") is Dictionary:
		return false
	return Validator.validate_document(document, expected_compatibility).success \
		and _payload_is_restorable(document, engine)


static func build_compatibility(engine, catalog, dataset_metadata: Dictionary = {},
		population_dataset_id: String = "") -> Dictionary:
	if engine == null or catalog == null or not engine.is_initialized():
		return {}
	if not dataset_metadata.has("schema_version"):
		return {}
	var schema_version: Variant = _normalize_schema_version(dataset_metadata.schema_version)
	if schema_version == null:
		return {}
	var ids: Array[String] = engine.get_active_region_ids()
	var signature := {"scenario_id": engine.get_scenario_id(),
		"country_id": catalog.get_region(ids[0]).country_id if not ids.is_empty() else "",
		"dataset_id": dataset_metadata.get("dataset_id", "unknown"),
		"dataset_schema_version": schema_version,
		"administrative_reference_date": dataset_metadata.get("administrative_reference_date", "unknown"),
		"population_dataset_id": population_dataset_id,
		"simulation_rules_version": SIMULATION_RULES_VERSION,
		"active_region_ids": ids}
	signature["rules_fingerprint"] = Codec._sha256(Codec._canonical_json({
		"economy": EconomyConfig.defaults(), "migration": MigrationConfig.defaults(),
		"infrastructure_maintenance": MaintenanceConfig.defaults(),
		"investment_catalog": InvestmentConfig.catalog_signature()}))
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
	signature["fingerprint"] = Codec._sha256(Codec._canonical_json(signature))
	var current_legacy_signature := signature.duplicate(true)
	current_legacy_signature["simulation_rules_version"] = LEGACY_SIMULATION_RULES_VERSION
	current_legacy_signature["rules_fingerprint"] = Codec._sha256(Codec._canonical_json({
		"economy": EconomyConfig.defaults(), "migration": MigrationConfig.defaults(),
		"infrastructure_maintenance": MaintenanceConfig.defaults(),
		"investments": InvestmentConfig.LEGACY_SCALES}))
	current_legacy_signature.erase("fingerprint")
	current_legacy_signature["fingerprint"] = Codec._sha256(
		Codec._canonical_json(current_legacy_signature))
	var legacy_signature := signature.duplicate(true)
	legacy_signature["simulation_rules_version"] = LEGACY_SIMULATION_RULES_VERSION
	legacy_signature["rules_fingerprint"] = Codec._sha256(Codec._canonical_json({
		"economy": EconomyConfig.defaults(), "migration": MigrationConfig.legacy_defaults(),
		"investments": InvestmentConfig.LEGACY_SCALES}))
	legacy_signature.erase("fingerprint")
	legacy_signature["fingerprint"] = Codec._sha256(Codec._canonical_json(legacy_signature))
	var previous_signature := signature.duplicate(true)
	previous_signature["simulation_rules_version"] = LEGACY_SIMULATION_RULES_VERSION
	previous_signature["rules_fingerprint"] = Codec._sha256(Codec._canonical_json({
		"economy": EconomyConfig.defaults(), "migration": MigrationConfig.defaults(),
		"investments": InvestmentConfig.LEGACY_SCALES}))
	previous_signature.erase("fingerprint")
	previous_signature["fingerprint"] = Codec._sha256(Codec._canonical_json(previous_signature))
	var previous_m3_signature := signature.duplicate(true)
	previous_m3_signature["simulation_rules_version"] = PREVIOUS_M3_SIMULATION_RULES_VERSION
	previous_m3_signature["rules_fingerprint"] = Codec._sha256(Codec._canonical_json({
		"economy": EconomyConfig.defaults(), "migration": MigrationConfig.defaults(),
		"infrastructure_maintenance": MaintenanceConfig.defaults(),
		"investment_catalog": InvestmentConfig.legacy_m3_catalog_signature()}))
	previous_m3_signature.erase("fingerprint")
	previous_m3_signature["fingerprint"] = Codec._sha256(
		Codec._canonical_json(previous_m3_signature))
	signature[Validator.LEGACY_COMPATIBILITY_KEY] = [current_legacy_signature,
		legacy_signature, previous_signature, previous_m3_signature]
	return signature


static func _normalize_schema_version(value: Variant) -> Variant:
	# JSON metadata is parsed as float by Godot. Accept only exact integral,
	# finite values in the schema's supported non-negative int32 range.
	if value is int:
		return value if value >= 0 and value <= 2147483647 else null
	if not value is float or not is_finite(value) or value < 0.0 or value > 2147483647.0 \
			or floor(value) != value:
		return null
	return int(value)
