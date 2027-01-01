extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const MapData = preload("res://scripts/data/map_data_loader.gd")
const MapMode = preload("res://scripts/map/modes/map_mode_controller.gd")
const MapLabelStyle = preload("res://scripts/map/map_label_style.gd")
const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const PopulationChange = preload("res://scripts/map/modes/population_change_map_mode.gd")
const TerritorialControlMode = preload("res://scripts/map/modes/territorial_control_map_mode.gd")
const LodState = preload("res://scripts/map/map_lod_state.gd")
const DATA_DIRECTORY := "res://data/generated/europe-game-5.1.1-prg-2025"
const CAPTURE_DIRECTORY := "res://artifacts/pr-151-coastal-map"
const FOREIGN_CAPTURE_DIRECTORY := "res://artifacts/pr-221-foreign-adm1"
const NAME_CAPTURE_DIRECTORY := "res://artifacts/pr-238-map-names"

var passed := 0
var failed := 0
var data_directory := DATA_DIRECTORY
var capture_directory := CAPTURE_DIRECTORY
var foreign_capture_directory := FOREIGN_CAPTURE_DIRECTORY
var coastal_baseline := false
var coastal_only := false
var capture_221_only := false
var stream_refresh_only := false
var capture_name_thresholds_only := false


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
		elif argument == "--221-capture-only":
			capture_221_only = true
		elif argument == "--stream-refresh-only":
			stream_refresh_only = true
		elif argument == "--88-capture-only":
			capture_name_thresholds_only = true
	if capture_name_thresholds_only:
		capture_directory = NAME_CAPTURE_DIRECTORY
	if coastal_baseline:
		capture_directory = CAPTURE_DIRECTORY.path_join("before")
	else:
		capture_directory = CAPTURE_DIRECTORY.path_join("after")
	var headless := DisplayServer.get_name() == "headless"
	if not headless:
		var capture_path := ProjectSettings.globalize_path(capture_directory)
		check(DirAccess.make_dir_recursive_absolute(capture_path) == OK,
			"country LOD evidence directory is ready")
		if capture_name_thresholds_only:
			var name_capture_path := ProjectSettings.globalize_path(NAME_CAPTURE_DIRECTORY)
			check(DirAccess.make_dir_recursive_absolute(name_capture_path) == OK,
				"#88 threshold evidence directory is ready")
		var foreign_capture_path := ProjectSettings.globalize_path(foreign_capture_directory)
		check(DirAccess.make_dir_recursive_absolute(foreign_capture_path) == OK,
			"foreign ADM1 evidence directory is ready")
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
	if stream_refresh_only:
		await _test_adm1_labels_refresh_without_camera_motion(main)
		main.queue_free()
		test_viewport.queue_free()
		await process_frame
		_finish()
		return
	if capture_name_thresholds_only:
		await _test_adm1_labels_refresh_without_camera_motion(main)
		await _capture_name_threshold_evidence(main, test_viewport)
		main.queue_free()
		test_viewport.queue_free()
		await process_frame
		_finish()
		return
	var verified_map_data = MapData.new()
	var map_status: Error = verified_map_data.load_from_directory(
		data_directory, "", "res://data/europe/country_catalog.json")
	check(map_status == OK and verified_map_data.get_region_ids().size() == 208
		and verified_map_data.get_adm1_country_ids().size() == 8,
		"verified composite contains 208 in-view regions and 8 ADM1 packages (%d, %d)" % [
		verified_map_data.get_region_ids().size(), verified_map_data.get_adm1_country_ids().size()])
	if capture_221_only:
		for size in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
			test_viewport.size = size
			for _frame in 3:
				await process_frame
			var detail_threshold: float = main.camera.get_meters_per_pixel(
				LodState.COUNTRY_EXIT_ZOOM)
			print("Country LOD live thresholds %dx%d: ADM1 <= %.3f m/px, ADM0 >= %.3f m/px" % [
				size.x, size.y, detail_threshold,
				detail_threshold * LodState.COUNTRY_MPP_EXIT_RATIO])
			await _capture_foreign_adm1_evidence(main, test_viewport, size)
			await _test_foreign_adm1_selection_and_styles(main, size)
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
		main.region_info_controller.close_panel()
		check(not main.region_info_controller.is_open(),
			"region panel closes before the %dx%d resolution run" % [size.x, size.y])
		var placement_builds: int = main.map_label_layer._country_map_placement_build_count
		test_viewport.size = size
		for _frame in 3:
			await process_frame
		var detail_threshold: float = main.camera.get_meters_per_pixel(LodState.COUNTRY_EXIT_ZOOM)
		print("Country LOD live thresholds %dx%d: ADM1 <= %.3f m/px, ADM0 >= %.3f m/px" % [
			size.x, size.y, detail_threshold,
			detail_threshold * LodState.COUNTRY_MPP_EXIT_RATIO])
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
		await _capture_foreign_adm1_evidence(main, test_viewport, size)
		await _test_foreign_adm1_selection_and_styles(main, size)
		await _test_strategic_zoom_levels(main)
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
	check(main.renderer.find_child("ADM2BorderLOD", true, false) == null, "county boundaries stay hidden at country zoom")
	var province_ids: Array[String] = []
	var rendered_country_ids := {}
	for region_id in main.renderer.get_region_ids():
		var region = catalog.get_region(region_id)
		if region.admin_level == 1 and region.country_id == "PL":
			province_ids.append(region_id)
		rendered_country_ids[region.country_id] = true
	check(province_ids.size() == 16, "country overview keeps the same 16 Polish simulation regions")
	var country_fill: Color = main.renderer.get_country_fill_color("PL")
	var uniform_poland := true
	for region_id in province_ids:
		uniform_poland = uniform_poland and main.renderer.get_region(region_id).get_base_fill_color() == country_fill
	check(uniform_poland, "political map draws Poland as one uniform country fill")
	var uniform_germany: bool = rendered_country_ids.has("DE") \
		and main.renderer.get_country_fill_color("DE") != country_fill
	check(uniform_germany and main.renderer.get_country_fill_color("DE") != country_fill,
		"country overview includes Germany with a distinct stable ADM0 color")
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
	check(country_labels.size() == rendered_country_ids.size(),
		"country names cover ADM0 features and countries rendered from complete ADM1 sets")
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
	check(main.renderer._administrative_borders.visible and main.renderer._country_border_layer.visible,
		"ADM1 transition shows regional and national boundaries together")
	check(main.map_change_overlay.visible, "regional change markers return with ADM1")


