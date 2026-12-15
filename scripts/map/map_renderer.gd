extends Node2D

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const RegionView = preload("res://scripts/map/region_map_view.gd")

# Stable IDs choose swatches independently of the source feature order.
const PALETTE := [
	"82a59a", "bdac7e", "85a7b6", "be9985", "96ae81", "9b90a8", "c49e87", "baa1b8",
	"87aba5", "a7b684", "88a1bc", "c4ae83", "849cbc", "b79eab", "9098b5", "90b59d"
]

var _layer: Node2D
var _views := {}
var _bounds := Rect2()


func get_map_bounds() -> Rect2:
	return _bounds


func get_region(id: String) -> RegionView:
	return _views.get(id)


func fit(area: Vector2, margin: float = 24.0) -> void:
	var space := area - Vector2.ONE * (margin * 2.0)
	if space.x <= 0 or space.y <= 0 or not area.is_finite() or not _bounds.has_area():
		hide()
		return
	var factor := minf(space.x / _bounds.size.x, space.y / _bounds.size.y)
	scale = Vector2.ONE * factor
	position = area * 0.5 - _bounds.get_center() * factor
	show()


func _append_ring(ring: Array, vertices: PackedVector2Array, lines: PackedInt32Array) -> void:
	var first := vertices.size()
	for i in ring.size() - 1:
		vertices.append(Vector2(ring[i][0], ring[i][1]))
		lines.append(first + i)
		lines.append(first + (i + 1) % (ring.size() - 1))


func build(data: MapData, meshes: MeshData) -> Error:
	if data == null or meshes == null or not meshes.matches(data):
		return ERR_INVALID_DATA
	var pending := Node2D.new()
	var views := {}
	var vertices := PackedVector2Array()
	var lines := PackedInt32Array()
	for id in meshes.get_region_ids():
		var view := RegionView.new()
		pending.add_child(view)
		var color := Color(PALETTE[views.size() % PALETTE.size()])
		if view.build(id, meshes.get_region_mesh_data(id), color) != OK:
			pending.free()
			return ERR_CANT_CREATE
		views[id] = view
		for polygon in data.get_region_geometry(id).polygons:
			_append_ring(polygon.exterior, vertices, lines)
			for hole in polygon.holes:
				_append_ring(hole, vertices, lines)

	# Opaque, single-pixel GL lines. Coincident edges cannot accumulate opacity.
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = lines
	var outline := ArrayMesh.new()
	outline.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
	if outline.get_surface_count() != 1:
		pending.free()
		return ERR_CANT_CREATE
	var borders := MeshInstance2D.new()
	borders.name = "AdministrativeBorders"
	borders.mesh = outline
	borders.modulate = Color("263b46")
	pending.add_child(borders)
	if _layer != null:
		_layer.free()
	_layer = pending
	_views = views
	_bounds = data.get_map_bounds()
	add_child(_layer)
	return OK
