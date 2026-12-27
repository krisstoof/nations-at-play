extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Economy = preload("res://scripts/simulation/regional_economy_calculator.gd")
const EconomyConfig = preload("res://scripts/simulation/economy_config.gd")
const MaintenanceConfig = preload("res://scripts/simulation/infrastructure_maintenance_config.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const DevelopmentProgram = preload("res://scripts/domain/world/development_program.gd")
const Calendar = preload("res://scripts/simulation/simulation_calendar.gd")

const REGISTRY_PATH := "res://docs/data/PL_ADM1_REGISTRY.csv"
const POPULATION_PATH := "res://docs/data/PL_ADM1_POPULATION_2024.csv"
const BASELINE_PATH := "res://artifacts/pr-112-playability/baseline.json"
const OUTPUT_PATH := "res://artifacts/pr-174-investment-balance/experiment.json"
const COUNTRY_ID := "PL"
const START_DATE := "2025-01-01"
const INITIAL_BUDGET_PLN := 5_000_000_000
const INITIAL_INFRASTRUCTURE := 25
const TARGET_GAIN := 10
const TARGET_INFRASTRUCTURE := INITIAL_INFRASTRUCTURE + TARGET_GAIN
const MILESTONES := [150, 180, 210]
const SCALE_IDS := ["SMALL", "MEDIUM", "LARGE"]
const EXPERIMENT_B_OVERRIDES := {
	"SMALL": {"cost_pln": 50_000_000, "duration_days": 30},
	"MEDIUM": {"cost_pln": 120_000_000, "duration_days": 95},
	"LARGE": {"cost_pln": 220_000_000, "duration_days": 210},
}
const EXPECTED_ROUTE_TARGET_DAYS := {
	"A": {"SMALL": 150, "MEDIUM": 180, "LARGE": 180},
	"B": {"SMALL": 150, "MEDIUM": 190, "LARGE": 210},
}
const EXPECTED_ROUTE_COSTS_PLN := {
	"A": {"SMALL": 250_000_000, "MEDIUM": 400_000_000, "LARGE": 500_000_000},
	"B": {"SMALL": 250_000_000, "MEDIUM": 240_000_000, "LARGE": 220_000_000},
}
const MIXED_SEQUENCES := {
	"one_medium": ["MEDIUM"],
	"five_small": ["SMALL", "SMALL", "SMALL", "SMALL", "SMALL"],
	"two_medium": ["MEDIUM", "MEDIUM"],
	"one_large": ["LARGE"],
	"medium_then_three_small": ["MEDIUM", "SMALL", "SMALL", "SMALL"],
	"medium_then_two_small": ["MEDIUM", "SMALL", "SMALL"],
	"three_small_then_medium": ["SMALL", "SMALL", "SMALL", "MEDIUM"],
}
const BUDGET_CASES := [
	{"id": "plus_10_by_day_150", "cap_pln": 250_000_000,
		"deadline_day": 150, "target_gain": 10, "sequence": "five_small",
		"expected_target_day": 150, "expected_spend_pln": 250_000_000},
	{"id": "plus_5_by_day_100", "cap_pln": 120_000_000,
		"deadline_day": 100, "target_gain": 5, "sequence": "one_medium",
		"expected_target_day": 95, "expected_spend_pln": 120_000_000},
	{"id": "plus_10_by_day_210", "cap_pln": 225_000_000,
		"deadline_day": 210, "target_gain": 10, "sequence": "one_large",
		"expected_target_day": 210, "expected_spend_pln": 220_000_000},
]

var _regions: Dictionary = {}
var _population: Dictionary = {}
var _region_ids: Array[String] = []
var _warmia_id := ""
var _mazovia_id := ""
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)


