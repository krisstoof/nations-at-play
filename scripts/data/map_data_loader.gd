extends RefCounted

const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const CountryRegistry = preload("res://scripts/data/country_registry.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const CountryDisplayNames = preload("res://scripts/data/country_display_names.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const GeometryReference = preload("res://scripts/domain/geography/geometry_reference.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const PopulationDataLoader = preload("res://scripts/data/population_data_loader.gd")
const Adm1PackageValidator = preload("res://scripts/data/adm1_package_validator.gd")
const LEGACY_PRG_DATASET_ID := "prg-pl-2025"
const LEGACY_PRG_SOURCE_ARCHIVE_SHA256 := "dfc0fa754a154940feeaa7a9801075e9b1e8d463450c9c42308bb372c749b0fb"
const PROVENANCE := [
	"schema_version", "dataset_id", "source_crs", "source_archive_sha256",
	"administrative_reference_date", "geometry_snapshot_date"
]

var _catalog: WorldCatalog
var _identity_registry: CountryRegistry
var _geometry := {}
var _base_geometry := {}
var _adm1_geometry_resources := {}
var _loaded_adm1_countries := {}
var _failed_adm1_countries := {}
var _data_directory := ""
var _admin_metadata := {}
var _source_map_metadata := {}
var _spatial_bounds := {}
var _bounds := Rect2()
var _error := ""
var _metadata := {}
var _population_error := ""
var _polish_outlines := {}
var _hydrography := {}
var _diagnostics: Array[String] = []
var _load_timing_ms := {"file_io_ms": 0.0, "json_parse_ms": 0.0}
var _last_adm1_load_diagnostics := {}


func get_polish_outlines() -> Dictionary:
	return _polish_outlines.duplicate()


func get_hydrography() -> Dictionary:
	return _hydrography.duplicate(true)


func _hydrography_ring_is_valid(ring: Variant) -> bool:
	if not ring is Array or ring.size() < 4:
		return false
	for point in ring:
		if not _numbers(point, 2):
			return false
	return ring[0] == ring[ring.size() - 1]


func _hydrography_integer(value: Variant) -> bool:
	return _number(value) and int(value) == value


func _hydrography_mesh_is_valid(mesh: Variant) -> bool:
	if not mesh is Dictionary or not mesh.get("vertices") is Array \
			or not mesh.get("indices") is Array or not mesh.get("batches") is Array:
		return false
	var vertices: Array = mesh.vertices
	var indices: Array = mesh.indices
	if vertices.size() < 6 or vertices.size() % 2 != 0 or indices.is_empty() or indices.size() % 3 != 0:
		return false
	for value in vertices:
		if not _number(value):
			return false
	for index in indices:
		if not _hydrography_integer(index) or index < 0 or index >= (vertices.size() >> 1):
			return false
	var batch_index_total := 0
	for batch in mesh.batches:
		if not batch is Dictionary or not _numbers(batch.get("origin"), 2) \
				or not _hydrography_integer(batch.get("index_count")) or batch.index_count <= 0 \
				or int(batch.index_count) % 3 != 0 \
				or batch_index_total + int(batch.index_count) > indices.size():
			return false
		batch_index_total += int(batch.index_count)
	return batch_index_total == indices.size()


func _load_hydrography(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var product := _read(path)
	if product.get("schema_version") != 1 or product.get("projected_crs") != "EPSG:3035" \
			or not _strings(product, ["dataset_id"]) \
			or not product.get("rivers") is Array or not product.get("lakes") is Array:
		return {}
	var river_ids := {}
	for river in product.rivers:
		if not river is Dictionary or not _strings(river, ["id", "name"]) \
				or river_ids.has(river.id) or not _number(river.get("length_m")) \
				or river.length_m <= 0.0 or not _number(river.get("show_at_or_below_m_per_pixel")) \
				or river.show_at_or_below_m_per_pixel <= 0.0 or not river.get("geometry") is Array \
				or river.geometry.is_empty():
			return {}
		river_ids[river.id] = true
		for line in river.geometry:
			if not line is Array or line.size() < 2:
				return {}
			for point in line:
				if not _numbers(point, 2):
					return {}
	var lake_ids := {}
	for lake in product.lakes:
		if not lake is Dictionary or not _strings(lake, ["id", "name"]) \
				or lake_ids.has(lake.id) or not _number(lake.get("area_m2")) or lake.area_m2 <= 0.0 \
				or not _number(lake.get("show_at_or_below_m_per_pixel")) \
				or lake.show_at_or_below_m_per_pixel <= 0.0 or not lake.get("geometry") is Array \
				or lake.geometry.is_empty():
			return {}
		lake_ids[lake.id] = true
		for polygon in lake.geometry:
			if not polygon is Dictionary or not _hydrography_ring_is_valid(polygon.get("exterior")) \
					or not polygon.get("holes") is Array or not _hydrography_mesh_is_valid(polygon.get("mesh")):
				return {}
			for hole in polygon.holes:
				if not _hydrography_ring_is_valid(hole):
					return {}
	return product


func _load_polish_outlines(path: String, geometry_hash: String) -> Dictionary:
	var product := _read(path)
	if product.get("schema_version") != 1 or product.get("source_geometry_sha256") != geometry_hash \
			or not product.get("neighbors") is Array or not product.get("hydrography") is Array \
			or product.hydrography.size() != 3:
		return {}
	for country in product.neighbors:
		if not country is String or country.length() != 2:
			return {}
	var buffers: Array[PackedVector2Array] = []
	for line in [product.get("country"), product.get("administrative")] + product.hydrography:
		if not line is Array or line.is_empty() or line.size() % 4:
			return {}
		var packed := PackedVector2Array()
		packed.resize(line.size() >> 1)
		for i in range(0, line.size(), 2):
			var x: Variant = line[i]
			var y: Variant = line[i + 1]
			if not (x is int or x is float) or not (y is int or y is float):
				return {}
			var point := Vector2(x, y)
			if not point.is_finite():
				return {}
			packed[i >> 1] = point
		buffers.append(packed)
	return {"country": buffers[0], "administrative": buffers[1],
		"hydrography": buffers.slice(2), "neighbors": product.neighbors}


func get_metadata() -> Dictionary:
	return _metadata.duplicate(true)


func get_component_count(id: String) -> int:
	return _geometry[id].polygons.size() if _geometry.has(id) else 0


func get_catalog() -> WorldCatalog:
	return _catalog


func get_region_geometry(id: String) -> Dictionary:
	return _geometry.get(id, {}).duplicate(true)


func get_region_spatial_bounds(id: String) -> Rect2:
	if _spatial_bounds.has(id):
		return _spatial_bounds[id]
	var box: Array = _geometry.get(id, {}).get("bbox", [])
	return Rect2(Vector2(box[0], box[1]), Vector2(box[2] - box[0], box[3] - box[1])) if box.size() == 4 else Rect2()


func get_projected_area_m2(id: String) -> float:
	return float(_geometry.get(id, {}).get("projected_area_m2", 0.0))


func get_base_projected_area_m2(id: String) -> float:
	return float(_base_geometry.get(id, {}).get("projected_area_m2", 0.0))


func get_population_area_m2(region_id: String) -> float:
	var region = _catalog.get_region(region_id) if _catalog != null else null
	if region_id.begins_with("ADM0-"):
		var country_id := region_id.trim_prefix("ADM0-")
		if _base_geometry.has(region_id):
			return get_base_projected_area_m2(region_id)
		if region == null and _catalog != null and _catalog.get_country(country_id) != null:
			return _sum_complete_base_adm1_area(country_id)
		return 0.0
	if region == null:
		return 0.0
	var geometry: Dictionary = _geometry.get(region_id, _base_geometry.get(region_id, {}))
	return float(geometry.get("projected_area_m2", 0.0))


func is_population_area_territory_complete(region_id: String) -> bool:
	var region = _catalog.get_region(region_id) if _catalog != null else null
	if _catalog == null:
		return false
	if region_id.begins_with("ADM0-"):
		var country_id := region_id.trim_prefix("ADM0-")
		if not _base_geometry.has(region_id):
			return _catalog.get_country(country_id) != null \
				and _sum_complete_base_adm1_area(country_id) > 0.0
		var base_row: Dictionary = _base_geometry[region_id]
		if not _population_area_row_is_valid(base_row, region_id) \
				or base_row.get("viewport_clipped", false):
			return false
		return _country_adm0_population_area_is_complete(country_id)
	if region == null or not _geometry.has(region_id) and not _base_geometry.has(region_id):
		return false
	var geometry_row: Dictionary = _geometry.get(region_id, _base_geometry.get(region_id, {}))
	return _population_area_row_is_valid(geometry_row, region_id) \
		and not geometry_row.get("viewport_clipped", false)


func _population_area_row_is_valid(row: Dictionary, region_id := "") -> bool:
	var area: Variant = row.get("projected_area_m2")
	if not (area is float or area is int) or not is_finite(float(area)) or float(area) <= 0.0:
		return false
	var audit_fields := ["viewport_clipped", "viewport_omitted_component_count", "viewport_omitted_area_m2"]
	var audit_field_count := 0
	for field in audit_fields:
		audit_field_count += int(row.has(field))
	if audit_field_count == 0:
		return _is_verified_legacy_prg_region(region_id)
	if audit_field_count != audit_fields.size():
		return false
	var omitted_count: Variant = row.get("viewport_omitted_component_count")
	var omitted_area: Variant = row.get("viewport_omitted_area_m2")
	return row.get("viewport_clipped") is bool \
		and (omitted_count is float or omitted_count is int) and int(omitted_count) == 0 \
		and (omitted_area is float or omitted_area is int) and is_finite(float(omitted_area)) \
		and float(omitted_area) <= 0.1


func _is_verified_legacy_prg_region(region_id: String) -> bool:
	if _metadata.get("dataset_id") != LEGACY_PRG_DATASET_ID \
			or _metadata.get("source_archive_sha256") != LEGACY_PRG_SOURCE_ARCHIVE_SHA256 \
			or _metadata.get("source_crs") != "EPSG:4258" \
			or _metadata.get("administrative_reference_date") != "2025-01-01" \
			or _metadata.get("projected_crs") != "EPSG:2180":
		return false
	var region = _catalog.get_region(region_id) if _catalog != null else null
	return region != null and region.country_id == "PL" and region.admin_level == 1


func _sum_complete_base_adm1_area(country_id: String) -> float:
	var region_ids := _catalog.get_region_ids_at_level(country_id, 1)
	if region_ids.size() != 16:
		return 0.0
	var total := 0.0
	for child_id in region_ids:
		var row: Dictionary = _base_geometry.get(child_id, {})
		if row.is_empty() or not _population_area_row_is_valid(row, child_id) \
				or row.get("viewport_clipped", false):
			return 0.0
		total += float(row.projected_area_m2)
	return total


func _country_adm0_population_area_is_complete(country_id: String) -> bool:
	var resource: Dictionary = _adm1_geometry_resources.get(country_id, {})
	if resource.is_empty():
		return not _admin_metadata.get("adm1_resource_countries", []).has(country_id)
	var reconciliation: Dictionary = resource.get("reconciliation", {})
	var source_count: Variant = reconciliation.get("source_feature_count")
	var visible_count: Variant = reconciliation.get("visible_feature_count")
	var out_of_view: Variant = reconciliation.get("out_of_view_region_ids")
	var clipped_region_ids: Variant = reconciliation.get("viewport_clipped_region_ids")
	var omitted_count: Variant = reconciliation.get("viewport_omitted_component_count")
	var omitted_area: Variant = reconciliation.get("viewport_omitted_area_m2")
	if not source_count is int and not source_count is float \
			or not visible_count is int and not visible_count is float \
			or not out_of_view is Array or not clipped_region_ids is Array \
			or not (omitted_count is int or omitted_count is float) \
			or not (omitted_area is int or omitted_area is float) \
			or float(source_count) != float(int(source_count)) \
			or float(visible_count) != float(int(visible_count)) \
			or int(source_count) <= 0 or int(source_count) != int(visible_count) + out_of_view.size() \
			or not out_of_view.is_empty() or int(source_count) != int(visible_count) \
			or not clipped_region_ids.is_empty() or int(omitted_count) != 0 \
			or not is_finite(float(omitted_area)) or float(omitted_area) > 0.1:
		return false
	if is_adm1_country_loaded(country_id):
		for adm1_id in resource.get("region_ids", []):
			var child_row: Dictionary = _geometry.get(str(adm1_id), {})
			if child_row.is_empty() or not _population_area_row_is_valid(child_row, str(adm1_id)) \
					or child_row.get("viewport_clipped", false):
				return false
	return true


func get_region_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_geometry.keys())
	ids.sort()
	return ids


func get_base_region_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_base_geometry.keys())
	ids.sort()
	return ids


