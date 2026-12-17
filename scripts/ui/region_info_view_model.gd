extends RefCounted
class_name RegionInfoViewModel

const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const RegionDefinition = preload("res://scripts/domain/geography/region_definition.gd")
const CountryDefinition = preload("res://scripts/domain/geography/country_definition.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")

const NO_DATA := "Brak danych"
const GROUP_SEPARATOR := " " # Narrow no-break space keeps grouped counts together.

var is_available := false
var region_id := ""
var region_name := ""
var administrative_type := ""
var country_name := NO_DATA
var source_code := NO_DATA
var source_code_label := "Kod źródłowy"
var has_population := false
var population_text := NO_DATA
var population_reference_date := "" # Original YYYY-MM-DD value.
var population_reference_date_text := ""
var population_source := ""
var population_is_synthetic := false
var population_status := ""
var county_count := ""
var population_share := ""
var area_text := NO_DATA
var area_label := "Powierzchnia geometryczna (PRG)"
var density_text := NO_DATA
var current_population: Variant = null
var economy_status := NO_DATA
var economy_text := ""
var demography_text := ""
var migration_text := ""
var migration_net: Variant = null


func _init(catalog: WorldCatalog, selected_region_id: String, reader = null) -> void:
	if catalog == null or selected_region_id.is_empty():
		return
	var region: RegionDefinition = catalog.get_region(selected_region_id)
	if region == null:
		return
	is_available = true
	region_id = region.id
	region_name = region.name
	administrative_type = _administrative_type(region)
	if region.administrative_unit_type == "country":
		area_label = "Powierzchnia geometrii (Natural Earth)"
	var country: CountryDefinition = catalog.get_country(region.country_id)
	if country != null and not country.name.strip_edges().is_empty():
		country_name = country.name
	if not region.source_code.strip_edges().is_empty():
		source_code = region.source_code
	if region.country_id == "PL":
		source_code_label = "Kod TERYT"
	var snapshot: PopulationSnapshot = catalog.get_population_snapshot(region.id)
	if reader != null:
		current_population = reader.get_region_population(region.id)
	else:
		current_population = snapshot.total_population if snapshot != null else null
	if current_population != null:
		has_population = true
		population_text = format_population(current_population)
	if reader != null:
		var economy: Dictionary = reader.get_region_economy(region.id)
		if economy.get("success", false) and economy.get("complete", false):
			economy_status = "Wartości modelowe"
			economy_text = "GOSPODARKA · WARTOŚCI MODELOWE\nPracujący: %s\nUdział pracujących: 45,0%%\nProduktywność: %s%%\nProdukcja dzienna: %s zł\nPodatki dzienne: %s zł\nNa inwestycje: %s zł" % [
				format_population(economy.employed_people),
				format_decimal(float(economy.productivity_multiplier_bps) / 100.0, 1),
				format_population(economy.daily_production_pln),
				format_population(economy.daily_tax_revenue_pln),
				format_population(economy.daily_investment_contribution_pln)]
		else:
			economy_text = "GOSPODARKA\nBrak danych"
		var demography: Dictionary = reader.get_region_demography(region.id)
		if not demography.is_empty() and demography.population_known:
			var housing: Variant = demography.housing_capacity_people
			var available: Variant = demography.available_housing_people
			var last_migration: Dictionary = demography.last_migration
			migration_net = last_migration.get("net_migration")
			var attractiveness: Variant = demography.attractiveness_score
			var housing_text := format_population(housing) if housing != null else NO_DATA
			var available_text := format_population(available) if available != null else NO_DATA
			var attractiveness_text := format_population(attractiveness) if attractiveness != null else NO_DATA
			var utilization_text := NO_DATA
			if housing is int and housing > 0:
				utilization_text = "%s%%" % format_decimal(100.0 * float(demography.population_people) / housing, 1)
			demography_text = "DEMOGRAFIA\nAtrakcyjność: %s/100\nPojemność: %s os.\nWolne miejsca: %s os.\nWykorzystanie: %s" % [
				attractiveness_text, housing_text, available_text, utilization_text]
			if last_migration.is_empty():
				migration_text = "MIGRACJE\nBrak zakończonego miesiąca"
			else:
				var incoming: int = last_migration.get("incoming_people", 0)
				var outgoing: int = last_migration.get("outgoing_people", 0)
				var incoming_text := ("+" if incoming > 0 else "") + format_population(incoming)
				var outgoing_text := "-" + format_population(outgoing) if outgoing > 0 else "0"
				var net_text := NO_DATA
				if migration_net is int:
					net_text = ("+" if migration_net > 0 else "") + format_population(migration_net)
				migration_text = "MIGRACJE · Ostatni miesiąc\nNapływ: %s\nOdpływ: %s\nSaldo: %s" % [
					incoming_text, outgoing_text, net_text]
		else:
			demography_text = "DEMOGRAFIA\nBrak danych"
			migration_text = "MIGRACJE\nBrak danych"
	if snapshot == null:
		if current_population != null:
			population_status = "Stan symulacji"
		return
	population_reference_date = snapshot.reference_date
	population_reference_date_text = format_date(snapshot.reference_date)
	population_source = snapshot.source_name if not snapshot.source_name.is_empty() else snapshot.source_id
	population_is_synthetic = snapshot.is_synthetic
	if population_is_synthetic:
		population_status = "Dane testowe"
	if reader != null and current_population != snapshot.total_population:
		population_status = "Stan symulacji"
		population_reference_date_text = ""
		population_source = ""


func set_derived_statistics(catalog: WorldCatalog, area_m2: float, country_summary: Dictionary) -> void:
	var children := catalog.get_children(region_id)
	if not children.is_empty():
		county_count = format_population(children.size())
	var snapshot := catalog.get_population_snapshot(region_id)
	var area_km2 := area_m2 / 1_000_000.0
	if area_km2 > 0.0 and is_finite(area_km2):
		area_text = "%s km²" % format_decimal(area_km2, 1)
		if current_population != null:
			density_text = "%s os./km²" % format_decimal(current_population / area_km2, 1)
	if current_population != null and catalog.get_region(region_id).admin_level == 1 and country_summary.get("is_complete", false):
		var total: int = country_summary.total_population
		if total > 0:
			population_share = "%s%%" % format_decimal(100.0 * current_population / total, 2)


static func format_decimal(value: float, decimals: int) -> String:
	var parts := ("%.*f" % [decimals, value]).split(".")
	return format_population(int(parts[0])) + "," + parts[1]


static func format_population(value: int) -> String:
	var digits := str(absi(value))
	var grouped := ""
	while digits.length() > 3:
		grouped = GROUP_SEPARATOR + digits.substr(digits.length() - 3, 3) + grouped
		digits = digits.substr(0, digits.length() - 3)
	grouped = digits + grouped
	return ("-" if value < 0 else "") + grouped


static func format_date(source_date: String) -> String:
	if source_date.length() != 10 or source_date[4] != "-" or source_date[7] != "-":
		return ""
	return "%s.%s.%s" % [source_date.substr(8, 2), source_date.substr(5, 2), source_date.substr(0, 4)]


func _administrative_type(region: RegionDefinition) -> String:
	if region.admin_level == 1 and region.country_id == "PL":
		return "Województwo"
	if region.administrative_unit_type == "country":
		return "Państwo · ADM0"
	return "Jednostka administracyjna · poziom %d" % region.admin_level
