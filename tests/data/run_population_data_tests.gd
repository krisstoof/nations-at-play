extends SceneTree

const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const GeometryReference = preload("res://scripts/domain/geography/geometry_reference.gd")
const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const PopulationLoader = preload("res://scripts/data/population_data_loader.gd")

const CODES := ["02", "04", "06", "08", "10", "12", "14", "16", "18", "20", "22", "24", "26", "28", "30", "32"]
const COUNTS := [2868242, 1984479, 1996440, 969819, 2345924, 3429084, 5508322, 930296,
	2062997, 1132641, 2359493, 4291441, 1157991, 1349172, 3479986, 1622760]
const TOTAL := 37489087

var passed := 0
var failed := 0
var root_path := ""


func _initialize() -> void:
	quit(1)
	root_path = "res://.godot/population-tests-" + str(Time.get_ticks_usec())
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root_path)) != OK:
		printerr("Cannot create population test directory")
		return
	test_success()
	test_failures_are_atomic()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(root_path.path_join("metadata.json")))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(root_path.path_join("population.json")))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(root_path))
	print("Population data tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func make_catalog(with_sentinel := false) -> Catalog:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for code: String in CODES:
		var id := "PL-ADM1-" + code
		var reference := GeometryReference.new("fixture", code, "EPSG:4258", "2025-01-01")
		catalog.add_region(Region.new(id, "Test", "PL", "PL", 1, code, reference))
	if with_sentinel:
		catalog.add_population_snapshot(preload("res://scripts/domain/population/population_snapshot.gd").new(
			"PL-ADM1-32", 7, "existing", "2024-12-31", false))
	return catalog


func base_metadata(data_path: String) -> Dictionary:
	return {
		"schema_version": 1,
		"dataset_id": "gus-pl-adm1-population-2024-12-31",
		"source_id": "GUS-RD-2025-II",
		"source_name": "GUS - Rocznik Demograficzny 2025, table II",
		"publisher": "GUS", "publication_title": "Rocznik Demograficzny 2025",
		"publication_year": 2025, "source_url": "https://example.invalid/source.pdf",
		"source_table": "II", "source_page": 34, "country_id": "PL", "admin_level": 1,
		"reference_date": "2024-12-31", "administrative_reference_date": "2025-01-01",
		"unit": "persons", "expected_region_count": 16, "expected_national_population": TOTAL,
		"is_synthetic": false, "source_csv": "res://missing.csv", "source_csv_sha256": "a".repeat(64),
		"runtime_data_file": data_path, "runtime_data_sha256": "",
		"data_collected_at": "2026-12-15", "updated_at": "2026-12-15"
	}


func runtime_data() -> Dictionary:
	var rows: Array = []
	for index in CODES.size():
		rows.append({"region_id": "PL-ADM1-" + CODES[index], "teryt_code": CODES[index],
			"population_people": COUNTS[index]})
	return {"schema_version": 1, "dataset_id": "gus-pl-adm1-population-2024-12-31",
		"region_count": 16, "national_population_people": TOTAL, "records": rows}


func write_fixture(metadata: Dictionary, data: Dictionary) -> void:
	var data_path: String = root_path.path_join("population.json")
	var data_file := FileAccess.open(data_path, FileAccess.WRITE)
	data_file.store_string(JSON.stringify(data, "\t") + "\n")
	data_file.close()
	if metadata.has("runtime_data_sha256") and metadata.runtime_data_sha256 is String \
			and metadata.runtime_data_sha256.is_empty():
		metadata.runtime_data_sha256 = FileAccess.get_sha256(data_path)
	var meta_file := FileAccess.open(root_path.path_join("metadata.json"), FileAccess.WRITE)
	meta_file.store_string(JSON.stringify(metadata, "\t") + "\n")
	meta_file.close()


func read_fixtures() -> Array:
	var meta_file := FileAccess.open(root_path.path_join("metadata.json"), FileAccess.READ)
	var data_file := FileAccess.open(root_path.path_join("population.json"), FileAccess.READ)
	return [JSON.parse_string(meta_file.get_as_text()), JSON.parse_string(data_file.get_as_text())]


func test_success() -> void:
	var metadata := base_metadata(root_path.path_join("population.json"))
	write_fixture(metadata, runtime_data())
	var catalog := make_catalog()
	var loader := PopulationLoader.new()
	var status: Error = loader.load_into_catalog(root_path.path_join("metadata.json"), catalog)
	check(status == OK, "valid dataset loads: " + loader.get_last_error())
	var total := 0
	for index in CODES.size():
		var snapshot = catalog.get_population_snapshot("PL-ADM1-" + CODES[index])
		check(snapshot != null and snapshot.total_population == COUNTS[index]
			and snapshot.source_id == "GUS-RD-2025-II" and not snapshot.is_synthetic,
			"exact population and provenance " + CODES[index])
		total += snapshot.total_population if snapshot != null else 0
	check(total == TOTAL, "national total")
	catalog.seal()
	check(catalog.add_population_snapshots([]) == ERR_LOCKED, "sealed catalog remains immutable")
	var production_catalog := make_catalog()
	var production_loader := PopulationLoader.new()
	var production_status: Error = production_loader.load_into_catalog(
		"res://data/population/pl-adm1-2024/metadata.json", production_catalog)
	check(production_status == OK, "checked-in GUS metadata, CSV and runtime JSON load: "
		+ production_loader.get_last_error())
	var mazowieckie = production_catalog.get_population_snapshot("PL-ADM1-14")
	check(mazowieckie != null and mazowieckie.total_population == 5508322
		and mazowieckie.source_id == "GUS-RD-2025-II" and not mazowieckie.is_synthetic,
		"production source includes exact Mazowieckie snapshot and provenance")


func test_failures_are_atomic() -> void:
	var valid_data := runtime_data()
	var failure_cases := ["metadata hash missing", "metadata hash type", "wrong data hash",
		"missing source hash", "bad source hash", "invalid date type", "bad admin type", "synthetic type", "wrong total", "duplicate region",
		"wrong TERYT", "negative count", "missing record", "dataset mismatch"]
	for defect in failure_cases:
		var metadata := base_metadata(root_path.path_join("population.json"))
		var data := valid_data.duplicate(true)
		match defect:
			"metadata hash missing": metadata.erase("runtime_data_sha256")
			"metadata hash type": metadata.expected_region_count = "16"
			"wrong data hash": metadata.runtime_data_sha256 = "f".repeat(64)
			"missing source hash": metadata.erase("source_csv_sha256")
			"bad source hash": metadata.source_csv_sha256 = "not-a-sha"
			"invalid date type": metadata.reference_date = 20241231
			"bad admin type": metadata.admin_level = true
			"synthetic type": metadata.is_synthetic = "false"
			"wrong total": data.records[0].population_people += 1
			"duplicate region": data.records[1].region_id = data.records[0].region_id
			"wrong TERYT": data.records[0].teryt_code = "04"
			"negative count": data.records[0].population_people = -1
			"missing record": data.records.pop_back()
			"dataset mismatch": data.dataset_id = "other"
		write_fixture(metadata, data)
		# Preserve an existing value while each invalid candidate is rejected.
		var catalog := make_catalog(true)
		var loader := PopulationLoader.new()
		var result: Error = loader.load_into_catalog(root_path.path_join("metadata.json"), catalog)
		check(result != OK and catalog.get_population_snapshot("PL-ADM1-02") == null
			and catalog.get_population_snapshot("PL-ADM1-32").total_population == 7,
			"reject without partial catalog mutation: " + defect)
	# A collision on the last region exercises transactionality at the catalog boundary.
	write_fixture(base_metadata(root_path.path_join("population.json")), valid_data)
	var conflicted := make_catalog(true)
	var conflict_loader := PopulationLoader.new()
	check(conflict_loader.load_into_catalog(root_path.path_join("metadata.json"), conflicted) != OK
		and conflicted.get_population_snapshot("PL-ADM1-02") == null
		and conflicted.get_population_snapshot("PL-ADM1-32").total_population == 7,
		"late catalog conflict does not partially register earlier snapshots")
