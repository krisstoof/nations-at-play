extends Node2D

const MapData = preload("res://scripts/data/map_data_loader.gd")
const MeshData = preload("res://scripts/data/map_mesh_loader.gd")
const MapContextData = preload("res://scripts/data/map_context_data_loader.gd")
const RegionView = preload("res://scripts/map/region_map_view.gd")
const ContextLandLayer = preload("res://scripts/map/context_land_layer.gd")
const SelectionOverlay = preload("res://scripts/map/region_selection_overlay.gd")
const CountryBorderLayer = preload("res://scripts/map/country_border_layer.gd")
const BorderTiles = preload("res://scripts/map/border_mesh_tiles.gd")
const MapLodState = preload("res://scripts/map/map_lod_state.gd")
const RegionStyle = preload("res://scripts/map/map_region_style.gd")
const TerrainRelief = preload("res://scripts/map/terrain_relief.gd")
const HydrographyLayer = preload("res://scripts/map/hydrography_layer.gd")
const Adm1StreamWorker = preload("res://scripts/data/adm1_package_stream_worker.gd")

const LAND_Z_INDEX := 0
const HYDROGRAPHY_Z_INDEX := 1
const BORDER_Z_INDEX := 2
const ALLIANCE_Z_INDEX := 3
const SELECTION_Z_INDEX := 4

signal adm1_country_ready(country_id: String, prepared_hit_regions: Dictionary)
signal adm1_country_unloaded(country_id: String)
signal adm1_package_failed(country_id: String, reason: String)

const ADM1_CACHE_BUDGET_BYTES := 128 * 1024 * 1024
const ADM1_MAIN_THREAD_SLICE_USEC := 3000

# Stable IDs choose swatches independently of the source feature order.
const PALETTE := [
	"82a59a", "bdac7e", "85a7b6", "be9985", "96ae81", "9b90a8", "c49e87", "baa1b8",
	"87aba5", "a7b684", "88a1bc", "c4ae83", "849cbc", "b79eab", "9098b5", "90b59d"
]
const COUNTRY_PALETTE := [
	"c78e8e", "c7c78e", "8ec78e", "8ec7c7", "8e8ec7", "c78ec7"
]

var _layer: Node2D
var _views := {}
var _bounds := Rect2()
var _camera_bounds := Rect2()
var _selection_overlay: SelectionOverlay
var _selected_id := ""
var _country_border_layer: CountryBorderLayer
var _alliance_border_overlay: MeshInstance2D
var _alliance_country_ids: Array[String] = []
var _administrative_borders: Node2D
var _hydrography_layers: Array[Node2D] = []
var _hydrography_segment_counts: Array[int] = []
var _water_hydrography_layer: HydrographyLayer
var _hydrography_style_mode := "administrative"
var _current_meters_per_pixel := INF
var _context_land_layer: ContextLandLayer
var _country_fill_colors := {}
var _region_country_ids := {}
var _region_admin_levels := {}
var _administrative_fill_colors := {}
var _administrative_border_layers := {}
var _operational_front_orders: Array[Dictionary] = []
var _operational_front_overlays: Dictionary = {}
var _operational_front_effective_scale := 1.0
var _player_country_id := ""
var _administrative_mode_active := true
var _selected_effective_scale := 1.0
var _map_data: MapData
var _mesh_data: MeshData
var _context_data: MapContextData
var _lod_state := MapLodState.new()
var terrain_relief: TerrainRelief
var _last_adm1_load_diagnostics := {}
var _relief_material: ShaderMaterial
var _adm1_stream_worker := Adm1StreamWorker.new()
var _adm1_cache_budget_bytes := ADM1_CACHE_BUDGET_BYTES:
	set(value):
		var increased := value > _adm1_cache_budget_bytes
		var decreased := value < _adm1_cache_budget_bytes
		_adm1_cache_budget_bytes = maxi(value, 0)
		if increased:
			_retry_budget_blocked_adm1_requests()
		elif decreased:
			if not _make_adm1_cache_room(0):
				_adm1_cache_budget_bytes = _adm1_current_accounted_bytes()
			_adm1_cache_high_water_bytes = _adm1_current_accounted_bytes()
var _adm1_stream_thread: Thread
var _adm1_worker_active := false
var _adm1_worker_country_id := ""
var _adm1_worker_generation := -1
var _adm1_worker_data_generation := -1
var _adm1_data_generation := 0
var _adm1_worker_planned_peak_bytes := 0
var _adm1_stream_generation := 0
var _adm1_stream_signature := ""
var _adm1_desired_country_ids := {}
var _adm1_stream_queue: Array[String] = []
var _adm1_queued_country_ids := {}
var _adm1_budget_blocked_country_ids := {}
var _adm1_stage := {}
var _adm1_stage_reserved_peak_bytes := 0
var _adm1_outline_reserved_by_region := {}
var _adm1_cache_entries := {}
var _adm1_cache_resident_bytes := 0
var _adm1_cache_high_water_bytes := 0
var _adm1_cache_hits := 0
var _adm1_cache_evictions := 0
var _adm1_stale_results := 0
var _adm1_stream_failures := 0
var _adm1_work_frame_max_ms := 0.0
var _adm1_main_total_ms := 0.0
var _adm1_worker_total_ms := 0.0


func _set_relief_material(value: ShaderMaterial) -> void:
	_relief_material = value
	for view: RegionView in _views.values():
		view.material = value


func get_map_bounds() -> Rect2:
	return _bounds


func get_camera_bounds() -> Rect2:
	return _camera_bounds


func has_context_land() -> bool:
	return _context_land_layer != null


func is_context_land_visible() -> bool:
	return _context_land_layer != null and _context_land_layer.is_visible_in_tree()


func get_context_mesh_count() -> int:
	return _context_land_layer.get_mesh_count() if _context_land_layer != null else 0


func get_context_vertex_count() -> int:
	return _context_land_layer.get_vertex_count() if _context_land_layer != null else 0


func get_context_triangle_count() -> int:
	return _context_land_layer.get_triangle_count() if _context_land_layer != null else 0


func get_region(id: String) -> RegionView:
	return _views.get(id)


func get_region_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_views.keys())
	ids.sort()
	return ids


func get_loaded_adm1_country_ids() -> Array[String]:
	return _map_data.get_loaded_adm1_country_ids() if _map_data != null else []


func get_last_adm1_load_diagnostics() -> Dictionary:
	var diagnostics := _last_adm1_load_diagnostics.duplicate(true)
	diagnostics["stream"] = get_adm1_stream_diagnostics()
	diagnostics["loaded_country_ids"] = get_loaded_adm1_country_ids()
	return diagnostics


func reset_adm1_load_diagnostics() -> void:
	_last_adm1_load_diagnostics = {
		"adm1_country_timings": {},
		"loaded_country_ids": [],
		"renderer_rebuild_ms": 0.0,
	}


