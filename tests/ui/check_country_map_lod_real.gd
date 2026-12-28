extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const MapMode = preload("res://scripts/map/modes/map_mode_controller.gd")
const MapLabelStyle = preload("res://scripts/map/map_label_style.gd")
const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const PopulationChange = preload("res://scripts/map/modes/population_change_map_mode.gd")
const DATA_DIRECTORY := "res://data/generated/europe-game-5.1.1-prg-2025"
const CAPTURE_DIRECTORY := "res://artifacts/pr-151-coastal-map"

var passed := 0
var failed := 0
var data_directory := DATA_DIRECTORY
var capture_directory := CAPTURE_DIRECTORY
var coastal_baseline := false
var coastal_only := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--map-data-dir="):
			data_directory = argument.trim_prefix("--map-data-dir=")
		elif argument == "--coast-baseline":
			coastal_baseline = true
		elif argument == "--coast-only":
			coastal_only = true
	if coastal_baseline:
		capture_directory = CAPTURE_DIRECTORY.path_join("before")
	else:
		capture_directory = CAPTURE_DIRECTORY.path_join("after")
	var headless := DisplayServer.get_name() == "headless"
	if not headless:
		var capture_path := ProjectSettings.globalize_path(capture_directory)
		check(DirAccess.make_dir_recursive_absolute(capture_path) == OK,
			"country LOD evidence directory is ready")
	var test_viewport := SubViewport.new()
	test_viewport.size = Vector2i(1600, 900)
	test_viewport.handle_input_locally = true
	test_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED \
		if headless else SubViewport.UPDATE_ALWAYS
	root.add_child(test_viewport)
	var main: Control = MainScene.instantiate()
	main.data_directory = data_directory
	test_viewport.add_child(main)
	for _frame in 5:
		await process_frame
	check(main._data_initialized, "verified European composite data initialize the main scene")
	if not main._data_initialized:
		main.queue_free()
		test_viewport.queue_free()
		await process_frame
		_finish()
		return
	if coastal_only:
		for size in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
			test_viewport.size = size
			await process_frame
			await _test_polish_coastal_hit_testing(main, test_viewport, size)
		main.queue_free()
		test_viewport.queue_free()
		await process_frame
		_finish()
		return
	for size in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		print("Country LOD UI validation at %dx%d" % [size.x, size.y])
		main.selection_controller.get_selection_state().clear()
		var placement_builds: int = main.map_label_layer._country_map_placement_build_count
		test_viewport.size = size
		for _frame in 3:
			await process_frame
		await _set_view(main, main.renderer.get_map_bounds().get_center(), 1.0)
		check(main.map_label_layer._country_map_placement_build_count == placement_builds,
			"changing to %dx%d reuses the map-space country cache" % [size.x, size.y])
		await _test_polish_coastal_hit_testing(main, test_viewport, size)
		main.selection_controller.get_selection_state().clear()
		await _set_view(main, main.renderer.get_map_bounds().get_center(), 1.0)
		_test_country_overview(main, size)
		await _capture_country_name_comparison(main, test_viewport, size)
		await _test_country_label_zoom_sweep(main, size)
		await _test_country_label_reappears_after_pan(main)
		await _set_view(main, main.renderer.get_map_bounds().get_center(), 1.0)
		if not headless:
			await _capture(test_viewport, "country-overview-%dx%d.png" % [size.x, size.y])
		await _set_view(main, main.renderer.get_map_bounds().get_center(), 3.0)
		_test_country_level_at_3x(main)
		if not headless:
			await _capture(test_viewport, "country-level-3x-%dx%d.png" % [size.x, size.y])
		await _test_country_label_font_during_motion(main)
		await _set_view(main, main.renderer.get_map_bounds().get_center(), 3.2)
		_test_country_to_adm1_transition(main)
		var poland_view = main.renderer.get_region("PL-ADM1-14")
		await _set_view(main, poland_view.get_interior_anchor(), 3.2)
		_test_region_view(main)
		await _test_adm2_zoom_levels(main)
		await _set_view(main, poland_view.get_interior_anchor(), 3.2)
		main.camera.click_requested.emit(main.camera.map_to_screen(poland_view.get_interior_anchor()))
		await process_frame
		check(main.selection_controller.get_selected_region_id() == "PL-ADM1-14",
			"province click selects the matching ADM1 region")
		check(main.region_info_controller.is_open(), "province selection keeps its information panel available")
		if not headless:
			await _capture(test_viewport, "poland-adm1-%dx%d.png" % [size.x, size.y])
		await _set_view(main, poland_view.get_interior_anchor(), 3.6)
		_test_region_labels_stay_inside_adm1(main, true)
		if not headless:
			await _capture(test_viewport, "poland-adm1-3.6x-%dx%d.png" % [size.x, size.y])
		await _set_view(main, main.renderer.get_map_bounds().get_center(), 1.0)
		var selection_outline = main.renderer.get_selection_overlay().get_node("SelectionOutline") as MeshInstance2D
		check(main.selection_controller.get_selected_region_id() == "PL-ADM1-14"
			and not poland_view.is_selected() and not main.renderer.get_selection_overlay().visible,
			"country overview hides the selected province outline while preserving its selection")
		check(selection_outline != null and selection_outline.mesh != null and selection_outline.visible,
			"hidden province selection keeps its cached outline mesh")
		await _set_view(main, poland_view.get_interior_anchor(), 3.2)
		check(main.selection_controller.get_selected_region_id() == "PL-ADM1-14"
			and poland_view.is_selected() and main.renderer.get_selection_overlay().visible,
			"zooming back restores the preserved province selection")
		check(selection_outline != null and selection_outline.mesh != null and selection_outline.visible,
			"zooming back displays the preserved province outline mesh")
		await _test_city_labels_at_close_zoom(main, size)
		if not headless:
			await _capture(test_viewport, "close-city-labels-%dx%d.png" % [size.x, size.y])
		if size == Vector2i(1600, 900):
			await _test_country_click_and_analytics(main, test_viewport)
	main.queue_free()
	test_viewport.queue_free()
	await process_frame
	_finish()


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func _test_country_overview(main: Control, size: Vector2i) -> void:
	var catalog = main.simulation_engine._catalog
	check(main.renderer.is_country_view(), "country LOD is active at 1x")
	check(main.renderer._country_border_layer.visible and not main.renderer._administrative_borders.visible,
		"country overview shows ADM0 borders and hides ADM1/ADM2 borders")
	check(main.renderer.get_country_border_segment_count() > 0,
		"country borders use the loaded administrative geometries")
	check(main.renderer.get_active_adm2_lod() == 0, "county boundaries stay hidden at country zoom")
	var province_ids: Array[String] = []
	var country_feature_count := 0
	for region_id in main.renderer.get_region_ids():
		var region = catalog.get_region(region_id)
		if region.admin_level == 1 and region.country_id == "PL":
			province_ids.append(region_id)
		if region.admin_level == 0:
			country_feature_count += 1
	check(province_ids.size() == 16, "country overview keeps the same 16 Polish simulation regions")
	var country_fill: Color = main.renderer.get_country_fill_color("PL")
	var uniform_poland := true
	for region_id in province_ids:
		uniform_poland = uniform_poland and main.renderer.get_region(region_id).get_base_fill_color() == country_fill
	check(uniform_poland, "political map draws Poland as one uniform country fill")
	check(main.renderer.get_region("ADM0-DE").get_base_fill_color()
		== main.renderer.get_country_fill_color("DE")
		and main.renderer.get_country_fill_color("DE") != country_fill,
		"country fills use distinct stable colors")
	var restrained_country_colors := true
	for country_id in main.renderer._country_fill_colors:
		var color: Color = main.renderer.get_country_fill_color(str(country_id))
		var highest_channel := maxf(color.r, maxf(color.g, color.b))
		var lowest_channel := minf(color.r, minf(color.g, color.b))
		restrained_country_colors = restrained_country_colors and highest_channel <= 0.80 \
			and highest_channel - lowest_channel <= 0.25
	check(restrained_country_colors,
		"country fills use a restrained political palette with soft, balanced channels")
	var adjacency: Dictionary = main.renderer._country_border_layer.get_country_neighbors()
	var minimum_neighbor_color_distance := INF
	var neighbor_pair_count := 0
	for country_id in adjacency:
		for neighbor_id in adjacency[country_id]:
			var first_color: Color = main.renderer.get_country_fill_color(str(country_id))
			var second_color: Color = main.renderer.get_country_fill_color(str(neighbor_id))
			var distance := Vector3(first_color.r, first_color.g, first_color.b).distance_to(
				Vector3(second_color.r, second_color.g, second_color.b))
			minimum_neighbor_color_distance = minf(minimum_neighbor_color_distance, distance)
			neighbor_pair_count += 1
	check(neighbor_pair_count > 0 and minimum_neighbor_color_distance >= 0.2,
		"adjacent country fills keep a visible contrast (minimum RGB distance %.3f)" % minimum_neighbor_color_distance)
	var country_labels: Array[Dictionary] = main.map_label_layer._definitions.filter(
		func(row: Dictionary) -> bool: return row.kind == "country")
	check(country_labels.size() == country_feature_count + 1,
		"country names come from all rendered ADM0 definitions plus Poland")
	var germany_label = main.map_label_layer._labels.get("DE:country")
	var catalog_germany = catalog.get_country("DE")
	check(germany_label != null and catalog_germany != null and germany_label.text == "Niemcy"
		and germany_label.text == catalog_germany.name,
		"political map and country catalog use the same Polish display name")
	var visible: Array[String] = main.map_label_layer.get_visible_label_ids()
	var visible_country_count := visible.filter(func(id: String) -> bool:
		return id.ends_with(":country")).size()
	var contained_country_labels := true
	var hidden_country_count := 0
	var outside_country_ids: Array[String] = []
	for definition in country_labels:
		if not visible.has(definition.id):
			hidden_country_count += 1
			continue
		var contained: bool = main.map_label_layer._country_contains_rect(
			main.map_label_layer.get_label_rect(definition.id), str(definition.country_id))
		contained_country_labels = contained_country_labels and contained
		if not contained:
			outside_country_ids.append(str(definition.id))
	check(contained_country_labels and visible_country_count > 0,
		"every visible country name stays inside its own border at %dx%d (outside=%s)" % [
		size.x, size.y, ", ".join(outside_country_ids.map(func(id: String) -> String:
			return "%s:%s" % [id, str(main.map_label_layer.get_label_rect(id))]))])
	check(hidden_country_count > 0,
		"country names hide when a small country cannot fit text inside its borders")
	var visible_country_ids: Array[String] = visible.filter(func(id: String) -> bool:
		return id.ends_with(":country"))
	check(visible.has("PL:country") and visible.has("RU:country"),
		"large country labels remain readable at the European overview (PL=%s, RU=%s; visible=%s)" % [
		str(visible.has("PL:country")), str(visible.has("RU:country")), ", ".join(visible_country_ids)])
	main.apply_user_preferences({"map": {"labels": false}})
	check(not main.map_label_layer.visible, "map-label setting hides the full label layer")
	main.apply_user_preferences({"map": {"labels": true}})
	check(main.map_label_layer.visible and main.map_label_layer.get_visible_label_ids().has("PL:country"),
		"re-enabling map labels restores the Polish label at maximum zoom-out")
	var missing_large_country_labels: Array[String] = []
	for country_id in ["ES", "FR", "PL", "RU", "UA"]:
		if not visible.has(country_id + ":country"):
			missing_large_country_labels.append(country_id)
	check(missing_large_country_labels.is_empty(),
		"large country names stay visible at %dx%d (missing=%s; visible=%s)" % [
		size.x, size.y, ", ".join(missing_large_country_labels), ", ".join(visible_country_ids)])
	var no_admin_detail_labels := true
	for definition in main.map_label_layer._definitions:
		if definition.kind == "region" or (definition.kind == "city"
				and not MapLabelStyle.is_capital(str(definition.get("role", "")))):
			no_admin_detail_labels = no_admin_detail_labels and not visible.has(definition.id)
	check(no_admin_detail_labels, "country overview hides province and non-capital city labels")
	_check_label_collisions(main, "country overview %dx%d" % [size.x, size.y])


