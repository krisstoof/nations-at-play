extends RefCounted

const DomainDate = preload("res://scripts/domain/domain_date.gd")
const DevelopmentProgram = preload("res://scripts/domain/world/development_program.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")

const SCHEMA_VERSION := 1
const MAX_INT: int = 9223372036854775807
const FINANCE_KEYS := ["production_pln", "tax_revenue_pln", "investment_income_pln",
	"investment_refunds_pln", "investment_expenses_pln", "diplomatic_expenses_pln",
	"infrastructure_maintenance_due_pln", "infrastructure_maintenance_paid_pln",
	"infrastructure_maintenance_unpaid_pln"]


static func create_state(year: int, period_start_date: String, opening_balance_pln: Variant,
		region_snapshot: Dictionary, data_complete: bool = true,
		start_snapshot_known: bool = true) -> Dictionary:
	var accumulator := _new_accumulator(year, period_start_date, opening_balance_pln,
		region_snapshot, region_snapshot, data_complete, start_snapshot_known)
	return {"schema_version": SCHEMA_VERSION, "accumulator": accumulator, "last_report": {}}


## Legacy saves have no trustworthy annual baseline. The first closed monthly ledger
## is still accumulated, while year-to-date comparisons remain unavailable.
static func create_legacy_state(year: int, start_date: String,
		region_snapshot: Dictionary) -> Dictionary:
	var result := create_state(year, start_date, null, region_snapshot, false, false)
	result.accumulator["start_regions"] = {}
	return result


