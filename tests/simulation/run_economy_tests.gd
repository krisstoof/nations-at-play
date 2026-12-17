extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const Engine = preload("res://scripts/simulation/simulation_engine.gd")
const Calculator = preload("res://scripts/simulation/regional_economy_calculator.gd")
const Config = preload("res://scripts/simulation/economy_config.gd")

var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", label)


func fixture(population: Variant, start_date := "2025-01-01"):
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	catalog.add_region(Region.new("R", "Region", "PL", "PL", 1, "01",
		Geometry.new("fixture", "R", "EPSG:2180", "2025-01-01")))
	if population != null:
		catalog.add_population_snapshot(Snapshot.new("R", population, "fixture", "2024-12-31", true))
	var engine := Engine.new()
	var error := engine.initialize(catalog, {"scenario_id": "test", "country_id": "PL",
		"start_date": start_date, "admin_level": 1, "infrastructure_index": 25,
		"expected_region_count": 1})
	return {"engine": engine, "error": error}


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
	check(not Calculator.calculate(9223372036854775807, 25).success, "intermediate overflow rejected")
	var invalid_config := Config.defaults()
	invalid_config.erase("effective_tax_rate_bps")
	check(not Config.is_valid(invalid_config), "missing economic field rejected")
	invalid_config = Config.defaults()
	invalid_config.investment_allocation_bps = 10_001
	check(not Config.is_valid(invalid_config), "out of range economic field rejected")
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
