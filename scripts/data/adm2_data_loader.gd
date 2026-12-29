extends RefCounted

const RegionDefinition = preload("res://scripts/domain/geography/region_definition.gd")
const GeometryReference = preload("res://scripts/domain/geography/geometry_reference.gd")
const MapDataLoader = preload("res://scripts/data/map_data_loader.gd")
const GeometryPackageReader = preload("res://scripts/data/geometry_package_reader.gd")

const PROVENANCE := MapDataLoader.PROVENANCE
const CATALOG_FILE := "adm2_region_catalog.json"
const LOD_FILES := {1: "adm2_borders_lod1.json", 2: "adm2_borders_lod2.json"}
const POLAND_EXPECTED_TYPE_COUNTS := {"land_county": 314, "city_with_county_rights": 66}

var _error := ""
var _vertices := {}
var _lod_metadata := {}
var _lod_paths := {}
var _lod_context := {}
var _lod_errors := {}
var _package_reader: GeometryPackageReader


func get_last_error() -> String:
	if not _error.is_empty():
		return _error
	for lod in [1, 2]:
		if _lod_errors.has(lod):
			return _lod_errors[lod]
	return ""


func get_vertices(lod: int) -> PackedVector2Array:
	_ensure_lod_loaded(lod)
	return _vertices.get(lod, PackedVector2Array()).duplicate()


func get_lod_metadata(lod: int) -> Dictionary:
	_ensure_lod_loaded(lod)
	return _lod_metadata.get(lod, {}).duplicate(true)


func is_lod_loaded(lod: int) -> bool:
	return _vertices.has(lod)


func _read_json(path: String) -> Variant:
	if _package_reader != null and _package_reader.has_product(path.get_file()):
		var packed := _package_reader.read_product(path.get_file())
		if packed.is_empty():
			_error = _package_reader.get_last_error()
		return packed if not packed.is_empty() else null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_error = "Brak lub nie można otworzyć produktu ADM2: " + path.get_file()
		return null
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		_error = "%s, wiersz %d: %s" % [path.get_file(), parser.get_error_line(), parser.get_error_message()]
		return null
	if not parser.data is Dictionary:
		_error = "Nieprawidłowy korzeń JSON w produkcie ADM2: " + path.get_file()
		return null
	return parser.data


func _reject(status: Error, reason: String) -> Error:
	_vertices.clear()
	_lod_metadata.clear()
	_lod_paths.clear()
	_lod_context.clear()
	_lod_errors.clear()
	_error = reason if not reason.is_empty() else "Odrzucono nieprawidłowy pakiet ADM2"
	return status


func _ensure_lod_loaded(lod: int) -> bool:
	if _vertices.has(lod):
		return true
	if _lod_errors.has(lod) or not _lod_paths.has(lod) or not _lod_context.has(lod):
		return false
	_error = ""
	var root: Variant = _read_json(_lod_paths[lod])
	var context: Dictionary = _lod_context[lod]
	if not root is Dictionary or not _load_lod(root, lod, _lod_paths[lod],
			context.metadata, context.map_bounds, context.catalog_sha256, context.terc_sha256):
		var lod_error := _error
		if lod_error.is_empty():
			lod_error = "Invalid ADM2 border product at LOD%d" % lod
		_lod_errors[lod] = lod_error
		_error = ""
		return false
	_error = ""
	return true


func _finite_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


func _integer(value: Variant) -> bool:
	return _finite_number(value) and float(value) == floor(float(value))


func _unit_type_counts_match(value: Variant, expected: Dictionary) -> bool:
	if not value is Dictionary or value.size() != expected.size():
		return false
	for unit_type in expected:
		if not _integer(value.get(unit_type)) or value[unit_type] != expected[unit_type]:
			return false
	return true


func _hex_digest(value: Variant) -> bool:
	return value is String and value.length() == 64 and not value.begins_with("+") \
		and not value.begins_with("-") and value.is_valid_hex_number(false)


func _same_typed_value(left: Variant, right: Variant) -> bool:
	return typeof(left) == typeof(right) and left == right


func _string_field_matches(root: Dictionary, field: String, expected: Variant, product: String) -> bool:
	if not root.has(field) or not root[field] is String:
		_error = "Nieprawidłowy typ pola %s w produkcie %s" % [field, product]
		return false
	if not expected is String:
		_error = "Nieprawidłowy typ oczekiwanej wartości pola %s dla produktu %s" % [field, product]
		return false
	if root[field] != expected:
		_error = "Niezgodna wartość pola %s w produkcie %s" % [field, product]
		return false
	return true


