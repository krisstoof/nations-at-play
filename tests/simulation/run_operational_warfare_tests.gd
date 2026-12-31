extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const OperationalWarfare = preload("res://scripts/simulation/operational_warfare_system.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const SaveService = preload("res://scripts/save/save_game_service.gd")
const SaveRepository = preload("res://scripts/save/save_game_repository.gd")
const SaveCodec = preload("res://scripts/save/save_game_codec.gd")
const SimulationClock = preload("res://scripts/simulation/simulation_clock.gd")
const OperationalWarfareDemo = preload("res://scripts/simulation/operational_warfare_demo_scenario.gd")

const PLAYER_REGION := "PL-ADM1-01"
const OWN_TARGET_REGION := "PL-ADM1-02"
const TARGET_REGION := "CZ-ADM1-01"
const START_DATE := "2025-01-01"

var _checks := 0
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_errors += 1
		printerr("FAIL: ", message)


func _catalog() -> Catalog:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	catalog.add_country(Country.new("CZ", "Czechy", "CZ"))
	catalog.add_region(Region.new(PLAYER_REGION, "Region gracza", "PL", "PL", 1, "01",
		Geometry.new("fixture", "PL-01", "EPSG:4258", "2025-01-01")))
	catalog.add_region(Region.new(OWN_TARGET_REGION, "Region odzyskiwany", "PL", "PL", 1, "02",
		Geometry.new("fixture", "PL-02", "EPSG:4258", "2025-01-01")))
	catalog.add_region(Region.new(TARGET_REGION, "Region celu", "CZ", "CZ", 1, "01",
		Geometry.new("fixture", "CZ-01", "EPSG:4258", "2025-01-01")))
	return catalog


func _configuration(government_limit_pln: int = 1_000_000_000,
		attack_modifier_bps: int = 10_000, defense_modifier_bps: int = 10_000,
		defender_personnel: int = 20_000, initial_personnel: int = 40_000,
		supply_person_days: int = 1_000_000) -> Dictionary:
	return {"conflict_id": "test-border-conflict", "title": "Testowa obrona granicy",
		"opponent_country_id": "CZ", "theater_region_ids": [TARGET_REGION],
		"commanders": [{"id": "GEN-01", "name": "Gen. Testowy", "skill_bps": 10_000}],
		"force_profile": {"initial_personnel": initial_personnel,
			"equipment_bps": 8_000, "readiness_bps": 8_000, "training_bps": 7_000,
			"morale_bps": 8_000, "supply_person_days": supply_person_days,
			"cost_per_person_day_pln": 100, "supply_cost_per_person_day_pln": 25},
		"regions": {TARGET_REGION: {"terrain_id": "hills",
			"attack_modifier_bps": attack_modifier_bps,
			"defense_modifier_bps": defense_modifier_bps,
			"defender_personnel": defender_personnel,
			"defender_equipment_bps": 7_000, "defender_readiness_bps": 7_000,
			"defender_training_bps": 7_000, "defender_morale_bps": 7_000,
			"defense_rating_bps": 10_000}},
		"government_cost_limit_pln": government_limit_pln}


func _system(config: Dictionary) -> OperationalWarfare:
	var system := OperationalWarfare.new()
	_check(system.initialize(_catalog(), "PL", [PLAYER_REGION, TARGET_REGION], config) == OK,
		"two-country operational conflict initializes from validated aggregate force profiles")
	return system


func _command(supply_person_days: int = 1_000_000,
		stop_conditions: Dictionary = {}) -> Dictionary:
	if stop_conditions.is_empty():
		stop_conditions = {"max_losses_people": 20_000, "minimum_morale_bps": 0,
			"halt_on_supply_exhaustion": false}
	return {"type": "start_operational_order", "target_region_id": TARGET_REGION,
		"political_objective_id": "restore_control", "commander_id": "GEN-01",
		"force_people": 20_000, "supply_person_days": supply_person_days,
		"stop_conditions": stop_conditions}


func _apply_day(system: OperationalWarfare, day_offset: int,
		controller: String = "CZ") -> Dictionary:
	var date: String = DomainDate.add_days(START_DATE, day_offset)
	var preview: Dictionary = system.preview_day(date, {TARGET_REGION: controller})
	if preview.get("success", false):
		system.apply_preview(preview)
	return preview


func _run() -> void:
	_test_order_and_aggregate_force_validation()
	_test_supply_terrain_and_defense_change_the_outcome()
	_test_proportional_supply_coverage()
	_test_last_supply_day_completion_ordering()
	_test_cost_approval_and_stop_conditions()
	_test_cost_overrun_rejection_returns_reservations_once()
	_test_preview_is_atomic_and_refunds_once()
	_test_operational_and_political_success_are_separate()
	_test_conflict_ceasefire_lifecycle()
	_test_stopped_state_round_trip_and_rejection()
	_test_front_history_and_reissue_round_trip()
	_test_engine_step_control_transfer_and_save_load()
	_test_owned_region_recovery()
	_test_recovery_then_loss_before_ceasefire_round_trip()
	_test_disputed_region_recovery_round_trip()
	_test_save_service_multistate_round_trips()
	_test_manual_demo_scenario()
	print("Operational warfare checks: %d passed, %d failed" % [_checks - _errors, _errors])
	quit(1 if _errors > 0 else 0)


func _test_order_and_aggregate_force_validation() -> void:
	var system := _system(_configuration())
	var invalid_target := _command()
	invalid_target.target_region_id = PLAYER_REGION
	var before := system.export_save_state()
	var rejected: Dictionary = system.start_operation(invalid_target, START_DATE, "CZ")
	_check(not rejected.success and system.export_save_state() == before,
		"an operation cannot target an allied region and rejected orders do not mutate state")
	var started: Dictionary = system.start_operation(_command(), START_DATE, "CZ")
	_check(started.success and started.order.status == OperationalWarfare.STATUS_ACTIVE
		and started.order.political_objective_id == "restore_control"
		and started.order.force_people == 20_000
		and started.order.commander_id == "GEN-01"
		and started.order.stop_conditions.max_losses_people == 20_000,
		"the persisted operational order includes objective, aggregate force, commander, and stop conditions")
	_check(system.get_public_configuration().available_personnel == 20_000
		and system.get_public_configuration().available_supply_person_days == 0,
		"assigned personnel and supplies are reserved as aggregates")


func _test_supply_terrain_and_defense_change_the_outcome() -> void:
	var supplied := _system(_configuration())
	var unsupplied := _system(_configuration())
	var hill_config := _configuration()
	hill_config.regions[TARGET_REGION].attack_modifier_bps = 5_000
	var hills := _system(hill_config)
	var fortified_config := _configuration()
	fortified_config.regions[TARGET_REGION].defense_rating_bps = 20_000
	var fortified := _system(fortified_config)
	_check(supplied.start_operation(_command(600_000), START_DATE, "CZ").success
		and unsupplied.start_operation(_command(0), START_DATE, "CZ").success
		and hills.start_operation(_command(600_000), START_DATE, "CZ").success
		and fortified.start_operation(_command(600_000), START_DATE, "CZ").success,
		"controlled supply and terrain scenarios accept the same operation order")
	_apply_day(supplied, 1)
	_apply_day(unsupplied, 1)
	_apply_day(hills, 1)
	_apply_day(fortified, 1)
	var supplied_order: Dictionary = supplied.get_orders()[0]
	var unsupplied_order: Dictionary = unsupplied.get_orders()[0]
	var hills_order: Dictionary = hills.get_orders()[0]
	var fortified_order: Dictionary = fortified.get_orders()[0]
	_check(supplied_order.progress_basis_points > unsupplied_order.progress_basis_points
		and supplied_order.daily_cost_pln > unsupplied_order.daily_cost_pln,
		"logistics increase operational progress and add a visible daily supply cost")
	_check(hills_order.progress_basis_points < supplied_order.progress_basis_points
		and fortified_order.progress_basis_points < supplied_order.progress_basis_points,
		"attacker terrain and defender preparation both reduce operational progress")
	_check(supplied_order.attacker_losses_people > 0
		and supplied_order.defender_losses_people > 0
		and supplied_order.current_morale_bps < 8_000,
		"daily simulation records aggregate losses and morale changes")


func _test_proportional_supply_coverage() -> void:
	var stocks := [0, 1, 10_000, 20_000, 40_000]
	var quotes: Array[Dictionary] = []
	var orders: Array[Dictionary] = []
	var final_orders: Array[Dictionary] = []
	for stock: int in stocks:
		var system := _system(_configuration(9_000_000_000_000_000, 20_000, 5_000,
			20_000, 40_000, stock))
		var command := _command(stock, {"max_losses_people": 20_000,
			"minimum_morale_bps": 0, "halt_on_supply_exhaustion": false})
		var quote: Dictionary = system.quote_operation(command, "CZ")
		var started: Dictionary = system.start_operation(command, START_DATE, "CZ")
		var preview: Dictionary = system.preview_day("2025-01-02", {TARGET_REGION: "CZ"})
		quotes.append(quote)
		orders.append(preview.get("state", {}).get("orders", [{}])[0])
		_check(quote.get("available", false) and started.get("success", false)
			and preview.get("success", false),
			"a 20,000-person force accepts supply stock %d and previews one day" % stock)
		if preview.get("success", false):
			system.apply_preview(preview)
			for day in range(2, 150):
				if system.get_orders()[0].status != OperationalWarfare.STATUS_ACTIVE:
					break
				var next_preview: Dictionary = system.preview_day(
					DomainDate.add_days(START_DATE, day), {TARGET_REGION: "CZ"})
				if not next_preview.get("success", false):
					break
				system.apply_preview(next_preview)
		final_orders.append(system.get_orders()[0])
	var expected_coverage := [0, 1, 5_000, 10_000, 10_000]
	var expected_daily_supply_cost := [0, 25, 250_000, 500_000, 500_000]
	var coverage_matches := true
	var cost_matches := true
	var first_day_matches := true
	var forecast_matches := true
	for index in stocks.size():
		coverage_matches = coverage_matches \
			and int(quotes[index].get("supply_coverage_bps", -1)) == expected_coverage[index]
		cost_matches = cost_matches \
			and int(quotes[index].get("daily_cost_pln", -1)) == 2_000_000 + expected_daily_supply_cost[index]
		first_day_matches = first_day_matches \
			and int(orders[index].get("cost_incurred_pln", -1)) \
				== 2_000_000 + expected_daily_supply_cost[index]
		forecast_matches = forecast_matches \
			and final_orders[index].status == OperationalWarfare.STATUS_COMPLETED \
			and int(final_orders[index].cost_incurred_pln) \
				== int(quotes[index].forecast_cost_pln) \
			and int(quotes[index].forecast_cost_pln) \
				== 2_000_000 * int(quotes[index].estimated_days) + stocks[index] * 25
	_check(coverage_matches,
		"supply coverage reports the actual 0, 1, 10,000, 20,000 and 40,000 person-days")
	_check(cost_matches and first_day_matches,
		"forecast and simulation charge only the person-days actually consumed each day")
	_check(forecast_matches,
		"the full forecast matches actual cost after operations finish with each tested stock level")
	_check(int(quotes[2].progress_per_day_bps) > int(quotes[0].progress_per_day_bps)
		and int(quotes[3].progress_per_day_bps) > int(quotes[2].progress_per_day_bps)
		and int(orders[2].current_morale_bps) > int(orders[0].current_morale_bps)
		and int(orders[3].current_morale_bps) > int(orders[2].current_morale_bps),
		"partial daily supply proportionally improves effectiveness and morale in forecast and simulation")
	var zero_stock := _system(_configuration(9_000_000_000_000_000, 20_000, 5_000,
		20_000, 40_000, 0))
	var halt_command := _command(0, {"max_losses_people": 20_000,
		"minimum_morale_bps": 0, "halt_on_supply_exhaustion": true})
	var halt_start: Dictionary = zero_stock.start_operation(halt_command, START_DATE, "CZ")
	var before_halt: Dictionary = zero_stock.export_save_state()
	var halt_preview: Dictionary = zero_stock.preview_day("2025-01-02", {TARGET_REGION: "CZ"})
	var halt_order: Dictionary = halt_preview.get("state", {}).get("orders", [{}])[0]
	_check(halt_start.get("success", false) and halt_preview.get("success", false)
		and halt_order.get("status", "") == OperationalWarfare.STATUS_HALTED
		and halt_order.get("halt_reason", "") == "supply_exhausted"
		and int(halt_order.get("cost_incurred_pln", -1)) == 0
		and int(halt_order.get("attacker_losses_people", -1)) == 0
		and int(halt_order.get("defender_losses_people", -1)) == 0
		and int(halt_preview.state.available_personnel) == int(before_halt.available_personnel) + 20_000,
		"zero stock with halt_on_supply_exhaustion stops before fighting, losses, cost, and refunds once")


func _test_last_supply_day_completion_ordering() -> void:
	var stop_on_empty := {"max_losses_people": 20_000, "minimum_morale_bps": 0,
		"halt_on_supply_exhaustion": true}
	var exhausted_command := _command(1, stop_on_empty)
	var exhausted := _system(_configuration(9_000_000_000_000_000, 20_000, 5_000,
		20_000, 40_000, 1))
	var exhausted_quote: Dictionary = exhausted.quote_operation(exhausted_command, "CZ")
	var exhausted_start: Dictionary = exhausted.start_operation(exhausted_command,
		START_DATE, "CZ")
	var exhausted_preview: Dictionary = exhausted.preview_day("2025-01-02", {TARGET_REGION: "CZ"})
	var exhausted_order: Dictionary = exhausted_preview.get("state", {}).get("orders", [{}])[0]
	_check(exhausted_quote.get("available", false) and exhausted_start.get("success", false)
		and exhausted_preview.get("success", false)
		and exhausted_order.get("status", "") == OperationalWarfare.STATUS_HALTED
		and exhausted_order.get("halt_reason", "") == "supply_exhausted"
		and int(exhausted_order.get("progress_basis_points", 10_000)) < 10_000
		and int(exhausted_order.get("cost_incurred_pln", -1))
			== int(exhausted_quote.get("forecast_cost_pln", -2))
		and not exhausted_preview.get("control_updates", {}).has(TARGET_REGION),
		"supplies that run out before the objective halt the operation and match its one-day forecast")

	var exact_command := _command(20_000, stop_on_empty)
	var exact := _system(_configuration(9_000_000_000_000_000, 20_000, 5_000,
		20_000, 40_000, 20_000))
	var exact_quote: Dictionary = exact.quote_operation(exact_command, "CZ")
	var exact_start: Dictionary = exact.start_operation(exact_command, START_DATE, "CZ")
	_set_order_progress(exact, 10_000 - int(exact_quote.get("progress_per_day_bps", 0)))
	var exact_before: Dictionary = exact.export_save_state()
	var exact_preview: Dictionary = exact.preview_day("2025-01-02", {TARGET_REGION: "CZ"})
	var exact_order: Dictionary = exact_preview.get("state", {}).get("orders", [{}])[0]
	_check(exact_quote.get("available", false) and exact_start.get("success", false)
		and exact_preview.get("success", false)
		and exact_order.get("status", "") == OperationalWarfare.STATUS_COMPLETED
		and int(exact_order.get("progress_basis_points", 0)) == 10_000
		and int(exact_order.get("supply_person_days_remaining", -1)) == 0
		and exact_preview.get("control_updates", {}).get(TARGET_REGION, "") == "PL"
		and int(exact_order.get("forecast_cost_pln", -1))
			== int(exact_order.get("cost_incurred_pln", -2))
		and int(exact_preview.get("state", {}).get("available_supply_person_days", -1)) == 0,
		"spending the final person-days on exactly 100% completes and transfers regional control")
	if exact_preview.get("success", false):
		exact.apply_preview(exact_preview)
	var exact_committed := exact.export_save_state()
	if exact_preview.get("success", false):
		exact.apply_preview(exact_preview)
	_check(exact.export_save_state() == exact_committed
		and exact_committed != exact_before
		and exact_committed.orders[0].resources_returned,
		"the final-day victory preview commits its resource return only once")

	var leftover_command := _command(20_001, stop_on_empty)
	var leftover := _system(_configuration(9_000_000_000_000_000, 20_000, 5_000,
		20_000, 40_000, 20_001))
	var leftover_quote: Dictionary = leftover.quote_operation(leftover_command, "CZ")
	var leftover_start: Dictionary = leftover.start_operation(leftover_command, START_DATE, "CZ")
	_set_order_progress(leftover, 10_000 - int(leftover_quote.get("progress_per_day_bps", 0)))
	var leftover_preview: Dictionary = leftover.preview_day("2025-01-02", {TARGET_REGION: "CZ"})
	var leftover_order: Dictionary = leftover_preview.get("state", {}).get("orders", [{}])[0]
	_check(leftover_quote.get("available", false) and leftover_start.get("success", false)
		and leftover_preview.get("success", false)
		and leftover_order.get("status", "") == OperationalWarfare.STATUS_COMPLETED
		and leftover_order.get("supply_person_days_remaining", -1) == 0
		and leftover_preview.get("control_updates", {}).get(TARGET_REGION, "") == "PL"
		and leftover_preview.get("state", {}).get("available_supply_person_days", -1) == 1
		and int(leftover_order.get("forecast_cost_pln", -1))
			== int(leftover_order.get("cost_incurred_pln", -2)),
		"victory with one person-day left returns that remainder and agrees with the forecast")

	var config := _configuration(9_000_000_000_000_000, 20_000, 5_000,
		20_000, 40_000, 20_000)
	var engine := _engine(config)
	var engine_command := _command(20_000, stop_on_empty)
	var engine_system: OperationalWarfare = engine._operational_warfare_system
	var engine_quote: Dictionary = engine_system.quote_operation(engine_command, "CZ")
	var engine_start: Dictionary = engine.execute_command(engine_command)
	_set_order_progress(engine_system,
		10_000 - int(engine_quote.get("progress_per_day_bps", 0)))
	var victory_step: Dictionary = engine.step()
	var engine_orders: Array[Dictionary] = engine.get_operational_warfare_orders()
	var engine_control = engine.get_reader().get_region_state(TARGET_REGION).territorial_control
	var save_service := SaveService.new()
	var save_dir := "res://.godot/operational-warfare-last-supply-day-%d" % Time.get_ticks_usec()
	save_service.repository = SaveRepository.new(save_dir)
	var source_clock := SimulationClock.new()
	var source_clock_result: Error = source_clock.configure(engine)
	var compatibility := _save_compatibility(engine)
	var saved: Dictionary = save_service.save("slot_01", engine, source_clock,
		"Victory after last supply", compatibility) if source_clock_result == OK else {}
	var loaded_engine := _engine(config)
	var loaded_clock := SimulationClock.new()
	var loaded_clock_result: Error = loaded_clock.configure(loaded_engine)
	var restored: Dictionary = save_service.restore("slot_01", loaded_engine,
		loaded_clock, _save_compatibility(loaded_engine)) if loaded_clock_result == OK else {}
	var loaded_control = loaded_engine.get_reader().get_region_state(TARGET_REGION).territorial_control
	var loaded_orders: Array[Dictionary] = loaded_engine.get_operational_warfare_orders()
	_check(engine_start.get("success", false) and engine_quote.get("available", false)
		and victory_step.get("success", false) and engine_orders.size() == 1
		and engine_orders[0].get("status", "") == OperationalWarfare.STATUS_COMPLETED
		and engine_control.controller_country_id == "PL"
		and saved.get("success", false) and restored.get("success", false)
		and loaded_orders.size() == 1
		and loaded_orders[0].get("status", "") == OperationalWarfare.STATUS_COMPLETED
		and loaded_control.controller_country_id == "PL"
		and int(loaded_engine.export_save_state().operational_warfare_state
			.get("available_supply_person_days", -1)) == 0,
		"SaveGameService save and restore preserve a last-day victory and its control transfer")


func _set_order_progress(system: OperationalWarfare, progress_basis_points: int) -> void:
	var state: Dictionary = system.export_save_state()
	if state.get("orders", []).is_empty():
		return
	state.orders[0].progress_basis_points = clampi(progress_basis_points, 0, 10_000)
	system.apply_preview({"success": true, "state": state})


func _test_cost_approval_and_stop_conditions() -> void:
	var quote_system := _system(_configuration())
	var quote: Dictionary = quote_system.quote_operation(_command(), "CZ")
	_check(quote.available and quote.forecast_cost_pln > 0,
		"operation quotes report a deterministic cost forecast before acceptance")
	var exact_limit := _system(_configuration(int(quote.forecast_cost_pln)))
	var exact_start: Dictionary = exact_limit.start_operation(_command(), START_DATE, "CZ")
	_check(exact_start.success and exact_start.order.status == OperationalWarfare.STATUS_ACTIVE
		and exact_start.order.government_cost_limit_pln == exact_start.order.forecast_cost_pln,
		"a forecast exactly equal to the government limit is permitted")
	var over_limit := _system(_configuration(int(quote.forecast_cost_pln) - 1))
	var pending: Dictionary = over_limit.start_operation(_command(), START_DATE, "CZ")
	_check(pending.success and pending.order.status == OperationalWarfare.STATUS_AWAITING_GOVERNMENT
		and pending.order.halt_reason == "forecast_exceeds_government_limit",
		"a forecast above the government limit suspends the order for a decision")
	var approved: Dictionary = over_limit.approve_cost_overrun(pending.order.operation_id,
		int(pending.order.forecast_cost_pln), START_DATE)
	_check(approved.success and approved.order.status == OperationalWarfare.STATUS_ACTIVE,
		"an explicit government decision authorizes an over-limit forecast")
	var stop_system := _system(_configuration())
	var stop_conditions := {"max_losses_people": 1, "minimum_morale_bps": 0,
		"halt_on_supply_exhaustion": false}
	var started: Dictionary = stop_system.start_operation(_command(100_000, stop_conditions), START_DATE, "CZ")
	var halted_preview: Dictionary = _apply_day(stop_system, 1)
	var halted: Dictionary = stop_system.get_orders()[0]
	_check(started.success and halted_preview.success and halted.status == OperationalWarfare.STATUS_HALTED
		and halted.halt_reason == "maximum_losses_reached",
		"the operation halts at its chosen aggregate loss condition with an explicit reason")


func _test_operational_and_political_success_are_separate() -> void:
	var system := _system(_configuration(9_000_000_000_000_000, 20_000, 5_000, 1_000,
		100_000, 5_000_000))
	var started: Dictionary = system.start_operation(_command(5_000_000), START_DATE, "CZ")
	var controller := "CZ"
	for day in range(1, 150):
		var preview: Dictionary = _apply_day(system, day, controller)
		if not preview.success:
			break
		if preview.control_updates.has(TARGET_REGION):
			controller = str(preview.control_updates[TARGET_REGION])
			break
	var order: Dictionary = system.get_orders()[0] if not system.get_orders().is_empty() else {}
	_check(started.success and controller == "PL" and order.get("objective_complete", false)
		and order.get("status", "") == OperationalWarfare.STATUS_COMPLETED
		and order.get("political_status", "") == OperationalWarfare.POLITICAL_UNRESOLVED,
		"recovering territorial control completes the operation but leaves political success unresolved")
	var ceasefire: Dictionary = system.sign_ceasefire(str(order.get("operation_id", "")),
		"2025-06-01", {TARGET_REGION: "PL"})
	_check(ceasefire.success and ceasefire.political_success
		and ceasefire.order.political_status == OperationalWarfare.POLITICAL_SUCCESS,
		"political success is recorded only after a ceasefire follows the operational objective")


func _test_cost_overrun_rejection_returns_reservations_once() -> void:
	var system := _system(_configuration(1))
	var start: Dictionary = system.start_operation(_command(), START_DATE, "CZ")
	var pending_order: Dictionary = start.get("order", {})
	var before_rejection: Dictionary = system.export_save_state()
	var rejection: Dictionary = system.reject_cost_overrun(
		str(pending_order.get("operation_id", "")), START_DATE)
	var after_rejection: Dictionary = system.export_save_state()
	_check(start.success and pending_order.get("status") == OperationalWarfare.STATUS_AWAITING_GOVERNMENT
	and rejection.get("success", false)
		and after_rejection.orders[0].status == OperationalWarfare.STATUS_HALTED
		and after_rejection.orders[0].halt_reason == "government_rejected_cost_forecast"
		and after_rejection.orders[0].resources_returned
		and after_rejection.available_personnel == int(before_rejection.available_personnel) + 20_000
		and after_rejection.available_supply_person_days
			== int(before_rejection.available_supply_person_days) + 1_000_000,
		"rejecting the forecast ends the pending order and returns its reserved personnel and supplies")
	var repeated: Dictionary = system.reject_cost_overrun(
		str(pending_order.get("operation_id", "")), START_DATE)
	_check(not repeated.get("success", false)
		and system.export_save_state() == after_rejection,
		"a repeated rejection cannot refund the same order twice")


func _test_preview_is_atomic_and_refunds_once() -> void:
	var system := _system(_configuration(9_000_000_000_000_000))
	var started: Dictionary = system.start_operation(_command(), START_DATE, "CZ")
	var before_preview: Dictionary = system.export_save_state()
	var preview: Dictionary = system.preview_day("2025-01-02", {TARGET_REGION: "PL"})
	_check(started.success and preview.success and preview.changed
		and system.export_save_state() == before_preview
		and preview.state.orders[0].status == OperationalWarfare.STATUS_COMPLETED
		and preview.state.available_personnel == int(before_preview.available_personnel) + 20_000
		and preview.state.available_supply_person_days
			== int(before_preview.available_supply_person_days) + 1_000_000,
		"previewing a player-controlled target computes completion and refunds only in next_state")
	system.apply_preview(preview)
	var committed: Dictionary = system.export_save_state()
	system.apply_preview(preview)
	_check(system.export_save_state() == committed
		and int(committed.available_personnel) == 40_000
		and int(committed.available_supply_person_days) == 1_000_000,
		"applying the same completion preview repeatedly commits one resource return")


func _test_conflict_ceasefire_lifecycle() -> void:
	var peaceful := _system({})
	var peaceful_before := peaceful.export_save_state()
	var invalid_peaceful_truce := peaceful.sign_ceasefire("", START_DATE)
	_check(not invalid_peaceful_truce.success
		and invalid_peaceful_truce.reason == "conflict_not_configured"
		and peaceful.export_save_state() == peaceful_before,
		"an unconfigured peaceful campaign cannot acquire conflict-level ceasefire state")

	var system := _system(_configuration(9_000_000_000_000_000, 20_000, 5_000,
		1_000, 100_000, 5_000_000))
	var start: Dictionary = system.start_operation(_command(5_000_000), START_DATE, "CZ")
	var order_id := str(start.get("order", {}).get("operation_id", ""))
	var completed := system.preview_day("2025-01-02", {TARGET_REGION: "PL"})
	system.apply_preview(completed)
	var signed: Dictionary = system.sign_ceasefire("", "2025-01-03", {TARGET_REGION: "PL"})
	var after_sign: Dictionary = system.get_state()
	var repeated: Dictionary = system.sign_ceasefire(order_id, "2025-01-04", {TARGET_REGION: "CZ"})
	var blocked: Dictionary = system.start_operation(_command(), "2025-01-04", "CZ")
	_check(start.success and completed.success and signed.success
		and after_sign.ceasefire_signed and after_sign.ceasefire_date == "2025-01-03"
		and after_sign.political_status == OperationalWarfare.POLITICAL_SUCCESS
		and after_sign.orders.size() == 1 and after_sign.front_orders.is_empty()
		and repeated.success and repeated.already_signed
		and system.get_state().ceasefire_date == "2025-01-03"
		and system.get_state().political_status == OperationalWarfare.POLITICAL_SUCCESS
		and not blocked.success and blocked.reason == "conflict_ceasefire_signed",
		"a conflict-level ceasefire is idempotent, preserves order history and outcome, clears fronts, and blocks new orders")
	var saved := system.export_save_state()
	var restored := _system(_configuration(9_000_000_000_000_000, 20_000, 5_000,
		1_000, 100_000, 5_000_000))
	var capture_history: Array[Dictionary] = [_control_event(TARGET_REGION,
		"2025-01-02", "CZ", "PL")]
	var restore_result := restored.prepare_restore(saved, "2025-01-04",
		{TARGET_REGION: "PL"}, capture_history)
	if restore_result.get("success", false):
		restored.apply_preview({"success": true, "state": restore_result.state})
	_check(restore_result.get("success", false) and restored.get_state().ceasefire_signed
		and restored.get_state().political_status == OperationalWarfare.POLITICAL_SUCCESS
		and restored.get_state().orders.size() == 1 and restored.get_front_orders().is_empty(),
		"saving and restoring a signed conflict preserves the truce, political result, and empty front")

	var early := _system(_configuration(9_000_000_000_000_000))
	var early_start: Dictionary = early.start_operation(_command(), START_DATE, "CZ")
	var early_id := str(early_start.get("order", {}).get("operation_id", ""))
	var early_sign := early.sign_ceasefire(early_id, "2025-01-02")
	var early_state: Dictionary = early.export_save_state()
	var personnel_after := int(early_state.available_personnel)
	var early_repeat := early.sign_ceasefire(early_id, "2025-01-03")
	_check(early_sign.success and early_state.ceasefire_signed
		and early_state.political_status == OperationalWarfare.POLITICAL_CEASEFIRE_WITHOUT_OBJECTIVE
		and early_state.orders[0].status == OperationalWarfare.STATUS_HALTED
		and early_state.orders[0].resources_returned and early_repeat.success
		and early_repeat.already_signed and int(early.export_save_state().available_personnel) == personnel_after,
		"a truce before the objective halts the operation, records the unresolved political result, and refunds once")


func _test_stopped_state_round_trip_and_rejection() -> void:
	var system := _system(_configuration())
	var started: Dictionary = system.start_operation(_command(100_000,
		{"max_losses_people": 1, "minimum_morale_bps": 0,
		"halt_on_supply_exhaustion": false}), START_DATE, "CZ")
	_apply_day(system, 1)
	var saved := system.export_save_state()
	var restored := _system(_configuration())
	var prepared: Dictionary = restored.prepare_restore(saved, "2025-01-02", {TARGET_REGION: "CZ"})
	_check(started.success and prepared.success and prepared.state.orders[0].status == OperationalWarfare.STATUS_HALTED,
		"a save made while an operation is stopped restores its hold reason and aggregate reports")
	var legacy_state: Dictionary = saved.duplicate(true)
	legacy_state.schema_version = 1
	legacy_state.erase("ceasefire_signed")
	legacy_state.erase("ceasefire_date")
	legacy_state.erase("political_status")
	var legacy_restore := restored.prepare_restore(legacy_state, "2025-01-02", {TARGET_REGION: "CZ"})
	_check(legacy_restore.success and legacy_restore.state.schema_version == 2
		and not legacy_restore.state.ceasefire_signed
		and legacy_restore.state.orders[0].status == OperationalWarfare.STATUS_HALTED,
		"legacy operational state without conflict-level truce fields migrates without losing order history")
	var invalid: Dictionary = saved.duplicate(true)
	invalid.orders[0].political_status = OperationalWarfare.POLITICAL_SUCCESS
	var rejected := restored.prepare_restore(invalid, "2025-01-02", {TARGET_REGION: "CZ"})
	_check(not rejected.success,
		"save validation rejects political success without both control restoration and ceasefire")


func _test_front_history_and_reissue_round_trip() -> void:
	var config := _configuration(5_000_000, 20_000, 5_000, 0, 100_000, 1_000_000)
	var engine := _engine(config)
	var rejected_command := _command(1_000_000, {"max_losses_people": 40_000,
		"minimum_morale_bps": 0, "halt_on_supply_exhaustion": false})
	rejected_command.force_people = 40_000
	var pending: Dictionary = engine.execute_command(rejected_command)
	var rejected: Dictionary = engine.execute_command({"type": "reject_operational_cost_overrun",
		"operation_id": str(pending.get("operation", {}).get("operation_id", ""))})
	var after_rejection: Array[Dictionary] = engine.get_operational_warfare_orders()
	var fronts_after_rejection: Array[Dictionary] = engine.get_operational_front_orders()
	var first_reissue := _command(0, {"max_losses_people": 1_000,
		"minimum_morale_bps": 0, "halt_on_supply_exhaustion": false})
	first_reissue.force_people = 1_000
	var started_again: Dictionary = engine.execute_command(first_reissue)
	var first_reissue_id := str(started_again.get("operation", {}).get("operation_id", ""))
	var stopped_again: Dictionary = engine.execute_command({"type": "stop_operational_order",
		"operation_id": first_reissue_id})
	var halted_fronts: Array[Dictionary] = engine.get_operational_front_orders()
	var started_latest: Dictionary = engine.execute_command(first_reissue)
	var latest_id := str(started_latest.get("operation", {}).get("operation_id", ""))
	var latest_fronts: Array[Dictionary] = engine.get_operational_front_orders()
	var victory_step: Dictionary = {}
	for _day in 150:
		victory_step = engine.step()
		if not engine.get_operational_warfare_orders().is_empty() \
				and bool(engine.get_operational_warfare_orders().back().get("objective_complete", false)):
			break
	var historical_orders: Array[Dictionary] = engine.get_operational_warfare_orders()
	var victory_fronts: Array[Dictionary] = engine.get_operational_front_orders()
	_check(pending.get("success", false) and rejected.get("success", false)
		and after_rejection.size() == 1
		and after_rejection[0].halt_reason == "government_rejected_cost_forecast"
		and fronts_after_rejection.is_empty(),
		"a government rejection preserves order history without creating a front")
	_check(started_again.get("success", false) and stopped_again.get("success", false)
		and halted_fronts.size() == 1 and halted_fronts[0].operation_id == first_reissue_id
		and started_latest.get("success", false) and latest_fronts.size() == 1
		and latest_fronts[0].operation_id == latest_id,
		"a new order replaces the previous halted front for the same region")
	_check(victory_step.get("success", false) and historical_orders.size() == 3
		and historical_orders.back().objective_complete and victory_fronts.is_empty(),
		"victory removes prior region contours while preserving every order in history")
	var service := SaveService.new()
	service.repository = SaveRepository.new("res://.godot/operational-front-history-%d" % Time.get_ticks_usec())
	var clock := SimulationClock.new()
	var restore_engine := _engine(config)
	var restore_clock := SimulationClock.new()
	var saved: Dictionary = {}
	var loaded: Dictionary = {}
	if clock.configure(engine) == OK and restore_clock.configure(restore_engine) == OK:
		saved = service.save("slot_01", engine, clock, "Operational front history",
			_save_compatibility(engine))
		if saved.get("success", false):
			loaded = service.restore("slot_01", restore_engine, restore_clock,
				_save_compatibility(restore_engine))
	var restored_orders: Array[Dictionary] = restore_engine.get_operational_warfare_orders()
	_check(saved.get("success", false) and loaded.get("success", false)
		and restored_orders.size() == 3 and restored_orders.back().objective_complete
		and restore_engine.get_operational_front_orders().is_empty(),
		"SaveGameService preserves full front history and the cleared post-victory contour")


func _engine(config: Dictionary) -> SimulationEngine:
	var engine := SimulationEngine.new()
	var engine_config := {"scenario_id": "test-operational-warfare", "country_id": "PL",
		"start_date": START_DATE, "admin_level": 1, "infrastructure_index": 25,
		"expected_region_count": 2, "active_region_ids": [PLAYER_REGION, TARGET_REGION],
		"operational_warfare": config}
	_check(engine.initialize(_catalog(), engine_config) == OK,
		"the engine initializes a two-country conflict without creating individual soldier objects")
	return engine


func _test_engine_step_control_transfer_and_save_load() -> void:
	var engine := _engine(_configuration(9_000_000_000_000_000, 20_000, 5_000,
		1_000, 100_000, 5_000_000))
	var start := engine.execute_command(_command(5_000_000))
	var controller_before = engine.get_reader().get_region_state(TARGET_REGION).territorial_control
	var completed: Dictionary = {}
	for _day in 150:
		var result: Dictionary = engine.step()
		if not result.success:
			break
		var control = engine.get_reader().get_region_state(TARGET_REGION).territorial_control
		if control.controller_country_id == "PL":
			completed = result
			break
	var controller_after = engine.get_reader().get_region_state(TARGET_REGION).territorial_control
	var orders: Array[Dictionary] = engine.get_operational_warfare_orders()
	_check(start.success and controller_before.owner_country_id == "CZ"
		and controller_before.controller_country_id == "CZ"
		and controller_after.owner_country_id == "CZ"
		and controller_after.controller_country_id == "PL"
		and not orders.is_empty() and orders[0].objective_complete
		and orders[0].political_status == OperationalWarfare.POLITICAL_UNRESOLVED,
		"SimulationEngine applies the operation atomically as control, not ownership, and leaves peace unresolved")
	var ceasefire := engine.execute_command({"type": "sign_operational_ceasefire",
		"operation_id": str(orders[0].operation_id)})
	_check(ceasefire.success and ceasefire.political_success,
		"the engine records political success only after the explicit ceasefire command")

	var stopped_engine := _engine(_configuration())
	var stopped_start := stopped_engine.execute_command(_command(100_000,
		{"max_losses_people": 1, "minimum_morale_bps": 0,
		"halt_on_supply_exhaustion": false}))
	var stopped_step := stopped_engine.step()
	var stopped_save := stopped_engine.export_save_state()
	var loaded_engine := _engine(_configuration())
	var restore_result := loaded_engine.restore_save_state(stopped_save)
	_check(stopped_start.success and stopped_step.success and restore_result == OK
		and loaded_engine.get_operational_warfare_orders()[0].status == OperationalWarfare.STATUS_HALTED
		and loaded_engine.export_save_state().operational_warfare_state
		== stopped_engine.export_save_state().operational_warfare_state,
		"engine save/load preserves a stopped order, logistics, losses, and its reason exactly")


func _test_owned_region_recovery() -> void:
	var config := _configuration(9_000_000_000_000_000, 20_000, 5_000,
		1_000, 100_000, 5_000_000)
	config.theater_region_ids = [OWN_TARGET_REGION]
	config.regions = {OWN_TARGET_REGION: config.regions[TARGET_REGION].duplicate(true)}
	var engine := SimulationEngine.new()
	var engine_config := {"scenario_id": "test-own-region-recovery", "country_id": "PL",
		"start_date": START_DATE, "admin_level": 1, "infrastructure_index": 25,
		"expected_region_count": 3,
		"active_region_ids": [PLAYER_REGION, OWN_TARGET_REGION, TARGET_REGION],
		"initial_controller_by_region": {OWN_TARGET_REGION: "CZ"},
		"operational_warfare": config}
	var initialized: Error = engine.initialize(_catalog(), engine_config)
	var emitted_control_changes: Array[Dictionary] = []
	if initialized == OK:
		engine.territorial_control_changed.connect(func(change: Dictionary) -> void:
			emitted_control_changes.append(change))
	var own_target_state = engine.get_reader().get_region_state(OWN_TARGET_REGION) if initialized == OK else null
	var command := _command(5_000_000)
	command.target_region_id = OWN_TARGET_REGION
	var start: Dictionary = engine.execute_command(command) if initialized == OK else {}
	for _day in 150:
		var current_region_state = engine.get_reader().get_region_state(OWN_TARGET_REGION) if initialized == OK else null
		if not start.get("success", false) or current_region_state == null \
				or current_region_state.territorial_control.controller_country_id == "PL":
			break
		engine.step()
	var after_state = engine.get_reader().get_region_state(OWN_TARGET_REGION) if initialized == OK else null
	var save_state: Dictionary = engine.export_save_state() if initialized == OK else {}
	var recovery_events: Array[Dictionary] = []
	for event: Dictionary in save_state.get("territorial_control_history", []):
		if event.get("region_id", "") == OWN_TARGET_REGION:
			recovery_events.append(event)
	_check(initialized == OK and own_target_state.territorial_control.owner_country_id == "PL"
		and own_target_state.territorial_control.controller_country_id == "CZ" and start.success
		and after_state.territorial_control.owner_country_id == "PL"
		and after_state.territorial_control.controller_country_id == "PL"
		and recovery_events.size() == 1 and recovery_events[0].reason_id == "operational_warfare"
		and recovery_events[0].previous_control.owner_country_id == "PL"
		and recovery_events[0].previous_control.controller_country_id == "CZ"
		and recovery_events[0].new_control.owner_country_id == "PL"
		and recovery_events[0].new_control.controller_country_id == "PL"
		and emitted_control_changes.size() == 1 and emitted_control_changes[0] == recovery_events[0],
		"an operation restores enemy-controlled player-owned territory through the #23 control history and signal while preserving ownership")


func _test_recovery_then_loss_before_ceasefire_round_trip() -> void:
	var config := _configuration(9_000_000_000_000_000, 20_000, 5_000,
		1_000, 100_000, 5_000_000)
	config.theater_region_ids = [OWN_TARGET_REGION]
	config.regions = {OWN_TARGET_REGION: config.regions[TARGET_REGION].duplicate(true)}
	var engine := _owned_target_engine(config, "test-recovery-loss-before-truce")
	var command := _command(5_000_000)
	command.target_region_id = OWN_TARGET_REGION
	var start: Dictionary = engine.execute_command(command)
	for _day in 150:
		var target_state = engine.get_reader().get_region_state(OWN_TARGET_REGION)
		if not start.get("success", false) or target_state.territorial_control.controller_country_id == "PL":
			break
		engine.step()
	var recovered = engine.get_reader().get_region_state(OWN_TARGET_REGION)
	var loss_error: Error = engine.apply_territorial_control_change({
		"region_id": OWN_TARGET_REGION, "owner_country_id": "PL",
		"controller_country_id": "CZ", "is_disputed": false,
		"reason_id": "test_second_loss"})
	var service := SaveService.new()
	service.repository = SaveRepository.new("res://.godot/operational-loss-before-truce-%d" % Time.get_ticks_usec())
	var source_clock := SimulationClock.new()
	var restored := _owned_target_engine(config, "test-recovery-loss-before-truce")
	var restored_clock := SimulationClock.new()
	var saved: Dictionary = {}
	var loaded: Dictionary = {}
	if source_clock.configure(engine) == OK and restored_clock.configure(restored) == OK:
		saved = service.save("slot_01", engine, source_clock,
			"Recovered region lost before ceasefire", _save_compatibility(engine))
		if saved.get("success", false):
			loaded = service.restore("slot_01", restored, restored_clock,
				_save_compatibility(restored))
	var before_truce_orders: Array[Dictionary] = restored.get_operational_warfare_orders()
	var truce: Dictionary = restored.execute_command({"type": "sign_operational_ceasefire"})
	var after_truce: Dictionary = restored.get_operational_warfare_state()
	var control_history: Array[Dictionary] = restored.export_save_state().get(
		"territorial_control_history", [])
	_check(start.get("success", false) and recovered != null
		and recovered.territorial_control.controller_country_id == "PL" and loss_error == OK
		and saved.get("success", false) and loaded.get("success", false)
		and before_truce_orders.size() == 1 and before_truce_orders[0].objective_complete
		and before_truce_orders[0].status == OperationalWarfare.STATUS_COMPLETED
		and restored.get_reader().get_region_state(OWN_TARGET_REGION) \
			.territorial_control.controller_country_id == "CZ"
		and control_history.size() == 2,
		"SaveGameService restores historical success after #23 records a second loss of the target")
	_check(truce.get("success", false) and not truce.get("political_success", true)
		and after_truce.get("political_status", "") \
			== OperationalWarfare.POLITICAL_CEASEFIRE_WITHOUT_OBJECTIVE
		and not after_truce.get("orders", []).is_empty()
		and after_truce.orders[0].objective_complete
		and after_truce.orders[0].political_status == OperationalWarfare.POLITICAL_CEASEFIRE_WITHOUT_OBJECTIVE,
		"a ceasefire after target loss preserves operation success but records no political success")


func _test_disputed_region_recovery_round_trip() -> void:
	var config := _configuration(9_000_000_000_000_000, 20_000, 5_000,
		1_000, 100_000, 5_000_000)
	config.theater_region_ids = [OWN_TARGET_REGION]
	config.regions = {OWN_TARGET_REGION: config.regions[TARGET_REGION].duplicate(true)}
	var engine := _owned_target_engine(config, "test-disputed-region-recovery")
	var dispute_error: Error = engine.apply_territorial_control_change({
		"region_id": OWN_TARGET_REGION, "owner_country_id": "PL",
		"controller_country_id": "CZ", "is_disputed": true,
		"reason_id": "test_dispute_opened"})
	var command := _command(5_000_000)
	command.target_region_id = OWN_TARGET_REGION
	var start: Dictionary = engine.execute_command(command)
	for _day in 150:
		var target_state = engine.get_reader().get_region_state(OWN_TARGET_REGION)
		if not start.get("success", false) or target_state.territorial_control.controller_country_id == "PL":
			break
		engine.step()
	var recovered = engine.get_reader().get_region_state(OWN_TARGET_REGION)
	var config_copy: Dictionary = config.duplicate(true)
	var service := SaveService.new()
	service.repository = SaveRepository.new("res://.godot/disputed-region-recovery-%d" % Time.get_ticks_usec())
	var source_clock := SimulationClock.new()
	var restored := _owned_target_engine(config_copy, "test-disputed-region-recovery")
	var restored_clock := SimulationClock.new()
	var saved: Dictionary = {}
	var loaded: Dictionary = {}
	if source_clock.configure(engine) == OK and restored_clock.configure(restored) == OK:
		saved = service.save("slot_01", engine, source_clock,
			"Disputed region recovery", _save_compatibility(engine))
		if saved.get("success", false):
			loaded = service.restore("slot_01", restored, restored_clock,
				_save_compatibility(restored))
	var restored_control = restored.get_reader().get_region_state(OWN_TARGET_REGION).territorial_control
	_check(dispute_error == OK and start.get("success", false) and recovered != null
		and recovered.territorial_control.owner_country_id == "PL"
		and recovered.territorial_control.controller_country_id == "PL"
		and recovered.territorial_control.is_disputed
		and saved.get("success", false) and loaded.get("success", false)
		and restored_control.owner_country_id == "PL"
		and restored_control.controller_country_id == "PL" and restored_control.is_disputed,
		"operational recovery changes only control and save/load preserves disputed status")


func _owned_target_engine(config: Dictionary, scenario_id: String) -> SimulationEngine:
	var engine := SimulationEngine.new()
	var engine_config := {"scenario_id": scenario_id, "country_id": "PL",
		"start_date": START_DATE, "admin_level": 1, "infrastructure_index": 25,
		"expected_region_count": 3,
		"active_region_ids": [PLAYER_REGION, OWN_TARGET_REGION, TARGET_REGION],
		"initial_controller_by_region": {OWN_TARGET_REGION: "CZ"},
		"operational_warfare": config}
	_check(engine.initialize(_catalog(), engine_config) == OK,
		"the owned target conflict fixture initializes with a player-owned enemy-controlled region")
	return engine


func _control_event(region_id: String, date: String, previous_controller: String,
		new_controller: String) -> Dictionary:
	return {"region_id": region_id, "date": date, "reason_id": "test_capture",
		"previous_control": {"owner_country_id": "CZ",
			"controller_country_id": previous_controller, "is_disputed": false},
		"new_control": {"owner_country_id": "CZ",
			"controller_country_id": new_controller, "is_disputed": false}}


func _test_save_service_multistate_round_trips() -> void:
	var test_dir := "res://.godot/operational-warfare-save-%d" % Time.get_ticks_usec()
	var service := SaveService.new()
	service.repository = SaveRepository.new(test_dir)
	var active_config := _configuration()
	var active_engine := _engine(active_config)
	active_engine.execute_command(_command())
	_check(_save_restore_case(service, active_engine, active_config, "slot_01",
		OperationalWarfare.STATUS_ACTIVE, "active multi-country order"),
		"SaveGameService.save and restore persist an active multi-country operation")

	var stopped_config := _configuration()
	var stopped_engine := _engine(stopped_config)
	var stopped_start: Dictionary = stopped_engine.execute_command(_command())
	stopped_engine.execute_command({"type": "stop_operational_order",
		"operation_id": str(stopped_start.get("operation", {}).get("operation_id", ""))})
	_check(_save_restore_case(service, stopped_engine, stopped_config, "slot_02",
		OperationalWarfare.STATUS_HALTED, "stopped multi-country order"),
		"SaveGameService.save and restore preserve a stopped operation and its reservations")

	var pending_config := _configuration(1)
	var pending_engine := _engine(pending_config)
	pending_engine.execute_command(_command())
	_check(_save_restore_case(service, pending_engine, pending_config, "slot_03",
		OperationalWarfare.STATUS_AWAITING_GOVERNMENT, "pending multi-country order"),
		"SaveGameService.save and restore preserve an operation awaiting government approval")

	var completed_config := _configuration(9_000_000_000_000_000, 20_000, 5_000,
		1_000, 100_000, 5_000_000)
	var completed_engine := _engine(completed_config)
	completed_engine.execute_command(_command(5_000_000))
	for _day in 150:
		if completed_engine.get_operational_warfare_orders()[0].objective_complete:
			break
		completed_engine.step()
	completed_engine.execute_command({"type": "sign_operational_ceasefire"})
	_check(_save_restore_case(service, completed_engine, completed_config, "quicksave",
		OperationalWarfare.STATUS_COMPLETED, "completed multi-country order"),
		"SaveGameService.save and restore preserve completed operations and the conflict political result")

	var peaceful_engine := _peaceful_engine()
	_check(_save_restore_peaceful_case(service, peaceful_engine, "named:peaceful-no-conflict"),
		"SaveGameService keeps campaigns without a configured conflict compatible")


func _save_compatibility(engine: SimulationEngine) -> Dictionary:
	return SaveService.build_compatibility(engine, engine._catalog,
		{"dataset_id": "operational-warfare-fixture", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "operational-warfare-pop-v1")


func _save_restore_case(service: SaveService, source: SimulationEngine,
		config: Dictionary, slot: String, expected_status: String, case_name: String) -> bool:
	var compatibility := _save_compatibility(source)
	if compatibility.get("country_id", "") != source.get_country_id():
		printerr("Save compatibility country mismatch: ", compatibility.get("country_id", ""),
			" != ", source.get_country_id())
		return false
	var source_clock := SimulationClock.new()
	if source_clock.configure(source) != OK:
		return false
	var save_id := slot.trim_prefix("named:") if slot.begins_with("named:") else ""
	var saved: Dictionary = service.save_named(save_id, source, source_clock, case_name, compatibility) \
		if not save_id.is_empty() else service.save(slot, source, source_clock, case_name, compatibility)
	if not saved.get("success", false):
		printerr("Operational save failed for ", case_name, ": ", saved)
		return false
	var restored := _engine(config)
	var restored_clock := SimulationClock.new()
	if restored_clock.configure(restored) != OK:
		return false
	var restored_result: Dictionary = service.restore_save(save_id, restored, restored_clock,
		_save_compatibility(restored)) if not save_id.is_empty() else service.restore(
			slot, restored, restored_clock, _save_compatibility(restored))
	if not restored_result.get("success", false):
		printerr("Operational restore failed for ", case_name, ": ", restored_result)
	var orders: Array[Dictionary] = restored.get_operational_warfare_orders()
	var source_state: Dictionary = source.export_save_state()
	var restored_state: Dictionary = restored.export_save_state()
	return restored_result.get("success", false) and orders.size() == 1 \
		and orders[0].status == expected_status \
		and restored_state.operational_warfare_state == source_state.operational_warfare_state \
		and restored_state.get("territorial_control_history", []) \
			== source_state.get("territorial_control_history", [])


func _peaceful_engine() -> SimulationEngine:
	var engine := SimulationEngine.new()
	engine.initialize(_catalog(), {"scenario_id": "peaceful-multistate-fixture",
		"country_id": "PL", "start_date": START_DATE, "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": 2,
		"active_region_ids": [PLAYER_REGION, TARGET_REGION]})
	return engine


func _save_restore_peaceful_case(service: SaveService, source: SimulationEngine,
		slot: String) -> bool:
	var source_clock := SimulationClock.new()
	if source_clock.configure(source) != OK:
		return false
	var save_id := slot.trim_prefix("named:") if slot.begins_with("named:") else ""
	var saved: Dictionary = service.save_named(save_id, source, source_clock, "Peaceful campaign",
		_save_compatibility(source)) if not save_id.is_empty() else service.save(
			slot, source, source_clock, "Peaceful campaign", _save_compatibility(source))
	if not saved.get("success", false):
		printerr("Peaceful save failed: ", saved)
		return false
	var record: Dictionary = service.repository.find_save(save_id)
	if record.is_empty() or not FileAccess.file_exists(str(record.get("path", ""))):
		return false
	var decoded: Dictionary = SaveCodec.decode(FileAccess.get_file_as_string(str(record.path)))
	if not decoded.get("success", false):
		return false
	var legacy_document: Dictionary = decoded.document
	legacy_document.payload.simulation.erase("operational_warfare_state")
	var encoded: Dictionary = SaveCodec.encode(legacy_document)
	if not encoded.get("success", false):
		return false
	var legacy_file := FileAccess.open(str(record.path), FileAccess.WRITE)
	if legacy_file == null:
		return false
	legacy_file.store_string(str(encoded.text))
	legacy_file.close()
	var restored := _peaceful_engine()
	var restored_clock := SimulationClock.new()
	if restored_clock.configure(restored) != OK:
		return false
	var loaded: Dictionary = service.restore_save(save_id, restored, restored_clock,
		_save_compatibility(restored)) if not save_id.is_empty() else service.restore(
			slot, restored, restored_clock, _save_compatibility(restored))
	if not loaded.get("success", false):
		printerr("Peaceful restore failed: ", loaded)
	return loaded.get("success", false) and restored.get_operational_warfare_orders().is_empty() \
		and not restored.get_operational_warfare_configuration().get("configured", false)


func _test_manual_demo_scenario() -> void:
	var requested := OperationalWarfareDemo.requested_scenario_id(
		PackedStringArray(["--scenario=operational-warfare-demo"]))
	var environment_requested := OperationalWarfareDemo.requested_scenario_id(
		PackedStringArray(), OperationalWarfareDemo.SCENARIO_ID)
	var base_config := {"scenario_id": "poland-2025", "country_id": "PL",
		"start_date": START_DATE, "admin_level": 1, "infrastructure_index": 25,
		"expected_region_count": 2}
	var demo: Dictionary = OperationalWarfareDemo.build(_catalog(), base_config)
	var config: Dictionary = demo.get("configuration", {})
	var engine := SimulationEngine.new()
	var initialized: Error = engine.initialize(_catalog(), config) if demo.get("success", false) else ERR_UNCONFIGURED
	var default_engine := _peaceful_engine()
	var target_id := str(demo.get("target_region_id", ""))
	var target_state = engine.get_reader().get_region_state(target_id) if initialized == OK else null
	_check(requested == OperationalWarfareDemo.SCENARIO_ID
		and environment_requested == OperationalWarfareDemo.SCENARIO_ID and initialized == OK
		and engine.get_scenario_id() == OperationalWarfareDemo.SCENARIO_ID
		and engine.get_active_region_ids().has(TARGET_REGION)
		and target_state.territorial_control.owner_country_id == "PL"
		and target_state.territorial_control.controller_country_id == "CZ"
		and engine.get_operational_warfare_configuration().get("configured", false)
		and not default_engine.get_operational_warfare_configuration().get("configured", false),
		"the opt-in operational warfare demo starts in game with an enemy-controlled player-owned region; default setup remains peaceful")
