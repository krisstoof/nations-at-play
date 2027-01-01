extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const MapModeControllerScript = preload("res://scripts/map/modes/map_mode_controller.gd")
const DEFAULT_DATA_DIRECTORY := "res://data/generated/europe-game-5.1.1-prg-2025"
const DEFAULT_DURATION_MS := 30000
const WARMUP_FRAMES := 180
const STABILIZATION_FRAMES := 60
const CLOCK_SPEED_LEVEL := 1
const RENDER_SERVER_SAMPLE_INTERVAL := 10
const PROFILE_SCENARIOS := ["static", "route-static", "pan", "zoom", "wheel", "select", "panels", "comparison-refresh"]

var _main: Node
var _camera: Node
var _renderer: Node
var _label_layer: Node
var _comparison_panel: Node
var _output: FileAccess
var _settings := {}
var _frame_index := 0
var _last_wheel_phase := -1
var _pan_offset := Vector2.ZERO
var _motion_center := Vector2.ZERO
var _label_callback_samples: Array[float] = []
var _label_callback_started_usec := 0
var _label_callback_active := false
var _scenario_action_samples: Array[float] = []
var _selection_stage_samples := {}
var _selection_overlay_build_count := 0
var _selection_overlay_vertex_count := 0
var _selection_overlay_new_vertices_max := 0
var _countries: Array[String] = ["DE", "FR", "PL", "ES", "IT", "UA"]
var _engine_snapshot: Dictionary = {}
var _clock_snapshot: Dictionary = {}
var _last_panel_action_kind := ""
var _map_load_ms := 0.0
var _detail_trace := {}
var _route_manifest: Dictionary = {}
var _route_waypoints_by_id: Dictionary = {}
var _ui_counter_entries: Array[Dictionary] = []
var _startup_scene_instantiate_ms := 0.0
var _startup_first_interactive_frame_ms := 0.0
var _startup_profile_timings: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_settings = _parse_arguments(OS.get_cmdline_user_args())
	if not str(_settings.get("argument_error", "")).is_empty():
		printerr("ADM0 runtime profile arguments are invalid: ", _settings.argument_error)
		quit(2)
		return
	if DisplayServer.get_name() == "headless":
		printerr("ADM0 runtime profile requires the graphical Godot renderer")
		quit(1)
		return
	var viewport_size := Vector2i(int(_settings.width), int(_settings.height))
	DisplayServer.window_set_size(viewport_size)
	var data_directory := str(_settings.data)
	var startup_started := Time.get_ticks_usec()
	var scene_instantiate_started_usec := Time.get_ticks_usec()
	_main = MainScene.instantiate()
	_startup_scene_instantiate_ms = float(Time.get_ticks_usec() - scene_instantiate_started_usec) / 1000.0
	if _main.has_method("set"):
		_main.set("data_directory", data_directory)
	root.add_child(_main)
	var startup_frames := 0
	while not bool(_main.get("_data_initialized")) and startup_frames < 900:
		await RenderingServer.frame_post_draw
		startup_frames += 1
	if not bool(_main.get("_data_initialized")):
		printerr("ADM0 runtime profile could not initialize map data: ", data_directory)
		_main.queue_free()
		quit(1)
		return
	_map_load_ms = float(Time.get_ticks_usec() - startup_started) / 1000.0
	var first_interactive_frame_started_usec := Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	_startup_first_interactive_frame_ms = \
		float(Time.get_ticks_usec() - first_interactive_frame_started_usec) / 1000.0
	if _main.has_method("get_startup_profile_diagnostics"):
		_startup_profile_timings = _main.call("get_startup_profile_diagnostics")
	var startup_static_memory_peak_bytes := OS.get_static_memory_peak_usage()
	_camera = _main.get("camera")
	_renderer = _main.get("renderer")
	_renderer.terrain_relief.set_enabled(str(_settings.relief) == "on")
	_label_layer = _main.get("map_label_layer")
	_comparison_panel = _main.get("_region_comparison_panel")
	_build_ui_counter_cache()
	if _camera == null or _renderer == null:
		printerr("ADM0 runtime profile could not find the camera or renderer")
		_main.queue_free()
		quit(1)
		return
	_motion_center = _renderer.get_map_bounds().get_center()
	if str(_settings.suite) == "label-motion" and _label_layer != null:
		var definitions: Dictionary = _label_layer.get("_definitions_by_id")
		var poland: Array = definitions.get("PL:country", {}).get("map_position", [])
		if poland.size() == 2:
			_motion_center = Vector2(poland[0], poland[1])
	var file_path := str(_settings.output)
	_output = FileAccess.open(file_path, FileAccess.WRITE)
	if _output == null:
		printerr("ADM0 runtime profile could not open output: ", file_path,
			" error=", FileAccess.get_open_error())
		_main.queue_free()
		quit(1)
		return
	var viewport_rid: RID = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport_rid, true)
	var engine: Variant = _main.get("simulation_engine")
	var runner: Variant = _main.get("simulation_runner")
	if engine != null and runner != null:
		engine.set_performance_diagnostics_enabled(true)
		engine.reset_performance_diagnostics()
		var clock: Variant = runner.get("clock")
		_engine_snapshot = engine.export_save_state()
		_clock_snapshot = clock.export_save_state()
		if _renderer.has_method("get_region_ids"):
			for id in _renderer.get_region_ids():
				if str(id).begins_with("ADM0-"):
					_countries.append(str(id).trim_prefix("ADM0-"))
		_countries = _unique_strings(_countries)
	if str(_settings.suite) == "route":
		_route_manifest = _load_route_manifest(str(_settings.route_manifest))
		if _route_manifest.is_empty():
			_output.close()
			_main.queue_free()
			quit(1)
			return
	var cases := _build_cases(str(_settings.suite))
	if cases.is_empty():
		printerr("ADM0 profile suite produced no measurement cases")
		_output.close()
		_main.queue_free()
		quit(1)
		return
	print("ADM0_PROFILE_CONFIG %s" % JSON.stringify({
		"revision": _settings.revision,
		"data": data_directory,
		"viewport": viewport_size,
		"screen": DisplayServer.screen_get_size(),
		"adapter": RenderingServer.get_video_adapter_name(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"cpu": OS.get_processor_name(),
		"logical_processors": OS.get_processor_count(),
		"suite": _settings.suite,
		"cases": cases.size(),
		"warmup_frames": WARMUP_FRAMES,
		"stabilization_frames": STABILIZATION_FRAMES,
		"map_load_ms": _map_load_ms,
		"scene_instantiate_ms": _startup_scene_instantiate_ms,
		"first_interactive_frame_after_map_ready_ms": _startup_first_interactive_frame_ms,
		"startup_profile_timings": _startup_profile_timings,
		"startup_static_memory_peak_bytes": startup_static_memory_peak_bytes,
		"startup_ms": float(Time.get_ticks_usec() - startup_started) / 1000.0,
		"label_cache_build_ms": float(_label_layer.get("_country_placement_build_usec")) / 1000.0 \
			if _label_layer != null else 0.0,
		"label_geometry_checks": int(_label_layer.get("_geometry_check_count")) if _label_layer != null else 0,
		"vsync_mode": DisplayServer.window_get_vsync_mode(),
		"window_focused": DisplayServer.window_is_focused()
	}))
	var measured_summaries: Array[Dictionary] = []
	for case_index in cases.size():
		var test_case: Dictionary = cases[case_index]
		for key in test_case:
			_settings[key] = test_case[key]
		var case_viewport := Vector2i(int(_settings.width), int(_settings.height))
		DisplayServer.window_set_size(case_viewport)
		for _frame in 12:
			await RenderingServer.frame_post_draw
		print("ADM0_PROFILE_CASE %d/%d %s" % [case_index + 1, cases.size(),
			JSON.stringify(test_case)])
		var route_metrics := {}
		if str(_settings.suite) == "route":
			var requested_map_mode := int(test_case.get("map_mode",
				MapModeControllerScript.Mode.ADMINISTRATIVE))
			var map_mode_apply_ms := _apply_profile_map_mode(requested_map_mode)
			if map_mode_apply_ms < 0.0:
				printerr("ADM0 profile could not apply map mode: ", requested_map_mode)
				_output.close()
				_main.queue_free()
				quit(1)
				return
			var from_view_value: Variant = _route_waypoints_by_id.get(str(test_case.from_view), {})
			var from_view: Dictionary = {}
			if from_view_value is Dictionary:
				from_view = from_view_value.duplicate(true)
			from_view["camera_center_easting_m"] = test_case.get(
				"from_camera_center_easting_m", from_view.get("projected_easting_m", 0.0))
			from_view["camera_center_northing_m"] = test_case.get(
				"from_camera_center_northing_m", from_view.get("projected_northing_m", 0.0))
			var from_view_setup_sync_ms := 0.0
			var adm1_pre_transition_diagnostics: Dictionary = {}
			if _renderer.has_method("reset_adm1_load_diagnostics"):
				_renderer.reset_adm1_load_diagnostics()
			var from_view_setup_started_usec := Time.get_ticks_usec()
			await _reset_case(float(from_view.get("zoom", _settings.zoom)),
				str(_settings.labels) != "off", str(_settings.country_labels) != "off",
				str(_settings.geometry), "paused", from_view)
			from_view_setup_sync_ms = float(Time.get_ticks_usec() - from_view_setup_started_usec) / 1000.0
			if _renderer.has_method("get_last_adm1_load_diagnostics"):
				adm1_pre_transition_diagnostics = _renderer.get_last_adm1_load_diagnostics()
			route_metrics = await _apply_route_transition(test_case)
			route_metrics["from_view_setup_sync_ms"] = from_view_setup_sync_ms
			route_metrics["adm1_pre_transition_diagnostics"] = adm1_pre_transition_diagnostics
			route_metrics["map_mode"] = requested_map_mode
			route_metrics["map_mode_apply_ms"] = map_mode_apply_ms
			if str(test_case.scenario) in ["pan", "zoom", "wheel"]:
				_motion_center = _route_map_center(test_case)
			if str(_settings.game_time) == "running":
				_clock_set_paused(false)
		else:
			await _reset_case(float(_settings.zoom), str(_settings.labels) != "off",
				str(_settings.country_labels) != "off", str(_settings.geometry), str(_settings.game_time))
		var engine_for_case: Variant = _main.get("simulation_engine")
		if engine_for_case != null and engine_for_case.has_method("reset_performance_diagnostics"):
			engine_for_case.reset_performance_diagnostics()
		var summary := await _measure_scenario(str(test_case.get("scenario", _settings.profile_scenario)),
			int(test_case.get("duration_ms", _settings.duration_ms)))
		if not _detail_trace.is_empty():
			_finish_detail_trace(route_metrics)
		summary.merge(route_metrics, true)
		summary["measurement_phase"] = "stabilized"
		summary["startup_scene_instantiate_ms"] = _startup_scene_instantiate_ms
		summary["startup_map_ready_ms"] = _map_load_ms
		summary["startup_first_interactive_frame_ms"] = _startup_first_interactive_frame_ms
		summary["startup_data_file_io_ms"] = float(_startup_profile_timings.get("data_file_io_ms", 0.0))
		summary["startup_json_parse_ms"] = float(_startup_profile_timings.get("json_parse_ms", 0.0))
		summary["startup_mesh_buffer_decode_ms"] = float(
			_startup_profile_timings.get("mesh_buffer_decode_ms", 0.0))
		summary["startup_scene_build_ms"] = float(_startup_profile_timings.get("scene_build_ms", 0.0))
		summary["startup_map_renderer_build_ms"] = float(
			_startup_profile_timings.get("map_renderer_build_ms", 0.0))
		summary["startup_runtime_triangulation_ms"] = float(
			_startup_profile_timings.get("runtime_triangulation_ms", 0.0))
		summary["startup_static_memory_peak_bytes"] = startup_static_memory_peak_bytes
		summary["relief"] = _settings.relief
		summary["relief_spacing_m"] = _renderer.terrain_relief.get_active_spacing()
		measured_summaries.append(summary)
	var map_package_identity := _build_map_package_identity(data_directory)
	for summary in measured_summaries:
		summary.merge(map_package_identity, true)
		_output.store_line(JSON.stringify(summary))
		_output.flush()
		print("ADM0_PROFILE_RESULT %s" % JSON.stringify(summary))
	RenderingServer.viewport_set_measure_render_time(viewport_rid, false)
	if not str(_settings.capture).is_empty():
		var capture_error: Error = root.get_viewport().get_texture().get_image().save_png(
			str(_settings.capture))
		if capture_error != OK:
			printerr("ADM0_PROFILE_CAPTURE_FAILED ", capture_error, " path=", _settings.capture)
	_clock_set_paused(true)
	_main.queue_free()
	await RenderingServer.frame_post_draw
	_output.close()
	quit(0)


func _build_map_package_identity(data_directory: String) -> Dictionary:
	var map_data: Variant = _main.get("_map_data") if _main != null else null
	var metadata: Dictionary = map_data.get_metadata() if map_data != null else {}
	var mesh_path := data_directory.path_join("map_meshes.json")
	var context_path := data_directory.path_join("map_context_meshes.json")
	var label_path := data_directory.path_join("map_labels.json")
	var adm1_index_path := data_directory.path_join("adm1_geometry_index.json")
	var adm1_index := _read_json_dictionary(adm1_index_path)
	var geometry_paths: Array[String] = []
	var mesh_paths: Array[String] = []
	for country_value in adm1_index.get("countries", []):
		if not country_value is Dictionary:
			continue
		geometry_paths.append(str(country_value.get("geometry_file", "")))
		mesh_paths.append(str(country_value.get("mesh_file", "")))
	var identity := {
		"map_dataset_id": str(metadata.get("composite_dataset_id", metadata.get("dataset_id", ""))),
		"map_geometry_sha256": str(metadata.get("source_geometry_sha256", "")),
		"map_mesh_package_sha256": FileAccess.get_sha256(mesh_path) \
			if FileAccess.file_exists(mesh_path) else "",
		"map_context_package_sha256": FileAccess.get_sha256(context_path) \
			if FileAccess.file_exists(context_path) else "",
		"map_label_package_sha256": FileAccess.get_sha256(label_path) \
			if FileAccess.file_exists(label_path) else ""
	}


	if FileAccess.file_exists(adm1_index_path):
		identity["map_adm1_index_sha256"] = FileAccess.get_sha256(adm1_index_path)
	else:
		identity["map_adm1_index_sha256"] = "missing-index"
	identity["map_adm1_geometry_bundle_sha256"] = _bundle_sha256(data_directory, geometry_paths)
	identity["map_adm1_mesh_bundle_sha256"] = _bundle_sha256(data_directory, mesh_paths)
	return identity


func _read_json_dictionary(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _bundle_sha256(data_directory: String, relative_paths: Array[String]) -> String:
	var paths := relative_paths.duplicate()
	paths.sort()
	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	for relative_path: String in paths:
		var safe_path: bool = not relative_path.is_empty() and not relative_path.contains("..") and not relative_path.contains("\\") and not relative_path.begins_with("/")
		var path := data_directory.path_join(relative_path) if safe_path else ""
		var digest := "invalid-or-missing"
		if safe_path and FileAccess.file_exists(path):
			digest = FileAccess.get_sha256(path)
		hasher.update((relative_path + "=" + digest + "|").to_utf8_buffer())
	return hasher.finish().hex_encode()


static func _parse_arguments(arguments: PackedStringArray) -> Dictionary:
	var result := {
		"revision": "working",
		"data": DEFAULT_DATA_DIRECTORY,
		"output": "res://artifacts/pr-120-country-map-lod/adm0-runtime-profile.jsonl",
		"profile_scenario": "static",
		"zoom": 1.0,
		"width": 1600,
		"height": 900,
		"duration_ms": DEFAULT_DURATION_MS,
		"labels": "on",
		"labels_overridden": false,
		"country_labels": "on",
		"label_visuals": "on",
		"geometry": "runtime",
		"game_time": "paused",
		"clock_speed": CLOCK_SPEED_LEVEL,
		"suite": "single",
		"route_manifest": "res://artifacts/pr-28-map-performance/map-route.json",
		"route_repeats": 0,
		"route_duration_ms": 0,
		"route_width_px": 0,
		"relief": "on",
		"layer_state": "baseline",
		"selection_probe": "off",
		"panel_state": "closed",
		"capture": "",
	}
	for argument in arguments:
		var key_value := argument.trim_prefix("--").split("=", false, 1)
		if key_value.size() != 2:
			continue
		var key := key_value[0]
		if key == "scenario":
			key = "profile_scenario"
		if not result.has(key):
			continue
		var value := key_value[1]
		if key == "labels":
			result.labels_overridden = true
		if key in ["zoom"]:
			result[key] = value.to_float()
		elif key in ["width", "height", "duration_ms", "clock_speed", "route_repeats",
				"route_duration_ms", "route_width_px"]:
			result[key] = value.to_int()
		else:
			result[key] = value
	if not PROFILE_SCENARIOS.has(str(result.profile_scenario)):
		result["argument_error"] = "unsupported --scenario=%s" % result.profile_scenario
	return result


func _build_cases(suite: String) -> Array[Dictionary]:
	if suite == "single":
		return [{"scenario": _settings.profile_scenario, "zoom": _settings.zoom,
			"width": _settings.width, "height": _settings.height,
			"duration_ms": _settings.duration_ms, "labels": _settings.labels,
			"geometry": _settings.geometry, "game_time": _settings.game_time}]
	var resolutions := [Vector2i(1600, 900), Vector2i(1920, 1080)]
	var zooms := [1.0, 1.2, 1.5, 2.0, 3.0]
	var scenarios := ["static", "pan", "zoom", "select", "panels"]
	var cases: Array[Dictionary] = []
	if suite == "route":
		var metadata: Dictionary = _main.get("_map_data").get_metadata()
		if str(metadata.get("projected_crs", "")) != str(_route_manifest.get("projected_crs", "")):
			printerr("Route CRS does not match loaded map data: manifest=",
				_route_manifest.get("projected_crs"), " loaded=", metadata.get("projected_crs"))
			return cases
		for waypoint_value in _route_manifest.get("waypoints", []):
			if waypoint_value is Dictionary:
				_route_waypoints_by_id[str(waypoint_value.get("id", ""))] = waypoint_value
		var settings: Dictionary = _route_manifest.get("measurement_settings", {})
		var route_resolutions: Array = settings.get("widths_px", resolutions)
		if int(_settings.route_width_px) > 0:
			var selected_resolutions: Array = []
			for resolution_value in route_resolutions:
				if resolution_value is Array and resolution_value.size() == 2 \
						and int(resolution_value[0]) == int(_settings.route_width_px):
					selected_resolutions.append(resolution_value)
			route_resolutions = selected_resolutions
		var repeats := int(settings.get("repeats_per_view_and_width", 3))
		if int(_settings.route_repeats) > 0:
			repeats = int(_settings.route_repeats)
		var duration := int(_settings.route_duration_ms)
		if duration <= 0:
			duration = int(settings.get("duration_ms", _settings.duration_ms))
		for repeat_index in range(1, repeats + 1):
			for resolution_value in route_resolutions:
				if not resolution_value is Array or resolution_value.size() != 2:
					continue
				var resolution := Vector2i(int(resolution_value[0]), int(resolution_value[1]))
				for waypoint_value in _route_manifest.get("waypoints", []):
					if not waypoint_value is Dictionary:
						continue
					var waypoint: Dictionary = waypoint_value
					var predecessor: Dictionary = _route_waypoints_by_id.get(
						str(waypoint.get("from_view", "")), {})
					var waypoint_scenario := str(waypoint.get("scenario", "route-static"))
					if not PROFILE_SCENARIOS.has(waypoint_scenario):
						printerr("Unsupported route waypoint scenario: ", waypoint_scenario,
							" view=", waypoint.get("id", ""))
						cases.clear()
						return cases
					var saved_camera := _saved_route_camera(str(waypoint.get("id", "")),
						resolution.x, resolution.y)
					var saved_from_camera := _saved_route_camera(
						str(waypoint.get("from_view", "")), resolution.x, resolution.y)
					cases.append({"scenario": waypoint_scenario,
						"map_mode": int(waypoint.get("map_mode", MapModeControllerScript.Mode.ADMINISTRATIVE)),
						"view": waypoint.get("id", ""),
						"from_view": waypoint.get("from_view", ""),
						"zoom": float(waypoint.get("zoom", 1.0)),
						"projected_easting_m": float(waypoint.get("projected_easting_m", 0.0)),
						"projected_northing_m": float(waypoint.get("projected_northing_m", 0.0)),
						"camera_center_easting_m": float(saved_camera.get(
							"projected_center_easting_m",
							waypoint.get("projected_easting_m", 0.0))),
						"camera_center_northing_m": float(saved_camera.get(
							"projected_center_northing_m",
							waypoint.get("projected_northing_m", 0.0))),
						"from_camera_center_easting_m": float(saved_from_camera.get(
							"projected_center_easting_m",
							predecessor.get("projected_easting_m", 0.0))),
						"from_camera_center_northing_m": float(saved_from_camera.get(
							"projected_center_northing_m",
							predecessor.get("projected_northing_m", 0.0))),
						"camera_replay_source": "baseline_camera" if not saved_camera.is_empty()
							else "waypoint_anchor",
						"from_zoom": float(predecessor.get("zoom", 1.0)),
						"width": resolution.x, "height": resolution.y,
						"duration_ms": duration,
						"labels": str(_settings.labels if _settings.labels_overridden
							else settings.get("labels", "on")),
						"country_labels": str(settings.get("country_labels", "on")),
						"label_visuals": str(settings.get("label_visuals", "on")),
						"geometry": str(settings.get("geometry", "runtime")),
						"game_time": str(settings.get("game_time", "running")),
						"clock_speed": int(settings.get("clock_speed", 4)),
						"panel_state": str(settings.get("comparison_panel", "closed")),
						"layer_state": str(settings.get("layer_state", "baseline")),
						"repeat": repeat_index})
	elif suite in ["core", "diagnostic"]:
		for resolution in resolutions:
			for zoom in zooms:
				for scenario in scenarios:
					for game_time in ["paused", "running"]:
						cases.append({"scenario": scenario, "zoom": zoom,
							"width": resolution.x, "height": resolution.y,
							"duration_ms": _settings.duration_ms, "labels": "on",
							"geometry": "runtime", "game_time": game_time})
	elif suite == "isolation":
		var isolation_geometries := ["full", "simplified"]
		for resolution in resolutions:
			for zoom in [1.0, 1.5]:
				for scenario in ["static", "pan"]:
					for labels in ["on", "off"]:
						for geometry in isolation_geometries:
							cases.append({"scenario": scenario, "zoom": zoom,
								"width": resolution.x, "height": resolution.y,
								"duration_ms": _settings.duration_ms, "labels": labels,
								"geometry": geometry, "game_time": "paused"})
	elif suite == "repeats":
		for repeat_index in range(1, 4):
			for zoom in [1.0, 1.5]:
				for scenario in ["static", "pan"]:
					cases.append({"scenario": scenario, "zoom": zoom,
						"width": 1600, "height": 900,
						"duration_ms": _settings.duration_ms, "labels": "on",
						"geometry": "runtime", "game_time": "paused",
						"repeat": repeat_index})
	elif suite == "label-motion":
		for repeat_index in range(1, 4):
			for resolution in resolutions:
				for scenario in ["pan", "zoom"]:
					for labels in ["on", "off"]:
						cases.append({"scenario": scenario,
							"zoom": 3.6 if scenario == "pan" else 3.1,
							"width": resolution.x, "height": resolution.y,
							"duration_ms": _settings.duration_ms, "labels": labels,
							"geometry": "runtime", "game_time": _settings.game_time,
							"repeat": repeat_index})
	elif suite == "wheel-motion":
		for repeat_index in range(1, 4):
			for resolution in resolutions:
				cases.append({"scenario": "wheel", "zoom": 3.1,
					"width": resolution.x, "height": resolution.y,
					"duration_ms": _settings.duration_ms, "labels": "on",
					"geometry": "runtime", "game_time": _settings.game_time,
					"repeat": repeat_index})
	elif suite == "comparison-panel":
		for repeat_index in range(1, 4):
			for resolution in resolutions:
				for panel_state in ["closed", "open"]:
					cases.append({"scenario": "static", "zoom": 1.5,
						"width": resolution.x, "height": resolution.y,
						"duration_ms": _settings.duration_ms, "labels": "on",
						"geometry": "runtime", "game_time": "running",
						"clock_speed": 4, "panel_state": panel_state,
						"repeat": repeat_index})
				cases.append({"scenario": "comparison-refresh", "zoom": 1.5,
					"width": resolution.x, "height": resolution.y,
					"duration_ms": _settings.duration_ms, "labels": "on",
					"geometry": "runtime", "game_time": "running",
					"clock_speed": 4, "panel_state": "closed",
					"repeat": repeat_index})
	else:
		printerr("Unknown ADM0 profile suite: ", suite)
	return cases


func _reset_case(zoom: float, labels_enabled: bool, country_labels_enabled: bool,
		geometry_mode: String,
		game_time: String, view_anchor: Dictionary = {}) -> void:
	_clock_set_paused(true)
	var engine: Variant = _main.get("simulation_engine")
	var runner: Variant = _main.get("simulation_runner")
	if engine != null and not _engine_snapshot.is_empty():
		engine.restore_save_state(_engine_snapshot)
		if runner != null:
			var clock: Variant = runner.get("clock")
			clock.restore_save_state(_clock_snapshot)
	_clock_set_paused(true)
	if _main.has_method("set"):
		var selection_controller: Variant = _main.get("selection_controller")
		if selection_controller != null:
			selection_controller.get_selection_state().clear()
		_close_panels()
	var camera_state: Variant = _camera.get("camera_state")
	var map_area_size: Vector2 = _camera.get("size")
	var map_center: Vector2 = _route_map_center(view_anchor) if not view_anchor.is_empty() \
		else _motion_center
	var zoom_position: Vector2 = map_area_size * 0.5 - map_center * camera_state.base_scale * zoom
	_camera.restore_view(zoom_position, zoom)
	if _renderer.has_method("set_lod_zoom"):
		_renderer.set_lod_zoom(zoom)
	if str(_settings.get("panel_state", "closed")) == "open" and _comparison_panel != null:
		_comparison_panel.open_panel()
	_set_geometry_mode(geometry_mode, zoom)
	_set_label_mode(labels_enabled)
	if labels_enabled and not country_labels_enabled:
		_remove_country_labels()
	if labels_enabled and str(_settings.label_visuals) == "off":
		_label_layer.get("_map_space_layer").hide()
	for _frame in WARMUP_FRAMES:
		await RenderingServer.frame_post_draw
	if game_time == "running":
		_clock_set_paused(false)
	else:
		_clock_set_paused(true)
	for _frame in STABILIZATION_FRAMES:
		await RenderingServer.frame_post_draw
	_install_label_timing(str(_settings.labels) != "off")
	_frame_index = 0
	_last_wheel_phase = -1
	_pan_offset = Vector2.ZERO


func _load_route_manifest(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		printerr("Route manifest does not exist: ", path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or not parsed.get("waypoints", []) is Array:
		printerr("Route manifest is invalid: ", path)
		return {}
	var metadata: Dictionary = _main.get("_map_data").get_metadata()
	if float(metadata.get("meters_per_map_unit", 0.0)) <= 0.0:
		printerr("Loaded map data has no valid projected unit scale")
		return {}
	return parsed


func _route_map_center(waypoint: Dictionary) -> Vector2:
	var metadata: Dictionary = _main.get("_map_data").get_metadata()
	var units_per_map_unit := float(metadata.get("meters_per_map_unit", 1000.0))
	var origin_easting := float(metadata.get("origin_easting_m", 0.0))
	var origin_northing := float(metadata.get("origin_northing_m", 0.0))
	var center_easting := float(waypoint.get("camera_center_easting_m",
		waypoint.get("projected_easting_m", origin_easting)))
	var center_northing := float(waypoint.get("camera_center_northing_m",
		waypoint.get("projected_northing_m", origin_northing)))
	return Vector2((center_easting - origin_easting)
		/ units_per_map_unit,
		(origin_northing - center_northing)
		/ units_per_map_unit)


func _apply_profile_map_mode(mode: int) -> float:
	var controller: Variant = _main.get("map_mode_controller") if _main != null else null
	if controller == null or not controller.has_method("set_mode"):
		return -1.0
	var started_usec := Time.get_ticks_usec()
	var result: Error = controller.set_mode(mode)
	if result != OK:
		return -1.0
	return float(Time.get_ticks_usec() - started_usec) / 1000.0


func _saved_route_camera(view_id: String, width: int, height: int) -> Dictionary:
	var positions: Variant = _route_manifest.get("baseline_camera_positions_by_resolution", {})
	if not positions is Dictionary:
		return {}
	var by_resolution: Variant = positions.get("%dx%d" % [width, height], {})
	if not by_resolution is Dictionary:
		return {}
	var saved: Variant = by_resolution.get(view_id, {})
	return saved if saved is Dictionary else {}


func _sample_detail_frame(now: int) -> void:
	if _detail_trace.is_empty() or _detail_trace.ready:
		return
	var trace := _detail_trace
	trace.frame_ms.append(float(now - trace.previous_usec) / 1000.0)
	trace.previous_usec = now
	var stream: Dictionary = _renderer.get_adm1_stream_diagnostics()
	var elapsed_ms := float(now - trace.start_usec) / 1000.0
	for country_id in trace.requested:
		if stream.loaded_country_ids.has(country_id) and not trace.ready_ms.has(country_id):
			trace.ready_ms[country_id] = elapsed_ms
	if trace.ready_ms.size() == trace.requested.size():
		trace.ready = true
		trace.wait_ms = elapsed_ms
		trace.main_ms = stream.main_total_ms - trace.main_before_ms
		trace.worker_ms = stream.worker_total_ms - trace.worker_before_ms
		trace.countries = _renderer.get_last_adm1_load_diagnostics().get("adm1_country_timings", {})


func _finish_detail_trace(metrics: Dictionary) -> void:
	var trace := _detail_trace
	if not trace.ready:
		printerr("Incomplete ADM1 transition: ", trace.requested, " ready: ", trace.ready_ms)
	metrics["adm1_detail_complete"] = trace.ready
	metrics["adm1_detail_frame_ms"] = trace.frame_ms
	metrics["adm1_detail_frame_max_ms"] = _maximum(trace.frame_ms)
	metrics["adm1_detail_profiler_setup_ms"] = trace.get("profiler_setup_ms", 0.0)
	metrics["adm1_detail_profiler_setup_gap_ms"] = trace.get("profiler_setup_gap_ms", 0.0)
	metrics["adm1_detail_ui_counter_snapshot_ms"] = trace.get("ui_counter_snapshot_ms", 0.0)
	metrics["adm1_detail_wait_ms"] = trace.get("wait_ms", -1.0)
	metrics["adm1_detail_main_ms"] = trace.get("main_ms", -1.0) + metrics.view_transition_sync_ms
	metrics["adm1_detail_worker_ms"] = trace.get("worker_ms", -1.0)
	metrics["adm1_detail_requested"] = trace.requested
	metrics["adm1_detail_ready_ms"] = trace.ready_ms
	metrics["adm1_detail_country_timings"] = trace.get("countries", {})
	metrics["adm1_loaded_country_ids"] = _renderer.get_loaded_adm1_country_ids()
	metrics["adm1_cache_phase"] = _classify_adm1_cache_phase(
		metrics.adm1_loaded_country_ids_before_transition, metrics.adm1_loaded_country_ids)
	metrics["adm1_transition_diagnostics"] = _renderer.get_last_adm1_load_diagnostics()
	_detail_trace = {}


func _apply_route_transition(test_case: Dictionary) -> Dictionary:
	var from_view := str(test_case.from_view)
	var target_view := str(test_case.view)
	var target_zoom := float(test_case.zoom)
	if _renderer.has_method("reset_adm1_load_diagnostics"):
		_renderer.reset_adm1_load_diagnostics()
	var loaded_adm1_before: Array = _renderer.get_loaded_adm1_country_ids() \
		if _renderer.has_method("get_loaded_adm1_country_ids") else []
	var renderer_lod_before := int(_renderer.call("get_hydrography_lod")) \
		if _renderer.has_method("get_hydrography_lod") else -1
	var country_view_before := bool(_renderer.call("is_country_view")) \
		if _renderer.has_method("is_country_view") else false
	var before: Dictionary = _renderer.get_adm1_stream_diagnostics()
	var transition_started_usec := Time.get_ticks_usec()
	var lod_started_usec := Time.get_ticks_usec()
	if _renderer.has_method("set_lod_zoom"):
		_renderer.set_lod_zoom(target_zoom)
	var lod_transition_sync_ms := float(Time.get_ticks_usec() - lod_started_usec) / 1000.0
	var target_map_center := _route_map_center(test_case)
	var camera_state: Variant = _camera.get("camera_state")
	var viewport_size: Vector2 = _camera.get("size")
	var camera_position: Vector2 = viewport_size * 0.5 \
		- target_map_center * camera_state.base_scale * target_zoom
	var camera_started_usec := Time.get_ticks_usec()
	var camera_restored: bool = _camera.restore_view(camera_position, target_zoom)
	var camera_restore_sync_ms := float(Time.get_ticks_usec() - camera_started_usec) / 1000.0
	var view_transition_sync_ms := float(Time.get_ticks_usec() - transition_started_usec) / 1000.0
	var adm1_transition_diagnostics: Dictionary = {}
	if _renderer.has_method("get_last_adm1_load_diagnostics"):
		adm1_transition_diagnostics = _renderer.get_last_adm1_load_diagnostics()
	var frames: Array[float] = []
	_detail_trace = {"start_usec": transition_started_usec, "previous_usec": transition_started_usec,
		"frame_ms": frames, "ready": false, "ready_ms": {},
		"main_before_ms": before.main_total_ms, "worker_before_ms": before.worker_total_ms,
		"requested": _renderer.get_adm1_stream_diagnostics().desired_country_ids}
	var first_frame_started_usec := Time.get_ticks_usec()
	await RenderingServer.frame_pre_draw
	await RenderingServer.frame_post_draw
	var first_frame_after_transition_ms := float(Time.get_ticks_usec() - first_frame_started_usec) / 1000.0
	_sample_detail_frame(Time.get_ticks_usec())
	var transition_to_first_render_ms := view_transition_sync_ms + first_frame_after_transition_ms
	var transition_stalls_over_50_ms := int(view_transition_sync_ms > 50.0
		or transition_to_first_render_ms > 50.0)
	var stabilization_frames: Array[float] = [transition_to_first_render_ms]
	var previous_draw := Time.get_ticks_usec()
	for _frame in range(maxi(STABILIZATION_FRAMES - 1, 0)):
		await RenderingServer.frame_post_draw
		var draw := Time.get_ticks_usec()
		stabilization_frames.append(float(draw - previous_draw) / 1000.0)
		_sample_detail_frame(draw)
		previous_draw = draw
	transition_stalls_over_50_ms = _count_above(stabilization_frames, 50.0)
	var adm1_transition_diagnostics_after_stabilization: Dictionary = {}
	if _renderer.has_method("get_last_adm1_load_diagnostics"):
		adm1_transition_diagnostics_after_stabilization = _renderer.get_last_adm1_load_diagnostics()
	var adm1_loaded_country_ids_after_stabilization: Array = []
	if _renderer.has_method("get_loaded_adm1_country_ids"):
		adm1_loaded_country_ids_after_stabilization = _renderer.get_loaded_adm1_country_ids()
	var adm1_stream_diagnostics_after_stabilization: Dictionary = {}
	if _renderer.has_method("get_adm1_stream_diagnostics"):
		adm1_stream_diagnostics_after_stabilization = _renderer.get_adm1_stream_diagnostics()
	var actual_center: Vector2 = camera_state.screen_to_map(camera_state.viewport_size * 0.5)
	return {
		"route_id": _route_manifest.get("route_id", ""),
		"view": target_view,
		"from_view": from_view,
		"layer_state": test_case.get("layer_state", "baseline"),
		"projected_easting_m": test_case.get("projected_easting_m", 0.0),
		"projected_northing_m": test_case.get("projected_northing_m", 0.0),
		"camera_replay_source": test_case.get("camera_replay_source", "waypoint_anchor"),
		"camera_center_easting_m": test_case.get("camera_center_easting_m", 0.0),
		"camera_center_northing_m": test_case.get("camera_center_northing_m", 0.0),
		"from_camera_center_easting_m": test_case.get("from_camera_center_easting_m", 0.0),
		"from_camera_center_northing_m": test_case.get("from_camera_center_northing_m", 0.0),
		"requested_map_center_x": target_map_center.x,
		"requested_map_center_y": target_map_center.y,
		"actual_map_center_x": actual_center.x,
		"actual_map_center_y": actual_center.y,
		"camera_position_x": camera_state.position.x,
		"camera_position_y": camera_state.position.y,
		"camera_viewport_width": camera_state.viewport_size.x,
		"camera_viewport_height": camera_state.viewport_size.y,
		"camera_base_scale": camera_state.base_scale,
		"camera_restore_succeeded": camera_restored,
		"lod_level_before": renderer_lod_before,
		"lod_level_after": int(_renderer.call("get_hydrography_lod")) \
			if _renderer.has_method("get_hydrography_lod") else -1,
		"country_view_before": country_view_before,
		"country_view_after": bool(_renderer.call("is_country_view")) \
			if _renderer.has_method("is_country_view") else false,
		"lod_transition_sync_ms": lod_transition_sync_ms,
		"camera_restore_sync_ms": camera_restore_sync_ms,
		"view_transition_sync_ms": view_transition_sync_ms,
		"first_frame_after_transition_ms": first_frame_after_transition_ms,
		"transition_to_first_render_ms": transition_to_first_render_ms,
		"transition_stalls_over_50_ms": transition_stalls_over_50_ms,
		"transition_measurement_phase": "change-through-stabilization",
		"stabilization_frame_ms": stabilization_frames,
		"adm1_loaded_country_ids_after_stabilization": adm1_loaded_country_ids_after_stabilization,
		"adm1_cache_phase": _classify_adm1_cache_phase(
			loaded_adm1_before, adm1_loaded_country_ids_after_stabilization),
		"adm1_transition_diagnostics": adm1_transition_diagnostics,
		"adm1_loaded_country_ids_before_transition": loaded_adm1_before,
		"adm1_loaded_country_ids": adm1_loaded_country_ids_after_stabilization,
		"adm1_transition_diagnostics_after_stabilization": adm1_transition_diagnostics_after_stabilization,
		"adm1_stream_diagnostics_after_stabilization": adm1_stream_diagnostics_after_stabilization,
		"stabilization_frames_after_transition": STABILIZATION_FRAMES,
	}


static func _classify_adm1_cache_phase(before_country_ids: Array,
		after_country_ids: Array) -> String:
	var before := {}
	var after := {}
	for country_value in before_country_ids:
		before[str(country_value)] = true
	for country_value in after_country_ids:
		after[str(country_value)] = true
	var newly_loaded := false
	for country_id in after:
		if not before.has(country_id):
			newly_loaded = true
			break
	if before.is_empty() and not after.is_empty():
		return "first-entry"
	if not before.is_empty() and not after.is_empty() and not newly_loaded:
		return "cached-repeat"
	if not before.is_empty() and newly_loaded:
		return "partial-entry"
	return "unmarked"


func _remove_country_labels() -> void:
	var definitions: Array[Dictionary] = []
	var layout_order: Array[String] = []
	var labels: Dictionary = _label_layer.get("_labels")
	var definitions_by_id: Dictionary = _label_layer.get("_definitions_by_id")
	var visible_state: Dictionary = _label_layer.get("_visible_state")
	var layout_cache: Dictionary = _label_layer.get("_layout_cache")
	var screen_rects: Dictionary = _label_layer.get("_screen_rects")
	var screen_positions: Dictionary = _label_layer.get("_screen_positions")
	for definition in _label_layer.get("_definitions"):
		var id := str(definition.get("id", ""))
		if definition.get("kind", "") == "country":
			var label: Label = labels.get(id)
			if label != null:
				label.queue_free()
			labels.erase(id)
			definitions_by_id.erase(id)
			visible_state.erase(id)
			layout_cache.erase(id)
			screen_rects.erase(id)
			screen_positions.erase(id)
			continue
		definitions.append(definition)
		if layout_cache.has(id):
			layout_order.append(id)
	_label_layer.set("_definitions", definitions)
	_label_layer.set("_layout_order", layout_order)


func _measure_scenario(scenario: String, duration_ms: int) -> Dictionary:
	var profiler_setup_started_usec := Time.get_ticks_usec()
	var wall_frame_ms: Array[float] = []
	var main_loop_gap_ms: Array[float] = []
	var render_phase_ms: Array[float] = []
	var main_thread_ms: Array[float] = []
	var process_monitor_ms: Array[float] = []
	var engine_fps: Array[float] = []
	var render_cpu_ms: Array[float] = []
	var gpu_ms: Array[float] = []
	var frame_setup_cpu_ms: Array[float] = []
	var draw_calls: Array[float] = []
	var primitives: Array[float] = []
	var render_objects: Array[float] = []
	var slow_frames: Array[Dictionary] = []
	var ui_actions := 0
	var label_solves_before := _counter_value(_label_layer, "_layout_refresh_count")
	var label_updates_before := _counter_value(_label_layer, "_ui_update_count")
	var simulation_steps_before := _simulation_step_total()
	var ui_counter_snapshot_started_usec := Time.get_ticks_usec()
	var ui_counters_before := _ui_refresh_counters()
	var ui_counter_snapshot_ms := float(Time.get_ticks_usec() - ui_counter_snapshot_started_usec) / 1000.0
	var pipeline_compiles_before := _pipeline_compilation_counters()
	var panel_action_samples := {}
	var overlay_builds_before := _selection_overlay_build_count
	var overlay_vertices_before := _selection_overlay_vertex_count
	var overlay_largest_build_before := _selection_overlay_new_vertices_max
	var comparison_refreshes_before := int(_comparison_panel.get_refresh_count()) \
		if _comparison_panel != null else 0
	_label_callback_samples.clear()
	_scenario_action_samples.clear()
	var started_usec := Time.get_ticks_usec()
	var previous_frame_usec := started_usec
	var last_action_msec := Time.get_ticks_msec()
	var viewport_rid: RID = root.get_viewport_rid()
	var profiler_setup_ms := float(Time.get_ticks_usec() - profiler_setup_started_usec) / 1000.0
	if not _detail_trace.is_empty() and not _detail_trace.ready:
		var last_measured_frame_usec := int(_detail_trace.previous_usec)
		_detail_trace.profiler_setup_ms = profiler_setup_ms
		_detail_trace.profiler_setup_gap_ms = \
			float(Time.get_ticks_usec() - last_measured_frame_usec) / 1000.0
		_detail_trace.ui_counter_snapshot_ms = ui_counter_snapshot_ms
		# Synchronous profiler setup is reported separately from rendered frame intervals.
		_detail_trace.previous_usec = Time.get_ticks_usec()
	while Time.get_ticks_usec() - started_usec < duration_ms * 1000:
		# The graphical test window can lose focus when automation starts another
		# process. Keep the requested clock state deterministic during measurement.
		if str(_settings.game_time) == "running":
			_clock_set_paused(false)
		var action_time := float(Time.get_ticks_usec() - started_usec) / 1000000.0
		_last_panel_action_kind = ""
		var scenario_action_started_usec := Time.get_ticks_usec()
		_drive_scenario(scenario, action_time, last_action_msec, ui_actions)
		if not _last_panel_action_kind.is_empty():
			if not panel_action_samples.has(_last_panel_action_kind):
				panel_action_samples[_last_panel_action_kind] = []
			panel_action_samples[_last_panel_action_kind].append(
				float(Time.get_ticks_usec() - scenario_action_started_usec) / 1000.0)
		if scenario in ["select", "panels"] and Time.get_ticks_msec() - last_action_msec >= 500:
			last_action_msec = Time.get_ticks_msec()
			ui_actions += 1
		elif scenario == "comparison-refresh" and Time.get_ticks_msec() - last_action_msec >= 2500:
			last_action_msec = Time.get_ticks_msec()
			ui_actions += 1
		_scenario_action_samples.append(float(Time.get_ticks_usec() - scenario_action_started_usec) / 1000.0)
		var frame_action_ms := float(Time.get_ticks_usec() - scenario_action_started_usec) / 1000.0
		var before_frame_usec := Time.get_ticks_usec()
		await RenderingServer.frame_pre_draw
		var pre_draw_usec := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		var current_frame_usec := Time.get_ticks_usec()
		_sample_detail_frame(current_frame_usec)
		wall_frame_ms.append(float(current_frame_usec - previous_frame_usec) / 1000.0)
		main_loop_gap_ms.append(float(pre_draw_usec - before_frame_usec) / 1000.0)
		render_phase_ms.append(float(current_frame_usec - pre_draw_usec) / 1000.0)
		previous_frame_usec = current_frame_usec
		var process_monitor_seconds := float(Performance.get_monitor(Performance.TIME_PROCESS))
		var frame_rate := maxf(float(Performance.get_monitor(Performance.TIME_FPS)), 1.0)
		process_monitor_ms.append(process_monitor_seconds * 1000.0)
		engine_fps.append(frame_rate)
		main_thread_ms.append(process_monitor_seconds * 1000.0 / frame_rate)
		var sampled_gpu_ms := -1.0
		var frame_setup_ms := -1.0
		var sampled_render_cpu_ms := -1.0
		if _frame_index % RENDER_SERVER_SAMPLE_INTERVAL == 0:
			frame_setup_ms = RenderingServer.get_frame_setup_time_cpu()
			sampled_render_cpu_ms = frame_setup_ms \
				+ RenderingServer.viewport_get_measured_render_time_cpu(viewport_rid)
			sampled_gpu_ms = RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid)
			render_cpu_ms.append(sampled_render_cpu_ms)
			frame_setup_cpu_ms.append(frame_setup_ms)
			gpu_ms.append(sampled_gpu_ms)
			draw_calls.append(float(RenderingServer.viewport_get_render_info(viewport_rid,
				RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS,
				RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)))
			primitives.append(float(RenderingServer.viewport_get_render_info(viewport_rid,
				RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS,
				RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)))
			render_objects.append(float(RenderingServer.viewport_get_render_info(viewport_rid,
				RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS,
				RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME)))
		if wall_frame_ms[-1] > 16.0 and slow_frames.size() < 64:
			slow_frames.append({"frame": wall_frame_ms.size(),
				"elapsed_ms": float(current_frame_usec - started_usec) / 1000.0,
				"wall_ms": wall_frame_ms[-1], "main_loop_gap_ms": main_loop_gap_ms[-1],
				"render_phase_ms": render_phase_ms[-1],
				"main_thread_ms": main_thread_ms[-1],
				"gpu_sampled": sampled_gpu_ms >= 0.0, "gpu_ms": sampled_gpu_ms,
				"render_cpu_sampled": sampled_render_cpu_ms >= 0.0,
				"render_cpu_ms": sampled_render_cpu_ms,
				"scenario_action_ms": frame_action_ms,
				"action_kind": _last_panel_action_kind,
				"label_callback_ms": _label_callback_samples[-1] \
					if not _label_callback_samples.is_empty() else 0.0})
	var summary := _build_summary(scenario, duration_ms, wall_frame_ms, main_thread_ms,
		render_cpu_ms, frame_setup_cpu_ms, gpu_ms, draw_calls, primitives, render_objects,
			ui_actions, label_solves_before, label_updates_before, simulation_steps_before,
			process_monitor_ms, engine_fps,
			ui_counters_before, _scenario_action_samples, pipeline_compiles_before,
			main_loop_gap_ms, render_phase_ms, comparison_refreshes_before)
	summary["profiler_setup_ms"] = profiler_setup_ms
	summary["profiler_ui_counter_snapshot_ms"] = ui_counter_snapshot_ms
	var panel_action_timings := {}
	for action_kind in panel_action_samples:
		var samples: Array[float] = []
		for sample in panel_action_samples[action_kind]:
			samples.append(float(sample))
		panel_action_timings[action_kind] = {"count": samples.size(), "mean_ms": _mean(samples),
			"p95_ms": _percentile(samples, 95.0), "p99_ms": _percentile(samples, 99.0),
			"max_ms": _maximum(samples)}
	summary["panel_action_timings"] = panel_action_timings
	var selection_stage_timings := {}
	for stage_name in _selection_stage_samples:
		var samples: Array[float] = []
		for sample in _selection_stage_samples[stage_name]:
			samples.append(float(sample))
		selection_stage_timings[stage_name] = {"count": samples.size(), "mean_ms": _mean(samples),
			"p95_ms": _percentile(samples, 95.0), "p99_ms": _percentile(samples, 99.0),
			"max_ms": _maximum(samples)}
	summary["selection_stage_timings"] = selection_stage_timings
	summary["selection_overlay_mesh_builds"] = _selection_overlay_build_count - overlay_builds_before
	summary["selection_overlay_vertices"] = _selection_overlay_vertex_count - overlay_vertices_before
	summary["selection_overlay_max_new_vertices"] = max(0,
		_selection_overlay_new_vertices_max - overlay_largest_build_before)
	summary["render_server_sample_interval_frames"] = RENDER_SERVER_SAMPLE_INTERVAL
	summary["render_server_sample_count"] = gpu_ms.size()
	summary["slow_frames_over_16ms"] = slow_frames
	return summary
func _drive_scenario(scenario: String, elapsed_seconds: float,
		last_action_msec: int, ui_actions: int) -> void:
	if scenario == "pan":
		var next_offset := Vector2(sin(elapsed_seconds * 0.9) * 55.0,
			cos(elapsed_seconds * 1.1) * 40.0)
		_camera.pan_by(next_offset - _pan_offset)
		_pan_offset = next_offset
	elif scenario == "zoom":
		var base_zoom := float(_settings.zoom)
		var label_motion := str(_settings.suite) == "label-motion"
		var low := base_zoom - 0.5 if label_motion else maxf(1.0, base_zoom - 0.2)
		var high := base_zoom + 0.5 if label_motion else minf(3.0, base_zoom + 0.2)
		var rate := 1.5 if label_motion else 0.65
		var zoom := lerpf(low, high, (sin(elapsed_seconds * rate) + 1.0) * 0.5)
		var camera_state: Variant = _camera.get("camera_state")
		var cursor_position: Vector2 = _camera.map_to_screen(_motion_center)
		_camera.zoom_at(cursor_position, zoom / camera_state.target_zoom)
	elif scenario == "wheel":
		var phase := floori(elapsed_seconds / 0.45)
		if phase != _last_wheel_phase:
			_last_wheel_phase = phase
			var wheel := InputEventMouseButton.new()
			wheel.button_index = MOUSE_BUTTON_WHEEL_UP if phase % 2 == 0 else MOUSE_BUTTON_WHEEL_DOWN
			wheel.pressed = true
			wheel.factor = 1.0
			wheel.position = Vector2(_camera.get("size")) * 0.5
			_camera.call("_gui_input", wheel)
	elif scenario == "select" and Time.get_ticks_msec() - last_action_msec >= 500:
		_select_country(ui_actions)
	elif scenario == "panels" and Time.get_ticks_msec() - last_action_msec >= 500:
		_cycle_panels(ui_actions)
	elif scenario == "comparison-refresh" and Time.get_ticks_msec() - last_action_msec >= 2500:
		_toggle_comparison_panel()
	_frame_index += 1


func _select_country(action_index: int) -> void:
	var diagnose_selection := str(_settings.selection_probe) == "on"
	var action_started_usec := Time.get_ticks_usec()
	var selection_overlay: Variant = _renderer.get_selection_overlay()
	var overlay_builds_before: int = selection_overlay.get_mesh_build_count()
	var overlay_vertices_before: int = selection_overlay.get_built_vertex_count()
	if _countries.is_empty():
		return
	var country_id := _countries[action_index % _countries.size()]
	var region = _renderer.get_region("ADM0-" + country_id)
	if region == null:
		return
	var anchor: Vector2 = region.get_interior_anchor()
	var screen_point: Vector2 = _camera.map_to_screen(anchor)
	var selection_controller: Variant = _main.get("selection_controller")
	var previous_selection_id: String = selection_controller.get_selected_region_id()
	var signal_started_usec := Time.get_ticks_usec()
	if diagnose_selection:
		var hit_tester: Variant = selection_controller.get_hit_tester()
		var hit_test_started_usec := Time.get_ticks_usec()
		hit_tester.find_region(_camera.screen_to_map(screen_point))
		_record_selection_stage("hit_test", Time.get_ticks_usec() - hit_test_started_usec)
	_camera.emit_signal("click_requested", screen_point)
	if diagnose_selection:
		_record_selection_stage("click_signal", Time.get_ticks_usec() - signal_started_usec)
	var overlay_builds_after: int = selection_overlay.get_mesh_build_count()
	var overlay_vertices_after: int = selection_overlay.get_built_vertex_count()
	var new_build_count: int = overlay_builds_after - overlay_builds_before
	var new_vertex_count: int = overlay_vertices_after - overlay_vertices_before
	_selection_overlay_build_count += new_build_count
	_selection_overlay_vertex_count += new_vertex_count
	_selection_overlay_new_vertices_max = maxi(_selection_overlay_new_vertices_max, new_vertex_count)
	var current_selection_id: String = selection_controller.get_selected_region_id()
	if diagnose_selection:
		var region_info_controller: Variant = _main.get("region_info_controller")
		if region_info_controller != null and not current_selection_id.is_empty():
			var info_refresh_started_usec := Time.get_ticks_usec()
			region_info_controller.call("_on_selection_changed", previous_selection_id, current_selection_id)
			_record_selection_stage("region_info_refresh", Time.get_ticks_usec() - info_refresh_started_usec)
		var main_refresh_started_usec := Time.get_ticks_usec()
		_main.call("_on_region_selection_changed", previous_selection_id, current_selection_id)
		_record_selection_stage("main_selection_refresh", Time.get_ticks_usec() - main_refresh_started_usec)
		var render_reset_started_usec := Time.get_ticks_usec()
		_renderer.set_selected_region("", _camera.get_effective_scale())
		_record_selection_stage("renderer_clear_selection", Time.get_ticks_usec() - render_reset_started_usec)
		var render_apply_started_usec := Time.get_ticks_usec()
		_renderer.set_selected_region(current_selection_id, _camera.get_effective_scale())
		_record_selection_stage("renderer_set_country_selection", Time.get_ticks_usec() - render_apply_started_usec)
		_record_selection_stage("full_action", Time.get_ticks_usec() - action_started_usec)


func _record_selection_stage(stage_name: String, elapsed_usec: int) -> void:
	if not _selection_stage_samples.has(stage_name):
		_selection_stage_samples[stage_name] = []
	var samples: Array = _selection_stage_samples[stage_name]
	samples.append(float(elapsed_usec) / 1000.0)


func _cycle_panels(action_index: int) -> void:
	match action_index % 4:
		0:
			_last_panel_action_kind = "country_selection"
			_select_country(action_index / 4)
		1:
			_last_panel_action_kind = "finance_panel"
			var top_bar: Node = _main.get_node("TopBar")
			top_bar.call("_toggle_finance_panel")
		2:
			_last_panel_action_kind = "investment_panel"
			if _main.has_method("_toggle_active_investment_panel"):
				_main.call("_toggle_active_investment_panel")
		3:
			_last_panel_action_kind = "close_panels"
			_close_panels()


func _toggle_comparison_panel() -> void:
	if _comparison_panel == null:
		return
	if _comparison_panel.is_visible_in_tree():
		_last_panel_action_kind = "comparison_close"
		_comparison_panel.close_panel()
	else:
		_last_panel_action_kind = "comparison_open_refresh"
		_comparison_panel.open_panel()


func _close_panels() -> void:
	var selection_controller: Variant = _main.get("selection_controller")
	if selection_controller != null:
		selection_controller.get_selection_state().clear()
	var top_bar: Node = _main.get_node("TopBar")
	if top_bar.has_method("close_finances"):
		top_bar.call("close_finances")
	var active_panel: Variant = _main.get("_active_investment_panel")
	if active_panel != null and active_panel.visible and active_panel.has_method("close_panel"):
		active_panel.close_panel()
	if _comparison_panel != null and _comparison_panel.is_visible_in_tree():
		_comparison_panel.close_panel()
	var journal: Variant = _main.get("_event_journal_panel")
	if journal != null and journal.visible and journal.has_method("close_panel"):
		journal.close_panel()


func _set_label_mode(enabled: bool) -> void:
	if _label_layer == null:
		return
	var camera: Variant = _label_layer.get("_camera")
	if camera != null:
		var callback_name := "refresh_layout"
		if _label_layer.has_method("_on_camera_transform_changed"):
			callback_name = "_on_camera_transform_changed"
		var callback := Callable(_label_layer, callback_name)
		if enabled and not camera.transform_changed.is_connected(callback):
			camera.transform_changed.connect(callback)
		elif not enabled and camera.transform_changed.is_connected(callback):
			camera.transform_changed.disconnect(callback)
	_label_layer.visible = enabled


func _install_label_timing(enabled: bool) -> void:
	if _label_layer == null:
		return
	var camera: Variant = _label_layer.get("_camera")
	if camera == null:
		return
	var started_callback := Callable(self, "_label_callback_started")
	var finished_callback := Callable(self, "_label_callback_finished")
	if not enabled:
		if camera.transform_changed.is_connected(started_callback):
			camera.transform_changed.disconnect(started_callback)
		if camera.transform_changed.is_connected(finished_callback):
			camera.transform_changed.disconnect(finished_callback)
		return
	var callback_name := "refresh_layout"
	if _label_layer.has_method("_on_camera_transform_changed"):
		callback_name = "_on_camera_transform_changed"
	var callback := Callable(_label_layer, callback_name)
	if not camera.transform_changed.is_connected(callback):
		return
	if camera.transform_changed.is_connected(started_callback):
		camera.transform_changed.disconnect(started_callback)
	if camera.transform_changed.is_connected(finished_callback):
		camera.transform_changed.disconnect(finished_callback)
	camera.transform_changed.disconnect(callback)
	camera.transform_changed.connect(started_callback)
	camera.transform_changed.connect(callback)
	camera.transform_changed.connect(finished_callback)


func _label_callback_started(_effective_scale: float) -> void:
	_label_callback_started_usec = Time.get_ticks_usec()
	_label_callback_active = true


func _label_callback_finished(_effective_scale: float) -> void:
	if not _label_callback_active:
		return
	_label_callback_samples.append(float(Time.get_ticks_usec() - _label_callback_started_usec) / 1000.0)
	_label_callback_active = false


func _set_geometry_mode(mode: String, zoom: float) -> void:
	if _renderer.has_method("set_country_border_lod"):
		_renderer.call("set_country_border_lod", mode)
		return
	if _renderer.has_method("set_lod_zoom"):
		_renderer.call("set_lod_zoom", zoom)
	if mode == "runtime":
		return
	var country_borders: Variant = _renderer.get("_country_border_layer")
	var admin_borders: Variant = _renderer.get("_administrative_borders")
	if mode == "simplified":
		if country_borders != null:
			country_borders.visible = true
		if admin_borders != null:
			admin_borders.visible = false
	elif mode == "full":
		if country_borders != null:
			country_borders.visible = false
		if admin_borders != null:
			admin_borders.visible = true
	elif mode == "borders-off":
		if country_borders != null:
			country_borders.visible = false
		if admin_borders != null:
			admin_borders.visible = false


func _build_summary(scenario: String, duration_ms: int,
		wall: Array[float], main_thread: Array[float], render_cpu: Array[float],
		frame_setup: Array[float], gpu: Array[float], calls: Array[float],
		primitive_counts: Array[float], objects: Array[float], ui_actions: int,
		label_solves_before: int, label_updates_before: int,
		simulation_steps_before: int, process_monitor: Array[float],
		engine_fps: Array[float], ui_counters_before: Dictionary,
		scenario_action: Array[float], pipeline_compiles_before: Dictionary,
		main_loop_gap: Array[float], render_phase: Array[float],
		comparison_refreshes_before: int) -> Dictionary:
	var viewport_rid: RID = root.get_viewport_rid()
	var geometry := _geometry_counts()
	var layer_processing := _layer_processing_counts()
	var runner: Variant = _main.get("simulation_runner")
	var clock: Variant = runner.get("clock") if runner != null else null
	var engine: Variant = _main.get("simulation_engine")
	var simulation_diagnostics: Dictionary = engine.get_performance_diagnostics() \
		if engine != null and engine.has_method("get_performance_diagnostics") else {}
	var label_solve_delta := _counter_value(_label_layer, "_layout_refresh_count") - label_solves_before
	var label_update_delta := _counter_value(_label_layer, "_ui_update_count") - label_updates_before
	var ui_counter_snapshot_started_usec := Time.get_ticks_usec()
	var ui_counters_after := _ui_refresh_counters()
	var ui_counter_snapshot_after_ms := \
		float(Time.get_ticks_usec() - ui_counter_snapshot_started_usec) / 1000.0
	return {
		"revision": _settings.revision,
		"repeat": int(_settings.get("repeat", 1)),
		"scenario": scenario,
		"suite": _settings.suite,
		"view": _settings.get("view", ""),
		"from_view": _settings.get("from_view", ""),
		"layer_state": _settings.get("layer_state", "baseline"),
		"zoom": float(_settings.zoom),
		"width": int(_settings.width),
		"height": int(_settings.height),
		"window_size_px": DisplayServer.window_get_size(),
		"root_viewport_size_px": root.get_viewport().size,
		"camera_viewport_size_px": _camera.get("camera_state").viewport_size,
		"window_focused": DisplayServer.window_is_focused(),
		"duration_ms": duration_ms,
		"warmup_frames": WARMUP_FRAMES,
		"stabilization_frames": STABILIZATION_FRAMES,
		"render_server_sample_interval_frames": RENDER_SERVER_SAMPLE_INTERVAL,
		"vsync_mode": DisplayServer.window_get_vsync_mode(),
		"render_driver": RenderingServer.get_current_rendering_driver_name(),
		"map_load_ms": _map_load_ms,
		"frames": wall.size(),
		"game_time": _settings.game_time,
		"simulation_clock_paused": clock.is_paused() if clock != null else true,
		"simulation_clock_speed": clock.get_speed() if clock != null else 0,
		"simulation_runner_processing": runner.is_processing() if runner != null else false,
		"scene_tree_paused": root.get_tree().paused,
		"labels": _settings.labels,
		"country_labels": _settings.country_labels,
		"label_visuals": _settings.label_visuals,
		"geometry_mode": _settings.geometry,
		"comparison_panel_state": _settings.get("panel_state", "closed"),
		"comparison_panel_visible": _comparison_panel != null and _comparison_panel.is_visible_in_tree(),
		"comparison_panel_refresh_count_delta": int(_comparison_panel.get_refresh_count()) \
			- comparison_refreshes_before if _comparison_panel != null else 0,
		"comparison_panel_rows": _comparison_panel.get_rows().size() \
			if _comparison_panel != null else 0,
		"mean_fps": _fps_from_mean(wall),
		"one_percent_low_fps": _fps_from_percentile(wall, 99.0),
		"wall_frame_ms_mean": _mean(wall),
		"wall_frame_ms_p95": _percentile(wall, 95.0),
		"wall_frame_ms_p99": _percentile(wall, 99.0),
		"wall_frame_ms_max": _maximum(wall),
		"wall_frames_over_16_ms": _count_above(wall, 16.0),
		"wall_frames_over_50_ms": _count_above(wall, 50.0),
		"main_loop_gap_ms_p95": _percentile(main_loop_gap, 95.0),
		"main_loop_gap_ms_p99": _percentile(main_loop_gap, 99.0),
		"main_loop_gap_ms_max": _maximum(main_loop_gap),
		"render_phase_ms_p95": _percentile(render_phase, 95.0),
		"render_phase_ms_p99": _percentile(render_phase, 99.0),
		"render_phase_ms_max": _maximum(render_phase),
		"main_thread_ms_mean": _mean(main_thread),
		"main_thread_ms_p95": _percentile(main_thread, 95.0),
		"main_thread_ms_p99": _percentile(main_thread, 99.0),
		"main_thread_ms_max": _maximum(main_thread),
		"godot_time_process_monitor_ms_mean": _mean(process_monitor),
		"godot_time_fps_monitor_mean": _mean(engine_fps),
		"scenario_action_ms_mean": _mean(scenario_action),
		"scenario_action_ms_p95": _percentile(scenario_action, 95.0),
		"scenario_action_ms_p99": _percentile(scenario_action, 99.0),
		"scenario_action_ms_max": _maximum(scenario_action),
		"render_cpu_ms_mean": _mean(render_cpu),
		"render_cpu_ms_p95": _percentile(render_cpu, 95.0),
		"render_cpu_ms_p99": _percentile(render_cpu, 99.0),
		"godot_static_memory_bytes": OS.get_static_memory_usage(),
		"godot_static_memory_peak_bytes": OS.get_static_memory_peak_usage(),
		"video_memory_bytes": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
		"frame_setup_cpu_ms_mean": _mean(frame_setup),
		"gpu_ms_mean": _mean(gpu),
		"gpu_ms_p95": _percentile(gpu, 95.0),
		"gpu_ms_p99": _percentile(gpu, 99.0),
		"gpu_ms_max": _maximum(gpu),
		"draw_calls_mean": _mean(calls),
		"draw_calls_p95": _percentile(calls, 95.0),
		"draw_calls_p99": _percentile(calls, 99.0),
		"canvas_primitives_mean": _mean(primitive_counts),
		"canvas_primitives_p95": _percentile(primitive_counts, 95.0),
		"canvas_objects_mean": _mean(objects),
		"geometry_mesh_surfaces": geometry.mesh_surfaces,
		"geometry_mesh_vertices": geometry.vertices,
		"geometry_mesh_triangles": geometry.triangles,
		"context_mesh_instances": _renderer.get_context_mesh_count() \
			if _renderer.has_method("get_context_mesh_count") else 0,
		"context_mesh_vertices": _renderer.get_context_vertex_count() \
			if _renderer.has_method("get_context_vertex_count") else 0,
		"context_mesh_triangles": _renderer.get_context_triangle_count() \
			if _renderer.has_method("get_context_triangle_count") else 0,
		"country_borders_visible": geometry.country_borders_visible,
		"administrative_borders_visible": geometry.administrative_borders_visible,
		"adm2_borders_visible": geometry.adm2_borders_visible,
		"country_border_segments": _renderer.get_country_border_segment_count() \
			if _renderer.has_method("get_country_border_segment_count") else 0,
		"hydrography_border_segments": _renderer.get_hydrography_segment_count(_renderer.get_hydrography_lod()),
		"label_solves": label_solve_delta,
		"label_ui_updates": label_update_delta,
		"label_ui_updates_per_second": float(label_update_delta) * 1000.0 / float(duration_ms),
		"ui_refresh_counters": _counter_delta(ui_counters_before, ui_counters_after),
		"profiler_ui_counter_snapshot_after_ms": ui_counter_snapshot_after_ms,
		"pipeline_compilation_deltas": _counter_delta(pipeline_compiles_before,
			_pipeline_compilation_counters()),
		"label_callback_count": _label_callback_samples.size(),
		"label_callback_ms_mean": _mean(_label_callback_samples),
		"label_callback_ms_p95": _percentile(_label_callback_samples, 95.0),
		"label_callback_ms_p99": _percentile(_label_callback_samples, 99.0),
		"label_callback_ms_max": _maximum(_label_callback_samples),
		"label_count": int(_label_layer.get("_labels").size()) if _label_layer != null else 0,
		"ui_actions": ui_actions,
		"simulation_steps": _simulation_step_total() - simulation_steps_before,
		"simulation_step_mean_ms": float(simulation_diagnostics.get("mean_step_usec", 0.0)) / 1000.0,
		"simulation_step_max_ms": float(simulation_diagnostics.get("max_step_usec", 0)) / 1000.0,
		"simulation_step_ui_inclusive_mean_ms": float(
			simulation_diagnostics.get("mean_step_usec", 0.0)) / 1000.0,
		"simulation_step_ui_inclusive_max_ms": float(
			simulation_diagnostics.get("max_step_usec", 0)) / 1000.0,
		"simulation_step_measurement_scope": "engine_step_with_synchronous_signal_listeners",
		"active_process_nodes": layer_processing.active_process_nodes,
		"hidden_process_nodes": layer_processing.hidden_process_nodes,
		"active_process_paths": layer_processing.active_process_paths,
		"hidden_process_paths": layer_processing.hidden_process_paths,
		"visible_canvas_items": layer_processing.visible_canvas_items,
		"hidden_canvas_items": layer_processing.hidden_canvas_items,
		"draw_calls_last": RenderingServer.viewport_get_render_info(viewport_rid,
			RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS,
			RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
	}


func _geometry_counts() -> Dictionary:
	var country_borders: Variant = _renderer.get("_country_border_layer")
	var administrative_borders: Variant = _renderer.get("_administrative_borders")
	var counts := {"mesh_surfaces": 0, "vertices": 0, "triangles": 0,
		"country_borders_visible": country_borders != null and country_borders.visible,
		"administrative_borders_visible": administrative_borders != null \
			and administrative_borders.visible,
		"adm2_borders_visible": false}
	var stack: Array[Node] = [_renderer]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is CanvasItem and not (node as CanvasItem).is_visible_in_tree():
			continue
		if node is MeshInstance2D:
			var mesh: Mesh = (node as MeshInstance2D).mesh
			if mesh != null:
				for surface in mesh.get_surface_count():
					counts["mesh_surfaces"] = int(counts["mesh_surfaces"]) + 1
					var arrays: Array = mesh.surface_get_arrays(surface)
					var vertices: PackedVector2Array = arrays[Mesh.ARRAY_VERTEX]
					var index_data: Variant = arrays[Mesh.ARRAY_INDEX]
					var index_count: int = index_data.size() if index_data is PackedInt32Array else 0
					counts["vertices"] = int(counts["vertices"]) \
						+ (index_count if index_count > 0 else vertices.size())
					if mesh.surface_get_primitive_type(surface) == Mesh.PRIMITIVE_TRIANGLES:
						var triangle_count: int = index_count / 3 if index_count > 0 else vertices.size() / 3
						counts["triangles"] = int(counts["triangles"]) + triangle_count
		for child in node.get_children():
			stack.append(child)
	return counts


func _layer_processing_counts() -> Dictionary:
	var counts := {"active_process_nodes": 0, "hidden_process_nodes": 0,
		"visible_canvas_items": 0, "hidden_canvas_items": 0,
		"active_process_paths": [], "hidden_process_paths": []}
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node != root and node.is_processing():
			counts.active_process_nodes = int(counts.active_process_nodes) + 1
			counts.active_process_paths.append(str(node.get_path()))
			if _has_hidden_canvas_ancestor(node):
				counts.hidden_process_nodes = int(counts.hidden_process_nodes) + 1
				counts.hidden_process_paths.append(str(node.get_path()))
		if node is CanvasItem:
			if (node as CanvasItem).is_visible_in_tree():
				counts.visible_canvas_items = int(counts.visible_canvas_items) + 1
			else:
				counts.hidden_canvas_items = int(counts.hidden_canvas_items) + 1
		for child in node.get_children():
			stack.append(child)
	return counts


func _pipeline_compilation_counters() -> Dictionary:
	return {
		"canvas": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS)),
		"mesh": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH)),
		"surface": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE)),
		"draw": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)),
		"specialization": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION)),
	}


