extends Node2D

const MapData = preload("res://scripts/data/map_data_loader.gd")

const BORDER_COLOR := Color(0.39, 0.47, 0.52, 0.58)

var _data: MapData
var _lod_instances := {}
var _segment_counts := {}
var _active_lod := 0


func build(data: MapData) -> Error:
	if data == null or not data.has_adm2():
		return ERR_INVALID_DATA
	_clear_instances()
	_data = data
	_active_lod = 0
	return OK


func build_from_vertices(lod1_vertices: PackedVector2Array, lod2_vertices: PackedVector2Array) -> Error:
	var pending := {}
	var segment_counts := {}
	for lod in [1, 2]:
		var vertices := lod1_vertices if lod == 1 else lod2_vertices
		var instance := _make_instance(lod, vertices)
		if instance == null:
			for created in pending.values():
				(created as MeshInstance2D).free()
			return ERR_INVALID_DATA if vertices.size() < 2 or vertices.size() % 2 != 0 else ERR_CANT_CREATE
		pending[lod] = instance
		segment_counts[lod] = vertices.size() / 2
	_clear_instances()
	_data = null
	for lod in [1, 2]:
		add_child(pending[lod])
	_lod_instances = pending
	_segment_counts = segment_counts
	_active_lod = 0
	return OK


func _make_instance(lod: int, vertices: PackedVector2Array) -> MeshInstance2D:
	if vertices.size() < 2 or vertices.size() % 2 != 0:
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
	if mesh.get_surface_count() != 1:
		return null
	var instance := MeshInstance2D.new()
	instance.name = "ADM2BordersLOD%d" % lod
	instance.mesh = mesh
	instance.modulate = BORDER_COLOR
	instance.visible = false
	return instance


func _clear_instances() -> void:
	for child in _lod_instances.values():
		if is_instance_valid(child) and child.get_parent() == self:
			remove_child(child)
			child.free()
	_lod_instances.clear()
	_segment_counts.clear()


func set_active_lod(lod: int) -> void:
	var valid_lod := lod if lod in [0, 1, 2] else 0
	if valid_lod == 0:
		_active_lod = 0
		for level in _lod_instances:
			(_lod_instances[level] as MeshInstance2D).visible = false
		return
	if not _lod_instances.has(valid_lod):
		if _data == null:
			_active_lod = 0
			return
		var instance := _make_instance(valid_lod, _data.get_adm2_lod_vertices(valid_lod))
		if instance == null:
			_active_lod = 0
			for level in _lod_instances:
				(_lod_instances[level] as MeshInstance2D).visible = false
			return
		add_child(instance)
		_lod_instances[valid_lod] = instance
		_segment_counts[valid_lod] = int(_data.get_adm2_lod_metadata(valid_lod).get("segment_count", 0))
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
