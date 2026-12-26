extends RefCounted

# Scenario balance, not real economic statistics. Amounts are integer PLN.
const INITIAL_BUDGET_PLN: int = 5_000_000_000
const CANCELLATION_UNUSED_COST_REFUND_BPS: int = 8_000
const BASIS_POINTS: int = 10_000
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
# implemented can be ordered; the other two types are catalogued for later work.
const PROJECT_TYPES := {
	"TRANSPORT": {"name_key": "investment.type.transport", "effect_id": "infrastructure",
		"implemented": true},
	"ECONOMIC_SITE": {"name_key": "investment.type.economic_site", "effect_id": "employment_potential",
		"implemented": false},
	"HOUSING": {"name_key": "investment.type.housing", "effect_id": "housing_capacity",
		"implemented": false},
}

const PROJECT_EFFECTS := {
	"TRANSPORT": {
		"SMALL": {"infrastructure_gain": 2},
		"MEDIUM": {"infrastructure_gain": 5},
		"LARGE": {"infrastructure_gain": 10},
	},
	"ECONOMIC_SITE": {},
	"HOUSING": {},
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
						or not effects[scale_id].get("infrastructure_gain", 0) is int \
						or effects[scale_id].infrastructure_gain <= 0:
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
				or not scale.cost_pln is int or scale.cost_pln <= 0 \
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
		cost_pln: int, duration_days: int, infrastructure_gain: int) -> bool:
	if not is_project_type_available(type_id) or get_scale(scale_id).is_empty() \
			or cost_pln <= 0 or cost_pln > INITIAL_BUDGET_PLN or duration_days < 1 \
			or duration_days > MAX_CONTRACT_DURATION_DAYS:
		return false
	if type_id == "TRANSPORT":
		return infrastructure_gain > 0 and infrastructure_gain <= 100
	return false


static func catalog_signature() -> Dictionary:
	return {"scales": SCALES.duplicate(true), "project_types": PROJECT_TYPES.duplicate(true),
		"project_effects": PROJECT_EFFECTS.duplicate(true)}
