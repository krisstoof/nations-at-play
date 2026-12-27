extends RefCounted

const Config = preload("res://scripts/simulation/economy_config.gd")
const MAX_INT: int = 9223372036854775807


static func calculate(population: Variant, infrastructure_index: int, config: Dictionary = {},
		employment_bonus_bps: int = 0, available_workforce: Variant = null) -> Dictionary:
	var settings := Config.defaults() if config.is_empty() else config.duplicate(true)
	if not Config.is_valid(settings) or infrastructure_index < 0 or infrastructure_index > 100 \
			or employment_bonus_bps < 0 or employment_bonus_bps > Config.MAX_EMPLOYMENT_BONUS_BPS:
		return {"success": false, "error": "invalid_input"}
	if population == null:
		return {"success": true, "complete": false}
	if not population is int or population < 0:
		return {"success": false, "error": "invalid_population"}
	if available_workforce != null and (not available_workforce is int or available_workforce < 0 \
			or available_workforce > population):
		return {"success": false, "error": "invalid_workforce_capacity"}
	var employment_rate_bps: int = settings.employment_rate_bps + employment_bonus_bps
	var employed: int = population
	if employment_rate_bps < Config.BASIS_POINTS:
		employed = int((population / Config.BASIS_POINTS) * employment_rate_bps \
			+ (population % Config.BASIS_POINTS) * employment_rate_bps / Config.BASIS_POINTS)
	if available_workforce is int:
		employed = mini(employed, available_workforce)
	var productivity: int = Config.BASIS_POINTS \
		+ (infrastructure_index - settings.infrastructure_baseline) * settings.infrastructure_bonus_per_point_bps
	if productivity <= 0:
		return {"success": false, "error": "invalid_productivity"}
	var output_per_worker: int = settings.daily_output_per_worker_pln
	if employed > 0 and output_per_worker > MAX_INT / employed:
		return {"success": false, "error": "overflow"}
	var worker_output: int = employed * output_per_worker
	var output_whole: int = worker_output / Config.BASIS_POINTS
	var output_remainder: int = worker_output % Config.BASIS_POINTS
	if output_whole > MAX_INT / productivity or output_remainder > MAX_INT / productivity:
		return {"success": false, "error": "overflow"}
	var production_base: int = output_whole * productivity
	var production_fraction: int = output_remainder * productivity / Config.BASIS_POINTS
	if production_base > MAX_INT - production_fraction:
		return {"success": false, "error": "overflow"}
	var production: int = production_base + production_fraction
	var taxes: int = (production / Config.BASIS_POINTS) * settings.effective_tax_rate_bps \
		+ (production % Config.BASIS_POINTS) * settings.effective_tax_rate_bps / Config.BASIS_POINTS
	var investment: int = (taxes / Config.BASIS_POINTS) * settings.investment_allocation_bps \
		+ (taxes % Config.BASIS_POINTS) * settings.investment_allocation_bps / Config.BASIS_POINTS
	return {"success": true, "complete": true, "population_people": population,
		"employment_rate_bps": employment_rate_bps,
		"employment_bonus_bps": employment_bonus_bps,
		"available_workforce_people": available_workforce,
		"employed_people": employed, "infrastructure_index": infrastructure_index,
		"productivity_multiplier_bps": productivity, "daily_production_pln": production,
		"daily_tax_revenue_pln": taxes, "daily_investment_contribution_pln": investment}