func get_base_component_count(id: String) -> int:
	return _base_geometry[id].polygons.size() if _base_geometry.has(id) else 0


func get_adm1_geometry_resources() -> Dictionary:
	return _adm1_geometry_resources.duplicate(true)


func get_adm1_country_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_adm1_geometry_resources.keys())
	ids.sort()
	return ids


func get_loaded_adm1_country_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_loaded_adm1_countries.keys())
	ids.sort()
	return ids


func is_adm1_country_loaded(country_id: String) -> bool:
	return _loaded_adm1_countries.has(country_id)


func is_adm1_country_failed(country_id: String) -> bool:
	return _failed_adm1_countries.has(country_id)


func get_adm1_region_ids(country_id: String) -> Array:
	return _adm1_geometry_resources.get(country_id, {}).get("region_ids", []).duplicate()


func create_adm1_stream_job(country_id: String) -> Dictionary:
	if is_adm1_country_loaded(country_id) or _failed_adm1_countries.has(country_id) \
			or not _adm1_geometry_resources.has(country_id) or _data_directory.is_empty():
		return {}
	return {"country_id": country_id, "data_directory": _data_directory,
		"resource": _adm1_geometry_resources[country_id].duplicate(true),
		"metadata": _metadata.duplicate(true)}


func can_install_adm1_stream_payload(country_id: String, payload: Dictionary) -> bool:
	if is_adm1_country_loaded(country_id) or payload.get("success") != true \
			or payload.get("country_id") != country_id or not _adm1_geometry_resources.has(country_id):
		return false
	var resource: Dictionary = _adm1_geometry_resources[country_id]
	if payload.get("geometry_sha256") != resource.get("geometry_sha256") \
			or payload.get("mesh_sha256") != resource.get("mesh_sha256") \
			or not payload.get("geometry_regions") is Dictionary:
		return false
	var rows: Dictionary = payload.geometry_regions
	var expected_ids: Array = resource.get("region_ids", [])
	if rows.size() != expected_ids.size():
		return false
	for region_id in expected_ids:
		var row: Variant = rows.get(region_id)
		var definition = _catalog.get_region(str(region_id))
		if not row is Dictionary or definition == null or definition.country_id != country_id \
				or definition.admin_level != 1 or definition.parent_id != country_id \
				or row.get("region_id") != region_id or not row.get("polygons") is Array:
			return false
	return true


