extends SceneTree

const CameraState = preload("res://scripts/map/map_camera_state.gd")
const AtlasOverlay = preload("res://scripts/map/atlas_overlay.gd")
const Fixture = preload("res://tests/map/map_fixture.gd")
const Renderer = preload("res://scripts/map/map_renderer.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")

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
	fit_tests()
	zoom_tests()
	pan_tests()
	coordinate_tests()
	resize_tests()
	scale_tests()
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


func zoom_tests() -> void:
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
	for level in [1.0, 2.0, 8.0, 16.0]:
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
	camera.reset_view()
	check(is_equal_approx(camera.zoom, 1.0) and is_equal_approx(camera.target_zoom, 1.0), "reset sets zoom to one")
	check(near(camera.map_to_screen(camera.map_bounds.get_center()), camera.viewport_size * 0.5), "reset centers complete map")
	check(not camera.is_animating(), "reset clears zoom anchor")


func scale_tests() -> void:
	var overlay := AtlasOverlay.new()
	check(is_equal_approx(overlay._nice_distance(234500), 200000), "scale selects 1/2/5 distance")
	check(is_equal_approx(overlay._nice_distance(1500), 1000), "scale selects meter distance")
	check(overlay._format_distance(500) == "500 m", "formats meters")
	check(overlay._format_distance(200000) == "200 km", "formats kilometers")
	var meters_per_unit := 750.0
	var distance_low_zoom := overlay._nice_distance(150.0 * 200.0 / meters_per_unit)
	var distance_high_zoom := overlay._nice_distance(150.0 * 200.0 / (meters_per_unit * 4.0))
	check(distance_low_zoom > distance_high_zoom, "scale distance responds to map zoom")
	overlay.free()


func integration_tests() -> void:
	var fixture := Fixture.new()
	check(fixture.setup() == OK, "synthetic renderer fixture")
	check(fixture.load_mesh(fixture.source) == OK, "load fixture meshes")
	var renderer := Renderer.new()
	check(renderer.build(fixture.data, fixture.meshes) == OK, "build fixture exactly once")
	var view := renderer.get_region(Fixture.ID)
	var mesh_instance: MeshInstance2D = view.get_child(0)
	var mesh: ArrayMesh = mesh_instance.mesh
	var area := CameraController.new()
	root.add_child(area)
	area.size = Vector2(600, 400)
	check(area.configure(renderer, renderer.get_map_bounds()), "controller configures MapRoot")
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
	area._notification(1005) # Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT
	check(not area.is_dragging(), "focus loss ends drag")
	area._begin_drag(Vector2(100, 100))
	area._on_mouse_exited()
	check(not area.is_dragging(), "leaving MapArea ends drag")
	area.free()
	renderer.free()
	fixture.cleanup()
