extends RefCounted
class_name MapCameraState

## Pure camera math. Map points use MapRoot-local projected map units. Screen
## points use MapArea-local logical pixels, before any viewport/canvas transform.

const MIN_ZOOM := 1.0
const ABSOLUTE_MIN_ZOOM := 0.1
const MAX_ZOOM := 24.0
const ZOOM_STEP := 1.30
const ZOOM_RESPONSE := 12.0
const FIT_MARGIN := 24.0
const ZOOM_EPSILON := 0.0005

var map_bounds := Rect2()
var camera_bounds := Rect2()
var viewport_size := Vector2.ZERO
var fit_rect := Rect2()
var base_scale := 0.0
var zoom := 1.0
var target_zoom := 1.0
var position := Vector2.ZERO
var fit_margin := FIT_MARGIN
var min_zoom := MIN_ZOOM
var max_zoom := MAX_ZOOM
var zoom_response := ZOOM_RESPONSE
var pan_margin := FIT_MARGIN

var _zoom_anchor_map := Vector2.ZERO
var _zoom_anchor_screen := Vector2.ZERO
var _has_zoom_anchor := false


func configure(bounds: Rect2, area_size: Vector2, margin: float = FIT_MARGIN,
		visible_bounds: Rect2 = Rect2()) -> bool:
	if not bounds.has_area() or not bounds.position.is_finite() or not bounds.size.is_finite():
		return false
	map_bounds = bounds
	camera_bounds = visible_bounds if visible_bounds.has_area() \
		and visible_bounds.position.is_finite() and visible_bounds.size.is_finite() else bounds
	fit_margin = maxf(margin, 0.0)
	pan_margin = fit_margin
	if not _valid_size(area_size):
		viewport_size = Vector2.ZERO
		base_scale = 0.0
		return true
	viewport_size = area_size
	fit_rect = Rect2(Vector2.ZERO, area_size)
	base_scale = _fit_scale()
	_update_min_zoom()
	if base_scale <= 0.0:
		return true
	reset_view()
	return true


func reset_view() -> void:
	if not _ready_for_view():
		return
	zoom = min_zoom
	target_zoom = min_zoom
	position = _centered_position(get_effective_scale())
	_has_zoom_anchor = false
	_clamp_position()


## Set the MapArea-local rectangle used to fit and constrain the map. This lets
## fixed UI panels reserve space without changing the map's input viewport.
## preserve_view keeps the current map center and effective scale through the
## fit-area change, which is useful when opening details from a comparison row.
func set_fit_rect(rect: Rect2, preserve_view := false) -> bool:
	if not rect.position.is_finite() or not rect.size.is_finite() or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return false
	if fit_rect.is_equal_approx(rect):
		return false
	var center_map := screen_to_map(viewport_size * 0.5) if _ready_for_view() else map_bounds.get_center()
	var previous_scale := get_effective_scale()
	var previous_target_scale := base_scale * target_zoom
	fit_rect = rect
	var next_base_scale := _fit_scale_for(viewport_size, rect)
	if next_base_scale <= 0.0:
		return false
	base_scale = next_base_scale
	_update_min_zoom()
	if preserve_view:
		# A narrower fit area can otherwise force the preserved scale past max_zoom
		# and make selection of a region zoom the map out. Keep both animation scales
		# within the configured range by limiting how far the fit scale may change.
		var largest_preserved_scale: float = maxf(previous_scale, previous_target_scale)
		var smallest_preserved_scale: float = minf(previous_scale, previous_target_scale)
		base_scale = clampf(base_scale, largest_preserved_scale / max_zoom,
			smallest_preserved_scale / min_zoom)
		_update_min_zoom()
		zoom = clampf(previous_scale / base_scale, min_zoom, max_zoom)
		target_zoom = clampf(previous_target_scale / base_scale, min_zoom, max_zoom)
		position = viewport_size * 0.5 - center_map * get_effective_scale()
	else:
		zoom = clampf(zoom, min_zoom, max_zoom)
		target_zoom = zoom
		position = viewport_size * 0.5 - center_map * get_effective_scale()
		_clamp_position()
	_has_zoom_anchor = false
	return true


