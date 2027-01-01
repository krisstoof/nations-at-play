extends RefCounted

const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")

const MAX_EXACT_INTEGER := 9007199254740991
const REQUIRED_METADATA := [
	"schema_version", "dataset_id", "source_id", "source_name", "publisher",
	"publication_title", "publication_year", "source_url", "source_table", "source_page",
	"country_id", "admin_level", "reference_date", "administrative_reference_date", "unit",
	"expected_region_count", "expected_national_population", "is_synthetic",
	"runtime_data_file", "runtime_data_sha256", "data_collected_at", "updated_at"
]

var _error := ""
var _load_timing_ms := {"file_io_ms": 0.0, "json_parse_ms": 0.0}


func get_last_error() -> String:
	return _error


func get_load_timing_diagnostics() -> Dictionary:
	return _load_timing_ms.duplicate()


func _add_load_timing(key: String, started_usec: int) -> void:
	_load_timing_ms[key] = float(_load_timing_ms.get(key, 0.0)) \
		+ float(Time.get_ticks_usec() - started_usec) / 1000.0


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		_error = "Missing population file: " + path
		return null
	var io_started_usec := Time.get_ticks_usec()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_add_load_timing("file_io_ms", io_started_usec)
		_error = "Cannot open population file: " + path
		return null
	var contents := file.get_as_text()
	_add_load_timing("file_io_ms", io_started_usec)
	var parser := JSON.new()
	var parse_started_usec := Time.get_ticks_usec()
	var parse_error := parser.parse(contents)
	_add_load_timing("json_parse_ms", parse_started_usec)
	if parse_error != OK:
		_error = "%s line %d: %s" % [path, parser.get_error_line(), parser.get_error_message()]
		return null
	return parser.data


func _integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= 0 and value == floor(value)


func _date(value: Variant) -> bool:
	return value is String and DomainDate.is_valid(value)


func _valid_metadata(metadata: Variant) -> bool:
	if not metadata is Dictionary or not metadata.has_all(REQUIRED_METADATA):
		_error = "Population metadata is missing required fields"
		return false
	for key in ["schema_version", "publication_year", "source_page", "admin_level", "expected_region_count", "expected_national_population"]:
		if not _integer(metadata[key]):
			_error = "Invalid integer metadata field: " + key
			return false
	for key in ["dataset_id", "source_id", "source_name", "publisher", "publication_title", "source_url",
			"source_table", "country_id", "unit", "runtime_data_file", "data_collected_at", "updated_at"]:
		if not metadata[key] is String or metadata[key].strip_edges().is_empty():
			_error = "Invalid text metadata field: " + key
			return false
	for key in ["runtime_data_sha256"]:
		if not metadata[key] is String or metadata[key].length() != 64 \
				or metadata[key].begins_with("+") or metadata[key].begins_with("-") \
				or not metadata[key].is_valid_hex_number(false):
			_error = "Invalid SHA-256 metadata field: " + key
			return false
	var source_file_key := "source_data_file" if metadata.has("source_data_file") else "source_csv"
	var source_hash_key := "source_data_sha256" if metadata.has("source_data_sha256") else "source_csv_sha256"
	if not metadata.has(source_file_key) or not metadata.has(source_hash_key) \
			or not metadata[source_file_key] is String or metadata[source_file_key].strip_edges().is_empty() \
			or not metadata[source_hash_key] is String or metadata[source_hash_key].length() != 64 \
			or not metadata[source_hash_key].is_valid_hex_number(false):
		_error = "Population source file and SHA-256 are required"
		return false
	if not _date(metadata.reference_date) or not _date(metadata.administrative_reference_date) \
			or not _date(metadata.data_collected_at) or not _date(metadata.updated_at):
		_error = "Invalid population metadata date"
		return false
	if not metadata.source_url.begins_with("https://"):
		_error = "Unsupported publication provenance"
		return false
	if metadata.has("value_status") and metadata.value_status not in ["observed", "estimate"]:
		_error = "Unsupported population value status"
		return false
	if metadata.source_id.begins_with("WORLD_BANK-") and metadata.get("value_status") != "estimate":
		_error = "World Bank annual population must be marked as an estimate"
		return false
	var supported: bool = metadata.schema_version >= 1 and metadata.schema_version <= 2 \
		and metadata.admin_level <= 2 and metadata.unit == "persons" \
		and metadata.is_synthetic is bool and metadata.is_synthetic == false \
		and metadata.expected_region_count > 0 and metadata.expected_national_population > 0
	if not supported:
		_error = "Unsupported population dataset metadata values"
	return supported


