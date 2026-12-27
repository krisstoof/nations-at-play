extends RefCounted

## Defaults are game balance, not official Polish economic statistics.
const BASIS_POINTS: int = 10000
const MAX_INT: int = 9223372036854775807
const MAX_EMPLOYMENT_RATE_BPS: int = BASIS_POINTS
const MAX_EMPLOYMENT_BONUS_BPS: int = 1000
const MAX_EFFECTIVE_EMPLOYMENT_RATE_BPS: int = MAX_EMPLOYMENT_RATE_BPS + MAX_EMPLOYMENT_BONUS_BPS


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
	if values.employment_rate_bps < 0 or values.employment_rate_bps > MAX_EMPLOYMENT_RATE_BPS \
			or values.daily_output_per_worker_pln < 0 \
			or values.effective_tax_rate_bps < 0 or values.effective_tax_rate_bps > BASIS_POINTS \
			or values.investment_allocation_bps < 0 or values.investment_allocation_bps > BASIS_POINTS \
			or values.infrastructure_baseline < 0 or values.infrastructure_baseline > 100 \
			or values.infrastructure_bonus_per_point_bps < 0 \
			or values.infrastructure_bonus_per_point_bps > (MAX_INT - BASIS_POINTS) / 100:
		return false
	var productivity_at_zero: int = BASIS_POINTS - values.infrastructure_baseline * values.infrastructure_bonus_per_point_bps
	var productivity_at_hundred: int = BASIS_POINTS \
		+ (100 - values.infrastructure_baseline) * values.infrastructure_bonus_per_point_bps
	var minimum_productivity := mini(productivity_at_zero, productivity_at_hundred)
	var maximum_productivity := maxi(productivity_at_zero, productivity_at_hundred)
	return minimum_productivity > 0 and maximum_productivity > 0 \
		and values.daily_output_per_worker_pln <= MAX_INT / 100_000_000
