extends Node2D
class_name RegionSelectionOverlay

signal outline_cached(region_id: String, charge_bytes: int)

const OUTLINE_SHADER = preload("res://shaders/region_selection_outline.gdshader")
const GOLD := Color("f2c66d")
const OUTLINE_WIDTH := 3.0
const MITER_LIMIT := 4.0

var _mesh_instance: MeshInstance2D
var _material: ShaderMaterial
var _mesh_cache: Dictionary = {}
var _ring_count_cache: Dictionary = {}
var _build_count := 0
var _built_vertex_count := 0
var _outline_admission: Callable
var _outline_admission_release: Callable


func _ready() -> void:
	_ensure_mesh_instance()


func show_region(region_id: String, rings: Array[PackedVector2Array], effective_scale: float) -> void:
	show_outline(get_outline_mesh(region_id, rings), effective_scale)
	if _mesh_instance.visible:
		name = "Selection_%s" % region_id


func show_outline(mesh: ArrayMesh, effective_scale: float, color: Color = GOLD,
		width: float = OUTLINE_WIDTH) -> void:
	_ensure_mesh_instance()
	_mesh_instance.mesh = mesh
	_mesh_instance.visible = mesh != null
	_mesh_instance.modulate = color
	_material.set_shader_parameter("half_width", width * 0.5)
	set_effective_scale(effective_scale)


func get_outline_mesh(region_id: String, rings: Array[PackedVector2Array] = []) -> ArrayMesh:
	if not cache_outline(region_id, rings):
		return null
	return _mesh_cache[region_id]


func set_outline_admission(admission: Callable, admission_release: Callable = Callable()) -> void:
	_outline_admission = admission
	_outline_admission_release = admission_release


func estimate_outline_byte_count(rings: Array[PackedVector2Array]) -> int:
	var vertex_count := 0
	var index_count := 0
	for ring in rings:
		var point_count := ring.size()
		if point_count > 1 and ring[0] == ring[-1]:
			point_count -= 1
		if point_count < 3:
			continue
		vertex_count += point_count * 2
		index_count += point_count * 6
	# Position and custom miter buffers plus indices, with one CPU and one GPU copy.
	return 2 * (vertex_count * 24 + index_count * 4)


func cache_outline(region_id: String, rings: Array[PackedVector2Array]) -> bool:
	if region_id.is_empty():
		return false
	if _mesh_cache.has(region_id):
		return true
	var estimated_bytes := estimate_outline_byte_count(rings)
	if estimated_bytes <= 0 or (_outline_admission.is_valid()
			and not bool(_outline_admission.call(region_id, estimated_bytes))):
		return false
	var mesh := _build_outline_mesh(rings)
	if mesh == null:
		if _outline_admission_release.is_valid():
			_outline_admission_release.call(region_id)
		return false
	_mesh_cache[region_id] = mesh
	_ring_count_cache[region_id] = rings.size()
	_build_count += 1
	_built_vertex_count += mesh.surface_get_array_len(0)
	outline_cached.emit(region_id, estimated_bytes)
	return true


func clear_selection() -> void:
	_ensure_mesh_instance()
	_mesh_instance.mesh = null
	_mesh_instance.hide()
	name = "RegionSelectionOverlay"


func discard_regions(region_ids: Array) -> void:
	for region_id in region_ids:
		discard_region(str(region_id))


func discard_region(region_id: String) -> void:
	if _mesh_instance != null and _mesh_instance.mesh != null \
			and _mesh_instance.mesh == _mesh_cache.get(region_id):
		clear_selection()
	_mesh_cache.erase(region_id)
	_ring_count_cache.erase(region_id)


func get_cached_region_ids() -> Array:
	return _mesh_cache.keys()


func has_cached_region(region_id: String) -> bool:
	return _mesh_cache.has(region_id)


func get_cached_region_count() -> int:
	return _mesh_cache.size()


func get_cached_ring_count(region_id: String) -> int:
	return int(_ring_count_cache.get(region_id, 0))


