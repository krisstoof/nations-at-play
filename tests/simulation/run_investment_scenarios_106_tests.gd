extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")

const REGISTRY_PATH := "res://docs/data/PL_ADM1_REGISTRY.csv"
const POPULATION_PATH := "res://docs/data/PL_ADM1_POPULATION_2024.csv"
const COUNTRY_ID := "PL"
const START_DATE := "2025-01-01"
const MONTHS_AFTER_D_COMPLETION := 12
const SCALE_ID := "SMALL"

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
	_load_reference_data()
	if _region_ids.size() != 16 or _population.size() != 16 or _warmia_id.is_empty():
		quit(1)
		return
	var capacity_override := {_warmia_id: _population[_warmia_id]}
	var engines: Dictionary = {}
	var scenarios: Dictionary = {}
	var construction_cost: Dictionary = {"A": 0, "B": 0, "C": 0, "D": 0}
	var maintenance_paid: Dictionary = {"A": 0, "B": 0, "C": 0, "D": 0}
	var completed_order_counts: Dictionary = {"A": 0, "B": 0, "C": 0, "D": 0}
	var housing_started := false
	for label in ["A", "B", "C", "D"]:
		var engine = _make_engine(capacity_override)
		if not engine.is_initialized():
			quit(1)
			return
		engines[label] = engine
		scenarios[label] = {"initial": _observe(engine), "orders": [], "completions": [], "monthly": []}
	_check(scenarios.A.initial == scenarios.B.initial
		and scenarios.A.initial == scenarios.C.initial
		and scenarios.A.initial == scenarios.D.initial,
		"all A-D campaigns start from the same controlled campaign state")
	_check(scenarios.A.initial.available_housing_people == 0,
		"controlled housing comparison begins at the modeled regional capacity limit")
	_start_campaign_order("B", "TRANSPORT", engines, scenarios, construction_cost)
	_start_campaign_order("C", "ECONOMIC_SITE", engines, scenarios, construction_cost)
	_start_campaign_order("D", "ECONOMIC_SITE", engines, scenarios, construction_cost)
	var run_complete := false
	for _day in 520:
		var maintenance_today: Dictionary = {}
		var all_month_closed := true
		for label in ["A", "B", "C", "D"]:
			var engine = engines[label]
			var finances: Dictionary = engine.get_country_finances(COUNTRY_ID)
			maintenance_today[label] = finances.get("daily_infrastructure_maintenance_pln", 0)
			var step: Dictionary = engine.step()
			_check(step.get("success", false), "%s campaign advances one shared calendar day" % label)
			all_month_closed = all_month_closed and step.get("month_closed", false)
		for label in ["A", "B", "C", "D"]:
			maintenance_paid[label] += int(maintenance_today[label])
		var d_completed_today := false
		for label in ["A", "B", "C", "D"]:
			var engine = engines[label]
			var reports: Array[Dictionary] = engine.get_investment_completion_reports()
			while completed_order_counts[label] < reports.size():
				var report: Dictionary = reports[completed_order_counts[label]]
				if label == "D" and str(report.get("investment_type_id", "")) == "HOUSING":
					d_completed_today = true
				var completion := {"completed_date": engine.get_current_date(),
					"investment_type_id": str(report.get("investment_type_id", "")),
					"investment_scale": str(report.get("investment_scale", "")),
					"construction_cost_pln": int(report.get("cost_pln", 0)),
					"state": _observe(engine)}
				scenarios[label].completions.append(completion)
				completed_order_counts[label] += 1
				if label == "D" and str(report.get("investment_type_id", "")) == "ECONOMIC_SITE":
					var before_housing_reports: int = reports.size()
					if before_housing_reports == 1 and not housing_started:
						_start_campaign_order("D", "HOUSING", engines, scenarios, construction_cost)
						housing_started = true
		if all_month_closed and completed_order_counts.D == 2 and not d_completed_today:
			for label in ["A", "B", "C", "D"]:
				var month: Dictionary = _observe_month(engines[label])
				month["construction_cost_pln"] = construction_cost[label]
				month["maintenance_cost_difference_vs_A_pln"] = maintenance_paid[label] - maintenance_paid.A
				month["total_investment_cost_difference_vs_A_pln"] = construction_cost[label] \
					+ maintenance_paid[label] - maintenance_paid.A
				scenarios[label].monthly.append(month)
			if scenarios.A.monthly.size() == MONTHS_AFTER_D_COMPLETION:
				run_complete = true
				break
	_check(run_complete, "capture twelve common monthly closes after D completes housing")
	_check(housing_started and completed_order_counts.D == 2,
		"D completes the economic site and then the housing project")
	_check(completed_order_counts.A == 0 and completed_order_counts.B == 1
		and completed_order_counts.C == 1,
		"A stays untouched, B completes transport, and C completes only economic sites")
	_check(scenarios.D.completions.size() == 2
		and scenarios.D.completions[0].investment_type_id == "ECONOMIC_SITE"
		and scenarios.D.completions[1].investment_type_id == "HOUSING",
		"D completion order is economic site followed by housing")
	_check(scenarios.D.completions.size() == 2
		and int(scenarios.D.completions[1].state.housing_capacity_people)
			== int(scenarios.D.initial.housing_capacity_people) + 500,
		"D housing completion adds exactly 500 modeled resident places")
	for region_id in _region_ids:
		if region_id != _warmia_id:
			_check(engines.B.get_active_investment(region_id).is_empty()
				and engines.C.get_active_investment(region_id).is_empty()
				and engines.D.get_active_investment(region_id).is_empty(),
			"the other 15 regions receive no project orders (%s)" % region_id)
	for label in ["A", "B", "C", "D"]:
		_check(scenarios[label].monthly.size() == MONTHS_AFTER_D_COMPLETION,
			"%s records all twelve common monthly observations" % label)
	if scenarios.A.monthly.size() == MONTHS_AFTER_D_COMPLETION:
		for index in MONTHS_AFTER_D_COMPLETION:
			var date: String = scenarios.A.monthly[index].period_end_date
			_check(scenarios.B.monthly[index].period_end_date == date
				and scenarios.C.monthly[index].period_end_date == date
				and scenarios.D.monthly[index].period_end_date == date,
				"A-D use the same observation date at monthly index %d" % index)
	var result := {"region_id": _warmia_id, "region_name": _regions[_warmia_id].name,
		"start_date": START_DATE, "population_source": "GUS snapshot dated 2024-12-31",
		"housing_capacity_method": "controlled synthetic capacity set equal to initial population in all four copies; initial free capacity is zero",
		"scale": SCALE_ID, "monthly_closes_after_D_housing_completion": MONTHS_AFTER_D_COMPLETION,
		"campaigns": scenarios}
	var output_path := "res://artifacts/pr-106-investment-dialog/investment-scenario-abcd.json"
	var output_dir := ProjectSettings.globalize_path("res://artifacts/pr-106-investment-dialog")
	_check(DirAccess.make_dir_recursive_absolute(output_dir) == OK,
		"create the #106 campaign comparison artifact directory")
	var output := FileAccess.open(output_path, FileAccess.WRITE)
	_check(output != null, "write the complete #106 A-D monthly comparison artifact")
	if output != null:
		output.store_string(JSON.stringify(result, "\t") + "\n")
	print("ISSUE106_CAMPAIGN_COMPARISON ", JSON.stringify(result))
	print("INVESTMENT_SCENARIOS_106_CHECKS %d" % _checks)
	print("INVESTMENT_SCENARIOS_106_ERRORS %d" % _failures)
	quit(0 if _failures == 0 else 1)


