extends RefCounted

const VIEW_MARGIN := 8.0
const COLLISION_GAP := 3.0
const CITY_MARKER_SIZE := 15.0
const CITY_GAP := 6.0


## Items contain id, kind, anchor, size and priority in MapArea-local logical pixels.
## The function is deterministic: equal priorities are ordered by stable ID.
static func solve(items: Array[Dictionary], area_size: Vector2,
		excluded_rects: Array[Rect2]) -> Array[Dictionary]:
	var sorted := items.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.priority) != int(b.priority):
			return int(a.priority) > int(b.priority)
		var prefer_center: bool = a.kind in ["country", "region"] \
			or (a.kind == "city" and bool(a.get("close_detail_city", false)))
		if a.kind == b.kind and prefer_center:
			var center := area_size * 0.5
			var a_anchor: Vector2 = a.anchor
			var b_anchor: Vector2 = b.anchor
			var a_distance: float = a_anchor.distance_squared_to(center)
			var b_distance: float = b_anchor.distance_squared_to(center)
			if not is_equal_approx(a_distance, b_distance):
				return a_distance < b_distance
		return str(a.id) < str(b.id))
	var occupied: Array[Rect2] = []
	var marker_visibility := {}
	var result: Array[Dictionary] = []
	for item in sorted:
		if item.kind == "city":
			var marker_anchor: Vector2 = item.anchor
			var marker := Rect2(marker_anchor - Vector2.ONE * (CITY_MARKER_SIZE * 0.5),
				Vector2.ONE * CITY_MARKER_SIZE)
			var marker_visible := _within(marker, area_size) and not _excluded(marker, excluded_rects)
			if marker_visible:
				for prior in occupied:
					if marker.intersects(prior):
						marker_visible = false
						break
			marker_visibility[str(item.id)] = marker_visible
			if marker_visible:
				occupied.append(marker)
		var id := str(item.id)
		if item.kind == "city" and not marker_visibility.get(id, false):
			result.append({"id": id, "kind": str(item.kind), "rect": Rect2(),
				"visible": false, "marker_visible": false})
			continue
		var text_size: Vector2 = item.size
		var accepted := Rect2()
		var accepted_font_size := 0
		var accepted_map_center := Vector2.ZERO
		var accepted_minimum_effective_scale := 0.0
		var size_options: Array[Dictionary] = []
		if item.kind in ["country", "region"]:
			var supplied_options: Variant = item.get("font_size_variants", [])
			if supplied_options is Array:
				size_options.assign(supplied_options)
		if size_options.is_empty():
			size_options.append({"font_size": int(item.get("font_size", 0)), "size": text_size})
		for size_option in size_options:
			text_size = size_option.get("size", item.size)
			var seen_positions := {}
			var candidate_positions: Array = []
			var uses_precomputed_country_positions: bool = item.kind == "country" \
				and bool(item.get("country_positions_precomputed", false))
			if uses_precomputed_country_positions:
				candidate_positions = size_option.get("country_candidates", [])
			else:
				candidate_positions = _candidate_positions(item, text_size)
			for candidate in candidate_positions:
				var position: Vector2 = candidate.position if candidate is Dictionary else candidate
				if seen_positions.has(position):
					continue
				seen_positions[position] = true
				var rect := Rect2(position, text_size)
				if not _within(rect, area_size) or _excluded(rect, excluded_rects):
					continue
				var region_contains_rect: Callable = item.get("region_contains_rect", Callable())
				if item.kind == "region" and region_contains_rect.is_valid() \
						and not region_contains_rect.call(rect):
					continue
				var country_contains_rect: Callable = item.get("country_contains_rect", Callable())
				if not uses_precomputed_country_positions and item.kind == "country" \
						and country_contains_rect.is_valid() \
						and not country_contains_rect.call(rect):
					continue
				var collision := false
				for prior in occupied:
					if rect.grow(COLLISION_GAP * 0.5).intersects(prior.grow(COLLISION_GAP * 0.5)):
						collision = true
						break
				if not collision:
					accepted = rect
					accepted_font_size = int(size_option.get("font_size", 0))
					if candidate is Dictionary:
						accepted_map_center = candidate.get("map_center", Vector2.ZERO)
						accepted_minimum_effective_scale = float(
							candidate.get("minimum_effective_scale", 0.0))
					occupied.append(rect)
					break
			if accepted.has_area():
				break
		var result_item := {"id": id, "kind": str(item.kind),
			"rect": accepted, "visible": accepted.has_area(),
			"marker_visible": marker_visibility.get(id, false)}
		if accepted_font_size > 0:
			result_item["font_size"] = accepted_font_size
		if accepted_map_center.is_finite() and accepted_minimum_effective_scale > 0.0:
			result_item["map_center"] = accepted_map_center
			result_item["minimum_effective_scale"] = accepted_minimum_effective_scale
		result.append(result_item)
	return result


