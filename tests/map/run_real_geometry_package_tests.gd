extends SceneTree

const MapData = preload("res://scripts/data/map_data_loader.gd")
const HitTester = preload("res://scripts/map/region_hit_tester.gd")
const DATA := "res://data/generated/europe-game-5.1.1-prg-2025"

var passed := 0
var failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not FileAccess.file_exists(DATA.path_join("geometry-manifest.json")):
		print("SKIP real geometry package test (generated data was not copied)")
		quit(0)
		return
	var data := MapData.new()
	check(data.load_from_directory(DATA) == OK, "load the real Europe package: " + data.get_last_error())
	if data.get_region_ids().is_empty():
		_finish()
		return
	check(data.has_adm2(), "load the optional package-backed ADM2 catalog")
	var county_ids: Array[String] = data.get_catalog().get_region_ids_at_level("PL", 2)
	check(county_ids.size() == 380, "all 380 county IDs are registered")
	var lod1_start := Time.get_ticks_usec()
	var lod1 := data.get_adm2_lod_vertices(1)
	var lod1_usec := Time.get_ticks_usec() - lod1_start
	var lod2_start := Time.get_ticks_usec()
	var lod2 := data.get_adm2_lod_vertices(2)
	var lod2_usec := Time.get_ticks_usec() - lod2_start
	check(lod1.size() > 0 and data.is_adm2_lod_loaded(1), "load ADM2 LOD1 from its package chunk")
	check(lod2.size() > 0 and data.is_adm2_lod_loaded(2), "load ADM2 LOD2 from its package chunk")
	print("Real geometry package LOD reads: LOD1 %d us (%d vertices), LOD2 %d us (%d vertices)" % [
		lod1_usec, lod1.size(), lod2_usec, lod2.size()])
	var tester := HitTester.new()
	check(tester.configure(data) == OK, "configure hit testing on reconstructed package geometry")
	for sample in [
		["Hel tip", Vector2(3095.877945651268, 2402.3353175957623), "PL-ADM1-22"],
		["western Vistula Spit", Vector2(3127.2763016350273, 2427.362856980637), "PL-ADM1-22"],
		["eastern Vistula Spit", Vector2(3148.4255060501478, 2415.5987593969226), "PL-ADM1-22"],
		["Frombork", Vector2(3155.9398223170438, 2422.6854606980546), "PL-ADM1-28"],
		["Bornholm island", Vector2(2841.2913416921974, 2371.576083769599), "ADM0-DK"],
		["Gotland island", Vector2(3025.5919757467886, 2086.3074141478423), "ADM0-SE"],
		["Vistula Lagoon", Vector2(3143.891195202628, 2428.9382152287158), ""]]:
		check(tester.find_region(sample[1]) == sample[2], "real point membership: " + sample[0])
	_finish()


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func _finish() -> void:
	print("Real geometry package integration: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)
