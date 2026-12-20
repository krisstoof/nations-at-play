extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const DATA_DIRECTORY := "res://data/generated/europe-game-5.1.1-prg-2025"
const PROFILE_FRAMES := 60


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Map label frame profile requires the graphical Godot renderer")
		quit(1)
		return
	DisplayServer.window_set_size(Vector2i(1600, 900))
	var main: Control = MainScene.instantiate()
	main.data_directory = DATA_DIRECTORY
	root.add_child(main)
	var startup_frames := 0
	while not main._data_initialized and startup_frames < 600:
		await process_frame
		startup_frames += 1
	if not main._data_initialized or main.map_label_layer == null:
		printerr("Map label frame profile could not initialize verified Europe data")
		main.queue_free()
		quit(1)
		return
	await _settle(30)
	print("Map label frame profile: renderer=%s (%s), viewport=%s, frames/phase=%d" % [
		RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_driver_name(),
		str(DisplayServer.window_get_size()), PROFILE_FRAMES])
	var pan_frames: Array[float] = []
	var camera_position: Vector2 = main.camera.camera_state.position
	main.camera.restore_view(camera_position, 1.5)
	await _settle(20)
	var layouts_before_pan: int = main.map_label_layer._layout_refresh_count
	for frame in PROFILE_FRAMES:
		var phase_start := Time.get_ticks_usec()
		var angle := float(frame) * 0.13
		main.camera.pan_by(Vector2(sin(angle) * 3.0, cos(angle * 0.7) * 2.0))
		await process_frame
		pan_frames.append(float(Time.get_ticks_usec() - phase_start) / 1000.0)
	await _settle(30)
	_print_summary("pan_1.5x", pan_frames,
		main.map_label_layer._layout_refresh_count - layouts_before_pan)
	var zoom_frames: Array[float] = []
	main.camera.restore_view(main.camera.camera_state.position, 1.0)
	await _settle(20)
	var layouts_before_zoom: int = main.map_label_layer._layout_refresh_count
	for frame in PROFILE_FRAMES:
		var phase_start := Time.get_ticks_usec()
		var zoom := lerpf(1.0, 2.0, float(frame) / float(PROFILE_FRAMES - 1))
		main.camera.restore_view(main.camera.camera_state.position, zoom)
		await process_frame
		zoom_frames.append(float(Time.get_ticks_usec() - phase_start) / 1000.0)
	await _settle(30)
	_print_summary("zoom_1.0_to_2.0x", zoom_frames,
		main.map_label_layer._layout_refresh_count - layouts_before_zoom)
	main.queue_free()
	await process_frame
	quit(0)


func _print_summary(phase: String, frame_times: Array[float], layout_calls: int) -> void:
	var ordered := frame_times.duplicate()
	ordered.sort()
	var total := 0.0
	for frame_time in frame_times:
		total += frame_time
	var mean_frame_ms := total / float(frame_times.size())
	var median_frame_ms: float = ordered[ordered.size() / 2]
	var p95_frame_ms: float = ordered[ceili(float(ordered.size()) * 0.95) - 1]
	var p99_frame_ms: float = ordered[ceili(float(ordered.size()) * 0.99) - 1]
	print("MAP_LABEL_PROFILE phase=%s frames=%d layout_solves=%d fps=%.2f mean_frame_ms=%.3f median_frame_ms=%.3f p95_frame_ms=%.3f p99_frame_ms=%.3f max_frame_ms=%.3f" % [
		phase, frame_times.size(), layout_calls, 1000.0 / mean_frame_ms,
		mean_frame_ms, median_frame_ms, p95_frame_ms, p99_frame_ms, ordered[-1]])


func _settle(frame_count: int) -> void:
	for _frame in frame_count:
		await process_frame
