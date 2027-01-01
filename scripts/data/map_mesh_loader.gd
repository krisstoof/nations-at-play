extends RefCounted

const MapDataLoader = preload("res://scripts/data/map_data_loader.gd")

var _regions := {}
var _base_adm0_regions := {}
var _loaded_adm1_countries := {}
var _data_directory := ""
var _error := ""
var _source_hash := ""
var _load_timing_ms := {"file_io_ms": 0.0, "json_parse_ms": 0.0, "mesh_buffer_decode_ms": 0.0}
var _last_adm1_load_diagnostics := {}


func get_region_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_regions.keys())
	ids.sort()
	return ids


func get_region_mesh_data(id: String) -> Array:
	return _regions.get(id, []).duplicate(true)


func get_base_adm0_mesh_data(country_id: String) -> Array:
	return _base_adm0_regions.get("ADM0-" + country_id, []).duplicate(true)


func get_last_error() -> String:
	return _error


func get_load_timing_diagnostics() -> Dictionary:
	return _load_timing_ms.duplicate()


func get_last_adm1_load_diagnostics() -> Dictionary:
	return _last_adm1_load_diagnostics.duplicate(true)


func _add_load_timing(key: String, started_usec: int) -> void:
	_load_timing_ms[key] = float(_load_timing_ms.get(key, 0.0)) \
		+ float(Time.get_ticks_usec() - started_usec) / 1000.0


func _file_sha256(file_path: String) -> String:
	var started_usec := Time.get_ticks_usec()
	var digest := FileAccess.get_sha256(file_path)
	_add_load_timing("file_io_ms", started_usec)
	return digest


func matches(data: MapDataLoader) -> bool:
	return not _source_hash.is_empty() and _source_hash == data.get_metadata().get("source_geometry_sha256")


func is_adm1_country_loaded(country_id: String) -> bool:
	return _loaded_adm1_countries.has(country_id)


func load_adm1_country(country_id: String, data: MapDataLoader) -> Error:
	if is_adm1_country_loaded(country_id):
		return OK
	if data == null or not data.is_adm1_country_loaded(country_id):
		_error = "ADM1 geometry is not ready for " + country_id
		return ERR_UNAVAILABLE
	if _data_directory.is_empty() or not data.get_adm1_geometry_resources().has(country_id):
		_error = "ADM1 mesh resource is unavailable for " + country_id
		data.fallback_country_to_adm0(country_id, "mesh resource is unavailable")
		return ERR_UNAVAILABLE
	var resource: Dictionary = data.get_adm1_geometry_resources()[country_id]
	var started_usec := Time.get_ticks_usec()
	var timing_before := _load_timing_ms.duplicate()
	var loaded := _load_adm1_country_mesh(country_id, resource, data, _data_directory)
	if not loaded.get("success", false):
		_error = str(loaded.get("error", "ADM1 mesh geometry is invalid"))
		data.fallback_country_to_adm0(country_id, _error)
		return ERR_INVALID_DATA
	if not _regions.has("ADM0-" + country_id):
		_error = "Base ADM0 mesh is missing for " + country_id
		data.fallback_country_to_adm0(country_id, _error)
		return ERR_INVALID_DATA
	if not _base_adm0_regions.has("ADM0-" + country_id):
		_base_adm0_regions["ADM0-" + country_id] = _regions["ADM0-" + country_id]
	_regions.erase("ADM0-" + country_id)
	_regions.merge(loaded.regions, true)
	_loaded_adm1_countries[country_id] = true
	var elapsed_ms := float(Time.get_ticks_usec() - started_usec) / 1000.0
	var file_io_ms := float(_load_timing_ms.file_io_ms - timing_before.file_io_ms)
	var json_parse_ms := float(_load_timing_ms.json_parse_ms - timing_before.json_parse_ms)
	var buffer_decode_ms := float(_load_timing_ms.mesh_buffer_decode_ms - timing_before.mesh_buffer_decode_ms)
	_last_adm1_load_diagnostics = {"country_id": country_id,
		"adm1_mesh_file_io_ms": file_io_ms,
		"adm1_mesh_decode_ms": json_parse_ms + buffer_decode_ms,
		"adm1_mesh_json_parse_ms": json_parse_ms,
		"adm1_mesh_buffer_decode_ms": buffer_decode_ms,
		"adm1_mesh_validation_ms": maxf(0.0, elapsed_ms - file_io_ms - json_parse_ms - buffer_decode_ms)}
	_error = ""
	return OK


