extends SceneTree

const Country = preload("res://scripts/domain/geography/country_definition.gd")
const GeometryReference = preload("res://scripts/domain/geography/geometry_reference.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const PopulationLoader = preload("res://scripts/data/population_data_loader.gd")
const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const PopulationMode = preload("res://scripts/map/modes/population_map_mode.gd")
const ModeController = preload("res://scripts/map/modes/map_mode_controller.gd")
const RegionView = preload("res://scripts/map/region_map_view.gd")
const MainScene = preload("res://scenes/main.tscn")
const Fixture = preload("res://tests/map/map_fixture.gd")
const DATA_METADATA := "res://data/population/pl-adm1-2024/metadata.json"
const REGION_CODES := ["02", "04", "06", "08", "10", "12", "14", "16", "18", "20", "22", "24", "26", "28", "30", "32"]
const REFERENCE_CLASSES := {
	"02": 3, "04": 2, "06": 2, "08": 0, "10": 3, "12": 4, "14": 5, "16": 0,
	"18": 3, "20": 1, "22": 3, "24": 5, "26": 1, "28": 1, "30": 4, "32": 2,
}

class FakeRenderer extends Node:
	var views: Dictionary = {}

	func get_region_ids() -> Array[String]:
		var ids: Array[String] = []
		ids.assign(views.keys())
		ids.sort()
		return ids

	func get_region(id: String) -> RegionView:
		return views.get(id)

	func add_region(id: String, color: Color) -> RegionView:
		var view := RegionView.new()
		var buffer := {"vertices": PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN]),
			"indices": PackedInt32Array([0, 1, 2]), "origin": Vector2.ZERO}
		view.build(id, [[buffer]], color)
		add_child(view)
		views[id] = view
		return view

var passed := 0
var failed := 0
var mode_changed_count := 0
var scene_selection_event_count := 0


