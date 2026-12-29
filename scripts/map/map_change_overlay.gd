extends Control

signal layout_changed

const CameraController = preload("res://scripts/map/map_camera_controller.gd")
const Renderer = preload("res://scripts/map/map_renderer.gd")
const MapLodState = preload("res://scripts/map/map_lod_state.gd")
const HitTester = preload("res://scripts/map/region_hit_tester.gd")
const Marker = preload("res://scripts/map/map_change_marker.gd")
const Outline = preload("res://scripts/map/region_selection_overlay.gd")
const Layout = preload("res://scripts/map/map_label_layout.gd")
const EffectPresentation = preload("res://scripts/ui/investment_effect_presentation.gd")
const LIFETIME_SECONDS := 6.0
const FADE_IN_SECONDS := 0.22
const FADE_OUT_SECONDS := 0.65

var animations_enabled := true
var _camera: CameraController
var _renderer: Renderer
var _hit_tester: HitTester
var _exclusions: Callable
var _anchors := {}
var _effects := {}
var _population := {}
var _outlines := {}
var _label_rects: Array[Rect2] = []
var _layout_refresh_count := 0


func configure(camera: CameraController, renderer: Renderer, hit_tester: HitTester,
		definitions: Array[Dictionary], exclusions: Callable) -> void:
	_camera = camera
	_renderer = renderer
	_hit_tester = hit_tester
	_exclusions = exclusions
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	z_index = 6
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for definition in definitions:
		if definition.kind == "region":
			var point := Vector2(definition.map_position[0], definition.map_position[1])
			if _hit_tester.find_region(point) == definition.region_id:
				_anchors[definition.region_id] = point
	visibility_changed.connect(_on_visibility_changed)
	resized.connect(_refresh_layout)
	_sync_camera_tracking()


func get_region_anchor(region_id: String) -> Vector2:
	if not _anchors.has(region_id):
		var view := _renderer.get_region(region_id)
		if view != null:
			_anchors[region_id] = view.get_interior_anchor()
	return _anchors.get(region_id, Vector2.ZERO)


func set_population_labels(labels: Dictionary) -> void:
	for entry: Dictionary in _population.values():
		_discard(entry.marker)
	_population.clear()
	for id: String in labels:
		var marker := _create_marker(labels[id].text, false, labels[id].compact_text)
		_population[id] = {"marker": marker, "region_id": id, "priority": labels[id].priority,
			"anchor": get_region_anchor(id)}
	_sync_camera_tracking()
	_refresh_layout()


func show_report(report: Dictionary, replay := false) -> void:
	show_reports([report], replay)


## Add all completion markers from one simulation batch, then solve collisions once.
func show_reports(reports: Array[Dictionary], replay := false) -> void:
	var now := _now()
	var changed := false
	for report in reports:
		var id := str(report.get("report_id", ""))
		var region_id := str(report.get("region_id", ""))
		if id.is_empty() or _renderer.get_region(region_id) == null:
			continue
		if _effects.has(id):
			if replay:
				_effects[id].started = now
				changed = true
			continue
		var marker := _create_marker(EffectPresentation.map_marker_caption(report), true)
		_effects[id] = {"marker": marker, "region_id": region_id, "priority": 2,
			"anchor": get_region_anchor(region_id), "started": now}
		if not _outlines.has(region_id):
			var cache := _renderer.get_selection_overlay()
			var rings: Array[PackedVector2Array] = []
			if not cache.has_cached_region(region_id):
				rings = _hit_tester.get_region_rings(region_id)
			var outline := Outline.new()
			outline.add_to_group("map_change_outlines")
			_renderer.add_child(outline)
			outline.z_index = 1
			outline.show_outline(cache.get_outline_mesh(region_id, rings),
				_camera.get_effective_scale(), Marker.INVESTMENT_COLOR, 5.0)
			_outlines[region_id] = outline
		changed = true
	if changed:
		_update_effects(now)
		_refresh_layout()
	_sync_camera_tracking()


func clear_reports() -> void:
	for entry: Dictionary in _effects.values():
		_discard(entry.marker)
	_effects.clear()
	_update_effects(_now())
	_refresh_layout()
	_sync_camera_tracking()


func get_label_rects() -> Array[Rect2]:
	return _label_rects.duplicate()


func refresh_layout() -> void:
	_refresh_layout()


func _process(_delta: float) -> void:
	_update_effects(_now())


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		_update_effects(_now())
		_refresh_layout()
	_sync_camera_tracking()


