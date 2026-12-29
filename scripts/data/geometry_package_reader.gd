extends RefCounted

const PACKAGE_SCHEMA_VERSION := 2
const MAX_CHUNK_BYTES := 536870912

var _directory := ""
var _manifest := {}
var _package_path := ""
var _error := ""
var _chunk_index := {}
var _product_chunks := {}
var _edge_index := {}
var _edge_coordinates := PackedFloat64Array()


func get_last_error() -> String:
	return _error


func has_product(product_name: String) -> bool:
	return _manifest.get("source_products", {}).has(product_name)


func load_from_directory(directory: String) -> Error:
	_directory = directory
	_manifest.clear()
	_chunk_index.clear()
	_product_chunks.clear()
	_edge_index.clear()
	_edge_coordinates.clear()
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
	for product_name in manifest.source_products:
		var source: Variant = manifest.source_products[product_name]
		if not source is Dictionary or not _digest(source.get("canonical_json_sha256")) \
				or not source.get("metadata") is Dictionary:
			_error = "Invalid source product checksum or metadata: " + str(product_name)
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
	if header.slice(0, 8) != PackedByteArray([78, 65, 80, 71, 69, 79, 50, 0]) \
			or header.decode_u32(8) != PACKAGE_SCHEMA_VERSION:
		_error = "Unsupported geometry package header"
		return ERR_INVALID_DATA
	var unique_ids := {}
	for record in manifest.chunks:
		if not record is Dictionary or not record.get("source_product") is String \
				or not record.get("layer_id") is String or not record.get("chunk_id") is String \
				or not _integer(record.get("lod")):
			_error = "Invalid geometry chunk identity"
			return ERR_INVALID_DATA
		var source_name: String = record.source_product
		var chunk_id: String = record.chunk_id
		if unique_ids.has(chunk_id):
			_error = "Duplicate geometry chunk ID"
			return ERR_INVALID_DATA
		unique_ids[chunk_id] = true
		var key := _chunk_key(source_name, record.layer_id, chunk_id, int(record.lod))
		_chunk_index[key] = record
		if not _product_chunks.has(source_name):
			_product_chunks[source_name] = []
		_product_chunks[source_name].append(record)
	_manifest = manifest
	if not _validate_source_geometry_links():
		_manifest.clear()
		_chunk_index.clear()
		_product_chunks.clear()
		return ERR_INVALID_DATA
	_error = ""
	return OK