func load_into_catalog(metadata_path: String, catalog: WorldCatalog) -> Error:
	_load_timing_ms = {"file_io_ms": 0.0, "json_parse_ms": 0.0}
	_error = ""
	if catalog == null:
		_error = "Population target catalog is unavailable"
		return ERR_INVALID_PARAMETER
	var metadata: Variant = _read_json(metadata_path)
	if metadata is Dictionary and metadata.get("datasets") is Array:
		return _load_index_into_catalog(metadata_path, metadata, catalog)
	if not _valid_metadata(metadata):
		if _error.is_empty():
			_error = "Invalid population metadata"
		return ERR_INVALID_DATA
	var data_path: String = metadata.runtime_data_file
	var hash_started_usec := Time.get_ticks_usec()
	var data_hash := FileAccess.get_sha256(data_path)
	_add_load_timing("file_io_ms", hash_started_usec)
	if data_hash.is_empty() or data_hash != metadata.runtime_data_sha256:
		_error = "Population data is missing or its SHA-256 does not match metadata"
		return ERR_FILE_CANT_READ
	# Verify checked-in source artifacts when available. Exported builds may contain
	# only the generated runtime JSON.
	var source_file_key := "source_data_file" if metadata.has("source_data_file") else "source_csv"
	var source_hash_key := "source_data_sha256" if metadata.has("source_data_sha256") else "source_csv_sha256"
	if FileAccess.file_exists(metadata[source_file_key]):
		hash_started_usec = Time.get_ticks_usec()
		var csv_hash := FileAccess.get_sha256(metadata[source_file_key])
		_add_load_timing("file_io_ms", hash_started_usec)
		if csv_hash.is_empty() or csv_hash != metadata[source_hash_key]:
			_error = "Population source SHA-256 does not match metadata"
			return ERR_INVALID_DATA
	var parsed: Variant = _read_json(data_path)
	if not parsed is Dictionary or not parsed.get("records") is Array:
		_error = "Invalid population records"
		return ERR_INVALID_DATA
	if parsed.get("schema_version") != 1 or parsed.get("dataset_id") != metadata.dataset_id \
			or parsed.get("region_count") != metadata.expected_region_count \
			or parsed.get("national_population_people") != metadata.expected_national_population \
			or parsed.records.size() != metadata.expected_region_count:
		_error = "Population data and metadata disagree"
		return ERR_INVALID_DATA
	var catalog_region_ids := catalog.get_region_ids_at_level(metadata.country_id, int(metadata.admin_level))
	if catalog.get_country(metadata.country_id) == null or catalog_region_ids.size() != metadata.expected_region_count:
		_error = "WorldCatalog does not contain the expected region set for %s at ADM%d" % [
			metadata.country_id, metadata.admin_level
		]
		return ERR_INVALID_DATA
	var catalog_ids := {}
	for catalog_id in catalog_region_ids:
		catalog_ids[catalog_id] = true
	var snapshots: Array = []
	var ids := {}
	var total := 0
	for row in parsed.records:
		if not row is Dictionary or not row.get("region_id") is String \
				or not _integer(row.get("population_people")):
			_error = "Invalid population record"
			return ERR_INVALID_DATA
		var region_id: String = row.region_id
		var source_code: Variant = row.get("source_code", row.get("teryt_code"))
		var region := catalog.get_region(region_id)
		if ids.has(region_id) or not catalog_ids.has(region_id) or not source_code is String \
				or source_code.is_empty() or region == null or region.id != region_id \
				or region.source_code != source_code \
				or region.country_id != metadata.country_id or region.admin_level != metadata.admin_level:
			_error = "Duplicate or unmatched population region: " + region_id
			return ERR_INVALID_DATA
		var population_value: Variant = row.population_people
		if population_value > metadata.expected_national_population:
			_error = "Population for %s exceeds expected national population %d" % [
				region_id, metadata.expected_national_population
			]
			return ERR_INVALID_DATA
		var population: int = int(population_value)
		if total > MAX_EXACT_INTEGER - population:
			_error = "Population total exceeds safe integer range for " + metadata.dataset_id
			return ERR_INVALID_DATA
		ids[region_id] = true
		total += population
		snapshots.append(PopulationSnapshot.new(region_id, population, metadata.source_id,
			metadata.reference_date, metadata.is_synthetic, metadata.source_name))
	if ids.size() != catalog_ids.size() or ids.size() != metadata.expected_region_count:
		_error = "Population records do not cover the complete WorldCatalog region set"
		return ERR_INVALID_DATA
	if total != metadata.expected_national_population:
		_error = "Population total mismatch for %s: expected %d, received %d, difference %d" % [
			metadata.dataset_id, metadata.expected_national_population, total,
			total - metadata.expected_national_population
		]
		return ERR_INVALID_DATA
	var status: Error = catalog.add_population_snapshots(snapshots)
	if status != OK:
		_error = "Cannot register population snapshots: " + error_string(status)
	return status


