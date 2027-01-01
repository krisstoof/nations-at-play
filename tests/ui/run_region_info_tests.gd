extends SceneTree

class InvestmentReader:
	extends RefCounted
	var reports: Dictionary = {}
	var active_orders: Dictionary = {}
	var infrastructure: Dictionary = {}
	var economies: Dictionary = {}
	var controls: Dictionary = {}
	var control_history: Dictionary = {}

	func get_region_population(region_id: String):
		return 1234567 if region_id == "TEST-01" else null

	func get_region_economy(region_id: String) -> Dictionary:
		return economies.get(region_id, {}).duplicate(true)

	func get_region_demography(_region_id: String) -> Dictionary:
		return {}

	func get_infrastructure_index(region_id: String):
		return infrastructure.get(region_id)

	func aggregate_population(_country_id: String) -> Dictionary:
		return {"complete": false, "total_population": 0}

	func get_latest_investment_completion_report(region_id: String) -> Dictionary:
		var region_reports: Array = reports.get(region_id, [])
		return region_reports.back().duplicate(true) if not region_reports.is_empty() else {}

	func get_active_investment(region_id: String) -> Dictionary:
		return active_orders.get(region_id, {}).duplicate(true)

	func get_territorial_control(region_id: String) -> Dictionary:
		return controls.get(region_id, {"found": false}).duplicate(true)

	func get_control_change_history(region_id: String) -> Array[Dictionary]:
		var result: Array[Dictionary] = []
		for event in control_history.get(region_id, []):
			result.append(event.duplicate(true))
		return result