static func append_month(accumulator: Dictionary, month: Dictionary,
		closing_regions: Dictionary) -> Dictionary:
	if accumulator.is_empty() or month.is_empty() or not month.has_all([
			"year", "period_start_date", "end_date", "days", "finance_reconciled",
			"opening_balance_pln", "closing_balance_pln", "net_change_pln",
			"monthly_data_complete", "production_by_region", "migration",
			"monthly_completed_projects"]):
		return {"success": false, "error": "invalid_month"}
	var year: Variant = accumulator.get("year")
	var month_year: Variant = month.get("year")
	var period_start: Variant = month.get("period_start_date")
	var end_date: Variant = month.get("end_date")
	var days: Variant = month.get("days")
	if not year is int or not month_year is int or month_year != year \
			or not period_start is String or not end_date is String \
			or not DomainDate.is_valid(period_start) or not DomainDate.is_valid(end_date) \
			or period_start > end_date or period_start.substr(0, 4).to_int() != year \
			or end_date.substr(0, 4).to_int() != year or not days is int or days < 1 \
			or end_date.substr(8, 2).to_int() - period_start.substr(8, 2).to_int() + 1 != days \
			or not month.get("monthly_data_complete") is bool \
			or not month.get("finance_reconciled") is bool \
			or not month.get("production_by_region") is Dictionary \
			or not month.get("migration") is Dictionary \
			or not month.migration.get("regions") is Dictionary \
			or not month.get("monthly_completed_projects") is Array \
			or not closing_regions is Dictionary:
		return {"success": false, "error": "invalid_month"}
	if not _valid_month_finances(month) or not _valid_regions_dictionary(closing_regions,
			accumulator.get("regional_production", {}).keys(), false):
		return {"success": false, "error": "invalid_month_data"}
	var last_month_end: String = str(accumulator.get("last_month_end_date", ""))
	if not last_month_end.is_empty() and end_date <= last_month_end:
		return {"success": false, "error": "month_out_of_order"}
	var result: Dictionary = accumulator.duplicate(true)
	var first_month: bool = int(result.get("months", 0)) == 0
	var opening: Variant = result.get("opening_balance_pln")
	if first_month and opening == null:
		result["opening_balance_pln"] = month.opening_balance_pln
		result["period_start_date"] = period_start
		opening = month.opening_balance_pln
	elif opening is int and first_month and opening != month.opening_balance_pln:
		return {"success": false, "error": "opening_balance_mismatch"}
	if not first_month and result.get("closing_balance_pln") != month.opening_balance_pln:
		return {"success": false, "error": "monthly_balance_gap"}
	var new_days := _checked_add(int(result.get("days", 0)), days)
	var new_months := _checked_add(int(result.get("months", 0)), 1)
	if not new_days.success or not new_months.success:
		return {"success": false, "error": "period_overflow"}
	result["days"] = new_days.value
	result["months"] = new_months.value
	result["data_complete"] = bool(result.get("data_complete", false)) \
		and month.monthly_data_complete
	result["monthly_finance_reconciled"] = bool(result.get("monthly_finance_reconciled", true)) \
		and month.finance_reconciled
	result["closing_balance_pln"] = month.closing_balance_pln
	result["last_month_end_date"] = end_date
	for key in FINANCE_KEYS + ["net_change_pln"]:
		var current: Variant = result.get(key, 0)
		var amount: Variant = month.get(key)
		if not current is int or not amount is int:
			return {"success": false, "error": "invalid_finance_value"}
		var sum := _checked_add(current, amount)
		if not sum.success:
			return {"success": false, "error": "finance_overflow"}
		result[key] = sum.value
	var production_rows: Dictionary = month.production_by_region
	var migration_rows: Dictionary = month.migration.regions
	var accumulated_production: Dictionary = result.regional_production
	var accumulated_migration: Dictionary = result.regional_net_migration
	for region_id in accumulated_production.keys():
		var monthly_production: Variant = production_rows.get(region_id)
		if not monthly_production is Dictionary:
			return {"success": false, "error": "missing_monthly_production"}
		var observed: Variant = monthly_production.get("days_observed")
		var amount: Variant = monthly_production.get("production_pln")
		if not observed is int or observed < 0 or observed > days \
				or (amount != null and (not amount is int or amount < 0)) \
				or (amount == null and observed > 0):
			return {"success": false, "error": "invalid_monthly_production"}
		var production_row: Dictionary = accumulated_production[region_id]
		if amount is int:
			var production_sum := _checked_add(int(production_row.production_pln), amount)
			if not production_sum.success:
				return {"success": false, "error": "regional_production_overflow"}
			production_row.production_pln = production_sum.value
		var observed_sum := _checked_add(int(production_row.days_observed), observed)
		if not observed_sum.success:
			return {"success": false, "error": "regional_days_overflow"}
		production_row.days_observed = observed_sum.value
		accumulated_production[region_id] = production_row
		var migration_row: Variant = migration_rows.get(region_id)
		var migration_total: Variant = accumulated_migration.get(region_id)
		var monthly_net: Variant = migration_row.get("net_migration") if migration_row is Dictionary else null
		if monthly_net is int and migration_total is int:
			var migration_sum := _checked_add(migration_total, monthly_net)
			if not migration_sum.success:
				return {"success": false, "error": "regional_migration_overflow"}
			accumulated_migration[region_id] = migration_sum.value
		else:
			accumulated_migration[region_id] = null
	result["regional_production"] = accumulated_production
	result["regional_net_migration"] = accumulated_migration
	var projects: Array = result.completed_projects
	var seen_projects := {}
	for index in projects.size():
		var saved_project: Variant = projects[index]
		if saved_project is Dictionary:
			seen_projects[str(saved_project.get("order_id", ""))] = true
			var saved_type_id: Variant = saved_project.get("investment_type_id",
				InvestmentConfig.DEFAULT_PROJECT_TYPE_ID)
			var saved_scale_id: Variant = saved_project.get("investment_scale", "")
			if not saved_type_id is String or not InvestmentConfig.is_project_type_available(saved_type_id) \
					or not saved_scale_id is String or InvestmentConfig.get_scale(saved_scale_id).is_empty():
				return {"success": false, "error": "invalid_completed_project"}
			var normalized_project: Dictionary = saved_project.duplicate(true)
			normalized_project["investment_type_id"] = saved_type_id
			projects[index] = normalized_project
	for project in month.monthly_completed_projects:
		if not project is Dictionary or not project.has_all(["order_id", "region_id",
				"completion_date", "investment_scale", "cost_pln"]) \
				or not project.order_id is String or not project.region_id is String \
				or not project.completion_date is String or not project.investment_scale is String \
				or not project.cost_pln is int or project.cost_pln < 0 \
				or seen_projects.has(project.order_id):
			return {"success": false, "error": "invalid_completed_project"}
		var project_type_id: Variant = project.get("investment_type_id",
			InvestmentConfig.DEFAULT_PROJECT_TYPE_ID)
		if not project_type_id is String or not InvestmentConfig.is_project_type_available(project_type_id) \
				or InvestmentConfig.get_scale(project.investment_scale).is_empty():
			return {"success": false, "error": "invalid_completed_project"}
		seen_projects[project.order_id] = true
		projects.append({"order_id": project.order_id, "region_id": project.region_id,
			"completion_date": project.completion_date,
			"investment_type_id": project_type_id,
			"investment_scale": project.investment_scale, "cost_pln": project.cost_pln})
	result["completed_projects"] = projects
	result["end_regions"] = closing_regions.duplicate(true)
	var expected_net := _checked_add(int(result.get("investment_income_pln", 0)),
		int(result.get("investment_refunds_pln", 0)))
	var investment_and_maintenance := _checked_add(int(result.get("investment_expenses_pln", 0)),
		int(result.get("infrastructure_maintenance_paid_pln", 0)))
	var costs := _checked_add(investment_and_maintenance.value if investment_and_maintenance.success else 0,
		int(result.get("diplomatic_expenses_pln", 0)))
	if not expected_net.success or not investment_and_maintenance.success or not costs.success:
		return {"success": false, "error": "finance_overflow"}
	expected_net = _checked_add(expected_net.value, -costs.value)
	if not expected_net.success or expected_net.value != result.net_change_pln:
		return {"success": false, "error": "annual_finance_mismatch"}
	if opening is int:
		var expected_close := _checked_add(opening, result.net_change_pln)
		if not expected_close.success or expected_close.value != result.closing_balance_pln:
			return {"success": false, "error": "annual_finance_mismatch"}
	return {"success": true, "accumulator": result}


