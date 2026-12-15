extends SceneTree

const LodState = preload("res://scripts/map/map_lod_state.gd")
const BorderLayer = preload("res://scripts/map/adm2_border_layer.gd")

var passed := 0
var failed := 0


func _initialize() -> void:
	quit(1)
	_test_thresholds_and_hysteresis()
	_test_direct_jumps()
	_test_single_cached_render_variant()
	print("Map LOD tests: %d passed, %d failed" % [passed, failed])
	if failed == 0:
		quit(0)


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func _test_thresholds_and_hysteresis() -> void:
	var state := LodState.new()
	for sample in [[1.0, 0], [2.0, 0], [3.5, 0], [3.99, 0], [4.0, 1],
			[6.0, 1], [7.0, 1], [7.99, 1], [8.0, 2], [12.0, 2], [16.0, 2]]:
		check(state.update_zoom(sample[0]) == sample[1], "LOD threshold %sx -> %d" % sample)
	state.update_zoom(4.0)
	check(state.update_zoom(3.75) == 1, "LOD1 hysteresis band below entry")
	check(state.update_zoom(3.49) == 0, "LOD0 exit threshold")
	state.update_zoom(8.0)
	check(state.update_zoom(7.5) == 2, "LOD2 hysteresis band below entry")
	check(state.update_zoom(6.99) == 1, "LOD1 return threshold")
	check(state.update_zoom(3.0) == 0, "LOD2 directly returns to LOD0")
	check(state.update_zoom(NAN) == 0, "non-finite zoom preserves current LOD")


func _test_direct_jumps() -> void:
	var state := LodState.new()
	check(state.update_zoom(16.0) == 2, "direct 1x to 16x activates LOD2")
	check(state.update_zoom(1.0) == 0, "direct 16x to 1x returns to LOD0")


func _test_single_cached_render_variant() -> void:
	var layer := BorderLayer.new()
	root.add_child(layer)
	var lod1 := PackedVector2Array([Vector2(1, 0), Vector2(1, 2)])
	var lod2 := PackedVector2Array([Vector2(1, 0), Vector2(1, 1), Vector2(1, 1), Vector2(1, 2)])
	check(layer.build_from_vertices(lod1, lod2) == OK, "build both border buffers once")
	var mesh1 := layer.get_mesh(1)
	var mesh2 := layer.get_mesh(2)
	check(mesh1 != null and mesh2 != null and mesh1.get_surface_count() == 1
		and mesh2.get_surface_count() == 1, "cache ArrayMesh resources per LOD")
	layer.set_active_lod(1)
	check(layer.get_active_lod() == 1 and layer.is_lod_visible(1) and not layer.is_lod_visible(2),
		"only LOD1 is rendered")
	layer.set_active_lod(2)
	check(layer.get_active_lod() == 2 and not layer.is_lod_visible(1) and layer.is_lod_visible(2),
		"only LOD2 is rendered")
	check(layer.get_mesh(1) == mesh1 and layer.get_mesh(2) == mesh2,
		"switching LOD preserves the existing ArrayMesh objects")
	layer.set_active_lod(0)
	check(not layer.is_lod_visible(1) and not layer.is_lod_visible(2), "LOD0 hides county borders")
	layer.free()