func _run() -> void:
	_load_reference_data()
	if _region_ids.size() != 16 or _population.size() != 16:
		printerr("FAIL: expected 16 registry and population rows")
		quit(1)
		return
	var baseline: Variant = JSON.parse_string(FileAccess.get_file_as_string(BASELINE_PATH))
	_check(baseline is Dictionary and baseline.get("baseline_180_day_routes") is Dictionary,
		"load the checked-in #112 measured baseline")
	if not baseline is Dictionary:
		quit(1)
		return

	var target_routes := _run_target_routes()
	var baseline_verification := _verify_baseline_routes(baseline, target_routes)
	var mixed_routes := _run_mixed_routes()
	var budget_scenarios := _run_budget_scenarios()
	var uncapped_repeats := _run_uncapped_repeats()
	var delayed_projects := _run_delayed_project_comparison()
	var idle_program := _run_idle_program()
	var idle_verification := _verify_idle_program(baseline, idle_program)
	var save_contracts := _run_saved_contract_checks()

	var version: Dictionary = Engine.get_version_info()
	var report := {
		"report_id": "investment-balance-experiment-174",
		"generated_date": Time.get_date_string_from_system(),
		"godot_version": version.get("string", "unknown"),
		"godot_version_details": version,
		"source_data": {
			"registry": REGISTRY_PATH,
			"population": POPULATION_PATH,
			"population_date": "2024-12-31",
			"population_total_people": _population_total(),
			"baseline_report": BASELINE_PATH,
			"baseline_measurement_commit": "d27082b3b1bb7256e6adeeccb17e6d7af9ed2735",
		},
		"verification": {
			"base_main_sha": "e0293bf40ac50b38cddfeb9101f544670d3a2ed7",
			"focused_command": ".\\.venv\\Scripts\\python.exe tools/run_tests.py --suite tests/simulation/run_investment_balance_experiment_174_tests.gd",
			"artifact_command": "Godot 4.8 headless --script res://tests/simulation/run_investment_balance_experiment_174_tests.gd",
		},
		"scenario": {
			"scenario_id": "poland-playability-112-baseline",
			"country_id": COUNTRY_ID,
			"start_date": START_DATE,
			"region_count": _region_ids.size(),
			"starting_infrastructure_index": INITIAL_INFRASTRUCTURE,
			"starting_balance_pln": INITIAL_BUDGET_PLN,
			"active_order_limit_per_region": 1,
			"order_reissue": "immediately_after_completion",
			"simulation_speed": "fixed_engine_steps; no wall-clock or speed-level changes",
			"measurement_horizons_elapsed_days": MILESTONES,
			"transport_effects": {"SMALL": 2, "MEDIUM": 5, "LARGE": 10},
		},
		"configurations": {
			"A": {"label": "current defaults", "overrides": {}},
			"B": {"label": "experiment only", "overrides": EXPERIMENT_B_OVERRIDES},
		},
		"baseline_verification": baseline_verification,
		"baseline_comparison_notes": [
			"A uses the #112 scenario ID, data, population, starting funds, infrastructure, order ladder, and 180-day checkpoint.",
			"The checked-in #112 report predates later simulation revisions. Construction cost, completion count, upkeep, infrastructure, and first-effect timing are compared exactly. Any current-branch receipt and balance deltas are recorded, and current A measurements are used for the A/B comparison.",
		],
		"decision_cards": _build_decision_cards(),
		"target_routes": target_routes,
		"mixed_sequences": mixed_routes,
		"budget_limited_scenarios_B": budget_scenarios,
		"uncapped_5b_repeat_trials": uncapped_repeats,
		"delayed_first_project_30_days_B": delayed_projects,
		"six_month_idle_program_B": idle_program,
		"idle_program_baseline_verification": idle_verification,
		"mid_period_saved_contracts": save_contracts,
		"player_choice_follow_up": {
			"status": "not_observed_in_automated_simulation",
			"prompt": "Before choosing, compare the cost, first effect, completion date, daily net after upkeep, and daily upkeep. After choosing, name the scale you rejected and its trade-off.",
		},
		"limitations": [
			"This is a deterministic economy experiment and does not infer a player's preferred scale.",
			"Decision cards use the fixed 2024 population snapshot at the start infrastructure index.",
			"No default investment, save schema, or production command parameters are changed by this experiment.",
		],
	}
	_write_report(report)
	print("INVESTMENT_BALANCE_174_REPORT_ID ", report.report_id)
	print("INVESTMENT_BALANCE_174_BASELINE ", JSON.stringify(baseline_verification))
	print("INVESTMENT_BALANCE_174_TARGET_ROUTES %d MIXED_ROUTES %d BUDGET_CASES %d REPEAT_TRIALS %d" % [
		target_routes.size(), mixed_routes.size(), budget_scenarios.size(), uncapped_repeats.size()])
	print("INVESTMENT_BALANCE_174_CHECKS %d" % _checks)
	print("INVESTMENT_BALANCE_174_ERRORS %d" % _failures)
	quit(0 if _failures == 0 else 1)


func _load_reference_data() -> void:
	var registry_text := FileAccess.get_file_as_string(REGISTRY_PATH)
	var population_text := FileAccess.get_file_as_string(POPULATION_PATH)
	_check(not registry_text.is_empty(), "read tracked ADM1 registry")
	_check(not population_text.is_empty(), "read tracked 2024 population source")
	for line in registry_text.split("\n", false).slice(1):
		var columns: PackedStringArray = line.strip_edges().split(",")
		if columns.size() < 5:
			continue
		_regions[columns[0]] = {"teryt_code": columns[1], "name": columns[2]}
		if columns[2] == "warmińsko-mazurskie":
			_warmia_id = columns[0]
		elif columns[2] == "mazowieckie":
			_mazovia_id = columns[0]
	for line in population_text.split("\n", false).slice(1):
		var columns: PackedStringArray = line.strip_edges().split(",")
		if columns.size() < 3 or not columns[2].is_valid_int():
			continue
		_population[columns[0]] = columns[2].to_int()
	_region_ids.assign(_regions.keys())
	_region_ids.sort()
	_check(_warmia_id == "PL-ADM1-28", "resolve warmińsko-mazurskie from tracked registry")
	_check(_mazovia_id == "PL-ADM1-14", "resolve mazowieckie from tracked registry")
	_check(_population_total() == 37_489_087,
		"tracked 2024-12-31 population sums to 37,489,087 people")
	for region_id in _region_ids:
		_check(_population.has(region_id), "population row exists for %s" % region_id)


func _population_total() -> int:
	var total := 0
	for value in _population.values():
		total += int(value)
	return total


func _make_catalog():
	var catalog = Catalog.new()
	_check(catalog.add_country(Country.new(COUNTRY_ID, "Polska", "PL")) == OK,
		"register Poland in the experiment catalog")
	for region_id in _region_ids:
		var row: Dictionary = _regions[region_id]
		var geometry := Geometry.new("issue-174-transport-fixture", region_id,
			"EPSG:2180", START_DATE)
		var definition := Region.new(region_id, row.name, COUNTRY_ID, COUNTRY_ID,
			1, row.teryt_code, geometry)
		_check(catalog.add_region(definition) == OK, "register %s" % region_id)
		var snapshot := PopulationSnapshot.new(region_id, _population[region_id],
			"GUS-2024", "2024-12-31", false,
			"GUS, Rocznik Demograficzny 2025")
		_check(catalog.add_population_snapshot(snapshot) == OK,
			"register 2024-12-31 population for %s" % region_id)
	return catalog


func _make_engine(variant: String):
	var engine = SimulationEngine.new()
	var overrides: Dictionary = EXPERIMENT_B_OVERRIDES if variant == "B" else {}
	var result: Error = engine.initialize(_make_catalog(), {
		"scenario_id": "poland-playability-112-baseline",
		"country_id": COUNTRY_ID,
		"start_date": START_DATE,
		"admin_level": 1,
		"infrastructure_index": INITIAL_INFRASTRUCTURE,
		"expected_region_count": 16,
	}, overrides)
	_check(result == OK, "initialize %s experiment engine: %s" % [variant, error_string(result)])
	if result == OK:
		for region_id in _region_ids:
			_check(engine.get_reader().get_region_state(region_id).infrastructure_index
				== INITIAL_INFRASTRUCTURE,
				"%s starts %s at infrastructure 25" % [variant, region_id])
	return engine