const Country = preload("res://scripts/domain/geography/country_definition.gd")
const GeometryReference = preload("res://scripts/domain/geography/geometry_reference.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const Renderer = preload("res://scripts/map/map_renderer.gd")
const SelectionController = preload("res://scripts/map/region_selection_controller.gd")
const RegionInfoController = preload("res://scripts/ui/region_info_controller.gd")
const RegionInfoViewModel = preload("res://scripts/ui/region_info_view_model.gd")
const PanelScene = preload("res://scenes/ui/region_info_panel.tscn")
const MainScene = preload("res://scenes/main.tscn")
const AtlasOverlay = preload("res://scripts/map/atlas_overlay.gd")
const Fixture = preload("res://tests/map/region_selection_fixture.gd")
const VisibilityFixture = preload("res://tests/ui/region_visibility_fixture.gd")
const MapModeController = preload("res://scripts/map/modes/map_mode_controller.gd")

const NO_BREAK_SPACE := " "
const REGION_A := "TEST-01"
const REGION_B := "TEST-02"

var passed := 0
var failed := 0
var _host: Control
var _camera: CameraController
var _atlas: Control
var _panel: Control
var _selection: SelectionController
var _info: RegionInfoController
var _renderer: Renderer
var _event_counts := {"click": 0, "selection": 0}


func _initialize() -> void:
	await process_frame
	view_model_tests()
	await panel_integration_tests()
	await main_scene_visibility_tests()
	print("Region info tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func _make_catalog(population: int = -1, synthetic := false, reference_date := "2024-12-31",
		source_name := "") -> WorldCatalog:
	var catalog := WorldCatalog.new()
	var country := Country.new("PL", "Polska", "PL")
	catalog.add_country(country)
	var ref := GeometryReference.new("fixture", "02", "EPSG:4258", "2025-01-01")
	var region := Region.new("PL-ADM1-02", "Zachodniopomorskie", "PL", "PL", 1, "02", ref)
	catalog.add_region(region)
	var empty_ref := GeometryReference.new("fixture", "14", "EPSG:4258", "2025-01-01")
	catalog.add_region(Region.new("PL-ADM1-14", "Mazowieckie", "PL", "PL", 1, "14", empty_ref))
	var child_ref := GeometryReference.new("fixture", "0201", "EPSG:4258", "2025-01-01")
	catalog.add_region(Region.new("PL-ADM2-0201", "Testowy powiat", "PL", "PL-ADM1-02", 2, "0201", child_ref))
	if population >= 0:
		catalog.add_population_snapshot(PopulationSnapshot.new("PL-ADM1-02", population, "fixture-source",
			reference_date, synthetic, source_name))
	return catalog


func _make_fixture_info_catalog() -> WorldCatalog:
	var catalog := WorldCatalog.new()
	catalog.add_country(Country.new("T", "Państwo testowe", "T"))
	catalog.add_country(Country.new("XX", "Państwo okupujące", "XX"))
	for definition in [[REGION_A, "Region testowy o wyjątkowo długiej nazwie administracyjnej", "01"], [REGION_B, "Region B", "02"]]:
		var reference := GeometryReference.new("fixture", definition[2], "EPSG:4258", "2025-01-01")
		catalog.add_region(Region.new(definition[0], definition[1], "T", "T", 1, definition[2], reference))
	catalog.add_population_snapshot(PopulationSnapshot.new(REGION_A, 1234567, "panel-fixture", "2024-12-31", false))
	return catalog


func view_model_tests() -> void:
	var catalog := _make_catalog(1234)
	var model := RegionInfoViewModel.new(catalog, "PL-ADM1-02")
	check(model.is_available and model.region_id == "PL-ADM1-02", "view model resolves region by stable ID")
	check(model.region_name == "Zachodniopomorskie" and model.country_name == "Polska", "view model exposes region and country names")
	check(model.administrative_type == "Województwo" and model.source_code == "02" and model.source_code_label == "Kod TERYT",
		"Polish ADM1 type and leading-zero TERYT code are preserved")
	check(model.has_population and model.population_text == "1" + NO_BREAK_SPACE + "234", "real snapshot count is exact and grouped with nonbreaking space")
	check(model.population_reference_date == "2024-12-31" and model.population_reference_date_text == "31.12.2024",
		"population source date stays unchanged and gets Polish display format")
	check(model.population_source == "fixture-source" and model.population_status.is_empty(), "real snapshot source is visible without synthetic label")
	var named_source := RegionInfoViewModel.new(
		_make_catalog(12, false, "2024-12-31", "GUS - Rocznik Demograficzny 2025"), "PL-ADM1-02")
	check(named_source.population_source == "GUS - Rocznik Demograficzny 2025",
		"view model prefers the readable source name while retaining the source ID in the snapshot")
	var missing := RegionInfoViewModel.new(catalog, "PL-ADM1-14")
	check(not missing.has_population and missing.population_text == "Brak danych" and missing.population_reference_date_text.is_empty()
		and missing.population_source.is_empty(), "missing snapshot has no fake zero, date, or source")
	var synthetic_catalog := _make_catalog(0, true, "")
	var synthetic := RegionInfoViewModel.new(synthetic_catalog, "PL-ADM1-02")
	check(synthetic.has_population and synthetic.population_text == "0", "known zero remains a measured value")
	check(synthetic.population_is_synthetic and synthetic.population_status == "Dane testowe"
		and synthetic.population_reference_date_text.is_empty(), "synthetic snapshot is explicitly labeled and permits absent date")
	var foreign_catalog := WorldCatalog.new()
	foreign_catalog.add_country(Country.new("DE", "Niemcy", "DEU"))
	var adm0_reference := GeometryReference.new("fixture", "DEU", "EPSG:3035", "2025-01-01")
	foreign_catalog.add_region(Region.new("ADM0-DE", "Niemcy", "DE", "DE", 0, "DEU", adm0_reference, "country"))
	var foreign_adm1_reference := GeometryReference.new("fixture", "DE1", "EPSG:3035", "2025-01-01")
	foreign_catalog.add_region(Region.new("DE-ADM1-DE1", "Bayern", "DE", "DE", 1,
		"DE1", foreign_adm1_reference, "administrative_unit", "Bawaria"))
	foreign_catalog.add_population_snapshot(PopulationSnapshot.new("ADM0-DE", 83577140,
		"EUROSTAT-DEMO_R_PJANAGGR3-2025", "2025-01-01", false, "Eurostat"))
	foreign_catalog.add_population_snapshot(PopulationSnapshot.new("DE-ADM1-DE1", 11245898,
		"EUROSTAT-DEMO_R_PJANAGGR3-2025", "2025-01-01", false, "Eurostat"))
	var foreign_reader := InvestmentReader.new()
	var foreign_country_view := RegionInfoViewModel.new(foreign_catalog, "ADM0-DE", foreign_reader)
	check(foreign_country_view.has_population and foreign_country_view.population_text == "83" + NO_BREAK_SPACE + "577" + NO_BREAK_SPACE + "140"
		and foreign_country_view.population_reference_date == "2025-01-01"
		and foreign_country_view.population_source == "Eurostat"
		and foreign_country_view.population_status == "Dane statystyczne",
		"foreign ADM0 preview uses dated source population while campaign aggregate is unavailable")
	var foreign_region_view := RegionInfoViewModel.new(foreign_catalog, "DE-ADM1-DE1", foreign_reader)
	check(foreign_region_view.has_population and foreign_region_view.population_text == "11" + NO_BREAK_SPACE + "245" + NO_BREAK_SPACE + "898"
		and foreign_region_view.population_reference_date == "2025-01-01"
		and foreign_region_view.region_name == "Bawaria"
		and foreign_region_view.population_status == "Dane statystyczne",
		"foreign ADM1 preview falls back to the dated snapshot and Polish name while keeping Bayern in the catalog")
	var country_without_complete_area := RegionInfoViewModel.new(foreign_catalog, "ADM0-DE", foreign_reader)
	country_without_complete_area.set_derived_statistics(foreign_catalog, 1_000_000.0, {}, false)
	check(country_without_complete_area.area_text != "Brak danych"
		and country_without_complete_area.density_text == "Brak danych",
		"clipped geometry area remains visible but is excluded from country population density")
	foreign_catalog.add_country(Country.new("AD", "Andora", "AND"))
	var annual_reference := GeometryReference.new("fixture", "AND", "EPSG:3035", "2025-01-01")
	foreign_catalog.add_region(Region.new("ADM0-AD", "Andora", "AD", "AD", 0, "AND", annual_reference, "country"))
	foreign_catalog.add_population_snapshot(PopulationSnapshot.new("ADM0-AD", 87097,
		"WORLD_BANK-WDI-SP.POP.TOTL-2024", "2024-12-31", false, "World Bank WDI"))
	var annual_country_view := RegionInfoViewModel.new(foreign_catalog, "ADM0-AD", foreign_reader)
	check(annual_country_view.has_population and annual_country_view.population_status == "Szacunek roczny"
		and annual_country_view.population_reference_date == "2024-12-31"
		and annual_country_view.population_source == "World Bank WDI",
		"annual World Bank population is marked as an estimate in the country preview")
	var employment_reader := InvestmentReader.new()
	var capped_economy := {"success": true, "complete": true,
		"population_people": 1_234_567, "employed_people": 300_000,
		"available_workforce_people": 300_000, "employment_rate_bps": 5_500,
		"productivity_multiplier_bps": 10_000, "daily_production_pln": 2_500_000,
		"daily_tax_revenue_pln": 250_000, "daily_investment_contribution_pln": 25_000}
	employment_reader.economies[REGION_A] = capped_economy
	var missing_population_economy: Dictionary = capped_economy.duplicate(true)
	missing_population_economy.erase("population_people")
	employment_reader.economies[REGION_B] = missing_population_economy
	var employment_model := RegionInfoViewModel.new(
		_make_fixture_info_catalog(), REGION_A, employment_reader)
	check(employment_model.economy_text.contains("Pracujący: 300" + NO_BREAK_SPACE + "000")
		and employment_model.economy_text.contains("Udział pracujących: 24,30%")
		and not employment_model.economy_text.contains("Udział pracujących: 55,00%"),
		"employment share uses the workforce-capped employed count over regional population")
	var missing_employment_population := RegionInfoViewModel.new(
		_make_fixture_info_catalog(), REGION_B, employment_reader)
	check(missing_employment_population.economy_text.contains("Udział pracujących: Brak danych"),
		"employment share remains unavailable when population is unknown")
	var control_catalog := _make_fixture_info_catalog()
	var control_reader := InvestmentReader.new()
	control_reader.controls[REGION_A] = {"found": true, "is_mixed": false,
		"owner_country_id": "T", "controller_country_id": "XX", "is_disputed": true}
	control_reader.control_history[REGION_A] = [{"region_id": REGION_A, "date": "2025-01-02",
		"reason_id": "military_occupation",
		"previous_control": {"owner_country_id": "T", "controller_country_id": "T",
			"is_disputed": false},
		"new_control": {"owner_country_id": "T", "controller_country_id": "XX",
			"is_disputed": true}}]
	var control_model := RegionInfoViewModel.new(control_catalog, REGION_A, control_reader)
	check(control_model.has_territorial_control
		and control_model.owner_country_name == "Państwo testowe"
		and control_model.controller_country_name == "Państwo okupujące"
		and control_model.territorial_control_status == "Sporny · okupowany",
		"region details separate map geography, owner, controller, occupation, and dispute")
	check(control_model.territorial_control_history_text.contains("02.01.2025 · military_occupation")
		and control_model.territorial_control_history_text.contains(
			"Poprzednio: właściciel Państwo testowe, kontroler Państwo testowe"),
		"region details explain when the control changed, why, and its previous state")
	control_reader.controls["T"] = {"found": true, "is_mixed": true, "region_count": 2,
		"is_owner_mixed": false, "is_controller_mixed": true, "is_dispute_mixed": true,
		"owner_country_id": "T"}
	control_reader.control_history["T"] = control_reader.control_history[REGION_A]
	var country_control_model := RegionInfoViewModel.new(control_catalog, "ADM0-T", control_reader)
	check(country_control_model.owner_country_name == "Państwo testowe"
		and country_control_model.controller_country_name == "Różni kontrolerzy"
		and country_control_model.territorial_control_status == "Zróżnicowana kontrola i spór (2 regiony)"
		and country_control_model.territorial_control_history_text.contains("Region testowy o wyjątkowo długiej nazwie administracyjnej")
		and country_control_model.territorial_control_history_text.contains("02.01.2025 · military_occupation"),
		"country details summarize mixed control and identify its latest change")
	check(RegionInfoViewModel.format_population(1234) == "1" + NO_BREAK_SPACE + "234"
		and RegionInfoViewModel.format_population(123456) == "123" + NO_BREAK_SPACE + "456"
		and RegionInfoViewModel.format_population(1234567) == "1" + NO_BREAK_SPACE + "234" + NO_BREAK_SPACE + "567"
		and RegionInfoViewModel.format_population(1234567890) == "1" + NO_BREAK_SPACE + "234" + NO_BREAK_SPACE + "567" + NO_BREAK_SPACE + "890",
		"integer formatting groups large values without floating point")
	check(RegionInfoViewModel.format_date("") == "" and RegionInfoViewModel.format_date("2024-12-31") == "31.12.2024",
		"optional dates format or remain empty")
	check(RegionInfoViewModel.format_employment_share(100, 0) == "Brak danych"
		and RegionInfoViewModel.format_employment_share(0, 100) == "0,00%"
		and RegionInfoViewModel.format_employment_share(1, 100) == "1,00%"
		and RegionInfoViewModel.format_employment_share(null, 100) == "Brak danych"
		and RegionInfoViewModel.format_employment_share(101, 100) == "Brak danych"
		and RegionInfoViewModel.format_employment_share(51, 100, 50) == "Brak danych",
		"employment share hides zero population and values beyond the population or known workforce")
	var child := RegionInfoViewModel.new(catalog, "PL-ADM2-0201")
	check(child.administrative_type == "Jednostka administracyjna · poziom 2", "non-ADM1 uses a neutral level fallback")
	var investment_reader := InvestmentReader.new()
	investment_reader.infrastructure["PL-ADM1-02"] = 44
	check(RegionInfoViewModel.new(catalog, "PL-ADM1-02", investment_reader).can_manage_investment
		and not RegionInfoViewModel.new(catalog, "PL-ADM1-14", investment_reader).can_manage_investment,
		"investment action is enabled only for active ADM1 regions")
	var adm0_catalog := WorldCatalog.new()
	adm0_catalog.add_country(Country.new("PL", "Polska", "PL"))
	var country_reference := GeometryReference.new("fixture", "PL", "EPSG:4258", "2025-01-01")
	adm0_catalog.add_region(Region.new("PL-ADM0", "Polska", "PL", "PL", 0, "PL",
		country_reference, "country"))
	investment_reader.infrastructure["PL-ADM0"] = 80
	check(not RegionInfoViewModel.new(adm0_catalog, "PL-ADM0", investment_reader).can_manage_investment,
		"country-level ADM0 cannot open regional investment actions")
	check(not RegionInfoViewModel.new(catalog, "UNKNOWN").is_available and not RegionInfoViewModel.new(null, "PL-ADM1-02").is_available,
		"unknown region and missing input fail safely")


func panel_integration_tests() -> void:
	var fixture := Fixture.new()
	check(fixture.setup() == OK, "synthetic map data and meshes load")
	_host = Control.new()
	_host.size = Vector2(1280, 720)
	root.add_child(_host)
	_camera = CameraController.new()
	_camera.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_host.add_child(_camera)
	_renderer = Renderer.new()
	check(_renderer.build(fixture.data, fixture.meshes) == OK, "synthetic map renderer builds")
	_camera.add_child(_renderer)
	check(_camera.configure(_renderer, _renderer.get_map_bounds()), "synthetic camera configures")
	_selection = SelectionController.new()
	_host.add_child(_selection)
	check(_selection.configure(fixture.data, _camera, _renderer) == OK, "selection controller configures")
	_panel = PanelScene.instantiate()
	_panel.name = "RegionInfoPanel"
	_host.add_child(_panel)
	_panel.set_panel_width(320.0)
	_panel.offset_top = 0.0
	_panel.offset_bottom = 0.0
	_atlas = AtlasOverlay.new()
	_atlas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_host.add_child(_atlas)
	# Keep the info panel above the decorative overlay.
	_host.move_child(_panel, _host.get_child_count() - 1)
	_info = RegionInfoController.new()
	_host.add_child(_info)
	var catalog := _make_fixture_info_catalog()
	check(_info.configure(catalog, _selection, _panel) == OK, "info controller configures from the indexed catalog")
	var control_catalog := _make_fixture_info_catalog()
	var control_reader := InvestmentReader.new()
	control_reader.controls[REGION_A] = {"found": true, "is_mixed": false,
		"owner_country_id": "T", "controller_country_id": "XX", "is_disputed": true}
	var control_model := RegionInfoViewModel.new(control_catalog, REGION_A, control_reader)
	_panel.set_view_model(control_model)
	check(_panel._owner_value.text == "Państwo testowe"
		and _panel._controller_value.text == "Państwo okupujące"
		and _panel._control_status.text == "Sporny · okupowany",
		"region panel renders the separate owner, controller, and dispute state")
	_panel.set_view_model(null)
	_info.panel_open_changed.connect(_on_test_panel_open_changed)
	var report_requests: Array[String] = []
	_panel.investment_report_requested.connect(func(report_id: String): report_requests.append(report_id))
	var manage_requests: Array[String] = []
	_panel.manage_investment_requested.connect(func(region_id: String): manage_requests.append(region_id))
	_camera.click_requested.connect(func(_point: Vector2): _event_counts["click"] += 1)
	_selection.selection_changed.connect(func(_previous: String, _current: String): _event_counts["selection"] += 1)
	await process_frame
	_renderer.set_lod_zoom(3.2)
	check(not _panel.visible, "panel starts hidden")
	var panel_instance_id := _panel.get_instance_id()
	var original_mesh: ArrayMesh = (_renderer.get_region(REGION_A).get_child(0) as MeshInstance2D).mesh
	var overlay_builds_before := _renderer.get_selection_overlay().get_mesh_build_count()
	var initial_clicks := int(_event_counts["click"])
	var initial_selections := int(_event_counts["selection"])
	# Positive control ensures the closure counters are live.
	_push_map_click(Vector2(10.5, 2.5))
	check(int(_event_counts["click"]) == initial_clicks + 1 and int(_event_counts["selection"]) == initial_selections + 1
		and _selection.get_selected_region_id() == REGION_B, "positive click increments shared counters and opens for region B")
	check(_panel.visible and _panel.get_instance_id() == panel_instance_id, "selecting B opens the same panel instance")
	check(is_equal_approx(_camera.size.x, _host.size.x)
		and _camera.camera_state.fit_rect.end.x < _camera.size.x
		and _atlas.get_reserved_right_width() > 0.0
		and _atlas.get_compass_center().x < _camera.size.x,
		"open panel reserves camera fit space without resizing the map viewport")
	var map_scale_before := _camera.get_camera_state().zoom
	var click_count_before_panel_input := int(_event_counts["click"])
	var selection_count_before_panel_input := int(_event_counts["selection"])
	var panel_point := _panel.get_global_rect().position + Vector2(50, 90)
	_push_button(root, MOUSE_BUTTON_LEFT, true, panel_point)
	_push_button(root, MOUSE_BUTTON_LEFT, false, panel_point)
	_push_button(root, MOUSE_BUTTON_WHEEL_UP, true, panel_point)
	_push_button(root, MOUSE_BUTTON_RIGHT, true, panel_point)
	_push_button(root, MOUSE_BUTTON_RIGHT, false, panel_point)
	check(_selection.get_selected_region_id() == REGION_B and not _camera.is_dragging()
		and _camera.get_camera_state().target_zoom == map_scale_before,
		"panel blocks selection, camera wheel zoom, and right-button drag")
	check(int(_event_counts["click"]) == click_count_before_panel_input
		and int(_event_counts["selection"]) == selection_count_before_panel_input,
		"panel input emits no map click or selection signal")
	# Region B has no measurement; all old panel values are replaced.
	var displayed_population: Label = _panel.get_node("Padding/Content/Sections/SectionList/Section_population/Body/PopulationValue")
	var displayed_date: Label = _panel.get_node("Padding/Content/Sections/SectionList/Section_population/Body/PopulationDate")
	var displayed_source: Label = _panel.get_node("Padding/Content/Sections/SectionList/Section_population/Body/PopulationSource")
	check(displayed_population.text == "Brak danych" and not displayed_date.visible and not displayed_source.visible,
		"panel shows missing population without stale date or source")
	_selection.get_selection_state().select(REGION_A)
	await process_frame
	check(_panel.visible and _panel.get_instance_id() == panel_instance_id, "B-to-A change updates the existing panel")
	check(displayed_population.text == "1" + NO_BREAK_SPACE + "234" + NO_BREAK_SPACE + "567"
		and displayed_date.text == "Data odniesienia: 31.12.2024" and displayed_source.text == "Źródło: panel-fixture",
		"selected region displays exact count, reference date, and source")
	var country_value: Label = _panel.get_node("Padding/Content/Sections/SectionList/Section_region/Body/CountryRow/Value")
	var code_value: Label = _panel.get_node("Padding/Content/Sections/SectionList/Section_region/Body/CodeRow/Value")
	check(country_value.get_line_count() == 1 and code_value.get_line_count() == 1,
		"country and source code stay on one line in the 320px panel (lines=%d/%d widths=%.1f/%.1f)" % [
		country_value.get_line_count(), code_value.get_line_count(),
		country_value.size.x, code_value.size.x])
	_panel.set_section_open("economy", false)
	_selection.get_selection_state().select(REGION_B)
	_selection.get_selection_state().select(REGION_A)
	check(not _panel.is_section_open("economy")
		and not _panel.get_node("Padding/Content/Sections/SectionList/Section_economy/Body").visible,
		"collapsible section state persists across region selections")
	_panel.set_section_open("economy", true)
	_selection.get_selection_state().select(REGION_B)
	check(displayed_population.text == "Brak danych" and not displayed_date.visible and not displayed_source.visible,
		"changing from a measured region to missing data clears every stale population field")
	_camera.click_requested.emit(_camera.map_to_screen(Vector2(9, 2)))
	check(not _panel.visible and _selection.get_selected_region_id().is_empty(),
		"clicking empty map space while open clears the selection and panel")
	_selection.get_selection_state().select(REGION_A)
	check(_panel.get_instance_id() == panel_instance_id, "reselecting the same ID creates no panel instance")
	var info_reader := InvestmentReader.new()
	info_reader.infrastructure[REGION_A] = 55
	info_reader.reports[REGION_A] = [
		{"report_id": "report-old", "region_id": REGION_A, "completion_date": "2025-01-31",
			"cost_pln": 50000000, "infrastructure_before": 25, "infrastructure_after": 27,
			"economy_before": {}, "economy_after": {}},
		{"report_id": "report-latest", "region_id": REGION_A, "completion_date": "2025-03-02",
			"cost_pln": 50000000, "infrastructure_before": 27, "infrastructure_after": 29,
			"economy_before": {"daily_production_pln": 100, "daily_tax_revenue_pln": 20,
				"daily_investment_contribution_pln": 5},
			"economy_after": {"daily_production_pln": 145, "daily_tax_revenue_pln": 26,
				"daily_investment_contribution_pln": 7}}
	]
	info_reader.active_orders[REGION_A] = {"end_date": "2025-03-22", "duration_days": 30, "completed_days": 10}
	_info._reader = info_reader
	_selection.get_selection_state().select(REGION_B)
	_selection.get_selection_state().select(REGION_A)
	_info.refresh_selected_state()
	var history: Label = _panel.get_node("Padding/Content/Sections/SectionList/Section_history/Body/InvestmentHistory")
	var deadline: Label = _panel.get_node("Padding/Content/ActiveInvestmentSummary")
	var report_button: Button = _panel.get_node("Padding/Content/Sections/SectionList/Section_history/Body/InvestmentReportButton")
	check(_panel._manage_button.visible and not _panel._manage_button.disabled,
		"quick investment button remains available outside the section scroll")
	_panel._manage_button.pressed.emit()
	check(manage_requests == [REGION_A], "quick investment action targets the selected region")
	check(history.text.contains("Ukończono: 02.03.2025") and history.text.contains("27 → 29")
		and history.text.contains("Produkcja: +45 zł/dzień") and history.text.contains("Podatki: +6 zł/dzień"),
		"latest report shows completion date, infrastructure and signed daily economy changes with units")
	check(deadline.text.contains("22.03.2025") and deadline.text.contains("20 dni"),
		"summary shows active build deadline and remaining duration")
	check(report_button.visible, "exact historical report link is available")
	report_button.pressed.emit()
	check(report_requests == ["report-latest"], "report link requests the selected region's latest report ID")
	_selection.get_selection_state().select(REGION_B)
	check(history.text == "Brak historii inwestycji w tym regionie."
		and deadline.text == "Brak aktywnej inwestycji." and not report_button.visible
		and _panel._manage_button.disabled,
		"region without history or active build clears stale details and report link")
	var connection_count := _selection.get_signal_connection_list("selection_changed").size()
	for index in 100:
		_selection.get_selection_state().select(REGION_A if index % 2 == 0 else REGION_B)
	check(_panel.get_instance_id() == panel_instance_id and _host.get_child_count() == 5,
		"100 selection changes keep a stable panel and scene node count")
	check(_selection.get_signal_connection_list("selection_changed").size() == connection_count,
		"selection listener count remains stable")
	check(_renderer.get_selection_overlay().get_mesh_build_count() <= overlay_builds_before + 2
		and (_renderer.get_region(REGION_A).get_child(0) as MeshInstance2D).mesh == original_mesh,
		"selection changes preserve region meshes and cached outlines")
	# Home resets only the camera; selection and panel remain.
	_push_key(root, KEY_HOME)
	check(_panel.visible and not _selection.get_selected_region_id().is_empty(), "Home preserves selected region and panel")
	# First Escape cancels the gesture, second clears map selection and closes the panel.
	var drag_point := _camera.map_to_viewport(Vector2(7, 2))
	_camera._begin_drag(_camera.get_global_transform_with_canvas().affine_inverse() * drag_point)
	_push_key(root, KEY_ESCAPE)
	check(not _camera.is_dragging() and _panel.visible, "Escape during drag cancels only the gesture")
	_push_key(root, KEY_ESCAPE)
	check(not _panel.visible and _selection.get_selected_region_id().is_empty(),
		"idle map Escape clears selection and closes the panel")
	# Clicking an empty map area also closes the panel.
	_push_map_click(Vector2(9, 2))
	check(not _panel.visible and _selection.get_selected_region_id().is_empty(), "empty map click leaves panel hidden")
	# Close button consumes the click before the map can see it.
	_push_map_click(Vector2(0.5, 2))
	await process_frame
	var close_button: Button = _panel.get_node("Padding/Content/Header/CloseButton")
	var close_point := close_button.get_global_rect().get_center()
	var clicks_before_close := int(_event_counts["click"])
	_push_button(root, MOUSE_BUTTON_LEFT, true, close_point)
	_push_button(root, MOUSE_BUTTON_LEFT, false, close_point)
	check(not _panel.visible and _selection.get_selected_region_id() == REGION_A,
		"close button hides the panel and keeps the selected region")
	check(int(_event_counts["click"]) == clicks_before_close, "close-button click does not leak to MapArea")
	var selections_before_reclick := int(_event_counts["selection"])
	_push_map_click(Vector2(0.5, 2))
	await process_frame
	check(_panel.visible and _selection.get_selected_region_id() == REGION_A,
		"clicking the already-selected region reopens its hidden information panel")
	check(int(_event_counts["selection"]) == selections_before_reclick,
		"reopening the panel does not change or re-emit the region selection")
	_info.close_panel()
	_info.refresh_selected_state()
	check(not _panel.visible and _selection.get_selected_region_id() == REGION_A,
		"simulation state refresh updates a closed panel without clearing selection or reopening it")
	_info.refresh_state([REGION_A])
	await process_frame
	check(not _panel.visible and _selection.get_selected_region_id() == REGION_A,
		"queued simulation refresh leaves the closed panel hidden")
	_info._on_investment_progressed({"region_id": REGION_A})
	await process_frame
	check(not _panel.visible and _selection.get_selected_region_id() == REGION_A,
		"investment progress refresh leaves the closed panel hidden and selected")
	# Focus loss clears pending camera gestures even with the panel present.
	_push_button(root, MOUSE_BUTTON_RIGHT, true, _camera.map_to_viewport(Vector2(0.5, 2)))
	_camera._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	check(not _camera.is_dragging(), "focus loss does not leave camera drag active")
	# Opening and closing at representative zoom levels preserves the relative zoom.
	for level in [1.0, 4.0, 16.0]:
		_selection.get_selection_state().clear()
		await process_frame
		_camera.camera_state.zoom = level
		_camera.camera_state.target_zoom = level
		_camera.camera_state.position = _camera.size * 0.5 - _camera.camera_state.map_bounds.get_center() * _camera.get_effective_scale()
		_camera._apply_transform()
		_selection.get_selection_state().select(REGION_A)
		await process_frame
		check(_panel.visible and is_equal_approx(_camera.camera_state.zoom, level),
			"opening panel at %.0fx preserves zoom" % level)
		_selection.get_selection_state().clear()
		await process_frame
		check(not _panel.visible and is_equal_approx(_camera.camera_state.zoom, level),
			"closing panel at %.0fx preserves zoom" % level)
	# Opening during a zoom keeps the transform that was visible at that instant.
	_camera.reset_view()
	_camera.zoom_at(_camera.size * 0.5, 4.0)
	_camera._process(0.016)
	var in_flight_zoom := _camera.camera_state.zoom
	_selection.get_selection_state().select(REGION_A)
	await process_frame
	check(_panel.visible and is_equal_approx(_camera.camera_state.zoom, in_flight_zoom)
		and _camera.camera_state.position.is_finite(), "opening during zoom preserves the visible transform")
	_selection.get_selection_state().clear()
	await process_frame
	# Exercise all requested logical viewport sizes and a narrow/tall case.
	for dimensions in [Vector2(1280, 720), Vector2(1600, 900), Vector2(1920, 1080), Vector2(2560, 1440), Vector2(720, 1280)]:
		_host.size = dimensions
		_panel.set_panel_width(minf(360.0, maxf(280.0, dimensions.x * 0.30)))
		await process_frame
		_selection.get_selection_state().select(REGION_A)
		await process_frame
		var title: Label = _panel.get_node("Padding/Content/Header/Name")
		var scroll: ScrollContainer = _panel.get_node("Padding/Content/Sections")
		check(title.autowrap_mode != TextServer.AUTOWRAP_OFF and close_button.visible,
			"long region name wraps and close control remains available at %s" % dimensions)
		check(title.get_global_rect().size.x <= scroll.size.x + 1.0,
			"long region title stays within available panel width at %s" % dimensions)
		check(_panel.get_global_rect().end.x <= _host.get_global_rect().end.x + 0.1,
			"panel stays within viewport width at %s" % dimensions)
		_selection.get_selection_state().clear()
		await process_frame
	# Resize with an open panel preserves zoom and valid transforms.
	_selection.get_selection_state().select(REGION_A)
	_camera.zoom_at(Vector2(300, 240), 4.0)
	_camera._process(0.016)
	var zoom_before_resize := _camera.camera_state.zoom
	_host.size = Vector2(1600, 900)
	await process_frame
	check(_panel.visible and is_equal_approx(_camera.camera_state.zoom, zoom_before_resize)
		and _camera.camera_state.position.is_finite(), "resize with open panel preserves zoom and camera state")
	# Close through signal path to restore full map area, then tear down.
	_selection.get_selection_state().clear()
	await process_frame
	check(_camera.size.x == _host.size.x and _camera.camera_state.fit_rect.end.x == _camera.size.x
		and _atlas.get_reserved_right_width() == 0.0,
		"closing panel restores full camera fit space and atlas area")
	_host.free()
	fixture.cleanup()


func main_scene_visibility_tests() -> void:
	var fixture := VisibilityFixture.new()
	check(fixture.setup() == OK, "visibility fixture loads synthetic MultiPolygon and concave regions")
	var main := MainScene.instantiate()
	root.size = Vector2(1600, 900)
	main.data_directory = fixture.directory
	root.add_child(main)
	await process_frame
	await process_frame
	await process_frame
	check(main.selection_controller != null and main.region_info_controller != null,
		"actual main.tscn loads and initializes from synthetic data without touching production PRG")
	await process_frame
	var camera: CameraController = main.camera
	var selection: SelectionController = main.selection_controller
	var panel: Control = main.region_info_panel
	var initial_mesh: ArrayMesh = (main.renderer.get_region("TEST-02").get_child(0) as MeshInstance2D).mesh
	check(selection.get_hit_tester().find_region(Vector2(12, 7)).is_empty()
		and selection.get_hit_tester().find_region(Vector2(10.03, 7)) == "TEST-02",
		"synthetic concavity excludes its notch and retains the clicked western stem")
	var zoom_levels := [1.0, 4.0, 8.0, 16.0]
	var click_cases := [
		[Vector2(10.03, 7), "TEST-02"],
		[Vector2(3.0, 7), "TEST-01"],
		[Vector2(12.0, 0.03), "TEST-02"],
		[Vector2(12.0, 13.97), "TEST-02"],
		[Vector2(8.0, 7), "TEST-01"],
	]
	for level in zoom_levels:
		for click_case in click_cases:
			var click_point: Vector2 = click_case[0]
			var expected_id: String = "ADM0-T" if level < 1.66 else click_case[1]
			selection.get_selection_state().clear()
			await process_frame
			main.renderer.set_lod_zoom(level)
			camera.camera_state.zoom = level
			camera.camera_state.target_zoom = level
			var requested_screen := Vector2(
				camera.size.x - 32.0 if expected_id == "TEST-02" else 32.0,
				32.0 if click_point.y < 1.0 else (camera.size.y - 32.0 if click_point.y > 13.0 else camera.size.y * 0.5)
			)
			camera.camera_state.position = requested_screen - click_point * camera.get_effective_scale()
			camera.camera_state._clamp_position()
			camera._apply_transform()
			var click_screen := camera.map_to_viewport(click_point)
			_push_mouse_motion(root, click_screen)
			_push_button(root, MOUSE_BUTTON_LEFT, true, click_screen)
			_push_button(root, MOUSE_BUTTON_LEFT, false, click_screen)
			var region_id := selection.get_selected_region_id()
			check(region_id == expected_id,
				"real main-scene input selects the intended synthetic region at %.0fx / %s" % [level, click_point])
			check(selection.has_selected_map_point() and selection.get_selected_map_point().distance_to(click_point) < 0.001,
				"clicked map anchor is recorded for the selected region")
			await process_frame
			await process_frame
			var anchor_screen := camera.map_to_screen(click_point)
			var safe_margin := minf(40.0, minf(camera.size.x, camera.size.y) * 0.5 - 0.5)
			var viewport_rect := Rect2(Vector2.ZERO, camera.size)
			check(panel.visible and anchor_screen.x >= 0.0 and anchor_screen.y >= 0.0
				and anchor_screen.x <= viewport_rect.end.x and anchor_screen.y <= viewport_rect.end.y,
				"clicked point remains visible after panel layout at %.0fx / %s" % [level, click_point])
			var safe_rect := Rect2(Vector2.ONE * safe_margin, camera.size - Vector2.ONE * safe_margin * 2.0)
			if level > 1.0 and click_point.x > 10.0 and click_point.y == 7.0:
				check(anchor_screen.x <= camera.size.x - safe_margin + 0.01,
					"right-edge click receives the configured margin when camera limits permit")
			check(is_equal_approx(camera.camera_state.zoom, level),
				"opening info panel preserves zoom %.0fx" % level)
			check((main.renderer.get_region("TEST-02").get_child(0) as MeshInstance2D).mesh == initial_mesh,
				"revealing selection reuses existing region ArrayMesh")
			# An already-safe point must not produce another camera movement.
			if anchor_screen.x >= safe_rect.position.x and anchor_screen.y >= safe_rect.position.y \
				and anchor_screen.x <= safe_rect.end.x and anchor_screen.y <= safe_rect.end.y:
				var safe_position := camera.camera_state.position
				camera.keep_map_point_in_safe_view(click_point, 40.0)
				check(camera.camera_state.position.is_equal_approx(safe_position),
					"camera stays still when selected point is already safe")
		selection.get_selection_state().clear()
		await process_frame
	# Change the selected region synchronously, before the clicked anchor's deferred layout runs.
	camera.camera_state.zoom = 16.0
	camera.camera_state.target_zoom = 16.0
	main.renderer.set_lod_zoom(16.0)
	var race_point := Vector2(10.03, 7.0)
	camera.camera_state.position = Vector2(camera.size.x - 32.0, camera.size.y * 0.5) \
		- race_point * camera.get_effective_scale()
	camera.camera_state._clamp_position()
	camera._apply_transform()
	var race_screen := camera.map_to_viewport(race_point)
	_push_mouse_motion(root, race_screen)
	_push_button(root, MOUSE_BUTTON_LEFT, true, race_screen)
	_push_button(root, MOUSE_BUTTON_LEFT, false, race_screen)
	check(selection.has_selected_map_point(), "right-edge click queues a region-specific reveal anchor")
	selection.get_selection_state().select("TEST-01")
	check(not selection.has_selected_map_point(), "selection change discards the queued previous-region anchor")
	await process_frame
	await process_frame
	check(selection.get_selected_region_id() == "TEST-01" and panel.visible
		and camera.get_visible_map_rect().intersection(selection.get_selected_region_bounds()).has_area(),
		"deferred layout follows the new programmatic selection, not the old click")
	selection.get_selection_state().clear()
	await process_frame
	# Programmatic selection has no click anchor, so use the bbox fallback with positive overlap.
	camera.camera_state.zoom = 16.0
	camera.camera_state.target_zoom = 16.0
	main.renderer.set_lod_zoom(16.0)
	camera.camera_state.position = Vector2(32, 32) - Vector2(13.5, 13.5) * camera.get_effective_scale()
	camera.camera_state._clamp_position()
	camera._apply_transform()
	selection.get_selection_state().select("TEST-02")
	await process_frame
	await process_frame
	var bbox := selection.get_selected_region_bounds()
	var visible_bbox := camera.get_visible_map_rect().intersection(bbox)
	var bbox_screen := Rect2(bbox.position * camera.get_effective_scale() + camera.camera_state.position,
		bbox.size * camera.get_effective_scale()).intersection(Rect2(Vector2.ZERO, camera.size))
	check(panel.visible and visible_bbox.has_area() and bbox_screen.size.x >= 40.0 and bbox_screen.size.y >= 40.0
		and camera.camera_state.zoom == 16.0,
		"programmatic selection uses its bbox fallback while preserving zoom")
	# A quick close or selection change invalidates an older deferred reveal.
	selection.get_selection_state().select("TEST-01")
	check(not selection.has_selected_map_point(), "programmatic selection does not reuse the previous region's click point")
	selection.get_selection_state().clear()
	var position_after_close := camera.camera_state.position
	await process_frame
	await process_frame
	check(not panel.visible and selection.get_selected_region_id().is_empty(),
		"close and selection changes cancel stale deferred camera reveals")
	check(camera.camera_state.position.is_equal_approx(position_after_close),
		"cancelled deferred reveal does not pan toward an older selection")
	# A map-mode transition may reveal only a previously visible point covered by
	# the newly expanded legend. A later manual pan invalidates that deferred work.
	var mode_point := Vector2(0.5, 0.5)
	camera.camera_state.zoom = 16.0
	camera.camera_state.target_zoom = 16.0
	var safe_target := Vector2(400.0, camera.size.y * 0.5)
	camera.camera_state.position = safe_target - mode_point * camera.get_effective_scale()
	camera.camera_state._clamp_position()
	camera._apply_transform()
	var mode_screen := camera.map_to_viewport(mode_point)
	_push_mouse_motion(root, mode_screen)
	_push_button(root, MOUSE_BUTTON_LEFT, true, mode_screen)
	_push_button(root, MOUSE_BUTTON_LEFT, false, mode_screen)
	check(selection.get_selected_region_id() == "TEST-01" and selection.has_selected_map_point(),
		"mode-layout regression starts with a clicked, tracked point")
	await process_frame
	await process_frame
	# A visible point outside the legend stays exactly where it is.
	camera.camera_state.position = Vector2(900.0, camera.size.y * 0.5) \
		- mode_point * camera.get_effective_scale()
	camera.camera_state._clamp_position()
	camera._apply_transform()
	var safe_mode_position: Vector2 = camera.camera_state.position
	main.map_mode_controller.set_mode(MapModeController.Mode.POPULATION)
	await process_frame
	await process_frame
	check(camera.camera_state.position.is_equal_approx(safe_mode_position),
		"mode change does not move a selected point that remains visible outside the legend")
	main.map_mode_controller.set_mode(MapModeController.Mode.ADMINISTRATIVE)
	await process_frame
	await process_frame
	# Position the clicked point in the compact selector's former empty vertical area.
	camera.camera_state.position = Vector2(200.0, main.get_camera_exclusion_rects()[0].end.y + 24.0) \
		- mode_point * camera.get_effective_scale()
	camera.camera_state._clamp_position()
	camera._apply_transform()
	main.map_mode_controller.set_mode(MapModeController.Mode.ADMINISTRATIVE)
	await process_frame
	await process_frame
	var position_after_safe_mode_change := camera.camera_state.position
	main.map_mode_controller.set_mode(MapModeController.Mode.POPULATION)
	await process_frame
	await process_frame
	await process_frame
	check(camera.camera_state.position != position_after_safe_mode_change
		and camera.map_to_screen(mode_point).x >= main.get_camera_exclusion_rects()[0].end.x,
		"new legend minimally reveals a point that was visible before the mode change")
	camera.user_interaction_started.emit()
	camera.pan_by(Vector2(-650.0, 0.0))
	var position_after_manual_pan := camera.camera_state.position
	check(not Rect2(Vector2.ZERO, camera.size).has_point(camera.map_to_screen(mode_point)),
		"manual pan can move the selected point beyond the viewport at 16x")
	main.map_mode_controller.set_mode(MapModeController.Mode.ADMINISTRATIVE)
	await process_frame
	await process_frame
	check(camera.camera_state.position.is_equal_approx(position_after_manual_pan),
		"mode change does not restore a selected point after manual pan moved it offscreen")
	main.map_mode_controller.set_mode(MapModeController.Mode.POPULATION)
	await process_frame
	await process_frame
	var before_admin_hide := camera.camera_state.position
	main.map_mode_controller.set_mode(MapModeController.Mode.ADMINISTRATIVE)
	await process_frame
	await process_frame
	check(camera.camera_state.position.is_equal_approx(before_admin_hide),
		"hiding the legend never causes an unnecessary camera pan")
	# A user gesture between scheduling and layout completion cancels the queued reveal.
	main.map_mode_controller.set_mode(MapModeController.Mode.POPULATION)
	await process_frame
	await process_frame
	main.map_mode_controller.set_mode(MapModeController.Mode.ADMINISTRATIVE)
	var deferred_pan_start := camera.camera_state.position
	camera.user_interaction_started.emit()
	camera.pan_by(Vector2(-180.0, 0.0))
	var deferred_pan_position := camera.camera_state.position
	await process_frame
	await process_frame
	check(not deferred_pan_position.is_equal_approx(deferred_pan_start)
		and camera.camera_state.position.is_equal_approx(deferred_pan_position),
		"manual pan cancels mode-layout correction before its deferred callback")
	for _iteration in 4:
		main.map_mode_controller.set_mode(MapModeController.Mode.POPULATION)
		await process_frame
		await process_frame
		main.map_mode_controller.set_mode(MapModeController.Mode.ADMINISTRATIVE)
		await process_frame
		await process_frame
	check(camera.camera_state.position.is_equal_approx(deferred_pan_position),
		"repeated mode switches preserve a manual camera position")
	main.map_mode_controller.set_mode(MapModeController.Mode.POPULATION)
	for level in [4.0, 8.0, 16.0]:
		main.map_mode_selector.set_collapsed(true)
		await process_frame
		await process_frame
		selection.get_selection_state().clear()
		camera.camera_state.zoom = level
		camera.camera_state.target_zoom = level
		camera.camera_state.position = Vector2(180.0, 300.0) - mode_point * camera.get_effective_scale()
		camera.camera_state._clamp_position()
		camera._apply_transform()
		var point := camera.map_to_viewport(mode_point)
		_push_mouse_motion(root, point)
		_push_button(root, MOUSE_BUTTON_LEFT, true, point)
		_push_button(root, MOUSE_BUTTON_LEFT, false, point)
		await process_frame
		await process_frame
		await process_frame
		camera.camera_state.position = Vector2(180.0, 300.0) - mode_point * camera.get_effective_scale()
		camera.camera_state._clamp_position()
		camera._apply_transform()
		check(main._is_map_point_visible(mode_point, main.get_camera_exclusion_rects()),
			"clicked point is visible before expansion at %sx" % level)
		var expand_point: Vector2 = main.map_mode_selector._collapse.get_global_rect().get_center()
		_push_mouse_motion(root, expand_point)
		_push_button(root, MOUSE_BUTTON_LEFT, true, expand_point)
		_push_button(root, MOUSE_BUTTON_LEFT, false, expand_point)
		for frame in 5:
			await process_frame
		check(main._is_map_point_visible(mode_point, main.get_camera_exclusion_rects()),
			"expansion reveals clicked point at %sx" % level)
		check(is_equal_approx(camera.camera_state.zoom, level),
			"expansion preserves zoom at %sx" % level)
		check(not main.renderer.is_country_view(), "expansion preserves ADM1 visibility")
		main.map_mode_selector.set_collapsed(true)
		await process_frame
		await process_frame
		camera.camera_state.position = Vector2(-100.0, 300.0) - mode_point * camera.get_effective_scale()
		camera.camera_state._clamp_position()
		camera._apply_transform()
		var offscreen_position := camera.camera_state.position
		main.map_mode_selector.set_collapsed(false)
		for frame in 5:
			await process_frame
		check(camera.camera_state.position.is_equal_approx(offscreen_position),
			"expansion does not restore offscreen selection at %sx" % level)
		main.map_mode_selector.set_collapsed(true)
		await process_frame
		await process_frame
		camera.camera_state.position = Vector2(180.0, 300.0) - mode_point * camera.get_effective_scale()
		camera.camera_state._clamp_position()
		camera._apply_transform()
		main.map_mode_selector.set_collapsed(false)
		camera.user_interaction_started.emit()
		var cancelled_position := camera.camera_state.position
		for frame in 5:
			await process_frame
		check(camera.camera_state.position.is_equal_approx(cancelled_position),
			"user interaction cancels pending expansion reveal at %sx" % level)
	main.queue_free()
	await process_frame
	fixture.cleanup()


func _on_test_panel_open_changed(is_open: bool) -> void:
	var width := minf(360.0, maxf(280.0, _host.size.x * 0.30))
	_panel.set_panel_width(width)
	_atlas.set_reserved_right_width(width if is_open else 0.0)
	var fit_rect := Rect2(Vector2.ZERO, _camera.size)
	if is_open:
		fit_rect.size.x -= width
	_camera.set_fit_rect(fit_rect)
	if is_open:
		call_deferred("_reveal_selected_after_layout")


func _reveal_selected_after_layout() -> void:
	await process_frame
	if _panel.visible:
		_camera.keep_map_rect_visible(_selection.get_selected_region_bounds())


func _push_map_click(map_point: Vector2) -> void:
	var point := _camera.map_to_viewport(map_point)
	_push_mouse_motion(root, point)
	_push_button(root, MOUSE_BUTTON_LEFT, true, point)
	_push_button(root, MOUSE_BUTTON_LEFT, false, point)


func _push_mouse_motion(viewport: Viewport, point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	viewport.push_input(motion, true)


func _push_button(viewport: Viewport, button: MouseButton, pressed: bool, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = point
	event.global_position = point
	event.factor = 1.0
	viewport.push_input(event, true)


func _push_key(viewport: Viewport, key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	viewport.push_input(event, true)
