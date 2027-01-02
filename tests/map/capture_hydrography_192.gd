extends Node

const MainScene = preload("res://scenes/main.tscn")
const DEFAULT_MAP_DATA := "res://data/generated/europe-game-5.1.1-prg-2025"
const OUTPUT := "artifacts/pr-192-hydrography-acceptance"
const RESOLUTIONS := [Vector2i(1600, 900), Vector2i(1920, 1080)]
const VIEWS := [
	{"id": "europe", "center": Vector2(4954153.048, 3251011.061), "zoom": 3.0},
	{"id": "mazury", "center": Vector2(5079703.587, 3471089.933), "zoom": 24.0},
	{"id": "gdansk_bay", "center": Vector2(4895800.564, 3525888.588), "zoom": 24.0},
	{"id": "vistula_spit", "center": Vector2(4924616.024, 3511237.223), "zoom": 24.0},
	{"id": "hel", "center": Vector2(4885528.888, 3540339.908), "zoom": 24.0},
	{"id": "vistula_mouth", "center": Vector2(4903280.697, 3509117.047), "zoom": 24.0},
	{"id": "poland_border", "center": Vector2(4630812.149, 3258630.222), "zoom": 12.0},
]

var _records: Array[Dictionary] = []


func _ready() -> void:
	call_deferred("_capture_all")


func _capture_all() -> void:
	var output_root := ProjectSettings.globalize_path("res://" + OUTPUT)
	DirAccess.make_dir_recursive_absolute(output_root)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var map_data_dir := OS.get_environment("NATIONS_GAME_MAP_DIR")
	if not map_data_dir.is_empty() and not map_data_dir.begins_with("res://") \
			and not map_data_dir.is_absolute_path():
		map_data_dir = ProjectSettings.globalize_path("res://" + map_data_dir)
	var main: Node = MainScene.instantiate()
	if not map_data_dir.is_empty():
		main.set("data_directory", map_data_dir)
	add_child(main)
	var wait_frames := 0
	while not bool(main.get("_data_initialized")) and wait_frames < 900:
		await RenderingServer.frame_post_draw
		wait_frames += 1
	if not bool(main.get("_data_initialized")):
		printerr("HYDROGRAPHY_CAPTURE_DATA_INIT_FAILED ", main.get("data_directory"))
		get_tree().quit(1)
		return
	if OS.get_environment("NATIONS_GAME_MAP_DIR").is_empty() \
			and str(main.get("data_directory")) != DEFAULT_MAP_DATA:
		printerr("HYDROGRAPHY_CAPTURE_UNEXPECTED_DEFAULT_DATA_DIRECTORY ",
			main.get("data_directory"))
		get_tree().quit(1)
		return
	print("HYDROGRAPHY_CAPTURE_DATA_DIRECTORY ", main.get("data_directory"),
		" environment_override=", not OS.get_environment("NATIONS_GAME_MAP_DIR").is_empty())
	for resolution in RESOLUTIONS:
		DisplayServer.window_set_size(resolution)
		for _frame in 12:
			await RenderingServer.frame_post_draw
		for view in VIEWS:
			if not await _capture_view(main, resolution, view):
				get_tree().quit(1)
				return
	var manifest := FileAccess.open(output_root.path_join("capture-manifest.json"), FileAccess.WRITE)
	if manifest == null:
		printerr("HYDROGRAPHY_CAPTURE_MANIFEST_FAILED ", output_root)
		get_tree().quit(1)
		return
	manifest.store_string(JSON.stringify({"captures": _records}, "\t"))
	manifest.close()
	var comparison := FileAccess.open(output_root.path_join("comparison-manifest.json"),
		FileAccess.WRITE)
	if comparison == null:
		printerr("HYDROGRAPHY_CAPTURE_COMPARISON_MANIFEST_FAILED ", output_root)
		get_tree().quit(1)
		return
	var comparison_records: Array[Dictionary] = []
	for resolution in RESOLUTIONS:
		for view_id in ["gdansk_bay", "vistula_mouth"]:
			comparison_records.append({"resolution": [resolution.x, resolution.y],
				"view": view_id,
				"before": OUTPUT.path_join("before").path_join("%dx%d" % [resolution.x,
					resolution.y]).path_join(str(view_id) + ".png"),
				"after": OUTPUT.path_join("%dx%d" % [resolution.x, resolution.y]).path_join(
					str(view_id) + ".png")})
	comparison.store_string(JSON.stringify({"comparisons": comparison_records}, "\t"))
	comparison.close()
	print("HYDROGRAPHY_CAPTURE_COMPLETE resolutions=1600x900,1920x1080 views=%d" % VIEWS.size())
	get_tree().quit(0)


