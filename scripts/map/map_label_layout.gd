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
		return str(a.id) < str(b.id))
	var occupied: Array[Rect2] = []
	var marker_visibility := {}
	for item in sorted:
		if item.kind == "city":
			var anchor: Vector2 = item.anchor
			var marker := Rect2(anchor - Vector2.ONE * (CITY_MARKER_SIZE * 0.5),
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
	var result: Array[Dictionary] = []
	for item in sorted:
		var id := str(item.id)
		if item.kind == "city" and not marker_visibility.get(id, false):
			result.append({"id": id, "kind": str(item.kind), "rect": Rect2(),
				"visible": false, "marker_visible": false})
			continue
		var anchor: Vector2 = item.anchor
		var text_size: Vector2 = item.size
		var candidates := _candidate_positions(item)
		var accepted := Rect2()
		for position in candidates:
			var rect := Rect2(position, text_size)
			if not _within(rect, area_size) or _excluded(rect, excluded_rects):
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
	if item.kind == "country":
		return [anchor - size * 0.5]
	if item.kind == "region":
		return [anchor - size * 0.5]
	var gap := CITY_MARKER_SIZE * 0.5 + CITY_GAP
	var half := size * 0.5
	if item.kind == "investment":
		return [
			anchor + Vector2(-half.x, gap),
			anchor - Vector2(half.x, gap + size.y),
			anchor + Vector2(gap, -half.y),
			anchor - Vector2(gap + size.x, half.y),
		]
	return [
		anchor + Vector2(gap, -half.y),
		anchor - Vector2(gap + size.x, half.y),
		anchor + Vector2(-half.x, -gap - size.y),
		anchor + Vector2(-half.x, gap),
		anchor + Vector2(gap, -gap - size.y),
		anchor + Vector2(-gap - size.x, -gap - size.y),
		anchor + Vector2(gap, gap),
		anchor + Vector2(-gap - size.x, gap),
	]


static func _within(rect: Rect2, area_size: Vector2) -> bool:
	return rect.position.x >= VIEW_MARGIN and rect.position.y >= VIEW_MARGIN \
		and rect.end.x <= area_size.x - VIEW_MARGIN and rect.end.y <= area_size.y - VIEW_MARGIN


static func _excluded(rect: Rect2, exclusions: Array[Rect2]) -> bool:
	for exclusion in exclusions:
		if rect.intersects(exclusion):
			return true
	return false