func _test_adm1_labels_refresh_without_camera_motion(main: Control) -> void:
	var region_id := "DE-ADM1-DE2"
	var label_id := region_id
	var label_definition: Dictionary = main.map_label_layer._definitions_by_id.get(label_id, {})
	check(not label_definition.is_empty()
		and main.map_label_layer._labels.get(label_id) is Label,
		"Bavaria label definition is present before Germany ADM1 streams")
	if label_definition.is_empty():
		return
	if main._map_data.is_adm1_country_loaded("DE"):
		check(main.renderer._unload_adm1_country("DE"),
			"Germany returns to ADM0 before stationary-camera label test")
	check(not main._map_data.is_adm1_country_loaded("DE")
		and not main.map_label_layer._labels[label_id].visible,
		"stationary-camera test starts with Germany ADM0 and no Bavaria label")
	var map_position := Vector2(label_definition.map_position[0], label_definition.map_position[1])
	await _set_view(main, map_position, 5.0)
	var camera_position: Vector2 = main.camera.camera_state.position
	check(is_equal_approx(main.camera.camera_state.zoom, 5.0),
		"camera is held at 5x while Germany ADM1 streams")
	await create_timer(0.25).timeout
	var refreshes_before_load: int = main.map_label_layer._layout_refresh_count
	check(await _wait_for_adm1_country(main, "DE"),
		"Germany ADM1 loads at the stationary 5x Bavaria view")
	await _wait_for_label_visibility(main, label_id, true)
	check(main.map_label_layer._labels[label_id].visible
		and main.map_label_layer._labels[label_id].text == "Bawaria"
		and not main.renderer.is_country_view()
		and main.camera.camera_state.position.is_equal_approx(camera_position),
		"Bavaria label appears after Germany ADM1 loads without camera motion or LOD change")
	check(main.map_label_layer._layout_refresh_count == refreshes_before_load + 1,
		"Germany load coalesces into one debounced label layout refresh (observed %d)" % [
		main.map_label_layer._layout_refresh_count - refreshes_before_load])
	var refreshes_before_unload: int = main.map_label_layer._layout_refresh_count
	check(main.renderer._unload_adm1_country("DE"),
		"Germany ADM1 geometry unloads while the 5x camera remains still")
	await _wait_for_label_visibility(main, label_id, false)
	check(not main.map_label_layer._labels[label_id].visible
		and not main.renderer.is_country_view()
		and main.camera.camera_state.position.is_equal_approx(camera_position),
		"Bavaria label disappears after Germany ADM1 unloads without camera motion or LOD change")
	check(main.map_label_layer._layout_refresh_count == refreshes_before_unload + 1,
		"Germany unload coalesces into one debounced label layout refresh (observed %d)" % [
		main.map_label_layer._layout_refresh_count - refreshes_before_unload])
	var refreshes_before_reload: int = main.map_label_layer._layout_refresh_count
	main.renderer.request_visible_adm1_packages(main.camera.get_visible_map_rect())
	check(await _wait_for_adm1_country(main, "DE"),
		"Germany ADM1 reloads after the explicit package request")
	await _wait_for_label_visibility(main, label_id, true)
	check(main.map_label_layer._labels[label_id].visible
		and not main.renderer.is_country_view()
		and main.camera.camera_state.position.is_equal_approx(camera_position),
		"Bavaria label returns after ADM1 reload without camera motion or LOD change")
	check(main.map_label_layer._layout_refresh_count == refreshes_before_reload + 1,
		"Germany reload coalesces into one debounced label layout refresh (observed %d)" % [
		main.map_label_layer._layout_refresh_count - refreshes_before_reload])


