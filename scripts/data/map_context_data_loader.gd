extends RefCounted

const MapDataLoader = preload("res://scripts/data/map_data_loader.gd")
const CONTEXT_DATASET := "natural-earth-context-land-5.1.1"

var _components: Array[Dictionary] = []
var _camera_bounds := Rect2()
var _metadata := {}
var _error := ""
var _load_timing_ms := {"file_io_ms": 0.0, "json_parse_ms": 0.0, "mesh_buffer_decode_ms": 0.0}


func get_camera_bounds() -> Rect2:
	return _camera_bounds


func get_components() -> Array[Dictionary]:
	return _components


func get_metadata() -> Dictionary:
	return _metadata.duplicate(true)


func get_last_error() -> String:
	return _error


func get_load_timing_diagnostics() -> Dictionary:
	return _load_timing_ms.duplicate()


func _add_load_timing(key: String, started_usec: int) -> void:
	_load_timing_ms[key] = float(_load_timing_ms.get(key, 0.0)) \
		+ float(Time.get_ticks_usec() - started_usec) / 1000.0


func _file_sha256(file_path: String) -> String:
	var started_usec := Time.get_ticks_usec()
	var digest := FileAccess.get_sha256(file_path)
	_add_load_timing("file_io_ms", started_usec)
	return digest


func _finite(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))


func _integer(value: Variant, limit: int) -> bool:
	return _finite(value) and value >= 0 and value < limit and value == floor(value)


func _read_component(component: Dictionary) -> Array[Dictionary]:
	if not component.get("vertices") is Array or not component.get("indices") is Array:
		return []
	var xy: Array = component.vertices
	var indices: Array = component.indices
	if xy.size() < 6 or xy.size() % 2 != 0 or indices.is_empty() or indices.size() % 3 != 0:
		return []
	for value in xy:
		if not _finite(value):
			return []
	var batches: Variant = component.get("batches")
	if not batches is Array or batches.is_empty():
		return []
	var buffers: Array[Dictionary] = []
	var start := 0
	for batch in batches:
		if not batch is Dictionary or not batch.get("origin") is Array or batch.origin.size() != 2:
			return []
		if not _finite(batch.origin[0]) or not _finite(batch.origin[1]) \
				or not _integer(batch.get("index_count"), indices.size() - start + 1):
			return []
		var count := int(batch.index_count)
		if count == 0 or count % 3 or start + count > indices.size():
			return []
		var origin := Vector2(float(batch.origin[0]), float(batch.origin[1]))
		var vertices := PackedVector2Array()
		var local_indices := PackedInt32Array()
		local_indices.resize(count)
		var remap := {}
		for i in count:
			var raw: Variant = indices[start + i]
			if not _integer(raw, xy.size() >> 1):
				return []
			var index := int(raw)
			if not remap.has(index):
				var point := Vector2(float(xy[index * 2]) - origin.x,
					float(xy[index * 2 + 1]) - origin.y)
				if not point.is_finite():
					return []
				remap[index] = vertices.size()
				vertices.append(point)
			local_indices[i] = remap[index]
		for i in range(0, count, 3):
			var area := (vertices[local_indices[i + 1]] - vertices[local_indices[i]]) \
				.cross(vertices[local_indices[i + 2]] - vertices[local_indices[i]])
			if not is_finite(area) or area <= 0.0:
				return []
		buffers.append({"origin": origin, "vertices": vertices, "indices": local_indices})
		start += count
	return buffers if start == indices.size() else []