func set_viewport_size(size: Vector2) -> bool:
	# A transient zero-sized layout must not discard the last valid camera.
	if not _valid_size(size) or not map_bounds.has_area():
		return false
	var inset_left := fit_rect.position.x
	var inset_top := fit_rect.position.y
	var inset_right := viewport_size.x - fit_rect.end.x
	var inset_bottom := viewport_size.y - fit_rect.end.y
	var next_fit_rect := Rect2(Vector2(inset_left, inset_top),
		size - Vector2(inset_left + inset_right, inset_top + inset_bottom))
	if next_fit_rect.size.x <= 0.0 or next_fit_rect.size.y <= 0.0:
		return false
	var next_base_scale := _fit_scale_for(size, next_fit_rect)
	if next_base_scale <= 0.0 and base_scale > 0.0:
		# Preserve the last usable viewport, zoom, center, and active anchor. A later
		# valid resize can then be computed from the state the player actually saw.
		return false
	if viewport_size == Vector2.ZERO:
		viewport_size = size
		fit_rect = next_fit_rect
		base_scale = next_base_scale
		_update_min_zoom()
		zoom = clampf(zoom, min_zoom, max_zoom)
		target_zoom = zoom
		position = _centered_position(get_effective_scale())
		_clamp_position()
		_has_zoom_anchor = false
		return base_scale > 0.0
	if base_scale <= 0.0:
		viewport_size = size
		fit_rect = next_fit_rect
		base_scale = next_base_scale
		_update_min_zoom()
		zoom = min_zoom
		target_zoom = min_zoom
		position = _centered_position(get_effective_scale())
		_has_zoom_anchor = false
		return base_scale > 0.0
	if size.is_equal_approx(viewport_size):
		return false
	var center_map := screen_to_map(viewport_size * 0.5)
	viewport_size = size
	fit_rect = next_fit_rect
	base_scale = next_base_scale
	_update_min_zoom()
	zoom = clampf(zoom, min_zoom, max_zoom)
	target_zoom = zoom
	position = viewport_size * 0.5 - center_map * get_effective_scale()
	_has_zoom_anchor = false
	_clamp_position()
	return true


func zoom_at(cursor_position: Vector2, factor: float) -> void:
	if not _ready_for_view() or not is_finite(factor) or factor <= 0.0:
		return
	# Anchor against the current visible transform, including in-flight zoom.
	_zoom_anchor_map = screen_to_map(cursor_position)
	_zoom_anchor_screen = cursor_position
	_has_zoom_anchor = true
	target_zoom = clampf(target_zoom * factor, min_zoom, max_zoom)
	if is_equal_approx(target_zoom, zoom):
		zoom = target_zoom
		_apply_zoom_anchor()
		_has_zoom_anchor = false


func zoom_by_steps(cursor_position: Vector2, steps: float) -> void:
	zoom_at(cursor_position, pow(ZOOM_STEP, steps))


func update(delta: float) -> bool:
	if not _has_zoom_anchor or not is_finite(delta) or delta <= 0.0:
		return false
	var weight := 1.0 - exp(-maxf(zoom_response, 0.0) * delta)
	var next_zoom := lerpf(zoom, target_zoom, weight)
	if absf(target_zoom - next_zoom) <= ZOOM_EPSILON:
		next_zoom = target_zoom
	zoom = next_zoom
	_apply_zoom_anchor()
	if zoom == target_zoom:
		_has_zoom_anchor = false
	return true


func stop_zoom_animation() -> void:
	target_zoom = zoom
	_has_zoom_anchor = false


func pan_by(delta: Vector2) -> void:
	if not _ready_for_view() or not delta.is_finite():
		return
	var previous_position := position
	position += delta
	_clamp_position()
	# Pan and zoom may be in flight together. Carry the screen-space zoom anchor
	# with the actual clamped translation, not the requested drag delta.
	if _has_zoom_anchor:
		_zoom_anchor_screen += position - previous_position


