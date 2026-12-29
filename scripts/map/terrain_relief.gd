extends Node

## Uses the existing land fill as an exact mask, including holes and PRG's
## coastal water cuts. Holds one overview and at most one detail texture.
signal material_changed(value: ShaderMaterial)

const SHADER = preload("res://shaders/terrain_relief.gdshader")
const DEFAULT_DIRECTORY := "res://data/relief"
const SUBTLE := 0.18
const STRONG := 0.30
const SPACINGS := [4000, 1000, 500]

var _levels := {}
var _pending := {}
var _failed := {}
var _overview: Texture2D
var _detail: Texture2D
var _detail_spacing := 0
var _target_spacing := 0
var _material: ShaderMaterial
var _applied := false
var _enabled := true
var _administrative := true
var _strength := SUBTLE
var _meters_per_pixel := INF
var _visible_rect := Rect2()


func configure(metadata: Dictionary, directory := DEFAULT_DIRECTORY) -> void:
	set_process(false)
	if metadata.get("projected_crs") != "EPSG:3035":
		return
	var index := FileAccess.open(directory.path_join("index.json"), FileAccess.READ)
	if index == null:
		return
	var product: Variant = JSON.parse_string(index.get_as_text())
	if not product is Dictionary or product.get("schema_version") != 1 \
			or product.get("layer") != "terrain_relief" or product.get("projected_crs") != "EPSG:3035":
		return
	if not product.get("levels") is Array:
		return
	var meters := float(metadata.meters_per_map_unit)
	var origin := Vector2(float(metadata.origin_easting_m), float(metadata.origin_northing_m))
	for entry: Variant in product.levels:
		if not entry is Dictionary or not (entry.get("spacing_m") is int or entry.get("spacing_m") is float):
			continue
		var spacing := int(entry.get("spacing_m", 0))
		if spacing not in SPACINGS:
			continue
		var bounds: Variant = entry.get("bounds_epsg3035_m")
		if not bounds is Array or bounds.size() != 4 \
				or not bounds.all(func(value: Variant) -> bool: return (value is float or value is int) and is_finite(value)):
			continue
		var position := Vector2(bounds[0] - origin.x, origin.y - bounds[3]) / meters
		var size := Vector2(bounds[2] - bounds[0], bounds[3] - bounds[1]) / meters
		var filename := "relief-%d.png.bin" % spacing
		if size.x <= 0.0 or size.y <= 0.0 or entry.get("file") != filename:
			continue
		var pixels := Vector2i((size * meters / spacing).round())
		if pixels.x != entry.get("width") or pixels.y != entry.get("height"):
			continue
		var path := directory.path_join(filename)
		if FileAccess.file_exists(path):
			_levels[spacing] = {"path": path, "rect": Rect2(position, size), "size": pixels}
	_material = ShaderMaterial.new()
	_material.shader = SHADER


func set_view(map_transform: Transform2D, meters_per_pixel: float, visible_rect: Rect2) -> void:
	if not is_finite(meters_per_pixel) or meters_per_pixel <= 0.0:
		return
	_meters_per_pixel = meters_per_pixel
	_visible_rect = visible_rect
	if _material == null:
		return
	var map_scale := map_transform.get_scale()
	_material.set_shader_parameter("map_canvas_origin", map_transform.origin)
	_material.set_shader_parameter("canvas_to_map_scale", Vector2.ONE / map_scale)
	_refresh()


func set_enabled(value: bool) -> void:
	_enabled = value
	_refresh()


func set_administrative(value: bool) -> void:
	_administrative = value
	_refresh()


func set_strength(value: float) -> void:
	_strength = clampf(value, 0.0, STRONG)
	_refresh()


func get_active_spacing() -> int:
	return _detail_spacing if _detail != null else (4000 if _overview != null else 0)


func _refresh() -> void:
	if _material == null or _levels.is_empty():
		return
	var active := _enabled and _administrative and _meters_per_pixel < 12_000.0
	if not active:
		_target_spacing = 0
		_set_texture(4000, null)
		_set_texture(0, null)
	else:
		var fine_threshold := 740.0 if _target_spacing == 500 else 650.0
		var medium_threshold := 2000.0 if _target_spacing != 0 else 1750.0
		var target := 0
		for spacing in [500, 1000]:
			var threshold := fine_threshold if spacing == 500 else medium_threshold
			if _meters_per_pixel <= threshold and _intersects(spacing) and not _failed.has(spacing):
				target = spacing
				break
		_target_spacing = target
		if target == 0:
			_set_texture(0, null)
		elif _detail_spacing != target and _pending.size() <= int(_pending.has(4000)):
			_request(target)
		if _overview == null and _intersects(4000):
			_request(4000)
		var fade := 1.0 - smoothstep(7500.0, 12_000.0, _meters_per_pixel)
		_material.set_shader_parameter("strength", _strength * fade)
	var apply := active and (_overview != null or _detail != null)
	if _applied != apply:
		_applied = apply
		material_changed.emit(_material if apply else null)


func _intersects(spacing: int) -> bool:
	return _levels.has(spacing) and _visible_rect.intersects(_levels[spacing].rect)


func _request(spacing: int) -> void:
	if _pending.has(spacing) or _failed.has(spacing):
		return
	var path: String = _levels[spacing].path
	var worker := Thread.new()
	if worker.start(_decode_png.bind(path), Thread.PRIORITY_LOW) == OK:
		_pending[spacing] = worker
		set_process(true)
	else:
		_failed[spacing] = true


func _process(_delta: float) -> void:
	for spacing: int in _pending.keys():
		var worker: Thread = _pending[spacing]
		if worker.is_alive():
			continue
		_pending.erase(spacing)
		var raster := worker.wait_to_finish() as Image
		if raster == null or raster.get_size() != _levels[spacing].size:
			_failed[spacing] = true
		elif _enabled and _administrative and _meters_per_pixel < 12_000.0 \
				and _intersects(spacing) and (spacing == 4000 or spacing == _target_spacing):
			_set_texture(spacing, ImageTexture.create_from_image(raster))
	_refresh()
	set_process(not _pending.is_empty())


func _exit_tree() -> void:
	for worker: Thread in _pending.values():
		worker.wait_to_finish()
	_pending.clear()


static func _decode_png(path: String) -> Image:
	var bytes := FileAccess.get_file_as_bytes(path)
	var raster := Image.new()
	if bytes.is_empty() or raster.load_png_from_buffer(bytes) != OK:
		return null
	return raster


func _set_texture(spacing: int, texture: Texture2D) -> void:
	var overview := spacing == 4000
	if overview:
		if _overview == texture:
			return
		_overview = texture
	else:
		if _detail == texture:
			return
		_detail = texture
		_detail_spacing = spacing
	var slot := "overview" if overview else "detail"
	_material.set_shader_parameter("has_" + slot, texture != null)
	_material.set_shader_parameter(slot + "_texture", texture)
	if texture != null:
		var rect: Rect2 = _levels[spacing].rect
		_material.set_shader_parameter(slot + "_rect", Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))
