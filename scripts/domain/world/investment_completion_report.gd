extends RefCounted
class_name InvestmentCompletionReport

## Immutable, data-only snapshot of the causal effect at project completion.
const ECONOMY_KEYS := ["daily_production_pln", "daily_tax_revenue_pln",
	"daily_investment_contribution_pln"]
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const EconomyConfig = preload("res://scripts/simulation/economy_config.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const Attractiveness = preload("res://scripts/simulation/regional_attractiveness_calculator.gd")
const REQUIRED_KEYS := ["report_id", "order_id", "region_id", "country_id", "investment_scale",
	"start_date", "completion_date", "cost_pln", "population_people", "infrastructure_before",
	"infrastructure_after", "economy_before", "economy_after"]
const MAINTENANCE_KEYS := ["maintenance_schema_version", "maintenance_cost_before_pln",
	"maintenance_cost_after_pln"]

var report_id: String
var order_id: String
var region_id: String
var country_id: String
var investment_type_id: String = InvestmentConfig.DEFAULT_PROJECT_TYPE_ID
var investment_scale: String
var start_date: String
var completion_date: String
var cost_pln: int
var population_people: Variant
var infrastructure_before: int
var infrastructure_after: int
var economy_before: Dictionary
var economy_after: Dictionary
var maintenance_schema_version: int = 1
var maintenance_cost_before_pln: int = 0
var maintenance_cost_after_pln: int = 0
var employment_bonus_before_bps: int = 0
var employment_bonus_after_bps: int = 0
var housing_capacity_before_people: Variant = null
var housing_capacity_after_people: Variant = null
var attractiveness_before: Variant = null
var attractiveness_after: Variant = null


static func create(order: Dictionary, completion_date: String, population: Variant,
		infrastructure_before: int, infrastructure_after: int,
		economy_before: Dictionary, economy_after: Dictionary,
		maintenance_cost_before_pln: int = 0,
		maintenance_cost_after_pln: int = 0,
		employment_bonus_before_bps: int = 0, employment_bonus_after_bps: int = 0,
		housing_capacity_before_people: Variant = null,
		housing_capacity_after_people: Variant = null,
		attractiveness_before: Variant = null, attractiveness_after: Variant = null) -> InvestmentCompletionReport:
	var before := _economy_values(economy_before)
	var after := _economy_values(economy_after)
	var before_attractiveness: Variant = attractiveness_before
	var after_attractiveness: Variant = attractiveness_after
	if before_attractiveness == null:
		var calculated_before := Attractiveness.calculate(infrastructure_before,
			employment_bonus_before_bps)
		before_attractiveness = calculated_before.attractiveness_score if calculated_before.success else null
	if after_attractiveness == null:
		var calculated_after := Attractiveness.calculate(infrastructure_after,
			employment_bonus_after_bps)
		after_attractiveness = calculated_after.attractiveness_score if calculated_after.success else null
	return from_dictionary({"report_id": order.order_id, "order_id": order.order_id,
		"region_id": order.region_id, "country_id": order.country_id,
		"investment_type_id": order.get("investment_type_id", InvestmentConfig.DEFAULT_PROJECT_TYPE_ID),
		"investment_scale": order.investment_scale, "start_date": order.start_date,
		"completion_date": completion_date, "cost_pln": order.cost_pln,
		"population_people": population, "infrastructure_before": infrastructure_before,
		"infrastructure_after": infrastructure_after,
		"economy_before": before, "economy_after": after,
		"maintenance_schema_version": 1,
		"maintenance_cost_before_pln": maintenance_cost_before_pln,
		"maintenance_cost_after_pln": maintenance_cost_after_pln,
		"employment_bonus_before_bps": employment_bonus_before_bps,
		"employment_bonus_after_bps": employment_bonus_after_bps,
		"housing_capacity_before_people": housing_capacity_before_people,
		"housing_capacity_after_people": housing_capacity_after_people,
		"attractiveness_before": before_attractiveness,
		"attractiveness_after": after_attractiveness})


static func from_dictionary(value: Dictionary) -> InvestmentCompletionReport:
	if not is_valid(value):
		return null
	var normalized := value.duplicate(true)
	if not normalized.has("investment_type_id"):
		normalized["investment_type_id"] = InvestmentConfig.DEFAULT_PROJECT_TYPE_ID
	for key in MAINTENANCE_KEYS:
		if not normalized.has(key):
			normalized[key] = 1 if key == "maintenance_schema_version" else 0
	for key in ["employment_bonus_before_bps", "employment_bonus_after_bps"]:
		if not normalized.has(key):
			normalized[key] = 0
	for key in ["housing_capacity_before_people", "housing_capacity_after_people",
			"attractiveness_before", "attractiveness_after"]:
		if not normalized.has(key):
			normalized[key] = null
	var report := InvestmentCompletionReport.new()
	for key in REQUIRED_KEYS:
		report.set(key, normalized[key].duplicate(true) if normalized[key] is Dictionary else normalized[key])
	report.investment_type_id = normalized.investment_type_id
	for key in MAINTENANCE_KEYS:
		report.set(key, normalized[key])
	for key in ["employment_bonus_before_bps", "employment_bonus_after_bps",
			"housing_capacity_before_people", "housing_capacity_after_people",
			"attractiveness_before", "attractiveness_after"]:
		report.set(key, normalized[key])
	return report


func to_dictionary() -> Dictionary:
	return {"report_id": report_id, "order_id": order_id, "region_id": region_id,
		"country_id": country_id, "investment_type_id": investment_type_id,
		"investment_scale": investment_scale,
		"start_date": start_date, "completion_date": completion_date,
		"cost_pln": cost_pln, "population_people": population_people,
		"infrastructure_before": infrastructure_before,
		"infrastructure_after": infrastructure_after,
		"economy_before": economy_before.duplicate(true),
		"economy_after": economy_after.duplicate(true),
		"maintenance_schema_version": maintenance_schema_version,
		"maintenance_cost_before_pln": maintenance_cost_before_pln,
		"maintenance_cost_after_pln": maintenance_cost_after_pln,
		"employment_bonus_before_bps": employment_bonus_before_bps,
		"employment_bonus_after_bps": employment_bonus_after_bps,
		"housing_capacity_before_people": housing_capacity_before_people,
		"housing_capacity_after_people": housing_capacity_after_people,
		"attractiveness_before": attractiveness_before,
		"attractiveness_after": attractiveness_after}


static func is_valid(value: Variant) -> bool:
	if not value is Dictionary or not value.has_all(REQUIRED_KEYS):
		return false
	var type_id: Variant = value.get("investment_type_id", InvestmentConfig.DEFAULT_PROJECT_TYPE_ID)
	if not type_id is String or not InvestmentConfig.is_project_type_available(type_id) \
			or InvestmentConfig.get_scale(str(value.get("investment_scale", ""))).is_empty():
		return false
	var has_maintenance_data := false
	for key in MAINTENANCE_KEYS:
		has_maintenance_data = has_maintenance_data or value.has(key)
	if has_maintenance_data:
		if not value.has_all(MAINTENANCE_KEYS) or value.get("maintenance_schema_version") != 1 \
				or not value.get("maintenance_cost_before_pln") is int \
				or not value.get("maintenance_cost_after_pln") is int \
				or value.maintenance_cost_before_pln < 0 \
				or value.maintenance_cost_after_pln < value.maintenance_cost_before_pln:
			return false
	for key in ["report_id", "order_id", "region_id", "country_id", "investment_scale", "start_date", "completion_date"]:
		if not value.get(key) is String or value[key].is_empty():
			return false
	if value.report_id != value.order_id or not DomainDate.is_valid(value.start_date) \
			or not DomainDate.is_valid(value.completion_date) or value.completion_date < value.start_date:
		return false
	if not value.cost_pln is int or not InvestmentConfig.is_valid_contract_cost(value.cost_pln) \
			or not value.infrastructure_before is int or not value.infrastructure_after is int \
			or value.infrastructure_before < 0 or value.infrastructure_before > 100 \
			or value.infrastructure_after < value.infrastructure_before or value.infrastructure_after > 100:
		return false
	var effect := InvestmentConfig.get_effect(type_id, value.investment_scale)
	var employment_bonus_before: Variant = value.get("employment_bonus_before_bps", 0)
	var employment_bonus_after: Variant = value.get("employment_bonus_after_bps", 0)
	if effect.is_empty() \
			or value.infrastructure_after - value.infrastructure_before \
			!= int(effect.get("infrastructure_gain", 0)) \
			or not employment_bonus_before is int \
			or not employment_bonus_after is int \
			or employment_bonus_before < 0 \
			or employment_bonus_after > InvestmentConfig.MAX_EMPLOYMENT_BONUS_BPS \
			or employment_bonus_after - employment_bonus_before \
			!= int(effect.get("employment_bonus_bps", 0)):
		return false
	var housing_before: Variant = value.get("housing_capacity_before_people")
	var housing_after: Variant = value.get("housing_capacity_after_people")
	if (housing_before == null) != (housing_after == null):
		return false
	if housing_before != null:
		if not housing_before is int or not housing_after is int or housing_before < 0 \
				or housing_after < housing_before \
				or housing_after - housing_before != int(effect.get("housing_capacity_people", 0)):
			return false
	var attractiveness_before: Variant = value.get("attractiveness_before")
	var attractiveness_after: Variant = value.get("attractiveness_after")
	if (attractiveness_before == null) != (attractiveness_after == null):
		return false
	if attractiveness_before != null:
		if not attractiveness_before is int or not attractiveness_after is int \
				or attractiveness_before < 0 or attractiveness_before > 100 \
				or attractiveness_after < 0 or attractiveness_after > 100:
			return false
		var expected_attractiveness_before := Attractiveness.calculate(value.infrastructure_before,
			employment_bonus_before)
		var expected_attractiveness_after := Attractiveness.calculate(value.infrastructure_after,
			employment_bonus_after)
		if not expected_attractiveness_before.success or not expected_attractiveness_after.success \
				or attractiveness_before != expected_attractiveness_before.attractiveness_score \
				or attractiveness_after != expected_attractiveness_after.attractiveness_score:
			return false
	if value.population_people != null and (not value.population_people is int or value.population_people < 0):
		return false
	for key in ["economy_before", "economy_after"]:
		var values: Variant = value[key]
		if not values is Dictionary:
			return false
		if values.is_empty():
			if value.population_people != null:
				return false
			continue
		if not values.has_all(ECONOMY_KEYS):
			return false
		for metric in ECONOMY_KEYS:
			if not values[metric] is int or values[metric] < 0:
				return false
		if values.get("population_people") != value.population_people:
			return false
		if values.has("employed_people"):
			var employed: Variant = values.employed_people
			if not employed is int or employed < 0 or value.population_people == null \
					or employed > value.population_people:
				return false
		if values.has("available_workforce_people"):
			var available_workforce: Variant = values.available_workforce_people
			if available_workforce != null and (not available_workforce is int \
					or available_workforce < 0 or value.population_people == null \
					or available_workforce > value.population_people \
					or (values.has("employed_people") \
						and values.employed_people > available_workforce)):
				return false
		if values.has("employment_rate_bps") and (not values.employment_rate_bps is int \
				or values.employment_rate_bps < 0 \
				or values.employment_rate_bps > EconomyConfig.MAX_EFFECTIVE_EMPLOYMENT_RATE_BPS):
			return false
		if values.has("employment_bonus_bps") and (not values.employment_bonus_bps is int \
				or values.employment_bonus_bps < 0 \
				or values.employment_bonus_bps > InvestmentConfig.MAX_EMPLOYMENT_BONUS_BPS):
			return false
	if value.population_people == null and (not value.economy_before.is_empty() or not value.economy_after.is_empty()):
		return false
	if value.population_people != null:
		if value.economy_before.get("infrastructure_index") != value.infrastructure_before \
				or value.economy_after.get("infrastructure_index") != value.infrastructure_after:
			return false
		if value.economy_before.has("employment_bonus_bps") \
				and value.economy_before.employment_bonus_bps != employment_bonus_before:
			return false
		if value.economy_after.has("employment_bonus_bps") \
				and value.economy_after.employment_bonus_bps != employment_bonus_after:
			return false
	return true


static func _economy_values(result: Dictionary) -> Dictionary:
	if not result.get("success", false) or not result.get("complete", false):
		return {}
	var values := {}
	for key in ECONOMY_KEYS + ["population_people", "infrastructure_index",
			"employment_rate_bps", "employment_bonus_bps", "employed_people",
			"available_workforce_people"]:
		if result.has(key):
			values[key] = result[key]
	return values
