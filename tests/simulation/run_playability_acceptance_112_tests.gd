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
const DevelopmentProgram = preload("res://scripts/domain/world/development_program.gd")

const REGISTRY_PATH := "res://docs/data/PL_ADM1_REGISTRY.csv"
const POPULATION_PATH := "res://docs/data/PL_ADM1_POPULATION_2024.csv"
const COUNTRY_ID := "PL"
const START_DATE := "2025-01-01"
const INITIAL_BUDGET_PLN := 5_000_000_000
const SMALL_COST_PLN := 50_000_000
const SMALL_DURATION_DAYS := 30
const SMALL_GAIN := 2
const DAYS_TO_180 := 180
const DAYS_TO_24_MONTHS := 730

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
	var static_reference := _test_static_reference()
	var ladders := {
		"five_small": _run_order_ladder("SMALL", 5),
		"two_medium": _run_order_ladder("MEDIUM", 2),
		"one_large": _run_order_ladder("LARGE", 1)}
	_test_order_ladders(ladders)
	var idle_goal := _run_idle_goal()
	var no_investment := _run_portfolio("A")
	var concentrated := _run_portfolio("B")
	var equalized := _run_portfolio("C")
	var repeated_no_investment := _run_portfolio("A")
	_check(no_investment.monthly_summaries == repeated_no_investment.monthly_summaries,
		"identical no-investment starts stay deterministic across 24 months")
	_test_portfolios(no_investment, concentrated, equalized)
	var route_reports := {}
	for route in ladders:
		route_reports[route] = ladders[route].report
	var baseline_report := {
		"starting_population_people": _population_total(),
		"fixed_population_25_to_35": static_reference,
		"baseline_180_day_routes": route_reports,
		"six_month_no_action_goal": idle_goal,
		"two_year_A_no_investment": no_investment.report,
		"two_year_B_warmia_small_projects": concentrated.report,
		"two_year_C_weakest_region_small_projects": equalized.report}
	var report_directory := ProjectSettings.globalize_path("res://artifacts/pr-112-playability")
	var directory_error := DirAccess.make_dir_recursive_absolute(report_directory)
	_check(directory_error == OK or directory_error == ERR_ALREADY_EXISTS,
		"create acceptance metrics output directory")
	var report_file := FileAccess.open("res://artifacts/pr-112-playability/baseline.json", FileAccess.WRITE)
	_check(report_file != null, "open acceptance metrics output")
	if report_file != null:
		report_file.store_string(JSON.stringify(baseline_report, "\t") + "\n")
		report_file.close()
	print("ISSUE112_BASELINE ", JSON.stringify(baseline_report))
	print("PLAYABILITY_112_CHECKS %d" % _checks)
	print("PLAYABILITY_112_ERRORS %d" % _failures)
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
	for id in _region_ids:
		_check(_population.has(id), "population row exists for %s" % id)
	_check(_population_total() == 37_489_087,
		"tracked 2024-12-31 population sums to 37,489,087 people")


func _make_catalog():
	var catalog = Catalog.new()
	_check(catalog.add_country(Country.new(COUNTRY_ID, "Polska", "PL")) == OK,
		"register Poland in the measurement catalog")
	for id in _region_ids:
		var row: Dictionary = _regions[id]
		var geometry := Geometry.new("issue-112-economy-fixture", id,
			"EPSG:2180", "2025-01-01")
		var definition := Region.new(id, row.name, COUNTRY_ID, COUNTRY_ID,
			1, row.teryt_code, geometry)
		_check(catalog.add_region(definition) == OK, "register %s" % id)
		var snapshot := PopulationSnapshot.new(id, _population[id], "GUS-2024",
			"2024-12-31", false, "GUS, Rocznik Demograficzny 2025")
		_check(catalog.add_population_snapshot(snapshot) == OK,
			"register 2024-12-31 population for %s" % id)
	return catalog


func _make_engine(start_date: String = START_DATE):
	var engine = SimulationEngine.new()
	var result: Error = engine.initialize(_make_catalog(), {
		"scenario_id": "poland-playability-112-baseline",
		"country_id": COUNTRY_ID,
		"start_date": start_date,
		"admin_level": 1,
		"infrastructure_index": 25,
		"expected_region_count": 16})
	_check(result == OK, "initialize 16-region baseline engine: %s" % error_string(result))
	return engine


