extends SceneTree

const CountryRegistry = preload("res://scripts/data/country_registry.gd")

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	quit(1)
	var registry := CountryRegistry.new()
	var load_status := registry.load_from_path()
	_check(load_status == OK, "loads metadata without loading map geometry. " + registry.get_last_error())
	_check(registry.get_country_ids().size() == 51, "registers all European country identities")
	_check(registry.get_country("PL").get("name") == "Polska", "resolves the stable Poland ID")
	_check(registry.resolve_country_id("natural-earth-europe-5.1.1", "import.iso_alpha3", "KOS") == "XK",
		"maps the Natural Earth Kosovo source feature to the stable project ID")
	_check(registry.resolve_region_id("PL", 1, "prg-pl-2025", "JPT_KOD_JE", "14") == "PL-ADM1-14",
		"preserves the existing voivodeship ID")
	_check(registry.get_adm1_region_ids("PL").size() == 16
		and registry.get_adm1_region_ids("DE").size() == 16
		and registry.get_adm1_region_ids("CZ").size() == 14
		and registry.get_adm1_region_ids("SK").size() == 8,
		"indexes PL, DE, CZ and SK ADM1 independently of geometry loading")
	_check(registry.resolve_region_id("DE", 1, "nuts-2024-adm1-register", "NUTS_ID", "DE1")
		== "DE-ADM1-DE1"
		and registry.resolve_region_id("DE", 1, "natural-earth-admin1-5.1.1", "adm1_code", "DEU-1599")
		== "DE-ADM1-DE3", "maps stable NUTS IDs to Natural Earth geometry features")
	_check(registry.get_source("natural-earth-admin1-5.1.1").get("version") == "5.1.1"
		and registry.get_source("nuts-2024-adm1-register").get("reference_date") == "2024-01-01",
		"keeps source release and dated identity register metadata")
	_check(registry.get_region("PL-ADM2-0201").is_empty()
		and registry.get_coverage("PL", "adm2").get("status") == "not_applicable",
		"current strategic catalog ends at ADM1")
	_check(registry.get_coverage("PL", "simulation").get("count") == 16,
		"reports dated simulation coverage separately")
	_check(registry.get_coverage("DE", "adm1").get("count") == 16
		and registry.get_coverage("DE", "simulation").get("status") == "no_data"
		and registry.get_coverage("DE", "sandbox").get("status") == "unavailable",
		"separates imported Germany geometry from simulation and sandbox availability")
	_check(registry.get_coverage("AD", "adm1").get("status") == "no_data",
		"keeps missing ADM1 data distinct from a missing administrative level")
	_check(registry.get_political_profile("PL").is_empty(),
		"does not invent a political campaign profile")
	_test_runtime_rejections()
	for failure in failures:
		printerr("FAIL: ", failure)
	print("Country registry: %d passed, %d failed" % [checks - failures.size(), failures.size()])
	quit(1 if not failures.is_empty() else 0)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func _catalog_copy() -> Dictionary:
	var file := FileAccess.open("res://data/europe/country_catalog.json", FileAccess.READ)
	if file == null:
		return {}
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK or not parser.data is Dictionary:
		return {}
	return parser.data.duplicate(true)


func _country(catalog: Dictionary, country_id: String) -> Dictionary:
	for country: Variant in catalog.get("countries", []):
		if country is Dictionary and country.get("id") == country_id:
			return country
	return {}


func _region(catalog: Dictionary, region_id: String) -> Dictionary:
	for region: Variant in catalog.get("regions", []):
		if region is Dictionary and region.get("id") == region_id:
			return region
	return {}


func _valid_profile(profile_id: String, country_id: String) -> Dictionary:
	return {
		"profile_id": profile_id,
		"country_id": country_id,
		"version": "1.0-test",
		"source_id": "natural-earth-europe-5.1.1",
		"source_date": "2026-12-29",
		"status": "complete",
		"party_system": "multi_party",
		"party_selection_enabled": true,
		"custom_party_allowed": false,
		"general_elections": true,
		"available_parties": [{"id": "test-party-a"}, {"id": "test-party-b"}],
	}


func _reject_catalog(label: String, catalog: Dictionary) -> void:
	var test_path := "user://country_registry_negative_%d.json" % Time.get_ticks_usec()
	var file := FileAccess.open(test_path, FileAccess.WRITE)
	if file == null:
		_check(false, label + ": cannot write synthetic catalog")
		return
	file.store_string(JSON.stringify(catalog))
	file.close()
	var candidate := CountryRegistry.new()
	var status: Error = candidate.load_from_path(test_path)
	_check(status != OK, label + ": " + candidate.get_last_error())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))


