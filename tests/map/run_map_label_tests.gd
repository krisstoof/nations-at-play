extends SceneTree

const Layout = preload("res://scripts/map/map_label_layout.gd")
const Style = preload("res://scripts/map/map_label_style.gd")
const Fixture = preload("res://tests/map/map_fixture.gd")
const MainScene = preload("res://scenes/main.tscn")

var passed := 0
var failed := 0


func _initialize() -> void:
	call_deferred("_run")


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func _run() -> void:
	_test_city_source()
	_test_zoom_hysteresis()
	_test_layout_determinism_and_exclusions()
	await _test_main_scene_integration()
	print("Map label tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _test_city_source() -> void:
	var file := FileAccess.open("res://docs/data/PRNG_CAPITALS.json", FileAccess.READ)
	check(file != null, "curated official PRNG capitals file opens")
	if file == null:
		return
	var data: Dictionary = JSON.parse_string(file.get_as_text())
	var cities: Array = data.get("cities", [])
	var ids := {}
	var regions := {}
	var warsaw_count := 0
	var bad_coordinates := false
	for city in cities:
		ids[city.id] = true
		regions[city.name] = city.region_id
		if city.name == "Warszawa":
			warsaw_count += 1
		if city.projected_crs != "EPSG:2180" or city.projected_xy_m.size() != 2:
			bad_coordinates = true
	check(cities.size() == 18 and ids.size() == 18, "PRNG data contains 18 unique stable city records")
	check(warsaw_count == 1, "Warsaw is represented by one city marker record")
	check(not bad_coordinates, "city coordinates retain EPSG:2180 source CRS")
	check(regions.get("Bydgoszcz") == "PL-ADM1-04" and regions.get("Toruń") == "PL-ADM1-04"
		and regions.get("Gorzów Wielkopolski") == "PL-ADM1-08"
		and regions.get("Zielona Góra") == "PL-ADM1-08",
		"both capitals in Kujawsko-Pomorskie and Lubuskie map to their ADM1 IDs")


func _test_zoom_hysteresis() -> void:
	check(Style.is_visible("country", 1.0, false), "country label appears at fit zoom")
	check(not Style.is_visible("country", 1.5, false) and Style.is_visible("country", 1.5, true),
		"country visibility has a stable hysteresis band")
	check(not Style.is_visible("region", 1.4, false) and Style.is_visible("region", 1.6, false),
		"region labels begin above fit zoom")
	check(Style.is_visible("city", 1.6, false, "country_and_voivodeship_capital")
		and not Style.is_visible("city", 1.4, false, "country_and_voivodeship_capital"),
		"Warsaw appears at the national-capital zoom threshold")
	check(not Style.is_visible("city", 2.5, false) and Style.is_visible("city", 2.7, false),
		"city labels use a higher threshold with hysteresis")
	check(Style.label_text({"kind": "region"}, "województwo mazowieckie") == "mazowieckie",
		"region label removes the administrative prefix")
	check(Style.label_text({"kind": "country"}) == "P O L S K A", "country name is letter-spaced uppercase")


func _test_layout_determinism_and_exclusions() -> void:
	var items: Array[Dictionary] = [
		{"id": "low", "kind": "region", "anchor": Vector2(100, 100), "size": Vector2(90, 24), "priority": 10},
		{"id": "high", "kind": "region", "anchor": Vector2(100, 100), "size": Vector2(90, 24), "priority": 90},
		{"id": "city", "kind": "city", "anchor": Vector2(250, 100), "size": Vector2(64, 18), "priority": 40},
	]
	var excluded: Array[Rect2] = [Rect2(230, 70, 80, 60)]
	var first := Layout.solve(items, Vector2(400, 220), excluded)
	var second := Layout.solve(items, Vector2(400, 220), excluded)
	check(first == second, "collision solver produces identical output for repeated layout")
	var visible := {}
	for row in first:
		visible[row.id] = row.visible
	check(visible.get("high", false) and not visible.get("low", true),
		"higher priority label wins a deterministic collision")
	check(not visible.get("city", true), "UI exclusions suppress colliding labels")
	var alternatives := Layout.solve([{"id": "city", "kind": "city", "anchor": Vector2(150, 100),
		"size": Vector2(64, 18), "priority": 10}], Vector2(300, 200), [])
	check(alternatives[0].visible and alternatives[0].rect.position != Vector2(150, 91),
		"city labels use a free alternate while marker anchor remains unchanged")
	for viewport in [Vector2(1280, 594), Vector2(1600, 774), Vector2(1920, 954)]:
		var safe: Array[Rect2] = [Rect2(24, 20, 244, 140), Rect2(viewport.x - 150, 120, 96, 108)]
		for zoom in [1.0, 1.5, 2.0, 2.5, 4.0, 8.0, 16.0]:
			var candidates: Array[Dictionary] = []
			if Style.is_visible("country", zoom, false):
				candidates.append({"id": "PL", "kind": "country", "anchor": viewport * 0.5,
					"size": Vector2(110, 30), "priority": 100})
			if Style.is_visible("region", zoom, false):
				candidates.append({"id": "region", "kind": "region", "anchor": viewport * 0.55,
					"size": Vector2(130, 22), "priority": 70})
			if Style.is_visible("city", zoom, false):
				candidates.append({"id": "city", "kind": "city", "anchor": viewport * 0.63,
					"size": Vector2(76, 20), "priority": 60})
			for result in Layout.solve(candidates, viewport, safe):
				if result.visible:
					check(result.rect.position.x >= 8.0 and result.rect.position.y >= 8.0
						and result.rect.end.x <= viewport.x - 8.0 and result.rect.end.y <= viewport.y - 8.0,
						"layout remains inside %dx%d at %.1fx" % [int(viewport.x), int(viewport.y), zoom])


func _test_main_scene_integration() -> void:
	var test_viewport := SubViewport.new()
	test_viewport.size = Vector2i(1280, 720)
	test_viewport.handle_input_locally = true
	root.add_child(test_viewport)
	var fixture := Fixture.new()
	check(fixture.setup() == OK and fixture.load_mesh(fixture.source) == OK,
		"synthetic data and meshes load for label scene test")
	var main: Control = MainScene.instantiate()
	main.data_directory = fixture.directory
	test_viewport.add_child(main)
	for _frame in 6:
		await process_frame
	check(main.map_label_layer != null, "actual main.tscn creates the independent label layer")
	if main.map_label_layer != null:
		check(main.map_label_layer.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"label layer does not intercept selection, zoom, or pan input")
		main.camera.zoom_at(main.camera.size * 0.5, 4.0)
		for _frame in 24:
			await process_frame
		var camera_position: Vector2 = main.camera.camera_state.position
		main.camera.pan_by(Vector2(-20, 0))
		check(main.camera.camera_state.position != camera_position,
			"label-enabled main scene still supports camera pan")
		check(main.map_label_layer.get_visible_label_ids().size() > 0,
			"camera transform signal refreshes labels on live scene")
		for resolution in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]:
			test_viewport.size = resolution
			await process_frame
			check(main.camera.size.x > 0 and main.camera.size.y > 0
				and main.map_label_layer.get_visible_label_ids().size() > 0,
				"real main.tscn keeps labels configured at %dx%d" % [resolution.x, resolution.y])
	main.queue_free()
	await process_frame
	test_viewport.queue_free()
	await process_frame
	fixture.cleanup()