func _test_static_reference() -> Dictionary:
	var engine = _make_engine()
	var static_results := {}
	var economy: Dictionary = engine.get_country_economy(COUNTRY_ID)
	_check(economy.get("success", false), "baseline daily economy is available")
	_check(economy.get("complete", false), "all 16 baseline region populations are known")
	_check(economy.get("daily_investment_contribution_pln") == 3_374_009,
		"baseline investment-pool contribution is 3,374,009 PLN/day at index 25")
	_check(_daily_maintenance_due(engine) == 0,
		"index 25 has zero infrastructure maintenance at the start")
	for row in [
		{"region_id": _warmia_id, "expected_net": -3_929},
		{"region_id": _mazovia_id, "expected_net": 14_788}]:
		var population: int = _population[row.region_id]
		var before: Dictionary = Economy.calculate(population, 25, EconomyConfig.defaults())
		var after: Dictionary = Economy.calculate(population, 35, EconomyConfig.defaults())
		var maintenance_before: Dictionary = MaintenanceConfig.daily_cost(25,
			MaintenanceConfig.defaults())
		var maintenance_after: Dictionary = MaintenanceConfig.daily_cost(35,
			MaintenanceConfig.defaults())
		var incremental_net: int = after.daily_investment_contribution_pln \
			- before.daily_investment_contribution_pln \
			- (maintenance_after.amount_pln - maintenance_before.amount_pln)
		_check(before.success and after.success and incremental_net == row.expected_net,
			"fixed-population 25-to-35 net for %s equals %d PLN/day" % [row.region_id, row.expected_net])
		static_results[row.region_id] = {
			"population_people": population,
			"production_before_pln_day": before.daily_production_pln,
			"production_after_pln_day": after.daily_production_pln,
			"investment_pool_before_pln_day": before.daily_investment_contribution_pln,
			"investment_pool_after_pln_day": after.daily_investment_contribution_pln,
			"maintenance_after_pln_day": maintenance_after.amount_pln,
			"incremental_net_after_maintenance_pln_day": incremental_net}
		print("ISSUE112_STATIC %s %s" % [row.region_id, JSON.stringify(static_results[row.region_id])])
	engine = null
	return static_results


func _run_order_ladder(scale: String, order_count: int) -> Dictionary:
	var engine = _make_engine()
	var stats := _new_run_stats()
	stats.expected_order_count = order_count
	stats.scale = scale
	_start_order(engine, _warmia_id, scale, stats)
	for day in DAYS_TO_180:
		_step_and_collect(engine, stats)
		var reports: Array[Dictionary] = engine.get_investment_completion_reports()
		while stats.completion_dates.size() < reports.size():
			var report: Dictionary = reports[stats.completion_dates.size()]
			stats.completion_dates.append(report.get("completion_date", ""))
			stats.completion_order_ids.append(report.get("order_id", ""))
			if stats.orders_started < order_count:
				_start_order(engine, _warmia_id, scale, stats)
		stats.last_elapsed_day = day + 1
	var reader = engine.get_reader()
	stats.final_date = engine.get_current_date()
	stats.final_balance_pln = reader.get_investment_budget(COUNTRY_ID)
	stats.final_infrastructure_index = reader.get_infrastructure_index(_warmia_id)
	stats.completed_count = engine.get_investment_completion_reports().size()
	stats.first_effect_day = int(InfrastructureDays.get(scale, 0)) + 1
	var expected_balance: int = INITIAL_BUDGET_PLN + stats.investment_income_pln \
		- stats.maintenance_paid_pln - stats.construction_cost_pln
	_check(stats.final_balance_pln == expected_balance,
		"%s day-180 budget reconciles to income, maintenance, and construction costs" % scale)
	_check(stats.orders_started == order_count and stats.completed_count == order_count,
		"%s completes all planned orders by day 180" % scale)
	_check(stats.first_effect_day == (31 if scale == "SMALL" else 91 if scale == "MEDIUM" else 181),
		"%s first production and upkeep benefit starts on expected next day" % scale)
	return {"metrics": stats, "report": _report_run_stats(stats)}


const InfrastructureDays := {"SMALL": 30, "MEDIUM": 90, "LARGE": 180}


