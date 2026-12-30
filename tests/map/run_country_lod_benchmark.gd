extends SceneTree

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const MapRenderer = preload("res://scripts/map/map_renderer.gd")
const DATA_DIRECTORY := "res://data/generated/europe-game-5.1.1-prg-2025"
const ZOOM_ROUTE := [1.0, 1.66, 4.0, 8.0, 7.1, 6.99, 3.49, 1.0]
const TRANSITIONS_PER_SAMPLE := 80000
const SAMPLE_COUNT := 3


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var data := MapData.new()
	var meshes := MeshData.new()
	if data.load_from_directory(DATA_DIRECTORY) != OK \
			or meshes.load_from_directory(DATA_DIRECTORY, data) != OK:
		printerr("LOD benchmark data load failed: ", data.get_last_error(), " ", meshes.get_last_error())
		quit(1)
		return
	var renderer := MapRenderer.new()
	root.add_child(renderer)
	if renderer.build(data, meshes) != OK:
		printerr("LOD benchmark renderer setup failed")
		renderer.queue_free()
		quit(1)
		return
	var samples: Array[float] = []
	_measure_current(renderer, 12000)
	for sample in SAMPLE_COUNT:
		samples.append(_measure_current(renderer, TRANSITIONS_PER_SAMPLE))
	print("Strategic zoom benchmark: %d regions, %d ADM0 segments, %d transitions per sample" % [
		data.get_region_ids().size(), renderer.get_country_border_segment_count(), TRANSITIONS_PER_SAMPLE])
	print("Median %.3f ms, range %.3f to %.3f ms" % [_median(samples), _minimum(samples), _maximum(samples)])
	renderer.queue_free()
	await process_frame
	quit(0)


func _measure_current(renderer: MapRenderer, transition_count: int) -> float:
	renderer.set_lod_zoom(1.0)
	var start := Time.get_ticks_usec()
	for index in transition_count:
		renderer.set_lod_zoom(ZOOM_ROUTE[index % ZOOM_ROUTE.size()])
	return float(Time.get_ticks_usec() - start) / 1000.0


func _median(values: Array[float]) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


func _minimum(values: Array[float]) -> float:
	var result := values[0]
	for value in values:
		result = minf(result, value)
	return result


func _maximum(values: Array[float]) -> float:
	var result := values[0]
	for value in values:
		result = maxf(result, value)
	return result
