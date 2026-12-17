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


func save_document(slot: String, document: Dictionary) -> Dictionary:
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
	if not verify.success or not Validator.validate_document(verify.document).success:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return {"success": false, "error": "FILE_WRITE_FAILED"}
	var backup := target + ".bak"
	if FileAccess.file_exists(target):
		var previous := _read_document(target)
		if previous.success and Validator.validate_document(previous.document).success:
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
	var target := slot_path(slot)
	if target.is_empty():
		return {"success": false, "error": "INVALID_SLOT"}
	var result := _read_document(target)
	if result.success:
		var valid := Validator.validate_document(result.document, expected_compatibility)
		if valid.success:
			return result
		result = valid
	var backup := _read_document(target + ".bak")
	if backup.success:
		var backup_valid := Validator.validate_document(backup.document, expected_compatibility)
		if backup_valid.success:
			backup["backup_available"] = true
			return backup
	return result


func slot_metadata(slot: String) -> Dictionary:
	var target := slot_path(slot)
	if target.is_empty() or not FileAccess.file_exists(target):
		return {"available": false}
	var result := _read_document(target)
	if not result.success:
		return {"available": false, "corrupt": true, "error": result.error}
	return {"available": true, "metadata": result.document.get("metadata", {}).duplicate(true)}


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
