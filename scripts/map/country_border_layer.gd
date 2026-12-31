extends Node2D

const MapData = preload("res://scripts/data/map_data_loader.gd")
const BorderTiles = preload("res://scripts/map/border_mesh_tiles.gd")
const BORDER_COLOR := Color("263b46")

var _selection_mesh_instance: MeshInstance2D
var _segment_count := 0
var _country_neighbors := {}
var _region_neighbors := {}
var _administrative_vertices_by_country := {}
var _country_selection_meshes := {}
var _selected_country_id := ""


func build(data: MapData) -> Error:
	if data == null or data.get_catalog() == null:
		return ERR_INVALID_PARAMETER
	var clip_boundary := PackedVector2Array()
	var raw_clip_boundary: Variant = data.get_metadata().get("country_geometry_clip_boundary_map_units", [])
	if raw_clip_boundary is Array:
		for point in raw_clip_boundary:
			if not _valid_point(point):
				return ERR_INVALID_DATA
			clip_boundary.append(Vector2(float(point[0]), float(point[1])))
	var regions: Array[Dictionary] = []
	var outlines := data.get_polish_outlines()
	for region_id in data.get_region_ids():
		var definition = data.get_catalog().get_region(region_id)
		var geometry: Dictionary = data.get_region_geometry(region_id)
		if definition == null or not geometry.get("polygons") is Array:
			return ERR_INVALID_DATA
		regions.append({"region_id": region_id, "country_id": definition.country_id,
			"polygons": geometry.polygons})
	return build_from_regions(regions, clip_boundary, outlines)


func build_from_regions(regions: Array[Dictionary],
		clip_boundary: PackedVector2Array = PackedVector2Array(), outlines: Dictionary = {}) -> Error:
	var excluded_country_ids := {"PL": true} if not outlines.is_empty() else {}
	var border_data := collect_country_border_data(regions, clip_boundary, excluded_country_ids)
	if border_data.is_empty():
		return ERR_INVALID_DATA
	var vertices: PackedVector2Array = border_data.vertices
	var country_vertices: Dictionary = border_data.country_vertices
	var administrative_vertices_by_country: Dictionary = border_data.administrative_vertices_by_country
	if not outlines.is_empty():
		vertices.append_array(outlines.country)
		country_vertices["PL"] = outlines.country
		administrative_vertices_by_country["PL"] = outlines.administrative
		var polish_neighbors := {}
		for country in outlines.neighbors:
			polish_neighbors[country] = true
			if not border_data.neighbors.has(country):
				border_data.neighbors[country] = {}
			border_data.neighbors[country]["PL"] = true
		border_data.neighbors["PL"] = polish_neighbors
	if vertices.size() < 2 or vertices.size() % 2 != 0:
		return ERR_INVALID_DATA
	var selection_meshes := {}
	for country_id in country_vertices:
		var selection_mesh := _create_line_mesh(country_vertices[country_id])
		if selection_mesh == null:
			return ERR_CANT_CREATE
		selection_meshes[country_id] = selection_mesh
	var borders := BorderTiles.build(vertices, BORDER_COLOR)
	if borders == null:
		return ERR_CANT_CREATE
	borders.name = "CountryBorders"
	add_child(borders)
	_country_neighbors = border_data.neighbors
	_region_neighbors = border_data.region_neighbors
	_administrative_vertices_by_country = administrative_vertices_by_country
	_country_selection_meshes = selection_meshes
	_selection_mesh_instance = MeshInstance2D.new()
	_selection_mesh_instance.name = "CountrySelectionBorder"
	_selection_mesh_instance.z_index = 2
	_selection_mesh_instance.modulate = Color("ffd166")
	_selection_mesh_instance.hide()
	add_child(_selection_mesh_instance)
	_segment_count = vertices.size() >> 1
	return OK


func get_segment_count() -> int:
	return _segment_count


func get_country_neighbors() -> Dictionary:
	return _country_neighbors.duplicate(true)


func get_region_neighbors() -> Dictionary:
	return _region_neighbors.duplicate(true)


