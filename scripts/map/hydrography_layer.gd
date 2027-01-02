extends Node2D

const BorderTiles = preload("res://scripts/map/border_mesh_tiles.gd")
const Style = preload("res://scripts/map/hydrography_style.gd")

var _river_groups: Dictionary = {}
var _lake_groups: Dictionary = {}
var _river_thresholds: Dictionary = {}
var _lake_thresholds: Dictionary = {}
var _mode := "administrative"
var _meters_per_pixel := INF
var _lake_mesh_count := 0
var _river_segment_count := 0


func build(product: Dictionary) -> Error:
	name = "MapHydrography"
	z_index = 1
	for river in product.get("rivers", []):
		var vertices := PackedVector2Array()
		for line in river.get("geometry", []):
			for index in range(line.size() - 1):
				vertices.append(Vector2(line[index][0], line[index][1]))
				vertices.append(Vector2(line[index + 1][0], line[index + 1][1]))
		if vertices.is_empty():
			return ERR_INVALID_DATA
		var group := BorderTiles.build(vertices, Style.river_color(_mode))
		if group == null:
			return ERR_CANT_CREATE
		group.name = str(river.id)
		add_child(group)
		_river_groups[river.id] = group
		_river_thresholds[river.id] = float(river.show_at_or_below_m_per_pixel)
		_river_segment_count += vertices.size() >> 1
		group.hide()
	for lake in product.get("lakes", []):
		var group := Node2D.new()
		group.name = str(lake.id)
		add_child(group)
		for polygon in lake.get("geometry", []):
			var mesh: Dictionary = polygon.get("mesh", {})
			if not _append_polygon_mesh(group, mesh):
				return ERR_INVALID_DATA
		_lake_groups[lake.id] = group
		_lake_thresholds[lake.id] = float(lake.show_at_or_below_m_per_pixel)
		group.hide()
	return OK if _lake_mesh_count > 0 and _river_segment_count > 0 else ERR_INVALID_DATA


func _append_polygon_mesh(parent: Node2D, mesh_data: Dictionary) -> bool:
	var source_vertices: Array = mesh_data.get("vertices", [])
	var source_indices: Array = mesh_data.get("indices", [])
	var source_batches: Array = mesh_data.get("batches", [])
	if source_vertices.size() < 6 or source_vertices.size() % 2 != 0 \
			or source_indices.is_empty() or source_indices.size() % 3 != 0 or source_batches.is_empty():
		return false
	var start := 0
	for batch in source_batches:
		if not batch is Dictionary or not batch.get("origin") is Array \
				or batch.origin.size() != 2 or not _is_integer(batch.get("index_count")):
			return false
		var count := int(batch.index_count)
		if count <= 0 or count % 3 != 0 or start + count > source_indices.size():
			return false
		var origin := Vector2(batch.origin[0], batch.origin[1])
		if not origin.is_finite() or not is_finite(float(batch.origin[0])) \
				or not is_finite(float(batch.origin[1])):
			return false
		var vertices := PackedVector2Array()
		var indices := PackedInt32Array()
		var vertex_remap := {}
		for offset in count:
			var raw_index: Variant = source_indices[start + offset]
			if not _is_integer(raw_index):
				return false
			var source_index := int(raw_index)
			if source_index < 0 or source_index >= (source_vertices.size() >> 1):
				return false
			if not vertex_remap.has(source_index):
				vertex_remap[source_index] = vertices.size()
				vertices.append(Vector2(source_vertices[source_index * 2] - origin.x,
					source_vertices[source_index * 2 + 1] - origin.y))
			indices.append(int(vertex_remap[source_index]))
		start += count
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_INDEX] = indices
		var array_mesh := ArrayMesh.new()
		array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
			Mesh.ARRAY_FLAG_USE_2D_VERTICES)
		if array_mesh.get_surface_count() != 1:
			return false
		var instance := MeshInstance2D.new()
		instance.mesh = array_mesh
		instance.position = origin
		parent.add_child(instance)
		_lake_mesh_count += 1
	return start == source_indices.size()


func _is_integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value) and int(value) == value


func set_view(meters_per_pixel: float, mode: String) -> void:
	_meters_per_pixel = meters_per_pixel
	_mode = mode if mode in ["administrative", "terrain", "analytical"] else "administrative"
	for lake_id in _lake_groups:
		var group: Node2D = _lake_groups[lake_id]
		group.visible = Style.is_visible(_mode, "lake", float(_lake_thresholds[lake_id]),
			_meters_per_pixel, group.visible)
		group.modulate = Style.lake_color(_mode)
	for river_id in _river_groups:
		var group: Node2D = _river_groups[river_id]
		group.visible = Style.is_visible(_mode, "river", float(_river_thresholds[river_id]),
			_meters_per_pixel, group.visible)
		group.modulate = Style.river_color(_mode)


func get_river_ids() -> Array[String]:
	var result: Array[String] = []
	for river_id in _river_groups:
		result.append(str(river_id))
	result.sort()
	return result


func get_lake_ids() -> Array[String]:
	var result: Array[String] = []
	for lake_id in _lake_groups:
		result.append(str(lake_id))
	result.sort()
	return result


func get_visible_river_ids() -> Array[String]:
	var result: Array[String] = []
	for river_id in _river_groups:
		if (_river_groups[river_id] as Node2D).visible:
			result.append(str(river_id))
	result.sort()
	return result


func get_visible_lake_ids() -> Array[String]:
	var result: Array[String] = []
	for lake_id in _lake_groups:
		if (_lake_groups[lake_id] as Node2D).visible:
			result.append(str(lake_id))
	result.sort()
	return result


func get_river_segment_count() -> int:
	return _river_segment_count


func get_lake_mesh_count() -> int:
	return _lake_mesh_count