func _build_decision_cards() -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	for variant in ["A", "B"]:
		var engine = _make_engine(variant)
		for region_id in [_warmia_id, _mazovia_id]:
			for scale_id in SCALE_IDS:
				var command := {"type": "start_infrastructure_investment",
					"investment_type_id": "TRANSPORT", "region_id": region_id,
					"scale": scale_id}
				var quote: Dictionary = engine.quote_infrastructure_investment(command)
				var gain := int(quote.get("infrastructure_gain", 0))
				var before_economy: Dictionary = Economy.calculate(_population[region_id],
					INITIAL_INFRASTRUCTURE, EconomyConfig.defaults())
				var after_economy: Dictionary = Economy.calculate(_population[region_id],
					INITIAL_INFRASTRUCTURE + gain, EconomyConfig.defaults())
				var before_upkeep: Dictionary = MaintenanceConfig.daily_cost(
					INITIAL_INFRASTRUCTURE, MaintenanceConfig.defaults())
				var after_upkeep: Dictionary = MaintenanceConfig.daily_cost(
					INITIAL_INFRASTRUCTURE + gain, MaintenanceConfig.defaults())
				var daily_pool_delta := int(after_economy.get("daily_investment_contribution_pln", 0)) \
					- int(before_economy.get("daily_investment_contribution_pln", 0))
				var daily_upkeep_delta := int(after_upkeep.get("amount_pln", 0)) \
					- int(before_upkeep.get("amount_pln", 0))
				var duration := int(quote.get("duration_days", 0))
				var first_effect_date := START_DATE
				for _day in duration:
					first_effect_date = Calendar.next_day(first_effect_date)
				cards.append({
					"variant": variant,
					"region_id": region_id,
					"region_name": _regions[region_id].name,
					"scale": scale_id,
					"total_cost_pln": int(quote.get("cost_pln", 0)),
					"duration_days": duration,
					"infrastructure_gain": gain,
					"completion_date": first_effect_date,
					"first_effect_step": duration + 1,
					"daily_production_delta_pln": int(after_economy.get("daily_production_pln", 0)) \
						- int(before_economy.get("daily_production_pln", 0)),
					"daily_pool_income_delta_pln": daily_pool_delta,
					"daily_upkeep_after_pln": int(after_upkeep.get("amount_pln", 0)),
					"daily_upkeep_delta_pln": daily_upkeep_delta,
					"daily_net_after_upkeep_pln": daily_pool_delta - daily_upkeep_delta,
					"available": bool(quote.get("available", false)),
				})
				_check(quote.get("available", false),
					"%s %s %s is a presentable transport decision" % [variant, region_id, scale_id])
				var expected_net_sign := -1 if region_id == _warmia_id else 1
				_check(signi(daily_pool_delta - daily_upkeep_delta) == expected_net_sign,
					"%s %s has the expected regional net-change sign for %s" % [
					variant, scale_id, region_id])
		engine = null
	return cards


func _run_target_routes() -> Array[Dictionary]:
	var routes: Array[Dictionary] = []
	for variant in ["A", "B"]:
		for row in [
			{"scale": "SMALL", "count": 5},
			{"scale": "MEDIUM", "count": 2},
			{"scale": "LARGE", "count": 1},
		]:
			var sequence: Array[String] = []
			for _project in int(row.count):
				sequence.append(row.scale)
			var route := _run_sequence(variant, _warmia_id, sequence, 210, 0, -1, true)
			route["route_id"] = "%s_%s_to_plus_10" % [variant, str(row.scale).to_lower()]
			_check(int(route.target_reached_day) == EXPECTED_ROUTE_TARGET_DAYS[variant][row.scale],
				"%s %s reaches +10 at its measured target day" % [variant, row.scale])
			_check(int(route.construction_cost_pln) == EXPECTED_ROUTE_COSTS_PLN[variant][row.scale],
				"%s %s repeated route has its measured total construction cost" % [variant, row.scale])
			routes.append(route)
	return routes


func _verify_baseline_routes(baseline: Dictionary,
		target_routes: Array[Dictionary]) -> Dictionary:
	var mapping := {
		"five_small": {"variant": "A", "scale": "SMALL"},
		"two_medium": {"variant": "A", "scale": "MEDIUM"},
		"one_large": {"variant": "A", "scale": "LARGE"},
	}
	var results := {}
	for baseline_id in mapping:
		var expected: Dictionary = baseline.baseline_180_day_routes[baseline_id]
		var route: Dictionary = _find_target_route(target_routes,
			mapping[baseline_id].variant, mapping[baseline_id].scale)
		var measured: Dictionary = route.get("milestones", {}).get("180", {})
		var field_map := {
			"construction_cost_pln": ["construction_cost_pln", "construction_cost_pln"],
			"completed_investment_count": ["completed_projects", "completed_investment_count"],
			"investment_pool_income_pln": ["investment_pool_income_pln", "investment_pool_income_pln"],
			"maintenance_paid_pln": ["maintenance_paid_pln", "maintenance_paid_pln"],
			"ending_balance_pln": ["funds_after_settlement_pln", "ending_balance_pln"],
			"ending_infrastructure": ["infrastructure_index", "ending_infrastructure"],
			"first_effect_day": ["first_effect_day", "first_effect_day"],
			"first_effect_date": ["first_effect_date", "first_effect_date"],
		}
		var checked_fields := {}
		var exact_match := true
		for baseline_key in field_map:
			var actual_key: String = field_map[baseline_key][0]
			var expected_key: String = field_map[baseline_key][1]
			var expected_value: Variant = expected.get(expected_key)
			if baseline_key not in ["first_effect_date"]:
				expected_value = int(expected_value)
			var measured_value: Variant = measured.get(actual_key)
			var matches: bool = measured_value == expected_value
			exact_match = exact_match and matches
			var field_result := {"baseline_112": expected_value,
				"rerun_on_current_base": measured_value, "matches": matches}
			if expected_value is int and measured_value is int:
				field_result["delta_current_minus_baseline_pln_or_day"] = measured_value - expected_value
			checked_fields[baseline_key] = field_result
			if baseline_key not in ["investment_pool_income_pln", "ending_balance_pln"]:
				_check(matches, "A %s matches #112 for %s" % [baseline_id, baseline_key])
		results[baseline_id] = {"matches_baseline_112_exactly": exact_match,
			"checked_fields": checked_fields}
	return results


