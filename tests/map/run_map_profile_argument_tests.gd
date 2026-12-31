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
	var cold_phase := ProfileScript._classify_adm1_cache_phase([], ["CZ", "DE", "PL"])
	var first_warm_phase := ProfileScript._classify_adm1_cache_phase(
		["CZ", "DE", "PL"], ["CZ", "DE", "PL"])
	var second_warm_phase := ProfileScript._classify_adm1_cache_phase(
		["CZ", "DE", "PL"], ["CZ", "DE", "PL"])
	if cold_phase != "first-entry":
		printerr("FAIL empty-before/populated-after ADM1 cache must be first-entry")
		failures += 1
	if first_warm_phase != "cached-repeat" or second_warm_phase != "cached-repeat":
		printerr("FAIL repeated populated ADM1 cache entries must be cached-repeat")
		failures += 1
	if failures == 0:
		print("PASS map profiler arguments scenarios=8 invalid=1; ADM1 cache cold=1 warm=2")
	quit(1 if failures else 0)
