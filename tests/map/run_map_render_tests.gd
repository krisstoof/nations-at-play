extends SceneTree

const Fixture = preload("res://tests/map/map_fixture.gd")
const Renderer = preload("res://scripts/map/map_renderer.gd")
const ContextData = preload("res://scripts/data/map_context_data_loader.gd")
const CameraState = preload("res://scripts/map/map_camera_state.gd")
const View = preload("res://scripts/map/region_map_view.gd")
const DATA = "res://data/generated/prg-pl-2025"

var passed := 0
var failed := 0


func _real_data_path() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--real-data="):
			return argument.trim_prefix("--real-data=")
	return DATA


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func _initialize() -> void:
	quit(1)
	var fixture := Fixture.new()
	var renderer := Renderer.new()
	var ok := integration(fixture, renderer) if "--real" in OS.get_cmdline_user_args() else synthetic(fixture, renderer)
	check(ok, "suite completed")
	_test_small_fill_batches()
	renderer.free()
	fixture.cleanup()
	print("Render tests: %d passed, %d failed" % [passed, failed])
	if failed == 0:
		quit(0)


func _test_small_fill_batches() -> void:
	var view := View.new()
	var components := []
	for left in [10.0, 20.0, 600.0]:
		components.append([{"origin": Vector2.ZERO,
			"vertices": PackedVector2Array([Vector2(left, 1), Vector2(left + 1, 1), Vector2(left, 2)]),
			"indices": PackedInt32Array([0, 1, 2])}])
	check(view.build("islands", components, Color.WHITE) == OK and view.get_child_count() == 2,
		"nearby islands share a draw call while distant islands retain separate culling bounds")
	if view.get_child_count() == 2:
		var mesh: ArrayMesh = view.get_child(0).mesh
		var arrays := mesh.surface_get_arrays(0)
		check(arrays[Mesh.ARRAY_VERTEX] == PackedVector2Array([
			Vector2(10, 1), Vector2(11, 1), Vector2(10, 2),
			Vector2(20, 1), Vector2(21, 1), Vector2(20, 2)])
			and arrays[Mesh.ARRAY_INDEX] == PackedInt32Array([0, 1, 2, 3, 4, 5]),
			"batched fills preserve the vertices and remap triangle indices")
	view.free()