func install_adm1_stream_payload(country_id: String, payload: Dictionary) -> Error:
	if not can_install_adm1_stream_payload(country_id, payload):
		return ERR_INVALID_DATA
	var base_id := "ADM0-" + country_id
	if not _base_geometry.has(base_id):
		return ERR_UNAVAILABLE
	_geometry.erase(base_id)
	_geometry.merge(payload.geometry_regions, true)
	_loaded_adm1_countries[country_id] = true
	_failed_adm1_countries.erase(country_id)
	return OK


func unload_adm1_country(country_id: String) -> bool:
	if not is_adm1_country_loaded(country_id):
		return false
	var base_id := "ADM0-" + country_id
	if not _base_geometry.has(base_id):
		return false
	var resource: Dictionary = _adm1_geometry_resources.get(country_id, {})
	for region_id in resource.get("region_ids", []):
		_geometry.erase(str(region_id))
	_geometry[base_id] = _base_geometry[base_id]
	_loaded_adm1_countries.erase(country_id)
	return true


func mark_adm1_country_failed(country_id: String, reason: String) -> void:
	if is_adm1_country_loaded(country_id) or not _adm1_geometry_resources.has(country_id):
		return
	_failed_adm1_countries[country_id] = true
	_record_diagnostic("ADM1 %s package unavailable; retaining ADM0: %s" % [country_id, reason])


