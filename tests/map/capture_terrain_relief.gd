extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const Modes = preload("res://scripts/map/modes/map_mode_controller.gd")
const Relief = preload("res://scripts/map/terrain_relief.gd")
const OUTPUT := "res://artifacts/pr-191-relief"
const VIEWS := [
	["alps", Vector2(4480000, 2620000), 2.4, 4000, ""],
	["poland", Vector2(4870000, 3120000), 6.0, 1000, ""],
	["malopolskie", Vector2(4962000, 2954000), 22.0, 500, "PL-ADM1-12"],
	["vistula-spit", Vector2(4924616, 3511237), 24.0, 500, ""],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		_fail("The graphical renderer is required")
		return
	var main := MainScene.instantiate()
	root.add_child(main)
	for _frame in 900:
		if main.get("_data_initialized"):
			break
		await RenderingServer.frame_post_draw
	if not main.get("_data_initialized"):
		_fail("Map did not initialize")
		return
	main.simulation_runner.clock.set_paused(true)
	var relief: Relief = main.renderer.terrain_relief
	var metadata: Dictionary = main.get("_map_data").get_metadata()
	var origin := Vector2(metadata.origin_easting_m, metadata.origin_northing_m)
	for resolution in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		DisplayServer.window_set_size(resolution)
		await _draw_frames()
		var output := OUTPUT.path_join("%dx%d" % [resolution.x, resolution.y])
		DirAccess.make_dir_recursive_absolute(output)
		for view: Array in VIEWS:
			var selection = main.selection_controller.get_selection_state()
			if view[4] == "":
				selection.clear()
			else:
				selection.select(view[4])
			await _draw_frames()
			var projected: Vector2 = view[1]
			var center := (projected - origin) / float(metadata.meters_per_map_unit)
			center.y *= -1.0
			var zoom: float = view[2]
			var camera = main.camera
			if not camera.restore_view(camera.size * 0.5 - center * camera.camera_state.base_scale * zoom, zoom):
				_fail("Camera rejected " + str(view[0]))
				return
			relief.set_enabled(false)
			await _draw_frames()
			var flat := root.get_texture().get_image()
			if relief.get_active_spacing() != 0:
				_fail("Disabling relief did not restore the flat map")
				return
			if not _save(flat, resolution, output, view[0], "off"):
				return
			relief.set_enabled(true)
			relief.set_strength(Relief.SUBTLE)
			for _frame in 300:
				await RenderingServer.frame_post_draw
				if relief.get_active_spacing() == view[3]:
					break
			await _draw_frames()
			var subtle := root.get_texture().get_image()
			if relief.get_active_spacing() != view[3] or subtle.get_data() == flat.get_data():
				_fail("Missing level or visual effect for %s (got %d, expected %d, m/px %.1f)" %
					[view[0], relief.get_active_spacing(), view[3], relief.get("_meters_per_pixel")])
				return
			if not _save(subtle, resolution, output, view[0], "subtle"):
				return
			if view[0] == "vistula-spit":
				for water: Vector2 in [Vector2(3143.8912, 2428.9382), Vector2(3144.7011, 2418.2477)]:
					var screen := Vector2i(camera.map_to_viewport(water))
					if not Rect2i(Vector2i.ZERO, resolution).has_point(screen) \
							or flat.get_pixelv(screen) != subtle.get_pixelv(screen) \
							or not main.selection_controller.get_hit_tester().find_region(water).is_empty():
						_fail("Relief touched Vistula Lagoon or Baltic water")
						return
				continue
			relief.set_strength(Relief.STRONG)
			await _draw_frames()
			if not _save(root.get_texture().get_image(), resolution, output, view[0], "strong"):
				return
			if selection.get_selected_region_id() != view[4]:
				_fail("Relief changed selection")
				return
			if view[0] == "malopolskie":
				camera.pan_by(Vector2(24, 0))
				var material: ShaderMaterial = main.renderer.get_region(view[4]).material
				if material.get_shader_parameter("map_canvas_origin") != main.renderer.get_global_transform().origin:
					_fail("Relief lost its registration during a pan")
					return
				camera.pan_by(Vector2(-24, 0))
				# Keep the same camera while previewing the other raster level.
				relief.set_view(main.renderer.get_global_transform(), 1000.0, camera.get_visible_map_rect())
				for _frame in 300:
					await RenderingServer.frame_post_draw
					if relief.get_active_spacing() == 1000:
						break
				relief.set_strength(Relief.SUBTLE)
				await _draw_frames()
				if relief.get_active_spacing() != 1000:
					_fail("Could not preview the 1000 m product at the province view")
					return
				if not _save(root.get_texture().get_image(), resolution, output, view[0], "subtle-1000m"):
					return
				main.map_mode_controller.set_mode(Modes.Mode.POPULATION)
				await _draw_frames()
				if relief.get_active_spacing() != 0:
					_fail("Analytical mode still has relief")
					return
				main.map_mode_controller.set_mode(Modes.Mode.ADMINISTRATIVE)
		print("RELIEF_CAPTURE PASS ", resolution)
	# Revisit the same location across both thresholds and wait for each result.
	var camera = main.camera
	var camera_state = camera.camera_state
	var fixed_center: Vector2 = camera_state.screen_to_map(camera.size * 0.5)
	for _cycle in 10:
		for zoom: float in [1.0, 24.0]:
			if not camera.restore_view(camera.size * 0.5 - fixed_center * camera_state.base_scale * zoom, zoom):
				_fail("Camera rejected the repeat zoom")
				return
			var expected := 4000 if zoom == 1.0 else 500
			for _frame in 300:
				await RenderingServer.frame_post_draw
				if relief.get_active_spacing() == expected:
					break
			if relief.get_active_spacing() != expected:
				_fail("Stale relief after a repeat zoom")
				return
	print("RELIEF_CAPTURE PASS ten zoom returns")
	var missing := Relief.new()
	missing.configure(metadata, OUTPUT.path_join("missing"))
	missing.set_view(main.renderer.get_global_transform(), 300.0, camera.get_visible_map_rect())
	if missing.get_active_spacing() != 0 or missing.is_processing():
		missing.free()
		_fail("Missing relief did not fall back to a flat map")
		return
	missing.free()
	print("RELIEF_CAPTURE PASS missing source")
	quit(0)


func _draw_frames() -> void:
	for _frame in 12:
		await RenderingServer.frame_post_draw


func _save(image: Image, resolution: Vector2i, output: String, view: String, style: String) -> bool:
	if image.get_size() != resolution or image.save_png(output.path_join("%s-%s.png" % [view, style])) != OK:
		_fail("Capture failed for %s / %s: %s" % [view, style, image.get_size()])
		return false
	return true


func _fail(message: String) -> void:
	printerr("RELIEF_CAPTURE FAIL ", message)
	quit(1)