static func close_year(accumulator: Dictionary, end_date: String, closing_balance_pln: int,
		program: Dictionary, country_id: String) -> Dictionary:
	if accumulator.is_empty() or not DomainDate.is_valid(end_date) \
			or not end_date.ends_with("-12-31") or accumulator.get("months", 0) < 1 \
			or accumulator.get("last_month_end_date", "") != end_date \
			or not program is Dictionary or not country_id is String:
		return {"success": false, "error": "invalid_year_close"}
	var year: int = accumulator.year
	var period_start: String = accumulator.period_start_date
	if end_date.substr(0, 4).to_int() != year or period_start.substr(0, 4).to_int() != year \
			or not _valid_monthly_accumulator(accumulator):
		return {"success": false, "error": "invalid_year_accumulator"}
	var opening_balance: Variant = accumulator.get("opening_balance_pln")
	var calculated_net: Variant = accumulator.get("net_change_pln")
	var finance_reconciled: bool = accumulator.get("monthly_finance_reconciled", false) \
		and opening_balance is int and calculated_net is int
	if finance_reconciled:
		var expected_close := _checked_add(opening_balance, calculated_net)
		finance_reconciled = expected_close.success and expected_close.value == closing_balance_pln
	var region_rows: Array[Dictionary] = _build_region_rows(accumulator)
	var changes := _build_change_highlights(region_rows)
	var annual_production := _build_annual_production_rows(accumulator)
	var report := {"schema_version": SCHEMA_VERSION, "country_id": country_id,
		"year": year, "period_start_date": period_start, "end_date": end_date,
		"days": int(accumulator.days), "months": int(accumulator.months),
		"partial_period": period_start != "%04d-01-01" % year \
			or not accumulator.get("data_complete", false),
		"data_complete": bool(accumulator.get("data_complete", false)),
		"start_snapshot_known": bool(accumulator.get("start_snapshot_known", false)),
		"start_snapshot": {"date": period_start, "balance_pln": opening_balance,
			"known": bool(accumulator.get("start_snapshot_known", false)),
			"regions": accumulator.get("start_regions", {}).duplicate(true)},
		"end_snapshot_known": true,
		"end_snapshot": {"date": end_date, "balance_pln": closing_balance_pln,
			"known": true,
			"regions": accumulator.get("end_regions", {}).duplicate(true)},
		"production_pln": int(accumulator.get("production_pln", 0)),
		"tax_revenue_pln": int(accumulator.get("tax_revenue_pln", 0)),
		"investment_income_pln": int(accumulator.get("investment_income_pln", 0)),
		"investment_refunds_pln": int(accumulator.get("investment_refunds_pln", 0)),
		"investment_expenses_pln": int(accumulator.get("investment_expenses_pln", 0)),
		"diplomatic_expenses_pln": int(accumulator.get("diplomatic_expenses_pln", 0)),
		"infrastructure_maintenance_due_pln": int(accumulator.get("infrastructure_maintenance_due_pln", 0)),
		"infrastructure_maintenance_paid_pln": int(accumulator.get("infrastructure_maintenance_paid_pln", 0)),
		"infrastructure_maintenance_unpaid_pln": int(accumulator.get("infrastructure_maintenance_unpaid_pln", 0)),
		"net_change_pln": int(accumulator.get("net_change_pln", 0)),
		"opening_balance_pln": opening_balance, "closing_balance_pln": closing_balance_pln,
		"finance_reconciled": finance_reconciled,
		"regional_production": annual_production,
		"regions": region_rows,
		"largest_infrastructure_change": changes.largest_infrastructure_change,
		"smallest_infrastructure_change": changes.smallest_infrastructure_change,
		"largest_production_per_capita_change": changes.largest_production_per_capita_change,
		"smallest_production_per_capita_change": changes.smallest_production_per_capita_change,
		"completed_projects": accumulator.get("completed_projects", []).duplicate(true),
		"development_program": program.duplicate(true)}
	return {"success": true, "report": report}