func _test_order_ladders(ladders: Dictionary) -> void:
	var small: Dictionary = ladders.five_small.metrics
	var medium: Dictionary = ladders.two_medium.metrics
	var large: Dictionary = ladders.one_large.metrics
	_check(small.construction_cost_pln == 250_000_000 and small.final_infrastructure_index == 35,
		"five small orders cost 250M PLN and add 10 infrastructure points")
	_check(medium.construction_cost_pln == 400_000_000 and medium.final_infrastructure_index == 35,
		"two medium orders cost 400M PLN and add 10 infrastructure points")
	_check(large.construction_cost_pln == 500_000_000 and large.final_infrastructure_index == 35,
		"one large order costs 500M PLN and adds 10 infrastructure points")
	_check(small.maintenance_paid_pln - large.maintenance_paid_pln == 900_000,
		"five early small completions add 900,000 PLN maintenance versus one large through day 180")
	_check(medium.maintenance_paid_pln - large.maintenance_paid_pln == 450_000,
		"two medium completions add 450,000 PLN maintenance versus one large through day 180")
	for route in ladders:
		print("ISSUE112_ROUTE %s %s" % [route, JSON.stringify(ladders[route].report)])


func _run_idle_goal() -> Dictionary:
	var engine = _make_engine()
	var stats := _new_run_stats()
	var started: Dictionary = engine.execute_command({
		"type": "start_development_program",
		"program_type": DevelopmentProgram.TYPE_POSITIVE_MONTHLY_NET})
	_check(started.get("success", false), "start six consecutive positive-net-month goal")
	var monthly_net: Array[int] = []
	var completed_month_ends: Array[String] = []
	var success_observed_date := ""
	for _day in 730:
		_step_and_collect(engine, stats)
		if not stats.monthly_summaries.is_empty() \
				and stats.monthly_summaries.size() > monthly_net.size():
			var summary: Dictionary = stats.monthly_summaries[-1]
			monthly_net.append(summary.get("net_change_pln", -1))
			completed_month_ends.append(summary.get("end_date", ""))
		var program: Dictionary = engine.get_development_program()
		if program.get("status", "") == DevelopmentProgram.STATUS_SUCCEEDED:
			success_observed_date = engine.get_current_date()
			break
	var result: Dictionary = engine.get_development_program()
	_check(monthly_net.size() == 6 and monthly_net.all(func(value: int) -> bool: return value >= 0),
		"six-month no-action goal checks six completed non-negative months")
	_check(result.get("status", "") == DevelopmentProgram.STATUS_SUCCEEDED,
		"six-month positive-net goal succeeds without an investment")
	_check(success_observed_date == "2025-07-01",
		"goal is first visible after the June close at 2025-07-01")
	_check(engine.get_investment_completion_reports().is_empty()
		and engine.get_investment_budget(COUNTRY_ID) == INITIAL_BUDGET_PLN + stats.investment_income_pln,
		"the only command is the optional goal and no construction is charged")
	var report := {"goal_status": result.get("status", ""),
		"completed_month_ends": completed_month_ends,
		"monthly_net_pln": monthly_net,
		"success_observed_on": success_observed_date,
		"orders_started": stats.orders_started,
		"starting_balance_pln": INITIAL_BUDGET_PLN,
		"final_balance_pln": engine.get_investment_budget(COUNTRY_ID)}
	engine = null
	return report


