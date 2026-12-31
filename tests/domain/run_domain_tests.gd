extends SceneTree

const CountryDefinition = preload("res://scripts/domain/geography/country_definition.gd")
const GeometryReference = preload("res://scripts/domain/geography/geometry_reference.gd")
const RegionDefinition = preload("res://scripts/domain/geography/region_definition.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const PopulationState = preload("res://scripts/domain/population/population_state.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const TerritorialControl = preload("res://scripts/domain/politics/territorial_control.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const WorldState = preload("res://scripts/domain/world/world_state.gd")

const ROOT := "PL-ADM1-14"
const CHILD := "PL-ADM2-1412"

var catalog := WorldCatalog.new()
var world := WorldState.new()
var control := TerritorialControl.new("PL", "PL")
var ids: Array[String] = []
var states: Array[RegionState] = []
var completed_groups := 0
var passed := 0
var failed := 0


func _initialize() -> void:
	# Fail closed if a runtime error interrupts the suite.
	quit(1)
	_register()
	_population()
	_partitions()
	_updates()
	_territorial_control()
	_dates()
	check(completed_groups == 6, "all test groups finished")
	print("Domain tests: %d passed, %d failed" % [passed, failed])
	if failed == 0:
		quit(0)


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)


func region(id: String, parent: String, level: int, country := "PL") -> RegionDefinition:
	var geometry := GeometryReference.new("fixture", id, "EPSG:4258", "2025-01-01")
	return RegionDefinition.new(id, "Test", country, parent, level, id.get_slice("-", 2), geometry)


