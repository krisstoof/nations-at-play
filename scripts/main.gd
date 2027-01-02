extends Control

signal game_menu_requested
signal sound_requested(cue: StringName)
signal save_menu_visibility_changed(is_open: bool)
signal campaign_initialization_finished(success: bool)
signal user_preference_changed(section: String, key: String, value: Variant)

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const MapContextData = preload("res://scripts/data/map_context_data_loader.gd")
const MapLabelData = preload("res://scripts/data/map_label_data_loader.gd")
const MapLodState = preload("res://scripts/map/map_lod_state.gd")
const UserPreferencesScript = preload("res://scripts/settings/user_preferences.gd")
const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const MapLabelLayerScript = preload("res://scripts/map/map_label_layer.gd")
const MapChangeOverlay = preload("res://scripts/map/map_change_overlay.gd")
const SelectionController = preload("res://scripts/map/region_selection_controller.gd")
const MapRendererScript = preload("res://scripts/map/map_renderer.gd")
const RegionInfoControllerScript = preload("res://scripts/ui/region_info_controller.gd")
const RegionInfoPanelScript = preload("res://scripts/ui/region_info_panel.gd")
const RegionInfoViewModelScript = preload("res://scripts/ui/region_info_view_model.gd")
const RegionManagementPanelScript = preload("res://scripts/ui/region_management_panel.gd")
const InvestmentDialogScript = preload("res://scripts/ui/investment_dialog.gd")
const MapModeControllerScript = preload("res://scripts/map/modes/map_mode_controller.gd")
const MapModeSelectorScript = preload("res://scripts/ui/map_mode_selector.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const RegionalProblemSignalMonitor = preload("res://scripts/simulation/regional_problem_signal_monitor.gd")
const SimulationRunner = preload("res://scripts/simulation_runner.gd")
const SaveGameService = preload("res://scripts/save/save_game_service.gd")
const SaveGamePanel = preload("res://scripts/ui/save_game_panel.gd")
const EventJournalPanel = preload("res://scripts/ui/event_journal_panel.gd")
const CentralInvestmentPanelScript = preload("res://scripts/ui/central_investment_panel.gd")
const InvestmentCancellationConfirmation = preload("res://scripts/ui/investment_cancellation_confirmation.gd")
const RegionComparisonPanelScript = preload("res://scripts/ui/region_comparison_panel.gd")
const MonthlyCountryReport = preload("res://scripts/domain/world/monthly_country_report.gd")
const AnnualCountryReport = preload("res://scripts/domain/world/annual_country_report.gd")
const MonthlyCountryReportPanel = preload("res://scripts/ui/monthly_country_report_panel.gd")
const DevelopmentProgramPanel = preload("res://scripts/ui/development_program_panel.gd")
const PoliticalAssessmentPanel = preload("res://scripts/ui/political_assessment_panel.gd")
const DiplomacyPanel = preload("res://scripts/ui/diplomacy_panel.gd")
const OperationalWarfarePanel = preload("res://scripts/ui/operational_warfare_panel.gd")
const OperationalWarfareDemoScenario = preload("res://scripts/simulation/operational_warfare_demo_scenario.gd")
const DecisionGuidePanelScript = preload("res://scripts/ui/decision_guide_panel.gd")
const DEFAULT_DATA_DIRECTORY := "res://data/generated/europe-game-5.1.1-prg-2025"
const LEGACY_POLAND_DATA_DIRECTORY := "res://data/generated/prg-pl-2025"
const POPULATION_METADATA_PATH := "res://data/population/index.json"
const LEGACY_POPULATION_METADATA_PATH := "res://data/population/pl-adm1-2024/metadata.json"
const COASTAL_WATER_POLICY_VERSION := 1
const MAP_REBUILD_COMMAND := "python tools/gis/build_europe_game_map.py --prg-dir data/generated/prg-pl-2025 --europe-dir data/generated/europe-5.1.1"
const REGION_SAFE_MARGIN := 40.0
const CAMERA_LAYOUT_MARGIN := 24.0
const COUNTRY_LABEL_MAX_AREA_M2 := 4.0e12
const COUNTRY_OVERVIEW_LABEL_IDS := ["RU", "FR", "ES", "DE", "PL", "IT", "GB", "UA", "SE", "NO"]

@onready var renderer: MapRendererScript = $MapArea/MapRoot
@onready var status: PanelContainer = $StatusOverlay
@onready var camera: CameraController = $MapArea
@onready var atlas_overlay: Control = $AtlasOverlay
@onready var region_info_panel: RegionInfoPanelScript = $RegionInfoPanel
@onready var region_management_panel: RegionManagementPanelScript = $RegionManagementPanel
@onready var map_mode_selector: MapModeSelectorScript = $MapModeSelector
var selection_controller: SelectionController
var region_info_controller: RegionInfoControllerScript
var map_mode_controller: MapModeControllerScript
var map_label_layer: MapLabelLayerScript
var map_change_overlay: MapChangeOverlay
var simulation_engine: SimulationEngine
var simulation_runner: SimulationRunner
var data_directory := DEFAULT_DATA_DIRECTORY
var _map_data: MapData
var _data_initialized := false
var _map_projected_crs := ""
var _user_preferences: Dictionary = UserPreferencesScript.default_settings()
var _map_effects_enabled := true
var _user_ui_scale := 1.0
var _poland_map_bounds := Rect2()
var _reveal_generation := 0
var _suppress_selection_reveal := false
var _preserve_camera_for_region_comparison := false
var _mode_reveal_generation := 0
var _meters_per_map_unit := 0.0
var _population_cache := {}
var _investment_notice: VBoxContainer
var _investment_notice_scroll: ScrollContainer
var _event_journal_panel: EventJournalPanel
var _monthly_country_report_panel: MonthlyCountryReportPanel
var _active_investment_panel: CentralInvestmentPanelScript
var _investment_cancellation_confirmation: InvestmentCancellationConfirmation
var _investment_dialog: InvestmentDialogScript
var _region_comparison_panel: RegionComparisonPanelScript
var _development_program_panel: DevelopmentProgramPanel
var _political_assessment_panel: PoliticalAssessmentPanel
var _diplomacy_panel: DiplomacyPanel
var _operational_warfare_panel: OperationalWarfarePanel
var _decision_guide_panel: DecisionGuidePanelScript
var _decision_guide_quote_snapshot: Dictionary = {}
var _decision_guide_return_pending := false
var _pending_investment_reports: Array[Dictionary] = []
var _pending_investment_cancellation_reports: Array[Dictionary] = []
var _investment_report_batch_queued := false
var _finance_refresh_queued := false
var _population_mode_refresh_queued := false
var _notice_layout_queued := false
var _label_layout_queued := false
var _management_panel_layout_queued := false
var _report_batch_count := 0
var _notice_layout_count := 0
var _label_layout_flush_count := 0
var _save_service: SaveGameService
var _save_panel: SaveGamePanel
var _cached_save_thumbnail: Image
var _month_autosave_pending := false
var _save_compatibility := {}
var _shell_menu_open := false
var _campaign_dirty := false
var _startup_profile_diagnostics: Dictionary = {}
var _map_renderer_build_ms := 0.0


func get_startup_profile_diagnostics() -> Dictionary:
	return _startup_profile_diagnostics.duplicate(true)


static func _coastal_map_data_warning_for(metadata: Dictionary) -> String:
	var water_mask: Dictionary = metadata.get("surface_water_mask", {})
	var selection: Dictionary = water_mask.get("coastal_water_selection", {})
	if int(selection.get("display_policy_version", -1)) == COASTAL_WATER_POLICY_VERSION \
			and int(selection.get("retained_component_count", -1)) == 7:
		return ""
	return "Wygenerowana mapa wybrzeża jest nieaktualna. Przebuduj dane poleceniem: " \
		+ MAP_REBUILD_COMMAND


func _ready() -> void:
	$Background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$TopBar.resized.connect(_layout_hud)
	$TopBar._finance_panel.visibility_changed.connect(_on_finance_panel_visibility_changed)
	$MapScaleOverlay.resized.connect(_layout_hud)
	region_management_panel.visibility_changed.connect(_on_management_panel_visibility_changed)
	region_management_panel.collapse_changed.connect(_on_management_panel_collapse_changed)
	region_info_panel.resized.connect(_queue_management_panel_layout)
	map_mode_selector.resized.connect(_on_map_area_resized)
	map_mode_selector.resized.connect(_queue_management_panel_layout)
	map_mode_selector.resized.connect(_position_scale_overlay)
	map_mode_selector.collapse_changing.connect(_schedule_layout_reveal)
	status.exclusions_changed.connect(_refresh_labels_after_layout)
	status.exclusions_changed.connect(_queue_investment_notice_layout)
	_layout_hud()
	resized.connect(_on_main_resized)
	camera.resized.connect(_on_map_area_resized)
	region_info_panel.set_panel_width(_panel_width())
	await get_tree().process_frame
	await get_tree().process_frame
	var start := Time.get_ticks_msec()
	var environment_data_directory := OS.get_environment("NATIONS_GAME_MAP_DIR")
	if not environment_data_directory.is_empty():
		data_directory = environment_data_directory
	var check_default_coastal_policy := data_directory == DEFAULT_DATA_DIRECTORY
	var data := MapData.new()
	var meshes := MeshData.new()
	if not FileAccess.file_exists(data_directory.path_join("region_catalog.json")) \
			and data_directory == DEFAULT_DATA_DIRECTORY:
		data_directory = LEGACY_POLAND_DATA_DIRECTORY
	var population_path := POPULATION_METADATA_PATH \
		if data_directory == DEFAULT_DATA_DIRECTORY else (LEGACY_POPULATION_METADATA_PATH \
		if data_directory == LEGACY_POLAND_DATA_DIRECTORY else "")
	var country_registry_path := "res://data/europe/country_catalog.json" \
		if data_directory in [DEFAULT_DATA_DIRECTORY, LEGACY_POLAND_DATA_DIRECTORY] else ""
	var map_data_started_usec := Time.get_ticks_usec()
	var map_data_error := data.load_from_directory(data_directory, population_path, country_registry_path, true)
	var map_data_load_ms := float(Time.get_ticks_usec() - map_data_started_usec) / 1000.0
	if map_data_error != OK:
		_failed(data.get_last_error())
		campaign_initialization_finished.emit(false)
		return
	var coastal_map_metadata: Variant = {}
	var coastal_map_metadata_path := data_directory.path_join("composite_map_metadata.json")
	if FileAccess.file_exists(coastal_map_metadata_path):
		coastal_map_metadata = JSON.parse_string(
			FileAccess.get_file_as_string(coastal_map_metadata_path))
	var coastal_map_warning := _coastal_map_data_warning_for(
		coastal_map_metadata if coastal_map_metadata is Dictionary else {}) \
		if check_default_coastal_policy else ""
	if not coastal_map_warning.is_empty():
		push_warning(coastal_map_warning)
		status.show_warning("Nieaktualne dane wybrzeża", coastal_map_warning)
	var optional_layer_warnings: Array[String] = []
	var unavailable_layers: PackedStringArray = []
	if not data.get_population_error().is_empty():
		printerr("POPULATION_LOAD_WARNING: " + data.get_population_error())
		unavailable_layers.append("ludność")
		optional_layer_warnings.append("Dane ludnościowe są niedostępne: " + data.get_population_error())
	var mesh_data_started_usec := Time.get_ticks_usec()
	var mesh_data_error := meshes.load_from_directory(data_directory, data)
	var mesh_data_load_ms := float(Time.get_ticks_usec() - mesh_data_started_usec) / 1000.0
	if mesh_data_error != OK:
		_failed(meshes.get_last_error())
		campaign_initialization_finished.emit(false)
		return
	var context_data: MapContextData
	var context_data_load_ms := 0.0
	if FileAccess.file_exists(data_directory.path_join("map_context_meshes.json")):
		context_data = MapContextData.new()
		var context_data_started_usec := Time.get_ticks_usec()
		var context_data_error := context_data.load_from_directory(data_directory, data)
		context_data_load_ms = float(Time.get_ticks_usec() - context_data_started_usec) / 1000.0
		if context_data_error != OK:
			_failed(context_data.get_last_error())
			campaign_initialization_finished.emit(false)
			return
	var label_data := MapLabelData.new()
	var label_definitions: Array[Dictionary] = []
	var label_warning_reason := ""
	var label_data_load_ms := 0.0
	if FileAccess.file_exists(data_directory.path_join("map_labels.json")):
		var label_data_started_usec := Time.get_ticks_usec()
		var label_data_error := label_data.load_from_directory(data_directory,
			data.get_metadata(), data.get_catalog())
		label_data_load_ms = float(Time.get_ticks_usec() - label_data_started_usec) / 1000.0
		if label_data_error != OK:
			label_warning_reason = label_data.get_last_error()
		else:
			label_definitions = label_data.get_labels()
	else:
		label_warning_reason = "Brak pliku map_labels.json."
	var loaded := Time.get_ticks_msec()
	var scene_build_started_usec := Time.get_ticks_usec()
	var setup_error := setup_from_data(data, meshes, label_definitions, context_data)
	var scene_build_ms := float(Time.get_ticks_usec() - scene_build_started_usec) / 1000.0
	if setup_error != OK:
		_failed("Nie można przygotować warstw mapy i panelu regionu.")
		campaign_initialization_finished.emit(false)
		return
	if not label_warning_reason.is_empty():
		unavailable_layers.append("etykiety")
		optional_layer_warnings.append("Etykiety mapy są wyłączone. Powód: %s\nAby wygenerować ponownie: python tools/gis/import_prg.py --download --adm1-only; python tools/gis/import_europe.py --download; python tools/gis/build_europe_game_map.py --prg-dir data/generated/prg-pl-2025 --europe-dir data/generated/europe-5.1.1" % label_warning_reason)
	if not optional_layer_warnings.is_empty():
		var message := "Warstwy opcjonalne wymagają ponownego importu:\n" + "\n".join(optional_layer_warnings)
		push_warning(message)
		status.show_warning("Niedostępne: " + ", ".join(unavailable_layers), message)
		_layout_hud()
	if not coastal_map_warning.is_empty():
		_layout_hud()
	var data_timing: Dictionary = data.get_load_timing_diagnostics()
	var mesh_timing: Dictionary = meshes.get_load_timing_diagnostics()
	var context_timing: Dictionary = context_data.get_load_timing_diagnostics() \
		if context_data != null else {}
	var label_timing: Dictionary = label_data.get_load_timing_diagnostics()
	_startup_profile_diagnostics = {
		"map_data_load_ms": map_data_load_ms,
		"mesh_data_load_ms": mesh_data_load_ms,
		"context_data_load_ms": context_data_load_ms,
		"label_data_load_ms": label_data_load_ms,
		"data_file_io_ms": float(data_timing.get("file_io_ms", 0.0)) \
			+ float(mesh_timing.get("file_io_ms", 0.0)) \
			+ float(context_timing.get("file_io_ms", 0.0)) \
			+ float(label_timing.get("file_io_ms", 0.0)),
		"json_parse_ms": float(data_timing.get("json_parse_ms", 0.0)) \
			+ float(mesh_timing.get("json_parse_ms", 0.0)) \
			+ float(context_timing.get("json_parse_ms", 0.0)) \
			+ float(label_timing.get("json_parse_ms", 0.0)),
		"mesh_buffer_decode_ms": float(mesh_timing.get("mesh_buffer_decode_ms", 0.0)) \
			+ float(context_timing.get("mesh_buffer_decode_ms", 0.0)),
		"scene_build_ms": scene_build_ms,
		"map_renderer_build_ms": _map_renderer_build_ms,
		"runtime_triangulation_ms": 0.0,
		"runtime_triangulation_source": "precomputed mesh package"
	}
	print("Map load: %d ms, construction: %d ms" % [loaded - start, Time.get_ticks_msec() - loaded])
	campaign_initialization_finished.emit(true)


## Initializes the existing main scene from already validated data. Keeping the
## injection point explicit allows scene-level tests to use synthetic datasets.
func setup_from_data(data: MapData, meshes: MeshData, label_definitions: Array[Dictionary] = [],
		context_data: MapContextData = null) -> Error:
	if _data_initialized or data == null or meshes == null:
		return ERR_INVALID_PARAMETER
	_map_data = data
	var ids := data.get_region_ids()
	if ids.is_empty():
		return ERR_INVALID_DATA
	var country_id := "PL" if data.get_catalog().get_country("PL") != null \
		and not data.get_catalog().get_region_ids_at_level("PL", 1).is_empty() \
		else data.get_catalog().get_region(ids[0]).country_id
	var config := {
		"scenario_id": "poland-2025" if country_id == "PL" else "test-" + country_id,
		"country_id": country_id,
		"start_date": "2025-01-01",
		"admin_level": 1,
		"infrastructure_index": 25,
		"expected_region_count": 16 if data_directory == DEFAULT_DATA_DIRECTORY else 0,
		"regional_problem_signals": RegionalProblemSignalMonitor.defaults(),
	}
	var requested_scenario_id := OperationalWarfareDemoScenario.requested_scenario_id(
		OS.get_cmdline_user_args(), OS.get_environment("NATIONS_GAME_SCENARIO"))
	if not requested_scenario_id.is_empty():
		if requested_scenario_id != OperationalWarfareDemoScenario.SCENARIO_ID:
			return ERR_INVALID_PARAMETER
		var demo_scenario: Dictionary = OperationalWarfareDemoScenario.build(data.get_catalog(), config)
		if not demo_scenario.get("success", false):
			return ERR_INVALID_DATA
		config = demo_scenario.configuration
	simulation_engine = SimulationEngine.new()
	if simulation_engine.initialize(data.get_catalog(), config) != OK:
		return ERR_INVALID_DATA
	var renderer_build_started_usec := Time.get_ticks_usec()
	var renderer_build_error := renderer.build(data, meshes, context_data)
	_map_renderer_build_ms = float(Time.get_ticks_usec() - renderer_build_started_usec) / 1000.0
	if renderer_build_error != OK:
		return ERR_INVALID_DATA
	if not renderer.adm1_country_ready.is_connected(_on_adm1_country_ready):
		renderer.adm1_country_ready.connect(_on_adm1_country_ready)
	if not renderer.adm1_country_unloaded.is_connected(_on_adm1_country_unloaded):
		renderer.adm1_country_unloaded.connect(_on_adm1_country_unloaded)
	if not renderer.adm1_package_failed.is_connected(_on_adm1_package_failed):
		renderer.adm1_package_failed.connect(_on_adm1_package_failed)
	renderer.set_alliance_country_ids(simulation_engine.get_active_alliance_country_ids())
	var map_metadata := data.get_metadata()
	_map_projected_crs = str(map_metadata.get("projected_crs", ""))
	_meters_per_map_unit = float(map_metadata.get("meters_per_map_unit", 0.0))
	renderer.set_player_country_id(simulation_engine.get_country_id())
	renderer.terrain_relief.set_enabled(bool(_user_preferences.get("map", {}).get("terrain_relief", true)))
	if not camera.configure(renderer, renderer.get_map_bounds(), renderer.get_camera_bounds(),
			_meters_per_map_unit):
		return ERR_INVALID_DATA
	camera.view_changed.connect(_on_camera_view_changed)
	camera.view_restored.connect(_on_camera_view_restored)
	camera.transform_changed.connect(_update_terrain_relief_view)
	camera.set_fit_rect(get_camera_fit_rect())
	if data.get_metadata().get("composite_dataset_id", "") == "prg-pl-2025+natural-earth-europe-5.1.1":
		var poland_bounds := Rect2()
		for id in data.get_region_ids():
			if not id.begins_with("PL-ADM1-"):
				continue
			var region_rect := data.get_region_spatial_bounds(id)
			poland_bounds = region_rect if not poland_bounds.has_area() else poland_bounds.merge(region_rect)
		if poland_bounds.has_area():
			_poland_map_bounds = poland_bounds
			var initial_zoom := 3.0
			var center_screen := camera.camera_state.fit_rect.get_center()
			camera.restore_view(center_screen - poland_bounds.get_center()
				* camera.camera_state.base_scale * initial_zoom, initial_zoom)
	camera.user_interaction_started.connect(_on_camera_user_interaction)
	selection_controller = SelectionController.new()
	selection_controller.name = "RegionSelectionController"
	add_child(selection_controller)
	if selection_controller.configure(data, camera, renderer) != OK:
		return ERR_INVALID_DATA
	map_change_overlay = MapChangeOverlay.new()
	map_change_overlay.name = "MapChangeOverlay"
	camera.add_child(map_change_overlay)
	map_change_overlay.configure(camera, renderer, selection_controller.get_hit_tester(),
		label_definitions, _get_change_exclusions)
	map_change_overlay.visible = not renderer.is_country_view()
	# Geographic labels handle camera transforms after change markers so
	# their layout sees the current marker rectangles in the same frame.
	if not label_definitions.is_empty():
		var country_labels := _country_level_labels(data, renderer, label_definitions)
		map_label_layer = MapLabelLayerScript.new()
		map_label_layer.name = "MapLabelLayer"
		map_label_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		map_label_layer.z_index = 5
		camera.add_child(map_label_layer)
		if map_label_layer.configure(country_labels, data.get_catalog(), camera,
				_get_label_exclusions, renderer.is_country_view(),
				selection_controller.get_hit_tester()) != OK:
			return ERR_INVALID_DATA
		map_change_overlay.layout_changed.connect(map_label_layer.set_exclusions_changed)
	map_mode_selector.change_animations_toggled.connect(func(enabled: bool):
		map_change_overlay.animations_enabled = enabled
		_user_preferences.map.animate_effects = enabled
		user_preference_changed.emit("map", "animate_effects", enabled))
	region_info_controller = RegionInfoControllerScript.new()
	region_info_controller.name = "RegionInfoController"
	add_child(region_info_controller)
	region_info_controller.panel_open_changed.connect(_on_panel_open_changed)
	if region_info_controller.configure(data.get_catalog(), selection_controller, region_info_panel, data, simulation_engine.get_reader()) != OK:
		return ERR_INVALID_DATA
	region_info_controller.configure_development(simulation_engine, region_management_panel)
	_investment_dialog = InvestmentDialogScript.new()
	add_child(_investment_dialog)
	_investment_dialog.configure(simulation_engine, data.get_catalog())
	_investment_dialog.visibility_changed.connect(_on_investment_dialog_visibility_changed)
	_investment_dialog.get_investment_panel().quote_changed.connect(
		_on_decision_guide_quote_changed)
	region_management_panel.investment_dialog_requested.connect(_open_investment_dialog)
	_investment_dialog.get_investment_panel().cancellation_requested.connect(
		func(order_id: String) -> void: _request_investment_cancellation(order_id))
	_investment_cancellation_confirmation = InvestmentCancellationConfirmation.new()
	_investment_cancellation_confirmation.name = "InvestmentCancellationConfirmation"
	_investment_cancellation_confirmation.configure(simulation_engine)
	_investment_cancellation_confirmation.cancellation_rejected.connect(_on_investment_cancellation_rejected)
	add_child(_investment_cancellation_confirmation)
	region_management_panel.cancellation_requested.connect(func(order_id: String):
		_request_investment_cancellation(order_id))
	var country := data.get_catalog().get_country(country_id)
	$TopBar.set_country(country.name if country != null else country_id)
	$TopBar.configure_finances(simulation_engine.get_reader(), country_id)
	simulation_engine.investment_started.connect(_queue_finance_refresh)
	simulation_engine.investment_started.connect(func(_order: Dictionary): sound_requested.emit(&"start"))
	simulation_engine.economy_changed.connect(_queue_finance_refresh)
	simulation_engine.investment_cancelled.connect(func(_order: Dictionary, _report: Dictionary) -> void:
		sound_requested.emit(&"cancel")
		_queue_finance_refresh())
	_investment_notice_scroll = ScrollContainer.new()
	_investment_notice_scroll.z_index = 11
	_investment_notice_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_investment_notice_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	_investment_notice_scroll.hide()
	add_child(_investment_notice_scroll)
	_investment_notice = VBoxContainer.new()
	_investment_notice.name = "InvestmentNotices"
	_investment_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_investment_notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_investment_notice_scroll.add_child(_investment_notice)
	_investment_notice.child_order_changed.connect(_queue_investment_notice_layout)
	_investment_notice.minimum_size_changed.connect(_queue_investment_notice_layout)
	_investment_notice.child_exiting_tree.connect(func(_child):
		if _investment_notice.get_child_count() <= 1:
			_investment_notice_scroll.hide())
	$TopBar.event_journal_requested.connect(_toggle_event_journal)
	_event_journal_panel = EventJournalPanel.new()
	_event_journal_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_event_journal_panel.z_index = 30
	add_child(_event_journal_panel)
	_event_journal_panel.visibility_changed.connect(_queue_investment_notice_layout)
	region_info_panel.investment_report_requested.connect(_open_investment_report)
	_event_journal_panel.show_region_requested.connect(_show_investment_report_region)
	_event_journal_panel.investment_requested.connect(_open_investment_dialog)
	_event_journal_panel.monthly_report_requested.connect(_open_monthly_country_report)
	_event_journal_panel.layout_in_viewport(size)
	_monthly_country_report_panel = MonthlyCountryReportPanel.new()
	_monthly_country_report_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_monthly_country_report_panel.z_index = 31
	add_child(_monthly_country_report_panel)
	_monthly_country_report_panel.visibility_changed.connect(_queue_investment_notice_layout)
	_monthly_country_report_panel.show_region_requested.connect(_show_monthly_report_region)
	_monthly_country_report_panel.layout_in_viewport(size)
	_active_investment_panel = CentralInvestmentPanelScript.new()
	_active_investment_panel.name = "ActiveInvestmentPanel"
	_active_investment_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_active_investment_panel.z_index = 32
	add_child(_active_investment_panel)
	_active_investment_panel.layout_in_viewport(size)
	_active_investment_panel.order_selected.connect(_open_active_investment_region)
	_active_investment_panel.active_count_changed.connect(Callable($TopBar, "set_active_investment_count"))
	_active_investment_panel.visibility_changed.connect(_queue_investment_notice_layout)
	$TopBar.active_investments_requested.connect(_toggle_active_investment_panel)
	_active_investment_panel.configure(simulation_engine.get_reader(), data.get_catalog(), country_id)
	_active_investment_panel.cancellation_requested.connect(func(order_id: String, _region_id: String):
		_request_investment_cancellation(order_id))
	_region_comparison_panel = RegionComparisonPanelScript.new()
	_region_comparison_panel.name = "RegionComparisonPanel"
	_region_comparison_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_region_comparison_panel.z_index = 33
	add_child(_region_comparison_panel)
	_region_comparison_panel.visibility_changed.connect(_queue_investment_notice_layout)
	_region_comparison_panel.show_region_requested.connect(_show_region_from_comparison)
	_region_comparison_panel.investment_requested.connect(_open_investment_dialog)
	_region_comparison_panel.layout_in_viewport(size)
	_region_comparison_panel.configure(simulation_engine.get_reader(), data.get_catalog(), country_id)
	$TopBar.region_comparison_requested.connect(_open_region_comparison_panel)
	_development_program_panel = DevelopmentProgramPanel.new()
	_development_program_panel.name = "DevelopmentProgramPanel"
	_development_program_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_development_program_panel.z_index = 34
	add_child(_development_program_panel)
	_development_program_panel.visibility_changed.connect(_queue_investment_notice_layout)
	_development_program_panel.layout_in_viewport(size, _ui_scale_factor())
	_development_program_panel.configure(simulation_engine, data.get_catalog())
	$TopBar.development_program_requested.connect(_toggle_development_program_panel)
	$TopBar.set_development_program(simulation_engine.get_development_program())
	simulation_engine.development_program_changed.connect(_on_development_program_changed)
	_political_assessment_panel = PoliticalAssessmentPanel.new()
	_political_assessment_panel.name = "PoliticalAssessmentPanel"
	_political_assessment_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	add_child(_political_assessment_panel)
	_political_assessment_panel.visibility_changed.connect(_queue_investment_notice_layout)
	_political_assessment_panel.layout_in_viewport(size, _ui_scale_factor())
	_political_assessment_panel.configure(simulation_engine, data.get_catalog())
	_political_assessment_panel.cancellation_requested.connect(_request_investment_cancellation)
	$TopBar.political_assessment_requested.connect(_toggle_political_assessment_panel)
	$TopBar.set_political_assessment(simulation_engine.get_internal_politics_state())
	simulation_engine.political_assessment_changed.connect(_on_political_assessment_changed)
	_diplomacy_panel = DiplomacyPanel.new()
	_diplomacy_panel.name = "DiplomacyPanel"
	_diplomacy_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_diplomacy_panel.z_index = 36
	add_child(_diplomacy_panel)
	_diplomacy_panel.visibility_changed.connect(_queue_investment_notice_layout)
	_diplomacy_panel.layout_in_viewport(size, _ui_scale_factor())
	_diplomacy_panel.configure(simulation_engine, data.get_catalog())
	$TopBar.diplomacy_requested.connect(_toggle_diplomacy_panel)
	simulation_engine.diplomacy_changed.connect(_on_diplomacy_changed)
	_operational_warfare_panel = OperationalWarfarePanel.new()
	_operational_warfare_panel.name = "OperationalWarfarePanel"
	_operational_warfare_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_operational_warfare_panel.z_index = 37
	add_child(_operational_warfare_panel)
	_operational_warfare_panel.visibility_changed.connect(_queue_investment_notice_layout)
	_operational_warfare_panel.layout_in_viewport(size, _ui_scale_factor())
	_operational_warfare_panel.configure(simulation_engine, data.get_catalog())
	_operational_warfare_panel.front_region_requested.connect(_show_operational_front_region)
	$TopBar.operational_warfare_requested.connect(_toggle_operational_warfare_panel)
	simulation_engine.operational_warfare_changed.connect(_on_operational_warfare_changed)
	_update_operational_fronts()
	_decision_guide_panel = DecisionGuidePanelScript.new()
	_decision_guide_panel.name = "DecisionGuidePanel"
	_decision_guide_panel.anchor_left = 1.0
	_decision_guide_panel.anchor_right = 1.0
	_decision_guide_panel.anchor_top = 0.0
	_decision_guide_panel.anchor_bottom = 1.0
	_decision_guide_panel.offset_left = -360.0
	_decision_guide_panel.offset_right = 0.0
	add_child(_decision_guide_panel)
	_decision_guide_panel.visibility_changed.connect(_on_decision_guide_visibility_changed)
	_decision_guide_panel.compare_regions_requested.connect(_open_guide_region_comparison)
	_decision_guide_panel.investment_quote_requested.connect(_open_guide_investment_quote)
	_decision_guide_panel.active_investments_requested.connect(_open_guide_active_investments)
	_decision_guide_panel.event_journal_requested.connect(_open_guide_event_journal)
	_decision_guide_panel.monthly_report_requested.connect(_open_guide_monthly_report)
	$TopBar.decision_guide_requested.connect(_toggle_decision_guide)
	_layout_decision_guide_panel()
	simulation_engine.investment_started.connect(func(_order: Dictionary) -> void:
		_on_decision_guide_campaign_changed())
	simulation_engine.investment_progressed.connect(func(_order: Dictionary) -> void:
		_on_decision_guide_campaign_changed())
	simulation_engine.investment_completed.connect(func(_order: Dictionary) -> void:
		_on_decision_guide_campaign_changed())
	simulation_engine.investment_cancelled.connect(func(_order: Dictionary, _report: Dictionary) -> void:
		_on_decision_guide_campaign_changed())
	simulation_engine.investment_budget_changed.connect(
		func(_country_id: String, _budget: int) -> void: _on_decision_guide_campaign_changed())
	simulation_engine.economy_changed.connect(
		func(_country_id: String) -> void: _on_decision_guide_campaign_changed())
	simulation_engine.regions_changed.connect(func(region_ids: Array[String]) -> void:
		if not region_ids.is_empty():
			_region_comparison_panel.queue_reader_refresh())
	simulation_engine.date_changed.connect(func(value: String) -> void:
		_region_comparison_panel.on_date_changed(value))
	simulation_engine.investment_started.connect(func(_order: Dictionary) -> void:
		_region_comparison_panel.queue_reader_refresh())
	simulation_engine.investment_completed.connect(func(_order: Dictionary) -> void:
		_region_comparison_panel.queue_reader_refresh())
	simulation_engine.investment_cancelled.connect(func(_order: Dictionary, _report: Dictionary) -> void:
		_region_comparison_panel.queue_reader_refresh())
	simulation_engine.investment_budget_changed.connect(func(changed_country_id: String, budget: int) -> void:
		_region_comparison_panel.on_investment_budget_changed(changed_country_id, budget))
	simulation_engine.development_program_changed.connect(func(program: Dictionary) -> void:
		_region_comparison_panel.on_development_program_changed(program))
	simulation_engine.investment_started.connect(func(_order: Dictionary) -> void:
		_active_investment_panel.queue_reader_refresh())
	simulation_engine.investment_progressed.connect(func(_order: Dictionary) -> void:
		_active_investment_panel.queue_reader_refresh())
	simulation_engine.investment_completed.connect(func(_order: Dictionary) -> void:
		_active_investment_panel.queue_reader_refresh())
	simulation_engine.investment_cancelled.connect(func(_order: Dictionary, _report: Dictionary) -> void:
		_active_investment_panel.queue_reader_refresh())
	_sync_monthly_country_report()
	simulation_engine.investment_completed.connect(func(order):
		sound_requested.emit(&"complete")
		var definition = data.get_catalog().get_region(order.region_id)
		var notice := Label.new()
		notice.add_to_group("investment_completion_notifications")
		notice.mouse_filter = Control.MOUSE_FILTER_STOP
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		notice.text = "%s: inwestycja ukończona · otwórz dziennik" % definition.name
		notice.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var report_id: String = order.order_id
		notice.gui_input.connect(func(event):
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				_open_investment_report(report_id)
		)
		_investment_notice.add_child(notice)
		_queue_investment_notice_layout()
		var expiry := Timer.new()
		expiry.one_shot = true
		expiry.wait_time = 4.0
		expiry.timeout.connect(_expire_investment_notice.bind(notice), CONNECT_ONE_SHOT)
		notice.add_child(expiry)
		expiry.start()
	)
	simulation_engine.investment_report_created.connect(_queue_investment_report_batch)
	simulation_engine.investment_cancelled.connect(func(_order: Dictionary, report: Dictionary) -> void:
		_queue_investment_cancellation_report_batch(report))
	_sync_investment_reports()
	for active_id in simulation_engine.get_active_region_ids():
		_population_cache[active_id] = simulation_engine.get_reader().get_region_population(active_id)
	map_mode_controller = MapModeControllerScript.new()
	if map_mode_controller.configure(data.get_catalog(), renderer, simulation_engine.get_reader()) != OK:
		return ERR_INVALID_DATA
	simulation_engine.regions_changed.connect(_on_simulation_regions_changed)
	simulation_engine.territorial_control_changed.connect(_on_territorial_control_changed)
	simulation_engine.date_changed.connect(_mark_campaign_dirty)
	simulation_engine.ai_mandate_changed.connect(_mark_campaign_dirty)
	simulation_engine.ai_decision_recorded.connect(_on_ai_decision_recorded)
	simulation_engine.investment_started.connect(_mark_campaign_dirty)
	simulation_engine.investment_cancelled.connect(func(_order: Dictionary, _report: Dictionary) -> void:
		_mark_campaign_dirty())
	simulation_engine.date_changed.connect(func(value: String) -> void:
		if _event_journal_panel != null:
			_event_journal_panel.set_current_date(value)
		if _active_investment_panel != null:
			_active_investment_panel.queue_reader_refresh()
		if _development_program_panel != null:
			_development_program_panel.refresh_for_date()
		_on_decision_guide_campaign_changed()
	)
	simulation_engine.migration_changed.connect(func(_summary):
		region_info_controller.queue_refresh_selected_state()
		_on_decision_guide_campaign_changed())
	simulation_engine.month_closed.connect(_on_month_closed)
	simulation_engine.annual_report_closed.connect(func(_report: Dictionary) -> void:
		_sync_monthly_country_report())
	map_mode_controller.mode_changed.connect(_on_map_mode_changed)
	map_mode_selector.mode_requested.connect(_on_map_mode_requested)
	map_mode_selector.set_active_mode(map_mode_controller.get_current_mode())
	map_mode_selector.set_legend(map_mode_controller.get_legend())
	selection_controller.selection_changed.connect(_on_region_selection_changed)
	_update_terrain_relief_view(camera.get_effective_scale())
	_on_camera_view_changed(camera.get_effective_scale())
	_apply_panel_layout(false)
	simulation_runner = SimulationRunner.new()
	add_child(simulation_runner)
	if simulation_runner.configure(simulation_engine, $TopBar) != OK:
		return ERR_INVALID_DATA
	_save_service = SaveGameService.new()
	_save_compatibility = SaveGameService.build_compatibility(simulation_engine, data.get_catalog(),
		data.get_metadata(), "gus-pl-adm1-2024")
	_save_panel = SaveGamePanel.new()
	_save_panel.name = "SaveGamePanel"
	add_child(_save_panel)
	_save_panel.configure(_save_service, simulation_engine, simulation_runner.clock,
		_save_compatibility, Callable(self, "_capture_view_state"),
		Callable(self, "_restore_view_state"), Callable(self, "_capture_save_thumbnail"))
	_save_panel.menu_visibility_changed.connect(_on_save_menu_visibility_changed)
	_save_panel.game_loaded.connect(_on_game_loaded)
	_save_panel.game_saved.connect(_on_game_saved)
	simulation_runner.clock.speed_changed.connect(_mark_campaign_dirty)
	simulation_runner.set_input_blocker(Callable(self, "_blocks_simulation_input"))
	$TopBar.game_menu_requested.connect(_request_game_menu)
	status.hide()
	_data_initialized = true
	return OK


func _on_simulation_regions_changed(region_ids: Array[String]) -> void:
	if region_ids.is_empty():
		return
	region_info_controller.refresh_state(region_ids)
	var population_changed := false
	for id in region_ids:
		var population = simulation_engine.get_reader().get_region_population(id)
		if not _population_cache.has(id) or _population_cache[id] != population:
			population_changed = true
			_population_cache[id] = population
	if population_changed and map_mode_controller.get_current_mode() == MapModeControllerScript.Mode.POPULATION:
		_queue_population_mode_refresh()
	_on_decision_guide_campaign_changed()


func _on_territorial_control_changed(_change: Dictionary) -> void:
	_mark_campaign_dirty()
	if map_mode_controller != null \
			and map_mode_controller.get_current_mode() == MapModeControllerScript.Mode.TERRITORIAL_CONTROL \
			and map_mode_controller.refresh() == OK:
		map_mode_selector.set_legend(map_mode_controller.get_legend())
	if region_info_controller != null and region_info_controller.is_open():
		region_info_controller.queue_refresh_selected_state()


func _queue_finance_refresh(_source = null) -> void:
	if _finance_refresh_queued or not is_inside_tree():
		return
	_finance_refresh_queued = true
	call_deferred("_flush_finance_refresh")


func _flush_finance_refresh() -> void:
	_finance_refresh_queued = false
	if is_inside_tree() and is_instance_valid($TopBar):
		$TopBar.call("_refresh_finances")


func _queue_investment_report_batch(report: Dictionary) -> void:
	_pending_investment_reports.append(report.duplicate(true))
	if _investment_report_batch_queued or not is_inside_tree():
		return
	_investment_report_batch_queued = true
	call_deferred("_flush_investment_report_batch")


func _queue_investment_cancellation_report_batch(report: Dictionary) -> void:
	_pending_investment_cancellation_reports.append(report.duplicate(true))
	if _investment_report_batch_queued or not is_inside_tree():
		return
	_investment_report_batch_queued = true
	call_deferred("_flush_investment_report_batch")


func _request_investment_cancellation(order_id: String) -> void:
	if _investment_cancellation_confirmation != null:
		_investment_cancellation_confirmation.request_order(order_id)


func _on_investment_cancellation_rejected(reason: String) -> void:
	if status == null or not is_instance_valid(status):
		return
	var message: String = {
		"order_not_active": "To zlecenie nie jest już aktywne.",
		"not_controlled": "Państwo nie kontroluje już regionu tego zlecenia.",
		"invalid_order_state": "Stan zlecenia uległ zmianie. Sprawdź bieżący postęp.",
	}.get(reason, "Nie można anulować tego zlecenia (%s)." % reason)
	status.show_warning("Nie anulowano inwestycji", message)


func _flush_investment_report_batch() -> void:
	_investment_report_batch_queued = false
	if _pending_investment_reports.is_empty() and _pending_investment_cancellation_reports.is_empty() \
			or not is_inside_tree():
		_pending_investment_reports.clear()
		_pending_investment_cancellation_reports.clear()
		return
	var reports := _pending_investment_reports
	var cancellation_reports := _pending_investment_cancellation_reports
	_pending_investment_reports = []
	_pending_investment_cancellation_reports = []
	_report_batch_count += 1
	_event_journal_panel.add_reports(reports, cancellation_reports)
	if not reports.is_empty():
		map_change_overlay.show_reports(reports)


func _on_ai_decision_recorded(decision: Dictionary) -> void:
	_mark_campaign_dirty()
	if _event_journal_panel != null:
		_event_journal_panel.add_ai_decision(decision)


func _expire_investment_notice(notice: Control) -> void:
	if is_instance_valid(notice):
		notice.queue_free()
		_queue_investment_notice_layout()


func _queue_population_mode_refresh() -> void:
	if _population_mode_refresh_queued or not is_inside_tree():
		return
	_population_mode_refresh_queued = true
	call_deferred("_flush_population_mode_refresh")


func _flush_population_mode_refresh() -> void:
	_population_mode_refresh_queued = false
	if map_mode_controller == null or map_mode_controller.get_current_mode() != MapModeControllerScript.Mode.POPULATION:
		return
	if map_mode_controller.refresh() == OK:
		map_mode_selector.set_legend(map_mode_controller.get_legend())


func _update_terrain_relief_view(effective_scale: float) -> void:
	var pixels_per_unit := effective_scale * get_viewport().get_stretch_transform().get_scale().x
	if pixels_per_unit <= 0.0:
		return
	renderer.terrain_relief.set_view(renderer.get_global_transform(),
		_meters_per_map_unit / pixels_per_unit, camera.get_visible_map_rect())


func _on_camera_view_changed(effective_scale: float, reset_visibility: bool = false) -> void:
	if renderer != null and camera != null and camera.camera_state != null:
		var zoom := camera.camera_state.zoom
		var country_view_changed := renderer.set_lod_scale(zoom,
			camera.get_meters_per_pixel(),
			camera.get_meters_per_pixel(MapLodState.COUNTRY_EXIT_ZOOM), reset_visibility)
		renderer.set_operational_front_effective_scale(effective_scale)
		renderer.request_visible_adm1_packages(camera.get_visible_map_rect())
		if country_view_changed:
			var country_view := renderer.is_country_view()
			if map_label_layer != null:
				map_label_layer.set_country_view(country_view)
			if map_change_overlay != null:
				map_change_overlay.visible = _map_effects_enabled and not country_view
			if map_mode_controller != null and map_mode_controller.refresh() == OK:
				map_mode_selector.set_legend(map_mode_controller.get_legend())
				map_change_overlay.set_population_labels(map_mode_controller.get_change_labels())
		atlas_overlay.set_view_scale(effective_scale)
		$MapScaleOverlay.set_view_scale(effective_scale, _meters_per_map_unit, zoom)


func _on_camera_view_restored(effective_scale: float) -> void:
	_on_camera_view_changed(effective_scale, true)


func _on_adm1_country_ready(country_id: String, prepared_hit_regions: Dictionary) -> void:
	_refresh_after_adm1_country_change(country_id, prepared_hit_regions)


func _on_adm1_country_unloaded(country_id: String) -> void:
	_refresh_after_adm1_country_change(country_id)


func _refresh_after_adm1_country_change(country_id: String,
		prepared_hit_regions: Dictionary = {}) -> void:
	if selection_controller != null:
		selection_controller.refresh_country_geometry(country_id, prepared_hit_regions)
	# ADM0 anchors and source label definitions remain stable while ADM1 changes.
	# Recreating every label here forces a full collision solve on the ready frame.
	if renderer != null and renderer.terrain_relief != null and camera != null:
		renderer.terrain_relief.set_enabled(bool(_user_preferences.get("map", {}).get("terrain_relief", true)))
		renderer.terrain_relief.set_administrative(
			map_mode_controller != null
			and map_mode_controller.get_current_mode() == MapModeControllerScript.Mode.ADMINISTRATIVE)
		_update_terrain_relief_view(camera.get_effective_scale())
	if map_mode_controller != null:
		if map_mode_controller.refresh() == OK:
			map_mode_selector.set_legend(map_mode_controller.get_legend())
			map_change_overlay.set_population_labels(map_mode_controller.get_change_labels())
	if renderer != null and camera != null:
		var country_view := renderer.is_country_view()
		if map_label_layer != null:
			map_label_layer.set_country_view(country_view)
			map_label_layer.invalidate_layout()
		if map_change_overlay != null:
			map_change_overlay.visible = _map_effects_enabled and not country_view


func _on_adm1_package_failed(country_id: String, reason: String) -> void:
	if status != null:
		status.show_warning("Szczegóły ADM1 niedostępne dla " + country_id, reason)


func _country_level_labels(data: MapData, map_renderer: MapRendererScript,
		labels: Array[Dictionary]) -> Array[Dictionary]:
	var result := labels.duplicate(true)
	var existing_country_labels := {}
	var regional_candidates := {}
	for definition in result:
		if definition.get("kind", "") == "country":
			var country_id := str(definition.get("country_id", ""))
			existing_country_labels[country_id] = true
			if COUNTRY_OVERVIEW_LABEL_IDS.has(country_id):
				definition["overview_label"] = true
				definition["font_size"] = maxi(14,
					_country_label_font_size(int(definition.get("priority", 50))))
	for region_id in map_renderer.get_region_ids():
		var region = data.get_catalog().get_region(region_id)
		if region == null or existing_country_labels.has(region.country_id):
			continue
		var view = map_renderer.get_region(region_id)
		var anchor: Variant = view.get_interior_anchor() if view != null else null
		if not anchor is Vector2 or not anchor.is_finite():
			continue
		var area_m2: float = data.get_projected_area_m2(region_id)
		if region.admin_level == 0:
			var country_definition := _country_label_definition(region.country_id, anchor, area_m2)
			result.append(country_definition)
			existing_country_labels[region.country_id] = true
		elif region.admin_level == 1:
			var candidate: Dictionary = regional_candidates.get(region.country_id, {
				"anchor": anchor, "largest_region_area_m2": area_m2, "country_area_m2": 0.0,
			})
			candidate["country_area_m2"] = float(candidate.country_area_m2) + area_m2
			if area_m2 > float(candidate.largest_region_area_m2):
				candidate["anchor"] = anchor
				candidate["largest_region_area_m2"] = area_m2
			regional_candidates[region.country_id] = candidate
	var regional_country_ids: Array = regional_candidates.keys()
	regional_country_ids.sort()
	for country_id_value in regional_country_ids:
		var country_id := str(country_id_value)
		if existing_country_labels.has(country_id):
			continue
		var candidate: Dictionary = regional_candidates[country_id]
		result.append(_country_label_definition(country_id, candidate.anchor,
			float(candidate.country_area_m2)))
	return result


func _country_label_definition(country_id: String, anchor: Vector2, area_m2: float) -> Dictionary:
	var priority := _country_label_priority(area_m2)
	var overview_label := COUNTRY_OVERVIEW_LABEL_IDS.has(country_id)
	return {"id": country_id + ":country", "kind": "country",
		"country_id": country_id, "region_id": "", "map_position": [anchor.x, anchor.y],
		"priority": priority, "font_size": maxi(14, _country_label_font_size(priority)) \
			if overview_label else _country_label_font_size(priority),
		"overview_label": overview_label}


func _country_label_priority(area_m2: float) -> int:
	var area_fraction := clampf(area_m2 / COUNTRY_LABEL_MAX_AREA_M2, 0.0, 1.0)
	return 50 + roundi(50.0 * sqrt(area_fraction))


func _country_label_font_size(priority: int) -> int:
	if priority >= 82:
		return 18
	if priority >= 68:
		return 16
	return 12


func _failed(message: String) -> void:
	push_warning(message)
	status.show_error("Brak poprawnych danych mapy. Przygotuj dane poleceniami:\npython tools/gis/import_prg.py --download --adm1-only\npython tools/gis/import_europe.py --download\npython tools/gis/build_europe_game_map.py --prg-dir data/generated/prg-pl-2025 --europe-dir data/generated/europe-5.1.1")
	_layout_hud()


func _on_map_mode_requested(mode: int) -> void:
	if map_mode_controller == null:
		return
	if map_mode_controller.set_mode(mode) != OK:
		map_mode_selector.set_active_mode(map_mode_controller.get_current_mode())


func _on_map_mode_changed(_previous_mode: int, current_mode: int) -> void:
	renderer.terrain_relief.set_administrative(current_mode == MapModeControllerScript.Mode.ADMINISTRATIVE)
	renderer.request_visible_adm1_packages(camera.get_visible_map_rect())
	_schedule_layout_reveal()
	map_mode_selector.set_active_mode(current_mode)
	map_mode_selector.set_legend(map_mode_controller.get_legend())
	map_change_overlay.set_population_labels(map_mode_controller.get_change_labels())
	_refresh_labels_after_layout()


func _refresh_population_change() -> void:
	if map_mode_controller.get_current_mode() != MapModeControllerScript.Mode.POPULATION_CHANGE:
		return
	if map_mode_controller.refresh() == OK:
		map_mode_selector.set_legend(map_mode_controller.get_legend())
		map_change_overlay.set_population_labels(map_mode_controller.get_change_labels())


func _schedule_layout_reveal() -> void:
	var selected_id := ""
	var selected_point := Vector2.ZERO
	var should_reveal := false
	if selection_controller != null and region_info_controller != null and region_info_controller.is_open() \
			and selection_controller.has_selected_map_point():
		selected_id = selection_controller.get_selected_region_id()
		selected_point = selection_controller.get_selected_map_point()
		should_reveal = _is_map_point_visible(selected_point, get_camera_exclusion_rects())
	_mode_reveal_generation += 1
	if should_reveal:
		call_deferred("_reveal_selected_after_mode_layout", selected_id, selected_point,
			_mode_reveal_generation, _reveal_generation)


## Returns current overlay-control bounds in MapArea-local logical pixels.
## These include the bottom panel for labels and map-change overlays.
func get_map_exclusion_rects(include_management_panel := true) -> Array[Rect2]:
	var result: Array[Rect2] = []
	if camera == null:
		return result
	var to_map_area: Transform2D = camera.get_global_transform().affine_inverse()
	if map_mode_selector != null and map_mode_selector.is_visible_in_tree():
		var selector_rect := to_map_area * map_mode_selector.get_global_transform() * Rect2(Vector2.ZERO, map_mode_selector.size)
		if selector_rect.has_area():
			result.append(selector_rect)
	if region_info_controller != null and region_info_controller.is_open() \
			and is_instance_valid(region_info_panel) and region_info_panel.is_visible_in_tree():
		var region_info_rect := to_map_area * region_info_panel.get_global_transform() \
			* Rect2(Vector2.ZERO, region_info_panel.size)
		if region_info_rect.has_area():
			result.append(region_info_rect)
	var scale_overlay := get_node_or_null("MapScaleOverlay") as Control
	if is_instance_valid(scale_overlay) and scale_overlay.is_visible_in_tree():
		var scale_rect := to_map_area * scale_overlay.get_global_transform() * Rect2(Vector2.ZERO, scale_overlay.size)
		if scale_rect.has_area():
			result.append(scale_rect)
	if include_management_panel and is_instance_valid(region_management_panel) \
			and region_management_panel.is_visible_in_tree():
		var action_rect := to_map_area * region_management_panel.get_global_transform() * Rect2(Vector2.ZERO, region_management_panel.size)
		if action_rect.has_area():
			result.append(action_rect)
	if is_instance_valid(_investment_notice_scroll) and _investment_notice_scroll.is_visible_in_tree():
		var notice_rect := to_map_area * _investment_notice_scroll.get_global_transform() * Rect2(Vector2.ZERO, _investment_notice_scroll.size)
		if notice_rect.has_area():
			result.append(notice_rect)
	for overlay in [_event_journal_panel, _monthly_country_report_panel, _active_investment_panel,
			_region_comparison_panel, _development_program_panel, _political_assessment_panel,
			_decision_guide_panel]:
		if is_instance_valid(overlay) and overlay.is_visible_in_tree():
			var overlay_rect: Rect2 = to_map_area * overlay.get_global_transform() * Rect2(Vector2.ZERO, overlay.size)
			if overlay_rect.has_area():
				result.append(overlay_rect)
	if atlas_overlay != null and atlas_overlay.is_visible_in_tree() and camera.get_effective_scale() > 0.0:
		var overlay_to_map: Transform2D = to_map_area * atlas_overlay.get_global_transform()
		var compass_center: Vector2 = overlay_to_map * atlas_overlay.get_compass_center()
		result.append(Rect2(compass_center - Vector2(48.0, 54.0), Vector2(96.0, 108.0)))
	if status.is_warning():
		result.append(to_map_area * status.get_global_transform() * Rect2(Vector2.ZERO, status.size))
	return result


## Camera-safe exclusions leave the fixed bottom HUD over the map without panning to compensate for it.
func get_camera_exclusion_rects() -> Array[Rect2]:
	return get_map_exclusion_rects(false)


func get_camera_fit_rect() -> Rect2:
	var right_edge := camera.size.x
	var reserve_region_panel := region_info_controller != null and region_info_controller.is_open()
	var reserve_guide_panel := _decision_guide_panel != null and _decision_guide_panel.visible
	if (reserve_region_panel or reserve_guide_panel) and is_instance_valid(region_info_panel):
		var to_map_area: Transform2D = camera.get_global_transform().affine_inverse()
		var panel_rect: Rect2 = to_map_area * region_info_panel.get_global_transform() \
			* Rect2(Vector2.ZERO, region_info_panel.size)
		if panel_rect.has_area():
			right_edge = minf(right_edge, panel_rect.position.x)
	var fit_rect := Rect2(Vector2.ZERO, Vector2(right_edge, camera.size.y))
	var exclusions := get_camera_exclusion_rects()
	if not exclusions.is_empty():
		var left_edge := exclusions[0].end.x
		if right_edge - left_edge > CAMERA_LAYOUT_MARGIN * 2.0:
			fit_rect.position.x = left_edge
			fit_rect.size.x = right_edge - left_edge
	return fit_rect


func _get_change_exclusions() -> Array[Rect2]:
	return get_map_exclusion_rects()


func _get_label_exclusions() -> Array[Rect2]:
	var result := get_map_exclusion_rects()
	if map_change_overlay != null:
		result.append_array(map_change_overlay.get_label_rects())
	return result


func _is_map_point_visible(map_point: Vector2, exclusions: Array[Rect2]) -> bool:
	var screen_point := camera.map_to_screen(map_point)
	if not Rect2(Vector2.ZERO, camera.size).has_point(screen_point):
		return false
	for rect in exclusions:
		if rect.has_point(screen_point):
			return false
	return true


func _reveal_selected_after_mode_layout(selected_id: String, map_point: Vector2,
		mode_generation: int, reveal_generation: int) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if mode_generation != _mode_reveal_generation or reveal_generation != _reveal_generation:
		return
	if region_info_controller == null or not region_info_controller.is_open() \
			or selection_controller.get_selected_region_id() != selected_id \
			or not selection_controller.has_selected_map_point() \
			or not selection_controller.get_selected_map_point().is_equal_approx(map_point):
		return
	var screen_point := camera.map_to_screen(map_point)
	for rect in get_camera_exclusion_rects():
		if rect.has_point(screen_point):
			camera.keep_map_point_in_safe_view(map_point, REGION_SAFE_MARGIN, get_camera_exclusion_rects())
			return


func _panel_width() -> float:
	return minf(360.0, maxf(280.0, size.x * 0.30))


func _on_main_resized() -> void:
	_apply_ui_scale()
	if region_info_panel == null:
		return
	region_info_panel.set_panel_width(_panel_width())
	region_info_panel.pivot_offset = Vector2(region_info_panel.size.x, 0.0)
	if region_info_controller != null:
		_apply_panel_layout(region_info_controller.is_open(), false,
			_preserve_camera_for_region_comparison)
	_layout_hud()
	_layout_decision_guide_panel()
	var ui_scale := _ui_scale_factor()
	if _event_journal_panel != null:
		_event_journal_panel.layout_in_viewport(size, ui_scale)
	if _monthly_country_report_panel != null:
		_monthly_country_report_panel.layout_in_viewport(size, ui_scale)
	if _active_investment_panel != null:
		_active_investment_panel.layout_in_viewport(size, ui_scale)
	if _region_comparison_panel != null:
		_region_comparison_panel.layout_in_viewport(size, ui_scale)
	if _development_program_panel != null:
		_development_program_panel.layout_in_viewport(size, ui_scale)
	if _political_assessment_panel != null:
		_political_assessment_panel.layout_in_viewport(size, ui_scale)
	if _diplomacy_panel != null:
		_diplomacy_panel.layout_in_viewport(size, ui_scale)
	if _operational_warfare_panel != null:
		_operational_warfare_panel.layout_in_viewport(size, ui_scale)
	if _investment_dialog != null:
		_investment_dialog.layout_in_viewport(size, ui_scale)


func _ui_scale_factor() -> float:
	return clampf(_user_ui_scale, 0.8, 1.2)


func _apply_ui_scale() -> void:
	var factor := _ui_scale_factor()
	var top_bar := $TopBar as Control
	var top_bar_base_width := maxf(size.x / factor, top_bar.get_combined_minimum_size().x)
	var top_bar_scale_x := minf(factor, size.x / top_bar_base_width)
	var top_bar_inset := (size.x - top_bar_base_width) * 0.5
	top_bar.offset_left = top_bar_inset
	top_bar.offset_right = -top_bar_inset
	top_bar.pivot_offset = Vector2(top_bar_base_width * 0.5, 0.0)
	top_bar.scale = Vector2(top_bar_scale_x, factor)

	var atlas_inset_x := (size.x - size.x / factor) * 0.5
	var atlas_inset_y := (size.y - size.y / factor) * 0.5
	atlas_overlay.offset_left = atlas_inset_x
	atlas_overlay.offset_right = -atlas_inset_x
	atlas_overlay.offset_top = atlas_inset_y
	atlas_overlay.offset_bottom = -atlas_inset_y
	atlas_overlay.pivot_offset = atlas_overlay.size * 0.5
	atlas_overlay.scale = Vector2.ONE * factor

	var controls: Array[Control] = [status, region_info_panel, region_management_panel,
		map_mode_selector, $MapScaleOverlay]
	if _decision_guide_panel != null:
		controls.append(_decision_guide_panel)
	for control in [_investment_notice_scroll, _event_journal_panel,
			_monthly_country_report_panel, _active_investment_panel, _region_comparison_panel,
			_development_program_panel, _political_assessment_panel]:
		if control is Control:
			controls.append(control)
	for control in controls:
		if not is_instance_valid(control):
			continue
		if control == region_info_panel:
			control.pivot_offset = Vector2(control.size.x, 0.0)
		elif control == $MapScaleOverlay:
			control.pivot_offset = Vector2(0.0, control.size.y)
		else:
			control.pivot_offset = Vector2.ZERO
		control.scale = Vector2.ONE * factor


func _layout_hud() -> void:
	var top_bar_rect := _main_local_rect($TopBar)
	var top: float = top_bar_rect.end.y
	var bottom := 0.0
	camera.offset_top = top
	camera.offset_bottom = -bottom
	region_info_panel.offset_top = top
	_update_region_info_panel_bottom_inset()
	map_mode_selector.position.y = top + CAMERA_LAYOUT_MARGIN
	map_mode_selector.set_available_height(maxf(0.0,
		(size.y - top - bottom - CAMERA_LAYOUT_MARGIN * 2.0) / _ui_scale_factor()))
	_position_scale_overlay()
	if status.is_warning():
		status.position = Vector2((size.x - status.size.x * _ui_scale_factor()) * 0.5, top + 8.0)
	else:
		status.size = Vector2(320.0, 0.0)
		status.position = Vector2((size.x - status.size.x * _ui_scale_factor()) * 0.5,
			(size.y - status.size.y * _ui_scale_factor()) * 0.5)
	_on_map_area_resized()
	_queue_management_panel_layout()
	_queue_investment_notice_layout()


func _queue_management_panel_layout() -> void:
	if region_management_panel == null or not region_management_panel.visible or _management_panel_layout_queued:
		return
	_management_panel_layout_queued = true
	call_deferred("_flush_management_panel_layout")


func _flush_management_panel_layout() -> void:
	_management_panel_layout_queued = false
	_layout_management_panel()


func _layout_management_panel() -> void:
	if region_management_panel == null or not region_management_panel.visible \
			or map_mode_selector == null or not is_inside_tree():
		return
	var margin := 16.0
	var factor := _ui_scale_factor()
	var width := maxf(0.0, floorf(size.x / factor))
	var top_edge: float = _main_local_rect($TopBar).end.y + margin
	var bottom_edge := size.y
	var max_height := maxf(0.0, bottom_edge - top_edge)
	var target_height := 92.0 if region_management_panel.is_collapsed() else 224.0
	var minimum_height := 80.0 if region_management_panel.is_collapsed() else 204.0
	var height := minf(target_height, max_height / factor)
	var minimum_size := Vector2(minf(360.0, width), minf(minimum_height, height))
	if region_management_panel.custom_minimum_size != minimum_size:
		region_management_panel.custom_minimum_size = minimum_size
	region_management_panel.size = Vector2(width, height)
	var actual_size := _main_local_rect(region_management_panel).size
	if actual_size.y > max_height:
		height = max_height / factor
		minimum_size.y = minf(minimum_height, height)
		region_management_panel.custom_minimum_size = minimum_size
		region_management_panel.size = Vector2(width, height)
		actual_size = _main_local_rect(region_management_panel).size
	var y := floorf(bottom_edge - actual_size.y)
	region_management_panel.position = Vector2(0.0, y)
	_update_region_info_panel_bottom_inset()
	_position_scale_overlay()
	_queue_investment_notice_layout()
	_refresh_labels_after_layout()


func _on_management_panel_visibility_changed() -> void:
	_update_region_info_panel_bottom_inset()
	_position_scale_overlay()
	_queue_management_panel_layout()
	_queue_investment_notice_layout()
	_refresh_labels_after_layout()


func _on_management_panel_collapse_changed() -> void:
	_update_region_info_panel_bottom_inset()
	_queue_management_panel_layout()


func _update_region_info_panel_bottom_inset() -> void:
	if region_info_panel == null:
		return
	var top: float = _main_local_rect($TopBar).end.y
	var bottom := 0.0
	if region_management_panel != null and region_management_panel.visible:
		var panel_height := 92.0 if region_management_panel.is_collapsed() else 224.0
		bottom = ceilf(panel_height * _ui_scale_factor())
	var available_height := maxf(0.0, size.y - top - bottom) / _ui_scale_factor()
	region_info_panel.offset_bottom = top + available_height - size.y
	_layout_decision_guide_panel()


func _position_scale_overlay() -> void:
	if not is_instance_valid(map_mode_selector) or not has_node("MapScaleOverlay"):
		return
	var scale_overlay := $MapScaleOverlay as Control
	scale_overlay.size = scale_overlay.get_combined_minimum_size()
	scale_overlay.pivot_offset = Vector2(0.0, scale_overlay.size.y)
	var scale_bottom := size.y - CAMERA_LAYOUT_MARGIN
	if region_management_panel != null and region_management_panel.visible:
		scale_bottom = _main_local_rect(region_management_panel).position.y - CAMERA_LAYOUT_MARGIN
	scale_overlay.position = Vector2(_main_local_rect(map_mode_selector).end.x + CAMERA_LAYOUT_MARGIN,
		scale_bottom - scale_overlay.size.y)


func _on_panel_open_changed(is_open: bool) -> void:
	_apply_panel_layout(is_open, false,
		_suppress_selection_reveal or _preserve_camera_for_region_comparison)
	_update_region_info_panel_bottom_inset()
	if not is_open:
		_preserve_camera_for_region_comparison = false
	_queue_management_panel_layout()
	_refresh_labels_after_layout()


func _on_finance_panel_visibility_changed() -> void:
	if $TopBar._finance_panel.visible and region_info_controller != null:
		region_info_controller.close_management_panel()


func _apply_panel_layout(is_open: bool, reveal_on_open: bool = false,
		preserve_camera_view: bool = false) -> void:
	_reveal_generation += 1
	var width := _panel_width()
	region_info_panel.set_panel_width(width)
	var guide_open := _decision_guide_panel != null and _decision_guide_panel.visible
	atlas_overlay.set_reserved_right_width(width if is_open or guide_open else 0.0)
	camera.set_fit_rect(get_camera_fit_rect(), preserve_camera_view)
	_queue_investment_notice_layout()
	if is_open and reveal_on_open:
		_schedule_selected_region_reveal()
	_refresh_labels_after_layout()


func _on_map_area_resized() -> void:
	if camera != null and camera.camera_state != null:
		camera.set_fit_rect(get_camera_fit_rect(), _preserve_camera_for_region_comparison)
	_refresh_labels_after_layout()
	_queue_investment_notice_layout()
	_queue_management_panel_layout()


func _queue_investment_notice_layout() -> void:
	if _investment_notice_scroll != null:
		_investment_notice_scroll.visible = _investment_notice.get_child_count() > 0
		if not _notice_layout_queued:
			_notice_layout_queued = true
			call_deferred("_layout_investment_notices")


func _layout_investment_notices() -> void:
	_notice_layout_queued = false
	if _investment_notice_scroll == null or not is_inside_tree():
		return
	_notice_layout_count += 1
	_investment_notice_scroll.visible = _investment_notice.get_child_count() > 0
	if not _investment_notice_scroll.visible:
		_refresh_labels_after_layout()
		return
	var margin := 12.0
	var factor := _ui_scale_factor()
	var left := _main_local_rect(map_mode_selector).end.x + margin
	var right := size.x - margin
	if _decision_guide_panel != null and _decision_guide_panel.visible:
		right = minf(right, _main_local_rect(_decision_guide_panel).position.x - margin)
	elif region_info_controller != null and region_info_controller.is_open():
		right = minf(right, _main_local_rect(region_info_panel).position.x - margin)
	var top: float = _main_local_rect($TopBar).end.y + margin
	var safe_bottom: float = _main_local_rect($MapScaleOverlay).position.y - margin
	var available_width := maxf(0.0, right - left)
	var safe_rect := Rect2(left, top, available_width, maxf(0.0, safe_bottom - top))
	var obstacles: Array[Rect2] = []
	for control in [status, region_management_panel, _event_journal_panel, _monthly_country_report_panel,
			_active_investment_panel, _region_comparison_panel, _development_program_panel,
			_political_assessment_panel, _decision_guide_panel]:
		if is_instance_valid(control) and control.is_visible_in_tree() and control.size.x > 0.0 and control.size.y > 0.0:
			obstacles.append(_main_local_rect(control))
	var notice_rect := _largest_free_notice_rect(safe_rect, obstacles)
	if notice_rect.size.x < 120.0 or notice_rect.size.y < 32.0:
		_investment_notice_scroll.hide()
		_investment_notice_scroll.size = Vector2.ZERO
		_refresh_labels_after_layout()
		return
	_investment_notice_scroll.show()
	_investment_notice_scroll.position = notice_rect.position
	var desired_height := maxf(32.0, _investment_notice.get_combined_minimum_size().y * factor)
	_investment_notice_scroll.size = Vector2(notice_rect.size.x / factor,
		minf(notice_rect.size.y, desired_height) / factor)
	_refresh_labels_after_layout()


func _largest_free_notice_rect(bounds: Rect2, obstacles: Array[Rect2]) -> Rect2:
	var candidates: Array[Rect2] = []
	if bounds.has_area():
		candidates.append(bounds)
	for obstacle in obstacles:
		var next_candidates: Array[Rect2] = []
		for area in candidates:
			if not area.intersects(obstacle):
				next_candidates.append(area)
				continue
			var overlap := area.intersection(obstacle)
			if overlap.position.y > area.position.y:
				next_candidates.append(Rect2(area.position,
					Vector2(area.size.x, overlap.position.y - area.position.y)))
			if overlap.end.y < area.end.y:
				next_candidates.append(Rect2(Vector2(area.position.x, overlap.end.y),
					Vector2(area.size.x, area.end.y - overlap.end.y)))
			if overlap.position.x > area.position.x:
				next_candidates.append(Rect2(area.position,
					Vector2(overlap.position.x - area.position.x, area.size.y)))
			if overlap.end.x < area.end.x:
				next_candidates.append(Rect2(Vector2(overlap.end.x, area.position.y),
					Vector2(area.end.x - overlap.end.x, area.size.y)))
		candidates = next_candidates
	var best := Rect2()
	var best_area := 0.0
	for area in candidates:
		if area.size.x < 120.0 or area.size.y < 32.0:
			continue
		var area_size := area.size.x * area.size.y
		if area_size > best_area:
			best = area
			best_area = area_size
	return best


func _main_local_rect(control: Control) -> Rect2:
	return get_global_transform().affine_inverse() * control.get_global_transform() * Rect2(Vector2.ZERO, control.size)


func _on_region_selection_changed(_previous_region_id: String, current_region_id: String) -> void:
	_reveal_generation += 1
	_refresh_labels_after_layout()
	_on_decision_guide_campaign_changed()
	if _suppress_selection_reveal:
		return
	if not current_region_id.is_empty():
		sound_requested.emit(&"select")
	_preserve_camera_for_region_comparison = false
	if current_region_id.is_empty() or region_info_controller == null or not region_info_controller.is_open():
		return
	_schedule_selected_region_reveal()


func show_decision_guide_introduction() -> void:
	if _decision_guide_panel == null:
		return
	_decision_guide_panel.show_introduction(_build_decision_guide_context())


func _toggle_decision_guide() -> void:
	if _decision_guide_panel == null:
		return
	if _decision_guide_panel.visible:
		_decision_guide_panel.close_panel()
	else:
		_decision_guide_panel.open_help(_build_decision_guide_context())


func _refresh_decision_guide_context() -> void:
	if _decision_guide_panel == null or not _decision_guide_panel.visible:
		return
	_decision_guide_panel.set_context(_build_decision_guide_context())


func _on_decision_guide_quote_changed(snapshot: Dictionary) -> void:
	if snapshot.is_empty():
		return
	_decision_guide_quote_snapshot = snapshot.duplicate(true)
	_refresh_decision_guide_context()


func _on_decision_guide_campaign_changed() -> void:
	_decision_guide_quote_snapshot.clear()
	_refresh_decision_guide_context()


func _on_investment_dialog_visibility_changed() -> void:
	if _investment_dialog == null or _investment_dialog.visible or not _decision_guide_return_pending:
		return
	_decision_guide_return_pending = false
	if _decision_guide_panel != null:
		_decision_guide_panel.open_help(_build_decision_guide_context())


func _build_decision_guide_context() -> Dictionary:
	if simulation_engine == null or _map_data == null:
		return {}
	var reader = simulation_engine.get_reader()
	var country_id := simulation_engine.get_country_id()
	var catalog = _map_data.get_catalog()
	var country = catalog.get_country(country_id)
	var budget: Variant = reader.get_investment_budget(country_id)
	var context := {
		"country_name": country.name if country != null else country_id,
		"current_date": simulation_engine.get_current_date(),
		"investment_budget_pln": budget,
		"region_id": "",
		"region_name": "",
		"region_summary": "",
		"region_manageable": false,
		"region_missing_data": false,
		"regional_signals": [],
		"active_orders": [],
		"political_groups": [],
		"monthly_report_available": false,
		"month_end_date": "",
		"latest_completion_text": "",
		"quote_snapshot": {},
	}
	var political_state: Dictionary = simulation_engine.get_internal_politics_state()
	var political_groups: Array[Dictionary] = []
	for group_value: Variant in political_state.get("groups", []):
		if not group_value is Dictionary:
			continue
		var group: Dictionary = group_value.duplicate(true)
		group["region_name"] = simulation_engine.get_region_name(str(group.get("region_id", "")))
		political_groups.append(group)
	context["political_groups"] = political_groups
	var selected_region_id := selection_controller.get_selected_region_id() \
		if selection_controller != null else ""
	if not selected_region_id.is_empty():
		var model: RegionInfoViewModelScript = RegionInfoViewModelScript.new(
			catalog, selected_region_id, reader)
		context.region_id = selected_region_id
		context.region_name = model.region_name if model.is_available else ""
		if model.is_available:
			var details: Array[String] = []
			if model.has_population:
				var population_suffix := " · %s" % model.population_status \
					if not model.population_status.is_empty() else ""
				details.append("Ludność: %s osób%s" % [model.population_text, population_suffix])
			else:
				details.append("Ludność: Brak danych")
			if model.has_infrastructure:
				details.append("Infrastruktura: %d/100" % int(model.infrastructure_index))
			else:
				details.append("Infrastruktura: Brak danych")
			var economy_available := model.economy_status == "Wartości modelowe"
			details.append("Dane gospodarcze: wartości modelowe" if economy_available \
				else "Dane gospodarcze: Brak danych")
			context.region_summary = "\n".join(details)
			context.region_manageable = model.can_manage_investment
			context.region_missing_data = not model.has_population or not model.has_infrastructure \
				or not economy_available
		else:
			context.region_missing_data = true
	var relevant_signals: Array[String] = []
	for signal_record: Dictionary in reader.get_regional_problem_signals():
		var signal_region_id := str(signal_record.get("region_id", ""))
		var signal_country_id := str(signal_record.get("country_id", ""))
		var signal_scope := str(signal_record.get("scope", "region"))
		var relevant := signal_scope == "country" and signal_country_id == country_id
		if signal_scope == "region":
			relevant = signal_region_id == selected_region_id and not selected_region_id.is_empty()
		if not relevant:
			continue
		var signal_title := str(signal_record.get("title", signal_record.get("short_title", "Sygnał")))
		var signal_context := str(signal_record.get("context", "")).strip_edges()
		relevant_signals.append(signal_title if signal_context.is_empty() \
			else "%s · %s" % [signal_title, signal_context])
	context.regional_signals = relevant_signals
	for order_value: Variant in reader.get_active_investments(country_id):
		if not order_value is Dictionary:
			continue
		var order: Dictionary = order_value.duplicate(true)
		order["region_name"] = simulation_engine.get_region_name(str(order.get("region_id", "")))
		context.active_orders.append(order)
	var monthly_summary: Dictionary = reader.get_last_month_summary()
	context.monthly_report_available = MonthlyCountryReport.has_monthly_report(monthly_summary)
	var month_end_date := str(monthly_summary.get("period_end_date", monthly_summary.get("end_date", "")))
	if not month_end_date.is_empty():
		context.month_end_date = RegionInfoViewModelScript.format_date(month_end_date)
	if not selected_region_id.is_empty():
		var completion: Dictionary = reader.get_latest_investment_completion_report(selected_region_id)
		if not completion.is_empty():
			var type_name: String = {
				"TRANSPORT": "Transport",
				"ECONOMIC_SITE": "Tereny inwestycyjne",
				"HOUSING": "Mieszkalnictwo",
			}.get(str(completion.get("investment_type_id", "")), "Inwestycja")
			context.latest_completion_text = "%s · %s · koszt %s zł" % [
				RegionInfoViewModelScript.format_date(str(completion.get("completion_date", ""))),
				type_name,
				RegionInfoViewModelScript.format_population(int(completion.get("cost_pln", 0))) ]
	if not _decision_guide_quote_snapshot.is_empty() \
			and str(_decision_guide_quote_snapshot.get("region_id", "")) == selected_region_id:
		context.quote_snapshot = _decision_guide_quote_snapshot.duplicate(true)
	if _investment_dialog != null and _investment_dialog.visible:
		var investment_panel = _investment_dialog.get_investment_panel()
		if investment_panel != null and investment_panel.is_form_open():
			var live_quote: Dictionary = investment_panel.get_current_quote_snapshot()
			if not live_quote.is_empty() \
					and str(live_quote.get("region_id", "")) == selected_region_id:
				context.quote_snapshot = live_quote
	return context


func _on_decision_guide_visibility_changed() -> void:
	if camera == null or atlas_overlay == null:
		return
	var side_panel_open := _decision_guide_panel != null and _decision_guide_panel.visible
	if region_info_controller != null and region_info_controller.is_open():
		side_panel_open = true
	atlas_overlay.set_reserved_right_width(_panel_width() if side_panel_open else 0.0)
	camera.set_fit_rect(get_camera_fit_rect(), true)
	_refresh_labels_after_layout()
	_queue_investment_notice_layout()


func _layout_decision_guide_panel() -> void:
	if _decision_guide_panel == null or region_info_panel == null:
		return
	_decision_guide_panel.anchor_left = region_info_panel.anchor_left
	_decision_guide_panel.anchor_right = region_info_panel.anchor_right
	_decision_guide_panel.anchor_top = region_info_panel.anchor_top
	_decision_guide_panel.anchor_bottom = region_info_panel.anchor_bottom
	_decision_guide_panel.offset_left = region_info_panel.offset_left
	_decision_guide_panel.offset_right = region_info_panel.offset_right
	_decision_guide_panel.offset_top = region_info_panel.offset_top
	_decision_guide_panel.offset_bottom = region_info_panel.offset_bottom
	_decision_guide_panel.custom_minimum_size.x = region_info_panel.custom_minimum_size.x
	_decision_guide_panel.scale = region_info_panel.scale
	_decision_guide_panel.pivot_offset = region_info_panel.pivot_offset


func _toggle_active_investment_panel() -> void:
	if _active_investment_panel == null:
		return
	if _active_investment_panel.visible:
		_active_investment_panel.close_panel()
		return
	_open_active_investment_panel()


func _open_active_investment_panel() -> void:
	if _active_investment_panel == null:
		return
	if _region_comparison_panel != null:
		_region_comparison_panel.close_panel()
	if _development_program_panel != null:
		_development_program_panel.close_panel()
	if _political_assessment_panel != null:
		_political_assessment_panel.close_panel()
	if _diplomacy_panel != null:
		_diplomacy_panel.close_panel()
	if _operational_warfare_panel != null:
		_operational_warfare_panel.close_panel()
	if _event_journal_panel != null:
		_event_journal_panel.close_panel()
	if _monthly_country_report_panel != null:
		_monthly_country_report_panel.close_panel()
	_active_investment_panel.open_panel()


func _open_active_investment_region(order_id: String, region_id: String) -> void:
	if simulation_engine == null or _active_investment_panel == null:
		return
	if _region_comparison_panel != null:
		_region_comparison_panel.close_panel()
	var order: Dictionary = simulation_engine.get_reader().get_active_investment(region_id)
	if order.is_empty() or str(order.get("order_id", "")) != order_id:
		return
	var region = simulation_engine._catalog.get_region(region_id)
	if region == null:
		return
	_active_investment_panel.close_panel()
	if _event_journal_panel != null:
		_event_journal_panel.close_panel()
	if _monthly_country_report_panel != null:
		_monthly_country_report_panel.close_panel()
	region_management_panel.set_region(region_id, region.name, true)
	region_management_panel.open_for_region(region_id, region.name)


func _open_investment_dialog(region_id: String, preferred_type_id: String = "",
		preferred_scale_id: String = "") -> bool:
	if _investment_dialog == null or simulation_engine == null or region_management_panel == null:
		return false
	var region = simulation_engine._catalog.get_region(region_id)
	if region == null:
		return false
	var view_model: RegionInfoViewModelScript = RegionInfoViewModelScript.new(
		simulation_engine._catalog, region_id, simulation_engine.get_reader())
	if not view_model.is_available or not view_model.can_manage_investment:
		return false
	for panel in [_event_journal_panel, _monthly_country_report_panel,
			_active_investment_panel, _region_comparison_panel, _development_program_panel,
			_political_assessment_panel, _diplomacy_panel, _operational_warfare_panel]:
		if panel != null:
			panel.close_panel()
	$TopBar.close_finances()
	region_management_panel.set_region(region_id, region.name, true)
	region_management_panel.show()
	return _investment_dialog.open_for_region(region_id, region.name,
		preferred_type_id, preferred_scale_id)


func _open_region_comparison_panel() -> void:
	if _region_comparison_panel == null:
		return
	if _region_comparison_panel.visible:
		_region_comparison_panel.queue_reader_refresh()
		return
	if _event_journal_panel != null:
		_event_journal_panel.close_panel()
	if _monthly_country_report_panel != null:
		_monthly_country_report_panel.close_panel()
	if _active_investment_panel != null:
		_active_investment_panel.close_panel()
	if _development_program_panel != null:
		_development_program_panel.close_panel()
	if _political_assessment_panel != null:
		_political_assessment_panel.close_panel()
	if _diplomacy_panel != null:
		_diplomacy_panel.close_panel()
	if _operational_warfare_panel != null:
		_operational_warfare_panel.close_panel()
	if region_info_controller != null:
		region_info_controller.close_management_panel()
	$TopBar.close_finances()
	var viewport_size := get_viewport().get_visible_rect().size
	var ui_scale := _ui_scale_factor()
	_region_comparison_panel.open_panel()
	await get_tree().process_frame
	if _region_comparison_panel.visible:
		_region_comparison_panel.layout_in_viewport(viewport_size, ui_scale)


func _toggle_development_program_panel() -> void:
	if _development_program_panel == null:
		return
	if _development_program_panel.visible:
		_development_program_panel.close_panel()
		return
	for panel in [_event_journal_panel, _monthly_country_report_panel,
			_active_investment_panel, _region_comparison_panel, _political_assessment_panel,
			_diplomacy_panel, _operational_warfare_panel]:
		if panel != null:
			panel.close_panel()
	region_info_controller.close_management_panel()
	$TopBar.close_finances()
	_development_program_panel.open_panel()


func _toggle_political_assessment_panel() -> void:
	if _political_assessment_panel == null:
		return
	if _political_assessment_panel.visible:
		_political_assessment_panel.close_panel()
		return
	for panel in [_event_journal_panel, _monthly_country_report_panel,
			_active_investment_panel, _region_comparison_panel, _development_program_panel,
			_political_assessment_panel, _diplomacy_panel, _operational_warfare_panel]:
		if panel != null:
			panel.close_panel()
	if region_info_controller != null:
		region_info_controller.close_management_panel()
	$TopBar.close_finances()
	_political_assessment_panel.open_panel()


func _toggle_diplomacy_panel() -> void:
	if _diplomacy_panel == null:
		return
	if _diplomacy_panel.visible:
		_diplomacy_panel.close_panel()
		return
	for panel in [_event_journal_panel, _monthly_country_report_panel,
			_active_investment_panel, _region_comparison_panel,
			_development_program_panel, _political_assessment_panel, _operational_warfare_panel]:
		if panel != null:
			panel.close_panel()
	if region_info_controller != null:
		region_info_controller.close_management_panel()
	$TopBar.close_finances()
	_diplomacy_panel.open_panel()


func _toggle_operational_warfare_panel() -> void:
	if _operational_warfare_panel == null:
		return
	if _operational_warfare_panel.visible:
		_operational_warfare_panel.close_panel()
		return
	for panel in [_event_journal_panel, _monthly_country_report_panel,
			_active_investment_panel, _region_comparison_panel, _development_program_panel,
			_political_assessment_panel, _diplomacy_panel]:
		if panel != null:
			panel.close_panel()
	if region_info_controller != null:
		region_info_controller.close_management_panel()
	$TopBar.close_finances()
	_operational_warfare_panel.open_panel()


func _show_operational_front_region(region_id: String) -> void:
	if selection_controller != null and selection_controller.restore_selection(region_id):
		var bounds := selection_controller.get_selected_region_bounds()
		if bounds.has_area():
			camera.keep_map_rect_visible(bounds, REGION_SAFE_MARGIN)


func _update_operational_fronts() -> void:
	if renderer == null or simulation_engine == null:
		return
	var loaded_front_geometry := renderer.set_operational_fronts(
		simulation_engine.get_operational_front_orders(),
		camera.get_effective_scale() if camera != null else 1.0)
	if loaded_front_geometry and selection_controller != null:
		selection_controller.refresh_geometry()


func _on_operational_warfare_changed(_state: Dictionary) -> void:
	_update_operational_fronts()
	if _operational_warfare_panel != null:
		_operational_warfare_panel.refresh()
	_mark_campaign_dirty()


func _on_development_program_changed(program: Dictionary) -> void:
	$TopBar.set_development_program(program)
	_on_decision_guide_campaign_changed()
	_mark_campaign_dirty()


func _on_political_assessment_changed(assessment: Dictionary) -> void:
	$TopBar.set_political_assessment(assessment)
	_on_decision_guide_campaign_changed()


func _on_diplomacy_changed(_state: Dictionary) -> void:
	if renderer != null and simulation_engine != null:
		renderer.set_alliance_country_ids(simulation_engine.get_active_alliance_country_ids())
	_queue_finance_refresh()
	_mark_campaign_dirty()


func _show_region_from_comparison(region_id: String) -> void:
	if selection_controller == null or region_info_controller == null \
			or _region_comparison_panel == null \
			or not selection_controller.is_selectable_region_id(region_id) \
			or renderer.get_region(region_id) == null:
		return
	_region_comparison_panel.close_panel()
	if _event_journal_panel != null:
		_event_journal_panel.close_panel()
	if _monthly_country_report_panel != null:
		_monthly_country_report_panel.close_panel()
	if _active_investment_panel != null:
		_active_investment_panel.close_panel()
	region_info_controller.close_management_panel()
	_preserve_camera_for_region_comparison = true
	_suppress_selection_reveal = true
	selection_controller.get_selection_state().select(region_id)
	region_info_controller.open_selected_region(region_id)
	_suppress_selection_reveal = false


func _toggle_event_journal() -> void:
	if _event_journal_panel == null:
		return
	if _event_journal_panel.visible:
		_event_journal_panel.close_panel()
		return
	_open_event_journal()


func _open_event_journal() -> void:
	if _event_journal_panel == null:
		return
	if _region_comparison_panel != null:
		_region_comparison_panel.close_panel()
	if _active_investment_panel != null:
		_active_investment_panel.close_panel()
	if _development_program_panel != null:
		_development_program_panel.close_panel()
	if _political_assessment_panel != null:
		_political_assessment_panel.close_panel()
	if _diplomacy_panel != null:
		_diplomacy_panel.close_panel()
	if _operational_warfare_panel != null:
		_operational_warfare_panel.close_panel()
	if _monthly_country_report_panel != null and _monthly_country_report_panel.visible:
		_monthly_country_report_panel.close_panel()
	if region_info_controller != null:
		region_info_controller.close_management_panel()
	_event_journal_panel.open_panel()
	sound_requested.emit(&"report")


func _open_monthly_country_report() -> void:
	if _monthly_country_report_panel == null or simulation_engine == null:
		return
	if _region_comparison_panel != null:
		_region_comparison_panel.close_panel()
	if _active_investment_panel != null:
		_active_investment_panel.close_panel()
	if _development_program_panel != null:
		_development_program_panel.close_panel()
	if _political_assessment_panel != null:
		_political_assessment_panel.close_panel()
	if _diplomacy_panel != null:
		_diplomacy_panel.close_panel()
	if _operational_warfare_panel != null:
		_operational_warfare_panel.close_panel()
	var report: Dictionary = simulation_engine.get_reader().get_last_month_summary()
	var annual_report: Dictionary = simulation_engine.get_reader().get_last_annual_report()
	if not MonthlyCountryReport.has_monthly_report(report) \
			and not AnnualCountryReport.has_annual_report(annual_report):
		return
	region_info_controller.close_management_panel()
	_event_journal_panel.close_panel()
	_monthly_country_report_panel.configure(report, simulation_engine._catalog, annual_report)
	_monthly_country_report_panel.open_panel()
	sound_requested.emit(&"report")


func _open_guide_region_comparison() -> void:
	_open_region_comparison_panel()


func _open_guide_investment_quote(region_id: String, type_id: String, scale_id: String) -> void:
	_decision_guide_return_pending = true
	if not _open_investment_dialog(region_id, type_id, scale_id):
		_decision_guide_return_pending = false
		if _decision_guide_panel != null:
			_decision_guide_panel.open_help(_build_decision_guide_context())


func _open_guide_active_investments() -> void:
	_open_active_investment_panel()


func _open_guide_event_journal() -> void:
	_open_event_journal()


func _open_guide_monthly_report() -> void:
	_open_monthly_country_report()


func _sync_monthly_country_report() -> void:
	if _event_journal_panel == null or _monthly_country_report_panel == null \
			or simulation_engine == null:
		return
	var report: Dictionary = simulation_engine.get_reader().get_last_month_summary()
	var annual_report: Dictionary = simulation_engine.get_reader().get_last_annual_report()
	var monthly_available := MonthlyCountryReport.has_monthly_report(report)
	var annual_available := AnnualCountryReport.has_annual_report(annual_report)
	_event_journal_panel.set_country_reports_available(monthly_available, annual_available)
	if monthly_available or annual_available:
		_monthly_country_report_panel.configure(report, simulation_engine._catalog, annual_report)
	else:
		_monthly_country_report_panel.close_panel()
		_monthly_country_report_panel.configure({}, simulation_engine._catalog, {})


func _on_month_closed(_summary: Dictionary) -> void:
	_refresh_population_change()
	_sync_monthly_country_report()
	_on_decision_guide_campaign_changed()
	if _event_journal_panel != null:
		_event_journal_panel.set_regional_signals(simulation_engine.get_regional_problem_signals())
	if _region_comparison_panel != null:
		_region_comparison_panel.queue_reader_refresh()
	if _save_service == null or simulation_runner == null or simulation_runner.clock == null:
		return
	if _month_autosave_pending:
		return
	_month_autosave_pending = true
	call_deferred("_save_closed_month_autosave")


func _save_closed_month_autosave() -> void:
	_month_autosave_pending = false
	if _save_service == null or simulation_runner == null or simulation_runner.clock == null:
		return
	var autosave_name := "Autosave — %s" % simulation_engine.get_current_date()
	var autosave := _save_service.save_autosave(simulation_engine,
		simulation_runner.clock, autosave_name, _save_compatibility,
		_capture_view_state(), true, _capture_save_thumbnail())
	if autosave.get("success", false):
		_set_campaign_dirty(false)
		var rotation_warning := str(autosave.get("rotation_warning", ""))
		if not rotation_warning.is_empty():
			push_warning("Monthly autosave rotation failed (stage=rotation, code=%s)." % rotation_warning)
			if status != null:
				status.show_warning("Autosave zapisany, ale rotacja nie powiodła się (%s)." % rotation_warning,
					"Najnowszy zapis jest dostępny; starsze autosave’y zachowano.")
	else:
		var error_code := str(autosave.get("error", "UNKNOWN"))
		var error_stage := str(autosave.get("stage", "unknown"))
		push_warning("Monthly autosave failed (stage=%s, code=%s)." % [error_stage, error_code])
		if status != null:
			status.show_warning("Nie udało się utworzyć autosave’u (%s)." % error_code,
				"Etap: %s. Wcześniejsze zapisy zachowano. Próba ponowi się po kolejnym zamknięciu miesiąca." % error_stage)


func _show_monthly_report_region(region_id: String) -> void:
	if selection_controller == null or _monthly_country_report_panel == null \
			or not simulation_engine.get_active_region_ids().has(region_id) \
			or renderer.get_region(region_id) == null:
		return
	_monthly_country_report_panel.close_panel()
	if _region_comparison_panel != null:
		_region_comparison_panel.close_panel()
	if _active_investment_panel != null:
		_active_investment_panel.close_panel()
	selection_controller.get_selection_state().select(region_id)
	_reveal_generation += 1
	call_deferred("_center_report_region", region_id, _reveal_generation)


func _sync_investment_reports() -> void:
	# Discard reports queued by the previous simulation state before showing loaded history.
	# Keep the queued flag while its deferred flush is still outstanding; that callback
	# will reset it and can consume only reports emitted after this synchronization.
	_pending_investment_reports.clear()
	_pending_investment_cancellation_reports.clear()
	if _event_journal_panel == null:
		return
	var reports: Array[Dictionary] = simulation_engine.get_investment_completion_reports()
	var cancellation_reports: Array[Dictionary] = simulation_engine.get_investment_cancellation_reports()
	_event_journal_panel.configure(simulation_engine._catalog, reports,
		simulation_engine.get_country_id(), simulation_engine.get_active_region_ids(),
		simulation_engine.get_current_date(), cancellation_reports,
		simulation_engine.get_regional_problem_signals(),
		simulation_engine.get_strategic_ai_decision_history())
	for child in _investment_notice.get_children():
		child.queue_free()


func _open_investment_report(report_id: String) -> void:
	if _event_journal_panel == null:
		return
	if _event_journal_panel.select_report(report_id):
		if _region_comparison_panel != null:
			_region_comparison_panel.close_panel()
		if _active_investment_panel != null:
			_active_investment_panel.close_panel()
		region_info_controller.close_management_panel()
		_event_journal_panel.open_panel()
		sound_requested.emit(&"report")


func _show_investment_report_region(report: Dictionary) -> void:
	if selection_controller == null or _event_journal_panel == null:
		return
	var region_id := str(report.get("region_id", ""))
	if not simulation_engine.get_active_region_ids().has(region_id) \
			or renderer.get_region(region_id) == null:
		return
	_event_journal_panel.close_panel()
	if _region_comparison_panel != null:
		_region_comparison_panel.close_panel()
	if _active_investment_panel != null:
		_active_investment_panel.close_panel()
	selection_controller.get_selection_state().select(region_id)
	if report.get("event_type", "INVESTMENT_COMPLETED") == "INVESTMENT_COMPLETED":
		map_change_overlay.show_report(report, true)
	_reveal_generation += 1
	call_deferred("_center_report_region", region_id, _reveal_generation)


func _center_report_region(region_id: String, generation: int) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if generation != _reveal_generation or selection_controller.get_selected_region_id() != region_id \
			or not region_info_controller.is_open():
		return
	var bounds := selection_controller.get_selected_region_bounds()
	if not bounds.has_area():
		return
	var state := camera.camera_state
	var target := state.fit_rect.get_center()
	var anchor := map_change_overlay.get_region_anchor(region_id)
	var center := bounds.get_center()
	var anchor_offset := (anchor - center).abs() * state.base_scale
	var safe_half_size := (state.fit_rect.size * 0.5 - Vector2.ONE * REGION_SAFE_MARGIN).max(Vector2.ONE)
	var zoom := minf(state.zoom, 1.0 / maxf(anchor_offset.x / safe_half_size.x,
		maxf(anchor_offset.y / safe_half_size.y, 1.0 / state.max_zoom)))
	# Keep the established centered view. Reduce zoom only if this would
	# otherwise place the interior label point outside the usable map.
	if zoom < state.zoom:
		zoom = maxf(zoom, state.min_zoom)
		camera.restore_view(target - center * state.base_scale * zoom, zoom)
	else:
		camera.pan_by(target - camera.map_to_screen(center))
	if not _is_map_point_visible(anchor, get_camera_exclusion_rects()):
		camera.keep_map_point_in_safe_view(anchor, REGION_SAFE_MARGIN, get_camera_exclusion_rects())


func _on_camera_user_interaction() -> void:
	_reveal_generation += 1
	_mode_reveal_generation += 1


func _schedule_selected_region_reveal() -> void:
	if selection_controller == null or not region_info_controller.is_open():
		return
	_reveal_generation += 1
	var selected_id := selection_controller.get_selected_region_id()
	if selected_id.is_empty():
		return
	var use_click_point := selection_controller.has_selected_map_point()
	var map_point := selection_controller.get_selected_map_point()
	var bounds := selection_controller.get_selected_region_bounds()
	call_deferred("_reveal_selected_region_after_layout", selected_id, _reveal_generation,
		use_click_point, map_point, bounds)


func _reveal_selected_region_after_layout(selected_id: String, generation: int,
		use_click_point: bool, map_point: Vector2, bounds: Rect2) -> void:
	if generation != _reveal_generation or region_info_controller == null or not region_info_controller.is_open():
		return
	if selection_controller.get_selected_region_id() != selected_id:
		return
	atlas_overlay.set_reserved_right_width(_panel_width())
	if camera.size.x <= 0.0 or camera.size.y <= 0.0:
		return
	if use_click_point and selection_controller.has_selected_map_point():
		camera.keep_map_point_in_safe_view(map_point, REGION_SAFE_MARGIN, get_camera_exclusion_rects())
	else:
		camera.keep_map_rect_visible(bounds, REGION_SAFE_MARGIN, get_camera_exclusion_rects())
	_refresh_labels_after_layout()


func _refresh_labels_after_layout() -> void:
	if _label_layout_queued or not is_inside_tree():
		return
	_label_layout_queued = true
	call_deferred("_flush_label_layout_refresh")


func _flush_label_layout_refresh() -> void:
	_label_layout_queued = false
	if not is_inside_tree():
		return
	_label_layout_flush_count += 1
	if map_change_overlay != null:
		map_change_overlay.refresh_layout()
	if map_label_layer != null:
		map_label_layer.set_exclusions_changed()


func _capture_view_state() -> Dictionary:
	var state = camera.get_camera_state()
	return {"camera_x": snappedf(state.position.x, 0.25),
		"camera_y": snappedf(state.position.y, 0.25),
		"zoom": state.zoom, "map_mode": map_mode_controller.get_current_mode(),
		"map_crs": _map_projected_crs,
		"selected_region_id": selection_controller.get_selected_region_id(),
		"legend_expanded": not map_mode_selector.is_collapsed()}


func _capture_save_thumbnail() -> Image:
	if _cached_save_thumbnail != null and not _cached_save_thumbnail.is_empty():
		return _cached_save_thumbnail.duplicate()
	if DisplayServer.get_name() == "headless":
		return null
	var viewport := get_viewport()
	if viewport == null or viewport.get_texture() == null:
		return null
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty():
		return null
	return image


func _restore_view_state(view: Dictionary) -> void:
	var selected_before := selection_controller.get_selected_region_id()
	var preserve_action_target := region_info_controller.is_management_panel_open()
	if preserve_action_target:
		region_info_controller.set_management_panel_target_preserved(true)
	_sync_investment_reports()
	if _active_investment_panel != null:
		_active_investment_panel.refresh_from_reader()
	map_change_overlay.clear_reports()
	if view.get("camera_x") is float and view.get("camera_y") is float and view.get("zoom") is float:
		if view.get("map_crs", "") == _map_projected_crs:
			camera.restore_view(Vector2(view.camera_x, view.camera_y), view.zoom)
		elif _map_projected_crs == "EPSG:3035" and _poland_map_bounds.has_area():
			# Older saves store a screen offset calculated against Poland-only
			# EPSG:2180 bounds. Keep their saved zoom, but recenter on Poland instead
			# of interpreting that stale offset in the Europe map coordinate system.
			var state = camera.get_camera_state()
			var target_zoom := clampf(view.zoom, state.min_zoom, state.max_zoom)
			var target_position: Vector2 = state.fit_rect.get_center() - _poland_map_bounds.get_center() \
				* state.base_scale * target_zoom
			camera.restore_view(target_position, target_zoom)
	var mode: Variant = view.get("map_mode")
	if mode is int and map_mode_controller.set_mode(mode) == OK:
		map_mode_selector.set_active_mode(mode)
		map_mode_selector.set_legend(map_mode_controller.get_legend())
		_refresh_population_change()
	var selected: Variant = view.get("selected_region_id")
	var selection_restored := false
	if selected is String and not selected.is_empty():
		selection_restored = selection_controller.restore_selection(selected)
	if not selection_restored:
		selection_controller.get_selection_state().clear()
	map_mode_selector.set_collapsed(not bool(view.get("legend_expanded", false)))
	$TopBar.set_game_date(simulation_engine.get_current_date())
	$TopBar.call("_refresh_finances")
	_on_simulation_regions_changed(simulation_engine.get_active_region_ids())
	if selection_controller.get_selected_region_id() == selected_before:
		region_info_controller.refresh_selected_state()
	else:
		region_info_controller.cancel_queued_state_refresh()
	if preserve_action_target:
		region_info_controller.set_management_panel_target_preserved(false)
		region_info_controller.refresh_management_panel_after_campaign_restore()


func _request_game_menu() -> void:
	if _shell_menu_open or _save_panel == null:
		return
	game_menu_requested.emit()


func open_save_menu(save_only: bool = false, protected_save_slot: String = "") -> void:
	if _save_panel == null:
		return
	if simulation_runner != null:
		simulation_runner.interrupt_event_scroll("Przewijanie zatrzymano przed otwarciem menu zapisu.")
	_save_panel.open_menu(not save_only, protected_save_slot)


func is_campaign_ready() -> bool:
	return _data_initialized and simulation_engine != null and simulation_runner != null \
		and _save_service != null and _save_panel != null


func is_save_menu_visible() -> bool:
	return _save_panel != null and (_save_panel.visible or _save_panel.has_visible_confirmation())


func is_clock_paused() -> bool:
	return simulation_runner == null or simulation_runner.clock == null \
		or simulation_runner.clock.is_paused()


func apply_user_preferences(settings: Dictionary) -> void:
	_user_preferences = settings.duplicate(true)
	var map_settings: Dictionary = _user_preferences.get("map", {})
	var graphics: Dictionary = _user_preferences.get("graphics", {})
	_map_effects_enabled = bool(map_settings.get("effects", true))
	_user_ui_scale = float(graphics.get("ui_scale", 1.0))
	if not _data_initialized:
		return
	renderer.terrain_relief.set_enabled(bool(map_settings.get("terrain_relief", true)))
	if map_label_layer != null:
		map_label_layer.visible = bool(map_settings.get("labels", true))
	if map_change_overlay != null:
		map_change_overlay.visible = _map_effects_enabled and not renderer.is_country_view()
		map_change_overlay.animations_enabled = bool(map_settings.get("animate_effects", true))
	if map_mode_selector != null:
		map_mode_selector.set_change_animations_enabled(bool(map_settings.get("animate_effects", true)))
	if simulation_runner != null:
		simulation_runner.set_auto_pause_options(_user_preferences.get("auto_pause", {}))
	_apply_ui_scale()
	_on_main_resized()


func set_shell_menu_open(is_open: bool, resume_after_menu: Variant = null) -> void:
	if simulation_runner == null or simulation_runner.clock == null:
		return
	if _shell_menu_open == is_open:
		if not is_open and resume_after_menu is bool:
			simulation_runner.clock.set_paused(not resume_after_menu)
		return
	if is_open:
		_cached_save_thumbnail = _capture_save_thumbnail()
	else:
		_cached_save_thumbnail = null
	_shell_menu_open = is_open
	if is_open:
		simulation_runner.interrupt_event_scroll("Przewijanie zatrzymano przed otwarciem menu gry.")
		simulation_runner.clock.set_paused(true)
	elif resume_after_menu is bool:
		simulation_runner.clock.set_paused(not resume_after_menu)
	$TopBar.set_time_controls_enabled(not _shell_menu_open and not _save_panel.visible)
	if camera != null:
		camera.set_input_locked(_shell_menu_open or _save_panel.visible)


func has_unsaved_changes() -> bool:
	return _campaign_dirty


func save_campaign_for_exit() -> Dictionary:
	if not is_campaign_ready():
		return {"success": false, "error": "GAME_NOT_READY"}
	var result: Dictionary = _save_service.save("quicksave", simulation_engine,
		simulation_runner.clock, "Szybki zapis", _save_compatibility,
		_capture_view_state(), true, _capture_save_thumbnail())
	if result.get("success", false):
		_set_campaign_dirty(false)
	return result


func get_save_slot_states() -> Array[Dictionary]:
	var states: Array[Dictionary] = []
	if not is_campaign_ready():
		return states
	for slot in ["slot_01", "slot_02", "slot_03", "quicksave"]:
		var prepared: Dictionary = _save_service.prepare_load(slot, simulation_engine,
			_save_compatibility)
		var metadata: Dictionary = {}
		if prepared.get("success", false):
			metadata = prepared.document.get("metadata", {}).duplicate(true)
		states.append({"slot": slot, "success": prepared.get("success", false),
			"metadata": metadata, "recovery_required": prepared.get("recovery_required", false),
			"main_state": prepared.get("main_state", "missing"),
			"backup_state": prepared.get("backup_state", "missing"),
			"error": prepared.get("error", "")})
	return states


func get_save_records() -> Array[Dictionary]:
	if _save_service == null:
		return []
	return _save_service.repository.list_saves()


func get_save_thumbnail(save_id: String) -> Image:
	if _save_service == null:
		return null
	return _save_service.repository.load_thumbnail(save_id)


func find_latest_valid_save() -> Dictionary:
	for record in get_save_records():
		if not record.get("available", false):
			continue
		var prepared := _save_service.prepare_load_save(str(record.save_id),
			simulation_engine, _save_compatibility)
		if not prepared.get("success", false):
			continue
		var latest := record.duplicate(true)
		latest["success"] = true
		latest["recovery_required"] = prepared.get("recovery_required", false)
		latest["main_state"] = prepared.get("main_state", record.get("main_state", "missing"))
		latest["backup_state"] = prepared.get("backup_state", record.get("backup_state", "missing"))
		return latest
	return {}


func prepare_campaign_load(save_id: String) -> Dictionary:
	if not is_campaign_ready():
		return {"success": false, "error": "GAME_NOT_READY"}
	if save_id in ["slot_01", "slot_02", "slot_03", "quicksave"]:
		return _save_service.prepare_load(save_id, simulation_engine, _save_compatibility)
	return _save_service.prepare_load_save(save_id, simulation_engine, _save_compatibility)


func restore_campaign(slot: String, allow_backup_recovery: bool = false) -> Dictionary:
	if not is_campaign_ready():
		return {"success": false, "error": "GAME_NOT_READY"}
	var result: Dictionary
	if slot in ["slot_01", "slot_02", "slot_03", "quicksave"]:
		result = _save_service.restore(slot, simulation_engine,
			simulation_runner.clock, _save_compatibility, allow_backup_recovery)
	else:
		result = _save_service.restore_save(slot, simulation_engine,
			simulation_runner.clock, _save_compatibility, allow_backup_recovery)
	if not result.get("success", false):
		return result
	_restore_view_state(result.get("view", {}))
	_on_game_loaded()
	return result


func _blocks_simulation_input() -> bool:
	return _shell_menu_open or (_save_panel != null and _save_panel.blocks_simulation_input())


func _mark_campaign_dirty(_value: Variant = null) -> void:
	_set_campaign_dirty(true)


func _set_campaign_dirty(value: bool) -> void:
	_campaign_dirty = value


func _on_game_saved() -> void:
	_set_campaign_dirty(false)


func _input(event: InputEvent) -> void:
	if not _data_initialized:
		return
	if $TopBar.navigation_menu_is_open() and event is InputEventMouseButton and event.pressed:
		if not $TopBar.navigation_menu_contains_point(event.position):
			$TopBar.close_navigation_menu()
			get_viewport().set_input_as_handled()
			return
	if _save_panel != null and _save_panel.visible:
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode == KEY_ESCAPE:
				_save_panel.handle_escape()
				get_viewport().set_input_as_handled()
			elif event.keycode in [KEY_F5, KEY_F9]:
				get_viewport().set_input_as_handled()
		return
	if _investment_dialog != null and _investment_dialog.visible:
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode == KEY_ESCAPE:
				_investment_dialog.close_dialog()
				get_viewport().set_input_as_handled()
			elif event.keycode in [KEY_J, KEY_F5, KEY_F9]:
				get_viewport().set_input_as_handled()
		return
	if _shell_menu_open:
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if event.is_action_pressed("toggle_event_journal"):
		if focus is LineEdit or focus is TextEdit:
			return
		$TopBar.close_navigation_menu()
		_toggle_event_journal()
		get_viewport().set_input_as_handled()
		return
	if not (focus is LineEdit or focus is TextEdit) and (_is_clock_shortcut(event)
			or event.keycode in [KEY_F5, KEY_F9] or event.is_action_pressed("map_home")):
		$TopBar.close_navigation_menu()
	if event.keycode in [KEY_F5, KEY_F9] and (focus is LineEdit or focus is TextEdit):
		return
	if event.keycode == KEY_F5:
		var result: Dictionary = _save_service.save("quicksave", simulation_engine, simulation_runner.clock,
			"Szybki zapis", _save_compatibility, _capture_view_state(), null,
			_capture_save_thumbnail())
		if result.get("success", false):
			_set_campaign_dirty(false)
		status.show_warning("Gra została zapisana." if result.success else "Nie udało się zapisać gry.",
			"Zapis szybkiej gry.")
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_F9:
		simulation_runner.interrupt_event_scroll("Przewijanie zatrzymano przed wczytaniem gry.")
		_save_panel.quick_load()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_ESCAPE:
		if _save_panel.handle_escape():
			get_viewport().set_input_as_handled()
			return
		if $TopBar.close_navigation_menu():
			get_viewport().set_input_as_handled()
			return
		if _decision_guide_panel != null and _decision_guide_panel.visible:
			_decision_guide_panel.close_panel()
			get_viewport().set_input_as_handled()
			return
		if _region_comparison_panel != null and _region_comparison_panel.visible:
			_region_comparison_panel.close_panel()
			get_viewport().set_input_as_handled()
			return
		if _development_program_panel != null and _development_program_panel.visible:
			_development_program_panel.close_panel()
			get_viewport().set_input_as_handled()
			return
		if _political_assessment_panel != null and _political_assessment_panel.visible:
			_political_assessment_panel.close_panel()
			get_viewport().set_input_as_handled()
			return
		if _operational_warfare_panel != null and _operational_warfare_panel.visible:
			_operational_warfare_panel.close_panel()
			get_viewport().set_input_as_handled()
			return
		if _monthly_country_report_panel != null and _monthly_country_report_panel.visible:
			_monthly_country_report_panel.close_panel()
			get_viewport().set_input_as_handled()
			return
		if _active_investment_panel != null and _active_investment_panel.visible:
			_active_investment_panel.close_panel()
			get_viewport().set_input_as_handled()
			return
		if _event_journal_panel != null and _event_journal_panel.visible:
			_event_journal_panel.close_panel()
			get_viewport().set_input_as_handled()
			return
		if $TopBar.close_finances():
			get_viewport().set_input_as_handled()
			return
		if region_info_controller.close_infrastructure_form():
			get_viewport().set_input_as_handled()
			return
		if region_info_controller.close_management_panel():
			get_viewport().set_input_as_handled()
			return
		if region_info_controller.is_open():
			region_info_controller.close_panel()
			get_viewport().set_input_as_handled()
			return
		if simulation_runner != null and simulation_runner.handle_escape():
			get_viewport().set_input_as_handled()
			return
		_request_game_menu()
		get_viewport().set_input_as_handled()


func _is_clock_shortcut(event: InputEvent) -> bool:
	for action_id in [
		"time_pause", "time_step", "time_advance_event",
		"time_speed_1", "time_speed_2", "time_speed_3", "time_speed_4", "time_speed_5",
	]:
		if event.is_action_pressed(action_id):
			return true
	return false


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _save_panel != null and _save_panel.visible:
		_save_panel.on_focus_lost()


func _on_save_menu_visibility_changed(is_open: bool) -> void:
	if is_open and simulation_runner != null:
		simulation_runner.interrupt_event_scroll("Przewijanie zatrzymano przed otwarciem menu zapisu.")
	$TopBar.set_time_controls_enabled(not is_open and not _shell_menu_open)
	if simulation_runner != null:
		simulation_runner.set_input_blocker(Callable(self, "_blocks_simulation_input"))
	if camera != null:
		camera.set_input_locked(is_open or _shell_menu_open)
	save_menu_visibility_changed.emit(is_open)


func _on_game_loaded() -> void:
	_cached_save_thumbnail = null
	_set_campaign_dirty(false)
	_on_decision_guide_campaign_changed()
	if renderer != null and camera != null:
		renderer.invalidate_adm1_stream_requests()
		renderer.request_visible_adm1_packages(camera.get_visible_map_rect())
	if simulation_runner != null:
		simulation_runner.synchronize_after_load()
	if _region_comparison_panel != null:
		_region_comparison_panel.queue_reader_refresh()
	if _development_program_panel != null:
		$TopBar.set_development_program(simulation_engine.get_development_program())
		_development_program_panel.refresh()
	if _political_assessment_panel != null:
		$TopBar.set_political_assessment(simulation_engine.get_internal_politics_state())
		_political_assessment_panel.refresh()
	if renderer != null and simulation_engine != null:
		renderer.set_alliance_country_ids(simulation_engine.get_active_alliance_country_ids())
		_update_operational_fronts()
	if _diplomacy_panel != null:
		_diplomacy_panel.refresh()
	if _operational_warfare_panel != null:
		_operational_warfare_panel.refresh()
	_sync_monthly_country_report()
	_refresh_decision_guide_context()
