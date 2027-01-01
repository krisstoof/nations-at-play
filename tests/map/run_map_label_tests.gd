extends SceneTree

const Layout = preload("res://scripts/map/map_label_layout.gd")
const Style = preload("res://scripts/map/map_label_style.gd")
const Fixture = preload("res://tests/map/map_fixture.gd")
const MainScene = preload("res://scenes/main.tscn")
const MapDataLoader = preload("res://scripts/data/map_data_loader.gd")
const MapLabelDataLoader = preload("res://scripts/data/map_label_data_loader.gd")
const MapLabelLayer = preload("res://scripts/map/map_label_layer.gd")
const GeographicNameResolver = preload("res://scripts/data/geographic_name_resolver.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const CountryDefinition = preload("res://scripts/domain/geography/country_definition.gd")
const RegionDefinition = preload("res://scripts/domain/geography/region_definition.gd")
const GeometryReference = preload("res://scripts/domain/geography/geometry_reference.gd")
const MapModeController = preload("res://scripts/map/modes/map_mode_controller.gd")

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
	_test_geographic_name_resolution()
	_test_duplicate_city_names_are_allowed()
	_test_foreign_adm1_labels_are_accepted()
	_test_zoom_hysteresis()
	_test_country_label_text_and_placement()
	_test_layout_determinism_and_exclusions()
	await _test_main_scene_integration()
	await _test_main_scene_label_fallback("legacy_missing")
	await _test_main_scene_label_fallback("invalid_schema")
	await _test_main_scene_label_fallback("country_missing_region_id")
	await _test_main_scene_label_fallback("region_numeric_region_id")
	await _test_main_scene_label_fallback("missing_primary_region")
	await _test_main_scene_label_fallback("priority_dictionary")
	var arguments := OS.get_cmdline_user_args()
	var real_path_supplied := false
	for argument in arguments:
		if argument.begins_with("--real-data="):
			real_path_supplied = true
	if "--real" in arguments or real_path_supplied:
		_test_real_dataset()
	print("Map label tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _real_data_path() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--real-data="):
			return argument.trim_prefix("--real-data=")
	return "res://data/generated/prg-pl-2025" if "--real" in OS.get_cmdline_user_args() else ""


func _test_real_dataset() -> void:
	var directory := _real_data_path()
	var map_data := MapDataLoader.new()
	var map_status: Error = map_data.load_from_directory(directory)
	check(map_status == OK, "real PRG products load for label validation: " + map_data.get_last_error())
	if map_status != OK:
		return
	var loader := MapLabelDataLoader.new()
	var label_status: Error = loader.load_from_directory(directory, map_data.get_metadata(), map_data.get_catalog())
	check(label_status == OK, "real PRG map-label product passes its loader contract: " + loader.get_last_error())
	if label_status != OK:
		return
	var labels := loader.get_labels()
	var kinds := {"country": 0, "region": 0, "city": 0}
	for row in labels:
		kinds[row.kind] = int(kinds.get(row.kind, 0)) + 1
	check(kinds.country == 1 and kinds.region == 16 and kinds.city == 18,
		"real PRG label dataset contains country, 16 regions, and 18 cities")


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


func _test_geographic_name_resolution() -> void:
	check(GeographicNameResolver.region_name({"name": "Bayern", "name_pl": "Bawaria"}) == "Bawaria",
		"Polish region name is selected by region identity")
	check(GeographicNameResolver.region_name({"name": "Berlin", "name_pl": ""}) == "Berlin",
		"missing Polish region translation falls back to the local name")
	check(GeographicNameResolver.city_name({"name": "Wien", "name_pl": "Wiedeń"}) == "Wiedeń"
		and GeographicNameResolver.city_name({"name": "Praha", "name_pl": "Praga"}) == "Praga"
		and GeographicNameResolver.city_name({"name": "Vilnius", "name_pl": "Wilno"}) == "Wilno"
		and GeographicNameResolver.city_name({"name": "Київ", "name_pl": "Kijów"}) == "Kijów",
		"Polish capital forms resolve by city ID and preserve non-Latin source values")
	check(GeographicNameResolver.city_name({"name": "Berlin", "names": {"pl": ""}}) == "Berlin",
		"city translation lookup keeps a valid source name when no translation exists")
	check(GeographicNameResolver.region_name({"name": "Bavaria", "names": {"de": "Bayern"}}, "de")
		== "Bayern" and GeographicNameResolver.city_name(
		{"name": "Vienna", "names": {"de": "Wien"}}, "de") == "Wien",
		"region and city translations accept additional languages through data")


func _test_duplicate_city_names_are_allowed() -> void:
	var fixture := Fixture.new()
	check(fixture.setup() == OK and fixture.load_mesh(fixture.source) == OK,
		"synthetic label fixture loads for same-name city validation")
	if fixture.data.get_catalog() == null:
		fixture.cleanup()
		return
	var labels_file := FileAccess.open(fixture.directory.path_join("map_labels.json"), FileAccess.READ)
	var dataset: Dictionary = JSON.parse_string(labels_file.get_as_text())
	labels_file.close()
	dataset.labels.append({"id": "TEST-CITY-OTHER", "kind": "city", "name": "Fixture City",
		"country_id": "T", "region_id": Fixture.ID, "role": "synthetic",
		"source": {"prng_id": "fixture-other"}, "map_position": [3.7, 2.5], "priority": 60})
	fixture._write("map_labels.json", JSON.stringify(dataset))
	var loader := MapLabelDataLoader.new()
	var status: Error = loader.load_from_directory(fixture.directory,
		fixture.data.get_metadata(), fixture.data.get_catalog())
	check(status == OK and loader.get_labels().filter(func(row: Dictionary) -> bool:
		return row.kind == "city" and row.name == "Fixture City").size() == 2,
		"different city IDs with identical localized names remain distinct labels")
	fixture.cleanup()


func _test_foreign_adm1_labels_are_accepted() -> void:
	var fixture := Fixture.new()
	check(fixture.setup() == OK and fixture.load_mesh(fixture.source) == OK,
		"synthetic label fixture loads for foreign ADM1 validation")
	if fixture.data.get_catalog() == null:
		fixture.cleanup()
		return
	var catalog := WorldCatalog.new()
	catalog.add_country(CountryDefinition.new("T", "Test", "T"))
	catalog.add_country(CountryDefinition.new("U", "United", "U"))
	var first_ref := GeometryReference.new("synthetic", "01", "EPSG:4258", "2025-01-01", "")
	var foreign_ref := GeometryReference.new("synthetic", "02", "EPSG:4258", "2025-01-01", "")
	catalog.add_region(RegionDefinition.new(Fixture.ID, "Fixture", "T", "T", 1, "01", first_ref))
	catalog.add_region(RegionDefinition.new("U-ADM1-02", "Bawaria", "U", "U", 1, "02", foreign_ref,
		"administrative_unit", "Bawaria"))
	var labels_file := FileAccess.open(fixture.directory.path_join("map_labels.json"), FileAccess.READ)
	var dataset: Dictionary = JSON.parse_string(labels_file.get_as_text())
	labels_file.close()
	dataset.labels.append({"id": "U-ADM1-02", "kind": "region", "country_id": "U",
		"region_id": "U-ADM1-02", "map_position": [6.8, 1.2], "priority": 55})
	fixture._write("map_labels.json", JSON.stringify(dataset))
	var loader := MapLabelDataLoader.new()
	var status: Error = loader.load_from_directory(fixture.directory,
		fixture.data.get_metadata(), catalog)
	check(status == OK and loader.get_labels().any(func(row: Dictionary) -> bool:
		return row.id == "U-ADM1-02"),
		"label loader accepts foreign ADM1 in addition to every primary ADM1")
	fixture.cleanup()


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
	check(Style.is_visible("city", 1.6, false, "country_capital")
		and Style.is_visible("city", 1.4, true, "country_capital")
		and not Style.is_visible("city", 1.0, true, "country_capital"),
		"foreign capitals share the stable national-capital zoom thresholds")
	check(Style.label_text({"kind": "region"}, "województwo mazowieckie") == "mazowieckie",
		"region label removes the administrative prefix")
	check(Style.label_text({"kind": "country", "country_id": "PL"}, "Polska") == "Polska",
		"Polish country name comes from the localized catalogue like other country labels")
	check(Style.label_text({"kind": "country", "country_id": "DE"}, "Deutschland") == "Deutschland",
		"foreign country labels use the existing catalog name")
	check(Style.is_visible("country", 3.0, false)
		and Style.is_visible("country", 2.4, false)
		and Style.is_visible("country", 2.2, true)
		and not Style.is_visible("country", 1.5, false)
		and Style.is_visible("country", 1.5, true),
		"country names stay visible through the country-only map view")
	check(Style.font_size("country", {"font_size": 12}) == 12,
		"small-country labels can use a compact readable size")
	check(Style.font_size("region", {}, 3.0) == Style.REGION_FONT_SIZE
		and Style.font_size("country", {"font_size": 22}, 3.0) == 23
		and Style.font_size("country", {"font_size": 22}, 8.0) == 24,
		"country names grow gently at close zoom while administrative labels keep their size")
	var label_layer := MapLabelLayer.new()
	check(label_layer._country_font_sizes({"kind": "country", "font_size": 22})
		== [22, 20, 18, 16, 14, 12, 10]
		and label_layer._country_font_sizes({"kind": "country", "country_id": "PL"})
			== [24, 22, 20, 18, 16, 14, 12, 10],
		"country labels can step down to a readable minimum font size")
	for definition in [{"kind": "country"}, {"kind": "country", "font_size": 15}]:
		var cached_sizes := label_layer._country_placement_font_sizes(definition)
		for zoom in [1.0, 3.0, 3.6]:
			var display_sizes := label_layer._country_font_sizes(definition, zoom)
			check(display_sizes[0] == Style.font_size("country", definition, zoom)
				and display_sizes.all(func(font_size: int) -> bool: return cached_sizes.has(font_size)),
				"every requested font size has cached candidates at %.1fx" % zoom)
	var country_bounds := Rect2(140, 70, 120, 60)
	var contained_layout := Layout.solve([{
		"id": "contained-country", "kind": "country", "anchor": country_bounds.get_center(),
		"size": Vector2(70, 20), "priority": 50,
		"country_contains_rect": func(rect: Rect2) -> bool: return country_bounds.encloses(rect.grow(2.0)),
	}], Vector2(400, 200), [])
	check(contained_layout[0].visible and country_bounds.encloses(contained_layout[0].rect.grow(2.0)),
		"country label stays fully inside its own border")
	var tiny_country_bounds := Rect2(140, 70, 24, 20)
	var tiny_country_layout := Layout.solve([{
		"id": "tiny-country", "kind": "country", "anchor": tiny_country_bounds.get_center(),
		"size": Vector2(54, 18), "priority": 50,
		"country_contains_rect": func(rect: Rect2) -> bool: return tiny_country_bounds.encloses(rect.grow(2.0)),
	}], Vector2(400, 200), [])
	check(not tiny_country_layout[0].visible,
		"small country label is hidden when no contained position fits")
	var far_country_shape := Rect2(302, 90, 40, 20)
	var far_country_layout := Layout.solve([{
		"id": "off-center-country", "kind": "country", "anchor": Vector2(130, 100),
		"size": Vector2(36, 16), "priority": 50,
		"country_search_bounds": Rect2(100, 50, 240, 100), "area_size": Vector2(400, 200),
		"country_contains_rect": func(rect: Rect2) -> bool: return far_country_shape.encloses(rect.grow(2.0)),
	}], Vector2(400, 200), [])
	check(far_country_layout[0].visible and far_country_layout[0].rect.get_center().x > 280.0
		and far_country_shape.encloses(far_country_layout[0].rect.grow(2.0)),
		"country search finds a contained alternative beyond the nearby anchor positions")
	var compact_country_bounds := Rect2(140, 70, 120, 40)
	var resized_country_layout := Layout.solve([{
		"id": "resized-country", "kind": "country", "anchor": compact_country_bounds.get_center(),
		"size": Vector2(150, 22), "font_size": 22, "priority": 50,
		"font_size_variants": [
			{"font_size": 22, "size": Vector2(150, 22)},
			{"font_size": 18, "size": Vector2(110, 20)},
		],
		"country_search_bounds": compact_country_bounds, "area_size": Vector2(400, 200),
		"country_contains_rect": func(rect: Rect2) -> bool:
			return compact_country_bounds.encloses(rect.grow(2.0)),
	}], Vector2(400, 200), [])
	check(resized_country_layout[0].visible and resized_country_layout[0].font_size == 18
		and compact_country_bounds.encloses(resized_country_layout[0].rect.grow(2.0)),
		"country label shrinks only when the larger font cannot fit inside its borders")


func _test_country_label_text_and_placement() -> void:
	check(Style.label_text({"kind": "country", "country_id": "PL"}, "Polska") == "Polska",
		"country display names come from localized catalogue data")
	var label_layer := MapLabelLayer.new()
	check(label_layer._layout_priority({"kind": "city", "priority": 60}, 7.99) == 60
		and label_layer._layout_priority({"kind": "city", "priority": 60}, 8.0) == 80,
		"city names take priority over province labels at detailed zoom")
	var solved := Layout.solve([
		{"id": "large", "kind": "country", "anchor": Vector2(200, 100),
			"size": Vector2(90, 22), "priority": 100},
		{"id": "small", "kind": "country", "anchor": Vector2(200, 100),
			"size": Vector2(62, 18), "priority": 50},
	], Vector2(400, 200), [])
	check(solved.size() == 2 and solved[0].visible and solved[1].visible
		and solved[0].rect.position != solved[1].rect.position
		and not solved[0].rect.intersects(solved[1].rect),
		"smaller country labels move to a free nearby position without collision")
	var focused_country := Layout.solve([
		{"id": "a-country", "kind": "country", "anchor": Vector2(260, 100),
			"size": Vector2(70, 18), "priority": 50},
		{"id": "z-country", "kind": "country", "anchor": Vector2(200, 100),
			"size": Vector2(70, 18), "priority": 50},
	], Vector2(400, 200), [])
	check(focused_country[0].id == "a-country" and focused_country[0].visible,
		"same-priority country labels use stable ID order independent of the view center")
	var focused_city := Layout.solve([
		{"id": "a-city", "kind": "city", "anchor": Vector2(260, 100),
			"size": Vector2(80, 18), "priority": 80, "close_detail_city": true},
		{"id": "z-city", "kind": "city", "anchor": Vector2(200, 100),
			"size": Vector2(80, 18), "priority": 80, "close_detail_city": true},
	], Vector2(400, 200), [])
	check(focused_city[0].id == "a-city" and focused_city[0].visible,
		"same-priority city labels use stable ID order independent of camera movement")
	check(Layout._candidate_positions({"kind": "city", "anchor": Vector2(200, 100),
		"size": Vector2(80, 18), "close_detail_city": true}).size() == 16,
		"city names can move to a second ring of free space around their point")
	var fixed_markers := Layout.solve([
		{"id": "first-change", "kind": "region", "anchor": Vector2(200, 100),
			"size": Vector2(80, 18), "priority": 2, "fixed_position": true},
		{"id": "second-change", "kind": "region", "anchor": Vector2(200, 100),
			"size": Vector2(80, 18), "priority": 2, "fixed_position": true},
	], Vector2(400, 200), [])
	check(fixed_markers[0].visible and not fixed_markers[1].visible,
		"map change markers stay attached to their point and hide on collisions")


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
	var high_label: Dictionary = first.filter(func(row: Dictionary) -> bool:
		return row.id == "high")[0]
	var low_label: Dictionary = first.filter(func(row: Dictionary) -> bool:
		return row.id == "low")[0]
	check(high_label.visible and (not low_label.visible or not high_label.rect.intersects(low_label.rect)),
		"higher priority label stays visible and nearby labels use collision-free alternatives")
	check(not visible.get("city", true), "UI exclusions suppress colliding labels")
	var suppressed_city: Dictionary = first.filter(func(row: Dictionary) -> bool:
		return row.id == "city")[0]
	check(not suppressed_city.marker_visible and not suppressed_city.visible,
		"city label is hidden whenever its marker intersects a UI exclusion")
	var alternatives := Layout.solve([{"id": "city", "kind": "city", "anchor": Vector2(150, 100),
		"size": Vector2(64, 18), "priority": 10}], Vector2(300, 200), [])
	check(alternatives[0].marker_visible and alternatives[0].visible
		and alternatives[0].rect.position != Vector2(150, 91),
		"city labels use a free alternate while marker anchor remains unchanged")
	var crowded := Layout.solve([
		{"id": "capital", "kind": "city", "anchor": Vector2(150, 100), "size": Vector2(64, 18), "priority": 85},
		{"id": "town", "kind": "city", "anchor": Vector2(153, 100), "size": Vector2(64, 18), "priority": 60},
	], Vector2(300, 200), [])
	check(crowded[0].marker_visible and not crowded[1].marker_visible and not crowded[1].visible,
		"overlapping markers keep the higher priority capital")
	var region_priority := Layout.solve([
		{"id": "region", "kind": "region", "anchor": Vector2(150, 100),
			"size": Vector2(90, 22), "priority": 70},
		{"id": "voivodeship-capital", "kind": "city", "anchor": Vector2(150, 100),
			"size": Vector2(64, 18), "priority": 60},
	], Vector2(300, 200), [])
	var region_result: Dictionary = region_priority.filter(func(row: Dictionary) -> bool:
		return row.id == "region")[0]
	var capital_result: Dictionary = region_priority.filter(func(row: Dictionary) -> bool:
		return row.id == "voivodeship-capital")[0]
	check(region_result.visible and not capital_result.marker_visible,
		"higher priority ADM1 label takes precedence over a voivodeship capital marker")
	var focused_region := Layout.solve([
		{"id": "a-region", "kind": "region", "anchor": Vector2(220, 100),
			"size": Vector2(90, 22), "priority": 70},
		{"id": "z-region", "kind": "region", "anchor": Vector2(150, 100),
			"size": Vector2(90, 22), "priority": 70},
	], Vector2(300, 200), [])
	check(focused_region[0].id == "a-region" and focused_region[0].visible,
		"same-priority ADM1 labels use stable ID order independent of the view center")
	var outside_marker := Layout.solve([{"id": "city", "kind": "city", "anchor": Vector2(-4, 100),
		"size": Vector2(64, 18), "priority": 10}], Vector2(300, 200), [])
	check(not outside_marker[0].marker_visible and not outside_marker[0].visible,
		"city label is hidden when its marker falls outside MapArea")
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
	if main.map_change_overlay != null:
		var overlay_callback := Callable(main.map_change_overlay, "_refresh_layout")
		check(not main.camera.transform_changed.is_connected(overlay_callback),
			"empty map-change overlay does not subscribe to camera transforms")
	if main.map_label_layer != null:
		check(main.map_label_layer._labels["T:country"].text == "Test",
			"country label resolves its display name from WorldCatalog")
		check(main.map_label_layer.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"label layer does not intercept selection, zoom, or pan input")
		check(main.map_label_layer._map_space_layer.get_parent() == main.renderer,
			"ready map-space labels inherit camera motion from MapRoot without per-frame transform copies")
		main.map_label_layer.hide()
		check(not main.map_label_layer._map_space_layer.visible,
			"map-space labels follow the label layer visibility state")
		main.map_label_layer.show()
		await _test_overview_country_zoom_transitions(main)
		main.camera.zoom_at(main.camera.size * 0.5, 4.0)
		while main.camera.camera_state.is_animating():
			await process_frame
		await create_timer(0.18).timeout
		var visible_ids_before_pan: Array[String] = main.map_label_layer.get_visible_label_ids()
		var label_id_before_pan: String = visible_ids_before_pan[0] if not visible_ids_before_pan.is_empty() else ""
		var label_rect_before_pan: Rect2 = main.map_label_layer.get_label_rect(label_id_before_pan)
		var layout_count_before_pan: int = main.map_label_layer._layout_refresh_count
		var camera_position: Vector2 = main.camera.camera_state.position
		main.camera.pan_by(Vector2(-20, 0))
		check(main.camera.camera_state.position != camera_position,
			"label-enabled main scene still supports camera pan")
		check(main.map_label_layer.get_visible_label_ids().size() > 0,
			"camera transform moves cached labels on the live scene")
		check(main.map_label_layer._layout_refresh_count == layout_count_before_pan,
			"camera pan immediately moves cached labels without a full layout solve")
		check(not main.map_label_layer._relayout_timer.is_stopped(),
			"detailed map motion schedules one debounced label layout")
		main.map_label_layer._relayout_timer.timeout.emit()
		check(main.map_label_layer._layout_refresh_count == layout_count_before_pan,
			"an early timer tick cannot run a full layout on the first frame of movement")
		await create_timer(0.18).timeout
		check(main.map_label_layer._layout_refresh_count == layout_count_before_pan + 1,
			"detailed map motion solves labels once after the camera stops")
		if not label_id_before_pan.is_empty():
			check(main.map_label_layer.get_label_rect(label_id_before_pan).position
				!= label_rect_before_pan.position,
				"cached map-space position follows the camera pan")
			var label: Label = main.map_label_layer._labels[label_id_before_pan]
			var expected_label_origin: Vector2 = main.camera.get_global_transform_with_canvas() \
				* main.map_label_layer.get_label_rect(label_id_before_pan).position
			check(label.get_global_transform_with_canvas().origin.distance_to(expected_label_origin) < 1.0,
				"rendered map-space label position matches its cached screen rect")
		var layout_count_before_zoom_sweep: int = main.map_label_layer._layout_refresh_count
		var placement_builds_before_zoom: int = main.map_label_layer._country_map_placement_build_count
		var geometry_checks_before_zoom: int = main.map_label_layer._geometry_check_count
		var map_center: Vector2 = main.renderer.get_map_bounds().get_center()
		var fit_center: Vector2 = main.camera.camera_state.fit_rect.get_center()
		for zoom in [1.3, 1.5, 1.4, 1.7]:
			var state = main.camera.camera_state
			var position: Vector2 = fit_center - map_center * state.base_scale * float(zoom)
			main.camera.restore_view(position, zoom)
		check(main.map_label_layer._layout_refresh_count == layout_count_before_zoom_sweep
			and not main.map_label_layer._relayout_timer.is_stopped()
			and main.map_label_layer._country_map_placement_build_count == placement_builds_before_zoom
			and main.map_label_layer._geometry_check_count == geometry_checks_before_zoom,
			"camera steps reuse placements without solves, cache builds or polygon tests")
		await create_timer(0.18).timeout
		check(main.map_label_layer._layout_refresh_count == layout_count_before_zoom_sweep + 1,
			"zoom settles with one complete label layout")
		var zoom_transition_start_count: int = main.map_label_layer._layout_refresh_count
		var city_zoom_state = main.camera.camera_state
		main.camera.restore_view(fit_center - map_center * city_zoom_state.base_scale * 3.2, 3.2)
		check(main.map_label_layer._layout_refresh_count == zoom_transition_start_count,
			"city detail threshold defers layout while the camera zoom changes")
		await create_timer(0.18).timeout
		check(main.map_label_layer.get_visible_label_ids().has("TEST-CITY"),
			"city labels enter after the debounced zoom layout completes")
		var ui_updates_before_stationary_transform: int = main.map_label_layer._ui_update_count
		var layouts_before_stationary_transform: int = main.map_label_layer._layout_refresh_count
		main.camera.pan_by(Vector2.ZERO)
		check(main.map_label_layer._ui_update_count == ui_updates_before_stationary_transform
			and main.map_label_layer._layout_refresh_count == layouts_before_stationary_transform,
			"unchanged camera transform skips redundant label updates")
		var camera_transform: Transform2D = main.renderer.transform
		var layout_count_before_exclusion: int = main.map_label_layer._layout_refresh_count
		var city_screen: Vector2 = main.camera.map_to_screen(Vector2(3.8, 2.4))
		main.map_label_layer._exclusion_provider = func() -> Array[Rect2]:
			return [Rect2(city_screen - Vector2.ONE * 10.0, Vector2.ONE * 20.0)]
		main.map_label_layer.set_exclusions_changed()
		check(main.renderer.transform == camera_transform,
			"refreshing changed UI exclusions does not require or alter camera movement")
		check(not main.map_label_layer.is_city_marker_visible("TEST-CITY")
			and not main.map_label_layer.get_visible_label_ids().has("TEST-CITY"),
			"stationary camera refresh hides marker and city name after UI exclusion changes (marker=%s label=%s exclusions=%s)" % [
			str(main.map_label_layer.is_city_marker_visible("TEST-CITY")),
			str(main.map_label_layer.get_visible_label_ids().has("TEST-CITY")),
			str(main.map_label_layer._active_exclusions)])
		check(main.map_label_layer._layout_refresh_count == layout_count_before_exclusion,
			"UI exclusions filter cached labels without another full geometry solve")
		main.map_label_layer._exclusion_provider = Callable()
		main.map_label_layer.set_exclusions_changed()
		check(main.map_label_layer.is_city_marker_visible("TEST-CITY")
			and main.map_label_layer.get_visible_label_ids().has("TEST-CITY"),
			"marker and label return after stationary UI exclusion is removed")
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


func _test_overview_country_zoom_transitions(main: Control) -> void:
	var label_layer: MapLabelLayer = main.map_label_layer
	var country_label_id := "T:country"
	var definition: Dictionary = label_layer._definitions_by_id[country_label_id].duplicate(true)
	definition["overview_label"] = true
	var camera_state = main.camera.camera_state
	var placements := label_layer._build_country_map_placements(definition,
		label_layer._labels[country_label_id], camera_state.base_scale * camera_state.min_zoom,
		label_layer._country_map_placement_max_effective_scale)
	var has_overview_positions := false
	var has_standard_positions := false
	for candidates in placements.values():
		for placement in candidates:
			if bool(placement.get("overview_only", false)):
				has_overview_positions = true
			else:
				has_standard_positions = true
	check(has_overview_positions and has_standard_positions,
		"overview country definitions retain detailed placements and add overview variants")
	var detail_map_center := Vector2.ZERO
	for candidates in placements.values():
		for placement in candidates:
			if not bool(placement.get("overview_only", false)) \
					and float(placement.minimum_effective_scale) <= camera_state.base_scale * 8.0:
				detail_map_center = placement.map_center
				break
		if detail_map_center != Vector2.ZERO:
			break
	check(detail_map_center != Vector2.ZERO,
		"synthetic country has a standard placement available in detailed zoom")
	label_layer._country_map_placements[country_label_id] = placements
	var map_center: Vector2 = main.renderer.get_map_bounds().get_center()
	var fit_center: Vector2 = camera_state.fit_rect.get_center()
	var zooms: Array[float] = [camera_state.min_zoom, 1.65, 8.0, camera_state.min_zoom]
	for zoom_index in range(zooms.size()):
		var zoom := zooms[zoom_index]
		var current_state = main.camera.camera_state
		var view_center := detail_map_center if zoom > Style.COUNTRY_EXIT_ZOOM else map_center
		var position: Vector2 = fit_center - view_center * current_state.base_scale * zoom
		var layout_count := label_layer._layout_refresh_count
		main.camera.restore_view(position, zoom)
		if zoom_index == 0:
			label_layer.refresh_layout()
			check(label_layer.get_visible_label_ids().has(country_label_id),
				"overview country label is visible at maximum zoom-out")
			continue
		check(not label_layer._relayout_timer.is_stopped(),
			"country zoom transition schedules one delayed layout at %.2fx" % zoom)
		if zoom > Style.COUNTRY_EXIT_ZOOM:
			check(label_layer.get_visible_label_ids().has(country_label_id)
				and _cached_country_entry_has_standard_position(label_layer, country_label_id, zoom),
				"cached country position switches to a standard placement at %.2fx" % zoom)
		await create_timer(0.18).timeout
		check(label_layer._layout_refresh_count == layout_count + 1,
			"country zoom transition completes one delayed layout at %.2fx" % zoom)
		check(label_layer.get_visible_label_ids().has(country_label_id),
			"country label remains visible after delayed layout at %.2fx" % zoom)
		if zoom > Style.COUNTRY_EXIT_ZOOM:
			check(_cached_country_entry_has_standard_position(label_layer, country_label_id, zoom),
				"detailed country cache uses a standard position at %.2fx" % zoom)


func _cached_country_entry_has_standard_position(label_layer: MapLabelLayer,
		country_label_id: String, zoom: float) -> bool:
	var entry: Dictionary = label_layer._layout_cache.get(country_label_id, {})
	if entry.is_empty() or not entry.has("map_center"):
		return false
	var font_size := int(entry.get("font_size", 0))
	var center: Vector2 = entry.map_center
	var candidates_by_font: Dictionary = entry.get("country_candidates_by_font", {})
	var effective_scale := label_layer._camera.get_effective_scale()
	var map_view := label_layer._camera.get_visible_map_rect()
	for placement in candidates_by_font.get(font_size, []):
		if bool(placement.get("overview_only", false)) \
				or center.distance_squared_to(placement.get("map_center", Vector2.ZERO)) > 0.000001:
			continue
		if label_layer._country_placement_is_available(placement, zoom, effective_scale, map_view):
			return true
	return false


func _test_main_scene_label_fallback(scenario: String) -> void:
	var test_viewport := SubViewport.new()
	test_viewport.size = Vector2i(1280, 720)
	test_viewport.handle_input_locally = true
	root.add_child(test_viewport)
	var fixture := Fixture.new()
	var fixture_ready := fixture.setup() == OK and fixture.load_mesh(fixture.source) == OK
	check(fixture_ready, "legacy-compatible synthetic map products load")
	if not fixture_ready:
		fixture.cleanup()
		test_viewport.queue_free()
		return
	if scenario == "legacy_missing":
		fixture.remove_map_labels()
	else:
		var labels_file := FileAccess.open(fixture.directory.path_join("map_labels.json"), FileAccess.READ)
		var label_dataset: Dictionary = JSON.parse_string(labels_file.get_as_text())
		match scenario:
			"invalid_schema":
				label_dataset = {}
			"country_missing_region_id":
				for row in label_dataset.labels:
					if row.kind == "country":
						row.erase("region_id")
						break
			"region_numeric_region_id":
				for row in label_dataset.labels:
					if row.kind == "region":
						row.region_id = 123
						break
			"missing_primary_region":
				for index in range(label_dataset.labels.size() - 1, -1, -1):
					if label_dataset.labels[index].kind == "region":
						label_dataset.labels.remove_at(index)
						break
			"priority_dictionary":
				label_dataset.labels[0].priority = {"rank": 100}
		fixture._write("map_labels.json", JSON.stringify(label_dataset))
		var validation_loader := MapLabelDataLoader.new()
		var validation_error: Error = validation_loader.load_from_directory(fixture.directory,
			fixture.data.get_metadata(), fixture.data.get_catalog())
		check(validation_error == ERR_INVALID_DATA,
			scenario + " returns ERR_INVALID_DATA: " + validation_loader.get_last_error())
	var main: Control = MainScene.instantiate()
	main.data_directory = fixture.directory
	test_viewport.add_child(main)
	for _frame in 6:
		await process_frame
	var case_name := scenario
	var expected_reason := ""
	match scenario:
		"legacy_missing":
			case_name = "pre-PR #40 package without map_labels.json"
			expected_reason = "Brak pliku map_labels.json"
		"invalid_schema":
			case_name = "invalid label schema"
			expected_reason = "Unsupported label dataset schema or projected CRS"
		"country_missing_region_id":
			expected_reason = "Missing region_id in country label"
		"region_numeric_region_id":
			expected_reason = "Invalid region_id type in region label"
		"missing_primary_region":
			expected_reason = "Label kind counts are inconsistent"
		"priority_dictionary":
			expected_reason = "Invalid label priority"
	check(main._data_initialized, case_name + " still initializes the map")
	check(main.map_label_layer == null, case_name + " skips only the optional label layer")
	check(main.camera.camera_state != null and main.renderer.get_region(Fixture.ID) != null,
		case_name + " keeps camera and map geometry active")
	check(main.selection_controller != null and main.region_info_controller != null
		and main.map_mode_controller != null,
		case_name + " keeps selection, information panel, and map modes initialized")
	check(main.status.visible and main.status.text.contains("Aby wygenerować ponownie")
		and main.status.text.contains("python tools/gis/import_prg.py --download"),
		case_name + " shows the data regeneration warning")
	check(main.status.position.x >= 300.0 and main.status.position.y >= 70.0
		and main.status.size.y <= 80.0,
		case_name + " keeps the warning in a compact top strip outside the map center")
	check(main.status.text.contains(expected_reason),
		case_name + " warning includes the loader's exact validation reason")
	main.camera.click_requested.emit(main.camera.map_to_screen(Vector2(0.5, 0.5)))
	check(main.selection_controller.get_selected_region_id() == "ADM0-T",
		case_name + " still allows country selection at overview detail")
	check(main.region_info_controller.is_open(), case_name + " still opens the region information panel")
	main.renderer.set_lod_zoom(3.16)
	main.camera.click_requested.emit(main.camera.map_to_screen(Vector2(0.5, 0.5)))
	check(main.selection_controller.get_selected_region_id() == Fixture.ID,
		case_name + " selects the clicked region after zooming to ADM1 detail")
	check(main.map_mode_controller.get_current_mode() == MapModeController.Mode.ADMINISTRATIVE
		and main.map_mode_controller.get_available_modes().has(MapModeController.Mode.POPULATION),
		case_name + " retains administrative and population map modes")
	main.queue_free()
	await process_frame
	test_viewport.queue_free()
	await process_frame
	fixture.cleanup()