func _sync_camera_tracking() -> void:
	if _camera == null or not is_instance_valid(_camera):
		return
	var should_track := is_visible_in_tree() and (not _effects.is_empty() or not _population.is_empty())
	var callback := Callable(self, "_refresh_layout")
	if should_track and not _camera.transform_changed.is_connected(callback):
		_camera.transform_changed.connect(callback)
	elif not should_track and _camera.transform_changed.is_connected(callback):
		_camera.transform_changed.disconnect(callback)
	set_process(is_visible_in_tree() and not _effects.is_empty())


func _update_effects(now: float) -> void:
	var changed := false
	var opacity_by_region := {}
	for id: String in _effects.keys():
		var entry: Dictionary = _effects[id]
		if now >= float(entry.started) + LIFETIME_SECONDS:
			_discard(entry.marker)
			_effects.erase(id)
			changed = true
			continue
		var age: float = now - entry.started
		var opacity := 1.0
		if animations_enabled:
			opacity = smoothstep(0.0, FADE_IN_SECONDS, age) \
				* smoothstep(0.0, FADE_OUT_SECONDS, LIFETIME_SECONDS - age)
		entry.marker.modulate.a = opacity
		opacity_by_region[entry.region_id] = maxf(opacity, opacity_by_region.get(entry.region_id, 0.0))
	for region_id: String in _outlines.keys():
		if opacity_by_region.has(region_id):
			_outlines[region_id].modulate.a = opacity_by_region[region_id]
		else:
			_discard(_outlines[region_id])
			_outlines.erase(region_id)
	if changed:
		_refresh_layout()
		_sync_camera_tracking()


func _refresh_layout(camera_scale := 0.0) -> void:
	if _camera == null:
		return
	if not is_visible_in_tree():
		if not _label_rects.is_empty():
			_label_rects.clear()
			layout_changed.emit()
		for child in get_children():
			if child is Marker:
				(child as Marker).hide()
		return
	if _effects.is_empty() and _population.is_empty() and _label_rects.is_empty():
		return
	_layout_refresh_count += 1
	for outline: Outline in _outlines.values():
		outline.set_effective_scale(_camera.get_effective_scale())
	var detailed_values := _camera.camera_state.zoom > MapLodState.COUNTRY_EXIT_ZOOM
	for entry: Dictionary in _population.values():
		(entry.marker as Marker).set_detail_zoom(detailed_values)
	var items: Array[Dictionary] = []
	var markers := {}
	for id: String in _effects:
		_add_layout_item(items, markers, "report:" + id, _effects[id], "investment")
	for id: String in _population:
		_add_layout_item(items, markers, "population:" + id, _population[id], "region")
	var next_rects: Array[Rect2] = []
	var exclusions: Array[Rect2] = _exclusions.call()
	for result in Layout.solve(items, size, exclusions):
		if result.visible:
			var marker: Marker = markers[result.id]
			marker.position = result.rect.position
			marker.size = result.rect.size
			if result.kind == "investment":
				var report_id: String = result.id.trim_prefix("report:")
				var pin := _camera.map_to_screen(_effects[report_id].anchor)
				var pin_visible := true
				for rect in exclusions:
					if rect.has_point(pin):
						pin_visible = false
						break
				marker.set_pin(pin - marker.position, pin_visible)
			marker.show()
			next_rects.append(result.rect)
	if next_rects != _label_rects:
		_label_rects = next_rects
		if camera_scale == 0.0:
			layout_changed.emit()


func _add_layout_item(items: Array[Dictionary], markers: Dictionary, id: String,
		entry: Dictionary, kind: String) -> void:
	var marker: Label = entry.marker
	marker.hide()
	var anchor := _camera.map_to_screen(entry.anchor)
	if not Rect2(Vector2.ZERO, size).has_point(anchor):
		return
	items.append({"id": id, "kind": kind, "anchor": anchor, "size": marker.get_combined_minimum_size(),
		"priority": entry.priority, "fixed_position": kind == "region"})
	markers[id] = marker


func _create_marker(caption: String, investment: bool, compact_caption := "") -> Marker:
	var marker := Marker.new()
	marker.add_to_group("investment_completion_markers" if investment else "population_change_markers")
	marker.configure(caption, investment, compact_caption)
	add_child(marker)
	return marker


func _discard(node: CanvasItem) -> void:
	node.hide()
	node.queue_free()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
