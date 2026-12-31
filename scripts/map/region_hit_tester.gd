extends RefCounted
class_name RegionHitTester

const MapData = preload("res://scripts/data/map_data_loader.gd")
const EDGE_EPSILON := 0.0001 # Map units; 10 cm for the PRG projection scale.
const GRID_CELL_SIZE := 250.0 # 250 km at the continental map's 1 km map unit.
const RING_BUCKET_HEIGHT := 16.0 # Narrower than the grid used to find candidate regions.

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
		if not _add_region(data, id):
			_regions.clear()
			_regions_by_id.clear()
			_regions_by_country.clear()
			_spatial_grid.clear()
			return ERR_INVALID_DATA
	_regions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	for candidates in _spatial_grid.values():
		candidates.sort()
	_configured = not _regions.is_empty()
	return OK if _configured else ERR_INVALID_DATA


func replace_country_regions(data: MapData, country_id: String) -> Error:
	if not _configured or data == null or country_id.is_empty():
		return ERR_INVALID_PARAMETER
	var prior_ids: Array = _regions_by_country.get(country_id, []).duplicate()
	for region_id in prior_ids:
		_remove_region(str(region_id))
	for region_id in data.get_region_ids():
		var definition = data.get_catalog().get_region(region_id)
		if definition != null and definition.country_id == country_id:
			if not _add_region(data, region_id):
				return ERR_INVALID_DATA
	_regions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	for candidates in _spatial_grid.values():
		candidates.sort()
	return OK


func _add_region(data: MapData, id: String) -> bool:
	var source: Dictionary = data.get_region_geometry(id)
	var definition = data.get_catalog().get_region(id)
	if source.is_empty() or definition == null:
		return false
	var prepared := prepare_region(id, definition.country_id,
		data.get_region_spatial_bounds(id), source)
	return _index_region(prepared)


static func prepare_region(id: String, country_id: String, indexed_bounds: Rect2,
		source: Dictionary) -> Dictionary:
	if id.is_empty() or country_id.is_empty() or not indexed_bounds.has_area() \
			or not source.get("polygons") is Array:
		return {}
	if source.polygons.is_empty():
		return {}
	var parts: Array[Dictionary] = []
	for polygon in source.polygons:
		if not polygon is Dictionary or not polygon.get("exterior") is Array \
				or not polygon.get("holes") is Array:
			return {}
		var exterior := _packed_ring(polygon.exterior)
		if exterior.size() < 4:
			return {}
		var holes: Array[PackedVector2Array] = []
		var hole_y_buckets: Array[Dictionary] = []
		for hole in polygon.holes:
			var packed_hole := _packed_ring(hole)
			if packed_hole.size() < 4:
				return {}
			holes.append(packed_hole)
			hole_y_buckets.append(_ring_y_buckets(packed_hole))
		parts.append({"bounds": _ring_bounds(exterior), "exterior": exterior,
			"exterior_y_buckets": _ring_y_buckets(exterior), "holes": holes,
			"hole_y_buckets": hole_y_buckets})
	return {"id": id, "country_id": country_id, "bounds": indexed_bounds, "parts": parts}


func _index_region(prepared: Dictionary) -> bool:
	if prepared.is_empty() or not prepared.get("bounds", Rect2()).has_area():
		return false
	var id := str(prepared.id)
	_regions.append(prepared)
	_regions_by_id[id] = prepared
	var country_id := str(prepared.country_id)
	if not _regions_by_country.has(country_id):
		_regions_by_country[country_id] = []
	_regions_by_country[country_id].append(id)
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
	return true


func replace_country_regions_prepared(data: MapData, country_id: String,
		prepared_regions: Dictionary) -> Error:
	if not _configured or data == null or country_id.is_empty() or prepared_regions.is_empty():
		return ERR_INVALID_PARAMETER
	var ids: Array[String] = data.get_catalog().get_region_ids_at_level(country_id, 1)
	if ids.is_empty() or prepared_regions.size() != ids.size():
		return ERR_INVALID_DATA
	var pending: Array[Dictionary] = []
	for region_id in ids:
		var prepared: Variant = prepared_regions.get(region_id)
		if not prepared is Dictionary or prepared.get("id") != region_id \
				or prepared.get("country_id") != country_id \
				or not prepared.get("parts") is Array or prepared.parts.is_empty():
			return ERR_INVALID_DATA
		pending.append(prepared)
	for region_id in _regions_by_country.get(country_id, []).duplicate():
		_remove_region(str(region_id))
	for prepared_region in pending:
		if not _index_region(prepared_region):
			return ERR_INVALID_DATA
	_regions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	for candidates in _spatial_grid.values():
		candidates.sort()
	return OK


