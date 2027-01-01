extends RefCounted
class_name RegionInfoViewModel

const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const RegionDefinition = preload("res://scripts/domain/geography/region_definition.gd")
const CountryDefinition = preload("res://scripts/domain/geography/country_definition.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const EffectPresentation = preload("res://scripts/ui/investment_effect_presentation.gd")
const GeographicNameResolver = preload("res://scripts/data/geographic_name_resolver.gd")

const NO_DATA := "Brak danych"
const GROUP_SEPARATOR := " " # Narrow no-break space keeps grouped counts together.

var is_available := false
var region_id := ""
var country_id := ""
var is_country_selection := false
var region_name := ""
var administrative_type := ""
var country_name := NO_DATA
var owner_country_name := "Brak stanu kampanii"
var controller_country_name := "Brak stanu kampanii"
var territorial_control_status := "Brak stanu kampanii"
var territorial_control_history_text := ""
var has_territorial_control := false
var source_code := NO_DATA
var source_code_label := "Kod źródłowy"
var has_population := false
var population_text := NO_DATA
var population_reference_date := "" # Original YYYY-MM-DD value.
var population_reference_date_text := ""
var population_source := ""
var population_is_synthetic := false
var population_status := ""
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
var latest_investment_report: Dictionary = {}
var investment_history_text := "Brak historii inwestycji w tym regionie."
var investment_summary_text := "Brak aktywnej inwestycji."
var infrastructure_index: Variant = null
var has_infrastructure := false
var can_manage_investment := false


func _init(catalog: WorldCatalog, selected_region_id: String, reader = null) -> void:
	if catalog == null or selected_region_id.is_empty():
		return
	var region: RegionDefinition = catalog.get_region(selected_region_id)
	if region == null:
		var selected_country_id := selected_region_id.trim_prefix("ADM0-") \
			if selected_region_id.begins_with("ADM0-") else ""
		var selected_country: CountryDefinition = catalog.get_country(selected_country_id)
		if selected_country == null:
			return
		_initialize_country(catalog, selected_country, selected_region_id, reader)
		return
	is_available = true
	region_id = region.id
	country_id = region.country_id
	is_country_selection = region.admin_level == 0
	administrative_type = _administrative_type(region)
	if region.administrative_unit_type == "country" \
			or region.geometry_reference.dataset_id.begins_with("natural-earth"):
		area_label = "Powierzchnia geometrii (Natural Earth)"
	var country: CountryDefinition = catalog.get_country(region.country_id)
	if country != null and not country.name.strip_edges().is_empty():
		country_name = country.name
	_set_territorial_control_details(catalog,
		region.country_id if region.admin_level == 0 else region.id, reader)
	region_name = country.name if region.administrative_unit_type == "country" \
		else GeographicNameResolver.region_name(region)
	if not region.source_code.strip_edges().is_empty():
		source_code = region.source_code
	if region.country_id == "PL":
		source_code_label = "Kod TERYT"
	var snapshot: PopulationSnapshot = catalog.get_population_snapshot(region.id)
	if reader != null:
		current_population = reader.get_region_population(region.id)
	if current_population == null:
		current_population = snapshot.total_population if snapshot != null else null
	if current_population != null:
		has_population = true
		population_text = format_population(current_population)
	if reader != null:
		if reader.has_method("get_infrastructure_index"):
			infrastructure_index = reader.get_infrastructure_index(region.id)
			has_infrastructure = infrastructure_index is int
		can_manage_investment = region.admin_level == 1 and has_infrastructure
		var economy: Dictionary = reader.get_region_economy(region.id)
		if economy.get("success", false) and economy.get("complete", false):
			economy_status = "Wartości modelowe"
			var employed_people: Variant = economy.get("employed_people")
			var available_workforce: Variant = economy.get("available_workforce_people")
			var employed_text := format_population(employed_people) \
				if employed_people is int and employed_people >= 0 else NO_DATA
			var employment_share_text := format_employment_share(
				employed_people, current_population, available_workforce)
			economy_text = "GOSPODARKA · WARTOŚCI MODELOWE\nPracujący: %s\nUdział pracujących: %s\nProduktywność: %s%%\nProdukcja dzienna: %s zł\nPodatki dzienne: %s zł\nNa inwestycje: %s zł" % [
				employed_text,
				employment_share_text,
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
				var component_keys := ["economic_incoming_people", "economic_outgoing_people",
					"economic_net_migration", "spontaneous_incoming_people",
					"spontaneous_outgoing_people", "spontaneous_net_migration"]
				var has_breakdown := true
				for key in component_keys:
					has_breakdown = has_breakdown and last_migration.get(key) is int
				if has_breakdown:
					var economic_in: int = last_migration.economic_incoming_people
					var economic_out: int = last_migration.economic_outgoing_people
					var economic_net: int = last_migration.economic_net_migration
					var spontaneous_in: int = last_migration.spontaneous_incoming_people
					var spontaneous_out: int = last_migration.spontaneous_outgoing_people
					var spontaneous_net: int = last_migration.spontaneous_net_migration
					migration_text = "MIGRACJE · Wartości modelowe\nEkonomiczna · napływ %s, odpływ %s, saldo %s\nSpontaniczna · napływ %s, odpływ %s, saldo %s\nRazem · Napływ: %s\nOdpływ: %s\nSaldo: %s" % [
						format_population(economic_in), "-" + format_population(economic_out) if economic_out > 0 else "0",
						format_population(economic_net), format_population(spontaneous_in),
						"-" + format_population(spontaneous_out) if spontaneous_out > 0 else "0",
						format_population(spontaneous_net), incoming_text, outgoing_text, net_text]
				else:
					migration_text = "MIGRACJE · Ostatni miesiąc\nNapływ: %s\nOdpływ: %s\nSaldo: %s\nBrak historycznego rozbicia na migrację ekonomiczną i spontaniczną." % [
						incoming_text, outgoing_text, net_text]
		else:
			demography_text = "DEMOGRAFIA\nBrak danych"
			migration_text = "MIGRACJE\nBrak danych"
		_set_investment_details(reader, region.id)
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
	elif snapshot.source_id.begins_with("WORLD_BANK-") and current_population == snapshot.total_population:
		population_status = "Szacunek roczny"
	elif snapshot.source_id.begins_with("EUROSTAT-") and current_population == snapshot.total_population:
		population_status = "Dane statystyczne"
	if reader != null and current_population != snapshot.total_population:
		population_status = "Stan symulacji"
		population_reference_date_text = ""
		population_source = ""


func _initialize_country(catalog: WorldCatalog, country: CountryDefinition,
		selected_region_id: String, reader) -> void:
	is_available = true
	region_id = selected_region_id
	country_id = country.id
	is_country_selection = true
	region_name = country.name
	country_name = country.name
	_set_territorial_control_details(catalog, country.id, reader)
	administrative_type = "Państwo · ADM0"
	source_code = country.source_code
	source_code_label = "Kod państwa"
	area_label = "Powierzchnia geometrii (dane ADM1)"
	if reader != null and reader.has_method("aggregate_population"):
		var aggregate: Dictionary = reader.aggregate_population(country.id)
		if aggregate.get("complete", false):
			current_population = int(aggregate.get("total_population", 0))
			population_text = format_population(current_population)
			has_population = true
			population_status = "Stan symulacji"
	else:
		var region_ids := catalog.get_region_ids_at_level(country.id, 1)
		var total := 0
		var complete := not region_ids.is_empty()
		for child_id in region_ids:
			var snapshot: PopulationSnapshot = catalog.get_population_snapshot(child_id)
			if snapshot == null:
				complete = false
				break
			total += snapshot.total_population
		if complete:
			current_population = total
			population_text = format_population(total)
			has_population = true
			population_status = "Suma dostępnych danych regionalnych"
	if population_status != "Stan symulacji":
		var national_snapshot: PopulationSnapshot = catalog.get_population_snapshot("ADM0-" + country.id)
		if national_snapshot != null:
			current_population = national_snapshot.total_population
			population_text = format_population(current_population)
			has_population = true
			population_reference_date = national_snapshot.reference_date
			population_reference_date_text = format_date(national_snapshot.reference_date)
			population_source = national_snapshot.source_name if not national_snapshot.source_name.is_empty() \
				else national_snapshot.source_id
			population_is_synthetic = national_snapshot.is_synthetic
			population_status = "Dane testowe" if national_snapshot.is_synthetic \
				else ("Szacunek roczny" if national_snapshot.source_id.begins_with("WORLD_BANK-") \
				else "Dane statystyczne")
		elif has_population:
			var region_ids := catalog.get_region_ids_at_level(country.id, 1)
			var first_snapshot: PopulationSnapshot = catalog.get_population_snapshot(region_ids[0]) \
				if not region_ids.is_empty() else null
			var all_match := first_snapshot != null
			for child_id in region_ids:
				var child_snapshot: PopulationSnapshot = catalog.get_population_snapshot(child_id)
				all_match = all_match and child_snapshot != null \
					and child_snapshot.reference_date == first_snapshot.reference_date \
					and child_snapshot.source_id == first_snapshot.source_id
			if all_match:
				population_reference_date = first_snapshot.reference_date
				population_reference_date_text = format_date(first_snapshot.reference_date)
				population_source = first_snapshot.source_name if not first_snapshot.source_name.is_empty() \
					else first_snapshot.source_id
				population_status = "Dane statystyczne"
			else:
				has_population = false
				current_population = null
				population_text = NO_DATA
	economy_text = "GOSPODARKA\nBrak zagregowanych danych dla poziomu państwa"
	demography_text = "DEMOGRAFIA\nBrak zagregowanych danych dla poziomu państwa"
	migration_text = "MIGRACJE\nBrak zagregowanych danych dla poziomu państwa"


func _set_territorial_control_details(catalog: WorldCatalog, area_id: String, reader) -> void:
	if reader == null or not reader.has_method("get_territorial_control"):
		return
	var control: Dictionary = reader.get_territorial_control(area_id)
	if not control.get("found", false):
		return
	has_territorial_control = true
	if control.get("is_mixed", false):
		var owner_mixed: bool = control.get("is_owner_mixed", true)
		var controller_mixed: bool = control.get("is_controller_mixed", true)
		var dispute_mixed: bool = control.get("is_dispute_mixed", false)
		var owner_id := str(control.get("owner_country_id", ""))
		var controller_id := str(control.get("controller_country_id", ""))
		var owner: CountryDefinition = catalog.get_country(owner_id)
		var controller: CountryDefinition = catalog.get_country(controller_id)
		owner_country_name = "Różni właściciele" if owner_mixed else (owner.name if owner != null else NO_DATA)
		controller_country_name = "Różni kontrolerzy" if controller_mixed \
			else (controller.name if controller != null else NO_DATA)
		var region_count := int(control.get("region_count", 0))
		var region_word := "regionów"
		if region_count == 1:
			region_word = "region"
		elif not [12, 13, 14].has(region_count % 100) and [2, 3, 4].has(region_count % 10):
			region_word = "regiony"
		var status_label := "Zróżnicowana kontrola"
		if dispute_mixed:
			status_label = "Zróżnicowana kontrola i spór" \
				if owner_mixed or controller_mixed else "Zróżnicowany status sporu"
		territorial_control_status = "%s (%d %s)" % [status_label, region_count, region_word]
		_set_control_history_details(catalog, area_id, reader)
		return
	var owner_id := str(control.get("owner_country_id", ""))
	var controller_id := str(control.get("controller_country_id", ""))
	var owner: CountryDefinition = catalog.get_country(owner_id)
	var controller: CountryDefinition = catalog.get_country(controller_id)
	owner_country_name = owner.name if owner != null else NO_DATA
	controller_country_name = controller.name if controller != null else NO_DATA
	var occupied := not owner_id.is_empty() and owner_id != controller_id
	var disputed: bool = control.get("is_disputed", false)
	if disputed and occupied:
		territorial_control_status = "Sporny · okupowany"
	elif disputed:
		territorial_control_status = "Sporny"
	elif occupied:
		territorial_control_status = "Okupowany"
	else:
		territorial_control_status = "Kontrola właściciela"
	_set_control_history_details(catalog, area_id, reader)


func _set_control_history_details(catalog: WorldCatalog, area_id: String, reader) -> void:
	if reader.has_method("get_control_change_history"):
		var history: Array[Dictionary] = reader.get_control_change_history(area_id)
		if not history.is_empty():
			var latest: Dictionary = history.back()
			var previous: Dictionary = latest.get("previous_control", {})
			var previous_owner: CountryDefinition = catalog.get_country(
				str(previous.get("owner_country_id", "")))
			var previous_controller: CountryDefinition = catalog.get_country(
				str(previous.get("controller_country_id", "")))
			var previous_owner_name := previous_owner.name if previous_owner != null else NO_DATA
			var previous_controller_name := previous_controller.name if previous_controller != null else NO_DATA
			var previous_dispute := " · spór" if previous.get("is_disputed", false) else ""
			var change_region_id := str(latest.get("region_id", ""))
			var change_region: RegionDefinition = catalog.get_region(change_region_id)
			var change_region_name := GeographicNameResolver.region_name(change_region) \
				if change_region != null else change_region_id
			var change_region_suffix := " · " + change_region_name if area_id != change_region_id else ""
			territorial_control_history_text = "Ostatnia zmiana%s: %s · %s\nPoprzednio: właściciel %s, kontroler %s%s" % [
				change_region_suffix, format_date(str(latest.get("date", ""))), str(latest.get("reason_id", "")),
				previous_owner_name, previous_controller_name, previous_dispute]
		else:
			territorial_control_history_text = "Zmian kontroli jeszcze nie zapisano."


func _set_investment_details(reader, selected_region_id: String) -> void:
	if reader.has_method("get_latest_investment_completion_report"):
		var report: Dictionary = reader.get_latest_investment_completion_report(selected_region_id)
		if not report.is_empty():
			latest_investment_report = report.duplicate(true)
			investment_history_text = _investment_report_text(report)
	if not reader.has_method("get_active_investment"):
		return
	var order: Dictionary = reader.get_active_investment(selected_region_id)
	if order.is_empty():
		return
	var end_date := format_date(str(order.get("end_date", "")))
	var days_remaining := maxi(0, int(order.get("duration_days", 0)) - int(order.get("completed_days", 0)))
	var scale := EffectPresentation.scale_name(str(order.get("investment_scale", "")))
	var project_type := EffectPresentation.project_type_name(str(order.get("investment_type_id", "TRANSPORT")))
	var deadline_text := "do %s" % end_date if not end_date.is_empty() else "bez daty zakończenia"
	investment_summary_text = "Aktywna inwestycja: %s · %s · %s · pozostało %d dni" % [
		project_type, scale, deadline_text, days_remaining]


func _investment_report_text(report: Dictionary) -> String:
	var completion_date := format_date(str(report.get("completion_date", "")))
	var type_id: String = str(report.get("investment_type_id", "TRANSPORT"))
	var infrastructure_before := int(report.get("infrastructure_before", 0))
	var infrastructure_after := int(report.get("infrastructure_after", 0))
	var infrastructure_delta := infrastructure_after - infrastructure_before
	var infrastructure_change := ("+" if infrastructure_delta > 0 else "") + format_population(infrastructure_delta)
	var type_name: String = {"TRANSPORT": "Transport", "ECONOMIC_SITE": "Teren inwestycyjny",
		"HOUSING": "Mieszkania"}.get(type_id, "Inwestycja")
	var lines: Array[String] = ["Ukończono: %s" % completion_date, "Projekt: %s" % type_name,
		"Koszt budowy: %s zł" % format_population(int(report.get("cost_pln", 0)))]
	if type_id == "TRANSPORT":
		lines.append("Infrastruktura: %d → %d (%s pkt indeksu)" % [
			infrastructure_before, infrastructure_after, infrastructure_change])
		lines.append("Utrzymanie publiczne: %s → %s zł/dzień" % [
			format_population(int(report.get("maintenance_cost_before_pln", 0))),
			format_population(int(report.get("maintenance_cost_after_pln", 0)))])
	elif type_id == "ECONOMIC_SITE":
		var bonus_before: int = int(report.get("employment_bonus_before_bps", 0))
		var bonus_after: int = int(report.get("employment_bonus_after_bps", bonus_before))
		lines.append("Bonus zatrudnienia: %d → %d pb" % [bonus_before, bonus_after])
	elif type_id == "HOUSING":
		var housing_before: Variant = report.get("housing_capacity_before_people")
		var housing_after: Variant = report.get("housing_capacity_after_people")
		if housing_before is int and housing_after is int:
			lines.append("Pojemność mieszkaniowa: %s → %s miejsc dla mieszkańców" % [
				format_population(housing_before), format_population(housing_after)])
		else:
			lines.append("Pojemność mieszkaniowa: Brak danych")
	if report.get("attractiveness_before") is int and report.get("attractiveness_after") is int:
		lines.append("Atrakcyjność: %d → %d/100" % [
			int(report.attractiveness_before), int(report.attractiveness_after)])
	var economy_before: Variant = report.get("economy_before", {})
	var economy_after: Variant = report.get("economy_after", {})
	var economy_keys := ["daily_production_pln", "daily_tax_revenue_pln", "daily_investment_contribution_pln"]
	if economy_before is Dictionary and economy_after is Dictionary \
			and economy_before.has_all(economy_keys) and economy_after.has_all(economy_keys):
		if economy_before.get("employed_people") is int and economy_after.get("employed_people") is int:
			lines.append("Pracujący modelowo: %s → %s osób" % [
				format_population(economy_before.employed_people),
				format_population(economy_after.employed_people)])
		lines.append("Produkcja: %s zł/dzień" % _signed_delta(economy_after.daily_production_pln - economy_before.daily_production_pln))
		lines.append("Podatki: %s zł/dzień" % _signed_delta(economy_after.daily_tax_revenue_pln - economy_before.daily_tax_revenue_pln))
		lines.append("Na inwestycje: %s zł/dzień" % _signed_delta(economy_after.daily_investment_contribution_pln - economy_before.daily_investment_contribution_pln))
	else:
		lines.append("Brak danych do porównania ekonomii.")
	return "\n".join(lines)


func _signed_delta(value: int) -> String:
	var formatted := format_population(value)
	return "+" + formatted if value > 0 else formatted


func set_derived_statistics(catalog: WorldCatalog, area_m2: float, country_summary: Dictionary,
		area_matches_population := true) -> void:
	var area_km2 := area_m2 / 1_000_000.0
	if area_km2 > 0.0 and is_finite(area_km2):
		area_text = "%s km²" % format_decimal(area_km2, 1)
		if area_matches_population and current_population != null:
			density_text = "%s os./km²" % format_decimal(current_population / area_km2, 1)
	var region = catalog.get_region(region_id)
	if current_population != null and region != null and region.admin_level == 1 \
			and country_summary.get("is_complete", false):
		var total: int = country_summary.total_population
		if total > 0:
			population_share = "%s%%" % format_decimal(100.0 * current_population / total, 2)


static func format_decimal(value: float, decimals: int) -> String:
	var parts := ("%.*f" % [decimals, value]).split(".")
	return format_population(int(parts[0])) + "," + parts[1]


static func format_employment_share(employed_people: Variant, population_people: Variant,
		available_workforce_people: Variant = null) -> String:
	if not employed_people is int or employed_people < 0 \
			or not population_people is int or population_people <= 0 \
			or employed_people > population_people:
		return NO_DATA
	if available_workforce_people != null and (not available_workforce_people is int \
			or available_workforce_people < 0 or available_workforce_people > population_people \
			or employed_people > available_workforce_people):
		return NO_DATA
	return "%s%%" % format_decimal(
		100.0 * float(employed_people) / float(population_people), 2)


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
