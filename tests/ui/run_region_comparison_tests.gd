extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const MapFixture = preload("res://tests/map/map_fixture.gd")
const ViewModel = preload("res://scripts/ui/region_comparison_view_model.gd")
const Repository = preload("res://scripts/save/save_game_repository.gd")
const MigrationConfig = preload("res://scripts/simulation/migration_config.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const Calendar = preload("res://scripts/simulation/simulation_calendar.gd")
const SimulationClock = preload("res://scripts/simulation/simulation_clock.gd")
const RegionalDemographyState = preload("res://scripts/domain/demography/regional_demography_state.gd")

const SIZES := [Vector2i(1600, 900), Vector2i(1920, 1080)]


class TestRegion extends RefCounted:
	var id: String
	var name: String
	var country_id: String
	var admin_level: int

	func _init(p_id: String, p_name: String, p_country_id: String, p_admin_level: int) -> void:
		id = p_id
		name = p_name
		country_id = p_country_id
		admin_level = p_admin_level


class TestCatalog extends RefCounted:
	var regions := {}

	func get_region(region_id: String):
		return regions.get(region_id)


class TestPopulation extends RefCounted:
	var total_population: int
	var workforce_capacity: int
	var reserved_workforce: int
	var workforce_known: bool

	func _init(population: int, workforce: int = 0, known: bool = true) -> void:
		total_population = population
		workforce_capacity = workforce
		reserved_workforce = 0
		workforce_known = known


class TestRegionState extends RefCounted:
	var population
	var infrastructure_index: int

	func _init(population_state, infrastructure: int) -> void:
		population = population_state
		infrastructure_index = infrastructure


class TestReader extends RefCounted:
	var read_count := 0
	var region_ids: Array[String] = []
	var populations := {}
	var infrastructure := {}
	var economies := {}
	var housing := {}
	var migration := {}
	var monthly_report := {}
	var active_investments: Array = []
	var regional_signals: Array[Dictionary] = []
	var quotes_by_scale := {}
	var quotes_by_type_and_scale := {}
	var quote_calls: Array[String] = []
	var quote_commands: Array[Dictionary] = []
	var states := {}
	var investment_budget := 5_000_000_000
	var current_date := "2025-03-15"
	var development_program := {}
	var migration_config: Dictionary = MigrationConfig.defaults()

	func get_active_region_ids() -> Array[String]:
		read_count += 1
		return region_ids.duplicate()

	func get_region_population(region_id: String):
		read_count += 1
		return populations.get(region_id)

	func get_infrastructure_index(region_id: String):
		read_count += 1
		return infrastructure.get(region_id)

	func get_region_economy(region_id: String) -> Dictionary:
		read_count += 1
		return economies.get(region_id, {}).duplicate(true)

	func get_region_housing(region_id: String) -> Dictionary:
		read_count += 1
		return housing.get(region_id, {}).duplicate(true)

	func get_last_region_migration(region_id: String) -> Dictionary:
		read_count += 1
		return migration.get(region_id, {}).duplicate(true)

	func get_last_month_summary() -> Dictionary:
		read_count += 1
		return monthly_report.duplicate(true)

	func get_active_investments(_country_id: String) -> Array:
		read_count += 1
		return active_investments.duplicate(true)

	func get_region_state(region_id: String):
		read_count += 1
		return states.get(region_id)

	func get_investment_budget(_country_id: String) -> int:
		read_count += 1
		return investment_budget

	func get_current_date() -> String:
		read_count += 1
		return current_date

	func get_migration_config() -> Dictionary:
		read_count += 1
		return migration_config.duplicate(true)

	func get_development_program() -> Dictionary:
		read_count += 1
		return development_program.duplicate(true)

	func quote_infrastructure_investment(command: Dictionary) -> Dictionary:
		read_count += 1
		var region_id: String = str(command.get("region_id", ""))
		quote_calls.append(region_id)
		quote_commands.append(command.duplicate(true))
		for investment in active_investments:
			if investment is Dictionary and investment.get("region_id") == region_id:
				return {"available": false, "reason": "investment_in_progress"}
		var scale := str(command.get("scale", "SMALL"))
		var type_id := str(command.get("investment_type_id", "TRANSPORT"))
		var type_quotes: Dictionary = quotes_by_type_and_scale.get(type_id, {})
		var scale_quotes: Dictionary = type_quotes.get(scale, {})
		if scale_quotes.is_empty() and type_id == "TRANSPORT":
			scale_quotes = quotes_by_scale.get(scale, {})
		var quote: Dictionary = scale_quotes.get(region_id,
			{"available": false, "reason": "missing_quote"}).duplicate(true)
		quote["investment_type_id"] = type_id
		if type_id == "ECONOMIC_SITE" and states.get(region_id) != null:
			var state: TestRegionState = states[region_id]
			var population_state: TestPopulation = state.population
			if population_state != null and population_state.total_population >= 0:
				var current_employed := int(population_state.total_population * 0.45)
				var employment_bonus: int = int(quote.get("employment_bonus_bps", 0))
				var model_employed := int(population_state.total_population * (0.45 + employment_bonus / 10_000.0))
				var workforce: Variant = population_state.workforce_capacity - population_state.reserved_workforce \
					if population_state.workforce_known else null
				var predicted_employed: int = mini(model_employed, workforce) if workforce is int else current_employed
				var production_delta := maxi(0, predicted_employed - current_employed) * 1_000
				quote.merge({"current_employed_people": current_employed,
					"predicted_employed_people": predicted_employed,
					"employment_delta_people": predicted_employed - current_employed,
					"available_workforce_people": workforce,
					"production_delta_pln": production_delta,
					"tax_delta_pln": production_delta / 10,
					"investment_delta_pln": production_delta / 100,
					"daily_available_funds_delta_pln": production_delta / 100 - int(quote.get("daily_maintenance_delta_pln", 0))}, true)
				quote["employment_delta_people"] = predicted_employed - current_employed
				quote["available_workforce_people"] = workforce
		var end_date := current_date
		for _day in int(quote.get("duration_days", 0)):
			end_date = Calendar.next_day(end_date)
			if end_date.is_empty():
				break
		quote["end_date"] = end_date
		if quote.get("available", false) and investment_budget < int(quote.get("cost_pln", 0)):
			quote["available"] = false
			quote["reason"] = "insufficient_funds"
		return quote

	func get_regional_problem_signals() -> Array[Dictionary]:
		read_count += 1
		return regional_signals.duplicate(true)


var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)


func _settle() -> void:
	for _frame in 5:
		await process_frame


