extends Node2D

var _region_id: String
var _fills: Array[MeshInstance2D] = []
var _base_color := Color.WHITE
var _selected := false

const SELECTION_TINT := Color("fff1c8")


func get_region_id() -> String:
	return _region_id


func set_fill_color(color: Color) -> void:
	_base_color = color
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


func _apply_fill_color() -> void:
	var color := _base_color.lerp(SELECTION_TINT, 0.22) if _selected else _base_color
	for fill in _fills:
		fill.modulate = color


func build(id: String, components: Array, color: Color) -> Error:
	_region_id = id
	name = id
	for buffers in components:
		for buffer in buffers:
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
			_fills.append(instance)
			add_child(instance)
	if _fills.is_empty():
		return ERR_INVALID_DATA
	set_fill_color(color)
	return OK
