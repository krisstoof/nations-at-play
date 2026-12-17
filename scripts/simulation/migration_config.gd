extends RefCounted

## Model balance, not an official demographic statistic.
const BASIS_POINTS: int = 10000
const MAX_INT: int = 9223372036854775807


static func defaults() -> Dictionary:
	return {"initial_housing_reserve_bps": 200,
		"max_monthly_outflow_bps": 10,
		"minimum_attractiveness_difference": 1,
		"migration_bps_per_attractiveness_point": 1}


static func is_valid(values: Dictionary) -> bool:
	var expected := defaults()
	if values.size() != expected.size():
		return false
	for key in expected:
		if not values.has(key) or not values[key] is int:
			return false
	if values.initial_housing_reserve_bps < 0 or values.initial_housing_reserve_bps > BASIS_POINTS \
			or values.max_monthly_outflow_bps < 0 or values.max_monthly_outflow_bps > BASIS_POINTS \
			or values.minimum_attractiveness_difference < 0 or values.minimum_attractiveness_difference > 100 \
			or values.migration_bps_per_attractiveness_point < 0 \
			or values.migration_bps_per_attractiveness_point > BASIS_POINTS:
		return false
	return true


static func initial_housing_capacity(initial_population: int, reserve_bps: int) -> Dictionary:
	if initial_population < 0 or reserve_bps < 0 or reserve_bps > BASIS_POINTS:
		return {"success": false, "value": 0}
	var base: int = (initial_population / BASIS_POINTS) * reserve_bps \
		+ (initial_population % BASIS_POINTS) * reserve_bps / BASIS_POINTS
	if initial_population > MAX_INT - base:
		return {"success": false, "value": 0}
	return {"success": true, "value": initial_population + base}