static func is_valid_state(value: Variant, active_region_ids: Array[String], country_id: String,
		current_date: String, program_sequence: int) -> bool:
	if not value is Dictionary or value.size() != 3 \
			or value.get("schema_version") != SCHEMA_VERSION \
			or not value.get("accumulator") is Dictionary \
			or not value.get("last_report") is Dictionary \
			or not DomainDate.is_valid(current_date):
		return false
	var accumulator: Dictionary = value.accumulator
	if not _valid_monthly_accumulator(accumulator) \
			or accumulator.get("year") != current_date.substr(0, 4).to_int() \
			or accumulator.end_regions.size() != active_region_ids.size() \
			or accumulator.regional_production.size() != active_region_ids.size() \
			or accumulator.regional_net_migration.size() != active_region_ids.size() \
			or not _valid_regions_dictionary(accumulator.end_regions, active_region_ids, false) \
			or (accumulator.start_snapshot_known \
				and not _valid_regions_dictionary(accumulator.start_regions, active_region_ids, false)):
		return false
	if not value.last_report.is_empty() \
			and (not is_valid_report(value.last_report, active_region_ids, country_id, program_sequence) \
				or value.last_report.year != accumulator.year - 1):
		return false
	return true


static func is_valid_report(report: Variant, active_region_ids: Array[String], country_id: String,
		program_sequence: int) -> bool:
	if not report is Dictionary or report.get("schema_version") != SCHEMA_VERSION \
			or report.get("country_id") != country_id or not report.get("year") is int \
			or not report.get("period_start_date") is String or not report.get("end_date") is String \
			or not DomainDate.is_valid(report.period_start_date) \
			or not DomainDate.is_valid(report.end_date) \
			or report.period_start_date > report.end_date \
			or report.period_start_date.substr(0, 4).to_int() != report.year \
			or report.end_date != "%04d-12-31" % report.year \
			or not report.get("days") is int or report.days < 1 \
			or not report.get("months") is int or report.months < 1 or report.months > 12 \
			or not report.get("partial_period") is bool or not report.get("data_complete") is bool \
			or not report.get("start_snapshot_known") is bool \
			or report.get("end_snapshot_known") != true \
			or not report.get("start_snapshot") is Dictionary \
			or not report.get("end_snapshot") is Dictionary \
			or not report.get("regions") is Array \
			or report.regions.size() != active_region_ids.size() \
			or not report.get("regional_production") is Dictionary \
			or not report.get("completed_projects") is Array \
			or not report.get("development_program") is Dictionary \
			or not report.get("finance_reconciled") is bool:
		return false
	if report.year < 1 or report.days > 366 \
			or report.days != _days_inclusive(report.period_start_date, report.end_date) \
			or report.months != 13 - report.period_start_date.substr(5, 2).to_int() \
			or report.partial_period != (report.period_start_date != "%04d-01-01" % report.year \
				or not report.data_complete):
		return false
	for key in FINANCE_KEYS + ["net_change_pln", "closing_balance_pln"]:
		var finance_amount: Variant = report.get(key,
			0 if key == "diplomatic_expenses_pln" else null)
		if not finance_amount is int \
				or (finance_amount < 0 and key in FINANCE_KEYS + ["closing_balance_pln"]):
			return false
	var opening: Variant = report.get("opening_balance_pln")
	if opening != null and (not opening is int or opening < 0):
		return false
	if report.finance_reconciled:
		if not opening is int:
			return false
		var budget_delta := _checked_add(report.investment_income_pln, report.investment_refunds_pln)
		var investment_and_maintenance := _checked_add(report.investment_expenses_pln,
			report.infrastructure_maintenance_paid_pln)
		var budget_costs := _checked_add(
			investment_and_maintenance.value if investment_and_maintenance.success else 0,
			report.get("diplomatic_expenses_pln", 0))
		if not budget_delta.success or not investment_and_maintenance.success or not budget_costs.success:
			return false
		budget_delta = _checked_add(budget_delta.value, -budget_costs.value)
		var expected_close := _checked_add(opening, report.net_change_pln)
		if not budget_delta.success or not expected_close.success \
				or budget_delta.value != report.net_change_pln \
				or expected_close.value != report.closing_balance_pln:
			return false
	var start_known: bool = report.start_snapshot_known
	if report.start_snapshot.get("date") != report.period_start_date \
			or report.start_snapshot.get("balance_pln") != opening \
			or report.end_snapshot.get("date") != report.end_date \
			or report.end_snapshot.get("balance_pln") != report.closing_balance_pln \
			or report.start_snapshot.get("known") != start_known \
			or not report.end_snapshot.get("known", false) \
			or not _valid_regions_dictionary(report.start_snapshot.get("regions", {}),
				active_region_ids, not start_known) \
			or not _valid_regions_dictionary(report.end_snapshot.get("regions", {}),
				active_region_ids, false):
		return false
	if report.regional_production.size() != active_region_ids.size():
		return false
	for region_id in active_region_ids:
		var production: Variant = report.regional_production.get(region_id)
		if not production is Dictionary or not production.has_all(["production_pln",
				"days_observed", "complete"]) \
				or not production.get("days_observed") is int \
				or production.days_observed < 0 or production.days_observed > report.days \
				or not production.get("complete") is bool:
			return false
		var amount: Variant = production.get("production_pln")
		if (amount != null and (not amount is int or amount < 0)) \
				or (amount == null and production.days_observed > 0) \
				or production.complete != (report.data_complete \
					and production.days_observed == report.days and amount is int):
			return false
	var seen_regions := {}
	for row in report.regions:
		if not row is Dictionary or not row.get("region_id") is String \
				or not active_region_ids.has(row.region_id) or seen_regions.has(row.region_id):
			return false
		seen_regions[row.region_id] = true
		for key in ["population_start_people", "population_end_people", "population_change_people",
				"net_migration_people",
				"infrastructure_start_index", "infrastructure_end_index",
				"infrastructure_change_points", "model_production_start_milli_pln_per_person_day",
				"model_production_end_milli_pln_per_person_day",
				"model_production_change_milli_pln_per_person_day"]:
			var field: Variant = row.get(key)
			if field != null and not field is int:
				return false
	var seen_projects := {}
	for project in report.completed_projects:
		if not project is Dictionary or not project.has_all(["order_id", "region_id",
				"completion_date", "investment_scale", "cost_pln"]) \
				or not project.order_id is String or project.order_id.is_empty() \
				or not project.region_id is String or not active_region_ids.has(project.region_id) \
				or not project.completion_date is String or not DomainDate.is_valid(project.completion_date) \
				or project.completion_date < report.period_start_date \
				or project.completion_date > report.end_date or not project.investment_scale is String \
				or InvestmentConfig.get_scale(project.investment_scale).is_empty() \
				or not project.cost_pln is int \
				or project.cost_pln < 0 or seen_projects.has(project.order_id):
			return false
		var project_type_id: Variant = project.get("investment_type_id",
			InvestmentConfig.DEFAULT_PROJECT_TYPE_ID)
		if not project_type_id is String or not InvestmentConfig.is_project_type_available(project_type_id):
			return false
		seen_projects[project.order_id] = true
	if not DevelopmentProgram.is_valid(report.development_program, active_region_ids,
			report.end_date, program_sequence):
		return false
	return true