func _remove_region(region_id: String) -> void:
	var prepared: Dictionary = _regions_by_id.get(region_id, {})
	if prepared.is_empty():
		return
	_regions_by_id.erase(region_id)
	var country_id := str(prepared.get("country_id", ""))
	if _regions_by_country.has(country_id):
		_regions_by_country[country_id].erase(region_id)
		if _regions_by_country[country_id].is_empty():
			_regions_by_country.erase(country_id)
	for index in range(_regions.size() - 1, -1, -1):
		if _regions[index].get("id") == region_id:
			_regions.remove_at(index)
	for cell_key in _spatial_grid.keys().duplicate():
		_spatial_grid[cell_key].erase(region_id)
		if _spatial_grid[cell_key].is_empty():
			_spatial_grid.erase(cell_key)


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


func is_position_in_region(region_id: String, map_position: Vector2) -> bool:
	if not _configured or not map_position.is_finite():
		return false
	var region: Dictionary = _regions_by_id.get(region_id, {})
	if region.is_empty() or not _contains(region.bounds, map_position):
		return false
	for part in region.parts:
		if not _contains(part.bounds, map_position):
			continue
		if _ring_relation(part.exterior, map_position, part.exterior_y_buckets) != 1:
			continue
		var in_hole := false
		for hole_index in part.holes.size():
			var hole: PackedVector2Array = part.holes[hole_index]
			if _ring_relation(hole, map_position, part.hole_y_buckets[hole_index]) != 0:
				in_hole = true
				break
		if not in_hole:
			return true
	return false


func get_single_country_region_id(country_id: String) -> String:
	var region_ids: Array = _regions_by_country.get(country_id, [])
	return str(region_ids[0]) if region_ids.size() == 1 else ""


## A rectangle that crosses a shore or encloses a hole must not be cached.
## Testing the whole rectangle makes all smaller rectangles at its center safe.
func contains_region_rect(region_id: String, rect: Rect2) -> bool:
	var region: Dictionary = _regions_by_id.get(region_id, {})
	if region.is_empty() or not region.bounds.encloses(rect):
		return false
	for part in region.parts:
		if not part.bounds.encloses(rect) or _ring_relation(part.exterior,
				rect.get_center(), part.exterior_y_buckets) != 1:
			continue
		if _ring_intersects_rect(part.exterior, part.exterior_y_buckets, rect):
			continue
		var touches_hole := false
		for index in part.holes.size():
			var hole: PackedVector2Array = part.holes[index]
			var buckets: Dictionary = part.hole_y_buckets[index]
			if _ring_relation(hole, rect.get_center(), buckets) != 0 \
					or _ring_intersects_rect(hole, buckets, rect):
				touches_hole = true
				break
		if not touches_hole:
			return true
	return false


func _ring_intersects_rect(ring: PackedVector2Array, buckets: Dictionary, rect: Rect2) -> bool:
	var top_right := Vector2(rect.end.x, rect.position.y)
	var bottom_left := Vector2(rect.position.x, rect.end.y)
	var first_bucket := floori((rect.position.y - EDGE_EPSILON) / RING_BUCKET_HEIGHT)
	var last_bucket := floori((rect.end.y + EDGE_EPSILON) / RING_BUCKET_HEIGHT)
	for bucket in range(first_bucket, last_bucket + 1):
		for index: int in buckets.get(bucket, PackedInt32Array()):
			var a := ring[index]
			var b := ring[index + 1]
			if maxf(a.x, b.x) < rect.position.x or minf(a.x, b.x) > rect.end.x \
					or maxf(a.y, b.y) < rect.position.y or minf(a.y, b.y) > rect.end.y:
				continue
			if _contains(rect, a) or _contains(rect, b) \
					or Geometry2D.segment_intersects_segment(a, b, rect.position, top_right) != null \
					or Geometry2D.segment_intersects_segment(a, b, top_right, rect.end) != null \
					or Geometry2D.segment_intersects_segment(a, b, rect.end, bottom_left) != null \
					or Geometry2D.segment_intersects_segment(a, b, bottom_left, rect.position) != null:
				return true
	return false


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