func can_install_adm1_stream_payload(country_id: String, data: MapDataLoader,
		payload: Dictionary) -> bool:
	if data == null or not data.is_adm1_country_loaded(country_id) \
			or is_adm1_country_loaded(country_id) or not payload.get("mesh_regions") is Dictionary:
		return false
	var resource: Dictionary = data.get_adm1_geometry_resources().get(country_id, {})
	var expected_ids: Array = resource.get("region_ids", [])
	var regions: Dictionary = payload.mesh_regions
	if expected_ids.is_empty() or regions.size() != expected_ids.size() \
			or not _regions.has("ADM0-" + country_id) \
			or not _base_adm0_regions.has("ADM0-" + country_id):
		return false
	for region_id in expected_ids:
		var buffers: Variant = regions.get(region_id)
		if not buffers is Array or buffers.size() != data.get_component_count(str(region_id)):
			return false
		for component in buffers:
			if not component is Array or component.is_empty():
				return false
	return true


func install_adm1_stream_payload(country_id: String, data: MapDataLoader,
		payload: Dictionary) -> Error:
	if not can_install_adm1_stream_payload(country_id, data, payload):
		return ERR_INVALID_DATA
	_regions.erase("ADM0-" + country_id)
	_regions.merge(payload.mesh_regions, true)
	_loaded_adm1_countries[country_id] = true
	return OK


func unload_adm1_country(country_id: String) -> bool:
	if not is_adm1_country_loaded(country_id):
		return false
	var base_id := "ADM0-" + country_id
	if not _base_adm0_regions.has(base_id):
		return false
	var region_ids: Array[String] = []
	for region_id in _regions.keys():
		if str(region_id).begins_with(country_id + "-ADM1-"):
			region_ids.append(str(region_id))
	for region_id in region_ids:
		_regions.erase(region_id)
	_regions[base_id] = _base_adm0_regions[base_id]
	_loaded_adm1_countries.erase(country_id)
	return true


func _load_adm1_country_mesh(country_id: String, resource: Dictionary,
		data: MapDataLoader, path: String) -> Dictionary:
	var mesh_path := path.path_join(str(resource.get("mesh_file", "")))
	var expected_mesh_hash: String = str(resource.get("mesh_sha256", ""))
	var valid := _valid_digest(expected_mesh_hash) \
		and _file_sha256(mesh_path) == expected_mesh_hash
	var country_root: Dictionary = {}
	if valid:
		country_root = _read_mesh_json(mesh_path)
		valid = not country_root.is_empty() and _header(country_root, data.get_metadata()) \
			and country_root.get("country_id") == country_id \
			and country_root.get("country_geometry_sha256") == resource.get("geometry_sha256")
	if not valid:
		return {"success": false, "error": "mesh file is missing, corrupt or has a checksum mismatch"}
	var ids: Array = resource.get("region_ids", [])
	if not country_root.get("regions") is Array or country_root.regions.size() != ids.size():
		return {"success": false, "error": "mesh region index differs from geometry"}
	var country_pending := {}
	for row in country_root.regions:
		if not row is Dictionary or not row.get("region_id") is String \
				or not ids.has(row.region_id) or country_pending.has(row.region_id) \
				or data.get_component_count(row.region_id) == 0 or not row.get("components") is Array:
			return {"success": false, "error": "mesh geometry is invalid"}
		var component_count := data.get_component_count(row.region_id)
		if row.components.size() != component_count:
			return {"success": false, "error": "mesh component index differs from geometry"}
		var parts := []
		for part in row.components:
			if not part is Dictionary or not _integer(part.get("component_index"), component_count) \
					or int(part.component_index) != parts.size():
				return {"success": false, "error": "mesh component index is invalid"}
			var buffers := _decode_component(part)
			if buffers.is_empty():
				return {"success": false, "error": "mesh component is invalid"}
			parts.append(buffers)
		country_pending[row.region_id] = parts
	if country_pending.size() != ids.size():
		return {"success": false, "error": "mesh region set is incomplete"}
	country_root["regions"].clear()
	return {"success": true, "regions": country_pending}


