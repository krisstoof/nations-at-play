extends RefCounted

const MapDataLoader = preload("res://scripts/data/map_data_loader.gd")
const MapMeshLoader = preload("res://scripts/data/map_mesh_loader.gd")
const CountryBorderLayer = preload("res://scripts/map/country_border_layer.gd")
const RegionHitTester = preload("res://scripts/map/region_hit_tester.gd")


## Reads and decodes one immutable offline country package without touching the scene tree.
func read_package(job: Dictionary) -> Dictionary:
	var started_usec := Time.get_ticks_usec()
	var country_id := str(job.get("country_id", ""))
	var resource: Dictionary = job.get("resource", {})
	var metadata: Dictionary = job.get("metadata", {})
	var root_path := str(job.get("data_directory", ""))
	if country_id.is_empty() or resource.is_empty() or metadata.is_empty() or root_path.is_empty():
		return _failure(country_id, "invalid stream job", started_usec)
	var geometry_read := _read_json(root_path.path_join(str(resource.get("geometry_file", ""))),
		str(resource.get("geometry_sha256", "")))
	if not geometry_read.get("success", false):
		return _failure(country_id, "geometry " + str(geometry_read.get("error", "read failed")), started_usec)
	var geometry_root: Dictionary = geometry_read.root
	var geometry_validation_started_usec := Time.get_ticks_usec()
	var geometry_validation := _validate_geometry_package(country_id, resource, metadata, geometry_root)
	var geometry_validation_ms := float(Time.get_ticks_usec() - geometry_validation_started_usec) / 1000.0
	if not geometry_validation.get("success", false):
		return _failure(country_id, "geometry " + str(geometry_validation.get("error", "invalid data")), started_usec)
	var geometry_regions: Dictionary = geometry_validation.regions
	var geometry_rows: Array[Dictionary] = []
	var hit_test_regions := {}
	for region_id in resource.region_ids:
		var row: Dictionary = geometry_regions[region_id]
		row["country_id"] = country_id
		geometry_rows.append(row)
		var bbox: Array = row.get("bbox", [])
		var bounds := Rect2(Vector2(bbox[0], bbox[1]),
			Vector2(bbox[2] - bbox[0], bbox[3] - bbox[1]))
		var prepared_region := RegionHitTester.prepare_region(region_id, country_id, bounds, row)
		if prepared_region.is_empty():
			return _failure(country_id, "geometry hit-test preparation failed", started_usec)
		hit_test_regions[region_id] = prepared_region
	var mesh_read := _read_json(root_path.path_join(str(resource.get("mesh_file", ""))),
		str(resource.get("mesh_sha256", "")))
	if not mesh_read.get("success", false):
		return _failure(country_id, "mesh " + str(mesh_read.get("error", "read failed")), started_usec)
	var mesh_root: Dictionary = mesh_read.root
	var mesh_started_usec := Time.get_ticks_usec()
	var decoded_meshes := _decode_mesh_package(country_id, resource, metadata,
		geometry_regions, mesh_root)
	var mesh_decode_ms := float(Time.get_ticks_usec() - mesh_started_usec) / 1000.0
	if not decoded_meshes.get("success", false):
		return _failure(country_id, "mesh " + str(decoded_meshes.get("error", "invalid data")), started_usec)
	var border_data := CountryBorderLayer.collect_country_border_data(geometry_rows)
	if border_data.is_empty():
		return _failure(country_id, "ADM1 administrative border preparation failed", started_usec)
	var input_bytes := int(geometry_read.file_bytes) + int(mesh_read.file_bytes)
	var decoded_mesh_bytes := int(decoded_meshes.decoded_bytes)
	var border_vertices: PackedVector2Array = border_data.get(
		"administrative_vertices_by_country", {}).get(country_id, PackedVector2Array())
	var resident_charge_bytes := int(geometry_read.file_bytes) * 4 \
		+ int(mesh_read.file_bytes) * 2 + decoded_mesh_bytes * 2 + border_vertices.size() * 16
	var peak_charge_bytes := resident_charge_bytes + input_bytes * 2 + int(mesh_read.file_bytes)
	return {
		"success": true,
		"country_id": country_id,
		"geometry_sha256": resource.get("geometry_sha256", ""),
		"mesh_sha256": resource.get("mesh_sha256", ""),
		"geometry_regions": geometry_regions,
		"hit_test_regions": hit_test_regions,
		"mesh_regions": decoded_meshes.regions,
		"region_neighbors": border_data.get("region_neighbors", {}),
		"administrative_vertices": border_vertices,
		"input_bytes": input_bytes,
		"decoded_mesh_bytes": decoded_mesh_bytes,
		"resident_charge_bytes": resident_charge_bytes,
		"peak_charge_bytes": peak_charge_bytes,
		"file_io_ms": float(geometry_read.file_io_ms) + float(mesh_read.file_io_ms),
		"json_parse_ms": float(geometry_read.json_parse_ms) + float(mesh_read.json_parse_ms),
		"geometry_validation_ms": geometry_validation_ms,
		"mesh_decode_ms": mesh_decode_ms,
		"background_work_ms": float(Time.get_ticks_usec() - started_usec) / 1000.0,
	}


