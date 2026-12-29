extends RefCounted

const PACKAGE_SCHEMA_VERSION := 1
const MAX_CHUNK_BYTES := 536870912

var _directory := ""
var _manifest := {}
var _package_path := ""
var _error := ""


func get_last_error() -> String:
	return _error


func has_product(product_name: String) -> bool:
	return _manifest.get("source_products", {}).has(product_name)


func load_from_directory(directory: String) -> Error:
	_directory = directory
	_manifest.clear()
	_package_path = ""
	_error = "Missing geometry package manifest"
	var manifest_path := directory.path_join("geometry-manifest.json")
	var manifest_file := FileAccess.open(manifest_path, FileAccess.READ)
	if manifest_file == null:
		return ERR_FILE_CANT_READ
	var parsed := JSON.new()
	_error = "Invalid geometry package manifest"
	if parsed.parse(manifest_file.get_as_text()) != OK or not parsed.data is Dictionary:
		return ERR_PARSE_ERROR
	var manifest: Dictionary = parsed.data
	if manifest.get("schema_version") != PACKAGE_SCHEMA_VERSION:
		_error = "Unsupported geometry package manifest version"
		return ERR_INVALID_DATA
	if not manifest.get("projected_crs") is String or manifest.projected_crs.is_empty() \
			or manifest.get("axis_order") != ["easting", "northing"] \
			or manifest.get("y_axis") != "south" \
			or not _finite(manifest.get("meters_per_map_unit")) \
			or manifest.meters_per_map_unit <= 0.0 \
			or not _finite(manifest.get("origin_easting_m")) \
			or not _finite(manifest.get("origin_northing_m")) \
			or not manifest.get("package_file") is String \
			or not manifest.get("chunks") is Array \
			or not manifest.get("source_products") is Dictionary:
		_error = "Invalid geometry package manifest header"
		return ERR_INVALID_DATA
	_package_path = directory.path_join(manifest.package_file)
	var package := FileAccess.open(_package_path, FileAccess.READ)
	if package == null:
		_error = "Missing geometry package file"
		return ERR_FILE_CANT_READ
	if package.get_length() != manifest.get("package_bytes") or package.get_length() < 12:
		_error = "Geometry package size mismatch"
		return ERR_INVALID_DATA
	var header := package.get_buffer(12)
	if header.slice(0, 8) != PackedByteArray([78, 65, 80, 71, 69, 79, 49, 0]) \
			or header.decode_u32(8) != PACKAGE_SCHEMA_VERSION:
		_error = "Unsupported geometry package header"
		return ERR_INVALID_DATA
	_manifest = manifest
	_error = ""
	return OK


