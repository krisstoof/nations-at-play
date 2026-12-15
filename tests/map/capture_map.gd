extends SceneTree

const MAIN = preload("res://scenes/main.tscn")


func _initialize() -> void:
	capture.call_deferred()


func capture() -> void:
	if "--fixture" in OS.get_cmdline_user_args():
		await capture_fixture()
		return
	var start := Time.get_ticks_msec()
	var main := MAIN.instantiate()
	root.add_child(main)
	for i in 12:
		await RenderingServer.frame_post_draw
		if not main.get_node("StatusOverlay").visible:
			break
	if main.get_node("StatusOverlay").visible:
		quit(1)
		return
	print("First map frame ms: ", Time.get_ticks_msec() - start)
	print("Window: ", root.size, " logical: ", main.size)
	print("Adapter: ", RenderingServer.get_video_adapter_name(), " driver: ", RenderingServer.get_current_rendering_driver_name())
	for i in 90:
		await RenderingServer.frame_post_draw
	var from := Time.get_ticks_usec()
	for i in 120:
		await RenderingServer.frame_post_draw
	print("120 frame FPS: ", 120000000.0 / (Time.get_ticks_usec() - from),
		" calls: ", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		" static bytes: ", OS.get_static_memory_usage(), " peak: ", OS.get_static_memory_peak_usage(),
		" video: ", Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED),
		" nodes: ", get_node_count())
	var image := root.get_texture().get_image()
	if image.save_png("res://.godot/poland.png") != OK:
		quit(1)
		return
	root.size = Vector2i(850, 710)
	for i in 10:
		await RenderingServer.frame_post_draw
	image = root.get_texture().get_image()
	print("Resized: ", image.get_size())
	quit(image.save_png("res://.godot/poland-resized.png"))


func capture_fixture() -> void:
	var fixture := preload("res://tests/map/map_fixture.gd").new()
	var renderer := preload("res://scripts/map/map_renderer.gd").new()
	var large := preload("res://scripts/map/region_map_view.gd").new()
	if fixture.setup() != OK or fixture.load_mesh(fixture.source) != OK:
		quit(1)
		return
	fixture.cleanup()
	if renderer.build(fixture.data, fixture.meshes) != OK:
		quit(1)
		return
	root.add_child(renderer)
	renderer.scale = Vector2(150, 150)
	renderer.position = Vector2(100, 100)
	# The only visible face uses vertex indices 65535, 65536, 65537.
	if large.build("test", [[fixture.large_buffer()]], Color.RED) != OK:
		quit(1)
		return
	root.add_child(large)
	large.position = Vector2(1600, 900)
	large.scale = Vector2(60, 60)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image.save_png("res://.godot/mesh-fixture.png") != OK:
		quit(1)
		return
	var bg := image.get_pixel(10, 10)
	var fill := image.get_pixel(180, 160)
	var hole := image.get_pixel(400, 400)
	var gap := image.get_pixel(850, 150)
	var island := image.get_pixel(1050, 150)
	var high := image.get_pixel(1400, 700)
	print("Pixel check: fill ", fill, " hole ", hole, " gap ", gap, " island ", island, " high ", high)
	quit(0 if fill != bg and fill == island and bg == hole and bg == gap and high == Color.RED else 1)
