extends RefCounted

## Model balance, not an official demographic statistic.
const BASIS_POINTS: int = 10000
const MAX_INT: int = 9223372036854775807
const CONFIG_VERSION: int = 2
const LEGACY_KEYS: Array[String] = ["initial_housing_reserve_bps", "max_monthly_outflow_bps",
	"minimum_attractiveness_difference", "migration_bps_per_attractiveness_point"]


static func defaults() -> Dictionary:
	return {"config_version": CONFIG_VERSION,
		"initial_housing_reserve_bps": 200,
		"max_monthly_outflow_bps": 10,
		"minimum_attractiveness_difference": 1,
		"migration_bps_per_attractiveness_point": 1,
		"spontaneous_min_bps": 1,
		"spontaneous_max_bps": 2}


static func legacy_defaults() -> Dictionary:
	return {"initial_housing_reserve_bps": 200,
		"max_monthly_outflow_bps": 10,
		"minimum_attractiveness_difference": 1,
		"migration_bps_per_attractiveness_point": 1}


## Converts the previous four-field configuration once on load.
## Existing monthly reports are left untouched by this conversion.
static func normalize(values: Dictionary) -> Dictionary:
	if is_valid(values):
		return values.duplicate(true)
	if values.has("config_version") or values.size() != LEGACY_KEYS.size():
		return {}
	for key in LEGACY_KEYS:
		if not values.has(key) or not values[key] is int:
			return {}
	var normalized := defaults()
	for key in LEGACY_KEYS:
		normalized[key] = values[key]
	if not _legacy_values_are_valid(values):
		return {}
	return normalized


static func is_valid(values: Dictionary) -> bool:
	var expected := defaults()
	if values.size() != expected.size():
		return false
	if values.get("config_version") != CONFIG_VERSION:
		return false
	for key in expected:
		if not values.has(key) or not values[key] is int:
			return false
	if values.initial_housing_reserve_bps < 0 or values.initial_housing_reserve_bps > BASIS_POINTS \
			or values.max_monthly_outflow_bps < 0 or values.max_monthly_outflow_bps > BASIS_POINTS \
			or values.minimum_attractiveness_difference < 0 or values.minimum_attractiveness_difference > 100 \
			or values.migration_bps_per_attractiveness_point < 0 \
			or values.migration_bps_per_attractiveness_point > BASIS_POINTS \
			or values.spontaneous_min_bps < 0 or values.spontaneous_min_bps > BASIS_POINTS \
			or values.spontaneous_max_bps < values.spontaneous_min_bps \
			or values.spontaneous_max_bps > BASIS_POINTS:
		return false
	return true


static func _legacy_values_are_valid(values: Dictionary) -> bool:
	return values.initial_housing_reserve_bps >= 0 and values.initial_housing_reserve_bps <= BASIS_POINTS \
		and values.max_monthly_outflow_bps >= 0 and values.max_monthly_outflow_bps <= BASIS_POINTS \
		and values.minimum_attractiveness_difference >= 0 \
		and values.minimum_attractiveness_difference <= 100 \
		and values.migration_bps_per_attractiveness_point >= 0 \
		and values.migration_bps_per_attractiveness_point <= BASIS_POINTS


static func initial_housing_capacity(initial_population: int, reserve_bps: int) -> Dictionary:
	if initial_population < 0 or reserve_bps < 0 or reserve_bps > BASIS_POINTS:
		return {"success": false, "value": 0}
	var base: int = (initial_population / BASIS_POINTS) * reserve_bps \
		+ (initial_population % BASIS_POINTS) * reserve_bps / BASIS_POINTS
	if initial_population > MAX_INT - base:
		return {"success": false, "value": 0}
	return {"success": true, "value": initial_population + base}
