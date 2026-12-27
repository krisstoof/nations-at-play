extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const PopulationState = preload("res://scripts/domain/population/population_state.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const InvestmentReport = preload("res://scripts/domain/world/investment_completion_report.gd")
const Attractiveness = preload("res://scripts/simulation/regional_attractiveness_calculator.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")

const REGISTRY_PATH := "res://docs/data/PL_ADM1_REGISTRY.csv"
const POPULATION_PATH := "res://docs/data/PL_ADM1_POPULATION_2024.csv"
const COUNTRY_ID := "PL"
const SCENARIO_ID := "poland-project-effects-105"
const START_DATE := "2025-01-01"
const MONTHS_AFTER_COMPLETION := 12

var _regions: Dictionary = {}
var _population: Dictionary = {}
var _region_ids: Array[String] = []
var _warmia_id := ""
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
	_check(InvestmentConfig.is_valid(), "project type catalog validates")
	_load_reference_data()
	if _region_ids.size() != 16 or _population.size() != 16 or _warmia_id.is_empty():
		printerr("FAIL: expected the tracked 16-region Poland scenario")
		quit(1)
		return
	var control = _make_engine()
	var treatment = _make_engine()
	if not control.is_initialized() or not treatment.is_initialized():
		quit(1)
		return
	var before := _observe(treatment)
	var quote: Dictionary = treatment.quote_infrastructure_investment({
		"type": "start_infrastructure_investment", "region_id": _warmia_id,
		"scale": "SMALL"})
	_check(quote.get("available", false), "Poland campaign can quote one SMALL Warmia transport project")
	var started: Dictionary = treatment.execute_command({"type": "start_infrastructure_investment",
		"region_id": _warmia_id, "scale": "SMALL"})
	_check(started.get("success", false), "Poland campaign starts only the Warmia transport project")
	var completion := {}
	var monthly_observations: Array[Dictionary] = []
	var control_monthly_observations: Array[Dictionary] = []
	var completion_report_count := 0
	for _day in 420:
		var control_step: Dictionary = control.step()
		var treatment_step: Dictionary = treatment.step()
		_check(control_step.get("success", false) and treatment_step.get("success", false),
			"both controlled Poland campaigns complete every day")
		if treatment.get_investment_completion_reports().size() == 1 and completion.is_empty():
			completion = _observe(treatment)
			completion_report_count = treatment.get_investment_completion_reports().size()
		if control_step.get("month_closed", false) or treatment_step.get("month_closed", false):
			_check(control_step.get("month_closed", false) == treatment_step.get("month_closed", false),
				"control and Warmia campaigns close the same calendar month")
			if control_step.get("month_closed", false) and not completion.is_empty():
				monthly_observations.append(_observe_month(treatment))
				control_monthly_observations.append(_observe_month(control))
			if monthly_observations.size() == MONTHS_AFTER_COMPLETION:
				break
	_check(not completion.is_empty(), "Warmia project produces one durable completion report")
	_check(completion_report_count == 1, "project completion is observed exactly once")
	_check(monthly_observations.size() == MONTHS_AFTER_COMPLETION,
		"capture twelve monthly closes after project completion")
	_check(treatment.get_investment_completion_reports().size() == 1,
		"twelve monthly closes do not reapply the completed project")
	_check(control.get_investment_completion_reports().is_empty(),
		"the comparison campaign has no investment completion")
	_check(control.get_reader().aggregate_population(COUNTRY_ID).subtotal
		== treatment.get_reader().aggregate_population(COUNTRY_ID).subtotal,
		"country population remains conserved in both parallel campaigns")
	_run_project_type_effect_checks()
	_run_project_save_checks()
	var baseline := {"scenario_id": SCENARIO_ID, "start_date": START_DATE,
		"investment_region_id": _warmia_id, "before": before,
		"at_completion": completion, "without_investment_months": control_monthly_observations,
		"with_transport_months": monthly_observations}
	print("ISSUE105_POLAND_BASELINE ", JSON.stringify(baseline))
	print("REGIONAL_PROJECT_EFFECT_CHECKS %d" % _checks)
	print("REGIONAL_PROJECT_EFFECT_ERRORS %d" % _failures)
	quit(0 if _failures == 0 else 1)


func _load_reference_data() -> void:
	var registry_text := FileAccess.get_file_as_string(REGISTRY_PATH)
	var population_text := FileAccess.get_file_as_string(POPULATION_PATH)
	_check(not registry_text.is_empty(), "read tracked Poland region registry")
	_check(not population_text.is_empty(), "read tracked dated Poland population snapshot")
	for line in registry_text.split("\n", false).slice(1):
		var columns: PackedStringArray = line.strip_edges().split(",")
		if columns.size() < 3:
			continue
		_regions[columns[0]] = {"teryt_code": columns[1], "name": columns[2]}
		if columns[2] == "warmińsko-mazurskie":
			_warmia_id = columns[0]
	for line in population_text.split("\n", false).slice(1):
		var columns: PackedStringArray = line.strip_edges().split(",")
		if columns.size() >= 3 and columns[2].is_valid_int():
			_population[columns[0]] = columns[2].to_int()
	_region_ids.assign(_regions.keys())
	_region_ids.sort()
	_check(_warmia_id == "PL-ADM1-28", "resolve warmińsko-mazurskie from tracked registry")
	_check(_population.values().reduce(func(total: int, value: int) -> int: return total + value, 0)
		== 37_489_087, "tracked 2024-12-31 Poland population sums to 37,489,087 people")


func _make_engine(unknown_region_id: String = "", zero_population_region_id: String = "",
		housing_capacity_overrides: Dictionary = {}):
	var catalog = Catalog.new()
	_check(catalog.add_country(Country.new(COUNTRY_ID, "Polska", "PL")) == OK,
		"register Poland in the controlled campaign")
	for id in _region_ids:
		var row: Dictionary = _regions[id]
		var geometry := Geometry.new("issue-105-poland-fixture", id, "EPSG:2180", START_DATE)
		var definition := Region.new(id, row.name, COUNTRY_ID, COUNTRY_ID, 1,
			row.teryt_code, geometry)
		_check(catalog.add_region(definition) == OK, "register %s" % id)
		if id == unknown_region_id:
			continue
		var population_value: int = 0 if id == zero_population_region_id else _population[id]
		var snapshot := PopulationSnapshot.new(id, population_value, "GUS-2024",
			"2024-12-31", false, "GUS, Rocznik Demograficzny 2025")
		_check(catalog.add_population_snapshot(snapshot) == OK,
			"register dated population for %s" % id)
	var engine = SimulationEngine.new()
	var error: Error = engine.initialize(catalog, {"scenario_id": SCENARIO_ID,
		"country_id": COUNTRY_ID, "start_date": START_DATE, "admin_level": 1,
		"infrastructure_index": 25, "housing_capacity_overrides": housing_capacity_overrides,
		"expected_region_count": 16})
	_check(error == OK, "initialize the controlled Poland campaign: %s" % error_string(error))
	return engine


func _run_project_type_effect_checks() -> void:
	var engine = _make_engine()
	if not engine.is_initialized():
		return
	var transport_id: String = _region_ids[0]
	var economic_id: String = _region_ids[1]
	var housing_id: String = _region_ids[2]
	var transport_quote: Dictionary = engine.quote_infrastructure_investment({
		"type": "start_infrastructure_investment", "region_id": transport_id,
		"investment_type_id": "TRANSPORT", "scale": "LARGE"})
	var economic_quote: Dictionary = engine.quote_infrastructure_investment({
		"type": "start_infrastructure_investment", "region_id": economic_id,
		"investment_type_id": "ECONOMIC_SITE", "scale": "LARGE"})
	var housing_quote: Dictionary = engine.quote_infrastructure_investment({
		"type": "start_infrastructure_investment", "region_id": housing_id,
		"investment_type_id": "HOUSING", "scale": "LARGE"})
	_check(transport_quote.get("available", false)
		and transport_quote.get("infrastructure_gain") == 10
		and transport_quote.get("daily_maintenance_delta_pln") == 10_000,
		"large transport retains its +10 infrastructure and +10,000 PLN/day upkeep")
	_check(economic_quote.get("available", false)
		and economic_quote.get("employment_bonus_bps") == 100
		and economic_quote.get("employment_delta_people", 0) > 0,
		"large economic site raises the employment bonus and modelled employment")
	_check(housing_quote.get("available", false)
		and housing_quote.get("housing_capacity_people") == 5_000
		and housing_quote.get("predicted_housing_capacity_people")
			== housing_quote.get("current_housing_capacity_people") + 5_000,
		"large housing project adds 5,000 resident capacity without changing population")
	var transport_attractiveness := Attractiveness.calculate(35, 0)
	var economic_attractiveness := Attractiveness.calculate(25, 100)
	_check(transport_attractiveness.success and economic_attractiveness.success
		and transport_attractiveness.attractiveness_score == 17
		and economic_attractiveness.attractiveness_score == 17,
		"a +10 transport effect and +100 basis point employment bonus tie at attractiveness 17")
	for project in [
		{"region_id": transport_id, "type_id": "TRANSPORT"},
		{"region_id": economic_id, "type_id": "ECONOMIC_SITE"},
		{"region_id": housing_id, "type_id": "HOUSING"}]:
		var started: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": project.region_id, "investment_type_id": project.type_id,
			"scale": "SMALL"})
		_check(started.get("success", false), "%s small project starts" % project.type_id)
	for _day in 30:
		var result: Dictionary = engine.step()
		_check(result.get("success", false), "all three project types progress through completion")
	var reports: Array[Dictionary] = engine.get_investment_completion_reports()
	_check(reports.size() == 3, "all three project types produce one completion report")
	var transport_report := _report_for_region(reports, transport_id)
	var economic_report := _report_for_region(reports, economic_id)
	var housing_report := _report_for_region(reports, housing_id)
	_check(transport_report.get("infrastructure_after") == transport_report.get("infrastructure_before") + 2
		and transport_report.get("employment_bonus_after_bps") == 0
		and transport_report.get("maintenance_cost_after_pln")
			- transport_report.get("maintenance_cost_before_pln") == 2_000,
		"transport completion applies infrastructure and upkeep once")
	_check(economic_report.get("employment_bonus_after_bps") == 25
		and economic_report.get("employment_bonus_before_bps") == 0
		and economic_report.economy_after.employed_people > economic_report.economy_before.employed_people,
		"economic site completion updates the employment model and report")
	var high_rate_report: Dictionary = economic_report.duplicate(true)
	high_rate_report.economy_before.employment_rate_bps = 10_000
	high_rate_report.economy_after.employment_rate_bps = 10_100
	high_rate_report.economy_before.employed_people = high_rate_report.population_people
	high_rate_report.economy_after.employed_people = high_rate_report.population_people
	_check(InvestmentReport.is_valid(high_rate_report),
		"completion report accepts employment rates from the valid custom economy range")
	_check(housing_report.get("housing_capacity_after_people")
		== housing_report.get("housing_capacity_before_people") + 500
		and housing_report.get("population_people") == _population[housing_id],
		"housing completion changes capacity while preserving residents")
	_check(engine.get_reader().get_region_attractiveness(transport_id)
		== engine.get_reader().get_region_attractiveness(economic_id)
		and engine.get_reader().get_region_attractiveness(housing_id) == 12,
		"completed transport and economic projects tie in attraction while housing leaves it unchanged")
	_check(engine.get_reader().aggregate_population(COUNTRY_ID).subtotal == 37_489_087,
		"all project effects preserve the 16-region country population total")
	var unknown = _make_engine(_region_ids[0])
	var unknown_quote: Dictionary = unknown.quote_infrastructure_investment({
		"type": "start_infrastructure_investment", "region_id": _region_ids[0],
		"investment_type_id": "HOUSING", "scale": "SMALL"})
	_check(not unknown_quote.get("available", false)
		and unknown_quote.get("reason") == "housing_capacity_unknown",
		"unknown housing capacity is not treated as zero")
	var zero_population = _make_engine("", _region_ids[0])
	var zero_quote: Dictionary = zero_population.quote_infrastructure_investment({
		"type": "start_infrastructure_investment", "region_id": _region_ids[0],
		"investment_type_id": "ECONOMIC_SITE", "scale": "SMALL"})
	_check(zero_quote.get("available", false) and zero_quote.get("employment_delta_people") == 0,
		"zero population accepts the bounded bonus without inventing employed residents")
	var reserved_workforce = _make_engine()
	var reserved_region_id: String = _region_ids[3]
	var reserved_state = reserved_workforce._world.get_region_state(reserved_region_id)
	var known_population := PopulationState.new(reserved_state.population.total_population,
		300, 250, true)
	_check(reserved_workforce._world.replace_region_state(RegionState.new(reserved_region_id,
		reserved_state.territorial_control, reserved_state.infrastructure_index, known_population,
		reserved_state.active_order_ids, reserved_state.employment_bonus_bps)) == OK,
		"reserved workforce fixture retains only 50 available workers")
	var reserved_quote: Dictionary = reserved_workforce.quote_infrastructure_investment({
		"type": "start_infrastructure_investment", "region_id": reserved_region_id,
		"investment_type_id": "ECONOMIC_SITE", "scale": "SMALL"})
	_check(reserved_quote.get("available", false)
		and reserved_quote.get("employment_delta_people") == 0
		and reserved_quote.get("current_employed_people") == 50
		and reserved_quote.get("predicted_employed_people") == 50
		and reserved_quote.get("available_workforce_people") == 50
		and reserved_quote.get("production_delta_pln") == 0
		and reserved_quote.get("tax_delta_pln") == 0,
		"quote reports the actual 50-person workforce cap and zero modeled employment change")
	var no_workforce = _make_engine()
	var no_workforce_id: String = _region_ids[4]
	var no_workforce_state = no_workforce._world.get_region_state(no_workforce_id)
	var fully_reserved := PopulationState.new(no_workforce_state.population.total_population,
		300, 300, true)
	_check(no_workforce._world.replace_region_state(RegionState.new(no_workforce_id,
		no_workforce_state.territorial_control, no_workforce_state.infrastructure_index,
		fully_reserved, no_workforce_state.active_order_ids,
		no_workforce_state.employment_bonus_bps)) == OK,
		"fully reserved workforce fixture is valid")
	var no_workforce_order: Dictionary = no_workforce.execute_command({
		"type": "start_infrastructure_investment", "region_id": no_workforce_id,
		"investment_type_id": "ECONOMIC_SITE", "scale": "SMALL"})
	_check(no_workforce_order.get("success", false),
		"positive economic-site effect is accepted with zero available workforce")
	for _day in 30:
		var result: Dictionary = no_workforce.step()
		_check(result.get("success", false), "fully reserved workforce project advances")
	var no_workforce_report: Dictionary = _report_for_region(
		no_workforce.get_investment_completion_reports(), no_workforce_id)
	_check(no_workforce_report.get("employment_bonus_after_bps") == 25
		and no_workforce_report.economy_before.employed_people == 0
		and no_workforce_report.economy_after.employed_people == 0
		and no_workforce_report.get("attractiveness_after")
			> no_workforce_report.get("attractiveness_before"),
		"economic site raises attraction without exceeding zero available workers")
	var invalid_workforce_report: Dictionary = no_workforce_report.duplicate(true)
	invalid_workforce_report.economy_after.available_workforce_people = -1
	_check(not InvestmentReport.is_valid(invalid_workforce_report),
		"completion report rejects invalid available-workforce snapshots")
	var overflow = _make_engine("", "", {_region_ids[0]: 9_223_372_036_854_775_507})
	var overflow_quote: Dictionary = overflow.quote_infrastructure_investment({
		"type": "start_infrastructure_investment", "region_id": _region_ids[0],
		"investment_type_id": "HOUSING", "scale": "LARGE"})
	_check(not overflow_quote.get("available", false)
		and overflow_quote.get("reason") == "housing_capacity_overflow",
		"housing capacity addition rejects signed int64 overflow")