static func _candidate_positions(item: Dictionary,
		size_override: Vector2 = Vector2.ZERO) -> Array[Vector2]:
	var anchor: Vector2 = item.anchor
	var size: Vector2 = item.size if size_override == Vector2.ZERO else size_override
	if item.get("fixed_position", false):
		return [anchor - size * 0.5]
	if item.kind == "country":
		var country_half := size * 0.5
		var country_gap := 5.0
		if item.get("country_contains_rect") is Callable:
			var nearby: Array[Vector2] = [
				anchor - country_half,
				anchor + Vector2(-country_half.x, -country_half.y - country_gap - size.y),
				anchor + Vector2(country_half.x + country_gap, -country_half.y),
				anchor + Vector2(-country_half.x, country_half.y + country_gap),
				anchor + Vector2(-country_half.x - country_gap - size.x, -country_half.y),
				anchor + Vector2(country_half.x + country_gap, -country_half.y - country_gap - size.y),
				anchor + Vector2(-country_half.x - country_gap - size.x, -country_half.y - country_gap - size.y),
				anchor + Vector2(country_half.x + country_gap, country_half.y + country_gap),
				anchor + Vector2(-country_half.x - country_gap - size.x, country_half.y + country_gap),
			]
			nearby.append_array(_country_grid_positions(anchor, size,
				item.get("country_search_bounds", Rect2()), item.get("area_size", Vector2.ZERO)))
			return nearby
		var country_outer_x := country_half.x + size.x + country_gap
		var country_outer_y := country_half.y + size.y + country_gap
		return [
			anchor - country_half,
			anchor + Vector2(-country_half.x, -country_half.y - country_gap - size.y),
			anchor + Vector2(country_half.x + country_gap, -country_half.y),
			anchor + Vector2(-country_half.x, country_half.y + country_gap),
			anchor + Vector2(-country_half.x - country_gap - size.x, -country_half.y),
			anchor + Vector2(country_half.x + country_gap, -country_half.y - country_gap - size.y),
			anchor + Vector2(-country_half.x - country_gap - size.x, -country_half.y - country_gap - size.y),
			anchor + Vector2(country_half.x + country_gap, country_half.y + country_gap),
			anchor + Vector2(-country_half.x - country_gap - size.x, country_half.y + country_gap),
			anchor + Vector2(-country_half.x, -country_outer_y - size.y),
			anchor + Vector2(country_outer_x, -country_half.y),
			anchor + Vector2(-country_half.x, country_outer_y),
			anchor + Vector2(-country_outer_x - size.x, -country_half.y),
			anchor + Vector2(country_outer_x, -country_outer_y - size.y),
			anchor + Vector2(-country_outer_x - size.x, -country_outer_y - size.y),
			anchor + Vector2(country_outer_x, country_outer_y),
			anchor + Vector2(-country_outer_x - size.x, country_outer_y),
		]
	if item.kind == "region":
		var region_half := size * 0.5
		var region_gap := 6.0
		return [
			anchor - region_half,
			anchor + Vector2(-region_half.x, -region_half.y - region_gap - size.y),
			anchor + Vector2(region_half.x + region_gap, -region_half.y),
			anchor + Vector2(-region_half.x, region_half.y + region_gap),
			anchor + Vector2(-region_half.x - region_gap - size.x, -region_half.y),
		]
	var city_gap := CITY_MARKER_SIZE * 0.5 + CITY_GAP
	var city_half := size * 0.5
	if item.kind == "investment":
		return [
			anchor + Vector2(-city_half.x, city_gap),
			anchor - Vector2(city_half.x, city_gap + size.y),
			anchor + Vector2(city_gap, -city_half.y),
			anchor - Vector2(city_gap + size.x, city_half.y),
		]
	var candidates: Array[Vector2] = [
		anchor + Vector2(city_gap, -city_half.y),
		anchor - Vector2(city_gap + size.x, city_half.y),
		anchor + Vector2(-city_half.x, -city_gap - size.y),
		anchor + Vector2(-city_half.x, city_gap),
		anchor + Vector2(city_gap, -city_gap - size.y),
		anchor + Vector2(-city_gap - size.x, -city_gap - size.y),
		anchor + Vector2(city_gap, city_gap),
		anchor + Vector2(-city_gap - size.x, city_gap),
	]
	if not item.get("close_detail_city", false):
		return candidates
	var city_outer_x := city_half.x + size.x + city_gap
	var city_outer_y := city_half.y + size.y + city_gap
	candidates.append_array([
		anchor + Vector2(city_outer_x, -city_half.y),
		anchor - Vector2(city_outer_x + size.x, city_half.y),
		anchor + Vector2(-city_half.x, -city_outer_y - size.y),
		anchor + Vector2(-city_half.x, city_outer_y),
		anchor + Vector2(city_outer_x, -city_outer_y - size.y),
		anchor + Vector2(-city_outer_x - size.x, -city_outer_y - size.y),
		anchor + Vector2(city_outer_x, city_outer_y),
		anchor + Vector2(-city_outer_x - size.x, city_outer_y),
	])
	return candidates


