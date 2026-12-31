extends RefCounted

const Codec = preload("res://scripts/save/save_game_codec.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const CameraState = preload("res://scripts/map/map_camera_state.gd")
const LEGACY_COMPATIBILITY_KEY := "_compatible_legacy_signatures"


static func validate_document(document: Dictionary, expected_compatibility: Dictionary = {}) -> Dictionary:
	var document_format_version: Variant = document.get("format_version")
	if not document_format_version is int:
		return {"success": false, "error": "INVALID_FORMAT"}
	if document_format_version != Codec.FORMAT_VERSION:
		return {"success": false, "error": "UNSUPPORTED_VERSION"}
	if not document.get("metadata") is Dictionary or not document.get("compatibility") is Dictionary \
			or not document.get("payload") is Dictionary:
		return {"success": false, "error": "INVALID_FORMAT"}
	var compatibility: Dictionary = document.compatibility
	for key in ["scenario_id", "country_id", "dataset_id", "dataset_schema_version",
			"administrative_reference_date", "population_dataset_id", "simulation_rules_version",
			"active_region_ids", "population_baseline_sha256", "rules_fingerprint", "fingerprint"]:
		if not compatibility.has(key):
			return {"success": false, "error": "MISSING_REQUIRED_FIELD"}
	for key in ["scenario_id", "country_id", "dataset_id", "population_dataset_id", "simulation_rules_version"]:
		if not compatibility.get(key) is String or compatibility[key].is_empty():
			return {"success": false, "error": "INVALID_COMPATIBILITY"}
	if not compatibility.get("dataset_schema_version") is int \
			or compatibility.dataset_schema_version < 0 \
			or compatibility.dataset_schema_version > 2147483647 \
			or not compatibility.get("active_region_ids") is Array \
			or not compatibility.get("administrative_reference_date") is String \
			or not DomainDate.is_valid(compatibility.administrative_reference_date):
		return {"success": false, "error": "INVALID_COMPATIBILITY"}
	for key in ["population_baseline_sha256", "rules_fingerprint", "fingerprint"]:
		if not compatibility.get(key) is String or compatibility[key].length() != 64 \
				or not compatibility[key].is_valid_hex_number(false):
			return {"success": false, "error": "INVALID_COMPATIBILITY"}
	var seen_region_ids := {}
	var previous_id := ""
	for region_id in compatibility.active_region_ids:
		if not region_id is String or region_id.is_empty() or seen_region_ids.has(region_id) \
				or (not previous_id.is_empty() and region_id < previous_id):
			return {"success": false, "error": "INVALID_COMPATIBILITY"}
		seen_region_ids[region_id] = true
		previous_id = region_id
	var expected := expected_compatibility.duplicate(true)
	var legacy_signatures: Variant = expected.get(LEGACY_COMPATIBILITY_KEY, [])
	expected.erase(LEGACY_COMPATIBILITY_KEY)
	var matches_expected := true
	for key in expected:
		if compatibility.get(key) != expected[key]:
			matches_expected = false
			break
	if not matches_expected:
		var matches_legacy := false
		if legacy_signatures is Array:
			for signature in legacy_signatures:
				if signature is Dictionary and compatibility == signature:
					matches_legacy = true
					break
		if not matches_legacy:
			return {"success": false, "error": "INCOMPATIBLE_DATASET"}
	var payload: Dictionary = document.payload
	if not payload.get("simulation") is Dictionary or not payload.get("clock") is Dictionary \
			or not payload.get("view") is Dictionary:
		return {"success": false, "error": "MISSING_REQUIRED_FIELD"}
	var view: Dictionary = payload.view
	if view.size() > 16 or not view.get("camera_x") is float or not view.get("camera_y") is float \
			or not view.get("zoom") is float or not is_finite(view.camera_x) or not is_finite(view.camera_y) \
			or view.zoom < 1.0 or view.zoom > CameraState.MAX_ZOOM or not view.get("map_mode") is int \
			or view.map_mode not in [0, 1, 2, 3] or not view.get("selected_region_id") is String \
			or not view.get("legend_expanded") is bool:
		return {"success": false, "error": "INVALID_VIEW_STATE"}
	var metadata: Dictionary = document.metadata
	var metadata_format_version: Variant = metadata.get("format_version")
	if not metadata_format_version is int:
		return {"success": false, "error": "INVALID_METADATA"}
	if metadata_format_version != document_format_version:
		return {"success": false, "error": "INVALID_METADATA"}
	for key in ["save_id", "save_name", "scenario_id", "country_id", "game_date", "created_utc", "modified_utc"]:
		if not metadata.get(key) is String or metadata[key].is_empty():
			return {"success": false, "error": "INVALID_METADATA"}
	var metadata_step_index: Variant = metadata.get("step_index")
	if not metadata_step_index is int or metadata_step_index < 0:
		return {"success": false, "error": "INVALID_METADATA"}
	if metadata.save_id.length() > 128 or metadata.save_name.length() > 80 \
			or metadata.scenario_id.length() > 128 or metadata.country_id.length() > 16 \
			or not DomainDate.is_valid(metadata.game_date) \
			or not metadata.get("app_version") is String:
		return {"success": false, "error": "INVALID_METADATA"}
	if metadata.has("modified_utc_usec") \
			and not is_valid_modified_utc_usec(metadata.modified_utc_usec):
		return {"success": false, "error": "INVALID_METADATA"}
	var simulation: Dictionary = payload.simulation
	var simulation_scenario_id: Variant = simulation.get("scenario_id")
	var simulation_country_id: Variant = simulation.get("country_id")
	var simulation_current_date: Variant = simulation.get("current_date")
	var simulation_step_index: Variant = simulation.get("step_index")
	if not simulation_scenario_id is String or not simulation_country_id is String \
			or not simulation_current_date is String or not simulation_step_index is int:
		return {"success": false, "error": "INVALID_METADATA"}
	if simulation_scenario_id != metadata.scenario_id \
			or simulation_country_id != metadata.country_id \
			or simulation_current_date != metadata.game_date:
		return {"success": false, "error": "INVALID_METADATA"}
	if simulation_step_index != metadata_step_index:
		return {"success": false, "error": "INVALID_METADATA"}
	return {"success": true, "error": ""}


static func is_valid_modified_utc_usec(value: Variant) -> bool:
	if not value is String or value.length() != 20 or not value.is_valid_int():
		return false
	var numeric_value := int(value)
	return numeric_value >= 0 and str(numeric_value).pad_zeros(20) == value
