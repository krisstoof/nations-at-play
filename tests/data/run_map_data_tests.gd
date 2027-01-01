extends SceneTree

const Loader = preload("res://scripts/data/map_data_loader.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const RegionInfoViewModel = preload("res://scripts/ui/region_info_view_model.gd")
const PRG_SOURCE_ARCHIVE_SHA256 := "dfc0fa754a154940feeaa7a9801075e9b1e8d463450c9c42308bb372c749b0fb"
const ID = "PL-ADM1-02"
const REAL_PATH = "res://data/generated/prg-pl-2025"

var loader := Loader.new()
var directory := "res://.godot/map-test-" + str(Time.get_ticks_usec())
var passed := 0
var failed := 0


func _real_data_path() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--real-data="):
			return argument.trim_prefix("--real-data=")
	return REAL_PATH


func _initialize() -> void:
	quit(1)
	var complete := integration() if "--real" in OS.get_cmdline_user_args() else synthetic()
	check(complete, "suite completed")
	print("Map tests: %d passed, %d failed" % [passed, failed])
	if failed == 0:
		quit(0)


func check(ok: bool, message: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", message, " ", loader.get_last_error())


func fixture() -> Array:
	var ref := {"dataset_id": "synthetic", "source_crs": "EPSG:4258",
		"administrative_reference_date": "2025-01-01", "geometry_snapshot_date": null}
	var admin := ref.duplicate()
	ref.feature_id = "02"
	admin.schema_version = 1
	admin.source_archive_sha256 = "a".repeat(64)
	admin.countries = [{"id": "PL", "name": "Polska", "source_code": "PL"}]
	admin.regions = [{"id": ID, "name": "synthetic", "country_id": "PL", "parent_id": "PL",
		"source_code": "02", "admin_level": 1, "geometry_reference": ref}]
	var parts := [
		{"exterior": [[0,0],[0,4],[4,4],[4,0],[0,0]], "holes": [[[1,1],[2,1],[1,2],[1,1]]]},
		{"exterior": [[5,0],[5,1],[6,0],[5,0]], "holes": []}
	]
	var data := {"schema_version": 1, "dataset_id": "synthetic", "source_crs": "EPSG:4258",
		"source_archive_sha256": admin.source_archive_sha256,
		"administrative_reference_date": "2025-01-01", "geometry_snapshot_date": null,
		"projected_crs": "EPSG:2180", "origin_easting_m": 1, "origin_northing_m": 2,
		"meters_per_map_unit": 1000, "map_bounds": [0,0,6,4],
		"regions": [{"region_id": ID, "source_geometry_type": "MultiPolygon",
			"bbox": [0,0,6,4], "projected_area_m2": 16000000, "polygons": parts}]}
	return [admin, data]


func fixture_with_country_scoped_duplicate_code() -> Array:
	var pair := fixture()
	var admin: Dictionary = pair[0]
	var geometry: Dictionary = pair[1]
	admin.countries.append({"id": "AD", "name": "Andorra", "source_code": "AND"})
	var second_region: Dictionary = admin.regions[0].duplicate(true)
	second_region.id = "AD-ADM1-02"
	second_region.name = "Synthetic Andorra region"
	second_region.country_id = "AD"
	second_region.parent_id = "AD"
	admin.regions.append(second_region)
	var second_geometry: Dictionary = geometry.regions[0].duplicate(true)
	second_geometry.region_id = second_region.id
	geometry.regions.append(second_geometry)
	return pair


func verified_legacy_prg_fixture() -> Array:
	var admin := {
		"schema_version": 1, "dataset_id": "prg-pl-2025", "source_crs": "EPSG:4258",
		"source_archive_sha256": PRG_SOURCE_ARCHIVE_SHA256,
		"administrative_reference_date": "2025-01-01", "geometry_snapshot_date": null,
		"countries": [{"id": "PL", "name": "Polska", "source_code": "PL"}],
		"regions": []
	}
	var geometry := {
		"schema_version": 1, "dataset_id": "prg-pl-2025", "source_crs": "EPSG:4258",
		"source_archive_sha256": PRG_SOURCE_ARCHIVE_SHA256,
		"administrative_reference_date": "2025-01-01", "geometry_snapshot_date": null,
		"projected_crs": "EPSG:2180", "origin_easting_m": 0, "origin_northing_m": 0,
		"meters_per_map_unit": 1000, "map_bounds": [0, 0, 16, 1], "regions": []
	}
	for index in 16:
		var source_code := "%02d" % (index + 1)
		var region_id := "PL-ADM1-" + source_code
		var reference := {"dataset_id": "prg-pl-2025", "feature_id": source_code,
			"source_crs": "EPSG:4258", "administrative_reference_date": "2025-01-01",
			"geometry_snapshot_date": null}
		admin.regions.append({"id": region_id, "name": "Województwo " + source_code,
			"country_id": "PL", "parent_id": "PL", "source_code": source_code,
			"admin_level": 1, "geometry_reference": reference})
		var west := float(index)
		geometry.regions.append({"region_id": region_id, "source_geometry_type": "Polygon",
			"bbox": [west, 0, west + 1.0, 1], "projected_area_m2": 1000000.0,
			"polygons": [{"exterior": [[west, 0], [west, 1], [west + 1.0, 1],
				[west + 1.0, 0], [west, 0]], "holes": []}]})
	return [admin, geometry]


func load_pair(pair: Array) -> Error:
	var names := ["region_catalog.json", "map_geometry.json"]
	for i in 2:
		var file := FileAccess.open(directory.path_join(names[i]), FileAccess.WRITE)
		file.store_string(pair[i] if pair[i] is String else JSON.stringify(pair[i]))
		file.close()
	return loader.load_from_directory(directory)


func synthetic() -> bool:
	check(loader.load_from_directory(directory) != OK and not loader.get_last_error().is_empty(), "missing files")
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return false
	check(load_pair(fixture()) == OK, "valid files")
	var catalog := loader.get_catalog()
	if catalog == null:
		return false
	check(catalog.get_country("PL").id == "PL" and catalog.get_children("PL") == [ID], "country and hierarchy")
	var ref := catalog.get_region(ID).geometry_reference
	check(ref.source_crs == "EPSG:4258" and ref.administrative_reference_date == "2025-01-01", "metadata")
	check(ref.geometry_snapshot_date == "" and ref.feature_id == "02", "unknown snapshot and code")
	var parts: Array = loader.get_region_geometry(ID).polygons
	check(parts.size() == 2 and parts[0].holes.size() == 1 and parts[1].holes.is_empty(), "associated hole")
	parts[0].holes.clear()
	loader.get_region_ids().clear()
	check(loader.get_region_geometry(ID).polygons[0].holes.size() == 1 and loader.get_region_ids() == [ID],
		"deep copies")
	var saved_geometry := loader.get_region_geometry(ID)
	var saved_bounds := loader.get_map_bounds()
	for index in 2:
		for field in Loader.PROVENANCE:
			for missing in [true, false]:
				var invalid := fixture()
				if missing:
					invalid[index].erase(field)
				else:
					invalid[index][field] = false
				check(load_pair(invalid) != OK and loader.get_catalog() == catalog
					and loader.get_region_geometry(ID) == saved_geometry and loader.get_map_bounds() == saved_bounds,
					"invalid header %d %s missing=%s" % [index, field, missing])
	for defect in ["version", "dataset", "missing", "duplicate", "json", "type", "open", "short",
			"hash", "bad hash", "reference date", "snapshot date", "invalid date", "empty date",
			"level", "parent", "bbox", "scale", "crs", "unknown", "empty", "wrong date", "duplicate shape"]:
		var pair := fixture()
		var row: Dictionary = pair[1].regions[0]
		match defect:
			"version": pair[0].schema_version = 2
			"dataset": pair[1].dataset_id = "other"
			"hash": pair[1].source_archive_sha256 = "b".repeat(64)
			"bad hash":
				for header in pair:
					header.source_archive_sha256 = "g".repeat(64)
			"reference date": pair[1].administrative_reference_date = "2024-01-01"
			"snapshot date": pair[1].geometry_snapshot_date = "2025-01-01"
			"invalid date": pair[1].administrative_reference_date = "2025-02-29"
			"empty date": pair[1].geometry_snapshot_date = ""
			"missing": pair[1].regions.clear()
			"duplicate": pair[0].regions.append(pair[0].regions[0])
			"json": pair[1] = "{"
			"type": row.polygons[0].exterior[1][0] = "0"
			"open": row.polygons[0].exterior.pop_back()
			"short": row.polygons[0].holes[0] = [[0,0],[1,1],[0,0]]
			"level": pair[0].regions[0].admin_level = 1.1
			"parent": pair[0].regions[0].parent_id = "XX"
			"bbox": row.bbox[2] = 8
			"scale": pair[1].meters_per_map_unit = 0
			"crs": pair[1].projected_crs = "EPSG:4326"
			"unknown": row.region_id = "missing"
			"empty": row.polygons.clear()
			"wrong date": pair[0].regions[0].geometry_reference.geometry_snapshot_date = 0
			"duplicate shape":
				var other: Dictionary = pair[0].regions[0].duplicate(true)
				other.id = "PL-ADM1-04"
				other.source_code = "04"
				other.geometry_reference.feature_id = "04"
				pair[0].regions.append(other)
				pair[1].regions.append(row)
		check(load_pair(pair) != OK and loader.get_catalog() == catalog and loader.get_region_ids() == [ID]
			and loader.get_region_geometry(ID) == saved_geometry and loader.get_map_bounds() == saved_bounds,
			"reject and preserve: " + defect)
	check(load_pair(fixture()) == OK
		and loader.load_from_directory(directory, directory.path_join("missing_population_metadata.json")) == OK
		and not loader.get_population_error().is_empty() and loader.get_catalog().get_region(ID) != null
		and loader.get_catalog().get_population_snapshot(ID) == null,
		"missing optional population data keeps the validated map available")
	var country_scoped_pair := fixture_with_country_scoped_duplicate_code()
	check(load_pair(country_scoped_pair) == OK
		and loader.get_catalog().get_region("PL-ADM1-02") != null
		and loader.get_catalog().get_region("AD-ADM1-02") != null,
		"identical local ADM1 source codes are valid in different countries")
	var legacy_prg_pair := verified_legacy_prg_fixture()
	check(load_pair(legacy_prg_pair) == OK, "verified legacy PRG map without viewport audit loads")
	var legacy_catalog := loader.get_catalog()
	var country_area := loader.get_population_area_m2("ADM0-PL")
	check(is_equal_approx(country_area, 16000000.0)
		and loader.is_population_area_territory_complete("ADM0-PL"),
		"legacy PRG ADM0-PL area and density scope use all 16 ADM1 regions")
	check(is_equal_approx(loader.get_population_area_m2("PL-ADM1-02"), 1000000.0)
		and loader.is_population_area_territory_complete("PL-ADM1-02"),
		"legacy PRG single voivodeship area and density scope are available")
	var country_info := RegionInfoViewModel.new(legacy_catalog, "ADM0-PL")
	country_info.current_population = 160000
	country_info.set_derived_statistics(legacy_catalog, country_area, {"is_complete": true,
		"total_population": 160000},
		loader.is_population_area_territory_complete("ADM0-PL"))
	var region_info := RegionInfoViewModel.new(legacy_catalog, "PL-ADM1-02")
	region_info.current_population = 100000
	region_info.set_derived_statistics(legacy_catalog, loader.get_population_area_m2("PL-ADM1-02"),
		{"is_complete": true, "total_population": 160000},
		loader.is_population_area_territory_complete("PL-ADM1-02"))
	check(country_info.density_text != RegionInfoViewModel.NO_DATA
		and region_info.density_text != RegionInfoViewModel.NO_DATA,
		"legacy PRG ADM0-PL and ADM1 density values are calculated")
	var unverified_prg_pair: Array = verified_legacy_prg_fixture()
	unverified_prg_pair[0].source_archive_sha256 = "a".repeat(64)
	unverified_prg_pair[1].source_archive_sha256 = "a".repeat(64)
	check(load_pair(unverified_prg_pair) == OK
		and loader.get_population_area_m2("ADM0-PL") == 0.0
		and not loader.is_population_area_territory_complete("PL-ADM1-02"),
		"viewport-free fallback is denied when the PRG archive digest is unverified")
	for name in ["region_catalog.json", "map_geometry.json"]:
		DirAccess.remove_absolute(directory.path_join(name))
	DirAccess.remove_absolute(directory)
	return true


func integration() -> bool:
	if loader.load_from_directory(_real_data_path()) != OK:
		printerr(loader.get_last_error())
		return false
	var catalog := loader.get_catalog()
	check(catalog.get_country("PL") != null and catalog.get_region_ids_at_level("PL", 1).size() == 16,
		"one PL root and 16 ADM1 regions")
	check(catalog.get_region_ids_at_level("PL", 2).is_empty(), "real map catalog ends at ADM1")
	check(catalog.add_country(Country.new("X", "Test", "X")) == ERR_LOCKED, "sealed")
	var registry := FileAccess.open("res://docs/data/PL_ADM1_REGISTRY.csv", FileAccess.READ)
	registry.get_csv_line()
	var parts := 0
	var holes := 0
	var vertices := 0
	for i in 16:
		var row := registry.get_csv_line()
		var region := catalog.get_region(row[0])
		check(region != null and region.source_code == row[1] and region.name == row[2], row[0])
		check(catalog.get_population_snapshot(row[0]) == null, "unknown population " + row[0])
		for polygon in loader.get_region_geometry(row[0]).polygons:
			parts += 1
			holes += polygon.holes.size()
			vertices += polygon.exterior.size()
			for hole in polygon.holes:
				vertices += hole.size()
	check(loader.get_region_ids().size() == 16 and parts == 18 and holes == 2, "geometry counts")
	check(vertices > 0 and vertices < 414595, "strategic coverage has fewer vertices than the PRG source")
	return true
