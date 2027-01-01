extends RefCounted
class_name GeographicNameResolver

## Resolves display names by stable object identity and interface language.
## Missing translations deliberately fall back to the source/local name.
static func region_name(region: Variant, language: String = "pl") -> String:
	if region == null:
		return ""
	var source_name := ""
	var polish_name := ""
	if region is Dictionary:
		source_name = str(region.get("name", ""))
		polish_name = str(region.get("name_pl", ""))
	elif region is Object:
		source_name = str(region.get("name"))
		for property: Dictionary in region.get_property_list():
			if property.get("name") == "name_pl":
				polish_name = str(region.get("name_pl"))
				break
	if language == "pl":
		polish_name = polish_name.strip_edges()
		if not polish_name.is_empty():
			return polish_name
	return source_name.strip_edges()


static func city_name(definition: Dictionary, language: String = "pl") -> String:
	if language == "pl":
		var polish_name := str(definition.get("name_pl", "")).strip_edges()
		if not polish_name.is_empty():
			return polish_name
		var names: Variant = definition.get("names", {})
		if names is Dictionary:
			polish_name = str(names.get("pl", "")).strip_edges()
			if not polish_name.is_empty():
				return polish_name
	return str(definition.get("name", "")).strip_edges()