func synthetic(f: Fixture, renderer: Renderer) -> bool:
	if f.setup() != OK:
		return false
	check(f.meshes.load_from_directory(f.directory, f.data) != OK, "missing mesh")
	check(f.load_mesh(f.source) == OK, "valid fixture")
	var saved := f.meshes.get_region_mesh_data(Fixture.ID)
	check(saved.size() == 2, "independent components")
	check(f.load_mesh("{") != OK, "invalid JSON")
	for defect in ["schema", "archive", "date", "geometry", "dataset", "scale", "bounds",
			"missing", "duplicate", "missing part", "duplicate part", "coordinate", "odd",
			"negative", "fractional", "overflow", "incomplete", "empty", "reversed", "batch"]:
		var bad := f.source.duplicate(true)
		var parts: Array = bad.regions[0].components
		var first: Dictionary = parts[0]
		match defect:
			"schema": bad.mesh_schema_version = 2
			"archive": bad.source_archive_sha256 = "b".repeat(64)
			"date": bad.geometry_snapshot_date = "2024-01-01"
			"geometry": bad.source_geometry_sha256 = "0".repeat(64)
			"dataset": bad.dataset_id = "other"
			"scale": bad.meters_per_map_unit = 1
			"bounds": bad.map_bounds[2] = 9
			"missing": bad.regions.clear()
			"duplicate": bad.regions.append(bad.regions[0])
			"missing part": parts.pop_back()
			"duplicate part": parts[1].component_index = 0
			"coordinate": first.vertices[0] = "nan"
			"odd": first.vertices.pop_back()
			"negative": first.indices[0] = -1
			"fractional": first.indices[0] = 0.25
			"overflow": first.indices[0] = 8
			"incomplete": first.indices.pop_back()
			"empty": first.indices.clear()
			"reversed": first.indices = [0,5,1]
			"batch": first.batches = [{"origin": [1], "index_count": 24}]
		check(f.load_mesh(bad) != OK and f.meshes.get_region_mesh_data(Fixture.ID) == saved, defect)
	f._write("map_geometry.json", "{}")
	check(f.load_mesh(f.source) != OK, "disk hash changed")
	check(renderer.build(f.data, f.meshes) == OK, "build after failure")
	var country_id := str(f.data.get_catalog().get_region(Fixture.ID).country_id)
	renderer.set_alliance_country_ids([country_id])
	check(renderer.get_alliance_country_ids() == [country_id]
		and renderer.is_alliance_overlay_visible(),
		"active treaty members receive a separate alliance outline layer")
	renderer.set_lod_zoom(24.0)
	check(renderer.is_alliance_overlay_visible(),
		"alliance outlines remain visible when the map changes administrative detail level")
	renderer.set_alliance_country_ids([])
	check(not renderer.is_alliance_overlay_visible(),
		"expired or absent treaties remove their alliance outline")
	for zoom in [1.0, 4.0, 8.0, 24.0]:
		renderer.set_lod_zoom(zoom)
		check(renderer.find_child("ADM2BorderLOD", true, false) == null,
			"county borders are absent at zoom %sx" % zoom)
	renderer.set_lod_zoom(1.0)
	var view := renderer.get_region(Fixture.ID)
	if view == null:
		return false
	var player_country_id := str(f.data.get_catalog().get_region(Fixture.ID).country_id)
	renderer.set_lod_zoom(3.2)
	renderer.set_player_country_id(player_country_id)
	var administrative_color: Color = view.get_base_fill_color()
	var fill_mesh: Mesh = view.get_child(0).mesh
	var country_border_count: int = renderer.get_country_border_segment_count()
	var border_layer: Node = renderer._country_border_layer
	var administrative_meshes: Dictionary = {}
	for border_country_id in renderer._administrative_border_layers:
		var group: Node2D = renderer._administrative_border_layers[border_country_id]
		administrative_meshes[border_country_id] = (group.get_child(0) as MeshInstance2D).mesh
	renderer.set_player_country_id("")
	check(view.get_base_fill_color() != administrative_color
		and view.get_child(0).mesh == fill_mesh
		and renderer.get_country_border_segment_count() == country_border_count
		and border_layer.get_segment_count() == country_border_count,
		"country palette changes update region style without rebuilding border or fill geometry")
	for border_country_id in administrative_meshes:
		var group: Node2D = renderer._administrative_border_layers[border_country_id]
		check((group.get_child(0) as MeshInstance2D).mesh == administrative_meshes[border_country_id],
			"country palette changes reuse ADM1 border meshes for " + str(border_country_id))
	renderer.set_player_country_id(player_country_id)
	check(view.get_region_id() == Fixture.ID and view.get_child_count() == 2, "region identity")
	var instance: MeshInstance2D = view.get_child(0)
	var mesh := instance.mesh
	check(mesh is ArrayMesh and mesh.surface_get_array_index_len(0) == 24, "indexed triangles")
	for size in [Vector2(1200, 600), Vector2(600, 1100)]:
		renderer.fit(size)
		check(renderer.scale.x == renderer.scale.y and renderer.scale.x > 0, "uniform")
		check((renderer.transform * Vector2(4, 2)).is_equal_approx(size/2), "center")
		check(renderer.position.x >= 23.99 and renderer.position.y >= 23.99, "margins")
	renderer.fit(Vector2.ZERO)
	check(not renderer.visible, "empty viewport")
	view.set_fill_color(Color.RED)
	check(instance.modulate == Color.RED and instance.mesh == mesh, "recolor and refit preserve mesh")
	check(renderer.build(f.data, Fixture.MeshData.new()) != OK and renderer.get_region(Fixture.ID) == view,
		"failed rebuild preserves view")
	var large := View.new()
	check(large.build("test", [[Fixture.large_buffer()]], Color.WHITE) == OK, "large buffer")
	check(large.get_child_count() == 1 and large.get_child(0).mesh.surface_get_array_index_len(0) == 65538,
		"32-bit indices and one node")
	large.free()
	return true