func _finite(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(value)


func _integer(value: Variant, limit: int) -> bool:
	return _finite(value) and value >= 0 and value < limit and value == floor(value)


func _header(root: Dictionary, metadata: Dictionary) -> bool:
	if not _finite(root.get("mesh_schema_version")) or root.mesh_schema_version != 1:
		return false
	for field in MapDataLoader.PROVENANCE + ["projected_crs", "meters_per_map_unit",
			"origin_easting_m", "origin_northing_m", "map_bounds", "source_geometry_sha256"]:
		var key: String = "geometry_schema_version" if field == "schema_version" else field
		if not root.has(key) or not metadata.has(field):
			return false
		if typeof(root[key]) != typeof(metadata[field]) or root[key] != metadata[field]:
			return false
	return true


func _valid_digest(value: Variant) -> bool:
	return value is String and value.length() == 64 and value.is_valid_hex_number(false) \
		and value[0] not in ["+", "-"]


func _read_mesh_json(file_path: String) -> Dictionary:
	var io_started_usec := Time.get_ticks_usec()
	var file := FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		_add_load_timing("file_io_ms", io_started_usec)
		return {}
	var contents := file.get_as_text()
	_add_load_timing("file_io_ms", io_started_usec)
	var parser := JSON.new()
	var parse_started_usec := Time.get_ticks_usec()
	var parse_error := parser.parse(contents)
	_add_load_timing("json_parse_ms", parse_started_usec)
	if parse_error != OK or not parser.data is Dictionary:
		return {}
	return parser.data


func _decode_component(part: Dictionary) -> Array:
	var started_usec := Time.get_ticks_usec()
	var buffers := _component(part)
	_add_load_timing("mesh_buffer_decode_ms", started_usec)
	return buffers


func _component(part: Dictionary) -> Array:
	if not part.get("vertices") is Array or not part.get("indices") is Array:
		return []
	var xy: Array = part.vertices
	var indices: Array = part.indices
	if xy.size() < 6 or xy.size() % 2 or indices.is_empty() or indices.size() % 3:
		return []
	for value in xy:
		if not _finite(value):
			return []
	var batches: Variant = part.get("batches", [{"origin": [0, 0], "index_count": indices.size()}])
	if not batches is Array:
		return []
	var buffers := []
	var start := 0
	for batch in batches:
		if not batch is Dictionary or not batch.get("origin") is Array or batch.origin.size() != 2:
			return []
		if not _finite(batch.origin[0]) or not _finite(batch.origin[1]):
			return []
		var origin := Vector2(batch.origin[0], batch.origin[1])
		if not origin.is_finite() or not _integer(batch.get("index_count"), indices.size() - start + 1):
			return []
		var count := int(batch.index_count)
		if count == 0 or count % 3:
			return []
		var vertices := PackedVector2Array()
		var local := PackedInt32Array()
		local.resize(count)
		var remap := PackedInt32Array()
		remap.resize(xy.size() >> 1)
		remap.fill(-1)
		for i in count:
			var raw: Variant = indices[start + i]
			if not _integer(raw, xy.size() >> 1):
				return []
			var idx := int(raw)
			if remap[idx] == -1:
				# Subtract in double precision before the conversion to Vector2.
				var point := Vector2(xy[2*idx] - origin.x, xy[2*idx+1] - origin.y)
				if not point.is_finite():
					return []
				remap[idx] = vertices.size()
				vertices.append(point)
			local[i] = remap[idx]
		for i in range(0, count, 3):
			var a := vertices[local[i]]
			var b := vertices[local[i+1]]
			var c := vertices[local[i+2]]
			var area := (b - a).cross(c - a)
			if not is_finite(area) or area <= 0:
				return []
		buffers.append({"vertices": vertices, "indices": local, "origin": origin})
		start += count
	return buffers if start == indices.size() else []


func load_from_directory(path: String, data: MapDataLoader) -> Error:
	_load_timing_ms = {"file_io_ms": 0.0, "json_parse_ms": 0.0, "mesh_buffer_decode_ms": 0.0}
	_base_adm0_regions.clear()
	_loaded_adm1_countries.clear()
	_data_directory = path
	_error = "Brak map_meshes.json. Uruchom python tools/gis/import_prg.py --download"
	var io_started_usec := Time.get_ticks_usec()
	var file := FileAccess.open(path.path_join("map_meshes.json"), FileAccess.READ)
	if file == null:
		_add_load_timing("file_io_ms", io_started_usec)
		return ERR_FILE_CANT_READ
	var contents := file.get_as_text()
	_add_load_timing("file_io_ms", io_started_usec)
	var json := JSON.new()
	_error = "Nieprawidłowy plik map_meshes.json"
	var parse_started_usec := Time.get_ticks_usec()
	var parse_error := json.parse(contents)
	_add_load_timing("json_parse_ms", parse_started_usec)
	if parse_error != OK or not json.data is Dictionary:
		return ERR_PARSE_ERROR
	var root: Dictionary = json.data
	_error = "Niezgodna wersja lub suma kontrolna geometrii mapy"
	if data == null or not _header(root, data.get_metadata()):
		return ERR_INVALID_DATA
	if root.source_geometry_sha256 != _file_sha256(path.path_join("map_geometry.json")):
		return ERR_INVALID_DATA
	_error = "Niekompletny zestaw regionów"
	if not root.get("regions") is Array or root.regions.size() != data.get_base_region_ids().size():
		return ERR_INVALID_DATA
	var pending := {}
	for row in root.regions:
		if not row is Dictionary or not row.get("region_id") is String or not row.get("components") is Array:
			return ERR_INVALID_DATA
		var id: String = row.region_id
		var base_count := data.get_base_component_count(id)
		_error = "Nieprawidłowa siatka regionu " + id
		if pending.has(id) or base_count == 0 or row.components.size() != base_count:
			return ERR_INVALID_DATA
		var parts := []
		for part in row.components:
			if not part is Dictionary or not _integer(part.get("component_index"), base_count):
				return ERR_INVALID_DATA
			if int(part.component_index) != parts.size():
				return ERR_INVALID_DATA
			var buffers := _decode_component(part)
			if buffers.is_empty():
				return ERR_INVALID_DATA
			parts.append(buffers)
		pending[id] = parts
		# The validated packed buffers own all the values needed at runtime.
		row.erase("components")
	for id in pending:
		if str(id).begins_with("ADM0-"):
			_base_adm0_regions[str(id)] = pending[id]
	var adm1_resources := data.get_adm1_geometry_resources()
	for country_id in adm1_resources:
		if not data.is_adm1_country_loaded(str(country_id)):
			continue
		var resource: Dictionary = adm1_resources[country_id]
		var loaded := _load_adm1_country_mesh(str(country_id), resource, data, path)
		if not loaded.get("success", false):
			data.fallback_country_to_adm0(str(country_id), str(loaded.get("error", "mesh geometry is invalid")))
			continue
		pending.erase("ADM0-" + country_id)
		pending.merge(loaded.regions, true)
		_loaded_adm1_countries[str(country_id)] = true
	if pending.size() != data.get_region_ids().size():
		_error = "Incomplete region mesh set after loading country resources"
		return ERR_INVALID_DATA
	for id in data.get_region_ids():
		if not pending.has(id):
			_error = "Missing mesh for region " + id
			return ERR_INVALID_DATA
	_regions = pending
	_source_hash = root.source_geometry_sha256
	_error = ""
	return OK