func load_adm1_country(country_id: String) -> Error:
	if is_adm1_country_loaded(country_id):
		return OK
	if _failed_adm1_countries.has(country_id) or not _adm1_geometry_resources.has(country_id):
		return ERR_UNAVAILABLE
	if _data_directory.is_empty() or _source_map_metadata.is_empty() or _admin_metadata.is_empty():
		return ERR_UNAVAILABLE
	var started_usec := Time.get_ticks_usec()
	var timing_before := _load_timing_ms.duplicate()
	var result := _load_adm1_resources(_data_directory, _source_map_metadata,
		_admin_metadata, _catalog, _base_geometry,
		str(_metadata.get("source_geometry_sha256", "")), [country_id])
	if not result.get("loaded_countries", []).has(country_id):
		_failed_adm1_countries[country_id] = true
		return ERR_INVALID_DATA
	var resource: Dictionary = result.resources.get(country_id, {})
	var ids: Array = resource.get("region_ids", [])
	if ids.is_empty():
		_failed_adm1_countries[country_id] = true
		return ERR_INVALID_DATA
	var pending_regions := {}
	for region_id in ids:
		if not result.regions.has(region_id):
			_failed_adm1_countries[country_id] = true
			return ERR_INVALID_DATA
		pending_regions[region_id] = result.regions[region_id]
	_geometry.erase("ADM0-" + country_id)
	_geometry.merge(pending_regions, true)
	_adm1_geometry_resources[country_id] = resource.duplicate(true)
	_loaded_adm1_countries[country_id] = true
	var elapsed_ms := float(Time.get_ticks_usec() - started_usec) / 1000.0
	var file_io_ms := float(_load_timing_ms.file_io_ms - timing_before.file_io_ms)
	var json_parse_ms := float(_load_timing_ms.json_parse_ms - timing_before.json_parse_ms)
	_last_adm1_load_diagnostics = {"country_id": country_id,
		"adm1_geometry_file_io_ms": file_io_ms,
		"adm1_geometry_decode_ms": json_parse_ms,
		"adm1_geometry_build_ms": maxf(0.0, elapsed_ms - file_io_ms - json_parse_ms)}
	return OK


func get_load_diagnostics() -> Array[String]:
	return _diagnostics.duplicate()


func fallback_country_to_adm0(country_id: String, reason: String) -> void:
	var base_id := "ADM0-" + country_id
	if not _base_geometry.has(base_id):
		return
	var resource: Dictionary = _adm1_geometry_resources.get(country_id, {})
	for region_id in resource.get("region_ids", []):
		_geometry.erase(region_id)
	_geometry[base_id] = _base_geometry[base_id]
	_loaded_adm1_countries.erase(country_id)
	_failed_adm1_countries[country_id] = true
	_record_diagnostic("ADM1 %s package unavailable; retaining ADM0: %s" % [country_id, reason])


func _record_diagnostic(message: String) -> void:
	_diagnostics.append(message)
	push_warning(message)


func get_map_bounds() -> Rect2:
	return _bounds


func get_last_error() -> String:
	return _error


func get_load_timing_diagnostics() -> Dictionary:
	return _load_timing_ms.duplicate()


func get_last_adm1_load_diagnostics() -> Dictionary:
	return _last_adm1_load_diagnostics.duplicate(true)


func _add_load_timing(key: String, started_usec: int) -> void:
	_load_timing_ms[key] = float(_load_timing_ms.get(key, 0.0)) \
		+ float(Time.get_ticks_usec() - started_usec) / 1000.0


func _file_sha256(path: String) -> String:
	var started_usec := Time.get_ticks_usec()
	var digest := FileAccess.get_sha256(path)
	_add_load_timing("file_io_ms", started_usec)
	return digest


func get_population_error() -> String:
	return _population_error


func _read(path: String) -> Dictionary:
	var io_started_usec := Time.get_ticks_usec()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_add_load_timing("file_io_ms", io_started_usec)
		_error = "Cannot open %s. Generate the composite map with python tools/gis/import_prg.py --download --adm1-only, python tools/gis/import_europe.py --download, then python tools/gis/build_europe_game_map.py --prg-dir data/generated/prg-pl-2025 --europe-dir data/generated/europe-5.1.1" % path
		return {}
	var contents := file.get_as_text()
	_add_load_timing("file_io_ms", io_started_usec)
	var json := JSON.new()
	var parse_started_usec := Time.get_ticks_usec()
	var parse_error := json.parse(contents)
	_add_load_timing("json_parse_ms", parse_started_usec)
	if parse_error != OK:
		_error = "%s line %d: %s" % [path, json.get_error_line(), json.get_error_message()]
		return {}
	if not json.data is Dictionary or json.data.is_empty():
		_error = "Expected a non-empty object in " + path
		return {}
	return json.data


func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(value)


func _numbers(values: Variant, size: int) -> bool:
	if not values is Array or values.size() != size:
		return false
	for value in values:
		if not _number(value):
			return false
	return true


func _strings(record: Dictionary, keys: Array) -> bool:
	for key in keys:
		if not record.get(key) is String or record[key].strip_edges().is_empty():
			return false
	return true


func _header(data: Dictionary) -> bool:
	if not data.has_all(PROVENANCE) or not _number(data.schema_version) or data.schema_version != 1:
		return false
	if not _strings(data, ["dataset_id", "source_crs", "source_archive_sha256", "administrative_reference_date"]):
		return false
	if data.source_crs != "EPSG:4258" or not DomainDate.is_valid(data.administrative_reference_date):
		return false
	var digest: String = data.source_archive_sha256
	if digest.length() != 64 or not digest.is_valid_hex_number(false) or digest[0] in ["+", "-"]:
		return false
	var snapshot: Variant = data.geometry_snapshot_date
	if snapshot != null and (not snapshot is String or not DomainDate.is_valid(snapshot)):
		return false
	return data.get("regions") is Array and not data.regions.is_empty()


