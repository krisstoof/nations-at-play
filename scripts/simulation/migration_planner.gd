extends RefCounted

const Config = preload("res://scripts/simulation/migration_config.gd")
const Attractiveness = preload("res://scripts/simulation/regional_attractiveness_calculator.gd")
const MAX_INT: int = 9223372036854775807


## Pure deterministic planner over a common pre-migration snapshot.
static func plan(snapshots: Array[Dictionary], config: Dictionary,
		elapsed_days: int, calendar_days: int) -> Dictionary:
	if not Config.is_valid(config) or elapsed_days < 1 or calendar_days < elapsed_days:
		return _failure("invalid_input")
	var ids: Array[String] = []
	var known_ids: Array[String] = []
	var unknown_ids: Array[String] = []
	var by_id := {}
	for snapshot in snapshots:
		var id: Variant = snapshot.get("region_id")
		if not id is String or id.is_empty() or by_id.has(id):
			return _failure("invalid_snapshot")
		var country_id: Variant = snapshot.get("country_id")
		var population_known: Variant = snapshot.get("population_known", false)
		var infrastructure_index: Variant = snapshot.get("infrastructure_index")
		if not country_id is String or country_id.is_empty() or not population_known is bool \
				or not infrastructure_index is int or infrastructure_index < 0 or infrastructure_index > 100:
			return _failure("invalid_snapshot")
		if not population_known:
			by_id[id] = snapshot.duplicate(true)
			ids.append(id)
			unknown_ids.append(id)
			continue
		var population: Variant = snapshot.get("population")
		var housing: Variant = snapshot.get("housing_capacity_people")
		var infra: Variant = infrastructure_index
		if not population is int or population < 0 or not housing is int or housing < 0 \
				or not infra is int or infra < 0 or infra > 100:
			return _failure("invalid_snapshot")
		var workforce_known: Variant = snapshot.get("workforce_known", false)
		var workforce_capacity: Variant = snapshot.get("workforce_capacity", 0)
		var reserved_workforce: Variant = snapshot.get("reserved_workforce", 0)
		if not workforce_known is bool or not workforce_capacity is int or not reserved_workforce is int \
				or reserved_workforce < 0 or workforce_capacity < reserved_workforce \
				or workforce_capacity > population or (not workforce_known and workforce_capacity != 0):
			return _failure("invalid_workforce")
		var attraction := Attractiveness.calculate(infra)
		if not attraction.success:
			return _failure(attraction.error)
		var entry: Dictionary = snapshot.duplicate(true)
		entry["attractiveness_score"] = attraction.attractiveness_score
		entry["available_housing_people"] = maxi(0, housing - population)
		by_id[id] = entry
		ids.append(id)
		known_ids.append(id)
	ids.sort()
	known_ids.sort()
	var outgoing_diagnostics := {}
	var eligible_incoming_source_counts := {}
	var potential_incoming_source_counts := {}
	for id in known_ids:
		outgoing_diagnostics[id] = {"eligible_destination_count": 0,
			"potential_outflow_before_reserve_people": 0, "potential_outflow_people": 0}
		eligible_incoming_source_counts[id] = 0
		potential_incoming_source_counts[id] = 0

	var proposals: Array[Dictionary] = []
	for source_id in known_ids:
		var source: Dictionary = by_id[source_id]
		var population: int = source.population
		if population == 0:
			continue
		var targets: Array[Dictionary] = []
		var max_difference := 0
		for target_id in known_ids:
			if target_id == source_id:
				continue
			var target: Dictionary = by_id[target_id]
			if target.country_id != source.country_id or target.available_housing_people <= 0 \
					or target.workforce_known != source.workforce_known:
				continue
			var difference: int = target.attractiveness_score - source.attractiveness_score
			if difference < config.minimum_attractiveness_difference:
				continue
			max_difference = maxi(max_difference, difference)
			targets.append({"region_id": target_id, "difference": difference,
				"capacity": target.available_housing_people})
		if targets.is_empty():
			continue
		var source_diagnostics: Dictionary = outgoing_diagnostics[source_id]
		source_diagnostics["eligible_destination_count"] = targets.size()
		for target in targets:
			eligible_incoming_source_counts[target.region_id] += 1
		var raw_rate: int = max_difference * config.migration_bps_per_attractiveness_point
		var rate: int = mini(config.max_monthly_outflow_bps, raw_rate)
		rate = rate * elapsed_days / calendar_days
		var potential_before_reserve: int = (population / Config.BASIS_POINTS) * rate \
			+ (population % Config.BASIS_POINTS) * rate / Config.BASIS_POINTS
		var potential: int = potential_before_reserve
		if source.workforce_known:
			potential = mini(potential, population - source.reserved_workforce)
		source_diagnostics["potential_outflow_before_reserve_people"] = potential_before_reserve
		source_diagnostics["potential_outflow_people"] = potential
		if potential <= 0:
			continue
		for target in targets:
			potential_incoming_source_counts[target.region_id] += 1
		var weight_entries: Array[Dictionary] = []
		for target in targets:
			var weighted_capacity: int = mini(target.capacity, potential)
			var weighted := _checked_multiply(weighted_capacity, target.difference)
			if not weighted.success:
				return _failure("overflow")
			if weighted.value > 0:
				weight_entries.append({"key": target.region_id, "weight": weighted.value})
		var allocated := allocate_largest_remainder(potential, weight_entries)
		if not allocated.success:
			return allocated
		for target_id in allocated.allocations:
			var count: int = allocated.allocations[target_id]
			if count > 0:
				proposals.append({"source_id": source_id, "target_id": target_id, "people": count})

	# Multiple sources share each target's fixed capacity proportionally.
	var demand_by_target := {}
	var proposals_by_target := {}
	for proposal in proposals:
		var destination: String = proposal.target_id
		var sum := _checked_add(demand_by_target.get(destination, 0), proposal.people)
		if not sum.success:
			return _failure("overflow")
		demand_by_target[destination] = sum.value
		if not proposals_by_target.has(destination):
			proposals_by_target[destination] = []
		proposals_by_target[destination].append(proposal)
	var flows: Array[Dictionary] = []
	for target_id in demand_by_target:
		var demand: int = demand_by_target[target_id]
		var capacity: int = by_id[target_id].available_housing_people
		var target_proposals: Array = proposals_by_target[target_id]
		if demand <= capacity:
			for proposal in target_proposals:
				flows.append(proposal.duplicate(true))
			continue
		var competing: Array[Dictionary] = []
		for proposal in target_proposals:
			competing.append({"key": proposal.source_id, "weight": proposal.people})
		var distribution := allocate_largest_remainder(capacity, competing)
		if not distribution.success:
			return distribution
		for proposal in target_proposals:
			var accepted: int = distribution.allocations.get(proposal.source_id, 0)
			if accepted > 0:
				flows.append({"source_id": proposal.source_id,
					"target_id": target_id, "people": accepted})

	flows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.source_id == b.source_id:
			return a.target_id < b.target_id
		return a.source_id < b.source_id)
	return _summarize(ids, known_ids, unknown_ids, by_id, flows, outgoing_diagnostics,
		eligible_incoming_source_counts, potential_incoming_source_counts)


