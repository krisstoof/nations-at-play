extends SceneTree

const Country = preload("res://scripts/domain/geography/country_definition.gd")
const GeometryReference = preload("res://scripts/domain/geography/geometry_reference.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const MigrationConfig = preload("res://scripts/simulation/migration_config.gd")
const PopulationLoader = preload("res://scripts/data/population_data_loader.gd")
const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const PopulationMode = preload("res://scripts/map/modes/population_map_mode.gd")
const PopulationChange = preload("res://scripts/map/modes/population_change_map_mode.gd")
const TerritorialControlMode = preload("res://scripts/map/modes/territorial_control_map_mode.gd")
const ModeController = preload("res://scripts/map/modes/map_mode_controller.gd")
const CameraState = preload("res://scripts/map/map_camera_state.gd")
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
	var country_view := false

	func is_country_view() -> bool:
		return country_view

	func get_country_fill_color(country_id: String) -> Color:
		return Color("c95460") if country_id == "XX" else Color("82a59a")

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


class ChangeReader extends RefCounted:
	var period := {}
	var rows := {}

	func get_last_population_period() -> Dictionary:
		return period

	func get_active_region_ids() -> Array[String]:
		return ["A", "B", "C", "D"]

	func get_last_region_migration(id: String) -> Dictionary:
		return rows.get(id, {})


class ControlReader extends RefCounted:
	var controls := {}
	var queries: Array[String] = []

	func get_territorial_control(id: String) -> Dictionary:
		queries.append(id)
		return controls.get(id, {"found": false}).duplicate(true)

var passed := 0
var failed := 0
var mode_changed_count := 0
var scene_selection_event_count := 0


func _initialize() -> void:
	classification_tests()
	population_change_tests()
	spontaneous_migration_map_test()
	var catalog := _production_catalog()
	var renderer := _renderer_for_catalog(catalog)
	production_data_tests(catalog, renderer)
	catalog_coverage_tests(catalog)
	mode_transition_tests(catalog, renderer)
	await territorial_control_mode_tests(catalog)
	territorial_control_transition_tests()
	await country_level_mode_tests(catalog)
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


func population_change_tests() -> void:
	var renderer := FakeRenderer.new()
	for id in ["A", "B", "C", "D", "E"]:
		renderer.add_region(id, Color.WHITE)
	var reader := ChangeReader.new()
	var mode := PopulationChange.new()
	var pending := mode.prepare(renderer, reader)
	check(pending.legend.period.is_empty() and pending.labels.A.text == "— brak porównania"
		and not pending.labels.has("E"),
		"before the first close active regions show no comparison without labeling unsimulated map regions")
	reader.period = {"start_date": "2025-12-15", "end_date": "2025-12-31"}
	reader.rows = {"A": {"opening_population": 10, "closing_population": 1255},
		"B": {"opening_population": 1000, "closing_population": 318},
		"C": {"opening_population": 0, "closing_population": 0}}
	var source := reader.rows.duplicate(true)
	pending = mode.prepare(renderer, reader)
	check(pending.labels.A.text.replace(" ", "").replace("\u00a0", "").replace("\u202f", "") == "▲+1245os."
		and pending.labels.B.text == "▼ −682 os."
		and pending.labels.C.text == "= 0 os."
		and pending.labels.D.text == "— brak danych", "signs, values and units distinguish four states")
	check(pending.colors.D == pending.colors.E and pending.colors.D != pending.colors.C,
		"missing simulated and unsimulated regions use gray distinct from zero")
	check(not pending.labels.has("E"),
		"an unsimulated map region keeps its no-data color without a redundant caption")
	check(reader.rows == source and pending.legend.period == reader.period, "presentation preserves source and dates")
	check(PopulationChange.compact_change(3255) == "▲ +3,3 tys."
		and PopulationChange.compact_change(-682) == "▼ −682 os."
		and PopulationChange.compact_change(null) == "—",
		"overview labels shorten large values and retain sign, unit and missing state")
	var classes: Array = pending.legend.classes
	for pair in [[-1000, 0], [-999, 1], [-100, 1], [-99, 2], [-1, 2], [0, 3],
			[1, 4], [99, 4], [100, 5], [999, 5], [1000, 6], [null, 7]]:
		check(PopulationChange.color_for(pair[0]) == classes[pair[1]].color,
			"color matches legend at %s" % str(pair[0]))
	reader.rows.A.closing_population = 10_000_000
	check(mode.prepare(renderer, reader).colors == pending.colors, "one outlier preserves the other classes")
	for delta in [17, 0]:
		for id in reader.get_active_region_ids():
			reader.rows[id] = {"opening_population": 100, "closing_population": 100 + delta}
		pending = mode.prepare(renderer, reader)
		check(pending.colors.A == pending.colors.D and pending.colors.A == PopulationChange.color_for(delta),
			"equal changes remain classified, including an all zero month")
	renderer.free()


func spontaneous_migration_map_test() -> void:
	var catalog := WorldCatalog.new()
	catalog.add_country(Country.new("T", "Państwo testowe", "T"))
	var renderer := FakeRenderer.new()
	var active_ids: Array[String] = []
	for index in 16:
		var id := "M%02d" % index
		active_ids.append(id)
		var reference := GeometryReference.new("migration-map-fixture", id,
			"EPSG:2180", "2025-01-01")
		catalog.add_region(Region.new(id, id, "T", "T", 1, id, reference))
		catalog.add_population_snapshot(PopulationSnapshot.new(id, 1_000_000,
			"migration-map-fixture", "2024-12-31", true))
		renderer.add_region(id, Color.WHITE)
	var engine := SimulationEngine.new()
	var settings := MigrationConfig.defaults()
	check(engine.initialize(catalog, {"scenario_id": "map-migration-165", "country_id": "T",
		"start_date": "2026-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": active_ids.size(),
		"migration": settings}) == OK,
		"spontaneous-map scenario initializes with 16 equal-attraction regions")
	for _day in 31:
		check(engine.step().success, "spontaneous-map month advances successfully")
	var reader: Variant = engine.get_reader()
	var prepared: Dictionary = PopulationChange.new().prepare(renderer, reader)
	var positive := false
	var negative := false
	var net_total := 0
	var labels_match: bool = prepared.get("ok", false)
	for id in active_ids:
		var row: Dictionary = reader.get_last_region_migration(id)
		var delta: int = row.closing_population - row.opening_population
		positive = positive or delta > 0
		negative = negative or delta < 0
		net_total += delta
		labels_match = labels_match and prepared.get("labels", {}).get(id, {}).get("text", "") \
			== PopulationChange.format_change(delta)
	check(labels_match and prepared.legend.period.start_date == "2026-01-01"
		and prepared.legend.period.end_date == "2026-01-31",
		"population-change map displays the migration deltas and closed-month dates")
	check(positive and negative and net_total == 0,
		"map change values show regional gains and losses with exact national conservation")
	renderer.free()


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
	check(prepared.legend.country_id == "PL" and prepared.legend.country_name == "Polska",
		"legend model resolves country identity from WorldCatalog")


func catalog_coverage_tests(source: WorldCatalog) -> void:
	var mode := PopulationMode.new()
	var composite := _copy_population_catalog(source)
	var composite_renderer := FakeRenderer.new()
	for index in REGION_CODES.size():
		composite_renderer.add_region("PL-ADM1-" + REGION_CODES[index], Color.WHITE)
	for index in 50:
		var foreign_id := "X%02d" % index
		composite.add_country(Country.new(foreign_id, "Państwo %d" % index, foreign_id))
		var reference := GeometryReference.new("natural-earth-europe-5.1.1", foreign_id, "EPSG:4326", "")
		var country_region := Region.new("ADM0-" + foreign_id, "Państwo %d" % index,
			foreign_id, foreign_id, 0, foreign_id, reference, "country")
		check(composite.add_region(country_region) == OK, "ADM0 country stays separate from its ADM1 hierarchy")
		composite_renderer.add_region(country_region.id, Color.WHITE)
	var composite_legend: Dictionary = mode.prepare(composite, composite_renderer).legend
	check(composite_legend.expected_count == 16 and composite_legend.available_count == 16
		and composite_legend.total_population == 37489087
		and composite_legend.reference_date == "2024-12-31"
		and composite_legend.source == "Główny Urząd Statystyczny - Rocznik Demograficzny 2025, tablica II",
		"European ADM0 features do not change Polish population coverage, total, source or date")
	check(composite_legend.country_feature_count == 50 and composite_legend.country_feature_unknown_count == 50,
		"foreign country population remains explicitly unknown")
	var composite_selector := preload("res://scripts/ui/map_mode_selector.gd").new()
	root.add_child(composite_selector)
	await process_frame
	composite_selector.set_active_mode(ModeController.Mode.POPULATION)
	composite_selector.get_legend_panel().set_legend(composite_legend)
	check(composite_selector.get_legend_panel().get_coverage_text() == "Polskie województwa z danymi: 16 z 16"
		and composite_selector.get_legend_panel().get_foreign_data_text() == "Brak danych ludnościowych dla 50 państw ADM0",
		"population legend distinguishes Polish ADM1 coverage from unknown foreign ADM0 data")
	composite_selector.queue_free()
	await process_frame
	composite_renderer.free()
	for visible_count in [1, 8, 16]:
		var renderer := FakeRenderer.new()
		var all_ids := source.get_region_ids_at_level("PL", 1)
		for index in visible_count:
			renderer.add_region(all_ids[index], Color.WHITE)
		var prepared: Dictionary = mode.prepare(source, renderer)
		check(prepared.legend.is_complete and prepared.legend.total_population == 37489087
			and prepared.colors.size() == visible_count,
			"national sum uses catalog ADM1 set with %d/%d rendered regions" % [visible_count, all_ids.size()])
		renderer.free()
	var missing_catalog := _copy_population_catalog(source, "PL-ADM1-08")
	var one_region := FakeRenderer.new()
	one_region.add_region("PL-ADM1-14", Color.WHITE)
	var missing_hidden: Dictionary = mode.prepare(missing_catalog, one_region)
	check(not missing_hidden.legend.is_complete and missing_hidden.legend.total_population == null
		and missing_hidden.legend.available_count == 15 and missing_hidden.legend.expected_count == 16,
		"missing snapshot outside the renderer prevents a false national total")
	var multiple := _copy_population_catalog(source)
	multiple.add_country(Country.new("ZZ", "Państwo dodatkowe", "ZZ"))
	var foreign_ref := GeometryReference.new("fixture", "01", "EPSG:4258", "2025-01-01")
	multiple.add_region(Region.new("ZZ-ADM1-01", "Region dodatkowy", "ZZ", "ZZ", 1, "01", foreign_ref))
	multiple.add_population_snapshot(PopulationSnapshot.new("ZZ-ADM1-01", 12345, "ZZ-source", "2024-12-31", false))
	var mixed_renderer := FakeRenderer.new()
	mixed_renderer.add_region("PL-ADM1-14", Color.WHITE)
	mixed_renderer.add_region("ZZ-ADM1-01", Color.WHITE)
	var mixed: Dictionary = mode.prepare(multiple, mixed_renderer).legend
	check(mixed.is_aggregate_ambiguous and mixed.total_population == null
		and mixed.country_id.is_empty() and mixed.country_name.is_empty(),
		"multi-country render does not label a national total as Poland")
	var adm2_catalog := _copy_population_catalog(source)
	var adm2_ref := GeometryReference.new("fixture", "1401", "EPSG:4258", "2025-01-01")
	adm2_catalog.add_region(Region.new("PL-ADM2-1401", "Powiat", "PL", "PL-ADM1-14", 2, "1401", adm2_ref))
	adm2_catalog.add_population_snapshot(PopulationSnapshot.new("PL-ADM2-1401", 500, "GUS", "2024-12-31", false))
	var adm2_renderer := FakeRenderer.new()
	adm2_renderer.add_region("PL-ADM2-1401", Color.WHITE)
	var adm2_legend: Dictionary = mode.prepare(adm2_catalog, adm2_renderer).legend
	check(adm2_legend.total_population == null and adm2_legend.country_name.is_empty()
		and adm2_legend.expected_count == 1,
		"ADM2-only view does not display an ADM1 country total")
	var synthetic_country := _catalog_with_snapshots([100, 200], ["2024-12-31", "2024-12-31"],
		["test", "test"], [true, true], "TX", "Territorium Próbne")
	var synthetic_renderer := FakeRenderer.new()
	for id in synthetic_country.get_region_ids("TX"):
		synthetic_renderer.add_region(id, Color.WHITE)
	var synthetic_legend: Dictionary = mode.prepare(synthetic_country, synthetic_renderer).legend
	check(synthetic_legend.is_complete and synthetic_legend.country_id == "TX"
		and synthetic_legend.country_name == "Territorium Próbne",
		"synthetic non-Polish country identity comes from WorldCatalog")
	var selector := preload("res://scripts/ui/map_mode_selector.gd").new()
	root.add_child(selector)
	await process_frame
	selector.set_legend(synthetic_legend)
	check(selector.get_legend_panel().get_country_caption_text() == "Territorium Próbne",
		"actual legend UI displays the catalog country name")
	selector.queue_free()
	await process_frame
	for node in [one_region, mixed_renderer, synthetic_renderer, adm2_renderer]:
		node.free()


func _copy_population_catalog(source: WorldCatalog, missing_snapshot_id := "") -> WorldCatalog:
	var catalog := WorldCatalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for region_id in source.get_region_ids_at_level("PL", 1):
		var definition: Region = source.get_region(region_id)
		var old_ref := definition.geometry_reference
		var reference := GeometryReference.new(old_ref.dataset_id, old_ref.feature_id, old_ref.source_crs,
			old_ref.administrative_reference_date, old_ref.geometry_snapshot_date)
		catalog.add_region(Region.new(definition.id, definition.name, definition.country_id, definition.parent_id,
			definition.admin_level, definition.source_code, reference))
		var snapshot: PopulationSnapshot = source.get_population_snapshot(region_id)
		if snapshot != null and region_id != missing_snapshot_id:
			catalog.add_population_snapshot(PopulationSnapshot.new(snapshot.region_id, snapshot.total_population,
				snapshot.source_id, snapshot.reference_date, snapshot.is_synthetic, snapshot.source_name))
	return catalog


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


func territorial_control_mode_tests(catalog: WorldCatalog) -> void:
	var renderer := _renderer_for_catalog(catalog)
	var reader := ControlReader.new()
	reader.controls = {
		"PL-ADM1-14": {"found": true, "owner_country_id": "PL",
			"controller_country_id": "PL", "is_disputed": false, "is_mixed": false},
		"PL-ADM1-16": {"found": true, "owner_country_id": "PL",
			"controller_country_id": "XX", "is_disputed": false, "is_mixed": false},
		"PL-ADM1-18": {"found": true, "owner_country_id": "PL",
			"controller_country_id": "XX", "is_disputed": true, "is_mixed": false},
	}
	var controller := ModeController.new()
	check(controller.configure(catalog, renderer, reader) == OK, "territorial-control mode configures")
	check(controller.set_mode(ModeController.Mode.TERRITORIAL_CONTROL) == OK,
		"territorial-control mode activates")
	check(renderer.get_region("PL-ADM1-14").get_base_fill_color() == Color("82a59a")
		and renderer.get_region("PL-ADM1-16").get_base_fill_color() == Color("c95460"),
		"territorial-control map colors a region by its actual controller")
	check(renderer.get_region("PL-ADM1-18").get_base_fill_color() == TerritorialControlMode.DISPUTED_COLOR
		and renderer.get_region("PL-ADM1-02").get_base_fill_color() == TerritorialControlMode.NO_DATA_COLOR,
		"disputed and non-campaign regions remain visually distinct")
	var selector := preload("res://scripts/ui/map_mode_selector.gd").new()
	root.add_child(selector)
	await process_frame
	selector.set_active_mode(ModeController.Mode.TERRITORIAL_CONTROL)
	selector.set_legend(controller.get_legend())
	check(selector.get_mode_button(ModeController.Mode.TERRITORIAL_CONTROL) != null
		and selector.get_legend_panel()._heading.text == "KONTROLA TERYTORIUM"
		and selector.get_legend_panel()._map_level_note.visible,
		"control mode has a visible button and explanation")
	reader.controls["PL"] = {"found": true, "owner_country_id": "PL",
		"controller_country_id": "", "is_disputed": false, "is_mixed": true}
	renderer.country_view = true
	check(controller.refresh() == OK and reader.queries.has("PL"),
		"country view requests Poland's aggregated territorial control")
	var mixed_country_is_uniform := true
	for region_id in renderer.get_region_ids():
		mixed_country_is_uniform = mixed_country_is_uniform \
			and renderer.get_region(region_id).get_base_fill_color() == TerritorialControlMode.MIXED_COLOR
	selector.set_legend(controller.get_legend())
	check(mixed_country_is_uniform,
		"country view applies the mixed aggregate color uniformly to every region")
	var country_control_legend: Dictionary = controller.get_legend()
	check(country_control_legend.get("country_level_note", "").contains("zagregowany stan"),
		"country-control mode supplies an aggregate description in the legend")
	check(selector.get_legend_panel()._map_level_note.text == country_control_legend.get("country_level_note", ""),
		"country-control legend panel displays its aggregate description")
	renderer.country_view = false
	check(controller.refresh() == OK
		and renderer.get_region("PL-ADM1-14").get_base_fill_color() == Color("82a59a")
		and renderer.get_region("PL-ADM1-16").get_base_fill_color() == Color("c95460"),
		"zooming back in restores individual ADM1 control colors")
	reader.controls["PL-ADM1-16"].controller_country_id = "PL"
	check(controller.refresh() == OK
		and renderer.get_region("PL-ADM1-16").get_base_fill_color() == Color("82a59a"),
		"regaining control restores the matching ADM1 color without changing map geometry")
	selector.queue_free()
	await process_frame
	renderer.free()


func territorial_control_transition_tests() -> void:
	var catalog := WorldCatalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	catalog.add_country(Country.new("XX", "Państwo testowe", "XX"))
	for code in REGION_CODES:
		var region_id: String = "PL-ADM1-" + code
		var geometry := GeometryReference.new("control-fixture", code, "EPSG:4258", "2025-01-01")
		catalog.add_region(Region.new(region_id, region_id, "PL", "PL", 1, code, geometry))
	var engine := SimulationEngine.new()
	var initialized: Error = engine.initialize(catalog, {
		"scenario_id": "territorial-control-lod",
		"country_id": "PL",
		"start_date": "2025-01-01",
		"admin_level": 1,
		"infrastructure_index": 25,
		"expected_region_count": REGION_CODES.size(),
	})
	check(initialized == OK, "territorial-control transition campaign initializes")
	if initialized != OK:
		return
	var renderer := _renderer_for_catalog(catalog)
	var controller := ModeController.new()
	check(controller.configure(catalog, renderer, engine.get_reader()) == OK
		and controller.set_mode(ModeController.Mode.TERRITORIAL_CONTROL) == OK,
		"territorial-control transition configures its map and world reader")
	var region_ids: Array[String] = catalog.get_region_ids("PL")
	var region_meshes := {}
	for region_id in region_ids:
		region_meshes[region_id] = (renderer.get_region(region_id).get_child(0) as MeshInstance2D).mesh
	var all_regions_start_controlled := true
	for region_id in region_ids:
		var control: Dictionary = engine.get_reader().get_territorial_control(region_id)
		all_regions_start_controlled = all_regions_start_controlled \
			and control.get("found", false) and control.get("controller_country_id", "") == "PL"
	check(all_regions_start_controlled,
		"Poland controls all ADM1 regions before the occupation")
	var occupied_region_id := "PL-ADM1-14"
	check(engine.apply_territorial_control_change({
		"region_id": occupied_region_id,
		"owner_country_id": "PL",
		"controller_country_id": "XX",
		"is_disputed": false,
		"reason_id": "military_occupation",
	}) == OK, "one Polish ADM1 region changes to foreign control")
	renderer.country_view = true
	check(controller.refresh() == OK
		and engine.get_reader().get_territorial_control("PL").get("is_mixed", false),
		"zooming out reads the mixed aggregate for Poland")
	var country_overview_is_uniformly_mixed := true
	for region_id in region_ids:
		country_overview_is_uniformly_mixed = country_overview_is_uniformly_mixed \
			and renderer.get_region(region_id).get_base_fill_color() == TerritorialControlMode.MIXED_COLOR
	check(country_overview_is_uniformly_mixed,
		"mixed country control colors every Polish region with MIXED_COLOR at country level")
	renderer.country_view = false
	check(controller.refresh() == OK
		and renderer.get_region(occupied_region_id).get_base_fill_color() == Color("c95460")
		and renderer.get_region("PL-ADM1-02").get_base_fill_color() == Color("82a59a"),
		"zooming in restores individual ADM1 control colors")
	check(engine.apply_territorial_control_change({
		"region_id": occupied_region_id,
		"owner_country_id": "PL",
		"controller_country_id": "PL",
		"is_disputed": false,
		"reason_id": "control_restored",
	}) == OK and controller.refresh() == OK,
		"regaining control refreshes the individual region map")
	var restored_country_is_uniform := true
	for region_id in region_ids:
		restored_country_is_uniform = restored_country_is_uniform \
			and renderer.get_region(region_id).get_base_fill_color() == Color("82a59a")
	check(not engine.get_reader().get_territorial_control("PL").get("is_mixed", true)
		and restored_country_is_uniform,
		"regaining control restores one uniform color across Poland")
	renderer.country_view = true
	check(controller.refresh() == OK
		and renderer.get_region(occupied_region_id).get_base_fill_color() == Color("82a59a"),
		"zooming back out after recovery keeps the country color uniform")
	var geometry_unchanged := true
	for region_id in region_ids:
		geometry_unchanged = geometry_unchanged \
			and (renderer.get_region(region_id).get_child(0) as MeshInstance2D).mesh == region_meshes[region_id]
	check(geometry_unchanged,
		"territorial-control zoom and recovery preserve every region mesh")
	renderer.free()


func country_level_mode_tests(catalog: WorldCatalog) -> void:
	var renderer := _renderer_for_catalog(catalog)
	renderer.country_view = true
	var controller := ModeController.new()
	check(controller.configure(catalog, renderer) == OK, "country-level mode controller configures")
	var country_color_is_uniform := true
	for region_id in renderer.get_region_ids():
		country_color_is_uniform = country_color_is_uniform \
			and renderer.get_region(region_id).get_base_fill_color() == renderer.get_country_fill_color("PL")
	check(country_color_is_uniform, "political country view gives all Polish ADM1 fills one country color")
	check(controller.set_mode(ModeController.Mode.POPULATION) == OK,
		"population mode remains available at country level")
	var population_is_aggregated := true
	for region_id in renderer.get_region_ids():
		population_is_aggregated = population_is_aggregated \
			and renderer.get_region(region_id).get_base_fill_color() == PopulationScale.color_for(37489087)
	check(population_is_aggregated
		and controller.get_legend().get("country_level_note", "").contains("populacji krajowej"),
		"population country view uniformly colors Poland by its complete simulated national total")
	var selector := preload("res://scripts/ui/map_mode_selector.gd").new()
	root.add_child(selector)
	await process_frame
	selector.set_active_mode(ModeController.Mode.POPULATION)
	selector.set_legend(controller.get_legend())
	check(selector.get_legend_panel()._map_level_note.visible
		and selector.get_legend_panel()._map_level_note.text == controller.get_legend().country_level_note,
		"population legend explains the national aggregate shown in country view")
	check(controller.set_mode(ModeController.Mode.POPULATION_CHANGE) == OK
		and controller.get_legend().get("country_level_note", "") != "",
		"population-change country view also explains missing aggregation")
	var change_is_explicitly_missing := true
	for region_id in renderer.get_region_ids():
		change_is_explicitly_missing = change_is_explicitly_missing \
			and renderer.get_region(region_id).get_base_fill_color() == PopulationChange.NO_DATA
	check(change_is_explicitly_missing, "population-change country view does not show province colors")
	renderer.country_view = false
	check(controller.set_mode(ModeController.Mode.POPULATION) == OK, "region zoom restores the analytical population layer")
	check(renderer.get_region("PL-ADM1-14").get_base_fill_color() != PopulationScale.NO_DATA_COLOR,
		"ADM1 population colors return after zooming in")
	selector.queue_free()
	await process_frame
	renderer.free()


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


func _catalog_with_snapshots(values: Array, dates: Array, sources: Array, synthetic_flags: Array,
		country_id := "PL", country_name := "Polska") -> WorldCatalog:
	var catalog := WorldCatalog.new()
	catalog.add_country(Country.new(country_id, country_name, country_id))
	for index in 2:
		var code := "0%d" % (index + 2)
		var id := country_id + "-ADM1-" + code
		var ref := GeometryReference.new("fixture", code, "EPSG:4258", "2025-01-01")
		catalog.add_region(Region.new(id, id, country_id, country_id, 1, code, ref))
		if index < values.size():
			catalog.add_population_snapshot(PopulationSnapshot.new(id, values[index], sources[index], dates[index], synthetic_flags[index], sources[index]))
	return catalog


func main_scene_integration_test() -> void:
	var test_viewport := SubViewport.new()
	test_viewport.size = Vector2i(1600, 900)
	test_viewport.handle_input_locally = true
	root.add_child(test_viewport)
	var input_viewport: Viewport = test_viewport
	var fixture := Fixture.new()
	check(fixture.setup() == OK and fixture.load_mesh(fixture.source) == OK,
		"synthetic geometry and meshes load for main scene integration")
	var main: Control = MainScene.instantiate()
	main.data_directory = fixture.directory
	test_viewport.add_child(main)
	for _frame in 6:
		await process_frame
	check(main.map_mode_controller != null and main.renderer.get_region_ids() == [Fixture.ID],
		"real main.tscn loads a synthetic map and wires the map mode controller")
	if main.map_mode_controller != null:
		var selector = main.map_mode_selector
		var administrative_height: float = selector.get_global_rect().size.y
		check(administrative_height < 200.0, "administrative selector fits its visible controls")
		main.selection_controller.selection_changed.connect(_on_scene_selection_changed)
		main.selection_controller.get_selection_state().select(Fixture.ID)
		await process_frame
		check(main.region_info_controller.is_open() and main.renderer.get_region(Fixture.ID).is_selected(),
			"synthetic scene selection opens its information panel")
		main.camera.reset_view()
		var available_fit: Rect2 = main.get_camera_fit_rect()
		var fitted_bounds: Rect2 = main.renderer.get_map_bounds()
		var fitted_screen := Rect2(main.camera.map_to_screen(fitted_bounds.position),
			fitted_bounds.size * main.camera.get_effective_scale())
		check(fitted_screen.position.x >= available_fit.position.x + 24.0 - 0.01
			and fitted_screen.end.x <= available_fit.end.x - 24.0 + 0.01,
			"Home fits the synthetic map between the actual left selector and open info panel")
		var fit_position: Vector2 = main.camera.camera_state.position
		main.camera.pan_by(Vector2(50.0, 0.0))
		check(not main.camera.camera_state.position.is_equal_approx(fit_position),
			"live main camera allows bounded pan at 1x")
		main.camera.reset_view()
		var population_button: Button = selector.get_mode_button(ModeController.Mode.POPULATION)
		var zoom_before: float = main.camera.camera_state.zoom
		var selection_events_before := scene_selection_event_count
		var cached_outline_count: int = main.renderer.get_selection_overlay().get_cached_region_count()
		_push_click(input_viewport, population_button)
		await process_frame
		check(main.map_mode_controller.get_current_mode() == ModeController.Mode.POPULATION
			and population_button.button_pressed, "actual selector click changes mode and visually selects its button")
		check(main.renderer.get_region(Fixture.ID).get_base_fill_color() == PopulationScale.NO_DATA_COLOR,
			"scene-level missing snapshot receives no-data color")
		for _frame in 3:
			await process_frame
		var population_rect: Rect2 = selector.get_global_rect()
		check(population_rect.size.y > administrative_height + 250.0 and selector.get_legend_panel().visible,
			"population selector expands to its visible legend")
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
		input_viewport.push_input(wheel, true)
		await process_frame
		check(is_equal_approx(main.camera.camera_state.zoom, zoom_before), "wheel over UI does not zoom map")
		var right_press := InputEventMouseButton.new()
		right_press.button_index = MOUSE_BUTTON_RIGHT
		right_press.pressed = true
		right_press.position = center
		right_press.global_position = center
		input_viewport.push_input(right_press, true)
		await process_frame
		check(not main.camera.is_dragging(), "right click on mode panel does not start map dragging")
		right_press.pressed = false
		input_viewport.push_input(right_press, true)
		await process_frame
		var unscaled_exclusion: Rect2 = main.get_camera_exclusion_rects()[0]
		main.scale = Vector2(1.2, 1.2)
		await process_frame
		var scaled_exclusion: Rect2 = main.get_camera_exclusion_rects()[0]
		check(scaled_exclusion.position.distance_to(unscaled_exclusion.position) < 0.02
			and scaled_exclusion.size.distance_to(unscaled_exclusion.size) < 0.02,
			"actual selector get_global_rect converts correctly through a scaled parent and offset MapArea")
		main.scale = Vector2.ONE
		await process_frame

		# Exercise the live main-scene camera against the actual selector bounds.
		main.selection_controller.get_selection_state().clear()
		await await_process_frames(3)
		var point := Vector2(0.5, 0.5)
		var camera_state: CameraState = main.camera.camera_state
		main.selection_controller.get_selection_state().select(Fixture.ID)
		await await_process_frames(3)
		check(main.region_info_controller.is_open(), "programmatic selection opens the real scene information panel")
		var local_exclusion: Rect2 = main.get_camera_exclusion_rects()[0]
		var target := Vector2(local_exclusion.position.x - 5.0, local_exclusion.position.y + local_exclusion.size.y * 0.5)
		_place_map_point(main.camera, point, target, 16.0)
		main.camera.keep_map_point_in_safe_view(point, 40.0, main.get_camera_exclusion_rects())
		var clicked_screen: Vector2 = main.camera.map_to_screen(point)
		var blocked_rect: Rect2 = main.get_camera_exclusion_rects()[0].grow(40.0)
		check(not blocked_rect.has_point(clicked_screen),
			"safe selected point clears the actual selector rectangle and its safety margin")
		check(is_equal_approx(camera_state.zoom, 16.0), "panel and left UI reveal preserve 16x zoom")
		var selected_view = main.renderer.get_region(Fixture.ID)
		var selected_mesh: ArrayMesh = selected_view.get_child(0).mesh
		var outline_count: int = main.renderer.get_selection_overlay().get_cached_region_count()
		check(selected_view.get_child_count() == 2 and selected_view.get_child(1).modulate == selected_view.get_child(0).modulate,
			"both synthetic MultiPolygon components receive the same no-data class")

		# Exercise all requested zoom levels against the live UI exclusion.
		for level in [1.0, 4.0, 8.0, 16.0]:
			var exclusion: Rect2 = main.get_camera_exclusion_rects()[0]
			var level_point := Vector2(4.0, 2.0) if level == 1.0 else point
			var intended: Vector2 = Vector2(exclusion.end.x - 1.0, main.camera.size.y * 0.5) \
				if level > 1.0 else main.camera.map_to_screen(level_point)
			_place_map_point(main.camera, level_point, intended, level)
			var position_before_reveal: Vector2 = camera_state.position
			main.camera.keep_map_point_in_safe_view(level_point, 40.0, main.get_camera_exclusion_rects())
			var final_screen: Vector2 = main.camera.map_to_screen(level_point)
			check(is_equal_approx(camera_state.zoom, level), "safe-view API preserves zoom %.0fx" % level)
			if level == 1.0:
				check(camera_state.position.is_equal_approx(position_before_reveal),
					"safe selected point at fit scale does not move the camera")
			else:
				check(not main.get_camera_exclusion_rects()[0].grow(40.0).has_point(final_screen),
					"selected point clears UI bounds at %.0fx when camera limits permit" % level)

		# Toggling the legend back on while the panel remains open re-runs the
		# deferred reveal, then hiding it returns the selector to its compact size.
		main.map_mode_controller.set_mode(ModeController.Mode.ADMINISTRATIVE)
		await await_process_frames(3)
		var hidden_legend_height: float = selector.get_global_rect().size.y
		main.map_mode_controller.set_mode(ModeController.Mode.POPULATION)
		await await_process_frames(6)
		check(selector.get_global_rect().size.y > hidden_legend_height + 250.0
			and not main.get_camera_exclusion_rects()[0].grow(40.0).has_point(main.camera.map_to_screen(point)),
			"opening legend over an active selection expands UI and reveals the point after layout")
		var population_global_rect: Rect2 = selector.get_global_rect()
		main.map_mode_controller.set_mode(ModeController.Mode.ADMINISTRATIVE)
		await await_process_frames(3)
		var compact_rect: Rect2 = selector.get_global_rect()
		check(compact_rect.size.y < population_global_rect.size.y - 250.0
			and not selector.get_legend_panel().visible,
			"hiding legend shrinks control and removes it from mouse-hit area")
		# The old legend area is outside the compact control and remains over MapArea.
		var freed_viewport_point: Vector2 = Vector2(compact_rect.position.x + 45.0,
			population_global_rect.end.y - 24.0)
		var motion := InputEventMouseMotion.new()
		motion.position = freed_viewport_point
		motion.global_position = freed_viewport_point
		input_viewport.push_input(motion, true)
		check(input_viewport.gui_get_hovered_control() == main.camera,
			"space released by the hidden legend is hit-tested by MapArea")
		check(selected_view.get_child(0).mesh == selected_mesh
			and main.renderer.get_selection_overlay().get_cached_region_count() == outline_count,
			"camera safety and mode changes preserve fill meshes and outline cache")
	main.queue_free()
	await await_process_frames(1)
	test_viewport.queue_free()
	await await_process_frames(1)
	fixture.cleanup()


func _place_map_point(camera, map_point: Vector2, screen_point: Vector2, level: float) -> void:
	var state = camera.camera_state
	state.zoom = level
	state.target_zoom = level
	state.position = screen_point - map_point * state.get_effective_scale()
	state._has_zoom_anchor = false
	state._clamp_position()
	camera._apply_transform()


func _push_viewport_click(viewport: Viewport, point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	viewport.push_input(motion, true)
	for pressed in [true, false]:
		var button := InputEventMouseButton.new()
		button.button_index = MOUSE_BUTTON_LEFT
		button.pressed = pressed
		button.position = point
		button.global_position = point
		button.factor = 1.0
		viewport.push_input(button, true)


func await_process_frames(count: int) -> void:
	for _frame in count:
		await process_frame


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