func _definitions(data: Dictionary, catalog: WorldCatalog) -> bool:
	var snapshot: Variant = data.geometry_snapshot_date
	var external_adm1_countries: Array = []
	if data.get("adm1_resource_countries") is Array:
		external_adm1_countries = data.adm1_resource_countries
	if not data.get("countries") is Array or data.countries.is_empty():
		return false
	var country_names_pl := CountryDisplayNames.load_names()
	for country: Variant in data.countries:
		if not country is Dictionary or not _strings(country, ["id", "name", "source_code"]):
			return false
		if _identity_registry != null:
			var identity := _identity_registry.get_country(country.id)
			var source_code_matches := false
			for reference in identity.get("source_ids", []):
				if reference.get("value") == country.source_code:
					source_code_matches = true
			if identity.is_empty() or not source_code_matches:
				_error = "Country identity or source mapping differs from the metadata registry: " + country.id
				return false
		var display_name := CountryDisplayNames.resolve(country.id, country.name, country_names_pl)
		if catalog.add_country(Country.new(country.id, display_name, country.source_code)) != OK:
			return false
	var codes_by_country_and_level := {}
	for row in data.regions:
		if not row is Dictionary or not _strings(row, ["id", "name", "source_code", "parent_id", "country_id"]):
			return false
		_error = "Invalid catalog region " + row.id
		var admin_level: Variant = row.get("admin_level")
		var admin_level_int := int(admin_level) if _number(admin_level) else -1
		var unit_type := str(row.get("administrative_unit_type", ""))
		if not _number(admin_level) or admin_level_int not in [0, 1] \
				or float(admin_level) != float(admin_level_int):
			_error = "Invalid catalog level for " + row.id
			return false
		var country_codes: Dictionary = codes_by_country_and_level.get(row.country_id, {})
		var level_codes: Dictionary = country_codes.get(admin_level_int, {})
		if level_codes.has(row.source_code):
			_error = "Duplicate source code in country and level for " + row.id
			return false
		level_codes[row.source_code] = true
		country_codes[admin_level_int] = level_codes
		codes_by_country_and_level[row.country_id] = country_codes
		if _identity_registry != null:
			var identity_region := _identity_registry.get_region(row.id)
			var expected_unit_type := str(identity_region.get("administrative_unit_type", ""))
			if unit_type.is_empty() and admin_level_int == 1:
				unit_type = expected_unit_type
			if identity_region.is_empty() or identity_region.get("country_id") != row.country_id \
					or identity_region.get("admin_level") != admin_level_int \
					or identity_region.get("source_code") != row.source_code \
					or identity_region.get("parent_id") != row.parent_id \
					or expected_unit_type != unit_type:
				_error = "Region identity or source mapping differs from the metadata registry: " + row.id
				return false
		var ref: Variant = row.get("geometry_reference")
		var source_feature_matches := false
		if ref is Dictionary and ref.get("feature_id") == row.source_code:
			source_feature_matches = true
		elif ref is Dictionary and row.get("source_ids") is Array:
			for source_id in row.source_ids:
				if source_id is Dictionary and source_id.get("dataset_id") == ref.get("dataset_id") \
						and source_id.get("value") == ref.get("feature_id"):
					source_feature_matches = true
					break
		if not ref is Dictionary or not _strings(ref, ["feature_id"]) or not source_feature_matches:
			_error = "Invalid geometry feature reference for " + row.id
			return false
		if _identity_registry != null:
			var registry_region := _identity_registry.get_region(row.id)
			var registry_feature_matches: bool = ref.feature_id == row.source_code
			for source_id in registry_region.get("source_ids", []):
				if source_id.get("dataset_id") == ref.get("dataset_id") \
						and source_id.get("value") == ref.feature_id:
					registry_feature_matches = true
					break
			if not registry_feature_matches:
				_error = "Geometry feature differs from the identity registry for " + row.id
				return false
		if not ref.has_all(["dataset_id", "source_crs", "administrative_reference_date", "geometry_snapshot_date"]):
			_error = "Incomplete geometry reference for " + row.id
			return false
		if admin_level_int == 0:
			if unit_type != "country" or row.id != "ADM0-" + row.country_id \
					or row.parent_id != row.country_id \
					or ref.dataset_id != data.get("country_source_dataset_id", "") \
					or ref.source_crs != data.get("country_source_crs", "") \
					or ref.administrative_reference_date != "" or ref.geometry_snapshot_date != "":
				_error = "Invalid ADM0 metadata for " + row.id
				return false
		elif not external_adm1_countries.has(row.country_id):
			if unit_type == "country":
				_error = "ADM1 cannot use country type: " + row.id
				return false
			for field in ["dataset_id", "source_crs", "administrative_reference_date", "geometry_snapshot_date"]:
				if not is_same(ref[field], data[field]):
					_error = "Mismatched geometry provenance for " + row.id + ": " + field
					return false
		else:
			var expected_snapshot: Variant = data.get("adm1_geometry_snapshot_date")
			var snapshot_text := "" if expected_snapshot == null else str(expected_snapshot)
			var identity_reference_value: Variant = row.get("identity_reference_date")
			var identity_reference_date := "" if identity_reference_value == null \
				else str(identity_reference_value)
			if unit_type == "country" \
					or ref.dataset_id != data.get("adm1_source_dataset_id", "") \
					or ref.source_crs != data.get("adm1_source_crs", "") \
					or ref.administrative_reference_date != identity_reference_date \
					or ref.geometry_snapshot_date != snapshot_text:
				_error = "Mismatched neighboring ADM1 geometry provenance for " + row.id
				return false
		var reference := GeometryReference.new(
			ref.dataset_id, ref.feature_id, ref.source_crs, ref.administrative_reference_date,
			"" if snapshot == null else snapshot
		)
		var region := Region.new(row.id, row.name, row.country_id, row.parent_id,
			admin_level_int, row.source_code, reference, unit_type, str(row.get("name_pl", "")))
		var add_status: Error = catalog.add_region(region)
		if add_status != OK:
			_error = "Invalid catalog region %s (catalog status %d)" % [row.id, add_status]
			return false
	return true


func _box(box: Variant) -> bool:
	return _numbers(box, 4) and box[0] < box[2] and box[1] < box[3]