func _capture_name_threshold_evidence(main: Control, viewport: SubViewport) -> void:
	if DisplayServer.get_name() == "headless":
		check(false, "#88 threshold evidence requires a graphical Godot run")
		return
	var bavaria = main.renderer.get_region("DE-ADM1-DE2")
	if bavaria == null:
		check(false, "Bavaria geometry is available for threshold evidence")
		return
	for size in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		main.selection_controller.get_selection_state().clear()
		main.region_info_controller.close_panel()
		check(not main.region_info_controller.is_open(),
			"%dx%d threshold evidence begins with a closed region panel" % [size.x, size.y])
		viewport.size = size
		await create_timer(0.18).timeout
		var anchor: Vector2 = bavaria.get_interior_anchor()
		var detail_enter_mpp: float = main.camera.get_meters_per_pixel(LodState.COUNTRY_EXIT_ZOOM)
		var overview_return_mpp: float = detail_enter_mpp * LodState.COUNTRY_MPP_EXIT_RATIO
		var detail_zoom := LodState.COUNTRY_EXIT_ZOOM + 0.02
		var overview_zoom := LodState.COUNTRY_EXIT_ZOOM \
			/ LodState.COUNTRY_MPP_EXIT_RATIO - 0.02
		var detail_mpp: float = main.camera.get_meters_per_pixel(detail_zoom)
		var overview_mpp: float = main.camera.get_meters_per_pixel(overview_zoom)
		print(("#88 thresholds %dx%d: ADM1 < %.3f m/px; ADM0 >= %.3f m/px; "
			+ "captures %.3f and %.3f m/px") % [size.x, size.y, detail_enter_mpp,
			overview_return_mpp, detail_mpp, overview_mpp])
		check(detail_mpp < detail_enter_mpp and overview_mpp >= overview_return_mpp,
			"%dx%d captures are beyond the actual MapLodState m/px hysteresis thresholds" % [
			size.x, size.y])
		await _set_view(main, anchor, overview_zoom)
		await _wait_for_camera_and_label_layout(main)
		var actual_overview_mpp: float = main.camera.get_meters_per_pixel()
		check(actual_overview_mpp >= overview_return_mpp,
			"%dx%d ADM0 no-panel view reached its measured m/px return threshold" % [
			size.x, size.y])
		check(main.renderer.is_country_view(),
			"%dx%d threshold capture starts in ADM0 below the m/px return threshold" % [
			size.x, size.y])
		check(not main.region_info_controller.is_open(),
			"%dx%d ADM0 screenshot without panel has the region panel closed" % [size.x, size.y])
		await _wait_for_camera_and_label_layout(main)
		await _capture_to(viewport, "adm0-below-threshold-%dx%d.png" % [size.x, size.y],
			NAME_CAPTURE_DIRECTORY)
		await _zoom_camera_to(main, detail_zoom)
		await _wait_for_camera_and_label_layout(main)
		check(not main.renderer.is_country_view(),
			"%dx%d natural zoom transition enters ADM1 past its m/px threshold" % [size.x, size.y])
		check(not main.region_info_controller.is_open(),
			"%dx%d ADM1 screenshot without panel has the region panel closed" % [size.x, size.y])
		await _wait_for_camera_and_label_layout(main)
		await _capture_to(viewport, "adm1-above-threshold-%dx%d.png" % [size.x, size.y],
			NAME_CAPTURE_DIRECTORY)
		main.camera.click_requested.emit(main.camera.map_to_screen(anchor))
		await process_frame
		check(main.region_info_controller.is_open()
			and main.region_info_panel._displayed_region_id == "DE-ADM1-DE2",
			"%dx%d opens Bavaria preview before the panel threshold captures" % [size.x, size.y])
		await _wait_for_camera_and_label_layout(main)
		await _capture_to(viewport, "adm1-above-threshold-panel-%dx%d.png" % [size.x, size.y],
			NAME_CAPTURE_DIRECTORY)
		var panel_return_mpp: float = main.camera.get_meters_per_pixel(LodState.COUNTRY_EXIT_ZOOM) \
			* LodState.COUNTRY_MPP_EXIT_RATIO
		var panel_return_zoom := LodState.COUNTRY_EXIT_ZOOM \
			/ LodState.COUNTRY_MPP_EXIT_RATIO - 0.02
		check(main.camera.get_meters_per_pixel(panel_return_zoom) >= panel_return_mpp,
			"%dx%d panel capture target is past the actual ADM0 return threshold" % [size.x, size.y])
		await _zoom_camera_to(main, panel_return_zoom)
		check(main.renderer.is_country_view() and main.region_info_controller.is_open(),
			"%dx%d natural zoom transition returns ADM1 to ADM0 and keeps Bavaria preview open" % [
			size.x, size.y])
		await _wait_for_camera_and_label_layout(main)
		await _capture_to(viewport, "adm0-below-threshold-panel-%dx%d.png" % [size.x, size.y],
			NAME_CAPTURE_DIRECTORY)


