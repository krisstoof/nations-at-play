extends RefCounted
class_name RegionComparisonViewModel

const MigrationPlanner = preload("res://scripts/simulation/migration_planner.gd")
const MigrationConfig = preload("res://scripts/simulation/migration_config.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const RegionalProblemSignalMonitor = preload("res://scripts/simulation/regional_problem_signal_monitor.gd")
const DevelopmentProgram = preload("res://scripts/domain/world/development_program.gd")
const Money = preload("res://scripts/ui/finance_format.gd")
const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const Calendar = preload("res://scripts/simulation/simulation_calendar.gd")
const GeographicNameResolver = preload("res://scripts/data/geographic_name_resolver.gd")

const PRIORITY_PRODUCTION := "production"
const PRIORITY_MIGRATION := "migration"
const PRIORITY_EQUALIZATION := "equalization"
const PRIORITIES := [PRIORITY_PRODUCTION, PRIORITY_MIGRATION, PRIORITY_EQUALIZATION]
const MODE_AUTOMATIC := "automatic"
const MODE_ADVANCED := "advanced"
const AUTO_PROJECT_TYPES := ["TRANSPORT", "ECONOMIC_SITE", "HOUSING"]
const AUTO_SCALES := ["SMALL", "MEDIUM", "LARGE"]
const AUTO_INFRASTRUCTURE_IMPROVEMENT_FRACTION := 0.10
const AUTO_MIGRATION_IMPROVEMENT_FRACTION := 0.75
const AUTO_MIN_EMPLOYMENT_GAIN_PER_WORKFORCE := 0.005
const AUTO_HOUSING_AVAILABLE_THRESHOLD := 0
const AUTO_HOUSING_ATTRACTIVENESS_DIFFERENCE := 1
const DEFAULT_SCALE := "SMALL"
const PROJECT_TYPE_NAMES := {
	"TRANSPORT": "Transport",
	"ECONOMIC_SITE": "Tereny inwestycyjne",
	"HOUSING": "Mieszkalnictwo",
}
const SCALE_NAMES := {"SMALL": "Mała", "MEDIUM": "Średnia", "LARGE": "Duża"}

const SORTABLE_KEYS := [
	"region_name",
	"population_people",
	"population_delta_people",
	"infrastructure_index",
	"daily_production_pln",
	"daily_production_delta_pln",
	"production_per_capita_pln",
	"daily_tax_revenue_pln",
	"available_housing_people",
	"last_month_net_migration",
]


static func build_rows(reader, catalog, country_id: String,
		priority: String = PRIORITY_PRODUCTION, scale: String = DEFAULT_SCALE,
		project_type_id: String = InvestmentConfig.DEFAULT_PROJECT_TYPE_ID,
		quote_cache: Dictionary = {}, forecast_cache: Dictionary = {}) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if reader == null or catalog == null or country_id.is_empty():
		return result
	if priority not in PRIORITIES:
		priority = PRIORITY_PRODUCTION
	if not InvestmentConfig.SCALES.has(scale):
		scale = DEFAULT_SCALE
	if not InvestmentConfig.is_known_project_type(project_type_id):
		project_type_id = InvestmentConfig.DEFAULT_PROJECT_TYPE_ID
	var ids: Array[String] = reader.get_active_region_ids()
	ids.sort()
	var report: Dictionary = reader.get_last_month_summary()
	var production_deltas := _production_deltas(report, ids)
	var signals_by_region: Dictionary = {}
	if reader.has_method("get_regional_problem_signals"):
		var regional_signals: Variant = reader.get_regional_problem_signals()
		if regional_signals is Array:
			for signal_record in regional_signals:
				if not signal_record is Dictionary or str(signal_record.get("scope", "")) != "region":
					continue
				var signal_region_id := str(signal_record.get("region_id", ""))
				if signal_region_id.is_empty():
					continue
				if not signals_by_region.has(signal_region_id):
					signals_by_region[signal_region_id] = []
				signals_by_region[signal_region_id].append(signal_record.duplicate(true))
	var active_investment_regions := {}
	if reader.has_method("get_active_investments"):
		var active_investments: Variant = reader.get_active_investments(country_id)
		if active_investments is Array:
			for investment in active_investments:
				if investment is Dictionary and investment.get("region_id") is String:
					active_investment_regions[investment.region_id] = true
	var quotes_by_region := _investment_quotes(reader, catalog, ids, country_id, scale,
		project_type_id, quote_cache, active_investment_regions)
	var migration_potential_data: Dictionary = {"regions": {}, "reason": ""}
	if priority == PRIORITY_MIGRATION:
		migration_potential_data = _migration_potential_by_region(
			reader, catalog, country_id, quotes_by_region, forecast_cache,
			"%s/%s/%s" % [country_id, project_type_id, scale])
	var migration_potential: Dictionary = migration_potential_data.get("regions", {})
	var current_diagnostics := _current_region_diagnostics(reader, catalog, ids, country_id)
	var latest_period_end := str(report.get("end_date", ""))
	var current_date: String = str(reader.get_current_date()) \
		if reader.has_method("get_current_date") else ""
	var program: Dictionary = reader.get_development_program() \
		if reader.has_method("get_development_program") else {}
	for region_id in ids:
		var region = catalog.get_region(region_id)
		if region == null or region.country_id != country_id or region.admin_level != 1:
			continue
		var population: Variant = reader.get_region_population(region_id)
		if not population is int or population < 0:
			population = null
		var infrastructure: Variant = reader.get_infrastructure_index(region_id)
		if not infrastructure is int or infrastructure < 0 or infrastructure > 100:
			infrastructure = null
		var economy: Dictionary = reader.get_region_economy(region_id)
		var production: Variant = null
		var taxes: Variant = null
		if economy.get("success", false) and economy.get("complete", false):
			var candidate_production: Variant = economy.get("daily_production_pln")
			var candidate_taxes: Variant = economy.get("daily_tax_revenue_pln")
			if candidate_production is int and candidate_production >= 0:
				production = candidate_production
			if candidate_taxes is int and candidate_taxes >= 0:
				taxes = candidate_taxes
		var per_capita: Variant = null
		var per_capita_reason := "missing_data"
		if population is int and population == 0:
			per_capita_reason = "zero_population"
		elif population is int and population > 0 and production is int:
			per_capita = float(production) / float(population)
			per_capita_reason = ""
		var housing: Dictionary = reader.get_region_housing(region_id)
		var available_housing: Variant = housing.get("available_housing_people")
		if not available_housing is int or available_housing < 0:
			available_housing = null
		var migration: Dictionary = reader.get_last_region_migration(region_id)
		var migration_balance: Variant = migration.get("net_migration")
		if not migration_balance is int:
			migration_balance = null
		var migration_explanation := MigrationPlanner.explain_region(
			report, region_id, active_investment_regions.has(region_id))
		var migration_tooltip: String = migration_explanation.get("message", "")
		var current_migration_note: String = migration_explanation.get("current_note", "")
		if not current_migration_note.is_empty():
			migration_tooltip += "\n" + current_migration_note
		var quote: Dictionary = quotes_by_region.get(region_id, {})
		var regional_problem_signals: Array[Dictionary] = []
		for signal_record: Dictionary in signals_by_region.get(region_id, []):
			regional_problem_signals.append(signal_record.duplicate(true))
		regional_problem_signals.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return str(a.get("signal_type", "")) < str(b.get("signal_type", "")))
		var diagnostic: Dictionary = current_diagnostics.get(region_id, {})
		var fresh_signal_types: Array[String] = []
		for signal_record: Dictionary in regional_problem_signals:
			var signal_type := str(signal_record.get("signal_type", ""))
			if signal_type == "negative_net_migration" \
					and _is_fresh_monthly_signal(signal_record, report, latest_period_end, current_date):
				fresh_signal_types.append(signal_type)
		if bool(diagnostic.get("infrastructure_problem", false)):
			fresh_signal_types.append("infrastructure_gap")
		if bool(diagnostic.get("housing_problem", false)):
			fresh_signal_types.append("blocked_housing_capacity")
		var row := {
			"region_id": region_id,
			"region_name": GeographicNameResolver.region_name(region),
			"population_people": population,
			"population_delta_people": migration_balance,
			"infrastructure_index": infrastructure,
			"daily_production_pln": production,
			"daily_production_delta_pln": production_deltas.get(region_id),
			"production_per_capita_pln": per_capita,
			"production_per_capita_reason": per_capita_reason,
			"daily_tax_revenue_pln": taxes,
			"available_housing_people": available_housing,
			"attractiveness_score": diagnostic.get("attractiveness_score"),
			"current_diagnostics": diagnostic.duplicate(true),
			"advisor_fresh_signal_types": fresh_signal_types,
			"last_month_net_migration": migration_balance,
			"migration_tooltip": migration_tooltip,
			"regional_problem_signals": regional_problem_signals,
			"investment_in_progress": active_investment_regions.has(region_id),
			"investment_quote": quote.duplicate(true),
			"advisor_priority": priority,
			"advisor_mode": MODE_ADVANCED,
			"advisor_scale": scale,
			"advisor_project_type_id": project_type_id,
			"advisor_suggested": false,
			"advisor_status": "",
			"advisor_reason": "",
			"advisor_explanation": "",
			"migration_potential": migration_potential.get(region_id, {}),
			"migration_potential_reason": str(migration_potential_data.get("reason", "")),
			"development_program_target": {},
		}
		row["development_program_target"] = _program_target_for_row(
			program, row, scale, quote, project_type_id)
		result.append(row)
	return _apply_recommendation(result, priority, scale, project_type_id)


