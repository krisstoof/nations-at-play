extends RefCounted

const Config = preload("res://scripts/simulation/economy_config.gd")
const MAX_INT: int = 9223372036854775807


static func calculate(population: Variant, infrastructure_index: int) -> Dictionary:
	if not Config.is_valid() or infrastructure_index < 0 or infrastructure_index > 100:
		return {"success": false, "error": "invalid_input"}
	if population == null:
		return {"success": true, "complete": false}
	if not population is int or population < 0:
		return {"success": false, "error": "invalid_population"}
	var employed := int((population / Config.BASIS_POINTS) * Config.EMPLOYMENT_RATE_BPS \
		+ (population % Config.BASIS_POINTS) * Config.EMPLOYMENT_RATE_BPS / Config.BASIS_POINTS)
	var productivity := Config.BASIS_POINTS \
		+ (infrastructure_index - Config.INFRASTRUCTURE_BASELINE) * Config.INFRASTRUCTURE_BONUS_PER_POINT_BPS
	var output_per_worker := Config.DAILY_OUTPUT_PER_WORKER_PLN
	if employed > 0 and output_per_worker > MAX_INT / employed:
		return {"success": false, "error": "overflow"}
	var worker_output := employed * output_per_worker
	if worker_output > MAX_INT / productivity:
		return {"success": false, "error": "overflow"}
	var production := worker_output * productivity / Config.BASIS_POINTS
	var taxes := (production / Config.BASIS_POINTS) * Config.EFFECTIVE_TAX_RATE_BPS \
		+ (production % Config.BASIS_POINTS) * Config.EFFECTIVE_TAX_RATE_BPS / Config.BASIS_POINTS
	var investment := (taxes / Config.BASIS_POINTS) * Config.INVESTMENT_ALLOCATION_BPS \
		+ (taxes % Config.BASIS_POINTS) * Config.INVESTMENT_ALLOCATION_BPS / Config.BASIS_POINTS
	return {"success": true, "complete": true, "population_people": population,
		"employed_people": employed, "infrastructure_index": infrastructure_index,
		"productivity_multiplier_bps": productivity, "daily_production_pln": production,
		"daily_tax_revenue_pln": taxes, "daily_investment_contribution_pln": investment}
