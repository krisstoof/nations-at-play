extends RefCounted

const DomainDate = preload("res://scripts/domain/domain_date.gd")
const InvestmentReport = preload("res://scripts/domain/world/investment_completion_report.gd")

const REPORT_KEYS := ["period_start_date", "monthly_data_complete", "production_by_region",
	"production_comparison", "monthly_completed_projects", "migration_highlights",
	"finance_reconciled", "country_id", "regional_production_pln",
	"regional_sum_matches_country"]


static func has_monthly_report(summary: Variant) -> bool:
	return summary is Dictionary and summary.has_all(REPORT_KEYS)


static func migrate_legacy_project_types(summary: Dictionary) -> Dictionary:
	var result := summary.duplicate(true)
	if not result.has("monthly_completed_projects"):
		return result
	var projects: Variant = result.get("monthly_completed_projects", [])
	if projects is Array:
		var normalized_projects: Array[Dictionary] = []
		for project in projects:
			if not project is Dictionary:
				return result
			var normalized: InvestmentReport = InvestmentReport.from_dictionary(project)
			if normalized == null:
				return result
			normalized_projects.append(normalized.to_dictionary())
		result["monthly_completed_projects"] = normalized_projects
	return result


## Converts period-scoped daily output counters into the persistent, read-only
## regional snapshot and a stable comparison against the preceding close.
static func build_production(active_region_ids: Array[String], period_days: int,
		country_production_pln: int, regional_counters: Dictionary,
		tracking_complete: bool, previous_summary: Dictionary) -> Dictionary:
	if period_days < 1 or country_production_pln < 0:
		return {"success": false, "error": "invalid_period"}
	var ids := active_region_ids.duplicate()
	ids.sort()
	var rows := {}
	var regional_total := 0
	for id in ids:
		var counter: Variant = regional_counters.get(id, {})
		if not counter is Dictionary:
			return {"success": false, "error": "invalid_region_counter"}
		var production: Variant = counter.get("production_pln", 0)
		var days_observed: Variant = counter.get("days_observed", 0)
		if not production is int or production < 0 or not days_observed is int \
				or days_observed < 0 or days_observed > period_days:
			return {"success": false, "error": "invalid_region_counter"}
		var has_observation: bool = days_observed > 0
		rows[id] = {"region_id": id,
			"production_pln": production if has_observation else null,
			"days_observed": days_observed,
			"complete": tracking_complete and days_observed == period_days}
		if has_observation:
			var next_total: int = regional_total + production
			if next_total < regional_total:
				return {"success": false, "error": "production_overflow"}
			regional_total = next_total
	if tracking_complete and regional_total != country_production_pln:
		return {"success": false, "error": "regional_total_mismatch"}
	var comparison := _build_comparison(rows, period_days, tracking_complete,
		previous_summary)
	return {"success": true,
		"production_by_region": rows,
		"production_comparison": comparison,
		"regional_production_pln": regional_total,
		"regional_sum_matches_country": tracking_complete and regional_total == country_production_pln}


static func sort_project_completions(projects: Array[Dictionary]) -> Array[Dictionary]:
	var sorted: Array[Dictionary] = []
	for project in projects:
		sorted.append(project.duplicate(true))
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.get("completion_date", "") != b.get("completion_date", ""):
			return a.get("completion_date", "") < b.get("completion_date", "")
		if a.get("region_id", "") != b.get("region_id", ""):
			return a.get("region_id", "") < b.get("region_id", "")
		return a.get("order_id", "") < b.get("order_id", ""))
	return sorted


static func build_migration_highlights(regional_migration: Dictionary) -> Dictionary:
	var inflows: Array[Dictionary] = []
	var outflows: Array[Dictionary] = []
	var ids: Array = regional_migration.keys()
	ids.sort()
	for id in ids:
		var row: Variant = regional_migration[id]
		if not row is Dictionary:
			continue
		var incoming: Variant = row.get("incoming_people", 0)
		var outgoing: Variant = row.get("outgoing_people", 0)
		if incoming is int and incoming > 0:
			inflows.append({"region_id": id, "people": incoming})
		if outgoing is int and outgoing > 0:
			outflows.append({"region_id": id, "people": outgoing})
	inflows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.people != b.people:
			return a.people > b.people
		return a.region_id < b.region_id)
	outflows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.people != b.people:
			return a.people > b.people
		return a.region_id < b.region_id)
	return {"largest_inflows": inflows, "largest_outflows": outflows}