func _digest_field_matches(root: Dictionary, field: String, expected: Variant, product: String) -> bool:
	if not root.has(field) or not _hex_digest(root[field]):
		_error = "Nieprawidłowy SHA-256 w polu %s produktu %s" % [field, product]
		return false
	if not _hex_digest(expected):
		_error = "Nieprawidłowy oczekiwany SHA-256 dla pola %s produktu %s" % [field, product]
		return false
	if root[field] != expected:
		_error = "Niezgodny SHA-256 w polu %s produktu %s" % [field, product]
		return false
	return true


func _same_metadata(root: Dictionary, metadata: Dictionary) -> bool:
	for field in PROVENANCE:
		if not root.has(field) or not metadata.has(field) \
				or not _same_typed_value(root[field], metadata[field]):
			_error = "Produkt ADM2 ma niezgodne metadane: " + field
			return false
	for field in ["projected_crs", "meters_per_map_unit", "origin_easting_m", "origin_northing_m", "map_bounds"]:
		if not root.has(field) or not metadata.has(field) \
				or not _same_typed_value(root[field], metadata[field]):
			_error = "Produkt ADM2 ma niezgodny układ mapy: " + field
			return false
	if metadata.has("source_geometry_sha256"):
		if not _digest_field_matches(root, "source_geometry_sha256",
				metadata.source_geometry_sha256, "ADM2"):
			return false
	return true


func _load_catalog(root: Variant, catalog: Variant) -> Array[RegionDefinition]:
	if not root is Dictionary or not catalog is Object:
		_error = "Nieprawidłowy katalog ADM2"
		return []
	if not _integer(root.get("schema_version")) or root.schema_version != 1:
		_error = "Nieprawidłowa wersja katalogu ADM2"
		return []
	if not _integer(root.get("admin_level")) or root.admin_level != 2:
		_error = "Nieprawidłowy poziom lub warstwa katalogu ADM2"
		return []
	if not _string_field_matches(root, "source_layer", "A02_Granice_powiatow", CATALOG_FILE):
		return []
	if not _hex_digest(root.get("terc_archive_sha256")):
		_error = "Nieprawidłowy SHA-256 źródła TERC w katalogu ADM2"
		return []
	if not root.get("regions") is Array or not _integer(root.get("unit_count")) \
			or root.unit_count <= 0 or root.regions.size() != root.unit_count \
			or not _integer(root.get("adm1_parent_count")) or root.adm1_parent_count <= 0 \
			or not root.get("unit_type_counts") is Dictionary:
		_error = "Katalog ADM2 ma nieprawidłową liczbę jednostek lub rodziców"
		return []
	var adm1_ids: Array[String] = catalog.get_region_ids_at_level("PL", 1)
	var expected_parent_count: int = root.adm1_parent_count
	if root.dataset_id == "prg-pl-2025":
		expected_parent_count = 16
		if root.unit_count != 380 or not _unit_type_counts_match(root.unit_type_counts, POLAND_EXPECTED_TYPE_COUNTS):
			_error = "PRG 2025 powinien zawierać 380 powiatów: 314 ziemskich i 66 grodzkich"
			return []
	if adm1_ids.size() != expected_parent_count:
		_error = "Katalog ADM2 wymaga %d istniejących rodziców ADM1" % expected_parent_count
		return []
	var seen_ids := {}
	var seen_codes := {}
	var type_counts := {"land_county": 0, "city_with_county_rights": 0}
	var definitions: Array[RegionDefinition] = []
	for row in root.regions:
		if not row is Dictionary:
			_error = "Nieprawidłowy rekord w katalogu ADM2"
			return []
		for field in ["id", "name", "country_id", "parent_id", "source_code", "administrative_unit_type"]:
			if not row.get(field) is String or row[field].strip_edges().is_empty():
				_error = "Brak lub nieprawidłowy tekst w polu %s rekordu ADM2" % field
				return []
		if not _integer(row.get("admin_level")) or row.admin_level != 2:
			_error = "Nieprawidłowy admin_level w katalogu ADM2"
			return []
		var code: String = row.source_code
		var region_id: String = "PL-ADM2-" + code
		if code.length() != 4 or not _ascii_digits(code) or row.id != region_id \
				or row.country_id != "PL" or row.parent_id != "PL-ADM1-" + code.substr(0, 2):
			_error = "Nieprawidłowy kod TERYT lub hierarchia ADM2: " + row.id
			return []
		if seen_ids.has(region_id) or seen_codes.has(code) or catalog.get_region(region_id) != null:
			_error = "Powtórzony lub kolidujący identyfikator ADM2: " + region_id
			return []
		if not adm1_ids.has(row.parent_id):
			_error = "Nieznany rodzic ADM1 dla " + region_id
			return []
		var unit_type: String = row.administrative_unit_type
		if not type_counts.has(unit_type):
			_error = "Nieznany rodzaj jednostki ADM2: " + unit_type
			return []
		var reference: Variant = row.get("geometry_reference")
		if not reference is Dictionary or not reference.get("feature_id") is String \
				or reference.feature_id != code:
			_error = "Nieprawidłowe geometry_reference dla " + region_id
			return []
		for field in ["dataset_id", "source_crs", "administrative_reference_date", "geometry_snapshot_date"]:
			if not reference.has(field) or not root.has(field) \
					or not _same_typed_value(reference[field], root[field]):
				_error = "Niezgodne geometry_reference %s dla %s" % [field, region_id]
				return []
		var snapshot: String = "" if root.geometry_snapshot_date == null else root.geometry_snapshot_date
		var geo_ref := GeometryReference.new(root.dataset_id, code, root.source_crs,
			root.administrative_reference_date, snapshot)
		var definition := RegionDefinition.new(region_id, row.name, "PL", row.parent_id, 2,
			code, geo_ref, unit_type)
		if not definition.is_valid():
			_error = "Nieprawidłowa definicja ADM2: " + region_id
			return []
		seen_ids[region_id] = true
		seen_codes[code] = true
		type_counts[unit_type] += 1
		definitions.append(definition)
	if not _unit_type_counts_match(root.get("unit_type_counts"), type_counts):
		_error = "Liczności rodzajów jednostek ADM2 nie zgadzają się z nagłówkiem"
		return []
	var parent_ids := {}
	for definition in definitions:
		parent_ids[definition.parent_id] = true
	if parent_ids.size() != expected_parent_count or root.adm1_parent_count != parent_ids.size():
		_error = "ADM2 nie zawiera jednostek dla wszystkich rodziców ADM1"
		return []
	return definitions


