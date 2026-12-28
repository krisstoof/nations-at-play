extends Node

const MainScene = preload("res://scenes/main.tscn")
const OUTPUT_RELATIVE := "artifacts/pr-151-coastal-evidence"
const PACKAGE_DEFINITIONS := [
	{"id": "before-151", "data": "res://data/generated/europe-game-5.1.1-prg-2025-before-151"},
	{"id": "after-151", "data": "res://data/generated/europe-game-5.1.1-prg-2025"},
]
const SEAM_BASELINE := {"id": "before-seam-fix",
	"data": "res://data/generated/europe-game-5.1.1-prg-2025-before-seam-fix"}
const SEAM_VIEW := {"id": "vistula_spit_seam", "center": Vector2(4937053.532, 3518921.483)}
const VIEW_DEFINITIONS := [
	{"id": "poland", "label": "Poland", "center": Vector2(4954153.048, 3251011.061), "zoom": 3.0},
	{"id": "gdansk_bay", "label": "Gdansk Bay", "center": Vector2(4895800.564, 3525888.588), "zoom": 24.0},
	{"id": "vistula_spit_canal", "label": "Vistula Spit and canal", "center": Vector2(4924616.024, 3511237.223), "zoom": 24.0},
	{"id": "hel", "label": "Hel Peninsula", "center": Vector2(4885528.888, 3540339.908), "zoom": 24.0},
	{"id": "vistula_mouth", "label": "Vistula mouth", "center": Vector2(4903280.697, 3509117.047), "zoom": 24.0},
]
const RESOLUTIONS := [Vector2i(1600, 900), Vector2i(1920, 1080)]

var _main: Node
var _records: Array[Dictionary] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var output_root := ProjectSettings.globalize_path("res://" + OUTPUT_RELATIVE)
	DirAccess.make_dir_recursive_absolute(output_root)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var packages := PACKAGE_DEFINITIONS.duplicate()
	if FileAccess.file_exists(str(SEAM_BASELINE.data).path_join("map_geometry.json")):
		packages.append(SEAM_BASELINE)
	for package in packages:
		_main = MainScene.instantiate()
		_main.set("data_directory", str(package.data))
		add_child(_main)
		var wait_frames := 0
		while not bool(_main.get("_data_initialized")) and wait_frames < 900:
			await RenderingServer.frame_post_draw
			wait_frames += 1
		if not bool(_main.get("_data_initialized")):
			printerr("COASTAL_CAPTURE_DATA_INIT_FAILED ", package.data)
			get_tree().quit(1)
			return
		for resolution in RESOLUTIONS:
			DisplayServer.window_set_size(resolution)
			for _frame in 12:
				await RenderingServer.frame_post_draw
			if package.id != SEAM_BASELINE.id:
				for view in VIEW_DEFINITIONS:
					var zoom := float(view.zoom)
					var zoom_mode := "zoom%dx" % roundi(zoom)
					if not await _capture_view(package, resolution, view, zoom, zoom_mode):
						get_tree().quit(1)
						return
			if package.id != "before-151":
				var camera: Node = _main.get("camera")
				var state: Variant = camera.get("camera_state")
				var meters_per_unit := float(_main.get("_map_data").get_metadata().get("meters_per_map_unit", 0.0))
				var trial_zoom := meters_per_unit / (float(state.base_scale) * 63.0)
				if not await _capture_view(package, resolution, SEAM_VIEW, trial_zoom, "trial-63m-per-px"):
					get_tree().quit(1)
					return
				if package.id == "after-151" and not await _capture_view(
						package, resolution, VIEW_DEFINITIONS[2], trial_zoom, "trial-63m-per-px"):
					get_tree().quit(1)
					return
		_main.queue_free()
		await RenderingServer.frame_post_draw
		_main = null
	var manifest_path := output_root.path_join("capture-manifest.json")
	var manifest := FileAccess.open(manifest_path, FileAccess.WRITE)
	if manifest == null:
		printerr("COASTAL_CAPTURE_MANIFEST_FAILED ", manifest_path)
		get_tree().quit(1)
		return
	manifest.store_string(JSON.stringify({"captures": _records}, "\t"))
	manifest.close()
	print("COASTAL_CAPTURE_COMPLETE count=", _records.size(), " output=", output_root)
	get_tree().quit(0)