static func _summarize(ids: Array[String], known_ids: Array[String], unknown_ids: Array[String],
		by_id: Dictionary, flows: Array[Dictionary], outgoing_diagnostics: Dictionary,
		eligible_incoming_source_counts: Dictionary,
		potential_incoming_source_counts: Dictionary) -> Dictionary:
	var regional := {}
	var total_population := 0
	var known_regions := 0
	for id in known_ids:
		var record: Dictionary = by_id[id]
		var pop_sum := _checked_add(total_population, record.population)
		if not pop_sum.success:
			return _failure("overflow")
		total_population = pop_sum.value
		known_regions += 1
		var diagnostics: Dictionary = outgoing_diagnostics.get(id, {})
		regional[id] = {"region_id": id, "opening_population": record.population,
			"incoming_people": 0, "outgoing_people": 0, "net_migration": 0,
			"closing_population": record.population,
			"housing_capacity_people": record.housing_capacity_people,
			"opening_available_housing_people": record.available_housing_people,
			"available_housing_people": record.available_housing_people,
			"attractiveness_score": record.attractiveness_score, "data_complete": true,
			"eligible_destination_count": diagnostics.get("eligible_destination_count", 0),
			"potential_outflow_before_reserve_people": diagnostics.get(
				"potential_outflow_before_reserve_people", 0),
			"potential_outflow_people": diagnostics.get("potential_outflow_people", 0),
			"eligible_incoming_source_count": eligible_incoming_source_counts.get(id, 0),
			"potential_incoming_source_count": potential_incoming_source_counts.get(id, 0),
			"workforce_capacity_delta": 0}
	for id in unknown_ids:
		var record: Dictionary = by_id[id]
		regional[id] = {"region_id": id, "opening_population": null,
			"incoming_people": 0, "outgoing_people": 0, "net_migration": null,
			"closing_population": null, "housing_capacity_people": record.get("housing_capacity_people"),
			"opening_available_housing_people": null, "available_housing_people": null,
			"attractiveness_score": record.get("infrastructure_index"), "data_complete": false,
			"eligible_destination_count": null, "potential_outflow_before_reserve_people": null,
			"potential_outflow_people": null, "eligible_incoming_source_count": null,
			"potential_incoming_source_count": null,
			"workforce_capacity_delta": 0}
	for flow in flows:
		var source: Dictionary = regional[flow.source_id]
		var target: Dictionary = regional[flow.target_id]
		var out_sum := _checked_add(source.outgoing_people, flow.people)
		var in_sum := _checked_add(target.incoming_people, flow.people)
		if not out_sum.success or not in_sum.success:
			return _failure("overflow")
		source.outgoing_people = out_sum.value
		target.incoming_people = in_sum.value
	for id in ids:
		var row: Dictionary = regional[id]
		if not row.data_complete:
			continue
		row.net_migration = row.incoming_people - row.outgoing_people
		var closing := _checked_add(row.opening_population, row.net_migration)
		if not closing.success or closing.value < 0:
			return _failure("overflow")
		row.closing_population = closing.value
		row.available_housing_people = maxi(0, row.housing_capacity_people - row.closing_population)
	var total_migrants := 0
	var total_incoming := 0
	var total_outgoing := 0
	var total_closing := 0
	var country := ""
	for flow in flows:
		var migrated := _checked_add(total_migrants, flow.people)
		if not migrated.success:
			return _failure("overflow")
		total_migrants = migrated.value
	for id in ids:
		country = by_id[id].get("country_id", country)
		var incoming_sum := _checked_add(total_incoming, regional[id].incoming_people)
		var outgoing_sum := _checked_add(total_outgoing, regional[id].outgoing_people)
		if not incoming_sum.success or not outgoing_sum.success:
			return _failure("overflow")
		total_incoming = incoming_sum.value
		total_outgoing = outgoing_sum.value
		if regional[id].closing_population != null:
			var closing_sum := _checked_add(total_closing, regional[id].closing_population)
			if not closing_sum.success:
				return _failure("overflow")
			total_closing = closing_sum.value
	var unknown_regions := unknown_ids.size()
	var summary := {"year": 0, "month": 0, "country_id": country,
		"opening_population": total_population, "closing_population": total_closing,
		"total_internal_migrants": total_migrants, "total_incoming_people": total_incoming,
		"total_outgoing_people": total_outgoing, "net_migration": total_closing - total_population,
		"known_regions": known_regions, "unknown_regions": unknown_regions,
		"data_complete": unknown_regions == 0, "flows": flows.duplicate(true)}
	return {"success": true, "flows": flows, "regions": regional,
		"country": summary, "opening_population": total_population,
		"closing_population": total_closing, "total_migrants": total_migrants}


