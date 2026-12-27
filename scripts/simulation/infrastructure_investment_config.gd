extends RefCounted

# Scenario balance, not real economic statistics. Amounts are integer PLN.
const INITIAL_BUDGET_PLN: int = 5_000_000_000
const MAX_CONTRACT_COST_PLN: int = INITIAL_BUDGET_PLN
const CANCELLATION_UNUSED_COST_REFUND_BPS: int = 8_000
const BASIS_POINTS: int = 10_000
const MAX_EMPLOYMENT_BONUS_BPS: int = 1_000
const DEFAULT_PROJECT_TYPE_ID := "TRANSPORT"
const MAX_CONTRACT_DURATION_DAYS: int = 366

# Keep this legacy shape for the explicitly supported pre-catalog save fingerprint.
const LEGACY_SCALES := {
	"SMALL": {"cost_pln": 50_000_000, "duration_days": 30, "infrastructure_gain": 2},
	"MEDIUM": {"cost_pln": 200_000_000, "duration_days": 90, "infrastructure_gain": 5},
	"LARGE": {"cost_pln": 500_000_000, "duration_days": 180, "infrastructure_gain": 10},
}

const SCALES := {
	"SMALL": {"cost_pln": 50_000_000, "duration_days": 30},
	"MEDIUM": {"cost_pln": 200_000_000, "duration_days": 90},
	"LARGE": {"cost_pln": 500_000_000, "duration_days": 180},
}

# Type definitions and effects stay outside the UI. Only effects marked as
# implemented can be ordered.
const PROJECT_TYPES := {
	"TRANSPORT": {"name_key": "investment.type.transport", "effect_id": "infrastructure_gain",
		"implemented": true},
	"ECONOMIC_SITE": {"name_key": "investment.type.economic_site", "effect_id": "employment_bonus_bps",
		"implemented": true},
	"HOUSING": {"name_key": "investment.type.housing", "effect_id": "housing_capacity_people",
		"implemented": true},
}

const PROJECT_EFFECTS := {
	"TRANSPORT": {
		"SMALL": {"infrastructure_gain": 2},
		"MEDIUM": {"infrastructure_gain": 5},
		"LARGE": {"infrastructure_gain": 10},
	},
	"ECONOMIC_SITE": {
		"SMALL": {"employment_bonus_bps": 25},
		"MEDIUM": {"employment_bonus_bps": 50},
		"LARGE": {"employment_bonus_bps": 100},
	},
	"HOUSING": {
		"SMALL": {"housing_capacity_people": 500},
		"MEDIUM": {"housing_capacity_people": 2_000},
		"LARGE": {"housing_capacity_people": 5_000},
	},
}


static func is_valid() -> bool:
	if INITIAL_BUDGET_PLN < 0 or CANCELLATION_UNUSED_COST_REFUND_BPS < 0 \
			or CANCELLATION_UNUSED_COST_REFUND_BPS > BASIS_POINTS \
			or SCALES.size() != 3 or PROJECT_TYPES.size() != 3 or PROJECT_EFFECTS.size() != 3:
		return false
	if not is_valid_scale_catalog(SCALES):
		return false
	for type_id in ["TRANSPORT", "ECONOMIC_SITE", "HOUSING"]:
		if not PROJECT_TYPES.has(type_id) or not PROJECT_EFFECTS.has(type_id):
			return false
		var definition: Variant = PROJECT_TYPES[type_id]
		if not definition is Dictionary or not definition.get("name_key", "") is String \
				or str(definition.get("name_key", "")).is_empty() \
				or not definition.get("effect_id", "") is String \
				or str(definition.get("effect_id", "")).is_empty() \
				or not definition.get("implemented") is bool:
			return false
		var effects: Variant = PROJECT_EFFECTS[type_id]
		if not effects is Dictionary:
			return false
		if definition.implemented:
			if effects.size() != SCALES.size():
				return false
			for scale_id in SCALES:
				if not effects.has(scale_id) or not effects[scale_id] is Dictionary \
						or effects[scale_id].size() != 1 \
						or not effects[scale_id].get(definition.effect_id) is int \
						or effects[scale_id][definition.effect_id] <= 0:
					return false
				var effect_value: int = effects[scale_id][definition.effect_id]
				if (type_id == "TRANSPORT" and effect_value > 100) \
						or (type_id == "ECONOMIC_SITE" and effect_value > MAX_EMPLOYMENT_BONUS_BPS) \
						or (type_id == "HOUSING" and effect_value > 5_000):
					return false
		elif not effects.is_empty():
			return false
	return true


static func resolve_scale_overrides(overrides: Dictionary = {}) -> Dictionary:
	var resolved: Dictionary = SCALES.duplicate(true)
	for scale_id in overrides:
		if not scale_id is String or not resolved.has(scale_id) \
				or not overrides[scale_id] is Dictionary:
			return {}
		for key in overrides[scale_id]:
			if key not in ["cost_pln", "duration_days"]:
				return {}
		resolved[scale_id].merge(overrides[scale_id], true)
	return resolved if is_valid_scale_catalog(resolved) else {}


static func is_valid_scale_catalog(scales: Variant) -> bool:
	if not scales is Dictionary or scales.size() != 3:
		return false
	for scale_id in ["SMALL", "MEDIUM", "LARGE"]:
		if not scales.has(scale_id):
			return false
		var scale: Variant = scales[scale_id]
		if not scale is Dictionary or scale.size() != 2 \
				or not scale.has_all(["cost_pln", "duration_days"]) \
				or not scale.cost_pln is int or not is_valid_contract_cost(scale.cost_pln) \
				or not scale.duration_days is int or scale.duration_days < 1 \
				or scale.duration_days > MAX_CONTRACT_DURATION_DAYS:
			return false
	return true


