extends RefCounted
class_name MapRegionStyle

const FOREIGN_SATURATION_FACTOR := 0.70
const FOREIGN_REGION_BLEND := 0.25
const FOREIGN_VALUE_OFFSETS := [-0.09, -0.045, 0.0, 0.045, 0.09]


static func build_administrative_colors(region_ids: Array[String],
		country_by_region: Dictionary, level_by_region: Dictionary,
		country_colors: Dictionary, player_country_id: String,
		player_palette: Array[Color], region_neighbors: Dictionary = {}) -> Dictionary:
	var ids_by_country := {}
	for region_id in region_ids:
		var country_id := str(country_by_region.get(region_id, ""))
		if country_id.is_empty():
			continue
		var country_ids: Array = ids_by_country.get(country_id, [])
		country_ids.append(region_id)
		ids_by_country[country_id] = country_ids

	var result := {}
	var country_ids: Array = ids_by_country.keys()
	country_ids.sort()
	for country_id in country_ids:
		var regions: Array = ids_by_country[country_id]
		regions.sort()
		var base_color: Color = country_colors.get(country_id, Color("647b87"))
		var foreign_shades := {}
		if str(country_id) != player_country_id:
			foreign_shades = _foreign_region_shade_indices(regions, region_neighbors)
		var player_region_index := 0
		for region_id_value in regions:
			var region_id := str(region_id_value)
			var admin_level := int(level_by_region.get(region_id, 0))
			if str(country_id) == player_country_id and admin_level == 1 and not player_palette.is_empty():
				result[region_id] = player_palette[player_region_index % player_palette.size()]
				player_region_index += 1
			elif str(country_id) != player_country_id and admin_level == 1:
				result[region_id] = foreign_region_color(base_color, int(foreign_shades.get(region_id, 2)))
			else:
				result[region_id] = base_color
	return result


static func foreign_region_color(country_color: Color, shade_index: int) -> Color:
	var saturation := clampf(country_color.s * FOREIGN_SATURATION_FACTOR, 0.0, 1.0)
	var base_muted := Color.from_hsv(country_color.h, saturation,
		clampf(country_color.v, 0.0, 1.0), country_color.a)
	var offset_index := posmod(shade_index, FOREIGN_VALUE_OFFSETS.size())
	var related_muted := Color.from_hsv(country_color.h, saturation,
		clampf(country_color.v + float(FOREIGN_VALUE_OFFSETS[offset_index]), 0.0, 1.0),
		country_color.a)
	return base_muted.lerp(related_muted, FOREIGN_REGION_BLEND)


static func foreign_shade_colors(country_color: Color) -> Array[Color]:
	var result: Array[Color] = []
	for shade_index in FOREIGN_VALUE_OFFSETS.size():
		result.append(foreign_region_color(country_color, shade_index))
	return result


static func _foreign_region_shade_indices(region_ids: Array,
		region_neighbors: Dictionary) -> Dictionary:
	var result := {}
	var candidates := FOREIGN_VALUE_OFFSETS.size()
	for region_id_value in region_ids:
		var region_id := str(region_id_value)
		var used := {}
		var neighbors: Variant = region_neighbors.get(region_id, {})
		if neighbors is Dictionary:
			for neighbor_id in neighbors:
				if result.has(neighbor_id):
					used[int(result[neighbor_id])] = true
		elif neighbors is Array:
			for neighbor_id in neighbors:
				if result.has(neighbor_id):
					used[int(result[neighbor_id])] = true
		var preferred := posmod(region_id.hash(), candidates)
		var selected := preferred
		for offset in candidates:
			var candidate := (preferred + offset) % candidates
			if not used.has(candidate):
				selected = candidate
				break
		result[region_id] = selected
	return result