func _zoom_camera_to(main: Control, target_zoom: float) -> void:
	var state = main.camera.camera_state
	var center: Vector2 = main.camera.size * 0.5
	var factor: float = target_zoom / state.target_zoom
	main.camera.zoom_at(center, factor)
	var waited_frames := 0
	while not is_equal_approx(main.camera.camera_state.zoom, target_zoom) and waited_frames < 240:
		await process_frame
		waited_frames += 1
	await process_frame
	await _wait_for_camera_and_label_layout(main)


func _wait_for_camera_and_label_layout(main: Control, max_frames: int = 600) -> void:
	var waited_frames := 0
	while waited_frames < max_frames:
		var camera_animating: bool = main.camera.camera_state.is_animating()
		var relayout_timer: Timer = main.map_label_layer._relayout_timer
		if not camera_animating and (relayout_timer == null or relayout_timer.is_stopped()):
			await process_frame
			return
		await process_frame
		waited_frames += 1
	check(false, "camera animation and debounced label layout settle before screenshot")


func _wait_for_label_visibility(main: Control, label_id: String, expected: bool,
		max_frames: int = 120) -> void:
	for _frame in max_frames:
		if bool(main.map_label_layer._labels[label_id].visible) == expected:
			return
		await process_frame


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
	await create_timer(0.25).timeout
	var camera_state = main.camera.camera_state
	var scroll_solves := layer._layout_refresh_count
	var scroll_builds := layer._country_map_placement_build_count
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
		and layer._country_map_placement_build_count == scroll_builds,
		"mouse-wheel zoom settles with one layout and reuses cached placements (%d, %d)" % [
		layer._layout_refresh_count - scroll_solves,
		layer._country_map_placement_build_count - scroll_builds])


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