func _register() -> void:
	var pl := CountryDefinition.new("PL", "Polska", "PL")
	check(catalog.add_country(pl) == OK, "register PL")
	check(catalog.add_country(pl) != OK, "duplicate country")
	check(catalog.add_country(CountryDefinition.new("T", "Test", "T")) == OK, "second country")
	check(catalog.add_country(CountryDefinition.new(" ", "Bad", "T")) != OK, "empty ID")
	var file := FileAccess.open("res://docs/data/PL_ADM1_REGISTRY.csv", FileAccess.READ)
	file.get_csv_line()
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() == 1 and row[0].is_empty():
			continue
		var geo := GeometryReference.new("prg-pl-2025", row[1], "EPSG:4258", "2025-01-01")
		var item := RegionDefinition.new(row[0], row[2], row[3], row[3], 1, row[1], geo)
		check(catalog.add_region(item) == OK, "register " + row[0])
		ids.push_front(item.id)
		var snapshot := PopulationSnapshot.new(item.id, 100, "synthetic", "2024-12-31", true)
		check(catalog.add_population_snapshot(snapshot) == OK, "baseline " + item.id)
		states.append(RegionState.new(item.id, control, 25, PopulationState.new(snapshot.total_population)))
	check(ids.size() == 16 and catalog.get_region_ids("PL").size() == 16, "16 definitions")
	check(catalog.get_region("PL-ADM1-02").source_code == "02", "leading zero")
	check(catalog.add_region(region(CHILD, ROOT, 2)) == OK, "ADM2")
	check(catalog.add_region(region("PL-ADM3-1412011", CHILD, 3)) == OK, "ADM3")
	check(catalog.get_parent_id(CHILD) == ROOT and catalog.get_children(ROOT) == [CHILD], "parent index")
	check(catalog.add_region(catalog.get_region(ROOT)) != OK, "duplicate region")
	check(catalog.add_country(CountryDefinition.new(ROOT, "Test", "X")) != OK, "ID collision")
	check(catalog.add_region(region("X-A-b", "missing", 2)) != OK, "missing parent")
	check(catalog.add_region(region("X-A-b", "X", 1, "X")) != OK, "missing country")
	check(catalog.add_region(region("X-A-b", "X-A-b", 2)) != OK, "self parent")
	check(catalog.add_region(region("X-A-b", "PL", 0)) != OK, "invalid level")
	check(catalog.add_region(region("X-A-b", ROOT, 3)) != OK, "level gap")
	check(catalog.add_region(region("T-area-b", ROOT, 2, "T")) != OK, "foreign parent")
	check(catalog.add_region(region("T-area-b", "T", 1, "T")) == OK, "foreign code")
	var undated_natural_earth := RegionDefinition.new("BY-ADM1-BY-BR", "Brest", "BY", "BY", 1,
		"BY-BR", GeometryReference.new("natural-earth-admin1-5.1.1", "BY-BR", "EPSG:4326", ""),
		"oblast")
	var undated_other_source := RegionDefinition.new("XX-ADM1-XX-01", "Test", "XX", "XX", 1,
		"XX-01", GeometryReference.new("other-dataset", "XX-01", "EPSG:4326", ""), "region")
	check(undated_natural_earth.is_valid(), "Natural Earth ADM1 allows its unpublished reference date")
	check(not undated_other_source.is_valid(), "other ADM1 sources still require a reference date")
	check(catalog.add_population_snapshot(catalog.get_population_snapshot(ROOT)) != OK, "duplicate snapshot")
	var transactional := WorldCatalog.new()
	transactional.add_country(CountryDefinition.new("PL", "Polska", "PL"))
	transactional.add_region(region("PL-ADM1-01", "PL", 1))
	transactional.add_region(region("PL-ADM1-02", "PL", 1))
	var valid_batch: Array = [
		PopulationSnapshot.new("PL-ADM1-01", 10, "fixture", "2024-12-31", false),
		PopulationSnapshot.new("PL-ADM1-02", 20, "fixture", "2024-12-31", false),
	]
	check(transactional.add_population_snapshots(valid_batch) == OK
		and transactional.get_population_snapshot("PL-ADM1-02").total_population == 20,
		"population batch registration")
	var atomic := WorldCatalog.new()
	atomic.add_country(CountryDefinition.new("PL", "Polska", "PL"))
	atomic.add_region(region("PL-ADM1-01", "PL", 1))
	check(atomic.add_population_snapshots([
		PopulationSnapshot.new("PL-ADM1-01", 10, "fixture", "2024-12-31", false),
		PopulationSnapshot.new("PL-ADM1-MISSING", 20, "fixture", "2024-12-31", false),
	]) == ERR_DOES_NOT_EXIST and atomic.get_population_snapshot("PL-ADM1-01") == null,
	"invalid population batch is atomic")
	var hierarchy := WorldCatalog.new()
	hierarchy.add_country(CountryDefinition.new("PL", "Polska", "PL"))
	hierarchy.add_region(region("PL-ADM1-14", "PL", 1))
	var adm2 := RegionDefinition.new("PL-ADM2-1401", "powiat testowy", "PL", "PL-ADM1-14", 2,
		"1401", GeometryReference.new("fixture", "1401", "EPSG:4258", "2025-01-01"), "land_county")
	var bad_adm2 := RegionDefinition.new("PL-ADM2-1402", "miasto testowe", "PL", "missing", 2,
		"1402", GeometryReference.new("fixture", "1402", "EPSG:4258", "2025-01-01"),
		"city_with_county_rights")
	check(hierarchy.add_regions([adm2, bad_adm2]) != OK and hierarchy.get_region(adm2.id) == null
		and hierarchy.get_children("PL-ADM1-14").is_empty(), "invalid ADM2 batch is atomic")
	check(hierarchy.add_regions([adm2]) == OK and hierarchy.get_parent_id(adm2.id) == "PL-ADM1-14"
		and hierarchy.get_children("PL-ADM1-14") == [adm2.id]
		and hierarchy.get_region_ids_at_level("PL", 2) == [adm2.id]
		and hierarchy.get_region(adm2.id).administrative_unit_type == "land_county",
		"ADM2 hierarchy and unit type")
	check(catalog.get_children("PL") == sorted_ids(), "sorted children")
	catalog.get_children("PL").clear()
	check(catalog.get_children("PL").size() == 16, "children isolation")
	completed_groups += 1


func sorted_ids() -> Array[String]:
	var sorted := ids.duplicate()
	sorted.sort()
	return sorted


func _population() -> void:
	check(not PopulationSnapshot.new(ROOT, -1, "test", "", true).is_valid(), "negative baseline")
	check(not PopulationSnapshot.new(ROOT, 1, "test", "", false).is_valid(), "missing date")
	check(not PopulationSnapshot.new(ROOT, 1, "test", "2025-02-29", true).is_valid(), "invalid date")
	check(not PopulationState.new(-1).is_valid(), "negative population")
	check(not PopulationState.new(1, -1, 0, true).is_valid(), "negative capacity")
	check(not PopulationState.new(1, 1, -1, true).is_valid(), "negative reservation")
	check(not PopulationState.new(1, 2, 0, true).is_valid(), "capacity exceeds population")
	check(not PopulationState.new(2, 1, 2, true).is_valid(), "overbooked")
	check(not PopulationState.new(2, 1).is_valid(), "unknown with capacity")
	check(PopulationState.new(20, 12, 4, true).available_workforce == 8, "available workforce")
	check(PopulationState.new(0).available_workforce == null, "unknown workforce")
	check(PopulationState.new(0, 0, 0, true).available_workforce == 0, "measured zero")
	completed_groups += 1