## Evaluates each implemented project type and scale against each active region.
## The comparison is read-only and uses the same engine quote and migration model
## as the advanced view.
static func build_auto_rows(reader, catalog, country_id: String,
		quote_cache: Dictionary = {}, forecast_cache: Dictionary = {}) -> Array[Dictionary]:
	var rows_by_id := {}
	var ids: Array[String] = []
	for type_id in AUTO_PROJECT_TYPES:
		for scale_id in AUTO_SCALES:
			var option_rows := build_rows(reader, catalog, country_id,
				PRIORITY_MIGRATION, scale_id, type_id, quote_cache, forecast_cache)
			for source_row in option_rows:
				var region_id := str(source_row.get("region_id", ""))
				if region_id.is_empty():
					continue
				if not rows_by_id.has(region_id):
					var base_row: Dictionary = source_row.duplicate(true)
					base_row["advisor_options"] = []
					rows_by_id[region_id] = base_row
					ids.append(region_id)
				var option := {
					"project_type_id": type_id,
					"scale": scale_id,
					"investment_quote": source_row.get("investment_quote", {}).duplicate(true),
					"migration_potential": source_row.get("migration_potential", {}).duplicate(true),
					"migration_potential_reason": str(source_row.get("migration_potential_reason", "")),
				}
				rows_by_id[region_id].advisor_options.append(option)
	ids.sort()
	var result: Array[Dictionary] = []
	for region_id in ids:
		var row: Dictionary = rows_by_id[region_id]
		var decision := _automatic_decision(row, row.get("advisor_options", []))
		row["advisor_mode"] = MODE_AUTOMATIC
		row["advisor_suggested"] = bool(decision.get("suggested", false))
		row["advisor_status"] = str(decision.get("status", "no_recommendation"))
		row["advisor_priority"] = str(decision.get("priority", ""))
		row["advisor_priority_rank"] = int(decision.get("priority_rank", 0))
		row["advisor_need_kind"] = str(decision.get("need_kind", ""))
		row["advisor_diagnostic_status"] = str(decision.get("diagnostic_status", "no_need"))
		row["advisor_problem_text"] = str(decision.get("problem_text", ""))
		row["advisor_project_type_id"] = str(decision.get("project_type_id", ""))
		row["advisor_scale"] = str(decision.get("scale", ""))
		row["advisor_reason"] = str(decision.get("reason", ""))
		row["advisor_explanation"] = str(decision.get("explanation", ""))
		row["investment_quote"] = decision.get("investment_quote", {}).duplicate(true)
		row["migration_potential"] = decision.get("migration_potential", {}).duplicate(true)
		row["advisor_suggested"] = bool(decision.get("suggested", false))
		result.append(row)
	var best_index := -1
	for index in result.size():
		var candidate: Dictionary = result[index]
		if not candidate.get("advisor_suggested", false):
			continue
		if best_index < 0 or _automatic_region_is_better(candidate, result[best_index]):
			best_index = index
	if best_index >= 0:
		result[best_index]["advisor_global_best"] = true
	return result


static func affordability_signature(budget: Variant) -> String:
	if not budget is int:
		return "unknown"
	var values: Array[bool] = []
	for scale in AUTO_SCALES:
		var scale_data: Dictionary = InvestmentConfig.get_scale(scale)
		values.append(budget >= int(scale_data.get("cost_pln", 0)))
	return JSON.stringify(values)


static func advisor_input_signature(reader, catalog, country_id: String,
		mode: String = MODE_AUTOMATIC, priority: String = PRIORITY_PRODUCTION,
		scale: String = DEFAULT_SCALE, project_type_id: String = InvestmentConfig.DEFAULT_PROJECT_TYPE_ID,
		program_signature: String = "") -> String:
	if reader == null or catalog == null or country_id.is_empty():
		return ""
	var ids: Array[String] = reader.get_active_region_ids()
	ids.sort()
	var current_date: String = str(reader.get_current_date()) \
		if reader.has_method("get_current_date") else ""
	var report: Dictionary = reader.get_last_month_summary() \
		if reader.has_method("get_last_month_summary") else {}
	var budget: Variant = reader.get_investment_budget(country_id) \
		if reader.has_method("get_investment_budget") else null
	var signatures: Array = [country_id, mode, priority, scale, project_type_id,
		current_date.substr(0, 7) if current_date.length() >= 7 else "",
		report, affordability_signature(budget), program_signature]
	if reader.has_method("get_migration_config"):
		signatures.append(reader.get_migration_config())
	if reader.has_method("get_regional_problem_signals"):
		signatures.append(reader.get_regional_problem_signals())
	for region_id in ids:
		var region = catalog.get_region(region_id)
		if region == null or region.country_id != country_id or region.admin_level != 1:
			continue
		var state: Variant = reader.get_region_state(region_id) \
			if reader.has_method("get_region_state") else null
		var population_state: Variant = _read_field(state, "population") if state != null else null
		var housing: Dictionary = reader.get_region_housing(region_id) \
			if reader.has_method("get_region_housing") else {}
		var region_state_signature := [region_id,
			reader.get_region_population(region_id) if reader.has_method("get_region_population") else null,
			reader.get_infrastructure_index(region_id) if reader.has_method("get_infrastructure_index") else null,
			reader.get_region_attractiveness(region_id) if reader.has_method("get_region_attractiveness") else null,
			_read_field(state, "employment_bonus_bps", null) if state != null else null,
			_read_field(population_state, "workforce_known", null),
			_read_field(population_state, "workforce_capacity", null),
			_read_field(population_state, "reserved_workforce", null),
			housing.get("housing_capacity_people"), housing.get("available_housing_people"),
			_read_field(state, "active_order_ids", [])]
		signatures.append(region_state_signature)
	if reader.has_method("get_active_investments"):
		signatures.append(reader.get_active_investments(country_id))
	return JSON.stringify(signatures)


