extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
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
		await RenderingServer.frame_post_draw
		startup_frames += 1
	if not bool(main.get("_data_initialized")):
		_fail("main scene initializes its composite map")
		main.queue_free()
		_finish()
		return

	var scene_ready_usec := Time.get_ticks_usec()
	var startup_memory_bytes := OS.get_static_memory_usage()
	var startup_memory_peak_bytes := OS.get_static_memory_peak_usage()
	await RenderingServer.frame_post_draw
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
	var first_load_started_usec := Time.get_ticks_usec()
	_check(camera.restore_view(berlin_position, 5.0), "first Germany detail view is accepted")
	var first_adm1_load_ms := float(Time.get_ticks_usec() - first_load_started_usec) / 1000.0
	_check(data.is_adm1_country_loaded("DE")
		and renderer.get_region("DE-ADM1-DE3") != null,
		"first Germany detail view loads and renders Berlin ADM1")
	var memory_after_first_load_bytes := OS.get_static_memory_usage()

	var portugal_bounds: Rect2 = data.get_region_spatial_bounds("ADM0-PT")
	_check(portugal_bounds.has_area(), "Portugal is available as the intervening country view")
	if portugal_bounds.has_area():
		state = camera.camera_state
		var portugal_position: Vector2 = state.fit_rect.get_center() \
			- portugal_bounds.get_center() * state.base_scale * 5.0
		_check(camera.restore_view(portugal_position, 5.0), "camera moves away from Germany to Portugal")
		_check(data.is_adm1_country_loaded("DE"), "moving away keeps the visited Germany package loaded")

		state = camera.camera_state
		berlin_position = state.fit_rect.get_center() - berlin * state.base_scale * 5.0
		var return_started_usec := Time.get_ticks_usec()
		_check(camera.restore_view(berlin_position, 5.0), "camera returns to visited Germany")
		var return_to_visited_country_ms := float(Time.get_ticks_usec() - return_started_usec) / 1000.0
		_check(data.is_adm1_country_loaded("DE")
			and renderer.get_region("DE-ADM1-DE3") != null,
			"return reuses the loaded Germany ADM1 package")
		print("EUROPE_ADM1_RUNTIME %s" % JSON.stringify({
			"godot": Engine.get_version_info().string,
			"map_package": data_directory,
			"main_scene_ready_ms": float(scene_ready_usec - startup_started_usec) / 1000.0,
			"first_frame_after_ready_ms": first_frame_after_ready_ms,
			"startup_static_memory_bytes": startup_memory_bytes,
			"startup_static_memory_peak_bytes": startup_memory_peak_bytes,
			"first_adm1_country": "DE",
			"first_adm1_load_ms": first_adm1_load_ms,
			"static_memory_after_first_adm1_bytes": memory_after_first_load_bytes,
			"return_country": "DE",
			"return_to_visited_country_ms": return_to_visited_country_ms,
			"static_memory_after_return_bytes": OS.get_static_memory_usage(),
		}))

	main.queue_free()
	await RenderingServer.frame_post_draw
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
