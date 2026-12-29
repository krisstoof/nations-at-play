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
	_check(registry.resolve_region_id("PL", 2, "terc-pl-2025", "WOJ+POW", "0201") == "PL-ADM2-0201",
		"resolves a county by country, level and local source code")
	_check(registry.get_region("PL-ADM2-0201").get("parent_id") == "PL-ADM1-02",
		"preserves the county parent")
	_check(registry.get_coverage("PL", "simulation").get("count") == 16,
		"reports dated simulation coverage separately")
	_check(registry.get_coverage("AD", "adm1").get("status") == "no_data",
		"keeps missing ADM1 data distinct from a missing administrative level")
	_check(registry.get_political_profile("PL").is_empty(),
		"does not invent a political campaign profile")
	for failure in failures:
		printerr("FAIL: ", failure)
	print("Country registry: %d passed, %d failed" % [checks - failures.size(), failures.size()])
	quit(1 if not failures.is_empty() else 0)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
