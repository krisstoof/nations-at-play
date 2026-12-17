extends RefCounted

const Codec = preload("res://scripts/save/save_game_codec.gd")
const Validator = preload("res://scripts/save/save_game_validator.gd")
const DEFAULT_DIRECTORY := "user://saves"
var directory := DEFAULT_DIRECTORY


func _init(test_directory: String = "") -> void:
	if not test_directory.is_empty():
		directory = test_directory


func slot_path(slot: String) -> String:
	if slot not in ["slot_01", "slot_02", "slot_03", "quicksave"]:
		return ""
	return directory.path_join(slot + ".napsave")


func save_document(slot: String, document: Dictionary,
		semantic_validator: Callable = Callable()) -> Dictionary:
	var target := slot_path(slot)
	if target.is_empty():
		return {"success": false, "error": "INVALID_SLOT"}
	var encoded := Codec.encode(document)
	if not encoded.success:
		return encoded
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	if dir_error != OK:
		return {"success": false, "error": "FILE_WRITE_FAILED"}
	var temporary := target + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return {"success": false, "error": "FILE_WRITE_FAILED"}
	file.store_string(encoded.text)
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return {"success": false, "error": "FILE_WRITE_FAILED"}
	var verify := _read_document(temporary)
	if not verify.success or not Validator.validate_document(verify.document).success \
			or (not semantic_validator.is_null() and not semantic_validator.call(verify.document)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return {"success": false, "error": "FILE_WRITE_FAILED"}
	var backup := target + ".bak"
	if FileAccess.file_exists(target):
		var previous := _read_document(target)
		if previous.success and Validator.validate_document(previous.document).success \
				and (semantic_validator.is_null() or semantic_validator.call(previous.document)):
			var copy_error := DirAccess.copy_absolute(ProjectSettings.globalize_path(target),
				ProjectSettings.globalize_path(backup))
			if copy_error != OK:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
				return {"success": false, "error": "FILE_WRITE_FAILED"}
		var remove_error := DirAccess.remove_absolute(ProjectSettings.globalize_path(target))
		if remove_error != OK:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
			return {"success": false, "error": "FILE_WRITE_FAILED"}
	var rename_error := DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary),
		ProjectSettings.globalize_path(target))
	if rename_error != OK:
		if FileAccess.file_exists(backup):
			DirAccess.copy_absolute(ProjectSettings.globalize_path(backup), ProjectSettings.globalize_path(target))
		return {"success": false, "error": "FILE_WRITE_FAILED"}
	return _read_document(target)


func load_document(slot: String, expected_compatibility: Dictionary = {}) -> Dictionary:
	var candidates := read_slot_candidates(slot, expected_compatibility)
	if not candidates.success:
		return candidates
	var main: Dictionary = candidates.main
	var backup: Dictionary = candidates.backup
	if main.success:
		main["backup_available"] = backup.success
		return main
	main["backup_available"] = backup.success
	main["backup_metadata"] = backup.get("metadata", {})
	return main


func read_slot_candidates(slot: String, expected_compatibility: Dictionary = {}) -> Dictionary:
	var target := slot_path(slot)
	if target.is_empty():
		return {"success": false, "error": "INVALID_SLOT"}
	return {"success": true,
		"main": _validated_candidate(target, expected_compatibility),
		"backup": _validated_candidate(target + ".bak", expected_compatibility)}


func _validated_candidate(path: String, expected_compatibility: Dictionary) -> Dictionary:
	var candidate := _read_document(path)
	if not candidate.success:
		candidate["state"] = "missing" if candidate.error == "FILE_NOT_FOUND" else "corrupt"
		return candidate
	var valid := Validator.validate_document(candidate.document, expected_compatibility)
	if not valid.success:
		return {"success": false, "state": "invalid", "error": valid.error}
	candidate["state"] = "valid"
	candidate["metadata"] = candidate.document.get("metadata", {}).duplicate(true)
	return candidate


func slot_metadata(slot: String) -> Dictionary:
	var candidates := read_slot_candidates(slot)
	if not candidates.success:
		return {"available": false, "main_state": "invalid_slot", "backup_state": "missing"}
	var main: Dictionary = candidates.main
	var backup: Dictionary = candidates.backup
	var main_valid: bool = main.get("success", false)
	var backup_valid: bool = backup.get("success", false)
	var chosen: Dictionary = main if main_valid else backup
	return {"available": main_valid or backup_valid,
		"main_state": main.get("state", "missing"),
		"backup_state": backup.get("state", "missing"),
		"recovery_available": not main_valid and backup_valid,
		"corrupt": main.get("state") == "corrupt" or main.get("state") == "invalid",
		"metadata": chosen.get("metadata", {}).duplicate(true),
		"main_metadata": main.get("metadata", {}).duplicate(true),
		"backup_metadata": backup.get("metadata", {}).duplicate(true),
		"error": main.get("error", "")}


func _read_document(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"success": false, "error": "FILE_NOT_FOUND"}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"success": false, "error": "FILE_READ_FAILED"}
	if file.get_length() > Codec.MAX_FILE_BYTES:
		file.close()
		return {"success": false, "error": "FILE_TOO_LARGE"}
	var decoded := Codec.decode(file.get_as_text())
	file.close()
	return decoded
