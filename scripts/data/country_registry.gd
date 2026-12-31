extends RefCounted

const DomainDate = preload("res://scripts/domain/domain_date.gd")
const DEFAULT_PATH := "res://data/europe/country_catalog.json"
const VALID_CLASSIFICATIONS := ["state", "dependent_territory", "overseas_part", "disputed_area"]
const VALID_STATUSES := ["available", "not_applicable", "no_data", "unavailable", "unknown"]
const VALID_PARTY_SYSTEMS := ["multi_party", "single_party", "nonpartisan", "unknown"]
const COVERAGE_KEYS := ["adm0", "adm1", "adm2", "simulation", "sandbox", "political_campaign"]

var _countries := {}
var _sources := {}
var _regions := {}
var _coverage := {}
var _profiles := {}
var _country_source_index := {}
var _region_source_index := {}
var _adm1_by_country := {}
var _error := ""
var _load_timing_ms := {"file_io_ms": 0.0, "json_parse_ms": 0.0}


func get_load_timing_diagnostics() -> Dictionary:
	return _load_timing_ms.duplicate()


func _add_load_timing(key: String, started_usec: int) -> void:
	_load_timing_ms[key] = float(_load_timing_ms.get(key, 0.0)) \
		+ float(Time.get_ticks_usec() - started_usec) / 1000.0


func load_from_path(path: String = DEFAULT_PATH) -> Error:
	_load_timing_ms = {"file_io_ms": 0.0, "json_parse_ms": 0.0}
	_error = ""
	var io_started_usec := Time.get_ticks_usec()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_add_load_timing("file_io_ms", io_started_usec)
		_error = "Cannot open country catalog: " + path
		return ERR_FILE_CANT_READ
	var contents := file.get_as_text()
	_add_load_timing("file_io_ms", io_started_usec)
	var parser := JSON.new()
	var parse_started_usec := Time.get_ticks_usec()
	var parse_error := parser.parse(contents)
	_add_load_timing("json_parse_ms", parse_started_usec)
	if parse_error != OK or not parser.data is Dictionary:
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
		source_ids[source.dataset_id] = source.duplicate(true)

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
			if country_source_index.has(key):
				_error = "Duplicate country source ID: " + key
				return ERR_INVALID_DATA
			country_source_index[key] = country.id
		if not _valid_coverage(catalog.coverage.get(country.id, {}), source_ids):
			_error = "Invalid or missing coverage record for country " + country.id + ": " + _error
			return ERR_INVALID_DATA
	for coverage_country_id in catalog.coverage:
		if not pending_countries.has(coverage_country_id):
			_error = "Orphan coverage record for country " + str(coverage_country_id)
			return ERR_INVALID_DATA
	for country_id in pending_countries:
		var parent_id: Variant = pending_countries[country_id].get("parent_country_id")
		if parent_id != null and (not _non_empty_string(parent_id) or not pending_countries.has(parent_id)):
			_error = "Orphan country parent for " + country_id
			return ERR_INVALID_DATA
		if parent_id == country_id:
			_error = "Country cannot parent itself: " + country_id
			return ERR_INVALID_DATA
		var visited_country_ids := {}
		var cursor: String = str(country_id)
		while pending_countries.has(cursor):
			if visited_country_ids.has(cursor):
				_error = "Country parent cycle at " + country_id
				return ERR_INVALID_DATA
			visited_country_ids[cursor] = true
			var next_parent: Variant = pending_countries[cursor].get("parent_country_id")
			if next_parent == null:
				break
			if not _non_empty_string(next_parent) or not pending_countries.has(next_parent):
				_error = "Orphan country parent for " + cursor
				return ERR_INVALID_DATA
			cursor = str(next_parent)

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
				or not region.get("source_ids") is Array or region.source_ids.is_empty():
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
			if region_source_index.has(key):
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

	var region_counts := {}
	var pending_adm1_by_country := {}
	for country_id in pending_countries:
		region_counts[country_id] = {"adm0": 0, "adm1": 0, "adm2": 0}
	for region_id in pending_regions:
		var region: Dictionary = pending_regions[region_id]
		var level := int(region.admin_level)
		if level == 1:
			if not pending_adm1_by_country.has(region.country_id):
				pending_adm1_by_country[region.country_id] = []
			pending_adm1_by_country[region.country_id].append(region_id)
		if level in [0, 1, 2]:
			var key := "adm%d" % level
			var country_counts: Dictionary = region_counts[region.country_id]
			country_counts[key] = int(country_counts[key]) + 1
			region_counts[region.country_id] = country_counts
	for country_id in pending_countries:
		var country_coverage: Dictionary = catalog.coverage[country_id]
		for key in ["adm0", "adm1", "adm2"]:
			var item: Dictionary = country_coverage[key]
			var actual_count: int = region_counts[country_id][key]
			if item.status == "available" and item.count != actual_count:
				_error = country_id + "." + key + " coverage count differs from registered regions"
				return ERR_INVALID_DATA
			if item.status != "available" and actual_count > 0:
				_error = country_id + "." + key + " non-available coverage has registered regions"
				return ERR_INVALID_DATA

	var pending_profiles := {}
	var seen_profile_ids := {}
	for profile in catalog.political_profiles:
		if not _valid_profile(profile, pending_countries, source_ids, seen_profile_ids, pending_profiles):
			return ERR_INVALID_DATA

	_countries = pending_countries
	_sources = source_ids
	_regions = pending_regions
	_coverage = catalog.coverage.duplicate(true)
	_profiles = pending_profiles
	_country_source_index = country_source_index
	_region_source_index = region_source_index
	_adm1_by_country = pending_adm1_by_country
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


