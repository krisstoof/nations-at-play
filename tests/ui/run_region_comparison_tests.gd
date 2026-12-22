extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const MapFixture = preload("res://tests/map/map_fixture.gd")
const ViewModel = preload("res://scripts/ui/region_comparison_view_model.gd")

const SIZES := [Vector2i(1600, 900), Vector2i(1920, 1080)]


class TestRegion extends RefCounted:
	var id: String
	var name: String
	var country_id: String
	var admin_level: int

	func _init(p_id: String, p_name: String, p_country_id: String, p_admin_level: int) -> void:
		id = p_id
		name = p_name
		country_id = p_country_id
		admin_level = p_admin_level


class TestCatalog extends RefCounted:
	var regions := {}

	func get_region(region_id: String):
		return regions.get(region_id)


class TestReader extends RefCounted:
	var region_ids: Array[String] = []
	var populations := {}
	var infrastructure := {}
	var economies := {}
	var housing := {}
	var migration := {}
	var monthly_report := {}

	func get_active_region_ids() -> Array[String]:
		return region_ids.duplicate()

	func get_region_population(region_id: String):
		return populations.get(region_id)

	func get_infrastructure_index(region_id: String):
		return infrastructure.get(region_id)

	func get_region_economy(region_id: String) -> Dictionary:
		return economies.get(region_id, {}).duplicate(true)

	func get_region_housing(region_id: String) -> Dictionary:
		return housing.get(region_id, {}).duplicate(true)

	func get_last_region_migration(region_id: String) -> Dictionary:
		return migration.get(region_id, {}).duplicate(true)

	func get_last_month_summary() -> Dictionary:
		return monthly_report.duplicate(true)


var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)


func _settle() -> void:
	for _frame in 5:
		await process_frame


