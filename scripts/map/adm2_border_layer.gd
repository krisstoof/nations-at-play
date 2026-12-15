extends Node2D

const MapData = preload("res://scripts/data/map_data_loader.gd")

const BORDER_COLOR := Color(0.39, 0.47, 0.52, 0.58)

var _lod_instances := {}
var _segment_counts := {}
var _active_lod := 0


func build(data: MapData) -> Error:
	if data == null or not data.has_adm2():
		return ERR_INVALID_DATA
	return build_from_vertices(data.get_adm2_lod_vertices(1), data.get_adm2_lod_vertices(2))


func build_from_vertices(lod1_vertices: PackedVector2Array, lod2_vertices: PackedVector2Array) -> Error:
	var pending := {}
	for lod in [1, 2]:
		var vertices := lod1_vertices if lod == 1 else lod2_vertices
		if vertices.size() < 2 or vertices.size() % 2 != 0:
			return ERR_INVALID_DATA
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
		if mesh.get_surface_count() != 1:
			return ERR_CANT_CREATE
		var instance := MeshInstance2D.new()
		instance.name = "ADM2BordersLOD%d" % lod
		instance.mesh = mesh
		instance.modulate = BORDER_COLOR
		instance.visible = false
		pending[lod] = instance
		_segment_counts[lod] = vertices.size() / 2
	for lod in [1, 2]:
		add_child(pending[lod])
	_lod_instances = pending
	set_active_lod(0)
	return OK


func set_active_lod(lod: int) -> void:
	var valid_lod := lod if lod in [0, 1, 2] else 0
	if valid_lod == _active_lod and not _lod_instances.is_empty():
		return
	_active_lod = valid_lod
	for level in _lod_instances:
		(_lod_instances[level] as MeshInstance2D).visible = level == _active_lod


func get_active_lod() -> int:
	return _active_lod


func is_lod_visible(lod: int) -> bool:
	return _lod_instances.has(lod) and (_lod_instances[lod] as MeshInstance2D).visible


func get_segment_count(lod: int) -> int:
	return int(_segment_counts.get(lod, 0))


func get_mesh(lod: int) -> ArrayMesh:
	if not _lod_instances.has(lod):
		return null
	return (_lod_instances[lod] as MeshInstance2D).mesh as ArrayMesh