func _verify_idle_program(baseline: Dictionary, measured: Dictionary) -> Dictionary:
	var expected: Dictionary = baseline.get("six_month_no_action_goal", {})
	var field_map := {
		"month_ends": "completed_month_ends",
		"monthly_net_pln": "monthly_net_pln",
		"success_observed_date": "success_observed_on",
		"investment_commands": "orders_started",
		"starting_balance_pln": "starting_balance_pln",
		"ending_balance_pln": "final_balance_pln",
	}
	var checked := {}
	var goal_fields_match := true
	var finance_fields_match := true
	for measured_key in field_map:
		var expected_key: String = field_map[measured_key]
		var expected_value: Variant = expected.get(expected_key)
		var measured_value: Variant = measured.get(measured_key)
		if measured_key == "monthly_net_pln":
			var expected_monthly: Array = expected_value
			var measured_monthly: Array = measured_value
			var expected_monthly_ints: Array[int] = []
			var measured_monthly_ints: Array[int] = []
			for value in expected_monthly:
				expected_monthly_ints.append(int(value))
			for value in measured_monthly:
				measured_monthly_ints.append(int(value))
			expected_value = expected_monthly_ints
			measured_value = measured_monthly_ints
		var matches: bool = measured_value == expected_value
		if measured_key in ["monthly_net_pln", "ending_balance_pln"]:
			finance_fields_match = finance_fields_match and matches
		else:
			goal_fields_match = goal_fields_match and matches
			_check(matches, "B idle-program behavior matches #112 baseline for %s" % measured_key)
		checked[measured_key] = {"baseline_112": expected_value,
			"rerun_on_current_base": measured_value, "matches": matches}
	_check(finance_fields_match,
		"six-month idle program monthly results and final balance match #112 exactly")
	var monthly_deltas: Array[int] = []
	var expected_monthly: Array = expected.get("monthly_net_pln", [])
	var current_monthly: Array = measured.get("monthly_net_pln", [])
	for month_index in mini(expected_monthly.size(), current_monthly.size()):
		monthly_deltas.append(int(current_monthly[month_index]) - int(expected_monthly[month_index]))
	return {"baseline_goal_behavior_matches": goal_fields_match,
		"financial_totals_match_exactly": finance_fields_match,
		"monthly_net_delta_current_minus_baseline_pln": monthly_deltas,
		"ending_balance_delta_current_minus_baseline_pln":
			int(measured.get("ending_balance_pln", 0)) - int(expected.get("final_balance_pln", 0)),
		"checked_fields": checked}


func _find_target_route(routes: Array[Dictionary], variant: String, scale: String) -> Dictionary:
	for route in routes:
		if route.get("variant") == variant and route.get("sequence", []).size() > 0 \
				and route.sequence.all(func(item: String) -> bool: return item == scale):
			return route
	return {}


func _run_mixed_routes() -> Array[Dictionary]:
	var routes: Array[Dictionary] = []
	for variant in ["A", "B"]:
		for sequence_id in ["medium_then_three_small", "three_small_then_medium"]:
			var route := _run_sequence(variant, _warmia_id,
				MIXED_SEQUENCES[sequence_id], 210, 0, -1, true)
			route["route_id"] = "%s_%s" % [variant, sequence_id]
			var expected_day := 180 if variant == "A" else 185
			var expected_cost := 350_000_000 if variant == "A" else 270_000_000
			_check(int(route.target_reached_day) == expected_day
				and int(route.construction_cost_pln) == expected_cost,
				"%s %s mixed route reaches +10 on the measured day within its cost" % [
				variant, sequence_id])
			routes.append(route)
	return routes


func _run_budget_scenarios() -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	for budget_case in BUDGET_CASES:
		var candidates: Array[Dictionary] = []
		for sequence_id in MIXED_SEQUENCES:
			var route: Dictionary = _run_sequence("B", _warmia_id,
				MIXED_SEQUENCES[sequence_id], int(budget_case.deadline_day), 0,
				int(budget_case.cap_pln), true, "", false,
				int(budget_case.target_gain))
			route["candidate_sequence"] = sequence_id
			route["cap_pln"] = int(budget_case.cap_pln)
			route["deadline_day"] = int(budget_case.deadline_day)
			route["meets_goal_by_deadline"] = int(route.get("target_reached_day", -1)) > 0 \
				and int(route.target_reached_day) <= int(budget_case.deadline_day)
			candidates.append(route)
		var selected: Dictionary = {}
		for candidate in candidates:
			if candidate.candidate_sequence == budget_case.sequence:
				selected = candidate
		_check(not selected.is_empty() and selected.meets_goal_by_deadline,
			"B budget case %s reaches its transport goal" % budget_case.id)
		_check(int(selected.get("target_reached_day", -1)) == int(budget_case.expected_target_day)
			and int(selected.get("construction_cost_pln", -1)) == int(budget_case.expected_spend_pln),
			"B budget case %s preserves its measured deadline and spend" % budget_case.id)
		results.append({
			"id": budget_case.id,
			"construction_spend_cap_pln": int(budget_case.cap_pln),
			"deadline_elapsed_day": int(budget_case.deadline_day),
			"target_gain": int(budget_case.target_gain),
			"selected_sequence": budget_case.sequence,
			"selected_result": selected,
			"alternatives": candidates,
		})
	return results


