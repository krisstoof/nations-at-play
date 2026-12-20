extends RefCounted
class_name RegionHitTester

const MapData = preload("res://scripts/data/map_data_loader.gd")
const EDGE_EPSILON := 0.0001 # Map units; 10 cm for the PRG projection scale.
const GRID_CELL_SIZE := 250.0 # 250 km at the continental map's 1 km map unit.

var _regions: Array[Dictionary] = []
var _regions_by_id := {}
var _regions_by_country := {}
var _spatial_grid := {}
var _map_bounds := Rect2()
var _configured := false


func configure(data: MapData) -> Error:
	_regions.clear()
	_regions_by_id.clear()
	_regions_by_country.clear()
	_spatial_grid.clear()
	_configured = false
	if data == null or data.get_catalog() == null:
		return ERR_INVALID_DATA
	_map_bounds = data.get_map_bounds()
	if not _map_bounds.has_area() or not _map_bounds.position.is_finite() or not _map_bounds.size.is_finite():
		return ERR_INVALID_DATA
	for id in data.get_region_ids():
		var source: Dictionary = data.get_region_geometry(id)
		var definition = data.get_catalog().get_region(id)
		if source.is_empty() or not source.get("polygons") is Array:
			_regions.clear()
			return ERR_INVALID_DATA
		var parts: Array[Dictionary] = []
		for polygon in source.polygons:
			if not polygon is Dictionary or not polygon.get("exterior") is Array or not polygon.get("holes") is Array:
				_regions.clear()
				return ERR_INVALID_DATA
			var exterior := _packed_ring(polygon.exterior)
			if exterior.size() < 4:
				_regions.clear()
				return ERR_INVALID_DATA
			var holes: Array[PackedVector2Array] = []
			for hole in polygon.holes:
				var packed_hole := _packed_ring(hole)
				if packed_hole.size() < 4:
					_regions.clear()
					return ERR_INVALID_DATA
				holes.append(packed_hole)
			parts.append({"bounds": _ring_bounds(exterior), "exterior": exterior, "holes": holes})
		var indexed_bounds: Rect2 = data.get_region_spatial_bounds(id)
		var prepared := {"id": id, "country_id": definition.country_id,
			"bounds": indexed_bounds, "parts": parts}
		_regions.append(prepared)
		_regions_by_id[id] = prepared
		if not _regions_by_country.has(definition.country_id):
			_regions_by_country[definition.country_id] = []
		_regions_by_country[definition.country_id].append(id)
		var first_cell := Vector2i(floori(prepared.bounds.position.x / GRID_CELL_SIZE),
			floori(prepared.bounds.position.y / GRID_CELL_SIZE))
		var last_cell := Vector2i(floori(prepared.bounds.end.x / GRID_CELL_SIZE),
			floori(prepared.bounds.end.y / GRID_CELL_SIZE))
		for cell_x in range(first_cell.x, last_cell.x + 1):
			for cell_y in range(first_cell.y, last_cell.y + 1):
				var cell_key := Vector2i(cell_x, cell_y)
				if not _spatial_grid.has(cell_key):
					_spatial_grid[cell_key] = []
				_spatial_grid[cell_key].append(id)
	_regions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	for candidates in _spatial_grid.values():
		candidates.sort()
	_configured = not _regions.is_empty()
	return OK if _configured else ERR_INVALID_DATA


## Returns value-copied packed rings from the immutable hit-test cache.
## Mutating the returned list or arrays cannot alter the tester's geometry.
func get_region_rings(region_id: String) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	var region: Dictionary = _regions_by_id.get(region_id, {})
	for part in region.get("parts", []):
		result.append(part.exterior)
		for hole in part.holes:
			result.append(hole)
	return result


func get_region_bounds(region_id: String) -> Rect2:
	var region: Dictionary = _regions_by_id.get(region_id, {})
	return region.get("bounds", Rect2())


func get_region_country_id(region_id: String) -> String:
	return str(_regions_by_id.get(region_id, {}).get("country_id", ""))


func get_country_bounds(country_id: String) -> Rect2:
	var region_ids: Array = _regions_by_country.get(country_id, [])
	if region_ids.is_empty():
		return Rect2()
	var bounds: Rect2 = _regions_by_id[region_ids[0]].bounds
	for index in range(1, region_ids.size()):
		bounds = bounds.merge(_regions_by_id[region_ids[index]].bounds)
	return bounds


func find_region(map_position: Vector2) -> String:
	if not _configured or not map_position.is_finite() or not _contains(_map_bounds, map_position):
		return ""
	var first_boundary_id := ""
	var cell := Vector2i(floori(map_position.x / GRID_CELL_SIZE), floori(map_position.y / GRID_CELL_SIZE))
	for region_id in _spatial_grid.get(cell, []):
		var region: Dictionary = _regions_by_id[region_id]
		if not _contains(region.bounds, map_position):
			continue
		var region_is_interior := false
		var region_is_boundary := false
		for part in region.parts:
			if not _contains(part.bounds, map_position):
				continue
			var exterior_result := _ring_relation(part.exterior, map_position)
			if exterior_result == 0:
				continue
			if exterior_result == 2:
				region_is_boundary = true
				continue
			var in_hole := false
			for hole in part.holes:
				var hole_result := _ring_relation(hole, map_position)
				if hole_result == 2:
					region_is_boundary = true
					in_hole = true
					break
				if hole_result == 1:
					in_hole = true
					break
			if not in_hole:
				region_is_interior = true
		if region_is_interior:
			# IDs are sorted at configuration. Any later interior has a larger ID;
			# interiors outrank boundaries encountered earlier.
			return region.id
		elif region_is_boundary and first_boundary_id.is_empty():
			first_boundary_id = region.id
	return first_boundary_id


func _packed_ring(source: Array) -> PackedVector2Array:
	var ring := PackedVector2Array()
	for point in source:
		if not point is Array or point.size() != 2 or not (point[0] is int or point[0] is float) or not (point[1] is int or point[1] is float):
			return PackedVector2Array()
		var value := Vector2(float(point[0]), float(point[1]))
		if not value.is_finite():
			return PackedVector2Array()
		ring.append(value)
	return ring


func _ring_bounds(ring: PackedVector2Array) -> Rect2:
	var minimum := ring[0]
	var maximum := ring[0]
	for point in ring:
		minimum = minimum.min(point)
		maximum = maximum.max(point)
	return Rect2(minimum, maximum - minimum)


func _contains(bounds: Rect2, point: Vector2) -> bool:
	return point.x >= bounds.position.x - EDGE_EPSILON and point.y >= bounds.position.y - EDGE_EPSILON \
		and point.x <= bounds.end.x + EDGE_EPSILON and point.y <= bounds.end.y + EDGE_EPSILON


## Returns 0 outside, 1 inside, and 2 on the ring boundary.
func _ring_relation(ring: PackedVector2Array, point: Vector2) -> int:
	var inside := false
	for index in ring.size() - 1:
		var a := ring[index]
		var b := ring[index + 1]
		var edge := b - a
		var relative := point - a
		var edge_length := edge.length()
		if edge_length > 0.0 and absf(edge.cross(relative)) <= EDGE_EPSILON * edge_length:
			var projection := relative.dot(edge)
			if projection >= -EDGE_EPSILON * edge_length and projection <= edge.length_squared() + EDGE_EPSILON * edge_length:
				return 2
		if (a.y > point.y) != (b.y > point.y):
			var crossing_x := a.x + (point.y - a.y) * (b.x - a.x) / (b.y - a.y)
			if point.x < crossing_x:
				inside = not inside
	return 1 if inside else 0