func _run_project_save_checks() -> void:
	for type_id in ["TRANSPORT", "ECONOMIC_SITE", "HOUSING"]:
		var uninterrupted = _make_engine()
		if not uninterrupted.is_initialized():
			continue
		var save_target_id: String = _region_ids[0]
		var save_start: Dictionary = uninterrupted.execute_command({
			"type": "start_infrastructure_investment", "region_id": save_target_id,
			"investment_type_id": type_id, "scale": "SMALL"})
		_check(save_start.get("success", false), "%s project starts before mid-order save" % type_id)
		for _day in 12:
			uninterrupted.step()
		var mid_order_state: Dictionary = uninterrupted.export_save_state()
		_check(mid_order_state.orders.size() == 1
			and mid_order_state.orders[0].get("investment_type_id") == type_id
			and mid_order_state.orders[0].get("investment_scale") == "SMALL",
			"%s type and scale are preserved by the active order contract" % type_id)
		var resumed = _make_engine()
		_check(resumed.restore_save_state(mid_order_state) == OK,
			"mid-order %s save restores into the same campaign" % type_id)
		for _day in 18:
			var uninterrupted_step: Dictionary = uninterrupted.step()
			var resumed_step: Dictionary = resumed.step()
			_check(uninterrupted_step.get("success", false) and resumed_step.get("success", false),
				"continuous and resumed %s orders finish their remaining days" % type_id)
		_check(uninterrupted.export_save_state() == resumed.export_save_state(),
			"continuous and save/reload %s campaigns agree after completion" % type_id)
		var resumed_reports: Array[Dictionary] = resumed.get_investment_completion_reports()
		var resumed_report: Dictionary = _report_for_region(resumed_reports, save_target_id)
		var matching_effect := false
		match type_id:
			"TRANSPORT":
				matching_effect = resumed_report.get("infrastructure_after") \
					== resumed_report.get("infrastructure_before") + 2
			"ECONOMIC_SITE":
				matching_effect = resumed_report.get("employment_bonus_after_bps") == 25
			"HOUSING":
				matching_effect = resumed_report.get("housing_capacity_after_people") \
					== resumed_report.get("housing_capacity_before_people") + 500
		_check(resumed_report.get("investment_type_id") == type_id
			and resumed_report.get("investment_scale") == "SMALL" and matching_effect,
			"%s save/reload report keeps the type, scale and actual completed effect" % type_id)
	var continuous = _make_engine()
	if not continuous.is_initialized():
		return
	var target_id: String = _region_ids[0]
	var started: Dictionary = continuous.execute_command({"type": "start_infrastructure_investment",
		"region_id": target_id, "investment_type_id": "HOUSING", "scale": "SMALL"})
	_check(started.get("success", false), "start a housing project for save/reload comparison")
	for _day in 12:
		continuous.step()
	var saved_mid_project: Dictionary = continuous.export_save_state()
	_check(saved_mid_project.orders.size() == 1
		and saved_mid_project.orders[0].get("housing_capacity_people") == 500,
		"active housing effect is stored in its project contract")
	var reloaded = _make_engine()
	var restore_error: Error = reloaded.restore_save_state(saved_mid_project)
	_check(restore_error == OK, "mid-project save restores into the same campaign")
	for _day in 18:
		var first_step: Dictionary = continuous.step()
		var second_step: Dictionary = reloaded.step()
		_check(first_step.get("success", false) and second_step.get("success", false),
			"continuous and reloaded housing projects complete their remaining days")
	_check(continuous.export_save_state() == reloaded.export_save_state(),
		"continuous and save/reload campaigns agree after project completion")
	var current_capacity: int = continuous.get_reader().get_region_housing(target_id).housing_capacity_people
	_check(current_capacity > _population[target_id],
		"the completed housing effect survives the save/reload comparison")
	var legacy_state: Dictionary = continuous.export_save_state()
	var expected_capacity: int = _population[target_id] + 1234
	for index in legacy_state.regions.size():
		var row: Dictionary = legacy_state.regions[index]
		row.erase("employment_bonus_bps")
		if row.region_id == target_id:
			row.housing_capacity_people = expected_capacity
	var legacy_target = _make_engine()
	_check(legacy_target.restore_save_state(legacy_state) == OK
		and legacy_target.get_reader().get_region_state(target_id).employment_bonus_bps == 0
		and legacy_target.get_reader().get_region_housing(target_id).housing_capacity_people == expected_capacity,
		"legacy regions default the bonus to zero and keep their saved housing capacity")
	var invalid_state: Dictionary = legacy_target.export_save_state()
	invalid_state.regions[0]["employment_bonus_bps"] = 1_001
	var before_invalid_restore: Dictionary = legacy_target.export_save_state()
	_check(legacy_target.restore_save_state(invalid_state) != OK
		and legacy_target.export_save_state() == before_invalid_restore,
		"invalid employment bonus rejects restore atomically")


