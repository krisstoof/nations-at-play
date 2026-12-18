extends SceneTree

const Marker = preload("res://scripts/map/map_change_marker.gd")
const PopulationChange = preload("res://scripts/map/modes/population_change_map_mode.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_orders(3255)
	_test_orders(-3255)
	_test_threshold_crossings(1255)
	_test_zero_and_missing()
	_test_detailed_width_is_restored()
	print("Map change marker tests: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_orders(delta: int) -> void:
	var marker := _create_marker(delta)
	var detailed: String = PopulationChange.format_change(delta)
	var compact: String = PopulationChange.compact_change(delta)
	marker.set_detail_zoom(true)
	_check(marker.text == detailed,
		"positive/negative marker starts with the exact detailed value (%d)" % delta)
	marker.set_detail_zoom(false)
	_check(marker.text == compact, "positive/negative detail → compact (%d)" % delta)
	marker.set_detail_zoom(true)
	_check(marker.text == detailed, "compact → detail restores full value (%d)" % delta)
	marker.set_detail_zoom(false)
	_check(marker.text == compact, "positive/negative compact → detail → compact (%d)" % delta)
	marker.free()


func _test_threshold_crossings(delta: int) -> void:
	var marker := _create_marker(delta)
	for zoom in [2.9, 3.0, 2.99, 3.01, 2.8, 3.2, 2.999, 3.0]:
		var detailed: bool = float(zoom) >= 3.0
		marker.set_detail_zoom(detailed)
		var expected: String = PopulationChange.format_change(delta) if detailed \
			else PopulationChange.compact_change(delta)
		_check(marker.text == expected, "repeated zoom threshold crossing at %.3f" % zoom)
	marker.free()


func _test_zero_and_missing() -> void:
	var zero := _create_marker(0)
	_check(zero.text == "= 0 os.", "zero has a signed non-change unit label")
	zero.set_detail_zoom(false)
	_check(zero.text == "= 0", "compact zero remains distinct")
	zero.set_detail_zoom(true)
	_check(zero.text == "= 0 os.", "zoom restores detailed zero")
	zero.free()

	var missing := _create_marker(null)
	_check(missing.text == "— brak danych", "missing data has its own detailed label")
	missing.set_detail_zoom(false)
	_check(missing.text == "—", "missing data has a compact marker")
	missing.set_detail_zoom(true)
	_check(missing.text == "— brak danych", "zoom restores the full missing-data label")
	missing.free()


func _test_detailed_width_is_restored() -> void:
	var marker := _create_marker(3255)
	marker.set_detail_zoom(true)
	var detailed_width := marker.get_combined_minimum_size().x
	marker.set_detail_zoom(false)
	var compact_width := marker.get_combined_minimum_size().x
	marker.set_detail_zoom(true)
	var restored_width := marker.get_combined_minimum_size().x
	_check(compact_width < detailed_width, "compact text reduces the measured marker width")
	_check(restored_width == detailed_width and marker.text == PopulationChange.format_change(3255),
		"returning to detail restores exact text and its measured width")
	marker.free()


func _create_marker(delta: Variant) -> Marker:
	var marker := Marker.new()
	root.add_child(marker)
	marker.configure(PopulationChange.format_change(delta), false,
		PopulationChange.compact_change(delta))
	return marker


func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: ", message)
