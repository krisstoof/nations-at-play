extends SceneTree

const LodState = preload("res://scripts/map/map_lod_state.gd")
const BorderLayer = preload("res://scripts/map/adm2_border_layer.gd")
const CountryBorderLayer = preload("res://scripts/map/country_border_layer.gd")
const BorderTiles = preload("res://scripts/map/border_mesh_tiles.gd")
const SelectionOverlay = preload("res://scripts/map/region_selection_overlay.gd")

var passed := 0
var failed := 0


func _initialize() -> void:
	quit(1)
	_test_thresholds_and_hysteresis()
	_test_country_view_hysteresis()
	_test_direct_jumps()
	_test_single_cached_render_variant()
	_test_country_border_suppression()
	_test_border_tiles_preserve_edges()
	_test_selection_outline_cache()
	print("Map LOD tests: %d passed, %d failed" % [passed, failed])
	if failed == 0:
		quit(0)


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func _test_thresholds_and_hysteresis() -> void:
	var state := LodState.new()
	for sample in [[1.0, 0], [2.0, 0], [3.5, 0], [3.99, 0], [4.0, 1],
			[6.0, 1], [7.0, 1], [7.99, 1], [8.0, 2], [12.0, 2], [16.0, 2]]:
		check(state.update_zoom(sample[0]) == sample[1], "LOD threshold %sx -> %d" % sample)
	state.update_zoom(4.0)
	check(state.update_zoom(3.75) == 1, "LOD1 hysteresis band below entry")
	check(state.update_zoom(3.49) == 0, "LOD0 exit threshold")
	state.update_zoom(8.0)
	check(state.update_zoom(7.5) == 2, "LOD2 hysteresis band below entry")
	check(state.update_zoom(6.99) == 1, "LOD1 return threshold")
	check(state.update_zoom(3.0) == 0, "LOD2 directly returns to LOD0")
	check(state.update_zoom(NAN) == 0, "non-finite zoom preserves current LOD")


func _test_direct_jumps() -> void:
	var state := LodState.new()
	check(state.update_zoom(16.0) == 2, "direct 1x to 16x activates LOD2")
	check(state.update_zoom(1.0) == 0, "direct 16x to 1x returns to LOD0")


func _test_country_view_hysteresis() -> void:
	var state := LodState.new()
	check(state.country_view, "country view is the initial overview level")
	check(state.update_country_view(2.85), "country view remains active at the zoom-out threshold")
	check(state.update_country_view(3.0), "country view remains active within the hysteresis band")
	check(state.update_country_view(3.15), "country view remains active at its zoom-in threshold")
	check(not state.update_country_view(3.16), "ADM1 becomes visible above the country-view threshold")
	check(not state.update_country_view(3.0), "ADM1 remains visible within the return hysteresis band")
	check(state.update_country_view(2.85), "country overview returns at its zoom-out threshold")
	state.update_country_view(3.16)
	check(state.update_country_view(1.0), "direct zoom-out returns from ADM1 to country view")
	check(state.update_country_view(NAN), "non-finite country zoom preserves the current level")


func _test_single_cached_render_variant() -> void:
	var layer := BorderLayer.new()
	root.add_child(layer)
	var lod1 := PackedVector2Array([Vector2(1, 0), Vector2(1, 2)])
	var lod2 := PackedVector2Array([Vector2(1, 0), Vector2(1, 1), Vector2(1, 1), Vector2(1, 2)])
	check(layer.build_from_vertices(lod1, lod2) == OK, "build both border buffers once")
	var mesh1 := layer.get_mesh(1)
	var mesh2 := layer.get_mesh(2)
	check(mesh1 != null and mesh2 != null and mesh1.get_surface_count() == 1
		and mesh2.get_surface_count() == 1, "cache ArrayMesh resources per LOD")
	layer.set_active_lod(1)
	check(layer.get_active_lod() == 1 and layer.is_lod_visible(1) and not layer.is_lod_visible(2),
		"only LOD1 is rendered")
	layer.set_active_lod(2)
	check(layer.get_active_lod() == 2 and not layer.is_lod_visible(1) and layer.is_lod_visible(2),
		"only LOD2 is rendered")
	check(layer.get_mesh(1) == mesh1 and layer.get_mesh(2) == mesh2,
		"switching LOD preserves the existing ArrayMesh objects")
	layer.set_active_lod(0)
	check(not layer.is_lod_visible(1) and not layer.is_lod_visible(2), "LOD0 hides county borders")
	layer.free()


