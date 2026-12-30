extends Control
class_name MapCameraController

## The Control is MapArea. Camera math stays in MapCameraState; this node only
## translates local UI input and applies the resulting transform to MapRoot.
signal view_changed(effective_scale: float)
signal view_restored(effective_scale: float)
signal zoom_target_changed(effective_scale: float)
signal click_requested(local_position: Vector2)
signal clear_selection_requested
signal user_interaction_started
signal transform_changed(effective_scale: float)

const CameraState = preload("res://scripts/map/map_camera_state.gd")
const CLICK_DRAG_THRESHOLD := 5.0

var camera_state: CameraState = CameraState.new()
var _meters_per_map_unit := 1.0
var _map_root: Node2D
var _dragging := false
var _last_pointer := Vector2.ZERO
var _configured := false
var _pending_click := false
var _click_start := Vector2.ZERO
var _input_locked := false


func _ready() -> void:
	if not InputMap.has_action("map_home"):
		InputMap.add_action("map_home")
	if InputMap.action_get_events("map_home").is_empty():
		var home_key := InputEventKey.new()
		home_key.physical_keycode = KEY_HOME
		InputMap.action_add_event("map_home", home_key)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(false)
	mouse_exited.connect(_on_mouse_exited)
	resized.connect(_on_resized)


func configure(map_root: Node2D, bounds: Rect2, visible_bounds: Rect2 = Rect2(),
		meters_per_map_unit: float = 1.0) -> bool:
	if not is_finite(meters_per_map_unit) or meters_per_map_unit <= 0.0:
		return false
	_map_root = map_root
	_meters_per_map_unit = meters_per_map_unit
	_configured = camera_state.configure(bounds, size, CameraState.FIT_MARGIN, visible_bounds)
	set_process(camera_state.is_animating())
	if _configured:
		_apply_transform()
		view_changed.emit(camera_state.get_effective_scale())
	return _configured


func get_camera_state() -> CameraState:
	return camera_state


func get_map_root() -> Node2D:
	return _map_root


func restore_view(position: Vector2, zoom: float) -> bool:
	if not _configured or not position.is_finite() or not is_finite(zoom) \
			or zoom < camera_state.min_zoom or zoom > camera_state.max_zoom:
		return false
	camera_state.stop_zoom_animation()
	camera_state.zoom = zoom
	camera_state.target_zoom = zoom
	camera_state.position = position
	camera_state._clamp_position()
	set_process(false)
	_end_drag()
	_cancel_pending_click()
	_apply_transform()
	view_changed.emit(camera_state.get_effective_scale())
	view_restored.emit(camera_state.get_effective_scale())
	return true


func set_input_locked(locked: bool) -> void:
	_input_locked = locked
	if locked:
		_end_drag()
		_cancel_pending_click()


func set_viewport_size(viewport_size: Vector2) -> bool:
	if not _configured or not camera_state.set_viewport_size(viewport_size):
		return false
	set_process(camera_state.is_animating())
	_apply_transform()
	view_changed.emit(camera_state.get_effective_scale())
	return true


## preserve_view retains the current view when a UI panel changes the fit area.
func set_fit_rect(rect: Rect2, preserve_view := false) -> bool:
	if not _configured or not camera_state.set_fit_rect(rect, preserve_view):
		return false
	set_process(camera_state.is_animating())
	_apply_transform()
	view_changed.emit(camera_state.get_effective_scale())
	return true


func zoom_at(local_position: Vector2, factor: float) -> void:
	if not _configured:
		return
	camera_state.zoom_at(local_position, factor)
	set_process(camera_state.is_animating())
	_apply_transform()
	zoom_target_changed.emit(camera_state.base_scale * camera_state.target_zoom)
	view_changed.emit(camera_state.get_effective_scale())


func pan_by(delta: Vector2) -> void:
	if not _configured:
		return
	camera_state.pan_by(delta)
	_apply_transform()
	view_changed.emit(camera_state.get_effective_scale())