func get_cached_byte_count(region_id: String) -> int:
	var mesh: ArrayMesh = _mesh_cache.get(region_id)
	if mesh == null:
		return 0
	# Two floats for position, four for the miter, 32-bit indices and a GPU copy.
	return 2 * (mesh.surface_get_array_len(0) * 24 + mesh.surface_get_array_index_len(0) * 4)


func get_mesh_build_count() -> int:
	return _build_count


func get_built_vertex_count() -> int:
	return _built_vertex_count


func get_outline_width() -> float:
	return OUTLINE_WIDTH


func get_effective_screen_width(effective_scale: float) -> float:
	if _material == null or effective_scale <= 0.0:
		return 0.0
	var shader_scale := float(_material.get_shader_parameter("camera_scale"))
	var half_width := float(_material.get_shader_parameter("half_width"))
	return 2.0 * half_width * effective_scale / maxf(shader_scale, 0.000001)


func set_effective_scale(value: float) -> void:
	if value <= 0.0:
		return
	_ensure_mesh_instance()
	_material.set_shader_parameter("camera_scale", value)


func _ensure_mesh_instance() -> void:
	if _mesh_instance != null:
		return
	_material = ShaderMaterial.new()
	_material.shader = OUTLINE_SHADER
	_material.set_shader_parameter("camera_scale", 1.0)
	_material.set_shader_parameter("half_width", OUTLINE_WIDTH * 0.5)
	_mesh_instance = MeshInstance2D.new()
	_mesh_instance.name = "SelectionOutline"
	_mesh_instance.material = _material
	_mesh_instance.modulate = GOLD
	add_child(_mesh_instance)


func _build_outline_mesh(rings: Array[PackedVector2Array]) -> ArrayMesh:
	var vertices := PackedVector2Array()
	var custom := PackedFloat32Array()
	var indices := PackedInt32Array()
	for ring in rings:
		var point_count := ring.size()
		if point_count > 1 and ring[0] == ring[-1]:
			point_count -= 1
		if point_count < 3:
			continue
		var first_vertex := vertices.size()
		for i in point_count:
			var current := ring[i]
			var previous := ring[(i - 1 + point_count) % point_count]
			var next := ring[(i + 1) % point_count]
			var miter := _miter_offset(previous, current, next)
			vertices.append(current)
			vertices.append(current)
			custom.append_array(PackedFloat32Array([miter.x, miter.y, -1.0, 0.0,
				miter.x, miter.y, 1.0, 0.0]))
		for i in point_count:
			var current := first_vertex + 2 * i
			var next := first_vertex + 2 * ((i + 1) % point_count)
			indices.append_array(PackedInt32Array([current, current + 1, next,
				next, current + 1, next + 1]))
	if vertices.is_empty():
		return null
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	arrays[Mesh.ARRAY_INDEX] = indices
	var custom_format := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
		Mesh.ARRAY_FLAG_USE_2D_VERTICES | custom_format)
	return mesh if mesh.get_surface_count() == 1 else null


func _miter_offset(previous: Vector2, current: Vector2, next: Vector2) -> Vector2:
	var incoming := current - previous
	var outgoing := next - current
	if incoming.length_squared() <= 0.0000001 or outgoing.length_squared() <= 0.0000001:
		return Vector2.UP
	incoming = incoming.normalized()
	outgoing = outgoing.normalized()
	var incoming_normal := Vector2(-incoming.y, incoming.x)
	var outgoing_normal := Vector2(-outgoing.y, outgoing.x)
	var miter := incoming_normal + outgoing_normal
	if miter.length_squared() <= 0.0000001:
		return outgoing_normal
	miter = miter.normalized()
	var denominator := miter.dot(outgoing_normal)
	if absf(denominator) <= 0.0001:
		return outgoing_normal
	miter /= denominator
	if miter.length() > MITER_LIMIT:
		miter = miter.normalized() * MITER_LIMIT
	return miter
