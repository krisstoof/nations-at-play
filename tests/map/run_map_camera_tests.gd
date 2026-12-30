extends SceneTree

const CameraState = preload("res://scripts/map/map_camera_state.gd")
const ScaleRuler = preload("res://scripts/ui/scale_ruler.gd")
const Fixture = preload("res://tests/map/map_fixture.gd")
const Renderer = preload("res://scripts/map/map_renderer.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const LodState = preload("res://scripts/map/map_lod_state.gd")

var passed := 0
var failed := 0


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func near(a: Vector2, b: Vector2, tolerance := 0.001) -> bool:
	return a.distance_to(b) <= tolerance


func _initialize() -> void:
	quit(1)
	await process_frame
	fit_tests()
	fit_rect_and_min_zoom_pan_tests()
	visible_extent_tests()
	zoom_tests()
	pan_tests()
	coordinate_tests()
	resize_tests()
	camera_scale_tests()
	scale_tests()
	await viewport_input_tests()
	await integration_tests()
	print("Map camera tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func fit_tests() -> void:
	var camera := CameraState.new()
	check(camera.configure(Rect2(100, 50, 400, 200), Vector2(1000, 600)), "configure nonzero bounds")
	check(is_equal_approx(camera.zoom, 1.0) and is_equal_approx(camera.target_zoom, 1.0), "fit zoom starts at 1")
	check(is_equal_approx(camera.base_scale, 2.38), "fit respects margin and aspect")
	var first := camera.map_to_screen(Vector2(100, 50))
	var last := camera.map_to_screen(Vector2(500, 250))
	check(near(first, Vector2(24, 62)), "landscape fit and nonzero origin")
	check(near(last - first, Vector2(952, 476)), "landscape preserves aspect ratio")
	check(camera.configure(Rect2(100, 50, 400, 200), Vector2(500, 900)), "portrait fit")
	check(is_equal_approx(camera.base_scale, 1.13), "portrait chooses constrained axis")
	check(near(camera.map_to_screen(Vector2(100, 50)), Vector2(24, 337)), "portrait centered")


func fit_rect_and_min_zoom_pan_tests() -> void:
	var bounds := Rect2(100, 50, 400, 200)
	var viewport := Vector2(1280, 720)
	var camera := CameraState.new()
	check(camera.configure(bounds, viewport), "fit-area camera configures")
	var fit_area := Rect2(320, 0, 960, 720)
	check(camera.set_fit_rect(fit_area), "left UI panel reserves camera fit space")
	var first := camera.map_to_screen(bounds.position)
	var last := camera.map_to_screen(bounds.end)
	check(first.x >= fit_area.position.x and last.x <= fit_area.end.x
		and first.y >= 24.0 and last.y <= fit_area.end.y - 24.0,
		"zoom 1 fits the map between left UI and open right panel bounds")
	var before_pan := camera.position
	camera.pan_by(Vector2(100, 0))
	check(camera.position.x > before_pan.x,
		"map can pan at minimum zoom while staying inside the available fit area")
	var at_min := Rect2(camera.map_to_screen(bounds.position), (last - first))
	check(at_min.position.x >= fit_area.position.x - 0.01 and at_min.end.x <= fit_area.end.x + 0.01,
		"minimum-zoom pan keeps the whole map on screen")
	for level in [1.0, 2.0, 4.0, 8.0, 16.0, CameraState.MAX_ZOOM]:
		camera.zoom = level
		camera.target_zoom = level
		camera.reset_view() if level == 1.0 else camera._clamp_position()
		for delta in [Vector2(-100000, 0), Vector2(100000, 0), Vector2(0, -100000), Vector2(0, 100000)]:
			camera.pan_by(delta)
			var visible := Rect2(Vector2.ZERO, viewport)
			var map_rect := Rect2(camera.map_to_screen(bounds.position), bounds.size * camera.get_effective_scale())
			check(map_rect.intersection(visible).has_area(),
				"pan limits retain map overlap at %.0fx for %s" % [level, delta])
	for viewport_size in [Vector2(1280, 720), Vector2(1600, 900), Vector2(1920, 1080)]:
		for info_panel_width in [0.0, 360.0]:
			var state := CameraState.new()
			state.configure(bounds, viewport_size)
			var usable := Rect2(280, 0, viewport_size.x - 280.0 - info_panel_width, viewport_size.y)
			check(state.set_fit_rect(usable), "fit rectangle applies at %s with panel width %.0f" % [viewport_size, info_panel_width])
			state.reset_view()
			var map_rect := Rect2(state.map_to_screen(bounds.position), bounds.size * state.get_effective_scale())
			check(map_rect.position.x >= usable.position.x + state.fit_margin - 0.01
				and map_rect.end.x <= usable.end.x - state.fit_margin + 0.01,
				"zoom 1 keeps complete map between UI panels at %s / panel %.0f" % [viewport_size, info_panel_width])
			for level in [1.0, 2.0, 4.0, 8.0, 16.0, CameraState.MAX_ZOOM]:
				state.zoom = level
				state.target_zoom = level
				state.pan_by(Vector2(100000.0, 100000.0))
				state.pan_by(Vector2(-200000.0, -200000.0))
				map_rect = Rect2(state.map_to_screen(bounds.position), bounds.size * state.get_effective_scale())
				check(map_rect.intersection(usable).has_area(),
					"all map edges remain reachable at %s / panel %.0f / zoom %.0fx" % [viewport_size, info_panel_width, level])


func visible_extent_tests() -> void:
	var active_bounds := Rect2(100, 50, 400, 200)
	var visible_bounds := Rect2(-300, -100, 1100, 700)
	var viewport := Vector2(1280, 720)
	var camera := CameraState.new()
	check(camera.configure(active_bounds, viewport, CameraState.FIT_MARGIN, visible_bounds),
		"camera accepts visible context bounds separately from active map bounds")
	check(camera.map_bounds == active_bounds and camera.camera_bounds == visible_bounds,
		"active geometry bounds remain unchanged while camera bounds include context")
	check(camera.min_zoom < 1.0 and camera.min_zoom > 0.0
		and is_equal_approx(camera.zoom, camera.min_zoom),
		"minimum zoom fits the expanded visible map")
	var context_rect := Rect2(camera.map_to_screen(visible_bounds.position),
		visible_bounds.size * camera.get_effective_scale())
	check(context_rect.position.x >= 24.0 - 0.01 and context_rect.position.y >= 24.0 - 0.01
		and context_rect.end.x <= viewport.x - 24.0 + 0.01
		and context_rect.end.y <= viewport.y - 24.0 + 0.01,
		"zoomed-out context fits inside the unobstructed viewport")
	var panel_fit := Rect2(280, 0, viewport.x - 280 - 360, viewport.y)
	check(camera.set_fit_rect(panel_fit), "context camera accounts for the open side panels")
	camera.reset_view()
	context_rect = Rect2(camera.map_to_screen(visible_bounds.position),
		visible_bounds.size * camera.get_effective_scale())
	check(context_rect.position.x >= panel_fit.position.x + 24.0 - 0.01
		and context_rect.end.x <= panel_fit.end.x - 24.0 + 0.01
		and context_rect.position.y >= 24.0 - 0.01
		and context_rect.end.y <= viewport.y - 24.0 + 0.01,
		"minimum zoom recomputes for the panel-reduced map area")


func zoom_tests() -> void:
	var wheel := CameraState.new()
	wheel.configure(Rect2(0, 0, 150, 100), Vector2(1000, 700))
	var wheel_start := wheel.zoom
	var wheel_cursor := Vector2(400, 300)
	wheel.zoom_by_steps(wheel_cursor, 1.0)
	var wheel_target := wheel.target_zoom
	check(is_equal_approx(wheel_target, wheel_start * CameraState.ZOOM_STEP),
		"one wheel notch requests a noticeable 30 percent zoom change")
	wheel.update(1.0 / 60.0)
	check(wheel.zoom > wheel_start and wheel.zoom < wheel_target,
		"wheel zoom interpolates instead of jumping to its target")
	var previous_wheel_zoom := wheel.zoom
	var wheel_progress_frames := 1
	while wheel.is_animating() and wheel_progress_frames < 60:
		wheel.update(1.0 / 60.0)
		if wheel.zoom > previous_wheel_zoom:
			previous_wheel_zoom = wheel.zoom
			wheel_progress_frames += 1
	check(is_equal_approx(wheel.zoom, wheel_target) and wheel_progress_frames > 1,
		"wheel zoom reaches its target through multiple animated frames")
	wheel.zoom_by_steps(wheel_cursor, -1.0)
	var reverse_wheel_target := wheel.target_zoom
	check(reverse_wheel_target < wheel.zoom, "reverse wheel notch targets a smooth zoom out")
	for _frame in 60:
		wheel.update(1.0 / 60.0)
	check(is_equal_approx(wheel.zoom, reverse_wheel_target), "wheel zoom out settles at its target")
	var camera := CameraState.new()
	camera.configure(Rect2(0, 0, 150, 100), Vector2(1000, 700))
	var cursor := Vector2(400, 300)
	var anchor := camera.screen_to_map(cursor)
	camera.zoom_at(cursor, 1.2)
	check(camera.target_zoom > camera.zoom, "zoom in sets target")
	for i in 60:
		camera.update(1.0 / 60.0)
		# Before the zoomed bounds exceed an axis, that axis remains centered by design.
		if i >= 20:
			check(near(camera.map_to_screen(anchor), cursor, 0.02), "cursor anchor maintained during zoom")
	check(is_equal_approx(camera.zoom, camera.target_zoom) and not camera.is_animating(), "zoom snaps to target")
	camera.zoom_by_steps(cursor, -1.0)
	for i in 60:
		camera.update(1.0 / 60.0)
	check(is_equal_approx(camera.zoom, 1.0), "zoom out returns to minimum")
	for i in 100:
		camera.zoom_by_steps(cursor, 1.0)
	check(is_equal_approx(camera.target_zoom, CameraState.MAX_ZOOM), "repeated scroll respects max zoom")
	camera.update(1.0)
	check(is_equal_approx(camera.zoom, CameraState.MAX_ZOOM), "large delta reaches exact target")
	for i in 100:
		camera.zoom_by_steps(cursor, -1.0)
	check(is_equal_approx(camera.target_zoom, CameraState.MIN_ZOOM), "repeated reverse scroll respects min zoom")
	camera.update(1.0)
	check(is_equal_approx(camera.zoom, CameraState.MIN_ZOOM), "reverse zoom settles")
	# Opposite events and a moving cursor re-anchor using the live transform.
	camera.zoom_by_steps(cursor, 5.0)
	camera.update(0.02)
	var moving_cursor := Vector2(440, 310)
	var moving_anchor := camera.screen_to_map(moving_cursor)
	camera.zoom_by_steps(moving_cursor, -2.0)
	for i in 100:
		camera.update(0.02)
	check(near(camera.map_to_screen(moving_anchor), moving_cursor, 0.02), "direction reversal and cursor change")
	camera.zoom_at(cursor, 2.0)
	camera.update(0.03)
	var stopped_at := camera.zoom
	camera.stop_zoom_animation()
	check(is_equal_approx(camera.target_zoom, stopped_at) and not camera.is_animating(), "drag can stop zoom without jump")
	check(is_equal_approx(camera.zoom, stopped_at), "stopping animation preserves visible zoom")
	# The exponential response reaches the same target at the same elapsed time.
	var fast := CameraState.new()
	var slow := CameraState.new()
	fast.configure(Rect2(-20, 10, 300, 240), Vector2(900, 600))
	slow.configure(Rect2(-20, 10, 300, 240), Vector2(900, 600))
	fast.zoom_at(Vector2(360, 250), 3.0)
	slow.zoom_at(Vector2(360, 250), 3.0)
	fast.update(0.1)
	for i in 10:
		slow.update(0.01)
	check(is_equal_approx(fast.zoom, slow.zoom), "zoom response is frame-rate independent")


func pan_tests() -> void:
	var camera := CameraState.new()
	camera.configure(Rect2(100, 50, 400, 200), Vector2(600, 400))
	camera.zoom_at(Vector2(300, 200), 2.0)
	camera.update(1.0)
	var start := camera.position
	camera.pan_by(Vector2(100, -60))
	check(near(camera.position - start, Vector2(100, -60)), "pan follows screen delta at 1x")
	camera.zoom_at(Vector2(300, 200), 4.0)
	camera.update(1.0)
	start = camera.position
	camera.pan_by(Vector2(-100, 80))
	check(near(camera.position - start, Vector2(-100, 80)), "pan delta independent of zoom")
	camera.pan_by(Vector2(100000, 0))
	check(camera.position.x <= -camera.map_bounds.position.x * camera.get_effective_scale() + camera.pan_margin + 0.001,
		"pan cannot lose left edge")
	camera.pan_by(Vector2(-200000, 0))
	check(camera.position.x >= camera.viewport_size.x - camera.map_bounds.end.x * camera.get_effective_scale() - camera.pan_margin - 0.001,
		"pan cannot lose right edge")
	camera.pan_by(Vector2(0, 200000))
	check(camera.position.y <= -camera.map_bounds.position.y * camera.get_effective_scale() + camera.pan_margin + 0.001,
		"pan cannot lose top edge")
	camera.pan_by(Vector2(0, -200000))
	check(camera.position.y >= camera.viewport_size.y - camera.map_bounds.end.y * camera.get_effective_scale() - camera.pan_margin - 0.001,
		"pan cannot lose bottom edge")
	var small := CameraState.new()
	small.configure(Rect2(20, -40, 100, 100), Vector2(900, 600))
	small.zoom_at(Vector2(400, 300), 1.01)
	small.update(1.0)
	check(is_equal_approx(small.position.y, (600 - small.map_bounds.position.y * small.get_effective_scale() - small.map_bounds.end.y * small.get_effective_scale()) * 0.5),
		"small map axis remains centered")


func coordinate_tests() -> void:
	var camera := CameraState.new()
	camera.configure(Rect2(75, -20, 350, 240), Vector2(880, 630))
	for level in [1.0, 2.0, 8.0, 16.0, CameraState.MAX_ZOOM]:
		camera.zoom = level
		camera.target_zoom = level
		camera.position = Vector2(118, -72)
		var map_point := Vector2(179.4, 95.1)
		var screen_point := Vector2(230.5, 401.2)
		check(near(camera.screen_to_map(camera.map_to_screen(map_point)), map_point), "map to screen round trip")
		check(near(camera.map_to_screen(camera.screen_to_map(screen_point)), screen_point), "screen to map round trip")
	var visible := camera.get_visible_map_rect()
	check(visible.has_area(), "visible map rect")


func resize_tests() -> void:
	var delayed := CameraState.new()
	check(delayed.configure(Rect2(10, -5, 200, 150), Vector2.ZERO), "zero initial viewport retains bounds")
	check(delayed.set_viewport_size(Vector2(640, 480)), "delayed valid viewport initializes camera")
	check(delayed.get_effective_scale() > 0.0, "delayed initialization computes fit scale")
	var narrow := CameraState.new()
	check(narrow.configure(Rect2(0, 0, 100, 100), Vector2(32, 32)), "tiny initial area does not fail setup")
	check(narrow.set_viewport_size(Vector2(640, 480)), "larger resize recovers from tiny area")
	check(narrow.get_effective_scale() > 0.0, "recovered area computes fit scale")
	var camera := CameraState.new()
	camera.configure(Rect2(-100, 20, 1000, 600), Vector2(800, 600))
	camera.zoom_at(Vector2(390, 285), 2.4)
	camera.update(1.0)
	var center_map := camera.screen_to_map(camera.viewport_size * 0.5)
	var zoom_before := camera.zoom
	check(camera.set_viewport_size(Vector2(900, 700)), "resize applies valid viewport")
	check(near(camera.screen_to_map(camera.viewport_size * 0.5), center_map, 0.01), "resize preserves map center")
	check(is_equal_approx(camera.zoom, zoom_before), "resize keeps relative zoom")
	var position_before := camera.position
	check(not camera.set_viewport_size(Vector2.ZERO), "zero resize ignored")
	check(near(camera.position, position_before), "zero resize retains last camera state")
	var tiny := CameraState.new()
	tiny.configure(Rect2(0, 0, 100, 100), Vector2(800, 600))
	tiny.zoom_at(Vector2(400, 300), 4.8)
	tiny.update(1.0)
	check(is_equal_approx(tiny.zoom, 4.8), "tiny resize regression starts at zoom 4.8x")
	tiny.pan_by(Vector2(75, -30))
	var retained_zoom := tiny.zoom
	var retained_position := tiny.position
	var retained_center := tiny.screen_to_map(tiny.viewport_size * 0.5)
	check(not tiny.set_viewport_size(Vector2(32, 32)), "tiny resize with no fit area is rejected")
	check(is_equal_approx(tiny.zoom, retained_zoom), "tiny resize preserves 4.8x zoom")
	check(near(tiny.position, retained_position), "tiny resize preserves position")
	check(near(tiny.screen_to_map(tiny.viewport_size * 0.5), retained_center), "tiny resize preserves center point")
	check(tiny.set_viewport_size(Vector2(800, 600)) == false, "restoring previous valid size keeps camera state")
	check(tiny.position.is_finite() and is_finite(tiny.get_effective_scale()), "tiny resize never creates invalid transforms")
	camera.reset_view()
	check(is_equal_approx(camera.zoom, 1.0) and is_equal_approx(camera.target_zoom, 1.0), "reset sets zoom to one")
	check(near(camera.map_to_screen(camera.map_bounds.get_center()), camera.viewport_size * 0.5), "reset centers complete map")
	check(not camera.is_animating(), "reset clears zoom anchor")


func camera_scale_tests() -> void:
	for viewport_size in [Vector2(1600, 900), Vector2(1920, 1080)]:
		var map_root := Node2D.new()
		root.add_child(map_root)
		var camera := CameraController.new()
		camera.size = viewport_size
		root.add_child(camera)
		var bounds := Rect2(0, 0, 10000, 6000)
		check(camera.configure(map_root, bounds, Rect2(), 1000.0),
			"camera scale configures for %dx%d" % [int(viewport_size.x), int(viewport_size.y)])
		var position: Vector2 = viewport_size * 0.5 - bounds.get_center() * camera.camera_state.base_scale * LodState.COUNTRY_EXIT_ZOOM
		check(camera.restore_view(position, LodState.COUNTRY_EXIT_ZOOM),
			"camera reaches the existing ADM1 entry zoom for %dx%d" % [int(viewport_size.x), int(viewport_size.y)])
		var detail_threshold := camera.get_meters_per_pixel(LodState.COUNTRY_EXIT_ZOOM)
		var actual_scale := camera.get_meters_per_pixel()
		var visible := camera.get_visible_map_rect()
		var stretch := camera.get_viewport().get_stretch_transform().get_scale()
		var expected_scale := maxf(visible.size.x * 1000.0 / (viewport_size.x * stretch.x),
			visible.size.y * 1000.0 / (viewport_size.y * stretch.y))
		check(is_equal_approx(actual_scale, expected_scale)
			and is_equal_approx(detail_threshold, actual_scale),
			"m/px uses the actual camera extent and render pixels at %dx%d" % [int(viewport_size.x), int(viewport_size.y)])
		print("Country LOD thresholds %dx%d: ADM1 <= %.3f m/px, ADM0 >= %.3f m/px" % [
			int(viewport_size.x), int(viewport_size.y), detail_threshold,
			detail_threshold * LodState.COUNTRY_MPP_EXIT_RATIO])
		camera.queue_free()
		map_root.queue_free()


func scale_tests() -> void:
	var overlay := ScaleRuler.new()
	check(is_equal_approx(overlay._nice_distance(234500), 200000), "scale selects 1/2/5 distance")
	check(is_equal_approx(overlay._nice_distance(1500), 1000), "scale selects meter distance")
	check(overlay._format_distance(500) == "500 m", "formats meters")
	check(overlay._format_distance(200000) == "200 km", "formats kilometers")
	var meters_per_unit := 750.0
	var distance_low_zoom := overlay._nice_distance(150.0 * 200.0 / meters_per_unit)
	var distance_high_zoom := overlay._nice_distance(150.0 * 200.0 / (meters_per_unit * 4.0))
	check(distance_low_zoom > distance_high_zoom, "scale distance responds to map zoom")
	overlay.free()


func viewport_input_tests() -> void:
	var host := Control.new()
	host.size = Vector2(800, 600)
	root.add_child(host)
	var area := CameraController.new()
	area.size = Vector2(800, 600)
	host.add_child(area)
	var map_root := Node2D.new()
	area.add_child(map_root)
	check(area.configure(map_root, Rect2(0, 0, 100, 100)), "viewport camera test setup")
	var pan_view_updates: Array[bool] = []
	area.view_changed.connect(func(_scale: float) -> void: pan_view_updates.append(true))
	area.pan_by(Vector2(4, 0))
	check(pan_view_updates.size() == 1,
		"camera pan emits a view update so visible map packages can become ready")
	check(not area.is_processing(), "camera process is initially disabled")
	var state := area.get_camera_state()
	state.zoom = 4.0
	state.target_zoom = 4.0
	state.position = Vector2(400, 300) - state.map_bounds.get_center() * state.get_effective_scale()
	var cursor := Vector2(400, 300)
	var map_point := state.screen_to_map(cursor)
	var wheel_start := state.zoom
	_push_button(root, MOUSE_BUTTON_RIGHT, true, cursor)
	check(area.is_dragging(), "Viewport.push_input starts PPM drag")
	_push_button(root, MOUSE_BUTTON_WHEEL_UP, true, cursor)
	check(state.is_animating() and state.target_zoom > state.zoom, "wheel starts zoom while drag remains active")
	check(is_equal_approx(state.target_zoom, wheel_start * CameraState.ZOOM_STEP),
		"wheel input uses the full zoom step")
	check(area.is_processing(), "zoom animation enables process")
	area._process(0.016)
	check(state.zoom > wheel_start and state.zoom < state.target_zoom,
		"wheel input animates smoothly across frames")
	_push_motion(root, cursor + Vector2(100, 0), MOUSE_BUTTON_MASK_RIGHT)
	check(is_equal_approx(state.map_to_screen(map_point).x, cursor.x + 100.0), "drag moves anchored point by 100 pixels")
	area._process(0.016)
	check(is_equal_approx(state.map_to_screen(map_point).x, cursor.x + 100.0),
		"zoom animation retains pan offset instead of snapping to stale anchor")
	_push_button(root, MOUSE_BUTTON_RIGHT, false, cursor + Vector2(100, 0))
	check(not area.is_dragging(), "Viewport.push_input releases PPM drag")
	area.zoom_at(cursor, 1.2)
	check(area.is_processing(), "new zoom enables process")
	check(area.set_viewport_size(Vector2(640, 480)), "resize interrupts active zoom")
	check(not area.is_processing(), "resize interruption disables process")
	area.reset_view()
	check(not area.is_processing(), "reset leaves process disabled")
	state.zoom = 4.0
	state.target_zoom = 4.0
	state.position = Vector2(400, 300) - state.map_bounds.get_center() * state.get_effective_scale()
	_push_button(root, MOUSE_BUTTON_WHEEL_UP, true, cursor)
	area._process(0.016)
	_push_button(root, MOUSE_BUTTON_RIGHT, true, cursor)
	check(not state.is_animating() and area.is_dragging(), "drag started after wheel stops zoom smoothly")
	check(not area.is_processing(), "drag start disables zoom process")
	_push_motion(root, cursor + Vector2(100, 0), MOUSE_BUTTON_MASK_RIGHT)
	var point_after_drag := state.map_to_screen(map_point)
	area._process(0.016)
	check(is_equal_approx(state.map_to_screen(map_point).x, point_after_drag.x),
		"zoom then drag keeps the directly dragged position")
	_push_button(root, MOUSE_BUTTON_RIGHT, false, cursor + Vector2(100, 0))
	host.free()


func _push_button(viewport: Viewport, button: MouseButton, pressed: bool, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = point
	event.global_position = point
	event.factor = 1.0
	viewport.push_input(event, true)


func _push_motion(viewport: Viewport, point: Vector2, mask: MouseButtonMask) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.button_mask = mask
	viewport.push_input(event, true)


func integration_tests() -> void:
	var fixture := Fixture.new()
	check(fixture.setup() == OK, "synthetic renderer fixture")
	check(fixture.load_mesh(fixture.source) == OK, "load fixture meshes")
	var renderer := Renderer.new()
	check(renderer.build(fixture.data, fixture.meshes) == OK, "build fixture exactly once")
	var view := renderer.get_region(Fixture.ID)
	var mesh_instance: MeshInstance2D = view.get_child(0)
	var mesh: ArrayMesh = mesh_instance.mesh
	var parent := Control.new()
	parent.position = Vector2(32, 18)
	parent.scale = Vector2(1.5, 1.25)
	root.add_child(parent)
	var area := CameraController.new()
	area.position = Vector2(40, 28)
	area.size = Vector2(600, 400)
	parent.add_child(area)
	check(area.configure(renderer, renderer.get_map_bounds()), "controller configures MapRoot")
	area.camera_state.zoom_at(Vector2(300, 200), 2.0)
	area.camera_state.update(1.0)
	area._apply_transform()
	var edit_field := LineEdit.new()
	root.add_child(edit_field)
	edit_field.grab_focus()
	var home_key := InputEventKey.new()
	home_key.keycode = KEY_HOME
	home_key.physical_keycode = KEY_HOME
	home_key.pressed = true
	var zoom_while_typing := area.camera_state.zoom
	area._unhandled_key_input(home_key)
	check(is_equal_approx(area.camera_state.zoom, zoom_while_typing),
		"map Home shortcut does not fire while typing in an edit field")
	edit_field.release_focus()
	area._unhandled_key_input(home_key)
	check(is_equal_approx(area.camera_state.target_zoom, 1.0),
		"map Home shortcut restores the map when no text field has focus")
	edit_field.free()
	var point := Vector2(4, 2)
	var viewport_point := area.map_to_viewport(point)
	check(near(area.viewport_to_map(viewport_point), point, 0.01), "viewport conversion includes MapArea offset")
	check(area._is_drag_button(MOUSE_BUTTON_RIGHT) and area._is_drag_button(MOUSE_BUTTON_MIDDLE), "right and middle buttons pan")
	check(not area._is_drag_button(MOUSE_BUTTON_LEFT), "left button remains for region selection")
	check(area._inside_area(Vector2(100, 100)) and not area._inside_area(Vector2(-1, 100)),
		"camera gestures stay inside MapArea")
	var stable_view := renderer.get_region(Fixture.ID)
	var stable_mesh := mesh_instance.mesh
	area.camera_state.zoom_at(Vector2(300, 200), 4.0)
	area.camera_state.update(1.0)
	area._apply_transform()
	check(renderer.get_region(Fixture.ID) == stable_view, "camera interaction does not rebuild region nodes")
	check(mesh_instance.mesh == mesh and mesh_instance.mesh == stable_mesh, "camera interaction preserves ArrayMesh")
	check(fixture.data.get_region_ids() == [Fixture.ID], "camera interaction preserves region IDs")
	area._begin_drag(Vector2(100, 100))
	check(area.is_dragging(), "right/middle drag can begin")
	area._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	check(not area.is_dragging(), "focus loss ends drag")
	area._begin_drag(Vector2(100, 100))
	area._on_mouse_exited()
	check(not area.is_dragging(), "leaving MapArea ends drag")
	area.free()
	parent.free()
	renderer.free()
	fixture.cleanup()
