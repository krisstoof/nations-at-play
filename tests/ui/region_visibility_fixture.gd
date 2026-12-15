extends RefCounted

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")

var directory := "res://.godot/region-visibility-test-" + str(Time.get_ticks_usec())
var data := MapData.new()
var meshes := MeshData.new()


func _rectangle(min_x: float, min_y: float, max_x: float, max_y: float) -> Array:
	return [[min_x, min_y], [min_x, max_y], [max_x, max_y], [max_x, min_y], [min_x, min_y]]


func setup() -> Error:
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return ERR_CANT_CREATE
	var definitions := [
		{"id": "TEST-01", "name": "Zachód", "source_code": "01", "bbox": [0, 0, 10, 14],
			"polygons": [
				{"exterior": _rectangle(0, 0, 4, 14), "holes": []},
				{"exterior": _rectangle(6, 0, 10, 14), "holes": []},
			]},
		{"id": "TEST-02", "name": "Wschód", "source_code": "02", "bbox": [10, 0, 14, 14],
			"polygons": [{"exterior": [[10, 0], [10, 14], [14, 14], [14, 9], [11, 9], [11, 5],
				[14, 5], [14, 0], [10, 0]], "holes": []}]},
	]
	var catalog := {"schema_version": 1, "dataset_id": "visibility-fixture", "source_crs": "EPSG:4258",
		"source_archive_sha256": "a".repeat(64), "administrative_reference_date": "2025-01-01",
		"geometry_snapshot_date": null, "countries": [{"id": "T", "name": "Test", "source_code": "T"}], "regions": []}
	var geometry := {"schema_version": 1, "dataset_id": catalog.dataset_id, "source_crs": catalog.source_crs,
		"source_archive_sha256": catalog.source_archive_sha256,
		"administrative_reference_date": catalog.administrative_reference_date, "geometry_snapshot_date": null,
		"projected_crs": "EPSG:2180", "meters_per_map_unit": 1000, "origin_easting_m": 0,
		"origin_northing_m": 0, "map_bounds": [0, 0, 14, 14], "regions": []}
	for definition in definitions:
		var reference := {"dataset_id": catalog.dataset_id, "feature_id": definition.source_code,
			"source_crs": catalog.source_crs, "administrative_reference_date": catalog.administrative_reference_date,
			"geometry_snapshot_date": null}
		catalog.regions.append({"id": definition.id, "name": definition.name, "country_id": "T",
			"parent_id": "T", "admin_level": 1, "source_code": definition.source_code,
			"geometry_reference": reference})
		geometry.regions.append({"region_id": definition.id, "source_geometry_type": "MultiPolygon"
			if definition.polygons.size() > 1 else "Polygon", "bbox": definition.bbox,
			"projected_area_m2": 1.0, "polygons": definition.polygons})
	var catalog_file := FileAccess.open(directory.path_join("region_catalog.json"), FileAccess.WRITE)
	catalog_file.store_string(JSON.stringify(catalog))
	catalog_file.close()
	var geometry_file := FileAccess.open(directory.path_join("map_geometry.json"), FileAccess.WRITE)
	geometry_file.store_string(JSON.stringify(geometry))
	geometry_file.close()
	var status := data.load_from_directory(directory)
	if status != OK:
		return status
	var metadata := data.get_metadata()
	var mesh_header := {"mesh_schema_version": 1, "geometry_schema_version": metadata.schema_version,
		"dataset_id": metadata.dataset_id, "source_crs": metadata.source_crs,
		"source_archive_sha256": metadata.source_archive_sha256,
		"administrative_reference_date": metadata.administrative_reference_date,
		"geometry_snapshot_date": metadata.geometry_snapshot_date, "projected_crs": metadata.projected_crs,
		"meters_per_map_unit": metadata.meters_per_map_unit, "origin_easting_m": metadata.origin_easting_m,
		"origin_northing_m": metadata.origin_northing_m, "map_bounds": metadata.map_bounds,
		"source_geometry_sha256": FileAccess.get_sha256(directory.path_join("map_geometry.json")), "regions": []}
	for definition in definitions:
		var components := []
		for component_index in definition.polygons.size():
			components.append({"component_index": component_index, "vertices": [0, 0, 1, 0, 0, 1], "indices": [0, 1, 2]})
		mesh_header.regions.append({"region_id": definition.id, "components": components})
	var mesh_file := FileAccess.open(directory.path_join("map_meshes.json"), FileAccess.WRITE)
	mesh_file.store_string(JSON.stringify(mesh_header))
	mesh_file.close()
	return meshes.load_from_directory(directory, data)


func cleanup() -> void:
	for filename in ["region_catalog.json", "map_geometry.json", "map_meshes.json"]:
		var path := directory.path_join(filename)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