func keep_map_point_in_safe_view(map_point: Vector2, margin: float = 40.0,
		excluded_rects: Array[Rect2] = []) -> bool:
	if not _configured:
		return false
	var moved := camera_state.keep_point_in_safe_view(map_point, margin, excluded_rects)
	if moved:
		_apply_transform()
		view_changed.emit(camera_state.get_effective_scale())
	return moved


func keep_map_rect_visible(bounds: Rect2, margin: float = 40.0,
		excluded_rects: Array[Rect2] = []) -> bool:
	if not _configured:
		return false
	var moved := camera_state.keep_rect_intersecting_view(bounds, margin, excluded_rects)
	if moved:
		_apply_transform()
		view_changed.emit(camera_state.get_effective_scale())
	return moved


func reset_view() -> void:
	camera_state.reset_view()
	set_process(camera_state.is_animating())
	_end_drag()
	_cancel_pending_click()
	_apply_transform()
	view_changed.emit(camera_state.get_effective_scale())


func screen_to_map(point: Vector2) -> Vector2:
	return camera_state.screen_to_map(point)


func map_to_screen(point: Vector2) -> Vector2:
	return camera_state.map_to_screen(point)


func viewport_to_map(viewport_point: Vector2) -> Vector2:
	# `viewport_point` is in viewport canvas coordinates. The inverse includes
	# CanvasLayer/canvas scaling and MapArea's global layout offset.
	var local_point: Vector2 = get_global_transform_with_canvas().affine_inverse() * viewport_point
	return screen_to_map(local_point)


func map_to_viewport(map_point: Vector2) -> Vector2:
	return get_global_transform_with_canvas() * map_to_screen(map_point)


func get_visible_map_rect() -> Rect2:
	return camera_state.get_visible_map_rect()


func get_effective_scale() -> float:
	return camera_state.get_effective_scale()


## Measures the ground covered by a physical viewport pixel from the camera's
## visible map extent. Pass a zoom to measure a threshold at another zoom while
## keeping the current camera extent and render scale.
func get_meters_per_pixel(zoom: float = -1.0) -> float:
	if not _configured or camera_state.base_scale <= 0.0 \
			or not is_finite(_meters_per_map_unit) or _meters_per_map_unit <= 0.0:
		return INF
	var measured_zoom := camera_state.zoom if not is_finite(zoom) or zoom <= 0.0 else zoom
	var visible_rect := camera_state.get_visible_map_rect()
	if not visible_rect.has_area():
		return INF
	if not is_equal_approx(measured_zoom, camera_state.zoom):
		visible_rect.size *= camera_state.zoom / measured_zoom
	var pixel_scale := Vector2.ONE
	if is_inside_tree() and get_viewport() != null:
		var stretch_scale := get_viewport().get_stretch_transform().get_scale()
		if stretch_scale.is_finite() and stretch_scale.x > 0.0 and stretch_scale.y > 0.0:
			pixel_scale = stretch_scale
	var viewport_pixels := camera_state.viewport_size * pixel_scale
	if viewport_pixels.x <= 0.0 or viewport_pixels.y <= 0.0:
		return INF
	var horizontal := visible_rect.size.x * _meters_per_map_unit / viewport_pixels.x
	var vertical := visible_rect.size.y * _meters_per_map_unit / viewport_pixels.y
	if not is_finite(horizontal) or not is_finite(vertical):
		return INF
	return maxf(horizontal, vertical)


func is_dragging() -> bool:
	return _dragging


func _on_resized() -> void:
	set_viewport_size(size)


func _process(delta: float) -> void:
	if camera_state.update(delta):
		_apply_transform()
		view_changed.emit(camera_state.get_effective_scale())
		if not camera_state.is_animating():
			set_process(false)


func _apply_transform() -> void:
	if not is_instance_valid(_map_root):
		return
	if camera_state.get_effective_scale() <= 0.0:
		_map_root.hide()
		transform_changed.emit(camera_state.get_effective_scale())
		return
	_map_root.position = camera_state.position
	_map_root.scale = Vector2.ONE * camera_state.get_effective_scale()
	_map_root.show()
	transform_changed.emit(camera_state.get_effective_scale())


