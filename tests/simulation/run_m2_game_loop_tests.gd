extends SceneTree

const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const Service = preload("res://scripts/save/save_game_service.gd")
const Repository = preload("res://scripts/save/save_game_repository.gd")
const HitTester = preload("res://scripts/map/region_hit_tester.gd")
const Selection = preload("res://scripts/map/region_selection.gd")
const GeometryFixture = preload("res://tests/map/region_selection_fixture.gd")
const WorldFixture = preload("res://tests/fixtures/m2_loop_fixture.gd")

var passed := 0
var failed := 0


func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", message)


func _initialize() -> void:
	await process_frame
	await _run_first_loop()
	print("M2 first-loop tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _run_first_loop() -> void:
	var geometry_fixture := GeometryFixture.new()
	check(geometry_fixture.setup() == OK, "offline MultiPolygon selection fixture loads")
	var hit_tester := HitTester.new()
	check(hit_tester.configure(geometry_fixture.data) == OK, "existing RegionHitTester configures")
	var selected_region: String = hit_tester.find_region(Vector2(0.5, 2.0))
	var selection := Selection.new()
	selection.configure([WorldFixture.ZERO_REGION, WorldFixture.INVESTMENT_REGION,
		WorldFixture.UNKNOWN_REGION])
	selection.select(selected_region)
	check(selected_region == WorldFixture.INVESTMENT_REGION and selection.has_selection(),
		"map hit test selects the regional investment target")
	var population_result := geometry_fixture.data.get_region_ids()
	check(population_result.size() == 3, "geometry fixture includes Polygon, MultiPolygon, hole, and nested region")

	var uninterrupted = WorldFixture.make_engine()
	var save_source = WorldFixture.make_engine()
	var reversed = WorldFixture.make_engine(true)
	check(uninterrupted != null and save_source != null and reversed != null,
		"three deterministic world instances initialize")
	if uninterrupted == null or save_source == null or reversed == null:
		geometry_fixture.cleanup()
		return
	var reader = save_source.get_reader()
	var aggregate: Dictionary = reader.aggregate_population(WorldFixture.COUNTRY_ID)
	check(aggregate.subtotal == 100_000 and aggregate.known_regions == 2
		and aggregate.unknown_regions == 1 and not aggregate.complete,
		"known zero and unknown population remain distinct in the country aggregate")
	check(reader.aggregate_population(WorldFixture.INVESTMENT_REGION).subtotal == 100_000
		and reader.get_region_state(WorldFixture.CHILD_REGION) == null,
		"ADM2 child is not activated or double-counted beside its ADM1 parent")
	var source_population: Variant = save_source._catalog.get_population_snapshot(WorldFixture.INVESTMENT_REGION)
	check(source_population.total_population == 100_000
		and reader.get_region_population(WorldFixture.INVESTMENT_REGION) == 100_000,
		"mutable simulation state starts as an independent population copy")
	var budget_before: int = reader.get_investment_budget(WorldFixture.COUNTRY_ID)
	check(budget_before == 5_000_000_000, "initial national investment budget is readable")
	var command := {"type": "start_infrastructure_investment",
		"region_id": selected_region, "scale": "MEDIUM"}
	check(save_source.execute_command(command).success
		and uninterrupted.execute_command(command).success
		and reversed.execute_command(command).success,
		"selected region accepts one MEDIUM investment in each path")
	check(save_source.get_reader().get_investment_budget(WorldFixture.COUNTRY_ID)
		== budget_before - 200_000_000, "MEDIUM investment cost is charged exactly once at start")
	for _day in 45:
		check(uninterrupted.step().success and save_source.step().success and reversed.step().success,
			"first 45 simulation days execute")
	check(save_source.get_reader().get_infrastructure_index(selected_region) == 25
		and save_source.get_active_investment(selected_region).completed_days == 45,
		"infrastructure effect remains pending before day 90")

	var source_clock := Clock.new()
	check(source_clock.configure(save_source) == OK, "save-source clock configures")
	var compatibility := Service.build_compatibility(save_source, save_source._catalog,
		{"dataset_id": "m2-fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "m2-population-fixture-v1")
	var service := Service.new()
	var test_dir := "res://.godot/m2-first-loop-%d" % Time.get_ticks_usec()
	service.repository = Repository.new(test_dir)
	check(service.save("slot_01", save_source, source_clock, "M2 first loop", compatibility,
		{"selected_region_id": selected_region}).success,
		"campaign saves at day 45 with selected region and active investment")
	var restored = WorldFixture.make_engine()
	var restored_clock := Clock.new()
	check(restored_clock.configure(restored) == OK, "restore-target clock configures")
	var loaded := service.restore("slot_01", restored, restored_clock, compatibility)
	check(loaded.success and loaded.metadata.step_index == 45
		and restored.get_step_index() == 45 and loaded.view.selected_region_id == selected_region,
		"saved campaign restores the step, selection, and current world")
	check(restored.export_save_state() == save_source.export_save_state(),
		"restore at checkpoint exactly matches the source simulation export")
	if not loaded.success:
		geometry_fixture.cleanup()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))
		return

	for _day in 135:
		check(uninterrupted.step().success and restored.step().success and reversed.step().success,
			"remaining simulation days execute after checkpoint")
	var uninterrupted_state: Dictionary = uninterrupted.export_save_state()
	var restored_state: Dictionary = restored.export_save_state()
	var reversed_state: Dictionary = reversed.export_save_state()
	check(uninterrupted_state.step_index == 180 and restored_state.step_index == 180
		and uninterrupted_state.current_date == "2025-06-30",
		"all scenarios reach the exact 180-day date and step")
	check(uninterrupted_state == restored_state,
		"save and restore continuation matches uninterrupted 180-day state exactly")
	check(uninterrupted_state == reversed_state,
		"reversing catalog registration order leaves all 180-day state identical")
	for engine in [uninterrupted, restored, reversed]:
		var current_reader = engine.get_reader()
		check(current_reader.get_infrastructure_index(selected_region) == 30
			and current_reader.get_active_investment(selected_region).is_empty(),
			"MEDIUM effect applies once and order completes")
		var finances: Dictionary = current_reader.get_last_month_finances(WorldFixture.COUNTRY_ID)
		check(not finances.is_empty() and finances.tax_revenue_pln > 0,
			"monthly economy records positive tax revenue")
		check(current_reader.get_investment_budget(WorldFixture.COUNTRY_ID) >= 0
			and finances.investment_expenses_pln == 0
			and finances.infrastructure_maintenance_paid_pln > 0,
			"completed project is not charged again; late-period upkeep stays a separate expense")
		var migration: Dictionary = current_reader.get_last_country_migration(WorldFixture.COUNTRY_ID)
		check(not migration.is_empty() and migration.data_complete == false
			and migration.unknown_regions == 1,
			"monthly migration preserves unknown population as incomplete data")
	var final_aggregate: Dictionary = restored.get_reader().aggregate_population(WorldFixture.COUNTRY_ID)
	check(final_aggregate.subtotal == 100_000 and final_aggregate.known_regions == 2
		and final_aggregate.unknown_regions == 1,
		"internal migration conserves known population without promoting unknown data")
	check(source_population.total_population == 100_000,
		"source population snapshot stays unchanged after 180 simulation days")
	geometry_fixture.cleanup()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))