func integration(f: Fixture, renderer: Renderer) -> bool:
	var data_path := _real_data_path()
	if f.data.load_from_directory(data_path) != OK \
			or f.meshes.load_from_directory(data_path, f.data) != OK:
		printerr(f.data.get_last_error(), f.meshes.get_last_error())
		return false
	var context: ContextData
	if FileAccess.file_exists(data_path.path_join("map_context_meshes.json")):
		context = ContextData.new()
		check(context.load_from_directory(data_path, f.data) == OK,
			"offline context mesh matches active-map provenance: " + context.get_last_error())
	if renderer.build(f.data, f.meshes, context) != OK:
		return false
	check(f.data.get_catalog().get_region_ids_at_level("PL", 2).is_empty(),
		"no ADM2 in the real renderer catalog")
	var parts := 0
	var surfaces := 0
	var indices := 0
	check(f.meshes.get_region_ids() == f.data.get_region_ids(), "same IDs")
	var is_europe_composite: bool = f.data.get_metadata().get("composite_dataset_id", "") \
		== "prg-pl-2025+natural-earth-europe-5.1.1"
	if is_europe_composite:
		check(context != null and renderer.has_context_land(),
			"fresh Europe package builds a separate neutral context layer")
		check(renderer.get_camera_bounds().size.x > renderer.get_map_bounds().size.x
			and renderer.get_camera_bounds().size.y > renderer.get_map_bounds().size.y,
			"camera extent expands without changing active-map bounds")
		check(renderer.get_context_mesh_count() > 0 and renderer.get_context_mesh_count() <= 200
			and renderer.get_context_triangle_count() > 0,
			"context triangles batch into spatially culled meshes")
		var context_bounds_values: Array = context.get_metadata().get("context_bounds_map_units", [])
		var context_bounds := Rect2(Vector2(context_bounds_values[0], context_bounds_values[1]),
			Vector2(context_bounds_values[2], context_bounds_values[3]))
		var wide_camera := CameraState.new()
		wide_camera.configure(f.data.get_map_bounds(), Vector2(3440, 1440),
			CameraState.FIT_MARGIN, renderer.get_camera_bounds())
		wide_camera.set_fit_rect(Rect2(Vector2(320, 0), Vector2(2740, 1440)))
		check(context_bounds.encloses(wide_camera.get_visible_map_rect()),
			"context covers the wide-screen camera view with side panels open")
		var clip_boundary: Array = f.data.get_metadata().get(
			"country_geometry_clip_boundary_map_units", [])
		var clipping_segments := {}
		for point_index in range(clip_boundary.size() - 1):
			clipping_segments[_test_segment_key(Vector2(clip_boundary[point_index][0],
				clip_boundary[point_index][1]), Vector2(clip_boundary[point_index + 1][0],
				clip_boundary[point_index + 1][1]))] = true
		var country_border_layer: Node = renderer.get("_country_border_layer")
		var rendered_country_edges: Node = country_border_layer.get_node("CountryBorders")
		var synthetic_clip_edge_count := 0
		for border_mesh_instance in rendered_country_edges.get_children():
			var edge_vertices: PackedVector2Array = border_mesh_instance.mesh.surface_get_arrays(0)[
				Mesh.ARRAY_VERTEX]
			for edge_index in range(0, edge_vertices.size(), 2):
				if clipping_segments.has(_test_segment_key(edge_vertices[edge_index],
						edge_vertices[edge_index + 1])):
					synthetic_clip_edge_count += 1
		check(not clipping_segments.is_empty() and synthetic_clip_edge_count == 0,
			"country outlines omit all border segments on the active-geometry clip edge")
		print("Context render meshes: %d, vertices: %d, triangles: %d" % [
			renderer.get_context_mesh_count(), renderer.get_context_vertex_count(),
			renderer.get_context_triangle_count()])
	for id in f.meshes.get_region_ids():
		var view := renderer.get_region(id)
		check(view != null and view.get_region_id() == id, id)
		parts += f.meshes.get_region_mesh_data(id).size()
		for fill in view.get_children():
			surfaces += fill.mesh.get_surface_count()
			indices += fill.mesh.surface_get_array_index_len(0)
	if is_europe_composite:
		check(f.data.get_region_ids().size() == 200 and parts >= 200, "complete Europe composite map")
		check(renderer.get_region_ids().size() == 200 and not renderer.get_region_ids().has("CONTEXT"),
			"context land adds no selectable region ID")
		check(indices > 0 and surfaces < 1000, "Europe mesh indices, bounded nodes")
	else:
		check(f.meshes.get_region_ids().size() == 16 and parts == 18, "complete Poland map")
		check(indices > 0 and indices < 1243629 and surfaces < 1000, "Poland mesh indices, bounded nodes")
	var preserved_view := renderer.get_region("PL-ADM1-02")
	var preserved_mesh: Mesh = preserved_view.get_child(0).mesh
	for zoom in [4.0, 8.0, 16.0, 24.0]:
		renderer.set_lod_zoom(zoom)
		check(not renderer.is_country_view() and renderer.find_child("ADM2BorderLOD", true, false) == null
			and renderer.get_region("PL-ADM1-02") == preserved_view
			and preserved_view.get_child(0).mesh == preserved_mesh,
			"real zoom %sx preserves ADM1 and reuses its mesh" % zoom)
	renderer.set_lod_zoom(1.0)
	check(renderer.is_country_view(), "real direct return to ADM0 overview")
	print("Fill surfaces: ", surfaces, " triangles: ", indices / 3)
	return true


func _test_segment_key(start: Vector2, end: Vector2) -> String:
	var first := "%d,%d" % [roundi(start.x * 1000.0), roundi(start.y * 1000.0)]
	var second := "%d,%d" % [roundi(end.x * 1000.0), roundi(end.y * 1000.0)]
	var first_values := first.split(",")
	var second_values := second.split(",")
	var first_before := int(first_values[0]) < int(second_values[0]) \
		or int(first_values[0]) == int(second_values[0]) \
		and int(first_values[1]) <= int(second_values[1])
	return "%s|%s" % [first, second] if first_before else "%s|%s" % [second, first]