func _has_hidden_canvas_ancestor(node: Node) -> bool:
	var current := node as Node
	while current != null:
		if current is CanvasItem and not (current as CanvasItem).visible:
			return true
		current = current.get_parent()
	return false


func _ui_refresh_counters() -> Dictionary:
	var result := {}
	for entry in _ui_counter_entries:
		var node: Node = entry.node
		if not is_instance_valid(node):
			continue
		for property_name in entry.properties:
			var value := int(node.get(property_name))
			if value > 0:
				result[str(entry.path) + ":" + str(property_name)] = value
	return result


func _build_ui_counter_cache() -> void:
	_ui_counter_entries.clear()
	var counter_properties := {
		"_ui_update_count": true,
		"_layout_refresh_count": true,
		"_row_update_count": true,
		"_refresh_count": true,
	}
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		var node_path := ""
		for property in node.get_property_list():
			var property_name := str(property.name)
			if counter_properties.has(property_name):
				if node_path.is_empty():
					node_path = str(node.get_path())
					_ui_counter_entries.append({"node": node, "path": node_path, "properties": []})
				_ui_counter_entries.back().properties.append(property_name)
		for child in node.get_children():
			stack.append(child)


func _counter_delta(before: Dictionary, after: Dictionary) -> Dictionary:
	var result := {}
	for key in after:
		var delta := int(after[key]) - int(before.get(key, 0))
		if delta != 0:
			result[key] = delta
	return result