func _test_country_to_adm1_transition(main: Control) -> void:
	check(not main.renderer.is_country_view(), "zooming above 3x country LOD restores ADM1 geometry")
	check(main.renderer._administrative_borders.visible and not main.renderer._country_border_layer.visible,
		"ADM1 transition restores lower-level boundaries")
	check(main.map_change_overlay.visible, "regional change markers return with ADM1")


func _test_country_level_at_3x(main: Control) -> void:
	check(main.renderer.is_country_view(), "3x zoom keeps the map at country level")
	check(main.renderer._country_border_layer.visible
		and not main.renderer._administrative_borders.visible,
		"3x country-level view hides ADM1 and shows national borders")
	var visible_ids: Array[String] = main.map_label_layer.get_visible_label_ids()
	var no_adm1_labels := true
	for definition in main.map_label_layer._definitions:
		if definition.kind == "region" or (definition.kind == "city"
				and not MapLabelStyle.is_capital(str(definition.get("role", "")))):
			no_adm1_labels = no_adm1_labels and not visible_ids.has(definition.id)
	check(no_adm1_labels, "3x country-level view hides administrative and non-capital city labels")
	var visible_country_labels := 0
	for country_id in ["DE", "CZ", "SK", "LT", "UA"]:
		if visible_ids.has(country_id + ":country"):
			visible_country_labels += 1
	check(visible_country_labels > 0, "3x country-level view shows country names")