func _test_foreign_adm1_selection_and_styles(main: Control, size: Vector2i) -> void:
	var germany_bounds: Rect2 = main._map_data.get_region_spatial_bounds("ADM0-DE")
	check(germany_bounds.has_area(), "Germany country geometry is available before loading its ADM1")
	if not germany_bounds.has_area():
		return
	await _set_view(main, germany_bounds.get_center(), 3.2)
	check(await _wait_for_adm1_country(main, "DE"),
		"Germany ADM1 finishes loading asynchronously after a detailed camera move")
	if not main._map_data.is_adm1_country_loaded("DE"):
		return
	var catalog = main.simulation_engine._catalog
	var de_region_ids: Array[String] = catalog.get_region_ids_at_level("DE", 1)
	check(not de_region_ids.is_empty(), "the loaded map package exposes Germany ADM1 regions")
	if de_region_ids.is_empty():
		return
	var de_region_id := de_region_ids[0]
	var de_region = main.renderer.get_region(de_region_id)
	check(de_region != null, "Germany ADM1 geometry is ready before the foreign-region click")
	if de_region == null:
		return
	var pl_region = main.renderer.get_region("PL-ADM1-14")
	var de_country_color: Color = main.renderer.get_country_fill_color("DE")
	var de_foreign_color: Color = de_region.get_administrative_fill_color()
	var pl_border_layer: Node2D = main.renderer._administrative_border_layers.get("PL")
	var de_border_layer: Node2D = main.renderer._administrative_border_layers.get("DE")
	check(main.renderer.get_player_country_id() == main.simulation_engine.get_country_id()
		and pl_border_layer != null and de_border_layer != null
		and is_equal_approx(pl_border_layer.modulate.a, 1.0)
		and is_equal_approx(de_border_layer.modulate.a, 0.5),
		"campaign country drives full player ADM1 borders and half-alpha foreign borders")
	check(is_equal_approx(de_foreign_color.s, de_country_color.s * 0.70),
		"foreign German ADM1 uses the desaturated Germany base color")
	var original_campaign_country: String = main.simulation_engine.get_country_id()
	var original_renderer_country: String = main.renderer.get_player_country_id()
	var active_regions_before: Array[String] = main.simulation_engine.get_active_region_ids()
	var budget_before: int = main.simulation_engine.get_investment_budget(original_campaign_country)
	main.renderer.set_player_country_id("DE")
	check(de_region.get_administrative_fill_color() != de_foreign_color
		and is_equal_approx(pl_region.get_administrative_fill_color().s,
			main.renderer.get_country_fill_color("PL").s * 0.70),
		"switching the renderer campaign ID reverses own and foreign ADM1 styling")
	main.renderer.set_player_country_id(original_renderer_country)
	check(main.renderer.get_player_country_id() == original_renderer_country,
		"restoring the renderer campaign ID reapplies the original administrative palette")

	await _set_view(main, de_region.get_interior_anchor(), 3.2)
	check(not main.renderer.is_country_view(), "foreign ADM1 is visible at detail scale")
	main.camera.click_requested.emit(main.camera.map_to_screen(de_region.get_interior_anchor()))
	await process_frame
	check(main.selection_controller.get_selected_region_id() == de_region_id
		and main.region_info_controller.is_open()
		and main.region_info_panel._displayed_region_id == de_region_id,
		"clicking foreign ADM1 opens its existing information preview")
	check(main.region_info_panel._manage_button.disabled
		and not main.region_info_controller.is_management_panel_open(),
		"foreign ADM1 preview has no investment management action")
	for thematic_mode in [MapMode.Mode.POPULATION, MapMode.Mode.POPULATION_CHANGE,
			MapMode.Mode.TERRITORIAL_CONTROL]:
		check(main.map_mode_controller.set_mode(thematic_mode) == OK,
			"foreign preview enters thematic map mode %d" % thematic_mode)
		var thematic_color: Color = de_region.get_base_fill_color()
		var thematic_legend: Dictionary = main.map_mode_controller.get_legend()
		var expected_thematic_color: Color
		match thematic_mode:
			MapMode.Mode.POPULATION:
				var snapshot = catalog.get_population_snapshot(de_region_id)
				expected_thematic_color = PopulationScale.color_for(
					snapshot.total_population if snapshot != null else null)
			MapMode.Mode.POPULATION_CHANGE:
				expected_thematic_color = PopulationChange.NO_DATA
			MapMode.Mode.TERRITORIAL_CONTROL:
				expected_thematic_color = TerritorialControlMode.NO_DATA_COLOR
		check(thematic_color == expected_thematic_color,
			"foreign region uses its data-defined thematic color in mode %d (%s vs %s)" % [
			thematic_mode, thematic_color, expected_thematic_color])
		main.renderer.set_player_country_id("DE")
		check(de_region.get_base_fill_color() == thematic_color
			and main.map_mode_controller.get_legend() == thematic_legend,
			"campaign palette changes do not blend into thematic colors or replace their legend")
		main.renderer.set_player_country_id(original_renderer_country)
		check(de_region.get_base_fill_color() == thematic_color,
			"restoring campaign colors leaves thematic mode %d unchanged" % thematic_mode)
	check(main.map_mode_controller.set_mode(MapMode.Mode.ADMINISTRATIVE) == OK,
		"political mode restores the administrative color function")

	await _set_view(main, de_region.get_interior_anchor(), 1.0)
	check(main.renderer.is_country_view()
		and main.selection_controller.get_selected_region_id() == de_region_id
		and main.renderer._country_border_layer._selected_country_id == "DE",
		"zooming out preserves the selected German ADM1 ID and highlights its parent country")
	await _set_view(main, de_region.get_interior_anchor(), 3.2)
	check(not main.renderer.is_country_view()
		and main.selection_controller.get_selected_region_id() == de_region_id
		and de_region.is_selected() and main.renderer.get_selection_overlay().visible,
		"zooming back restores the selected German ADM1 outline")

	await _set_view(main, de_region.get_interior_anchor(), 1.0)
	main.camera.click_requested.emit(main.camera.map_to_screen(de_region.get_interior_anchor()))
	await process_frame
	check(main.selection_controller.get_selected_region_id() == "ADM0-DE",
		"clicking at country scale selects the German ADM0 feature")
	await _set_view(main, de_region.get_interior_anchor(), 3.2)
	check(main.selection_controller.get_selected_region_id() == "ADM0-DE",
		"a country selection made by the user stays a country selection after zooming in")
	check(main.simulation_engine.get_country_id() == original_campaign_country
		and main.simulation_engine.get_active_region_ids() == active_regions_before
		and main.simulation_engine.get_investment_budget(original_campaign_country) == budget_before,
		"foreign preview and camera routes leave campaign, active regions and budget unchanged at %dx%d" % [
		size.x, size.y])
	main.selection_controller.get_selection_state().clear()


