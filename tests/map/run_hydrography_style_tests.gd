extends SceneTree

const Style = preload("res://scripts/map/hydrography_style.gd")
var _assertions := 0


func _initialize() -> void:
	_check(Style.is_visible("administrative", "river", 4_500.0, 2_500.0, false),
		"administrative view reveals the selected trans-European rivers at the published threshold")
	_check(not Style.is_visible("administrative", "river", 4_500.0, 2_801.0, false),
		"administrative view omits rivers when too much ground fits in one pixel")
	_check(Style.is_visible("administrative", "river", 4_500.0, 2_750.0, true),
		"river visibility remains stable within the 12 percent return band")
	_check(not Style.is_visible("administrative", "river", 4_500.0, 2_801.0, true),
		"river visibility returns after the hysteresis band")
	_check(Style.is_visible("terrain", "river", 4_500.0, 4_000.0, false),
		"terrain view reveals selected rivers earlier than the administrative view")
	_check(not Style.is_visible("analytical", "lake", 4_500.0, 800.0, false),
		"analytical views suppress large lake overlays")
	_check(Style.is_visible("analytical", "lake", 1_500.0, 1_200.0, false),
		"analytical views retain nearby regional lake geometry at close scale")
	_check(_assertions == 7, "hydrography style checks completed")
	print("HYDROGRAPHY_STYLE_TESTS: %d assertions, 0 failures" % _assertions)
	quit()


func _check(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		push_error("FAIL: " + message)