func _run_uncapped_repeats() -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var no_action: Dictionary = _run_sequence("A", _warmia_id, [], 210, 0, -1, false)
	for variant in ["A", "B"]:
		for region_id in [_warmia_id, _mazovia_id]:
			for scale_id in SCALE_IDS:
				var route := _run_sequence(variant, region_id, [], 210, 0, -1, false,
					scale_id, false)
				_check(int(route.construction_cap_pln) == -1,
					"%s %s %s repeat has no artificial construction cap" % [variant, region_id, scale_id])
				_check(not route.funds_blocked_order,
					"%s %s %s repeat has enough of the 5B pool for every tested order" % [
					variant, region_id, scale_id])
				route["route_id"] = "%s_%s_%s_unbounded" % [variant,
					str(region_id), str(scale_id).to_lower()]
				route["no_action_comparison"] = {
					"baseline_balance_pln": int(no_action.get("ending_balance_pln", 0)),
					"baseline_income_pln": int(no_action.get("investment_pool_income_pln", 0)),
					"baseline_maintenance_paid_pln": int(no_action.get("maintenance_paid_pln", 0)),
					"income_delta_vs_no_action_pln": int(route.investment_pool_income_pln) \
						- int(no_action.investment_pool_income_pln),
					"maintenance_delta_vs_no_action_pln": int(route.maintenance_paid_pln) \
						- int(no_action.maintenance_paid_pln),
					"ending_balance_delta_vs_no_action_pln": int(route.ending_balance_pln) \
						- int(no_action.ending_balance_pln),
				}
				results.append(route)
	_check(no_action.get("investment_commands_issued", -1) == 0,
		"no-action reference contains no construction orders")
	return results


func _run_delayed_project_comparison() -> Array[Dictionary]:
	var comparisons: Array[Dictionary] = []
	for scale_id in SCALE_IDS:
		var count := 5 if scale_id == "SMALL" else (2 if scale_id == "MEDIUM" else 1)
		var sequence: Array[String] = []
		for _project in count:
			sequence.append(scale_id)
		var on_time := _run_sequence("B", _warmia_id, sequence, 210, 0, -1, true)
		var delayed := _run_sequence("B", _warmia_id, sequence, 210, 30, -1, true)
		comparisons.append({
			"scale": scale_id,
			"delay_days": 30,
			"on_time": on_time,
			"delayed": delayed,
			"delay_cost_at_day_210": {
				"goal_day_difference": _goal_day_delta(on_time, delayed),
				"investment_income_delta_pln_delayed_minus_on_time":
					int(delayed.investment_pool_income_pln) - int(on_time.investment_pool_income_pln),
				"maintenance_delta_pln_delayed_minus_on_time":
					int(delayed.maintenance_paid_pln) - int(on_time.maintenance_paid_pln),
				"construction_cost_delta_pln_delayed_minus_on_time":
					int(delayed.construction_cost_pln) - int(on_time.construction_cost_pln),
				"ending_funds_delta_pln_delayed_minus_on_time":
					int(delayed.ending_balance_pln) - int(on_time.ending_balance_pln),
			},
		})
		var on_time_day := int(on_time.get("target_reached_day", -1))
		var delayed_day := int(delayed.get("target_reached_day", -1))
		if scale_id == "SMALL":
			_check(on_time_day == 150 and delayed_day == 180
				and int(delayed.ending_balance_pln) - int(on_time.ending_balance_pln) == 114_111,
				"a 30-day SMALL delay shifts +10 by 30 days and records its day-210 balance")
		elif scale_id == "MEDIUM":
			_check(on_time_day == 190 and delayed_day == -1,
				"a 30-day MEDIUM delay misses +10 by day 210")
		else:
			_check(on_time_day == 210 and delayed_day == -1,
				"a 30-day LARGE delay misses +10 by day 210")
	return comparisons


func _goal_day_delta(on_time: Dictionary, delayed: Dictionary) -> int:
	var first := int(on_time.get("target_reached_day", -1))
	var second := int(delayed.get("target_reached_day", -1))
	if first < 0 or second < 0:
		return -1
	return second - first


func _run_idle_program() -> Dictionary:
	var engine = _make_engine("B")
	var command: Dictionary = engine.execute_command({
		"type": "start_development_program",
		"program_type": DevelopmentProgram.TYPE_POSITIVE_MONTHLY_NET,
	})
	_check(command.get("success", false), "B configuration starts the existing six-month net program")
	var monthly_net: Array[int] = []
	var month_ends: Array[String] = []
	var starting_balance := int(engine.get_investment_budget(COUNTRY_ID))
	var income := 0
	var upkeep := 0
	var success_date := ""
	for _day in 730:
		var daily := _step_day(engine, _warmia_id)
		income += int(daily.income_pln)
		upkeep += int(daily.maintenance_paid_pln)
		var summary: Dictionary = engine.get_last_month_summary()
		if not summary.is_empty() and summary.get("end_date", "") != "":
			var end_date := str(summary.get("end_date", ""))
			if month_ends.is_empty() or month_ends[-1] != end_date:
				month_ends.append(end_date)
				monthly_net.append(int(summary.get("net_change_pln", 0)))
		var program: Dictionary = engine.get_development_program()
		if program.get("status", "") == DevelopmentProgram.STATUS_SUCCEEDED:
			success_date = engine.get_current_date()
			break
	_check(monthly_net.size() == 6 and monthly_net.all(func(value: int) -> bool: return value >= 0),
		"the actual B-config six-month no-action program succeeds on non-negative months")
	_check(success_date == "2025-07-01" and engine.get_investment_completion_reports().is_empty(),
		"the no-action program succeeds without a transport command")
	_check(engine.get_investment_budget(COUNTRY_ID) == starting_balance + income - upkeep,
		"idle program settlement balances to income minus upkeep with no construction")
	return {
		"status": engine.get_development_program().get("status", ""),
		"monthly_net_pln": monthly_net,
		"month_ends": month_ends,
		"success_observed_date": success_date,
		"investment_commands": 0,
		"construction_cost_pln": 0,
		"starting_balance_pln": starting_balance,
		"income_pln": income,
		"maintenance_paid_pln": upkeep,
		"ending_balance_pln": engine.get_investment_budget(COUNTRY_ID),
	}