static func _automatic_decision(row: Dictionary, options: Array) -> Dictionary:
	var diagnostics: Dictionary = row.get("current_diagnostics", {})
	var migration_signal := _fresh_signal(row, "negative_net_migration")
	if bool(diagnostics.get("housing_problem", false)):
		var housing_options := _options_for_type(options, "HOUSING")
		var candidates: Array[Dictionary] = []
		for option in housing_options:
			var quote: Dictionary = option.get("investment_quote", {})
			var predicted: Variant = quote.get("predicted_housing_capacity_people")
			var population: Variant = row.get("population_people")
			if _auto_quote_is_complete(quote) and quote.get("available", false) and predicted is int and population is int and int(quote.get("housing_capacity_people", 0)) > 0 and predicted > population:
				option["improvement"] = int(quote.housing_capacity_people)
				candidates.append(option)
		if not candidates.is_empty():
			var selected := _best_auto_option(candidates)
			return _automatic_selected(row, selected, 4, "Pilny", "blocked_housing_capacity", "Bieżąca wolna pojemność wynosi 0 osób. Projekt dodaje %s miejsc; pojemność nie jest prognozą migrantów." % _people_number(selected.investment_quote.get("housing_capacity_people", 0)), "confirmed_problem", "Brak wolnych miejsc mieszkaniowych")
		var unavailable := _best_unavailable_option(housing_options, "HOUSING", 0)
		if not unavailable.is_empty():
			return _automatic_unavailable(row, unavailable, 4, "Pilny", "blocked_housing_capacity", "Bieżąca wolna pojemność wynosi 0 osób.", "confirmed_problem", "Brak wolnych miejsc mieszkaniowych")
		return _automatic_no_recommendation("blocked_housing_capacity", "Problem potwierdzony, lecz dane o pojemności są niekompletne albo brak kompletnej wyceny.", "confirmed_problem", "Brak wolnych miejsc mieszkaniowych")
	if bool(diagnostics.get("infrastructure_problem", false)):
		var gap := maxf(0.0, float(diagnostics.get("infrastructure_gap_points", 0.0)))
		var minimum_gain := maxi(2, int(ceil(gap * AUTO_INFRASTRUCTURE_IMPROVEMENT_FRACTION)))
		var transport_options := _options_for_type(options, "TRANSPORT")
		var candidates: Array[Dictionary] = []
		for option in transport_options:
			var quote: Dictionary = option.get("investment_quote", {})
			var gain: Variant = quote.get("infrastructure_gain")
			if _auto_quote_is_complete(quote) and quote.get("available", false) and gain is int and gain >= minimum_gain:
				option["improvement"] = mini(gain, int(ceil(gap)))
				candidates.append(option)
		if not candidates.is_empty():
			var selected := _best_auto_option(candidates)
			return _automatic_selected(row, selected, 3, "Wysoki", "infrastructure_gap", "Bieżąca luka wynosi około %s pkt. Projekt poprawia indeks o %d pkt; próg to co najmniej %d pkt (10%% luki, minimum 2 pkt)." % [_people_number(int(ceil(gap))), int(selected.investment_quote.get("infrastructure_gain", 0)), minimum_gain], "confirmed_problem", "Infrastruktura %s pkt poniżej średniej" % _people_number(int(ceil(gap))))
		var unavailable := _best_unavailable_option(transport_options, "TRANSPORT", minimum_gain)
		if not unavailable.is_empty():
			return _automatic_unavailable(row, unavailable, 3, "Wysoki", "infrastructure_gap", "Bieżąca luka wynosi około %s pkt." % _people_number(int(ceil(gap))), "confirmed_problem", "Infrastruktura %s pkt poniżej średniej" % _people_number(int(ceil(gap))))
		return _automatic_no_recommendation("infrastructure_gap", "Luka jest potwierdzona, ale brak wyceny spełniającej próg poprawy %d pkt." % minimum_gain, "confirmed_problem", "Infrastruktura %s pkt poniżej średniej" % _people_number(int(ceil(gap))))
	if not migration_signal.is_empty():
		var candidates: Array[Dictionary] = []
		for option in options:
			var quote: Dictionary = option.get("investment_quote", {})
			var migration: Dictionary = option.get("migration_potential", {})
			if not _auto_quote_is_complete(quote) or not quote.get("available", false) or not migration.get("available", false):
				continue
			var sources: Variant = migration.get("potential_source_regions")
			var baseline: Variant = migration.get("baseline_source_regions")
			var capacity: Variant = migration.get("available_housing_people")
			if sources is int and baseline is int and capacity is int and sources > baseline and capacity > 0:
				option["improvement"] = sources - baseline
				candidates.append(option)
		if not candidates.is_empty():
			var maximum_gain := 0
			for option in candidates:
				maximum_gain = maxi(maximum_gain, int(option.get("improvement", 0)))
			var minimum_gain := maxi(1, int(ceil(float(maximum_gain) * AUTO_MIGRATION_IMPROVEMENT_FRACTION)))
			var material_candidates: Array[Dictionary] = []
			for option in candidates:
				if int(option.get("improvement", 0)) >= minimum_gain:
					material_candidates.append(option)
			var selected := _best_auto_option(material_candidates)
			var potential: Dictionary = selected.migration_potential
			return _automatic_selected(row, selected, 2, "Obserwacja", "negative_net_migration", "W najnowszym zamkniętym okresie zmierzono ujemne saldo %s osób. Model zwiększa liczbę zgodnych regionów źródłowych z %d do %d. To potencjał modelowy, a nie prognoza liczby migrantów ani dowód przyczyny odpływu." % [_people_number(abs(int(migration_signal.get("metric_value", 0)))), int(potential.get("baseline_source_regions", 0)), int(potential.get("potential_source_regions", 0))], "confirmed_problem", "Ujemne saldo migracji w ostatnim zamkniętym okresie")
		return _automatic_no_recommendation("negative_net_migration", "Najnowszy zamknięty okres wykazał ujemne saldo, ale dostępny projekt nie poprawia potencjału migracyjnego w modelu.", "confirmed_problem", "Ujemne saldo migracji w ostatnim zamkniętym okresie")
	var site_candidates: Array[Dictionary] = []
	var workforce_known := false
	for option in _options_for_type(options, "ECONOMIC_SITE"):
		var quote: Dictionary = option.get("investment_quote", {})
		var employment_delta: Variant = quote.get("employment_delta_people")
		var workforce: Variant = quote.get("available_workforce_people")
		var production_delta: Variant = quote.get("production_delta_pln")
		var net: Variant = quote.get("daily_available_funds_delta_pln")
		workforce_known = workforce_known or workforce is int
		var minimum_employment_gain := maxi(1, int(ceil(float(workforce) * AUTO_MIN_EMPLOYMENT_GAIN_PER_WORKFORCE))) if workforce is int else 1
		if _auto_quote_is_complete(quote) and quote.get("available", false) and employment_delta is int and employment_delta >= minimum_employment_gain and workforce is int and workforce > 0 and production_delta is int and production_delta > 0 and net is int and net >= 0:
			option["improvement"] = employment_delta
			site_candidates.append(option)
	if not site_candidates.is_empty():
		var selected := _best_auto_option(site_candidates)
		var quote: Dictionary = selected.investment_quote
		return _automatic_selected(row, selected, 1, "Możliwość", "employment_opportunity", "Model przewiduje +%s pracujących przy %s dostępnej sile roboczej; próg materialności wynosi 0,5%% tej siły. To potencjał, nie pomiar bezrobocia; zmiana netto pozostaje nieujemna." % [_people_number(int(quote.get("employment_delta_people", 0))), _people_number(int(quote.get("available_workforce_people", 0)))], "opportunity", "Modelowy potencjał zatrudnienia")
	if not workforce_known:
		return _automatic_no_recommendation("employment_opportunity", "Brak danych o dostępnej sile roboczej; nie da się ocenić potencjału zatrudnienia i doradca nie szacuje bezrobocia.", "missing_data", "Brak danych o dostępnej sile roboczej")
	if not bool(diagnostics.get("infrastructure_data_complete", false)) or not bool(diagnostics.get("housing_data_complete", false)):
		return _automatic_no_recommendation("", "Brak kompletnych danych o bieżącej infrastrukturze lub pojemności mieszkaniowej.", "missing_data", "Niekompletne dane bieżące")
	return _automatic_no_recommendation("", "Nie wykryto potwierdzonej potrzeby ani modelowej możliwości przekraczającej próg materialności.", "no_need", "Brak potwierdzonej potrzeby inwestowania")