func _run() -> void:
	_test_view_model()
	await _test_panel_and_main_integration()
	print("Region comparison tests: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _test_view_model() -> void:
	var missing_data := _make_test_data(false)
	var catalog: TestCatalog = missing_data.catalog
	var reader: TestReader = missing_data.reader
	var rows := ViewModel.build_rows(reader, catalog, "T")
	_check(rows.size() == 16, "comparison data model includes all 16 active first-level regions")
	var zero_row := _find_row(rows, "TEST-00")
	var missing_row := _find_row(rows, "TEST-01")
	_check(zero_row.get("population_people") is int and zero_row.population_people == 0,
		"known zero population remains distinct from missing data")
	_check(missing_row.get("population_people") == null,
		"unknown population remains unavailable")
	_check(zero_row.get("production_per_capita_pln") == null
		and zero_row.get("production_per_capita_reason") == "zero_population",
		"production per capita is unavailable for zero population")
	_check(missing_row.get("production_per_capita_reason") == "missing_data",
		"missing population is reported separately from zero population")
	_check(zero_row.get("daily_production_pln") is int and zero_row.daily_production_pln == 0
		and zero_row.get("daily_tax_revenue_pln") is int and zero_row.daily_tax_revenue_pln == 0,
		"known zero production and tax values are retained")
	_check(zero_row.get("available_housing_people") is int and zero_row.available_housing_people == 0,
		"known zero housing capacity is retained")
	_check(zero_row.get("last_month_net_migration") == null,
		"a missing closed month is distinct from a zero migration balance")

	var complete_data := _make_test_data(true)
	var complete_rows := ViewModel.build_rows(complete_data.reader, complete_data.catalog, "T")
	var complete_zero := _find_row(complete_rows, "TEST-00")
	var increased := _find_row(complete_rows, "TEST-02")
	var decreased := _find_row(complete_rows, "TEST-03")
	var unchanged := _find_row(complete_rows, "TEST-04")
	_check(complete_zero.get("population_delta_people") is int
		and complete_zero.population_delta_people == 0
		and complete_zero.get("last_month_net_migration") is int
		and complete_zero.last_month_net_migration == 0,
		"a closed month with zero migration shows a measured zero")
	_check(increased.get("daily_production_delta_pln") == 500
		and decreased.get("daily_production_delta_pln") == -200
		and unchanged.get("daily_production_delta_pln") == 0,
		"production changes use the closed-period comparison including known zero change")
	_check(increased.get("population_delta_people") == 120
		and decreased.get("population_delta_people") == -120,
		"population changes use the last closed migration summary")
	_check(complete_rows[0].region_id == "TEST-00",
		"source order is deterministic before the user chooses a sort")

	for key in ViewModel.SORTABLE_KEYS:
		for ascending in [true, false]:
			var sorted := ViewModel.sort_rows(rows, key, ascending)
			_check(_is_sorted(sorted, key, ascending),
				"%s sorts %s with null values last and stable IDs" % [key, "ascending" if ascending else "descending"])
	var ascending_zero := ViewModel.sort_rows(rows, "population_people", true)
	var descending_zero := ViewModel.sort_rows(rows, "population_people", false)
	_check(ascending_zero[0].region_id == "TEST-00"
		and ascending_zero[-1].region_id == "TEST-01"
		and _index_of(descending_zero, "TEST-00") < _index_of(descending_zero, "TEST-01")
		and descending_zero[-1].region_id == "TEST-01",
		"zero sorts as a measured value and missing population stays last in both directions")
	var ties := ViewModel.sort_rows(complete_rows, "population_people", false)
	var id_index_2 := _index_of(ties, "TEST-02")
	var id_index_3 := _index_of(ties, "TEST-03")
	_check(id_index_2 >= 0 and id_index_3 > id_index_2,
		"equal metric values use stable ascending region IDs in descending order too")


func _test_panel_and_main_integration() -> void:
	var fixture = MapFixture.new()
	var viewport := SubViewport.new()
	viewport.size = SIZES[0]
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var main = MainScene.instantiate()
	if main.get_script() == null:
		printerr("Main scene script failed to load for region comparison")
		quit(1)
		return
	var real := "--real" in OS.get_cmdline_user_args()
	if not real:
		if fixture.setup() != OK or fixture.load_mesh(fixture.source) != OK:
			printerr("Cannot prepare region comparison UI fixture")
			quit(1)
			return
		fixture.remove_map_labels()
		main.data_directory = fixture.directory
	viewport.add_child(main)
	await _settle()
	if not main._data_initialized:
		printerr("Region comparison main scene did not initialize")
		quit(1)
		return

	var reader = main.simulation_engine.get_reader()
	var catalog = main.simulation_engine._catalog
	var country_id: String = main.simulation_engine.get_country_id()
	var panel = main._region_comparison_panel
	_check(is_instance_valid(panel) and is_instance_valid(main.get_node("TopBar")._region_comparison_button),
		"comparison panel is accessible from the campaign HUD")
	if real:
		var real_rows := ViewModel.build_rows(reader, catalog, country_id)
		_check(real_rows.size() == 16,
			"production scenario ranks all 16 active Polish voivodeships")
	else:
		var display_data := _make_test_data(true)
		panel.configure(display_data.reader, display_data.catalog, "T")

	main.get_node("TopBar")._region_comparison_button.pressed.emit()
	await _settle()
	_check(panel.visible and panel.get_row_buttons().size() == 16,
		"opening the HUD action shows all 16 comparison rows")
	_check(not main._monthly_country_report_panel.visible,
		"comparison does not duplicate or overlap the monthly country report")
	for size in SIZES:
		viewport.size = size
		main._region_comparison_panel.layout_in_viewport(size)
		await _settle()
		var rect: Rect2 = panel.get_global_rect()
		_check(rect.position.x >= 0.0 and rect.position.y >= 0.0
			and rect.end.x <= size.x and rect.end.y <= size.y,
			"comparison layout fits %dx%d" % [size.x, size.y])
		for key in ViewModel.SORTABLE_KEYS:
			_check(is_instance_valid(panel.get_sort_button(key)),
				"header exposes sort control for %s" % key)
		if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var output_dir := ProjectSettings.globalize_path("res://artifacts/pr-107-region-comparison")
			DirAccess.make_dir_recursive_absolute(output_dir)
			var image := viewport.get_texture().get_image()
			var output_path := output_dir.path_join("region-comparison-%dx%d.png" % [size.x, size.y])
			_check(image != null and not image.is_empty() and image.save_png(output_path) == OK,
				"comparison screenshot saved for %dx%d" % [size.x, size.y])

	var sort_button: Button = panel.get_sort_button("daily_production_delta_pln")
	var initial_sort: String = panel.get_sort_key()
	sort_button.pressed.emit()
	_check(panel.get_sort_key() == "daily_production_delta_pln"
		and not panel.is_sort_ascending(), "delta header starts with the largest change")
	sort_button.pressed.emit()
	_check(panel.is_sort_ascending(), "pressing the same metric toggles ascending order")
	_check(initial_sort == "population_people", "population ranking is the initial sort")

	if not real:
		var refresh_data := _make_test_data(true)
		panel.configure(refresh_data.reader, refresh_data.catalog, "T")
		var refresh_count: int = panel.get_refresh_count()
		main.simulation_engine.date_changed.emit("2025-01-02")
		main.simulation_engine.economy_changed.emit("T")
		await _settle()
		_check(panel.get_refresh_count() == refresh_count,
			"date and economy notifications alone do not refresh the ranking every day")
		refresh_data.reader.populations["TEST-02"] = 999_999
		var first_changed_ids: Array[String] = ["TEST-02"]
		var second_changed_ids: Array[String] = ["TEST-03"]
		main.simulation_engine.regions_changed.emit(first_changed_ids)
		main.simulation_engine.regions_changed.emit(second_changed_ids)
		await _settle()
		_check(panel.get_refresh_count() == refresh_count + 1
			and _find_row(panel.get_rows(), "TEST-02").population_people == 999_999,
			"meaningful region changes refresh reader values once after coalescing")

	panel.configure(reader, catalog, country_id)
	var active_ids: Array[String] = reader.get_active_region_ids()
	var region_id: String = active_ids[0]
	var before_view: Dictionary = main._capture_view_state()
	var before_scale: float = main.camera.get_effective_scale()
	main.get_node("TopBar")._region_comparison_button.pressed.emit()
	await _settle()
	var row_button: Button = panel.get_row_button(region_id)
	_check(is_instance_valid(row_button), "active region has a clickable comparison row")
	if is_instance_valid(row_button):
		row_button.pressed.emit()
	await _settle()
	var after_view: Dictionary = main._capture_view_state()
	var after_scale: float = main.camera.get_effective_scale()
	_check(not panel.visible and main.selection_controller.get_selected_region_id() == region_id
		and main.region_info_controller.is_open()
		and main.region_info_controller.get_panel() == main.region_info_panel,
		"clicking a row opens the existing selected region panel")
	_check(before_view.camera_x == after_view.camera_x and before_view.camera_y == after_view.camera_y
		and is_equal_approx(before_scale, after_scale),
		"comparison row selection leaves camera position and zoom unchanged")
	var selected_position: Vector2 = main.camera.camera_state.position
	var selected_scale: float = main.camera.get_effective_scale()
	main.region_info_controller.close_panel()
	await _settle()
	_check(main.camera.camera_state.position.is_equal_approx(selected_position)
		and is_equal_approx(main.camera.get_effective_scale(), selected_scale),
		"closing region details preserves the camera view after comparison navigation")
	var same_region_view: Dictionary = main._capture_view_state()
	var same_region_scale: float = main.camera.get_effective_scale()
	main.get_node("TopBar")._region_comparison_button.pressed.emit()
	await _settle()
	row_button = panel.get_row_button(region_id)
	if is_instance_valid(row_button):
		row_button.pressed.emit()
	await _settle()
	var reopened_view: Dictionary = main._capture_view_state()
	_check(main.region_info_controller.is_open()
		and same_region_view.camera_x == reopened_view.camera_x
		and same_region_view.camera_y == reopened_view.camera_y
		and is_equal_approx(same_region_scale, main.camera.get_effective_scale()),
		"clicking the already selected region reopens its details without moving the camera")

	if not real:
		fixture.cleanup()
	quit(0 if _failures == 0 else 1)


func _make_test_data(with_closed_month: bool) -> Dictionary:
	var catalog := TestCatalog.new()
	var reader := TestReader.new()
	for index in 16:
		var region_id := "TEST-%02d" % index
		var region_name := "Region %02d" % index
		var population := 50_000 + index * 1_000
		var infrastructure := 20 + index
		var production := 1_000_000 + index * 50_000
		if index == 0:
			population = 0
			production = 0
		if index in [2, 3]:
			region_name = "Shared name"
			population = 52_000
			infrastructure = 22
			production = 1_100_000
		var region := TestRegion.new(region_id, region_name, "T", 1)
		catalog.regions[region_id] = region
		reader.region_ids.append(region_id)
		reader.populations[region_id] = population
		reader.infrastructure[region_id] = infrastructure
		reader.economies[region_id] = {"success": true, "complete": true,
			"daily_production_pln": production, "daily_tax_revenue_pln": production / 10}
		reader.housing[region_id] = {"available_housing_people": population + 10_000}
		if index == 0:
			reader.housing[region_id] = {"available_housing_people": 0}
		reader.migration[region_id] = {"net_migration": 0}
	if not with_closed_month:
		reader.populations["TEST-01"] = null
		reader.infrastructure["TEST-01"] = null
		reader.economies["TEST-01"] = {"success": true, "complete": false}
		reader.housing["TEST-01"] = {"available_housing_people": null}
		reader.migration["TEST-00"] = {}
		reader.monthly_report = {}
		return {"catalog": catalog, "reader": reader}
	var production_rows := {}
	for region_id in reader.region_ids:
		var economy: Dictionary = reader.economies[region_id]
		production_rows[region_id] = {"region_id": region_id,
			"production_pln": economy.daily_production_pln * 31,
			"days_observed": 31, "complete": true}
	reader.monthly_report = {"end_date": "2025-02-28",
		"monthly_data_complete": true,
		"production_by_region": production_rows,
		"production_comparison": {"available": true,
			"largest_increases": [{"region_id": "TEST-02", "change_pln_per_day": 500}],
			"largest_decreases": [{"region_id": "TEST-03", "change_pln_per_day": -200}],
			"unchanged_regions": 14}}
	reader.migration["TEST-00"] = {"net_migration": 0}
	reader.migration["TEST-02"] = {"net_migration": 120}
	reader.migration["TEST-03"] = {"net_migration": -120}
	return {"catalog": catalog, "reader": reader}


func _find_row(rows: Array, region_id: String) -> Dictionary:
	for row in rows:
		if row is Dictionary and row.get("region_id") == region_id:
			return row
	return {}


func _index_of(rows: Array, region_id: String) -> int:
	for index in rows.size():
		if rows[index].get("region_id") == region_id:
			return index
	return -1


func _is_sorted(rows: Array, key: String, ascending: bool) -> bool:
	for index in range(1, rows.size()):
		var previous: Dictionary = rows[index - 1]
		var current: Dictionary = rows[index]
		var previous_value: Variant = previous.get(key)
		var current_value: Variant = current.get(key)
		if previous_value == null:
			if current_value != null:
				return false
			if str(previous.region_id) > str(current.region_id):
				return false
			continue
		if current_value == null:
			continue
		var comparison := 0
		if previous_value is String and current_value is String:
			var left: String = previous_value.to_lower()
			var right: String = current_value.to_lower()
			comparison = -1 if left < right else (1 if left > right else 0)
		else:
			var left_number := float(previous_value)
			var right_number := float(current_value)
			comparison = -1 if left_number < right_number else (1 if left_number > right_number else 0)
		if comparison == 0:
			if str(previous.region_id) > str(current.region_id):
				return false
		elif ascending and comparison > 0:
			return false
		elif not ascending and comparison < 0:
			return false
	return true
