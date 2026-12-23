extends RefCounted
class_name RegionComparisonViewModel

const MigrationPlanner = preload("res://scripts/simulation/migration_planner.gd")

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


static func build_rows(reader, catalog, country_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if reader == null or catalog == null or country_id.is_empty():
		return result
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
		var population_delta: Variant = migration_balance
		var production_delta: Variant = production_deltas.get(region_id)
		var regional_problem_signals: Array[Dictionary] = []
		for signal_record: Dictionary in signals_by_region.get(region_id, []):
			regional_problem_signals.append(signal_record.duplicate(true))
		regional_problem_signals.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return str(a.get("signal_type", "")) < str(b.get("signal_type", "")))
		result.append({
			"region_id": region_id,
			"region_name": region.name,
			"population_people": population,
			"population_delta_people": population_delta,
			"infrastructure_index": infrastructure,
			"daily_production_pln": production,
			"daily_production_delta_pln": production_delta,
			"production_per_capita_pln": per_capita,
			"production_per_capita_reason": per_capita_reason,
			"daily_tax_revenue_pln": taxes,
			"available_housing_people": available_housing,
			"last_month_net_migration": migration_balance,
			"migration_tooltip": migration_tooltip,
			"regional_problem_signals": regional_problem_signals,
		})
	return result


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