func request_visible_adm1_packages(visible_map_rect: Rect2) -> void:
	if _map_data == null or _mesh_data == null:
		return
	var desired: Dictionary = {}
	var center := visible_map_rect.get_center() if visible_map_rect.has_area() else Vector2.ZERO
	if not _lod_state.country_view and visible_map_rect.has_area():
		var margin := maxf(visible_map_rect.size.x, visible_map_rect.size.y) * 0.05
		var load_bounds := visible_map_rect.grow(margin)
		for country_id in _map_data.get_adm1_country_ids():
			var country_bounds := _map_data.get_region_spatial_bounds("ADM0-" + country_id)
			if country_bounds.has_area() and country_bounds.intersects(load_bounds):
				desired[country_id] = true
	var sorted_ids: Array = desired.keys()
	sorted_ids.sort_custom(func(a: String, b: String) -> bool:
		var a_bounds: Rect2 = _map_data.get_region_spatial_bounds("ADM0-" + a)
		var b_bounds: Rect2 = _map_data.get_region_spatial_bounds("ADM0-" + b)
		return center.distance_squared_to(a_bounds.get_center()) \
			< center.distance_squared_to(b_bounds.get_center()))
	var signature := "%s|%s|%s" % [
		"country" if _lod_state.country_view else "detail",
		"admin" if _administrative_mode_active else "thematic",
		",".join(PackedStringArray(sorted_ids)),
	]
	if signature == _adm1_stream_signature:
		var missing_request := false
		for country_id in sorted_ids:
			if _map_data.is_adm1_country_loaded(country_id) \
					or _map_data.is_adm1_country_failed(country_id) \
					or _adm1_budget_blocked_country_ids.has(country_id) \
					or _adm1_queued_country_ids.has(country_id) \
					or (_adm1_worker_active and _adm1_worker_country_id == country_id) \
					or (not _adm1_stage.is_empty() \
						and str(_adm1_stage.country_id) == country_id):
				continue
			missing_request = true
			break
		if not missing_request:
			return
	var prior_desired := _adm1_desired_country_ids
	_adm1_stream_signature = signature
	_adm1_stream_generation += 1
	_adm1_desired_country_ids = desired
	_adm1_stream_queue.clear()
	_adm1_queued_country_ids.clear()
	_adm1_budget_blocked_country_ids.clear()
	for country_id in sorted_ids:
		if _map_data.is_adm1_country_loaded(country_id):
			if not prior_desired.has(country_id):
				_adm1_cache_hits += 1
			if _adm1_cache_entries.has(country_id):
				_adm1_cache_entries[country_id]["last_used"] = Time.get_ticks_msec()
			continue
		if _map_data.is_adm1_country_failed(country_id):
			continue
		_adm1_stream_queue.append(country_id)
		_adm1_queued_country_ids[country_id] = true
	if not _adm1_stage.is_empty() and not desired.has(str(_adm1_stage.country_id)):
		_discard_adm1_stage()


## Compatibility entry point. Requests are queued and processed asynchronously.
func load_visible_adm1_packages(visible_map_rect: Rect2) -> bool:
	request_visible_adm1_packages(visible_map_rect)
	return false


func invalidate_adm1_stream_requests() -> void:
	_adm1_desired_country_ids.clear()
	_adm1_stream_signature = ""
	_adm1_stream_generation += 1
	_adm1_stream_queue.clear()
	_adm1_queued_country_ids.clear()
	_adm1_budget_blocked_country_ids.clear()
	if not _adm1_stage.is_empty():
		_discard_adm1_stage()


func get_adm1_stream_diagnostics() -> Dictionary:
	var budget_blocked: Array = _adm1_budget_blocked_country_ids.keys()
	budget_blocked.sort()
	return {
		"cache_budget_bytes": _adm1_cache_budget_bytes,
		"resident_charge_bytes": _adm1_cache_resident_bytes,
		"cache_high_water_bytes": _adm1_cache_high_water_bytes,
		"worker_reserved_peak_bytes": _adm1_worker_planned_peak_bytes \
			if _adm1_worker_active else 0,
		"staging_reserved_peak_bytes": _adm1_stage_reserved_peak_bytes,
		"outline_reserved_peak_bytes": _adm1_outline_reserved_peak_bytes(),
		"reserved_peak_bytes": _adm1_current_reserved_peak_bytes(),
		"request_generation": _adm1_stream_generation,
		"cache_entries": _adm1_cache_entries.duplicate(true),
		"queue_depth": _adm1_stream_queue.size() + (1 if _adm1_worker_active \
			or not _adm1_stage.is_empty() else 0),
		"queued_country_ids": _adm1_stream_queue.duplicate(),
		"budget_blocked_country_ids": budget_blocked,
		"active_country_id": _adm1_worker_country_id if _adm1_worker_active \
			else str(_adm1_stage.get("country_id", "")),
		"loaded_country_ids": _map_data.get_loaded_adm1_country_ids() \
			if _map_data != null else [],
		"cache_hits": _adm1_cache_hits,
		"evictions": _adm1_cache_evictions,
		"stale_results_discarded": _adm1_stale_results,
		"load_failures": _adm1_stream_failures,
		"max_main_thread_slice_ms": _adm1_work_frame_max_ms,
		"main_total_ms": _adm1_main_total_ms,
		"worker_total_ms": _adm1_worker_total_ms,
		"desired_country_ids": _adm1_desired_country_ids.keys(),
	}


func _process(_delta: float) -> void:
	if not _adm1_worker_active and _adm1_stage.is_empty() and _adm1_stream_queue.is_empty():
		return
	var frame_started_usec := Time.get_ticks_usec()
	_poll_adm1_worker()
	_process_adm1_stage()
	_start_next_adm1_job()
	var slice_ms := float(Time.get_ticks_usec() - frame_started_usec) / 1000.0
	_adm1_main_total_ms += slice_ms
	_adm1_work_frame_max_ms = maxf(_adm1_work_frame_max_ms, slice_ms)


func _exit_tree() -> void:
	_adm1_stream_generation += 1
	if _adm1_worker_active and _adm1_stream_thread != null:
		_adm1_stream_thread.wait_to_finish()
		_adm1_worker_active = false
	if not _adm1_stage.is_empty():
		_discard_adm1_stage()


func _start_next_adm1_job() -> void:
	if _adm1_worker_active or not _adm1_stage.is_empty() or _adm1_stream_queue.is_empty():
		return
	while not _adm1_stream_queue.is_empty():
		var country_id: String = _adm1_stream_queue.pop_front()
		_adm1_queued_country_ids.erase(country_id)
		if not _adm1_desired_country_ids.has(country_id) \
				or _map_data.is_adm1_country_loaded(country_id):
			continue
		var job := _map_data.create_adm1_stream_job(country_id)
		if job.is_empty():
			continue
		var planned_peak_bytes := _estimate_adm1_peak_bytes(job)
		if planned_peak_bytes < 0:
			_fail_adm1_package(country_id, "package file is unavailable")
			continue
		if planned_peak_bytes == 0:
			_fail_adm1_package(country_id, "package byte estimate is invalid")
			continue
		if planned_peak_bytes > _adm1_cache_budget_bytes:
			_adm1_budget_blocked_country_ids[country_id] = true
			continue
		var evictions_before := _adm1_cache_evictions
		if not _make_adm1_cache_room(planned_peak_bytes):
			if _adm1_cache_evictions > evictions_before:
				_adm1_stream_queue.push_front(country_id)
				_adm1_queued_country_ids[country_id] = true
				return
			_adm1_budget_blocked_country_ids[country_id] = true
			continue
		_adm1_stream_thread = Thread.new()
		_adm1_worker_country_id = country_id
		_adm1_worker_generation = _adm1_stream_generation
		_adm1_worker_data_generation = _adm1_data_generation
		_adm1_worker_planned_peak_bytes = planned_peak_bytes
		var start_status := _adm1_stream_thread.start(
			Callable(_adm1_stream_worker, "read_package").bind(job))
		if start_status != OK:
			_adm1_worker_country_id = ""
			_adm1_worker_planned_peak_bytes = 0
			_fail_adm1_package(country_id, "background worker could not start")
			continue
		_adm1_worker_active = true
		_update_adm1_cache_high_water()
		return


