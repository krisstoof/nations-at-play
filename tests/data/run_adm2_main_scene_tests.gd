extends SceneTree

const Fixture = preload("res://tests/map/map_fixture.gd")
const MainScene = preload("res://scenes/main.tscn")

var passed := 0
var failed := 0


func _initialize() -> void:
	call_deferred("_run_cases")


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func _run_cases() -> void:
	for scenario in ["unit_count_string", "root_array", "root_null", "root_string", "root_number"]:
		await _test_invalid_optional_package(scenario)
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--real-adm1-data="):
			await _test_real_adm1_only(argument.trim_prefix("--real-adm1-data="))
	print("ADM2 main scene tests: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _write(path: String, data: Variant) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		check(false, "open synthetic ADM2 file for write")
		return
	file.store_string(JSON.stringify(data))
	file.close()


func _test_invalid_optional_package(scenario: String) -> void:
	var fixture := Fixture.new()
	var fixture_ready: bool = fixture.setup() == OK and fixture.load_mesh(fixture.source) == OK
	check(fixture_ready, scenario + ": synthetic ADM1 and mesh package prepared")
	if not fixture_ready:
		fixture.cleanup()
		return

	var catalog_path: String = fixture.directory.path_join("adm2_region_catalog.json")
	if scenario == "unit_count_string":
		var header: Dictionary = fixture.data.get_metadata()
		header.merge({
			"admin_level": 2,
			"source_layer": "A02_Granice_powiatow",
			"terc_archive_sha256": "b".repeat(64),
			"unit_count": "2",
			"unit_type_counts": {"land_county": 1, "city_with_county_rights": 1},
			"adm1_parent_count": 1,
			"regions": [],
		}, true)
		_write(catalog_path, header)
	else:
		var invalid_root: Variant
		match scenario:
			"root_array": invalid_root = []
			"root_null": invalid_root = null
			"root_string": invalid_root = "not an object"
			"root_number": invalid_root = 17
		_write(catalog_path, invalid_root)

	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.handle_input_locally = true
	root.add_child(viewport)
	var main: Control = MainScene.instantiate()
	main.data_directory = fixture.directory
	viewport.add_child(main)
	for _frame in 6:
		await process_frame

	check(main._data_initialized, scenario + ": invalid optional ADM2 does not stop main.tscn")
	check(main.status.visible and main.status.text.contains("Warstwy opcjonalne")
		and main.status.text.contains("Granice powiatów są wyłączone"),
		scenario + ": ADM2 rejected with a readable warning")
	check(main.renderer.get_region(Fixture.ID) != null,
		scenario + ": ADM1 catalog and geometry remain active")
	check(main.camera.camera_state != null and main.selection_controller != null
		and main.region_info_controller != null and main.map_mode_controller != null,
		scenario + ": camera, selection, info panel, and map modes remain initialized")
	if main.selection_controller != null:
		main.camera.restore_view(main.camera.camera_state.position, 1.66)
		main.camera.click_requested.emit(main.camera.map_to_screen(Vector2(0.5, 0.5)))
		check(main.selection_controller.get_selected_region_id() == Fixture.ID
			and main.region_info_controller.is_open(),
			scenario + ": ADM1 selection and information panel remain usable")
	main.queue_free()
	await process_frame
	viewport.queue_free()
	await process_frame
	DirAccess.remove_absolute(catalog_path)
	fixture.cleanup()


func _test_real_adm1_only(data_directory: String) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	root.add_child(viewport)
	var main: Control = MainScene.instantiate()
	main.data_directory = data_directory
	viewport.add_child(main)
	for _frame in 6:
		await process_frame
	check(main._data_initialized and main.renderer.get_region_ids().size() == 16,
		"real --adm1-only package initializes all 16 ADM1 regions in main.tscn")
	check(main.camera.camera_state != null and main.map_label_layer != null
		and main.map_mode_controller != null and main.region_info_controller != null,
		"real --adm1-only package keeps camera, labels, modes, and selection UI")
	main.queue_free()
	await process_frame
	viewport.queue_free()
	await process_frame