func _initialize() -> void:
	classification_tests()
	var catalog := _production_catalog()
	var renderer := _renderer_for_catalog(catalog)
	production_data_tests(catalog, renderer)
	mode_transition_tests(catalog, renderer)
	legend_data_tests()
	await main_scene_integration_test()
	renderer.free()
	print("Map mode tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func classification_tests() -> void:
	var cases := {
		0: 0, 1: 0, 999999: 0, 1000000: 1, 1499999: 1, 1500000: 2,
		1999999: 2, 2000000: 3, 2999999: 3, 3000000: 4, 3999999: 4,
		4000000: 5, 5508322: 5, 100000000: 5,
	}
	for value in cases:
		check(PopulationScale.classify(value) == cases[value], "population class at %d" % value)
	check(PopulationScale.classify(null) == PopulationScale.MISSING_CLASS, "missing population has a distinct class")
	check(PopulationScale.classify(-1) == PopulationScale.INVALID_CLASS, "negative population is invalid")
	var classes := PopulationScale.get_classes()
	var contiguous := true
	for index in range(classes.size() - 1):
		contiguous = contiguous and classes[index].upper_bound_exclusive == classes[index + 1].lower_bound_inclusive
	check(contiguous and classes.back().upper_bound_exclusive == null, "fixed classes have no gaps and last class is unbounded")
	check(PopulationScale.color_for(null) == Color("687582"), "missing value uses the legend no-data swatch")


func _production_catalog(include_county := false) -> WorldCatalog:
	var catalog := WorldCatalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for code in REGION_CODES:
		var id: String = "PL-ADM1-" + code
		var ref := GeometryReference.new("gus-fixture", code, "EPSG:4258", "2025-01-01")
		catalog.add_region(Region.new(id, id, "PL", "PL", 1, code, ref))
	if include_county:
		var child_ref := GeometryReference.new("gus-fixture", "1401", "EPSG:4258", "2025-01-01")
		catalog.add_region(Region.new("PL-ADM2-1401", "Powiat testowy", "PL", "PL-ADM1-14", 2, "1401", child_ref))
	return catalog


func _renderer_for_catalog(catalog: WorldCatalog) -> FakeRenderer:
	var renderer := FakeRenderer.new()
	var ids := catalog.get_region_ids("PL")
	for index in ids.size():
		var color := Color("82a59a").lerp(Color("d1b477"), float(index) / 20.0)
		renderer.add_region(ids[index], color)
	return renderer


func production_data_tests(catalog: WorldCatalog, renderer: FakeRenderer) -> void:
	var loader := PopulationLoader.new()
	var result: Error = loader.load_into_catalog(DATA_METADATA, catalog)
	check(result == OK, "production population loader accepts checked-in GUS dataset: " + loader.get_last_error())
	if result != OK:
		return
	var prepared: Dictionary = PopulationMode.new().prepare(catalog, renderer)
	check(prepared.get("ok", false), "population mode prepares production region colors")
	if not prepared.get("ok", false):
		return
	var counts := [0, 0, 0, 0, 0, 0]
	var total := 0
	var colors: Dictionary = prepared.colors
	var classes := PopulationScale.get_classes()
	for code in REGION_CODES:
		var region_id: String = "PL-ADM1-" + code
		var snapshot := catalog.get_population_snapshot(region_id)
		var expected_index: int = REFERENCE_CLASSES[code]
		check(PopulationScale.classify(snapshot.total_population) == expected_index,
			"official GUS value maps to reference class " + region_id)
		check(colors[region_id] == classes[expected_index].color,
			"legend class color matches region color " + region_id)
		counts[expected_index] += 1
		total += snapshot.total_population
	check(counts == [2, 3, 3, 4, 2, 2], "GUS class distribution is [2,3,3,4,2,2]")
	check(total == 37489087 and total == prepared.legend.total_population, "complete ADM1 total is 37,489,087 people")
	check(prepared.legend.reference_date == "2024-12-31" and prepared.legend.source == "Główny Urząd Statystyczny - Rocznik Demograficzny 2025, tablica II",
		"population legend carries the snapshot date and source")
	check(prepared.legend.unit == "osoby" and prepared.legend.is_complete and prepared.legend.available_count == 16,
		"legend reports complete person-valued data")


func mode_transition_tests(catalog: WorldCatalog, renderer: FakeRenderer) -> void:
	var controller := ModeController.new()
	check(controller.configure(catalog, renderer) == OK, "mode controller configures")
	check(controller.get_current_mode() == ModeController.Mode.ADMINISTRATIVE, "administrative mode is initial")
	mode_changed_count = 0
	controller.mode_changed.connect(_on_mode_changed)
	var original_colors := {}
	var meshes := {}
	for id in renderer.get_region_ids():
		var view: RegionView = renderer.get_region(id)
		original_colors[id] = view.get_administrative_fill_color()
		meshes[id] = (view.get_child(0) as MeshInstance2D).mesh
	check(controller.set_mode(ModeController.Mode.ADMINISTRATIVE) == OK and mode_changed_count == 0,
		"reselecting current mode emits no change")
	var selected: RegionView = renderer.get_region("PL-ADM1-14")
	selected.set_selected(true)
	check(controller.set_mode(ModeController.Mode.POPULATION) == OK, "administrative to population transition succeeds")
	check(controller.get_current_mode() == ModeController.Mode.POPULATION and mode_changed_count == 1,
		"population transition emits one mode signal")
	check(selected.is_selected() and selected.get_base_fill_color() == Color("b30000"),
		"selection remains selected and base fill is the choropleth class")
	var population_color := selected.get_base_fill_color()
	selected.set_selected(false)
	check(selected.get_child(0).modulate == population_color, "deselection restores the current mode color")
	selected.set_selected(true)
	check(controller.set_mode(ModeController.Mode.ADMINISTRATIVE) == OK, "population to administrative transition succeeds")
	check(selected.get_base_fill_color() == original_colors["PL-ADM1-14"] and selected.is_selected(),
		"administrative mode restores the captured base color without losing selection")
	check(mode_changed_count == 2, "mode changes have exactly one signal each")
	check(controller.set_mode(99) == ERR_INVALID_PARAMETER and controller.get_current_mode() == ModeController.Mode.ADMINISTRATIVE,
		"invalid mode leaves the previous mode intact")
	for _iteration in 100:
		controller.set_mode(ModeController.Mode.POPULATION)
		controller.set_mode(ModeController.Mode.ADMINISTRATIVE)
	check(mode_changed_count == 202, "100 round trips emit only actual transitions")
	for id in renderer.get_region_ids():
		var view: RegionView = renderer.get_region(id)
		check(view.get_base_fill_color() == original_colors[id], "administrative color remains exact after mode switches " + id)
		check((view.get_child(0) as MeshInstance2D).mesh == meshes[id], "mode switches preserve ArrayMesh " + id)
	check(selected.is_selected(), "selection remains active through repeated mode changes")


func legend_data_tests() -> void:
	var partial := _catalog_with_snapshots([1000000], ["2024-12-31"], ["GUS"], [false])
	var renderer := FakeRenderer.new()
	for id in partial.get_region_ids("PL"):
		renderer.add_region(id, Color("82a59a"))
	var partial_legend: Dictionary = PopulationMode.new().prepare(partial, renderer).legend
	check(not partial_legend.is_complete and partial_legend.total_population == null
		and partial_legend.available_count == 1, "partial data is labeled and not presented as a national sum")
	var missing := _catalog_with_snapshots([], [], [], [])
	var missing_result: Dictionary = PopulationMode.new().prepare(missing, renderer)
	var missing_colors: Dictionary = missing_result.colors
	var all_missing := true
	for color in missing_colors.values():
		all_missing = all_missing and color == PopulationScale.NO_DATA_COLOR
	check(not missing_result.legend.has_data and all_missing, "missing population colors all rendered regions and reports no dataset")
	var synthetic := _catalog_with_snapshots([0, 20], ["", ""], ["test", "test"], [true, true])
	var synthetic_legend: Dictionary = PopulationMode.new().prepare(synthetic, renderer).legend
	check(synthetic_legend.is_complete and synthetic_legend.total_population == 20 and synthetic_legend.is_synthetic,
		"synthetic records are labeled and zero remains a measured value")
	var heterogeneous := _catalog_with_snapshots([10, 20], ["2024-01-01", "2024-02-01"], ["A", "B"], [false, false])
	var mixed: Dictionary = PopulationMode.new().prepare(heterogeneous, renderer).legend
	check(mixed.is_heterogeneous and mixed.total_population == null and mixed.reference_date.is_empty(),
		"different reference dates or sources do not get one misleading total")
	var hierarchy := _production_catalog(true)
	var loader := PopulationLoader.new()
	check(loader.load_into_catalog(DATA_METADATA, hierarchy) == OK, "production snapshots also load with ADM2 present")
	var hierarchical_renderer := _renderer_for_catalog(hierarchy)
	hierarchical_renderer.add_region("PL-ADM2-1401", Color.WHITE)
	var hierarchy_legend: Dictionary = PopulationMode.new().prepare(hierarchy, hierarchical_renderer).legend
	check(hierarchy_legend.total_population == 37489087 and hierarchy_legend.expected_count == 16,
		"national population sums one complete ADM1 set and excludes ADM2 children")
	renderer.free()
	hierarchical_renderer.free()


func _catalog_with_snapshots(values: Array, dates: Array, sources: Array, synthetic_flags: Array) -> WorldCatalog:
	var catalog := WorldCatalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for index in 2:
		var code := "0%d" % (index + 2)
		var id := "PL-ADM1-" + code
		var ref := GeometryReference.new("fixture", code, "EPSG:4258", "2025-01-01")
		catalog.add_region(Region.new(id, id, "PL", "PL", 1, code, ref))
		if index < values.size():
			catalog.add_population_snapshot(PopulationSnapshot.new(id, values[index], sources[index], dates[index], synthetic_flags[index], sources[index]))
	return catalog


func main_scene_integration_test() -> void:
	var fixture := Fixture.new()
	check(fixture.setup() == OK and fixture.load_mesh(fixture.source) == OK,
		"synthetic geometry and meshes load for main scene integration")
	var main: Control = MainScene.instantiate()
	main.data_directory = fixture.directory
	root.add_child(main)
	for _frame in 6:
		await process_frame
	check(main.map_mode_controller != null and main.renderer.get_region_ids() == [Fixture.ID],
		"real main.tscn loads a synthetic map and wires the map mode controller")
	if main.map_mode_controller != null:
		main.selection_controller.selection_changed.connect(_on_scene_selection_changed)
		main.selection_controller.get_selection_state().select(Fixture.ID)
		await process_frame
		check(main.region_info_controller.is_open() and main.renderer.get_region(Fixture.ID).is_selected(),
			"synthetic scene selection opens its information panel")
		var selector = main.map_mode_selector
		var population_button: Button = selector.get_mode_button(ModeController.Mode.POPULATION)
		var zoom_before: float = main.camera.camera_state.zoom
		var selection_events_before := scene_selection_event_count
		var cached_outline_count: int = main.renderer.get_selection_overlay().get_cached_region_count()
		_push_click(root, population_button)
		await process_frame
		check(main.map_mode_controller.get_current_mode() == ModeController.Mode.POPULATION
			and population_button.button_pressed, "actual selector click changes mode and visually selects its button")
		check(main.renderer.get_region(Fixture.ID).get_base_fill_color() == PopulationScale.NO_DATA_COLOR,
			"scene-level missing snapshot receives no-data color")
		check(main.selection_controller.get_selected_region_id() == Fixture.ID
			and is_equal_approx(main.camera.camera_state.zoom, zoom_before),
			"mode UI click preserves region selection and camera zoom")
		check(scene_selection_event_count == selection_events_before
			and main.renderer.get_selection_overlay().get_cached_region_count() == cached_outline_count,
			"mode change emits no selection event and preserves outline cache")
		var center: Vector2 = selector.get_global_rect().get_center()
		var wheel := InputEventMouseButton.new()
		wheel.button_index = MOUSE_BUTTON_WHEEL_UP
		wheel.pressed = true
		wheel.position = center
		wheel.global_position = center
		root.push_input(wheel, true)
		await process_frame
		check(is_equal_approx(main.camera.camera_state.zoom, zoom_before), "wheel over UI does not zoom map")
		var right_press := InputEventMouseButton.new()
		right_press.button_index = MOUSE_BUTTON_RIGHT
		right_press.pressed = true
		right_press.position = center
		right_press.global_position = center
		root.push_input(right_press, true)
		await process_frame
		check(not main.camera.is_dragging(), "right click on mode panel does not start map dragging")
	main.queue_free()
	await process_frame
	fixture.cleanup()


func _push_click(viewport: Viewport, control: Control) -> void:
	var center := control.get_global_transform_with_canvas() * (control.size * 0.5)
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	viewport.push_input(motion, true)
	for pressed in [true, false]:
		var button := InputEventMouseButton.new()
		button.button_index = MOUSE_BUTTON_LEFT
		button.pressed = pressed
		button.position = center
		button.global_position = center
		viewport.push_input(button, true)


func _on_mode_changed(_previous: int, _current: int) -> void:
	mode_changed_count += 1


func _on_scene_selection_changed(_previous: String, _current: String) -> void:
	scene_selection_event_count += 1
