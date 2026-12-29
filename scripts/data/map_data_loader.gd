extends RefCounted

const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const CountryRegistry = preload("res://scripts/data/country_registry.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const CountryDisplayNames = preload("res://scripts/data/country_display_names.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const GeometryReference = preload("res://scripts/domain/geography/geometry_reference.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const PopulationDataLoader = preload("res://scripts/data/population_data_loader.gd")
const Adm2DataLoader = preload("res://scripts/data/adm2_data_loader.gd")
const GeometryPackageReader = preload("res://scripts/data/geometry_package_reader.gd")
const PROVENANCE := [
	"schema_version", "dataset_id", "source_crs", "source_archive_sha256",
	"administrative_reference_date", "geometry_snapshot_date"
]

var _catalog: WorldCatalog
var _identity_registry: CountryRegistry
var _geometry := {}
var _spatial_bounds := {}
var _bounds := Rect2()
var _error := ""
var _metadata := {}
var _population_error := ""
var _adm2_loader: Adm2DataLoader
var _adm2_warning := ""
var _polish_outlines := {}
var _package_reader: GeometryPackageReader


func get_polish_outlines() -> Dictionary:
	return _polish_outlines.duplicate()


func _load_polish_outlines(product: Dictionary, geometry_hash: String) -> Dictionary:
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


func get_region_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_geometry.keys())
	ids.sort()
	return ids


func get_map_bounds() -> Rect2:
	return _bounds


func get_last_error() -> String:
	return _error


func get_population_error() -> String:
	return _population_error


func get_adm2_warning() -> String:
	if _adm2_loader != null:
		var lod_error := _adm2_loader.get_last_error()
		if not lod_error.is_empty():
			return lod_error
	return _adm2_warning


func has_adm2() -> bool:
	return _adm2_loader != null


func get_adm2_lod_vertices(lod: int) -> PackedVector2Array:
	return _adm2_loader.get_vertices(lod) if _adm2_loader != null else PackedVector2Array()


func is_adm2_lod_loaded(lod: int) -> bool:
	return _adm2_loader.is_lod_loaded(lod) if _adm2_loader != null else false


func get_adm2_lod_metadata(lod: int) -> Dictionary:
	return _adm2_loader.get_lod_metadata(lod) if _adm2_loader != null else {}


func _read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_error = "Cannot open %s. Generate the composite map with python tools/gis/import_prg.py --download --adm1-only, python tools/gis/import_europe.py --download, then python tools/gis/build_europe_game_map.py --prg-dir data/generated/prg-pl-2025 --europe-dir data/generated/europe-5.1.1" % path
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		_error = "%s line %d: %s" % [path, json.get_error_line(), json.get_error_message()]
		return {}
	if not json.data is Dictionary or json.data.is_empty():
		_error = "Expected a non-empty object in " + path
		return {}
	return json.data


func _read_map_product(directory: String, product_name: String) -> Dictionary:
	if FileAccess.file_exists(directory.path_join("geometry-manifest.json")):
		if _package_reader == null:
			_package_reader = GeometryPackageReader.new()
			if _package_reader.load_from_directory(directory) != OK:
				_error = _package_reader.get_last_error()
				return {}
		return _package_reader.read_product(product_name)
	return _read(directory.path_join(product_name))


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
		if not ref is Dictionary or not _strings(ref, ["feature_id"]) or ref.feature_id != row.source_code:
			_error = "Invalid geometry feature reference for " + row.id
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
		else:
			if unit_type == "country":
				_error = "ADM1 cannot use country type: " + row.id
				return false
			for field in ["dataset_id", "source_crs", "administrative_reference_date", "geometry_snapshot_date"]:
				if not is_same(ref[field], data[field]):
					_error = "Mismatched geometry provenance for " + row.id + ": " + field
					return false
		var reference := GeometryReference.new(
			ref.dataset_id, ref.feature_id, ref.source_crs, ref.administrative_reference_date,
			"" if snapshot == null else snapshot
		)
		var region := Region.new(row.id, row.name, row.country_id, row.parent_id,
			admin_level_int, row.source_code, reference, unit_type)
		var add_status: Error = catalog.add_region(region)
		if add_status != OK:
			_error = "Invalid catalog region %s (catalog status %d)" % [row.id, add_status]
			return false
	return true


