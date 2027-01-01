extends RefCounted
class_name HydrographyStyle

const HYSTERESIS_RATIO := 1.12
const ADMIN_RIVER_LIMIT_M_PER_PIXEL := 2_500.0
const TERRAIN_RIVER_LIMIT_M_PER_PIXEL := 4_500.0
const TERRAIN_REGIONAL_LAKE_LIMIT_M_PER_PIXEL := 3_000.0
const ANALYTICAL_LIMIT_M_PER_PIXEL := 1_200.0


static func threshold_for(mode: String, kind: String, feature_threshold: float) -> float:
	if mode == "analytical":
		if kind == "river":
			return minf(feature_threshold, ANALYTICAL_LIMIT_M_PER_PIXEL)
		if kind == "lake" and feature_threshold <= 1_500.0:
			return minf(feature_threshold, ANALYTICAL_LIMIT_M_PER_PIXEL)
		return 0.0
	if mode == "terrain":
		if kind == "river":
			return maxf(feature_threshold, TERRAIN_RIVER_LIMIT_M_PER_PIXEL)
		if kind == "lake" and feature_threshold <= 1_500.0:
			return TERRAIN_REGIONAL_LAKE_LIMIT_M_PER_PIXEL
		return feature_threshold
	if kind == "river":
		return minf(feature_threshold, ADMIN_RIVER_LIMIT_M_PER_PIXEL)
	return feature_threshold


static func is_visible(mode: String, kind: String, feature_threshold: float,
		meters_per_pixel: float, was_visible: bool) -> bool:
	if not is_finite(meters_per_pixel) or meters_per_pixel <= 0.0:
		return false
	var threshold := threshold_for(mode, kind, feature_threshold)
	if threshold <= 0.0:
		return false
	return meters_per_pixel < threshold * HYSTERESIS_RATIO if was_visible else meters_per_pixel <= threshold


static func lake_color(mode: String) -> Color:
	return Color("789da5") if mode == "terrain" else Color("88a8ad")


static func river_color(mode: String) -> Color:
	return Color("5d929b") if mode == "terrain" else Color("739ba1")
