extends SceneTree

const Reader = preload("res://scripts/data/geometry_package_reader.gd")

var passed := 0
var failed := 0
var directory := "res://.godot/geometry-package-test-" + str(Time.get_ticks_usec())


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		check(false, "create isolated package fixture")
		quit(1)
		return
	var raw := '{"bbox":[0,0,4,4],"polygons":[],"region_id":"TEST-01"}'.to_utf8_buffer()
	# Fixture produced by tools/gis/geometry_package.py using gzip.compress(..., mtime=0).
	var compressed := PackedByteArray([31,139,8,0,0,0,0,0,2,255,171,86,74,74,202,175,80,178,138,54,208,49,208,49,209,49,137,213,81,42,200,207,169,76,207,207,43,6,10,2,121,69,169,233,153,249,121,241,153,41,74,86,74,33,174,193,33,186,6,134,74,181,0,161,33,16,120,54,0,0,0])
	var digest := _sha(raw)
	var package_bytes := PackedByteArray([78, 65, 80, 71, 69, 79, 50, 0, 2, 0, 0, 0])
	package_bytes.append_array(compressed)
	_write("geometry.bin", package_bytes)
	var row := {"source_product": "map_geometry.json", "layer_id": "administrative_fill",
		"lod": 0, "chunk_id": "map_geometry.json::administrative_fill::lod0::TEST-01",
		"local_chunk_id": "TEST-01", "extent": [0, 0, 4, 4],
		"offset_bytes": 12, "compressed_bytes": compressed.size(),
		"uncompressed_bytes": raw.size(), "compressed_sha256": "09a8ed8cef337bcc4cd81ebaa012266cbe75a5e0e204ec5f608f09ba978d1e35", "sha256": digest}
	var manifest := {"schema_version": 2, "package_file": "geometry.bin",
		"package_bytes": package_bytes.size(), "projected_crs": "EPSG:3035",
		"axis_order": ["easting", "northing"], "y_axis": "south",
		"origin_easting_m": 1000.0, "origin_northing_m": 2000.0,
		"meters_per_map_unit": 1000.0, "shared_edge_summary": {"quantum_map_units": 0.000001},
		"chunks": [row],
		"source_products": {"map_geometry.json": {"canonical_json_sha256": "a".repeat(64),
			"metadata": {"schema_version": 1, "map_bounds": [0, 0, 4, 4],
				"projected_crs": "EPSG:3035", "meters_per_map_unit": 1000.0,
				"origin_easting_m": 1000.0, "origin_northing_m": 2000.0}}}}
	_write("geometry-manifest.json", JSON.stringify(manifest))
	var reader := Reader.new()
	check(reader.load_from_directory(directory) == OK, "load versioned package manifest")
	var value: Variant = reader.read_chunk("map_geometry.json", "administrative_fill",
		"map_geometry.json::administrative_fill::lod0::TEST-01", 0)
	check(value is Dictionary and value.get("region_id") == "TEST-01",
		"seek, decompress and hash one chunk: " + reader.get_last_error())
	var product := reader.read_product("map_geometry.json")
	check(product.get("regions", []).size() == 1,
		"reconstruct a map product from chunks: " + reader.get_last_error())
	var corrupt := package_bytes.duplicate()
	corrupt[12 + int(compressed.size() / 2)] ^= 64
	_write("geometry.bin", corrupt)
	check(reader.read_chunk("map_geometry.json", "administrative_fill",
		"map_geometry.json::administrative_fill::lod0::TEST-01", 0) == null,
		"reject a corrupt chunk checksum")
	reader = Reader.new()
	check(reader.load_from_directory(directory) == OK, "reload package after payload corruption")
	manifest.source_products["map_meshes.json"] = {"canonical_json_sha256": "b".repeat(64),
		"metadata": {"source_geometry_sha256": "c".repeat(64)}}
	_write("geometry-manifest.json", JSON.stringify(manifest))
	reader = Reader.new()
	check(reader.load_from_directory(directory) == ERR_INVALID_DATA,
		"reject a dependent source checksum mismatch instead of rewriting it")
	_cleanup()
	print("Geometry package tests: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func _sha(data: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(data)
	return context.finish().hex_encode()


func _write(name: String, data: Variant) -> void:
	var file := FileAccess.open(directory.path_join(name), FileAccess.WRITE)
	if data is PackedByteArray:
		file.store_buffer(data)
	else:
		file.store_string(data)
	file.close()


func _cleanup() -> void:
	for name in ["geometry.bin", "geometry-manifest.json"]:
		var path := directory.path_join(name)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
