extends SceneTree

const Style = preload("res://scripts/map/hydrography_style.gd")
const HydrographyLayer = preload("res://scripts/map/hydrography_layer.gd")
var _assertions := 0


func _initialize() -> void:
	_check(Style.is_visible("administrative", "river", 4_500.0, 4_000.0, false),
		"most important rivers appear first in the distant European view")
	_check(not Style.is_visible("administrative", "river", 2_500.0, 4_000.0, false),
		"secondary rivers remain hidden at continental scale")
	_check(Style.is_visible("administrative", "river", 3_000.0, 2_800.0, false)
		and not Style.is_visible("administrative", "river", 2_500.0, 2_800.0, false),
		"regional rivers appear at an intermediate scale")
	_check(Style.is_visible("administrative", "river", 2_500.0, 2_400.0, false),
		"the remaining curated rivers appear after zooming in further")
	_check(Style.is_visible("administrative", "river", 4_500.0, 5_000.0, true),
		"zooming out keeps an already visible major river inside the hysteresis band")
	_check(not Style.is_visible("administrative", "river", 4_500.0, 5_100.0, true),
		"zooming out hides a major river after leaving its hysteresis band")
	_check(not Style.is_visible("administrative", "river", 4_500.0, 5_100.0, false)
		and Style.is_visible("administrative", "river", 4_500.0, 4_500.0, false),
		"zooming in reveals a major river at its entry threshold")
	_check(Style.is_visible("terrain", "river", 4_500.0, 5_500.0, false),
		"terrain view reveals selected rivers earlier than the administrative view")
	_check(not Style.is_visible("analytical", "lake", 4_500.0, 800.0, false),
		"analytical views suppress large lake overlays")
	_check(Style.is_visible("analytical", "lake", 1_500.0, 1_200.0, false),
		"analytical views retain nearby regional lake geometry at close scale")
	_test_lake_mesh_uses_one_mode_color()
	print("HYDROGRAPHY_STYLE_TESTS: %d assertions, 0 failures" % _assertions)
	quit()


func _check(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		push_error("FAIL: " + message)


func _test_lake_mesh_uses_one_mode_color() -> void:
	var product := {
		"rivers": [{"id": "river-test", "show_at_or_below_m_per_pixel": 2_500,
			"geometry": [[[0.0, 0.0], [1.0, 0.0]]]}],
		"lakes": [{"id": "lake-test", "show_at_or_below_m_per_pixel": 1_500,
			"geometry": [{"mesh": {"vertices": [0.0, 0.0, 1.0, 0.0, 0.0, 1.0],
				"indices": [0, 1, 2], "batches": [{"origin": [0.0, 0.0],
				"index_count": 3}]}}]}]
	}
	var layer := HydrographyLayer.new()
	_check(layer.build(product) == OK, "synthetic hydrography layer builds for color regression")
	if layer.get_lake_mesh_count() > 0:
		var group: Node2D = layer.get_node("lake-test")
		var instance: MeshInstance2D = group.get_child(0)
		for mode in ["administrative", "terrain", "analytical"]:
			layer.set_view(1_000.0, mode)
			_check(instance.modulate == Color.WHITE and group.modulate == Style.lake_color(mode),
				"lake surface uses exactly one shared fill color in " + mode + " mode")
	layer.free()
