extends RefCounted

const DEFAULT_PATH := "res://data/europe/country_catalog.json"
const VALID_CLASSIFICATIONS := ["state", "dependent_territory", "overseas_part", "disputed_area"]
const VALID_STATUSES := ["available", "not_applicable", "no_data", "unavailable", "unknown"]

var _countries := {}
var _regions := {}
var _coverage := {}
var _profiles := {}
var _country_source_index := {}
var _region_source_index := {}
var _error := ""


func load_from_path(path: String = DEFAULT_PATH) -> Error:
	_error = ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_error = "Cannot open country catalog: " + path
		return ERR_FILE_CANT_READ
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK or not parser.data is Dictionary:
		_error = "Invalid country catalog JSON"
		return ERR_INVALID_DATA
	var catalog: Dictionary = parser.data
	if catalog.get("schema_version") != 1 or not catalog.get("sources") is Array \
			or not catalog.get("countries") is Array or not catalog.get("regions") is Array \
			or not catalog.get("coverage") is Dictionary or not catalog.get("political_profiles") is Array:
		_error = "Unsupported or incomplete country catalog schema"
		return ERR_INVALID_DATA
	var source_ids := {}
	for source in catalog.sources:
		if not source is Dictionary or not _non_empty_string(source.get("dataset_id")) \
				or source_ids.has(source.dataset_id):
			_error = "Missing or duplicate catalog source ID"
			return ERR_INVALID_DATA
		source_ids[source.dataset_id] = true

	var pending_countries := {}
	var country_source_index := {}
	for country in catalog.countries:
		if not country is Dictionary or not _non_empty_string(country.get("id")) \
				or not _non_empty_string(country.get("name")) \
				or country.get("classification") not in VALID_CLASSIFICATIONS \
				or pending_countries.has(country.id):
			_error = "Invalid or duplicate country record"
			return ERR_INVALID_DATA
		if not country.get("source_ids") is Array:
			_error = "Country source IDs must be an array: " + country.id
			return ERR_INVALID_DATA
		pending_countries[country.id] = country
		for reference in country.source_ids:
			if not _valid_source_reference(reference, source_ids):
				_error = "Invalid source reference for country " + country.id
				return ERR_INVALID_DATA
			var key := _country_key(reference)
			if country_source_index.has(key) and country_source_index[key] != country.id:
				_error = "Country source ID maps to multiple countries: " + key
				return ERR_INVALID_DATA
			country_source_index[key] = country.id
		if not _valid_coverage(catalog.coverage.get(country.id, {})):
			_error = "Invalid or missing coverage record for country " + country.id + ": " + _error
			return ERR_INVALID_DATA
	for country_id in pending_countries:
		var parent_id: Variant = pending_countries[country_id].get("parent_country_id")
		if parent_id != null and not pending_countries.has(parent_id):
			_error = "Orphan country parent for " + country_id
			return ERR_INVALID_DATA

	var pending_regions := {}
	var region_source_index := {}
	for region in catalog.regions:
		if not region is Dictionary or not _non_empty_string(region.get("id")) \
				or pending_regions.has(region.id):
			_error = "Missing or duplicate region ID"
			return ERR_INVALID_DATA
		var country_id: Variant = region.get("country_id")
		var level: Variant = region.get("admin_level")
		if not pending_countries.has(country_id) or not _is_integer(level) or int(level) < 0 \
				or not _non_empty_string(region.get("name")) \
				or not _non_empty_string(region.get("source_code")) \
				or not _non_empty_string(region.get("administrative_unit_type")) \
				or not region.get("source_ids") is Array:
			_error = "Invalid region definition: " + region.id
			return ERR_INVALID_DATA
		var level_int := int(level)
		var expected_id: String = ("ADM0-" + str(country_id) if level_int == 0 else \
			str(country_id) + "-ADM%d-%s" % [level_int, region.source_code])
		if region.id != expected_id:
			_error = "Non-canonical or legacy-incompatible region ID: " + region.id
			return ERR_INVALID_DATA
		pending_regions[region.id] = region
		for reference in region.source_ids:
			if not _valid_source_reference(reference, source_ids):
				_error = "Invalid source reference for region " + region.id
				return ERR_INVALID_DATA
			var key := _region_key(str(country_id), level_int, reference)
			if region_source_index.has(key) and region_source_index[key] != region.id:
				_error = "Duplicate source code in country and level: " + key
				return ERR_INVALID_DATA
			region_source_index[key] = region.id
	for region_id in pending_regions:
		var region: Dictionary = pending_regions[region_id]
		var country_id: String = region.country_id
		var level: int = region.admin_level
		var parent_id: String = str(region.get("parent_id", ""))
		if level == 0:
			if parent_id != country_id or region.administrative_unit_type != "country":
				_error = "Invalid ADM0 parent: " + region_id
				return ERR_INVALID_DATA
		elif level == 1:
			if parent_id != country_id:
				_error = "Invalid ADM1 parent: " + region_id
				return ERR_INVALID_DATA
		else:
			var parent: Variant = pending_regions.get(parent_id)
			if not parent is Dictionary or parent.get("country_id") != country_id \
					or parent.get("admin_level") != level - 1:
				_error = "Orphan or incompatible region parent: " + region_id
				return ERR_INVALID_DATA

	var pending_profiles := {}
	for profile in catalog.political_profiles:
		if not profile is Dictionary or not _non_empty_string(profile.get("profile_id")) \
				or pending_profiles.has(profile.profile_id) \
				or not pending_countries.has(profile.get("country_id")) \
				or not profile.get("party_system") in ["multi_party", "single_party", "nonpartisan", "unknown"] \
				or not profile.get("available_parties") is Array:
			_error = "Invalid political profile"
			return ERR_INVALID_DATA
		var parties: Array = profile.available_parties
		var party_ids := {}
		for party in parties:
			if not party is Dictionary or not _non_empty_string(party.get("id")) or party_ids.has(party.id):
				_error = "Missing or duplicate party ID in " + profile.profile_id
				return ERR_INVALID_DATA
			party_ids[party.id] = true
		if (profile.party_system == "single_party" and parties.size() != 1) \
				or (profile.party_system == "multi_party" and parties.size() < 2) \
				or (profile.party_system == "nonpartisan" and not parties.is_empty()) \
				or (profile.party_system == "unknown" and profile.get("party_selection_enabled", false)):
			_error = "Party list does not match profile system: " + profile.profile_id
			return ERR_INVALID_DATA
		pending_profiles[profile.country_id] = profile

	_countries = pending_countries
	_regions = pending_regions
	_coverage = catalog.coverage.duplicate(true)
	_profiles = pending_profiles
	_country_source_index = country_source_index
	_region_source_index = region_source_index
	return OK