func _test_country_label_font_during_motion(main: Control) -> void:
	var layer: MapLabelLayer = main.map_label_layer
	var id := "PL:country"
	var label: Label = layer._labels[id]
	var definition: Dictionary = layer._definitions_by_id[id]
	var center := Vector2(definition.map_position[0], definition.map_position[1])
	await _set_view(main, center, 3.0)
	var expected := MapLabelStyle.font_size("country", definition, 3.0)
	var ui_scale: Vector2 = main.camera.get_global_transform_with_canvas().get_scale()
	check(label.is_visible_in_tree() and label.text == "Polska"
		and label.get_theme_font_size("font_size") == expected
		and label.get_global_transform_with_canvas().get_scale().is_equal_approx(ui_scale),
		"Polska renders with the preferred %d px font at 3x" % expected)

	var solves := layer._layout_refresh_count
	var builds := layer._country_map_placement_build_count
	var geometry_checks := layer._geometry_check_count
	var font_matches := true
	var stayed_visible := true
	for index in 81:
		var offset := mini(index, 80 - index)
		var zoom := 3.0 + float(offset) * 0.015
		var state = main.camera.camera_state
		main.camera.restore_view(main.camera.size * 0.5 - center * state.base_scale * zoom, zoom)
		main.camera.pan_by(Vector2(2.0, -1.0))
		stayed_visible = stayed_visible and label.is_visible_in_tree()
		font_matches = font_matches and label.get_theme_font_size("font_size") \
			== MapLabelStyle.font_size("country", definition, zoom)
	check(stayed_visible and font_matches,
		"Polska stays visible and uses the expected font throughout both zoom directions")
	check(layer._layout_refresh_count == solves
		and layer._country_map_placement_build_count == builds
		and layer._geometry_check_count == geometry_checks,
		"continuous zoom and pan use cached geometry and skip full layout")
	var layout_wait_deadline := Time.get_ticks_msec() + 750
	while layer._layout_refresh_count == solves and Time.get_ticks_msec() < layout_wait_deadline:
		await process_frame
	check(layer._layout_refresh_count == solves + 1
		and layer._country_map_placement_build_count == builds,
		"only one layout runs after motion settles and reuses the placements")
	var germany: Dictionary = layer._definitions_by_id["DE:country"]
	await _set_view(main, Vector2(germany.map_position[0], germany.map_position[1]), 3.0)
	var germany_label: Label = layer._labels["DE:country"]
	check(germany_label.is_visible_in_tree() and germany_label.text == "Niemcy"
		and germany_label.get_theme_font_size("font_size") == MapLabelStyle.font_size("country", germany, 3.0)
		and germany_label.get_global_transform_with_canvas().get_scale().is_equal_approx(ui_scale),
		"Niemcy renders with the preferred font at 3x")

	await _set_view(main, center, 3.0)
	var camera_state = main.camera.camera_state
	var scroll_solves := layer._layout_refresh_count
	var scroll_builds := layer._country_map_placement_build_count
	var scroll_geometry_checks := layer._geometry_check_count
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.factor = 1.0
	wheel.position = main.camera.size * 0.5
	var scroll_start_zoom: float = camera_state.zoom
	main.camera._gui_input(wheel)
	var scroll_target_zoom: float = camera_state.target_zoom
	var scroll_font_matches := true
	var visible_font_checks := 0
	var scroll_frames := 0
	var scroll_animation_deadline := Time.get_ticks_msec() + 1500
	while camera_state.is_animating() and scroll_frames < 1200 \
		and Time.get_ticks_msec() < scroll_animation_deadline:
		await process_frame
		scroll_frames += 1
		if label.is_visible_in_tree():
			visible_font_checks += 1
			var available_sizes := layer._country_font_sizes(definition, camera_state.zoom)
			scroll_font_matches = scroll_font_matches and available_sizes.has(
				label.get_theme_font_size("font_size"))
	check(scroll_target_zoom < scroll_start_zoom and camera_state.zoom == scroll_target_zoom
		and scroll_frames > 2,
		"mouse-wheel zoom out interpolates smoothly over multiple rendered frames")
	check(visible_font_checks > 0 and scroll_font_matches,
		"country label font follows the live zoom during mouse-wheel animation")
	var scroll_layout_deadline := Time.get_ticks_msec() + 750
	while layer._layout_refresh_count == scroll_solves \
		and Time.get_ticks_msec() < scroll_layout_deadline:
		await process_frame
	check(layer._layout_refresh_count == scroll_solves + 1
		and layer._country_map_placement_build_count == scroll_builds
		and layer._geometry_check_count <= scroll_geometry_checks + 1,
		"mouse-wheel zoom settles with one layout and reuses cached placements")