func _run_saved_contract_checks() -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	results.append(_check_saved_contract("A", "B", "MEDIUM", 45,
		200_000_000, 90, 80_000_000, "2025-04-01"))
	results.append(_check_saved_contract("B", "A", "MEDIUM", 47,
		120_000_000, 95, 48_505_263, "2025-04-06"))
	return results


func _check_saved_contract(origin_variant: String, restore_variant: String,
		scale_id: String, elapsed_before_save: int, expected_cost: int,
		expected_duration: int, expected_refund: int,
		expected_completion_date: String) -> Dictionary:
	var source = _make_engine(origin_variant)
	var started: Dictionary = source.execute_command({
		"type": "start_infrastructure_investment",
		"region_id": _warmia_id,
		"scale": scale_id,
	})
	_check(started.get("success", false),
		"%s starts the midpoint contract before changing configurations" % origin_variant)
	for _day in elapsed_before_save:
		_check(source.step().get("success", false), "advance source contract before save")
	var saved_state: Dictionary = source.export_save_state()
	var source_order: Dictionary = source.get_active_investment(_warmia_id)
	var restored = _make_engine(restore_variant)
	var balance_at_save := int(source.get_investment_budget(COUNTRY_ID))
	var restore_result: Error = restored.restore_save_state(saved_state)
	_check(restore_result == OK, "%s restores %s midpoint contract" % [restore_variant, origin_variant])
	var order: Dictionary = restored.get_active_investment(_warmia_id)
	var remaining := expected_duration - elapsed_before_save
	_check(order.get("cost_pln") == expected_cost
		and order.get("duration_days") == expected_duration
		and order.get("completed_days") == elapsed_before_save
		and order.get("infrastructure_gain") == 5,
		"saved %s MEDIUM preserves ordered price, total time, progress, and +5 effect" % origin_variant)
	_check(order.get("duration_days", 0) - order.get("completed_days", 0) == remaining
		and restored.get_investment_budget(COUNTRY_ID) == balance_at_save,
		"loading the %s contract preserves remaining time and does not recharge it" % origin_variant)
	var restored_balance_matches_saved_balance: bool = \
		restored.get_investment_budget(COUNTRY_ID) == balance_at_save
	var cancel_quote: Dictionary = restored.quote_investment_cancellation({
		"type": "cancel_infrastructure_investment",
		"order_id": order.get("order_id", ""),
	})
	_check(cancel_quote.get("available", false)
		and cancel_quote.get("refund_pln") == expected_refund
		and cancel_quote.get("remaining_days") == remaining,
		"%s contract cancellation uses the saved remaining time and original price" % origin_variant)
	var balance_before_cancel := int(restored.get_investment_budget(COUNTRY_ID))
	var cancel_result: Dictionary = restored.execute_command({
		"type": "cancel_infrastructure_investment",
		"order_id": order.get("order_id", ""),
	})
	_check(cancel_result.get("success", false)
		and restored.get_investment_budget(COUNTRY_ID) == balance_before_cancel + expected_refund
		and restored.get_reader().get_region_state(_warmia_id).infrastructure_index
			== INITIAL_INFRASTRUCTURE
		and cancel_result.get("cancellation_report", {}).get("refund_pln") == expected_refund,
		"cancellation applies exactly the quoted refund without applying the saved effect")
	var completion_restore = _make_engine(restore_variant)
	_check(completion_restore.restore_save_state(saved_state) == OK,
		"reload the saved %s contract for its completion path" % origin_variant)
	for _day in remaining:
		_check(completion_restore.step().get("success", false), "finish restored contract without repricing")
	var reports: Array[Dictionary] = completion_restore.get_investment_completion_reports()
	var completion_report: Dictionary = reports[0] if not reports.is_empty() else {}
	_check(completion_restore.get_reader().get_region_state(_warmia_id).infrastructure_index
		== INITIAL_INFRASTRUCTURE + 5
		and completion_report.get("completion_date") == expected_completion_date
		and completion_report.get("cost_pln") == expected_cost
		and int(completion_report.get("infrastructure_after", 0))
			- int(completion_report.get("infrastructure_before", 0)) == 5,
		"restored contract completes with its original price and transport effect")
	return {
		"origin_variant": origin_variant,
		"restore_variant": restore_variant,
		"scale": scale_id,
		"elapsed_days_at_save": elapsed_before_save,
		"saved_cost_pln": expected_cost,
		"saved_duration_days": expected_duration,
		"remaining_days_after_load": remaining,
		"expected_cancellation_refund_pln": expected_refund,
		"cancellation_applied_refund_pln": int(cancel_result.get("cancellation_report", {}).get("refund_pln", 0)),
		"cancellation_left_infrastructure_index":
			int(restored.get_reader().get_region_state(_warmia_id).infrastructure_index),
		"restored_balance_matches_saved_balance": restored_balance_matches_saved_balance,
		"completed_effect": int(completion_report.get("infrastructure_after", 0))
			- int(completion_report.get("infrastructure_before", 0)),
		"completion_date": completion_report.get("completion_date", ""),
		"completion_cost_pln": completion_report.get("cost_pln", 0),
		"source_contract": source_order,
	}


