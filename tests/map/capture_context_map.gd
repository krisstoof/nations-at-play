extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const DEFAULT_DATA_DIRECTORY := "res://data/generated/europe-game-5.1.1-prg-2025"
const DEFAULT_OUTPUT_DIRECTORY := "res://artifacts/pr-203-europe-context"
const COASTAL_CENTERS := {
	"hel": Vector2(4885528.888, 3540339.908),
	"vistula-spit": Vector2(4924616.024, 3511237.223),
}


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
		await create_timer(0.25).timeout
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
		var labels: Node = main.get("map_label_layer")
		if labels != null:
			var country_labels: Array[String] = []
			for label_id in labels.get_visible_label_ids():
				if str(label_id).ends_with(":country"):
					country_labels.append(str(label_id))
			print("CONTEXT_COUNTRY_LABELS resolution=%s ids=%s" % [resolution, country_labels])
			for required_country in ["DE", "ES", "FR", "GB", "IT", "NO", "PL", "RU", "SE", "UA"]:
				if not country_labels.has(required_country + ":country"):
					printerr("Maximum zoom-out is missing the ", required_country, " country label at ", resolution)
					main.queue_free()
					quit(1)
					return
			for first_index in country_labels.size():
				var first_rect: Rect2 = labels.get_label_rect(country_labels[first_index])
				for second_index in range(first_index + 1, country_labels.size()):
					var second_rect: Rect2 = labels.get_label_rect(country_labels[second_index])
					if first_rect.grow(1.5).intersects(second_rect.grow(1.5)):
						printerr("Country labels overlap at ", resolution, ": ",
							country_labels[first_index], " / ", country_labels[second_index])
						main.queue_free()
						quit(1)
						return

		if settings.strategic == "on" or resolution == Vector2i(1920, 1080):
			info_controller.close_panel()
			camera.set_fit_rect(main.call("get_camera_fit_rect"))
			state = camera.get_camera_state()
			var center_position: Vector2 = state.fit_rect.get_center() \
				- renderer.get_camera_bounds().get_center() * state.base_scale * state.min_zoom
			camera.restore_view(center_position, state.min_zoom)
			var poland_view = renderer.get_region("PL-ADM1-14")
			var poland_bounds: Rect2 = main.get("_poland_map_bounds")
			if poland_view == null or not poland_bounds.has_area():
				printerr("Could not find the Poland geometry for the close-up capture")
				main.queue_free()
				quit(1)
				return
			camera.click_requested.emit(camera.map_to_screen(poland_view.get_interior_anchor()))
			await RenderingServer.frame_post_draw
			if selection.get_selected_region_id() != "ADM0-PL" or not info_controller.is_open():
				printerr("Could not open the Poland panel for the close-up capture")
				main.queue_free()
				quit(1)
				return
			camera.set_fit_rect(main.call("get_camera_fit_rect"))
			state = camera.get_camera_state()
			var poland_zoom := clampf(5.0, state.min_zoom, state.max_zoom)
			var poland_position: Vector2 = state.fit_rect.get_center() \
				- poland_bounds.get_center() * state.base_scale * poland_zoom
			if not camera.restore_view(poland_position, poland_zoom):
				printerr("Camera rejected the Poland close-up")
				main.queue_free()
				quit(1)
				return
			if settings.strategic == "on":
				camera.click_requested.emit(camera.map_to_screen(poland_view.get_interior_anchor()))
				if selection.get_selected_region_id() != "PL-ADM1-14":
					printerr("Could not select the same ADM1 region for the close-up")
					main.queue_free()
					quit(1)
					return
			for _frame in 6:
				await RenderingServer.frame_post_draw
			await create_timer(0.25).timeout
			await RenderingServer.frame_post_draw
			var poland_image := root.get_texture().get_image()
			var poland_path := "%s/poland-closeup-%dx%d.png" % [output_directory,
				resolution.x, resolution.y]
			if poland_image.get_size() != resolution or poland_image.save_png(poland_path) != OK:
				printerr("Could not save Poland close-up: ", poland_path)
				main.queue_free()
				quit(1)
				return
			print("POLAND_CAPTURE PASS resolution=%s zoom=%.2f selected=%s panel_open=%s path=%s" % [
				resolution, poland_zoom, selection.get_selected_region_id(),
				info_controller.is_open(), poland_path])
		if settings.strategic == "on":
			info_controller.close_panel()
			await process_frame
			camera.set_fit_rect(main.call("get_camera_fit_rect"))
			if not await _capture_coast(main, resolution, output_directory):
				main.queue_free()
				quit(1)
				return
		main.queue_free()
		await RenderingServer.frame_post_draw
	quit(0)


func _capture_coast(main: Node, resolution: Vector2i, output_directory: String) -> bool:
	var metadata: Dictionary = main.get("_map_data").get_metadata()
	var origin := Vector2(metadata.origin_easting_m, metadata.origin_northing_m)
	var camera: Node = main.get("camera")
	var state = camera.get_camera_state()
	for view_id: String in COASTAL_CENTERS:
		var center: Vector2 = (COASTAL_CENTERS[view_id] - origin) / Vector2(1000, -1000)
		var position: Vector2 = state.fit_rect.get_center() - center * state.base_scale * state.max_zoom
		if not camera.restore_view(position, state.max_zoom):
			printerr("Camera rejected coastal view: ", view_id)
			return false
		for _frame in 6:
			await RenderingServer.frame_post_draw
		await create_timer(0.25).timeout
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var file_path := "%s/%s-%dx%d.png" % [output_directory, view_id, resolution.x, resolution.y]
		if image.get_size() != resolution or image.save_png(file_path) != OK:
			printerr("Could not save coastal screenshot: ", file_path)
			return false
		print("COASTAL_CAPTURE PASS resolution=", resolution, " zoom=", state.max_zoom, " path=", file_path)
	return true


func _parse_arguments(arguments: PackedStringArray) -> Dictionary:
	var result := {"data": DEFAULT_DATA_DIRECTORY, "output": DEFAULT_OUTPUT_DIRECTORY, "strategic": "off"}
	for argument in arguments:
		var key_value := argument.trim_prefix("--").split("=", false, 1)
		if key_value.size() == 2 and result.has(key_value[0]):
			result[key_value[0]] = key_value[1]
	return result