func _valid_geometry(row: Dictionary) -> bool:
	return Adm1PackageValidator.is_valid_geometry(row)


func _read_package_json(file_path: String) -> Dictionary:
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


func _safe_country_resource_path(value: Variant, prefix: String) -> bool:
	return value is String and value.begins_with(prefix) and value.ends_with(".json") \
		and not value.contains("..") and not value.contains("\\") and not value.begins_with("/")


func _valid_digest(value: Variant) -> bool:
	return value is String and value.length() == 64 and value.is_valid_hex_number(false) \
		and value[0] not in ["+", "-"]


func _expected_adm1_by_country(admin: Dictionary) -> Dictionary:
	var result := {}
	for row in admin.get("regions", []):
		if not row is Dictionary or row.get("admin_level") != 1:
			continue
		var country_id: String = str(row.get("country_id", ""))
		if country_id == "PL" or country_id.is_empty():
			continue
		if not result.has(country_id):
			result[country_id] = []
		result[country_id].append(row.get("id", ""))
	for country_id in result:
		result[country_id].sort()
	return result


func _available_registry_adm1_countries() -> Array[String]:
	var result: Array[String] = []
	if _identity_registry == null:
		return result
	for country_id in _identity_registry.get_country_ids():
		if country_id == "PL" or _identity_registry.get_coverage(country_id, "adm1").get("status") != "available":
			continue
		if not _identity_registry.get_adm1_region_ids(country_id).is_empty():
			result.append(country_id)
	result.sort()
	return result


