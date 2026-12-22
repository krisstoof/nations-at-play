extends RefCounted

const DATA_PATH := "res://data/europe/country_names_pl.json"


static func load_names() -> Dictionary:
	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary or parsed.get("schema_version") != 1 \
			or parsed.get("language") != "pl" or not parsed.get("names") is Dictionary:
		return {}
	var names: Dictionary = parsed.names
	for country_id in names:
		if not country_id is String or country_id.length() != 2 or not names[country_id] is String \
				or names[country_id].strip_edges().is_empty():
			return {}
	return names.duplicate()


static func resolve(country_id: String, source_name: String, names: Dictionary) -> String:
	return str(names.get(country_id, source_name))