func _finite(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


func _digest(value: Variant) -> bool:
	if not value is String or value.length() != 64:
		return false
	for character in value:
		if not "0123456789abcdef".contains(character):
			return false
	return true


func _chunk_key(source_product: String, layer_id: String, chunk_id: String, lod: int) -> String:
	return JSON.stringify([source_product, layer_id, chunk_id, lod])


func _validate_source_geometry_links() -> bool:
	var geometry_hash := get_source_hash("map_geometry.json")
	if geometry_hash.is_empty():
		return true
	for link in [
		["map_meshes.json", "source_geometry_sha256"],
		["map_context_meshes.json", "active_geometry_sha256"],
		["map_polish_outlines.json", "source_geometry_sha256"],
		["adm2_borders_lod1.json", "source_geometry_sha256"],
		["adm2_borders_lod2.json", "source_geometry_sha256"]]:
		var product_name: String = link[0]
		if not has_product(product_name):
			continue
		var source: Dictionary = _manifest.source_products[product_name]
		if source.metadata.get(link[1]) != geometry_hash:
			_error = "%s %s does not match map_geometry.json" % [product_name, link[1]]
			return false
	return true


func read_chunk(source_product: String, layer_id: String, chunk_id: String, lod: int) -> Variant:
	_error = "Missing geometry chunk %s/%s/%s LOD %d" % [source_product, layer_id, chunk_id, lod]
	if _manifest.is_empty():
		return null
	var record: Variant = _chunk_index.get(_chunk_key(source_product, layer_id, chunk_id, lod))
	if not record is Dictionary:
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
	var raw := compressed.decompress(raw_size, FileAccess.COMPRESSION_GZIP)
	if raw.size() != raw_size:
		_error = "Geometry chunk decompressed size mismatch: %d != %d" % [raw.size(), raw_size]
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


func _local_chunk_id(chunk_id: String) -> String:
	var sections := chunk_id.split("::")
	return str(sections[sections.size() - 1]) if not sections.is_empty() else chunk_id


func _load_shared_edge_index(product_name: String) -> bool:
	_edge_index.clear()
	var quantum: Variant = _manifest.get("shared_edge_summary", {}).get("quantum_map_units")
	if not _finite(quantum) or quantum <= 0.0:
		_error = "Missing shared-edge quantization metadata"
		return false
	for record in _product_chunks.get(product_name, []):
		if record.get("layer_id") != "shared_boundaries":
			continue
		var value: Variant = read_chunk(product_name, record.layer_id, record.chunk_id, int(record.lod))
		if not value is Dictionary or not value.get("edges") is Array:
			return false
		for edge in value.edges:
			if not edge is Dictionary or not edge.get("edge_id") is String \
					or edge.edge_id.is_empty() \
					or not edge.get("start") is Array or edge.start.size() != 2 \
					or not edge.get("end") is Array or edge.end.size() != 2 \
					or _edge_index.has(edge.edge_id):
				_error = "Invalid or duplicate shared-edge record"
				return false
			for coordinate in [edge.start[0], edge.start[1], edge.end[0], edge.end[1]]:
				if not _finite(coordinate):
					_error = "Invalid shared-edge coordinate"
					return false
			_edge_index[edge.edge_id] = _edge_coordinates.size()
			_edge_coordinates.append_array(PackedFloat64Array([
				edge.start[0], edge.start[1], edge.end[0], edge.end[1]]))
	return true


func _expand_ring(references: Variant) -> Variant:
	if not references is Array or references.is_empty():
		_error = "Invalid compact polygon ring"
		return null
	var ring := []
	for reference in references:
		if not reference is Array or reference.size() != 2 or not reference[0] is String \
				or reference[0].is_empty() \
				or not (reference[1] == 1 or reference[1] == -1):
			_error = "Invalid shared-edge ring reference"
			return null
		var edge: Variant = _edge_index.get(reference[0])
		if not _integer(edge) or int(edge) + 3 >= _edge_coordinates.size():
			_error = "Missing shared edge %s" % reference[0]
			return null
		var edge_offset := int(edge)
		var start_x: float = _edge_coordinates[edge_offset] if reference[1] == 1 else _edge_coordinates[edge_offset + 2]
		var start_y: float = _edge_coordinates[edge_offset + 1] if reference[1] == 1 else _edge_coordinates[edge_offset + 3]
		var finish_x: float = _edge_coordinates[edge_offset + 2] if reference[1] == 1 else _edge_coordinates[edge_offset]
		var finish_y: float = _edge_coordinates[edge_offset + 3] if reference[1] == 1 else _edge_coordinates[edge_offset + 1]
		var start_point := [start_x, start_y]
		var end_point := [finish_x, finish_y]
		if ring.is_empty():
			ring.append(start_point)
		elif ring.back() != start_point:
			_error = "Discontinuous shared-edge polygon ring"
			return null
		ring.append(end_point)
	if ring.front() != ring.back():
		_error = "Open shared-edge polygon ring"
		return null
	return ring


func _expand_region(region: Dictionary) -> Variant:
	var polygons: Variant = region.get("polygons")
	if not polygons is Array:
		_error = "Invalid compact region polygons"
		return null
	var expanded := []
	var bounds := [INF, INF, -INF, -INF]
	for compact_polygon in polygons:
		if not compact_polygon is Dictionary or not compact_polygon.get("edge_rings") is Array \
				or compact_polygon.edge_rings.is_empty():
			_error = "Invalid compact polygon edge rings"
			return null
		var rings: Array = compact_polygon.edge_rings
		var exterior: Variant = _expand_ring(rings[0])
		if exterior == null:
			return null
		for point in exterior:
			bounds[0] = minf(bounds[0], point[0])
			bounds[1] = minf(bounds[1], point[1])
			bounds[2] = maxf(bounds[2], point[0])
			bounds[3] = maxf(bounds[3], point[1])
		var holes := []
		for ring_index in range(1, rings.size()):
			var hole: Variant = _expand_ring(rings[ring_index])
			if hole == null:
				return null
			for point in hole:
				bounds[0] = minf(bounds[0], point[0])
				bounds[1] = minf(bounds[1], point[1])
				bounds[2] = maxf(bounds[2], point[0])
				bounds[3] = maxf(bounds[3], point[1])
			holes.append(hole)
		expanded.append({"exterior": exterior, "holes": holes})
	region["polygons"] = expanded
	region["bbox"] = bounds
	return region


func _integer(value: Variant) -> bool:
	return _finite(value) and float(value) == floor(float(value)) and value >= 0


func read_product(product_name: String) -> Dictionary:
	_error = "Product is not present in the geometry package: " + product_name
	var source_products: Dictionary = _manifest.get("source_products", {})
	var source: Variant = source_products.get(product_name)
	if not source is Dictionary or not source.get("metadata") is Dictionary:
		return {}
	var result: Dictionary = source.metadata.duplicate(true)
	var records: Array = _product_chunks.get(product_name, [])
	match product_name:
		"map_geometry.json":
			if not _load_shared_edge_index(product_name):
				return {}
			result["regions"] = []
			for record in records:
				if record.get("layer_id") == "administrative_fill":
					var value: Variant = read_chunk(product_name, record.layer_id, record.chunk_id, int(record.lod))
					if not value is Dictionary:
						return {}
					value = _expand_region(value)
					if not value is Dictionary:
						return {}
					result.regions.append(value)
			result.regions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.get("region_id", "") < b.get("region_id", ""))
			_edge_index.clear()
			_edge_coordinates.clear()
		"map_meshes.json":
			var by_region := {}
			for record in records:
				if record.get("layer_id") != "administrative_mesh":
					continue
				var value: Variant = read_chunk(product_name, record.layer_id, record.chunk_id, int(record.lod))
				if not value is Dictionary:
					return {}
				var local_id := _local_chunk_id(record.chunk_id)
				var split_at: int = local_id.rfind(":")
				if split_at <= 0:
					return {}
				var id: String = local_id.substr(0, split_at)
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
			result["components"] = []
			for record in records:
				if record.get("layer_id") == "context_fill":
					var value: Variant = read_chunk(product_name, record.layer_id, record.chunk_id, int(record.lod))
					if not value is Dictionary:
						return {}
					result.components.append(value)
			result.components.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.get("component_index", 0) < b.get("component_index", 0))
		"map_polish_outlines.json":
			for key in ["country", "administrative", "hydrography", "neighbors"]:
				result[key] = []
			for record in records:
				var value: Variant = read_chunk(product_name, record.layer_id, record.chunk_id, int(record.lod))
				if value == null:
					return {}
				if record.layer_id == "political_country":
					result.country = value
				elif record.layer_id == "political_administrative":
					result.administrative = value
				elif record.layer_id == "hydrography":
					result.hydrography.append(value)
				elif record.layer_id == "boundary_neighbors":
					result.neighbors = value
		"adm2_borders_lod1.json", "adm2_borders_lod2.json":
			var lod := int(source.metadata.get("lod", 0))
			var value: Variant = null
			for record in records:
				if record.get("layer_id") == "shared_admin_boundaries" and int(record.lod) == lod:
					value = read_chunk(product_name, record.layer_id, record.chunk_id, lod)
					break
			if not value is Dictionary:
				return {}
			result["vertices"] = value.get("vertices", [])
			result["vertex_layout"] = value.get("vertex_layout", "")
			result["source_geometry_sha256"] = value.get("source_geometry_sha256", "")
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