func _capture_country_name_comparison(main: Control, viewport: SubViewport, size: Vector2i) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var source_file := FileAccess.open("res://data/generated/europe-5.1.1/countries.json", FileAccess.READ)
	if source_file == null:
		check(false, "Natural Earth country source names are available for comparison captures")
		return
	var source_rows: Variant = JSON.parse_string(source_file.get_as_text())
	if not source_rows is Array:
		check(false, "Natural Earth country source-name registry parses for comparison captures")
		return
	var source_names := {}
	var label_sizes := {}
	for row: Variant in source_rows:
		if row is Dictionary:
			source_names[str(row.get("id", ""))] = str(row.get("name", ""))
	for definition in main.map_label_layer._definitions:
		if definition.kind == "country" and source_names.has(definition.country_id):
			label_sizes[definition.id] = main.map_label_layer._labels[definition.id].size
			main.map_label_layer._labels[definition.id].text = source_names[definition.country_id]
	var original_placements: Dictionary = main.map_label_layer._country_map_placements
	main.map_label_layer._country_map_placements = {}
	main.map_label_layer.refresh_layout()
	await process_frame
	await _capture(viewport, "before-source-names-%dx%d.png" % [size.x, size.y])
	for definition in main.map_label_layer._definitions:
		if definition.kind == "country":
			var country = main.simulation_engine._catalog.get_country(str(definition.country_id))
			if country != null:
				var label: Label = main.map_label_layer._labels[definition.id]
				label.text = "Polska" if definition.country_id == "PL" else country.name
				label.size = label_sizes.get(definition.id, Vector2.ZERO)
	main.map_label_layer._country_map_placements = original_placements
	main.map_label_layer.refresh_layout()
	await process_frame
	await _capture(viewport, "after-polish-names-%dx%d.png" % [size.x, size.y])