func _ascii_digits(value: String) -> bool:
	for index in value.length():
		var codepoint := value.unicode_at(index)
		if codepoint < 48 or codepoint > 57:
			return false
	return not value.is_empty()


func _load_lod(root: Variant, lod: int, path: String, metadata: Dictionary,
		map_bounds: Array, catalog_sha256: String, terc_sha256: String) -> bool:
	if not root is Dictionary:
		_error = "Nieprawidłowy korzeń JSON w produkcie granic ADM2 LOD%d" % lod
		return false
	if not _same_metadata(root, metadata):
		return false
	if not _integer(root.get("adm2_border_schema_version")) or root.adm2_border_schema_version != 1 \
			or not _integer(root.get("admin_level")) or root.admin_level != 2 \
			or not _integer(root.get("lod")) or root.lod != lod \
			or not _finite_number(root.get("simplification_tolerance_m")) \
			or root.simplification_tolerance_m <= 0.0:
		_error = "Nieprawidłowy nagłówek granic ADM2 LOD%d" % lod
		return false
	var product_name := "granice ADM2 LOD%d" % lod
	if not _string_field_matches(root, "projected_crs", str(metadata.get("projected_crs", "")), product_name) \
			or not _string_field_matches(root, "vertex_layout", "flat_xy_line_pairs", product_name) \
			or not _digest_field_matches(root, "adm2_catalog_sha256", catalog_sha256, product_name) \
			or not _digest_field_matches(root, "terc_archive_sha256", terc_sha256, product_name):
		return false
	var vertices: Variant = root.get("vertices")
	if not vertices is Array or vertices.size() < 4 or vertices.size() % 4 != 0:
		_error = "Nieprawidłowy bufor segmentów ADM2 LOD%d" % lod
		return false
	var packed := PackedVector2Array()
	packed.resize(vertices.size() >> 1)
	var unique_segments := {}
	var bounds := Rect2(Vector2(map_bounds[0], map_bounds[1]),
		Vector2(map_bounds[2] - map_bounds[0], map_bounds[3] - map_bounds[1])).grow(0.001)
	for index in range(0, vertices.size(), 4):
		for offset in 4:
			if not _finite_number(vertices[index + offset]):
				_error = "Nieskończona współrzędna w granicach ADM2 LOD%d" % lod
				return false
		var first := Vector2(vertices[index], vertices[index + 1])
		var second := Vector2(vertices[index + 2], vertices[index + 3])
		if first == second:
			_error = "Segment ADM2 LOD%d ma zerową długość przy indeksie %d" % [lod, index / 4]
			return false
		if not bounds.has_point(first) or not bounds.has_point(second):
			_error = "Segment ADM2 LOD%d poza granicami mapy przy indeksie %d: %s -> %s, bounds=%s" \
				% [lod, index / 4, first, second, bounds]
			return false
		# Compare the actual float32 endpoints that will reach the line mesh.
		var a := first if first < second else second
		var b := second if first < second else first
		var key := Vector4(a.x, a.y, b.x, b.y)
		if unique_segments.has(key):
			_error = "Powtórzony segment granicy ADM2 LOD%d" % lod
			return false
		unique_segments[key] = true
		packed[index >> 1] = first
		packed[(index >> 1) + 1] = second
	_vertices[lod] = packed
	_lod_metadata[lod] = {
		"tolerance_m": float(root.simplification_tolerance_m),
		"segment_count": packed.size() / 2,
		"source_catalog_sha256": catalog_sha256,
	}
	return true


