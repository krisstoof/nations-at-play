extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Initializer = preload("res://scripts/simulation/scenario_initializer.gd")

var passed := 0
var failed := 0


func check(value: bool, message: String) -> void:
	if value:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", message)


func make_catalog(count: int, missing := -1, reversed := false) -> RefCounted:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for index in count:
		var number := count - index - 1 if reversed else index
		var id := "R%04d" % number
		var geometry := Geometry.new("fixture", id, "EPSG:2180", "2025-01-01")
		catalog.add_region(Region.new(id, id, "PL", "PL", 1, id, geometry))
		if number != missing:
			catalog.add_population_snapshot(Snapshot.new(id, number, "fixture", "2024-12-31", true))
	return catalog


func config(count: int) -> Dictionary:
	return {"scenario_id": "test", "country_id": "PL", "start_date": "2025-01-01",
		"admin_level": 1, "infrastructure_index": 25, "expected_region_count": count}


func accepts_string_ids(ids: Array[String]) -> bool:
	return ids.is_empty()


func test_validation() -> void:
	var engine := SimulationEngine.new()
	check(not engine.is_initialized(), "initially uninitialized")
	check(engine.get_reader() == null, "reader before initialization")
	check(engine.get_step_index() == 0, "step index before initialization")
	check(engine.get_scenario_id().is_empty() and engine.get_start_date().is_empty(), "metadata before initialization")
	check(accepts_string_ids(engine.get_active_region_ids()), "typed empty active IDs before initialization")
	for result in [engine.step(), engine.execute_command({"type": "step"})]:
		check(not result.success and result.error == ERR_UNCONFIGURED and result.step_index == 0,
			"command before initialization rejected")
		check(accepts_string_ids(result.changed_region_ids), "typed IDs in unconfigured result")
	check(Initializer.create({}, config(3)).error == ERR_INVALID_PARAMETER, "initializer rejects dictionary catalog")
	check(engine.initialize({}, config(3)) == ERR_INVALID_PARAMETER, "engine rejects dictionary catalog")
	check(engine.initialize(null, config(3)) == ERR_INVALID_PARAMETER, "engine rejects null catalog")
	check(not engine.is_initialized() and engine.get_reader() == null, "failed initialization leaves engine uninitialized")
	check(engine.initialize(make_catalog(3), config(3)) == OK, "valid initialization after failures")
	var reader = engine.get_reader()
	var before_ids: Array[String] = reader.get_active_region_ids()
	var before_aggregate: Dictionary = reader.aggregate_population("PL")
	var before_states: Array = []
	for id in before_ids:
		var state = reader.get_region_state(id)
		before_states.append([state.region_id, state.infrastructure_index, state.population.total_population,
			state.territorial_control.owner_country_id, state.territorial_control.controller_country_id,
			state.active_order_ids.duplicate()])
	var invalid_commands: Array[Dictionary] = [
		{"type": null}, {"type": 1}, {"type": 1.5}, {"type": true},
		{"type": []}, {"type": {}}, {}, {"type": "unknown"}, {"type": "step", "extra": 1}
	]
	for command in invalid_commands:
		var result: Dictionary = engine.execute_command(command)
		check(not result.success and result.error == ERR_INVALID_PARAMETER and result.step_index == 0,
			"invalid command rejected: %s" % [command])
		check(accepts_string_ids(result.changed_region_ids), "typed IDs in rejected result")
		check(engine.get_step_index() == 0 and reader.get_step_index() == 0, "rejection preserves step")
		check(reader.get_active_region_ids() == before_ids and reader.aggregate_population("PL") == before_aggregate,
			"rejection preserves world aggregate")
		for i in before_ids.size():
			var state = reader.get_region_state(before_ids[i])
			check([state.region_id, state.infrastructure_index, state.population.total_population,
				state.territorial_control.owner_country_id, state.territorial_control.controller_country_id,
				state.active_order_ids] == before_states[i], "rejection preserves region state")
	var valid: Dictionary = engine.step()
	check(valid.success and valid.error == OK and valid.step_index == 1 and reader.get_step_index() == 1,
		"valid step after rejected commands")
	check(accepts_string_ids(valid.changed_region_ids), "typed IDs in successful result")