func _load_index_into_catalog(index_path: String, index: Dictionary, catalog: WorldCatalog) -> Error:
	if index.get("schema_version") != 1 or index.datasets.is_empty():
		_error = "Invalid population dataset index"
		return ERR_INVALID_DATA
	var staging := WorldCatalog.new()
	for country_id in catalog.get_country_ids():
		var country = catalog.get_country(country_id)
		if staging.add_country(country) != OK:
			_error = "Cannot stage population catalog country " + country_id
			return ERR_INVALID_DATA
		for region_id in catalog.get_region_ids(country_id):
			if staging.add_region(catalog.get_region(region_id)) != OK:
				_error = "Cannot stage population catalog region " + region_id
				return ERR_INVALID_DATA
			var existing = catalog.get_population_snapshot(region_id)
			if existing != null and staging.add_population_snapshot(existing) != OK:
				_error = "Cannot stage existing population snapshot " + region_id
				return ERR_INVALID_DATA
	var base_directory := index_path.get_base_dir()
	var metadata_paths := {}
	for row in index.datasets:
		if not row is Dictionary or not row.get("metadata_file") is String:
			_error = "Invalid population dataset index entry"
			return ERR_INVALID_DATA
		var relative_path: String = row.metadata_file
		if relative_path.is_empty() or metadata_paths.has(relative_path):
			_error = "Duplicate or empty population metadata path"
			return ERR_INVALID_DATA
		metadata_paths[relative_path] = true
		var metadata_path := relative_path if relative_path.begins_with("res://") \
			or relative_path.begins_with("user://") or relative_path.is_absolute_path() \
			else base_directory.path_join(relative_path)
		var dataset_loader = get_script().new()
		var dataset_status: Error = dataset_loader.load_into_catalog(metadata_path, staging)
		if dataset_status != OK:
			_error = dataset_loader.get_last_error()
			return dataset_status
	var pending: Array = []
	for country_id in catalog.get_country_ids():
		for region_id in catalog.get_region_ids(country_id):
			if catalog.get_population_snapshot(region_id) == null:
				var snapshot = staging.get_population_snapshot(region_id)
				if snapshot != null:
					pending.append(snapshot)
	var status: Error = catalog.add_population_snapshots(pending)
	if status != OK:
		_error = "Cannot atomically register indexed population snapshots: " + error_string(status)
	return status