func _test_country_label_zoom_sweep(main: Control, size: Vector2i) -> void:
	var center: Vector2 = main.renderer.get_map_bounds().get_center()
	for zoom in [1.0, 1.2, 1.4, 1.55, 1.7, 1.85, 2.0]:
		await _set_view(main, center, zoom)
		var label_ids: Array[String] = main.map_label_layer.get_visible_label_ids()
		var contained := true
		var invalid_labels: Array[String] = []
		for definition in main.map_label_layer._definitions:
			if definition.kind == "country" and label_ids.has(definition.id):
				if not main.map_label_layer._country_contains_rect(
					main.map_label_layer.get_label_rect(definition.id), str(definition.country_id)):
					contained = false
					invalid_labels.append(definition.id)
		check(contained, "country labels remain inside borders at %.2fx / %dx%d (invalid=%s)" % [
			zoom, size.x, size.y, ", ".join(invalid_labels.map(func(id: String) -> String:
				return "%s:%s" % [id, str(main.map_label_layer.get_label_rect(id))]))])
		_check_label_collisions(main, "cached label zoom %.2fx / %dx%d" % [zoom, size.x, size.y])


func _test_country_label_reappears_after_pan(main: Control) -> void:
	var spain = main.renderer.get_region("ADM0-ES")
	var norway = main.renderer.get_region("ADM0-NO")
	check(spain != null and norway != null,
		"country pan regression fixture includes Spain and Norway")
	if spain == null or norway == null:
		return
	await _set_view(main, spain.get_interior_anchor(), 1.4)
	await _set_view(main, spain.get_interior_anchor(), 1.7)
	check(not main.map_label_layer.get_visible_label_ids().has("NO:country"),
		"country outside the current map frame stays hidden")
	var layout_count_before_pan: int = main.map_label_layer._layout_refresh_count
	var placement_count_before_pan: int = main.map_label_layer._country_map_placement_build_count
	await _set_view(main, norway.get_interior_anchor(), 1.7)
	var visible_ids: Array[String] = main.map_label_layer.get_visible_label_ids()
	check(visible_ids.has("NO:country"),
		"cached Norway label becomes visible after panning into the country")
	check(main.map_label_layer._layout_refresh_count == layout_count_before_pan,
		"panning to a cached country label does not rerun the full layout")
	check(main.map_label_layer._country_map_placement_build_count == placement_count_before_pan,
		"panning reuses the prepared offscreen country positions")
	if visible_ids.has("NO:country"):
		check(main.map_label_layer._country_contains_rect(
			main.map_label_layer.get_label_rect("NO:country"), "NO"),
			"panned Norway label remains inside its country boundary")
	_check_label_collisions(main, "country label after pan to Norway")