func _capture_foreign_adm1_evidence(main: Control, viewport: SubViewport, size: Vector2i) -> void:
	var anchors := _foreign_capture_anchors(main)
	check(anchors.size() == 3, "Europe, PL-DE border and PL-DE-CZ tripoint capture anchors are available")
	if anchors.size() != 3:
		return
	if DisplayServer.get_name() == "headless":
		print("Skipping #221 screenshots in headless mode at %dx%d" % [size.x, size.y])
		return
	for context_name in ["europe", "pl-de-border", "pl-de-cz-tripoint"]:
		for phase in [{"name": "before", "zoom": 3.0}, {"name": "after", "zoom": 3.2},
				{"name": "close", "zoom": 8.0}]:
			await _set_view(main, anchors[context_name], float(phase.zoom))
			await _capture_to(viewport, "%s-%s-%dx%d.png" % [context_name, phase.name,
				size.x, size.y], foreign_capture_directory)


func _foreign_capture_anchors(main: Control) -> Dictionary:
	var border_layer: Node = main.renderer._country_border_layer
	var pl_de_segments := _shared_country_segments(border_layer, "PL", "DE")
	var pl_cz_segments := _shared_country_segments(border_layer, "PL", "CZ")
	var result := {"europe": main.renderer.get_map_bounds().get_center()}
	if not pl_de_segments.is_empty():
		result["pl-de-border"] = (pl_de_segments[0].start + pl_de_segments[0].end) * 0.5
	if not pl_de_segments.is_empty() and not pl_cz_segments.is_empty():
		var closest_point := Vector2.ZERO
		var closest_distance := INF
		for first_segment: Dictionary in pl_de_segments:
			for second_segment: Dictionary in pl_cz_segments:
				for first_endpoint: Vector2 in [first_segment.start, first_segment.end]:
					for second_endpoint: Vector2 in [second_segment.start, second_segment.end]:
						var distance := first_endpoint.distance_to(second_endpoint)
						if distance < closest_distance:
							closest_distance = distance
							closest_point = (first_endpoint + second_endpoint) * 0.5
		if closest_distance < 25000.0:
			result["pl-de-cz-tripoint"] = closest_point
		return result
	return result


