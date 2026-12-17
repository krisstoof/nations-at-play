extends RefCounted

## Defaults are game balance, not official Polish economic statistics.
const BASIS_POINTS: int = 10000
const MAX_INT: int = 9223372036854775807


static func defaults() -> Dictionary:
	return {"employment_rate_bps": 4500, "daily_output_per_worker_pln": 200,
		"effective_tax_rate_bps": 1000, "investment_allocation_bps": 100,
		"infrastructure_baseline": 25, "infrastructure_bonus_per_point_bps": 50}


static func is_valid(values: Dictionary) -> bool:
	var expected := defaults()
	if values.size() != expected.size():
		return false
	for key in expected:
		if not values.has(key) or not values[key] is int:
			return false
	if values.employment_rate_bps < 0 or values.employment_rate_bps > BASIS_POINTS \
			or values.daily_output_per_worker_pln < 0 \
			or values.effective_tax_rate_bps < 0 or values.effective_tax_rate_bps > BASIS_POINTS \
			or values.investment_allocation_bps < 0 or values.investment_allocation_bps > BASIS_POINTS \
			or values.infrastructure_baseline < 0 or values.infrastructure_baseline > 100 \
			or values.infrastructure_bonus_per_point_bps < 0 \
			or values.infrastructure_bonus_per_point_bps > (MAX_INT - BASIS_POINTS) / 100:
		return false
	return values.daily_output_per_worker_pln <= MAX_INT / 100_000_000