static func has_annual_report(report: Variant) -> bool:
	return report is Dictionary and not report.is_empty() and report.get("schema_version") == SCHEMA_VERSION


static func migrate_legacy_project_types(state: Dictionary) -> Dictionary:
	var result := state.duplicate(true)
	for section_key in ["accumulator", "last_report"]:
		var section: Variant = result.get(section_key)
		if not section is Dictionary:
			continue
		var projects: Variant = section.get("completed_projects", [])
		if not projects is Array:
			continue
		for project in projects:
			if project is Dictionary and not project.has("investment_type_id"):
				project["investment_type_id"] = InvestmentConfig.DEFAULT_PROJECT_TYPE_ID
	return result


static func _new_accumulator(year: int, start_date: String, opening_balance: Variant,
		start_regions: Dictionary, end_regions: Dictionary, data_complete: bool,
		start_snapshot_known: bool) -> Dictionary:
	var regional_production := {}
	var regional_migration := {}
	for region_id in end_regions.keys():
		regional_production[region_id] = {"production_pln": 0, "days_observed": 0}
		regional_migration[region_id] = 0
	return {"schema_version": SCHEMA_VERSION, "year": year,
		"period_start_date": start_date, "last_month_end_date": "",
		"days": 0, "months": 0, "data_complete": data_complete,
		"monthly_finance_reconciled": true,
		"start_snapshot_known": start_snapshot_known,
		"start_regions": start_regions.duplicate(true), "end_regions": end_regions.duplicate(true),
		"opening_balance_pln": opening_balance, "closing_balance_pln": opening_balance,
		"production_pln": 0, "tax_revenue_pln": 0, "investment_income_pln": 0,
		"investment_refunds_pln": 0, "investment_expenses_pln": 0,
		"diplomatic_expenses_pln": 0,
		"infrastructure_maintenance_due_pln": 0,
		"infrastructure_maintenance_paid_pln": 0,
		"infrastructure_maintenance_unpaid_pln": 0, "net_change_pln": 0,
		"regional_production": regional_production,
		"regional_net_migration": regional_migration, "completed_projects": []}