static func _automatic_selected(row: Dictionary, option: Dictionary, priority_rank: int,
		priority: String, need_kind: String, explanation: String,
		diagnostic_status: String = "confirmed_problem", problem_text: String = "") -> Dictionary:
	return {"suggested": true, "status": "suggested", "priority": priority,
		"priority_rank": priority_rank, "need_kind": need_kind,
		"diagnostic_status": diagnostic_status, "problem_text": problem_text,
		"project_type_id": str(option.get("project_type_id", "")),
		"scale": str(option.get("scale", "")),
		"investment_quote": option.get("investment_quote", {}).duplicate(true),
		"migration_potential": option.get("migration_potential", {}).duplicate(true),
		"reason": "", "explanation": explanation}


static func _automatic_unavailable(row: Dictionary, option: Dictionary, priority_rank: int,
		priority: String, need_kind: String, explanation: String,
		diagnostic_status: String = "confirmed_problem", problem_text: String = "") -> Dictionary:
	return {"suggested": false, "status": "unavailable", "priority": priority,
		"priority_rank": priority_rank, "need_kind": need_kind,
		"diagnostic_status": diagnostic_status, "problem_text": problem_text,
		"project_type_id": str(option.get("project_type_id", "")),
		"scale": str(option.get("scale", "")),
		"investment_quote": option.get("investment_quote", {}).duplicate(true),
		"migration_potential": option.get("migration_potential", {}).duplicate(true),
		"reason": _availability_reason(str(option.get("investment_quote", {}).get("reason", ""))),
		"explanation": explanation}


static func _automatic_no_recommendation(need_kind: String, reason: String,
		diagnostic_status: String = "no_need", problem_text: String = "") -> Dictionary:
	return {"suggested": false, "status": "no_recommendation", "priority": "",
		"priority_rank": 0, "need_kind": need_kind, "project_type_id": "", "scale": "",
		"diagnostic_status": diagnostic_status, "problem_text": problem_text,
		"investment_quote": {}, "migration_potential": {}, "reason": reason,
		"explanation": reason}


static func _auto_quote_is_complete(quote: Dictionary) -> bool:
	for key in ["cost_pln", "duration_days", "daily_maintenance_delta_pln",
			"daily_available_funds_delta_pln"]:
		if not quote.get(key) is int:
			return false
	return true


static func _options_for_type(options: Array, type_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for value in options:
		if value is Dictionary and str(value.get("project_type_id", "")) == type_id:
			result.append(value)
	return result


static func _best_auto_option(options: Array[Dictionary]) -> Dictionary:
	var sorted := options.duplicate(true)
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _auto_option_is_better(a, b))
	return sorted[0] if not sorted.is_empty() else {}


static func _auto_option_is_better(a: Dictionary, b: Dictionary) -> bool:
	var quote_a: Dictionary = a.get("investment_quote", {})
	var quote_b: Dictionary = b.get("investment_quote", {})
	var net_a: int = int(quote_a.get("daily_available_funds_delta_pln", -1))
	var net_b: int = int(quote_b.get("daily_available_funds_delta_pln", -1))
	if (net_a >= 0) != (net_b >= 0):
		return net_a >= 0
	var cost_a: int = int(quote_a.get("cost_pln", 9223372036854775807))
	var cost_b: int = int(quote_b.get("cost_pln", 9223372036854775807))
	if cost_a != cost_b:
		return cost_a < cost_b
	var duration_a: int = int(quote_a.get("duration_days", 9223372036854775807))
	var duration_b: int = int(quote_b.get("duration_days", 9223372036854775807))
	if duration_a != duration_b:
		return duration_a < duration_b
	var maintenance_a: int = int(quote_a.get("daily_maintenance_delta_pln", 9223372036854775807))
	var maintenance_b: int = int(quote_b.get("daily_maintenance_delta_pln", 9223372036854775807))
	if maintenance_a != maintenance_b:
		return maintenance_a < maintenance_b
	var effect_a: int = int(a.get("improvement", 0))
	var effect_b: int = int(b.get("improvement", 0))
	if effect_a != effect_b:
		return effect_a > effect_b
	var type_order_a := AUTO_PROJECT_TYPES.find(str(a.get("project_type_id", "")))
	var type_order_b := AUTO_PROJECT_TYPES.find(str(b.get("project_type_id", "")))
	if type_order_a != type_order_b:
		return type_order_a < type_order_b
	return AUTO_SCALES.find(str(a.get("scale", ""))) < AUTO_SCALES.find(str(b.get("scale", "")))


static func _best_unavailable_option(options: Array[Dictionary], type_id: String,
		minimum_gain: int) -> Dictionary:
	var candidates: Array[Dictionary] = []
	for option in options:
		var quote: Dictionary = option.get("investment_quote", {})
		if quote.get("available", false) or str(quote.get("reason", "")) in ["", "missing_quote"]:
			continue
		if str(quote.get("reason", "")) == "investment_in_progress":
			candidates.append(option)
			continue
		if type_id == "TRANSPORT" and int(quote.get("infrastructure_gain", 0)) < minimum_gain:
			continue
		if type_id == "HOUSING" and int(quote.get("housing_capacity_people", 0)) <= 0:
			continue
		candidates.append(option)
	return _best_auto_option(candidates)


static func _confirmed_signal(row: Dictionary, signal_type: String) -> Dictionary:
	var signals: Variant = row.get("regional_problem_signals", [])
	if not signals is Array:
		return {}
	for signal_record in signals:
		if signal_record is Dictionary and str(signal_record.get("scope", "region")) == "region" \
				and str(signal_record.get("signal_type", "")) == signal_type \
				and str(signal_record.get("evaluation_status", "confirmed")) == "confirmed":
			return signal_record
	return {}


static func _fresh_signal(row: Dictionary, signal_type: String) -> Dictionary:
	var fresh_types: Variant = row.get("advisor_fresh_signal_types", [])
	if not fresh_types is Array or not fresh_types.has(signal_type):
		return {}
	return _confirmed_signal(row, signal_type)


static func _has_confirmed_signal(row: Dictionary, signal_type: String) -> bool:
	return not _confirmed_signal(row, signal_type).is_empty()


static func _is_fresh_monthly_signal(signal_record: Dictionary, report: Dictionary,
		latest_period_end: String, current_date: String) -> bool:
	if str(signal_record.get("signal_type", "")) != "negative_net_migration" \
			or str(signal_record.get("evaluation_status", "")) != "confirmed" \
			or str(signal_record.get("condition_change", "")) == "resolved" \
			or latest_period_end.is_empty() \
			or str(signal_record.get("evaluation_date", "")) != latest_period_end \
			or str(signal_record.get("period_end_date", latest_period_end)) != latest_period_end \
			or not report.get("monthly_data_complete", false) \
			or not DomainDate.is_valid(current_date) or current_date < latest_period_end:
		return false
	var metric: Variant = signal_record.get("metric_value")
	return metric is int and metric < 0