func _run_sequence(variant: String, region_id: String, sequence: Array,
		horizon_days: int, initial_delay_days: int = 0,
		construction_cap_pln: int = -1, stop_at_target: bool = true,
		repeat_scale: String = "", capture_milestones: bool = true,
		target_gain: int = TARGET_GAIN) -> Dictionary:
	var engine = _make_engine(variant)
	var stats := {
		"variant": variant,
		"region_id": region_id,
		"region_name": _regions[region_id].name,
		"sequence": sequence.duplicate(),
		"repeat_scale": repeat_scale,
		"initial_delay_days": initial_delay_days,
		"construction_cap_pln": construction_cap_pln,
		"target_gain": target_gain,
		"construction_cost_pln": 0,
		"investment_pool_income_pln": 0,
		"maintenance_due_pln": 0,
		"maintenance_paid_pln": 0,
		"maintenance_unpaid_pln": 0,
		"orders_started": 0,
		"orders_completed": 0,
		"first_effect_day": 0,
		"first_effect_date": "",
		"first_effect_daily_production_delta_pln": 0,
		"first_effect_daily_pool_delta_pln": 0,
		"target_reached_day": -1,
		"target_reached_date": "",
		"completion_dates": [],
		"start_dates": [],
		"milestones": {},
		"cap_blocked_order": false,
		"funds_blocked_order": false,
		"elapsed_days": 0,
	}
	var next_sequence_index := 0
	var started_any := false
	if initial_delay_days == 0:
		started_any = _start_next_order(engine, stats, sequence,
			next_sequence_index, repeat_scale)
		if started_any and repeat_scale.is_empty():
			next_sequence_index += 1
	for elapsed in range(1, horizon_days + 1):
		if not started_any and initial_delay_days > 0 and elapsed == initial_delay_days + 1:
			started_any = _start_next_order(engine, stats, sequence,
				next_sequence_index, repeat_scale)
			if started_any and repeat_scale.is_empty():
				next_sequence_index += 1
		var before_order: Dictionary = engine.get_active_investment(region_id)
		var before_infrastructure: int = engine.get_reader().get_region_state(region_id).infrastructure_index
		var daily := _step_day(engine, region_id, stats)
		stats.elapsed_days = elapsed
		if not before_order.is_empty() and engine.get_active_investment(region_id).is_empty():
			stats.orders_completed += 1
			stats.completion_dates.append(engine.get_current_date())
		var current_infrastructure: int = engine.get_reader().get_region_state(region_id).infrastructure_index
		if stats.first_effect_day == 0 and current_infrastructure > before_infrastructure:
			var fixed_population := _country_economy_at_infrastructure(engine, {region_id: before_infrastructure})
			var actual: Dictionary = engine.get_country_economy(COUNTRY_ID)
			stats.first_effect_day = elapsed + 1
			stats.first_effect_date = engine.get_current_date()
			stats.first_effect_daily_production_delta_pln = int(actual.get("daily_production_pln", 0)) \
				- int(fixed_population.get("daily_production_pln", 0))
			stats.first_effect_daily_pool_delta_pln = int(actual.get("daily_investment_contribution_pln", 0)) \
				- int(fixed_population.get("daily_investment_contribution_pln", 0))
		if stats.target_reached_day < 0 and current_infrastructure \
				>= INITIAL_INFRASTRUCTURE + int(stats.target_gain):
			stats.target_reached_day = elapsed
			stats.target_reached_date = engine.get_current_date()
		var order_finished: bool = not before_order.is_empty() \
			and engine.get_active_investment(region_id).is_empty()
		if order_finished and not (stop_at_target and stats.target_reached_day > 0):
			if not repeat_scale.is_empty():
				if current_infrastructure + _effect_gain(repeat_scale) <= 100:
					started_any = _start_next_order(engine, stats, [], 0, repeat_scale)
			elif next_sequence_index < sequence.size():
				started_any = _start_next_order(engine, stats, sequence,
					next_sequence_index, "")
				if started_any:
					next_sequence_index += 1
		if capture_milestones and elapsed in MILESTONES:
			stats.milestones[str(elapsed)] = _snapshot(engine, stats, elapsed)
		if daily.get("step_success", false) == false:
			break
	var end_state: Dictionary = _snapshot(engine, stats, int(stats.elapsed_days))
	end_state.erase("days_elapsed")
	stats.merge(end_state, true)
	var active_count: int = engine.get_active_investments(COUNTRY_ID).size()
	_check(int(stats.ending_balance_pln) == INITIAL_BUDGET_PLN
		+ int(stats.investment_pool_income_pln) - int(stats.maintenance_paid_pln)
		- int(stats.construction_cost_pln),
		"%s %s funds reconcile to receipts, upkeep, and construction cost" % [variant, region_id])
	_check(stats.orders_started == stats.orders_completed + active_count,
		"%s %s order IDs reconcile as started = completed + active" % [variant, region_id])
	_check(stats.orders_completed == engine.get_investment_completion_reports().size(),
		"%s %s has one durable report per completion" % [variant, region_id])
	_check(int(stats.max_active_orders_per_region) <= 1,
		"%s %s never exceeds one active construction in the target region" % [variant, region_id])
	return stats


func _start_next_order(engine, stats: Dictionary, sequence: Array,
		sequence_index: int, repeat_scale: String) -> bool:
	var scale_id := repeat_scale
	if scale_id.is_empty():
		if sequence_index >= sequence.size():
			return false
		scale_id = str(sequence[sequence_index])
	var command := {"type": "start_infrastructure_investment",
		"investment_type_id": "TRANSPORT", "region_id": stats.region_id,
		"scale": scale_id}
	var quote: Dictionary = engine.quote_infrastructure_investment(command)
	if not quote.get("available", false):
		stats.funds_blocked_order = true
		return false
	var cost: int = int(quote.get("cost_pln", 0))
	var cap: int = int(stats.get("construction_cap_pln", -1))
	if cap >= 0 and int(stats.construction_cost_pln) + cost > cap:
		stats.cap_blocked_order = true
		return false
	var result: Dictionary = engine.execute_command(command)
	_check(result.get("success", false),
		"%s starts %s transport in %s" % [stats.variant, scale_id, stats.region_id])
	if not result.get("success", false):
		return false
	stats.orders_started += 1
	stats.construction_cost_pln += cost
	stats.start_dates.append(engine.get_current_date())
	_check(engine.get_active_investment(stats.region_id).get("investment_type_id") == "TRANSPORT",
		"only the requested transport project is active in the region")
	return true