static func _valid_month_finances(month: Dictionary) -> bool:
	for key in FINANCE_KEYS + ["net_change_pln", "opening_balance_pln", "closing_balance_pln"]:
		var amount: Variant = month.get(key, 0 if key == "diplomatic_expenses_pln" else null)
		if not amount is int:
			return false
		if key in FINANCE_KEYS and amount < 0:
			return false
	var budget_delta := _checked_add(month.investment_income_pln, month.investment_refunds_pln)
	var investment_and_maintenance := _checked_add(month.investment_expenses_pln,
		month.infrastructure_maintenance_paid_pln)
	var budget_costs := _checked_add(
		investment_and_maintenance.value if investment_and_maintenance.success else 0,
		month.get("diplomatic_expenses_pln", 0))
	var maintenance_sum := _checked_add(month.infrastructure_maintenance_paid_pln,
		month.infrastructure_maintenance_unpaid_pln)
	if not budget_delta.success or not investment_and_maintenance.success \
			or not budget_costs.success or not maintenance_sum.success:
		return false
	budget_delta = _checked_add(budget_delta.value, -budget_costs.value)
	var expected_close := _checked_add(month.opening_balance_pln, month.net_change_pln)
	if not budget_delta.success or not expected_close.success \
			or month.get("finance_reconciled") != true \
			or budget_delta.value != month.net_change_pln \
			or expected_close.value != month.closing_balance_pln \
			or month.infrastructure_maintenance_due_pln != maintenance_sum.value:
		return false
	return true