static func get_scale(scale_id: String) -> Dictionary:
	return SCALES.get(scale_id, {}).duplicate(true)


static func get_scale_from_catalog(scales: Dictionary, scale_id: String) -> Dictionary:
	return scales.get(scale_id, {}).duplicate(true)


static func get_project_type(type_id: String) -> Dictionary:
	return PROJECT_TYPES.get(type_id, {}).duplicate(true)


static func is_known_project_type(type_id: String) -> bool:
	return PROJECT_TYPES.has(type_id)


static func is_project_type_available(type_id: String) -> bool:
	return PROJECT_TYPES.has(type_id) and bool(PROJECT_TYPES[type_id].get("implemented", false))


static func get_effect(type_id: String, scale_id: String) -> Dictionary:
	if not is_project_type_available(type_id):
		return {}
	return PROJECT_EFFECTS.get(type_id, {}).get(scale_id, {}).duplicate(true)


static func is_valid_order_contract(type_id: String, scale_id: String,
		cost_pln: int, duration_days: int, infrastructure_gain: int,
		employment_bonus_bps: int = 0, housing_capacity_people: int = 0) -> bool:
	if not is_project_type_available(type_id) or get_scale(scale_id).is_empty() \
			or not is_valid_contract_cost_duration(cost_pln, duration_days):
		return false
	var expected_effect := get_effect(type_id, scale_id)
	return not expected_effect.is_empty() \
		and infrastructure_gain == int(expected_effect.get("infrastructure_gain", 0)) \
		and employment_bonus_bps == int(expected_effect.get("employment_bonus_bps", 0)) \
		and housing_capacity_people == int(expected_effect.get("housing_capacity_people", 0))


static func is_valid_contract_cost(cost_pln: int) -> bool:
	return cost_pln > 0 and cost_pln <= MAX_CONTRACT_COST_PLN


static func is_valid_contract_cost_duration(cost_pln: int, duration_days: int) -> bool:
	return is_valid_contract_cost(cost_pln) and duration_days >= 1 \
		and duration_days <= MAX_CONTRACT_DURATION_DAYS


## Computes floor(cost × remaining / duration × refund rate) without an
## overflowing product or an intermediate rounding. The final division is the
## only rounding point in the refund formula.
static func calculate_cancellation_refund(cost_pln: int, remaining_days: int,
		duration_days: int) -> int:
	if not is_valid_contract_cost_duration(cost_pln, duration_days) \
			or remaining_days < 0 or remaining_days > duration_days:
		return -1
	if remaining_days == 0 or CANCELLATION_UNUSED_COST_REFUND_BPS == 0:
		return 0
	var rate_divisor: int = _greatest_common_divisor(
		CANCELLATION_UNUSED_COST_REFUND_BPS, BASIS_POINTS)
	var numerator: int = remaining_days * (CANCELLATION_UNUSED_COST_REFUND_BPS / rate_divisor)
	var denominator: int = duration_days * (BASIS_POINTS / rate_divisor)
	var fraction_divisor: int = _greatest_common_divisor(numerator, denominator)
	numerator /= fraction_divisor
	denominator /= fraction_divisor
	var whole: int = cost_pln / denominator
	var remainder: int = cost_pln % denominator
	var base_refund: int = whole * numerator
	var remaining_refund: int = _multiply_divide_nonnegative(remainder, numerator, denominator)
	return base_refund + remaining_refund


static func _greatest_common_divisor(left: int, right: int) -> int:
	var a := absi(left)
	var b := absi(right)
	while b != 0:
		var remainder := a % b
		a = b
		b = remainder
	return maxi(1, a)


static func _multiply_divide_nonnegative(left: int, right: int, denominator: int) -> int:
	var quotient := 0
	var remainder := 0
	for bit in range(62, -1, -1):
		quotient *= 2
		if remainder >= denominator - remainder:
			remainder -= denominator - remainder
			quotient += 1
		else:
			remainder += remainder
		if right & (1 << bit):
			if remainder >= denominator - left:
				remainder -= denominator - left
				quotient += 1
			else:
				remainder += left
	return quotient


static func catalog_signature() -> Dictionary:
	return {"scales": SCALES.duplicate(true), "project_types": PROJECT_TYPES.duplicate(true),
		"project_effects": PROJECT_EFFECTS.duplicate(true)}


## Exact catalog signature used by M3 saves before project effects were implemented.
static func legacy_m3_catalog_signature() -> Dictionary:
	var legacy_types := PROJECT_TYPES.duplicate(true)
	legacy_types["TRANSPORT"]["effect_id"] = "infrastructure"
	legacy_types["ECONOMIC_SITE"]["implemented"] = false
	legacy_types["ECONOMIC_SITE"]["effect_id"] = "employment_potential"
	legacy_types["HOUSING"]["implemented"] = false
	legacy_types["HOUSING"]["effect_id"] = "housing_capacity"
	return {"scales": SCALES.duplicate(true), "project_types": legacy_types,
		"project_effects": {"TRANSPORT": PROJECT_EFFECTS.TRANSPORT.duplicate(true),
			"ECONOMIC_SITE": {}, "HOUSING": {}}}
