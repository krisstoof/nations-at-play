extends RefCounted

const MapDataLoader = preload("res://scripts/data/map_data_loader.gd")
const GeometryPackageReader = preload("res://scripts/data/geometry_package_reader.gd")

var _regions := {}
var _error := ""
var _source_hash := ""


func get_region_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_regions.keys())
	ids.sort()
	return ids


func get_region_mesh_data(id: String) -> Array:
	return _regions.get(id, []).duplicate(true)


func get_last_error() -> String:
	return _error


func matches(data: MapDataLoader) -> bool:
	return not _source_hash.is_empty() and _source_hash == data.get_metadata().get("source_geometry_sha256")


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
	_error = "Brak map_meshes.json. Uruchom python tools/gis/import_prg.py --download"
	var root: Dictionary
	var expected_geometry_hash := ""
	if FileAccess.file_exists(path.path_join("geometry-manifest.json")):
		var package := GeometryPackageReader.new()
		if package.load_from_directory(path) != OK:
			_error = package.get_last_error()
			return ERR_INVALID_DATA
		root = package.read_product("map_meshes.json")
		if root.is_empty():
			_error = package.get_last_error()
			return ERR_INVALID_DATA
		expected_geometry_hash = package.get_source_hash("map_geometry.json")
	else:
		var file := FileAccess.open(path.path_join("map_meshes.json"), FileAccess.READ)
		if file == null:
			return ERR_FILE_CANT_READ
		var json := JSON.new()
		if json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
			return ERR_PARSE_ERROR
		root = json.data
		expected_geometry_hash = FileAccess.get_sha256(path.path_join("map_geometry.json"))
	_error = "Niezgodna wersja lub suma kontrolna geometrii mapy"
	if data == null or not _header(root, data.get_metadata()):
		return ERR_INVALID_DATA
	if root.source_geometry_sha256 != expected_geometry_hash:
		return ERR_INVALID_DATA
	_error = "Niekompletny zestaw regionów"
	if not root.get("regions") is Array or root.regions.size() != data.get_region_ids().size():
		return ERR_INVALID_DATA
	var pending := {}
	for row in root.regions:
		if not row is Dictionary or not row.get("region_id") is String or not row.get("components") is Array:
			return ERR_INVALID_DATA
		var id: String = row.region_id
		var count := data.get_component_count(id)
		_error = "Nieprawidłowa siatka regionu " + id
		if pending.has(id) or count == 0 or row.components.size() != count:
			return ERR_INVALID_DATA
		var parts := []
		for part in row.components:
			if not part is Dictionary or not _integer(part.get("component_index"), count):
				return ERR_INVALID_DATA
			if int(part.component_index) != parts.size():
				return ERR_INVALID_DATA
			var buffers := _component(part)
			if buffers.is_empty():
				return ERR_INVALID_DATA
			parts.append(buffers)
		pending[id] = parts
		# The validated packed buffers own all the values needed at runtime.
		row.erase("components")
	_regions = pending
	_source_hash = root.source_geometry_sha256
	_error = ""
	return OK