func _estimate_adm1_peak_bytes(job: Dictionary) -> int:
	var resource: Dictionary = job.get("resource", {})
	var root_path := str(job.get("data_directory", ""))
	var geometry_file := FileAccess.open(root_path.path_join(str(resource.get("geometry_file", ""))),
		FileAccess.READ)
	var mesh_file := FileAccess.open(root_path.path_join(str(resource.get("mesh_file", ""))),
		FileAccess.READ)
	if geometry_file == null or mesh_file == null:
		return -1
	var geometry_bytes := geometry_file.get_length()
	var mesh_bytes := mesh_file.get_length()
	geometry_file.close()
	mesh_file.close()
	if geometry_bytes <= 0 or mesh_bytes <= 0:
		return -1
	# Reserves decoded geometry, hit-test rings, borders, mesh/GPU buffers and
	# temporary parsed JSON while a country is being prepared.
	return int(geometry_bytes * 6 + mesh_bytes * 10)


func _make_adm1_cache_room(required_peak_bytes: int) -> bool:
	if required_peak_bytes < 0 or required_peak_bytes > _adm1_cache_budget_bytes:
		return false
	while _adm1_current_accounted_bytes() + required_peak_bytes > _adm1_cache_budget_bytes:
		var outline_evicted := false
		for region_value in _selection_overlay.get_cached_region_ids():
			var region_id := str(region_value)
			if region_id == _selected_id:
				continue
			var country_id := str(_region_country_ids.get(region_id, ""))
			if not _adm1_cache_entries.has(country_id) \
					or not region_id.begins_with(country_id + "-ADM1-"):
				continue
			if _evict_adm1_outline(region_id, country_id):
				outline_evicted = true
				break
		if outline_evicted:
			continue
		var candidate_id := ""
		var oldest_use := 2147483647
		for country_id in _adm1_cache_entries:
			if _adm1_desired_country_ids.has(country_id) or _country_is_selected(country_id):
				continue
			var last_used := int(_adm1_cache_entries[country_id].get("last_used", 0))
			if last_used < oldest_use:
				candidate_id = str(country_id)
				oldest_use = last_used
		if candidate_id.is_empty() or not _unload_adm1_country(candidate_id):
			return false
	_update_adm1_cache_high_water()
	return true


func _evict_adm1_outline(region_id: String, country_id: String) -> bool:
	if not _adm1_cache_entries.has(country_id) \
			or not _selection_overlay.has_cached_region(region_id):
		return false
	var entry: Dictionary = _adm1_cache_entries[country_id]
	var charge_bytes := _selection_overlay.get_cached_byte_count(region_id)
	_selection_overlay.discard_region(region_id)
	entry.outline_resident_charge_bytes = maxi(
		int(entry.get("outline_resident_charge_bytes", 0)) - charge_bytes, 0)
	entry.resident_charge_bytes = maxi(
		int(entry.get("resident_charge_bytes", 0)) - charge_bytes, 0)
	_adm1_cache_resident_bytes = maxi(_adm1_cache_resident_bytes - charge_bytes, 0)
	return true


func _country_is_selected(country_id: String) -> bool:
	if _selected_id.is_empty():
		return false
	return _country_id_for_selection(_selected_id) == country_id


func _retry_budget_blocked_adm1_requests() -> void:
	if _map_data == null or _adm1_budget_blocked_country_ids.is_empty():
		return
	var blocked_ids: Array = _adm1_budget_blocked_country_ids.keys()
	blocked_ids.sort()
	_adm1_budget_blocked_country_ids.clear()
	for raw_country_id in blocked_ids:
		var country_id := str(raw_country_id)
		if not _adm1_desired_country_ids.has(country_id) \
				or _map_data.is_adm1_country_loaded(country_id) \
				or _map_data.is_adm1_country_failed(country_id) \
				or _adm1_queued_country_ids.has(country_id):
			continue
		_adm1_stream_queue.append(country_id)
		_adm1_queued_country_ids[country_id] = true


func _admit_adm1_outline(region_id: String, charge_bytes: int) -> bool:
	var country_id := str(_region_country_ids.get(region_id, ""))
	if country_id.is_empty() or not region_id.begins_with(country_id + "-ADM1-") \
			or not _adm1_cache_entries.has(country_id):
		return true
	if not _make_adm1_cache_room(charge_bytes):
		return false
	_adm1_outline_reserved_by_region[region_id] = charge_bytes
	_update_adm1_cache_high_water()
	return true


func _release_adm1_outline_admission(region_id: String) -> void:
	_adm1_outline_reserved_by_region.erase(region_id)


func _charge_adm1_outline(region_id: String, charge_bytes: int) -> void:
	_adm1_outline_reserved_by_region.erase(region_id)
	var country_id := str(_region_country_ids.get(region_id, ""))
	if not _adm1_cache_entries.has(country_id) or not region_id.begins_with(country_id + "-ADM1-"):
		return
	var entry: Dictionary = _adm1_cache_entries[country_id]
	entry.outline_resident_charge_bytes += charge_bytes
	entry.resident_charge_bytes += charge_bytes
	_adm1_cache_resident_bytes += charge_bytes
	_update_adm1_cache_high_water()


func _adm1_current_reserved_peak_bytes() -> int:
	var worker_reservation := _adm1_worker_planned_peak_bytes if _adm1_worker_active else 0
	return worker_reservation + _adm1_stage_reserved_peak_bytes + _adm1_outline_reserved_peak_bytes()


func _adm1_outline_reserved_peak_bytes() -> int:
	var reserved_bytes := 0
	for charge_value in _adm1_outline_reserved_by_region.values():
		reserved_bytes += int(charge_value)
	return reserved_bytes


func _adm1_current_accounted_bytes() -> int:
	return _adm1_cache_resident_bytes + _adm1_current_reserved_peak_bytes()


func _update_adm1_cache_high_water() -> void:
	_adm1_cache_high_water_bytes = maxi(_adm1_cache_high_water_bytes,
		_adm1_current_accounted_bytes())


