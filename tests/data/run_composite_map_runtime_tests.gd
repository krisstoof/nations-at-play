extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const Adm1StreamWorker = preload("res://scripts/data/adm1_package_stream_worker.gd")
const MapMode = preload("res://scripts/map/modes/map_mode_controller.gd")
const SimulationEngineScript = preload("res://scripts/simulation/simulation_engine.gd")
const SaveRepository = preload("res://scripts/save/save_game_repository.gd")
const MainScript = preload("res://scripts/main.gd")
const DEFAULT_DATA_DIRECTORY := "res://data/generated/europe-game-5.1.1-prg-2025"

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check(MainScript._coastal_map_data_warning_for({"surface_water_mask": {
		"coastal_water_selection": {"display_policy_version": 1,
			"retained_component_count": 7}}}).is_empty(),
		"current generalized coastal map metadata passes the stale-data check")
	_check(not MainScript._coastal_map_data_warning_for({"surface_water_mask": {}}).is_empty(),
		"missing coastal selection metadata reports the GIS rebuild command")
	_check(not MainScript._coastal_map_data_warning_for({"surface_water_mask": {
		"coastal_water_selection": {"display_policy_version": 0,
			"retained_component_count": 7}}}).is_empty(),
		"older coastal policy versions are detected as stale")
	var data_directory := OS.get_environment("NATIONS_GAME_MAP_DIR")
	if data_directory.is_empty():
		data_directory = DEFAULT_DATA_DIRECTORY
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(data_directory)):
		print("SKIP: generated PRG + Europe game map is unavailable")
		quit(0)
		return

	var startup_started_usec := Time.get_ticks_usec()
	var main: Control = MainScene.instantiate()
	main.set("data_directory", data_directory)
	root.add_child(main)
	var startup_frames := 0
	while not bool(main.get("_data_initialized")) and startup_frames < 900:
		await process_frame
		startup_frames += 1
	if not bool(main.get("_data_initialized")):
		_fail("main scene initializes its composite map")
		main.queue_free()
		_finish()
		return

	var scene_ready_usec := Time.get_ticks_usec()
	var startup_memory_bytes := OS.get_static_memory_usage()
	var startup_memory_peak_bytes := OS.get_static_memory_peak_usage()
	await process_frame
	var first_frame_after_ready_ms := float(Time.get_ticks_usec() - startup_started_usec) / 1000.0

	var camera = main.get("camera")
	var data = main.get("_map_data")
	var renderer = main.get("renderer")
	var meshes = renderer.get("_mesh_data") if renderer != null else null
	_check(camera != null and data != null and meshes != null and renderer != null,
		"main scene exposes camera, map data, meshes and renderer")
	if camera == null or data == null or meshes == null or renderer == null:
		main.queue_free()
		_finish()
		return
	var hydrography: Dictionary = data.get_hydrography()
	var water_hydrography = renderer.get("_water_hydrography_layer")
	_check(hydrography.get("rivers", []).size() == 11
		and hydrography.get("lakes", []).size() == 8 and water_hydrography != null,
		"one curated European rivers and lakes product loads with the map")
	water_hydrography.set_view(2_000.0, "administrative")
	var hydro_river_ids: Array = water_hydrography.get_visible_river_ids()
	var admin_lake_ids: Array = water_hydrography.get_visible_lake_ids()
	_check(hydro_river_ids.has("river-vistula") and hydro_river_ids.has("river-danube")
		and not admin_lake_ids.has("lake-mamry") and admin_lake_ids.has("lake-ladoga"),
		"administrative mode shares European rivers and large lakes with scale-aware regional detail")
	water_hydrography.set_view(2_000.0, "terrain")
	var terrain_lake_ids: Array = water_hydrography.get_visible_lake_ids()
	_check(terrain_lake_ids.has("lake-mamry"),
		"terrain mode reveals named regional lakes earlier")
	water_hydrography.set_view(1_000.0, "analytical")
	var analytical_lake_ids: Array = water_hydrography.get_visible_lake_ids()
	_check(not analytical_lake_ids.has("lake-ladoga") and analytical_lake_ids.has("lake-mamry"),
		"analytical mode suppresses large lakes while retaining nearby regional lakes")

	_check(not data.is_adm1_country_loaded("DE"), "Germany starts with its ADM1 package unloaded")
	_test_invalid_stream_packages(data, data_directory, renderer, main)
	var berlin := Vector2(2759.6840, 2663.9009)
	var state = camera.camera_state
	var berlin_position: Vector2 = state.fit_rect.get_center() - berlin * state.base_scale * 5.0
	var first_load_requested_usec := Time.get_ticks_usec()
	_check(camera.restore_view(berlin_position, 5.0), "first Germany detail view is accepted")
	var cancelled_request_ms := float(Time.get_ticks_usec() - first_load_requested_usec) / 1000.0
	_check(not data.is_adm1_country_loaded("DE")
		and renderer.get_region("ADM0-DE") != null,
		"Germany stays on its rendered ADM0 fallback while detail data loads")
	var engine = main.get("simulation_engine")
	var clock = main.get("simulation_runner").clock
	var save_during_load := {}
	var clock_save_during_load := {}
	var worker_start_wait_frames := 0
	while not data.is_adm1_country_loaded("DE") \
			and str(renderer.get_adm1_stream_diagnostics().get("active_country_id", "")) != "DE" \
			and worker_start_wait_frames < 120:
		await process_frame
		worker_start_wait_frames += 1
	_check(str(renderer.get_adm1_stream_diagnostics().get("active_country_id", "")) == "DE"
		or data.is_adm1_country_loaded("DE"),
		"the visible Germany request is deduplicated into one background load")
	var map_mode_controller = main.get("map_mode_controller")
	var mode_switch_status: Error = map_mode_controller.set_mode(MapMode.Mode.POPULATION)
	var mode_restore_status: Error = map_mode_controller.set_mode(MapMode.Mode.ADMINISTRATIVE)
	_check(mode_switch_status == OK and mode_restore_status == OK
		and map_mode_controller.get_current_mode() == MapMode.Mode.ADMINISTRATIVE,
		"switching map layers during an ADM1 request leaves a valid current mode")
	var queued_before_duplicate: Array = renderer.get_adm1_stream_diagnostics().get(
		"queued_country_ids", []).duplicate()
	renderer.request_visible_adm1_packages(camera.get_visible_map_rect())
	renderer.request_visible_adm1_packages(camera.get_visible_map_rect())
	_check(renderer.get_adm1_stream_diagnostics().get("queued_country_ids", [])
		== queued_before_duplicate,
		"repeated viewport requests do not duplicate queued ADM1 work")
	await _test_duplicate_request_with_budget_block(main, data, renderer, camera)
	if not data.is_adm1_country_loaded("DE"):
		save_during_load = engine.export_save_state()
		clock_save_during_load = clock.export_save_state()
	_check(not save_during_load.is_empty() and not clock_save_during_load.is_empty(),
		"simulation and clock save snapshots can be captured while a package worker is active")
	var comparison_engine = SimulationEngineScript.new()
	var comparison_config: Dictionary = engine.get("_scenario_config").duplicate(true)
	var investment_scale_overrides: Dictionary = engine.get(
		"_initialization_investment_scale_overrides").duplicate(true)
	var comparison_initialize_status: Error = comparison_engine.initialize(
		data.get_catalog(), comparison_config, investment_scale_overrides)
	var comparison_restore_status: Error = ERR_UNCONFIGURED
	if comparison_initialize_status == OK:
		comparison_restore_status = comparison_engine.restore_save_state(save_during_load)
	_check(comparison_initialize_status == OK and comparison_restore_status == OK,
		"stationary-camera simulation starts from the exact active-load snapshot and AI seed")
	var command := {"type": "start_infrastructure_investment", "region_id": "PL-ADM1-02", "scale": "MEDIUM"}
	var decision: Dictionary = engine.execute_command(command)
	var reference_decision: Dictionary = comparison_engine.execute_command(command.duplicate(true))
	_check(decision.success and reference_decision.success and decision == reference_decision,
		"both campaigns accept the same regional investment")
	var service = main.get("_save_service")
	var original_repository = service.repository
	var save_path := "user://adm1-stream-%d" % Time.get_ticks_usec()
	service.repository = SaveRepository.new(save_path)
	var compatibility: Dictionary = main.get("_save_compatibility")
	var saved: Dictionary = service.save("slot_01", engine, clock, "ADM1", compatibility,
		main.call("_capture_view_state"))
	var restored: Dictionary = main.restore_campaign("slot_01")
	_check(saved.success and restored.success and engine.export_save_state() == comparison_engine.export_save_state()
		and clock.export_save_state() == clock_save_during_load and renderer._adm1_worker_active
		and not data.is_adm1_country_loaded("DE"), "campaign file round-trip during a pending load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(service.repository.slot_path("slot_01")))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	service.repository = original_repository
	camera.click_requested.emit(camera.map_to_screen(berlin))
	_check(main.get("selection_controller").get_selected_region_id() == "ADM0-DE",
		"clicks keep selecting the visible ADM0 fallback while details are pending")
	main.get("selection_controller").get_selection_state().clear()
	var stale_before := int(renderer.get_adm1_stream_diagnostics().get(
		"stale_results_discarded", 0))
	var generation_before_campaign_load := int(renderer.get_adm1_stream_diagnostics().get(
		"request_generation", 0))
	var worker_total_before_campaign_load := float(renderer.get_adm1_stream_diagnostics().get(
		"worker_total_ms", 0.0))
	main._on_game_loaded()
	_check(int(renderer.get_adm1_stream_diagnostics().get("request_generation", 0))
		> generation_before_campaign_load,
		"restoring a campaign invalidates pending detail work and requests the current view again")
	var portugal_bounds: Rect2 = data.get_region_spatial_bounds("ADM0-PT")
	_check(portugal_bounds.has_area(), "Portugal is available as the intervening country view")
	var simulation_steps_compared := 35
	var matching_simulation_steps := comparison_initialize_status == OK \
		and comparison_restore_status == OK
	var accepted_camera_movements := true
	if portugal_bounds.has_area():
		for step_index in simulation_steps_compared:
			state = camera.camera_state
			var movement_direction := -1.0 if step_index % 2 == 0 else 1.0
			var portugal_position: Vector2 = state.fit_rect.get_center() \
				- portugal_bounds.get_center() * state.base_scale * 5.0 \
				+ Vector2(movement_direction * portugal_bounds.size.x \
					* state.base_scale * 0.5, 0.0)
			if not camera.restore_view(portugal_position, 5.0):
				accepted_camera_movements = false
			var moving_step_result: Dictionary = engine.step()
			var stationary_step_result: Dictionary = comparison_engine.step() \
				if comparison_initialize_status == OK and comparison_restore_status == OK else {}
			if not moving_step_result.get("success", false) \
					or not stationary_step_result.get("success", false):
				matching_simulation_steps = false
			await process_frame
		_check(accepted_camera_movements,
			"repeated camera movement supersedes the pending Germany request")
		_check(matching_simulation_steps
			and engine.export_save_state() == comparison_engine.export_save_state(),
			"economy, population, AI, obligations and territorial control match after 35 identical steps with a moving camera")
	var save_after_comparison_steps: Dictionary = engine.export_save_state()
	var clock_after_comparison_steps: Dictionary = clock.export_save_state()
	var stale_wait_frames := 0
	while int(renderer.get_adm1_stream_diagnostics().get("stale_results_discarded", 0)) == stale_before \
			and stale_wait_frames < 900:
		await process_frame
		stale_wait_frames += 1
	var stale_results_after_cancel := int(renderer.get_adm1_stream_diagnostics().get(
		"stale_results_discarded", 0))
	_check(stale_results_after_cancel > stale_before
		and float(renderer.get_adm1_stream_diagnostics().get("worker_total_ms", 0.0))
		> worker_total_before_campaign_load,
		"obsolete Germany work is discarded and counted after the view is cancelled")
	_check(not data.is_adm1_country_loaded("DE")
		and renderer.get_region("ADM0-DE") != null,
		"a discarded background result leaves the interactive Germany ADM0 fallback intact")
	state = camera.camera_state
	berlin_position = state.fit_rect.get_center() - berlin * state.base_scale * 5.0
	var start_stream: Dictionary = renderer.get_adm1_stream_diagnostics()
	var return_to_load_started_usec := Time.get_ticks_usec()
	var last_frame_usec := return_to_load_started_usec
	var detail_frames: Array[float] = []
	_check(camera.restore_view(berlin_position, 5.0),
		"returning to Germany starts a fresh request after stale work is rejected")
	var request_ms := float(Time.get_ticks_usec() - return_to_load_started_usec) / 1000.0
	var return_request_wait_frames := 0
	while not data.is_adm1_country_loaded("DE") \
			and str(renderer.get_adm1_stream_diagnostics().get("active_country_id", "")) != "DE" \
			and return_request_wait_frames < 900:
		await process_frame
		var now := Time.get_ticks_usec()
		detail_frames.append(float(now - last_frame_usec) / 1000.0)
		last_frame_usec = now
		return_request_wait_frames += 1
	var save_during_return_load: Dictionary = engine.export_save_state()
	var clock_save_during_return_load: Dictionary = clock.export_save_state()
	var return_to_load_frames := 0
	while not data.is_adm1_country_loaded("DE") and return_to_load_frames < 900:
		await process_frame
		var now := Time.get_ticks_usec()
		detail_frames.append(float(now - last_frame_usec) / 1000.0)
		last_frame_usec = now
		return_to_load_frames += 1
	var first_adm1_load_wait_ms := float(Time.get_ticks_usec() - return_to_load_started_usec) / 1000.0
	_check(data.is_adm1_country_loaded("DE")
		and renderer.get_region("DE-ADM1-DE3") != null,
		"first Germany detail view loads and renders Berlin ADM1")
	_check_render_layer_order(renderer, main, "DE-ADM1-DE3", "after Germany ADM1 load")
	_check(save_during_return_load == engine.export_save_state()
		and clock_save_during_return_load == clock.export_save_state(),
		"simulation and clock snapshots saved during the successful stream stay unchanged after activation")
	_check(return_to_load_frames > 0,
		"ADM1 readiness completes on later frames after a fresh view request")
	var first_load_diagnostics: Dictionary = renderer.get_last_adm1_load_diagnostics()
	var memory_after_first_load_bytes := OS.get_static_memory_usage()
	var germany_outline = renderer.get_selection_overlay()
	renderer.set_selected_region("DE-ADM1-DE3", 5.0, renderer._get_region_rings("DE-ADM1-DE3"))
	var germany_outline_bytes: int = germany_outline.get_cached_byte_count("DE-ADM1-DE3")
	_check(germany_outline.has_cached_region("DE-ADM1-DE3") and germany_outline_bytes > 0
		and germany_outline.get_cached_ring_count("DE-ADM1-DE3") > 0,
		"selected Germany ADM1 outline is cached and included in resident-memory accounting")
	var selected_cache_entry: Dictionary = renderer.get_adm1_stream_diagnostics().get(
		"cache_entries", {}).get("DE", {})
	_check(int(selected_cache_entry.get("outline_resident_charge_bytes", 0)) == germany_outline_bytes
		and int(selected_cache_entry.get("resident_charge_bytes", 0))
		== int(selected_cache_entry.get("package_resident_charge_bytes", 0)) + germany_outline_bytes,
		"the DE resident charge includes its cached selection outline exactly once")
	renderer.set_selected_region("", 5.0)
	_check(germany_outline.has_cached_region("DE-ADM1-DE3"),
		"deselecting Germany keeps its outline available until country eviction")
	renderer.request_visible_adm1_packages(Rect2())
	var czech_reservation_drain_frames := 0
	while (renderer._adm1_worker_active or not renderer._adm1_stage.is_empty()) \
			and czech_reservation_drain_frames < 900:
		await process_frame
		czech_reservation_drain_frames += 1
	var blocked_budget_before: int = renderer.get_adm1_stream_diagnostics().get(
		"cache_budget_bytes", 0)
	# A full 20x viewport still intersects Germany's bounding box. Replay a
	# smaller Czech viewport between the German and Slovak bounding boxes.
	var czech_bounds := Rect2(2920, 2890, 90, 50)
	var czech_job: Dictionary = data.create_adm1_stream_job("CZ")
	var czech_peak_bytes: int = renderer._estimate_adm1_peak_bytes(czech_job)
	renderer._adm1_cache_budget_bytes = maxi(
		int(renderer.get_adm1_stream_diagnostics().get("resident_charge_bytes", 0)),
		czech_peak_bytes)
	renderer.set_selected_region("DE-ADM1-DE3", 5.0,
		renderer._get_region_rings("DE-ADM1-DE3"))
	renderer.request_visible_adm1_packages(czech_bounds)
	_check(renderer.get_adm1_stream_diagnostics().desired_country_ids == ["CZ"],
		"only Czechia is in view while Germany is selected")
	var czech_blocked_frames := 0
	while not renderer.get_adm1_stream_diagnostics().get(
		"budget_blocked_country_ids", []).has("CZ") and czech_blocked_frames < 120:
		await process_frame
		czech_blocked_frames += 1
	_check(renderer.get_adm1_stream_diagnostics().get(
		"budget_blocked_country_ids", []).has("CZ"),
		"Czechia is marked blocked while selected Germany owns the only cache slot")
	renderer.set_selected_region("", 5.0)
	var czech_ready := await _wait_for_adm1_country(data, renderer, "CZ", 900)
	_check(czech_ready and data.is_adm1_country_loaded("CZ")
		and renderer.get_region("CZ-ADM1-CZ010") != null and not data.is_adm1_country_loaded("DE"),
		"deselecting Germany retries the blocked Czech request without moving the camera")
	renderer._adm1_cache_budget_bytes = int(blocked_budget_before)
	renderer.request_visible_adm1_packages(Rect2())
	var czech_unloaded: bool = renderer._unload_adm1_country("CZ")
	_check(czech_unloaded and renderer.get_region("ADM0-CZ") != null,
		"Czechia can leave the regression fixture through its rendered ADM0 fallback")
	state = camera.camera_state
	berlin_position = state.fit_rect.get_center() - berlin * state.base_scale * 5.0
	_check(camera.restore_view(berlin_position, 5.0),
		"the camera returns to Berlin after the blocked-request regression")
	_check(await _wait_for_adm1_country(data, renderer, "DE", 900),
		"Germany detail is available again after visiting Czechia")
	var simulation_snapshot_after_load: Dictionary = engine.export_save_state()
	_check(save_after_comparison_steps == simulation_snapshot_after_load
		and simulation_snapshot_after_load == comparison_engine.export_save_state()
		and clock_after_comparison_steps == clock.export_save_state(),
		"stream activation preserves the matching stationary and moving simulation states")
	var stream_after_first_load: Dictionary = renderer.get_adm1_stream_diagnostics()
	var initial_cache_hits := int(stream_after_first_load.get("cache_hits", 0))
	var resident_after_first_load := int(stream_after_first_load.get("resident_charge_bytes", 0))
	var cache_budget_bytes := int(stream_after_first_load.get("cache_budget_bytes", 0))
	var max_main_thread_slice_ms := float(first_load_diagnostics.stream.get(
		"max_main_thread_slice_ms", INF))
	var first_country_timing: Dictionary = first_load_diagnostics.get(
		"adm1_country_timings", {}).get("DE", {})
	_check(resident_after_first_load > 0 and resident_after_first_load <= cache_budget_bytes
		and int(stream_after_first_load.get("cache_high_water_bytes", 0)) <= cache_budget_bytes,
		"decoded and resident ADM1 memory estimates stay within the byte cache budget")
	_check(int(first_country_timing.get("peak_charge_bytes", 0)) > 0
		and int(first_country_timing.get("planned_peak_charge_bytes", 0))
		>= int(first_country_timing.get("peak_charge_bytes", 0)),
		"the pre-read cache reservation covers decoded and temporary package memory")
	_check(max_main_thread_slice_ms < 16.7,
		"ADM1 mesh, border and hit-test staging stay within a 60 FPS frame")
	renderer.request_visible_adm1_packages(Rect2())
	var reservation_drain_frames := 0
	while (renderer._adm1_worker_active or not renderer._adm1_stage.is_empty()) \
			and reservation_drain_frames < 900:
		await process_frame
		reservation_drain_frames += 1
	_check(not renderer._adm1_worker_active and renderer._adm1_stage.is_empty(),
		"the outline budget regression starts with worker and stage reservations released")
	var uncached_germany_region_id := ""
	var uncached_germany_rings: Array[PackedVector2Array] = []
	var uncached_outline_bytes: int = 0
	for region_value in data.get_adm1_region_ids("DE"):
		var candidate_id := str(region_value)
		if candidate_id == "DE-ADM1-DE3" or renderer.get_region(candidate_id) == null \
				or germany_outline.has_cached_region(candidate_id):
			continue
		var candidate_rings: Array[PackedVector2Array] = renderer._get_region_rings(candidate_id)
		var candidate_outline_bytes: int = germany_outline.estimate_outline_byte_count(candidate_rings)
		if candidate_outline_bytes > uncached_outline_bytes:
			uncached_germany_region_id = candidate_id
			uncached_germany_rings = candidate_rings
			uncached_outline_bytes = candidate_outline_bytes
	var germany_package_bytes := int(renderer.get_adm1_stream_diagnostics().get(
		"cache_entries", {}).get("DE", {}).get("package_resident_charge_bytes", 0))
	var resident_before_outline_attempt := int(renderer.get_adm1_stream_diagnostics().get(
		"resident_charge_bytes", 0))
	var outline_limit_bytes: int = germany_package_bytes + uncached_outline_bytes - 1
	var normal_outline_budget_bytes := int(renderer.get_adm1_stream_diagnostics().get(
		"cache_budget_bytes", 0))
	renderer._adm1_cache_budget_bytes = outline_limit_bytes
	renderer.set_selected_region(uncached_germany_region_id, 5.0, uncached_germany_rings)
	var budget_blocked_selection: Variant = renderer.get_region(uncached_germany_region_id)
	var blocked_outline_stream: Dictionary = renderer.get_adm1_stream_diagnostics()
	_check(not uncached_germany_region_id.is_empty() and uncached_outline_bytes > 0
		and outline_limit_bytes < germany_package_bytes + uncached_outline_bytes
		and outline_limit_bytes < resident_before_outline_attempt + uncached_outline_bytes
		and str(renderer.get("_selected_id")) == uncached_germany_region_id
		and budget_blocked_selection != null and budget_blocked_selection.is_selected()
		and not germany_outline.has_cached_region(uncached_germany_region_id)
		and int(blocked_outline_stream.get("resident_charge_bytes", 0)) == germany_package_bytes
		and not germany_outline.has_cached_region("DE-ADM1-DE3")
		and int(blocked_outline_stream.get("resident_charge_bytes", 0)) <= outline_limit_bytes
		and int(blocked_outline_stream.get("cache_high_water_bytes", 0)) <= outline_limit_bytes,
		"selection stays correct without caching an outline that would exceed the ADM1 budget")
	renderer._adm1_cache_budget_bytes = normal_outline_budget_bytes
	renderer.set_selected_region(uncached_germany_region_id, 5.0, uncached_germany_rings)
	var admitted_outline_bytes: int = germany_outline.get_cached_byte_count(
		uncached_germany_region_id)
	var admitted_outline_stream: Dictionary = renderer.get_adm1_stream_diagnostics()
	_check(admitted_outline_bytes == uncached_outline_bytes
		and int(admitted_outline_stream.get("resident_charge_bytes", 0))
		== germany_package_bytes + admitted_outline_bytes
		and int(admitted_outline_stream.get("resident_charge_bytes", 0)) <= normal_outline_budget_bytes
		and int(admitted_outline_stream.get("cache_high_water_bytes", 0)) <= normal_outline_budget_bytes,
		"the same outline is admitted once the budget has room for package and RAM/VRAM charge")
	renderer.set_selected_region("", 5.0)
	resident_after_first_load = int(admitted_outline_stream.get("resident_charge_bytes", 0))
	var warm_return_samples_ms: Array[float] = []
	if portugal_bounds.has_area():
		state = camera.camera_state
		var portugal_position: Vector2 = state.fit_rect.get_center() \
			- portugal_bounds.get_center() * state.base_scale * 5.0
		for return_index in 10:
			_check(camera.restore_view(portugal_position, 5.0),
				"warm-return route %d moves away from Germany" % (return_index + 1))
			await process_frame
			state = camera.camera_state
			berlin_position = state.fit_rect.get_center() - berlin * state.base_scale * 5.0
			var return_started_usec := Time.get_ticks_usec()
			_check(camera.restore_view(berlin_position, 5.0),
				"warm-return route %d returns to Germany" % (return_index + 1))
			warm_return_samples_ms.append(
				float(Time.get_ticks_usec() - return_started_usec) / 1000.0)
			await process_frame
			_check(data.is_adm1_country_loaded("DE")
				and renderer.get_region("DE-ADM1-DE3") != null,
				"warm-return route %d reuses Germany ADM1" % (return_index + 1))
		var stream_after_returns: Dictionary = renderer.get_adm1_stream_diagnostics()
		_check(int(stream_after_returns.get("cache_hits", 0)) >= initial_cache_hits + 10,
			"ten warm returns are served from the ADM1 cache")
		_check(int(stream_after_returns.get("resident_charge_bytes", 0)) == resident_after_first_load
			and int(stream_after_returns.get("cache_high_water_bytes", 0)) <= cache_budget_bytes,
			"repeated camera returns do not grow the resident ADM1 byte charge")
		var return_to_visited_country_ms: float = warm_return_samples_ms.back()
		_check(camera.restore_view(portugal_position, 5.0),
			"moving away makes an unselected package eligible for eviction")
		await process_frame
		renderer.request_visible_adm1_packages(Rect2())
		var pre_eviction_drain_frames := 0
		while (renderer._adm1_worker_active or not renderer._adm1_stage.is_empty()) \
				and pre_eviction_drain_frames < 900:
			await process_frame
			pre_eviction_drain_frames += 1
		var eviction_count_before: int = renderer.get_adm1_stream_diagnostics().get("evictions", 0)
		var germany_package_before_eviction := int(renderer.get_adm1_stream_diagnostics().get(
			"cache_entries", {}).get("DE", {}).get("package_resident_charge_bytes", 0))
		renderer._adm1_cache_budget_bytes = germany_package_before_eviction - 1
		var cache_room_available: bool = renderer._make_adm1_cache_room(1)
		var stream_after_eviction: Dictionary = renderer.get_adm1_stream_diagnostics()
		_check(cache_room_available and not data.is_adm1_country_loaded("DE")
			and renderer.get_region("ADM0-DE") != null
			and int(stream_after_eviction.get("resident_charge_bytes", 0)) <= resident_after_first_load - 1
			and int(stream_after_eviction.get("evictions", 0)) == eviction_count_before + 1,
			"byte-pressure eviction restores clickable ADM0 and records the released charge")
		renderer._adm1_cache_budget_bytes = cache_budget_bytes
		var full_eviction_cycle_count := 0
		for cycle_index in 10:
			if not data.is_adm1_country_loaded("DE"):
				state = camera.camera_state
				berlin_position = state.fit_rect.get_center() - berlin * state.base_scale * 5.0
				_check(camera.restore_view(berlin_position, 5.0),
					"outline eviction cycle %d returns to Germany" % (cycle_index + 1))
				_check(await _wait_for_adm1_country(data, renderer, "DE", 900),
					"outline eviction cycle %d waits for Germany's real readiness" % (cycle_index + 1))
			renderer.set_selected_region("DE-ADM1-DE3", 5.0,
				renderer._get_region_rings("DE-ADM1-DE3"))
			var outline_ref: WeakRef = weakref(germany_outline.get_outline_mesh("DE-ADM1-DE3"))
			var cached_outline: bool = germany_outline.has_cached_region("DE-ADM1-DE3") \
				and germany_outline.get_cached_byte_count("DE-ADM1-DE3") > 0
			renderer.set_selected_region("", 5.0)
			state = camera.camera_state
			var cycle_portugal_position: Vector2 = state.fit_rect.get_center() \
				- portugal_bounds.get_center() * state.base_scale * 5.0
			var left_germany: bool = camera.restore_view(cycle_portugal_position, 5.0)
			await process_frame
			renderer.request_visible_adm1_packages(Rect2())
			var cycle_reservation_drain_frames := 0
			while (renderer._adm1_worker_active or not renderer._adm1_stage.is_empty()) \
					and cycle_reservation_drain_frames < 900:
				await process_frame
				cycle_reservation_drain_frames += 1
			var eviction_count_before_cycle: int = renderer.get_adm1_stream_diagnostics().get(
				"evictions", 0)
			var resident_before_cycle: int = renderer.get_adm1_stream_diagnostics().get(
				"resident_charge_bytes", 0)
			var package_before_cycle := int(renderer.get_adm1_stream_diagnostics().get(
				"cache_entries", {}).get("DE", {}).get("package_resident_charge_bytes", 0))
			renderer._adm1_cache_budget_bytes = package_before_cycle - 1
			var evicted_for_cycle: bool = renderer._make_adm1_cache_room(1)
			var released_outline: bool = not germany_outline.has_cached_region("DE-ADM1-DE3") \
				and germany_outline.get_cached_ring_count("DE-ADM1-DE3") == 0 \
				and germany_outline.get_cached_byte_count("DE-ADM1-DE3") == 0
			var released_country: bool = not data.is_adm1_country_loaded("DE") \
				and renderer.get_region("DE-ADM1-DE3") == null \
				and renderer.get_region("ADM0-DE") != null
			_check(cached_outline and left_germany and evicted_for_cycle
				and released_outline and released_country and outline_ref.get_ref() == null
				and data.get_region_geometry("DE-ADM1-DE3").is_empty()
				and meshes.get_region_mesh_data("DE-ADM1-DE3").is_empty()
				and main.selection_controller._hit_tester.find_region(berlin) == "ADM0-DE"
				and int(renderer.get_adm1_stream_diagnostics().get("evictions", 0))
				== eviction_count_before_cycle + 1,
				"outline eviction cycle %d releases Germany geometry and selection meshes" % (cycle_index + 1))
			if cached_outline and left_germany and evicted_for_cycle \
					and released_outline and released_country:
				full_eviction_cycle_count += 1
			renderer._adm1_cache_budget_bytes = cache_budget_bytes
		_check(full_eviction_cycle_count == 10,
			"ten load, select, deselect, leave and evict cycles release all country geometry")
		state = camera.camera_state
		berlin_position = state.fit_rect.get_center() - berlin * state.base_scale * 20.0
		_check(camera.restore_view(berlin_position, 20.0),
			"Germany request starts before a renderer rebuild")
		var active_germany_wait_frames := 0
		while str(renderer.get_adm1_stream_diagnostics().get("active_country_id", "")) != "DE" \
				and not data.is_adm1_country_loaded("DE") and active_germany_wait_frames < 120:
			await process_frame
			active_germany_wait_frames += 1
		var rebuild_started_during_worker: bool = str(renderer.get_adm1_stream_diagnostics().get(
			"active_country_id", "")) == "DE" and not data.is_adm1_country_loaded("DE")
		var generation_before_rebuild: int = renderer.get_adm1_stream_diagnostics().get(
			"request_generation", 0)
		var first_rebuild_status: Error = renderer.build(data, meshes)
		var second_rebuild_status: Error = renderer.build(data, meshes)
		var rebuild_stream: Dictionary = renderer.get_adm1_stream_diagnostics()
		_check(rebuild_started_during_worker and first_rebuild_status == OK
			and second_rebuild_status == OK
			and int(rebuild_stream.get("request_generation", 0)) > generation_before_rebuild
			and int(rebuild_stream.get("resident_charge_bytes", 0)) == 0
			and not data.is_adm1_country_loaded("DE"),
			"two renderer builds invalidate the active request and reset prior cache accounting")
		_check(camera.restore_view(berlin_position, 20.0),
			"the current detail view is restored after rebuilding the renderer")
		renderer.request_visible_adm1_packages(camera.get_visible_map_rect())
		var stale_after_rebuild := int(renderer.get_adm1_stream_diagnostics().get(
			"stale_results_discarded", 0))
		var stale_rebuild_wait_frames := 0
		while int(renderer.get_adm1_stream_diagnostics().get("stale_results_discarded", 0)) \
				<= stale_after_rebuild and stale_rebuild_wait_frames < 900:
			await process_frame
			stale_rebuild_wait_frames += 1
		var stale_rebuild_stream: Dictionary = renderer.get_adm1_stream_diagnostics()
		_check(int(stale_rebuild_stream.get("stale_results_discarded", 0))
			> stale_after_rebuild and float(stale_rebuild_stream.get("worker_total_ms", -1.0)) == 0.0,
			"the old worker is discarded without charging work to the rebuilt dataset")
		_check(await _wait_for_adm1_country(data, renderer, "DE", 900),
			"Germany reloads after the active-worker rebuild")
		var rebuild_resident_bytes: int = renderer.get_adm1_stream_diagnostics().get(
			"resident_charge_bytes", 0)
		var rebuild_cache_entries: Dictionary = renderer.get_adm1_stream_diagnostics().get(
			"cache_entries", {})
		_check(rebuild_cache_entries.size() == 1 and rebuild_cache_entries.has("DE")
			and rebuild_resident_bytes == int(rebuild_cache_entries.DE.get(
				"package_resident_charge_bytes", 0))
			+ int(rebuild_cache_entries.DE.get("outline_resident_charge_bytes", 0)),
			"rebuilding twice charges the reloaded Germany package once without double billing")
		await _test_resident_rebuild(main, data, meshes, czech_bounds, rebuild_resident_bytes)
		await _test_stream_failure(main, data, czech_bounds)
		var missing_fragment_job: Dictionary = data.create_adm1_stream_job("SK")
		missing_fragment_job["data_directory"] = ProjectSettings.globalize_path(data_directory) \
			.path_join("missing-adm1-test")
		var missing_fragment_result: Dictionary = Adm1StreamWorker.new().read_package(
			missing_fragment_job)
		_check(not missing_fragment_result.get("success", false),
			"offline package loading reports a missing geometry fragment")
		renderer.invalidate_adm1_stream_requests()
		renderer._fail_adm1_package("SK", str(missing_fragment_result.get("error", "missing fragment")))
		_check(data.is_adm1_country_failed("SK") and renderer.get_region("ADM0-SK") != null,
			"a missing offline package keeps its ADM0 fallback available")
		print("EUROPE_ADM1_RUNTIME %s" % JSON.stringify({
			"godot": Engine.get_version_info().string,
			"map_package": data_directory,
			"main_scene_ready_ms": float(scene_ready_usec - startup_started_usec) / 1000.0,
			"first_frame_after_ready_ms": first_frame_after_ready_ms,
			"startup_static_memory_bytes": startup_memory_bytes,
			"startup_static_memory_peak_bytes": startup_memory_peak_bytes,
			"first_adm1_country": "DE",
			"cancelled_request_ms": cancelled_request_ms,
			"first_adm1_request_ms": request_ms,
			"first_adm1_load_wait_ms": first_adm1_load_wait_ms,
			"first_adm1_detail_wait_frames": detail_frames.size(),
			"detail_frame_ms": detail_frames,
			"detail_frame_max_ms": detail_frames.max(),
			"detail_main_ms": request_ms + first_load_diagnostics.stream.main_total_ms - start_stream.main_total_ms,
			"detail_worker_ms": first_load_diagnostics.stream.worker_total_ms - start_stream.worker_total_ms,
			"full_eviction_cycles": full_eviction_cycle_count,
			"rebuild_resident_bytes": rebuild_resident_bytes,
			"outline_bytes": germany_outline_bytes,
			"static_memory_after_first_adm1_bytes": memory_after_first_load_bytes,
			"return_country": "DE",
			"return_to_visited_country_ms": return_to_visited_country_ms,
			"warm_return_samples_ms": warm_return_samples_ms,
			"warm_return_count": warm_return_samples_ms.size(),
			"stream_diagnostics_after_returns": stream_after_returns,
			"max_main_thread_slice_ms": max_main_thread_slice_ms,
			"adm1_load_diagnostics": first_load_diagnostics,
			"stream_diagnostics_after_eviction": stream_after_eviction,
			"simulation_steps_compared": simulation_steps_compared,
			"moving_camera_matches_stationary_simulation": simulation_snapshot_after_load
				== comparison_engine.export_save_state(),
			"save_snapshot_during_load_matches_after": save_during_return_load
				== simulation_snapshot_after_load
				and clock_save_during_return_load == clock.export_save_state(),
			"static_memory_after_return_bytes": OS.get_static_memory_usage(),
		}))

	# Restart the campaign while Germany is still being read. The new scene
	# replays the same decisions at its unchanged initial camera position.
	renderer.request_visible_adm1_packages(Rect2())
	_check(renderer._unload_adm1_country("DE"), "evict loaded Germany before campaign restart")
	_check(not data.is_adm1_country_loaded("DE")
		and renderer.get_region("ADM0-DE") != null
		and main.selection_controller.get_hit_tester().get_region_rings("DE-ADM1-DE3").is_empty()
		and main.selection_controller.get_hit_tester().find_region(berlin) == "ADM0-DE",
		"Germany unload restores the ADM0 hit-test fallback and releases ADM1 hit-test geometry")
	_check_render_layer_order(renderer, main, "ADM0-DE", "after actual Germany ADM1 unload")
	renderer.request_visible_adm1_packages(Rect2(berlin, Vector2(5, 5)))
	await process_frame
	_check(renderer._adm1_worker_active and renderer._adm1_worker_country_id == "DE",
		"campaign restart begins during an active Germany request")
	main.free()
	await process_frame
	await _test_stationary_restart(data_directory, save_during_load, command,
		simulation_steps_compared, save_after_comparison_steps)
	_finish()


func _test_resident_rebuild(main, data, meshes, czech_bounds: Rect2, expected_bytes: int) -> void:
	var renderer = main.renderer
	renderer.set_lod_zoom(20.0)
	renderer.request_visible_adm1_packages(czech_bounds)
	for frame in 900:
		if not renderer._adm1_stage.is_empty() or data.is_adm1_country_failed("CZ"):
			break
		await process_frame
	var staging: Node = renderer._adm1_stage.get("container")
	var hit_tester = main.selection_controller.get_hit_tester()
	_check(is_instance_valid(staging) and data.is_adm1_country_loaded("DE"),
		"resident Germany and staged Czechia coexist before rebuild")
	_check(not hit_tester.get_region_rings("DE-ADM1-DE3").is_empty(),
		"resident Berlin still has hit-test geometry before rebuild")
	var status: Error = renderer.build(data, meshes)
	var reset: Dictionary = renderer.get_adm1_stream_diagnostics()
	_check(status == OK and not is_instance_valid(staging) and renderer._adm1_stage.is_empty()
		and reset.cache_entries.is_empty() and reset.queue_depth == 0
		and reset.cache_high_water_bytes == 0 and reset.resident_charge_bytes == 0
		and reset.desired_country_ids.is_empty() and renderer._adm1_stream_signature.is_empty()
		and not data.is_adm1_country_loaded("DE") and not meshes.is_adm1_country_loaded("DE"),
		"build frees staging and resident data, queue, signature and counters")
	_check(hit_tester.get_region_rings("DE-ADM1-DE3").is_empty(),
		"renderer rebuild releases Berlin's copied hit-test geometry")
	renderer.set_lod_zoom(20.0)
	renderer.request_visible_adm1_packages(Rect2(2759, 2663, 5, 5))
	var loaded := await _wait_for_adm1_country(data, renderer, "DE", 900)
	var reloaded: Dictionary = renderer.get_adm1_stream_diagnostics()
	_check(loaded and reloaded.cache_entries.keys() == ["DE"]
		and reloaded.resident_charge_bytes == expected_bytes and expected_bytes > 0,
		"reloading resident Germany after build charges exactly the original byte count")


func _test_stream_failure(main, data, czech_bounds: Rect2) -> void:
	var renderer = main.renderer
	var anchor: Vector2 = renderer.get_region("ADM0-CZ").get_interior_anchor()
	var audit: Dictionary = data._adm1_geometry_resources.CZ.reconciliation.after_reconciliation
	audit.coverage_valid = false
	renderer.request_visible_adm1_packages(czech_bounds)
	var loaded := await _wait_for_adm1_country(data, renderer, "CZ", 900)
	audit.coverage_valid = true
	main.camera.click_requested.emit(main.camera.map_to_screen(anchor))
	_check(not loaded and data.is_adm1_country_failed("CZ")
		and renderer.get_region("ADM0-CZ") != null
		and not renderer.get_adm1_stream_diagnostics().cache_entries.has("CZ")
		and main.selection_controller.get_selected_region_id() == "ADM0-CZ",
		"rejected coverage in a live worker preserves rendered and selectable Czech ADM0")


func _test_stationary_restart(directory: String, initial: Dictionary, command: Dictionary,
		steps: int, expected: Dictionary) -> void:
	var restarted: Control = MainScene.instantiate()
	restarted.set("data_directory", directory)
	root.add_child(restarted)
	for frame in 900:
		if restarted.is_campaign_ready():
			break
		await process_frame
	if not restarted.is_campaign_ready():
		_fail("restart creates a ready campaign")
		restarted.free()
		return
	var initial_view: Dictionary = restarted._capture_view_state()
	var stream: Dictionary = restarted.renderer.get_adm1_stream_diagnostics()
	var engine = restarted.simulation_engine
	_check(stream.cache_entries.is_empty() and stream.resident_charge_bytes == 0
		and stream.queue_depth == 0 and not restarted._map_data.is_adm1_country_failed("CZ")
		and engine.restore_save_state(initial) == OK,
		"restarted campaign has no previous cache, failures or pending work and restores the same seed")
	var matched: bool = engine.execute_command(command.duplicate(true)).success
	for step in steps:
		if not engine.step().success:
			matched = false
		await process_frame
	_check(matched and initial_view == restarted._capture_view_state()
		and engine.export_save_state() == expected,
		"stationary campaign reproduces the complete moving-camera save after restart")
	restarted.free()
	await process_frame


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		_fail(message)


func _test_duplicate_request_with_budget_block(main, data, renderer, camera) -> void:
	var visible_rect: Rect2 = camera.get_visible_map_rect()
	var initial_state: Dictionary = renderer.get_adm1_stream_diagnostics()
	var active_id := str(initial_state.get("active_country_id", ""))
	var blocked_id := ""
	for queued_id_value in initial_state.get("queued_country_ids", []):
		var queued_id := str(queued_id_value)
		if queued_id != active_id:
			blocked_id = queued_id
			break
	_check(renderer._adm1_worker_active and not active_id.is_empty() and not blocked_id.is_empty()
		and initial_state.get("desired_country_ids", []).has(blocked_id),
		"combined viewport keeps one ADM1 worker active while another country can be budget blocked")
	if blocked_id.is_empty():
		return
	renderer._adm1_stream_queue.erase(blocked_id)
	renderer._adm1_queued_country_ids.erase(blocked_id)
	renderer._adm1_budget_blocked_country_ids[blocked_id] = true
	var generation_before := int(renderer.get_adm1_stream_diagnostics().get("request_generation", 0))
	renderer.request_visible_adm1_packages(visible_rect)
	var duplicate_state: Dictionary = renderer.get_adm1_stream_diagnostics()
	_check(int(duplicate_state.get("request_generation", -1)) == generation_before
		and renderer._adm1_worker_active
		and str(duplicate_state.get("active_country_id", "")) == active_id
		and duplicate_state.get("budget_blocked_country_ids", []).has(blocked_id),
		"identical requests preserve the active worker, generation and another country's memory block")
	var original_budget := int(duplicate_state.get("cache_budget_bytes", 0))
	renderer._adm1_cache_budget_bytes = original_budget + 1
	var retry_state: Dictionary = renderer.get_adm1_stream_diagnostics()
	_check(not retry_state.get("budget_blocked_country_ids", []).has(blocked_id)
		and retry_state.get("queued_country_ids", []).has(blocked_id),
		"released memory budget retries the blocked country without changing the viewport")
	renderer._adm1_cache_budget_bytes = original_budget
	renderer._adm1_stream_queue.erase(blocked_id)
	renderer._adm1_queued_country_ids.erase(blocked_id)
	renderer._adm1_budget_blocked_country_ids.erase(blocked_id)


func _test_invalid_stream_packages(data, data_directory: String, renderer, main: Control) -> void:
	var worker := Adm1StreamWorker.new()
	var coverage_job: Dictionary = data.create_adm1_stream_job("DE")
	coverage_job.resource.reconciliation.after_reconciliation.coverage_valid = false
	var coverage_result: Dictionary = worker.read_package(coverage_job)
	_check(not coverage_result.get("success", false)
		and str(coverage_result.get("error", "")).contains("reconciliation audit failed"),
		"background worker rejects coverage_valid=false using the shared audit rules")
	var difference_job: Dictionary = data.create_adm1_stream_job("DE")
	difference_job.resource.reconciliation.after_reconciliation.symmetric_difference_m2 = 0.11
	var difference_result: Dictionary = worker.read_package(difference_job)
	_check(not difference_result.get("success", false)
		and str(difference_result.get("error", "")).contains("reconciliation audit failed"),
		"background worker rejects symmetric difference above the shared limit")
	var hausdorff_job: Dictionary = data.create_adm1_stream_job("DE")
	hausdorff_job.resource.reconciliation.after_reconciliation.boundary_hausdorff_m = 125.01
	var hausdorff_result: Dictionary = worker.read_package(hausdorff_job)
	_check(not hausdorff_result.get("success", false)
		and str(hausdorff_result.get("error", "")).contains("reconciliation audit failed"),
		"background worker rejects Hausdorff deviation above the shared limit")
	var identity_job: Dictionary = data.create_adm1_stream_job("DE")
	identity_job.resource["identity_dataset_ids"] = ["unexpected-dataset"]
	var identity_result: Dictionary = worker.read_package(identity_job)
	_check(not identity_result.get("success", false)
		and str(identity_result.get("error", "")).contains("header or region index is invalid"),
		"background worker rejects a mismatched identity_dataset_id")
	var fixture_root := "user://adm1-invalid-geometry-%d" % Time.get_ticks_usec()
	var fixture_directory := ProjectSettings.globalize_path(fixture_root)
	var fixture_geometry_path := fixture_directory.path_join("adm1_geometry/DE.json")
	var source_geometry_path := ProjectSettings.globalize_path(data_directory).path_join(
		"adm1_geometry/DE.json")
	var source_file := FileAccess.open(source_geometry_path, FileAccess.READ)
	var geometry_root: Variant = JSON.parse_string(source_file.get_as_text()) \
		if source_file != null else null
	var malformed_geometry_ready: bool = geometry_root is Dictionary \
		and geometry_root.get("regions") is Array and not geometry_root.regions.is_empty()
	_check(malformed_geometry_ready, "read the source geometry for malformed package fixtures")
	if malformed_geometry_ready:
		DirAccess.make_dir_recursive_absolute(fixture_geometry_path.get_base_dir())
		var dataset: String = geometry_root.identity_dataset_id
		geometry_root.identity_dataset_id = "unexpected-dataset"
		_check_invalid_geometry(data, geometry_root, fixture_geometry_path,
			"header or region index is invalid", "mismatched header with intact region identities")
		geometry_root.identity_dataset_id = dataset
		var row: Dictionary = geometry_root.regions[0]
		var row_dataset: String = row.identity_dataset_id
		row.identity_dataset_id = "unexpected-dataset"
		_check_invalid_geometry(data, geometry_root, fixture_geometry_path,
			"region geometry or identity is invalid", "mismatched region with intact header")
		row.identity_dataset_id = row_dataset
		row.polygons[0].exterior.pop_back()
		_check_invalid_geometry(data, geometry_root, fixture_geometry_path,
			"region geometry or identity is invalid", "unclosed exterior ring")
	var cleanup_file := DirAccess.remove_absolute(fixture_geometry_path)
	if cleanup_file == OK:
		DirAccess.remove_absolute(fixture_geometry_path.get_base_dir())
		DirAccess.remove_absolute(fixture_directory)
	_check(renderer.get_region("ADM0-DE") != null and not data.is_adm1_country_loaded("DE"),
		"rejected Germany geometry leaves ADM0 rendered and available for selection")
	_check_render_layer_order(renderer, main, "ADM0-DE", "after Germany ADM1 unload")
	renderer.set_selected_region("ADM0-DE", 1.0)
	_check(str(renderer.get("_selected_id")) == "ADM0-DE",
		"rejected Germany geometry keeps ADM0 selection available")
	renderer.set_selected_region("", 1.0)


func _check_invalid_geometry(data, geometry: Dictionary, path: String, expected_error: String,
		description: String) -> void:
	var fixture := FileAccess.open(path, FileAccess.WRITE)
	if fixture == null:
		_fail("write malformed Germany package")
		return
	fixture.store_string(JSON.stringify(geometry, "", false, true))
	fixture.close()
	var job: Dictionary = data.create_adm1_stream_job("DE")
	job.data_directory = path.get_base_dir().get_base_dir()
	job.resource.geometry_sha256 = FileAccess.get_sha256(path)
	var result: Dictionary = Adm1StreamWorker.new().read_package(job)
	_check(not result.success and result.error.contains(expected_error),
		"background worker rejects checksum-valid package with " + description)


func _check_render_layer_order(renderer, main: Control, land_region_id: String,
		phase: String) -> void:
	var land = renderer.get_region(land_region_id)
	var water = renderer.get("_water_hydrography_layer")
	var borders = renderer.get("_administrative_borders")
	var selection = renderer.get_selection_overlay()
	var labels = main.get("map_label_layer")
	_check(land != null and water != null and borders != null and selection != null and labels != null
		and land.z_index < water.z_index and water.z_index < borders.z_index
		and borders.z_index < selection.z_index and selection.z_index < labels.z_index,
		"stable land, hydrography, borders, selection and labels order " + phase)


func _fail(message: String) -> void:
	_failures += 1
	printerr("FAIL: " + message)


func _wait_for_adm1_country(data, renderer, country_id: String, max_frames: int) -> bool:
	var waited_frames := 0
	while not data.is_adm1_country_loaded(country_id) and not data.is_adm1_country_failed(country_id) \
			and waited_frames < max_frames:
		await process_frame
		waited_frames += 1
	return data.is_adm1_country_loaded(country_id) and renderer.get_region("ADM0-" + country_id) == null


func _finish() -> void:
	if _failures == 0:
		print("Composite map runtime measurements: PASS")
	else:
		printerr("Composite map runtime measurements: FAIL %d" % _failures)
	quit(1 if _failures > 0 else 0)
