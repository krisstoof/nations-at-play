extends Node2D

const MapData = preload("res://scripts/data/map_data_loader.gd")
const BORDER_COLOR := Color("263b46")

var _mesh_instance: MeshInstance2D
var _segment_count := 0


func build(data: MapData) -> Error:
	if data == null or data.get_catalog() == null:
		return ERR_INVALID_PARAMETER
	var regions: Array[Dictionary] = []
	for region_id in data.get_region_ids():
		var definition = data.get_catalog().get_region(region_id)
		var geometry: Dictionary = data.get_region_geometry(region_id)
		if definition == null or not geometry.get("polygons") is Array:
			return ERR_INVALID_DATA
		regions.append({"region_id": region_id, "country_id": definition.country_id,
			"polygons": geometry.polygons})
	return build_from_regions(regions)


func build_from_regions(regions: Array[Dictionary]) -> Error:
	var vertices := collect_country_border_vertices(regions)
	if vertices.size() < 2 or vertices.size() % 2 != 0:
		return ERR_INVALID_DATA
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
	if mesh.get_surface_count() != 1:
		return ERR_CANT_CREATE
	_mesh_instance = MeshInstance2D.new()
	_mesh_instance.name = "CountryBorders"
	_mesh_instance.mesh = mesh
	_mesh_instance.modulate = BORDER_COLOR
	add_child(_mesh_instance)
	_segment_count = vertices.size() >> 1
	return OK


func get_segment_count() -> int:
	return _segment_count


func get_mesh() -> ArrayMesh:
	return _mesh_instance.mesh as ArrayMesh if _mesh_instance != null else null


static func collect_country_border_vertices(regions: Array[Dictionary]) -> PackedVector2Array:
	var segments := {}
	for region in regions:
		var region_id := str(region.get("region_id", ""))
		var country_id := str(region.get("country_id", ""))
		if region_id.is_empty() or country_id.is_empty() or not region.get("polygons") is Array:
			return PackedVector2Array()
		for polygon in region.polygons:
			if not polygon is Dictionary or not polygon.get("exterior") is Array \
					or not polygon.get("holes") is Array:
				return PackedVector2Array()
			if not _add_ring(segments, polygon.exterior, region_id, country_id):
				return PackedVector2Array()
			for hole in polygon.holes:
				if not _add_ring(segments, hole, region_id, country_id):
					return PackedVector2Array()
	var vertices := PackedVector2Array()
	for key in segments:
		var entry: Dictionary = segments[key]
		var region_ids: Dictionary = entry.region_ids
		var country_ids: Dictionary = entry.country_ids
		# Hide borders shared by regions of the same country. Keep outer edges and
		# borders shared by different countries, writing each shared edge once.
		if region_ids.size() == 1 or country_ids.size() > 1:
			vertices.append(entry.start)
			vertices.append(entry.end)
	return vertices


static func _add_ring(segments: Dictionary, ring: Array, region_id: String,
		country_id: String) -> bool:
	if ring.size() < 4:
		return false
	for index in ring.size() - 1:
		var source_a: Variant = ring[index]
		var source_b: Variant = ring[index + 1]
		if not _valid_point(source_a) or not _valid_point(source_b):
			return false
		var start := Vector2(float(source_a[0]), float(source_a[1]))
		var end := Vector2(float(source_b[0]), float(source_b[1]))
		if not start.is_finite() or not end.is_finite():
			return false
		if start == end:
			continue
		var start_key := _point_key(start)
		var end_key := _point_key(end)
		var ordered := [start_key, end_key] if _point_key_is_before(start_key, end_key) \
			else [end_key, start_key]
		var key := "%s|%s" % [ordered[0], ordered[1]]
		if not segments.has(key):
			segments[key] = {"start": start, "end": end, "region_ids": {}, "country_ids": {}}
		var entry: Dictionary = segments[key]
		entry.region_ids[region_id] = true
		entry.country_ids[country_id] = true
	return true


static func _valid_point(value: Variant) -> bool:
	return value is Array and value.size() == 2 \
		and (value[0] is int or value[0] is float) \
		and (value[1] is int or value[1] is float) \
		and is_finite(float(value[0])) and is_finite(float(value[1]))


static func _point_key(point: Vector2) -> String:
	return "%d,%d" % [roundi(point.x * 1000.0), roundi(point.y * 1000.0)]


static func _point_key_is_before(left: String, right: String) -> bool:
	var left_values := left.split(",")
	var right_values := right.split(",")
	var left_x := int(left_values[0])
	var right_x := int(right_values[0])
	if left_x != right_x:
		return left_x < right_x
	return int(left_values[1]) <= int(right_values[1])
