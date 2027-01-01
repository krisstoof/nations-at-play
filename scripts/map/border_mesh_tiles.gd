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


## Stage border uploads as bounded mesh surfaces. The group remains hidden until
## the renderer atomically replaces its ADM0 fallback with the completed ADM1.
static func create_incremental(vertices: PackedVector2Array, color: Color) -> Dictionary:
	var group := Node2D.new()
	group.modulate = color
	group.hide()
	return {"vertices": vertices, "next_vertex_index": 0, "tiles": {},
		"tile_keys": [], "next_tile_index": 0, "next_tile_vertex_index": 0,
		"group": group, "failed": vertices.size() % 2 != 0}


static func process_incremental(state: Dictionary, max_vertices_per_step: int = 2048) -> bool:
	if state.get("failed", false):
		return true
	var step_vertices := maxi(2, max_vertices_per_step - max_vertices_per_step % 2)
	var vertices: PackedVector2Array = state.get("vertices", PackedVector2Array())
	var next_vertex_index := int(state.get("next_vertex_index", 0))
	if next_vertex_index < vertices.size():
		var end_index := mini(vertices.size(), next_vertex_index + step_vertices)
		var tiles: Dictionary = state.get("tiles", {})
		for index in range(next_vertex_index, end_index, 2):
			var first := vertices[index]
			var second := vertices[index + 1]
			var tile := Vector2i(((first + second) / (TILE_SIZE * 2.0)).floor())
			if not tiles.has(tile):
				tiles[tile] = []
			var edges: Array = tiles[tile]
			edges.append(first)
			edges.append(second)
		state["tiles"] = tiles
		state["next_vertex_index"] = end_index
		if end_index >= vertices.size():
			var tile_keys: Array = tiles.keys()
			tile_keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
				return a.x < b.x if a.x != b.x else a.y < b.y)
			state["tile_keys"] = tile_keys
		return false
	var tile_keys: Array = state.get("tile_keys", [])
	var tile_index := int(state.get("next_tile_index", 0))
	if tile_index >= tile_keys.size():
		return true
	var tile_key: Vector2i = tile_keys[tile_index]
	var tile_edges: Array = state.tiles[tile_key]
	var tile_vertex_index := int(state.get("next_tile_vertex_index", 0))
	var tile_end_index := mini(tile_edges.size(), tile_vertex_index + step_vertices)
	var chunk := PackedVector2Array()
	chunk.resize(tile_end_index - tile_vertex_index)
	for index in chunk.size():
		chunk[index] = tile_edges[tile_vertex_index + index]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = chunk
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
	if mesh.get_surface_count() != 1:
		state["failed"] = true
		return true
	var instance := MeshInstance2D.new()
	instance.mesh = mesh
	(state.group as Node2D).add_child(instance)
	if tile_end_index >= tile_edges.size():
		state["next_tile_index"] = tile_index + 1
		state["next_tile_vertex_index"] = 0
	else:
		state["next_tile_vertex_index"] = tile_end_index
	return int(state.get("next_tile_index", 0)) >= tile_keys.size()