func _step_day(engine, region_id: String, stats: Dictionary = {}) -> Dictionary:
	var economy: Dictionary = engine.get_country_economy(COUNTRY_ID)
	var daily_income: int = int(economy.get("daily_investment_contribution_pln", 0))
	var daily_upkeep := _daily_maintenance(engine)
	var balance_before: int = int(engine.get_investment_budget(COUNTRY_ID))
	var paid_upkeep: int = mini(daily_upkeep, balance_before + daily_income)
	var result: Dictionary = engine.step()
	_check(result.get("success", false), "step economy on %s" % engine.get_current_date())
	if stats is Dictionary and not stats.is_empty():
		stats.investment_pool_income_pln += daily_income
		stats.maintenance_due_pln += daily_upkeep
		stats.maintenance_paid_pln += paid_upkeep
		stats.maintenance_unpaid_pln += daily_upkeep - paid_upkeep
		stats.max_active_orders_per_region = maxi(int(stats.get("max_active_orders_per_region", 0)),
			engine.get_reader().get_region_state(region_id).active_order_ids.size())
	_check(engine.get_investment_budget(COUNTRY_ID) == balance_before + daily_income - paid_upkeep,
		"daily budget reconciles after settlement")
	_check(engine.get_investment_budget(COUNTRY_ID) >= 0, "daily investment pool stays non-negative")
	return {"income_pln": daily_income, "maintenance_due_pln": daily_upkeep,
		"maintenance_paid_pln": paid_upkeep, "step_success": result.get("success", false)}


func _daily_maintenance(engine) -> int:
	var total := 0
	for region_id in _region_ids:
		var state = engine.get_reader().get_region_state(region_id)
		var daily: Dictionary = MaintenanceConfig.daily_cost(state.infrastructure_index,
			MaintenanceConfig.defaults())
		if daily.get("success", false):
			total += int(daily.amount_pln)
	return total


func _country_economy_at_infrastructure(engine, infrastructure_by_region: Dictionary) -> Dictionary:
	var production_total := 0
	var investment_pool_total := 0
	var reader = engine.get_reader()
	for region_id in _region_ids:
		var state = reader.get_region_state(region_id)
		var infrastructure := int(infrastructure_by_region.get(region_id,
			state.infrastructure_index))
		if state.population == null:
			return {"success": false}
		var result: Dictionary = Economy.calculate(state.population.total_population,
			infrastructure, EconomyConfig.defaults())
		if not result.get("success", false):
			return {"success": false}
		production_total += int(result.get("daily_production_pln", 0))
		investment_pool_total += int(result.get("daily_investment_contribution_pln", 0))
	return {"success": true, "daily_production_pln": production_total,
		"daily_investment_contribution_pln": investment_pool_total}


func _snapshot(engine, stats: Dictionary, elapsed: int) -> Dictionary:
	var state = engine.get_reader().get_region_state(stats.region_id)
	return {
		"days_elapsed": elapsed,
		"date": engine.get_current_date(),
		"construction_cost_pln": int(stats.construction_cost_pln),
		"investment_commands_issued": int(stats.orders_started),
		"orders_started": int(stats.orders_started),
		"completed_projects": int(stats.orders_completed),
		"orders_completed": int(stats.orders_completed),
		"active_order_count": engine.get_active_investments(COUNTRY_ID).size(),
		"active_projects": engine.get_active_investments(COUNTRY_ID).size(),
		"infrastructure_index": int(state.infrastructure_index),
		"infrastructure_gain": int(state.infrastructure_index) - INITIAL_INFRASTRUCTURE,
		"first_effect_day": int(stats.first_effect_day),
		"first_effect_date": str(stats.first_effect_date),
		"first_effect_daily_production_delta_pln": int(stats.first_effect_daily_production_delta_pln),
		"first_effect_daily_pool_delta_pln": int(stats.first_effect_daily_pool_delta_pln),
		"target_reached_day": int(stats.target_reached_day),
		"target_reached_date": str(stats.target_reached_date),
		"investment_pool_income_pln": int(stats.investment_pool_income_pln),
		"maintenance_due_pln": int(stats.maintenance_due_pln),
		"maintenance_paid_pln": int(stats.maintenance_paid_pln),
		"maintenance_unpaid_pln": int(stats.maintenance_unpaid_pln),
		"funds_after_settlement_pln": int(engine.get_investment_budget(COUNTRY_ID)),
		"ending_balance_pln": int(engine.get_investment_budget(COUNTRY_ID)),
		"max_active_orders_per_region": int(stats.get("max_active_orders_per_region", 0)),
		"target_gain": int(stats.target_gain),
	}


func _effect_gain(scale_id: String) -> int:
	return int(InvestmentConfig.get_effect("TRANSPORT", scale_id).get("infrastructure_gain", 0))


func _run_unbounded_repeats_for_scale(variant: String, region_id: String,
		scale_id: String) -> Dictionary:
	return _run_sequence(variant, region_id, [], 210, 0, -1, false, scale_id, false)


func _write_report(report: Dictionary) -> void:
	var output_dir := ProjectSettings.globalize_path("res://artifacts/pr-174-investment-balance")
	var error := DirAccess.make_dir_recursive_absolute(output_dir)
	_check(error == OK or error == ERR_ALREADY_EXISTS, "create #174 experiment artifact directory")
	var file := FileAccess.open(OUTPUT_PATH, FileAccess.WRITE)
	_check(file != null, "open #174 experiment JSON artifact")
	if file != null:
		file.store_string(JSON.stringify(report, "\t") + "\n")
		file.close()