## Tests country membership against that country's prepared ADM1 geometry only.
## This avoids repeating a full spatial-grid search for each point of a label box.
func is_position_in_country(country_id: String, map_position: Vector2) -> bool:
	if not _configured or country_id.is_empty() or not map_position.is_finite() \
			or not _contains(_map_bounds, map_position):
		return false
	for region_id in _regions_by_country.get(country_id, []):
		var region: Dictionary = _regions_by_id[region_id]
		if not _contains(region.bounds, map_position):
			continue
		for part in region.parts:
			if not _contains(part.bounds, map_position):
				continue
			var exterior_relation := _ring_relation(part.exterior, map_position,
				part.exterior_y_buckets)
			if exterior_relation == 0:
				continue
			if exterior_relation == 2:
				return true
			var in_hole := false
			for hole_index in part.holes.size():
				var hole: PackedVector2Array = part.holes[hole_index]
				var hole_relation := _ring_relation(hole, map_position,
					part.hole_y_buckets[hole_index])
				if hole_relation == 2:
					return true
				if hole_relation == 1:
					in_hole = true
					break
			if not in_hole:
				return true
	return false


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
			var exterior_result := _ring_relation(part.exterior, map_position,
				part.exterior_y_buckets)
			if exterior_result == 0:
				continue
			if exterior_result == 2:
				region_is_boundary = true
				continue
			var in_hole := false
			for hole_index in part.holes.size():
				var hole: PackedVector2Array = part.holes[hole_index]
				var hole_result := _ring_relation(hole, map_position,
					part.hole_y_buckets[hole_index])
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


static func _packed_ring(source: Array) -> PackedVector2Array:
	var ring := PackedVector2Array()
	for point in source:
		if not point is Array or point.size() != 2 or not (point[0] is int or point[0] is float) or not (point[1] is int or point[1] is float):
			return PackedVector2Array()
		var value := Vector2(float(point[0]), float(point[1]))
		if not value.is_finite():
			return PackedVector2Array()
		ring.append(value)
	return ring


static func _ring_bounds(ring: PackedVector2Array) -> Rect2:
	var minimum := ring[0]
	var maximum := ring[0]
	for point in ring:
		minimum = minimum.min(point)
		maximum = maximum.max(point)
	return Rect2(minimum, maximum - minimum)


func _contains(bounds: Rect2, point: Vector2) -> bool:
	return point.x >= bounds.position.x - EDGE_EPSILON and point.y >= bounds.position.y - EDGE_EPSILON \
		and point.x <= bounds.end.x + EDGE_EPSILON and point.y <= bounds.end.y + EDGE_EPSILON


static func _ring_y_buckets(ring: PackedVector2Array) -> Dictionary:
	var buckets := {}
	for index in ring.size() - 1:
		var first_y: float = ring[index].y
		var second_y: float = ring[index + 1].y
		var first_bucket := floori((minf(first_y, second_y) - EDGE_EPSILON) / RING_BUCKET_HEIGHT)
		var last_bucket := floori((maxf(first_y, second_y) + EDGE_EPSILON) / RING_BUCKET_HEIGHT)
		for bucket_id in range(first_bucket, last_bucket + 1):
			var edges: PackedInt32Array = buckets.get(bucket_id, PackedInt32Array())
			edges.append(index)
			buckets[bucket_id] = edges
	return buckets


## Returns 0 outside, 1 inside, and 2 on the ring boundary.
func _ring_relation(ring: PackedVector2Array, point: Vector2,
		y_buckets: Dictionary = {}) -> int:
	var inside := false
	var candidate_edges: PackedInt32Array
	if y_buckets.is_empty():
		candidate_edges.resize(ring.size() - 1)
		for index in ring.size() - 1:
			candidate_edges[index] = index
	else:
		var bucket_id := floori(point.y / RING_BUCKET_HEIGHT)
		candidate_edges = y_buckets.get(bucket_id, PackedInt32Array())
	for index in candidate_edges:
		var a := ring[index]
		var b := ring[index + 1]
		# Only nearby edges can satisfy the boundary tolerance.
		if point.x >= minf(a.x, b.x) - EDGE_EPSILON * 2.0 \
				and point.x <= maxf(a.x, b.x) + EDGE_EPSILON * 2.0 \
				and point.y >= minf(a.y, b.y) - EDGE_EPSILON * 2.0 \
				and point.y <= maxf(a.y, b.y) + EDGE_EPSILON * 2.0:
			var edge := b - a
			var relative := point - a
			var edge_length := edge.length()
			if edge_length > 0.0 and absf(edge.cross(relative)) <= EDGE_EPSILON * edge_length:
				var projection := relative.dot(edge)
				if projection >= -EDGE_EPSILON * edge_length \
						and projection <= edge.length_squared() + EDGE_EPSILON * edge_length:
					return 2
		if (a.y > point.y) != (b.y > point.y):
			var crossing_x := a.x + (point.y - a.y) * (b.x - a.x) / (b.y - a.y)
			if point.x < crossing_x:
				inside = not inside
	return 1 if inside else 0