func _run() -> void:
	_test_view_model()
	await _test_panel_and_main_integration()
	print("Region comparison tests: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _test_view_model() -> void:
	var missing_data := _make_test_data(false)
	var catalog: TestCatalog = missing_data.catalog
	var reader: TestReader = missing_data.reader
	var rows := ViewModel.build_rows(reader, catalog, "T")
	_check(rows.size() == 16, "comparison data model includes all 16 active first-level regions")
	var zero_row := _find_row(rows, "TEST-00")
	var missing_row := _find_row(rows, "TEST-01")
	_check(zero_row.get("population_people") is int and zero_row.population_people == 0,
		"known zero population remains distinct from missing data")
	_check(missing_row.get("population_people") == null,
		"unknown population remains unavailable")
	_check(zero_row.get("production_per_capita_pln") == null
		and zero_row.get("production_per_capita_reason") == "zero_population",
		"production per capita is unavailable for zero population")
	_check(missing_row.get("production_per_capita_reason") == "missing_data",
		"missing population is reported separately from zero population")
	_check(zero_row.get("daily_production_pln") is int and zero_row.daily_production_pln == 0
		and zero_row.get("daily_tax_revenue_pln") is int and zero_row.daily_tax_revenue_pln == 0,
		"known zero production and tax values are retained")
	_check(zero_row.get("available_housing_people") is int and zero_row.available_housing_people == 0,
		"known zero housing capacity is retained")
	_check(zero_row.get("last_month_net_migration") == null,
		"a missing closed month is distinct from a zero migration balance")
	_check(str(zero_row.get("migration_tooltip", "")).contains("Brak zamkniętego miesiąca"),
		"a missing closed month explains why migration has no period result")

	var complete_data := _make_test_data(true)
	var complete_rows := ViewModel.build_rows(complete_data.reader, complete_data.catalog, "T")
	var complete_zero := _find_row(complete_rows, "TEST-00")
	var increased := _find_row(complete_rows, "TEST-02")
	var decreased := _find_row(complete_rows, "TEST-03")
	var unchanged := _find_row(complete_rows, "TEST-04")
	_check(complete_zero.get("population_delta_people") is int
		and complete_zero.population_delta_people == 0
		and complete_zero.get("last_month_net_migration") is int
		and complete_zero.last_month_net_migration == 0,
		"a closed month with zero migration shows a measured zero")
	_check(increased.get("daily_production_delta_pln") == 500
		and decreased.get("daily_production_delta_pln") == -200
		and unchanged.get("daily_production_delta_pln") == 0,
		"production changes use the closed-period comparison including known zero change")
	_check(increased.get("population_delta_people") == 120
		and decreased.get("population_delta_people") == -120,
		"population changes use the last closed migration summary")
	var diagnostic_data := _make_test_data(true)
	diagnostic_data.reader.active_investments = [{"region_id": "TEST-02"}]
	var diagnostic_rows := ViewModel.build_rows(
		diagnostic_data.reader, diagnostic_data.catalog, "T")
	var no_flow_row := _find_row(diagnostic_rows, "TEST-00")
	var zero_net_row := _find_row(diagnostic_rows, "TEST-04")
	var active_project_row := _find_row(diagnostic_rows, "TEST-02")
	_check(str(no_flow_row.get("migration_tooltip", "")).contains("01.02.2025–28.02.2025")
		and str(no_flow_row.get("migration_tooltip", "")).contains("region nie miał wolnych miejsc"),
		"zero flows explain the measured period and the region's opening capacity")
	_check(str(zero_net_row.get("migration_tooltip", "")).contains("saldo 0 mimo przepływów")
		and str(zero_net_row.get("migration_tooltip", "")).contains("napływ 100, odpływ 100")
		and str(zero_net_row.get("migration_tooltip", "")).contains("Ekonomiczna: napływ 70")
		and str(zero_net_row.get("migration_tooltip", "")).contains("Spontaniczna: napływ 30"),
		"zero net migration is distinguished from zero flows and shows both modelled components")
	_check(str(active_project_row.get("migration_tooltip", "")).contains("Obecnie trwa projekt")
		and str(active_project_row.get("migration_tooltip", "")).contains("po ukończeniu"),
		"an active investment is described as a current constraint")
	diagnostic_data.reader.regional_signals.assign([{"signal_id": "infrastructure_gap:TEST-02:T",
		"event_id": "REGIONAL_PROBLEM:infrastructure_gap:TEST-02:T:2025-02-28",
		"signal_type": "infrastructure_gap", "scope": "region", "region_id": "TEST-02",
		"country_id": "T", "title": "Infrastruktura poniżej średniej",
		"metric_label": "Różnica infrastruktury od średniej",
		"threshold_label": "10 pkt poniżej średniej",
		"context": "Okres: 01.02.2025–28.02.2025."}])
	diagnostic_rows = ViewModel.build_rows(diagnostic_data.reader, diagnostic_data.catalog, "T")
	active_project_row = _find_row(diagnostic_rows, "TEST-02")
	var regional_signals: Variant = active_project_row.get("regional_problem_signals", [])
	_check(regional_signals is Array and regional_signals.size() == 1
		and regional_signals[0].get("metric_label") == "Różnica infrastruktury od średniej"
		and str(active_project_row.get("migration_tooltip", "")).contains("Obecnie trwa projekt"),
		"comparison exposes current signal context alongside the existing migration explanation")

	_check(complete_rows[0].region_id == "TEST-00",
		"source order is deterministic before the user chooses a sort")

	for key in ViewModel.SORTABLE_KEYS:
		for ascending in [true, false]:
			var sorted := ViewModel.sort_rows(rows, key, ascending)
			_check(_is_sorted(sorted, key, ascending),
				"%s sorts %s with null values last and stable IDs" % [key, "ascending" if ascending else "descending"])
	var ascending_zero := ViewModel.sort_rows(rows, "population_people", true)
	var descending_zero := ViewModel.sort_rows(rows, "population_people", false)
	_check(ascending_zero[0].region_id == "TEST-00"
		and ascending_zero[-1].region_id == "TEST-01"
		and _index_of(descending_zero, "TEST-00") < _index_of(descending_zero, "TEST-01")
		and descending_zero[-1].region_id == "TEST-01",
		"zero sorts as a measured value and missing population stays last in both directions")
	var ties := ViewModel.sort_rows(complete_rows, "population_people", false)
	var id_index_2 := _index_of(ties, "TEST-02")
	var id_index_3 := _index_of(ties, "TEST-03")
	_check(id_index_2 >= 0 and id_index_3 > id_index_2,
		"equal metric values use stable ascending region IDs in descending order too")
	_test_advisor_model()
	_test_automatic_advisor_model()


func _test_advisor_model() -> void:
	var data := _make_test_data(true)
	var reader: TestReader = data.reader
	var catalog: TestCatalog = data.catalog
	var budget_before := reader.investment_budget
	var infrastructure_before: Dictionary = reader.infrastructure.duplicate(true)
	catalog.regions["OUTSIDE-01"] = TestRegion.new("OUTSIDE-01", "Outside", "OTHER", 1)
	reader.region_ids.append("OUTSIDE-01")
	var production_rows := ViewModel.build_rows(reader, catalog, "T",
		ViewModel.PRIORITY_PRODUCTION, "SMALL")
	var production_suggestions := 0
	for row in production_rows:
		if row.get("advisor_suggested", false):
			production_suggestions += 1
	_check(production_rows.size() == 16 and reader.quote_calls.size() == 16
		and not reader.quote_calls.has("OUTSIDE-01") and production_suggestions <= 1,
		"quotes stay inside the selected country and the advisor produces at most one recommendation")
	reader.region_ids.erase("OUTSIDE-01")
	for project_type_id in ["TRANSPORT", "ECONOMIC_SITE", "HOUSING"]:
		for scale in ["SMALL", "MEDIUM", "LARGE"]:
			reader.quote_commands.clear()
			var type_scale_rows := ViewModel.build_rows(reader, catalog, "T",
				ViewModel.PRIORITY_PRODUCTION, scale, project_type_id)
			var commands_match := reader.quote_commands.size() == 16
			for command in reader.quote_commands:
				commands_match = commands_match and command.get("investment_type_id") == project_type_id \
					and command.get("scale") == scale
			_check(type_scale_rows.size() == 16 and commands_match
				and _find_row(type_scale_rows, "TEST-02").get("investment_quote", {}).get("investment_type_id") == project_type_id,
				"comparison quotes only the selected %s project at the %s scale" % [project_type_id, scale])
	var site_production_rows := ViewModel.build_rows(reader, catalog, "T",
		ViewModel.PRIORITY_PRODUCTION, "SMALL", "ECONOMIC_SITE")
	_check(not _find_suggested_row(site_production_rows).is_empty()
		and str(_find_suggested_row(site_production_rows).get("advisor_explanation", "")).contains("siła robocza"),
		"investment land recommendations use modelled production and show available workforce")
	var no_workforce_data := _make_test_data(true)
	no_workforce_data.reader.states["TEST-02"].population.workforce_capacity = 0
	var no_workforce_rows := ViewModel.build_rows(no_workforce_data.reader, no_workforce_data.catalog,
		"T", ViewModel.PRIORITY_PRODUCTION, "SMALL", "ECONOMIC_SITE")
	_check(no_workforce_rows.size() == 16
		and not _find_row(no_workforce_rows, "TEST-02").get("advisor_suggested", false)
		and _find_row(no_workforce_rows, "TEST-02").get("investment_quote", {}).get("production_delta_pln") == 0
		and _find_row(no_workforce_rows, "TEST-02").get("investment_quote", {}).get("available_workforce_people") == 0,
		"economic site capacity is limited by the actual available workforce")
	var unsupported_housing_rows := ViewModel.build_rows(reader, catalog, "T",
		ViewModel.PRIORITY_EQUALIZATION, "SMALL", "HOUSING")
	_check(_find_suggested_row(unsupported_housing_rows).is_empty()
		and str(_find_row(unsupported_housing_rows, "TEST-02").get("advisor_reason", "")).contains("nie zmienia bezpośrednio"),
		"housing never replaces a transport project for an infrastructure objective")
	var housing_migration_rows := ViewModel.build_rows(reader, catalog, "T",
		ViewModel.PRIORITY_MIGRATION, "SMALL", "HOUSING")
	var full_housing_row: Dictionary = _find_row(housing_migration_rows, "TEST-00")
	_check(full_housing_row.get("migration_potential", {}).get("available", false)
		and full_housing_row.get("migration_potential", {}).get("available_housing_people", 0) > 0
		and full_housing_row.get("investment_quote", {}).get("housing_capacity_people") == 500,
		"housing quotes show added capacity while keeping migration potential separately measured")
	var production_choice := _find_suggested_row(production_rows)
	var high_output := _find_row(production_rows, "TEST-15")
	_check(production_choice.get("region_id") == "TEST-02"
		and high_output.get("daily_production_pln", 0) > production_choice.get("daily_production_pln", 0)
		and high_output.get("investment_quote", {}).get("production_delta_pln", 0)
			< production_choice.get("investment_quote", {}).get("production_delta_pln", 0),
		"production priority ranks added production at fixed population, not current output")
	_check(production_choice.get("investment_quote", {}).get("daily_available_funds_delta_pln", 0) < 0
		and str(production_choice.get("advisor_explanation", "")).contains("saldo netto")
		and str(production_choice.get("advisor_explanation", "")).contains("uwaga")
		and str(production_choice.get("advisor_explanation", "")).contains("utrzymanie"),
		"production recommendation exposes a negative net forecast and separates maintenance")
	var production_claims_scoped := str(production_choice.get("advisor_explanation", "")).contains("Największy dodatkowy wzrost")
	for row in production_rows:
		if not row.get("advisor_suggested", false):
			production_claims_scoped = production_claims_scoped \
				and not str(row.get("advisor_explanation", "")).contains("Największy dodatkowy wzrost")
	_check(production_claims_scoped,
		"only the recommended region is described as having the largest production increase")
	_check(reader.investment_budget == budget_before and reader.infrastructure == infrastructure_before,
		"advisor quotes do not spend funds or change regional state")

	var medium_quotes: Dictionary = reader.quotes_by_scale["MEDIUM"]
	medium_quotes["TEST-03"].production_delta_pln = 8_000
	var medium_rows := ViewModel.build_rows(reader, catalog, "T",
		ViewModel.PRIORITY_PRODUCTION, "MEDIUM")
	_check(_find_suggested_row(medium_rows).get("region_id") == "TEST-03"
		and _find_row(medium_rows, "TEST-03").get("investment_quote", {}).get("cost_pln") == 200_000_000,
		"changing scale uses the same-scale quote and can change the production recommendation")

	var equalization_rows := ViewModel.build_rows(reader, catalog, "T",
		ViewModel.PRIORITY_EQUALIZATION, "SMALL")
	var equalization_choice := _find_suggested_row(equalization_rows)
	_check(equalization_choice.get("region_id") == "TEST-00"
		and str(equalization_choice.get("advisor_explanation", "")).contains("Najniższy aktualny indeks infrastruktury"),
		"equalization recommends the lowest current infrastructure index")
	var equalization_claims_scoped := true
	for row in equalization_rows:
		if not row.get("advisor_suggested", false):
			equalization_claims_scoped = equalization_claims_scoped \
				and not str(row.get("advisor_explanation", "")).contains("Najniższy aktualny indeks infrastruktury")
	_check(equalization_claims_scoped,
		"only the recommended region is described as having the lowest infrastructure index")
	var tie_data := _make_test_data(true)
	for region_id in tie_data.reader.region_ids:
		for scale in ["SMALL", "MEDIUM", "LARGE"]:
			tie_data.reader.quotes_by_scale[scale][region_id]["available"] = region_id in ["TEST-02", "TEST-03"]
	var equalization_tie_rows := ViewModel.build_rows(tie_data.reader, tie_data.catalog, "T",
		ViewModel.PRIORITY_EQUALIZATION, "SMALL")
	_check(_find_suggested_row(equalization_tie_rows).get("region_id") == "TEST-02",
		"equalization ties use the stable ascending region ID")
	var zero_migration_data := _make_test_data(true)
	for region_id in zero_migration_data.reader.region_ids:
		var infrastructure := 98 if region_id != "TEST-02" else 20
		zero_migration_data.reader.infrastructure[region_id] = infrastructure
		for scale in ["SMALL", "MEDIUM", "LARGE"]:
			var quote: Dictionary = zero_migration_data.reader.quotes_by_scale[scale][region_id]
			quote["current_index"] = infrastructure
			quote["predicted_index"] = infrastructure + int(quote.get("infrastructure_gain", 0))
	var zero_potential_rows := ViewModel.build_rows(zero_migration_data.reader,
		zero_migration_data.catalog, "T", ViewModel.PRIORITY_MIGRATION, "SMALL")
	var zero_potential_row: Dictionary = _find_row(zero_potential_rows, "TEST-02")
	_check(zero_potential_row.get("migration_potential", {}).get("available", false)
		and zero_potential_row.get("migration_potential", {}).get("potential_source_regions") == 0
		and str(zero_potential_row.get("advisor_reason", "")).contains("0 źródeł"),
		"a complete migration calculation with zero compatible sources is distinct from missing data")

	reader.development_program = {
		"program_id": "development-program-00000001",
		"type": "REGIONAL_DEVELOPMENT", "status": "ACTIVE",
		"region_targets": [
			{"region_id": "TEST-00", "baseline_value": 20, "target_value": 30,
				"current_value": 20},
			{"region_id": "TEST-02", "baseline_value": 22, "target_value": 32,
				"current_value": 22},
		]
	}
	equalization_rows = ViewModel.build_rows(reader, catalog, "T",
		ViewModel.PRIORITY_EQUALIZATION, "SMALL")
	var program_target: Dictionary = _find_row(equalization_rows, "TEST-00").get(
		"development_program_target", {})
	var context := ViewModel.program_context_text(reader, catalog, equalization_rows, "SMALL")
	_check(program_target.get("possible_contribution") == 2
		and context.contains("Region 00") and context.contains("cel 20")
		and context.contains("+2 pkt z 10 pozostałych"),
		"active regional program lists its regions, goals and possible project contribution")
	var progressed_program: Dictionary = reader.development_program.duplicate(true)
	progressed_program["current_value"] = 1
	progressed_program["region_targets"][0]["current_value"] = 25
	_check(ViewModel.program_context_signature(reader.development_program)
		== ViewModel.program_context_signature(progressed_program),
		"development program refresh signature ignores changing daily progress")

	var migration_rows := ViewModel.build_rows(reader, catalog, "T",
		ViewModel.PRIORITY_MIGRATION, "SMALL")
	var migration_choice := _find_suggested_row(migration_rows)
	var no_capacity := _find_row(migration_rows, "TEST-00")
	_check(not migration_choice.is_empty() and migration_choice.region_id != "TEST-00"
		and no_capacity.get("advisor_status") == "limited"
		and str(no_capacity.get("advisor_reason", "")).to_lower().contains("brak wolnych miejsc"),
		"migration priority excludes zero-capacity regions and uses model-compatible sources")
	_check(str(migration_choice.get("advisor_explanation", "")).contains("nie gwarancja")
		and str(migration_choice.get("advisor_explanation", "")).contains("spontaniczne przepływy")
		and str(migration_choice.get("advisor_explanation", "")).contains("zgodnych regionów źródłowych")
		and migration_choice.get("migration_potential", {}).get("calendar_days") == 31
		and str(migration_choice.get("migration_tooltip", "")).contains("Spontaniczna"),
		"migration advice uses the current calendar, compares model sources and separates spontaneous flow without promising gains")

	var blocked_data := _make_test_data(true)
	for region_id in blocked_data.reader.region_ids:
		blocked_data.reader.quotes_by_scale["SMALL"][region_id]["available"] = false
		blocked_data.reader.quotes_by_scale["SMALL"][region_id]["reason"] = "insufficient_funds"
	var blocked_rows := ViewModel.build_rows(blocked_data.reader, blocked_data.catalog, "T",
		ViewModel.PRIORITY_PRODUCTION, "SMALL")
	_check(_find_suggested_row(blocked_rows).is_empty()
		and str(_find_row(blocked_rows, "TEST-02").get("advisor_reason", "")).contains("brak środków"),
		"a missing investment budget leaves no recommendation and states the actual quote reason")
	blocked_data.reader.active_investments = [{"region_id": "TEST-02"}]
	var active_rows := ViewModel.build_rows(blocked_data.reader, blocked_data.catalog, "T",
		ViewModel.PRIORITY_PRODUCTION, "SMALL")
	_check(str(_find_row(active_rows, "TEST-02").get("advisor_reason", "")).contains("aktywne zlecenie"),
		"active projects are excluded using the command quote")
	var reason_data := _make_test_data(true)
	reason_data.reader.quotes_by_scale["SMALL"]["TEST-02"]["available"] = false
	reason_data.reader.quotes_by_scale["SMALL"]["TEST-02"]["reason"] = "effect_exceeds_maximum"
	reason_data.reader.quotes_by_scale["SMALL"]["TEST-03"]["available"] = false
	reason_data.reader.quotes_by_scale["SMALL"]["TEST-03"]["reason"] = "not_controlled"
	var reason_rows := ViewModel.build_rows(reason_data.reader, reason_data.catalog, "T",
		ViewModel.PRIORITY_PRODUCTION, "SMALL")
	_check(str(_find_row(reason_rows, "TEST-02").get("advisor_reason", "")).contains("limit infrastruktury")
		and str(_find_row(reason_rows, "TEST-03").get("advisor_reason", "")).contains("brak kontroli"),
		"actual quotes explain infrastructure limits and missing control")

	var no_data_data := _make_test_data(true)
	no_data_data.reader.quotes_by_scale["SMALL"]["TEST-02"].erase("production_delta_pln")
	var no_data_rows := ViewModel.build_rows(no_data_data.reader, no_data_data.catalog, "T",
		ViewModel.PRIORITY_PRODUCTION, "SMALL")
	_check(not _find_row(no_data_rows, "TEST-02").get("advisor_suggested", false)
		and str(_find_row(no_data_rows, "TEST-02").get("advisor_reason", "")).contains("Brak kompletnych danych"),
		"missing production data remains distinct from a measured zero increase")
	var partial_finance_data := _make_test_data(true)
	partial_finance_data.reader.quotes_by_scale["SMALL"]["TEST-02"].erase("tax_delta_pln")
	var partial_finance_rows := ViewModel.build_rows(partial_finance_data.reader,
		partial_finance_data.catalog, "T", ViewModel.PRIORITY_PRODUCTION, "SMALL")
	_check(not _find_row(partial_finance_rows, "TEST-02").get("advisor_suggested", false)
		and str(_find_row(partial_finance_rows, "TEST-02").get("advisor_reason", "")).contains("Brak kompletnych danych finansowych"),
		"missing tax data is not rendered as a measured zero in the investment forecast")
	var missing_migration_data := _make_test_data(true)
	missing_migration_data.reader.states["TEST-02"].population = null
	var missing_migration_rows := ViewModel.build_rows(missing_migration_data.reader,
		missing_migration_data.catalog, "T", ViewModel.PRIORITY_MIGRATION, "SMALL")
	_check(_find_suggested_row(missing_migration_rows).is_empty()
		and str(_find_row(missing_migration_rows, "TEST-02").get("advisor_reason", "")).contains("ludności regionu TEST-02"),
		"missing migration inputs do not become zero potential or any positive recommendation")
	var missing_migration_config := _make_test_data(true)
	missing_migration_config.reader.migration_config = {}
	var missing_config_rows := ViewModel.build_rows(missing_migration_config.reader,
		missing_migration_config.catalog, "T", ViewModel.PRIORITY_MIGRATION, "SMALL")
	_check(_find_suggested_row(missing_config_rows).is_empty()
		and str(_find_row(missing_config_rows, "TEST-02").get("advisor_reason", "")).contains("konfiguracji migracji"),
		"missing migration configuration stays unavailable instead of using assumed defaults")


func _test_automatic_advisor_model() -> void:
	var data := _make_test_data(true)
	var reader: TestReader = data.reader
	var catalog: TestCatalog = data.catalog
	for region_id in reader.region_ids:
		reader.infrastructure[region_id] = 70
	for scale in ["SMALL", "MEDIUM", "LARGE"]:
		var transport_quotes: Dictionary = reader.quotes_by_type_and_scale["TRANSPORT"][scale]
		transport_quotes["TEST-02"]["current_index"] = 45
		transport_quotes["TEST-02"]["predicted_index"] = 45 + int(transport_quotes["TEST-02"].get("infrastructure_gain", 0))
	reader.infrastructure["TEST-02"] = 45
	reader.regional_signals.assign([
		{"signal_type": "blocked_housing_capacity", "scope": "region",
			"region_id": "TEST-00", "evaluation_status": "confirmed",
			"metric_value": 0},
		{"signal_type": "infrastructure_gap", "scope": "region",
			"region_id": "TEST-02", "evaluation_status": "confirmed",
			"metric_value": 25},
		{"signal_type": "unpaid_maintenance", "scope": "country",
			"region_id": "", "evaluation_status": "confirmed", "metric_value": 90_000_000},
	])
	reader.quote_commands.clear()
	var rows := ViewModel.build_auto_rows(reader, catalog, "T")
	var housing_row: Dictionary = _find_row(rows, "TEST-00")
	var transport_row: Dictionary = _find_row(rows, "TEST-02")
	var site_row: Dictionary = _find_row(rows, "TEST-03")
	var variants := {}
	for command in reader.quote_commands:
		variants["%s/%s" % [command.get("investment_type_id", ""), command.get("scale", "")]] = true
	_check(rows.size() == 16 and reader.quote_commands.size() == 16 * 9
		and variants.size() == 9 and housing_row.get("advisor_options", []).size() == 9,
		"automatic mode quotes all three types and scales separately for every active region")
	_check(housing_row.get("advisor_suggested", false)
		and housing_row.get("advisor_project_type_id") == "HOUSING"
		and housing_row.get("advisor_scale") == "SMALL"
		and str(housing_row.get("advisor_priority", "")) == "Pilny"
		and str(housing_row.get("advisor_explanation", "")).contains("nie jest prognozą migrantów"),
		"a confirmed housing capacity block chooses the smallest feasible housing project")
	_check(transport_row.get("advisor_suggested", false)
		and transport_row.get("advisor_project_type_id") == "TRANSPORT"
		and transport_row.get("advisor_scale") == "MEDIUM"
		and str(transport_row.get("advisor_explanation", "")).contains("próg to"),
		"infrastructure gaps use a documented improvement threshold and select the smallest qualifying scale")
	var large_gap := _make_test_data(true)
	for region_id in large_gap.reader.region_ids:
		large_gap.reader.infrastructure[region_id] = 80
	large_gap.reader.infrastructure["TEST-02"] = 10
	large_gap.reader.regional_signals.assign([{
		"signal_type": "infrastructure_gap", "scope": "region",
		"region_id": "TEST-02", "evaluation_status": "confirmed", "metric_value": 65}])
	var large_gap_row: Dictionary = _find_row(
		ViewModel.build_auto_rows(large_gap.reader, large_gap.catalog, "T"), "TEST-02")
	_check(large_gap_row.get("advisor_project_type_id") == "TRANSPORT"
		and large_gap_row.get("advisor_scale") == "LARGE",
		"a larger measured infrastructure gap can require the large scale under the ten-percent rule")
	_check(site_row.get("advisor_suggested", false)
		and site_row.get("advisor_project_type_id") == "ECONOMIC_SITE"
		and site_row.get("advisor_scale") == "MEDIUM"
		and str(site_row.get("advisor_explanation", "")).contains("nie pomiar bezrobocia"),
		"investment land uses a material modelled employment change and known workforce without calling it unemployment")
	_check(housing_row.get("advisor_project_type_id") != transport_row.get("advisor_project_type_id")
		and transport_row.get("advisor_project_type_id") != site_row.get("advisor_project_type_id")
		and housing_row.get("advisor_scale") == "SMALL"
		and transport_row.get("advisor_scale") == "MEDIUM"
		and site_row.get("advisor_scale") == "MEDIUM",
		"different housing, infrastructure and employment needs produce distinct project recommendations")
	var migration_decision_options: Array[Dictionary] = []
	for index in 3:
		var scale_id: String = ["SMALL", "MEDIUM", "LARGE"][index]
		var source_gain: int = [1, 6, 10][index]
		var scale_data: Dictionary = InvestmentConfig.get_scale(scale_id)
		migration_decision_options.append({
			"project_type_id": "TRANSPORT", "scale": scale_id,
			"investment_quote": {"available": true, "cost_pln": scale_data.cost_pln,
				"duration_days": scale_data.duration_days,
				"daily_maintenance_delta_pln": 100, "daily_available_funds_delta_pln": 0},
			"migration_potential": {"available": true,
				"baseline_source_regions": 0, "potential_source_regions": source_gain,
				"available_housing_people": 500},
		})
	var migration_decision: Dictionary = ViewModel._automatic_decision({
		"region_id": "TEST-02", "last_month_net_migration": -120,
		"advisor_fresh_signal_types": ["negative_net_migration"],
		"regional_problem_signals": [{"signal_type": "negative_net_migration",
			"scope": "region", "evaluation_status": "confirmed", "metric_value": -120}],
	}, migration_decision_options)
	_check(migration_decision.get("project_type_id") == "TRANSPORT"
		and migration_decision.get("scale") == "LARGE",
		"migration advice rejects scales below 75% of the best modelled source-region gain")
	var threshold_decision_options := migration_decision_options.duplicate(true)
	for index in threshold_decision_options.size():
		var source_gain: int = [7, 9, 10][index]
		threshold_decision_options[index]["migration_potential"]["potential_source_regions"] = source_gain
		threshold_decision_options[index]["improvement"] = source_gain
	var threshold_decision: Dictionary = ViewModel._automatic_decision({
		"region_id": "TEST-02", "last_month_net_migration": -120,
		"advisor_fresh_signal_types": ["negative_net_migration"],
		"regional_problem_signals": [{"signal_type": "negative_net_migration",
			"scope": "region", "evaluation_status": "confirmed", "metric_value": -120}],
	}, threshold_decision_options)
	_check(threshold_decision.get("scale") == "MEDIUM",
		"a small project below the 75% effect threshold is not repeated when medium materially improves the result")
	var migration_data := _make_test_data(true)
	for region_id in migration_data.reader.region_ids:
		migration_data.reader.infrastructure[region_id] = 48
	for scale in ["SMALL", "MEDIUM", "LARGE"]:
		var transport_quotes: Dictionary = migration_data.reader.quotes_by_type_and_scale["TRANSPORT"][scale]
		for quote_region_id in migration_data.reader.region_ids:
			var transport_quote: Dictionary = transport_quotes[quote_region_id]
			transport_quote["current_index"] = 48
			transport_quote["predicted_index"] = 48 + int(transport_quote.get("infrastructure_gain", 0))
	migration_data.reader.infrastructure["TEST-02"] = 49
	for scale in ["SMALL", "MEDIUM", "LARGE"]:
		var migration_transport_quotes: Dictionary = migration_data.reader.quotes_by_type_and_scale["TRANSPORT"][scale]
		migration_transport_quotes["TEST-02"]["current_index"] = 49
		migration_transport_quotes["TEST-02"]["predicted_index"] = 49 + int(migration_transport_quotes["TEST-02"].get("infrastructure_gain", 0))
	migration_data.reader.regional_signals.assign([{
		"signal_type": "negative_net_migration", "scope": "region",
		"region_id": "TEST-02", "evaluation_status": "confirmed", "metric_value": -120,
		"evaluation_date": "2025-02-28", "period_end_date": "2025-02-28"}])
	var migration_row: Dictionary = _find_row(
		ViewModel.build_auto_rows(migration_data.reader, migration_data.catalog, "T"), "TEST-02")
	_check(migration_row.get("advisor_suggested", false)
		and migration_row.get("advisor_need_kind") == "negative_net_migration"
		and str(migration_row.get("advisor_explanation", "")).contains("prognoza liczby migrantów")
		and str(migration_row.get("advisor_explanation", "")).contains("ani dowód przyczyny"),
		"negative migration uses a measured model improvement while stating its limits")
	var automatic_global_best: Dictionary = {}
	for row in rows:
		if row.get("advisor_global_best", false):
			automatic_global_best = row
	_check(automatic_global_best.get("advisor_priority", "") == "Pilny"
		and automatic_global_best.get("region_id") == "TEST-00",
		"the separate top recommendation follows the highest explicit priority")

	var no_funds := _make_test_data(true)
	no_funds.reader.infrastructure["TEST-00"] = 80
	no_funds.reader.regional_signals.assign([{
		"signal_type": "blocked_housing_capacity", "scope": "region",
		"region_id": "TEST-00", "evaluation_status": "confirmed", "metric_value": 0}])
	no_funds.reader.investment_budget = 0
	var blocked_rows := ViewModel.build_auto_rows(no_funds.reader, no_funds.catalog, "T")
	var blocked: Dictionary = _find_row(blocked_rows, "TEST-00")
	_check(blocked.get("advisor_status") == "unavailable"
		and blocked.get("advisor_project_type_id") == "HOUSING"
		and blocked.get("advisor_scale") == "SMALL"
		and str(blocked.get("advisor_reason", "")).contains("brak środków"),
		"an unaffordable justified project explains the quote cause without substituting another type")

	var active := _make_test_data(true)
	active.reader.infrastructure["TEST-00"] = 80
	active.reader.regional_signals.assign([{
		"signal_type": "blocked_housing_capacity", "scope": "region",
		"region_id": "TEST-00", "evaluation_status": "confirmed", "metric_value": 0}])
	active.reader.active_investments = [{"region_id": "TEST-00"}]
	var active_row: Dictionary = _find_row(
		ViewModel.build_auto_rows(active.reader, active.catalog, "T"), "TEST-00")
	_check(active_row.get("advisor_status") == "unavailable"
		and active_row.get("advisor_project_type_id") == "HOUSING"
		and str(active_row.get("advisor_reason", "")).contains("aktywne zlecenie"),
		"an active project keeps the housing recommendation unavailable and shows why")

	var missing := _make_test_data(true)
	missing.reader.infrastructure["TEST-00"] = 80
	missing.reader.regional_signals.assign([{
		"signal_type": "blocked_housing_capacity", "scope": "region",
		"region_id": "TEST-00", "evaluation_status": "confirmed", "metric_value": 0}])
	missing.reader.populations["TEST-00"] = null
	missing.reader.states["TEST-00"].population = null
	var missing_row: Dictionary = _find_row(
		ViewModel.build_auto_rows(missing.reader, missing.catalog, "T"), "TEST-00")
	_check(not missing_row.get("advisor_suggested", false)
		and missing_row.get("advisor_status") == "no_recommendation"
		and missing_row.get("advisor_project_type_id", "").is_empty()
		and str(missing_row.get("advisor_reason", "")).contains("niekompletne"),
		"missing population or capacity data does not become an assumed housing recommendation")
	var unknown_workforce := _make_test_data(true)
	unknown_workforce.reader.states["TEST-03"].population.workforce_known = false
	var unknown_workforce_row: Dictionary = _find_row(
		ViewModel.build_auto_rows(unknown_workforce.reader,
			unknown_workforce.catalog, "T"), "TEST-03")
	_check(not unknown_workforce_row.get("advisor_suggested", false)
		and str(unknown_workforce_row.get("advisor_reason", "")).contains("dostępnej sile roboczej"),
		"unknown workforce data prevents an investment-site guess")

	var refresh := _make_test_data(false)
	refresh.reader.current_date = "2025-01-01"
	refresh.reader.infrastructure["TEST-00"] = 80
	refresh.reader.regional_signals.assign([{"signal_type": "infrastructure_gap",
		"scope": "region", "region_id": "TEST-00", "evaluation_status": "confirmed",
		"metric_value": 65, "evaluation_date": "2024-12-31", "period_end_date": "2024-12-31"}])
	var first_day_row: Dictionary = _find_row(ViewModel.build_auto_rows(refresh.reader,
		refresh.catalog, "T"), "TEST-00")
	_check(first_day_row.get("advisor_project_type_id") == "HOUSING"
		and first_day_row.get("advisor_diagnostic_status") == "confirmed_problem"
		and refresh.reader.monthly_report.is_empty(),
		"current housing diagnosis works on campaign day one without a closed month")
	var before: Dictionary = first_day_row
	for region_id in refresh.reader.region_ids:
		refresh.reader.infrastructure[region_id] = 70
	refresh.reader.housing["TEST-00"]["available_housing_people"] = 5000
	refresh.reader.housing["TEST-00"]["housing_capacity_people"] = 5000
	refresh.reader.infrastructure["TEST-00"] = 45
	var after: Dictionary = _find_row(ViewModel.build_auto_rows(refresh.reader,
		refresh.catalog, "T"), "TEST-00")
	_check(before.get("advisor_project_type_id") == "HOUSING"
		and after.get("advisor_project_type_id") == "TRANSPORT"
		and after.get("advisor_scale") == "MEDIUM",
		"live recommendations follow a newly confirmed infrastructure need after housing capacity recovers")
	refresh.reader.infrastructure["TEST-00"] = 70
	var resolved: Dictionary = _find_row(ViewModel.build_auto_rows(refresh.reader,
		refresh.catalog, "T"), "TEST-00")
	_check(not resolved.get("advisor_suggested", false)
		and resolved.get("advisor_diagnostic_status") in ["no_need", "missing_data"],
		"a cleared current infrastructure gap retracts the old recommendation")
	var quote_cache := {}
	var forecast_cache := {}
	ViewModel.build_auto_rows(migration_data.reader, migration_data.catalog, "T", quote_cache, forecast_cache)
	var quote_calculations := int(quote_cache.get("__stats", {}).get("quote_calculations", 0))
	var forecast_calculations := int(forecast_cache.get("__stats", {}).get("forecast_calculations", 0))
	ViewModel.build_auto_rows(migration_data.reader, migration_data.catalog, "T", quote_cache, forecast_cache)
	_check(int(quote_cache.get("__stats", {}).get("quote_calculations", 0)) == quote_calculations
		and int(forecast_cache.get("__stats", {}).get("forecast_calculations", 0)) == forecast_calculations
		and int(quote_cache.get("__stats", {}).get("quote_cache_hits", 0)) >= 144
		and int(forecast_cache.get("__stats", {}).get("forecast_cache_hits", 0)) >= 9,
		"unchanged quote and migration forecast inputs are served from caches")


func _test_real_polish_completion_and_fast_clock(main, reader, catalog, country_id: String) -> void:
	var engine = main.simulation_engine
	var chosen_region := ""
	var quote := {}
	for region_id in engine.get_active_region_ids():
		var candidate: Dictionary = engine.quote_infrastructure_investment({
			"type": "start_infrastructure_investment", "region_id": region_id,
			"investment_type_id": "TRANSPORT", "scale": "SMALL"})
		if candidate.get("available", false):
			chosen_region = region_id
			quote = candidate
			break
	_check(not chosen_region.is_empty() and quote.get("duration_days") == 30,
			"real Polish campaign offers a complete small transport quote on day one")
	if chosen_region.is_empty():
		return
	var state = reader.get_region_state(chosen_region)
	var infrastructure_before: int = state.infrastructure_index
	var budget_before: int = engine.get_investment_budget(country_id)
	var completed_orders: Array[Dictionary] = []
	var completed_callback := func(order: Dictionary) -> void:
		completed_orders.append(order.duplicate(true))
	engine.investment_completed.connect(completed_callback)
	var started: Dictionary = engine.execute_command({
		"type": "start_infrastructure_investment", "region_id": chosen_region,
		"investment_type_id": "TRANSPORT", "scale": "SMALL"})
	_check(started.get("success", false)
		and engine.get_active_investment(chosen_region).get("investment_type_id") == "TRANSPORT"
		and engine.get_investment_budget(country_id) == budget_before - int(quote.cost_pln),
		"real project start uses its current quote and holds funds only after player confirmation")
	var clock := SimulationClock.new()
	_check(clock.configure(engine, 4, 1_000_000) == OK and clock.set_speed(4) == OK,
		"real Polish scenario accepts the fastest normal clock setting")
	clock.set_paused(false)
	var fast_advance: Dictionary = clock.advance(30.0 / float(clock.get_days_per_second()))
	var advance_ok := bool(fast_advance.get("success", false))
	var advance_guard := 0
	while advance_ok and clock.get_accumulated_usec() >= SimulationClock.DAY_USEC and advance_guard < 20:
		var drain: Dictionary = clock.advance(0.0)
		advance_ok = bool(drain.get("success", false))
		advance_guard += 1
	clock.set_paused(true)
	var completed_state = reader.get_region_state(chosen_region)
	_check(advance_ok and engine.get_current_date() == "2025-01-31"
		and engine.get_active_investment(chosen_region).is_empty()
		and completed_orders.size() == 1,
		"fast clock advances the real campaign exactly 30 days and completes the project")
	_check(completed_state.infrastructure_index == infrastructure_before + 2,
		"completed real transport project applies its quoted infrastructure effect")
	engine.investment_completed.disconnect(completed_callback)
	var after_rows: Array[Dictionary] = ViewModel.build_auto_rows(reader, catalog, country_id)
	var completed_row: Dictionary = _find_row(after_rows, chosen_region)
	var current_diagnostics: Dictionary = completed_row.get("current_diagnostics", {})
	_check(current_diagnostics.get("infrastructure_index") == completed_state.infrastructure_index
		and completed_row.get("advisor_diagnostic_status", "") in [
			"confirmed_problem", "opportunity", "missing_data", "no_need"],
		"automatic advice is rebuilt from the post-completion state and does not retain stale signals")
	var real_recommendations := []
	for row in after_rows:
		if row.get("advisor_suggested", false):
			real_recommendations.append([row.get("region_name"), row.get("advisor_project_type_id"),
				row.get("advisor_scale"), row.get("advisor_problem_text")])
	print("REAL_AFTER_COMPLETION date=%s recommendations=%s" % [engine.get_current_date(), JSON.stringify(real_recommendations)])
	var closed_months := 0
	var monthly_type_counts := {}
	for _day in 365:
		var step_result: Dictionary = engine.step()
		if step_result.get("month_closed", false):
			closed_months += 1
			var monthly_rows: Array[Dictionary] = ViewModel.build_auto_rows(reader, catalog, country_id)
			for row in monthly_rows:
				if row.get("advisor_suggested", false):
					var type_id := str(row.get("advisor_project_type_id", ""))
					monthly_type_counts[type_id] = int(monthly_type_counts.get(type_id, 0)) + 1
	var final_rows: Array[Dictionary] = ViewModel.build_auto_rows(reader, catalog, country_id)
	var has_real_migration_recommendation := false
	for row in final_rows:
		if row.get("advisor_suggested", false) and row.get("advisor_need_kind") == "negative_net_migration":
			has_real_migration_recommendation = true
	_check(closed_months >= 11 and int(monthly_type_counts.get("ECONOMIC_SITE", 0)) > 0
		and has_real_migration_recommendation,
		"real Polish monthly data produces an explainable migration recommendation after day one")
	print("REAL_MONTHLY_SUMMARY months=%d date=%s types=%s" % [
		closed_months, engine.get_current_date(), JSON.stringify(monthly_type_counts)])


func _test_panel_and_main_integration() -> void:
	var fixture = MapFixture.new()
	var viewport := SubViewport.new()
	viewport.size = SIZES[0]
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var main = MainScene.instantiate()
	if main.get_script() == null:
		printerr("Main scene script failed to load for region comparison")
		quit(1)
		return
	var real := "--real" in OS.get_cmdline_user_args()
	if not real:
		if fixture.setup() != OK or fixture.load_mesh(fixture.source) != OK:
			printerr("Cannot prepare region comparison UI fixture")
			quit(1)
			return
		fixture.remove_map_labels()
		main.data_directory = fixture.directory
	else:
		main.data_directory = main.LEGACY_POLAND_DATA_DIRECTORY
	viewport.add_child(main)
	await _settle()
	if not main._data_initialized:
		printerr("Region comparison main scene did not initialize")
		quit(1)
		return

	var reader = main.simulation_engine.get_reader()
	var catalog = main.simulation_engine._catalog
	var country_id: String = main.simulation_engine.get_country_id()
	var panel = main._region_comparison_panel
	if "--real" in OS.get_cmdline_user_args():
		var automatic_rows: Array[Dictionary] = ViewModel.build_auto_rows(reader, catalog, country_id)
		_check(automatic_rows.size() == 16,
			"production scenario automatic advisor evaluates all 16 Polish voivodeships")
		_check(main.simulation_engine.get_current_date() == main.simulation_engine.get_start_date()
			and main.simulation_engine.get_current_date().ends_with("-01-01")
			and reader.get_last_month_summary().is_empty(),
			"real Polish campaign day one is diagnosed without a closed-month report")
		for automatic_row in automatic_rows:
			_check(automatic_row.get("advisor_options", []).size() == 9,
				"production scenario evaluates all nine project and scale choices for %s" % automatic_row.get("region_name", "region"))
			_check(automatic_row.get("advisor_diagnostic_status", "") in [
				"confirmed_problem", "opportunity", "missing_data", "no_need"],
				"real Polish day-one diagnosis classifies %s without inventing employment data" % automatic_row.get("region_name", "region"))
		var real_recommendations := []
		for automatic_row in automatic_rows:
			if automatic_row.get("advisor_suggested", false):
				real_recommendations.append([automatic_row.get("region_name"), automatic_row.get("advisor_project_type_id"), automatic_row.get("advisor_scale"), automatic_row.get("advisor_problem_text")])
		print("REAL_SCENARIO date=%s start=%s closed=%s recommendations=%s" % [reader.get_current_date(), main.simulation_engine.get_start_date(), JSON.stringify(reader.get_last_month_summary().get("end_date", "")), JSON.stringify(real_recommendations)])
		await _test_real_polish_completion_and_fast_clock(main, reader, catalog, country_id)
	_check(is_instance_valid(panel) and is_instance_valid(main.get_node("TopBar").get_navigation_item_button(201)),
		"comparison panel is accessible from the campaign HUD")
	var display_data: Dictionary = {}
	if real:
		var real_rows := ViewModel.build_rows(reader, catalog, country_id)
		_check(real_rows.size() == 16,
			"production scenario ranks all 16 active Polish voivodeships")
	else:
		display_data = _make_test_data(true)
		display_data.reader.regional_signals.assign([{"signal_id": "infrastructure_gap:TEST-02:T",
			"event_id": "REGIONAL_PROBLEM:infrastructure_gap:TEST-02:T:2025-02-28",
			"signal_type": "infrastructure_gap", "scope": "region", "region_id": "TEST-02",
			"country_id": "T", "title": "Infrastruktura poniżej średniej",
			"metric_label": "Różnica infrastruktury od średniej",
			"threshold_label": "10 pkt poniżej średniej",
			"context": "Okres: 01.02.2025–28.02.2025.",
			"evaluation_status": "unavailable",
			"evaluation_unavailable_since_date": "2025-03-31"},
			{"signal_id": "infrastructure_gap:TEST-03:T",
			"event_id": "REGIONAL_PROBLEM:infrastructure_gap:TEST-03:T:2025-02-28",
			"signal_type": "infrastructure_gap", "scope": "region", "region_id": "TEST-03",
			"country_id": "T", "title": "Confirmed issue", "metric_label": "Gap",
			"threshold_label": "10 points", "context": "Closed month",
			"evaluation_status": "confirmed"}])
		panel.configure(display_data.reader, display_data.catalog, "T")
		_check(panel.get_advisor_mode() == ViewModel.MODE_AUTOMATIC
			and panel.get_mode_option().get_item_text(0) == "Automatyczny doradca"
			and panel.get_mode_option().get_item_text(1).contains("zaawansowane"),
			"automatic advisor is the default and manual comparison remains available")
		panel.get_mode_option().select(1)
		panel.get_mode_option().item_selected.emit(1)

	var original_ui_scale: float = main._user_ui_scale
	var refresh_before_open: int = panel.get_refresh_count()
	main._user_ui_scale = 0.8
	main._apply_ui_scale()
	main.get_node("TopBar").get_navigation_item_button(201).pressed.emit()
	await _settle()
	var opened_rect: Rect2 = panel.get_global_rect()
	var opened_safe_top := 16.0
	var opened_top_bar := main.get_node_or_null("TopBar") as Control
	if is_instance_valid(opened_top_bar) and opened_top_bar.visible:
		opened_safe_top = maxf(opened_safe_top, opened_top_bar.get_global_rect().end.y + 8.0)
	var opened_safe_bottom := float(SIZES[0].y) - 16.0
	var opened_scale_overlay := main.get_node_or_null("MapScaleOverlay") as Control
	if is_instance_valid(opened_scale_overlay) and opened_scale_overlay.visible:
		opened_safe_bottom = minf(opened_safe_bottom,
			opened_scale_overlay.get_global_rect().position.y - 8.0)
	_check(panel.visible and panel.get_refresh_count() == refresh_before_open + 1,
		"opening recalculates advisor data without a resolution change")
	_check(opened_rect.position.y >= opened_safe_top - 1.0
		and opened_rect.end.y >= opened_safe_bottom - 1.0
		and opened_rect.end.y <= opened_safe_bottom + 1.0,
		"opening recalculates comparison height at the current UI scale without a resolution change")
	panel.close_panel()
	main._user_ui_scale = original_ui_scale
	main._apply_ui_scale()
	main._on_main_resized()
	main.get_node("TopBar").get_navigation_item_button(201).pressed.emit()
	await _settle()
	_check(panel.visible and panel.get_row_buttons().size() == 16,
		"opening the HUD action shows all 16 comparison rows")
	await _test_comparison_scroll_input(viewport, main, panel)
	if not real:
		panel.get_mode_option().select(0)
		panel.get_mode_option().item_selected.emit(0)
		await _settle()
		var automatic_quote_calls: int = display_data.reader.quote_calls.size()
		var automatic_refresh_count: int = panel.get_refresh_count()
		display_data.reader.investment_budget = 4_999_999_999
		panel.on_investment_budget_changed("T", display_data.reader.investment_budget)
		await _settle()
		_check(panel.get_refresh_count() == automatic_refresh_count,
			"automatic advisor ignores budget changes that stay within the same availability band")
		display_data.reader.investment_budget = 499_999_999
		panel.on_investment_budget_changed("T", display_data.reader.investment_budget)
		await _settle()
		_check(panel.get_refresh_count() == automatic_refresh_count + 1
			and display_data.reader.quote_calls.size() - automatic_quote_calls == 48,
			"crossing the large-project budget threshold refreshes only the 48 large quotes")
		var large_crossing_calls: int = display_data.reader.quote_calls.size()
		automatic_refresh_count = panel.get_refresh_count()
		display_data.reader.investment_budget = 400_000_000
		panel.on_investment_budget_changed("T", display_data.reader.investment_budget)
		await _settle()
		_check(panel.get_refresh_count() == automatic_refresh_count
			and display_data.reader.quote_calls.size() == large_crossing_calls,
			"budget movement within the same large-unaffordable band performs no quote work")
		display_data.reader.investment_budget = 5_000_000_000
		panel.on_investment_budget_changed("T", display_data.reader.investment_budget)
		await _settle()
		var main_investment_callback := Callable(main, "_open_investment_dialog")
		if panel.investment_requested.is_connected(main_investment_callback):
			panel.investment_requested.disconnect(main_investment_callback)
		var auto_rows: Array[Dictionary] = panel.get_rows()
		var auto_site: Dictionary = _find_row(auto_rows, "TEST-04")
		var auto_global_best: Dictionary = {}
		for auto_row in auto_rows:
			if auto_row.get("advisor_global_best", false):
				auto_global_best = auto_row
		var auto_launches: Array[Dictionary] = []
		panel.investment_requested.connect(func(target_region_id: String,
				preferred_type_id: String, preferred_scale_id: String) -> void:
			auto_launches.append({"region_id": target_region_id,
				"type_id": preferred_type_id, "scale_id": preferred_scale_id}))
		var auto_site_button: Button = panel.get_investment_button("TEST-04")
		if auto_site_button != null:
			auto_site_button.pressed.emit()
		_check(auto_rows.size() == 16 and auto_site.get("advisor_suggested", false)
			and auto_site.get("advisor_project_type_id") == "ECONOMIC_SITE"
			and auto_launches.size() == 1
			and auto_launches[0].get("region_id") == "TEST-04"
			and auto_launches[0].get("type_id") == auto_site.get("advisor_project_type_id")
			and auto_launches[0].get("scale_id") == auto_site.get("advisor_scale"),
			"automatic row action sends the exact regional recommendation into the shared investment flow")
		var global_button: Button = panel.get_recommendation_button()
		if global_button.visible:
			global_button.pressed.emit()
		_check(not auto_global_best.is_empty() and global_button.visible
			and auto_launches.size() == 2
			and auto_launches[1].get("region_id") == auto_global_best.get("region_id")
			and auto_launches[1].get("type_id") == auto_global_best.get("advisor_project_type_id")
			and auto_launches[1].get("scale_id") == auto_global_best.get("advisor_scale")
			and panel.get_advisor_summary().contains("Tereny inwestycyjne")
			and panel.get_advisor_summary().contains("Problem:")
			and panel.get_advisor_summary().contains("Koszt:")
			and panel.get_advisor_summary().contains("Przewidywany efekt:"),
			"the top tile shows the best region, issue, project, cost, duration and effect")
		var expanded_button: Button = panel._details_buttons.get("TEST-03")
		if expanded_button != null:
			expanded_button.pressed.emit()
		for region_id in display_data.reader.region_ids:
			display_data.reader.infrastructure[region_id] = 70
		display_data.reader.infrastructure["TEST-03"] = 45
		display_data.reader.regional_signals.assign([{"signal_type": "infrastructure_gap",
			"scope": "region", "region_id": "TEST-03", "evaluation_status": "confirmed",
			"metric_value": 25, "evaluation_date": "2025-02-28", "period_end_date": "2025-02-28"}])
		panel.queue_reader_refresh()
		await _settle()
		var refreshed_auto_row: Dictionary = _find_row(panel.get_rows(), "TEST-03")
		_check(refreshed_auto_row.get("advisor_project_type_id") == "TRANSPORT"
			and refreshed_auto_row.get("advisor_scale") == "MEDIUM",
			"visible automatic recommendations refresh their type and scale after regional need changes")
		var preserved_details: Variant = panel._details_panels.get("TEST-03")
		_check(is_instance_valid(preserved_details) and preserved_details.visible,
			"expanded row details stay open after recommendation data refresh")
		var refresh_before_reopen: int = panel.get_refresh_count()
		panel.close_panel()
		display_data.reader.infrastructure["TEST-03"] = 75
		display_data.reader.housing["TEST-03"]["available_housing_people"] = 0
		display_data.reader.housing["TEST-03"]["housing_capacity_people"] = display_data.reader.populations["TEST-03"]
		display_data.reader.regional_signals.assign([{"signal_type": "blocked_housing_capacity",
			"scope": "region", "region_id": "TEST-03", "evaluation_status": "confirmed", "metric_value": 0}])
		main.get_node("TopBar").get_navigation_item_button(201).pressed.emit()
		await _settle()
		var reopened_auto_row: Dictionary = _find_row(panel.get_rows(), "TEST-03")
		_check(panel.visible and panel.get_refresh_count() == refresh_before_reopen + 1
			and reopened_auto_row.get("advisor_project_type_id") == "HOUSING"
			and reopened_auto_row.get("advisor_scale") == "SMALL",
			"reopening re-reads changed regional need and refreshes the recommendation without a screen resize")
		var date_reopen_quote_calls: int = display_data.reader.quote_calls.size()
		var date_reopen_refresh_count: int = panel.get_refresh_count()
		var date_reopen_quote_calculations := int(panel._quote_cache.get("__stats", {}).get("quote_calculations", 0))
		var date_reopen_forecast_calculations := int(panel._forecast_cache.get("__stats", {}).get("forecast_calculations", 0))
		var date_reopen_signature: String = panel._reader_input_signature
		panel.close_panel()
		display_data.reader.current_date = "2025-03-22"
		main.simulation_engine.date_changed.emit("2025-03-22")
		await _settle()
		main.get_node("TopBar").get_navigation_item_button(201).pressed.emit()
		await _settle()
		_check(panel._reader_input_signature == date_reopen_signature
			and _all_quote_dates_match(panel.get_rows(), "2025-03-22")
			and panel.get_refresh_count() == date_reopen_refresh_count
			and display_data.reader.quote_calls.size() == date_reopen_quote_calls
			and int(panel._quote_cache.get("__stats", {}).get("quote_calculations", 0)) == date_reopen_quote_calculations
			and int(panel._forecast_cache.get("__stats", {}).get("forecast_calculations", 0)) == date_reopen_forecast_calculations,
			"reopening after same-month date changes refreshes every quote term without recalculating quotes or forecasts")
		panel.get_mode_option().select(1)
		panel.get_mode_option().item_selected.emit(1)
		await _settle()
		if not panel.investment_requested.is_connected(main_investment_callback):
			panel.investment_requested.connect(main_investment_callback)
		var advisor_camera_position: Vector2 = main.camera.camera_state.position
		var advisor_scale_before: float = main.camera.get_effective_scale()
		var advisor_budget_before: int = display_data.reader.investment_budget
		var advisor_infrastructure_before: Dictionary = display_data.reader.infrastructure.duplicate(true)
		_check(panel.get_priority_option().item_count == 3
			and panel.get_project_type_option().item_count == 3
			and panel.get_advisor_priority() == ViewModel.PRIORITY_PRODUCTION
			and panel.get_advisor_scale() == "SMALL"
			and panel.get_advisor_project_type_id() == "TRANSPORT"
			and panel.get_scale_option().get_item_text(0) == "Mała"
			and panel.get_scale_option().get_item_text(1) == "Średnia"
			and panel.get_scale_option().get_item_text(2) == "Duża",
			"advisor defaults to transport and shows Polish names for every scale")
		panel.get_priority_option().select(1)
		panel.get_priority_option().item_selected.emit(1)
		panel.get_scale_option().select(1)
		panel.get_scale_option().item_selected.emit(1)
		await _settle()
		_check(panel.get_advisor_priority() == ViewModel.PRIORITY_MIGRATION
			and panel.get_advisor_scale() == "MEDIUM"
			and _find_suggested_row(panel.get_rows()).get("region_id") != "TEST-00",
			"changing priority and scale refreshes the same comparison table")
		panel.get_project_type_option().select(1)
		panel.get_project_type_option().item_selected.emit(1)
		await _settle()
		_check(panel.get_advisor_project_type_id() == "ECONOMIC_SITE"
			and _find_row(panel.get_rows(), "TEST-02").get("investment_quote", {}).get("investment_type_id") == "ECONOMIC_SITE",
			"switching project type refreshes every region with an economic-site quote")
		panel.get_project_type_option().select(0)
		panel.get_project_type_option().item_selected.emit(0)
		await _settle()
		var advisor_launches: Array[Dictionary] = []
		panel.investment_requested.connect(func(target_region_id: String,
				preferred_type_id: String, preferred_scale_id: String) -> void:
			advisor_launches.append({"region_id": target_region_id,
				"type_id": preferred_type_id, "scale_id": preferred_scale_id}))
		var advisor_investment_button: Button = panel.get_investment_button("TEST-02")
		_check(advisor_investment_button != null and advisor_investment_button.text == "Inwestuj",
			"each comparison row has a direct investment-dialog action")
		if advisor_investment_button != null:
			advisor_investment_button.pressed.emit()
		_check(advisor_launches.size() == 1
			and advisor_launches[0].get("region_id") == "TEST-02"
			and advisor_launches[0].get("type_id") == "TRANSPORT"
			and advisor_launches[0].get("scale_id") == "MEDIUM",
			"the comparison action carries its region and selected transport quote to the shared dialog")
		_check(display_data.reader.investment_budget == advisor_budget_before
			and display_data.reader.infrastructure == advisor_infrastructure_before
			and main.camera.camera_state.position.is_equal_approx(advisor_camera_position)
			and is_equal_approx(main.camera.get_effective_scale(), advisor_scale_before),
			"advisor comparison does not spend funds, change infrastructure or move the camera")
		_check(panel.get_program_context().contains("priorytet")
			and panel.get_row_button("TEST-02").tooltip_text.contains("wolne miejsca"),
			"the existing ranking explains its program context and per-region migration constraints")
		panel.get_priority_option().select(0)
		panel.get_priority_option().item_selected.emit(0)
		await _settle()
		_check(panel.get_advisor_summary().contains("rosnące, stabilne ID regionu"),
			"the advisor explains its stable region-ID tie break in the visible summary")
		var missing_migration_display := _make_test_data(true)
		missing_migration_display.reader.states["TEST-02"].population = null
		panel.configure(missing_migration_display.reader, missing_migration_display.catalog, "T")
		panel.get_priority_option().select(1)
		panel.get_priority_option().item_selected.emit(1)
		await _settle()
		var missing_migration_cell: Label = panel._advisor_labels_by_region.get("TEST-02")
		_check(missing_migration_cell != null
			and missing_migration_cell.text.contains("Model migracji niedostępny")
			and missing_migration_cell.text.contains("ludności regionu TEST-02")
			and not missing_migration_cell.text.contains("0 zgodnych źródeł"),
			"missing migration inputs show their cause without implying zero potential")
		var zero_potential_display := _make_test_data(true)
		for region_id in zero_potential_display.reader.region_ids:
			var infrastructure := 99 if region_id != "TEST-02" else 20
			zero_potential_display.reader.infrastructure[region_id] = infrastructure
			for scale in ["SMALL", "MEDIUM", "LARGE"]:
				var quote: Dictionary = zero_potential_display.reader.quotes_by_scale[scale][region_id]
				quote["current_index"] = infrastructure
				quote["predicted_index"] = infrastructure + int(quote.get("infrastructure_gain", 0))
		panel.configure(zero_potential_display.reader, zero_potential_display.catalog, "T")
		await _settle()
		var zero_potential_cell: Label = panel._advisor_labels_by_region.get("TEST-02")
		_check(zero_potential_cell != null
			and zero_potential_cell.text.contains("0 zgodnych źródeł ekonomicznych")
			and zero_potential_cell.text.contains("0 źródeł"),
			"a measured zero migration potential is shown as zero with its distinct reason")
		display_data.reader.regional_signals.assign([{
			"signal_type": "infrastructure_gap", "scope": "region",
			"region_id": "TEST-02", "title": "Infrastructure signal",
			"metric_label": "Measured gap", "threshold_label": "10 points",
			"context": "Okres: 01.02.2025–28.02.2025.",
			"evaluation_status": "unavailable",
			"evaluation_unavailable_since_date": "2025-03-31"}, {
			"signal_type": "infrastructure_gap", "scope": "region",
			"region_id": "TEST-03", "title": "Confirmed issue",
			"metric_label": "Gap", "threshold_label": "10 points",
			"context": "Closed month", "evaluation_status": "confirmed"}])
		panel.configure(display_data.reader, display_data.catalog, "T")
		await _settle()
		panel.get_priority_option().select(0)
		panel.get_priority_option().item_selected.emit(0)
		panel.get_scale_option().select(0)
		panel.get_scale_option().item_selected.emit(0)
		await _settle()
		_check(panel._format_advisor_details(_find_row(panel.get_rows(), "TEST-02"))
			.contains("Uwaga: saldo netto maleje"),
			"production details visibly flag a negative daily net funds delta")
		var best_button: Button = panel.get_recommendation_button()
		var details_button: Button = panel._details_buttons.get("TEST-02")
		var details_label: Label = panel._advisor_labels_by_region.get("TEST-02")
		_check(best_button.visible and best_button.text == "Inwestuj"
			and panel._recommendation_title.text.contains("Shared name")
			and panel.get_advisor_summary().contains("Transport")
			and panel.get_advisor_summary().contains("Mała"),
			"best project type and Polish scale appear once in the recommendation tile summary")
		if details_button != null:
			details_button.pressed.emit()
		_check(details_label != null and details_label.visible
			and details_label.text.contains("Koszt:") and details_label.text.contains("Efekt:")
			and details_label.text.contains("Uzasadnienie:")
			and details_label.text.contains("Dodatkowe utrzymanie:")
			and details_label.text.contains("zmiana netto po utrzymaniu:"),
			"expanded project details separate cost, effect, rationale, upkeep and net funds")
		if details_button != null:
			details_button.pressed.emit()
		_check(details_label != null and not details_label.visible,
			"project details collapse after review")
		var signal_row_button: Button = panel.get_row_button("TEST-02")
		_check(signal_row_button != null and signal_row_button.tooltip_text.contains("Sygnały regionalne")
			and signal_row_button.tooltip_text.contains("Okres: 01.02.2025–28.02.2025")
			and signal_row_button.tooltip_text.contains("Niepotwierdzony")
			and signal_row_button.tooltip_text.contains("brak aktualnych danych do oceny")
			and signal_row_button.tooltip_text.contains("Brak danych od 2025-03-31"),
			"comparison identifies unavailable signals as unconfirmed due to missing current data")
		var confirmed_row: Dictionary = _find_row(panel.get_rows(), "TEST-02")
		var confirmed_style := panel.get_row_button("TEST-02").get_theme_stylebox("normal") as StyleBoxFlat
		_check(panel._confirmed_signal_count(confirmed_row) == 0
			and confirmed_style != null and confirmed_style.border_color != panel.STATUS_RED,
			"a historical signal without a fresh evaluation does not mark a current regional problem")
		var budget_refresh_count: int = panel.get_refresh_count()
		display_data.reader.investment_budget = 0
		panel.on_investment_budget_changed("T", 0)
		await _settle()
		_check(panel.get_refresh_count() == budget_refresh_count + 1
			and _find_suggested_row(panel.get_rows()).is_empty(),
			"crossing below the selected scale's budget refreshes and removes recommendations")
		var below_budget_read_count: int = display_data.reader.read_count
		panel.on_investment_budget_changed("T", 1)
		await _settle()
		_check(display_data.reader.read_count == below_budget_read_count,
			"budget updates within the same affordability range do not rebuild the table")
		display_data.reader.investment_budget = 5_000_000_000
		panel.on_investment_budget_changed("T", display_data.reader.investment_budget)
		await _settle()
		_check(panel.get_refresh_count() == budget_refresh_count + 2
			and not _find_suggested_row(panel.get_rows()).is_empty(),
			"crossing back above the selected scale's budget restores a recommendation")
	_check(not main._monthly_country_report_panel.visible,
		"comparison does not duplicate or overlap the monthly country report")
	var capture_housing_region_id := ""
	var capture_original_demography = null
	for size in SIZES:
		if real and "--capture" in OS.get_cmdline_user_args() and size == SIZES[0]:
			var strongest_region := ""
			var strongest_attractiveness := -1
			for region_id in main.simulation_engine.get_active_region_ids():
				var attractiveness: Variant = reader.get_region_attractiveness(region_id)
				if not attractiveness is int:
					continue
				var lower_attractiveness_exists := false
				for other_id in main.simulation_engine.get_active_region_ids():
					var other_attractiveness: Variant = reader.get_region_attractiveness(other_id)
					if other_id != region_id and other_attractiveness is int \
							and attractiveness - other_attractiveness >= 1:
						lower_attractiveness_exists = true
				if lower_attractiveness_exists and attractiveness > strongest_attractiveness:
					strongest_region = region_id
					strongest_attractiveness = attractiveness
			if not strongest_region.is_empty():
				var state = reader.get_region_state(strongest_region)
				if state != null and state.population != null:
					capture_housing_region_id = strongest_region
					capture_original_demography = main.simulation_engine._demography_states[strongest_region]
					main.simulation_engine._demography_states[strongest_region] = \
						RegionalDemographyState.new(strongest_region, state.population.total_population)
					panel.queue_reader_refresh()
					await _settle()
					var housing_capture_row: Dictionary = _find_row(panel.get_rows(), strongest_region)
					_check(housing_capture_row.get("advisor_project_type_id") == "HOUSING"
						and housing_capture_row.get("advisor_need_kind") == "blocked_housing_capacity"
						and housing_capture_row.get("advisor_suggested", false),
						"real Polish recommendation screenshot includes a quoted housing-capacity need")
			else:
				_check(false, "real Polish screenshot can select a region with a measured attractiveness gap")
		viewport.size = size
		main._region_comparison_panel.layout_in_viewport(size)
		await _settle()
		var rect: Rect2 = panel.get_global_rect()
		var safe_top := 16.0
		var top_bar := main.get_node_or_null("TopBar") as Control
		if is_instance_valid(top_bar) and top_bar.visible:
			safe_top = maxf(safe_top, top_bar.get_global_rect().end.y + 8.0)
		var safe_bottom := float(size.y) - 16.0
		var scale_overlay := main.get_node_or_null("MapScaleOverlay") as Control
		if is_instance_valid(scale_overlay) and scale_overlay.visible:
			safe_bottom = minf(safe_bottom, scale_overlay.get_global_rect().position.y - 8.0)
		_check(rect.position.x >= 0.0 and rect.position.y >= 0.0
			and rect.end.x <= size.x and rect.end.y <= size.y,
			"comparison layout fits %dx%d" % [size.x, size.y])
		_check(rect.position.y >= safe_top - 1.0 and rect.end.y <= safe_bottom + 1.0,
			"comparison height stays inside the available viewport below HUD at %dx%d" % [size.x, size.y])
		for key in ["region_name", "population_people", "infrastructure_index"]:
			_check(is_instance_valid(panel.get_sort_button(key)),
				"header exposes sort control for %s" % key)
		_check(panel._content.size.x <= panel._comparison_scroll.size.x + 1.0,
			"simplified comparison content fits without horizontal clipping at %dx%d" % [size.x, size.y])
		if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var output_dir := ProjectSettings.globalize_path("res://artifacts/pr-175-investment-advisor")
			DirAccess.make_dir_recursive_absolute(output_dir)
			var image := viewport.get_texture().get_image()
			var output_path := output_dir.path_join("%dx%d.png" % [size.x, size.y])
			_check(image != null and not image.is_empty() and image.save_png(output_path) == OK,
				"comparison screenshot saved for %dx%d" % [size.x, size.y])
		if real and "--capture" in OS.get_cmdline_user_args() \
				and size == SIZES[0] and not capture_housing_region_id.is_empty() \
				and capture_original_demography != null:
			main.simulation_engine._demography_states[capture_housing_region_id] = capture_original_demography
			panel.queue_reader_refresh()
			await _settle()

	var sort_button: Button = panel.get_sort_button("infrastructure_index")
	var initial_sort: String = panel.get_sort_key()
	sort_button.pressed.emit()
	_check(panel.get_sort_key() == "infrastructure_index"
		and not panel.is_sort_ascending(), "delta header starts with the largest change")
	sort_button.pressed.emit()
	_check(panel.is_sort_ascending(), "pressing the same metric toggles ascending order")
	_check(initial_sort == "population_people", "population ranking is the initial sort")

	if not real:
		panel.get_sort_button("population_people").pressed.emit()
		panel.get_sort_button("population_people").pressed.emit()
		_check(panel.get_sort_key() == "population_people" and panel.is_sort_ascending(),
			"active table sorts low to high before it is hidden")
		panel.close_panel()
		var hidden_reader_reads: int = display_data.reader.read_count
		var closed_scroll := panel.find_child("ComparisonScroll", true, false) as ScrollContainer
		await _push_comparison_wheel(viewport, closed_scroll.get_global_rect().get_center(),
			MOUSE_BUTTON_WHEEL_DOWN)
		_check(not panel.visible and display_data.reader.read_count == hidden_reader_reads,
			"wheel input with the comparison panel closed does not refresh its reader")
		var hidden_date_before := str(_find_row(panel.get_rows(), "TEST-03")
			.get("investment_quote", {}).get("end_date", ""))
		var hidden_date_label_before := str(panel._advisor_labels_by_region["TEST-03"].text)
		var refresh_data := _make_test_data(true)
		refresh_data.reader.current_date = "2025-01-02"
		refresh_data.reader.active_investments = [{"region_id": "TEST-02"}]
		refresh_data.reader.populations["TEST-01"] = null
		var investment_event_ids: Array[String] = main.simulation_engine.get_active_region_ids()
		var investment_event_order := {"region_id": investment_event_ids[0],
			"order_id": "advisor-refresh-test", "scale": "SMALL"}
		var hidden_refresh_count: int = panel.get_refresh_count()
		panel.configure(refresh_data.reader, refresh_data.catalog, "T")
		_check(refresh_data.reader.read_count == 0 and panel.get_refresh_count() == hidden_refresh_count,
			"configuring a hidden table marks it stale without reading data or rebuilding rows")
		main.simulation_engine.date_changed.emit("2025-01-02")
		await _settle()
		_check(not panel.is_visible_in_tree() and panel.is_data_dirty()
			and refresh_data.reader.read_count == 0 and panel.get_refresh_count() == hidden_refresh_count
			and str(_find_row(panel.get_rows(), "TEST-03").get("investment_quote", {}).get("end_date", "")) == hidden_date_before
			and str(panel._advisor_labels_by_region["TEST-03"].text) == hidden_date_label_before,
			"a hidden date change marks rows stale without changing quote data or visible controls")
		main.simulation_engine.economy_changed.emit("T")
		main.simulation_engine.investment_started.emit(investment_event_order)
		main.simulation_engine.investment_completed.emit(investment_event_order)
		main.simulation_engine.investment_cancelled.emit(investment_event_order, {})
		panel.queue_reader_refresh()
		refresh_data.reader.populations["TEST-02"] = 999_999
		var first_changed_ids: Array[String] = ["TEST-02"]
		var second_changed_ids: Array[String] = ["TEST-03"]
		for _notification in 32:
			main.simulation_engine.regions_changed.emit(first_changed_ids)
		await _settle()
		_check(panel.is_data_dirty() and refresh_data.reader.read_count == 0
			and panel.get_refresh_count() == hidden_refresh_count,
			"hidden month-close, investment, date, economy and region updates only mark the ranking stale")
		main.get_node("TopBar").get_navigation_item_button(201).pressed.emit()
		await _settle()
		var sorted_ids := _visible_row_ids(panel)
		_check(not panel.is_data_dirty() and panel.get_refresh_count() == hidden_refresh_count + 1
			and refresh_data.reader.read_count > 0
			and _find_row(panel.get_rows(), "TEST-02").population_people == 999_999
			and str(_find_row(panel.get_rows(), "TEST-03").get("investment_quote", {}).get("end_date", "")) == "2025-02-01"
			and str(panel._advisor_labels_by_region["TEST-03"].text).contains("01.02.2025"),
			"opening a stale table reads current values and rebuilds it exactly once")
		var diagnostic_button: Button = panel.get_row_button("TEST-02")
		var active_project_style := diagnostic_button.get_theme_stylebox("normal") as StyleBoxFlat
		_check(_find_row(panel.get_rows(), "TEST-02").get("investment_in_progress", false)
			and active_project_style != null and active_project_style.border_color == panel.STATUS_BLUE,
			"active infrastructure orders stay visibly marked in blue")
		_check(diagnostic_button.tooltip_text.contains("01.02.2025–28.02.2025")
			and diagnostic_button.tooltip_text.contains("Obecnie trwa projekt"),
			"ranking tooltip shows the closed-month period and separates the active project")
		_check(panel.get_sort_key() == "population_people" and panel.is_sort_ascending()
			and sorted_ids.size() == 16 and sorted_ids[0] == "TEST-00"
			and sorted_ids[-2] == "TEST-02" and sorted_ids[-1] == "TEST-01",
			"opening the refreshed table preserves ascending sort and null-last row order")

		var visible_refresh_count: int = panel.get_refresh_count()
		var visible_read_count: int = refresh_data.reader.read_count
		refresh_data.reader.current_date = "2025-01-03"
		main.simulation_engine.date_changed.emit("2025-01-03")
		main.simulation_engine.economy_changed.emit("T")
		var empty_changed_ids: Array[String] = []
		main.simulation_engine.regions_changed.emit(empty_changed_ids)
		await _settle()
		_check(panel.get_refresh_count() == visible_refresh_count
			and refresh_data.reader.read_count == visible_read_count and not panel.is_data_dirty()
			and str(_find_row(panel.get_rows(), "TEST-03").get("investment_quote", {}).get("end_date", "")) == "2025-02-02"
			and str(panel._advisor_labels_by_region["TEST-03"].text).contains("02.02.2025")
			and panel.get_row_button("TEST-03").tooltip_text.contains("02.02.2025"),
			"date updates the potential completion date in place without reading data or rebuilding the table")
		panel.get_project_type_option().select(2)
		panel.get_project_type_option().item_selected.emit(2)
		await _settle()
		var cancellation_refresh_count: int = panel.get_refresh_count()
		var cancellation_read_count: int = refresh_data.reader.read_count
		refresh_data.reader.populations["TEST-03"] = 90_000
		for _notification in 32:
			main.simulation_engine.regions_changed.emit(first_changed_ids)
		main.simulation_engine.investment_started.emit(investment_event_order)
		main.simulation_engine.investment_completed.emit(investment_event_order)
		main.simulation_engine.investment_cancelled.emit(investment_event_order, {})
		main.simulation_engine.regions_changed.emit(second_changed_ids)
		await _settle()
		_check(panel.get_refresh_count() == cancellation_refresh_count + 1
			and refresh_data.reader.read_count > cancellation_read_count
			and _find_row(panel.get_rows(), "TEST-03").population_people == 90_000
			and panel.get_advisor_project_type_id() == "HOUSING"
			and panel.get_sort_key() == "population_people" and panel.is_sort_ascending(),
			"month-close, cancellation and investment notifications retain the selected housing comparison")

		panel.close_panel()
		var second_hidden_count: int = panel.get_refresh_count()
		var second_hidden_read_count: int = refresh_data.reader.read_count
		refresh_data.reader.populations["TEST-02"] = 1
		for _notification in 32:
			main.simulation_engine.regions_changed.emit(first_changed_ids)
		await _settle()
		_check(panel.is_data_dirty() and panel.get_refresh_count() == second_hidden_count
			and refresh_data.reader.read_count == second_hidden_read_count,
			"closing the table prevents later changes from reading or rebuilding it")
		main.get_node("TopBar").get_navigation_item_button(201).pressed.emit()
		await _settle()
		_check(panel.get_refresh_count() == second_hidden_count + 1
			and _find_row(panel.get_rows(), "TEST-02").population_people == 1
			and panel.get_sort_key() == "population_people" and panel.is_sort_ascending(),
			"reopening after hidden changes refreshes data once without changing sort")

	panel.close_panel()
	panel.configure(reader, catalog, country_id)
	await _test_all_type_scale_dialog_routing(main, panel, reader, catalog, country_id)
	var active_ids: Array[String] = reader.get_active_region_ids()
	var region_id: String = active_ids[0]
	var before_view: Dictionary = main._capture_view_state()
	var before_scale: float = main.camera.get_effective_scale()
	main.get_node("TopBar").get_navigation_item_button(201).pressed.emit()
	await _settle()
	var row_button: Button = panel.get_row_button(region_id)
	_check(is_instance_valid(row_button), "active region has a clickable comparison row")
	if is_instance_valid(row_button):
		row_button.pressed.emit()
	await _settle()
	var after_view: Dictionary = main._capture_view_state()
	var after_scale: float = main.camera.get_effective_scale()
	_check(not panel.visible and main.selection_controller.get_selected_region_id() == region_id
		and main.region_info_controller.is_open()
		and main.region_info_controller.get_panel() == main.region_info_panel,
		"clicking a row opens the existing selected region panel")
	_check(before_view.camera_x == after_view.camera_x and before_view.camera_y == after_view.camera_y
		and is_equal_approx(before_scale, after_scale),
		"comparison row selection leaves camera position and zoom unchanged")
	var selected_position: Vector2 = main.camera.camera_state.position
	var selected_scale: float = main.camera.get_effective_scale()
	main.region_info_controller.close_panel()
	await _settle()
	_check(main.camera.camera_state.position.is_equal_approx(selected_position)
		and is_equal_approx(main.camera.get_effective_scale(), selected_scale),
		"closing region details preserves the camera view after comparison navigation")
	var same_region_view: Dictionary = main._capture_view_state()
	var same_region_scale: float = main.camera.get_effective_scale()
	main.get_node("TopBar").get_navigation_item_button(201).pressed.emit()
	await _settle()
	row_button = panel.get_row_button(region_id)
	if is_instance_valid(row_button):
		row_button.pressed.emit()
	await _settle()
	var reopened_view: Dictionary = main._capture_view_state()
	_check(main.region_info_controller.is_open()
		and same_region_view.camera_x == reopened_view.camera_x
		and same_region_view.camera_y == reopened_view.camera_y
		and is_equal_approx(same_region_scale, main.camera.get_effective_scale()),
		"clicking the already selected region reopens its details without moving the camera")
	await _test_camera_navigation_and_resize(main, panel, viewport, region_id)
	await _test_loaded_save_refresh(main, panel, reader, catalog, country_id, region_id)

	if not real:
		fixture.cleanup()
	quit(0 if _failures == 0 else 1)


func _test_all_type_scale_dialog_routing(main, panel, reader, catalog, country_id: String) -> void:
	var dialog = main._investment_dialog
	if panel.get_advisor_mode() != ViewModel.MODE_ADVANCED:
		panel.get_mode_option().select(1)
		panel.get_mode_option().item_selected.emit(1)
		await _settle()
	var starting_budget: int = reader.get_investment_budget(country_id)
	var active_ids: Array[String] = reader.get_active_region_ids()
	var checks := 0
	for type_index in panel.get_project_type_option().item_count:
		var project_type_id: String = panel.get_project_type_option().get_item_metadata(type_index)
		for scale_index in panel.get_scale_option().item_count:
			var scale_id: String = panel.get_scale_option().get_item_metadata(scale_index)
			panel.open_panel()
			panel.get_project_type_option().select(type_index)
			panel.get_project_type_option().item_selected.emit(type_index)
			panel.get_scale_option().select(scale_index)
			panel.get_scale_option().item_selected.emit(scale_index)
			await _settle()
			var chosen_region_id := ""
			if not panel.get_rows().is_empty():
				chosen_region_id = str(panel.get_rows()[0].get("region_id", ""))
			var action: Button = panel.get_investment_button(chosen_region_id)
			var suggested_row := _find_suggested_row(panel.get_rows())
			if not suggested_row.is_empty() and panel.get_recommendation_button().visible:
				chosen_region_id = str(suggested_row.get("region_id", ""))
				action = panel.get_recommendation_button()
			_check(not chosen_region_id.is_empty() and action != null,
				"%s / %s retains an explicit row action" % [project_type_id, scale_id])
			if action == null:
				continue
			var expected_quote: Dictionary = reader.quote_infrastructure_investment({
				"type": "start_infrastructure_investment", "region_id": chosen_region_id,
				"investment_type_id": project_type_id, "scale": scale_id})
			var budget_before_click: int = reader.get_investment_budget(country_id)
			action.pressed.emit()
			await _settle()
			var form = dialog.get_investment_panel()
			var dialog_quote: Dictionary = reader.quote_infrastructure_investment(form._command()) \
				if dialog.visible else {}
			_check(dialog.visible and dialog.get_region_id() == chosen_region_id
				and form.get_selected_project_type_id() == project_type_id
				and form.get_selected_scale_id() == scale_id
				and dialog_quote.get("available", false) == expected_quote.get("available", false)
				and form._confirm.disabled == not bool(expected_quote.get("available", false))
				and (expected_quote.get("available", false)
					or form.get_quote_summary_text().contains("Niedostępna:")),
				"Inwestuj routes %s / %s / %s into the existing dialog and refreshes the same quote" % [
					chosen_region_id, project_type_id, scale_id])
			_check(reader.get_investment_budget(country_id) == budget_before_click
				and reader.get_active_investment(chosen_region_id).is_empty(),
				"opening %s / %s leaves funds and orders unchanged until player approval" % [
					project_type_id, scale_id])
			checks += 1
			if dialog.visible:
				dialog.close_dialog()
			await _settle()
	_check(checks == 9 and reader.get_investment_budget(country_id) == starting_budget
		and not active_ids.is_empty(),
		"all nine type-scale pairs preserve the campaign budget and active regions")
	panel.close_panel()


func _test_comparison_scroll_input(viewport: SubViewport, main, panel) -> void:
	var scroll := panel.find_child("ComparisonScroll", true, false) as ScrollContainer
	_check(is_instance_valid(scroll), "comparison table exposes its scroll container")
	if not is_instance_valid(scroll):
		return
	var original_rows: Array[Dictionary] = panel.get_rows()
	for size in SIZES:
		for ui_scale in [0.8, 1.0, 1.2]:
			viewport.size = size
			main.size = Vector2(size)
			main._user_ui_scale = ui_scale
			main._on_main_resized()
			await _settle()
			var vertical_bar := scroll.get_v_scroll_bar()
			var horizontal_bar := scroll.get_h_scroll_bar()
			var vertical_max := maxi(0, int(vertical_bar.max_value - vertical_bar.page))
			var horizontal_max := maxi(0, int(horizontal_bar.max_value - horizontal_bar.page))
			print("COMPARISON_SCROLL %dx%d scale=%.1f rows=%d vertical_range=%d horizontal_range=%d" % [
				size.x, size.y, ui_scale, original_rows.size(), vertical_max, horizontal_max])
			_check(vertical_max > 0 and horizontal_max == 0,
				"16-row comparison scrolls vertically without horizontal overflow at %dx%d scale %.1f" % [size.x, size.y, ui_scale])
			_check(vertical_bar.visible and not horizontal_bar.visible,
				"only the necessary vertical bar is visible at %dx%d scale %.1f" % [size.x, size.y, ui_scale])
			if vertical_max <= 0:
				continue
			scroll.scroll_vertical = 0
			scroll.scroll_horizontal = 0
			await _settle()
			var point := scroll.get_global_rect().get_center()
			var camera_position: Vector2 = main.camera.camera_state.position
			var camera_zoom: float = main.camera.camera_state.target_zoom
			var selected_region_before: String = main.selection_controller.get_selected_region_id()
			await _push_comparison_wheel(viewport, point, MOUSE_BUTTON_WHEEL_UP)
			_check(scroll.scroll_vertical == 0 and scroll.scroll_horizontal == 0,
				"wheel up stays at the top without moving horizontally at %dx%d scale %.1f" % [
				size.x, size.y, ui_scale])
			await _push_comparison_wheel(viewport, point, MOUSE_BUTTON_WHEEL_DOWN)
			_check(scroll.scroll_vertical > 0 and scroll.scroll_horizontal == 0,
				"wheel down over table moves vertically at %dx%d scale %.1f (v=%d h=%d)" % [
				size.x, size.y, ui_scale, scroll.scroll_vertical, scroll.scroll_horizontal])
			var before_wheel_up := scroll.scroll_vertical
			await _push_comparison_wheel(viewport, point, MOUSE_BUTTON_WHEEL_UP)
			_check(scroll.scroll_vertical < before_wheel_up,
				"wheel up over table moves toward the top at %dx%d scale %.1f (before=%d after=%d)" % [
				size.x, size.y, ui_scale, before_wheel_up, scroll.scroll_vertical])
			scroll.scroll_vertical = vertical_max
			await _settle()
			await _push_comparison_wheel(viewport, point, MOUSE_BUTTON_WHEEL_DOWN)
			_check(scroll.scroll_vertical == vertical_max,
				"wheel down stays at the bottom of the table at %dx%d scale %.1f" % [size.x, size.y, ui_scale])
			_check(main.camera.camera_state.position.is_equal_approx(camera_position)
				and is_equal_approx(main.camera.camera_state.target_zoom, camera_zoom)
				and main.selection_controller.get_selected_region_id() == selected_region_before,
				"table wheel does not change map view or selection at %dx%d scale %.1f" % [
				size.x, size.y, ui_scale])
			if size == SIZES[0] and is_equal_approx(ui_scale, 1.0):
				var panel_header_point: Vector2 = panel.get_global_rect().position + Vector2(70.0, 24.0)
				await _push_comparison_wheel(viewport, panel_header_point, MOUSE_BUTTON_WHEEL_DOWN)
				_check(main.camera.camera_state.position.is_equal_approx(camera_position)
					and is_equal_approx(main.camera.camera_state.target_zoom, camera_zoom),
					"wheel elsewhere on the open panel does not move the map")
				var before_horizontal := scroll.scroll_horizontal
				var before_vertical := scroll.scroll_vertical
				await _push_comparison_wheel(viewport, point, MOUSE_BUTTON_WHEEL_DOWN, true)
				_check(scroll.scroll_horizontal == before_horizontal
					and scroll.scroll_vertical == before_vertical,
					"Shift plus wheel cannot move the fitted comparison sideways")
				scroll.scroll_horizontal = 0
				var middle := int(vertical_max / 2)
				scroll.scroll_vertical = middle
				await _settle()
				var before_refresh := scroll.scroll_vertical
				panel._sort_by(panel.get_sort_key())
				await _settle()
				_check(scroll.scroll_vertical == before_refresh,
					"table refresh preserves its vertical scroll position when the range is unchanged")
				panel._sort_by(panel.get_sort_key())
				await _settle()
	var one_row: Array[Dictionary] = [original_rows[0]]
	panel._rows = one_row
	panel._rebuild_rows()
	await _settle()
	var no_vertical_max := scroll.get_v_scroll_bar().max_value - scroll.get_v_scroll_bar().page
	var horizontal_max := scroll.get_h_scroll_bar().max_value - scroll.get_h_scroll_bar().page
	_check(no_vertical_max <= 0.0 and horizontal_max <= 0.0,
		"one-row comparison fits without either scroll axis")
	if no_vertical_max <= 0.0 and horizontal_max <= 0.0:
		scroll.scroll_horizontal = 0
		var point := scroll.get_global_rect().position + Vector2(80.0, 100.0)
		await _push_comparison_wheel(viewport, point, MOUSE_BUTTON_WHEEL_DOWN)
		_check(scroll.scroll_horizontal == 0 and scroll.scroll_vertical == 0,
			"wheel down cannot move a one-row comparison")
		await _push_comparison_wheel(viewport, point, MOUSE_BUTTON_WHEEL_DOWN, true)
		_check(scroll.scroll_horizontal == 0 and scroll.scroll_vertical == 0,
			"Shift plus wheel cannot clip a one-row comparison")
	panel._rows = original_rows
	panel._rebuild_rows()
	scroll.scroll_horizontal = 0
	scroll.scroll_vertical = 0
	main._user_ui_scale = 1.0
	main._on_main_resized()
	viewport.size = SIZES[0]
	main.size = Vector2(SIZES[0])
	await _settle()


func _push_comparison_wheel(viewport: SubViewport, point: Vector2,
		button_index: MouseButton, shift_pressed: bool = false) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	viewport.push_input(motion, true)
	await _settle()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = button_index
	wheel.pressed = true
	wheel.factor = 1.0
	wheel.shift_pressed = shift_pressed
	wheel.position = point
	wheel.global_position = point
	viewport.push_input(wheel, true)
	await _settle()
	wheel.pressed = false
	viewport.push_input(wheel, true)
	await _settle()


func _test_camera_navigation_and_resize(main, panel, viewport: SubViewport, region_id: String) -> void:
	var top = main.get_node("TopBar")
	for index in [0, 1, 2, 3, 4]:
		if main.region_info_controller.is_open():
			main.region_info_controller.close_panel()
			await _settle()
		var camera_state = main.camera.camera_state
		var zoom_values := [1.0, 2.0, 8.0, 16.0, 24.0]
		var target_zoom: float = zoom_values[index]
		var center_screen: Vector2 = camera_state.viewport_size * 0.5
		var center_map: Vector2 = camera_state.map_bounds.get_center()
		var target_position: Vector2 = center_screen - center_map * camera_state.base_scale * target_zoom
		main.camera.restore_view(target_position, target_zoom)
		if target_zoom > 1.0:
			var before_pan: Vector2 = camera_state.position
			main.camera.pan_by(Vector2(28.0, -18.0))
			_check(not camera_state.position.is_equal_approx(before_pan),
				"manual pan is applied at zoom %.1fx" % target_zoom)
		var before_selection_center: Vector2 = main.camera.screen_to_map(camera_state.viewport_size * 0.5)
		var before_selection_scale: float = main.camera.get_effective_scale()
		top.get_navigation_item_button(201).pressed.emit()
		await _settle()
		var row_button: Button = panel.get_row_button(region_id)
		if is_instance_valid(row_button):
			row_button.pressed.emit()
		await _settle()
		_check(main.camera.screen_to_map(camera_state.viewport_size * 0.5).is_equal_approx(before_selection_center)
			and is_equal_approx(main.camera.get_effective_scale(), before_selection_scale),
			"ranking selection preserves center and scale at %.1fx zoom" % target_zoom)
		if main.region_info_controller.is_open():
			main.region_info_controller.close_panel()
		await _settle()
		_check(main.camera.screen_to_map(camera_state.viewport_size * 0.5).is_equal_approx(before_selection_center)
			and is_equal_approx(main.camera.get_effective_scale(), before_selection_scale),
			"closing region details preserves the camera at %.1fx zoom" % target_zoom)

		var next_size: Vector2i = SIZES[1] if index % 2 == 0 else SIZES[0]
		var old_camera_zoom: float = camera_state.zoom
		viewport.size = next_size
		main.size = Vector2(next_size)
		await _settle()
		var after_resize_center: Vector2 = main.camera.screen_to_map(camera_state.viewport_size * 0.5)
		_check(after_resize_center.is_equal_approx(before_selection_center)
			and is_equal_approx(camera_state.zoom, old_camera_zoom),
			"resolution change preserves map center and relative zoom at %.1fx" % target_zoom)
		var before_reopen_position: Vector2 = camera_state.position
		var before_reopen_scale: float = main.camera.get_effective_scale()
		top.get_navigation_item_button(201).pressed.emit()
		await _settle()
		_check(panel.visible and camera_state.position.is_equal_approx(before_reopen_position)
			and is_equal_approx(main.camera.get_effective_scale(), before_reopen_scale),
			"reopening comparison preserves camera after resize at %.1fx" % target_zoom)
		panel.close_panel()
		main.size = Vector2(SIZES[0])
		viewport.size = SIZES[0]
		await _settle()


func _test_loaded_save_refresh(main, panel, reader, catalog, country_id: String, region_id: String) -> void:
	var save_directory := "res://.godot/region-comparison-save-%d" % Time.get_ticks_usec()
	var repository = Repository.new(save_directory)
	main._save_service.repository = repository
	var original_state: Dictionary = main.simulation_engine.export_save_state()
	var saved_state: Dictionary = original_state.duplicate(true)
	var saved_infrastructure := -1
	for row in saved_state.regions:
		if row.get("region_id") != region_id:
			continue
		var current_value: int = row.infrastructure_index
		saved_infrastructure = current_value + 1 if current_value < 100 else current_value - 1
		row.infrastructure_index = saved_infrastructure
		break
	var changed_state_result: Error = main.simulation_engine.restore_save_state(saved_state)
	_check(saved_infrastructure >= 0 and changed_state_result == OK,
		"save-load regression fixture prepares one changed regional metric")
	var saved: Dictionary = main._save_service.save("slot_01", main.simulation_engine,
		main.simulation_runner.clock, "Test porównania", main._save_compatibility,
		main._capture_view_state())
	_check(saved.get("success", false), "comparison save-load fixture writes a valid campaign save")
	var original_restore_result: Error = main.simulation_engine.restore_save_state(original_state)
	_check(original_restore_result == OK, "comparison save-load fixture restores its starting campaign")
	panel.close_panel()
	panel.configure(reader, catalog, country_id)
	panel.open_panel()
	await _settle()
	panel.close_panel()
	var refresh_count_before_load: int = panel.get_refresh_count()
	var loaded: Dictionary = main.restore_campaign("slot_01")
	await _settle()
	_check(loaded.get("success", false) and panel.is_data_dirty()
		and panel.get_refresh_count() == refresh_count_before_load,
		"loading a campaign marks a hidden comparison stale without rebuilding rows")
	panel.open_panel()
	await _settle()
	var loaded_row := _find_row(panel.get_rows(), region_id)
	_check(panel.get_refresh_count() == refresh_count_before_load + 1
		and loaded_row.get("infrastructure_index") == saved_infrastructure
		and panel.get_advisor_project_type_id() == "HOUSING",
		"opening comparison after save load displays restored data and retains the selected type")
	main._save_service.repository = Repository.new()
	for path in [repository.slot_path("slot_01"), repository.slot_path("slot_01") + ".tmp",
			repository.slot_path("slot_01") + ".bak"]:
		var absolute_path := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(absolute_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_directory))
	panel.close_panel()


