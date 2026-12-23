extends RefCounted

## Versioned balance rules for daily public infrastructure upkeep.
const CONFIG_VERSION: int = 1
const MAX_INT: int = 9223372036854775807
const MAX_DAILY_COST_PER_POINT_PLN: int = 92_233_720_368_547_758


static func defaults() -> Dictionary:
	return {"config_version": CONFIG_VERSION,
		"baseline_infrastructure_index": 25,
		"daily_cost_per_point_pln": 1000}


static func is_valid(values: Dictionary) -> bool:
	if values.size() != 3 or values.get("config_version") != CONFIG_VERSION:
		return false
	for key in ["config_version", "baseline_infrastructure_index", "daily_cost_per_point_pln"]:
		if not values.get(key) is int:
			return false
	return values.baseline_infrastructure_index >= 0 \
		and values.baseline_infrastructure_index <= 100 \
		and values.daily_cost_per_point_pln >= 0 \
		and values.daily_cost_per_point_pln <= MAX_DAILY_COST_PER_POINT_PLN


static func daily_cost(infrastructure_index: int, config: Dictionary) -> Dictionary:
	if not is_valid(config) or infrastructure_index < 0 or infrastructure_index > 100:
		return {"success": false, "error": "invalid_infrastructure"}
	var excess_points: int = maxi(0, infrastructure_index - config.baseline_infrastructure_index)
	return {"success": true, "amount_pln": excess_points * config.daily_cost_per_point_pln}


static func daily_delta(before_index: int, after_index: int, config: Dictionary) -> Dictionary:
	if after_index < before_index:
		return {"success": false, "error": "infrastructure_decreased"}
	var before := daily_cost(before_index, config)
	var after := daily_cost(after_index, config)
	if not before.success or not after.success:
		return {"success": false, "error": before.get("error", after.get("error", "invalid_infrastructure"))}
	return {"success": true, "amount_pln": after.amount_pln - before.amount_pln}


static func total_daily_cost(infrastructure_indexes: Array, config: Dictionary) -> Dictionary:
	if not is_valid(config):
		return {"success": false, "error": "invalid_config"}
	var total := 0
	for infrastructure_index in infrastructure_indexes:
		if not infrastructure_index is int:
			return {"success": false, "error": "invalid_infrastructure"}
		var amount := daily_cost(infrastructure_index, config)
		if not amount.success:
			return amount
		if amount.amount_pln > MAX_INT - total:
			return {"success": false, "error": "overflow"}
		total += amount.amount_pln
	return {"success": true, "amount_pln": total}