func _test_region_view(main: Control) -> void:
	check(not main.renderer.is_country_view(), "3.2x zoom enters ADM1 detail for Polish regions")
	check(main.renderer.get_region("PL-ADM1-02").get_base_fill_color()
		!= main.renderer.get_region("PL-ADM1-04").get_base_fill_color(),
		"political map restores distinct province fills at ADM1")
	_test_region_labels_stay_inside_adm1(main)
	var visible: Array[String] = main.map_label_layer.get_visible_label_ids()
	var visible_country_labels := 0
	for country_id in ["DE", "CZ", "SK", "LT", "UA"]:
		if visible.has(country_id + ":country"):
			visible_country_labels += 1
	check(visible_country_labels > 0,
		"nearby country names return beside province labels at 3.2x zoom")
	_check_label_collisions(main, "country and province labels at 3.2x zoom")


func _test_region_labels_stay_inside_adm1(main: Control, require_visible := false) -> void:
	var tester = main.selection_controller.get_hit_tester()
	var visible_ids: Array[String] = main.map_label_layer.get_visible_label_ids()
	var visible_region_count := 0
	var all_inside := true
	for definition in main.map_label_layer._definitions:
		if definition.kind != "region" or not visible_ids.has(definition.id):
			continue
		visible_region_count += 1
		var inner_rect: Rect2 = main.map_label_layer.get_label_rect(definition.id).grow(-2.0)
		var sample_points := [inner_rect.get_center(), inner_rect.position,
			Vector2(inner_rect.end.x, inner_rect.position.y), inner_rect.end,
			Vector2(inner_rect.position.x, inner_rect.end.y)]
		for point: Vector2 in sample_points:
			all_inside = all_inside and tester.is_position_in_region(str(definition.region_id),
				main.camera.screen_to_map(point))
	check((visible_region_count > 0 or not require_visible) and all_inside,
		"visible province labels fit inside their ADM1 polygons (visible=%d)" % visible_region_count)


func _test_city_labels_at_close_zoom(main: Control, size: Vector2i) -> void:
	var warsaw: Dictionary = {}
	for definition in main.map_label_layer._definitions:
		if definition.get("kind", "") == "city" and definition.get("name", "") == "Warszawa":
			warsaw = definition
			break
	check(not warsaw.is_empty(), "existing map data includes Warsaw's city label")
	if warsaw.is_empty():
		return
	var map_position: Vector2 = Vector2(warsaw.map_position[0], warsaw.map_position[1])
	var max_zoom: float = main.camera.camera_state.max_zoom
	await _set_view(main, map_position, max_zoom)
	for _frame in 24:
		await process_frame
	var visible_ids: Array[String] = main.map_label_layer.get_visible_label_ids()
	var visible_city_count := 0
	var visible_city_names: Array[String] = []
	for definition in main.map_label_layer._definitions:
		if definition.get("kind", "") == "city" and visible_ids.has(definition.id):
			visible_city_count += 1
			visible_city_names.append(str(definition.get("name", "")))
	print("Visible city names at %.0fx / %dx%d: %s" % [max_zoom, size.x, size.y,
		", ".join(visible_city_names)])
	check(is_equal_approx(main.camera.camera_state.zoom, max_zoom) and max_zoom > 16.0,
		"camera reaches the new close-detail zoom level")
	check(visible_ids.has(warsaw.id) and main.map_label_layer._labels[warsaw.id].text == "Warszawa",
		"Warsaw name remains visible at maximum zoom")
	check(visible_city_count >= 2,
		"nearby city names stay visible at %dx%d (visible city labels: %d)" % [size.x, size.y, visible_city_count])
	_check_label_collisions(main, "close city labels %dx%d" % [size.x, size.y])


func _test_adm2_zoom_levels(main: Control) -> void:
	if main.renderer.get_adm2_segment_count(1) == 0:
		check(main.renderer.get_active_adm2_lod() == 0,
			"missing ADM2 data leaves county boundaries disabled")
		return
	var center: Vector2 = main.renderer.get_map_bounds().get_center()
	await _set_view(main, center, 4.0)
	check(main.renderer.get_active_adm2_lod() == 1, "4x zoom activates simplified ADM2 borders")
	await _set_view(main, center, 8.0)
	check(main.renderer.get_active_adm2_lod() == 2, "8x zoom activates detailed ADM2 borders")
	await _set_view(main, center, 7.1)
	check(main.renderer.get_active_adm2_lod() == 2, "ADM2 detail stays stable inside the return hysteresis band")
	await _set_view(main, center, 6.99)
	check(main.renderer.get_active_adm2_lod() == 1, "zooming below 7x restores simplified ADM2 borders")
	await _set_view(main, center, 3.49)
	check(main.renderer.get_active_adm2_lod() == 0, "zooming below 3.5x hides ADM2 borders")


