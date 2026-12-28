extends Node2D

const LAND_COLOR := Color("667176")
const CULL_TILE_SIZE := 2048.0

var _mesh_count := 0
var _vertex_count := 0
var _triangle_count := 0


func build(buffers: Array[Dictionary]) -> Error:
	if buffers.is_empty():
		return ERR_INVALID_DATA
	name = "ContextLand"
	z_index = 0
	var tiles := {}
	for buffer in buffers:
		var vertices: PackedVector2Array = buffer.get("vertices", PackedVector2Array())
		var indices: PackedInt32Array = buffer.get("indices", PackedInt32Array())
		var origin: Vector2 = buffer.get("origin", Vector2.ZERO)
		if vertices.size() < 3 or indices.is_empty() or indices.size() % 3 != 0:
			return ERR_INVALID_DATA
		for i in range(0, indices.size(), 3):
			var first := origin + vertices[indices[i]]
			var second := origin + vertices[indices[i + 1]]
			var third := origin + vertices[indices[i + 2]]
			var center := (first + second + third) / 3.0
			var tile := Vector2i(floori(center.x / CULL_TILE_SIZE), floori(center.y / CULL_TILE_SIZE))
			var tile_origin := Vector2(tile) * CULL_TILE_SIZE
			var tile_first := first - tile_origin
			var tile_second := second - tile_origin
			var tile_third := third - tile_origin
			var grouped: Dictionary = tiles.get(tile, {
				"origin": tile_origin,
				"vertices": PackedVector2Array(),
				"indices": PackedInt32Array(),
			})
			var tile_vertices: PackedVector2Array = grouped.vertices
			var tile_indices: PackedInt32Array = grouped.indices
			var first_index := tile_vertices.size()
			tile_vertices.append(tile_first)
			tile_vertices.append(tile_second)
			tile_vertices.append(tile_third)
			tile_indices.append(first_index)
			tile_indices.append(first_index + 1)
			tile_indices.append(first_index + 2)
			grouped["vertices"] = tile_vertices
			grouped["indices"] = tile_indices
			tiles[tile] = grouped
	var tile_keys: Array = tiles.keys()
	tile_keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y < b.y if a.y != b.y else a.x < b.x)
	for tile in tile_keys:
		var grouped: Dictionary = tiles[tile]
		var vertices: PackedVector2Array = grouped.vertices
		var indices: PackedInt32Array = grouped.indices
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
			Mesh.ARRAY_FLAG_USE_2D_VERTICES)
		if mesh.get_surface_count() != 1:
			return ERR_CANT_CREATE
		var instance := MeshInstance2D.new()
		instance.mesh = mesh
		instance.position = grouped.origin
		instance.modulate = LAND_COLOR
		add_child(instance)
		_mesh_count += 1
		_vertex_count += vertices.size()
		_triangle_count += indices.size() / 3
	return OK


func get_mesh_count() -> int:
	return _mesh_count


func get_vertex_count() -> int:
	return _vertex_count


func get_triangle_count() -> int:
	return _triangle_count