static func _country_grid_positions(anchor: Vector2, size: Vector2, bounds: Rect2,
		area_size: Vector2) -> Array[Vector2]:
	var positions: Array[Vector2] = []
	if not bounds.has_area() or area_size == Vector2.ZERO:
		return positions
	var half_size := size * 0.5
	var minimum_center := bounds.position + half_size
	var maximum_center := bounds.end - half_size
	minimum_center = minimum_center.max(Vector2(VIEW_MARGIN, VIEW_MARGIN) + half_size)
	maximum_center = maximum_center.min(area_size - Vector2(VIEW_MARGIN, VIEW_MARGIN) - half_size)
	if maximum_center.x < minimum_center.x or maximum_center.y < minimum_center.y:
		return positions
	var horizontal_step := maxf(size.x * 0.7, 18.0)
	var vertical_step := maxf(size.y * 0.8, 16.0)
	var columns := clampi(ceili((maximum_center.x - minimum_center.x) / horizontal_step) + 1, 1, 9)
	var rows := clampi(ceili((maximum_center.y - minimum_center.y) / vertical_step) + 1, 1, 9)
	for row in rows:
		var vertical_t := 0.5 if rows == 1 else float(row) / float(rows - 1)
		for column in columns:
			var horizontal_t := 0.5 if columns == 1 else float(column) / float(columns - 1)
			positions.append(Vector2(lerpf(minimum_center.x, maximum_center.x, horizontal_t),
				lerpf(minimum_center.y, maximum_center.y, vertical_t)) - half_size)
	positions.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		var a_distance := (a + half_size).distance_squared_to(anchor)
		var b_distance := (b + half_size).distance_squared_to(anchor)
		if not is_equal_approx(a_distance, b_distance):
			return a_distance < b_distance
		return a.y < b.y if not is_equal_approx(a.y, b.y) else a.x < b.x)
	return positions


static func _within(rect: Rect2, area_size: Vector2) -> bool:
	return rect.position.x >= VIEW_MARGIN and rect.position.y >= VIEW_MARGIN \
		and rect.end.x <= area_size.x - VIEW_MARGIN and rect.end.y <= area_size.y - VIEW_MARGIN


static func _excluded(rect: Rect2, exclusions: Array[Rect2]) -> bool:
	for exclusion in exclusions:
		if rect.intersects(exclusion):
			return true
	return false