func get_last_error() -> String:
	return _error


func get_country_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_countries.keys())
	ids.sort()
	return ids


func get_country(country_id: String) -> Dictionary:
	return _countries.get(country_id, {}).duplicate(true)


func get_region(region_id: String) -> Dictionary:
	return _regions.get(region_id, {}).duplicate(true)


func resolve_country_id(dataset_id: String, field: String, value: String) -> String:
	return str(_country_source_index.get(_country_key({
		"dataset_id": dataset_id, "field": field, "value": value,
	}), ""))


func resolve_region_id(country_id: String, level: int, dataset_id: String,
		field: String, value: String) -> String:
	return str(_region_source_index.get(_region_key(country_id, level, {
		"dataset_id": dataset_id, "field": field, "value": value,
	}), ""))


func get_coverage(country_id: String, key: String) -> Dictionary:
	return _coverage.get(country_id, {}).get(key, {}).duplicate(true)


func get_political_profile(country_id: String) -> Dictionary:
	return _profiles.get(country_id, {}).duplicate(true)


func _non_empty_string(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()


func _is_integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and floorf(float(value)) == float(value)


func _valid_source_reference(reference: Variant, source_ids: Dictionary) -> bool:
	return reference is Dictionary and source_ids.has(reference.get("dataset_id")) \
		and _non_empty_string(reference.get("field")) and _non_empty_string(reference.get("value"))


func _valid_coverage(coverage: Variant) -> bool:
	if not coverage is Dictionary:
		_error = "coverage must be an object"
		return false
	for key in ["adm0", "adm1", "adm2", "simulation", "sandbox", "political_campaign"]:
		var item: Variant = coverage.get(key)
		if not item is Dictionary or item.get("status") not in VALID_STATUSES:
			_error = "missing or invalid " + key + " record"
			return false
		var status: String = item.status
		var count: Variant = item.get("count")
		if status == "available" and (not _is_integer(count) or int(count) < 0):
			_error = key + " available count must be a non-negative integer"
			return false
		if status == "no_data" and count != null:
			_error = key + " no_data count must be null"
			return false
		if status in ["not_applicable", "unavailable"] and count != 0:
			_error = key + " unavailable count must be zero"
			return false
		if status != "available" and not _non_empty_string(item.get("reason")):
			_error = key + " missing-state reason is required"
			return false
	return true


func _country_key(reference: Dictionary) -> String:
	return "%s|%s|%s" % [reference.dataset_id, reference.field, reference.value]


func _region_key(country_id: String, level: int, reference: Dictionary) -> String:
	return "%s|%d|%s|%s|%s" % [country_id, level, reference.dataset_id, reference.field, reference.value]