func _load_reference_data() -> void:
	var registry_text := FileAccess.get_file_as_string(REGISTRY_PATH)
	var population_text := FileAccess.get_file_as_string(POPULATION_PATH)
	for line in registry_text.split("\n", false).slice(1):
		var columns: PackedStringArray = line.strip_edges().split(",")
		if columns.size() >= 3:
			_regions[columns[0]] = {"teryt_code": columns[1], "name": columns[2]}
			if columns[2] == "warmińsko-mazurskie":
				_warmia_id = columns[0]
	for line in population_text.split("\n", false).slice(1):
		var columns: PackedStringArray = line.strip_edges().split(",")
		if columns.size() >= 3 and columns[2].is_valid_int():
			_population[columns[0]] = columns[2].to_int()
	_region_ids.assign(_regions.keys())
	_region_ids.sort()
	_check(not registry_text.is_empty() and not population_text.is_empty(),
		"load tracked Poland registry and dated population source files")
	_check(_warmia_id == "PL-ADM1-28" and _population.size() == 16,
		"resolve Warmia and all sixteen tracked Polish regions")


func _make_engine(housing_capacity_overrides: Dictionary):
	var catalog = Catalog.new()
	_check(catalog.add_country(Country.new(COUNTRY_ID, "Polska", "PL")) == OK,
		"register Poland in the A-D campaign fixture")
	for region_id in _region_ids:
		var row: Dictionary = _regions[region_id]
		var geometry := Geometry.new("issue-106-campaign-comparison", region_id, "EPSG:2180", START_DATE)
		var definition := Region.new(region_id, row.name, COUNTRY_ID, COUNTRY_ID, 1,
			row.teryt_code, geometry)
		_check(catalog.add_region(definition) == OK, "register %s for campaign comparison" % region_id)
		var snapshot := PopulationSnapshot.new(region_id, _population[region_id], "GUS-2024",
			"2024-12-31", false, "GUS, Rocznik Demograficzny 2025")
		_check(catalog.add_population_snapshot(snapshot) == OK,
			"register dated population for %s" % region_id)
	var engine = SimulationEngine.new()
	var error: Error = engine.initialize(catalog, {"scenario_id": "poland-investment-acceptance-106",
		"country_id": COUNTRY_ID, "start_date": START_DATE, "admin_level": 1,
		"infrastructure_index": 25, "housing_capacity_overrides": housing_capacity_overrides,
		"expected_region_count": 16})
	_check(error == OK, "initialize the common 16-region campaign copy: %s" % error_string(error))
	return engine


