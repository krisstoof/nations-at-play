extends SceneTree

const MapData = preload("res://scripts/data/map_data_loader.gd")
const CountryDisplayNames = preload("res://scripts/data/country_display_names.gd")
const Labels = preload("res://scripts/data/map_label_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const HitTester = preload("res://scripts/map/region_hit_tester.gd")
const Selection = preload("res://scripts/map/region_selection.gd")
const RegionInfoViewModel = preload("res://scripts/ui/region_info_view_model.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const SaveRepository = preload("res://scripts/save/save_game_repository.gd")

var failures := 0
var assertions := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var directory := OS.get_environment("NATIONS_GAME_MAP_DIR")
	if directory.is_empty():
		directory = "res://data/generated/europe-game-5.1.1-prg-2025"
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(directory)):
		print("SKIP: generated PRG + Europe game map is unavailable")
		quit(0)
		return
	var data := MapData.new()
	var data_load_started := Time.get_ticks_usec()
	var status: Error = data.load_from_directory(directory, "", "res://data/europe/country_catalog.json")
	var data_load_elapsed_usec := Time.get_ticks_usec() - data_load_started
	_check(status == OK, "composite map loads: %s" % data.get_last_error())
	if status != OK:
		_finish()
		return
	_check(data.get_metadata().get("projected_crs") == "EPSG:3035", "Poland and Europe use EPSG:3035")
	_check(data.get_region_ids().size() == 208,
		"16 Polish regions, 42 European ADM0 fallbacks and 150 visible European ADM1 regions are present")
	_check(data.get_catalog().get_region_ids_at_level("PL", 1).size() == 16,
		"Polish campaign retains all 16 ADM1 simulation regions")
	_check(data.get_catalog().get_region_ids_at_level("AT", 1).size() == 9
		and data.get_catalog().get_region_ids_at_level("BY", 1).size() == 7
		and data.get_catalog().get_region_ids_at_level("DE", 1).size() == 16
		and data.get_catalog().get_region_ids_at_level("CZ", 1).size() == 14
		and data.get_catalog().get_region_ids_at_level("LT", 1).size() == 10
		and data.get_catalog().get_region_ids_at_level("RU", 1).size() == 61
		and data.get_catalog().get_region_ids_at_level("SK", 1).size() == 8
		and data.get_catalog().get_region_ids_at_level("UA", 1).size() == 25,
		"the eight European ADM1 countries have complete in-view ADM1 coverage")
	var composite_file := FileAccess.open(directory.path_join("composite_map_metadata.json"), FileAccess.READ)
	var composite: Variant = JSON.parse_string(composite_file.get_as_text()) if composite_file != null else null
	if composite is Dictionary and composite.get("neighbor_adm1") is Dictionary:
		print("Neighbor ADM1 package: %d bytes; geometry load: %d µs; resources: %d countries" % [
			composite.neighbor_adm1.get("package_resource_bytes", 0), data_load_elapsed_usec,
			data.get_adm1_geometry_resources().size()])
		var audits: Dictionary = composite.neighbor_adm1.get("country_audits", {})
		var russian_audit: Dictionary = audits.get("RU", {})
		_check(russian_audit.get("source_feature_count") == 85
			and russian_audit.get("visible_feature_count", 85) < 85
			and not russian_audit.get("out_of_view_region_ids", []).is_empty(),
			"Russia keeps all source ADM1 units and reports units outside the Europe viewport")
	_check(data.get_catalog().get_country("DE") != null, "foreign country identity is available")
	_test_country_display_names(directory, data)
	var germany = data.get_catalog().get_region("DE-ADM1-DE3")
	_check(germany != null and germany.admin_level == 1 and germany.country_id == "DE"
		and germany.parent_id == "DE" and germany.source_code == "DE3"
		and germany.geometry_reference.dataset_id == "natural-earth-admin1-5.1.1"
		and germany.geometry_reference.source_crs == "EPSG:4326"
		and germany.geometry_reference.administrative_reference_date == "2024-01-01",
		"Berlin's ADM1 keeps stable NUTS identity and Natural Earth geometry provenance")
	var meshes := MeshData.new()
	status = meshes.load_from_directory(directory, data)
	_check(status == OK, "composite meshes match the reprojected geometry: %s" % meshes.get_last_error())
	var hit_tester := HitTester.new()
	status = hit_tester.configure(data)
	_check(status == OK, "country geometry is hit-testable")
	_test_capitals(directory, data, hit_tester)
	var germany_id := hit_tester.find_region(Vector2(2759.6840, 2663.9009))
	_check(germany_id == "DE-ADM1-DE3", "Berlin's ADM1 can be selected by geometry")
	var selection := Selection.new()
	selection.configure(data.get_region_ids())
	selection.select(germany_id)
	_check(selection.get_selected_region_id() == "DE-ADM1-DE3", "country selection state accepts neighboring ADM1 ID")
	_check(data.get_catalog().get_population_snapshot("DE-ADM1-DE3") == null,
		"missing foreign population stays unknown")
	var info := RegionInfoViewModel.new(data.get_catalog(), "DE-ADM1-DE3")
	_check(info.is_available and info.country_name == "Niemcy"
		and info.country_name == data.get_catalog().get_country("DE").name,
		"foreign selection displays its country name")
	_check(info.administrative_type == "Jednostka administracyjna · poziom 1"
		and info.area_label == "Powierzchnia geometrii (Natural Earth)",
		"foreign selection reports its ADM1 level and geometry source")
	_check(info.population_text == RegionInfoViewModel.NO_DATA,
		"foreign selection does not fabricate population")
	_check(data.get_catalog().get_region_ids_at_level("PL", 2).is_empty(),
		"composite map registers no ADM2 regions")
	_test_adm1_fallbacks(directory)
	await _test_main_game_scene(directory)
	_finish()


func _test_country_display_names(directory: String, data: MapData) -> void:
	var catalog_file := FileAccess.open(directory.path_join("region_catalog.json"), FileAccess.READ)
	var catalog: Variant = JSON.parse_string(catalog_file.get_as_text()) if catalog_file != null else null
	_check_austrian_names(catalog, "generated catalog")
	var names := CountryDisplayNames.load_names()
	var expected := {"PL": "Polska", "DE": "Niemcy", "CZ": "Czechy",
		"SK": "Słowacja", "LT": "Litwa", "UA": "Ukraina"}
	var complete := not names.is_empty()
	for definition in data.get_catalog()._countries.values():
		complete = complete and not str(definition.name).strip_edges().is_empty() \
			and CountryDisplayNames.resolve(definition.id, definition.name, names) == definition.name
	_check(complete, "every loaded country has one display name while source names stay intact for untranslated names")
	for country_id in expected:
		var country = data.get_catalog().get_country(country_id)
		_check(country != null and country.name == expected[country_id],
			"country display name uses stable ID %s and Polish diacritics" % country_id)
	_check(CountryDisplayNames.resolve("GG", "Guernsey", names) == "Guernsey",
		"proper source names without a separate Polish equivalent are preserved")


func _check_austrian_names(catalog: Variant, context: String) -> void:
	var expected := {
		"AT-ADM1-AT-1": {"name": "Burgenland", "name_pl": "Burgenland", "source_name": "Burgenland"},
		"AT-ADM1-AT-2": {"name": "Kärnten", "name_pl": "Karyntia", "source_name": "Kärnten"},
		"AT-ADM1-AT-3": {"name": "Niederösterreich", "name_pl": "Dolna Austria", "source_name": "Niederösterreich"},
		"AT-ADM1-AT-4": {"name": "Oberösterreich", "name_pl": "Górna Austria", "source_name": "Oberösterreich"},
		"AT-ADM1-AT-5": {"name": "Salzburg", "name_pl": "Salzburg", "source_name": "Salzburg"},
		"AT-ADM1-AT-6": {"name": "Steiermark", "name_pl": "Styria", "source_name": "Steiermark"},
		"AT-ADM1-AT-7": {"name": "Tirol", "name_pl": "Tyrol", "source_name": "Tirol"},
		"AT-ADM1-AT-8": {"name": "Vorarlberg", "name_pl": "Vorarlberg", "source_name": "Vorarlberg"},
		"AT-ADM1-AT-9": {"name": "Wien", "name_pl": "Wiedeń", "source_name": "Wien"},
	}
	var regions: Dictionary = {}
	if catalog is Dictionary:
		for row in catalog.get("regions", []):
			if row is Dictionary:
				regions[str(row.get("id", ""))] = row
	for region_id in expected:
		var region: Dictionary = regions.get(region_id, {})
		var matches := not region.is_empty()
		if region.is_empty():
			_check(false, "%s contains %s" % [context, region_id])
			continue
		for field in expected[region_id]:
			matches = matches and str(region.get(field, "")) == expected[region_id][field]
		_check(matches, "%s preserves name, Polish name and source name for %s" % [context, region_id])


func _test_capitals(directory: String, data: MapData, hit_tester: HitTester) -> void:
	var loader := Labels.new()
	_check(loader.load_from_directory(directory, data.get_metadata(), data.get_catalog()) == OK,
		"composite label layer loads")
	var capitals := {}
	for label in loader.get_labels():
		if label.get("role") not in ["country_capital", "country_and_voivodeship_capital"]:
			continue
		var code: String = label.country_id
		var point := Vector2(label.map_position[0], label.map_position[1])
		var region = data.get_catalog().get_region(hit_tester.find_region(point))
		_check(not capitals.has(code) and region != null and region.country_id == code,
			"unique capital inside the displayed country: " + code)
		capitals[code] = label.name
	_check(capitals.size() == 45 and capitals.get("PL") == "Warszawa"
		and capitals.get("DE") == "Berlin" and capitals.get("UA") == "Kijów"
		and capitals.get("NL") == "Amsterdam", "national capitals use Polish names and retain Warsaw")


func _test_main_game_scene(directory: String) -> void:
	var main: Control = load("res://scenes/main.tscn").instantiate()
	main.set("data_directory", directory)
	root.add_child(main)
	for _frame in 8:
		await process_frame
	var initialized := bool(main.get("_data_initialized"))
	_check(initialized, "main gameplay scene starts from the composite map")
	if not initialized:
		main.queue_free()
		return
	var engine = main.get("simulation_engine")
	var renderer = main.get("renderer")
	var selection = main.get("selection_controller")
	var info_controller = main.get("region_info_controller")
	var camera: CameraController = main.get("camera")
	_check(engine.get_active_region_ids().size() == 16,
		"Polish simulation remains limited to 16 voivodeships")
	var loaded_data: MapData = main.get("_map_data")
	var overview_region_ids: Array[String] = renderer.get_region_ids()
	_check(loaded_data.get_adm1_country_ids().has("DE")
		and not loaded_data.is_adm1_country_loaded("DE")
		and loaded_data.get_region_ids().has("ADM0-DE")
		and overview_region_ids.has("ADM0-DE")
		and overview_region_ids.has("PL-ADM1-02")
		and not overview_region_ids.has("DE-ADM1-DE3"),
		"overview keeps German ADM0 and Polish ADM1 while the foreign package is unloaded")
	var adm1_definition = loaded_data.get_catalog().get_region("PL-ADM1-02")
	_check(adm1_definition != null and adm1_definition.administrative_unit_type == "voivodeship",
		"metadata registry supplies the stable type for ADM1 rows without a source unit type")
	_check(renderer.has_context_land() and renderer.get_context_triangle_count() > 0,
		"offline Natural Earth context renders outside the active Europe layer")
	_check(camera.camera_state.map_bounds == renderer.get_map_bounds()
		and camera.camera_state.camera_bounds == renderer.get_camera_bounds(),
		"camera extent is separate from unchanged active-map bounds")
	var closed_panel_min_zoom: float = camera.camera_state.min_zoom
	var closed_panel_fit_rect: Rect2 = camera.camera_state.fit_rect
	var poland_bounds := Rect2()
	for id in renderer.get_region_ids():
		if not id.begins_with("PL-ADM1-"):
			continue
		var region_bounds: Rect2 = selection.get_hit_tester().get_region_bounds(id)
		poland_bounds = poland_bounds.merge(region_bounds) if poland_bounds.has_area() else region_bounds
	var poland_screen := camera.map_to_screen(poland_bounds.get_center())
	_check(poland_screen.distance_to(camera.camera_state.fit_rect.get_center()) < 2.0,
		"Polish campaign opens with the camera centered on Poland")
	_check(is_equal_approx(camera.camera_state.zoom, 3.0), "Polish start zoom reveals neighboring countries at startup")
	var labels = main.get("map_label_layer")
	_check(labels != null and labels.is_city_marker_visible("DE:capital")
		and labels.is_city_marker_visible("PL-PRNG-144333"),
		"Berlin and Warsaw are visible on the main map at campaign start")
	main.call("_restore_view_state", {"camera_x": 400.0, "camera_y": 300.0, "zoom": 2.0,
		"map_mode": 0, "selected_region_id": "", "legend_expanded": false})
	var restored_poland_screen := camera.map_to_screen(poland_bounds.get_center())
	_check(is_equal_approx(camera.camera_state.zoom, 2.0)
		and restored_poland_screen.distance_to(camera.camera_state.fit_rect.get_center()) < 2.0,
		"older Poland saves keep their zoom and recenter safely on the new Europe map")
	var state = camera.camera_state
	await _check_berlin_selection_at_zoom(camera, selection, loaded_data, 1.0, "ADM0-DE")
	_check(state.min_zoom > closed_panel_min_zoom,
		"opening the region panel changes the maximum zoom-out fit")
	_check(not loaded_data.is_adm1_country_loaded("DE"),
		"clicking Germany in the ADM0 overview does not load its hidden ADM1 package")
	var portugal_bounds := loaded_data.get_region_spatial_bounds("ADM0-PT")
	if portugal_bounds.has_area():
		var portugal_center: Vector2 = portugal_bounds.get_center()
		var portugal_position: Vector2 = state.fit_rect.get_center() \
			- portugal_center * state.base_scale * 5.0
		camera.restore_view(portugal_position, 5.0)
		_check(not loaded_data.is_adm1_country_loaded("DE"),
			"detail zoom outside Germany does not load the off-screen German package")
	_check(info_controller.is_open(), "foreign country opens the existing information panel")
	await _check_berlin_selection_at_zoom(camera, selection, loaded_data, 5.0, "DE-ADM1-DE3")
	_check(loaded_data.is_adm1_country_loaded("DE")
		and renderer.get_region("DE-ADM1-DE3") != null and renderer.get_region("ADM0-DE") == null,
		"zooming over Germany replaces its ADM0 with the ready ADM1 package")
	await _check_berlin_selection_at_zoom(camera, selection, loaded_data, 1.0, "ADM0-DE")
	state = camera.camera_state
	var visible_bounds: Rect2 = renderer.get_camera_bounds()
	var minimum_position: Vector2 = state.fit_rect.get_center() \
		- visible_bounds.get_center() * state.base_scale * state.min_zoom
	camera.restore_view(minimum_position, state.min_zoom)
	var visible_rect := Rect2(camera.map_to_screen(visible_bounds.position),
		visible_bounds.size * state.get_effective_scale())
	var panel_rect: Rect2 = camera.get_global_transform().affine_inverse() \
		* main.region_info_panel.get_global_transform() \
		* Rect2(Vector2.ZERO, main.region_info_panel.size)
	var current_fit_rect: Rect2 = main.get_camera_fit_rect()
	var panel_fit_valid: bool = main.region_info_panel.is_visible_in_tree() \
		and state.fit_rect.end.x <= panel_rect.position.x + 0.1 \
		and state.fit_rect.position.distance_to(current_fit_rect.position) <= 0.1 \
		and state.fit_rect.size.distance_to(current_fit_rect.size) <= 0.1 \
		and state.fit_rect.end.x < closed_panel_fit_rect.end.x - 0.1 \
		and visible_rect.position.x >= state.fit_rect.position.x + state.fit_margin - 0.1 \
		and visible_rect.end.x <= state.fit_rect.end.x - state.fit_margin + 0.1 \
		and visible_rect.position.y >= state.fit_rect.position.y + state.fit_margin - 0.1 \
		and visible_rect.end.y <= state.fit_rect.end.y - state.fit_margin + 0.1
	if not panel_fit_valid:
		print("MAP_PANEL_FIT_DIAGNOSTICS %s" % JSON.stringify({
			"min_zoom": state.min_zoom, "closed_panel_fit_rect": closed_panel_fit_rect,
			"panel_visible": main.region_info_panel.is_visible_in_tree(),
			"panel_size": main.region_info_panel.size, "panel_rect": panel_rect,
			"fit_rect": state.fit_rect, "fit_margin": state.fit_margin,
			"camera_bounds": state.camera_bounds, "visible_rect": visible_rect,
			"selected_region_id": selection.get_selected_region_id()}))
	_check(panel_fit_valid, "open region panel is included in maximum zoom-out fit")
	var voivodeship = renderer.get_region("PL-ADM1-02")
	var voivodeship_anchor: Vector2 = voivodeship.get_interior_anchor()
	var voivodeship_position: Vector2 = state.fit_rect.get_center() \
		- voivodeship_anchor * state.base_scale * 3.3
	_check(camera.restore_view(voivodeship_position, 3.3),
		"camera enters the existing ADM1 view threshold")
	camera.click_requested.emit(camera.map_to_screen(voivodeship_anchor))
	_check(selection.get_selected_region_id() == "PL-ADM1-02",
		"Polish voivodeship remains selectable after opening the context and country panel")
	for zoom in [2.8, 3.2, 8.0, 24.0, 2.8, 5.0]:
		camera.restore_view(camera.camera_state.position, zoom)
		_check(selection.get_selected_region_id() == "PL-ADM1-02"
			and renderer.find_child("ADM2BorderLOD", true, false) == null,
			"zoom %sx keeps selection and exposes no county layer" % zoom)
	main.map_mode_controller.set_mode(1)
	_check(selection.get_selected_region_id() == "PL-ADM1-02", "map mode preserves the selected region")
	_test_legacy_save(main, poland_bounds)
	await _test_foreign_lazy_save_restore(main, directory)
	await _test_vienna_selection(directory, loaded_data, renderer, selection, camera)
	main.queue_free()


func _check_berlin_selection_at_zoom(camera: CameraController, selection: Variant,
		data: MapData, zoom: float, expected_id: String) -> void:
	var berlin := Vector2(2759.6840, 2663.9009)
	var state = camera.camera_state
	var position: Vector2 = state.fit_rect.get_center() - berlin * state.base_scale * zoom
	_check(camera.restore_view(position, zoom), "camera restores Berlin view at %.1fx" % zoom)
	if zoom >= 5.0:
		_check(not data.is_adm1_country_loaded("DE") and data.get_region_ids().has("ADM0-DE"),
			"Germany keeps ADM0 until the requested detail package is ready")
		camera.click_requested.emit(camera.map_to_screen(berlin))
		_check(selection.get_selected_region_id() == "ADM0-DE", "Berlin still selects ADM0 while waiting")
		var germany_ready: bool = await _wait_for_adm1_country(data, "DE")
		_check(germany_ready, "Germany ADM1 finishes loading at %.1fx before the click" % zoom)
	camera.click_requested.emit(camera.map_to_screen(berlin))
	_check(selection.get_selected_region_id() == expected_id,
		"Berlin click at %.1fx selects %s (got %s)" % [
			zoom, expected_id, selection.get_selected_region_id()])


func _test_vienna_selection(directory: String, data: MapData, renderer: Variant,
		selection: Variant, camera: CameraController) -> void:
	var label_loader := Labels.new()
	var label_status: Error = label_loader.load_from_directory(directory, data.get_metadata(), data.get_catalog())
	var vienna := Vector2.ZERO
	for label in label_loader.get_labels():
		if label.get("country_id") == "AT" and label.get("role") == "country_capital":
			vienna = Vector2(label.map_position[0], label.map_position[1])
			break
	_check(label_status == OK and vienna != Vector2.ZERO, "Vienna capital anchor is available")
	if label_status != OK or vienna == Vector2.ZERO:
		return
	var state = camera.camera_state
	var position: Vector2 = state.fit_rect.get_center() - vienna * state.base_scale * 5.0
	_check(camera.restore_view(position, 5.0), "camera zooms to Vienna")
	_check(not data.is_adm1_country_loaded("AT") and renderer.get_region("ADM0-AT") != null,
		"Vienna remains on the Austrian ADM0 until ADM1 finishes loading")
	await process_frame
	var austria_ready := await _wait_for_adm1_country(data, "AT")
	_check(austria_ready, "Austrian ADM1 package loads for the Vienna view")
	if not austria_ready:
		return
	_check(renderer.get_region("AT-ADM1-AT-9") != null and renderer.get_region("ADM0-AT") == null,
		"Austrian ADM1 replaces ADM0 in the focused view")
	camera.click_requested.emit(camera.map_to_screen(vienna))
	_check(selection.get_selected_region_id() == "AT-ADM1-AT-9",
		"Vienna selects AT-ADM1-AT-9")
	state = camera.camera_state
	position = state.fit_rect.get_center() - vienna * state.base_scale
	_check(camera.restore_view(position, 1.0), "camera zooms out from Vienna")
	camera.click_requested.emit(camera.map_to_screen(vienna))
	_check(selection.get_selected_region_id() == "ADM0-AT",
		"Vienna returns to ADM0-AT after zooming out")


func _test_foreign_lazy_save_restore(main: Control, directory: String) -> void:
	var camera: CameraController = main.get("camera")
	var berlin := Vector2(2759.6840, 2663.9009)
	var selected_region_id := "DE-ADM1-DE3"
	var state = camera.camera_state
	var position: Vector2 = state.fit_rect.get_center() - berlin * state.base_scale * 5.0
	_check(camera.restore_view(position, 5.0), "camera returns to Berlin before selecting its ADM1 region")
	var main_data: MapData = main.get("_map_data")
	var main_germany_ready: bool = await _wait_for_adm1_country(main_data, "DE")
	_check(main_germany_ready, "Germany ADM1 finishes loading before the foreign selection is saved")
	if not main_germany_ready:
		return
	camera.click_requested.emit(camera.map_to_screen(berlin))
	_check(main.selection_controller.get_selected_region_id() == selected_region_id,
		"the visible package supplies its ADM1 selection before saving")
	state = camera.camera_state
	position = state.fit_rect.get_center() - berlin * state.base_scale
	_check(camera.restore_view(position, 1.0), "camera zooms out to the ADM0 view before saving")
	_check(main.selection_controller.get_selected_region_id() == selected_region_id
		and main.renderer._country_border_layer._selected_country_id == "DE",
		"zooming out keeps the Berlin ID and highlights Germany at ADM0")

	var repository_path := "res://.godot/strategic-map-lazy-save-%d" % Time.get_ticks_usec()
	var service = main.get("_save_service")
	service.repository = SaveRepository.new(repository_path)
	var country_view_save: Dictionary = service.save("slot_01", main.simulation_engine,
		main.simulation_runner.clock, "Berlin ADM1 at ADM0", main.get("_save_compatibility"),
		main.call("_capture_view_state"))
	_check(country_view_save.success, "Berlin ADM1 selection and ADM0 view can be saved")
	if not country_view_save.success:
		_remove_test_tree(repository_path)
		return

	var country_view_main: Control = load("res://scenes/main.tscn").instantiate()
	country_view_main.set("data_directory", directory)
	root.add_child(country_view_main)
	for _frame in 8:
		await process_frame
	var country_view_data: MapData = country_view_main.get("_map_data")
	_check(country_view_main.get("_data_initialized")
		and not country_view_data.is_adm1_country_loaded("DE"),
		"a fresh ADM0 session keeps Germany's foreign ADM1 package unloaded")
	var country_view_restore: Dictionary = service.restore("slot_01",
		country_view_main.simulation_engine, country_view_main.simulation_runner.clock,
		country_view_main.get("_save_compatibility"))
	_check(country_view_restore.success, "Berlin ADM1 at ADM0 can be read in a fresh session")
	if not country_view_restore.success:
		country_view_main.queue_free()
		_remove_test_tree(repository_path)
		return
	country_view_main.call("_restore_view_state", country_view_restore.view)
	_check(country_view_main.selection_controller.is_selectable_region_id(selected_region_id)
		and country_view_main.selection_controller.get_selected_region_id() == selected_region_id
		and not country_view_data.is_adm1_country_loaded("DE")
		and country_view_main.renderer._country_border_layer._selected_country_id == "DE",
		"restoring the unloaded Berlin ADM1 ID keeps it logical and highlights Germany at ADM0")
	var country_view_camera: CameraController = country_view_main.get("camera")
	state = country_view_camera.camera_state
	position = state.fit_rect.get_center() - berlin * state.base_scale * 5.0
	_check(country_view_camera.restore_view(position, 5.0),
		"fresh ADM0 save can zoom back into Berlin")
	var country_view_germany_ready: bool = await _wait_for_adm1_country(country_view_data, "DE")
	_check(country_view_germany_ready, "Germany ADM1 loads asynchronously after the saved-view zoom")
	if not country_view_germany_ready:
		country_view_main.queue_free()
		_remove_test_tree(repository_path)
		return
	_check(country_view_main.selection_controller.get_selected_region_id() == selected_region_id
		and country_view_data.is_adm1_country_loaded("DE")
		and country_view_main.renderer.get_selection_overlay().visible
		and country_view_main.renderer.get_selection_overlay().has_cached_region(selected_region_id),
		"zooming back loads Germany and restores the selected Berlin outline")

	var portugal_bounds: Rect2 = country_view_data.get_region_spatial_bounds("ADM0-PT")
	var germany_bounds: Rect2 = country_view_data.get_region_spatial_bounds("ADM0-DE")
	_check(portugal_bounds.has_area() and germany_bounds.has_area(),
		"Portugal and Germany bounds are available for the off-country save")
	if not portugal_bounds.has_area() or not germany_bounds.has_area():
		country_view_main.queue_free()
		_remove_test_tree(repository_path)
		return
	var portugal_center: Vector2 = portugal_bounds.get_center()
	var pan_delta: Vector2 = country_view_camera.camera_state.fit_rect.get_center() \
		- country_view_camera.map_to_screen(portugal_center)
	country_view_camera.pan_by(pan_delta)
	var outside_germany := not country_view_camera.get_visible_map_rect().intersects(germany_bounds)
	_check(outside_germany, "camera pan moves the saved view outside Germany")
	_check(country_view_main.selection_controller.get_selected_region_id() == selected_region_id,
		"panning away keeps the selected Berlin ADM1 ID")
	var outside_save: Dictionary = service.save("slot_02",
		country_view_main.simulation_engine, country_view_main.simulation_runner.clock,
		"Berlin ADM1 off-country view", country_view_main.get("_save_compatibility"),
		country_view_main.call("_capture_view_state"))
	_check(outside_save.success, "off-country camera view with Berlin selected can be saved")
	if not outside_save.success:
		country_view_main.queue_free()
		_remove_test_tree(repository_path)
		return
	country_view_main.queue_free()
	await process_frame

	var outside_main: Control = load("res://scenes/main.tscn").instantiate()
	outside_main.set("data_directory", directory)
	root.add_child(outside_main)
	for _frame in 8:
		await process_frame
	var outside_data: MapData = outside_main.get("_map_data")
	var outside_restore: Dictionary = service.restore("slot_02", outside_main.simulation_engine,
		outside_main.simulation_runner.clock, outside_main.get("_save_compatibility"))
	_check(outside_main.get("_data_initialized") and outside_restore.success,
		"off-country Berlin save can be read by another fresh session")
	if outside_restore.success:
		outside_main.call("_restore_view_state", outside_restore.view)
		_check(not outside_data.is_adm1_country_loaded("DE")
			and outside_main.selection_controller.get_selected_region_id() == selected_region_id,
			"off-screen Berlin selection survives restore without loading Germany")
		var outside_camera: CameraController = outside_main.get("camera")
		state = outside_camera.camera_state
		position = state.fit_rect.get_center() - berlin * state.base_scale * 5.0
		_check(outside_camera.restore_view(position, 5.0),
			"off-country restored selection can return to Berlin")
		var outside_germany_ready: bool = await _wait_for_adm1_country(outside_data, "DE")
		_check(outside_germany_ready, "Germany ADM1 loads after returning from the off-country save")
		_check(outside_data.is_adm1_country_loaded("DE")
			and outside_main.selection_controller.get_selected_region_id() == selected_region_id
			and outside_main.renderer.get_selection_overlay().visible
			and outside_main.renderer.get_selection_overlay().has_cached_region(selected_region_id),
			"returning to Berlin loads its package and restores the saved selection outline")
	outside_main.queue_free()
	_remove_test_tree(repository_path)

func _test_adm1_fallbacks(source_directory: String) -> void:
	var index_file := FileAccess.open(source_directory.path_join("adm1_geometry_index.json"), FileAccess.READ)
	var index: Variant = JSON.parse_string(index_file.get_as_text()) if index_file != null else null
	_check(index is Dictionary and index.get("countries") is Array,
		"metadata-only ADM1 index is available for fallback checks")
	if not index is Dictionary:
		return
	var geometry_fixture := "user://neighbor-adm1-bad-geometry-%d" % Time.get_ticks_usec()
	var mesh_fixture := "user://neighbor-adm1-bad-mesh-%d" % Time.get_ticks_usec()
	var files := ["region_catalog.json", "map_geometry.json", "map_meshes.json",
		"country_spatial_index.json", "adm1_geometry_index.json"]
	for fixture in [geometry_fixture, mesh_fixture]:
		for filename in files:
			_check(_copy_map_file(source_directory.path_join(filename), fixture.path_join(filename)),
				"copy base map product for ADM1 fallback test: " + filename)
		for entry in index.countries:
			for filename in [entry.geometry_file, entry.mesh_file]:
				var folder := str(filename).get_base_dir()
				_check(_copy_map_file(source_directory.path_join(filename), fixture.path_join(filename)),
					"copy per-country ADM1 product for fallback test: " + folder)
	var broken_geometry := FileAccess.open(geometry_fixture.path_join("adm1_geometry/CZ.json"), FileAccess.WRITE)
	if broken_geometry != null:
		broken_geometry.store_string("{broken geometry")
		broken_geometry.close()
	var geometry_fallback := MapData.new()
	var status: Error = geometry_fallback.load_from_directory(geometry_fixture, "")
	_check(status == OK and geometry_fallback.get_region_ids().has("ADM0-CZ")
		and not geometry_fallback.get_region_ids().has("CZ-ADM1-CZ010"),
		"a corrupt Czech geometry leaves its base ADM0 active")
	var geometry_diagnostic := false
	for diagnostic in geometry_fallback.get_load_diagnostics():
		geometry_diagnostic = geometry_diagnostic or str(diagnostic).contains("CZ")
	_check(geometry_diagnostic, "corrupt ADM1 geometry produces a diagnostic")
	if status == OK:
		var geometry_meshes := MeshData.new()
		_check(geometry_meshes.load_from_directory(geometry_fixture, geometry_fallback) == OK,
			"base and remaining neighboring meshes load after a geometry fallback")
	var broken_mesh := FileAccess.open(mesh_fixture.path_join("adm1_meshes/DE.json"), FileAccess.WRITE)
	if broken_mesh != null:
		broken_mesh.store_string("corrupt mesh")
		broken_mesh.close()
	var mesh_fallback := MapData.new()
	status = mesh_fallback.load_from_directory(mesh_fixture, "")
	_check(status == OK and mesh_fallback.get_region_ids().has("DE-ADM1-DE3"),
		"valid German geometry loads before the mesh fallback")
	if status == OK:
		var mesh_loader := MeshData.new()
		status = mesh_loader.load_from_directory(mesh_fixture, mesh_fallback)
		_check(status == OK and mesh_fallback.get_region_ids().has("ADM0-DE")
			and not mesh_fallback.get_region_ids().has("DE-ADM1-DE3"),
			"a corrupt German mesh restores the matching ADM0 geometry and mesh")
		var mesh_diagnostic := false
		for diagnostic in mesh_fallback.get_load_diagnostics():
			mesh_diagnostic = mesh_diagnostic or str(diagnostic).contains("DE")
		_check(mesh_diagnostic, "corrupt ADM1 mesh produces a diagnostic")
	_remove_test_tree(geometry_fixture)
	_remove_test_tree(mesh_fixture)
	_test_adm1_index_fallbacks(source_directory)


func _test_adm1_index_fallbacks(source_directory: String) -> void:
	var missing_fixture := _copy_adm1_index_fixture(source_directory, "missing-de")
	var missing_index: Variant = _read_adm1_index(missing_fixture)
	if missing_index is Dictionary and missing_index.get("countries") is Array:
		var retained_entries: Array = []
		for entry in missing_index.countries:
			if not entry is Dictionary or entry.get("country_id") != "DE":
				retained_entries.append(entry)
		missing_index.countries = retained_entries
		_check(_write_adm1_index(missing_fixture, missing_index),
			"write ADM1 index fixture with a missing Germany entry")
		_check_adm1_index_fallback(missing_fixture, "DE", "missing")
	else:
		_check(false, "read ADM1 index fixture for missing Germany entry")
	_remove_test_tree(missing_fixture)

	var empty_fixture := _copy_adm1_index_fixture(source_directory, "empty-cz")
	var empty_index: Variant = _read_adm1_index(empty_fixture)
	if empty_index is Dictionary and empty_index.get("countries") is Array:
		for i in range(empty_index.countries.size()):
			var entry: Variant = empty_index.countries[i]
			if entry is Dictionary and entry.get("country_id") == "CZ":
				empty_index.countries[i] = {"country_id": "CZ"}
		_check(_write_adm1_index(empty_fixture, empty_index),
			"write ADM1 index fixture with empty Czech metadata")
		_check_adm1_index_fallback(empty_fixture, "CZ", "empty")
	else:
		_check(false, "read ADM1 index fixture for empty Czech metadata")
	_remove_test_tree(empty_fixture)

	var duplicate_fixture := _copy_adm1_index_fixture(source_directory, "duplicate-sk")
	var duplicate_index: Variant = _read_adm1_index(duplicate_fixture)
	if duplicate_index is Dictionary and duplicate_index.get("countries") is Array:
		var duplicate_entry := {}
		for entry in duplicate_index.countries:
			if entry is Dictionary and entry.get("country_id") == "SK":
				duplicate_entry = entry.duplicate(true)
				break
		_check(not duplicate_entry.is_empty(), "find Slovakia index entry for duplicate fixture")
		if not duplicate_entry.is_empty():
			duplicate_index.countries.append(duplicate_entry)
			_check(_write_adm1_index(duplicate_fixture, duplicate_index),
				"write ADM1 index fixture with a duplicate Slovakia entry")
			_check_adm1_index_fallback(duplicate_fixture, "SK", "duplicate")
	else:
		_check(false, "read ADM1 index fixture for duplicate Slovakia entry")
	_remove_test_tree(duplicate_fixture)

	var null_fixture := _copy_adm1_index_fixture(source_directory, "null-reconciliation-de")
	var null_index: Variant = _read_adm1_index(null_fixture)
	var null_entry_found := false
	if null_index is Dictionary and null_index.get("countries") is Array:
		for entry in null_index.countries:
			if entry is Dictionary and entry.get("country_id") == "DE":
				entry["reconciliation"] = null
				null_entry_found = true
				break
		_check(null_entry_found, "find Germany index entry for null reconciliation fixture")
		if null_entry_found:
			_check(_write_adm1_index(null_fixture, null_index),
				"write ADM1 index fixture with null reconciliation metadata")
			_check_adm1_index_fallback(null_fixture, "DE", "reconciliation metadata")
	else:
		_check(false, "read ADM1 index fixture for null reconciliation metadata")
	_remove_test_tree(null_fixture)

	var array_fixture := _copy_adm1_index_fixture(source_directory, "array-reconciliation-cz")
	var array_index: Variant = _read_adm1_index(array_fixture)
	var array_entry_found := false
	if array_index is Dictionary and array_index.get("countries") is Array:
		for entry in array_index.countries:
			if entry is Dictionary and entry.get("country_id") == "CZ":
				entry["reconciliation"] = []
				array_entry_found = true
				break
		_check(array_entry_found, "find Czech index entry for array reconciliation fixture")
		if array_entry_found:
			_check(_write_adm1_index(array_fixture, array_index),
				"write ADM1 index fixture with array reconciliation metadata")
			_check_adm1_index_fallback(array_fixture, "CZ", "reconciliation metadata")
	else:
		_check(false, "read ADM1 index fixture for array reconciliation metadata")
	_remove_test_tree(array_fixture)

	_test_reconciliation_audit_fallback(source_directory, "coverage_valid", false)
	_test_reconciliation_audit_fallback(source_directory, "symmetric_difference_m2", 0.11)
	_test_reconciliation_audit_fallback(source_directory, "boundary_hausdorff_m", 125.01)
	_test_reconciliation_audit_fallback(source_directory, "maximum_boundary_hausdorff_m", 126.0)
	_test_identity_dataset_fallback(source_directory)

	var missing_out_of_view_fixture := _copy_adm1_index_fixture(source_directory, "missing-out-of-view-ru")
	var missing_out_of_view_index: Variant = _read_adm1_index(missing_out_of_view_fixture)
	var russian_entry_found := false
	if missing_out_of_view_index is Dictionary and missing_out_of_view_index.get("countries") is Array:
		for entry in missing_out_of_view_index.countries:
			if entry is Dictionary and entry.get("country_id") == "RU" \
					and entry.get("reconciliation") is Dictionary \
					and entry.reconciliation.get("out_of_view_region_ids") is Array \
					and not entry.reconciliation.out_of_view_region_ids.is_empty():
				entry.reconciliation.out_of_view_region_ids.pop_back()
				russian_entry_found = true
				break
		_check(russian_entry_found, "find Russian index entry for source coverage audit fixture")
		if russian_entry_found:
			_check(_write_adm1_index(missing_out_of_view_fixture, missing_out_of_view_index),
				"write Russian index fixture with incomplete out-of-view source IDs")
			_check_adm1_index_fallback(missing_out_of_view_fixture, "RU", "identity registry")
	else:
		_check(false, "read Russian index fixture for source coverage audit")
	_remove_test_tree(missing_out_of_view_fixture)


func _test_reconciliation_audit_fallback(source_directory: String, audit_field: String,
		replacement: Variant) -> void:
	var fixture := _copy_adm1_index_fixture(source_directory,
		"invalid-de-audit-%s" % audit_field)
	var index: Variant = _read_adm1_index(fixture)
	var entry_found := false
	if index is Dictionary and index.get("countries") is Array:
		for entry in index.countries:
			if entry is Dictionary and entry.get("country_id") == "DE" \
					and entry.get("reconciliation") is Dictionary \
					and entry.reconciliation.get("after_reconciliation") is Dictionary:
				entry.reconciliation.after_reconciliation[audit_field] = replacement
				entry_found = true
				break
	_check(entry_found, "find German %s audit field for rejection fixture" % audit_field)
	if entry_found:
		_check(_write_adm1_index(fixture, index),
			"write invalid German %s reconciliation audit" % audit_field)
		_check_adm1_index_fallback(fixture, "DE", "reconciliation audit")
	_remove_test_tree(fixture)


func _test_identity_dataset_fallback(source_directory: String) -> void:
	var fixture := _copy_adm1_index_fixture(source_directory, "invalid-de-identity-dataset")
	var index: Variant = _read_adm1_index(fixture)
	var entry_found := false
	if index is Dictionary and index.get("countries") is Array:
		for entry in index.countries:
			if entry is Dictionary and entry.get("country_id") == "DE":
				entry["identity_dataset_ids"] = ["unexpected-dataset"]
				entry_found = true
				break
	_check(entry_found, "find German identity dataset list for rejection fixture")
	if entry_found:
		_check(_write_adm1_index(fixture, index),
			"write German index entry with a mismatched identity dataset")
		_check_adm1_index_fallback(fixture, "DE", "geometry resource")
	_remove_test_tree(fixture)


func _copy_adm1_index_fixture(source_directory: String, suffix: String) -> String:
	var fixture := "user://neighbor-adm1-index-%s-%d" % [suffix, Time.get_ticks_usec()]
	for filename in ["region_catalog.json", "map_geometry.json", "map_meshes.json",
			"country_spatial_index.json", "adm1_geometry_index.json"]:
		_check(_copy_map_file(source_directory.path_join(filename), fixture.path_join(filename)),
			"copy base map product for ADM1 index fixture: " + filename)
	var source_index: Variant = _read_adm1_index(source_directory)
	if source_index is Dictionary and source_index.get("countries") is Array:
		for entry in source_index.countries:
			if not entry is Dictionary:
				continue
			for filename in [entry.get("geometry_file", ""), entry.get("mesh_file", "")]:
				if filename is String and not filename.is_empty():
					_check(_copy_map_file(source_directory.path_join(filename), fixture.path_join(filename)),
						"copy ADM1 index fixture resource: " + filename)
	return fixture


func _read_adm1_index(directory: String) -> Variant:
	var file := FileAccess.open(directory.path_join("adm1_geometry_index.json"), FileAccess.READ)
	return JSON.parse_string(file.get_as_text()) if file != null else null


func _write_adm1_index(directory: String, index: Dictionary) -> bool:
	var file := FileAccess.open(directory.path_join("adm1_geometry_index.json"), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(index))
	file.close()
	return true


func _check_adm1_index_fallback(directory: String, failed_country: String,
		diagnostic_text: String) -> void:
	var fallback := MapData.new()
	var status: Error = fallback.load_from_directory(directory, "", "res://data/europe/country_catalog.json")
	var region_ids := fallback.get_region_ids()
	var failed_adm1_count := 0
	for region_id in region_ids:
		if region_id.begins_with(failed_country + "-ADM1-"):
			failed_adm1_count += 1
	_check(status == OK and region_ids.has("ADM0-" + failed_country) and failed_adm1_count == 0,
			"%s ADM1 index entry keeps its ADM0 active" % failed_country)
	var expected_counts := {"AT": 9, "BY": 7, "DE": 16, "CZ": 14, "LT": 10, "RU": 61, "SK": 8, "UA": 25}
	for country_id in expected_counts:
		if country_id == failed_country:
			continue
		var loaded_count := 0
		for region_id in region_ids:
			if region_id.begins_with(country_id + "-ADM1-"):
				loaded_count += 1
		_check(loaded_count == expected_counts[country_id],
			"%s ADM1 resources still load when %s index entry is invalid" % [country_id, failed_country])
	var diagnostic_found := false
	for diagnostic in fallback.get_load_diagnostics():
		if str(diagnostic).contains(failed_country) and str(diagnostic).contains(diagnostic_text):
			diagnostic_found = true
	_check(diagnostic_found, "%s ADM1 index failure reports a diagnostic" % failed_country)


func _copy_map_file(source_path: String, destination_path: String) -> bool:
	var source_file := FileAccess.open(source_path, FileAccess.READ)
	if source_file == null:
		return false
	var absolute_destination := ProjectSettings.globalize_path(destination_path)
	DirAccess.make_dir_recursive_absolute(absolute_destination.get_base_dir())
	var destination_file := FileAccess.open(absolute_destination, FileAccess.WRITE)
	if destination_file == null:
		return false
	destination_file.store_buffer(source_file.get_buffer(source_file.get_length()))
	return true


func _remove_test_tree(path: String) -> void:
	var absolute_path := ProjectSettings.globalize_path(path)
	var directory := DirAccess.open(absolute_path)
	if directory == null:
		return
	for filename in directory.get_files():
		DirAccess.remove_absolute(absolute_path.path_join(filename))
	for folder in directory.get_directories():
		_remove_test_tree(absolute_path.path_join(folder))
	DirAccess.remove_absolute(absolute_path)


func _wait_for_adm1_country(data: MapData, country_id: String) -> bool:
	var waited_frames := 0
	while not data.is_adm1_country_loaded(country_id) and not data.is_adm1_country_failed(country_id) \
			and waited_frames < 900:
		await process_frame
		waited_frames += 1
	return data.is_adm1_country_loaded(country_id)


func _test_legacy_save(main: Control, poland_bounds: Rect2) -> void:
	var engine = main.simulation_engine
	var clock = main.simulation_runner.clock
	var service = main._save_service
	var test_directory := "res://.godot/strategic-map-save-%d" % Time.get_ticks_usec()
	service.repository = SaveRepository.new(test_directory)
	var region_id := "PL-ADM1-02"
	var legacy_view := {"camera_x": 400.0, "camera_y": 300.0, "zoom": 2.0,
		"map_mode": 0, "selected_region_id": region_id, "legend_expanded": false}
	var date: String = engine.get_current_date()
	var started: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": region_id, "scale": "SMALL"})
	_check(started.success, "a Polish voivodeship can start an investment")
	var budget = engine.get_investment_budget("PL")
	var saved: Dictionary = service.save("slot_01", engine, clock, "Poland before Europe",
		main._save_compatibility, legacy_view)
	_check(saved.success, "writes the legacy Poland view without a map CRS")
	if saved.success:
		engine.step()
		var restored: Dictionary = service.restore("slot_01", engine, clock, main._save_compatibility)
		_check(restored.success, "reads the older view through the save and restore service")
		if restored.success:
			main._restore_view_state(restored.view)
			_check(main.selection_controller.get_selected_region_id() == region_id
				and main.camera.map_to_screen(poland_bounds.get_center()).distance_to(
					main.camera.camera_state.fit_rect.get_center()) < 2.0,
				"reading the legacy save recenters the camera and restores the ADM1 ID")
			_check(engine.get_active_region_ids().size() == 16 and engine.get_current_date() == date
				and engine.get_investment_budget("PL") == budget and not engine.get_active_investment(region_id).is_empty(),
				"reading the legacy save preserves all regions, the date, budget and active investment")
			var unknown_view: Dictionary = restored.view.duplicate(true)
			unknown_view.selected_region_id = "PL-ADM2-0201"
			main._restore_view_state(unknown_view)
			_check(main.selection_controller.get_selected_region_id().is_empty(),
				"an unknown legacy selection clears without selecting a different region")


func _check(condition: bool, message: String) -> void:
	assertions += 1
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)


func _finish() -> void:
	print("Composite map tests: %d passed, %d failed" % [assertions - failures, failures])
	quit(1 if failures else 0)