func _run_portfolio(strategy: String) -> Dictionary:
	var engine = _make_engine()
	var stats := _new_run_stats()
	stats.strategy = strategy
	stats.initial_population_people = _population_total()
	_schedule_orders(engine, strategy, stats)
	for day in DAYS_TO_24_MONTHS:
		var active_at_open: int = engine.get_active_investments(COUNTRY_ID).size()
		_step_and_collect(engine, stats)
		if day + 1 < DAYS_TO_24_MONTHS:
			_schedule_orders(engine, strategy, stats)
		var active_after: int = engine.get_active_investments(COUNTRY_ID).size()
		stats.peak_concurrent_orders = maxi(stats.peak_concurrent_orders, active_after)
		for id in _region_ids:
			var state = engine.get_reader().get_region_state(id)
			stats.max_active_orders_per_region = maxi(
				stats.max_active_orders_per_region, state.active_order_ids.size())
		if strategy == "A" or (active_at_open == 0 and active_after == 0):
			stats.idle_days += 1
		_check(engine.get_investment_budget(COUNTRY_ID) >= 0,
			"strategy %s never has a negative pool" % strategy)
		for id in _region_ids:
			var state = engine.get_reader().get_region_state(id)
			_check(state.population == null or state.population.total_population >= 0,
				"strategy %s never has negative population in %s" % [strategy, id])
	var final := _portfolio_snapshot(engine, stats)
	var expected_balance: int = INITIAL_BUDGET_PLN + stats.investment_income_pln \
		- stats.maintenance_paid_pln - stats.construction_cost_pln
	_check(final.final_balance_pln == expected_balance,
		"strategy %s 24-month balance reconciles" % strategy)
	_check(final.population_people == stats.initial_population_people,
		"strategy %s preserves total country population" % strategy)
	_check(final.report_count == stats.orders_completed,
		"strategy %s has exactly one durable report per completed order" % strategy)
	_check(final.max_active_orders_per_region <= 1,
		"strategy %s obeys the one-active-order-per-region limit" % strategy)
	_check(final.signal_keys_are_unique,
		"strategy %s has no duplicate active regional signals" % strategy)
	var report := final.duplicate(true)
	report["days_elapsed"] = DAYS_TO_24_MONTHS
	report["starting_balance_pln"] = INITIAL_BUDGET_PLN
	report["actual_construction_cost_pln"] = stats.construction_cost_pln
	report["orders_started"] = stats.orders_started
	report["orders_completed"] = stats.orders_completed
	report["orders_still_active"] = final.active_orders
	report["unused_days"] = stats.idle_days
	report["cumulative_investment_pool_income_pln"] = stats.investment_income_pln
	report["cumulative_modelled_production_pln"] = stats.production_pln
	report["maintenance_due_pln"] = stats.maintenance_due_pln
	report["maintenance_paid_pln"] = stats.maintenance_paid_pln
	report["maintenance_unpaid_pln"] = stats.maintenance_unpaid_pln
	report["operating_net_before_construction_pln"] = stats.investment_income_pln \
		- stats.maintenance_paid_pln
	report["gross_regional_inflows_people"] = stats.gross_regional_inflows_people
	report["gross_regional_outflows_people"] = stats.gross_regional_outflows_people
	report["net_country_population_change_people"] = final.population_people - stats.initial_population_people
	report["closed_month_count"] = stats.closed_months
	report["monthly_finance_checks"] = stats.monthly_finance_checks
	engine = null
	return {"metrics": stats, "report": report,
		"monthly_summaries": stats.monthly_summaries}


func _schedule_orders(engine, strategy: String, stats: Dictionary) -> void:
	if strategy == "A":
		return
	var candidates: Array[String] = []
	if strategy == "B":
		candidates = [_warmia_id]
	else:
		candidates = _region_ids.duplicate()
		candidates.sort_custom(func(left: String, right: String) -> bool:
			var left_state = engine.get_reader().get_region_state(left)
			var right_state = engine.get_reader().get_region_state(right)
			if left_state.infrastructure_index == right_state.infrastructure_index:
				return left < right
			return left_state.infrastructure_index < right_state.infrastructure_index)
	for id in candidates:
		if not engine.get_active_investment(id).is_empty():
			continue
		var state = engine.get_reader().get_region_state(id)
		if state.infrastructure_index + SMALL_GAIN > 100:
			continue
		var command := {"type": "start_infrastructure_investment",
			"region_id": id, "scale": "SMALL"}
		var quote: Dictionary = engine.quote_infrastructure_investment(command)
		if not quote.get("available", false):
			if quote.get("reason", "") == "insufficient_funds":
				break
			continue
		var result: Dictionary = engine.execute_command(command)
		_check(result.get("success", false),
			"strategy %s starts a quoted SMALL order in %s" % [strategy, id])
		if result.get("success", false):
			stats.orders_started += 1
			stats.construction_cost_pln += SMALL_COST_PLN
			stats.order_start_days.append(stats.last_elapsed_day)