static func is_valid_month_summary(summary: Variant, active_region_ids: Array[String],
		country_id: String) -> bool:
	if not summary is Dictionary:
		return false
	var has_report_data := false
	for key in REPORT_KEYS:
		has_report_data = has_report_data or summary.has(key)
	if not has_report_data:
		return true
	if not has_monthly_report(summary) or not summary.get("monthly_data_complete") is bool \
			or not summary.get("production_by_region") is Dictionary \
			or not summary.get("production_comparison") is Dictionary \
			or not summary.get("monthly_completed_projects") is Array \
			or not summary.get("regional_production_pln") is int \
			or not summary.get("regional_sum_matches_country") is bool \
			or summary.get("finance_reconciled") != true:
		return false
	var has_finance_details: bool = summary.has("investment_income_pln") \
		or summary.has("investment_expenses_pln") or summary.has("opening_balance_pln") \
		or summary.has("net_change_pln") or summary.has("closing_balance_pln") \
		or summary.has("diplomatic_expenses_pln") \
		or summary.has("finance_ledger_version") \
		or summary.has("infrastructure_maintenance_due_pln") \
		or summary.has("infrastructure_maintenance_paid_pln") \
		or summary.has("infrastructure_maintenance_unpaid_pln")
	var refunds: Variant = summary.get("investment_refunds_pln", 0)
	if not refunds is int or refunds < 0:
		return false
	var maintenance_paid := 0
	var diplomatic_expenses := 0
	var has_maintenance_ledger: bool = summary.has("finance_ledger_version") \
		or summary.has("infrastructure_maintenance_due_pln") \
		or summary.has("infrastructure_maintenance_paid_pln") \
		or summary.has("infrastructure_maintenance_unpaid_pln")
	if has_maintenance_ledger:
		for key in ["infrastructure_maintenance_due_pln", "infrastructure_maintenance_paid_pln",
				"infrastructure_maintenance_unpaid_pln"]:
			if not summary.get(key) is int or summary[key] < 0:
				return false
		if summary.get("finance_ledger_version") not in [2, 3] \
				or summary.infrastructure_maintenance_due_pln < summary.infrastructure_maintenance_paid_pln \
				or summary.infrastructure_maintenance_due_pln - summary.infrastructure_maintenance_paid_pln \
				!= summary.infrastructure_maintenance_unpaid_pln:
			return false
		maintenance_paid = summary.infrastructure_maintenance_paid_pln
		if summary.get("finance_ledger_version") == 3:
			if not summary.get("diplomatic_expenses_pln") is int \
					or summary.diplomatic_expenses_pln < 0:
				return false
			diplomatic_expenses = summary.diplomatic_expenses_pln
	elif summary.has("diplomatic_expenses_pln"):
		return false
	if has_finance_details:
		for key in ["investment_income_pln", "investment_expenses_pln", "opening_balance_pln",
				"net_change_pln", "closing_balance_pln"]:
			if not summary.get(key) is int:
				return false
		if summary.investment_income_pln < 0 \
				or summary.investment_expenses_pln < 0 or summary.opening_balance_pln < 0 \
				or summary.closing_balance_pln < 0 \
				or summary.investment_income_pln > 9223372036854775807 - refunds \
				or summary.investment_expenses_pln > 9223372036854775807 - maintenance_paid:
			return false
		if summary.investment_expenses_pln + maintenance_paid \
				> 9223372036854775807 - diplomatic_expenses:
			return false
		var calculated_net: int = summary.investment_income_pln + refunds \
			- summary.investment_expenses_pln - maintenance_paid - diplomatic_expenses
		if calculated_net != summary.net_change_pln \
				or (calculated_net > 0 and summary.opening_balance_pln > 9223372036854775807 - calculated_net) \
				or (calculated_net < 0 and summary.opening_balance_pln < -calculated_net) \
				or summary.opening_balance_pln + calculated_net != summary.closing_balance_pln:
			return false
	var start_date: Variant = summary.get("period_start_date")
	var end_date: Variant = summary.get("end_date")
	var days: Variant = summary.get("days")
	if not start_date is String or not end_date is String or not DomainDate.is_valid(start_date) \
			or not DomainDate.is_valid(end_date) or start_date > end_date \
			or start_date.substr(0, 7) != end_date.substr(0, 7) or not days is int \
			or end_date.substr(8, 2).to_int() - start_date.substr(8, 2).to_int() + 1 != days \
			or summary.get("country_id") != country_id:
		return false
	var tracking_complete: bool = summary.monthly_data_complete
	var regional_rows: Dictionary = summary.production_by_region
	if regional_rows.size() != active_region_ids.size():
		return false
	var regional_total := 0
	var sorted_ids := active_region_ids.duplicate()
	sorted_ids.sort()
	for id in sorted_ids:
		if not regional_rows.get(id) is Dictionary:
			return false
		var row: Dictionary = regional_rows[id]
		var amount: Variant = row.get("production_pln")
		var observed: Variant = row.get("days_observed")
		var complete: Variant = row.get("complete")
		if row.get("region_id") != id or not observed is int or observed < 0 or observed > days \
				or not complete is bool:
			return false
		if amount != null:
			if not amount is int or amount < 0 or observed == 0:
				return false
			if amount > 9223372036854775807 - regional_total:
				return false
			regional_total += amount
		elif observed > 0:
			return false
		if complete != (tracking_complete and observed == days and amount is int):
			return false
		if tracking_complete and (observed != days or amount == null):
			return false
	if tracking_complete and regional_total != summary.get("production_pln", -1):
		return false
	var country_production: Variant = summary.get("production_pln")
	if not country_production is int or country_production < 0 \
			or summary.regional_production_pln != regional_total \
			or summary.regional_sum_matches_country != \
			(tracking_complete and regional_total == country_production):
		return false
	if not _is_valid_comparison(summary.production_comparison, regional_rows,
			active_region_ids, tracking_complete):
		return false
	if not summary.get("migration") is Dictionary or not summary.migration.get("country") is Dictionary \
			or summary.migration.country.get("country_id") != country_id \
			or not summary.migration.get("regions") is Dictionary \
			or not summary.get("migration_highlights") is Dictionary \
			or summary.migration_highlights != build_migration_highlights(summary.migration.regions):
		return false
	var project_ids := {}
	for project in summary.monthly_completed_projects:
		if not InvestmentReport.is_valid(project) or project_ids.has(project.order_id) \
				or project.country_id != country_id or not active_region_ids.has(project.region_id) \
				or project.completion_date < start_date or project.completion_date > end_date:
			return false
		project_ids[project.order_id] = true
	return summary.get("production_source") == "regional_economy_daily_ledger"