## Moves the camera the shortest distance needed to put a map point within a
## safe screen-space inset. Pan constraints still take precedence.
func keep_point_in_safe_view(map_point: Vector2, margin: float = 40.0,
		excluded_rects: Array[Rect2] = []) -> bool:
	if not _ready_for_view() or not map_point.is_finite():
		return false
	var inset := _safe_view_margin(margin)
	var safe_rect := Rect2(Vector2.ONE * inset, viewport_size - Vector2.ONE * inset * 2.0)
	var blocked_rects: Array[Rect2] = []
	for rect in excluded_rects:
		if rect.has_area() and rect.position.is_finite() and rect.size.is_finite():
			blocked_rects.append(rect.grow(inset))
	var screen_point := map_to_screen(map_point)
	if _point_is_safe(screen_point, safe_rect, blocked_rects):
		return false
	var safe_point: Variant = _closest_safe_point(screen_point, safe_rect, blocked_rects)
	if safe_point == null:
		return false
	var delta: Vector2 = safe_point - screen_point
	if delta.is_zero_approx():
		return false
	var previous_position := position
	pan_by(delta)
	return not position.is_equal_approx(previous_position)


func _point_is_safe(point: Vector2, safe_rect: Rect2, blocked_rects: Array[Rect2]) -> bool:
	if point.x < safe_rect.position.x or point.y < safe_rect.position.y \
			or point.x > safe_rect.end.x or point.y > safe_rect.end.y:
		return false
	for rect in blocked_rects:
		if rect.has_point(point):
			return false
	return true


func _closest_safe_point(point: Vector2, safe_rect: Rect2, blocked_rects: Array[Rect2]) -> Variant:
	if safe_rect.size.x <= 0.0 or safe_rect.size.y <= 0.0:
		return null
	var queue: Array[Vector2] = [point.clamp(safe_rect.position, safe_rect.end)]
	var visited := {}
	var best: Variant = null
	var best_distance := INF
	var cursor := 0
	while cursor < queue.size() and cursor < 512:
		var candidate := queue[cursor]
		cursor += 1
		var key := "%.3f,%.3f" % [candidate.x, candidate.y]
		if visited.has(key):
			continue
		visited[key] = true
		if candidate.x < safe_rect.position.x or candidate.y < safe_rect.position.y \
				or candidate.x > safe_rect.end.x or candidate.y > safe_rect.end.y:
			continue
		var blocking: Rect2
		var is_blocked := false
		for rect in blocked_rects:
			if rect.has_point(candidate):
				blocking = rect
				is_blocked = true
				break
		if not is_blocked:
			var distance := candidate.distance_squared_to(point)
			if distance < best_distance:
				best = candidate
				best_distance = distance
			continue
		const EDGE_EPSILON := 0.01
		for alternative in [
			Vector2(blocking.position.x - EDGE_EPSILON, candidate.y),
			Vector2(blocking.end.x + EDGE_EPSILON, candidate.y),
			Vector2(candidate.x, blocking.position.y - EDGE_EPSILON),
			Vector2(candidate.x, blocking.end.y + EDGE_EPSILON),
		]:
			queue.append(alternative.clamp(safe_rect.position, safe_rect.end))
	return best


## Fallback for programmatic selections without a click point. Keeps a positive
## margin of the selected map-space rectangle in view where camera limits allow.
func keep_rect_intersecting_view(bounds: Rect2, margin: float = 40.0,
		excluded_rects: Array[Rect2] = []) -> bool:
	if not _ready_for_view() or not bounds.has_area() or not bounds.position.is_finite() or not bounds.size.is_finite():
		return false
	var inset := _safe_view_margin(margin)
	var safe_min := Vector2.ONE * inset
	var safe_max := viewport_size - Vector2.ONE * inset
	var scale := get_effective_scale()
	var screen_min := bounds.position * scale + position
	var screen_max := bounds.end * scale + position
	var center_screen := (screen_min + screen_max) * 0.5
	var blocked_rects: Array[Rect2] = []
	for rect in excluded_rects:
		if rect.has_area() and rect.position.is_finite() and rect.size.is_finite():
			blocked_rects.append(rect.grow(inset))
	if not _point_is_safe(center_screen, Rect2(safe_min, safe_max - safe_min), blocked_rects):
		var safe_center: Variant = _closest_safe_point(center_screen, Rect2(safe_min, safe_max - safe_min), blocked_rects)
		if safe_center != null:
			var previous_position := position
			pan_by(safe_center - center_screen)
			return not position.is_equal_approx(previous_position)
	var delta := Vector2.ZERO
	delta.x = _rect_axis_reveal_delta(screen_min.x, screen_max.x, safe_min.x, safe_max.x, inset)
	delta.y = _rect_axis_reveal_delta(screen_min.y, screen_max.y, safe_min.y, safe_max.y, inset)
	if delta.is_zero_approx():
		return false
	var previous_position := position
	pan_by(delta)
	return not position.is_equal_approx(previous_position)


