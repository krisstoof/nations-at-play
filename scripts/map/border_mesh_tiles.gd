extends RefCounted

const TILE_SIZE := 1024.0


## Keep complete edges in a mesh with tight bounds so CanvasItem culling can
## reject distant borders. Crossing a tile boundary does not split an edge.
static func build(vertices: PackedVector2Array, color: Color) -> Node2D:
	if vertices.is_empty() or vertices.size() % 2 != 0:
		return null
	var by_tile := {}
	for index in range(0, vertices.size(), 2):
		var a := vertices[index]
		var b := vertices[index + 1]
		var tile := Vector2i(((a + b) / (TILE_SIZE * 2.0)).floor())
		if not by_tile.has(tile):
			by_tile[tile] = []
		var edges: Array = by_tile[tile]
		edges.append(a)
		edges.append(b)
	var group := Node2D.new()
	group.modulate = color
	for edges: Array in by_tile.values():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector2Array(edges)
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
		if mesh.get_surface_count() != 1:
			group.free()
			return null
		var instance := MeshInstance2D.new()
		instance.mesh = mesh
		group.add_child(instance)
	return group