func _poll_adm1_worker() -> void:
	if not _adm1_worker_active or _adm1_stream_thread == null or _adm1_stream_thread.is_alive():
		return
	var result: Variant = _adm1_stream_thread.wait_to_finish()
	_adm1_worker_active = false
	var country_id := _adm1_worker_country_id
	var request_generation := _adm1_worker_generation
	var planned_peak_bytes := _adm1_worker_planned_peak_bytes
	_adm1_worker_country_id = ""
	_adm1_worker_planned_peak_bytes = 0
	_adm1_stream_thread = null
	if result is Dictionary and _adm1_worker_data_generation == _adm1_data_generation:
		_adm1_worker_total_ms += float(result.get("background_work_ms", 0.0))
	_adm1_worker_data_generation = -1
	if request_generation != _adm1_stream_generation \
			or not _adm1_desired_country_ids.has(country_id):
		_adm1_stale_results += 1
		return
	if not result is Dictionary:
		_fail_adm1_package(country_id, "background worker returned invalid data")
		return
	if not result.get("success", false):
		_fail_adm1_package(country_id, str(result.get("error", "package read failed")))
		return
	var peak_charge := int(result.get("peak_charge_bytes", 0))
	if peak_charge > 0 and not _make_adm1_cache_room(peak_charge):
		_adm1_budget_blocked_country_ids[country_id] = true
		return
	if peak_charge <= 0:
		_fail_adm1_package(country_id, "package and temporary buffers exceed the cache budget")
		return
	_adm1_cache_high_water_bytes = maxi(_adm1_cache_high_water_bytes,
		_adm1_cache_resident_bytes + peak_charge)
	_begin_adm1_stage(country_id, result, request_generation, planned_peak_bytes)


func _begin_adm1_stage(country_id: String, payload: Dictionary, request_generation: int,
		planned_peak_bytes: int) -> void:
	var resource: Dictionary = _map_data.get_adm1_geometry_resources().get(country_id, {})
	var region_ids: Array = resource.get("region_ids", [])
	if region_ids.is_empty() or not _map_data.can_install_adm1_stream_payload(country_id, payload):
		_fail_adm1_package(country_id, "validated package no longer matches the map catalog")
		return
	var stage_container := Node2D.new()
	stage_container.name = "PendingADM1_" + country_id
	stage_container.hide()
	_layer.add_child(stage_container)
	var border_vertices: PackedVector2Array = payload.get("administrative_vertices",
		PackedVector2Array())
	var border_builder := BorderTiles.create_incremental(border_vertices,
		CountryBorderLayer.BORDER_COLOR)
	stage_container.add_child(border_builder.group)
	_adm1_stage = {"country_id": country_id, "payload": payload,
		"generation": request_generation, "region_ids": region_ids.duplicate(),
		"next_region_index": 0, "views": {}, "container": stage_container,
		"border_builder": border_builder, "started_usec": Time.get_ticks_usec(),
		"view_build_ms": 0.0, "planned_peak_charge_bytes": planned_peak_bytes}
	_adm1_stage_reserved_peak_bytes = int(payload.get("peak_charge_bytes", planned_peak_bytes))
	_update_adm1_cache_high_water()


func _process_adm1_stage() -> void:
	if _adm1_stage.is_empty():
		return
	var country_id := str(_adm1_stage.country_id)
	if int(_adm1_stage.generation) != _adm1_stream_generation \
			or not _adm1_desired_country_ids.has(country_id):
		_adm1_stale_results += 1
		_discard_adm1_stage()
		return
	var started_usec := Time.get_ticks_usec()
	var region_ids: Array = _adm1_stage.region_ids
	var payload: Dictionary = _adm1_stage.payload
	while int(_adm1_stage.next_region_index) < region_ids.size():
		if int(_adm1_stage.next_region_index) > 0 \
				and Time.get_ticks_usec() - started_usec >= ADM1_MAIN_THREAD_SLICE_USEC:
			break
		var region_id := str(region_ids[int(_adm1_stage.next_region_index)])
		var definition = _map_data.get_catalog().get_region(region_id)
		var components: Variant = payload.get("mesh_regions", {}).get(region_id)
		if definition == null or not components is Array:
			_fail_adm1_package(country_id, "region view input is incomplete")
			return
		var view := RegionView.new()
		var build_started_usec := Time.get_ticks_usec()
		var build_status := view.build(region_id, components, get_country_fill_color(country_id))
		_adm1_stage.view_build_ms = float(_adm1_stage.view_build_ms) \
			+ float(Time.get_ticks_usec() - build_started_usec) / 1000.0
		if build_status != OK:
			view.free()
			_fail_adm1_package(country_id, "region view could not be built")
			return
		view.z_index = LAND_Z_INDEX
		view.material = _relief_material
		view.hide()
		_adm1_stage.container.add_child(view)
		_adm1_stage.views[region_id] = view
		_adm1_stage.next_region_index = int(_adm1_stage.next_region_index) + 1
	if int(_adm1_stage.next_region_index) >= region_ids.size():
		if Time.get_ticks_usec() - started_usec >= ADM1_MAIN_THREAD_SLICE_USEC:
			return
		var border_builder: Dictionary = _adm1_stage.border_builder
		if not BorderTiles.process_incremental(border_builder):
			return
		if border_builder.get("failed", false):
			_fail_adm1_package(country_id, "ADM1 administrative border mesh could not be built")
			return
		_activate_adm1_stage()


func _activate_adm1_stage() -> void:
	var country_id := str(_adm1_stage.country_id)
	var payload: Dictionary = _adm1_stage.payload
	var views: Dictionary = _adm1_stage.views
	var container: Node2D = _adm1_stage.container
	var view_build_ms := float(_adm1_stage.view_build_ms)
	var planned_peak_charge_bytes := int(_adm1_stage.get("planned_peak_charge_bytes", 0))
	if int(_adm1_stage.generation) != _adm1_stream_generation \
			or not _adm1_desired_country_ids.has(country_id):
		_adm1_stale_results += 1
		_discard_adm1_stage()
		return
	if _map_data.install_adm1_stream_payload(country_id, payload) != OK:
		_fail_adm1_package(country_id, "geometry payload could not be installed")
		return
	if _mesh_data.install_adm1_stream_payload(country_id, _map_data, payload) != OK:
		_map_data.unload_adm1_country(country_id)
		_fail_adm1_package(country_id, "mesh payload could not be installed")
		return
	_adm1_stage_reserved_peak_bytes = 0
	var base_id := "ADM0-" + country_id
	var base_view: RegionView = _views.get(base_id)
	if base_view != null:
		base_view.free()
		_views.erase(base_id)
		_region_country_ids.erase(base_id)
		_region_admin_levels.erase(base_id)
	for region_id in _adm1_stage.region_ids:
		var view: RegionView = views[region_id]
		container.remove_child(view)
		_layer.add_child(view)
		view.show()
		view.set_selected(_selected_id == region_id)
		var definition = _map_data.get_catalog().get_region(str(region_id))
		_views[region_id] = view
		_region_country_ids[region_id] = definition.country_id
		_region_admin_levels[region_id] = definition.admin_level
	var border_layer: Node2D = _adm1_stage.border_builder.group
	if border_layer.get_child_count() > 0:
		container.remove_child(border_layer)
		border_layer.name = "ADM1Borders-" + country_id
		var border_tint := CountryBorderLayer.BORDER_COLOR
		border_tint.a = 1.0 if country_id == _player_country_id else 0.5
		border_layer.modulate = border_tint
		# The AdministrativeBorders parent already owns the border depth.
		border_layer.z_index = 0
		_administrative_borders.add_child(border_layer)
		border_layer.show()
		_administrative_border_layers[country_id] = border_layer
	container.free()
	if _country_border_layer != null:
		_country_border_layer.replace_country_region_neighbors(country_id,
			payload.get("region_neighbors", {}))
	_refresh_administrative_styles()
	_administrative_borders.visible = not _lod_state.country_view
	var package_resident_charge_bytes := int(payload.get("resident_charge_bytes", 0))
	_adm1_cache_entries[country_id] = {
		"package_resident_charge_bytes": package_resident_charge_bytes,
		"outline_resident_charge_bytes": 0,
		"resident_charge_bytes": package_resident_charge_bytes,
		"last_used": Time.get_ticks_msec(),
	}
	_adm1_cache_resident_bytes += package_resident_charge_bytes
	_adm1_cache_high_water_bytes = maxi(_adm1_cache_high_water_bytes, _adm1_cache_resident_bytes)
	_sync_selected_region_visuals()
	_sync_operational_front_overlays()
	var resident_charge_bytes := int(_adm1_cache_entries[country_id].resident_charge_bytes)
	var country_diagnostics: Dictionary = _last_adm1_load_diagnostics.get(
		"adm1_country_timings", {}).duplicate(true)
	country_diagnostics[country_id] = {
		"adm1_geometry_file_io_ms": float(payload.get("file_io_ms", 0.0)),
		"adm1_geometry_decode_ms": float(payload.get("json_parse_ms", 0.0)),
		"adm1_geometry_build_ms": float(payload.get("geometry_validation_ms", 0.0)),
		"adm1_mesh_file_io_ms": 0.0,
		"adm1_mesh_decode_ms": float(payload.get("mesh_decode_ms", 0.0)),
		"adm1_mesh_validation_ms": 0.0,
		"background_work_ms": float(payload.get("background_work_ms", 0.0)),
		"renderer_incremental_view_build_ms": view_build_ms,
		"input_bytes": int(payload.get("input_bytes", 0)),
		"peak_charge_bytes": int(payload.get("peak_charge_bytes", 0)),
		"planned_peak_charge_bytes": planned_peak_charge_bytes,
		"resident_charge_bytes": resident_charge_bytes,
	}
	_last_adm1_load_diagnostics["adm1_country_timings"] = country_diagnostics
	_last_adm1_load_diagnostics["loaded_country_ids"] = _map_data.get_loaded_adm1_country_ids()
	_last_adm1_load_diagnostics["renderer_rebuild_ms"] = 0.0
	_last_adm1_load_diagnostics["renderer_incremental_view_build_ms"] = view_build_ms
	_last_adm1_load_diagnostics["background_work_ms"] = float(payload.get("background_work_ms", 0.0))
	_adm1_stage.clear()
	emit_signal("adm1_country_ready", country_id, payload.get("hit_test_regions", {}))