func screen_to_map(point: Vector2) -> Vector2:
	var scale := get_effective_scale()
	if scale <= 0.0:
		return Vector2.ZERO
	return (point - position) / scale


func map_to_screen(point: Vector2) -> Vector2:
	return position + point * get_effective_scale()


func get_effective_scale() -> float:
	return base_scale * zoom


func get_visible_map_rect() -> Rect2:
	if get_effective_scale() <= 0.0:
		return Rect2()
	var first := screen_to_map(Vector2.ZERO)
	var last := screen_to_map(viewport_size)
	return Rect2(first, last - first)


func is_animating() -> bool:
	return _has_zoom_anchor


func _ready_for_view() -> bool:
	return base_scale > 0.0 and _valid_size(viewport_size) and map_bounds.has_area() and camera_bounds.has_area()


func _valid_size(size: Vector2) -> bool:
	return size.is_finite() and size.x > 0.0 and size.y > 0.0


func _fit_scale() -> float:
	return _fit_scale_for(viewport_size)


func _fit_scale_for(size: Vector2, rect: Rect2 = Rect2()) -> float:
	return _fit_scale_for_bounds(map_bounds, size, rect)


func _fit_scale_for_bounds(bounds: Rect2, size: Vector2, rect: Rect2 = Rect2()) -> float:
	var fit_size := rect.size if rect.has_area() else (fit_rect.size if fit_rect.has_area() else size)
	var space := fit_size - Vector2.ONE * fit_margin * 2.0
	if space.x <= 0.0 or space.y <= 0.0 or not bounds.has_area():
		return 0.0
	return minf(space.x / bounds.size.x, space.y / bounds.size.y)


func _update_min_zoom() -> void:
	if base_scale <= 0.0 or not camera_bounds.has_area():
		min_zoom = MIN_ZOOM
		return
	var visible_fit_scale := _fit_scale_for_bounds(camera_bounds, viewport_size, fit_rect)
	if visible_fit_scale <= 0.0:
		min_zoom = MIN_ZOOM
		return
	min_zoom = clampf(visible_fit_scale / base_scale, ABSOLUTE_MIN_ZOOM, MIN_ZOOM)


func _centered_position(scale: float) -> Vector2:
	var center := fit_rect.get_center() if fit_rect.has_area() else viewport_size * 0.5
	return center - camera_bounds.get_center() * scale


func _apply_zoom_anchor() -> void:
	if not _has_zoom_anchor:
		return
	position = _zoom_anchor_screen - _zoom_anchor_map * get_effective_scale()
	_clamp_position()


func _clamp_position() -> void:
	var scale := get_effective_scale()
	if scale <= 0.0:
		return
	position.x = _clamp_axis(position.x, camera_bounds.position.x * scale,
		camera_bounds.end.x * scale, fit_rect.position.x, fit_rect.end.x)
	position.y = _clamp_axis(position.y, camera_bounds.position.y * scale,
		camera_bounds.end.y * scale, fit_rect.position.y, fit_rect.end.y)


func _clamp_axis(offset: float, map_start: float, map_end: float,
		fit_start: float, fit_end: float) -> float:
	var rendered_size := map_end - map_start
	var fit_size := fit_end - fit_start
	if rendered_size <= fit_size:
		return clampf(offset, fit_start - map_start, fit_end - map_end)
	var margin := minf(pan_margin, minf(rendered_size, fit_size) * 0.5)
	var low := fit_end - margin - map_end
	var high := fit_start + margin - map_start
	return clampf(offset, low, high)


func _safe_view_margin(requested: float) -> float:
	if not is_finite(requested) or requested <= 0.0:
		return 0.0
	return minf(requested, maxf(minf(viewport_size.x, viewport_size.y) * 0.5 - 0.5, 0.0))


func _rect_axis_reveal_delta(rect_min: float, rect_max: float, safe_min: float, safe_max: float, inset: float) -> float:
	var rect_size := rect_max - rect_min
	var required_overlap := minf(maxf(inset, 1.0), rect_size)
	if rect_max < safe_min + required_overlap:
		return safe_min + required_overlap - rect_max
	if rect_min > safe_max - required_overlap:
		return safe_max - required_overlap - rect_min
	return 0.0