func _partitions() -> void:
	var child := RegionState.new(CHILD, control, 20, PopulationState.new(7))
	var root := RegionState.new(ROOT, control, 25, PopulationState.new(100))
	check(world.initialize(catalog, [ROOT, CHILD], [root, child]) != OK, "overlap")
	check(world.initialize(catalog, [ROOT, ROOT], [root, root]) != OK, "duplicate active")
	check(world.initialize(catalog, ["missing"], [child]) != OK, "unknown active")
	check(world.initialize(catalog, [ROOT], []) != OK, "missing state")
	check(world.initialize(catalog, [ROOT], [child]) != OK, "unexpected state")
	check(world.initialize(catalog, [ROOT, ids[0]], [root, root]) != OK, "duplicate state")
	var invalid := RegionState.new(ROOT, TerritorialControl.new("PL", "X"), 10)
	check(world.initialize(catalog, [ROOT], [invalid]) != OK, "unknown initial controller")
	check(world.initialize(catalog, [ROOT], [RegionState.new(ROOT, control, 0, null, ["x"])]) != OK,
		"initial orders must be empty")
	check(world.get_active_region_ids().is_empty(), "failed initialization is atomic")
	var partial := WorldState.new()
	check(partial.initialize(catalog, [CHILD], [child]) == OK, "active child")
	check(partial.aggregate_population(ROOT).total_population == 7, "inactive ancestor")
	var sum := partial.aggregate_population("PL")
	check(not sum.coverage_complete and sum.subtotal == 7 and sum.total_population == null, "uncovered")
	check(catalog.add_country(CountryDefinition.new("Y", "Y", "Y")) == ERR_LOCKED, "sealed")
	check(world.initialize(catalog, ids, states) == OK, "initialize ADM1")
	check(world.get_active_region_ids() == sorted_ids(), "sorted active IDs")
	world.get_active_region_ids().clear()
	sum = world.aggregate_population("PL")
	check(sum.complete and sum.total_population == 1600 and sum.known_regions == 16, "no double count")
	check(not world.aggregate_population(CHILD).complete, "inactive child")
	check(not world.aggregate_population("missing").found, "unknown area")
	check(world.replace_region_state(RegionState.new(ROOT, control, 0)) == OK, "missing population")
	sum = world.aggregate_population("PL")
	check(sum.coverage_complete and sum.unknown_regions == 1 and sum.total_population == null, "partial data")
	check(world.update_population(ROOT, PopulationState.new(0)) == OK, "known zero")
	check(world.aggregate_population(ROOT).total_population == 0, "zero total")
	check(world.aggregate_population("PL").total_population == 1500, "current total")
	check(catalog.get_population_snapshot(ROOT).total_population == 100, "historical total")
	completed_groups += 1


func _updates() -> void:
	var original := catalog.get_region(ROOT)
	check(world.get_region_state(ROOT).territorial_control == control, "initial control")
	check(world.apply_territorial_control_change(ROOT, TerritorialControl.new("PL", "T"),
		"2025-01-01", "occupation") == OK, "transfer control")
	var current := world.get_region_state(ROOT).territorial_control
	check(current.owner_country_id == "PL" and current.controller_country_id == "T", "split control")
	check(world.get_initial_territorial_control(ROOT).controller_country_id == "PL", "initial baseline")
	check(original == catalog.get_region(ROOT) and original.parent_id == "PL" and original.country_id == "PL"
		and original.geometry_reference.feature_id == "14" and original.geometry_reference.geometry_snapshot_date == "",
		"source preserved")
	check(world.apply_territorial_control_change(ROOT, TerritorialControl.new("X", "T"),
		"2025-01-02", "occupation") != OK, "bad owner")
	check(world.apply_territorial_control_change(ROOT, TerritorialControl.new("PL", "X"),
		"2025-01-02", "occupation") != OK, "bad controller")
	check(world.update_population(ROOT, PopulationState.new(-1)) != OK, "invalid replacement")
	check(world.replace_region_state(RegionState.new(ROOT, control, -1)) != OK, "low index")
	check(world.replace_region_state(RegionState.new(ROOT, control, 101)) != OK, "high index")
	check(world.replace_region_state(RegionState.new(ROOT, control, 5, null, [" "])) != OK, "empty order")
	check(world.replace_region_state(RegionState.new(ROOT, control, 5, null, ["a", "a"])) != OK, "duplicate order")
	check(world.get_region_state(ROOT).territorial_control == current
		and world.aggregate_population(ROOT).total_population == 0, "atomic failure")
	var orders: Array[String] = ["a"]
	check(world.replace_region_state(RegionState.new(ROOT, current, 100, PopulationState.new(1), orders)) == OK,
		"validated replacement")
	orders.clear()
	world.get_region_state(ROOT).active_order_ids.clear()
	check(world.get_region_state(ROOT).active_order_ids == ["a"], "order isolation")
	completed_groups += 1


