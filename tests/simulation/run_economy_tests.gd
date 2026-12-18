extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Calculator = preload("res://scripts/simulation/regional_economy_calculator.gd")
const Config = preload("res://scripts/simulation/economy_config.gd")
const ViewModel = preload("res://scripts/ui/region_info_view_model.gd")

var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", label)


func fixture(population: Variant, start_date := "2025-01-01") -> Dictionary:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	catalog.add_region(Region.new("R", "Region", "PL", "PL", 1, "01",
		Geometry.new("fixture", "R", "EPSG:2180", "2025-01-01")))
	if population != null:
		catalog.add_population_snapshot(Snapshot.new("R", population, "fixture", "2024-12-31", true))
	var engine := SimulationEngine.new()
	var error := engine.initialize(catalog, {"scenario_id": "test", "country_id": "PL",
		"start_date": start_date, "admin_level": 1, "infrastructure_index": 25,
		"expected_region_count": 1})
	return {"engine": engine, "error": error, "catalog": catalog}


func _initialize() -> void:
	var base := Calculator.calculate(1_000_000, 25)
	check(base.success and base.employed_people == 450_000, "employment reference")
	check(base.daily_production_pln == 90_000_000 and base.daily_tax_revenue_pln == 9_000_000 \
		and base.daily_investment_contribution_pln == 90_000, "reference production, tax and investment")
	check(Calculator.calculate(1_000_000, 0).daily_production_pln == 78_750_000, "infrastructure 0")
	check(Calculator.calculate(1_000_000, 50).daily_production_pln == 101_250_000, "infrastructure 50")
	check(Calculator.calculate(1_000_000, 100).daily_production_pln == 123_750_000, "infrastructure 100")
	check(Calculator.calculate(0, 25).complete and Calculator.calculate(0, 25).employed_people == 0,
		"zero population is known zero")
	check(not Calculator.calculate(null, 25).complete, "missing population remains incomplete")
	var zero_fixture := fixture(0)
	var zero_view := ViewModel.new(zero_fixture.catalog, "R", zero_fixture.engine.get_reader())
	check(zero_view.has_population and zero_view.economy_text.contains("Pracujący: 0"),
		"known zero population is presented as zero")
	var missing_fixture := fixture(null)
	var missing_view := ViewModel.new(missing_fixture.catalog, "R", missing_fixture.engine.get_reader())
	check(not missing_view.has_population and missing_view.economy_text.ends_with("Brak danych"),
		"unknown population is presented as missing data")
	check(not Calculator.calculate(9223372036854775807, 25).success, "intermediate overflow rejected")
	var invalid_config := Config.defaults()
	invalid_config.erase("effective_tax_rate_bps")
	check(not Config.is_valid(invalid_config), "missing economic field rejected")
	invalid_config = Config.defaults()
	invalid_config.investment_allocation_bps = 10_001
	check(not Config.is_valid(invalid_config), "out of range economic field rejected")
	for bonus in [399, 400, 401]:
		var baseline_25 := Config.defaults()
		baseline_25.infrastructure_baseline = 25
		baseline_25.infrastructure_bonus_per_point_bps = bonus
		check(Config.is_valid(baseline_25) == (bonus == 399), "baseline 25 bonus %d productivity validation" % bonus)
		if bonus == 399:
			var low_productivity := Calculator.calculate(1_000_000, 0, baseline_25)
			check(low_productivity.success and low_productivity.productivity_multiplier_bps == 25,
				"baseline 25 bonus 399 remains positive at infrastructure zero")
	for pair in [[0, 399, true], [0, 400, true], [0, 401, true],
		[50, 199, true], [50, 200, false], [50, 201, false],
		[100, 99, true], [100, 100, false], [100, 101, false]]:
		var candidate := Config.defaults()
		candidate.infrastructure_baseline = pair[0]
		candidate.infrastructure_bonus_per_point_bps = pair[1]
		check(Config.is_valid(candidate) == pair[2], "baseline %d bonus %d productivity validation" % [pair[0], pair[1]])
	var invalid_productivity := Config.defaults()
	invalid_productivity.infrastructure_bonus_per_point_bps = 400
	check(not Calculator.calculate(100, 0, invalid_productivity).success,
		"calculator rejects non-positive productivity before division")
	var created := fixture(1_000_000)
	var engine = created.engine
	check(created.error == OK, "engine initializes with economy")
	for day in 31:
		check(engine.step().success, "daily step %d" % day)
	check(engine.get_investment_budget("PL") == 5_002_790_000, "31 daily incomes credited")
	var last: Dictionary = engine.get_last_month_finances("PL")
	check(last.days == 31 and last.investment_income_pln == 2_790_000, "monthly ledger reports real days and income")
	check(last.opening_balance_pln + last.net_change_pln == last.closing_balance_pln, "monthly balance equation")
	var no_data := fixture(null)
	check(no_data.error == OK and no_data.engine.get_country_economy("PL").unknown_regions == 1,
		"missing population does not block scenario")
	check(no_data.engine.step().success and no_data.engine.get_investment_budget("PL") == 5_000_000_000,
		"unknown population produces no fictional income")
	var missing_forecast: Dictionary = no_data.engine.get_reader().get_country_finances("PL")
	check(missing_forecast.forecast_success and not missing_forecast.forecast_complete
		and missing_forecast.known_regions == 0 and missing_forecast.unknown_regions == 1,
		"finance reader reports unavailable regional forecast without hiding balance")
	var no_data_finance: Dictionary = no_data.engine.get_reader().get_current_month_finances("PL")
	check(not no_data_finance.complete, "country month marks incomplete regional coverage")
	for i in 30:
		no_data.engine.step()
	check(not no_data.engine.get_last_month_finances("PL").complete,
		"last month summary retains incomplete coverage")
	var mutable_read: Dictionary = engine.get_reader().get_region_economy("R")
	mutable_read.daily_production_pln = 0
	var finance_read: Dictionary = engine.get_reader().get_country_finances("PL")
	finance_read.investment_budget_pln = 0
	var month_read: Dictionary = engine.get_reader().get_current_month_finances("PL")
	month_read.investment_income_pln = 0
	check(engine.get_reader().get_region_economy("R").daily_production_pln == 90_000_000 \
		and engine.get_investment_budget("PL") == 5_002_790_000 \
		and engine.get_reader().get_current_month_finances("PL").investment_income_pln == 0,
		"reader dictionaries are safe copies")
	var invest_fixture := fixture(1_000_000, "2025-01-02")
	var invest_engine = invest_fixture.engine
	var economy_before: Dictionary = invest_engine.get_region_economy("R")
	var invest_command := {"type": "start_infrastructure_investment", "region_id": "R", "scale": "SMALL"}
	var quote: Dictionary = invest_engine.quote_infrastructure_investment(invest_command)
	check(quote.production_delta_pln == 900_000 and quote.tax_delta_pln == 90_000 \
		and quote.investment_delta_pln == 900, "investment quote uses calculator forecast")
	check(invest_engine.execute_command(invest_command).success \
		and invest_engine.get_investment_budget("PL") == 4_950_000_000 \
		and invest_engine.get_current_month_finances("PL").investment_expenses_pln == 50_000_000,
		"investment expense charged once at approval")
	for i in 30:
		var completion: Dictionary = invest_engine.step()
		if i == 29:
			check(completion.month_closed and completion.current_date == "2025-02-01",
				"investment completion coincides with month boundary")
	var after_economy: Dictionary = invest_engine.get_region_economy("R")
	check(after_economy.infrastructure_index == 27 and after_economy.daily_production_pln == 90_900_000,
		"completion changes economy from next day")
	check(after_economy.daily_production_pln - economy_before.daily_production_pln == quote.production_delta_pln \
		and after_economy.daily_tax_revenue_pln - economy_before.daily_tax_revenue_pln == quote.tax_delta_pln \
		and after_economy.daily_investment_contribution_pln - economy_before.daily_investment_contribution_pln == quote.investment_delta_pln,
		"investment forecast matches realized daily effect")
	var last_month: Dictionary = invest_engine.get_last_month_finances("PL")
	check(last_month.days == 30 and last_month.investment_expenses_pln == 50_000_000 \
		and last_month.complete and last_month.opening_balance_pln + last_month.net_change_pln == last_month.closing_balance_pln,
		"month boundary ledger includes expense and reconciles")
	var report_case: SimulationEngine = fixture(100_000, "2025-01-02").engine
	var country_before: Dictionary = report_case.get_country_finances("PL")
	check(report_case.execute_command(invest_command).success, "start reference report investment")
	for i in 30:
		report_case.step()
	var country_after: Dictionary = report_case.get_country_finances("PL")
	check(country_after.daily_investment_forecast_pln - country_before.daily_investment_forecast_pln == 90,
		"country forecast matches report impact of 90 PLN/day after month close")
	var leap: SimulationEngine = fixture(0, "2024-02-28").engine
	check(leap.step().current_date == "2024-02-29", "leap day transition")
	var leap_close: Dictionary = leap.step()
	check(leap_close.month_closed and leap_close.month_summary.days == 2, "leap February closes with actual elapsed days")
	var new_year: SimulationEngine = fixture(0, "2024-12-31").engine
	var year_result: Dictionary = new_year.step()
	check(year_result.year_closed and year_result.current_date == "2025-01-01", "year boundary closes deterministically")
	var near_limit := fixture(1_000_000)
	near_limit.engine._budget = 9223372036854775807
	near_limit.engine._month_finances.closing_balance_pln = near_limit.engine._budget
	near_limit.engine._month_finances.opening_balance_pln = near_limit.engine._budget
	var unchanged_date: String = near_limit.engine.get_current_date()
	check(not near_limit.engine.step().success and near_limit.engine.get_current_date() == unchanged_date,
		"failed step is atomic on budget overflow")
	var monthly_overflow := fixture(9_000_000_000_000_000)
	for i in 11:
		check(monthly_overflow.engine.step().success, "large but valid monthly accumulation")
	var before_overflow := [monthly_overflow.engine.get_current_date(), monthly_overflow.engine.get_step_index(),
		monthly_overflow.engine.get_investment_budget("PL"), monthly_overflow.engine.get_reader().get_region_state("R")]
	check(not monthly_overflow.engine.step().success, "monthly accumulator overflow rejected")
	check(before_overflow == [monthly_overflow.engine.get_current_date(), monthly_overflow.engine.get_step_index(),
		monthly_overflow.engine.get_investment_budget("PL"), monthly_overflow.engine.get_reader().get_region_state("R")],
		"monthly overflow leaves complete state untouched")
	print("Economy tests: %d failures" % failures)
	quit(1 if failures else 0)