func _box(box: Variant) -> bool:
	return _numbers(box, 4) and box[0] < box[2] and box[1] < box[3]


func _ring(ring: Variant, exterior: bool, bounds: Array) -> bool:
	if not ring is Array or ring.size() < 4:
		return false
	var twice_area := 0.0
	for i in ring.size():
		var point: Variant = ring[i]
		if not _numbers(point, 2):
			return false
		var x: float = point[0]
		var y: float = point[1]
		bounds[0] = minf(bounds[0], x)
		bounds[1] = minf(bounds[1], y)
		bounds[2] = maxf(bounds[2], x)
		bounds[3] = maxf(bounds[3], y)
		if i > 0:
			twice_area += (ring[i-1][0] - ring[0][0]) * (y - ring[0][1])
			twice_area -= (ring[i-1][1] - ring[0][1]) * (x - ring[0][0])
	return ring[0] == ring[-1] and is_finite(twice_area) and (twice_area < 0 if exterior else twice_area > 0)


func _valid_geometry(row: Dictionary) -> bool:
	if not _box(row.get("bbox")) or not _number(row.get("projected_area_m2")) or row.projected_area_m2 <= 0:
		return false
	if not row.get("polygons") is Array or row.polygons.is_empty():
		return false
	if not _strings(row, ["source_geometry_type"]) or row.source_geometry_type not in ["Polygon", "MultiPolygon"]:
		return false
	if row.source_geometry_type == "Polygon" and row.polygons.size() != 1:
		return false
	var bounds := [INF, INF, -INF, -INF]
	for part in row.polygons:
		if not part is Dictionary or not part.get("holes") is Array:
			return false
		if not _ring(part.get("exterior"), true, bounds):
			return false
		for hole in part.holes:
			if not _ring(hole, false, bounds):
				return false
	return bounds == row.bbox


func _map_header(data: Dictionary) -> bool:
	return (
		_header(data) and _strings(data, ["projected_crs"]) and data.projected_crs in ["EPSG:2180", "EPSG:3035"]
		and _number(data.get("meters_per_map_unit")) and data.meters_per_map_unit == 1000
		and _number(data.get("origin_easting_m")) and _number(data.get("origin_northing_m"))
		and _box(data.get("map_bounds")) and data.map_bounds[0] == 0 and data.map_bounds[1] == 0
	)