func _test_country_border_suppression() -> void:
	var regions: Array[Dictionary] = [
		{"region_id": "X-ADM1-01", "country_id": "X", "polygons": [
			{"exterior": [[0, 0], [0, 1], [1, 1], [1, 0], [0, 0]], "holes": []}]},
		{"region_id": "X-ADM1-02", "country_id": "X", "polygons": [
			{"exterior": [[1, 0], [1, 1], [2, 1], [2, 0], [1, 0]], "holes": []}]},
		{"region_id": "Y-ADM0", "country_id": "Y", "polygons": [
			{"exterior": [[2, 0], [2, 1], [3, 1], [3, 0], [2, 0]], "holes": []}]},
	]
	var layer := CountryBorderLayer.new()
	root.add_child(layer)
	var clip_boundary := PackedVector2Array([Vector2(0, 0), Vector2(0, 1)])
	check(layer.build_from_regions(regions, clip_boundary) == OK,
		"country borders build from existing rings and active clipping metadata")
	var neighbors: Dictionary = layer.get_country_neighbors()
	check(neighbors.get("X", {}).has("Y") and neighbors.get("Y", {}).has("X"),
		"country boundary data exposes symmetric adjacency for map colors")
	layer.set_selected_country_id("X")
	var selection_border := layer.get_node("CountrySelectionBorder") as MeshInstance2D
	check(selection_border.visible and selection_border.mesh != null,
		"country selection displays its prepared ADM0 outline")
	check(layer.has_cached_selection_country("X"),
		"country selection meshes are cached during map construction")
	var x_selection_mesh := selection_border.mesh
	layer.set_selected_country_id("Y")
	var y_selection_mesh := selection_border.mesh
	layer.set_selected_country_id("X")
	check(selection_border.mesh == x_selection_mesh and y_selection_mesh != x_selection_mesh,
		"switching countries reuses each cached selection mesh")
	layer.set_selected_country_id("")
	check(not selection_border.visible, "clearing country selection hides its outline")
	layer.set_selected_country_id("X")
	check(selection_border.mesh == x_selection_mesh and selection_border.visible,
		"reselecting a country reuses its prepared mesh")
	var mesh := (layer.get_node("CountryBorders").get_child(0) as MeshInstance2D).mesh
	check(mesh != null and layer.get_segment_count() == 8,
		"same-country edges and artificial clipped edges are removed; country edges are deduplicated")
	if mesh != null:
		var vertices: PackedVector2Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var internal_border_count := 0
		var country_border_count := 0
		var clipped_edge_count := 0
		for index in range(0, vertices.size(), 2):
			var a := vertices[index]
			var b := vertices[index + 1]
			if is_equal_approx(a.x, 1.0) and is_equal_approx(b.x, 1.0):
				internal_border_count += 1
			if is_equal_approx(a.x, 2.0) and is_equal_approx(b.x, 2.0):
				country_border_count += 1
			if is_equal_approx(a.x, 0.0) and is_equal_approx(b.x, 0.0):
				clipped_edge_count += 1
		check(internal_border_count == 0 and country_border_count == 1 and clipped_edge_count == 0,
			"overview keeps shared country borders but omits the active-map clipping edge")
	layer.free()


func _test_border_tiles_preserve_edges() -> void:
	var points := PackedVector2Array([Vector2(1, 0), Vector2(2, 0),
		Vector2(1000, 0), Vector2(1100, 0), Vector2(-2100, 0), Vector2(-2090, 0)])
	var group := BorderTiles.build(points, Color.WHITE)
	check(group != null and group.get_child_count() == 3,
		"distant border edges use independently culled mesh tiles")
	if group == null:
		return
	var reconstructed := PackedVector2Array()
	for child in group.get_children():
		reconstructed.append_array(child.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	check(reconstructed == points, "tile partition preserves endpoints of every edge, including tile crossings")
	group.free()


func _test_selection_outline_cache() -> void:
	var overlay := SelectionOverlay.new()
	var rings: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 3), Vector2(0, 3), Vector2(0, 0)])
	]
	check(overlay.cache_outline("ADM0-X", rings), "country selection outline is prepared")
	var cached_mesh := overlay.get_outline_mesh("ADM0-X", rings)
	check(cached_mesh != null and overlay.get_mesh_build_count() == 1,
		"using a prepared country outline does not rebuild its mesh")
	overlay.free()
