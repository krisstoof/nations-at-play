extends RefCounted

const Codec = preload("res://scripts/save/save_game_codec.gd")
const Validator = preload("res://scripts/save/save_game_validator.gd")
const DEFAULT_DIRECTORY := "user://saves"
const MANUAL_DIRECTORY := "manual"
const AUTOSAVE_DIRECTORY := "autosaves"
const THUMBNAIL_DIRECTORY := "thumbnails"
const MANUAL_SLOTS := ["slot_01", "slot_02", "slot_03"]
const QUICK_SAVE_SLOT := "quicksave"
const AUTOSAVE_LIMIT := 10
const MAX_THUMBNAIL_BYTES := 4 * 1024 * 1024
const THUMBNAIL_SIZE := Vector2i(320, 180)

var directory := DEFAULT_DIRECTORY
var _save_record_cache := {}
var _save_diagnostics_enabled := false
var _last_save_diagnostics := {}


func _init(test_directory: String = "") -> void:
	if not test_directory.is_empty():
		directory = test_directory


func set_save_diagnostics_enabled(enabled: bool) -> void:
	_save_diagnostics_enabled = enabled
	_last_save_diagnostics = {}


func get_last_save_diagnostics() -> Dictionary:
	return _last_save_diagnostics.duplicate(true)


func slot_path(slot: String) -> String:
	if slot not in MANUAL_SLOTS and slot != QUICK_SAVE_SLOT:
		return ""
	return directory.path_join(slot + ".napsave")


func manual_path(save_id: String) -> String:
	if not _is_valid_save_id(save_id):
		return ""
	return directory.path_join(MANUAL_DIRECTORY).path_join(save_id + ".napsave")


func autosave_path(save_id: String) -> String:
	if not _is_valid_save_id(save_id):
		return ""
	return directory.path_join(AUTOSAVE_DIRECTORY).path_join(save_id + ".napsave")


func thumbnail_path(save_id: String) -> String:
	if not _is_valid_save_id(save_id):
		return ""
	return directory.path_join(THUMBNAIL_DIRECTORY).path_join(save_id + ".png")


func save_document(slot: String, document: Dictionary,
		semantic_validator: Callable = Callable()) -> Dictionary:
	var target := slot_path(slot)
	if target.is_empty():
		return {"success": false, "error": "INVALID_SLOT"}
	return save_document_at(target, document, semantic_validator)


func save_manual_document(save_id: String, document: Dictionary,
		semantic_validator: Callable = Callable()) -> Dictionary:
	var target := manual_path(save_id)
	if target.is_empty():
		return {"success": false, "error": "INVALID_SAVE_ID"}
	return save_document_at(target, document, semantic_validator)