## Describes only the retained closed-month data. Current construction is returned separately.
static func explain_region(month_summary: Dictionary, region_id: String,
		has_active_investment: bool = false) -> Dictionary:
	var result := {"status": "no_closed_month", "period_label": "",
		"message": "Brak zamkniętego miesiąca. Nie ma jeszcze danych o rzeczywistych przepływach.",
		"current_note": ""}
	if has_active_investment:
		result["current_note"] = "Obecnie trwa inwestycja. Wpływ infrastruktury na atrakcyjność nastąpi po ukończeniu."
	if month_summary.is_empty():
		return result
	var migration: Variant = month_summary.get("migration")
	if not migration is Dictionary or not migration.get("regions") is Dictionary:
		result["status"] = "missing_migration_data"
		result["message"] = "Ostatni zamknięty miesiąc nie zawiera danych o migracji."
		return result
	var regions: Dictionary = migration.regions
	var row: Variant = regions.get(region_id)
	if not row is Dictionary:
		result["status"] = "missing_region_data"
		result["message"] = "Ostatni zamknięty miesiąc nie zawiera danych migracji tego regionu."
		return result
	var country: Variant = migration.get("country", {})
	if not country is Dictionary:
		country = {}
	var period_label := _migration_period_label(month_summary, country)
	result["period_label"] = period_label
	var heading := "Migracje %s" % period_label if not period_label.is_empty() \
		else "Migracje w ostatnim zamkniętym miesiącu"
	if not row.get("data_complete", false) or not row.get("opening_population") is int \
			or not row.get("incoming_people") is int or not row.get("outgoing_people") is int \
			or not row.get("net_migration") is int:
		result["status"] = "missing_region_data"
		result["message"] = "%s: brak kompletnych danych ludności lub przepływów w tym regionie." % heading
		return result
	var incoming: int = row.incoming_people
	var outgoing: int = row.outgoing_people
	var net: int = row.net_migration
	var opening_population: int = row.opening_population
	if incoming > 0 or outgoing > 0:
		if net == 0:
			result["status"] = "zero_net_with_flows"
			result["message"] = "%s: saldo 0 mimo przepływów — napływ %d, odpływ %d osób." \
				% [heading, incoming, outgoing]
		else:
			result["status"] = "flows"
			result["message"] = "%s: napływ %d, odpływ %d, saldo %d osób." \
				% [heading, incoming, outgoing, net]
		return result

	var details := ["napływ 0, odpływ 0, saldo 0 osób"]
	result["status"] = "zero_flows"
	if opening_population == 0:
		details.append("region nie miał mieszkańców mogących się przemieścić")
	var country_complete: Variant = country.get("data_complete", false)
	if not country_complete is bool or not country_complete:
		result["status"] = "incomplete_country_data"
		details.append("raport krajowy jest niekompletny, więc przyczyny nie można rozstrzygnąć")
	else:
		var country_migrants: Variant = country.get("total_internal_migrants", 0)
		if country_migrants is int and country_migrants > 0:
			details.append("w innych regionach odnotowano %d migracji" % country_migrants)
		var diagnostics_complete: bool = row.has_all(["opening_available_housing_people",
			"eligible_destination_count", "potential_outflow_before_reserve_people",
			"potential_outflow_people", "eligible_incoming_source_count",
			"potential_incoming_source_count"])
		if not diagnostics_complete:
			result["status"] = "missing_diagnostic_data"
			details.append("zapis okresu nie zawiera szczegółów pozwalających ustalić ograniczenie")
		else:
			var available_at_open: Variant = row.opening_available_housing_people
			var eligible_destinations: Variant = row.eligible_destination_count
			var potential_before_reserve: Variant = row.potential_outflow_before_reserve_people
			var potential_outflow: Variant = row.potential_outflow_people
			var eligible_incoming_sources: Variant = row.eligible_incoming_source_count
			var potential_incoming_sources: Variant = row.potential_incoming_source_count
			if not available_at_open is int or not eligible_destinations is int \
					or not potential_before_reserve is int or not potential_outflow is int \
					or not eligible_incoming_sources is int or not potential_incoming_sources is int:
				result["status"] = "missing_diagnostic_data"
				details.append("zapis okresu nie zawiera szczegółów pozwalających ustalić ograniczenie")
			else:
				var attraction: Variant = row.get("attractiveness_score")
				if available_at_open <= 0:
					details.append("region nie miał wolnych miejsc na początku okresu")
				elif eligible_incoming_sources == 0:
					details.append("żaden region nie mógł wysłać mieszkańców do tego celu")
				elif potential_incoming_sources == 0:
					details.append("kandydaci nie mieli dodatniego odpływu po limicie miesiąca i rezerwie pracujących")
				if eligible_destinations == 0 and opening_population > 0:
					var higher_count := 0
					var higher_with_capacity := 0
					if attraction is int:
						for other_id in regions:
							if other_id == region_id:
								continue
							var other: Variant = regions[other_id]
							if not other is Dictionary or not other.get("data_complete", false) \
									or not other.get("attractiveness_score") is int \
									or not other.get("opening_available_housing_people") is int:
								continue
							if other.attractiveness_score <= attraction:
								continue
							higher_count += 1
							if other.opening_available_housing_people > 0:
								higher_with_capacity += 1
					if higher_count == 0:
						details.append("nie było atrakcyjniejszego regionu dla odpływu")
					elif higher_with_capacity == 0:
						details.append("atrakcyjniejsze regiony nie miały wolnych miejsc")
					else:
						details.append("warunek odpływu był ograniczony inaczej niż atrakcyjnością i pojemnością")
				elif opening_population > 0 and potential_outflow == 0:
					if potential_before_reserve > 0:
						details.append("potencjalny odpływ zatrzymała rezerwa pracujących")
					else:
						details.append("miesięczny limit i zaokrąglenie dały 0 potencjalnego odpływu")
				else:
					details.append("raport nie wskazuje, dlaczego dodatni potencjał nie dał przepływu")
				if available_at_open > 0:
					details.append("wolne miejsca na początku okresu: %d" % available_at_open)
				if attraction is int:
					details.append("atrakcyjność w okresie: %d/100" % attraction)
	result["message"] = "%s: %s." % [heading, "; ".join(details)]
	return result