func replace_country_region_neighbors(country_id: String, region_neighbors: Dictionary) -> void:
	var prefix := country_id + "-ADM1-"
	var remove_ids: Array[String] = []
	for region_id in _region_neighbors.keys():
		if str(region_id).begins_with(prefix):
			remove_ids.append(str(region_id))
	for region_id in remove_ids:
		for neighbor_id in _region_neighbors.get(region_id, {}).keys():
			if _region_neighbors.has(neighbor_id):
				_region_neighbors[neighbor_id].erase(region_id)
		_region_neighbors.erase(region_id)
	for region_id in region_neighbors:
		if not str(region_id).begins_with(prefix) or not region_neighbors[region_id] is Dictionary:
			continue
		_region_neighbors[region_id] = region_neighbors[region_id].duplicate(true)


func get_administrative_vertices_by_country() -> Dictionary:
	return _administrative_vertices_by_country.duplicate(true)


func has_cached_selection_country(country_id: String) -> bool:
	return _country_selection_meshes.has(country_id)


func create_alliance_outline_mesh(country_ids: Array[String]) -> ArrayMesh:
	var vertices := PackedVector2Array()
	var seen := {}
	for country_id in country_ids:
		if seen.has(country_id):
			continue
		seen[country_id] = true
		var outline: Variant = _country_selection_meshes.get(country_id)
		if not outline is ArrayMesh or outline.get_surface_count() != 1:
			continue
		var arrays: Array = outline.surface_get_arrays(0)
		var country_vertices: Variant = arrays[Mesh.ARRAY_VERTEX]
		if country_vertices is PackedVector2Array:
			vertices.append_array(country_vertices)
	return _create_line_mesh(vertices) if vertices.size() >= 2 else null


func _create_line_mesh(vertices: PackedVector2Array) -> ArrayMesh:
	if vertices.size() < 2 or vertices.size() % 2 != 0:
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
	return mesh if mesh.get_surface_count() == 1 else null


func set_selected_country_id(country_id: String) -> void:
	if _selection_mesh_instance == null:
		return
	var mesh: ArrayMesh = _country_selection_meshes.get(country_id)
	if country_id.is_empty() or mesh == null:
		_selected_country_id = ""
		_selection_mesh_instance.mesh = null
		_selection_mesh_instance.hide()
		return
	if _selected_country_id == country_id and _selection_mesh_instance.mesh == mesh:
		_selection_mesh_instance.show()
		return
	_selected_country_id = country_id
	_selection_mesh_instance.mesh = mesh
	_selection_mesh_instance.show()


static func collect_country_border_vertices(regions: Array[Dictionary],
		clip_boundary: PackedVector2Array = PackedVector2Array(),
		excluded_country_ids: Dictionary = {}) -> PackedVector2Array:
	return collect_country_border_data(regions, clip_boundary, excluded_country_ids).get(
		"vertices", PackedVector2Array())