func _discard_adm1_stage() -> void:
	if _adm1_stage.is_empty():
		return
	var container: Node2D = _adm1_stage.get("container")
	if container != null and is_instance_valid(container):
		container.free()
	_adm1_stage.clear()
	_adm1_stage_reserved_peak_bytes = 0


func _unload_adm1_country(country_id: String) -> bool:
	if _country_is_selected(country_id):
		return false
	if _map_data == null or _mesh_data == null or not _map_data.is_adm1_country_loaded(country_id):
		return false
	var base_id := "ADM0-" + country_id
	var base_components := _mesh_data.get_base_adm0_mesh_data(country_id)
	if base_components.is_empty():
		return false
	var base_view := RegionView.new()
	if base_view.build(base_id, base_components, get_country_fill_color(country_id)) != OK:
		base_view.free()
		return false
	base_view.z_index = LAND_Z_INDEX
	base_view.material = _relief_material
	_layer.add_child(base_view)
	var region_ids := _map_data.get_adm1_region_ids(country_id)
	for region_id in region_ids:
		var region_key := str(region_id)
		var view: RegionView = _views.get(region_key)
		if view != null:
			view.free()
		_views.erase(region_key)
		_region_country_ids.erase(region_key)
		_region_admin_levels.erase(region_key)
	_administrative_fill_colors.clear()
	var border_layer: Node2D = _administrative_border_layers.get(country_id)
	if border_layer != null:
		border_layer.free()
	_administrative_border_layers.erase(country_id)
	if not _map_data.unload_adm1_country(country_id) \
			or not _mesh_data.unload_adm1_country(country_id):
		base_view.free()
		push_error("Unable to restore the ADM0 fallback for " + country_id)
		return false
	_views[base_id] = base_view
	_region_country_ids[base_id] = country_id
	_region_admin_levels[base_id] = 0
	if _country_border_layer != null:
		_country_border_layer.replace_country_region_neighbors(country_id, {})
	_selection_overlay.discard_regions(region_ids)
	_adm1_cache_resident_bytes -= int(_adm1_cache_entries.get(country_id, {}).get("resident_charge_bytes", 0))
	_adm1_cache_entries.erase(country_id)
	_adm1_cache_evictions += 1
	_refresh_administrative_styles()
	_sync_selected_region_visuals()
	_sync_operational_front_overlays()
	_retry_budget_blocked_adm1_requests()
	emit_signal("adm1_country_unloaded", country_id)
	return true


func _fail_adm1_package(country_id: String, reason: String) -> void:
	if not _adm1_stage.is_empty() and str(_adm1_stage.get("country_id", "")) == country_id:
		_discard_adm1_stage()
	_adm1_stream_failures += 1
	if _map_data != null:
		_map_data.mark_adm1_country_failed(country_id, reason)
	push_warning("ADM1 %s package was not loaded; retaining ADM0: %s" % [country_id, reason])
	emit_signal("adm1_package_failed", country_id, reason)


func _get_region_rings(region_id: String) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	if _map_data == null:
		return result
	var geometry := _map_data.get_region_geometry(region_id)
	for polygon in geometry.get("polygons", []):
		if not polygon is Dictionary:
			continue
		var exterior := _packed_ring(polygon.get("exterior", []))
		if exterior.size() >= 4:
			result.append(exterior)
		for hole in polygon.get("holes", []):
			var packed_hole := _packed_ring(hole)
			if packed_hole.size() >= 4:
				result.append(packed_hole)
	return result


func get_selection_overlay() -> SelectionOverlay:
	return _selection_overlay


func get_operational_front_region_ids() -> Array[String]:
	var result: Array[String] = []
	for order: Dictionary in _operational_front_orders:
		var region_id := str(order.get("target_region_id", ""))
		if not region_id.is_empty() and not result.has(region_id):
			result.append(region_id)
	return result


func set_operational_fronts(orders: Array[Dictionary], effective_scale: float) -> bool:
	_operational_front_orders.clear()
	for order: Dictionary in orders:
		_operational_front_orders.append(order.duplicate(true))
	_operational_front_effective_scale = effective_scale if effective_scale > 0.0 else 1.0
	_sync_operational_front_overlays()
	return false


func set_operational_front_effective_scale(effective_scale: float) -> void:
	if effective_scale <= 0.0:
		return
	_operational_front_effective_scale = effective_scale
	for overlay: SelectionOverlay in _operational_front_overlays.values():
		overlay.set_effective_scale(effective_scale)


