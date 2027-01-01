extends SceneTree

const MapData = preload("res://scripts/data/map_data_loader.gd")
const PopulationMode = preload("res://scripts/map/modes/population_map_mode.gd")
const PopulationChange = preload("res://scripts/map/modes/population_change_map_mode.gd")
const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const MapModeController = preload("res://scripts/map/modes/map_mode_controller.gd")
const RegionInfoController = preload("res://scripts/ui/region_info_controller.gd")
const RegionInfoViewModel = preload("res://scripts/ui/region_info_view_model.gd")
const RegionInfoPanelScene = preload("res://scenes/ui/region_info_panel.tscn")


class PreviewRegion extends RefCounted:
	var fill_color := Color.WHITE
	var administrative_color := Color.WHITE

	func set_selection_tint_strength(_value: float) -> void:
		pass

	func set_fill_color(value: Color) -> void:
		fill_color = value

	func get_base_fill_color() -> Color:
		return fill_color

	func get_administrative_fill_color() -> Color:
		return administrative_color

	func set_administrative_fill_color(value: Color) -> void:
		administrative_color = value


class PreviewRenderer extends Node:
	var ids: Array[String] = []
	var regions := {}
	var country_view := false

	func set_region_ids(next_ids: Array[String]) -> void:
		ids = next_ids.duplicate()
		regions.clear()
		for region_id in ids:
			regions[region_id] = PreviewRegion.new()

	func get_region_ids() -> Array[String]:
		return ids.duplicate()

	func get_region(region_id: String):
		return regions.get(region_id)

	func is_country_view() -> bool:
		return country_view


class NullPopulationReader extends RefCounted:
	func get_region_population(_region_id: String) -> Variant:
		return null

	func aggregate_population(_country_id: String) -> Dictionary:
		return {"complete": false, "total_population": 0}

	func get_last_population_period() -> Dictionary:
		return {}

	func get_active_region_ids() -> Array[String]:
		return []