func get_source(dataset_id: String) -> Dictionary:
	return _sources.get(dataset_id, {}).duplicate(true)


func get_adm1_region_ids(country_id: String) -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_adm1_by_country.get(country_id, []))
	ids.sort()
	return ids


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


func _valid_coverage(coverage: Variant, source_ids: Dictionary) -> bool:
	if not coverage is Dictionary:
		_error = "coverage must be an object"
		return false
	for key in COVERAGE_KEYS:
		var item: Variant = coverage.get(key)
		if not item is Dictionary or item.get("status") not in VALID_STATUSES:
			_error = "missing or invalid " + key + " record"
			return false
		var status: String = item.status
		var count: Variant = item.get("count")
		if status == "available" and (not _is_integer(count) or int(count) < 0):
			_error = key + " available count must be a non-negative integer"
			return false
		if status in ["no_data", "unknown"] and count != null:
			_error = key + " missing-data count must be null"
			return false
		if status in ["not_applicable", "unavailable"] and count != 0:
			_error = key + " unavailable count must be zero"
			return false
		if status != "available" and not _non_empty_string(item.get("reason")):
			_error = key + " missing-state reason is required"
			return false
		var references: Variant = item.get("source_ids", [])
		if not references is Array:
			_error = key + " source_ids must be an array"
			return false
		for reference in references:
			if not _valid_source_reference(reference, source_ids):
				_error = key + " has an invalid source reference"
				return false
	return true


func _valid_profile(profile: Variant, countries: Dictionary, source_ids: Dictionary,
		seen_profile_ids: Dictionary, profiles_by_country: Dictionary) -> bool:
	if not profile is Dictionary or not _non_empty_string(profile.get("profile_id")):
		_error = "Political profile needs a non-empty profile_id"
		return false
	var profile_id: String = profile.profile_id
	var country_id: Variant = profile.get("country_id")
	if seen_profile_ids.has(profile_id):
		_error = "Duplicate political profile ID: " + profile_id
		return false
	if not _non_empty_string(country_id) or not countries.has(country_id):
		_error = "Orphan political profile country: " + profile_id
		return false
	if profiles_by_country.has(country_id):
		_error = "Multiple political profiles are not allowed for country " + country_id
		return false
	seen_profile_ids[profile_id] = true

	for key in ["version", "source_id"]:
		if not _non_empty_string(profile.get(key)):
			_error = profile_id + " missing " + key
			return false
	var test_only: Variant = profile.get("test_only", false)
	if not test_only is bool:
		_error = profile_id + " test_only must be true or false"
		return false
	if not test_only and not source_ids.has(profile.source_id):
		_error = profile_id + " has an unknown source ID"
		return false
	if not profile.get("source_date") is String or not DomainDate.is_valid(profile.source_date):
		_error = profile_id + " source_date must be YYYY-MM-DD"
		return false
	if profile.get("status") not in ["complete", "incomplete"]:
		_error = profile_id + " status must be complete or incomplete"
		return false
	var system: Variant = profile.get("party_system")
	if system not in VALID_PARTY_SYSTEMS:
		_error = profile_id + " has an invalid party system"
		return false
	var parties: Variant = profile.get("available_parties")
	if not parties is Array:
		_error = profile_id + " available_parties must be an array"
		return false
	var selection_enabled: Variant = profile.get("party_selection_enabled")
	if not selection_enabled is bool:
		_error = profile_id + " party_selection_enabled must be true or false"
		return false
	var custom_party_allowed: Variant = profile.get("custom_party_allowed")
	if custom_party_allowed != null and not custom_party_allowed is bool:
		_error = profile_id + " custom_party_allowed must be true, false or null"
		return false
	var general_elections: Variant = profile.get("general_elections")
	if general_elections != null and not general_elections is bool:
		_error = profile_id + " general_elections must be true, false or null"
		return false

	var party_ids := {}
	for party in parties:
		if not party is Dictionary or not _non_empty_string(party.get("id")) or party_ids.has(party.id):
			_error = profile_id + " has a missing or duplicate party ID"
			return false
		party_ids[party.id] = true
	if system == "single_party" and parties.size() != 1:
		_error = profile_id + " single-party profile needs exactly one party"
		return false
	if system == "multi_party" and parties.size() < 2:
		_error = profile_id + " multi-party profile needs at least two parties"
		return false
	if system == "nonpartisan" and not parties.is_empty():
		_error = profile_id + " nonpartisan profile must have no parties"
		return false
	if system in ["single_party", "multi_party"] and not selection_enabled:
		_error = profile_id + " party system must enable party selection"
		return false
	if system in ["nonpartisan", "unknown"] and selection_enabled:
		_error = profile_id + " nonpartisan or unknown system cannot enable party selection"
		return false
	if system in ["nonpartisan", "unknown"] and custom_party_allowed == true:
		_error = profile_id + " nonpartisan or unknown system cannot enable custom parties"
		return false
	if system == "unknown" and profile.status != "incomplete":
		_error = profile_id + " unknown party system must remain incomplete"
		return false
	if profile.status == "incomplete" and not _non_empty_string(profile.get("incomplete_reason")):
		_error = profile_id + " incomplete profile needs a reason"
		return false
	profiles_by_country[country_id] = profile
	return true


func _country_key(reference: Dictionary) -> String:
	return "%s|%s|%s" % [reference.dataset_id, reference.field, reference.value]


func _region_key(country_id: String, level: int, reference: Dictionary) -> String:
	return "%s|%d|%s|%s|%s" % [country_id, level, reference.dataset_id, reference.field, reference.value]