static func _valid_monthly_accumulator(value: Variant) -> bool:
	if not value is Dictionary or value.get("schema_version") != SCHEMA_VERSION \
			or not value.get("year") is int or value.year < 1 or value.year > 9999 \
			or not value.get("period_start_date") is String \
			or not DomainDate.is_valid(value.period_start_date) \
			or value.period_start_date.substr(0, 4).to_int() != value.year \
			or not value.get("last_month_end_date") is String \
			or not value.get("days") is int or value.days < 0 or value.days > 366 \
			or not value.get("months") is int or value.months < 0 or value.months > 12 \
			or not value.get("data_complete") is bool \
			or not value.get("monthly_finance_reconciled") is bool \
			or not value.get("start_snapshot_known") is bool \
			or not value.get("start_regions") is Dictionary or not value.get("end_regions") is Dictionary \
			or not value.get("opening_balance_pln") is int and value.opening_balance_pln != null \
			or not value.get("closing_balance_pln") is int and value.closing_balance_pln != null \
			or not value.get("regional_production") is Dictionary \
			or not value.get("regional_net_migration") is Dictionary \
			or not value.get("completed_projects") is Array:
		return false
	if value.opening_balance_pln is int and value.opening_balance_pln < 0 \
			or value.closing_balance_pln is int and value.closing_balance_pln < 0:
		return false
	for key in FINANCE_KEYS + ["net_change_pln"]:
		var amount: Variant = value.get(key, 0 if key == "diplomatic_expenses_pln" else null)
		if not amount is int or key in FINANCE_KEYS and amount < 0:
			return false
	if value.start_snapshot_known and value.start_regions.is_empty() \
			or not value.start_snapshot_known and not value.start_regions.is_empty():
		return false
	if value.months == 0 and (value.days != 0 or not value.last_month_end_date.is_empty()) \
			or value.months > 0 and (value.days < value.months or value.last_month_end_date.is_empty()):
		return false
	if not value.last_month_end_date.is_empty() \
			and (not DomainDate.is_valid(value.last_month_end_date) \
				or value.last_month_end_date.substr(0, 4).to_int() != value.year \
				or value.last_month_end_date < value.period_start_date):
		return false
	if value.regional_production.size() != value.end_regions.size() \
			or value.regional_net_migration.size() != value.end_regions.size():
		return false
	if not _valid_regions_dictionary(value.end_regions, value.end_regions.keys(), false) \
			or (value.start_snapshot_known \
				and not _valid_regions_dictionary(value.start_regions, value.end_regions.keys(), false)):
		return false
	for id in value.end_regions.keys():
		var production: Variant = value.regional_production.get(id)
		var migration: Variant = value.regional_net_migration.get(id)
		if not production is Dictionary or not production.get("production_pln") is int \
				or production.production_pln < 0 or not production.get("days_observed") is int \
				or production.days_observed < 0 or production.days_observed > value.days \
				or (migration != null and not migration is int):
			return false
	var calculated_net := _checked_add(int(value.get("investment_income_pln", 0)),
		int(value.get("investment_refunds_pln", 0)))
	var investment_and_maintenance := _checked_add(int(value.get("investment_expenses_pln", 0)),
		int(value.get("infrastructure_maintenance_paid_pln", 0)))
	var total_costs := _checked_add(
		investment_and_maintenance.value if investment_and_maintenance.success else 0,
		int(value.get("diplomatic_expenses_pln", 0)))
	if not calculated_net.success or not investment_and_maintenance.success or not total_costs.success:
		return false
	calculated_net = _checked_add(calculated_net.value, -total_costs.value)
	if not calculated_net.success or calculated_net.value != value.net_change_pln:
		return false
	if value.opening_balance_pln is int:
		var expected_close := _checked_add(value.opening_balance_pln, value.net_change_pln)
		if not expected_close.success or expected_close.value != value.closing_balance_pln:
			return false
	elif value.closing_balance_pln != null:
		return false
	var maintenance_sum := _checked_add(value.infrastructure_maintenance_paid_pln,
		value.infrastructure_maintenance_unpaid_pln)
	if not maintenance_sum.success or maintenance_sum.value != value.infrastructure_maintenance_due_pln:
		return false
	var seen_projects := {}
	for project in value.completed_projects:
		if not project is Dictionary or not project.has_all(["order_id", "region_id",
				"completion_date", "investment_scale", "cost_pln"]) \
				or not project.get("order_id") is String or project.order_id.is_empty() \
				or not project.get("region_id") is String \
				or not project.get("completion_date") is String \
				or not DomainDate.is_valid(project.completion_date) \
				or project.completion_date < value.period_start_date \
				or project.completion_date > value.last_month_end_date \
				or not project.get("investment_scale") is String \
				or InvestmentConfig.get_scale(project.investment_scale).is_empty() \
				or not project.get("cost_pln") is int or project.cost_pln < 0 \
				or seen_projects.has(project.order_id):
			return false
		var project_type_id: Variant = project.get("investment_type_id",
			InvestmentConfig.DEFAULT_PROJECT_TYPE_ID)
		if not project_type_id is String or not InvestmentConfig.is_project_type_available(project_type_id):
			return false
		seen_projects[project.order_id] = true
	return true


static func _valid_regions_dictionary(value: Variant, active_region_ids: Array,
		allow_empty: bool) -> bool:
	if not value is Dictionary:
		return false
	if allow_empty and value.is_empty():
		return true
	if value.size() != active_region_ids.size():
		return false
	for region_id in active_region_ids:
		var row: Variant = value.get(region_id)
		if not row is Dictionary or not row.has_all(["population_people", "infrastructure_index",
				"model_production_per_capita_milli_pln_per_day"]):
			return false
		var population: Variant = row.population_people
		var infrastructure: Variant = row.infrastructure_index
		var production: Variant = row.model_production_per_capita_milli_pln_per_day
		if population != null and (not population is int or population < 0) \
				or not infrastructure is int or infrastructure < 0 or infrastructure > 100 \
				or production != null and (not production is int or production < 0):
			return false
	return true