func _sync_operational_front_overlays() -> void:
	var wanted := {}
	for order: Dictionary in _operational_front_orders:
		var operation_id := str(order.get("operation_id", ""))
		var region_id := str(order.get("target_region_id", ""))
		if operation_id.is_empty() or region_id.is_empty() or not _views.has(region_id):
			continue
		wanted[operation_id] = true
		var overlay: SelectionOverlay = _operational_front_overlays.get(operation_id)
		if overlay == null or not is_instance_valid(overlay):
			overlay = SelectionOverlay.new()
			overlay.name = "OperationalFront_" + operation_id
			overlay.z_index = 4
			add_child(overlay)
			_operational_front_overlays[operation_id] = overlay
		var color := Color("e05b53")
		match str(order.get("status", "")):
			"awaiting_government_decision":
				color = Color("f2c66d")
			"halted":
				color = Color("ed994e")
		var mesh: ArrayMesh = _selection_overlay.get_outline_mesh(region_id, _get_region_rings(region_id)) \
			if _selection_overlay != null else null
		overlay.show_outline(mesh, _operational_front_effective_scale, color, 5.0)
	for operation_id in _operational_front_overlays.keys():
		if wanted.has(operation_id):
			continue
		var overlay: SelectionOverlay = _operational_front_overlays[operation_id]
		if is_instance_valid(overlay):
			overlay.clear_selection()
			overlay.queue_free()
		_operational_front_overlays.erase(operation_id)


func is_country_view() -> bool:
	return _lod_state.country_view


func get_country_fill_color(country_id: String) -> Color:
	return _country_fill_colors.get(country_id, Color("647b87"))


func get_player_country_id() -> String:
	return _player_country_id


func set_player_country_id(country_id: String) -> void:
	if _player_country_id == country_id and not _views.is_empty():
		return
	_player_country_id = country_id
	_refresh_administrative_styles()


func set_administrative_mode_active(active: bool) -> void:
	if _administrative_mode_active == active:
		return
	_administrative_mode_active = active
	invalidate_adm1_stream_requests()
	if active:
		_apply_current_administrative_view_colors()


func get_country_border_segment_count() -> int:
	return _country_border_layer.get_segment_count() if _country_border_layer != null else 0


func set_alliance_country_ids(country_ids: Array[String]) -> void:
	_alliance_country_ids = country_ids.duplicate()
	_alliance_country_ids.sort()
	if _alliance_border_overlay == null or _country_border_layer == null:
		return
	_alliance_border_overlay.mesh = _country_border_layer.create_alliance_outline_mesh(
		_alliance_country_ids)
	_alliance_border_overlay.visible = _alliance_border_overlay.mesh != null


func get_alliance_country_ids() -> Array[String]:
	return _alliance_country_ids.duplicate()


func is_alliance_overlay_visible() -> bool:
	return _alliance_border_overlay != null and _alliance_border_overlay.visible \
		and _alliance_border_overlay.mesh != null


func get_hydrography_lod() -> int:
	return _lod_state.level


func get_hydrography_segment_count(lod: int) -> int:
	return _hydrography_segment_counts[lod] if lod >= 0 and lod < _hydrography_segment_counts.size() else 0


func get_visible_main_river_ids() -> Array[String]:
	return _water_hydrography_layer.get_visible_river_ids() if _water_hydrography_layer != null else []


func get_visible_lake_ids() -> Array[String]:
	return _water_hydrography_layer.get_visible_lake_ids() if _water_hydrography_layer != null else []


func set_hydrography_style_mode(mode: String) -> void:
	_hydrography_style_mode = mode if mode in ["administrative", "terrain", "analytical"] else "administrative"
	if _water_hydrography_layer != null:
		_water_hydrography_layer.set_view(_current_meters_per_pixel, _hydrography_style_mode)


func set_lod_scale(zoom: float, meters_per_pixel: float,
		detail_enter_meters_per_pixel: float, reset_visibility: bool = false) -> bool:
	_current_meters_per_pixel = meters_per_pixel
	if _water_hydrography_layer != null:
		_water_hydrography_layer.set_view(meters_per_pixel, _hydrography_style_mode)
	var was_country_view := _lod_state.country_view
	var previous_level := _lod_state.level
	_lod_state.update_country_view_meters_per_pixel(meters_per_pixel,
		detail_enter_meters_per_pixel, reset_visibility)
	var level := _lod_state.update_zoom(zoom)
	if was_country_view != _lod_state.country_view:
		if _administrative_borders != null:
			_administrative_borders.visible = not _lod_state.country_view
		if _administrative_mode_active:
			_apply_current_administrative_view_colors()
		_apply_selected_region_visibility()
	if previous_level != level:
		for i in _hydrography_layers.size():
			_hydrography_layers[i].visible = i == level
	return was_country_view != _lod_state.country_view


## Compatibility helper for tests and callers that only have the map zoom.
## The live camera path supplies measured m/px through set_lod_scale().
func set_lod_zoom(zoom: float) -> bool:
	if not is_finite(zoom) or zoom <= 0.0:
		return set_lod_scale(zoom, INF, 1.0)
	return set_lod_scale(zoom, MapLodState.COUNTRY_EXIT_ZOOM / zoom, 1.0)


func needs_selection_geometry(id: String) -> bool:
	return _views.has(id) and _selection_overlay != null and not _selection_overlay.has_cached_region(id)


func set_selected_region(id: String, effective_scale: float, rings: Array[PackedVector2Array] = []) -> void:
	_selected_effective_scale = effective_scale
	var selection_changed := id != _selected_id
	var selected_country_id := _country_id_for_selection(id)
	var valid_id := _views.has(id) or _is_indexed_adm1_selection(id) \
		or (_is_country_selection(id) and _country_fill_colors.has(selected_country_id))
	if selection_changed:
		_clear_selected_visuals()
		_selected_id = id if valid_id else ""
	_sync_selected_region_visuals(rings)
	if selection_changed:
		_retry_budget_blocked_adm1_requests()


func fit(area: Vector2, margin: float = 24.0) -> void:
	var space := area - Vector2.ONE * (margin * 2.0)
	if space.x <= 0 or space.y <= 0 or not area.is_finite() or not _bounds.has_area():
		hide()
		return
	var factor := minf(space.x / _bounds.size.x, space.y / _bounds.size.y)
	scale = Vector2.ONE * factor
	position = area * 0.5 - _bounds.get_center() * factor
	show()


func _build_country_colors(data: MapData, meshes: MeshData, country_neighbors: Dictionary) -> Dictionary:
	var country_ids := {}
	for region_id in meshes.get_region_ids():
		var definition = data.get_catalog().get_region(region_id)
		if definition != null:
			country_ids[definition.country_id] = true
	var sorted_ids: Array = country_ids.keys()
	sorted_ids.sort_custom(func(a: String, b: String) -> bool:
		var a_degree: int = country_neighbors.get(a, {}).size()
		var b_degree: int = country_neighbors.get(b, {}).size()
		return a_degree > b_degree if a_degree != b_degree else a < b)
	var colors := {}
	for country_id in sorted_ids:
		var neighbor_ids: Dictionary = country_neighbors.get(country_id, {})
		var best_color := Color(COUNTRY_PALETTE[0])
		var best_distance := -1.0
		for color_hex in COUNTRY_PALETTE:
			var candidate := Color(color_hex)
			var minimum_distance := 10.0
			for neighbor_id in neighbor_ids:
				if colors.has(neighbor_id):
					minimum_distance = minf(minimum_distance,
						_country_color_distance(candidate, colors[neighbor_id]))
			if minimum_distance > best_distance:
				best_color = candidate
				best_distance = minimum_distance
		colors[country_id] = best_color
	return colors


