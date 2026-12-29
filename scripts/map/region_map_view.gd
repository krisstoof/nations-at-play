extends Node2D

var _region_id: String
var _fills: Array[MeshInstance2D] = []
var _base_color := Color.WHITE
var _administrative_color := Color.WHITE
var _selected := false
var _selection_tint_strength := 0.22
var _interior_anchor: Variant = null

const SELECTION_TINT := Color("fff1c8")
const FILL_TILE_SIZE := 512.0
const SMALL_FILL_VERTEX_LIMIT := 256


func get_region_id() -> String:
	return _region_id


func set_fill_color(color: Color) -> void:
	if _base_color == color:
		return
	_base_color = color
	_apply_fill_color()


func set_administrative_fill_color(color: Color) -> void:
	_administrative_color = color


func get_administrative_fill_color() -> Color:
	return _administrative_color


func set_selection_tint_strength(value: float) -> void:
	var strength := clampf(value, 0.0, 0.22)
	if _selection_tint_strength == strength:
		return
	_selection_tint_strength = strength
	_apply_fill_color()


func set_selected(selected: bool) -> void:
	if _selected == selected:
		return
	_selected = selected
	_apply_fill_color()


func is_selected() -> bool:
	return _selected


func get_base_fill_color() -> Color:
	return _base_color


## Fallback for maps without label points. Use a rendered triangle, which
## cannot fall in a hole or between disconnected components.
func get_interior_anchor() -> Vector2:
	if _interior_anchor != null:
		return _interior_anchor
	var largest_area := -1.0
	for fill in _fills:
		var arrays := fill.mesh.surface_get_arrays(0)
		var vertices: PackedVector2Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size(), 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			var area := absf((b - a).cross(c - a))
			if area > largest_area:
				largest_area = area
				_interior_anchor = (a + b + c) / 3.0 + fill.position
	return _interior_anchor


func _apply_fill_color() -> void:
	var color := _base_color.lerp(SELECTION_TINT, _selection_tint_strength) if _selected else _base_color
	for fill in _fills:
		fill.modulate = color


func build(id: String, components: Array, color: Color) -> Error:
	_region_id = id
	name = id
	for buffer in _batch_small_components(components):
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = buffer.vertices
		arrays[Mesh.ARRAY_INDEX] = buffer.indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
		if mesh.get_surface_count() != 1:
			return ERR_CANT_CREATE
		var instance := MeshInstance2D.new()
		instance.mesh = mesh
		instance.position = buffer.origin
		instance.use_parent_material = true
		_fills.append(instance)
		add_child(instance)
	if _fills.is_empty():
		return ERR_INVALID_DATA
	set_administrative_fill_color(color)
	set_fill_color(color)
	return OK


## Many coastal regions have hundreds of small islands with the same fill.
## Merge nearby buffers with equal origins to keep their float32 coordinates
## and triangle topology intact, and keep the resulting culling bounds local.
func _batch_small_components(components: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var batches := {}
	for buffers in components:
		for buffer: Dictionary in buffers:
			var vertices: PackedVector2Array = buffer.vertices
			if components.size() < 3 or vertices.is_empty() or vertices.size() > SMALL_FILL_VERTEX_LIMIT:
				result.append(buffer)
				continue
			var origin: Vector2 = buffer.origin
			var tile := ((vertices[0] + origin) / FILL_TILE_SIZE).floor()
			var contained := true
			for point in vertices:
				if ((point + origin) / FILL_TILE_SIZE).floor() != tile:
					contained = false
					break
			if not contained:
				result.append(buffer)
				continue
			var key := Vector4(origin.x, origin.y, tile.x, tile.y)
			if not batches.has(key):
				var batch := {"origin": origin, "vertices": PackedVector2Array(),
					"indices": PackedInt32Array()}
				batches[key] = batch
				result.append(batch)
			var batch: Dictionary = batches[key]
			var merged_vertices: PackedVector2Array = batch.vertices
			var merged_indices: PackedInt32Array = batch.indices
			var vertex_offset := merged_vertices.size()
			merged_vertices.append_array(vertices)
			for index: int in buffer.indices:
				merged_indices.append(index + vertex_offset)
			batch["vertices"] = merged_vertices
			batch["indices"] = merged_indices
	return result
