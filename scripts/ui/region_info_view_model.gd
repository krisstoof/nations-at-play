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


func _init(catalog: WorldCatalog, selected_region_id: String) -> void:
	if catalog == null or selected_region_id.is_empty():
		return
	var region: RegionDefinition = catalog.get_region(selected_region_id)
	if region == null:
		return
	is_available = true
	region_id = region.id
	region_name = region.name
	administrative_type = _administrative_type(region)
	var country: CountryDefinition = catalog.get_country(region.country_id)
	if country != null and not country.name.strip_edges().is_empty():
		country_name = country.name
	if not region.source_code.strip_edges().is_empty():
		source_code = region.source_code
	if region.country_id == "PL":
		source_code_label = "Kod TERYT"
	var snapshot: PopulationSnapshot = catalog.get_population_snapshot(region.id)
	if snapshot == null:
		return
	has_population = true
	population_text = format_population(snapshot.total_population)
	population_reference_date = snapshot.reference_date
	population_reference_date_text = format_date(snapshot.reference_date)
	population_source = snapshot.source_name if not snapshot.source_name.is_empty() else snapshot.source_id
	population_is_synthetic = snapshot.is_synthetic
	if population_is_synthetic:
		population_status = "Dane testowe"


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
	return "Jednostka administracyjna · poziom %d" % region.admin_level