class PolandAggregateReader extends NullPopulationReader:
	var populations := {}

	func get_region_population(region_id: String) -> Variant:
		return populations.get(region_id)

	func aggregate_population(country_id: String) -> Dictionary:
		if country_id != "PL" or populations.size() != 16:
			return {"complete": false, "total_population": 0}
		var total := 0
		for value in populations.values():
			total += int(value)
		return {"complete": true, "total_population": total}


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
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(directory)):
		print("SKIP: generated PRG + Europe game map is unavailable")
		quit(0)
		return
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
	var polish_area := data.get_population_area_m2("ADM0-PL")
	_check(catalog.get_region("ADM0-PL") == null
		and catalog.get_population_snapshot("ADM0-PL") == null
		and polish_area > 0.0 and data.is_population_area_territory_complete("ADM0-PL"),
		"Poland gets country area from complete ADM1 geometry without an ADM0 record or snapshot")
	var expected_polish_area := 0.0
	for polish_region_id in catalog.get_region_ids_at_level("PL", 1):
		expected_polish_area += data.get_base_projected_area_m2(polish_region_id)
	_check(is_equal_approx(polish_area, expected_polish_area),
		"Poland's country area equals the sum of all 16 valid voivodeship areas")
	var polish_info := RegionInfoController.new()
	var polish_info_panel = RegionInfoPanelScene.instantiate()
	root.add_child(polish_info_panel)
	await process_frame
	polish_info._catalog = catalog
	polish_info._map_data = data
	polish_info._panel = polish_info_panel
	polish_info._configured = true
	polish_info._on_selection_changed("", "ADM0-PL")
	var polish_density := RegionInfoViewModel.format_decimal(
		37489087.0 / (polish_area / 1_000_000.0), 1) + " os./km" + String.chr(178)
	_check(polish_info_panel.visible and polish_info_panel._displayed_region_id == "ADM0-PL"
		and polish_info_panel._area.text.ends_with(RegionInfoViewModel.format_decimal(
			polish_area / 1_000_000.0, 1) + " km" + String.chr(178))
		and polish_info_panel._density.text.ends_with(polish_density),
		"RegionInfoController selects ADM0-PL and displays summed area with population density")
	var removed_polish_area: Dictionary = data._base_geometry["PL-ADM1-14"].duplicate(true)
	data._base_geometry.erase("PL-ADM1-14")
	_check(data.get_population_area_m2("ADM0-PL") == 0.0
		and not data.is_population_area_territory_complete("ADM0-PL"),
		"a missing voivodeship area makes the full Polish country area unavailable")
	polish_info._on_selection_changed("ADM0-PL", "ADM0-PL")
	_check(polish_info_panel._density.text.ends_with(RegionInfoViewModel.NO_DATA),
		"RegionInfoController suppresses density when any Polish ADM1 area is missing")
	data._base_geometry["PL-ADM1-14"] = removed_polish_area
	polish_info.free()
	polish_info_panel.queue_free()
	_check(data.get_population_area_m2("ADM0-AD") > 0.0
		and data.is_population_area_territory_complete("ADM0-AD"),
		"Andorra retains available full ADM0 geometry area for its country population")
	_check(data.get_population_area_m2("ADM0-RU") > 0.0
		and not data.is_population_area_territory_complete("ADM0-RU"),
		"Russia shows its available ADM0 area but marks the clipped European scope incompatible")
	_check(data.get_population_area_m2("ADM0-DE") > 0.0
		and data.is_population_area_territory_complete("ADM0-DE"),
		"Germany's ADM0 surface matches its country population before ADM1 loading: %s %s" % [
			str(data.get_adm1_geometry_resources().get("DE", {}).get("reconciliation", {})),
			str(data.get_map_bounds())])
	_check(data.get_population_area_m2("PL-ADM1-14") > 0.0
		and data.is_population_area_territory_complete("PL-ADM1-14"),
		"Poland's simulated voivodeship has available geometry at matching ADM1 scope")
	_check(data.load_adm1_country("DE") == OK
		and data.get_population_area_m2("ADM0-DE") > 0.0
		and data.is_population_area_territory_complete("ADM0-DE")
		and is_equal_approx(data.get_population_area_m2("ADM0-PL"), polish_area)
		and data.is_population_area_territory_complete("ADM0-PL"),
		"Germany keeps its base country area and complete scope after ADM1 loads")
	_check(data.get_population_area_m2("ADM0-AD") > 0.0
		and data.is_population_area_territory_complete("ADM0-AD")
		and data.is_population_area_territory_complete("PL-ADM1-14"),
		"Andorra and Poland retain their matching scopes while neighboring ADM1 loads")
	_check(data.load_adm1_country("RU") == OK
		and data.get_population_area_m2("ADM0-RU") > 0.0
		and not data.is_population_area_territory_complete("ADM0-RU"),
		"Russia remains scope-incompatible after its visible ADM1 regions load")
	var partially_clipped_russian_region := false
	for region_id in catalog.get_region_ids_at_level("RU", 1):
		if data.get_population_area_m2(region_id) > 0.0 \
				and not data.is_population_area_territory_complete(region_id):
			partially_clipped_russian_region = true
	_check(partially_clipped_russian_region,
		"partially clipped Russian ADM1 geometry displays area without enabling density")
	_check(data.unload_adm1_country("DE") and data.get_population_area_m2("ADM0-DE") > 0.0
		and data.is_population_area_territory_complete("ADM0-DE"),
		"Germany's country area scope is restored after releasing the ADM1 cache")
	_check(data.unload_adm1_country("RU") and data.get_population_area_m2("ADM0-RU") > 0.0
		and not data.is_population_area_territory_complete("ADM0-RU"),
		"Russia stays scope-incompatible after releasing the ADM1 cache")
	_check(data.get_population_area_m2("ADM0-AD") > 0.0
		and data.is_population_area_territory_complete("ADM0-AD")
		and data.is_population_area_territory_complete("PL-ADM1-14")
		and is_equal_approx(data.get_population_area_m2("ADM0-PL"), polish_area)
		and data.is_population_area_territory_complete("ADM0-PL"),
		"Andorra and Poland keep their area and population scopes after cache release")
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
	_test_controller_population_country_round_trip(catalog)
	print("Population real-map integration: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("POPULATION_MAP_INTEGRATION: PASS")
	quit(0 if failures == 0 else 1)


func _test_controller_population_country_round_trip(catalog) -> void:
	var renderer := PreviewRenderer.new()
	renderer.country_view = true
	renderer.set_region_ids(["ADM0-DE", "ADM0-AD", "ADM0-RU"])
	var controller := MapModeController.new()
	_check(controller.configure(catalog, renderer) == OK
		and controller.set_mode(MapModeController.Mode.POPULATION) == OK,
		"real MapModeController activates population colors in the ADM0 overview")
	var national_color: Color = renderer.get_region("ADM0-DE").get_base_fill_color()
	_check(national_color == PopulationScale.color_for(83577140),
		"Germany ADM0 starts with its national population color")
	renderer.country_view = false
	renderer.set_region_ids(catalog.get_region_ids_at_level("DE", 1))
	_check(controller.refresh() == OK,
		"real MapModeController refreshes population at Germany ADM1 zoom")
	renderer.country_view = true
	_check(controller.refresh() == OK,
		"real MapModeController refreshes after zooming back out with ADM1 cached")
	var all_german_regions_are_national := true
	for region_id in renderer.get_region_ids():
		all_german_regions_are_national = all_german_regions_are_national \
			and renderer.get_region(region_id).get_base_fill_color() == national_color
	_check(all_german_regions_are_national,
		"Germany's loaded ADM1 fills return to one uniform color matching ADM0 population")
	renderer.set_region_ids(["ADM0-AD"])
	_check(controller.refresh() == OK
		and catalog.get_region_ids_at_level("AD", 1).is_empty()
		and renderer.get_region("ADM0-AD").get_base_fill_color() == PopulationScale.color_for(81938),
		"Andorra keeps its ADM0 population color when no ADM1 statistics or geometry exist")
	renderer.set_region_ids(catalog.get_region_ids_at_level("RU", 1))
	var russian_national_color := PopulationScale.color_for(
		catalog.get_population_snapshot("ADM0-RU").total_population)
	_check(controller.refresh() == OK
		and catalog.get_population_snapshot("RU-ADM1-RU-ORE") == null,
		"Russia's ADM1 map activates with national data only")
	var all_russian_regions_are_national := true
	for region_id in renderer.get_region_ids():
		all_russian_regions_are_national = all_russian_regions_are_national \
			and renderer.get_region(region_id).get_base_fill_color() == russian_national_color
	_check(all_russian_regions_are_national,
		"countries without ADM1 statistics color every loaded unit by national population")
	var poland_reader := PolandAggregateReader.new()
	for region_id in catalog.get_region_ids_at_level("PL", 1):
		poland_reader.populations[region_id] = catalog.get_population_snapshot(region_id).total_population
	renderer.set_region_ids(catalog.get_region_ids_at_level("PL", 1))
	var poland_controller := MapModeController.new()
	_check(poland_controller.configure(catalog, renderer, poland_reader) == OK
		and poland_controller.set_mode(MapModeController.Mode.POPULATION) == OK,
		"Poland's country map configures with a complete simulated ADM1 aggregate")
	var polish_color := PopulationScale.color_for(37489087)
	var poland_is_uniform := true
	for region_id in renderer.get_region_ids():
		poland_is_uniform = poland_is_uniform \
			and renderer.get_region(region_id).get_base_fill_color() == polish_color
	_check(poland_is_uniform, "Poland's country overview uses the complete simulated national total")
	renderer.free()