func load_from_directory(path: String, population_metadata_path: String = "",
		country_registry_path: String = "") -> Error:
	_package_reader = null
	var admin := _read(path.path_join("region_catalog.json"))
	if admin.is_empty():
		return ERR_FILE_CANT_READ
	_identity_registry = null
	if not country_registry_path.is_empty():
		var registry := CountryRegistry.new()
		if registry.load_from_path(country_registry_path) != OK:
			_error = registry.get_last_error()
			return ERR_INVALID_DATA
		_identity_registry = registry
	var catalog := WorldCatalog.new()
	_error = "Invalid catalog metadata or hierarchy"
	if not _header(admin) or not _definitions(admin, catalog):
		return ERR_INVALID_DATA
	var data := _read_map_product(path, "map_geometry.json")
	if data.is_empty():
		return ERR_FILE_CANT_READ
	_error = "Invalid map metadata or mismatched dataset"
	if not _map_header(data):
		return ERR_INVALID_DATA
	for field in PROVENANCE:
		if not is_same(data[field], admin[field]):
			_error = "Map and catalog disagree on " + field
			return ERR_INVALID_DATA
	if data.regions.size() != admin.regions.size():
		return ERR_INVALID_DATA
	var pending := {}
	var pending_spatial_bounds := {}
	var bounds := [INF, INF, -INF, -INF]
	for row in data.regions:
		if not row is Dictionary or not _strings(row, ["region_id"]):
			return ERR_INVALID_DATA
		var id: String = row.region_id
		_error = "Unknown, duplicate or invalid geometry: " + id
		if pending.has(id) or catalog.get_region(id) == null or not _valid_geometry(row):
			return ERR_INVALID_DATA
		pending[id] = row
		for i in 2:
			bounds[i] = minf(bounds[i], row.bbox[i])
			bounds[i+2] = maxf(bounds[i+2], row.bbox[i+2])
	var spatial_path := path.path_join("country_spatial_index.json")
	if data.get("projected_crs") == "EPSG:3035" and FileAccess.file_exists(spatial_path):
		var spatial_file := FileAccess.open(spatial_path, FileAccess.READ)
		var spatial_parser := JSON.new()
		if spatial_file == null or spatial_parser.parse(spatial_file.get_as_text()) != OK \
				or not spatial_parser.data is Dictionary:
			_error = "Invalid country_spatial_index.json"
			return ERR_INVALID_DATA
		var spatial: Dictionary = spatial_parser.data
		var boxes: Variant = spatial.get("bounds_map_units")
		if spatial.get("projected_crs") != "EPSG:3035" or not boxes is Dictionary:
			_error = "Invalid country spatial index header"
			return ERR_INVALID_DATA
		for id in pending:
			if not id.begins_with("ADM0-"):
				continue
			var box: Variant = boxes.get(id)
			var row_box: Array = pending[id].bbox
			if not _numbers(box, 4) or box != row_box:
				_error = "Country spatial index does not match geometry: " + id
				return ERR_INVALID_DATA
			pending_spatial_bounds[id] = Rect2(box[0], box[1], box[2] - box[0], box[3] - box[1])
	if bounds != data.map_bounds:
		_error = "Inconsistent map bounds"
		return ERR_INVALID_DATA
	var metadata := data.duplicate()
	metadata.erase("regions")
	metadata.source_geometry_sha256 = _package_reader.get_source_hash("map_geometry.json") \
		if _package_reader != null else FileAccess.get_sha256(path.path_join("map_geometry.json"))
	if metadata.source_geometry_sha256.is_empty():
		_error = "Cannot hash map_geometry.json"
		return ERR_FILE_CANT_READ
	var outlines := {}
	var outlines_path := path.path_join("map_polish_outlines.json")
	var has_packaged_outlines := _package_reader != null and _package_reader.has_product("map_polish_outlines.json")
	if FileAccess.file_exists(outlines_path) or has_packaged_outlines:
		var outline_product := _read_map_product(path, "map_polish_outlines.json")
		outlines = _load_polish_outlines(outline_product, metadata.source_geometry_sha256)
		if outlines.is_empty():
			_error = "Invalid Polish outline product: " + outlines_path
			return ERR_INVALID_DATA
	var optional_adm2 := Adm2DataLoader.new()
	var adm2_status := optional_adm2.load_into_catalog(path, metadata, catalog, data.map_bounds)
	if adm2_status != OK:
		_adm2_warning = optional_adm2.get_last_error()
		_adm2_loader = null
	else:
		_adm2_warning = ""
		_adm2_loader = optional_adm2
	_population_error = ""
	if not population_metadata_path.is_empty():
		var population_loader := PopulationDataLoader.new()
		var population_status: Error = population_loader.load_into_catalog(population_metadata_path, catalog)
		if population_status != OK:
			_population_error = population_loader.get_last_error()
	_metadata = metadata
	catalog.seal()
	_catalog = catalog
	_geometry = pending
	_polish_outlines = outlines
	_spatial_bounds = pending_spatial_bounds
	_bounds = Rect2(0, 0, bounds[2], bounds[3])
	_error = ""
	return OK
