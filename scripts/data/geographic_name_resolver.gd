extends RefCounted
class_name GeographicNameResolver

## Resolves display names by stable object identity and interface language.
## Missing translations deliberately fall back to the source/local name.
static func region_name(region: Variant, language: String = "pl") -> String:
	if region == null:
		return ""
	var source_name := ""
	var localized_name := ""
	if region is Dictionary:
		source_name = str(region.get("name", ""))
		localized_name = _localized_value(region, language)
	elif region is Object:
		source_name = str(region.get("name"))
		for property: Dictionary in region.get_property_list():
			if property.get("name") == "names":
				localized_name = _localized_value({"names": region.get("names")}, language)
				if not localized_name.is_empty():
					break
			if property.get("name") == "name_" + language:
				localized_name = str(region.get("name_" + language))
				break
	if localized_name.is_empty() and language == "pl":
		localized_name = str(region.get("name_pl", "")) if region is Dictionary else ""
	localized_name = localized_name.strip_edges()
	if not localized_name.is_empty():
		return localized_name
	return source_name.strip_edges()


static func city_name(definition: Dictionary, language: String = "pl") -> String:
	var localized_name := _localized_value(definition, language).strip_edges()
	if localized_name.is_empty() and language == "pl":
		localized_name = str(definition.get("name_pl", "")).strip_edges()
	if not localized_name.is_empty():
		return localized_name
	return str(definition.get("name", "")).strip_edges()


static func _localized_value(definition: Dictionary, language: String) -> String:
	var names: Variant = definition.get("names", {})
	if names is Dictionary:
		var value := str(names.get(language, "")).strip_edges()
		if not value.is_empty():
			return value
	return str(definition.get("name_" + language, "")).strip_edges()