static func collect_country_border_data(regions: Array[Dictionary],
		clip_boundary: PackedVector2Array = PackedVector2Array(),
		excluded_country_ids: Dictionary = {}) -> Dictionary:
	var segments := {}
	var clip_segments := {}
	for index in range(clip_boundary.size() - 1):
		var first := clip_boundary[index]
		var second := clip_boundary[index + 1]
		if first != second:
			clip_segments[_segment_key(first, second)] = true
	for region in regions:
		var region_id := str(region.get("region_id", ""))
		var country_id := str(region.get("country_id", ""))
		if region_id.is_empty() or country_id.is_empty() or not region.get("polygons") is Array:
			return {}
		for polygon in region.polygons:
			if not polygon is Dictionary or not polygon.get("exterior") is Array \
					or not polygon.get("holes") is Array:
				return {}
			if not _add_ring(segments, polygon.exterior, region_id, country_id, clip_segments):
				return {}
			for hole in polygon.holes:
				if not _add_ring(segments, hole, region_id, country_id, clip_segments):
					return {}
	var vertices := PackedVector2Array()
	var country_vertices := {}
	var neighbors := {}
	var region_neighbors := {}
	var administrative_vertices_by_country := {}
	for key in segments:
		var entry: Dictionary = segments[key]
		var region_ids: Dictionary = entry.region_ids
		var country_ids: Dictionary = entry.country_ids
		var ids: Array = country_ids.keys()
		ids.sort()
		var region_id_list: Array = region_ids.keys()
		region_id_list.sort()
		if region_id_list.size() > 1 and ids.size() == 1:
			var country_id := str(ids[0])
			if not excluded_country_ids.has(country_id):
				var interior_vertices: PackedVector2Array = administrative_vertices_by_country.get(
					country_id, PackedVector2Array())
				interior_vertices.append(entry.start)
				interior_vertices.append(entry.end)
				administrative_vertices_by_country[country_id] = interior_vertices
			for first_index in region_id_list.size():
				var first_region_id := str(region_id_list[first_index])
				var first_neighbors: Dictionary = region_neighbors.get(first_region_id, {})
				for second_index in range(first_index + 1, region_id_list.size()):
					var second_region_id := str(region_id_list[second_index])
					first_neighbors[second_region_id] = true
					var second_neighbors: Dictionary = region_neighbors.get(second_region_id, {})
					second_neighbors[first_region_id] = true
					region_neighbors[second_region_id] = second_neighbors
				region_neighbors[first_region_id] = first_neighbors
		# Hide borders shared by regions of the same country. Keep outer edges and
		# borders shared by different countries, writing each shared edge once.
		if region_ids.size() == 1 or country_ids.size() > 1:
			var excluded := false
			for country_id in ids:
				excluded = excluded or excluded_country_ids.has(country_id)
			if not excluded:
				vertices.append(entry.start)
				vertices.append(entry.end)
			for country_id in ids:
				if not excluded_country_ids.has(country_id):
					_append_country_segment(country_vertices, str(country_id), entry.start, entry.end)
		if country_ids.size() > 1:
			for first_index in ids.size():
				var first_id := str(ids[first_index])
				var first_neighbors: Dictionary = neighbors.get(first_id, {})
				for second_index in range(first_index + 1, ids.size()):
					var second_id := str(ids[second_index])
					first_neighbors[second_id] = true
					var second_neighbors: Dictionary = neighbors.get(second_id, {})
					second_neighbors[first_id] = true
					neighbors[second_id] = second_neighbors
				neighbors[first_id] = first_neighbors
	return {"vertices": vertices, "country_vertices": country_vertices, "neighbors": neighbors,
		"region_neighbors": region_neighbors,
		"administrative_vertices_by_country": administrative_vertices_by_country}


static func _append_country_segment(country_vertices: Dictionary, country_id: String,
		start: Vector2, end: Vector2) -> void:
	var vertices: PackedVector2Array = country_vertices.get(country_id, PackedVector2Array())
	vertices.append(start)
	vertices.append(end)
	country_vertices[country_id] = vertices


static func _add_ring(segments: Dictionary, ring: Array, region_id: String,
		country_id: String, clip_segments: Dictionary = {}) -> bool:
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
		var key := _segment_key(start, end)
		if clip_segments.has(key):
			continue
		if not segments.has(key):
			segments[key] = {"start": start, "end": end, "region_ids": {}, "country_ids": {}}
		var entry: Dictionary = segments[key]
		entry.region_ids[region_id] = true
		entry.country_ids[country_id] = true
	return true


static func _segment_key(start: Vector2, end: Vector2) -> Vector4i:
	var first := Vector2i(roundi(start.x * 1000.0), roundi(start.y * 1000.0))
	var second := Vector2i(roundi(end.x * 1000.0), roundi(end.y * 1000.0))
	if second < first:
		return Vector4i(second.x, second.y, first.x, first.y)
	return Vector4i(first.x, first.y, second.x, second.y)


static func _valid_point(value: Variant) -> bool:
	return value is Array and value.size() == 2 \
		and (value[0] is int or value[0] is float) \
		and (value[1] is int or value[1] is float) \
		and is_finite(float(value[0])) and is_finite(float(value[1]))