func save_document_at(target: String, document: Dictionary,
		semantic_validator: Callable = Callable(), encoded_text: String = "") -> Dictionary:
	if _save_diagnostics_enabled:
		_last_save_diagnostics.clear()
	var repository_started_usec := Time.get_ticks_usec() if _save_diagnostics_enabled else 0
	if not _is_managed_path(target):
		return {"success": false, "error": "INVALID_SAVE_PATH"}
	var stage_started_usec := Time.get_ticks_usec() if _save_diagnostics_enabled else 0
	var encoded := {"success": true, "text": encoded_text} if not encoded_text.is_empty() \
		else Codec.encode(document)
	_record_save_stage("encode", stage_started_usec)
	if not encoded.success:
		return encoded
	var file_size: int = encoded.text.to_utf8_buffer().size()
	var absolute_target := ProjectSettings.globalize_path(target)
	var directory_error := DirAccess.make_dir_recursive_absolute(absolute_target.get_base_dir())
	if directory_error != OK:
		return {"success": false, "error": "FILE_WRITE_FAILED"}
	var temporary := target + ".tmp"
	stage_started_usec = Time.get_ticks_usec() if _save_diagnostics_enabled else 0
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
	_record_save_stage("temporary_write", stage_started_usec)
	stage_started_usec = Time.get_ticks_usec() if _save_diagnostics_enabled else 0
	var verify := _read_document(temporary)
	if not verify.success or not Validator.validate_document(verify.document).success \
			or (not semantic_validator.is_null() and not semantic_validator.call(verify.document)):
		_record_save_stage("temporary_verify", stage_started_usec)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return {"success": false, "error": "FILE_WRITE_FAILED"}
	_record_save_stage("temporary_verify", stage_started_usec)
	var backup := target + ".bak"
	stage_started_usec = Time.get_ticks_usec() if _save_diagnostics_enabled else 0
	var has_valid_backup := false
	if FileAccess.file_exists(backup):
		var backup_candidate := _validated_candidate(backup, {})
		has_valid_backup = backup_candidate.success
	if FileAccess.file_exists(target):
		var previous := _read_document(target)
		if previous.success and Validator.validate_document(previous.document).success \
				and (semantic_validator.is_null() or semantic_validator.call(previous.document)):
			var copy_error := DirAccess.copy_absolute(ProjectSettings.globalize_path(target),
				ProjectSettings.globalize_path(backup))
			if copy_error != OK:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
				return {"success": false, "error": "FILE_WRITE_FAILED"}
			has_valid_backup = true
		var remove_error := DirAccess.remove_absolute(absolute_target)
		if remove_error != OK:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
			return {"success": false, "error": "FILE_WRITE_FAILED"}
	_record_save_stage("backup_check", stage_started_usec)
	stage_started_usec = Time.get_ticks_usec() if _save_diagnostics_enabled else 0
	var rename_error := DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary), absolute_target)
	if rename_error != OK:
		if has_valid_backup:
			DirAccess.copy_absolute(ProjectSettings.globalize_path(backup), absolute_target)
		return {"success": false, "error": "FILE_WRITE_FAILED"}
	# The temp file was decoded and validated above; an atomic rename preserves its bytes.
	var saved_file := FileAccess.open(target, FileAccess.READ)
	var target_is_verified: bool = saved_file != null and saved_file.get_length() == file_size
	if saved_file != null:
		saved_file.close()
	if not target_is_verified:
		DirAccess.remove_absolute(absolute_target)
		if has_valid_backup:
			DirAccess.copy_absolute(ProjectSettings.globalize_path(backup), absolute_target)
		return {"success": false, "error": "FILE_WRITE_FAILED"}
	_record_save_stage("rename_and_path_check", stage_started_usec)
	verify["state"] = "valid"
	verify["metadata"] = verify.document.get("metadata", {}).duplicate(true)
	_invalidate_save_record_cache(target)
	var saved: Dictionary = verify
	_record_save_stage("repository_total", repository_started_usec)
	return saved


func save_autosave_document(document: Dictionary,
		semantic_validator: Callable = Callable(), capacity: int = AUTOSAVE_LIMIT,
		encoded_text: String = "") -> Dictionary:
	var metadata: Dictionary = document.get("metadata", {})
	var save_id := str(metadata.get("save_id", ""))
	var target := autosave_path(save_id)
	if target.is_empty():
		return {"success": false, "error": "INVALID_SAVE_ID"}
	var saved := save_document_at(target, document, semantic_validator, encoded_text)
	if not saved.success:
		return saved
	if not FileAccess.file_exists(target + ".bak"):
		var info := {"path": target, "kind": "autosave", "source": "", "source_priority": 3}
		var backup := {"success": false, "state": "missing", "metadata": {}}
		var record := _save_record_from_candidates(info, saved, backup)
		if not record.is_empty():
			_save_record_cache[target] = {"signature": _save_family_signature(target),
				"record": record.duplicate(true)}
	var rotation_started_usec := Time.get_ticks_usec() if _save_diagnostics_enabled else 0
	var rotation := _rotate_autosaves(maxi(1, capacity), save_id)
	_record_save_stage("rotation", rotation_started_usec)
	saved["rotation_warning"] = rotation.get("warning", "")
	return saved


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
	return read_path_candidates(target, expected_compatibility)