func _start_campaign_order(label: String, type_id: String, engines: Dictionary,
		scenarios: Dictionary, costs: Dictionary) -> void:
	var command := {"type": "start_infrastructure_investment", "region_id": _warmia_id,
		"investment_type_id": type_id, "scale": SCALE_ID}
	var quote: Dictionary = engines[label].quote_infrastructure_investment(command)
	_check(quote.get("available", false), "%s %s quote is available" % [label, type_id])
	var started: Dictionary = engines[label].execute_command(command)
	_check(started.get("success", false), "%s starts only the planned %s project" % [label, type_id])
	costs[label] += int(quote.get("cost_pln", 0))
	scenarios[label].orders.append({"type_id": type_id, "scale": SCALE_ID,
		"start_date": engines[label].get_current_date(), "cost_pln": int(quote.get("cost_pln", 0)),
		"daily_maintenance_delta_pln": int(quote.get("daily_maintenance_delta_pln", 0))})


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
		"modelled_employed_people": economy.get("employed_people"),
		"daily_production_pln": economy.get("daily_production_pln"),
		"daily_tax_revenue_pln": economy.get("daily_tax_revenue_pln")}


func _observe_month(engine) -> Dictionary:
	var reader = engine.get_reader()
	var summary: Dictionary = reader.get_last_month_summary()
	var migration: Dictionary = summary.get("migration", {}).get("regions", {}).get(_warmia_id, {})
	var observation := _observe(engine)
	observation.merge({"period_start_date": summary.get("period_start_date", ""),
		"period_end_date": summary.get("end_date", ""),
		"monthly_net_migration": migration.get("net_migration"),
		"monthly_economic_net_migration": migration.get("economic_net_migration"),
		"monthly_spontaneous_net_migration": migration.get("spontaneous_net_migration")}, true)
	return observation