func load_from_directory(path: String, data: MapDataLoader) -> Error:
	_load_timing_ms = {"file_io_ms": 0.0, "json_parse_ms": 0.0, "mesh_buffer_decode_ms": 0.0}
	_components.clear()
	_camera_bounds = Rect2()
	_metadata.clear()
	_error = "Missing map_context_meshes.json"
	var file_path := path.path_join("map_context_meshes.json")
	var io_started_usec := Time.get_ticks_usec()
	var file := FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		_add_load_timing("file_io_ms", io_started_usec)
		return ERR_FILE_CANT_READ
	var contents := file.get_as_text()
	_add_load_timing("file_io_ms", io_started_usec)
	var parser := JSON.new()
	_error = "Invalid map_context_meshes.json"
	var parse_started_usec := Time.get_ticks_usec()
	var parse_error := parser.parse(contents)
	_add_load_timing("json_parse_ms", parse_started_usec)
	if parse_error != OK or not parser.data is Dictionary:
		return ERR_PARSE_ERROR
	var root: Dictionary = parser.data
	_error = "Context mesh provenance does not match the active map"
	if data == null or root.get("schema_version") != 1 \
			or root.get("dataset_id") != CONTEXT_DATASET \
			or root.get("source_crs") != "EPSG:4326" \
			or root.get("projected_crs") != data.get_metadata().get("projected_crs") \
			or root.get("meters_per_map_unit") != data.get_metadata().get("meters_per_map_unit") \
			or root.get("origin_easting_m") != data.get_metadata().get("origin_easting_m") \
			or root.get("origin_northing_m") != data.get_metadata().get("origin_northing_m") \
			or root.get("active_geometry_sha256") != data.get_metadata().get("source_geometry_sha256") \
			or root.get("active_geometry_sha256") != _file_sha256(path.path_join("map_geometry.json")):
		return ERR_INVALID_DATA
	var source_hash: Variant = root.get("source_archive_sha256")
	if not source_hash is String or source_hash.length() != 64:
		_error = "Invalid Natural Earth context SHA-256"
		return ERR_INVALID_DATA
	for character in source_hash:
		if not "0123456789abcdef".contains(character):
			_error = "Invalid Natural Earth context SHA-256"
			return ERR_INVALID_DATA
	var manifest_io_started_usec := Time.get_ticks_usec()
	var manifest_file := FileAccess.open(path.path_join("source/natural-earth-context/manifest.json"),
		FileAccess.READ)
	var manifest_text := manifest_file.get_as_text() if manifest_file != null else ""
	_add_load_timing("file_io_ms", manifest_io_started_usec)
	var manifest_parser := JSON.new()
	var manifest_parse_started_usec := Time.get_ticks_usec()
	var manifest_parse_error := manifest_parser.parse(manifest_text) if manifest_file != null else ERR_FILE_CANT_READ
	_add_load_timing("json_parse_ms", manifest_parse_started_usec)
	if manifest_file == null or manifest_parse_error != OK \
			or not manifest_parser.data is Dictionary \
			or manifest_parser.data.get("dataset_id") != CONTEXT_DATASET \
			or manifest_parser.data.get("sha256") != source_hash \
			or manifest_parser.data.get("source_release") != root.get("source_release"):
		_error = "Natural Earth context source manifest does not match the mesh"
		return ERR_INVALID_DATA
	var camera_box: Variant = root.get("camera_bounds_map_units")
	var context_box: Variant = root.get("context_bounds_map_units")
	if not _valid_bounds(camera_box) or not _valid_bounds(context_box):
		_error = "Invalid context or camera bounds"
		return ERR_INVALID_DATA
	if not root.get("components") is Array or root.components.is_empty():
		_error = "Context mesh has no components"
		return ERR_INVALID_DATA
	var pending: Array[Dictionary] = []
	var context_bounds := Rect2()
	var has_context_bounds := false
	var vertex_count := 0
	var triangle_count := 0
	for component in root.components:
		if not component is Dictionary or component.has("region_id"):
			_error = "Context mesh must not define interactive region IDs"
			return ERR_INVALID_DATA
		var decode_started_usec := Time.get_ticks_usec()
		var buffers := _read_component(component)
		_add_load_timing("mesh_buffer_decode_ms", decode_started_usec)
		if buffers.is_empty():
			_error = "Invalid context mesh component"
			return ERR_INVALID_DATA
		vertex_count += int(component.vertices.size() / 2)
		for buffer in buffers:
			var vertices: PackedVector2Array = buffer.vertices
			var origin: Vector2 = buffer.origin
			var indices: PackedInt32Array = buffer.indices
			triangle_count += indices.size() / 3
			for point in vertices:
				var absolute := point + origin
				if not has_context_bounds:
					context_bounds = Rect2(absolute, Vector2.ZERO)
					has_context_bounds = true
				else:
					context_bounds = context_bounds.expand(absolute)
			pending.append(buffer)
	var declared_context := Rect2(context_box[0], context_box[1], context_box[2], context_box[3])
	if root.get("component_count") != root.components.size() \
			or root.get("vertex_count") != vertex_count \
			or root.get("triangle_count") != triangle_count \
			or not _bounds_match(context_bounds, declared_context):
		_error = "Context mesh bounds do not match its provenance"
		return ERR_INVALID_DATA
	_components = pending
	_camera_bounds = Rect2(camera_box[0], camera_box[1], camera_box[2], camera_box[3])
	_metadata = root.duplicate(false)
	_metadata.erase("components")
	_error = ""
	return OK


func _valid_bounds(value: Variant) -> bool:
	if not value is Array or value.size() != 4:
		return false
	for number in value:
		if not _finite(number):
			return false
	return value[2] > 0.0 and value[3] > 0.0


func _bounds_match(actual: Rect2, expected: Rect2) -> bool:
	return actual.has_area() and actual.position.distance_to(expected.position) <= 0.002 \
		and actual.size.distance_to(expected.size) <= 0.004