func _test_runtime_rejections() -> void:
	var catalog := _catalog_copy()
	var poland := _country(catalog, "PL")
	poland.parent_country_id = "PL"
	_reject_catalog("rejects a country parenting itself", catalog)

	catalog = _catalog_copy()
	_country(catalog, "PL").parent_country_id = "GB"
	_country(catalog, "GB").parent_country_id = "PL"
	_reject_catalog("rejects a country parent cycle", catalog)

	catalog = _catalog_copy()
	catalog.coverage["ZZ"] = catalog.coverage["PL"].duplicate(true)
	_reject_catalog("rejects orphan coverage records", catalog)

	catalog = _catalog_copy()
	catalog.coverage["PL"]["adm1"]["count"] = 15
	_reject_catalog("rejects coverage counts that disagree with registered regions", catalog)

	catalog = _catalog_copy()
	catalog.coverage["PL"]["adm1"]["status"] = "no_data"
	catalog.coverage["PL"]["adm1"]["count"] = null
	catalog.coverage["PL"]["adm1"]["reason"] = "Synthetic mismatch"
	_reject_catalog("rejects registered regions hidden by non-available coverage", catalog)

	catalog = _catalog_copy()
	_country(catalog, "PL").source_ids[0].dataset_id = "missing-source"
	_reject_catalog("rejects unknown country source references", catalog)

	catalog = _catalog_copy()
	_region(catalog, "PL-ADM1-02").source_ids[0].dataset_id = "missing-source"
	_reject_catalog("rejects unknown region source references", catalog)

	catalog = _catalog_copy()
	catalog.coverage["PL"]["adm0"]["source_ids"][0].dataset_id = "missing-source"
	_reject_catalog("rejects unknown coverage source references", catalog)

	catalog = _catalog_copy()
	var duplicate_profile_a := _valid_profile("duplicate-profile", "PL")
	var duplicate_profile_b := _valid_profile("duplicate-profile", "DE")
	catalog.political_profiles = [duplicate_profile_a, duplicate_profile_b]
	_reject_catalog("rejects duplicate profile IDs", catalog)

	catalog = _catalog_copy()
	catalog.political_profiles = [
		_valid_profile("first-country-profile", "PL"),
		_valid_profile("second-country-profile", "PL"),
	]
	_reject_catalog("rejects multiple active profiles for one country", catalog)

	var invalid_profile := _valid_profile("missing-version", "PL")
	invalid_profile.erase("version")
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("requires profile version", catalog)

	invalid_profile = _valid_profile("unknown-profile-source", "PL")
	invalid_profile.source_id = "missing-source"
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("requires a known profile source", catalog)

	invalid_profile = _valid_profile("invalid-profile-date", "PL")
	invalid_profile.source_date = "2025-02-29"
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("requires a valid profile source date", catalog)

	invalid_profile = _valid_profile("invalid-profile-status", "PL")
	invalid_profile.status = "active"
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("rejects an invalid profile status", catalog)

	invalid_profile = _valid_profile("disabled-multi-party", "PL")
	invalid_profile.party_selection_enabled = false
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("requires party selection for party systems", catalog)

	invalid_profile = _valid_profile("custom-party-unknown", "PL")
	invalid_profile.party_system = "unknown"
	invalid_profile.status = "incomplete"
	invalid_profile.incomplete_reason = "Synthetic unknown system"
	invalid_profile.party_selection_enabled = false
	invalid_profile.custom_party_allowed = true
	invalid_profile.available_parties = []
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("unknown systems cannot allow custom parties", catalog)

	invalid_profile = _valid_profile("custom-party-nonpartisan", "PL")
	invalid_profile.party_system = "nonpartisan"
	invalid_profile.party_selection_enabled = false
	invalid_profile.custom_party_allowed = true
	invalid_profile.available_parties = []
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("nonpartisan systems cannot allow custom parties", catalog)

	invalid_profile = _valid_profile("incomplete-needs-reason", "PL")
	invalid_profile.status = "incomplete"
	invalid_profile.incomplete_reason = ""
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("incomplete profiles need a reason", catalog)

	invalid_profile = _valid_profile("invalid-incomplete-reason", "PL")
	invalid_profile.status = "incomplete"
	invalid_profile.incomplete_reason = 42
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("incomplete profile reasons must be text", catalog)

	invalid_profile = _valid_profile("invalid-custom-party-flag", "PL")
	invalid_profile.custom_party_allowed = "yes"
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("custom party permission must be boolean or null", catalog)

	invalid_profile = _valid_profile("invalid-general-election-flag", "PL")
	invalid_profile.general_elections = 1
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("general election permission must be boolean or null", catalog)

	invalid_profile = _valid_profile("single-party-without-party", "PL")
	invalid_profile.party_system = "single_party"
	invalid_profile.available_parties = []
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("single-party systems need exactly one party", catalog)

	invalid_profile = _valid_profile("nonpartisan-with-parties", "PL")
	invalid_profile.party_system = "nonpartisan"
	invalid_profile.party_selection_enabled = false
	invalid_profile.available_parties = [{"id": "test-party-a"}]
	catalog = _catalog_copy()
	catalog.political_profiles = [invalid_profile]
	_reject_catalog("nonpartisan systems cannot carry parties", catalog)
