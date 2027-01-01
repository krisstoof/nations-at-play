extends SceneTree

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MapContextData = preload("res://scripts/data/map_context_data_loader.gd")
const PopulationMode = preload("res://scripts/map/modes/population_map_mode.gd")
const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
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
	for product in ["map_context_meshes.json", "map_hydrography.json", "adm1_geometry_index.json",
			"source/natural-earth-context/manifest.json", "source/natural-earth-admin1/manifest.json",
			"source/hydrography/natural-earth-manifest.json",
			"source/nuts-2024/manifest.json", "composite_map_metadata.json", "source/bdot10k/manifest.json"]:
		if not FileAccess.file_exists(directory.path_join(product)):
			_fail("required map product is missing from PCK: " + product)
			return
	for build_input in [
		"res://data/raw/ne_10m_admin_1_states_provinces.zip",
		"res://data/raw/NUTS_AT_2024.csv",
		"res://data/generated/natural-earth-admin1-5.1.1/DE.json",
		"res://data/generated/natural-earth-admin1-5.1.1/AT.json",
		"res://data/generated/natural-earth-admin1-5.1.1/CZ.json",
		"res://data/generated/natural-earth-admin1-5.1.1/BY.json",
		"res://data/generated/natural-earth-admin1-5.1.1/LT.json",
		"res://data/generated/natural-earth-admin1-5.1.1/RU.json",
		"res://data/generated/natural-earth-admin1-5.1.1/SK.json",
		"res://data/generated/natural-earth-admin1-5.1.1/UA.json",
		"res://data/generated/europe-5.1.1/countries.json",
		"res://data/generated/europe-5.1.1/geometry/DE.json",
		"res://data/generated/prg-pl-2025/map_geometry.json",
	]:
		if FileAccess.file_exists(build_input):
			_fail("unneeded build input is unexpectedly included in PCK: " + build_input)
			return
	var index_file := FileAccess.open(directory.path_join("adm1_geometry_index.json"), FileAccess.READ)
	var adm1_index: Variant = JSON.parse_string(index_file.get_as_text()) if index_file != null else null
	if not adm1_index is Dictionary or not adm1_index.get("countries") is Array \
			or adm1_index.countries.size() != 8 or adm1_index.has("regions"):
		_fail("neighbor ADM1 package index is missing, invalid or contains full geometry")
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
	var hydrography: Dictionary = data.get_hydrography()
	if hydrography.get("rivers", []).size() != 11 or hydrography.get("lakes", []).size() != 8:
		_fail("curated European hydrography product is missing or incomplete in PCK")
		return
	if data.get_metadata().get("projected_crs") != "EPSG:3035":
		_fail("expected EPSG:3035")
		return
	if data.get_region_ids().size() != 208:
		_fail("expected 208 in-view rendered regions")
		return
	if data.get_polish_outlines().is_empty():
		_fail("Polish political and hydrography outlines are unavailable in PCK")
		return
	for product in ["adm2_region_catalog.json", "adm2_borders_lod1.json", "adm2_borders_lod2.json"]:
		if FileAccess.file_exists(directory.path_join(product)):
			_fail("Offline county product is unexpectedly included in PCK: " + product)
			return
	if data.get_catalog().get_region_ids_at_level("PL", 1).size() != 16 \
			or data.get_catalog().get_region_ids_at_level("AT", 1).size() != 9 \
			or data.get_catalog().get_region_ids_at_level("BY", 1).size() != 7 \
			or data.get_catalog().get_region_ids_at_level("DE", 1).size() != 16 \
			or data.get_catalog().get_region_ids_at_level("CZ", 1).size() != 14 \
			or data.get_catalog().get_region_ids_at_level("LT", 1).size() != 10 \
			or data.get_catalog().get_region_ids_at_level("RU", 1).size() != 61 \
			or data.get_catalog().get_region_ids_at_level("SK", 1).size() != 8 \
			or data.get_catalog().get_region_ids_at_level("UA", 1).size() != 25 \
			or not data.get_catalog().get_region_ids_at_level("PL", 2).is_empty():
		_fail("expected complete in-view PL and eight-country neighbor ADM1 coverage with no ADM2 map entries")
		return
	var catalog_file := FileAccess.open(directory.path_join("region_catalog.json"), FileAccess.READ)
	var packaged_catalog: Variant = JSON.parse_string(catalog_file.get_as_text()) \
		if catalog_file != null else null
	if not _austrian_names_match(packaged_catalog):
		_fail("Austrian name, Polish name and Natural Earth source name do not match in PCK")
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
	var main_data: MapData = main.get("_map_data")
	if not main_data.get_population_error().is_empty():
		_fail("population snapshots failed to load from the exported PCK: " + main_data.get_population_error())
		return
	var population_catalog = main_data.get_catalog()
	var poland_total := 0
	var simulation_reader = engine.get_reader()
	for region_id in engine.get_active_region_ids():
		var value: Variant = simulation_reader.get_region_population(region_id)
		if not value is int:
			_fail("active Polish region has no simulation population: " + region_id)
			return
		poland_total += value
	var germany := population_catalog.get_population_snapshot("ADM0-DE")
	var bavaria := population_catalog.get_population_snapshot("DE-ADM1-DE2")
	var andorra := population_catalog.get_population_snapshot("ADM0-AD")
	var bavaria_region = population_catalog.get_region("DE-ADM1-DE2")
	if engine.get_active_region_ids().size() != 16 or poland_total != 37489087 \
			or population_catalog.get_region("ADM0-PL") != null \
			or population_catalog.get_population_snapshot("PL-ADM1-14").total_population != 5508322 \
			or germany == null or germany.total_population != 83577140 \
			or bavaria == null or bavaria.total_population != 13248928 \
			or andorra == null or andorra.total_population != 81938 \
			or bavaria_region == null or bavaria_region.name != "Bayern" \
			or bavaria_region.name_pl != "Bawaria":
		_fail("PCK population totals, German identity, or 16-region Polish simulation are incorrect")
		return
	if engine.get_active_region_ids().size() != 16 \
			or main_data.is_adm1_country_loaded("DE") \
			or renderer.get_region("ADM0-DE") == null \
			or renderer.get_region("PL-ADM1-02") == null \
			or renderer.get_region("DE-ADM1-DE3") != null:
		_fail("expected ADM0 overview with deferred foreign ADM1 and 16 simulated regions")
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
	var berlin := Vector2(2759.6840, 2663.9009)
	var selection = main.get("selection_controller")
	var state = camera.camera_state
	var position: Vector2 = state.fit_rect.get_center() - berlin * state.base_scale
	if not camera.restore_view(position, 1.0):
		_fail("could not restore the 1x Berlin view")
		return
	camera.click_requested.emit(camera.map_to_screen(berlin))
	if selection.get_selected_region_id() != "ADM0-DE":
		_fail("Berlin click at 1x did not select Germany")
		return
	state = camera.camera_state
	position = state.fit_rect.get_center() - berlin * state.base_scale * 5.0
	if not camera.restore_view(position, 5.0):
		_fail("could not restore the 5x Berlin view")
		return
	camera.click_requested.emit(camera.map_to_screen(berlin))
	if selection.get_selected_region_id() != "ADM0-DE":
		_fail("Berlin click during PCK background loading did not retain the Germany ADM0 fallback")
		return
	selection.get_selection_state().clear()
	if not await _wait_for_adm1_country(main_data, "DE"):
		_fail("Germany ADM1 package did not finish loading from the offline PCK")
		return
	camera.click_requested.emit(camera.map_to_screen(berlin))
	if selection.get_selected_region_id() != "DE-ADM1-DE3":
		_fail("Berlin click at 5x did not select the Berlin ADM1 region")
		return
	var population_preview: Dictionary = PopulationMode.new().prepare(
		main_data.get_catalog(), renderer, engine.get_reader())
	var germany_summary: Dictionary = PopulationMode.country_summary(
		main_data.get_catalog(), "DE", engine.get_reader())
	if population_preview.get("colors", {}).get("DE-ADM1-DE2") \
			!= PopulationScale.color_for(13248928) or not germany_summary.get("is_complete", false) \
			or germany_summary.get("total_population") != 83577140:
		_fail("zoomed Germany ADM1 uses source snapshots after lazy region loading")
		return
	state = camera.camera_state
	position = state.fit_rect.get_center() - berlin * state.base_scale
	if not camera.restore_view(position, 1.0):
		_fail("could not restore the 1x Berlin view after zooming in")
		return
	camera.click_requested.emit(camera.map_to_screen(berlin))
	if selection.get_selected_region_id() != "ADM0-DE":
		_fail("Berlin click after zooming back to 1x did not select Germany")
		return
	print("PCK VERIFY: PASS EPSG:3035 | context visible | no ADM2 products | 208 rendered | BDOT10k source and license verified | ADM0 overview | 16 simulated | eight neighbor ADM1 resources | Berlin capital visible")
	print("PCK POPULATION VERIFY: PASS GUS 37489087 | Mazowieckie 5508322 | Germany 83577140 | Bayern 13248928 | Andorra 81938 | 16 Polish simulation regions | localized Bawaria")
	main.queue_free()
	quit(0)


func _fail(reason: String) -> void:
	printerr("FAIL: PCK verify: " + reason)
	quit(1)


func _austrian_names_match(catalog: Variant) -> bool:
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
		if region.is_empty():
			return false
		for field in expected[region_id]:
			if str(region.get(field, "")) != expected[region_id][field]:
				return false
	return true


func _wait_for_adm1_country(data: MapData, country_id: String,
		max_frames: int = 900) -> bool:
	var waited_frames := 0
	while not data.is_adm1_country_loaded(country_id) \
			and not data.is_adm1_country_failed(country_id) and waited_frames < max_frames:
		await process_frame
		waited_frames += 1
	return data.is_adm1_country_loaded(country_id)
