extends SceneTree

const Fixture = preload("res://tests/map/map_fixture.gd")
const Renderer = preload("res://scripts/map/map_renderer.gd")
const RegionSelectionOverlay = preload("res://scripts/map/region_selection_overlay.gd")

var _checks := 0
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_errors += 1
		printerr("FAIL: ", message)


func _run() -> void:
	var fixture := Fixture.new()
	var renderer := Renderer.new()
	root.add_child(renderer)
	_check(fixture.setup() == OK and fixture.load_mesh(fixture.source) == OK
		and renderer.build(fixture.data, fixture.meshes) == OK,
		"the synthetic map builds before operational fronts are shown")
	var active_orders: Array[Dictionary] = [{"operation_id": "operation-00000001",
		"target_region_id": Fixture.ID, "status": "active"}]
	renderer.set_operational_fronts(active_orders, 2.0)
	var front: Node = renderer.find_child("OperationalFront_operation-00000001", true, false)
	_check(renderer.get_operational_front_region_ids() == [Fixture.ID]
		and front != null and front.visible and front.z_index == 4,
		"active operations render a separate, visible front outline")
	if front != null and front.get_child_count() > 0:
		_check((front.get_child(0) as MeshInstance2D).mesh != null
			and (front.get_child(0) as MeshInstance2D).modulate == Color("e05b53"),
			"active fronts use the combat color and cached region geometry")
	var pending_orders: Array[Dictionary] = [{"operation_id": "operation-00000001",
		"target_region_id": Fixture.ID, "status": "awaiting_government_decision"}]
	renderer.set_operational_fronts(pending_orders, 3.0)
	front = renderer.find_child("OperationalFront_operation-00000001", true, false)
	if front != null and front.get_child_count() > 0:
		_check((front.get_child(0) as MeshInstance2D).modulate == Color("f2c66d"),
			"orders awaiting government approval use the gold front color")
		renderer.set_operational_front_effective_scale(6.0)
		_check(is_equal_approx((front as RegionSelectionOverlay).get_effective_screen_width(6.0), 5.0),
			"front outlines preserve their screen width while the camera zooms")
	else:
		_check(false, "the pending front outline remains visible after order state changes")
	renderer.set_operational_fronts([], 1.0)
	await process_frame
	_check(renderer.get_operational_front_region_ids().is_empty()
		and renderer.find_child("OperationalFront_operation-00000001", true, false) == null,
		"removing a front order removes its overlay")
	renderer.free()
	fixture.cleanup()
	print("Operational front overlay checks: %d passed, %d failed" % [_checks - _errors, _errors])
	quit(1 if _errors > 0 else 0)
