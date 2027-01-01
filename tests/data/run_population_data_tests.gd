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
	test_index_is_atomic()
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


func make_catalog(with_sentinel := false, variant := "") -> Catalog:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	if variant in ["wrong_country", "other_country"]:
		catalog.add_country(Country.new("ZZ", "Test country", "ZZ"))
	if variant == "wrong_level":
		var root_reference := GeometryReference.new("fixture", "00", "EPSG:4258", "2025-01-01")
		catalog.add_region(Region.new("PL-ADM1-00", "Test root", "PL", "PL", 1, "00", root_reference))
	for code: String in CODES:
		var id := "PL-ADM1-" + code
		var source_code := code
		if variant == "swapped_codes":
			if code == "02":
				source_code = "04"
			elif code == "04":
				source_code = "02"
		var country_id := "ZZ" if variant == "wrong_country" and code == "02" else "PL"
		var admin_level := 2 if variant == "wrong_level" and code == "02" else 1
		var parent_id := "PL-ADM1-00" if admin_level == 2 else country_id
		var reference := GeometryReference.new("fixture", source_code, "EPSG:4258", "2025-01-01")
		catalog.add_region(Region.new(id, "Test", country_id, parent_id, admin_level, source_code, reference))
	if variant == "extra_adm1":
		var extra_ref := GeometryReference.new("fixture", "99", "EPSG:4258", "2025-01-01")
		catalog.add_region(Region.new("PL-ADM1-99", "Extra ADM1", "PL", "PL", 1, "99", extra_ref))
	if variant in ["extra_adm2", "other_country"]:
		var child_ref := GeometryReference.new("fixture", "0201", "EPSG:4258", "2025-01-01")
		catalog.add_region(Region.new("PL-ADM2-0201", "Extra ADM2", "PL", "PL-ADM1-02", 2, "0201", child_ref))
	if variant == "other_country":
		var foreign_ref := GeometryReference.new("fixture", "01", "EPSG:4258", "2025-01-01")
		catalog.add_region(Region.new("ZZ-ADM1-01", "Foreign", "ZZ", "ZZ", 1, "01", foreign_ref))
	if with_sentinel:
		catalog.add_population_snapshot(preload("res://scripts/domain/population/population_snapshot.gd").new(
			"PL-ADM1-32", 7, "existing", "2024-12-31", false))
	return catalog


func make_population_index_catalog() -> Catalog:
	var catalog := make_catalog()
	var identity_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(
		"res://data/europe/country_catalog.json"))
	for definition in identity_data.get("countries", []):
		var country_id: String = definition.id
		var source_code := ""
		for source_id in definition.get("source_ids", []):
			if source_id.get("field") == "import.iso_alpha3":
				source_code = source_id.value
		if source_code.is_empty():
			continue
		if country_id != "PL":
			catalog.add_country(Country.new(country_id, definition.name, source_code))
		if country_id != "PL":
			var adm0_reference := GeometryReference.new("fixture", source_code, "EPSG:3035", "2025-01-01")
			catalog.add_region(Region.new("ADM0-" + country_id, definition.name, country_id,
				country_id, 0, source_code, adm0_reference, "country"))
	var registry := FileAccess.open("res://docs/data/NEIGHBOR_ADM1_REGISTRY.csv", FileAccess.READ)
	registry.get_csv_line()
	while not registry.eof_reached():
		var row := registry.get_csv_line()
		if row.size() > 2 and row[0] in ["DE", "CZ", "SK"] \
				and row[2] == "nuts-2024-adm1-register":
			var country_id: String = row[0]
			var code: String = row[1]
			var reference := GeometryReference.new("fixture", code, "EPSG:3035", "2025-01-01")
			catalog.add_region(Region.new(country_id + "-ADM1-" + code, row[5], country_id,
				country_id, 1, code, reference))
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
	var production_catalog := make_population_index_catalog()
	var production_loader := PopulationLoader.new()
	var production_status: Error = production_loader.load_into_catalog(
		"res://data/population/index.json", production_catalog)
	check(production_status == OK, "checked-in population index loads GUS metadata, CSV and runtime JSON: "
		+ production_loader.get_last_error())
	check(production_catalog.get_region("ADM0-PL") == null
		and production_catalog.get_population_snapshot("ADM0-PL") == null,
		"Poland remains ADM1-only in WorldCatalog and is not assigned a synthetic ADM0")
	var mazowieckie = production_catalog.get_population_snapshot("PL-ADM1-14")
	check(mazowieckie != null and mazowieckie.total_population == 5508322
		and mazowieckie.source_id == "GUS-RD-2025-II" and not mazowieckie.is_synthetic,
		"production source includes exact Mazowieckie snapshot and provenance")
	var production_total := 0
	for index in CODES.size():
		var reference_snapshot = production_catalog.get_population_snapshot("PL-ADM1-" + CODES[index])
		check(reference_snapshot != null and reference_snapshot.total_population == COUNTS[index],
			"production value matches reference for TERYT " + CODES[index])
		production_total += reference_snapshot.total_population if reference_snapshot != null else 0
	check(production_total == TOTAL, "all production snapshots match the national reference total")
	var extended_catalog := make_catalog(false, "other_country")
	var extended_loader := PopulationLoader.new()
	check(extended_loader.load_into_catalog(root_path.path_join("metadata.json"), extended_catalog) == OK,
		"complete PL ADM1 remains valid with ADM2 and another country in WorldCatalog")