static func _current_region_diagnostics(reader, catalog, ids: Array[String],
		country_id: String) -> Dictionary:
	var config := RegionalProblemSignalMonitor.defaults()
	var eligible_ids: Array[String] = []
	var infrastructure_values := {}
	var attractiveness_values := {}
	var infrastructure_sum := 0
	for region_id in ids:
		var region = catalog.get_region(region_id) if catalog != null else null
		if region == null or region.country_id != country_id or region.admin_level != 1:
			continue
		eligible_ids.append(region_id)
		var infrastructure: Variant = reader.get_infrastructure_index(region_id)
		if infrastructure is int and infrastructure >= 0 and infrastructure <= 100:
			infrastructure_values[region_id] = infrastructure
			infrastructure_sum += infrastructure
		var attractiveness: Variant = reader.get_region_attractiveness(region_id) \
			if reader.has_method("get_region_attractiveness") else infrastructure
		if attractiveness is int and attractiveness >= 0 and attractiveness <= 100:
			attractiveness_values[region_id] = attractiveness
	var average := float(infrastructure_sum) / float(infrastructure_values.size()) \
		if not infrastructure_values.is_empty() else 0.0
	var result := {}
	for region_id in eligible_ids:
		var housing: Dictionary = reader.get_region_housing(region_id) \
			if reader.has_method("get_region_housing") else {}
		var available: Variant = housing.get("available_housing_people")
		var attractiveness: Variant = attractiveness_values.get(region_id)
		var other_attractiveness_count := 0
		var lower_region_found := false
		for other_id in eligible_ids:
			if other_id == region_id or not attractiveness_values.has(other_id):
				continue
			other_attractiveness_count += 1
			if attractiveness is int and int(attractiveness) - int(attractiveness_values[other_id]) \
					>= int(config.get("minimum_attractiveness_difference", AUTO_HOUSING_ATTRACTIVENESS_DIFFERENCE)):
				lower_region_found = true
		var infrastructure: Variant = infrastructure_values.get(region_id)
		var gap := average - float(infrastructure) if infrastructure is int else 0.0
		var infrastructure_complete := infrastructure is int and infrastructure_values.size() >= 2
		var infrastructure_problem := infrastructure_complete \
			and gap >= int(config.get("infrastructure_gap_points", 10))
		var housing_complete: bool = available is int and available >= 0 \
			and (available > int(config.get("no_free_housing_threshold_people", AUTO_HOUSING_AVAILABLE_THRESHOLD)) \
				or (attractiveness is int and other_attractiveness_count == eligible_ids.size() - 1))
		var housing_problem: bool = available is int \
			and available <= int(config.get("no_free_housing_threshold_people", AUTO_HOUSING_AVAILABLE_THRESHOLD)) \
			and lower_region_found
		result[region_id] = {
			"infrastructure_data_complete": infrastructure_complete,
			"infrastructure_problem": infrastructure_problem,
			"infrastructure_index": infrastructure,
			"infrastructure_average": average if infrastructure_values.size() >= 2 else null,
			"infrastructure_gap_points": gap if infrastructure_complete else null,
			"housing_data_complete": housing_complete,
			"housing_problem": housing_problem,
			"available_housing_people": available if available is int else null,
			"attractiveness_score": attractiveness,
			"lower_attractiveness_region_exists": lower_region_found,
		}
	return result


static func _automatic_region_is_better(a: Dictionary, b: Dictionary) -> bool:
	var rank_a: int = int(a.get("advisor_priority_rank", 0))
	var rank_b: int = int(b.get("advisor_priority_rank", 0))
	if rank_a != rank_b:
		return rank_a > rank_b
	var quote_a: Dictionary = a.get("investment_quote", {})
	var quote_b: Dictionary = b.get("investment_quote", {})
	var net_a: int = int(quote_a.get("daily_available_funds_delta_pln", -1))
	var net_b: int = int(quote_b.get("daily_available_funds_delta_pln", -1))
	if (net_a >= 0) != (net_b >= 0):
		return net_a >= 0
	var cost_a: int = int(quote_a.get("cost_pln", 9223372036854775807))
	var cost_b: int = int(quote_b.get("cost_pln", 9223372036854775807))
	if cost_a != cost_b:
		return cost_a < cost_b
	var duration_a: int = int(quote_a.get("duration_days", 9223372036854775807))
	var duration_b: int = int(quote_b.get("duration_days", 9223372036854775807))
	if duration_a != duration_b:
		return duration_a < duration_b
	var maintenance_a: int = int(quote_a.get("daily_maintenance_delta_pln", 9223372036854775807))
	var maintenance_b: int = int(quote_b.get("daily_maintenance_delta_pln", 9223372036854775807))
	if maintenance_a != maintenance_b:
		return maintenance_a < maintenance_b
	return str(a.get("region_id", "")) < str(b.get("region_id", ""))


static func program_context_text(reader, catalog, rows: Array[Dictionary], scale: String,
		project_type_id: String = InvestmentConfig.DEFAULT_PROJECT_TYPE_ID) -> String:
	if reader == null or not reader.has_method("get_development_program"):
		return "Program #109: brak dostępnych danych."
	var program: Dictionary = reader.get_development_program()
	if program.is_empty() or program.get("status", "") != DevelopmentProgram.STATUS_ACTIVE:
		return "Program #109: brak aktywnego programu. Wybrany priorytet pozostaje bez zmian."
	var program_type := str(program.get("type", ""))
	var title := DevelopmentProgram.template_name(program_type)
	if program_type == DevelopmentProgram.TYPE_COUNTRY_PRODUCTION:
		return "Aktywny program #109: %s · baza %s PLN/dzień · cel %s PLN/dzień. Doradca nadal używa wybranego priorytetu." % [
			title, _money_number(program.get("baseline_value", 0)),
			_money_number(program.get("target_value", 0))]
	if program_type == DevelopmentProgram.TYPE_POSITIVE_MONTHLY_NET:
		return "Aktywny program #109: %s · nieujemne saldo przez 6 zamkniętych miesięcy · postęp %d/6. Doradca nadal używa wybranego priorytetu." % [
			title, int(program.get("consecutive_months", 0))]
	if program_type != DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT:
		return "Aktywny program #109: %s. Doradca nadal używa wybranego priorytetu." % title
	if project_type_id != "TRANSPORT":
		return "Aktywny program #109: %s. Wybrany typ projektu nie zmienia bezpośrednio infrastruktury wskazanej w tym programie." % title
	var rows_by_id := {}
	for row in rows:
		rows_by_id[str(row.get("region_id", ""))] = row
	var target_lines: Array[String] = []
	for target in program.get("region_targets", []):
		if not target is Dictionary:
			continue
		var region_id := str(target.get("region_id", ""))
		var region = catalog.get_region(region_id) if catalog != null else null
		var region_name: String = GeographicNameResolver.region_name(region) if region != null else region_id
		var row: Dictionary = rows_by_id.get(region_id, {})
		var current: Variant = row.get("infrastructure_index", target.get("current_value"))
		var desired: int = int(target.get("target_value", 0))
		var remaining := maxi(0, desired - int(current)) if current is int else desired
		var possible := int(row.get("development_program_target", {}).get("possible_contribution", 0))
		var contribution := "projekt niedostępny" if row.is_empty() or not row.get("investment_quote", {}).get("available", false) \
			else "+%d pkt z %d pozostałych" % [possible, remaining]
		target_lines.append("%s: cel %d→%d, teraz %s, przy skali %s %s" % [
			region_name, int(target.get("baseline_value", 0)), desired,
			str(current) if current is int else "brak danych", scale, contribution])
	return "Aktywny program #109: %s. %s. Doradca nadal używa wybranego priorytetu." % [
		title, " · ".join(target_lines)]


static func program_context_signature(program: Dictionary) -> String:
	if program.is_empty():
		return ""
	var parts: Array[String] = [str(program.get("program_id", "")),
		str(program.get("type", "")), str(program.get("status", "")),
		str(program.get("baseline_value", "")), str(program.get("target_value", ""))]
	var targets: Variant = program.get("region_targets", [])
	if targets is Array:
		for target in targets:
			if target is Dictionary:
				parts.append("%s:%s:%s" % [str(target.get("region_id", "")),
					str(target.get("baseline_value", "")), str(target.get("target_value", ""))])
	return "|".join(parts)


static func sort_rows(rows: Array, key: String, ascending: bool) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not SORTABLE_KEYS.has(key):
		key = "region_name"
	for row in rows:
		if row is Dictionary and not str(row.get("region_id", "")).is_empty():
			result.append(row.duplicate(true))
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var value_a: Variant = a.get(key)
		var value_b: Variant = b.get(key)
		var missing_a := value_a == null
		var missing_b := value_b == null
		if missing_a != missing_b:
			return not missing_a
		if not missing_a:
			var comparison := 0
			if value_a is String and value_b is String:
				var left: String = value_a.to_lower()
				var right: String = value_b.to_lower()
				comparison = -1 if left < right else (1 if left > right else 0)
			else:
				var left_value := float(value_a)
				var right_value := float(value_b)
				comparison = -1 if left_value < right_value else (1 if left_value > right_value else 0)
			if comparison != 0:
				return comparison < 0 if ascending else comparison > 0
		return str(a.get("region_id", "")) < str(b.get("region_id", ""))
	)
	return result


