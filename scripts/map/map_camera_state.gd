extends RefCounted
class_name MapCameraState

## Pure camera math. Map points use MapRoot-local projected map units. Screen
## points use MapArea-local logical pixels, before any viewport/canvas transform.

const MIN_ZOOM := 1.0
const MAX_ZOOM := 16.0
const ZOOM_STEP := 1.20
const ZOOM_RESPONSE := 14.0
const FIT_MARGIN := 24.0
const ZOOM_EPSILON := 0.0005

var map_bounds := Rect2()
var viewport_size := Vector2.ZERO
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


func configure(bounds: Rect2, area_size: Vector2, margin: float = FIT_MARGIN) -> bool:
	if not bounds.has_area() or not bounds.position.is_finite() or not bounds.size.is_finite():
		return false
	map_bounds = bounds
	fit_margin = maxf(margin, 0.0)
	pan_margin = fit_margin
	if not _valid_size(area_size):
		viewport_size = Vector2.ZERO
		base_scale = 0.0
		return true
	viewport_size = area_size
	base_scale = _fit_scale()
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


func set_viewport_size(size: Vector2) -> bool:
	# A transient zero-sized layout must not discard the last valid camera.
	if not _valid_size(size) or not map_bounds.has_area():
		return false
	var next_base_scale := _fit_scale_for(size)
	if next_base_scale <= 0.0 and base_scale > 0.0:
		# Preserve the last usable viewport, zoom, center, and active anchor. A later
		# valid resize can then be computed from the state the player actually saw.
		return false
	if viewport_size == Vector2.ZERO:
		viewport_size = size
		base_scale = next_base_scale
		zoom = clampf(zoom, min_zoom, max_zoom)
		target_zoom = zoom
		position = _centered_position(get_effective_scale())
		_clamp_position()
		_has_zoom_anchor = false
		return base_scale > 0.0
	if base_scale <= 0.0:
		viewport_size = size
		base_scale = next_base_scale
		zoom = min_zoom
		target_zoom = min_zoom
		position = _centered_position(get_effective_scale())
		_has_zoom_anchor = false
		return base_scale > 0.0
	if size.is_equal_approx(viewport_size):
		return false
	var center_map := screen_to_map(viewport_size * 0.5)
	viewport_size = size
	base_scale = next_base_scale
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
func keep_point_in_safe_view(map_point: Vector2, margin: float = 40.0) -> bool:
	if not _ready_for_view() or not map_point.is_finite():
		return false
	var inset := _safe_view_margin(margin)
	var screen_point := map_to_screen(map_point)
	var safe_min := Vector2.ONE * inset
	var safe_max := viewport_size - Vector2.ONE * inset
	var delta := Vector2.ZERO
	if screen_point.x < safe_min.x:
		delta.x = safe_min.x - screen_point.x
	elif screen_point.x > safe_max.x:
		delta.x = safe_max.x - screen_point.x
	if screen_point.y < safe_min.y:
		delta.y = safe_min.y - screen_point.y
	elif screen_point.y > safe_max.y:
		delta.y = safe_max.y - screen_point.y
	if delta.is_zero_approx():
		return false
	var previous_position := position
	pan_by(delta)
	return not position.is_equal_approx(previous_position)


## Fallback for programmatic selections without a click point. Keeps a positive
## margin of the selected map-space rectangle in view where camera limits allow.
func keep_rect_intersecting_view(bounds: Rect2, margin: float = 40.0) -> bool:
	if not _ready_for_view() or not bounds.has_area() or not bounds.position.is_finite() or not bounds.size.is_finite():
		return false
	var inset := _safe_view_margin(margin)
	var safe_min := Vector2.ONE * inset
	var safe_max := viewport_size - Vector2.ONE * inset
	var scale := get_effective_scale()
	var screen_min := bounds.position * scale + position
	var screen_max := bounds.end * scale + position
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
	return base_scale > 0.0 and _valid_size(viewport_size) and map_bounds.has_area()


func _valid_size(size: Vector2) -> bool:
	return size.is_finite() and size.x > 0.0 and size.y > 0.0


func _fit_scale() -> float:
	return _fit_scale_for(viewport_size)


func _fit_scale_for(size: Vector2) -> float:
	var space := size - Vector2.ONE * fit_margin * 2.0
	if space.x <= 0.0 or space.y <= 0.0:
		return 0.0
	return minf(space.x / map_bounds.size.x, space.y / map_bounds.size.y)


func _centered_position(scale: float) -> Vector2:
	return viewport_size * 0.5 - map_bounds.get_center() * scale


func _apply_zoom_anchor() -> void:
	if not _has_zoom_anchor:
		return
	position = _zoom_anchor_screen - _zoom_anchor_map * get_effective_scale()
	_clamp_position()


func _clamp_position() -> void:
	var scale := get_effective_scale()
	if scale <= 0.0:
		return
	position.x = _clamp_axis(position.x, map_bounds.position.x * scale,
		map_bounds.end.x * scale, viewport_size.x)
	position.y = _clamp_axis(position.y, map_bounds.position.y * scale,
		map_bounds.end.y * scale, viewport_size.y)


func _clamp_axis(offset: float, map_start: float, map_end: float, viewport: float) -> float:
	var rendered_size := map_end - map_start
	if rendered_size <= viewport:
		return (viewport - map_start - map_end) * 0.5
	var low := viewport - map_end - pan_margin
	var high := -map_start + pan_margin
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
