extends SceneTree

const HitTester = preload("res://scripts/map/region_hit_tester.gd")
const MapData = preload("res://scripts/data/map_data_loader.gd")
const Selection = preload("res://scripts/map/region_selection.gd")
const SelectionController = preload("res://scripts/map/region_selection_controller.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const Renderer = preload("res://scripts/map/map_renderer.gd")
const Fixture = preload("res://tests/map/region_selection_fixture.gd")
const MapFixture = preload("res://tests/map/map_fixture.gd")
const REAL_DATA := "res://data/generated/prg-pl-2025"
const REAL_REFERENCE := "res://.godot/region_selection_reference.json"

var passed := 0
var failed := 0


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func _initialize() -> void:
	await process_frame
	await geometry_tests()
	state_tests()
	await input_and_renderer_tests()
	if OS.get_cmdline_user_args().has("--real"):
		real_data_tests()
	print("Region selection tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func geometry_tests() -> void:
	var fixture := Fixture.new()
	var fixture_status := fixture.setup()
	if fixture_status != OK:
		printerr("Fixture load error: ", fixture.data.get_last_error())
	check(fixture_status == OK, "synthetic selection data loads")
	var tester := HitTester.new()
	check(tester.configure(fixture.data) == OK, "hit tester configures once from source geometry")
	check(tester.find_region(Vector2(0.5, 2)) == "TEST-01", "point inside outer polygon")
	check(tester.find_region(Vector2(5, 2)).is_empty(), "point outside polygon bounds")
	check(tester.find_region(Vector2(12, 3)).is_empty(), "point in concave polygon bounding box but outside polygon")
	check(tester.find_region(Vector2(10.5, 3)) == "TEST-02", "point inside concave polygon")
	check(tester.find_region(Vector2(2.5, 2)).is_empty(), "uncovered hole interior is empty")
	check(tester.find_region(Vector2(3, 2)) == "TEST-01", "unshared hole boundary belongs to containing region boundary")
	check(tester.find_region(Vector2(1.5, 2)) == "TEST-00", "region inside another region's hole is selectable")
	check(tester.find_region(Vector2(1, 2)) == "TEST-00", "hole boundary prefers adjacent interior when present")
	check(tester.find_region(Vector2(6.2, 0.2)) == "TEST-01", "second MultiPolygon part is selectable")
	check(tester.find_region(Vector2(5, 0)).is_empty(), "gap between parts is empty")
	check(tester.find_region(Vector2(4, 4)) == "TEST-01", "outer bottom/right vertex remains inclusive")
	check(tester.find_region(Vector2(1, 1)) == "TEST-00", "shared vertex tie is deterministic by ID")
	var geometry_file := FileAccess.open(fixture.directory.path_join("map_geometry.json"), FileAccess.READ)
	var geometry_json := JSON.new()
	geometry_json.parse(geometry_file.get_as_text())
	geometry_file.close()
	geometry_json.data.regions.reverse()
	var reordered_file := FileAccess.open(fixture.directory.path_join("map_geometry.json"), FileAccess.WRITE)
	reordered_file.store_string(JSON.stringify(geometry_json.data))
	reordered_file.close()
	var reordered_data := MapData.new()
	var reordered_tester := HitTester.new()
	check(reordered_data.load_from_directory(fixture.directory) == OK and reordered_tester.configure(reordered_data) == OK,
		"reversed geometry records still configure")
	check(reordered_tester.find_region(Vector2(1, 1)) == tester.find_region(Vector2(1, 1)),
		"shared boundary result is independent of JSON feature order")
	check(tester.find_region(Vector2(-0.1, 1)).is_empty(), "negative coordinates outside map are rejected")
	check(tester.find_region(Vector2(NAN, 1)).is_empty(), "non-finite coordinates are rejected")
	var empty_tester := HitTester.new()
	check(empty_tester.find_region(Vector2.ZERO).is_empty(), "unconfigured tester safely reports no region")
	fixture.cleanup()


func state_tests() -> void:
	var state := Selection.new()
	var events: Array = []
	state.selection_changed.connect(func(previous: String, current: String): events.append([previous, current]))
	state.configure(["A", "B"])
	check(not state.has_selection() and state.get_selected_region_id().is_empty(), "selection begins empty")
	state.select("A")
	state.select("A")
	check(state.is_selected("A") and events.size() == 1, "select A once without duplicate signal")
	state.select("B")
	state.clear()
	state.clear()
	check(events == [["", "A"], ["A", "B"], ["B", ""]], "changes emit exactly previous/current IDs")
	state.select("UNKNOWN")
	check(not state.has_selection() and events.size() == 3, "unknown ID cannot corrupt selection")


func input_and_renderer_tests() -> void:
	var fixture := MapFixture.new()
	check(fixture.setup() == OK, "renderer input fixture data loads")
	check(fixture.load_mesh(fixture.source) == OK, "renderer input fixture meshes load")
	var renderer := Renderer.new()
	check(renderer.build(fixture.data, fixture.meshes) == OK, "selection renderer builds once")
	var host := Control.new()
	host.size = Vector2(800, 600)
	root.add_child(host)
	var camera := CameraController.new()
	camera.size = host.size
	host.add_child(camera)
	camera.add_child(renderer)
	camera.configure(renderer, renderer.get_map_bounds())
	var controller := SelectionController.new()
	host.add_child(controller)
	check(controller.configure(fixture.data, camera, renderer) == OK, "selection controller integrates camera, data, and renderer")
	var view = renderer.get_region(MapFixture.ID)
	var mesh_instance: MeshInstance2D = view.get_child(0)
	var retained_mesh: ArrayMesh = mesh_instance.mesh
	var base_color: Color = mesh_instance.modulate
	var region_screen := camera.map_to_screen(Vector2(0.5, 0.5))
	_push_button(root, MOUSE_BUTTON_LEFT, true, region_screen)
	_push_button(root, MOUSE_BUTTON_LEFT, false, region_screen)
	check(controller.get_selected_region_id() == MapFixture.ID, "LMB click selects the region under the pointer")
	var camera_state = camera.get_camera_state()
	var map_point := Vector2(0.5, 0.5)
	for level in [1.0, 2.0, 4.0, 8.0, 16.0]:
		camera_state.zoom = level
		camera_state.target_zoom = level
		camera_state.position = Vector2(400, 300) - map_point * camera.get_effective_scale()
		camera._apply_transform()
		var transformed_point := camera.map_to_screen(map_point)
		_push_button(root, MOUSE_BUTTON_LEFT, true, transformed_point)
		_push_button(root, MOUSE_BUTTON_LEFT, false, transformed_point)
		check(controller.get_selected_region_id() == MapFixture.ID, "same source point selects at zoom %.0fx" % level)
	# A camera translation changes the screen point, not the geographic hit result.
	camera_state.position += Vector2(30, -20)
	camera._apply_transform()
	var panned_point := camera.map_to_screen(map_point)
	_push_button(root, MOUSE_BUTTON_LEFT, true, panned_point)
	_push_button(root, MOUSE_BUTTON_LEFT, false, panned_point)
	check(controller.get_selected_region_id() == MapFixture.ID, "selection follows a panned camera")
	check(camera.set_viewport_size(Vector2(640, 480)), "selection camera resizes")
	var resized_point := camera.map_to_screen(map_point)
	_push_button(root, MOUSE_BUTTON_LEFT, true, resized_point)
	_push_button(root, MOUSE_BUTTON_LEFT, false, resized_point)
	check(controller.get_selected_region_id() == MapFixture.ID, "same point selects after viewport resize")
	camera.reset_view()
	var reset_point := camera.map_to_screen(map_point)
	camera.zoom_at(reset_point, 1.5)
	var animating_point := camera.map_to_screen(map_point)
	_push_button(root, MOUSE_BUTTON_LEFT, true, animating_point)
	_push_button(root, MOUSE_BUTTON_LEFT, false, animating_point)
	check(controller.get_selected_region_id() == MapFixture.ID, "selection uses visible transform during zoom animation")
	check(view.is_selected() and mesh_instance.modulate != base_color, "selected fill is lightly tinted")
	check(renderer.get_selection_overlay().get_line_count() == 3, "outline contains exterior and both hole/part rings")
	var selected_color: Color = mesh_instance.modulate
	view.set_fill_color(Color("778899"))
	var changed_base: Color = view.get_base_fill_color()
	view.set_selected(false)
	check(mesh_instance.modulate == changed_base and selected_color != mesh_instance.modulate,
		"selected fill tracks changed base color and restores exactly")
	view.set_selected(true)
	check(mesh_instance.mesh == retained_mesh, "selection preserves ArrayMesh reference")
	var initial_nodes := renderer.get_selection_overlay().get_child_count()
	for i in 12:
		renderer.set_selected_region("", camera.get_effective_scale())
		renderer.set_selected_region(MapFixture.ID, camera.get_effective_scale())
	check(renderer.get_selection_overlay().get_child_count() == initial_nodes, "repeated selection does not grow outline node count")
	var first_outline: Line2D = renderer.get_selection_overlay().get_child(0)
	var scale_width: float = first_outline.width * camera.get_effective_scale()
	camera.zoom_at(region_screen, 2.0)
	camera._process(0.08)
	var zoomed_outline: Line2D = renderer.get_selection_overlay().get_child(0)
	var target_width := zoomed_outline.width
	var target_scale: float = camera.get_camera_state().base_scale * camera.get_camera_state().target_zoom
	check(is_equal_approx(target_width * target_scale, 3.0), "outline width uses target zoom scale")
	for i in 200:
		if camera.get_camera_state().is_animating():
			camera._process(0.016)
	check(is_equal_approx(zoomed_outline.width * camera.get_effective_scale(), 3.0),
		"outline reaches three logical pixels when zoom animation settles")
	check(is_equal_approx(target_width, zoomed_outline.width),
		"cached outline width does not rebuild during animation frames")
	check(mesh_instance.mesh == retained_mesh and renderer.get_region(MapFixture.ID) == view,
		"camera zoom preserves all map meshes and region nodes")

	# Pan, wheel, Home and secondary buttons do not alter the selected ID.
	_push_button(root, MOUSE_BUTTON_RIGHT, true, region_screen)
	_push_button(root, MOUSE_BUTTON_RIGHT, false, region_screen)
	_push_button(root, MOUSE_BUTTON_MIDDLE, true, region_screen)
	_push_button(root, MOUSE_BUTTON_MIDDLE, false, region_screen)
	_push_button(root, MOUSE_BUTTON_WHEEL_UP, true, region_screen)
	check(controller.get_selected_region_id() == MapFixture.ID, "PPM, middle button, and wheel preserve selection")
	_push_key(root, KEY_HOME)
	check(controller.get_selected_region_id() == MapFixture.ID, "Home preserves selection")
	# Escape during a camera drag cancels only the drag; next Escape clears selection.
	_push_button(root, MOUSE_BUTTON_RIGHT, true, region_screen)
	_push_key(root, KEY_ESCAPE)
	check(not camera.is_dragging() and controller.get_selected_region_id() == MapFixture.ID,
		"Escape during drag cancels gesture before clearing selection")
	_push_key(root, KEY_ESCAPE)
	check(controller.get_selected_region_id().is_empty(), "Escape with no active gesture clears selection")

	# Empty-area clicks clear, and a released click outside the control is cancelled.
	_push_button(root, MOUSE_BUTTON_LEFT, true, region_screen)
	_push_button(root, MOUSE_BUTTON_LEFT, false, region_screen)
	_push_button(root, MOUSE_BUTTON_LEFT, true, Vector2(400, 500))
	_push_button(root, MOUSE_BUTTON_LEFT, false, Vector2(400, 500))
	check(controller.get_selected_region_id().is_empty(), "click in empty MapArea clears selection")
	_push_button(root, MOUSE_BUTTON_LEFT, true, region_screen)
	_push_motion(root, Vector2(850, 500), MOUSE_BUTTON_MASK_LEFT)
	_push_button(root, MOUSE_BUTTON_LEFT, false, Vector2(850, 500))
	check(controller.get_selected_region_id().is_empty(), "release outside MapArea does not select")
	_push_button(root, MOUSE_BUTTON_LEFT, true, region_screen)
	_push_motion(root, region_screen + Vector2(6, 0), MOUSE_BUTTON_MASK_LEFT)
	_push_button(root, MOUSE_BUTTON_LEFT, false, region_screen + Vector2(6, 0))
	check(controller.get_selected_region_id().is_empty(), "movement beyond click threshold cancels selection")
	_push_button(root, MOUSE_BUTTON_LEFT, true, region_screen)
	camera._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_push_button(root, MOUSE_BUTTON_LEFT, false, region_screen)
	check(controller.get_selected_region_id().is_empty(), "focus loss cancels pending click")

	# A foreground UI control receives input before the map.
	var button := Button.new()
	button.position = region_screen - Vector2(20, 20)
	button.size = Vector2(40, 40)
	host.add_child(button)
	await process_frame
	_push_motion(root, region_screen, 0)
	_push_button(root, MOUSE_BUTTON_LEFT, true, region_screen)
	_push_button(root, MOUSE_BUTTON_LEFT, false, region_screen)
	check(controller.get_selected_region_id().is_empty(), "interactive UI click does not select a region")
	button.queue_free()

	# Camera's MapArea callback reports local coordinates only; parent transforms are covered by camera tests.
	var moved_host := Control.new()
	moved_host.position = Vector2(20, 12)
	moved_host.scale = Vector2(1.25, 1.25)
	root.add_child(moved_host)
	var moved_camera := CameraController.new()
	moved_camera.position = Vector2(30, 18)
	moved_camera.size = Vector2(600, 400)
	moved_host.add_child(moved_camera)
	var moved_root := Node2D.new()
	moved_camera.add_child(moved_root)
	moved_camera.configure(moved_root, Rect2(0, 0, 8, 4))
	var expected := Vector2(2, 1)
	check(moved_camera.viewport_to_map(moved_camera.map_to_viewport(expected)).distance_to(expected) < 0.01,
		"viewport conversion round trip includes shifted area and scaled parent")
	moved_host.free()
	host.free()
	fixture.cleanup()
	# Retained to ensure no accidental unused-value optimization assumptions in debug builds.
	check(scale_width > 0.0, "outline starts with positive width")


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


func _push_key(viewport: Viewport, key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	viewport.push_input(event, true)


func real_data_tests() -> void:
	var data_directory := REAL_DATA
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--real-data="):
			data_directory = argument.trim_prefix("--real-data=")
	var data := MapData.new()
	var data_status := data.load_from_directory(data_directory)
	if data_status != OK:
		printerr("Real PRG data unavailable: ", data.get_last_error())
		check(false, "real PRG data loads for selection")
		return
	check(true, "real PRG data loads for selection")
	var tester := HitTester.new()
	var tester_status := tester.configure(data)
	if tester_status != OK:
		printerr("Hit tester rejected real geometry: ", tester_status)
		check(false, "real PRG geometry configures hit tester")
		return
	check(true, "real PRG geometry configures hit tester")
	var reference_file := FileAccess.open(REAL_REFERENCE, FileAccess.READ)
	if reference_file == null:
		check(false, "Shapely reference points exist; run tests/gis/generate_region_selection_reference.py")
		return
	var parsed := JSON.new()
	check(parsed.parse(reference_file.get_as_text()) == OK and parsed.data is Dictionary, "Shapely reference JSON parses")
	reference_file.close()
	if not parsed.data is Dictionary:
		return
	var reference: Dictionary = parsed.data
	check(reference.get("region_ids", []) == data.get_region_ids(), "all 16 real region IDs match reference")
	check(int(reference.get("part_count", -1)) == 18, "real data has 18 Polygon parts")
	check(int(reference.get("hole_count", -1)) == 2, "real data has two holes")
	var samples_by_kind := {"interior": [], "outside": [], "shared_boundary": [], "dense_interior": []}
	for sample in reference.get("samples", []):
		var point := Vector2(float(sample.point[0]), float(sample.point[1]))
		var expected: String = sample.expected
		var actual := tester.find_region(point)
		check(actual == expected, "Shapely reference %s point (%.9f, %.9f) expected %s, got %s" % [
			sample.kind, point.x, point.y, expected, actual])
		if samples_by_kind.has(sample.kind):
			samples_by_kind[sample.kind].append(point)
	for kind in ["interior", "outside", "shared_boundary", "dense_interior"]:
		if samples_by_kind[kind].is_empty():
			check(false, "benchmark includes %s points" % kind)
		else:
			_print_benchmark(kind, samples_by_kind[kind], tester, 500)


func _print_benchmark(kind: String, points: Array, tester: HitTester, iterations: int) -> void:
	var durations: Array[int] = []
	for index in iterations:
		var point: Vector2 = points[index % points.size()]
		var started := Time.get_ticks_usec()
		tester.find_region(point)
		durations.append(Time.get_ticks_usec() - started)
	durations.sort()
	var middle := durations.size() / 2
	var p95 := floori((durations.size() - 1) * 0.95)
	print("Region hit-test benchmark (%s): n=%d median=%d us p95=%d us max=%d us | %s Godot %s" % [
		kind, durations.size(), durations[middle], durations[p95], durations[-1], OS.get_name(),
		Engine.get_version_info().get("string", "unknown")])
