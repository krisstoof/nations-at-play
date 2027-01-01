extends SceneTree

const MapData = preload("res://scripts/data/map_data_loader.gd")
const PopulationMode = preload("res://scripts/map/modes/population_map_mode.gd")
const PopulationChange = preload("res://scripts/map/modes/population_change_map_mode.gd")
const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")


class PreviewRenderer extends Node:
	var ids: Array[String] = []

	func get_region_ids() -> Array[String]:
		return ids.duplicate()


class NullPopulationReader extends RefCounted:
	func get_region_population(_region_id: String) -> Variant:
		return null

	func aggregate_population(_country_id: String) -> Dictionary:
		return {"complete": false, "total_population": 0}

	func get_last_population_period() -> Dictionary:
		return {}

	func get_active_region_ids() -> Array[String]:
		return []

	func get_last_region_migration(_region_id: String) -> Dictionary:
		return {}


var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: ", label)


func _run() -> void:
	var directory := OS.get_environment("NATIONS_GAME_MAP_DIR")
	if directory.is_empty():
		directory = "res://data/generated/europe-game-5.1.1-prg-2025"
	var data := MapData.new()
	var status: Error = data.load_from_directory(directory, "res://data/population/index.json",
		"res://data/europe/country_catalog.json", true)
	_check(status == OK, "composite real map loads with the production population index: "
		+ data.get_last_error())
	if status != OK:
		quit(1)
		return
	var catalog = data.get_catalog()
	_check(data.get_population_error().is_empty(), "real map has no population load warning")
	_check(catalog.get_region("ADM0-PL") == null
		and catalog.get_population_snapshot("ADM0-PL") == null,
		"Poland stays ADM1-only without synthetic ADM0 geometry or population")
	var polish_total := 0
	var polish_complete := true
	for region_id in catalog.get_region_ids_at_level("PL", 1):
		var snapshot = catalog.get_population_snapshot(region_id)
		if snapshot == null:
			polish_complete = false
		else:
			polish_total += snapshot.total_population
	_check(catalog.get_region_ids_at_level("PL", 1).size() == 16
		and polish_complete and polish_total == 37489087,
		"GUS snapshots cover 16 active Polish ADM1 regions and sum to 37,489,087")
	_check(catalog.get_population_snapshot("PL-ADM1-14").total_population == 5508322,
		"Mazowieckie uses the GUS population 5,508,322")
	_check(catalog.get_population_snapshot("ADM0-DE").total_population == 83577140,
		"Germany ADM0 uses Eurostat population 83,577,140")
	_check(catalog.get_population_snapshot("DE-ADM1-DE2").total_population == 13248928,
		"Bayern keeps the Eurostat population 13,248,928")
	_check(catalog.get_population_snapshot("ADM0-AD").total_population == 81938,
		"Andorra uses the World Bank annual estimate 81,938")
	var bavaria = catalog.get_region("DE-ADM1-DE2")
	_check(bavaria != null and bavaria.name == "Bayern" and bavaria.name_pl == "Bawaria",
		"Polish preview name is available while source name remains Bayern")
	var null_reader := NullPopulationReader.new()
	var summary: Dictionary = PopulationMode.country_summary(catalog, "DE", null_reader)
	_check(summary.is_complete and summary.total_population == 83577140,
		"country summary falls back to complete statistical snapshots when reader returns null")
	var renderer := PreviewRenderer.new()
	renderer.ids = ["DE-ADM1-DE2"]
	var prepared: Dictionary = PopulationMode.new().prepare(catalog, renderer, null_reader)
	_check(prepared.ok and prepared.colors["DE-ADM1-DE2"]
		== PopulationScale.color_for(13248928),
		"ADM1 preview uses statistical snapshots when reader returns null")
	var change: Dictionary = PopulationChange.new().prepare(renderer, null_reader)
	_check(change.colors["DE-ADM1-DE2"] == PopulationChange.NO_DATA
		and not change.labels.has("DE-ADM1-DE2"),
		"population-change mode remains unavailable for unsimulated foreign regions")
	print("Population real-map integration: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