func _read_json(path: String, expected_sha256: String) -> Dictionary:
	var io_started_usec := Time.get_ticks_usec()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"success": false, "error": "file is unavailable"}
	var file_bytes := file.get_length()
	if file_bytes <= 0 or file_bytes > 1_000_000_000:
		return {"success": false, "error": "file size is invalid"}
	var bytes := file.get_buffer(file_bytes)
	if bytes.size() != file_bytes:
		return {"success": false, "error": "file read was incomplete"}
	var file_io_ms := float(Time.get_ticks_usec() - io_started_usec) / 1000.0
	var hash_context := HashingContext.new()
	if hash_context.start(HashingContext.HASH_SHA256) != OK \
			or hash_context.update(bytes) != OK:
		return {"success": false, "error": "checksum could not be calculated"}
	var digest := hash_context.finish().hex_encode()
	if digest != expected_sha256:
		return {"success": false, "error": "checksum mismatch"}
	var parser := JSON.new()
	var parse_started_usec := Time.get_ticks_usec()
	var parse_status := parser.parse(bytes.get_string_from_utf8())
	var json_parse_ms := float(Time.get_ticks_usec() - parse_started_usec) / 1000.0
	if parse_status != OK or not parser.data is Dictionary:
		return {"success": false, "error": "JSON is invalid", "file_io_ms": file_io_ms,
			"json_parse_ms": json_parse_ms}
	return {"success": true, "root": parser.data, "file_bytes": file_bytes,
		"file_io_ms": file_io_ms, "json_parse_ms": json_parse_ms}


func _validate_geometry_package(country_id: String, resource: Dictionary,
		metadata: Dictionary, root: Dictionary) -> Dictionary:
	var expected_ids: Variant = resource.get("region_ids", [])
	var expected_datasets: Variant = resource.get("identity_dataset_ids", [])
	if root.get("schema_version") != 1 or root.get("country_id") != country_id \
			or root.get("dataset_id") != metadata.get("adm1_source_dataset_id", "") \
			or root.get("source_archive_sha256") != metadata.get("adm1_source_archive_sha256", "") \
			or root.get("source_crs") != metadata.get("adm1_source_crs", "") \
			or root.get("projected_crs") != metadata.get("projected_crs", "") \
			or root.get("base_geometry_sha256") != metadata.get("source_geometry_sha256", "") \
			or root.get("identity_reference_date") != resource.get("identity_reference_date") \
			or not expected_ids is Array or expected_ids.is_empty() \
			or not expected_datasets is Array or expected_datasets.is_empty() \
			or not root.get("regions") is Array or root.regions.size() != expected_ids.size():
		return {"success": false, "error": "header or region index is invalid"}
	var regions := {}
	for source_row in root.regions:
		if not source_row is Dictionary or not source_row.get("region_id") is String:
			return {"success": false, "error": "region record is invalid"}
		var region_id: String = source_row.region_id
		if not expected_ids.has(region_id) or regions.has(region_id) \
				or not expected_datasets.has(source_row.get("identity_dataset_id")) \
				or source_row.get("identity_reference_date") != resource.get("identity_reference_date") \
				or not _valid_geometry(source_row):
			return {"success": false, "error": "region geometry is invalid"}
		regions[region_id] = source_row
	for region_id in expected_ids:
		if not regions.has(region_id):
			return {"success": false, "error": "region set is incomplete"}
	return {"success": true, "regions": regions}


