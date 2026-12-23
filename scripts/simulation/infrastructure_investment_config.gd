extends RefCounted

# Scenario balance, not real economic statistics. Amounts are integer PLN.
const INITIAL_BUDGET_PLN: int = 5_000_000_000
const CANCELLATION_UNUSED_COST_REFUND_BPS: int = 8_000
const BASIS_POINTS: int = 10_000
const SCALES := {
	"SMALL": {"cost_pln": 50_000_000, "duration_days": 30, "infrastructure_gain": 2},
	"MEDIUM": {"cost_pln": 200_000_000, "duration_days": 90, "infrastructure_gain": 5},
	"LARGE": {"cost_pln": 500_000_000, "duration_days": 180, "infrastructure_gain": 10},
}


static func is_valid() -> bool:
	if INITIAL_BUDGET_PLN < 0 or CANCELLATION_UNUSED_COST_REFUND_BPS < 0 \
			or CANCELLATION_UNUSED_COST_REFUND_BPS > BASIS_POINTS or SCALES.size() != 3:
		return false
	for scale in ["SMALL", "MEDIUM", "LARGE"]:
		if not SCALES.has(scale):
			return false
		for key in ["cost_pln", "duration_days", "infrastructure_gain"]:
			if not SCALES[scale].has(key) or not SCALES[scale][key] is int or SCALES[scale][key] <= 0:
				return false
	return true


static func get_scale(scale: String) -> Dictionary:
	return SCALES.get(scale, {}).duplicate(true)
