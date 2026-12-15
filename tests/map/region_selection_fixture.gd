extends RefCounted

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const REGION_IDS := ["TEST-00", "TEST-01", "TEST-02"]

var directory := "res://.godot/selection-test-" + str(Time.get_ticks_usec())
var data := MapData.new()
var meshes := MeshData.new()


func _rectangle(min_x: float, min_y: float, max_x: float, max_y: float, hole := false) -> Array:
	if hole:
		return [[min_x,min_y],[max_x,min_y],[max_x,max_y],[min_x,max_y],[min_x,min_y]]
	return [[min_x,min_y],[min_x,max_y],[max_x,max_y],[max_x,min_y],[min_x,min_y]]


func _region(id: String, source_code: String, polygons: Array, bbox: Array) -> Dictionary:
	return {"id": id, "name": id, "country_id": "T", "parent_id": "T", "admin_level": 1,
		"source_code": source_code, "geometry_reference": {"dataset_id": "synthetic",
		"feature_id": source_code, "source_crs": "EPSG:4258", "administrative_reference_date": "2025-01-01",
		"geometry_snapshot_date": null}, "geometry": {"region_id": id,
		"source_geometry_type": "MultiPolygon" if polygons.size() > 1 else "Polygon",
		"bbox": bbox, "projected_area_m2": 1.0, "polygons": polygons}}


func setup() -> Error:
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return ERR_CANT_CREATE
	var outer := _rectangle(0, 0, 4, 4)
	var hole := _rectangle(1, 1, 3, 3, true)
	var triangle := [[6,0],[6,2],[8,0],[6,0]]
	var concave := [[10,0],[10,4],[11,4],[11,1],[14,1],[14,0],[10,0]]
	var region_defs := [
		_region("TEST-00", "00", [{"exterior": _rectangle(1,1,2,3), "holes": []}], [1,1,2,3]),
		_region("TEST-01", "01", [{"exterior": outer, "holes": [hole]}, {"exterior": triangle, "holes": []}], [0,0,8,4]),
		_region("TEST-02", "02", [{"exterior": concave, "holes": []}], [10,0,14,4]),
	]
	var admin := {"schema_version": 1, "dataset_id": "synthetic", "source_crs": "EPSG:4258",
		"source_archive_sha256": "a".repeat(64), "administrative_reference_date": "2025-01-01",
		"geometry_snapshot_date": null, "countries": [{"id": "T", "name": "Test", "source_code": "T"}], "regions": []}
	var geometry := {"schema_version": 1, "dataset_id": "synthetic", "source_crs": "EPSG:4258",
		"source_archive_sha256": "a".repeat(64), "administrative_reference_date": "2025-01-01",
		"geometry_snapshot_date": null, "projected_crs": "EPSG:2180", "meters_per_map_unit": 1000,
		"origin_easting_m": 0, "origin_northing_m": 0, "map_bounds": [0,0,14,4], "regions": []}
	for definition in region_defs:
		var row: Dictionary = definition.duplicate(true)
		row.erase("geometry")
		admin.regions.append(row)
		geometry.regions.append(definition.geometry)
	var catalog_file := FileAccess.open(directory.path_join("region_catalog.json"), FileAccess.WRITE)
	catalog_file.store_string(JSON.stringify(admin))
	catalog_file.close()
	var geometry_file := FileAccess.open(directory.path_join("map_geometry.json"), FileAccess.WRITE)
	geometry_file.store_string(JSON.stringify(geometry))
	geometry_file.close()
	var status := data.load_from_directory(directory)
	if status != OK:
		return status
	var metadata := data.get_metadata()
	var mesh_root := {"mesh_schema_version": 1, "geometry_schema_version": metadata.schema_version,
		"dataset_id": metadata.dataset_id, "source_crs": metadata.source_crs,
		"source_archive_sha256": metadata.source_archive_sha256,
		"administrative_reference_date": metadata.administrative_reference_date,
		"geometry_snapshot_date": metadata.geometry_snapshot_date, "projected_crs": metadata.projected_crs,
		"meters_per_map_unit": metadata.meters_per_map_unit, "origin_easting_m": metadata.origin_easting_m,
		"origin_northing_m": metadata.origin_northing_m, "map_bounds": metadata.map_bounds,
		"source_geometry_sha256": metadata.source_geometry_sha256, "regions": []}
	for definition in region_defs:
		var components := []
		for component_index in definition.geometry.polygons.size():
			components.append({"component_index": component_index, "vertices": [0,0,1,0,0,1], "indices": [0,1,2]})
		mesh_root.regions.append({"region_id": definition.id, "components": components})
	var mesh_file := FileAccess.open(directory.path_join("map_meshes.json"), FileAccess.WRITE)
	mesh_file.store_string(JSON.stringify(mesh_root))
	mesh_file.close()
	return meshes.load_from_directory(directory, data)


func cleanup() -> void:
	for filename in ["region_catalog.json", "map_geometry.json", "map_meshes.json"]:
		var path := directory.path_join(filename)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