static func _investment_quotes(reader, catalog, ids: Array[String], country_id: String,
		scale: String, project_type_id: String, quote_cache: Dictionary,
		active_investment_regions: Dictionary) -> Dictionary:
	var quotes := {}
	if reader == null or not reader.has_method("quote_infrastructure_investment"):
		return quotes
	var scale_data: Dictionary = InvestmentConfig.get_scale(scale)
	var cost: int = int(scale_data.get("cost_pln", 0))
	var budget: Variant = reader.get_investment_budget(country_id) \
		if reader.has_method("get_investment_budget") else null
	var affordable: Variant = budget >= cost if budget is int else null
	for region_id in ids:
		var region = catalog.get_region(region_id)
		if region == null or region.country_id != country_id or region.admin_level != 1:
			continue
		var cache_key := "%s/%s/%s" % [region_id, project_type_id, scale]
		var state_signature := _quote_state_signature(reader, region_id,
			bool(active_investment_regions.get(region_id, false)))
		var cached: Dictionary = quote_cache.get(cache_key, {})
		var quote: Variant
		if cached.get("state_signature", "") == state_signature \
				and cached.get("affordable", null) == affordable:
			quote = cached.get("quote", {}).duplicate(true)
			var stats: Dictionary = quote_cache.get("__stats", {})
			stats["quote_cache_hits"] = int(stats.get("quote_cache_hits", 0)) + 1
			quote_cache["__stats"] = stats
		else:
			quote = reader.quote_infrastructure_investment({
				"type": "start_infrastructure_investment",
				"region_id": region_id,
				"investment_type_id": project_type_id,
				"scale": scale,
			})
			var calculation_stats: Dictionary = quote_cache.get("__stats", {})
			calculation_stats["quote_calculations"] = int(calculation_stats.get("quote_calculations", 0)) + 1
			quote_cache["__stats"] = calculation_stats
			if quote is Dictionary:
				quote_cache[cache_key] = {"state_signature": state_signature,
					"affordable": affordable, "quote": quote.duplicate(true)}
		if quote is Dictionary:
			var current_quote: Dictionary = quote.duplicate(true)
			var end_date := _quote_end_date(reader, int(current_quote.get("duration_days", 0)))
			if not end_date.is_empty():
				current_quote["end_date"] = end_date
			quotes[region_id] = current_quote
	return quotes


static func _quote_state_signature(reader, region_id: String,
		active_investment: bool) -> String:
	var state = reader.get_region_state(region_id) if reader.has_method("get_region_state") else null
	var population_state: Variant = _read_field(state, "population") if state != null else null
	var housing: Dictionary = reader.get_region_housing(region_id) \
		if reader.has_method("get_region_housing") else {}
	var state_values := [reader.get_region_population(region_id)
		if reader.has_method("get_region_population") else null,
		reader.get_infrastructure_index(region_id)
		if reader.has_method("get_infrastructure_index") else null,
		_read_field(state, "employment_bonus_bps", null) if state != null else null,
		_read_field(population_state, "workforce_known", null),
		_read_field(population_state, "workforce_capacity", null),
		_read_field(population_state, "reserved_workforce", null),
		housing.get("housing_capacity_people"), housing.get("available_housing_people"),
		active_investment]
	return JSON.stringify(state_values)


static func _quote_end_date(reader, duration_days: int) -> String:
	if duration_days < 1 or not reader.has_method("get_current_date"):
		return ""
	var current_date: Variant = reader.get_current_date()
	if not current_date is String or not DomainDate.is_valid(current_date):
		return ""
	var end_date: String = current_date
	for _day in duration_days:
		end_date = Calendar.next_day(end_date)
		if end_date.is_empty():
			return ""
	return end_date


static func _migration_potential_by_region(reader, catalog, country_id: String,
		quotes_by_region: Dictionary, forecast_cache: Dictionary,
		forecast_key: String) -> Dictionary:
	var result := {"available": false, "regions": {},
		"reason": "Brak kompletnych danych migracyjnych do sprawdzenia potencjału."}
	if reader == null or not reader.has_method("get_migration_config") \
			or not reader.has_method("get_region_state") \
			or not reader.has_method("get_current_date"):
		result.reason = "Brak dostępu do danych potrzebnych do obliczenia potencjału migracyjnego."
		return result
	var config: Dictionary = reader.get_migration_config()
	if config.is_empty() or not MigrationConfig.is_valid(config):
		result.reason = "Brak prawidłowej konfiguracji migracji."
		return result
	var current_date: Variant = reader.get_current_date()
	if not current_date is String or not DomainDate.is_valid(current_date):
		result.reason = "Brak prawidłowej daty symulacji do obliczenia potencjału migracyjnego."
		return result
	var date_parts: PackedStringArray = current_date.split("-")
	var calendar_days := DomainDate.days_in_month(int(date_parts[0]), int(date_parts[1]))
	if calendar_days < 1:
		result.reason = "Nie można ustalić długości bieżącego miesiąca dla migracji."
		return result
	var period_key: String = current_date.substr(0, 7)
	var snapshots: Array[Dictionary] = []
	var ids: Array[String] = reader.get_active_region_ids()
	ids.sort()
	for region_id in ids:
		var region = catalog.get_region(region_id)
		if region == null or region.country_id != country_id or region.admin_level != 1:
			continue
		var state: Variant = reader.get_region_state(region_id)
		if state == null:
			result.reason = "Brak stanu regionu %s; nie można ocenić potencjału migracyjnego." % region_id
			return result
		var population_state: Variant = _read_field(state, "population")
		var population: Variant = _read_field(population_state, "total_population") if population_state != null else null
		var workforce_known: Variant = _read_field(population_state, "workforce_known", false) if population_state != null else false
		var workforce_capacity: Variant = _read_field(population_state, "workforce_capacity", 0) if population_state != null else 0
		var reserved_workforce: Variant = _read_field(population_state, "reserved_workforce", 0) if population_state != null else 0
		var infrastructure: Variant = reader.get_infrastructure_index(region_id)
		var employment_bonus_bps: Variant = _read_field(state, "employment_bonus_bps", 0)
		var housing: Dictionary = reader.get_region_housing(region_id)
		var capacity: Variant = housing.get("housing_capacity_people")
		var population_known: bool = population is int and population >= 0
		if not population_known:
			result.reason = "Brak prawidłowych danych o ludności regionu %s." % region_id
			return result
		if not infrastructure is int or infrastructure < 0 or infrastructure > 100:
			result.reason = "Brak prawidłowego indeksu infrastruktury regionu %s." % region_id
			return result
		if not employment_bonus_bps is int or employment_bonus_bps < 0 \
				or employment_bonus_bps > InvestmentConfig.MAX_EMPLOYMENT_BONUS_BPS:
			result.reason = "Brak prawidłowego bonusu zatrudnienia regionu %s." % region_id
			return result
		if not workforce_known is bool or not workforce_capacity is int \
				or not reserved_workforce is int or workforce_capacity < reserved_workforce:
			result.reason = "Brak prawidłowych danych o dostępności siły roboczej regionu %s." % region_id
			return result
		if not capacity is int or capacity < population:
			result.reason = "Brak prawidłowej pojemności mieszkaniowej regionu %s." % region_id
			return result
		snapshots.append({
			"region_id": region_id,
			"country_id": country_id,
			"population_known": true,
			"population": population,
			"housing_capacity_people": capacity,
			"infrastructure_index": infrastructure,
			"employment_bonus_bps": employment_bonus_bps,
			"workforce_known": workforce_known,
			"workforce_capacity": workforce_capacity,
			"reserved_workforce": reserved_workforce,
		})
	if snapshots.is_empty():
		result.reason = "Brak aktywnych regionów do obliczenia potencjału migracyjnego."
		return result
	var quote_inputs := {}
	var quote_region_ids: Array[String] = []
	for region_id in quotes_by_region:
		quote_region_ids.append(str(region_id))
	quote_region_ids.sort()
	for region_id in quote_region_ids:
		var quote: Dictionary = quotes_by_region[region_id]
		quote_inputs[region_id] = [quote.get("available", false), quote.get("predicted_index"),
			quote.get("predicted_employment_bonus_bps"), quote.get("predicted_housing_capacity_people")]
	var forecast_signature := JSON.stringify([config, calendar_days, period_key, snapshots, quote_inputs])
	var cached_forecast: Dictionary = forecast_cache.get(forecast_key, {})
	if cached_forecast.get("signature", "") == forecast_signature:
		var cache_stats: Dictionary = forecast_cache.get("__stats", {})
		cache_stats["forecast_cache_hits"] = int(cache_stats.get("forecast_cache_hits", 0)) + 1
		forecast_cache["__stats"] = cache_stats
		return cached_forecast.get("result", {}).duplicate(true)
	var calculation_stats: Dictionary = forecast_cache.get("__stats", {})
	calculation_stats["forecast_calculations"] = int(calculation_stats.get("forecast_calculations", 0)) + 1
	forecast_cache["__stats"] = calculation_stats
	var baseline := MigrationPlanner.plan(snapshots, config, calendar_days, calendar_days,
		"investment-advisor", period_key)
	if not baseline.get("success", false):
		result.reason = "Model migracji nie wyliczył kompletnego potencjału bazowego."
		return result
	var migration_results := {}
	for region_id in quotes_by_region:
		var quote: Dictionary = quotes_by_region[region_id]
		if not quote.get("available", false) or not quote.get("predicted_index") is int:
			continue
		var predicted_snapshots := snapshots.duplicate(true)
		var found := false
		for snapshot_index in predicted_snapshots.size():
			if predicted_snapshots[snapshot_index].region_id == region_id:
				predicted_snapshots[snapshot_index].infrastructure_index = quote.predicted_index
				predicted_snapshots[snapshot_index].employment_bonus_bps = \
					quote.get("predicted_employment_bonus_bps", 0)
				if quote.has("predicted_housing_capacity_people"):
					predicted_snapshots[snapshot_index].housing_capacity_people = \
						quote.predicted_housing_capacity_people
				found = true
				break
		if not found:
			migration_results[region_id] = {"available": false,
				"reason": "Brak danych modelu migracji dla regionu %s." % region_id}
			continue
		var projected := MigrationPlanner.plan(predicted_snapshots, config,
			calendar_days, calendar_days, "investment-advisor", period_key)
		if not projected.get("success", false):
			migration_results[region_id] = {"available": false,
				"reason": "Model migracji nie wyliczył kompletnego potencjału po projekcie dla regionu %s." % region_id}
			continue
		var projected_row: Dictionary = projected.regions.get(region_id, {})
		var baseline_row: Dictionary = baseline.regions.get(region_id, {})
		if projected_row.is_empty() or not projected_row.get("data_complete", false) \
				or baseline_row.is_empty() or not baseline_row.get("data_complete", false):
			migration_results[region_id] = {"available": false,
				"reason": "Model migracji nie zwrócił kompletnych danych bazowych i po projekcie dla regionu %s." % region_id}
			continue
		migration_results[region_id] = {
			"available": true,
			"calendar_days": calendar_days,
			"potential_source_regions": int(projected_row.get("potential_incoming_source_count", 0)),
			"baseline_source_regions": int(baseline_row.get("potential_incoming_source_count", 0)),
			"available_housing_people": int(projected_row.get("opening_available_housing_people", 0)),
			"predicted_attractiveness": int(projected_row.get("attractiveness_score", 0)),
		}
	result.available = true
	result.regions = migration_results
	result.reason = ""
	forecast_cache[forecast_key] = {"signature": forecast_signature, "result": result.duplicate(true)}
	return result


