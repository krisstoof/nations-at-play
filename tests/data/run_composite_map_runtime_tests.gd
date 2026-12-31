extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const Adm1StreamWorker = preload("res://scripts/data/adm1_package_stream_worker.gd")
const MapMode = preload("res://scripts/map/modes/map_mode_controller.gd")
const DEFAULT_DATA_DIRECTORY := "res://data/generated/europe-game-5.1.1-prg-2025"

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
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
	_check(camera != null and data != null and renderer != null,
		"main scene exposes camera, map data and renderer")
	if camera == null or data == null or renderer == null:
		main.queue_free()
		_finish()
		return

	_check(not data.is_adm1_country_loaded("DE"), "Germany starts with its ADM1 package unloaded")
	var berlin := Vector2(2759.6840, 2663.9009)
	var state = camera.camera_state
	var berlin_position: Vector2 = state.fit_rect.get_center() - berlin * state.base_scale * 5.0
	var first_load_requested_usec := Time.get_ticks_usec()
	_check(camera.restore_view(berlin_position, 5.0), "first Germany detail view is accepted")
	var first_adm1_request_ms := float(Time.get_ticks_usec() - first_load_requested_usec) / 1000.0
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
	if not data.is_adm1_country_loaded("DE"):
		save_during_load = engine.export_save_state()
		clock_save_during_load = clock.export_save_state()
	_check(not save_during_load.is_empty() and not clock_save_during_load.is_empty(),
		"simulation and clock save snapshots can be captured while a package worker is active")
	camera.click_requested.emit(camera.map_to_screen(berlin))
	_check(main.get("selection_controller").get_selected_region_id() == "ADM0-DE",
		"clicks keep selecting the visible ADM0 fallback while details are pending")
	main.get("selection_controller").get_selection_state().clear()
	var stale_before := int(renderer.get_adm1_stream_diagnostics().get(
		"stale_results_discarded", 0))
	var portugal_bounds: Rect2 = data.get_region_spatial_bounds("ADM0-PT")
	_check(portugal_bounds.has_area(), "Portugal is available as the intervening country view")
	if portugal_bounds.has_area():
		state = camera.camera_state
		var portugal_position: Vector2 = state.fit_rect.get_center() \
			- portugal_bounds.get_center() * state.base_scale * 5.0
		_check(camera.restore_view(portugal_position, 5.0),
			"a rapid country change supersedes the pending Germany request")
	var stale_wait_frames := 0
	while int(renderer.get_adm1_stream_diagnostics().get("stale_results_discarded", 0)) == stale_before \
			and stale_wait_frames < 900:
		await process_frame
		stale_wait_frames += 1
	var stale_results_after_cancel := int(renderer.get_adm1_stream_diagnostics().get(
		"stale_results_discarded", 0))
	_check(stale_results_after_cancel > stale_before,
		"obsolete Germany work is discarded after the camera leaves before completion")
	_check(not data.is_adm1_country_loaded("DE")
		and renderer.get_region("ADM0-DE") != null,
		"a discarded background result leaves the interactive Germany ADM0 fallback intact")
	state = camera.camera_state
	berlin_position = state.fit_rect.get_center() - berlin * state.base_scale * 5.0
	var return_to_load_started_usec := Time.get_ticks_usec()
	_check(camera.restore_view(berlin_position, 5.0),
		"returning to Germany starts a fresh request after stale work is rejected")
	var return_to_load_frames := 0
	while not data.is_adm1_country_loaded("DE") and return_to_load_frames < 900:
		await process_frame
		return_to_load_frames += 1
	var first_adm1_load_wait_ms := float(Time.get_ticks_usec() - return_to_load_started_usec) / 1000.0
	_check(data.is_adm1_country_loaded("DE")
		and renderer.get_region("DE-ADM1-DE3") != null,
		"first Germany detail view loads and renders Berlin ADM1")
	_check(return_to_load_frames > 0,
		"ADM1 readiness completes on later frames after a fresh view request")
	var memory_after_first_load_bytes := OS.get_static_memory_usage()
	var simulation_snapshot_after_load: Dictionary = engine.export_save_state()
	var clock_snapshot_after_load: Dictionary = clock.export_save_state()
	_check(save_during_load == simulation_snapshot_after_load
		and clock_save_during_load == clock_snapshot_after_load,
		"simulation and clock save snapshots stay deterministic while ADM1 is loading")
	var stream_after_first_load: Dictionary = renderer.get_adm1_stream_diagnostics()
	var initial_cache_hits := int(stream_after_first_load.get("cache_hits", 0))
	var resident_after_first_load := int(stream_after_first_load.get("resident_charge_bytes", 0))
	var cache_budget_bytes := int(stream_after_first_load.get("cache_budget_bytes", 0))
	var max_main_thread_slice_ms := float(stream_after_first_load.get(
		"max_main_thread_slice_ms", INF))
	var first_load_diagnostics: Dictionary = renderer.get_last_adm1_load_diagnostics()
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
		var eviction_count_before: int = stream_after_returns.get("evictions", 0)
		_check(camera.restore_view(portugal_position, 5.0),
			"moving away makes an unselected package eligible for eviction")
		await process_frame
		renderer._adm1_cache_budget_bytes = resident_after_first_load - 1
		var cache_room_available: bool = renderer._make_adm1_cache_room(1)
		var stream_after_eviction: Dictionary = renderer.get_adm1_stream_diagnostics()
		_check(cache_room_available and not data.is_adm1_country_loaded("DE")
			and renderer.get_region("ADM0-DE") != null
			and int(stream_after_eviction.get("resident_charge_bytes", 0)) <= resident_after_first_load - 1
			and int(stream_after_eviction.get("evictions", 0)) == eviction_count_before + 1,
			"byte-pressure eviction restores clickable ADM0 and records the released charge")
		var missing_fragment_job: Dictionary = data.create_adm1_stream_job("CZ")
		missing_fragment_job["data_directory"] = ProjectSettings.globalize_path(data_directory) \
			.path_join("missing-adm1-test")
		var missing_fragment_result: Dictionary = Adm1StreamWorker.new().read_package(
			missing_fragment_job)
		_check(not missing_fragment_result.get("success", false),
			"offline package loading reports a missing geometry fragment")
		renderer.invalidate_adm1_stream_requests()
		renderer._fail_adm1_package("CZ", str(missing_fragment_result.get("error", "missing fragment")))
		_check(data.is_adm1_country_failed("CZ") and renderer.get_region("ADM0-CZ") != null,
			"a missing offline package keeps its ADM0 fallback available")
		print("EUROPE_ADM1_RUNTIME %s" % JSON.stringify({
			"godot": Engine.get_version_info().string,
			"map_package": data_directory,
			"main_scene_ready_ms": float(scene_ready_usec - startup_started_usec) / 1000.0,
			"first_frame_after_ready_ms": first_frame_after_ready_ms,
			"startup_static_memory_bytes": startup_memory_bytes,
			"startup_static_memory_peak_bytes": startup_memory_peak_bytes,
			"first_adm1_country": "DE",
			"first_adm1_request_ms": first_adm1_request_ms,
			"first_adm1_load_wait_ms": first_adm1_load_wait_ms,
			"first_adm1_detail_wait_frames": return_to_load_frames,
			"static_memory_after_first_adm1_bytes": memory_after_first_load_bytes,
			"return_country": "DE",
			"return_to_visited_country_ms": return_to_visited_country_ms,
			"warm_return_samples_ms": warm_return_samples_ms,
			"warm_return_count": warm_return_samples_ms.size(),
			"stream_diagnostics_after_returns": stream_after_returns,
			"max_main_thread_slice_ms": max_main_thread_slice_ms,
			"adm1_load_diagnostics": renderer.get_last_adm1_load_diagnostics(),
			"stream_diagnostics_after_eviction": stream_after_eviction,
			"save_snapshot_during_load_matches_after": save_during_load == simulation_snapshot_after_load
				and clock_save_during_load == clock_snapshot_after_load,
			"static_memory_after_return_bytes": OS.get_static_memory_usage(),
		}))

	main.queue_free()
	await process_frame
	_finish()


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		_fail(message)


func _fail(message: String) -> void:
	_failures += 1
	printerr("FAIL: " + message)


func _finish() -> void:
	if _failures == 0:
		print("Composite map runtime measurements: PASS")
	else:
		printerr("Composite map runtime measurements: FAIL %d" % _failures)
	quit(1 if _failures > 0 else 0)
