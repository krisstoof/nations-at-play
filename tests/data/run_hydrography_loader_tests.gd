extends SceneTree

const MapData = preload("res://scripts/data/map_data_loader.gd")
const HydrographyLayer = preload("res://scripts/map/hydrography_layer.gd")

var _assertions := 0
var _failures := 0


func _initialize() -> void:
	var product := _valid_product()
	var path := "res://tests/data/hydrography-loader-test-fixture.json"
	_check(_write_product(path, product), "write a valid hydrography fixture")
	var loader := MapData.new()
	_check(not loader._load_hydrography(path).is_empty(),
		"loader accepts a valid product with a complete triangle batch")
	for defect in ["empty batches", "short index total", "long index total", "out of range index"]:
		var malformed: Dictionary = product.duplicate(true)
		var mesh: Dictionary = malformed.lakes[0].geometry[0].mesh
		match defect:
			"empty batches": mesh.batches.clear()
			"short index total": mesh.batches[0].index_count = 0
			"long index total": mesh.batches[0].index_count = 6
			"out of range index": mesh.indices[2] = 3
		_check(_write_product(path, malformed) and loader._load_hydrography(path).is_empty(),
			"loader rejects " + defect)

	var layer := HydrographyLayer.new()
	var parent := Node2D.new()
	var oversized_batch: Dictionary = _valid_product().lakes[0].geometry[0].mesh.duplicate(true)
	oversized_batch.batches[0].index_count = 6
	_check(not layer._append_polygon_mesh(parent, oversized_batch),
		"mesh append rejects a batch that overruns its index array")
	var out_of_range_mesh: Dictionary = _valid_product().lakes[0].geometry[0].mesh.duplicate(true)
	out_of_range_mesh.indices[2] = 3
	_check(not layer._append_polygon_mesh(parent, out_of_range_mesh),
		"mesh append rejects a vertex index outside the vertex array")
	parent.free()
	layer.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("HYDROGRAPHY_LOADER_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


func _valid_product() -> Dictionary:
	return {
		"schema_version": 1,
		"projected_crs": "EPSG:3035",
		"dataset_id": "hydrography-test",
		"rivers": [{"id": "river-test", "name": "Test River", "length_m": 1000.0,
			"show_at_or_below_m_per_pixel": 100.0,
			"geometry": [[[0.0, 0.0], [1.0, 0.0]]]}],
		"lakes": [{"id": "lake-test", "name": "Test Lake", "area_m2": 1000.0,
			"show_at_or_below_m_per_pixel": 100.0,
			"geometry": [{"exterior": [[0.0, 0.0], [1.0, 0.0], [0.0, 1.0], [0.0, 0.0]],
				"holes": [], "mesh": {"vertices": [0.0, 0.0, 1.0, 0.0, 0.0, 1.0],
					"indices": [0, 1, 2], "batches": [{"origin": [0.0, 0.0],
						"index_count": 3}]}}]}],
	}


func _write_product(path: String, product: Dictionary) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(product))
	file.close()
	return true


func _check(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)