func _finite(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


func read_chunk(layer_id: String, chunk_id: String, lod: int) -> Variant:
	_error = "Missing geometry chunk %s/%s LOD %d" % [layer_id, chunk_id, lod]
	if _manifest.is_empty():
		return null
	var record: Dictionary = {}
	for candidate in _manifest.chunks:
		if candidate is Dictionary and candidate.get("layer_id") == layer_id \
				and candidate.get("chunk_id") == chunk_id and candidate.get("lod") == lod:
			if not record.is_empty():
				_error = "Ambiguous geometry chunk"
				return null
			record = candidate
	if record.is_empty():
		return null
	var offset: Variant = record.get("offset_bytes")
	var compressed_size: Variant = record.get("compressed_bytes")
	var raw_size: Variant = record.get("uncompressed_bytes")
	if not _integer(offset) or not _integer(compressed_size) or not _integer(raw_size) \
			or offset < 12 or compressed_size < 1 or raw_size < 1 \
			or raw_size > MAX_CHUNK_BYTES or offset + compressed_size > _manifest.package_bytes:
		_error = "Invalid geometry chunk bounds"
		return null
	var package := FileAccess.open(_package_path, FileAccess.READ)
	if package == null:
		_error = "Cannot seek to geometry chunk"
		return null
	package.seek(offset)
	if package.get_error() != OK:
		_error = "Cannot seek to geometry chunk"
		return null
	var compressed := package.get_buffer(compressed_size)
	if compressed.size() != compressed_size:
		_error = "Truncated geometry chunk"
		return null
	var compressed_context := HashingContext.new()
	if compressed_context.start(HashingContext.HASH_SHA256) != OK \
			or compressed_context.update(compressed) != OK \
			or compressed_context.finish().hex_encode() != record.get("compressed_sha256"):
		_error = "Geometry chunk compressed SHA-256 mismatch"
		return null
	var decompressor := StreamPeerGZIP.new()
	if decompressor.start_decompression() != OK or decompressor.put_data(compressed) != OK:
		_error = "Cannot start geometry chunk decompression"
		return null
	var available := decompressor.get_available_bytes()
	if available != raw_size:
		_error = "Geometry chunk decompressed size mismatch: %d != %d" % [available, raw_size]
		return null
	var output := decompressor.get_data(raw_size)
	if output[0] != OK:
		_error = "Cannot read decompressed geometry chunk"
		return null
	var raw: PackedByteArray = output[1]
	if raw.size() != raw_size:
		_error = "Cannot decompress geometry chunk"
		return null
	var context := HashingContext.new()
	if context.start(HashingContext.HASH_SHA256) != OK or context.update(raw) != OK:
		_error = "Cannot hash geometry chunk"
		return null
	if context.finish().hex_encode() != record.get("sha256"):
		_error = "Geometry chunk SHA-256 mismatch"
		return null
	var parsed := JSON.new()
	if parsed.parse(raw.get_string_from_utf8()) != OK:
		_error = "Invalid geometry chunk payload"
		return null
	_error = ""
	return parsed.data


func _integer(value: Variant) -> bool:
	return _finite(value) and float(value) == floor(float(value)) and value >= 0


func read_product(product_name: String) -> Dictionary:
	_error = "Product is not present in the geometry package: " + product_name
	var source_products: Dictionary = _manifest.get("source_products", {})
	var source: Variant = source_products.get(product_name)
	if not source is Dictionary or not source.get("metadata") is Dictionary:
		return {}
	var result: Dictionary = source.metadata.duplicate(true)
	match product_name:
		"map_geometry.json":
			result["regions"] = []
			for record in _manifest.chunks:
				if record.get("source_product") == product_name and record.get("layer_id") == "administrative_fill":
					var value: Variant = read_chunk(record.layer_id, record.chunk_id, record.lod)
					if not value is Dictionary:
						return {}
					result.regions.append(value)
			result.regions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.get("region_id", "") < b.get("region_id", ""))
		"map_meshes.json":
			result["source_geometry_sha256"] = get_source_hash("map_geometry.json")
			var by_region := {}
			for record in _manifest.chunks:
				if record.get("source_product") != product_name or record.get("layer_id") != "administrative_mesh":
					continue
				var value: Variant = read_chunk(record.layer_id, record.chunk_id, record.lod)
				if not value is Dictionary:
					return {}
				var split_at: int = record.chunk_id.rfind(":")
				if split_at <= 0:
					return {}
				var id: String = record.chunk_id.substr(0, split_at)
				if not by_region.has(id):
					by_region[id] = {"region_id": id, "components": []}
				by_region[id].components.append(value)
			result["regions"] = by_region.values()
			result.regions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.region_id < b.region_id)
			for row in result.regions:
				row.components.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
					return a.component_index < b.component_index)
		"map_context_meshes.json":
			result["active_geometry_sha256"] = get_source_hash("map_geometry.json")
			result["components"] = []
			for record in _manifest.chunks:
				if record.get("source_product") == product_name and record.get("layer_id") == "context_fill":
					var value: Variant = read_chunk(record.layer_id, record.chunk_id, record.lod)
					if not value is Dictionary:
						return {}
					result.components.append(value)
			result.components.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.get("component_index", 0) < b.get("component_index", 0))
		"map_polish_outlines.json":
			result["source_geometry_sha256"] = get_source_hash("map_geometry.json")
			for key in ["country", "administrative", "hydrography", "neighbors"]:
				result[key] = []
			for record in _manifest.chunks:
				if record.get("source_product") != product_name:
					continue
				var value: Variant = read_chunk(record.layer_id, record.chunk_id, record.lod)
				if record.layer_id == "political_country":
					result.country = value
				elif record.layer_id == "political_administrative":
					result.administrative = value
				elif record.layer_id == "hydrography":
					result.hydrography.append(value)
				elif record.layer_id == "boundary_neighbors":
					result.neighbors = value
		"adm2_borders_lod1.json", "adm2_borders_lod2.json":
			var value: Variant = read_chunk("shared_admin_boundaries", "adm2_boundaries", int(source.metadata.get("lod", 0)))
			if not value is Dictionary:
				return {}
			result["vertices"] = value.get("vertices", [])
			result["vertex_layout"] = value.get("vertex_layout", "")
			result["source_geometry_sha256"] = value.get("source_geometry_sha256", "")
			result["source_geometry_sha256"] = get_source_hash("map_geometry.json")
		_:
			_error = "Unsupported geometry package product: " + product_name
			return {}
	_error = ""
	return result


func get_source_hash(product_name: String) -> String:
	var source: Variant = _manifest.get("source_products", {}).get(product_name)
	return str(source.get("canonical_json_sha256", "")) if source is Dictionary else ""


func _load_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_error = "Cannot open " + path
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
		_error = "Invalid JSON: " + path
		return {}
	return json.data