static func _is_valid_comparison(comparison: Dictionary, regional_rows: Dictionary,
		active_region_ids: Array[String], tracking_complete: bool) -> bool:
	for key in ["available", "basis", "previous_start_date", "previous_end_date",
			"largest_increases", "largest_decreases", "unchanged_regions", "reason"]:
		if not comparison.has(key):
			return false
	if not comparison.get("available") is bool or comparison.basis != "average_daily_production_pln" \
			or not comparison.get("largest_increases") is Array \
			or not comparison.get("largest_decreases") is Array \
			or not comparison.get("unchanged_regions") is int or comparison.unchanged_regions < 0 \
			or not comparison.get("reason") is String:
		return false
	if not comparison.available:
		return comparison.largest_increases.is_empty() and comparison.largest_decreases.is_empty() \
			and comparison.unchanged_regions == 0 and not comparison.reason.is_empty()
	if not tracking_complete or not DomainDate.is_valid(comparison.previous_start_date) \
			or not DomainDate.is_valid(comparison.previous_end_date) \
			or comparison.previous_start_date > comparison.previous_end_date \
			or comparison.reason != "":
		return false
	return _valid_change_rows(comparison.largest_increases, regional_rows, active_region_ids, true) \
		and _valid_change_rows(comparison.largest_decreases, regional_rows, active_region_ids, false)