static func _apply_recommendation(rows: Array[Dictionary], priority: String, scale: String,
		project_type_id: String) -> Array[Dictionary]:
	var best_region_id := ""
	var best_value := 0
	var has_best := false
	for index in rows.size():
		var row: Dictionary = rows[index]
		var candidate := _recommendation_candidate(row, priority, scale, project_type_id)
		row["advisor_status"] = str(candidate.get("status", ""))
		row["advisor_reason"] = str(candidate.get("reason", ""))
		row["advisor_explanation"] = str(candidate.get("explanation", ""))
		row["advisor_suggested"] = false
		if not candidate.get("eligible", false):
			rows[index] = row
			continue
		var candidate_value: int = int(candidate.get("value", 0))
		if not has_best or _candidate_is_better(candidate_value, row.region_id,
				best_value, best_region_id, priority):
			best_region_id = str(row.region_id)
			best_value = candidate_value
			has_best = true
		rows[index] = row
	if has_best:
		for index in rows.size():
			if rows[index].region_id == best_region_id:
				var row: Dictionary = rows[index]
				row["advisor_suggested"] = true
				row["advisor_status"] = "suggested"
				var candidate_explanation := str(row.get("advisor_explanation", ""))
				candidate_explanation = "%s · skala %s. %s" % [
					PROJECT_TYPE_NAMES.get(project_type_id, project_type_id),
					SCALE_NAMES.get(scale, scale), candidate_explanation]
				match priority:
					PRIORITY_PRODUCTION:
						candidate_explanation = "Największy dodatkowy wzrost produkcji spośród dostępnych projektów: +%s PLN/dzień. %s" % [
							_money_number(best_value), candidate_explanation]
					PRIORITY_MIGRATION:
						candidate_explanation = "Po projekcie model wskazuje %d zgodnych źródeł ekonomicznych. %s" % [
							best_value, candidate_explanation]
					PRIORITY_EQUALIZATION:
						candidate_explanation = "Najniższy aktualny indeks infrastruktury spośród dostępnych projektów: %d. %s" % [
							best_value, candidate_explanation]
				row["advisor_explanation"] = candidate_explanation
				rows[index] = row
	return rows