func _country_color_distance(first: Color, second: Color) -> float:
	var red_delta := first.r - second.r
	var green_delta := first.g - second.g
	var blue_delta := first.b - second.b
	return sqrt(red_delta * red_delta + green_delta * green_delta + blue_delta * blue_delta)


func _refresh_administrative_styles() -> void:
	if _views.is_empty():
		return
	var palette: Array[Color] = []
	for color_hex in PALETTE:
		palette.append(Color(color_hex))
	_administrative_fill_colors = RegionStyle.build_administrative_colors(
		get_region_ids(), _region_country_ids, _region_admin_levels,
		_country_fill_colors, _player_country_id, palette,
		_country_border_layer.get_region_neighbors() if _country_border_layer != null else {})
	for region_id in _views:
		var view: RegionView = _views[region_id]
		view.set_administrative_fill_color(_administrative_fill_colors.get(
			region_id, get_country_fill_color(str(_region_country_ids.get(region_id, "")))))
	for country_id in _administrative_border_layers:
		var border_layer: Node2D = _administrative_border_layers[country_id]
		var border_tint := CountryBorderLayer.BORDER_COLOR
		border_tint.a = 1.0 if str(country_id) == _player_country_id else 0.5
		border_layer.modulate = border_tint
	if _administrative_mode_active:
		_apply_current_administrative_view_colors()


func _apply_current_administrative_view_colors() -> void:
	if _lod_state.country_view:
		for region_id in _views:
			var view: RegionView = _views[region_id]
			view.set_fill_color(get_country_fill_color(
				str(_region_country_ids.get(region_id, ""))))
	else:
		_apply_administrative_fill_colors()


func _apply_administrative_fill_colors() -> void:
	for region_id in _administrative_fill_colors:
		if _views.has(region_id):
			(_views[region_id] as RegionView).set_fill_color(_administrative_fill_colors[region_id])


func _apply_selected_region_visibility() -> void:
	_sync_selected_region_visuals()


func _clear_selected_visuals() -> void:
	if _is_country_selection(_selected_id):
		_set_country_regions_selected(_country_id_from_selection(_selected_id), false)
	elif _views.has(_selected_id):
		(_views[_selected_id] as RegionView).set_selected(false)
	if _country_border_layer != null:
		_country_border_layer.set_selected_country_id("")
	if _selection_overlay != null:
		_selection_overlay.visible = false
		_selection_overlay.clear_selection()


func _sync_selected_region_visuals(rings: Array[PackedVector2Array] = []) -> void:
	if _selection_overlay == null or _country_border_layer == null:
		return
	if _selected_id.is_empty():
		_selection_overlay.visible = false
		_country_border_layer.set_selected_country_id("")
		return
	if _is_country_selection(_selected_id):
		var selected_country_id := _country_id_from_selection(_selected_id)
		_set_country_regions_selected(selected_country_id, true)
		_country_border_layer.set_selected_country_id(selected_country_id)
		_selection_overlay.visible = false
		_selection_overlay.clear_selection()
		return
	var parent_country_id := _country_id_for_selection(_selected_id)
	if not _views.has(_selected_id):
		_selection_overlay.visible = false
		_country_border_layer.set_selected_country_id(parent_country_id \
			if _lod_state.country_view and _is_indexed_adm1_selection(_selected_id) else "")
		return
	var hidden_at_country_level := _lod_state.country_view \
		and _should_hide_selected_detail_region(_selected_id)
	var selected_view: RegionView = _views[_selected_id]
	selected_view.set_selected(not hidden_at_country_level)
	if hidden_at_country_level:
		_country_border_layer.set_selected_country_id(parent_country_id)
		_selection_overlay.get_outline_mesh(_selected_id, rings)
		_selection_overlay.visible = false
	else:
		_country_border_layer.set_selected_country_id("")
		_selection_overlay.show_region(_selected_id, rings, _selected_effective_scale)
		_selection_overlay.visible = true

func _set_country_regions_selected(country_id: String, selected: bool) -> void:
	for region_id in _region_country_ids:
		if _region_country_ids[region_id] == country_id and _views.has(region_id):
			(_views[region_id] as RegionView).set_selected(selected)


func _country_id_from_selection(id: String) -> String:
	return id.trim_prefix("ADM0-") if id.begins_with("ADM0-") else ""


func _is_indexed_adm1_selection(id: String) -> bool:
	if _map_data == null:
		return false
	var definition = _map_data.get_catalog().get_region(id)
	return definition != null and definition.admin_level == 1 \
		and _map_data.get_adm1_country_ids().has(definition.country_id)


func _country_id_for_selection(id: String) -> String:
	if _is_country_selection(id):
		return _country_id_from_selection(id)
	var country_id := str(_region_country_ids.get(id, ""))
	if not country_id.is_empty():
		return country_id
	var definition = _map_data.get_catalog().get_region(id) if _map_data != null else null
	return str(definition.country_id) if definition != null else ""


func _should_hide_selected_detail_region(id: String) -> bool:
	var country_id := str(_region_country_ids.get(id, ""))
	if country_id.is_empty() or int(_region_admin_levels.get(id, 0)) <= 0:
		return false
	var detail_region_count := 0
	for region_id in _views:
		if str(_region_country_ids.get(region_id, "")) != country_id:
			continue
		var admin_level := int(_region_admin_levels.get(region_id, 0))
		if admin_level == 0:
			return true
		if admin_level > 0:
			detail_region_count += 1
			if detail_region_count > 1:
				return true
	return false


func _is_country_selection(id: String) -> bool:
	return id.begins_with("ADM0-")


func _reset_adm1_state_for_build() -> void:
	_adm1_data_generation += 1
	invalidate_adm1_stream_requests()
	# Only streamed packages belong to this cache. Preserve eagerly loaded input.
	if _map_data != null and _mesh_data != null:
		for country_value in _adm1_cache_entries.keys():
			var country_id := str(country_value)
			var had_streamed_data: bool = _map_data.is_adm1_country_loaded(country_id) \
				or _mesh_data.is_adm1_country_loaded(country_id)
			if _map_data.is_adm1_country_loaded(country_id):
				_map_data.unload_adm1_country(country_id)
			if _mesh_data.is_adm1_country_loaded(country_id):
				_mesh_data.unload_adm1_country(country_id)
			if had_streamed_data:
				adm1_country_unloaded.emit(country_id)
	_adm1_main_total_ms = 0.0
	_adm1_worker_total_ms = 0.0
	_adm1_cache_entries.clear()
	_adm1_outline_reserved_by_region.clear()
	_adm1_cache_resident_bytes = 0
	_adm1_cache_high_water_bytes = 0
	_adm1_cache_hits = 0
	_adm1_cache_evictions = 0
	_adm1_stale_results = 0
	_adm1_stream_failures = 0
	_adm1_work_frame_max_ms = 0.0
	_last_adm1_load_diagnostics.clear()
	_update_adm1_cache_high_water()