func _shared_country_segments(border_layer: Node, first_country: String,
		second_country: String) -> Array[Dictionary]:
	var first_mesh: ArrayMesh = border_layer._country_selection_meshes.get(first_country)
	var second_mesh: ArrayMesh = border_layer._country_selection_meshes.get(second_country)
	var matches: Array[Dictionary] = []
	if first_mesh == null or second_mesh == null:
		return matches
	var first_vertices: PackedVector2Array = first_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var second_vertices: PackedVector2Array = second_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var first_keys := {}
	for index in range(0, first_vertices.size(), 2):
		var start := first_vertices[index]
		var end := first_vertices[index + 1]
		first_keys[_capture_segment_key(start, end)] = {"start": start, "end": end}
	for index in range(0, second_vertices.size(), 2):
		var start := second_vertices[index]
		var end := second_vertices[index + 1]
		var key := _capture_segment_key(start, end)
		if first_keys.has(key):
			var segment: Dictionary = first_keys[key]
			if segment not in matches:
				matches.append(segment)
	matches.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.start.distance_to(a.end) > b.start.distance_to(b.end))
	return matches


func _capture_segment_key(start: Vector2, end: Vector2) -> String:
	var first := Vector2i(roundi(start.x * 10.0), roundi(start.y * 10.0))
	var second := Vector2i(roundi(end.x * 10.0), roundi(end.y * 10.0))
	if first.x > second.x or (first.x == second.x and first.y > second.y):
		var swap := first
		first = second
		second = swap
	return "%d,%d;%d,%d" % [first.x, first.y, second.x, second.y]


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
	check(visible_city_count >= 1,
		"the city label remains visible at %dx%d (visible city labels: %d)" % [size.x, size.y, visible_city_count])
	_check_label_collisions(main, "close city labels %dx%d" % [size.x, size.y])


func _test_strategic_zoom_levels(main: Control) -> void:
	var center: Vector2 = main.renderer.get_map_bounds().get_center()
	for zoom in [4.0, 8.0, 16.0, 7.5, 6.99, 3.49]:
		await _set_view(main, center, zoom)
		check(not main.renderer.is_country_view()
			and main.renderer.find_child("ADM2BorderLOD", true, false) == null,
			"ADM1 remains the most detailed map level at %sx" % zoom)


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
	var germany_regions: Array[String] = main.simulation_engine._catalog.get_region_ids_at_level("DE", 1)
	var germany = main.renderer.get_region(germany_regions[0]) \
		if not germany_regions.is_empty() else main.renderer.get_region("ADM0-DE")
	if germany == null:
		check(false, "Germany country geometry is available for far-view selection")
		return
	main.camera.click_requested.emit(main.camera.map_to_screen(germany.get_interior_anchor()))
	await process_frame
	check(main.selection_controller.get_selected_region_id() == "ADM0-DE",
		"country-level click selects the visible neighboring ADM0 country")
	check(country_name.text == "Niemcy" and country_name.text == main.simulation_engine._catalog.get_country("DE").name,
		"selected-country panel uses the same localized name as the political map (panel=%s)" % country_name.text)
	await _set_view(main, main.renderer.get_map_bounds().get_center(), 1.0)
	check(main.map_mode_controller.set_mode(MapMode.Mode.POPULATION) == OK,
		"population layer stays available in country view")
	var aggregate_note: String = main.map_mode_selector.get_legend_panel()._map_level_note.text
	check(main.renderer.is_country_view() and not aggregate_note.is_empty()
		and aggregate_note.contains("Widok państw"),
		"country population map explains its ADM0 aggregate scope (%s)" % aggregate_note)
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
	await _test_territorial_control_lod(main)