func _test_country_click_and_analytics(main: Control, test_viewport: SubViewport) -> void:
	await _set_view(main, main.renderer.get_map_bounds().get_center(), 1.0)
	var selection_overlay = main.renderer.get_selection_overlay()
	var outline_builds_before: int = selection_overlay.get_mesh_build_count()
	check(main.renderer._country_border_layer.has_cached_selection_country("PL"),
		"country border highlight is prepared with the map")
	var poland = main.renderer.get_region("PL-ADM1-14")
	main.camera.click_requested.emit(main.camera.map_to_screen(poland.get_interior_anchor()))
	await process_frame
	var country_name: Label = main.region_info_panel.get_node(
		"Padding/Content/Header/Name")
	var country_type: Label = main.region_info_panel.get_node("Padding/Content/Type")
	var manage_button: Button = main.region_info_panel.get_node("Padding/Content/ManageInvestmentButton")
	check(main.selection_controller.get_selected_region_id() == "ADM0-PL",
		"country-level click in Poland selects the ADM0 country token")
	check(main.region_info_controller.is_open() and country_name.text == "Polska"
		and country_type.text.contains("ADM0"),
		"selecting Poland in ADM0 shows the country information panel")
	var panel_labels_contained := true
	for definition in main.map_label_layer._definitions:
		if definition.kind == "country" \
				and main.map_label_layer.get_visible_label_ids().has(definition.id):
			panel_labels_contained = panel_labels_contained and main.map_label_layer._country_contains_rect(
				main.map_label_layer.get_label_rect(definition.id), str(definition.country_id))
	check(panel_labels_contained,
		"opening the country information panel preserves label containment")
	check(manage_button.disabled
		and main.renderer._country_border_layer.get_node("CountrySelectionBorder").visible,
		"ADM0 Poland selection has no regional investment action and highlights the country boundary")
	check(selection_overlay.get_mesh_build_count() == outline_builds_before,
		"selecting a country uses its prepared outline without rebuilding geometry")
	if DisplayServer.get_name() != "headless":
		await _capture(test_viewport, "country-selection-poland-1600x900.png")
	var germany = main.renderer.get_region("ADM0-DE")
	main.camera.click_requested.emit(main.camera.map_to_screen(germany.get_interior_anchor()))
	await process_frame
	check(main.selection_controller.get_selected_region_id() == "ADM0-DE",
		"country-level click selects the visible neighboring ADM0 country")
	check(country_name.text == "Niemcy" and country_name.text == main.simulation_engine._catalog.get_country("DE").name,
		"selected-country panel uses the same localized name as the political map (panel=%s)" % country_name.text)
	await _set_view(main, main.renderer.get_map_bounds().get_center(), 1.0)
	check(main.map_mode_controller.set_mode(MapMode.Mode.POPULATION) == OK,
		"population layer stays available in country view")
	var explicit_no_data := true
	for code in ["02", "04", "06", "08", "10", "12", "14", "16", "18", "20", "22", "24", "26", "28", "30", "32"]:
		explicit_no_data = explicit_no_data and main.renderer.get_region("PL-ADM1-" + code).get_base_fill_color() \
			== PopulationScale.NO_DATA_COLOR
	check(explicit_no_data and not main.map_mode_selector.get_legend_panel()._map_level_note.text.is_empty(),
		"country population map suppresses ADM1 values and explains the missing country aggregate")
	check(not main.map_change_overlay.visible, "province change markers stay hidden at country zoom")
	await _set_view(main, main.renderer.get_map_bounds().get_center(), 3.2)
	check(main.renderer.get_region("PL-ADM1-14").get_base_fill_color() != PopulationScale.NO_DATA_COLOR
		and main.map_mode_selector.get_legend_panel()._map_level_note.text.is_empty(),
		"zooming in restores province population colors and their legend")
	await _set_view(main, main.renderer.get_map_bounds().get_center(), 1.0)
	check(main.map_mode_controller.set_mode(MapMode.Mode.POPULATION_CHANGE) == OK,
		"population-change layer stays available in country view")
	var change_no_data := true
	for code in ["02", "04", "06", "08", "10", "12", "14", "16", "18", "20", "22", "24", "26", "28", "30", "32"]:
		change_no_data = change_no_data and main.renderer.get_region("PL-ADM1-" + code).get_base_fill_color() \
			== PopulationChange.NO_DATA
	check(change_no_data and not main.map_mode_selector.get_legend_panel()._map_level_note.text.is_empty(),
		"country population-change map does not reuse province values")
	check(main.map_mode_controller.set_mode(MapMode.Mode.ADMINISTRATIVE) == OK,
		"political country view restores the country fill")


func _check_label_collisions(main: Control, context: String) -> void:
	var ids: Array[String] = main.map_label_layer.get_visible_label_ids()
	var rects: Array[Rect2] = []
	for id in ids:
		var rect: Rect2 = main.map_label_layer.get_label_rect(id)
		if rect.has_area():
			rects.append(rect)
	var collisions := 0
	for index in rects.size():
		for other in range(index + 1, rects.size()):
			if rects[index].intersects(rects[other]):
				collisions += 1
	check(collisions == 0, context + " has no overlapping country/region/capital labels")


