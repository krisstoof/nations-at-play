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
		var candidates := _candidate_positions(item)
		var accepted := Rect2()
		for position in candidates:
			var rect := Rect2(position, text_size)
			if not _within(rect, area_size) or _excluded(rect, excluded_rects):
				continue
			var country_contains_rect: Callable = item.get("country_contains_rect", Callable())
			if item.kind == "country" and country_contains_rect.is_valid() \
					and not country_contains_rect.call(rect):
				continue
			var collision := false
			for prior in occupied:
				if rect.grow(COLLISION_GAP * 0.5).intersects(prior.grow(COLLISION_GAP * 0.5)):
					collision = true
					break
			if not collision:
				accepted = rect
				occupied.append(rect)
				break
		result.append({"id": id, "kind": str(item.kind),
			"rect": accepted, "visible": accepted.has_area(),
			"marker_visible": marker_visibility.get(id, false)})
	return result


static func _candidate_positions(item: Dictionary) -> Array[Vector2]:
	var anchor: Vector2 = item.anchor
	var size: Vector2 = item.size
	if item.get("fixed_position", false):
		return [anchor - size * 0.5]
	if item.kind == "country":
		var country_half := size * 0.5
		var country_gap := 5.0
		if item.get("country_contains_rect") is Callable:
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
			]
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


static func _within(rect: Rect2, area_size: Vector2) -> bool:
	return rect.position.x >= VIEW_MARGIN and rect.position.y >= VIEW_MARGIN \
		and rect.end.x <= area_size.x - VIEW_MARGIN and rect.end.y <= area_size.y - VIEW_MARGIN


static func _excluded(rect: Rect2, exclusions: Array[Rect2]) -> bool:
	for exclusion in exclusions:
		if rect.intersects(exclusion):
			return true
	return false