func _portfolio_snapshot(engine, stats: Dictionary) -> Dictionary:
	var reader = engine.get_reader()
	var total_population := 0
	var total_capacity := 0
	var min_population := 9223372036854775807
	var max_population := 0
	var min_index := 101
	var max_index := -1
	var active_orders := 0
	var report_ids := {}
	var reports: Array[Dictionary] = engine.get_investment_completion_reports()
	for report in reports:
		var id: String = report.get("order_id", "")
		if report_ids.has(id):
			stats.duplicate_reports += 1
		report_ids[id] = true
	for id in _region_ids:
		var state = reader.get_region_state(id)
		var population: int = state.population.total_population if state.population != null else 0
		var demography: Dictionary = reader.get_region_demography(id)
		total_population += population
		total_capacity += int(demography.get("housing_capacity_people", population))
		min_population = mini(min_population, population)
		max_population = maxi(max_population, population)
		min_index = mini(min_index, state.infrastructure_index)
		max_index = maxi(max_index, state.infrastructure_index)
		var order: Dictionary = engine.get_active_investment(id)
		if not order.is_empty():
			active_orders += 1
	var signal_keys := {}
	var signals: Array[Dictionary] = engine.get_regional_problem_signals()
	for signal_row in signals:
		var key := "%s|%s" % [signal_row.get("signal_type", ""), signal_row.get("region_id", "")]
		if signal_keys.has(key):
			stats.duplicate_signals += 1
		signal_keys[key] = true
	return {"final_date": engine.get_current_date(),
		"final_balance_pln": reader.get_investment_budget(COUNTRY_ID),
		"population_people": total_population,
		"population_min_people": min_population,
		"population_max_people": max_population,
		"population_range_people": max_population - min_population,
		"housing_capacity_people": total_capacity,
		"free_housing_people": maxi(0, total_capacity - total_population),
		"infrastructure_min": min_index,
		"infrastructure_max": max_index,
		"infrastructure_range": max_index - min_index,
		"daily_production_at_end_pln": engine.get_country_economy(COUNTRY_ID).get("daily_production_pln", 0),
		"daily_investment_pool_at_end_pln": engine.get_country_economy(COUNTRY_ID).get("daily_investment_contribution_pln", 0),
		"active_orders": active_orders,
		"max_active_orders_per_region": stats.max_active_orders_per_region,
		"peak_concurrent_orders": stats.peak_concurrent_orders,
		"report_count": reports.size(),
		"signal_count_at_end": signals.size(),
		"signal_keys_are_unique": stats.duplicate_signals == 0,
		"duplicate_reports": stats.duplicate_reports}


func _record_regional_migration(summary: Dictionary, stats: Dictionary) -> void:
	var migration: Dictionary = summary.get("migration", {})
	var regions: Dictionary = migration.get("regions", {})
	for row in regions.values():
		if row is Dictionary:
			stats.gross_regional_inflows_people += int(row.get("incoming_people", 0))
			stats.gross_regional_outflows_people += int(row.get("outgoing_people", 0))


func _start_order(engine, region_id: String, scale: String, stats: Dictionary) -> void:
	var command := {
		"type": "start_infrastructure_investment",
		"region_id": region_id,
		"scale": scale}
	var quote: Dictionary = engine.quote_infrastructure_investment(command)
	var result: Dictionary = engine.execute_command(command)
	_check(result.get("success", false), "start %s investment in %s" % [scale, region_id])
	if result.get("success", false):
		stats.orders_started += 1
		stats.construction_cost_pln += int(quote.get("cost_pln", 0))
		stats.order_start_days.append(stats.last_elapsed_day)


func _step_and_collect(engine, stats: Dictionary) -> void:
	var date_before: String = engine.get_current_date()
	var economy: Dictionary = engine.get_country_economy(COUNTRY_ID)
	var daily_income: int = int(economy.get("daily_investment_contribution_pln", 0))
	var daily_production: int = int(economy.get("daily_production_pln", 0))
	var daily_maintenance: int = _daily_maintenance_due(engine)
	var budget_before: int = int(engine.get_investment_budget(COUNTRY_ID))
	var maintenance_paid: int = mini(daily_maintenance, budget_before + daily_income)
	stats.investment_income_pln += daily_income
	stats.production_pln += daily_production
	stats.maintenance_due_pln += daily_maintenance
	stats.maintenance_paid_pln += maintenance_paid
	stats.maintenance_unpaid_pln += daily_maintenance - maintenance_paid
	var result: Dictionary = engine.step()
	_check(result.get("success", false), "daily step succeeds on %s" % date_before)
	var reports_after: Array[Dictionary] = engine.get_investment_completion_reports()
	stats.orders_completed += reports_after.size() - stats.orders_completed
	var expected_balance: int = budget_before + daily_income - maintenance_paid
	_check(engine.get_investment_budget(COUNTRY_ID) == expected_balance,
		"daily balance reconciles on %s" % date_before)
	_check(engine.get_investment_budget(COUNTRY_ID) >= 0,
		"daily investment pool never becomes negative")
	stats.last_elapsed_day += 1
	if date_before.substr(0, 7) != engine.get_current_date().substr(0, 7):
		_record_month_close(engine, stats)