static func _recommendation_candidate(row: Dictionary, priority: String, scale: String,
		project_type_id: String) -> Dictionary:
	var quote: Dictionary = row.get("investment_quote", {})
	if not quote.get("available", false):
		var raw_reason := str(quote.get("reason", "investment_quote_unavailable"))
		return {"eligible": false, "status": "limited", "reason": _availability_reason(raw_reason)}
	match priority:
		PRIORITY_PRODUCTION:
			if project_type_id == "HOUSING":
				return {"eligible": false, "status": "unsupported",
					"reason": "Mieszkalnictwo zwiększa pojemność, ale nie podnosi bezpośrednio produkcji w modelu."}
			var delta: Variant = quote.get("production_delta_pln")
			if not delta is int:
				return {"eligible": false, "status": "limited", "reason": "Brak kompletnych danych do prognozy produkcji."}
			for key in ["tax_delta_pln", "investment_delta_pln", "daily_maintenance_delta_pln",
					"daily_available_funds_delta_pln"]:
				if not quote.get(key) is int:
					return {"eligible": false, "status": "limited",
						"reason": "Brak kompletnych danych finansowych do prognozy projektu."}
			if delta <= 0:
				return {"eligible": false, "status": "limited", "reason": "Ta inwestycja nie zwiększa prognozowanej produkcji."}
			var net: Variant = quote.get("daily_available_funds_delta_pln")
			var net_text := "zmiana prognozowanego salda netto jest niedostępna"
			if net is int:
				net_text = "zmiana prognozowanego salda netto wynosi %s PLN/dzień" % _money_number(net)
				if net < 0:
					net_text = "uwaga: saldo netto maleje o %s PLN/dzień" % _money_number(-net)
			var workforce_note := ""
			if project_type_id == "ECONOMIC_SITE":
				var current_employed: Variant = quote.get("current_employed_people")
				var predicted_employed: Variant = quote.get("predicted_employed_people")
				var available_workforce: Variant = quote.get("available_workforce_people")
				if current_employed is int and predicted_employed is int:
					var workforce_text := _people_number(available_workforce) + " osób" \
						if available_workforce is int else "brak danych"
					workforce_note = " Modelowo pracujący %s → %s osób; dostępna siła robocza %s." % [
						_people_number(current_employed), _people_number(predicted_employed), workforce_text]
			var explanation := "Produkcja wzrasta o %s PLN/dzień. Podatki +%s PLN/dzień, wpływ do puli inwestycyjnej +%s PLN/dzień, utrzymanie +%s PLN/dzień; %s.%s" % [
				_money_number(delta),
				_money_number(quote.get("tax_delta_pln", 0)),
				_money_number(quote.get("investment_delta_pln", 0)),
				_money_number(quote.get("daily_maintenance_delta_pln", 0)), net_text, workforce_note]
			return {"eligible": true, "status": "candidate", "value": delta,
				"reason": "", "explanation": explanation}
		PRIORITY_MIGRATION:
			var migration: Dictionary = row.get("migration_potential", {})
			if not migration.get("available", false):
				var migration_reason := str(migration.get("reason",
					row.get("migration_potential_reason", "")))
				if migration_reason.is_empty():
					migration_reason = "Brak kompletnych danych migracyjnych do sprawdzenia potencjału."
				return {"eligible": false, "status": "limited", "reason": migration_reason}
			var capacity: Variant = migration.get("available_housing_people")
			if not capacity is int:
				return {"eligible": false, "status": "limited", "reason": "Brak aktualnych danych o pojemności mieszkaniowej po projekcie."}
			if capacity <= 0:
				return {"eligible": false, "status": "limited", "reason": "Po projekcie brak wolnych miejsc; region nie jest rekomendowany dla napływu."}
			var sources: int = int(migration.get("potential_source_regions", 0))
			var baseline_sources: int = int(migration.get("baseline_source_regions", 0))
			if sources <= 0:
				return {"eligible": false, "status": "limited",
					"reason": "Model nie wskazuje zgodnych źródeł ekonomicznych napływu (0 źródeł)."}
			var predicted: int = int(migration.get("predicted_attractiveness", 0))
			var current: int = int(row.get("infrastructure_index", 0))
			var housing_note := ""
			if project_type_id == "HOUSING":
				housing_note = " Projekt zwiększa pojemność mieszkaniową o %s miejsc; liczba miejsc nie jest prognozą liczby migrantów." % _people_number(quote.get("housing_capacity_people", 0))
			var explanation := "Model po projekcie wskazuje %d zgodnych regionów źródłowych wobec %d przed projektem, przy %s wolnych miejscach. To potencjał, nie gwarancja liczby ani salda migracji; spontaniczne przepływy pozostają osobnym składnikiem modelu.%s" % [
				sources, baseline_sources, _people_number(capacity), housing_note]
			if project_type_id != "HOUSING" and predicted != current:
				explanation = "Indeks atrakcyjności wzrasta z %d do %d. %s" % [current, predicted, explanation]
			return {"eligible": true, "status": "candidate", "value": sources,
				"reason": "", "explanation": explanation}
		PRIORITY_EQUALIZATION:
			if project_type_id != "TRANSPORT":
				var project_name: String = PROJECT_TYPE_NAMES.get(project_type_id, project_type_id)
				return {"eligible": false, "status": "unsupported",
					"reason": "%s nie zmienia bezpośrednio indeksu infrastruktury transportowej." % project_name}
			var infrastructure: Variant = row.get("infrastructure_index")
			if not infrastructure is int:
				return {"eligible": false, "status": "limited", "reason": "Brak aktualnego indeksu infrastruktury."}
			var target: Dictionary = row.get("development_program_target", {})
			var program_note := ""
			if not target.is_empty():
				program_note = " Cel aktywnego programu #109: %d; projekt może wnieść +%d pkt." % [
					int(target.get("target_value", 0)), int(target.get("possible_contribution", 0))]
			var equalization_explanation := "Aktualny indeks infrastruktury: %d. Skala %s może dodać %d pkt.%s" % [
				infrastructure, scale, int(quote.get("infrastructure_gain", 0)), program_note]
			return {"eligible": true, "status": "candidate", "value": infrastructure,
				"reason": "", "explanation": equalization_explanation}
	return {"eligible": false, "status": "limited", "reason": "Nieznany priorytet doradcy."}


static func _candidate_is_better(candidate_value: int, candidate_id: String,
		best_value: int, best_id: String, priority: String) -> bool:
	if candidate_value != best_value:
		return candidate_value < best_value if priority == PRIORITY_EQUALIZATION else candidate_value > best_value
	return candidate_id < best_id


static func _program_target_for_row(program: Dictionary, row: Dictionary,
		scale: String, quote: Dictionary, project_type_id: String) -> Dictionary:
	if program.get("status", "") != DevelopmentProgram.STATUS_ACTIVE \
			or program.get("type", "") != DevelopmentProgram.TYPE_REGIONAL_DEVELOPMENT \
			or project_type_id != "TRANSPORT":
		return {}
	for target in program.get("region_targets", []):
		if not target is Dictionary or target.get("region_id") != row.get("region_id"):
			continue
		var target_value: int = int(target.get("target_value", 0))
		var current: Variant = row.get("infrastructure_index")
		var remaining: int = maxi(0, target_value - int(current)) if current is int else 0
		var effect: Dictionary = InvestmentConfig.get_effect(
			InvestmentConfig.DEFAULT_PROJECT_TYPE_ID, scale)
		var possible := mini(int(effect.get("infrastructure_gain", 0)), remaining) \
			if quote.get("available", false) else 0
		return {"target_value": target_value, "current_value": current,
			"remaining_points": remaining, "possible_contribution": possible}
	return {}


static func _read_field(value: Variant, key: String, fallback: Variant = null) -> Variant:
	if value == null:
		return fallback
	var found: Variant = value.get(key, fallback) if value is Dictionary else value.get(key)
	return fallback if found == null else found


static func _availability_reason(reason: String) -> String:
	match reason:
		"investment_in_progress":
			return "Ograniczenie: aktywne zlecenie w regionie."
		"infrastructure_maximum", "effect_exceeds_maximum":
			return "Ograniczenie: limit infrastruktury dla wybranej skali."
		"insufficient_funds":
			return "Ograniczenie: brak środków na projekt w wybranej skali."
		"not_controlled":
			return "Ograniczenie: brak kontroli nad regionem."
		"inactive_region", "unknown_region":
			return "Ograniczenie: region nie jest dostępny."
		"date_out_of_range":
			return "Ograniczenie: nie można wyznaczyć terminu projektu."
		"invalid_maintenance_data":
			return "Ograniczenie: brak poprawnych danych o utrzymaniu infrastruktury."
		"uninitialized":
			return "Ograniczenie: kampania nie jest gotowa do wyceny."
	return "Ograniczenie: komenda inwestycji jest niedostępna (%s)." % reason


static func _money_number(value: Variant) -> String:
	return Money.exact(int(value)).trim_suffix(" zł")


static func _people_number(value: Variant) -> String:
	return Formatter.format_population(int(value))


static func _production_deltas(report: Dictionary, active_ids: Array[String]) -> Dictionary:
	var deltas := {}
	var comparison: Variant = report.get("production_comparison")
	if not comparison is Dictionary or not comparison.get("available", false):
		return deltas
	var changed_count := 0
	for key in ["largest_increases", "largest_decreases"]:
		var changes: Variant = comparison.get(key, [])
		if not changes is Array:
			return {}
		for value in changes:
			if not value is Dictionary:
				continue
			var region_id: Variant = value.get("region_id")
			var delta: Variant = value.get("change_pln_per_day")
			if region_id is String and active_ids.has(region_id) and delta is int:
				deltas[region_id] = delta
				changed_count += 1
	var report_rows: Variant = report.get("production_by_region")
	if not report_rows is Dictionary:
		return deltas
	var complete_ids: Array[String] = []
	for region_id in active_ids:
		var current: Variant = report_rows.get(region_id)
		if current is Dictionary and current.get("complete", false) \
				and current.get("production_pln") is int:
			complete_ids.append(region_id)
	var unchanged_count: Variant = comparison.get("unchanged_regions")
	if not unchanged_count is int or changed_count + unchanged_count != complete_ids.size():
		return deltas
	for region_id in complete_ids:
		if not deltas.has(region_id):
			deltas[region_id] = 0
	return deltas