func read_path_candidates(target: String, expected_compatibility: Dictionary = {}) -> Dictionary:
	if not _is_managed_path(target):
		return {"success": false, "error": "INVALID_SAVE_PATH"}
	return {"success": true,
		"main": _validated_candidate(target, expected_compatibility),
		"backup": _validated_candidate(target + ".bak", expected_compatibility)}


func slot_metadata(slot: String) -> Dictionary:
	var candidates := read_slot_candidates(slot)
	if not candidates.success:
		return {"available": false, "main_state": "invalid_slot", "backup_state": "missing"}
	return _metadata_from_candidates(candidates.main, candidates.backup)


func list_saves(kind_filter: String = "") -> Array[Dictionary]:
	var by_id := {}
	for info in _candidate_path_infos():
		var record := _save_record(info)
		if record.is_empty() or (not kind_filter.is_empty() and record.kind != kind_filter):
			continue
		var save_id: String = record.save_id
		if not by_id.has(save_id) or _prefer_record(record, by_id[save_id]):
			by_id[save_id] = record
		elif by_id[save_id].get("backup_available", false) == false and record.get("backup_available", false):
			by_id[save_id]["backup_available"] = true
	var records: Array[Dictionary] = []
	for record in by_id.values():
		records.append(record)
	records.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		return _is_record_newer(left, right)
	)
	return records


func find_save(save_id: String) -> Dictionary:
	if save_id.is_empty():
		return {}
	for record in list_saves():
		if record.save_id == save_id:
			return record.duplicate(true)
	return {}


func delete_save(save_id: String) -> Dictionary:
	var record := find_save(save_id)
	if record.is_empty():
		return {"success": false, "error": "FILE_NOT_FOUND"}
	var paths := _paths_for_save_id(save_id)
	if paths.is_empty():
		paths.append(str(record.path))
	for path in paths:
		var removed := _delete_path_family(path)
		if not removed.success:
			return removed
	var thumbnail := thumbnail_path(save_id)
	if not thumbnail.is_empty() and FileAccess.file_exists(thumbnail):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(thumbnail))
	return {"success": true, "save_id": save_id}


func save_thumbnail(save_id: String, image: Image) -> bool:
	if not _is_valid_save_id(save_id) or image == null or image.is_empty():
		return false
	var target := thumbnail_path(save_id)
	var absolute_target := ProjectSettings.globalize_path(target)
	if DirAccess.make_dir_recursive_absolute(absolute_target.get_base_dir()) != OK:
		return false
	var thumbnail := image.duplicate()
	thumbnail.resize(THUMBNAIL_SIZE.x, THUMBNAIL_SIZE.y, Image.INTERPOLATE_LANCZOS)
	var temporary := absolute_target + ".tmp.png"
	if thumbnail.save_png(temporary) != OK:
		return false
	if FileAccess.file_exists(target):
		if DirAccess.remove_absolute(absolute_target) != OK:
			DirAccess.remove_absolute(temporary)
			return false
	return DirAccess.rename_absolute(temporary, absolute_target) == OK


func load_thumbnail(save_id: String) -> Image:
	for thumbnail_id in _thumbnail_id_candidates(save_id):
		var target := thumbnail_path(thumbnail_id)
		if target.is_empty() or not FileAccess.file_exists(target):
			continue
		var file := FileAccess.open(target, FileAccess.READ)
		if file == null:
			continue
		var too_large := file.get_length() > MAX_THUMBNAIL_BYTES
		file.close()
		if too_large:
			continue
		var image := Image.load_from_file(ProjectSettings.globalize_path(target))
		if image != null and not image.is_empty():
			return image
	return null


