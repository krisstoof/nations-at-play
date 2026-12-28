extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const DEFAULT_DATA_DIRECTORY := "res://.godot/pr-203-context/final-map"
const DEFAULT_OUTPUT_DIRECTORY := "res://artifacts/pr-203-europe-context"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Context map screenshots require the graphical Godot renderer")
		quit(1)
		return
	var settings := _parse_arguments(OS.get_cmdline_user_args())
	var output_directory := str(settings.output)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_directory))
	for resolution in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		DisplayServer.window_set_size(resolution)
		var main := MainScene.instantiate()
		main.set("data_directory", str(settings.data))
		root.add_child(main)
		var frames := 0
		while not bool(main.get("_data_initialized")) and frames < 900:
			await RenderingServer.frame_post_draw
			frames += 1
		if not bool(main.get("_data_initialized")):
			printerr("Context map failed to initialize at ", resolution)
			main.queue_free()
			quit(1)
			return
		var camera: Node = main.get("camera")
		var renderer: Node = main.get("renderer")
		var selection: Node = main.get("selection_controller")
		var germany = renderer.get_region("ADM0-DE")
		if camera == null or germany == null or selection == null:
			printerr("Could not find the country selection controls")
			main.queue_free()
			quit(1)
			return
		var state = camera.get_camera_state()
		var initial_position: Vector2 = state.fit_rect.get_center() \
			- renderer.get_camera_bounds().get_center() * state.base_scale * state.min_zoom
		camera.restore_view(initial_position, state.min_zoom)
		camera.click_requested.emit(camera.map_to_screen(germany.get_interior_anchor()))
		await RenderingServer.frame_post_draw
		var info_controller: Node = main.get("region_info_controller")
		if selection.get_selected_region_id() != "ADM0-DE" or not info_controller.is_open():
			printerr("Could not open the country panel for the max-zoom-out capture")
			main.queue_free()
			quit(1)
			return
		camera.set_fit_rect(main.call("get_camera_fit_rect"))
		state = camera.get_camera_state()
		var camera_bounds: Rect2 = renderer.get_camera_bounds()
		var target_position: Vector2 = state.fit_rect.get_center() \
			- camera_bounds.get_center() * state.base_scale * state.min_zoom
		if not camera.restore_view(target_position, state.min_zoom):
			printerr("Camera rejected its calculated maximum zoom-out")
			main.queue_free()
			quit(1)
			return
		for _frame in 6:
			await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var file_path := "%s/max-zoom-%dx%d.png" % [output_directory, resolution.x, resolution.y]
		if image.get_size() != resolution or image.save_png(file_path) != OK:
			printerr("Could not save context screenshot: ", file_path, " size=", image.get_size())
			main.queue_free()
			quit(1)
			return
		print("CONTEXT_CAPTURE PASS resolution=%s zoom=%.5f selected=%s panel_open=%s path=%s" % [
			resolution, state.min_zoom, selection.get_selected_region_id(), info_controller.is_open(), file_path])
		main.queue_free()
		await RenderingServer.frame_post_draw
	quit(0)


func _parse_arguments(arguments: PackedStringArray) -> Dictionary:
	var result := {"data": DEFAULT_DATA_DIRECTORY, "output": DEFAULT_OUTPUT_DIRECTORY}
	for argument in arguments:
		var key_value := argument.trim_prefix("--").split("=", false, 1)
		if key_value.size() == 2 and result.has(key_value[0]):
			result[key_value[0]] = key_value[1]
	return result
