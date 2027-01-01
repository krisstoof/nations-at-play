extends SceneTree

const LodState = preload("res://scripts/map/map_lod_state.gd")
const RegionStyle = preload("res://scripts/map/map_region_style.gd")
const CountryBorderLayer = preload("res://scripts/map/country_border_layer.gd")
const BorderTiles = preload("res://scripts/map/border_mesh_tiles.gd")
const SelectionOverlay = preload("res://scripts/map/region_selection_overlay.gd")

var passed := 0
var failed := 0


func _initialize() -> void:
	quit(1)
	_test_thresholds_and_hysteresis()
	_test_country_view_hysteresis()
	_test_administrative_region_styles()
	_test_direct_jumps()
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
	var entry_meters_per_pixel := 1200.0
	var exit_meters_per_pixel := entry_meters_per_pixel * LodState.COUNTRY_MPP_EXIT_RATIO
	check(is_equal_approx(exit_meters_per_pixel, 1416.0),
		"country-view exit starts 18 percent above the existing ADM1 entry scale")
	check(state.update_country_view_meters_per_pixel(entry_meters_per_pixel, entry_meters_per_pixel),
		"country view remains active at the ADM1 entry threshold")
	check(not state.update_country_view_meters_per_pixel(entry_meters_per_pixel - 0.1, entry_meters_per_pixel),
		"ADM1 becomes visible after crossing the existing entry threshold")
	for _iteration in 10:
		check(not state.update_country_view_meters_per_pixel(entry_meters_per_pixel - 1.0, entry_meters_per_pixel)
			and not state.update_country_view_meters_per_pixel(exit_meters_per_pixel - 1.0, entry_meters_per_pixel),
			"ten scale oscillations inside the hysteresis band keep ADM1 visible")
	check(state.update_country_view_meters_per_pixel(exit_meters_per_pixel, entry_meters_per_pixel),
		"country overview returns at the 18 percent m/px exit threshold")
	state.update_country_view_meters_per_pixel(entry_meters_per_pixel - 1.0, entry_meters_per_pixel)
	check(state.update_country_view_meters_per_pixel(exit_meters_per_pixel + 1.0, entry_meters_per_pixel),
		"direct zoom-out returns from ADM1 to the country overview")
	state.update_country_view_meters_per_pixel(entry_meters_per_pixel - 1.0, entry_meters_per_pixel)
	check(state.update_country_view_meters_per_pixel(exit_meters_per_pixel - 1.0,
		entry_meters_per_pixel, true), "restoring a saved view resolves the hysteresis band deterministically")
	check(state.update_country_view_meters_per_pixel(INF, entry_meters_per_pixel),
		"non-finite country scale preserves the current LOD")


func _test_administrative_region_styles() -> void:
	var region_ids: Array[String] = ["PL-A", "PL-B", "DE-A", "DE-B"]
	var country_by_region := {"PL-A": "PL", "PL-B": "PL", "DE-A": "DE", "DE-B": "DE"}
	var level_by_region := {"PL-A": 1, "PL-B": 1, "DE-A": 1, "DE-B": 1}
	var country_colors := {"PL": Color("d75a4a"), "DE": Color("5c8fbe")}
	var neighbors := {
		"PL-A": {"PL-B": true}, "PL-B": {"PL-A": true},
		"DE-A": {"DE-B": true}, "DE-B": {"DE-A": true},
	}
	var player_palette: Array[Color] = [Color("e44f3d"), Color("f1a340"), Color("78a950")]
	var poland_player: Dictionary = RegionStyle.build_administrative_colors(
		region_ids, country_by_region, level_by_region, country_colors, "PL", player_palette, neighbors)
	var germany_player: Dictionary = RegionStyle.build_administrative_colors(
		region_ids, country_by_region, level_by_region, country_colors, "DE", player_palette, neighbors)
	var foreign_de_a: Color = poland_player["DE-A"]
	var foreign_de_b: Color = poland_player["DE-B"]
	check(poland_player["PL-A"] == player_palette[0] and poland_player["PL-B"] == player_palette[1],
		"the player's ADM1 regions retain their full palette")
	check(germany_player["DE-A"] == player_palette[0] and germany_player["DE-B"] == player_palette[1],
		"changing the player country reverses which ADM1 regions keep the full palette")
	check(is_equal_approx(foreign_de_a.s, country_colors["DE"].s * 0.7)
		and is_equal_approx(foreign_de_b.s, country_colors["DE"].s * 0.7),
		"foreign ADM1 colors reduce the country base saturation by 30 percent")
	check(foreign_de_a != foreign_de_b,
		"adjacent foreign regions receive different, closely related muted shades")
	check(poland_player == RegionStyle.build_administrative_colors(
		region_ids, country_by_region, level_by_region, country_colors, "PL", player_palette, neighbors),
		"region colors are stable across rebuilds")
	var expected_muted := RegionStyle.foreign_region_color(country_colors["DE"], 0)
	check(foreign_de_a in RegionStyle.foreign_shade_colors(country_colors["DE"])
		and expected_muted.s < country_colors["DE"].s,
		"foreign shade choices remain muted variants of the same country color")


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
	var region_neighbors: Dictionary = layer.get_region_neighbors()
	check(region_neighbors.get("X-ADM1-01", {}).has("X-ADM1-02")
		and region_neighbors.get("X-ADM1-02", {}).has("X-ADM1-01"),
		"same-country ADM1 adjacency is cached once for deterministic regional styling")
	var interior_vertices: PackedVector2Array = layer.get_administrative_vertices_by_country().get(
		"X", PackedVector2Array())
	check(interior_vertices.size() == 2 and is_equal_approx(interior_vertices[0].x, 1.0)
		and is_equal_approx(interior_vertices[1].x, 1.0),
		"ADM1 interior geometry is separated from stronger country borders")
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
	_test_official_polish_outline_replaces_duplicate_edges()