func _capture_view(main: Node, resolution: Vector2i, view: Dictionary) -> bool:
	var camera: Node = main.get("camera")
	var state: Variant = camera.get("camera_state")
	var metadata: Dictionary = main.get("_map_data").get_metadata()
	var units_per_map_unit := float(metadata.get("meters_per_map_unit", 1000.0))
	var origin_easting := float(metadata.get("origin_easting_m", 0.0))
	var origin_northing := float(metadata.get("origin_northing_m", 0.0))
	var projected_center: Vector2 = view.center
	var map_center := Vector2((projected_center.x - origin_easting) / units_per_map_unit,
		(origin_northing - projected_center.y) / units_per_map_unit)
	var zoom := float(view.zoom)
	if zoom > float(state.max_zoom):
		state.max_zoom = zoom + 0.01
	var area_size: Vector2 = camera.get("size")
	var position := area_size * 0.5 - map_center * float(state.base_scale) * zoom
	if not camera.restore_view(position, zoom):
		printerr("HYDROGRAPHY_CAPTURE_CAMERA_FAILED view=", view.id)
		return false
	var renderer: Node = main.get("renderer")
	var visible_map_rect: Rect2 = camera.get_visible_map_rect()
	var hydrography: Dictionary = main.get("_map_data").get_hydrography()
	for _frame in 12:
		await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image.get_size() != resolution:
		printerr("HYDROGRAPHY_CAPTURE_SIZE_FAILED expected=", resolution, " actual=", image.get_size())
		return false
	var directory := ProjectSettings.globalize_path("res://" + OUTPUT.path_join(
		"%dx%d" % [resolution.x, resolution.y]))
	DirAccess.make_dir_recursive_absolute(directory)
	var path := directory.path_join(str(view.id) + ".png")
	if image.save_png(path) != OK:
		printerr("HYDROGRAPHY_CAPTURE_WRITE_FAILED ", path)
		return false
	var record := {"resolution": [image.get_width(), image.get_height()], "view": view.id,
		"meters_per_pixel": camera.get_meters_per_pixel(zoom),
		"active_lod": renderer.get_hydrography_lod(),
		"river_segments": renderer.get_hydrography_segment_count(renderer.get_hydrography_lod()),
		"visible_rivers": _visible_hydrography_ids(hydrography, "rivers",
			renderer.get_visible_main_river_ids(), visible_map_rect),
		"visible_lakes": _visible_hydrography_ids(hydrography, "lakes",
			renderer.get_visible_lake_ids(), visible_map_rect),
		"visible_labels": main.get("map_label_layer").get_visible_label_ids(),
		"data_directory": main.get("data_directory"),
		"capture": OUTPUT.path_join("%dx%d" % [resolution.x, resolution.y]).path_join(
			str(view.id) + ".png")}
	_records.append(record)
	print("HYDROGRAPHY_CAPTURE ", JSON.stringify(record))
	return true


func _visible_hydrography_ids(product: Dictionary, collection_key: String,
		styled_ids: Array[String], visible_rect: Rect2) -> Array[String]:
	var result: Array[String] = []
	for feature in product.get(collection_key, []):
		var feature_id := str(feature.get("id", ""))
		if not styled_ids.has(feature_id):
			continue
		var is_visible := false
		if collection_key == "rivers":
			for line in feature.get("geometry", []):
				if _line_intersects_rect(line, visible_rect):
					is_visible = true
					break
		else:
			for polygon in feature.get("geometry", []):
				var exterior: Array = polygon.get("exterior", [])
				if _line_intersects_rect(exterior, visible_rect):
					is_visible = true
					break
				var ring := PackedVector2Array()
				for point in exterior:
					ring.append(Vector2(float(point[0]), float(point[1])))
				if ring.size() >= 4 and Geometry2D.is_point_in_polygon(
						visible_rect.get_center(), ring):
					is_visible = true
					break
		if is_visible:
			result.append(feature_id)
	result.sort()
	return result


func _line_intersects_rect(points: Array, visible_rect: Rect2) -> bool:
	if points.size() < 2:
		return false
	var previous := Vector2(float(points[0][0]), float(points[0][1]))
	if visible_rect.has_point(previous):
		return true
	var corners := [visible_rect.position, visible_rect.position + Vector2(visible_rect.size.x, 0),
		visible_rect.end, visible_rect.position + Vector2(0, visible_rect.size.y)]
	for index in range(1, points.size()):
		var current := Vector2(float(points[index][0]), float(points[index][1]))
		if visible_rect.has_point(current):
			return true
		for edge_index in corners.size():
			if Geometry2D.segment_intersects_segment(previous, current, corners[edge_index],
					corners[(edge_index + 1) % corners.size()]) != null:
				return true
		previous = current
	return false