static func _migration_period_label(month_summary: Dictionary, country: Dictionary) -> String:
	var start_date: Variant = month_summary.get("period_start_date")
	var end_date: Variant = month_summary.get("end_date")
	if start_date is String and end_date is String and not start_date.is_empty() and not end_date.is_empty():
		return "%s–%s" % [_format_migration_date(start_date), _format_migration_date(end_date)]
	var year: Variant = country.get("year")
	var month: Variant = country.get("month")
	if year is int and month is int and month >= 1 and month <= 12:
		return "%02d.%04d" % [month, year]
	return ""


static func _format_migration_date(date: String) -> String:
	if date.length() == 10 and date.substr(4, 1) == "-" and date.substr(7, 1) == "-":
		return "%s.%s.%s" % [date.substr(8, 2), date.substr(5, 2), date.substr(0, 4)]
	return date


static func allocate_largest_remainder(amount: int, entries: Array[Dictionary]) -> Dictionary:
	var result := {"success": true, "allocations": {}}
	if amount <= 0 or entries.is_empty():
		return result
	var sorted := entries.duplicate(true)
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.key < b.key)
	var total_weight := 0
	for entry in sorted:
		var sum := _checked_add(total_weight, entry.weight)
		if not sum.success:
			return _failure("overflow")
		total_weight = sum.value
	if total_weight <= 0:
		return result
	var used := 0
	var remainders: Array[Dictionary] = []
	for entry in sorted:
		var product := _checked_multiply(amount, entry.weight)
		if not product.success:
			return _failure("overflow")
		var whole: int = product.value / total_weight
		result.allocations[entry.key] = whole
		used += whole
		remainders.append({"key": entry.key, "remainder": product.value % total_weight})
	remainders.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.remainder == b.remainder:
			return a.key < b.key
		return a.remainder > b.remainder)
	var left := amount - used
	for i in mini(left, remainders.size()):
		result.allocations[remainders[i].key] += 1
	return result


static func _checked_add(a: int, b: int) -> Dictionary:
	if b > 0 and a > MAX_INT - b:
		return {"success": false, "value": 0}
	if b < 0 and a < -MAX_INT - 1 - b:
		return {"success": false, "value": 0}
	return {"success": true, "value": a + b}


static func _checked_multiply(a: int, b: int) -> Dictionary:
	if a < 0 or b < 0 or (a > 0 and b > MAX_INT / a):
		return {"success": false, "value": 0}
	return {"success": true, "value": a * b}


static func _failure(reason: String) -> Dictionary:
	return {"success": false, "error": reason}