func _set_view(main: Control, map_anchor: Vector2, zoom: float) -> void:
	var state = main.camera.camera_state
	var screen_center: Vector2 = main.camera.size * 0.5
	var position: Vector2 = screen_center - map_anchor * state.base_scale * zoom
	main.camera.restore_view(position, zoom)
	await create_timer(0.18).timeout


func _capture(viewport: SubViewport, name: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("Skipping screenshot capture in headless mode: %s" % name)
		return
	print("Capturing %s" % name)
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty():
		check(false, "capture has rendered pixels: " + name)
		return
	var path := ProjectSettings.globalize_path(capture_directory.path_join(name))
	check(image.save_png(path) == OK, "save rendered map capture: " + name)


func _test_polish_coastal_hit_testing(main: Control, viewport: SubViewport, size: Vector2i) -> void:
	var hit_tester = main.selection_controller.get_hit_tester()
	var lagoon := Vector2(3143.8912, 2428.9382)
	var canal := Vector2(3132.2636, 2425.9320)
	var hel_tip := Vector2(3095.8779, 2402.3353)
	var warmia_land := Vector2(3155.9398, 2422.6855)
	var lagoon_hit: String = hit_tester.find_region(lagoon)
	var canal_hit: String = hit_tester.find_region(canal)
	if coastal_baseline:
		check(lagoon_hit == "PL-ADM1-28" and canal_hit == "PL-ADM1-22",
			"before the BDOT10k mask, the Lagoon and canal points reproduce the PRG land misclassification")
	else:
		check(lagoon_hit.is_empty() and canal_hit.is_empty(),
			"the Vistula Lagoon and canal water points do not hit a land region")
		check(hit_tester.find_region(Vector2(3144.7011, 2418.2477)).is_empty(),
			"Baltic water along the Polish Vistula Spit does not hit a foreign country")
		check(hit_tester.find_region(Vector2(3148.4255, 2415.5988)) == "PL-ADM1-22",
			"Piaski hits Pomorskie on the Polish side of the border")
		check(hit_tester.find_region(Vector2(3152.4701, 2411.6832)) == "ADM0-RU",
			"land on the other side of the border still selects its own country")
		var renderer: Node = main.get("renderer")
		check(renderer.get_country_border_segment_count() < 100_000,
			"the political outline stays near the pre-BDOT10k segment budget")
		var counts := Vector3i(renderer.get_hydrography_segment_count(0),
			renderer.get_hydrography_segment_count(1), renderer.get_hydrography_segment_count(2))
		check(counts.x > 0 and counts.x < counts.y and counts.y < counts.z,
			"coastal outlines expose three increasingly detailed hydrography levels")
		var layer: Node = renderer.get("_layer")
		for zoom: float in [1.0, 5.0, 24.0, 1.0]:
			await _set_view(main, canal, zoom)
			var lod := 0 if zoom < 4.0 else (1 if zoom < 8.0 else 2)
			for i in 3:
				check(layer.get_node("HydrographyLOD%d" % i).visible == (i == lod),
					"only hydrography LOD%d is visible at zoom %.1f (level %d)" % [lod, zoom, i])
			check(hit_tester.find_region(canal).is_empty(),
				"the canal remains water at zoom %.1f" % zoom)
	check(hit_tester.find_region(hel_tip) == "PL-ADM1-22",
		"the Hel tip remains a selectable Pomorskie land point")
	check(hit_tester.find_region(warmia_land) == "PL-ADM1-28",
		"Frombork remains a selectable Warmińsko-Mazurskie land point")
	await _set_view(main, warmia_land, 8.0)
	main.camera.click_requested.emit(main.camera.map_to_screen(warmia_land))
	await process_frame
	check(main.selection_controller.get_selected_region_id() == "PL-ADM1-28",
		"clicking Warmińsko-Mazurskie selects its matching province")
	await _set_view(main, lagoon, 8.0)
	await _capture(viewport, "vistula-lagoon-%dx%d.png" % [size.x, size.y])
	await _set_view(main, hel_tip, 8.0)
	await _capture(viewport, "hel-%dx%d.png" % [size.x, size.y])
	main.camera.click_requested.emit(main.camera.map_to_screen(hel_tip))
	await process_frame
	check(main.selection_controller.get_selected_region_id() == "PL-ADM1-22",
		"clicking on the Hel coast selects its matching province")


func _finish() -> void:
	print("Country map LOD real UI checks: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
