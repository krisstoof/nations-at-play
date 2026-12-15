extends SceneTree

const Loader = preload("res://scripts/data/map_data_loader.gd")
const Adm2Loader = preload("res://scripts/data/adm2_data_loader.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const GeometryReference = preload("res://scripts/domain/geography/geometry_reference.gd")
const ID := "PL-ADM1-02"
const TYPE_COUNTS := {"land_county": 1, "city_with_county_rights": 1}

var directory := "res://.godot/adm2-data-test-%d" % Time.get_ticks_usec()
var passed := 0
var failed := 0


func _initialize() -> void:
	quit(1)
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory)) != OK:
		printerr("Cannot create synthetic ADM2 test directory")
		return
	_write_base()
	_write_adm2()
	_test_valid_hierarchy()
	_test_loader_clears_buffers_after_rejection()
	_test_json_string_field_types()
	_test_atomic_rejection()
	_test_adm1_only_compatibility()
	_cleanup()
	print("ADM2 data tests: %d passed, %d failed" % [passed, failed])
	if failed == 0:
		quit(0)


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func _write(name: String, data: Variant) -> void:
	var file := FileAccess.open(directory.path_join(name), FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func _mutate_json(path: String, field: String, value: Variant) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	var root: Dictionary = JSON.parse_string(file.get_as_text())
	file.close()
	root[field] = value
	_write(path.get_file(), root)


func _base_data() -> Array:
	var provenance := {"schema_version": 1, "dataset_id": "synthetic", "source_crs": "EPSG:4258",
		"source_archive_sha256": "a".repeat(64), "administrative_reference_date": "2025-01-01",
		"geometry_snapshot_date": null}
	var reference := provenance.duplicate(true)
	reference.feature_id = "02"
	var catalog := provenance.duplicate(true)
	catalog.countries = [{"id": "PL", "name": "Polska", "source_code": "PL"}]
	catalog.regions = [{"id": ID, "name": "testowe", "country_id": "PL", "parent_id": "PL",
		"source_code": "02", "admin_level": 1, "geometry_reference": reference}]
	var map := provenance.duplicate(true)
	map.merge({"projected_crs": "EPSG:2180", "origin_easting_m": 0.0,
		"origin_northing_m": 4.0, "meters_per_map_unit": 1000,
		"map_bounds": [0, 0, 6, 4], "regions": [{"region_id": ID,
		"source_geometry_type": "Polygon", "bbox": [0, 0, 6, 4], "projected_area_m2": 24000000,
		"polygons": [{"exterior": [[0,0],[0,4],[6,4],[6,0],[0,0]], "holes": []}]}]}, true)
	return [catalog, map]


func _write_base() -> void:
	var pair := _base_data()
	_write("region_catalog.json", pair[0])
	_write("map_geometry.json", pair[1])


func _common_adm2_header() -> Dictionary:
	var map_file := FileAccess.open(directory.path_join("map_geometry.json"), FileAccess.READ)
	var map_header: Dictionary = JSON.parse_string(map_file.get_as_text())
	map_header.erase("regions")
	var header := map_header.duplicate(true)
	header.merge({"projected_crs": "EPSG:2180", "origin_easting_m": 0.0,
		"origin_northing_m": 4.0, "meters_per_map_unit": 1000,
		"map_bounds": [0, 0, 6, 4]}, true)
	header.source_geometry_sha256 = FileAccess.get_sha256(directory.path_join("map_geometry.json"))
	return header


func _write_adm2() -> void:
	var header := _common_adm2_header()
	var definitions := []
	for row in [
		["0201", "powiat testowy", "land_county"],
		["0265", "Warszawa", "city_with_county_rights"],
	]:
		var code: String = row[0]
		var parent := "PL-ADM1-02"
		var reference := {}
		for field in ["dataset_id", "source_crs", "administrative_reference_date", "geometry_snapshot_date"]:
			reference[field] = header[field]
		reference.feature_id = code
		definitions.append({"id": "PL-ADM2-" + code, "name": row[1], "country_id": "PL",
			"parent_id": parent, "admin_level": 2, "source_code": code,
			"administrative_unit_type": row[2], "geometry_reference": reference})
	var type_counts := TYPE_COUNTS.duplicate(true)
	var adm2_catalog := header.duplicate(true)
	adm2_catalog.merge({"admin_level": 2, "source_layer": "A02_Granice_powiatow",
		"terc_archive_sha256": "b".repeat(64), "unit_count": 2, "unit_type_counts": type_counts,
		"adm1_parent_count": 1, "regions": definitions}, true)
	_write("adm2_region_catalog.json", adm2_catalog)
	var catalog_sha := FileAccess.get_sha256(directory.path_join("adm2_region_catalog.json"))
	for lod in [1, 2]:
		var product := header.duplicate(true)
		product.merge({"adm2_border_schema_version": 1, "admin_level": 2, "lod": lod,
			"simplification_tolerance_m": 200.0 if lod == 1 else 35.0,
			"adm2_catalog_sha256": catalog_sha, "terc_archive_sha256": "b".repeat(64),
			"vertex_layout": "flat_xy_line_pairs",
			"vertices": [2.0, 0.0, 2.0, 4.0] if lod == 1 else [2.0, 0.0, 2.0, 2.0, 2.0, 2.0, 2.0, 4.0]}, true)
		_write("adm2_borders_lod%d.json" % lod, product)


func _new_loader() -> Loader:
	var loader := Loader.new()
	var status: Error = loader.load_from_directory(directory)
	check(status == OK, "ADM1 package remains valid: " + loader.get_last_error())
	return loader


func _new_adm1_catalog() -> WorldCatalog:
	var catalog := WorldCatalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	var reference := GeometryReference.new("synthetic", "02", "EPSG:4258", "2025-01-01")
	catalog.add_region(Region.new(ID, "testowe", "PL", "PL", 1, "02", reference))
	return catalog


func _test_loader_clears_buffers_after_rejection() -> void:
	_write_adm2()
	var map_loader := _new_loader()
	var adm2_loader := Adm2Loader.new()
	var status: Error = adm2_loader.load_into_catalog(directory, map_loader.get_metadata(),
		_new_adm1_catalog(), [0.0, 0.0, 6.0, 4.0])
	check(status == OK and not adm2_loader.get_vertices(1).is_empty()
		and not adm2_loader.get_lod_metadata(2).is_empty(),
		"valid ADM2 load populates both LOD buffers and metadata")
	_write("adm2_borders_lod2.json", [])
	status = adm2_loader.load_into_catalog(directory, map_loader.get_metadata(),
		_new_adm1_catalog(), [0.0, 0.0, 6.0, 4.0])
	check(status == ERR_INVALID_DATA and not adm2_loader.get_last_error().is_empty(),
		"invalid JSON root rejects a previously loaded package with a reason")
	check(adm2_loader.get_vertices(1).is_empty() and adm2_loader.get_vertices(2).is_empty()
		and adm2_loader.get_lod_metadata(1).is_empty()
		and adm2_loader.get_lod_metadata(2).is_empty(),
		"rejected ADM2 package clears all previously loaded LOD data")
	_write_adm2()


func _test_json_string_field_types() -> void:
	var invalid_values: Array = [null, "42", 42.0, true, [], {}]
	var cases := [
		["adm2_region_catalog.json", "source_layer"],
		["adm2_region_catalog.json", "source_geometry_sha256"],
		["adm2_region_catalog.json", "terc_archive_sha256"],
		["adm2_borders_lod1.json", "source_geometry_sha256"],
		["adm2_borders_lod1.json", "vertex_layout"],
		["adm2_borders_lod1.json", "adm2_catalog_sha256"],
		["adm2_borders_lod1.json", "terc_archive_sha256"],
	]
	for test_case in cases:
		for invalid_value in invalid_values:
			_write_adm2()
			var file_name: String = test_case[0]
			var field: String = test_case[1]
			_mutate_json(directory.path_join(file_name), field, invalid_value)
			var map_loader := Loader.new()
			var map_status: Error = map_loader.load_from_directory(directory)
			var package_loader := Adm2Loader.new()
			var catalog := _new_adm1_catalog()
			var status: Error = package_loader.load_into_catalog(directory, map_loader.get_metadata(),
				catalog, [0.0, 0.0, 6.0, 4.0])
			var case_name := "%s.%s=%s" % [file_name, field, type_string(typeof(invalid_value))]
			check(map_status == OK, case_name + " keeps the ADM1 data loader successful")
			check(status == ERR_INVALID_DATA and not package_loader.get_last_error().is_empty(),
				case_name + " is rejected with a concrete reason")
			check(not map_loader.get_adm2_warning().is_empty()
				and map_loader.get_catalog().get_region_ids_at_level("PL", 1) == [ID]
				and map_loader.get_catalog().get_region_ids_at_level("PL", 2).is_empty(),
				case_name + " leaves the application data loader usable with ADM1")
			check(catalog.get_region_ids_at_level("PL", 1) == [ID]
				and catalog.get_region_ids_at_level("PL", 2).is_empty(),
				case_name + " preserves ADM1 and registers no ADM2")
			check(package_loader.get_vertices(1).is_empty()
				and package_loader.get_lod_metadata(1).is_empty(),
				case_name + " leaves no partial LOD buffer or metadata")
	_write_adm2()


func _test_valid_hierarchy() -> void:
	var loader := _new_loader()
	check(loader.has_adm2(), "complete optional ADM2 products load: " + loader.get_adm2_warning())
	var catalog = loader.get_catalog()
	var ids: Array[String] = catalog.get_region_ids_at_level("PL", 2)
	check(ids == ["PL-ADM2-0201", "PL-ADM2-0265"], "zero-preserving ADM2 TERYT codes")
	check(catalog.get_parent_id("PL-ADM2-0265") == ID
		and catalog.get_children(ID) == ids, "ADM1 parent/child hierarchy")
	if ids.size() == 2:
		check(catalog.get_region("PL-ADM2-0201").administrative_unit_type == "land_county"
			and catalog.get_region("PL-ADM2-0265").administrative_unit_type == "city_with_county_rights",
			"county unit types from TERC")
	check(loader.get_adm2_lod_vertices(1).size() == 2 and loader.get_adm2_lod_vertices(2).size() == 4,
		"LOD buffers validated and held separately")
	check(catalog.get_region_ids_at_level("PL", 1) == [ID], "ADM1 filter excludes ADM2")


func _test_atomic_rejection() -> void:
	var lod2_path := directory.path_join("adm2_borders_lod2.json")
	var file := FileAccess.open(lod2_path, FileAccess.READ)
	var product: Dictionary = JSON.parse_string(file.get_as_text())
	product.vertices[0] = 100.0
	_write("adm2_borders_lod2.json", product)
	var loader := _new_loader()
	check(not loader.has_adm2(), "corrupt LOD rejects the entire optional package")
	check(loader.get_catalog().get_region_ids_at_level("PL", 2).is_empty(),
		"failed ADM2 package registers no partial regions")
	check(not loader.get_adm2_warning().is_empty(),
		"corrupt ADM2 includes a readable reason: " + loader.get_adm2_warning())
	_write_adm2()


func _test_adm1_only_compatibility() -> void:
	for name in ["adm2_region_catalog.json", "adm2_borders_lod1.json", "adm2_borders_lod2.json"]:
		DirAccess.remove_absolute(directory.path_join(name))
	var loader := _new_loader()
	check(not loader.has_adm2() and loader.get_catalog().get_region_ids_at_level("PL", 1) == [ID],
		"older ADM1-only package remains usable")
	check(not loader.get_adm2_warning().is_empty(), "missing ADM2 reports optional regeneration warning")


func _cleanup() -> void:
	for name in ["region_catalog.json", "map_geometry.json", "adm2_region_catalog.json",
			"adm2_borders_lod1.json", "adm2_borders_lod2.json"]:
		DirAccess.remove_absolute(directory.path_join(name))
	DirAccess.remove_absolute(directory)