func _initialize() -> void:
	var run_large_benchmarks := "--benchmarks" in OS.get_cmdline_user_args()
	test_validation()
	var uninitialized := SimulationEngine.new()
	check(not uninitialized.step().success, "step before initialization rejected")
	check(uninitialized.initialize(null, config(1)) != OK, "null catalog rejected")
	for count in [1, 3, 16, 380, 1000]:
		var large_catalog: bool = count >= 380
		var step_count: int = 1000 if not large_catalog or run_large_benchmarks else 1
		var catalog := make_catalog(count)
		var other_catalog := make_catalog(count, -1, true)
		var engine := SimulationEngine.new()
		var other := SimulationEngine.new()
		var started := Time.get_ticks_usec()
		check(engine.initialize(catalog, config(count)) == OK, "initialize %d regions" % count)
		var elapsed_init := Time.get_ticks_usec() - started
		check(other.initialize(other_catalog, config(count)) == OK, "initialize reverse order")
		var reader = engine.get_reader()
		check(reader.get_active_region_ids() == other.get_reader().get_active_region_ids(), "sorted stable IDs")
		var ids: Array[String] = reader.get_active_region_ids()
		ids.clear()
		check(reader.get_active_region_ids().size() == count, "reader returns copied IDs")
		check(reader.get_region_state("R0000").infrastructure_index == 25, "scenario infrastructure")
		check(reader.get_region_state("R0000").territorial_control.owner_country_id == "PL", "initial owner")
		check(reader.get_region_population("R0000") == 0, "known zero remains known")
		check(reader.get_region_population("missing") == null, "unknown region")
		check(not engine.execute_command({"type": "invalid"}).success and engine.get_step_index() == 0, "invalid command is atomic")
		started = Time.get_ticks_usec()
		for step in step_count:
			engine.step()
			if step in [0, 99, 999]:
				check(reader.get_step_index() == step + 1, "step index")
		var elapsed_steps := Time.get_ticks_usec() - started
		for step in step_count:
			other.step()
		check(reader.get_step_index() == other.get_reader().get_step_index(), "deterministic step index")
		check(reader.aggregate_population("PL") == other.get_reader().aggregate_population("PL"), "deterministic state")
		started = Time.get_ticks_usec()
		var aggregation: Dictionary = reader.aggregate_population("PL")
		var elapsed_aggregate := Time.get_ticks_usec() - started
		check(aggregation.complete and aggregation.total_population == count * (count - 1) / 2, "complete population")
		check(engine.initialize(catalog, config(count)) == ERR_ALREADY_IN_USE, "repeat initialization rejected")
		check(reader.get_region_state("R0001").population != catalog.get_population_snapshot("R0001") if count > 1 else true, "separate population state")
		if large_catalog and not run_large_benchmarks:
			print("CHECK %d regions: one step; init %d us; aggregate %d us" % [count, elapsed_init, elapsed_aggregate])
		else:
			print("BENCH %d regions: init %d us; %d steps %d us; aggregate %d us" % [count, elapsed_init, step_count, elapsed_steps, elapsed_aggregate])
	var incomplete := SimulationEngine.new()
	var missing_catalog := make_catalog(3, 1)
	check(incomplete.initialize(missing_catalog, config(3)) == OK, "missing snapshot initialization")
	check(not incomplete.get_reader().aggregate_population("PL").complete, "missing snapshot makes aggregate incomplete")
	check(incomplete.get_reader().get_region_population("R0001") == null, "missing population remains null")
	var hierarchy := make_catalog(3)
	var child_geometry := Geometry.new("fixture", "child", "EPSG:2180", "2025-01-01")
	check(hierarchy.add_region(Region.new("child", "County", "PL", "R0000", 2, "01", child_geometry)) == OK,
		"register optional ADM2")
	var hierarchy_engine := SimulationEngine.new()
	check(hierarchy_engine.initialize(hierarchy, config(3)) == OK, "initialize with optional ADM2")
	check(hierarchy_engine.get_active_region_ids().size() == 3 and hierarchy_engine.get_reader().get_region_state("child") == null,
		"only ADM1 is active")
	check(hierarchy_engine.get_reader().aggregate_population("PL").total_population == 3, "ADM2 is not double counted")
	var no_data := Catalog.new()
	no_data.add_country(Country.new("PL", "Polska", "PL"))
	no_data.add_region(Region.new("empty", "Empty", "PL", "PL", 1, "empty",
		Geometry.new("fixture", "empty", "EPSG:2180", "2025-01-01")))
	var empty_engine := SimulationEngine.new()
	check(empty_engine.initialize(no_data, config(1)) == OK, "initialize without snapshots")
	check(not empty_engine.get_reader().aggregate_population("PL").complete, "all populations missing")
	var invalid := SimulationEngine.new()
	var bad := config(3)
	bad.infrastructure_index = 101
	check(invalid.initialize(make_catalog(3), bad) != OK, "invalid infrastructure rejected")
	bad = config(4)
	check(invalid.initialize(make_catalog(3), bad) != OK, "wrong expected region count")
	bad = config(3)
	bad.country_id = "UNKNOWN"
	check(invalid.initialize(make_catalog(3), bad) != OK, "unknown country rejected")
	print("Simulation tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)