func _visible_row_ids(panel) -> Array[String]:
	var result: Array[String] = []
	for child in panel._table.get_children():
		if child is PanelContainer:
			result.append(str(child.name).trim_prefix("ComparisonRow_"))
	return result


func _all_quote_dates_match(rows: Array[Dictionary], current_date: String) -> bool:
	for row in rows:
		if not _quote_date_matches(row.get("investment_quote", {}), current_date):
			return false
		var options: Variant = row.get("advisor_options", [])
		if options is Array:
			for option in options:
				if option is Dictionary and not _quote_date_matches(
					option.get("investment_quote", {}), current_date):
					return false
	return true


func _quote_date_matches(quote: Dictionary, current_date: String) -> bool:
	var duration: Variant = quote.get("duration_days")
	if not duration is int or duration < 1:
		return str(quote.get("end_date", "")).is_empty()
	var expected_end_date := current_date
	for _day in duration:
		expected_end_date = Calendar.next_day(expected_end_date)
		if expected_end_date.is_empty():
			return false
	return str(quote.get("end_date", "")) == expected_end_date


func _make_test_data(with_closed_month: bool) -> Dictionary:
	var catalog := TestCatalog.new()
	var reader := TestReader.new()
	for index in 16:
		var region_id := "TEST-%02d" % index
		var region_name := "Region %02d" % index
		var population := 50_000 + index * 1_000
		var infrastructure := 20 + index
		var production := 1_000_000 + index * 50_000
		if index == 0:
			population = 0
			production = 0
		if index in [2, 3]:
			region_name = "Shared name"
			population = 52_000
			infrastructure = 22
			production = 1_100_000
		var region := TestRegion.new(region_id, region_name, "T", 1)
		catalog.regions[region_id] = region
		reader.region_ids.append(region_id)
		reader.populations[region_id] = population
		reader.infrastructure[region_id] = infrastructure
		reader.economies[region_id] = {"success": true, "complete": true,
			"daily_production_pln": production, "daily_tax_revenue_pln": production / 10}
		var housing_capacity := population + 10_000
		reader.housing[region_id] = {"housing_capacity_people": housing_capacity,
			"available_housing_people": housing_capacity - population}
		if index == 0:
			housing_capacity = population
			reader.housing[region_id] = {"housing_capacity_people": housing_capacity,
				"available_housing_people": 0}
		reader.migration[region_id] = {"net_migration": 0}
		var workforce_capacity := int(population * 0.8)
		reader.states[region_id] = TestRegionState.new(
			TestPopulation.new(population, workforce_capacity), infrastructure)
		var production_delta := 300 + index * 10
		if index == 2:
			production_delta = 900
		elif index == 15:
			production_delta = 100
		for project_type_id in ["TRANSPORT", "ECONOMIC_SITE", "HOUSING"]:
			reader.quotes_by_type_and_scale[project_type_id] = reader.quotes_by_type_and_scale.get(project_type_id, {})
			for scale in ["SMALL", "MEDIUM", "LARGE"]:
				var scale_data: Dictionary = InvestmentConfig.get_scale(scale)
				var scale_effect: Dictionary = InvestmentConfig.get_effect(project_type_id, scale)
				var scale_multiplier := 1 if scale == "SMALL" else (3 if scale == "MEDIUM" else 5)
				var scaled_production_delta := production_delta * scale_multiplier
				var employment_delta := int(population * int(scale_effect.get("employment_bonus_bps", 0)) / 10_000.0)
				var current_employed := int(population * 0.45)
				var predicted_employed := mini(current_employed + employment_delta,
					int(reader.states[region_id].population.workforce_capacity))
				if project_type_id == "ECONOMIC_SITE":
					scaled_production_delta = maxi(0, predicted_employed - current_employed) * 1_000
				elif project_type_id == "HOUSING":
					scaled_production_delta = 0
				var maintenance := 2_000 * scale_multiplier \
					if project_type_id == "TRANSPORT" else 0
				var current_housing: int = int(reader.housing[region_id].get("housing_capacity_people", 0))
				var quote := {
					"available": true, "reason": "", "cost_pln": scale_data.cost_pln,
					"duration_days": scale_data.duration_days, "end_date": "2025-03-30",
				"current_index": infrastructure,
				"predicted_index": infrastructure + int(scale_effect.get("infrastructure_gain", 0)),
				"infrastructure_gain": int(scale_effect.get("infrastructure_gain", 0)),
				"current_employment_bonus_bps": 0,
				"predicted_employment_bonus_bps": int(scale_effect.get("employment_bonus_bps", 0)),
				"current_housing_capacity_people": current_housing,
				"predicted_housing_capacity_people": current_housing + int(scale_effect.get("housing_capacity_people", 0)),
				"housing_capacity_people": int(scale_effect.get("housing_capacity_people", 0)),
				"employment_bonus_bps": int(scale_effect.get("employment_bonus_bps", 0)),
				"available_workforce_people": int(reader.states[region_id].population.workforce_capacity),
				"current_employed_people": current_employed,
				"predicted_employed_people": predicted_employed,
				"production_delta_pln": scaled_production_delta,
				"tax_delta_pln": int(scaled_production_delta / 10),
				"investment_delta_pln": int(scaled_production_delta / 100),
				"daily_maintenance_delta_pln": maintenance,
				"daily_available_funds_delta_pln": int(scaled_production_delta / 100) - maintenance,
				}
				var scale_map: Dictionary = reader.quotes_by_type_and_scale[project_type_id]
				scale_map[scale] = scale_map.get(scale, {})
				scale_map[scale][region_id] = quote
				reader.quotes_by_type_and_scale[project_type_id] = scale_map
				if project_type_id == "TRANSPORT":
					reader.quotes_by_scale[scale] = reader.quotes_by_scale.get(scale, {})
					reader.quotes_by_scale[scale][region_id] = quote
	if not with_closed_month:
		reader.populations["TEST-01"] = null
		reader.infrastructure["TEST-01"] = null
		reader.economies["TEST-01"] = {"success": true, "complete": false}
		reader.housing["TEST-01"] = {"housing_capacity_people": null,
			"available_housing_people": null}
		reader.states["TEST-01"] = TestRegionState.new(null, 21)
		reader.migration["TEST-00"] = {}
		reader.monthly_report = {}
		return {"catalog": catalog, "reader": reader}
	var production_rows := {}
	for region_id in reader.region_ids:
		var economy: Dictionary = reader.economies[region_id]
		production_rows[region_id] = {"region_id": region_id,
			"production_pln": economy.daily_production_pln * 31,
			"days_observed": 31, "complete": true}
	reader.monthly_report = {"end_date": "2025-02-28",
		"period_start_date": "2025-02-01",
		"monthly_data_complete": true,
		"production_by_region": production_rows,
		"production_comparison": {"available": true,
			"largest_increases": [{"region_id": "TEST-02", "change_pln_per_day": 500}],
			"largest_decreases": [{"region_id": "TEST-03", "change_pln_per_day": -200}],
			"unchanged_regions": 14}}
	reader.migration["TEST-00"] = {"net_migration": 0}
	reader.migration["TEST-02"] = {"net_migration": 120}
	reader.migration["TEST-03"] = {"net_migration": -120}
	reader.migration["TEST-04"] = {"net_migration": 0}
	var migration_regions := {}
	for index in reader.region_ids.size():
		var region_id: String = reader.region_ids[index]
		var population: Variant = reader.populations[region_id]
		var incoming := 0
		var outgoing := 0
		var economic_incoming := 0
		var economic_outgoing := 0
		var spontaneous_incoming := 0
		var spontaneous_outgoing := 0
		if region_id == "TEST-02":
			incoming = 120
			economic_incoming = 120
		elif region_id == "TEST-03":
			outgoing = 120
			economic_outgoing = 120
		elif region_id == "TEST-04":
			incoming = 100
			outgoing = 100
			economic_incoming = 70
			economic_outgoing = 30
			spontaneous_incoming = 30
			spontaneous_outgoing = 70
		var housing_capacity: int = population + 10_000
		if index == 0:
			housing_capacity = population
		var net := incoming - outgoing
		migration_regions[region_id] = {"region_id": region_id,
			"opening_population": population, "closing_population": population + net,
			"incoming_people": incoming, "outgoing_people": outgoing, "net_migration": net,
			"economic_incoming_people": economic_incoming,
			"economic_outgoing_people": economic_outgoing,
			"economic_net_migration": economic_incoming - economic_outgoing,
			"spontaneous_incoming_people": spontaneous_incoming,
			"spontaneous_outgoing_people": spontaneous_outgoing,
			"spontaneous_net_migration": spontaneous_incoming - spontaneous_outgoing,
			"housing_capacity_people": housing_capacity,
			"opening_available_housing_people": housing_capacity - population,
			"available_housing_people": housing_capacity - population - net,
			"attractiveness_score": reader.infrastructure[region_id], "data_complete": true,
			"eligible_destination_count": 0, "potential_outflow_before_reserve_people": 0,
			"potential_outflow_people": 0, "eligible_incoming_source_count": 0,
			"potential_incoming_source_count": 0, "spontaneous_rate_bps": 1,
			"spontaneous_potential_outflow_people": 0,
			"spontaneous_remaining_outflow_capacity_people": 100,
			"spontaneous_eligible_destination_count": 0,
			"spontaneous_available_destination_capacity_people": 0,
			"spontaneous_eligible_incoming_source_count": 0,
			"spontaneous_potential_incoming_source_count": 0,
			"workforce_capacity_delta": 0}
	reader.monthly_report["migration"] = {"schema_version": 2,
		"country": {"data_complete": true, "economic_incoming_people": 190,
		"economic_outgoing_people": 150, "economic_net_migration": 40,
		"spontaneous_incoming_people": 30, "spontaneous_outgoing_people": 70,
		"spontaneous_net_migration": -40, "spontaneous_min_bps": 1,
		"spontaneous_max_bps": 2, "total_internal_migrants": 220, "unknown_regions": 0},
		"regions": migration_regions, "flows": []}
	return {"catalog": catalog, "reader": reader}