func _capture_view(package: Dictionary, resolution: Vector2i, view: Dictionary,
		requested_zoom: float, zoom_mode: String) -> bool:
	var camera: Node = _main.get("camera")
	var renderer: Node = _main.get("renderer")
	var state: Variant = camera.get("camera_state")
	var metadata: Dictionary = _main.get("_map_data").get_metadata()
	var units_per_map_unit := float(metadata.get("meters_per_map_unit", 1000.0))
	var origin_easting := float(metadata.get("origin_easting_m", 0.0))
	var origin_northing := float(metadata.get("origin_northing_m", 0.0))
	var projected_center: Vector2 = view.center
	var map_center := Vector2((projected_center.x - origin_easting) / units_per_map_unit,
		(origin_northing - projected_center.y) / units_per_map_unit)
	var prior_max_zoom := float(state.max_zoom)
	if requested_zoom > prior_max_zoom:
		state.max_zoom = requested_zoom + 0.01
	var area_size: Vector2 = camera.get("size")
	var camera_position := area_size * 0.5 - map_center * float(state.base_scale) * requested_zoom
	var restored: bool = camera.restore_view(camera_position, requested_zoom)
	if not restored:
		printerr("COASTAL_CAPTURE_CAMERA_FAILED view=", view.id, " zoom=", requested_zoom)
		return false
	if renderer.has_method("set_lod_zoom"):
		renderer.set_lod_zoom(requested_zoom)
	for _frame in 12:
		await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var capture_relative := OUTPUT_RELATIVE.path_join(str(package.id)).path_join(
		"%dx%d" % [resolution.x, resolution.y])
	var capture_directory := ProjectSettings.globalize_path("res://" + capture_relative)
	DirAccess.make_dir_recursive_absolute(capture_directory)
	var file_name := "%s-%s.png" % [str(view.id), zoom_mode]
	var capture_path := capture_directory.path_join(file_name)
	var capture_error := image.save_png(capture_path)
	if capture_error != OK:
		printerr("COASTAL_CAPTURE_WRITE_FAILED ", capture_path, " error=", capture_error)
		return false
	var effective_scale := float(state.base_scale) * requested_zoom
	var meters_per_camera_pixel := units_per_map_unit / effective_scale
	var output_pixels_per_camera_pixel := float(image.get_width()) / maxf(area_size.x, 1.0)
	var record := {
		"package": package.id,
		"view": view.id,
		"resolution": [image.get_width(), image.get_height()],
		"camera_viewport_px": [int(area_size.x), int(area_size.y)],
		"output_pixels_per_camera_pixel": output_pixels_per_camera_pixel,
		"requested_zoom": requested_zoom,
		"zoom_mode": zoom_mode,
		"production_max_zoom": prior_max_zoom,
		"camera_base_scale_px_per_map_unit": float(state.base_scale),
		"meters_per_map_unit": units_per_map_unit,
		"meters_per_pixel": meters_per_camera_pixel,
		"meters_per_output_pixel": meters_per_camera_pixel / output_pixels_per_camera_pixel,
		"visible_extent_map_units": [area_size.x / effective_scale, area_size.y / effective_scale],
		"visible_extent_m": [area_size.x * units_per_map_unit / effective_scale,
			area_size.y * units_per_map_unit / effective_scale],
		"projected_center_epsg3035_m": [projected_center.x, projected_center.y],
		"actual_center_map_units": [state.screen_to_map(state.viewport_size * 0.5).x,
			state.screen_to_map(state.viewport_size * 0.5).y],
		"active_lod": int(renderer.call("get_active_adm2_lod")) if renderer.has_method("get_active_adm2_lod") else -1,
		"hydrography_segments": renderer.get_hydrography_segment_count(renderer.get_active_adm2_lod()),
		"capture": capture_relative.path_join(file_name),
	}
	_records.append(record)
	print("COASTAL_CAPTURE ", JSON.stringify(record))
	state.max_zoom = prior_max_zoom
	return true