static func _valid_change_rows(rows: Array, regional_rows: Dictionary,
		active_region_ids: Array[String], increase: bool) -> bool:
	var seen := {}
	var previous_delta: Variant = null
	var previous_id := ""
	for row in rows:
		if not row is Dictionary:
			return false
		var id: Variant = row.get("region_id")
		var current_average: Variant = row.get("current_average_daily_pln")
		var previous_average: Variant = row.get("previous_average_daily_pln")
		var delta: Variant = row.get("change_pln_per_day")
		if not id is String or not active_region_ids.has(id) or seen.has(id) \
				or not regional_rows.get(id) is Dictionary \
				or not regional_rows[id].get("complete", false) \
				or not current_average is int or current_average < 0 \
				or not previous_average is int or previous_average < 0 \
				or not delta is int or delta != current_average - previous_average \
				or (increase and delta <= 0) or (not increase and delta >= 0):
			return false
		if previous_delta != null:
			if increase and (delta > previous_delta or (delta == previous_delta and id < previous_id)):
				return false
			if not increase and (delta < previous_delta or (delta == previous_delta and id < previous_id)):
				return false
		seen[id] = true
		previous_delta = delta
		previous_id = id
	return true


static func _build_comparison(regional_rows: Dictionary, period_days: int,
		tracking_complete: bool, previous_summary: Dictionary) -> Dictionary:
	var comparison := {"available": false, "basis": "average_daily_production_pln",
		"previous_start_date": "", "previous_end_date": "",
		"largest_increases": [], "largest_decreases": [],
		"unchanged_regions": 0, "reason": ""}
	if not tracking_complete:
		comparison.reason = "current_period_incomplete"
		return comparison
	if previous_summary.is_empty():
		comparison.reason = "no_previous_period"
		return comparison
	if not previous_summary.get("monthly_data_complete", false) \
			or not previous_summary.get("production_by_region") is Dictionary:
		comparison.reason = "previous_period_unavailable"
		return comparison
	var previous_days: Variant = previous_summary.get("days")
	var previous_rows: Dictionary = previous_summary.production_by_region
	if not previous_days is int or previous_days < 1:
		comparison.reason = "previous_period_unavailable"
		return comparison
	comparison.previous_start_date = str(previous_summary.get("period_start_date", ""))
	comparison.previous_end_date = str(previous_summary.get("end_date", ""))
	var increases: Array[Dictionary] = []
	var decreases: Array[Dictionary] = []
	for id in regional_rows:
		var current: Dictionary = regional_rows[id]
		var previous: Variant = previous_rows.get(id)
		if not current.get("complete", false) or not previous is Dictionary \
				or not previous.get("complete", false):
			continue
		var current_total: Variant = current.get("production_pln")
		var previous_total: Variant = previous.get("production_pln")
		if not current_total is int or not previous_total is int:
			continue
		var current_average := _rounded_daily_average(current_total, period_days)
		var previous_average := _rounded_daily_average(previous_total, previous_days)
		var delta: int = current_average - previous_average
		if delta == 0:
			comparison.unchanged_regions += 1
			continue
		var row := {"region_id": id,
			"current_average_daily_pln": current_average,
			"previous_average_daily_pln": previous_average,
			"change_pln_per_day": delta}
		if delta > 0:
			increases.append(row)
		else:
			decreases.append(row)
	increases.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.change_pln_per_day != b.change_pln_per_day:
			return a.change_pln_per_day > b.change_pln_per_day
		return a.region_id < b.region_id)
	decreases.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.change_pln_per_day != b.change_pln_per_day:
			return a.change_pln_per_day < b.change_pln_per_day
		return a.region_id < b.region_id)
	var comparable_count: int = increases.size() + decreases.size() + comparison.unchanged_regions
	if comparable_count == 0:
		comparison.reason = "no_comparable_regions"
		comparison.previous_start_date = ""
		comparison.previous_end_date = ""
		return comparison
	comparison.available = true
	comparison.largest_increases = increases
	comparison.largest_decreases = decreases
	return comparison


static func _rounded_daily_average(total: int, days: int) -> int:
	var whole := total / days
	var remainder := total % days
	return whole + (1 if remainder * 2 >= days else 0)