func _test_official_polish_outline_replaces_duplicate_edges() -> void:
	var regions: Array[Dictionary] = [
		{"region_id": "PL-ADM1-A", "country_id": "PL", "polygons": [
			{"exterior": [[0, 0], [0, 2], [1, 2], [1, 0], [0, 0]], "holes": []}]},
		{"region_id": "PL-ADM1-B", "country_id": "PL", "polygons": [
			{"exterior": [[1, 0], [1, 2], [2, 2], [2, 0], [1, 0]], "holes": []}]},
		{"region_id": "DE-ADM0", "country_id": "DE", "polygons": [
			{"exterior": [[2, 0], [2, 2], [3, 2], [3, 0], [2, 0]], "holes": []}]},
	]
	var outlines := {
		"country": PackedVector2Array([Vector2(0, 0), Vector2(0, 2),
			Vector2(0, 2), Vector2(2, 2), Vector2(2, 2), Vector2(2, 0),
			Vector2(2, 0), Vector2(0, 0)]),
		"administrative": PackedVector2Array([Vector2(1, 0), Vector2(1, 2)]),
		"neighbors": {"DE": true},
	}
	var layer := CountryBorderLayer.new()
	root.add_child(layer)
	check(layer.build_from_regions(regions, PackedVector2Array(), outlines) == OK,
		"official Polish national and administrative outlines build with foreign borders")
	var region_neighbors: Dictionary = layer.get_region_neighbors()
	var administrative: PackedVector2Array = layer.get_administrative_vertices_by_country().get(
		"PL", PackedVector2Array())
	check(region_neighbors.get("PL-ADM1-A", {}).has("PL-ADM1-B")
		and administrative == outlines.administrative,
		"official outlines replace geometry without losing ADM1 adjacency")
	var border_mesh := (layer.get_node("CountryBorders").get_child(0) as MeshInstance2D).mesh
	var vertices: PackedVector2Array = border_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var shared_edge_count := 0
	for index in range(0, vertices.size(), 2):
		if is_equal_approx(vertices[index].x, 2.0) and is_equal_approx(vertices[index + 1].x, 2.0):
			shared_edge_count += 1
	check(shared_edge_count == 1,
		"the PL-DE national border is emitted once when the official PL outline replaces raw edges")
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
	var incremental_state := BorderTiles.create_incremental(points, Color.WHITE)
	var incremental_steps := 0
	var complete := false
	while not complete and incremental_steps < 20:
		complete = BorderTiles.process_incremental(incremental_state, 2)
		incremental_steps += 1
	var incremental_group: Node2D = incremental_state.group
	var incremental_edges := {}
	for child in incremental_group.get_children():
		var vertices: PackedVector2Array = child.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for index in range(0, vertices.size(), 2):
			incremental_edges["%s>%s" % [vertices[index], vertices[index + 1]]] = true
	var source_edges := {}
	for index in range(0, points.size(), 2):
		source_edges["%s>%s" % [points[index], points[index + 1]]] = true
	check(complete and incremental_steps > 1 and incremental_edges == source_edges,
		"incremental border uploads preserve every edge across multiple bounded steps")
	incremental_group.free()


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