func test_failures_are_atomic() -> void:
	var valid_data := runtime_data()
	var failure_cases := ["metadata hash missing", "metadata hash type", "wrong data hash",
		"missing source hash", "bad source hash", "invalid date type", "bad admin type", "synthetic type",
		"wrong total", "single exceeds total", "duplicate region",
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
			"single exceeds total": data.records[0].population_people = TOTAL + 1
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
		if defect == "wrong total":
			check(loader.get_last_error().contains("gus-pl-adm1-population-2024-12-31")
				and loader.get_last_error().contains("expected 37489087")
				and loader.get_last_error().contains("received 37489088")
				and loader.get_last_error().contains("difference 1"),
			"aggregate mismatch reports dataset, expected, actual and difference")
	# A collision on the last region exercises transactionality at the catalog boundary.
	write_fixture(base_metadata(root_path.path_join("population.json")), valid_data)
	var conflicted := make_catalog(true)
	var conflict_loader := PopulationLoader.new()
	check(conflict_loader.load_into_catalog(root_path.path_join("metadata.json"), conflicted) != OK
		and conflicted.get_population_snapshot("PL-ADM1-02") == null
		and conflicted.get_population_snapshot("PL-ADM1-32").total_population == 7,
		"late catalog conflict does not partially register earlier snapshots")
	for variant in ["swapped_codes", "wrong_country", "wrong_level", "extra_adm1"]:
		write_fixture(base_metadata(root_path.path_join("population.json")), valid_data)
		var catalog := make_catalog(true, variant)
		var loader := PopulationLoader.new()
		check(loader.load_into_catalog(root_path.path_join("metadata.json"), catalog) != OK
			and catalog.get_population_snapshot("PL-ADM1-02") == null
			and catalog.get_population_snapshot("PL-ADM1-32").total_population == 7,
			"reject incompatible WorldCatalog without partial registration: " + variant)


func test_index_is_atomic() -> void:
	write_fixture(base_metadata(root_path.path_join("population.json")), runtime_data())
	var index_path := root_path.path_join("index.json")
	var index_file := FileAccess.open(index_path, FileAccess.WRITE)
	index_file.store_string(JSON.stringify({"schema_version": 1, "datasets": [
		{"metadata_file": "metadata.json"}, {"metadata_file": "missing.json"}
	]}, "\t"))
	index_file.close()
	var catalog := make_catalog()
	var loader := PopulationLoader.new()
	check(loader.load_into_catalog(index_path, catalog) != OK
		and catalog.get_population_snapshot("PL-ADM1-02") == null,
		"invalid later dataset leaves the population index uncommitted")
	index_file = FileAccess.open(index_path, FileAccess.WRITE)
	index_file.store_string(JSON.stringify({"schema_version": 1, "datasets": [
		{"metadata_file": "metadata.json"}
	]}, "\t"))
	index_file.close()
	check(loader.load_into_catalog(index_path, catalog) == OK
		and catalog.get_population_snapshot("PL-ADM1-02").total_population == COUNTS[0],
		"valid population index registers its complete dataset")
