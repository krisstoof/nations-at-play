extends RefCounted

const ID := "TEST-01"
const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const FILES := ["region_catalog.json", "map_geometry.json", "map_meshes.json"]

var directory := "res://.godot/mesh-test-" + str(Time.get_ticks_usec())
var data := MapData.new()
var meshes := MeshData.new()
var source := {}


func _write(name: String, contents: String) -> void:
	var file := FileAccess.open(directory.path_join(name), FileAccess.WRITE)
	file.store_string(contents)
	file.close()


func load_mesh(contents: Variant) -> Error:
	_write(FILES[2], contents if contents is String else JSON.stringify(contents))
	return meshes.load_from_directory(directory, data)


func setup() -> Error:
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return ERR_CANT_CREATE
	var reference := {"dataset_id": "synthetic", "source_crs": "EPSG:4258",
		"administrative_reference_date": "2025-01-01", "geometry_snapshot_date": null}
	var admin := reference.duplicate()
	admin.schema_version = 1
	admin.source_archive_sha256 = "a".repeat(64)
	var geometry := admin.duplicate()
	reference.feature_id = "01"
	admin.countries = [{"id": "T", "name": "Test", "source_code": "T"}]
	admin.regions = [{"id": ID, "name": "Fixture", "country_id": "T", "parent_id": "T",
		"admin_level": 1, "source_code": "01", "geometry_reference": reference}]
	_write(FILES[0], JSON.stringify(admin))
	geometry.merge({"projected_crs": "EPSG:2180", "origin_easting_m": 0, "origin_northing_m": 0,
		"meters_per_map_unit": 1000, "map_bounds": [0,0,8,4]})
	source = geometry.duplicate(true)
	geometry.regions = [{"region_id": ID, "source_geometry_type": "MultiPolygon",
		"bbox": [0,0,8,4], "projected_area_m2": 14000000, "polygons": [
			{"exterior": [[0,0],[0,4],[4,4],[4,0],[0,0]], "holes": [[[1,1],[3,1],[3,3],[1,3],[1,1]]]},
			{"exterior": [[6,0],[6,2],[8,0],[6,0]], "holes": []}]}]
	_write(FILES[1], JSON.stringify(geometry))
	if data.load_from_directory(directory) != OK:
		return ERR_INVALID_DATA
	source.geometry_schema_version = source.schema_version
	source.erase("schema_version")
	source.mesh_schema_version = 1
	source.source_geometry_sha256 = FileAccess.get_sha256(directory.path_join(FILES[1]))
	source.regions = [{"region_id": ID, "components": [
		{"component_index": 0, "vertices": [0,0,4,0,4,4,0,4,1,1,3,1,3,3,1,3],
			"indices": [0,1,5,0,5,4, 1,2,6,1,6,5, 2,3,7,2,7,6, 3,0,4,3,4,7]},
		{"component_index": 1, "vertices": [6,0,8,0,6,2], "indices": [0,1,2]}]}]
	return OK


func cleanup() -> void:
	for name in FILES:
		var path := directory.path_join(name)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)


static func large_buffer() -> Dictionary:
	var vertices := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in 21846:
		var p := Vector2(i % 150, floori(i / 150.0))
		vertices.append_array([p, p + Vector2(0.75, 0), p + Vector2(0, 0.75)])
		indices.append_array([3*i, 3*i+1, 3*i+2])
	# Only the final triangle is visible when viewed at the origin.
	vertices[-3] = Vector2(-4, -4)
	vertices[-2] = Vector2(-1, -4)
	vertices[-1] = Vector2(-4, -1)
	return {"vertices": vertices, "indices": indices, "origin": Vector2.ZERO}