func _territorial_control() -> void:
	var population_before: int = world.get_region_state(ROOT).population.total_population
	var history_before := world.get_control_change_history()
	check(world.apply_territorial_control_change("unknown", TerritorialControl.new("PL", "T"),
		"2025-01-02", "occupation") != OK, "unknown area is rejected")
	check(world.apply_territorial_control_change(ROOT, TerritorialControl.new("PL", "T", true),
		"2025-01-00", "dispute") != OK, "invalid date is rejected")
	check(world.apply_territorial_control_change(ROOT, TerritorialControl.new("PL", "T", true),
		"2025-01-02", "bad reason") != OK, "invalid reason id is rejected")
	check(world.get_control_change_history() == history_before,
		"rejected changes leave the campaign history intact")
	check(world.apply_territorial_control_change(ROOT, TerritorialControl.new("T", "T"),
		"2025-01-02", "treaty_cession") == OK, "ownership can transfer to another country")
	check(world.get_region_state(ROOT).territorial_control.owner_country_id == "T"
		and world.get_region_state(ROOT).territorial_control.controller_country_id == "T",
		"owner and controller can change together")
	var cession_summary := world.get_territorial_control("PL")
	check(cession_summary.is_owner_mixed and cession_summary.is_controller_mixed,
		"country summary separately flags mixed ownership and control")
	check(world.apply_territorial_control_change(ROOT, TerritorialControl.new("PL", "PL"),
		"2025-01-03", "treaty_return") == OK, "ownership can return to its original country")
	check(world.apply_territorial_control_change(ROOT, TerritorialControl.new("PL", "T", true),
		"2025-01-04", "territory_disputed") == OK, "area can become disputed while occupied")
	var occupied_summary := world.get_territorial_control("PL")
	check(occupied_summary.is_mixed and not occupied_summary.is_owner_mixed
		and occupied_summary.is_controller_mixed and occupied_summary.owner_country_id == "PL"
		and occupied_summary.controller_country_id.is_empty(),
		"country summary keeps uniform ownership separate from mixed controllers")
	check(world.apply_territorial_control_change(ROOT, TerritorialControl.new("PL", "PL"),
		"2025-01-05", "control_restored") == OK, "owner can regain control without changing geometry")
	var history := world.get_control_change_history(ROOT)
	check(history.size() == 5 and history[1].previous_control.owner_country_id == "PL"
		and history[1].new_control.owner_country_id == "T"
		and history[2].previous_control.owner_country_id == "T"
		and history[2].new_control.owner_country_id == "PL"
		and not history[3].previous_control.is_disputed
		and history[3].new_control.is_disputed
		and history[3].previous_control.controller_country_id == "PL"
		and history[3].new_control.controller_country_id == "T"
		and history[4].previous_control.controller_country_id == "T"
		and history[4].new_control.controller_country_id == "PL",
		"control history records date, cause, and previous and next states")
	check(world.get_control_change_history("PL").size() == 5,
		"country history aggregates changes from its active regions")
	var state = world.get_region_state(ROOT)
	check(state.territorial_control.controller_country_id == "PL"
		and not state.territorial_control.is_disputed
		and state.population.total_population == population_before,
		"control transitions preserve population and clear occupation on recovery")
	check(world.get_territorial_control("PL").region_count == 16
		and not world.get_territorial_control("PL").is_mixed,
		"country summary returns to uniform control after recovery")
	check(catalog.get_region(ROOT).geometry_reference.feature_id == "14"
		and catalog.get_region(ROOT).parent_id == "PL", "control transitions preserve source geography")
	completed_groups += 1


func _dates() -> void:
	check(DomainDate.add_days("2024-02-28", 1) == "2024-02-29", "add days crosses leap day")
	check(DomainDate.add_days("2024-02-28", 2) == "2024-03-01", "add days crosses leap month")
	check(DomainDate.add_days("2025-12-31", 1) == "2026-01-01", "add days crosses year boundary")
	check(DomainDate.add_days("2025-01-31", 180) == "2025-07-30", "add project duration")
	check(DomainDate.add_days("9999-12-31", 1).is_empty(), "add days rejects date overflow")
	check(DomainDate.add_days("2025-02-29", 1).is_empty(), "add days rejects invalid start date")
	check(DomainDate.add_days("2025-01-01", -1).is_empty(), "add days rejects negative offset")
	completed_groups += 1
