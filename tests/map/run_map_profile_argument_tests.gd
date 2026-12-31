extends SceneTree

const ProfileScript = preload("res://tests/map/profile_adm0_runtime.gd")


func _initialize() -> void:
	var failures := 0
	for scenario in ["static", "route-static", "pan", "zoom", "wheel", "select", "panels", "comparison-refresh"]:
		var parsed: Dictionary = ProfileScript._parse_arguments(PackedStringArray([
			"--scenario=" + scenario,
		]))
		if str(parsed.get("profile_scenario", "")) != scenario:
			printerr("FAIL --scenario=%s was not retained" % scenario)
			failures += 1
	var invalid: Dictionary = ProfileScript._parse_arguments(PackedStringArray([
		"--scenario=pan-typo",
	]))
	if str(invalid.get("argument_error", "")).is_empty():
		printerr("FAIL an unsupported explicit scenario must be rejected")
		failures += 1
	if failures == 0:
		print("PASS map profiler argument compatibility scenarios=8 invalid=1")
	quit(1 if failures else 0)