func _test_territorial_control_lod(main: Control) -> void:
	var engine = main.simulation_engine
	var reader = engine.get_reader()
	var region_ids: Array[String] = engine._catalog.get_region_ids("PL")
	var all_provinces_controlled_by_poland := region_ids.size() == 16
	for region_id in region_ids:
		var control: Dictionary = reader.get_territorial_control(region_id)
		all_provinces_controlled_by_poland = all_provinces_controlled_by_poland \
			and control.get("found", false) and control.get("controller_country_id", "") == "PL" \
			and not control.get("is_disputed", true)
	check(all_provinces_controlled_by_poland,
		"territorial-control transition starts with Poland controlling every voivodeship")
	if not all_provinces_controlled_by_poland:
		return
	check(main.map_mode_controller.set_mode(MapMode.Mode.TERRITORIAL_CONTROL) == OK,
		"territorial-control mode activates before changing zoom")
	var polish_color: Color = main.renderer.get_country_fill_color("PL")
	var initial_country_color_is_uniform := true
	for region_id in region_ids:
		initial_country_color_is_uniform = initial_country_color_is_uniform \
			and main.renderer.get_region(region_id).get_base_fill_color() == polish_color
	check(initial_country_color_is_uniform,
		"country view uses the uniform aggregate color while Poland has full control")
	var occupied_region_id := "PL-ADM1-14"
	var occupied: Dictionary = reader.get_territorial_control(occupied_region_id)
	check(engine.apply_territorial_control_change({
		"region_id": occupied_region_id,
		"owner_country_id": occupied.owner_country_id,
		"controller_country_id": "DE",
		"is_disputed": false,
		"reason_id": "military_occupation",
	}) == OK, "one Polish voivodeship becomes occupied")
	var mixed_country: Dictionary = reader.get_territorial_control("PL")
	var all_country_regions_mixed_color := true
	for region_id in region_ids:
		all_country_regions_mixed_color = all_country_regions_mixed_color \
			and main.renderer.get_region(region_id).get_base_fill_color() == TerritorialControlMode.MIXED_COLOR
	check(mixed_country.get("is_mixed", false) and all_country_regions_mixed_color
		and main.map_mode_selector.get_legend_panel()._map_level_note.text.contains("zagregowany stan"),
		"zoomed-out Poland shows a uniform mixed-control color and its aggregate legend note")
	await _set_view(main, main.renderer.get_map_bounds().get_center(), 3.2)
	var another_region_id := region_ids[0] if region_ids[0] != occupied_region_id else region_ids[1]
	check(not main.renderer.is_country_view()
		and main.renderer.get_region(occupied_region_id).get_base_fill_color()
		== main.renderer.get_country_fill_color("DE")
		and main.renderer.get_region(another_region_id).get_base_fill_color() == polish_color,
		"zooming in restores individual ADM1 colors and identifies the occupied voivodeship")
	check(engine.apply_territorial_control_change({
		"region_id": occupied_region_id,
		"owner_country_id": occupied.owner_country_id,
		"controller_country_id": "PL",
		"is_disputed": false,
		"reason_id": "control_restored",
	}) == OK, "Poland regains control of the occupied voivodeship")
	var restored_country: Dictionary = reader.get_territorial_control("PL")
	var restored_adm1_colors_are_uniform := true
	for region_id in region_ids:
		restored_adm1_colors_are_uniform = restored_adm1_colors_are_uniform \
			and main.renderer.get_region(region_id).get_base_fill_color() == polish_color
	check(not restored_country.get("is_mixed", true) and restored_adm1_colors_are_uniform,
		"regaining control restores one uniform Polish color across ADM1 regions")
	await _set_view(main, main.renderer.get_map_bounds().get_center(), 1.0)
	var restored_country_view_is_uniform := true
	for region_id in region_ids:
		restored_country_view_is_uniform = restored_country_view_is_uniform \
			and main.renderer.get_region(region_id).get_base_fill_color() == polish_color
	check(main.renderer.is_country_view() and restored_country_view_is_uniform,
		"zooming back out keeps the restored country aggregate color uniform")
	check(main.map_mode_controller.set_mode(MapMode.Mode.ADMINISTRATIVE) == OK,
		"territorial-control LOD test restores the administrative mode")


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


func _wait_for_adm1_country(main: Control, country_id: String,
		max_frames: int = 900) -> bool:
	var waited_frames := 0
	while not main._map_data.is_adm1_country_loaded(country_id) \
			and not main._map_data.is_adm1_country_failed(country_id) \
			and waited_frames < max_frames:
		await process_frame
		waited_frames += 1
	return main._map_data.is_adm1_country_loaded(country_id)


func _capture(viewport: SubViewport, name: String) -> void:
	await _capture_to(viewport, name, capture_directory)


func _capture_to(viewport: SubViewport, name: String, directory: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("Skipping screenshot capture in headless mode: %s" % name)
		return
	print("Capturing %s" % name)
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty():
		check(false, "capture has rendered pixels: " + name)
		return
	var path := ProjectSettings.globalize_path(directory.path_join(name))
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