func load_into_catalog(path: String, metadata: Dictionary, catalog: Variant,
		map_bounds: Array) -> Error:
	_error = ""
	_vertices.clear()
	_lod_metadata.clear()
	_lod_paths.clear()
	_lod_context.clear()
	_lod_errors.clear()
	_package_reader = null
	if FileAccess.file_exists(path.path_join("geometry-manifest.json")):
		_package_reader = GeometryPackageReader.new()
		if _package_reader.load_from_directory(path) != OK:
			return _reject(ERR_INVALID_DATA, _package_reader.get_last_error())
	var catalog_path := path.path_join(CATALOG_FILE)
	var lod_paths := {1: path.path_join(LOD_FILES[1]), 2: path.path_join(LOD_FILES[2])}
	var any_file := FileAccess.file_exists(catalog_path)
	for lod in LOD_FILES:
		any_file = any_file or FileAccess.file_exists(lod_paths[lod]) \
			or (_package_reader != null and _package_reader.has_product(LOD_FILES[lod]))
	if not any_file:
		_error = "Brak opcjonalnych produktów ADM2; uruchom ponownie tools/gis/import_prg.py"
		return ERR_FILE_CANT_READ
	if not FileAccess.file_exists(catalog_path):
		return _reject(ERR_INVALID_DATA, "Niekompletny pakiet ADM2: brak " + CATALOG_FILE)
	var catalog_root: Variant = _read_json(catalog_path)
	if not catalog_root is Dictionary:
		return _reject(ERR_INVALID_DATA, _error)
	if not _same_metadata(catalog_root, metadata):
		return _reject(ERR_INVALID_DATA, _error)
	var catalog_bytes_hash := FileAccess.get_sha256(catalog_path)
	if not _hex_digest(catalog_bytes_hash):
		return _reject(ERR_FILE_CANT_READ, "Nie można sprawdzić SHA-256 katalogu ADM2")
	var definitions := _load_catalog(catalog_root, catalog)
	if not _error.is_empty():
		return _reject(ERR_INVALID_DATA, _error)
	var unit_count: Variant = catalog_root.get("unit_count")
	if not _integer(unit_count) or int(unit_count) != definitions.size():
		return _reject(ERR_INVALID_DATA, "Nieprawidłowa liczba jednostek w katalogu ADM2")
	for lod in LOD_FILES:
		if not FileAccess.file_exists(lod_paths[lod]) \
				and not (_package_reader != null and _package_reader.has_product(LOD_FILES[lod])):
			return _reject(ERR_INVALID_DATA, "Incomplete ADM2 package: missing " + LOD_FILES[lod])
	var status: Error = catalog.add_regions(definitions)
	if status != OK:
		return _reject(status, "Nie można atomowo zarejestrować ADM2: " + error_string(status))
	for lod in LOD_FILES:
		_lod_paths[lod] = lod_paths[lod]
		_lod_context[lod] = {
			"metadata": metadata.duplicate(true),
			"map_bounds": map_bounds.duplicate(),
			"catalog_sha256": catalog_bytes_hash,
			"terc_sha256": catalog_root.terc_archive_sha256,
		}
	_error = ""
	return OK
