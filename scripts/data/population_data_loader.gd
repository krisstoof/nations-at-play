extends RefCounted

const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")

const EXPECTED_DATASET_ID := "gus-pl-adm1-population-2024-12-31"
const EXPECTED_SOURCE_ID := "GUS-RD-2025-II"
const MAX_EXACT_INTEGER := 9007199254740991
const REQUIRED_METADATA := [
	"schema_version", "dataset_id", "source_id", "source_name", "publisher",
	"publication_title", "publication_year", "source_url", "source_table", "source_page",
	"country_id", "admin_level", "reference_date", "administrative_reference_date", "unit",
	"expected_region_count", "expected_national_population", "is_synthetic",
	"source_csv", "source_csv_sha256", "runtime_data_file", "runtime_data_sha256", "data_collected_at", "updated_at"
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


func _ascii_digits(value: String) -> bool:
	if value.is_empty():
		return false
	for index in value.length():
		var codepoint := value.unicode_at(index)
		if codepoint < 48 or codepoint > 57:
			return false
	return true


func _valid_metadata(metadata: Variant) -> bool:
	if not metadata is Dictionary or not metadata.has_all(REQUIRED_METADATA):
		_error = "Population metadata is missing required fields"
		return false
	for key in ["schema_version", "publication_year", "source_page", "admin_level", "expected_region_count", "expected_national_population"]:
		if not _integer(metadata[key]):
			_error = "Invalid integer metadata field: " + key
			return false
	for key in ["dataset_id", "source_id", "source_name", "publisher", "publication_title", "source_url",
			"source_table", "country_id", "unit", "source_csv", "runtime_data_file", "data_collected_at", "updated_at"]:
		if not metadata[key] is String or metadata[key].strip_edges().is_empty():
			_error = "Invalid text metadata field: " + key
			return false
	for key in ["source_csv_sha256", "runtime_data_sha256"]:
		if not metadata[key] is String or metadata[key].length() != 64 \
				or metadata[key].begins_with("+") or metadata[key].begins_with("-") \
				or not metadata[key].is_valid_hex_number(false):
			_error = "Invalid SHA-256 metadata field: " + key
			return false
	if not _date(metadata.reference_date) or not _date(metadata.administrative_reference_date) \
			or not _date(metadata.data_collected_at) or not _date(metadata.updated_at):
		_error = "Invalid population metadata date"
		return false
	if metadata.source_table != "II" or metadata.source_page != 34 \
			or metadata.publisher != "GUS" \
			or metadata.publication_title != "Rocznik Demograficzny 2025" \
			or not metadata.source_url.begins_with("https://"):
		_error = "Unsupported publication provenance"
		return false
	var supported: bool = metadata.schema_version == 1 and metadata.dataset_id == EXPECTED_DATASET_ID \
		and metadata.source_id == EXPECTED_SOURCE_ID and metadata.country_id == "PL" \
		and metadata.admin_level == 1 and metadata.unit == "persons" and metadata.is_synthetic is bool \
		and metadata.is_synthetic == false and metadata.publication_year == 2025 \
		and metadata.reference_date == "2024-12-31" \
		and metadata.administrative_reference_date == "2025-01-01" \
		and metadata.expected_region_count == 16 and metadata.expected_national_population == 37489087
	if not supported:
		_error = "Population metadata values do not match the supported GUS dataset"
	return supported


func load_into_catalog(metadata_path: String, catalog: WorldCatalog) -> Error:
	_load_timing_ms = {"file_io_ms": 0.0, "json_parse_ms": 0.0}
	_error = ""
	if catalog == null:
		_error = "Population target catalog is unavailable"
		return ERR_INVALID_PARAMETER
	var metadata: Variant = _read_json(metadata_path)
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
	# The source table is bundled in the project for auditability but excluded from
	# Godot's importer. Exported builds may contain only the generated runtime JSON.
	if FileAccess.file_exists(metadata.source_csv):
		hash_started_usec = Time.get_ticks_usec()
		var csv_hash := FileAccess.get_sha256(metadata.source_csv)
		_add_load_timing("file_io_ms", hash_started_usec)
		if csv_hash.is_empty() or csv_hash != metadata.source_csv_sha256:
			_error = "Population source CSV SHA-256 does not match metadata"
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
		if not row is Dictionary or not row.get("region_id") is String or not row.get("teryt_code") is String \
				or not _integer(row.get("population_people")):
			_error = "Invalid population record"
			return ERR_INVALID_DATA
		var region_id: String = row.region_id
		var teryt_code: String = row.teryt_code
		var region := catalog.get_region(region_id)
		if ids.has(region_id) or not catalog_ids.has(region_id) or teryt_code.length() != 2 \
				or not _ascii_digits(teryt_code) \
				or region == null or region.id != region_id or region.source_code != teryt_code \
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
