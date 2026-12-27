extends RefCounted
class_name RegionComparisonViewModel

const MigrationPlanner = preload("res://scripts/simulation/migration_planner.gd")
const MigrationConfig = preload("res://scripts/simulation/migration_config.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const DevelopmentProgram = preload("res://scripts/domain/world/development_program.gd")
const Money = preload("res://scripts/ui/finance_format.gd")
const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")

const PRIORITY_PRODUCTION := "production"
const PRIORITY_MIGRATION := "migration"
const PRIORITY_EQUALIZATION := "equalization"
const PRIORITIES := [PRIORITY_PRODUCTION, PRIORITY_MIGRATION, PRIORITY_EQUALIZATION]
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
		project_type_id: String = InvestmentConfig.DEFAULT_PROJECT_TYPE_ID) -> Array[Dictionary]:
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
		project_type_id)
	var migration_potential_data: Dictionary = {"regions": {}, "reason": ""}
	if priority == PRIORITY_MIGRATION:
		migration_potential_data = _migration_potential_by_region(
			reader, catalog, country_id, quotes_by_region)
	var migration_potential: Dictionary = migration_potential_data.get("regions", {})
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
		var row := {
			"region_id": region_id,
			"region_name": region.name,
			"population_people": population,
			"population_delta_people": migration_balance,
			"infrastructure_index": infrastructure,
			"daily_production_pln": production,
			"daily_production_delta_pln": production_deltas.get(region_id),
			"production_per_capita_pln": per_capita,
			"production_per_capita_reason": per_capita_reason,
			"daily_tax_revenue_pln": taxes,
			"available_housing_people": available_housing,
			"last_month_net_migration": migration_balance,
			"migration_tooltip": migration_tooltip,
			"regional_problem_signals": regional_problem_signals,
			"investment_in_progress": active_investment_regions.has(region_id),
			"investment_quote": quote.duplicate(true),
			"advisor_priority": priority,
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
		var region_name: String = region.name if region != null else region_id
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
		scale: String, project_type_id: String) -> Dictionary:
	var quotes := {}
	if reader == null or not reader.has_method("quote_infrastructure_investment"):
		return quotes
	for region_id in ids:
		var region = catalog.get_region(region_id)
		if region == null or region.country_id != country_id or region.admin_level != 1:
			continue
		var quote: Variant = reader.quote_infrastructure_investment({
			"type": "start_infrastructure_investment",
			"region_id": region_id,
			"investment_type_id": project_type_id,
			"scale": scale,
		})
		if quote is Dictionary:
			quotes[region_id] = quote.duplicate(true)
	return quotes


static func _migration_potential_by_region(reader, catalog, country_id: String,
		quotes_by_region: Dictionary) -> Dictionary:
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