func _gui_input(event: InputEvent) -> void:
	if _input_locked:
		accept_event()
		return
	if not _configured:
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if button.pressed and _inside_area(button.position):
				user_interaction_started.emit()
				var direction := 1.0 if button.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
				var factor := button.factor if button.factor > 0.0 else 1.0
				camera_state.zoom_by_steps(button.position, direction * factor)
				set_process(camera_state.is_animating())
				_apply_transform()
				zoom_target_changed.emit(camera_state.base_scale * camera_state.target_zoom)
				view_changed.emit(camera_state.get_effective_scale())
				accept_event()
			return
		if _is_drag_button(button.button_index) and _inside_area(button.position):
			if button.pressed:
				_cancel_pending_click()
				_begin_drag(button.position)
				accept_event()
			else:
				_end_drag()
				accept_event()
		if button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed and _inside_area(button.position) and not _dragging:
				_pending_click = true
				_click_start = button.position
				accept_event()
			elif not button.pressed and _pending_click and not _dragging:
				var should_click := _inside_area(button.position) and _click_start.distance_to(button.position) <= CLICK_DRAG_THRESHOLD
				var hovered := get_viewport().gui_get_hovered_control()
				if hovered != null and hovered != self and not is_ancestor_of(hovered):
					should_click = false
				_pending_click = false
				if should_click:
					click_requested.emit(button.position)
				accept_event()
		return
	if event is InputEventMouseMotion and _dragging:
		var pointer := (event as InputEventMouseMotion).position
		camera_state.pan_by(pointer - _last_pointer)
		_last_pointer = pointer
		_apply_transform()
		view_changed.emit(camera_state.get_effective_scale())
		accept_event()
		return
	if event is InputEventMouseMotion and _pending_click:
		if _click_start.distance_to((event as InputEventMouseMotion).position) > CLICK_DRAG_THRESHOLD:
			_cancel_pending_click()


func _unhandled_key_input(event: InputEvent) -> void:
	if _input_locked:
		return
	if event is InputEventKey and event.is_action_pressed("map_home"):
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit:
			return
		reset_view()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		clear_selection_requested.emit()
		get_viewport().set_input_as_handled()


func _inside_area(local_position: Vector2) -> bool:
	return Rect2(Vector2.ZERO, size).has_point(local_position)


func _is_drag_button(button_index: int) -> bool:
	return button_index == MOUSE_BUTTON_RIGHT or button_index == MOUSE_BUTTON_MIDDLE


func _input(event: InputEvent) -> void:
	if _input_locked:
		return
	# A release outside the control may bypass _gui_input. Cancel in viewport
	# coordinates, but let in-area releases flow through GUI controls first.
	if event is InputEventMouseButton and not event.pressed:
		var button := event as InputEventMouseButton
		if _dragging and _is_drag_button(button.button_index):
			_end_drag()
		if _pending_click and button.button_index == MOUSE_BUTTON_LEFT:
			var local := get_global_transform_with_canvas().affine_inverse() * button.position
			if not _inside_area(local):
				_cancel_pending_click()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if _dragging or _pending_click:
			_end_drag()
			_cancel_pending_click()
			get_viewport().set_input_as_handled()


func _begin_drag(pointer: Vector2) -> void:
	user_interaction_started.emit()
	var was_animating := camera_state.is_animating()
	camera_state.stop_zoom_animation()
	set_process(false)
	if was_animating:
		view_changed.emit(camera_state.get_effective_scale())
	_dragging = true
	_last_pointer = pointer
	Input.set_default_cursor_shape(Input.CURSOR_MOVE)


func _end_drag() -> void:
	_dragging = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _on_mouse_exited() -> void:
	if _dragging:
		_end_drag()
	_cancel_pending_click()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_end_drag()
		_cancel_pending_click()


func _cancel_pending_click() -> void:
	_pending_click = false