func _expected_base_region_ids(admin: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	var external_adm1_countries: Array = admin.get("adm1_resource_countries", [])
	for row in admin.get("regions", []):
		if not row is Dictionary:
			continue
		var level := int(row.get("admin_level", -1))
		var country_id := str(row.get("country_id", ""))
		if (level == 0 and country_id != "PL") \
				or (level == 1 and not external_adm1_countries.has(country_id)):
			ids.append(str(row.get("id", "")))
	ids.sort()
	return ids


func _load_adm1_resources(path: String, data: Dictionary, admin: Dictionary,
		catalog: WorldCatalog, base_geometry: Dictionary, base_hash: String,
		countries_to_load: Array[String]) -> Dictionary:
	var expected_by_country := _expected_adm1_by_country(admin)
	var expected_countries: Array[String] = []
	expected_countries.assign(expected_by_country.keys())
	expected_countries.sort()
	var index_path := path.path_join("adm1_geometry_index.json")
	var index := _read_package_json(index_path)
	if index.is_empty():
		var missing := expected_countries if not expected_countries.is_empty() else _available_registry_adm1_countries()
		for country_id in missing:
			_record_diagnostic("ADM1 %s index is missing; retaining ADM0" % country_id)
		return {"regions": {}, "resources": {}}
	if index.get("schema_version") != 1 or index.get("projected_crs") != data.get("projected_crs") \
			or index.get("source_geometry_sha256") != base_hash or not index.get("countries") is Array:
		for country_id in expected_countries:
			_record_diagnostic("ADM1 %s index does not match map geometry; retaining ADM0" % country_id)
		return {"regions": {}, "resources": {}}
	var rows_by_country := {}
	var duplicate_countries := {}
	for entry in index.countries:
		if not entry is Dictionary or not _strings(entry, ["country_id"]):
			continue
		var country_id: String = entry.country_id
		if rows_by_country.has(country_id) or duplicate_countries.has(country_id):
			rows_by_country.erase(country_id)
			duplicate_countries[country_id] = true
		else:
			rows_by_country[country_id] = entry
	var loaded_regions := {}
	var loaded_resources := {}
	var loaded_countries: Array[String] = []
	for country_id in expected_countries:
		if duplicate_countries.has(country_id):
			_record_diagnostic("ADM1 %s index entry is duplicated; retaining ADM0" % country_id)
			continue
		if not rows_by_country.has(country_id):
			_record_diagnostic("ADM1 %s index entry is missing; retaining ADM0" % country_id)
			continue
		var entry: Variant = rows_by_country[country_id]
		if not entry is Dictionary or entry.size() <= 1:
			_record_diagnostic("ADM1 %s index entry is empty; retaining ADM0" % country_id)
			continue
		var expected_ids: Array = expected_by_country[country_id]
		var expected_identity_datasets: Variant = entry.get("identity_dataset_ids", [])
		var failure := "invalid index metadata"
		if entry.get("base_region_id") != "ADM0-" + country_id \
				or not base_geometry.has("ADM0-" + country_id) \
				or not entry.get("region_ids") is Array or entry.region_ids != expected_ids \
				or not expected_identity_datasets is Array or expected_identity_datasets.is_empty() \
				or not _safe_country_resource_path(entry.get("geometry_file"), "adm1_geometry/") \
				or not _safe_country_resource_path(entry.get("mesh_file"), "adm1_meshes/") \
				or not _valid_digest(entry.get("geometry_sha256")) \
				or not _valid_digest(entry.get("mesh_sha256")):
			_record_diagnostic("ADM1 %s %s; retaining ADM0" % [country_id, failure])
			continue
		if _identity_registry != null:
			var registry_ids := _identity_registry.get_adm1_region_ids(country_id)
			var reconciliation: Variant = entry.get("reconciliation", {})
			if not reconciliation is Dictionary \
					or not reconciliation.get("out_of_view_region_ids") is Array:
				_record_diagnostic("ADM1 %s reconciliation metadata is invalid; retaining ADM0" % country_id)
				continue
			var out_of_view_ids: Array = reconciliation.out_of_view_region_ids
			var complete_registry_ids: Array = expected_ids.duplicate()
			var valid_source_audit := true
			if valid_source_audit:
				for raw_region_id: Variant in out_of_view_ids:
					if not raw_region_id is String or raw_region_id.is_empty() \
							or not raw_region_id.begins_with(country_id + "-ADM1-") \
							or complete_registry_ids.has(raw_region_id):
						valid_source_audit = false
						break
					complete_registry_ids.append(raw_region_id)
				complete_registry_ids.sort()
			var source_feature_count: Variant = reconciliation.get("source_feature_count", -1)
			var visible_feature_count: Variant = reconciliation.get("visible_feature_count", -1)
			var registry_coverage_count: Variant = _identity_registry.get_coverage(country_id, "adm1").get("count")
			if not valid_source_audit or not _number(source_feature_count) \
					or int(source_feature_count) != complete_registry_ids.size() \
					or not _number(visible_feature_count) or int(visible_feature_count) != expected_ids.size() \
					or registry_ids != complete_registry_ids \
					or not _number(registry_coverage_count) \
					or int(registry_coverage_count) != complete_registry_ids.size():
				_record_diagnostic("ADM1 %s index differs from identity registry; retaining ADM0" % country_id)
				continue
		var reconciliation_check := Adm1PackageValidator.validate_reconciliation(
			entry.get("reconciliation"), expected_ids, country_id)
		if not reconciliation_check.get("success", false):
			var diagnostic := "reconciliation audit failed" \
				if reconciliation_check.get("error") == "reconciliation audit failed" \
				else "reconciliation metadata is invalid"
			_record_diagnostic("ADM1 %s %s; retaining ADM0" % [country_id, diagnostic])
			continue
		loaded_resources[country_id] = entry.duplicate(true)
		if not countries_to_load.has(country_id):
			continue
		var geometry_path := path.path_join(entry.geometry_file)
		if _file_sha256(geometry_path) != entry.geometry_sha256:
			_record_diagnostic("ADM1 %s geometry checksum failed; retaining ADM0" % country_id)
			continue
		var product := _read_package_json(geometry_path)
		var validation_metadata := data.duplicate()
		validation_metadata["source_geometry_sha256"] = base_hash
		var package_validation := Adm1PackageValidator.validate_geometry_package(
			country_id, entry, validation_metadata, product)
		if not package_validation.success:
			_record_diagnostic("ADM1 %s geometry resource is invalid (%s); retaining ADM0" \
				% [country_id, package_validation.error])
			continue
		var resource_regions: Dictionary = package_validation.regions
		var valid := true
		for region_id in expected_ids:
			var definition = catalog.get_region(region_id)
			if definition == null or definition.country_id != country_id \
					or definition.admin_level != 1 or definition.parent_id != country_id:
				valid = false
				break
		if not valid or resource_regions.size() != expected_ids.size():
			_record_diagnostic("ADM1 %s geometry records are invalid; retaining ADM0" % country_id)
			continue
		for region_id in expected_ids:
			loaded_regions[region_id] = resource_regions[region_id]
		loaded_countries.append(country_id)
	for country_id in _available_registry_adm1_countries():
		if expected_countries.has(country_id) and not loaded_resources.has(country_id):
			continue
		if not expected_countries.has(country_id):
			_record_diagnostic("ADM1 %s metadata has no geometry index entry; retaining ADM0" % country_id)
	return {"regions": loaded_regions, "resources": loaded_resources,
		"loaded_countries": loaded_countries}


func _map_header(data: Dictionary) -> bool:
	return (
		_header(data) and _strings(data, ["projected_crs"]) and data.projected_crs in ["EPSG:2180", "EPSG:3035"]
		and _number(data.get("meters_per_map_unit")) and data.meters_per_map_unit == 1000
		and _number(data.get("origin_easting_m")) and _number(data.get("origin_northing_m"))
		and _box(data.get("map_bounds")) and data.map_bounds[0] == 0 and data.map_bounds[1] == 0
	)


func load_from_directory(path: String, population_metadata_path: String = "",
		country_registry_path: String = "", defer_foreign_adm1: bool = false) -> Error:
	_load_timing_ms = {"file_io_ms": 0.0, "json_parse_ms": 0.0}
	_diagnostics.clear()
	_adm1_geometry_resources.clear()
	_loaded_adm1_countries.clear()
	_failed_adm1_countries.clear()
	var admin := _read(path.path_join("region_catalog.json"))
	if admin.is_empty():
		return ERR_FILE_CANT_READ
	_identity_registry = null
	if not country_registry_path.is_empty():
		var registry := CountryRegistry.new()
		var registry_error := registry.load_from_path(country_registry_path)
		var registry_timing: Dictionary = registry.get_load_timing_diagnostics()
		_load_timing_ms["file_io_ms"] += float(registry_timing.get("file_io_ms", 0.0))
		_load_timing_ms["json_parse_ms"] += float(registry_timing.get("json_parse_ms", 0.0))
		if registry_error != OK:
			_error = registry.get_last_error()
			return ERR_INVALID_DATA
		_identity_registry = registry
	var catalog := WorldCatalog.new()
	_error = "Invalid catalog metadata or hierarchy"
	if not _header(admin) or not _definitions(admin, catalog):
		return ERR_INVALID_DATA
	var data := _read(path.path_join("map_geometry.json"))
	if data.is_empty():
		return ERR_FILE_CANT_READ
	_error = "Invalid map metadata or mismatched dataset"
	if not _map_header(data):
		return ERR_INVALID_DATA
	for field in PROVENANCE:
		if not is_same(data[field], admin[field]):
			_error = "Map and catalog disagree on " + field
			return ERR_INVALID_DATA
	if data.regions.size() != _expected_base_region_ids(admin).size():
		return ERR_INVALID_DATA
	var base_pending := {}
	var pending_spatial_bounds := {}
	for row in data.regions:
		if not row is Dictionary or not _strings(row, ["region_id"]):
			return ERR_INVALID_DATA
		var id: String = row.region_id
		_error = "Unknown, duplicate or invalid geometry: " + id
		if base_pending.has(id) or catalog.get_region(id) == null or not _valid_geometry(row):
			return ERR_INVALID_DATA
		base_pending[id] = row
	var expected_base_ids := _expected_base_region_ids(admin)
	var actual_base_ids: Array[String] = []
	actual_base_ids.assign(base_pending.keys())
	actual_base_ids.sort()
	if actual_base_ids != expected_base_ids:
		_error = "Base geometry region IDs do not match the catalog"
		return ERR_INVALID_DATA
	var spatial_path := path.path_join("country_spatial_index.json")
	if data.get("projected_crs") == "EPSG:3035" and FileAccess.file_exists(spatial_path):
		var spatial_io_started_usec := Time.get_ticks_usec()
		var spatial_file := FileAccess.open(spatial_path, FileAccess.READ)
		var spatial_text := spatial_file.get_as_text() if spatial_file != null else ""
		_add_load_timing("file_io_ms", spatial_io_started_usec)
		var spatial_parser := JSON.new()
		var spatial_parse_started_usec := Time.get_ticks_usec()
		var spatial_parse_error := spatial_parser.parse(spatial_text) if spatial_file != null else ERR_FILE_CANT_READ
		_add_load_timing("json_parse_ms", spatial_parse_started_usec)
		if spatial_file == null or spatial_parse_error != OK \
				or not spatial_parser.data is Dictionary:
			_error = "Invalid country_spatial_index.json"
			return ERR_INVALID_DATA
		var spatial: Dictionary = spatial_parser.data
		var boxes: Variant = spatial.get("bounds_map_units")
		if spatial.get("projected_crs") != "EPSG:3035" or not boxes is Dictionary:
			_error = "Invalid country spatial index header"
			return ERR_INVALID_DATA
		for id in base_pending:
			if not id.begins_with("ADM0-"):
				continue
			var box: Variant = boxes.get(id)
			var row_box: Array = base_pending[id].bbox
			if not _numbers(box, 4) or box != row_box:
				_error = "Country spatial index does not match geometry: " + id
				return ERR_INVALID_DATA
			pending_spatial_bounds[id] = Rect2(box[0], box[1], box[2] - box[0], box[3] - box[1])
	var geometry_hash := _file_sha256(path.path_join("map_geometry.json"))
	if geometry_hash.is_empty():
		_error = "Cannot hash map_geometry.json"
		return ERR_FILE_CANT_READ
	var countries_to_load: Array[String] = []
	var expected_adm1 := _expected_adm1_by_country(admin)
	if not defer_foreign_adm1:
		countries_to_load.assign(expected_adm1.keys())
	var adm1_resources := _load_adm1_resources(path, data, admin, catalog,
		base_pending, geometry_hash, countries_to_load)
	var pending: Dictionary = base_pending.duplicate(true)
	for country_id in adm1_resources.get("loaded_countries", []):
		pending.erase("ADM0-" + country_id)
		for region_id in adm1_resources.resources[country_id].get("region_ids", []):
			pending[region_id] = adm1_resources.regions[region_id]
	var bounds := [INF, INF, -INF, -INF]
	for row in pending.values():
		for i in 2:
			bounds[i] = minf(bounds[i], row.bbox[i])
			bounds[i+2] = maxf(bounds[i+2], row.bbox[i+2])
	if bounds != data.map_bounds:
		_error = "Inconsistent map bounds"
		return ERR_INVALID_DATA
	var metadata := data.duplicate()
	metadata.erase("regions")
	metadata.source_geometry_sha256 = geometry_hash
	var source_map_metadata := metadata.duplicate(true)
	var outlines := {}
	var outlines_path := path.path_join("map_polish_outlines.json")
	if FileAccess.file_exists(outlines_path):
		outlines = _load_polish_outlines(outlines_path, metadata.source_geometry_sha256)
		if outlines.is_empty():
			_error = "Invalid Polish outline product: " + outlines_path
			return ERR_INVALID_DATA
	var hydrography_path := path.path_join("map_hydrography.json")
	var hydrography := _load_hydrography(hydrography_path)
	if FileAccess.file_exists(hydrography_path) and hydrography.is_empty():
		_error = "Invalid hydrography product: " + hydrography_path
		return ERR_INVALID_DATA
	_population_error = ""
	if not population_metadata_path.is_empty():
		var population_loader := PopulationDataLoader.new()
		var population_status: Error = population_loader.load_into_catalog(population_metadata_path, catalog)
		var population_timing: Dictionary = population_loader.get_load_timing_diagnostics()
		_load_timing_ms["file_io_ms"] += float(population_timing.get("file_io_ms", 0.0))
		_load_timing_ms["json_parse_ms"] += float(population_timing.get("json_parse_ms", 0.0))
		if population_status != OK:
			_population_error = population_loader.get_last_error()
	_metadata = metadata
	_hydrography = hydrography
	catalog.seal()
	_catalog = catalog
	_geometry = pending
	_base_geometry = base_pending
	_adm1_geometry_resources = adm1_resources.resources
	for country_id in adm1_resources.get("loaded_countries", []):
		_loaded_adm1_countries[country_id] = true
	for country_id in countries_to_load:
		if _adm1_geometry_resources.has(country_id) and not _loaded_adm1_countries.has(country_id):
			_failed_adm1_countries[country_id] = true
	_data_directory = path
	_admin_metadata = admin.duplicate(true)
	_source_map_metadata = source_map_metadata
	_polish_outlines = outlines
	_spatial_bounds = pending_spatial_bounds
	_bounds = Rect2(0, 0, bounds[2], bounds[3])
	_error = ""
	return OK