static func _build_region_rows(accumulator: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var ids: Array = accumulator.end_regions.keys()
	ids.sort()
	for region_id in ids:
		var start: Variant = accumulator.start_regions.get(region_id)
		var finish: Variant = accumulator.end_regions.get(region_id)
		var population_start: Variant = start.get("population_people") if start is Dictionary else null
		var population_end: Variant = finish.get("population_people") if finish is Dictionary else null
		var infrastructure_start: Variant = start.get("infrastructure_index") if start is Dictionary else null
		var infrastructure_end: Variant = finish.get("infrastructure_index") if finish is Dictionary else null
		var production_start: Variant = start.get("model_production_per_capita_milli_pln_per_day") \
			if start is Dictionary else null
		var production_end: Variant = finish.get("model_production_per_capita_milli_pln_per_day") \
			if finish is Dictionary else null
		var migration: Variant = accumulator.regional_net_migration.get(region_id)
		var production: Dictionary = accumulator.regional_production.get(region_id, {})
		rows.append({"region_id": region_id,
			"population_start_people": population_start,
			"population_end_people": population_end,
			"population_change_people": population_end - population_start \
				if population_start is int and population_end is int else null,
			"infrastructure_start_index": infrastructure_start,
			"infrastructure_end_index": infrastructure_end,
			"infrastructure_change_points": infrastructure_end - infrastructure_start \
				if infrastructure_start is int and infrastructure_end is int else null,
			"net_migration_people": migration,
			"model_production_start_milli_pln_per_person_day": production_start,
			"model_production_end_milli_pln_per_person_day": production_end,
			"model_production_change_milli_pln_per_person_day": production_end - production_start \
				if production_start is int and production_end is int else null,
			"production_pln": production.production_pln if not production.is_empty() \
				and production.days_observed > 0 else null,
			"production_days_observed": int(production.get("days_observed", 0))})
	return rows


static func _build_annual_production_rows(accumulator: Dictionary) -> Dictionary:
	var rows := {}
	for region_id in accumulator.regional_production:
		var source: Dictionary = accumulator.regional_production[region_id]
		var observed: int = int(source.get("days_observed", 0))
		var amount: Variant = source.get("production_pln") if observed > 0 else null
		rows[region_id] = {"production_pln": amount, "days_observed": observed,
			"complete": bool(accumulator.get("data_complete", false)) \
				and observed == int(accumulator.get("days", 0)) and amount is int}
	return rows


static func _days_inclusive(start_date: String, end_date: String) -> int:
	if not DomainDate.is_valid(start_date) or not DomainDate.is_valid(end_date) \
			or start_date > end_date or start_date.substr(0, 4) != end_date.substr(0, 4):
		return 0
	var year: int = start_date.substr(0, 4).to_int()
	var first_month: int = start_date.substr(5, 2).to_int()
	var last_month: int = end_date.substr(5, 2).to_int()
	var total := 0
	for month in range(first_month, last_month + 1):
		var first_day := start_date.substr(8, 2).to_int() if month == first_month else 1
		var last_day := end_date.substr(8, 2).to_int() if month == last_month \
			else DomainDate.days_in_month(year, month)
		total += last_day - first_day + 1
	return total


static func _build_change_highlights(rows: Array[Dictionary]) -> Dictionary:
	var largest_infrastructure: Variant = null
	var smallest_infrastructure: Variant = null
	var largest_production: Variant = null
	var smallest_production: Variant = null
	for row in rows:
		var infrastructure: Variant = row.get("infrastructure_change_points")
		if infrastructure is int:
			var candidate := {"region_id": row.region_id, "change_points": infrastructure}
			if largest_infrastructure == null or infrastructure > largest_infrastructure.change_points \
					or infrastructure == largest_infrastructure.change_points \
					and row.region_id < largest_infrastructure.region_id:
				largest_infrastructure = candidate
			if smallest_infrastructure == null or infrastructure < smallest_infrastructure.change_points \
					or infrastructure == smallest_infrastructure.change_points \
				and row.region_id < smallest_infrastructure.region_id:
				smallest_infrastructure = candidate
		var production: Variant = row.get("model_production_change_milli_pln_per_person_day")
		if production is int:
			var candidate := {"region_id": row.region_id,
				"change_milli_pln_per_person_day": production}
			if largest_production == null or production > largest_production.change_milli_pln_per_person_day \
					or production == largest_production.change_milli_pln_per_person_day \
				and row.region_id < largest_production.region_id:
				largest_production = candidate
			if smallest_production == null or production < smallest_production.change_milli_pln_per_person_day \
					or production == smallest_production.change_milli_pln_per_person_day \
				and row.region_id < smallest_production.region_id:
				smallest_production = candidate
	return {"largest_infrastructure_change": largest_infrastructure,
		"smallest_infrastructure_change": smallest_infrastructure,
		"largest_production_per_capita_change": largest_production,
		"smallest_production_per_capita_change": smallest_production}


static func _checked_add(left: int, right: int) -> Dictionary:
	if right > 0 and left > MAX_INT - right or right < 0 and left < -MAX_INT - 1 - right:
		return {"success": false, "value": 0}
	return {"success": true, "value": left + right}