func _record_month_close(engine, stats: Dictionary) -> void:
	var reader = engine.get_reader()
	var finances: Dictionary = reader.get_last_month_finances(COUNTRY_ID)
	var expected_finance_net: int = int(finances.get("investment_income_pln", 0)) \
		+ int(finances.get("investment_refunds_pln", 0)) \
		- int(finances.get("investment_expenses_pln", 0)) \
		- int(finances.get("infrastructure_maintenance_paid_pln", 0))
	var close_check: bool = int(finances.get("opening_balance_pln", 0)) \
		+ int(finances.get("net_change_pln", 0)) == int(finances.get("closing_balance_pln", 0))
	_check(close_check, "monthly opening plus net equals closing balance")
	_check(expected_finance_net == int(finances.get("net_change_pln", 0)),
		"monthly net equals pool income/refunds minus build and paid upkeep")
	stats.closed_months += 1
	stats.monthly_finance_checks += 1
	var summary: Dictionary = reader.get_last_month_summary()
	stats.monthly_summaries.append(summary)
	if summary.has("migration"):
		_record_regional_migration(summary, stats)


func _daily_maintenance_due(engine) -> int:
	var total := 0
	for id in _region_ids:
		var state = engine.get_reader().get_region_state(id)
		var daily: Dictionary = MaintenanceConfig.daily_cost(state.infrastructure_index,
			MaintenanceConfig.defaults())
		if daily.get("success", false):
			total += int(daily.amount_pln)
	return total


func _new_run_stats() -> Dictionary:
	return {"strategy": "", "scale": "", "expected_order_count": 0,
		"orders_started": 0, "orders_completed": 0,
		"construction_cost_pln": 0, "investment_income_pln": 0,
		"production_pln": 0, "maintenance_due_pln": 0,
		"maintenance_paid_pln": 0, "maintenance_unpaid_pln": 0,
		"gross_regional_inflows_people": 0, "gross_regional_outflows_people": 0,
		"duplicate_reports": 0, "duplicate_signals": 0,
		"closed_months": 0, "monthly_finance_checks": 0,
		"monthly_summaries": [], "completion_dates": [],
		"completion_order_ids": [], "order_start_days": [],
		"idle_days": 0, "last_elapsed_day": 0,
		"peak_concurrent_orders": 0, "max_active_orders_per_region": 0}


func _report_run_stats(stats: Dictionary) -> Dictionary:
	return {"scale": stats.scale,
		"orders_started": stats.orders_started,
		"orders_completed": stats.completion_dates.size(),
		"completion_dates": stats.completion_dates,
		"first_effect_day": stats.first_effect_day,
		"ending_infrastructure": stats.final_infrastructure_index,
		"construction_cost_pln": stats.construction_cost_pln,
		"investment_pool_income_pln": stats.investment_income_pln,
		"modelled_production_pln": stats.production_pln,
		"maintenance_paid_pln": stats.maintenance_paid_pln,
		"maintenance_unpaid_pln": stats.maintenance_unpaid_pln,
		"ending_balance_pln": stats.final_balance_pln,
		"elapsed_days": stats.last_elapsed_day}


func _test_portfolios(no_investment: Dictionary, concentrated: Dictionary,
		equalized: Dictionary) -> void:
	_check(no_investment.report.closed_month_count == 24
		and concentrated.report.closed_month_count == 24
		and equalized.report.closed_month_count == 24,
		"all A/B/C runs evaluate exactly 24 closed calendar months")
	_check(no_investment.report.orders_started == 0,
		"A is an untouched no-investment control")
	_check(concentrated.report.orders_started > 0 and equalized.report.orders_started > 0,
		"B and C start investments within the same initial pool")
	_check(no_investment.report.infrastructure_range == 0
		and equalized.report.infrastructure_range <= concentrated.report.infrastructure_range,
		"C's weakest-region policy is at least as even as concentrated B")
	_check(concentrated.report.peak_concurrent_orders == 1
		and equalized.report.peak_concurrent_orders > concentrated.report.peak_concurrent_orders,
		"the regional one-order limit constrains B while C can build across regions in parallel")
	_check(concentrated.report.final_balance_pln >= 0
		and equalized.report.final_balance_pln >= 0,
		"each two-year strategy keeps a non-negative investment-pool balance")
	for scenario in [no_investment, concentrated, equalized]:
		print("ISSUE112_PORTFOLIO %s" % JSON.stringify(scenario.report))


func _population_total() -> int:
	var total := 0
	for value in _population.values():
		total += int(value)
	return total