func _counter_value(node: Variant, property_name: String) -> int:
	if node == null:
		return 0
	for property in node.get_property_list():
		if str(property.name) == property_name:
			return int(node.get(property_name))
	return 0


func _simulation_step_total() -> int:
	var engine: Variant = _main.get("simulation_engine")
	if engine == null or not engine.has_method("get_performance_diagnostics"):
		return 0
	return int(engine.get_performance_diagnostics().get("step_count", 0))


func _clock_set_paused(paused: bool) -> void:
	var runner: Variant = _main.get("simulation_runner")
	if runner == null:
		return
	var clock: Variant = runner.get("clock")
	if clock == null:
		return
	clock.set_speed(int(_settings.clock_speed))
	clock.set_paused(paused)


func _unique_strings(values: Array[String]) -> Array[String]:
	var result: Array[String] = []
	for value in values:
		if not result.has(value):
			result.append(value)
	return result


func _mean(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var total := 0.0
	for value in values:
		total += value
	return total / float(values.size())


func _percentile(values: Array[float], percentile: float) -> float:
	if values.is_empty():
		return 0.0
	var ordered := values.duplicate()
	ordered.sort()
	var index := clampi(ceili(float(ordered.size()) * percentile / 100.0) - 1,
		0, ordered.size() - 1)
	return ordered[index]


func _maximum(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	return values.max()


func _count_above(values: Array[float], limit: float) -> int:
	var result := 0
	for value in values:
		if value > limit:
			result += 1
	return result


func _fps_from_mean(values: Array[float]) -> float:
	var mean_frame_ms := _mean(values)
	return 1000.0 / mean_frame_ms if mean_frame_ms > 0.0 else 0.0


func _fps_from_percentile(values: Array[float], percentile: float) -> float:
	var frame_ms := _percentile(values, percentile)
	return 1000.0 / frame_ms if frame_ms > 0.0 else 0.0