func _report_for_region(reports: Array[Dictionary], region_id: String) -> Dictionary:
	for report in reports:
		if report.get("region_id") == region_id:
			return report
	return {}


func _observe(engine) -> Dictionary:
	var reader = engine.get_reader()
	var state = reader.get_region_state(_warmia_id)
	var housing: Dictionary = reader.get_region_housing(_warmia_id)
	var economy: Dictionary = reader.get_region_economy(_warmia_id)
	return {"date": engine.get_current_date(), "population_people": state.population.total_population,
		"infrastructure_index": state.infrastructure_index,
		"employment_bonus_bps": state.employment_bonus_bps,
		"housing_capacity_people": housing.get("housing_capacity_people"),
		"available_housing_people": housing.get("available_housing_people"),
		"attractiveness_score": reader.get_region_attractiveness(_warmia_id),
		"modelled_employed_people": economy.get("employed_people"),
		"employment_rate_bps": economy.get("employment_rate_bps"),
		"daily_production_pln": economy.get("daily_production_pln"),
		"daily_tax_revenue_pln": economy.get("daily_tax_revenue_pln"),
		"daily_investment_contribution_pln": economy.get("daily_investment_contribution_pln"),
		"country_balance_pln": engine.get_investment_budget(COUNTRY_ID)}


func _observe_month(engine) -> Dictionary:
	var reader = engine.get_reader()
	var summary: Dictionary = reader.get_last_month_summary()
	var migration: Dictionary = summary.get("migration", {}).get("regions", {}).get(_warmia_id, {})
	var observation := _observe(engine)
	observation.merge({"period_start_date": summary.get("period_start_date", ""),
		"period_end_date": summary.get("end_date", ""),
		"monthly_balance_delta_pln": summary.get("net_change_pln", 0),
		"monthly_population_opening": migration.get("opening_population"),
		"monthly_population_closing": migration.get("closing_population"),
		"monthly_net_migration": migration.get("net_migration"),
		"monthly_economic_net_migration": migration.get("economic_net_migration"),
		"monthly_spontaneous_net_migration": migration.get("spontaneous_net_migration")}, true)
	return observation