func _decode_mesh_package(country_id: String, resource: Dictionary, metadata: Dictionary,
		geometry_regions: Dictionary, root: Dictionary) -> Dictionary:
	if not _valid_mesh_header(root, metadata) or root.get("country_id") != country_id \
			or root.get("country_geometry_sha256") != resource.get("geometry_sha256"):
		return {"success": false, "error": "header is invalid"}
	var expected_ids: Array = resource.get("region_ids", [])
	if not root.get("regions") is Array or root.regions.size() != expected_ids.size():
		return {"success": false, "error": "region index is invalid"}
	var decoder := MapMeshLoader.new()
	var decoded := {}
	var decoded_bytes := 0
	for row in root.regions:
		if not row is Dictionary or not row.get("region_id") is String \
				or not expected_ids.has(row.region_id) or decoded.has(row.region_id) \
				or not geometry_regions.has(row.region_id) or not row.get("components") is Array:
			return {"success": false, "error": "mesh region record is invalid"}
		var expected_component_count: int = geometry_regions[row.region_id].polygons.size()
		if row.components.size() != expected_component_count:
			return {"success": false, "error": "mesh component count differs from geometry"}
		var region_buffers: Array = []
		for part_index in row.components.size():
			var part: Variant = row.components[part_index]
			if not part is Dictionary or part.get("component_index") != part_index:
				return {"success": false, "error": "mesh component order is invalid"}
			var buffers: Array = decoder._component(part)
			if buffers.is_empty():
				return {"success": false, "error": "mesh component is invalid"}
			for buffer: Dictionary in buffers:
				decoded_bytes += buffer.vertices.size() * 8 + buffer.indices.size() * 4
			region_buffers.append(buffers)
		decoded[row.region_id] = region_buffers
	if decoded.size() != expected_ids.size():
		return {"success": false, "error": "mesh region set is incomplete"}
	return {"success": true, "regions": decoded, "decoded_bytes": decoded_bytes}


func _valid_mesh_header(root: Dictionary, metadata: Dictionary) -> bool:
	if root.get("mesh_schema_version") != 1:
		return false
	for field in MapDataLoader.PROVENANCE + ["projected_crs", "meters_per_map_unit",
			"origin_easting_m", "origin_northing_m", "map_bounds", "source_geometry_sha256"]:
		var key: String = "geometry_schema_version" if field == "schema_version" else field
		if not root.has(key) or not metadata.has(field) \
				or typeof(root[key]) != typeof(metadata[field]) or root[key] != metadata[field]:
			return false
	return true


func _valid_geometry(row: Dictionary) -> bool:
	var bounds: Variant = row.get("bbox")
	if not _numbers(bounds, 4) or bounds[0] >= bounds[2] or bounds[1] >= bounds[3] \
			or not _number(row.get("projected_area_m2")) or row.projected_area_m2 <= 0 \
			or not row.get("polygons") is Array or row.polygons.is_empty() \
			or not row.get("source_geometry_type") is String \
			or row.source_geometry_type not in ["Polygon", "MultiPolygon"] \
			or (row.source_geometry_type == "Polygon" and row.polygons.size() != 1):
		return false
	var actual_bounds := [INF, INF, -INF, -INF]
	for polygon in row.polygons:
		if not polygon is Dictionary or not polygon.get("holes") is Array \
				or not _ring(polygon.get("exterior"), true, actual_bounds):
			return false
		for hole in polygon.holes:
			if not _ring(hole, false, actual_bounds):
				return false
	return actual_bounds == bounds


func _ring(ring: Variant, exterior: bool, bounds: Array) -> bool:
	if not ring is Array or ring.size() < 4:
		return false
	var twice_area := 0.0
	for index in ring.size():
		var point: Variant = ring[index]
		if not _numbers(point, 2):
			return false
		bounds[0] = minf(bounds[0], float(point[0]))
		bounds[1] = minf(bounds[1], float(point[1]))
		bounds[2] = maxf(bounds[2], float(point[0]))
		bounds[3] = maxf(bounds[3], float(point[1]))
		if index > 0:
			twice_area += (float(ring[index - 1][0]) - float(ring[0][0])) \
				* (float(point[1]) - float(ring[0][1]))
			twice_area -= (float(ring[index - 1][1]) - float(ring[0][1])) \
				* (float(point[0]) - float(ring[0][0]))
	return ring[0] == ring[-1] and is_finite(twice_area) \
		and (twice_area < 0.0 if exterior else twice_area > 0.0)


func _numbers(value: Variant, count: int) -> bool:
	if not value is Array or value.size() != count:
		return false
	for item in value:
		if not _number(item):
			return false
	return true


func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


func _failure(country_id: String, reason: String, started_usec: int) -> Dictionary:
	return {"success": false, "country_id": country_id, "error": reason,
		"background_work_ms": float(Time.get_ticks_usec() - started_usec) / 1000.0}