func _find_row(rows: Array, region_id: String) -> Dictionary:
	for row in rows:
		if row is Dictionary and row.get("region_id") == region_id:
			return row
	return {}


func _find_suggested_row(rows: Array) -> Dictionary:
	for row in rows:
		if row is Dictionary and row.get("advisor_suggested", false):
			return row
	return {}


func _index_of(rows: Array, region_id: String) -> int:
	for index in rows.size():
		if rows[index].get("region_id") == region_id:
			return index
	return -1


func _is_sorted(rows: Array, key: String, ascending: bool) -> bool:
	for index in range(1, rows.size()):
		var previous: Dictionary = rows[index - 1]
		var current: Dictionary = rows[index]
		var previous_value: Variant = previous.get(key)
		var current_value: Variant = current.get(key)
		if previous_value == null:
			if current_value != null:
				return false
			if str(previous.region_id) > str(current.region_id):
				return false
			continue
		if current_value == null:
			continue
		var comparison := 0
		if previous_value is String and current_value is String:
			var left: String = previous_value.to_lower()
			var right: String = current_value.to_lower()
			comparison = -1 if left < right else (1 if left > right else 0)
		else:
			var left_number := float(previous_value)
			var right_number := float(current_value)
			comparison = -1 if left_number < right_number else (1 if left_number > right_number else 0)
		if comparison == 0:
			if str(previous.region_id) > str(current.region_id):
				return false
		elif ascending and comparison > 0:
			return false
		elif not ascending and comparison < 0:
			return false
	return true
