extends SceneTree

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MapContextData = preload("res://scripts/data/map_context_data_loader.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const CERTIFICATE_BUNDLE := "res://third_party/certifi/cacert.pem"


func _initialize() -> void:
	call_deferred("_verify")


func _verify() -> void:
	if OS.get_name() == "Windows" and ProjectSettings.get_setting_with_override(
		"network/tls/certificate_bundle_override"
	) != CERTIFICATE_BUNDLE:
		_fail("Windows TLS CA bundle setting is missing from PCK")
		return
	var certificate_file := FileAccess.open(CERTIFICATE_BUNDLE, FileAccess.READ)
	if certificate_file == null:
		_fail("TLS CA bundle is missing from PCK")
		return
	if certificate_file.get_as_text().count("-----BEGIN CERTIFICATE-----") < 50:
		_fail("TLS CA bundle is incomplete in PCK")
		return
	certificate_file.close()

	var directory := "res://data/generated/europe-game-5.1.1-prg-2025"
	if FileAccess.file_exists("res://data/sources/terc-2025.zip"):
		_fail("build-only TERC archive is unexpectedly included in PCK")
		return
	if not FileAccess.file_exists(directory.path_join("region_catalog.json")):
		_fail("composite dataset is missing from PCK")
		return
	for product in ["map_context_meshes.json", "source/natural-earth-context/manifest.json",
			"adm2_region_catalog.json", "adm2_borders_lod1.json", "adm2_borders_lod2.json"]:
		if not FileAccess.file_exists(directory.path_join(product)):
			_fail("required map product is missing from PCK: " + product)
			return
	var data := MapData.new()
	if data.load_from_directory(directory, "") != OK:
		_fail("dataset failed to load: " + data.get_last_error())
		return
	if data.get_metadata().get("projected_crs") != "EPSG:3035":
		_fail("expected EPSG:3035")
		return
	if data.get_region_ids().size() != 66:
		_fail("expected 66 rendered regions")
		return
	if not data.has_adm2() or data.get_adm2_lod_vertices(1).size() < 2 \
			or data.get_adm2_lod_vertices(2).size() < 2:
		_fail("ADM2 catalog or border LOD products are unavailable in PCK: " + data.get_adm2_warning())
		return
	var context_data := MapContextData.new()
	if context_data.load_from_directory(directory, data) != OK or context_data.get_components().is_empty():
		_fail("context map mesh is unavailable in PCK: " + context_data.get_last_error())
		return
	var main: Control = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for _frame in 8:
		await process_frame
	if not bool(main.get("_data_initialized")):
		_fail("main gameplay scene failed to initialize")
		return
	var renderer = main.get("renderer")
	var engine = main.get("simulation_engine")
	if renderer.get_region_ids().size() != 66 or engine.get_active_region_ids().size() != 16:
		_fail("expected 66 rendered regions and 16 simulated regions")
		return
	if not renderer.has_context_land() or not renderer.is_context_land_visible() \
			or renderer.get_context_mesh_count() <= 0 \
			or renderer.get_context_triangle_count() <= 0:
		_fail("context land layer is not visible in the exported scene")
		return
	var labels = main.get("map_label_layer")
	if labels == null or not labels.is_city_marker_visible("DE:capital"):
		_fail("Berlin capital marker is missing from the package")
		return
	var camera: CameraController = main.get("camera")
	var state = camera.camera_state
	camera.restore_view(state.fit_rect.get_center() - state.map_bounds.get_center() * state.base_scale, 1.0)
	var selection = main.get("selection_controller")
	camera.click_requested.emit(camera.map_to_screen(Vector2(2532.8478, 2829.4004)))
	if selection.get_selected_region_id() != "ADM0-DE":
		_fail("Germany could not be selected")
		return
	print("PCK VERIFY: PASS EPSG:3035 | context visible | ADM2 LOD1+2 available | 66 rendered | 16 simulated | Germany selectable | Berlin capital visible")
	main.queue_free()
	quit(0)


func _fail(reason: String) -> void:
	printerr("FAIL: PCK verify: " + reason)
	quit(1)