func _thumbnail_id_candidates(save_id: String) -> Array[String]:
	var candidate_ids: Array[String] = [save_id]
	if not save_id.begins_with("legacy-"):
		return candidate_ids
	var record := find_save(save_id)
	if record.is_empty() or not str(record.get("source", "")).begins_with("legacy"):
		return candidate_ids
	var legacy_slot := str(record.get("legacy_slot", ""))
	if not legacy_slot.is_empty():
		candidate_ids.append(legacy_slot)
	elif record.get("source", "") == "legacy_quicksave":
		candidate_ids.append(QUICK_SAVE_SLOT)
	var metadata: Dictionary = record.get("metadata", {})
	var embedded_id := str(metadata.get("save_id", ""))
	if _is_valid_save_id(embedded_id):
		candidate_ids.append(embedded_id)
	var unique_ids: Array[String] = []
	for candidate_id in candidate_ids:
		if _is_valid_save_id(candidate_id) and candidate_id not in unique_ids:
			unique_ids.append(candidate_id)
	return unique_ids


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


func _metadata_from_candidates(main: Dictionary, backup: Dictionary) -> Dictionary:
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


func _save_record(info: Dictionary) -> Dictionary:
	var path: String = info.path
	# A SHA-256 signature lets the catalog reuse validation only while both files are unchanged.
	var signature := _save_family_signature(path)
	var cached: Dictionary = _save_record_cache.get(path, {})
	if not cached.is_empty() and not signature.contains("unavailable:") \
			and str(cached.get("signature", "")) == signature:
		return cached.get("record", {}).duplicate(true)
	var main := _validated_candidate(path, {})
	var backup := _validated_candidate(path + ".bak", {})
	var record := _save_record_from_candidates(info, main, backup)
	if record.is_empty():
		_save_record_cache.erase(path)
		return {}
	if not signature.contains("unavailable:"):
		_save_record_cache[path] = {"signature": signature, "record": record.duplicate(true)}
	return record


func _save_record_from_candidates(info: Dictionary, main: Dictionary, backup: Dictionary) -> Dictionary:
	var path: String = info.path
	var main_valid: bool = main.get("success", false)
	var backup_valid: bool = backup.get("success", false)
	if not main_valid and not backup_valid and main.get("state") == "missing" \
			and backup.get("state") == "missing":
		return {}
	var chosen: Dictionary = main if main_valid else backup
	var metadata: Dictionary = chosen.get("metadata", {})
	if metadata.is_empty():
		metadata = _read_untrusted_metadata(path)
	var fallback_id: String = info.get("legacy_slot", "")
	if fallback_id.is_empty():
		fallback_id = path.get_file().trim_suffix(".napsave")
	var legacy_slot := str(info.get("legacy_slot", ""))
	var save_id := str(metadata.get("save_id", fallback_id))
	if not legacy_slot.is_empty():
		save_id = "legacy-" + legacy_slot
	elif info.get("source", "") == "legacy_quicksave":
		save_id = "legacy-quicksave"
	if save_id.is_empty():
		return {}
	var display_name := str(metadata.get("save_name", ""))
	if display_name.is_empty():
		display_name = str(SLOT_NAMES.get(info.get("legacy_slot", ""), "Uszkodzony zapis"))
	var backup_metadata: Dictionary = backup.get("metadata", {})
	return {"save_id": save_id, "save_name": display_name,
		"kind": info.kind, "path": path, "legacy_slot": info.get("legacy_slot", ""),
		"source": info.get("source", ""), "available": main_valid or backup_valid,
		"main_state": main.get("state", "missing"), "backup_state": backup.get("state", "missing"),
		"backup_available": backup_valid, "recovery_available": not main_valid and backup_valid,
		"corrupt": not main_valid and main.get("state") in ["corrupt", "invalid"],
		"error": main.get("error", ""), "metadata": metadata.duplicate(true),
		"backup_metadata": backup_metadata.duplicate(true),
		"country_id": str(metadata.get("country_id", "")),
		"game_date": str(metadata.get("game_date", "")),
		"app_version": str(metadata.get("app_version", "unknown")),
		"format_version": metadata.get("format_version", 1),
		"created_utc": str(metadata.get("created_utc", "")),
		"modified_utc": str(metadata.get("modified_utc", "")),
		"modified_utc_usec": _metadata_modified_utc_usec(metadata),
		"thumbnail_path": thumbnail_path(save_id),
		"source_priority": int(info.get("source_priority", 0))}