func build(data: MapData, meshes: MeshData, context: MapContextData = null) -> Error:
	if data == null or meshes == null or not meshes.matches(data):
		return ERR_INVALID_DATA
	_reset_adm1_state_for_build()
	var pending := Node2D.new()
	var pending_context: ContextLandLayer
	if context != null:
		if not context.get_camera_bounds().has_area() or context.get_components().is_empty():
			pending.free()
			return ERR_INVALID_DATA
		pending_context = ContextLandLayer.new()
		if pending_context.build(context.get_components()) != OK:
			pending.free()
			pending_context.free()
			return ERR_CANT_CREATE
		pending.add_child(pending_context)
	var views := {}
	var region_country_ids := {}
	var region_admin_levels := {}
	var pending_country_borders := CountryBorderLayer.new()
	var outlines := data.get_polish_outlines()
	var hydrography_layers: Array[Node2D] = []
	var hydrography_segment_counts: Array[int] = []
	if pending_country_borders.build(data) != OK:
		pending.free()
		pending_country_borders.free()
		return ERR_CANT_CREATE
	var country_colors := _build_country_colors(data, meshes,
		pending_country_borders.get_country_neighbors())
	pending_country_borders.visible = true
	pending_country_borders.z_index = BORDER_Z_INDEX
	pending.add_child(pending_country_borders)
	var pending_alliance_overlay := MeshInstance2D.new()
	pending_alliance_overlay.name = "AllianceBorderOverlay"
	pending_alliance_overlay.z_index = ALLIANCE_Z_INDEX
	pending_alliance_overlay.modulate = Color("62d9c2")
	pending_alliance_overlay.hide()
	pending.add_child(pending_alliance_overlay)
	var pending_administrative_borders := Node2D.new()
	pending_administrative_borders.name = "AdministrativeBorders"
	pending_administrative_borders.visible = false
	pending_administrative_borders.z_index = BORDER_Z_INDEX
	var administrative_border_layers := {}
	var internal_border_vertices: Dictionary = pending_country_borders.get_administrative_vertices_by_country()
	var border_country_ids: Array = internal_border_vertices.keys()
	border_country_ids.sort()
	for border_country_id in border_country_ids:
		var vertices: PackedVector2Array = internal_border_vertices[border_country_id]
		if vertices.is_empty():
			continue
		if vertices.size() < 2 or vertices.size() % 2 != 0:
			pending.free()
			return ERR_INVALID_DATA
		var border_layer := BorderTiles.build(vertices, CountryBorderLayer.BORDER_COLOR)
		if border_layer == null:
			pending.free()
			return ERR_CANT_CREATE
		border_layer.name = "ADM1Borders-" + str(border_country_id)
		border_layer.modulate = Color(1.0, 1.0, 1.0, 0.5)
		pending_administrative_borders.add_child(border_layer)
		administrative_border_layers[border_country_id] = border_layer
	pending.add_child(pending_administrative_borders)
	if not outlines.is_empty():
		for lines: PackedVector2Array in outlines.hydrography:
			var hydrography := BorderTiles.build(lines, CountryBorderLayer.BORDER_COLOR)
			if hydrography == null:
				pending.free()
				return ERR_CANT_CREATE
			hydrography.name = "HydrographyLOD%d" % hydrography_layers.size()
			hydrography.visible = hydrography_layers.is_empty()
			pending.add_child(hydrography)
			hydrography_layers.append(hydrography)
			hydrography_segment_counts.append(lines.size() >> 1)
	for id in meshes.get_region_ids():
		var view := RegionView.new()
		pending.add_child(view)
		var definition = data.get_catalog().get_region(id)
		if definition == null:
			pending.free()
			return ERR_INVALID_DATA
		var color: Color = country_colors.get(definition.country_id, Color("647b87"))
		if view.build(id, meshes.get_region_mesh_data(id), color) != OK:
			pending.free()
			return ERR_CANT_CREATE
		view.z_index = LAND_Z_INDEX
		views[id] = view
		region_country_ids[id] = definition.country_id
		region_admin_levels[id] = definition.admin_level
	var pending_water_hydrography: HydrographyLayer
	var hydrography_product := data.get_hydrography()
	if not hydrography_product.is_empty():
		pending_water_hydrography = HydrographyLayer.new()
		if pending_water_hydrography.build(hydrography_product) != OK:
			pending.free()
			return ERR_INVALID_DATA
		pending_water_hydrography.z_index = HYDROGRAPHY_Z_INDEX
		pending.add_child(pending_water_hydrography)
	if _layer != null:
		_layer.free()
	if _selection_overlay != null:
		_selection_overlay.free()
		_selection_overlay = null
	_selected_id = ""
	_relief_material = null
	_layer = pending
	terrain_relief = TerrainRelief.new()
	terrain_relief.configure(data.get_metadata())
	terrain_relief.material_changed.connect(_set_relief_material)
	_layer.add_child(terrain_relief)
	_views = views
	_region_country_ids = region_country_ids
	_region_admin_levels = region_admin_levels
	_country_fill_colors = country_colors
	_administrative_border_layers = administrative_border_layers
	_bounds = data.get_map_bounds()
	_camera_bounds = _bounds.merge(context.get_camera_bounds()) if context != null else _bounds
	add_child(_layer)
	_context_land_layer = pending_context
	_country_border_layer = pending_country_borders
	_alliance_border_overlay = pending_alliance_overlay
	_alliance_country_ids.clear()
	_administrative_borders = pending_administrative_borders
	_hydrography_layers = hydrography_layers
	_hydrography_segment_counts = hydrography_segment_counts
	_water_hydrography_layer = pending_water_hydrography
	_lod_state.reset()
	set_lod_zoom(1.0)
	_refresh_administrative_styles()
	_selection_overlay = SelectionOverlay.new()
	_selection_overlay.set_outline_admission(Callable(self, "_admit_adm1_outline"),
		Callable(self, "_release_adm1_outline_admission"))
	_selection_overlay.outline_cached.connect(_charge_adm1_outline)
	_selection_overlay.name = "RegionSelectionOverlay"
	_selection_overlay.z_index = SELECTION_Z_INDEX
	_prebuild_country_selection_outlines(data, meshes, _selection_overlay)
	add_child(_selection_overlay)
	_selected_id = ""
	_map_data = data
	_mesh_data = meshes
	_context_data = context
	_sync_operational_front_overlays()
	return OK


func _prebuild_country_selection_outlines(data: MapData, meshes: MeshData,
		overlay: SelectionOverlay) -> void:
	for region_id in meshes.get_region_ids():
		if not str(region_id).begins_with("ADM0-"):
			continue
		var geometry: Dictionary = data.get_region_geometry(str(region_id))
		var rings: Array[PackedVector2Array] = []
		for polygon in geometry.get("polygons", []):
			if not polygon is Dictionary:
				continue
			var exterior: PackedVector2Array = _packed_ring(polygon.get("exterior", []))
			if exterior.size() >= 4:
				rings.append(exterior)
			for hole in polygon.get("holes", []):
				var packed_hole: PackedVector2Array = _packed_ring(hole)
				if packed_hole.size() >= 4:
					rings.append(packed_hole)
		if not rings.is_empty():
			overlay.cache_outline(str(region_id), rings)


func _packed_ring(source: Array) -> PackedVector2Array:
	var ring := PackedVector2Array()
	for point in source:
		if not point is Array or point.size() != 2:
			return PackedVector2Array()
		ring.append(Vector2(float(point[0]), float(point[1])))
	return ring
