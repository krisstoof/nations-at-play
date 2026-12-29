extends SceneTree

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MapContextData = preload("res://scripts/data/map_context_data_loader.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const CERTIFICATE_BUNDLE := "res://third_party/certifi/cacert.pem"


func _initialize() -> void:
	call_deferred("_verify")


func _verify() -> void:
	var pck_path := ""
	for argument_index in OS.get_cmdline_user_args().size():
		var argument := OS.get_cmdline_user_args()[argument_index]
		if argument.begins_with("--pck="):
			pck_path = argument.trim_prefix("--pck=")
	if pck_path.is_empty() or not ProjectSettings.load_resource_pack(pck_path):
		_fail("Windows PCK could not be mounted for its offline probe")
		return
	var startup_started_usec := Time.get_ticks_usec()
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

	var relief_notice := FileAccess.get_file_as_string("res://data/relief/NOTICE.txt")
	if not FileAccess.file_exists("res://data/relief/index.json") \
			or not relief_notice.contains("Copernicus WorldDEM-30"):
		_fail("relief index or source notice is missing from PCK")
		return
	for spacing in [4000, 1000, 500]:
		var raster := FileAccess.open("res://data/relief/relief-%d.png.bin" % spacing, FileAccess.READ)
		if raster == null or raster.get_buffer(8).hex_encode() != "89504e470d0a1a0a":
			_fail("relief raster is missing from PCK at %d m" % spacing)
			return

	var directory := "res://data/generated/europe-game-5.1.1-prg-2025"
	if FileAccess.file_exists("res://data/sources/terc-2025.zip"):
		_fail("build-only TERC archive is unexpectedly included in PCK")
		return
	if not FileAccess.file_exists(directory.path_join("region_catalog.json")):
		_fail("composite dataset is missing from PCK")
		return
	var expect_binary := "--expect-binary" in OS.get_cmdline_user_args()
	var geometry_bin_present := FileAccess.file_exists(directory.path_join("geometry.bin"))
	var geometry_manifest_present := FileAccess.file_exists(directory.path_join("geometry-manifest.json"))
	if (expect_binary and not (geometry_bin_present and geometry_manifest_present)) \
			or (not expect_binary and (geometry_bin_present or geometry_manifest_present)):
		_fail("PCK geometry format mismatch (binary=%s, manifest=%s, expected=%s)" % [
			geometry_bin_present, geometry_manifest_present, expect_binary])
		return
	for product in ["source/natural-earth-context/manifest.json", "adm2_region_catalog.json",
			"composite_map_metadata.json", "source/bdot10k/manifest.json"]:
		if not FileAccess.file_exists(directory.path_join(product)):
			_fail("required map product is missing from PCK: " + product)
			return
	var full_geometry_products := ["map_geometry.json", "map_meshes.json", "map_context_meshes.json",
		"map_polish_outlines.json", "adm2_borders_lod1.json", "adm2_borders_lod2.json"]
	for product in full_geometry_products:
		var exists := FileAccess.file_exists(directory.path_join(product))
		if (expect_binary and exists) or (not expect_binary and not exists):
			_fail("PCK geometry duplication policy failed for " + product)
			return
	var bdot_file := FileAccess.open(directory.path_join("source/bdot10k/manifest.json"), FileAccess.READ)
	var bdot_manifest: Variant = JSON.parse_string(bdot_file.get_as_text()) if bdot_file != null else null
	if not bdot_manifest is Dictionary \
			or bdot_manifest.get("dataset_id") != "bdot10k-ot-ptwp-a" \
			or bdot_manifest.get("source_release") != "2026-12-23" \
			or bdot_manifest.get("license") != "Free use for any purpose" \
			or not str(bdot_manifest.get("attribution", "")).contains("BDOT10k"):
		_fail("BDOT10k source, release, attribution or reuse terms are missing from PCK")
		return
	var composite_file := FileAccess.open(directory.path_join("composite_map_metadata.json"), FileAccess.READ)
	var composite_metadata: Variant = JSON.parse_string(composite_file.get_as_text()) \
		if composite_file != null else null
	if not composite_metadata is Dictionary:
		_fail("composite provenance metadata is missing or invalid in PCK")
		return
	var mask: Dictionary = composite_metadata.get("surface_water_mask", {})
	var bdot_layer_found := false
	for layer_value in composite_metadata.get("layers", []):
		if not layer_value is Dictionary or layer_value.get("dataset_id") != "bdot10k-ot-ptwp-a":
			continue
		bdot_layer_found = layer_value.get("license") == bdot_manifest.get("license") \
			and layer_value.get("manifest_path") == "source/bdot10k/manifest.json" \
			and layer_value.get("source_release") == bdot_manifest.get("source_release")
		break
	if mask.get("dataset_id") != "bdot10k-ot-ptwp-a" \
			or mask.get("source_archive_sha256") != bdot_manifest.get("sha256") \
			or not bdot_layer_found:
		_fail("BDOT10k mask provenance does not match the packaged source manifest")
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
	if data.get_polish_outlines().is_empty():
		_fail("Polish political and hydrography outlines are unavailable in PCK")
		return
	if not data.has_adm2():
		_fail("ADM2 catalog or border LOD products are unavailable in PCK: " + data.get_adm2_warning())
		return
	var lod1_started_usec := Time.get_ticks_usec()
	var lod1_vertices := data.get_adm2_lod_vertices(1)
	var lod1_usec := Time.get_ticks_usec() - lod1_started_usec
	var lod2_started_usec := Time.get_ticks_usec()
	var lod2_vertices := data.get_adm2_lod_vertices(2)
	var lod2_usec := Time.get_ticks_usec() - lod2_started_usec
	if lod1_vertices.size() < 2 or lod2_vertices.size() < 2:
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
	var startup_usec := Time.get_ticks_usec() - startup_started_usec
	print("PCK METRICS startup_us=%d lod1_us=%d lod2_us=%d peak_static_bytes=%d" % [
		startup_usec, lod1_usec, lod2_usec, OS.get_static_memory_peak_usage()])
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
	print("PCK VERIFY: PASS EPSG:3035 | context visible | ADM2 LOD1+2 available | BDOT10k source and license verified | 66 rendered | 16 simulated | Germany selectable | Berlin capital visible")
	main.queue_free()
	quit(0)


func _fail(reason: String) -> void:
	printerr("FAIL: PCK verify: " + reason)
	quit(1)