func _save_family_signature(path: String) -> String:
	return _save_file_signature(path) + "|" + _save_file_signature(path + ".bak")


func _save_file_signature(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "missing"
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "unavailable:open"
	var size := file.get_length()
	file.close()
	var digest := FileAccess.get_sha256(path)
	return "unavailable:hash" if digest.is_empty() else "%d:%s" % [size, digest]


func _invalidate_save_record_cache(path: String) -> void:
	_save_record_cache.erase(path)


func _record_save_stage(stage: String, started_usec: int) -> void:
	if _save_diagnostics_enabled:
		_last_save_diagnostics[stage] = Time.get_ticks_usec() - started_usec


func _candidate_path_infos() -> Array[Dictionary]:
	var infos: Array[Dictionary] = []
	_append_directory_files(infos, directory.path_join(MANUAL_DIRECTORY), "manual", 4)
	_append_directory_files(infos, directory.path_join(AUTOSAVE_DIRECTORY), "autosave", 3)
	var quick_path := slot_path(QUICK_SAVE_SLOT)
	if _save_family_exists(quick_path):
		infos.append({"path": quick_path, "kind": "quick", "source": "legacy_quicksave",
			"source_priority": 2})
	for slot in MANUAL_SLOTS:
		var legacy_path := slot_path(slot)
		if _save_family_exists(legacy_path):
			infos.append({"path": legacy_path, "kind": "manual", "legacy_slot": slot,
				"source": "legacy_slot", "source_priority": 1})
	return infos


func _append_directory_files(infos: Array[Dictionary], subdirectory: String,
		kind: String, source_priority: int) -> void:
	var absolute_directory := ProjectSettings.globalize_path(subdirectory)
	if not DirAccess.dir_exists_absolute(absolute_directory):
		return
	var filenames := DirAccess.get_files_at(absolute_directory)
	filenames.sort()
	var seen_paths := {}
	for filename in filenames:
		var save_filename := filename
		if filename.ends_with(".napsave.bak"):
			save_filename = filename.trim_suffix(".bak")
		elif not filename.ends_with(".napsave"):
			continue
		var save_path := subdirectory.path_join(save_filename)
		if seen_paths.has(save_path):
			continue
		seen_paths[save_path] = true
		infos.append({"path": save_path, "kind": kind,
			"source": kind, "source_priority": source_priority})


func _save_family_exists(path: String) -> bool:
	return not path.is_empty() and (FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak"))


func _read_untrusted_metadata(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > Codec.MAX_FILE_BYTES:
		if file != null:
			file.close()
		return {}
	var parser := JSON.new()
	var parse_error: Error = parser.parse(file.get_as_text())
	file.close()
	if parse_error != OK:
		return {}
	var parsed: Variant = parser.data
	if not parsed is Dictionary or not parsed.get("metadata") is Dictionary:
		return {}
	return parsed.metadata


func _prefer_record(candidate: Dictionary, current: Dictionary) -> bool:
	if _is_record_newer(candidate, current):
		return true
	if _is_record_newer(current, candidate):
		return false
	return int(candidate.get("source_priority", 0)) > int(current.get("source_priority", 0))


func _is_record_newer(left: Dictionary, right: Dictionary) -> bool:
	var left_date := str(left.get("modified_utc", ""))
	var right_date := str(right.get("modified_utc", ""))
	if left_date != right_date:
		return left_date > right_date
	var left_usec := str(left.get("modified_utc_usec", ""))
	var right_usec := str(right.get("modified_utc_usec", ""))
	if left_usec != right_usec:
		if left_usec.is_empty():
			return false
		if right_usec.is_empty():
			return true
		return left_usec > right_usec
	return str(left.get("save_id", "")) < str(right.get("save_id", ""))


func _metadata_modified_utc_usec(metadata: Dictionary) -> String:
	var value: Variant = metadata.get("modified_utc_usec", "")
	if not Validator.is_valid_modified_utc_usec(value):
		return ""
	return value


func _rotate_autosaves(capacity: int, newest_id: String) -> Dictionary:
	var autosaves := list_saves("autosave")
	autosaves = autosaves.filter(func(record: Dictionary) -> bool:
		return record.get("available", false) and not record.get("recovery_available", false)
	)
	while autosaves.size() > capacity:
		var oldest_index := -1
		for index in autosaves.size():
			if autosaves[index].save_id == newest_id:
				continue
			if oldest_index < 0 or _is_record_newer(autosaves[oldest_index], autosaves[index]):
				oldest_index = index
		if oldest_index < 0:
			break
		var oldest: Dictionary = autosaves[oldest_index]
		var removed := _delete_path_family(str(oldest.path))
		if not removed.success:
			return {"warning": "FILE_WRITE_FAILED"}
		if not _delete_thumbnail(str(oldest.save_id)):
			return {"warning": "FILE_WRITE_FAILED"}
		autosaves.remove_at(oldest_index)
	return {"warning": ""}


func _paths_for_save_id(save_id: String) -> Array[String]:
	var paths: Array[String] = []
	for info in _candidate_path_infos():
		var path: String = info.path
		var main := _read_document(path)
		var backup := _read_document(path + ".bak")
		var matches: bool = (bool(main.get("success", false)) \
			and str(main.document.get("metadata", {}).get("save_id", "")) == save_id) \
			or (bool(backup.get("success", false)) \
			and str(backup.document.get("metadata", {}).get("save_id", "")) == save_id)
		if not matches and info.get("legacy_slot", "") != "":
			matches = "legacy-" + str(info.legacy_slot) == save_id
		if not matches and info.get("source", "") == "legacy_quicksave":
			matches = save_id == "legacy-quicksave"
		if matches:
			paths.append(path)
	return paths


func _delete_path_family(path: String) -> Dictionary:
	if not _is_managed_path(path):
		return {"success": false, "error": "INVALID_SAVE_PATH"}
	var backup := path + ".bak"
	if FileAccess.file_exists(backup):
		var backup_error := DirAccess.remove_absolute(ProjectSettings.globalize_path(backup))
		if backup_error != OK:
			return {"success": false, "error": "FILE_WRITE_FAILED"}
	if FileAccess.file_exists(path):
		var remove_error := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		if remove_error != OK:
			return {"success": false, "error": "FILE_WRITE_FAILED"}
	_invalidate_save_record_cache(path)
	return {"success": true}


func _delete_thumbnail(save_id: String) -> bool:
	var thumbnail := thumbnail_path(save_id)
	if thumbnail.is_empty() or not FileAccess.file_exists(thumbnail):
		return true
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(thumbnail)) == OK


func _is_managed_path(path: String) -> bool:
	if path.is_empty():
		return false
	var root := ProjectSettings.globalize_path(directory).replace("\\", "/").trim_suffix("/")
	var absolute := ProjectSettings.globalize_path(path).replace("\\", "/")
	return absolute.begins_with(root + "/")


func _is_valid_save_id(save_id: String) -> bool:
	if save_id.is_empty() or save_id.length() > 128:
		return false
	for index in save_id.length():
		var code := save_id.unicode_at(index)
		if not ((code >= 48 and code <= 57) or (code >= 65 and code <= 90) \
				or (code >= 97 and code <= 122) or code == 45 or code == 95):
			return false
	return true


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


const SLOT_NAMES := {"slot_01": "Zapis ręczny 1", "slot_02": "Zapis ręczny 2",
	"slot_03": "Zapis ręczny 3", "quicksave": "Szybki zapis"}
