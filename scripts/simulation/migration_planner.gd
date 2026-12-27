extends RefCounted

const Config = preload("res://scripts/simulation/migration_config.gd")
const Attractiveness = preload("res://scripts/simulation/regional_attractiveness_calculator.gd")
const MAX_INT: int = 9223372036854775807
const REPORT_SCHEMA_VERSION: int = 2
const SPONTANEOUS_TARGET_SAMPLE_SIZE: int = 8


## Pure deterministic planner over a common pre-migration snapshot.
static func plan(snapshots: Array[Dictionary], config: Dictionary,
		elapsed_days: int, calendar_days: int, scenario_id: String = "",
		period_key: String = "0000-00") -> Dictionary:
	var normalized_config: Dictionary = Config.normalize(config)
	if normalized_config.is_empty() or elapsed_days < 1 or calendar_days < elapsed_days \
			or period_key.is_empty():
		return _failure("invalid_input")
	config = normalized_config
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
		var employment_bonus_bps: Variant = snapshot.get("employment_bonus_bps", 0)
		if not country_id is String or country_id.is_empty() or not population_known is bool \
				or not infrastructure_index is int or infrastructure_index < 0 or infrastructure_index > 100 \
				or not employment_bonus_bps is int or employment_bonus_bps < 0 \
				or employment_bonus_bps > 1_000:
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
		var attraction := Attractiveness.calculate(infra, employment_bonus_bps)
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
	var spontaneous_incoming_source_counts := {}
	var spontaneous_potential_incoming_source_counts := {}
	var spontaneous_sampled_incoming_source_counts := {}
	for id in known_ids:
		outgoing_diagnostics[id] = {"eligible_destination_count": 0,
			"potential_outflow_before_reserve_people": 0, "potential_outflow_people": 0,
			"spontaneous_rate_bps": _spontaneous_rate_bps(id, scenario_id, period_key, config),
			"spontaneous_potential_outflow_people": 0,
			"spontaneous_remaining_outflow_capacity_people": 0,
			"spontaneous_eligible_destination_count": 0,
			"spontaneous_compatible_destination_count": 0,
			"spontaneous_available_destination_capacity_people": 0}
		eligible_incoming_source_counts[id] = 0
		potential_incoming_source_counts[id] = 0
		spontaneous_incoming_source_counts[id] = 0
		spontaneous_potential_incoming_source_counts[id] = 0
		spontaneous_sampled_incoming_source_counts[id] = 0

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

	var economic_allocation := _allocate_target_proposals(proposals, by_id)
	if not economic_allocation.success:
		return economic_allocation
	var economic_flows: Array[Dictionary] = economic_allocation.flows
	var economic_outgoing_by_source := {}
	var economic_incoming_by_target := {}
	for flow in economic_flows:
		flow["economic_people"] = flow.people
		flow["spontaneous_people"] = 0
		var source_sum := _checked_add(economic_outgoing_by_source.get(flow.source_id, 0), flow.people)
		var target_sum := _checked_add(economic_incoming_by_target.get(flow.target_id, 0), flow.people)
		if not source_sum.success or not target_sum.success:
			return _failure("overflow")
		economic_outgoing_by_source[flow.source_id] = source_sum.value
		economic_incoming_by_target[flow.target_id] = target_sum.value

	var spontaneous_capacity_by_target := {}
	for target_id in known_ids:
		var target: Dictionary = by_id[target_id]
		spontaneous_capacity_by_target[target_id] = maxi(0,
			target.available_housing_people - economic_incoming_by_target.get(target_id, 0))
		var target_diagnostics: Dictionary = outgoing_diagnostics[target_id]
		target_diagnostics["spontaneous_available_destination_capacity_people"] = \
			spontaneous_capacity_by_target[target_id]

	var spontaneous_target_groups := {}
	var spontaneous_compatible_region_groups := {}
	var spontaneous_target_indices := {}
	var positive_source_counts_by_group := {}
	for region_id in known_ids:
		var region: Dictionary = by_id[region_id]
		var group_key := _spontaneous_group_key(region.country_id, region.workforce_known)
		if not spontaneous_compatible_region_groups.has(group_key):
			spontaneous_compatible_region_groups[group_key] = []
		var compatible_regions: Array = spontaneous_compatible_region_groups[group_key]
		compatible_regions.append(region_id)
		if region.population > 0:
			positive_source_counts_by_group[group_key] = \
				positive_source_counts_by_group.get(group_key, 0) + 1
		if spontaneous_capacity_by_target[region_id] <= 0:
			continue
		if not spontaneous_target_groups.has(group_key):
			spontaneous_target_groups[group_key] = []
		var group_targets: Array = spontaneous_target_groups[group_key]
		spontaneous_target_indices[region_id] = group_targets.size()
		group_targets.append(region_id)
		spontaneous_target_groups[group_key] = group_targets

	var spontaneous_potential_by_source := {}
	var positive_potential_source_counts_by_group := {}
	for source_id in known_ids:
		var source: Dictionary = by_id[source_id]
		var source_diagnostics: Dictionary = outgoing_diagnostics[source_id]
		var group_key := _spontaneous_group_key(source.country_id, source.workforce_known)
		var compatible_region_count: int = spontaneous_compatible_region_groups.get(group_key, []).size()
		source_diagnostics["spontaneous_compatible_destination_count"] = \
			maxi(compatible_region_count - 1, 0)
		if source.population == 0:
			continue
		var target_ids: Array = spontaneous_target_groups.get(group_key, [])
		var source_has_open_capacity := spontaneous_target_indices.has(source_id)
		var eligible_destination_count: int = target_ids.size() - (1 if source_has_open_capacity else 0)
		source_diagnostics["spontaneous_eligible_destination_count"] = eligible_destination_count
		if eligible_destination_count <= 0:
			continue
		var raw_rate: int = source_diagnostics.spontaneous_rate_bps
		var rate: int = raw_rate * elapsed_days / calendar_days
		var spontaneous_potential := _basis_points_amount(source.population, rate)
		if not spontaneous_potential.success:
			return _failure("overflow")
		var maximum_rate: int = config.max_monthly_outflow_bps * elapsed_days / calendar_days
		var source_limit := _basis_points_amount(source.population, maximum_rate)
		if not source_limit.success:
			return _failure("overflow")
		var movable_population: int = source.population
		if source.workforce_known:
			movable_population -= source.reserved_workforce
		var total_source_limit: int = mini(source_limit.value, movable_population)
		var remaining_source_capacity: int = maxi(0,
			total_source_limit - economic_outgoing_by_source.get(source_id, 0))
		var potential: int = mini(spontaneous_potential.value, remaining_source_capacity)
		source_diagnostics["spontaneous_potential_outflow_people"] = potential
		source_diagnostics["spontaneous_remaining_outflow_capacity_people"] = remaining_source_capacity
		spontaneous_potential_by_source[source_id] = potential
		if potential > 0:
			positive_potential_source_counts_by_group[group_key] = \
				positive_potential_source_counts_by_group.get(group_key, 0) + 1
	for target_id in known_ids:
		var target: Dictionary = by_id[target_id]
		if spontaneous_capacity_by_target[target_id] <= 0:
			continue
		var group_key := _spontaneous_group_key(target.country_id, target.workforce_known)
		var source_is_positive: bool = target.population > 0
		var source_is_potential: bool = spontaneous_potential_by_source.get(target_id, 0) > 0
		spontaneous_incoming_source_counts[target_id] = maxi(0,
			positive_source_counts_by_group.get(group_key, 0) - (1 if source_is_positive else 0))
		spontaneous_potential_incoming_source_counts[target_id] = maxi(0,
			positive_potential_source_counts_by_group.get(group_key, 0) - (1 if source_is_potential else 0))

	var spontaneous_proposals: Array[Dictionary] = []
	for source_id in known_ids:
		var potential: int = spontaneous_potential_by_source.get(source_id, 0)
		if potential <= 0:
			continue
		var source: Dictionary = by_id[source_id]
		var group_key := _spontaneous_group_key(source.country_id, source.workforce_known)
		var target_ids: Array = spontaneous_target_groups[group_key]
		var eligible_destination_count: int = outgoing_diagnostics[source_id].spontaneous_eligible_destination_count
		var source_target_index: int = spontaneous_target_indices.get(source_id, -1)
		var target_sample_count: int = mini(SPONTANEOUS_TARGET_SAMPLE_SIZE, eligible_destination_count)
		var chosen_targets := {}
		var weight_entries: Array[Dictionary] = []
		for sample_index in target_sample_count:
			var selection_slot: int = _stable_hash(["spontaneous-target-sample-v1", scenario_id,
				period_key, source_id, sample_index]) % eligible_destination_count
			var target_index: int = selection_slot
			if source_target_index >= 0 and target_index >= source_target_index:
				target_index += 1
			var target_id: String = target_ids[target_index]
			while chosen_targets.has(target_id):
				selection_slot = (selection_slot + 1) % eligible_destination_count
				target_index = selection_slot
				if source_target_index >= 0 and target_index >= source_target_index:
					target_index += 1
				target_id = target_ids[target_index]
			chosen_targets[target_id] = true
			spontaneous_sampled_incoming_source_counts[target_id] += 1
			var weighted_capacity: int = mini(spontaneous_capacity_by_target[target_id], potential)
			var jitter: int = 500 + _stable_hash(["spontaneous-target-v1", scenario_id,
				period_key, source_id, target_id]) % 501
			var weight: int = (weighted_capacity / 1000) * jitter \
				+ (weighted_capacity % 1000) * jitter / 1000
			weight_entries.append({"key": target_id, "weight": maxi(1, weight)})
		var allocation := allocate_largest_remainder(potential, weight_entries)
		if not allocation.success:
			return allocation
		for target_id in allocation.allocations:
			var count: int = allocation.allocations[target_id]
			if count > 0:
				spontaneous_proposals.append({"source_id": source_id,
					"target_id": target_id, "people": count})

	var spontaneous_allocation := _allocate_target_proposals(
		spontaneous_proposals, by_id, spontaneous_capacity_by_target)
	if not spontaneous_allocation.success:
		return spontaneous_allocation
	var merged_flows := _merge_component_flows(economic_flows, spontaneous_allocation.flows)
	if not merged_flows.success:
		return merged_flows
	return _summarize(ids, known_ids, unknown_ids, by_id, merged_flows.flows,
		outgoing_diagnostics, eligible_incoming_source_counts, potential_incoming_source_counts,
		spontaneous_incoming_source_counts, spontaneous_potential_incoming_source_counts,
		spontaneous_sampled_incoming_source_counts, config)


static func _allocate_target_proposals(proposals: Array[Dictionary], by_id: Dictionary,
		target_capacities: Dictionary = {}) -> Dictionary:
	var demand_by_target := {}
	var proposals_by_target := {}
	for proposal in proposals:
		var target_id: String = proposal.target_id
		var sum := _checked_add(demand_by_target.get(target_id, 0), proposal.people)
		if not sum.success:
			return _failure("overflow")
		demand_by_target[target_id] = sum.value
		if not proposals_by_target.has(target_id):
			proposals_by_target[target_id] = []
		proposals_by_target[target_id].append(proposal)
	var target_ids: Array[String] = []
	for target_id in demand_by_target:
		target_ids.append(target_id)
	target_ids.sort()
	var flows: Array[Dictionary] = []
	for target_id in target_ids:
		var demand: int = demand_by_target[target_id]
		var capacity: int = target_capacities.get(target_id,
			by_id[target_id].available_housing_people)
		var target_proposals: Array = proposals_by_target[target_id]
		if capacity <= 0:
			continue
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
	return {"success": true, "flows": flows}


static func _merge_component_flows(economic_flows: Array[Dictionary],
		spontaneous_flows: Array[Dictionary]) -> Dictionary:
	var by_source := {}
	for flow in economic_flows:
		if not by_source.has(flow.source_id):
			by_source[flow.source_id] = {}
		by_source[flow.source_id][flow.target_id] = {
			"source_id": flow.source_id, "target_id": flow.target_id,
			"economic_people": flow.people, "spontaneous_people": 0}
	for flow in spontaneous_flows:
		if not by_source.has(flow.source_id):
			by_source[flow.source_id] = {}
		var targets: Dictionary = by_source[flow.source_id]
		if not targets.has(flow.target_id):
			targets[flow.target_id] = {"source_id": flow.source_id,
				"target_id": flow.target_id, "economic_people": 0, "spontaneous_people": 0}
		var row: Dictionary = targets[flow.target_id]
		var sum := _checked_add(row.spontaneous_people, flow.people)
		if not sum.success:
			return _failure("overflow")
		row.spontaneous_people = sum.value
	var flows: Array[Dictionary] = []
	var source_ids: Array[String] = []
	for source_id in by_source:
		source_ids.append(source_id)
	source_ids.sort()
	for source_id in source_ids:
		var targets: Dictionary = by_source[source_id]
		var target_ids: Array[String] = []
		for target_id in targets:
			target_ids.append(target_id)
		target_ids.sort()
		for target_id in target_ids:
			var row: Dictionary = targets[target_id]
			var total := _checked_add(row.economic_people, row.spontaneous_people)
			if not total.success:
				return _failure("overflow")
			row["people"] = total.value
			if row.people > 0:
				flows.append(row)
	return {"success": true, "flows": flows}


static func _spontaneous_rate_bps(region_id: String, scenario_id: String,
		period_key: String, config: Dictionary) -> int:
	var minimum: int = config.spontaneous_min_bps
	var span: int = config.spontaneous_max_bps - minimum + 1
	return minimum + _stable_hash(["spontaneous-rate-v1", scenario_id, period_key, region_id]) % span


static func _spontaneous_group_key(country_id: String, workforce_known: bool) -> String:
	return JSON.stringify([country_id, workforce_known])


static func _stable_hash(parts: Array) -> int:
	var value: int = 0
	for part in parts:
		var text: String = str(part)
		for index in text.length():
			value = (value * 31 + text.unicode_at(index)) % 2147483647
		value = (value * 31 + 1) % 2147483647
	return value


static func _basis_points_amount(population: int, bps: int) -> Dictionary:
	if population < 0 or bps < 0 or bps > Config.BASIS_POINTS:
		return {"success": false, "value": 0}
	var amount: int = (population / Config.BASIS_POINTS) * bps \
		+ (population % Config.BASIS_POINTS) * bps / Config.BASIS_POINTS
	return {"success": true, "value": amount}


static func _summarize(ids: Array[String], known_ids: Array[String], unknown_ids: Array[String],
		by_id: Dictionary, flows: Array[Dictionary], outgoing_diagnostics: Dictionary,
		eligible_incoming_source_counts: Dictionary,
		potential_incoming_source_counts: Dictionary,
		spontaneous_incoming_source_counts: Dictionary,
		spontaneous_potential_incoming_source_counts: Dictionary,
		spontaneous_sampled_incoming_source_counts: Dictionary,
		config: Dictionary) -> Dictionary:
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
			"economic_incoming_people": 0, "economic_outgoing_people": 0,
			"economic_net_migration": 0, "spontaneous_incoming_people": 0,
			"spontaneous_outgoing_people": 0, "spontaneous_net_migration": 0,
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
			"spontaneous_rate_bps": diagnostics.get("spontaneous_rate_bps", 0),
			"spontaneous_potential_outflow_people": diagnostics.get(
				"spontaneous_potential_outflow_people", 0),
			"spontaneous_remaining_outflow_capacity_people": diagnostics.get(
				"spontaneous_remaining_outflow_capacity_people", 0),
			"spontaneous_eligible_destination_count": diagnostics.get(
				"spontaneous_eligible_destination_count", 0),
			"spontaneous_compatible_destination_count": diagnostics.get(
				"spontaneous_compatible_destination_count", 0),
			"spontaneous_available_destination_capacity_people": diagnostics.get(
				"spontaneous_available_destination_capacity_people", 0),
			"spontaneous_eligible_incoming_source_count": spontaneous_incoming_source_counts.get(id, 0),
			"spontaneous_potential_incoming_source_count": \
				spontaneous_potential_incoming_source_counts.get(id, 0),
			"spontaneous_sampled_incoming_source_count": \
				spontaneous_sampled_incoming_source_counts.get(id, 0),
			"workforce_capacity_delta": 0}
	for id in unknown_ids:
		var record: Dictionary = by_id[id]
		var attraction := Attractiveness.calculate(record.infrastructure_index,
			int(record.get("employment_bonus_bps", 0)))
		if not attraction.success:
			return _failure(attraction.error)
		regional[id] = {"region_id": id, "opening_population": null,
			"incoming_people": 0, "outgoing_people": 0, "net_migration": null,
			"economic_incoming_people": null, "economic_outgoing_people": null,
			"economic_net_migration": null, "spontaneous_incoming_people": null,
			"spontaneous_outgoing_people": null, "spontaneous_net_migration": null,
			"closing_population": null, "housing_capacity_people": record.get("housing_capacity_people"),
			"opening_available_housing_people": null, "available_housing_people": null,
			"attractiveness_score": attraction.attractiveness_score, "data_complete": false,
			"eligible_destination_count": null, "potential_outflow_before_reserve_people": null,
			"potential_outflow_people": null, "eligible_incoming_source_count": null,
			"potential_incoming_source_count": null,
			"spontaneous_rate_bps": null, "spontaneous_potential_outflow_people": null,
			"spontaneous_remaining_outflow_capacity_people": null,
			"spontaneous_eligible_destination_count": null,
			"spontaneous_compatible_destination_count": null,
			"spontaneous_available_destination_capacity_people": null,
			"spontaneous_eligible_incoming_source_count": null,
			"spontaneous_potential_incoming_source_count": null,
			"spontaneous_sampled_incoming_source_count": null,
			"workforce_capacity_delta": 0}
	for flow in flows:
		var source: Dictionary = regional[flow.source_id]
		var target: Dictionary = regional[flow.target_id]
		var out_sum := _checked_add(source.outgoing_people, flow.people)
		var in_sum := _checked_add(target.incoming_people, flow.people)
		var economic_out := _checked_add(source.economic_outgoing_people, flow.economic_people)
		var economic_in := _checked_add(target.economic_incoming_people, flow.economic_people)
		var spontaneous_out := _checked_add(source.spontaneous_outgoing_people, flow.spontaneous_people)
		var spontaneous_in := _checked_add(target.spontaneous_incoming_people, flow.spontaneous_people)
		if not out_sum.success or not in_sum.success or not economic_out.success \
				or not economic_in.success or not spontaneous_out.success or not spontaneous_in.success:
			return _failure("overflow")
		source.outgoing_people = out_sum.value
		target.incoming_people = in_sum.value
		source.economic_outgoing_people = economic_out.value
		target.economic_incoming_people = economic_in.value
		source.spontaneous_outgoing_people = spontaneous_out.value
		target.spontaneous_incoming_people = spontaneous_in.value
	for id in ids:
		var row: Dictionary = regional[id]
		if not row.data_complete:
			continue
		row.net_migration = row.incoming_people - row.outgoing_people
		row.economic_net_migration = row.economic_incoming_people - row.economic_outgoing_people
		row.spontaneous_net_migration = row.spontaneous_incoming_people - row.spontaneous_outgoing_people
		var closing := _checked_add(row.opening_population, row.net_migration)
		if not closing.success or closing.value < 0:
			return _failure("overflow")
		row.closing_population = closing.value
		row.available_housing_people = maxi(0, row.housing_capacity_people - row.closing_population)
	var total_migrants := 0
	var total_incoming := 0
	var total_outgoing := 0
	var economic_incoming := 0
	var economic_outgoing := 0
	var spontaneous_incoming := 0
	var spontaneous_outgoing := 0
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
		var economic_in_sum := _checked_add(economic_incoming, regional[id].economic_incoming_people) \
			if regional[id].data_complete else {"success": true, "value": economic_incoming}
		var economic_out_sum := _checked_add(economic_outgoing, regional[id].economic_outgoing_people) \
			if regional[id].data_complete else {"success": true, "value": economic_outgoing}
		var spontaneous_in_sum := _checked_add(spontaneous_incoming, regional[id].spontaneous_incoming_people) \
			if regional[id].data_complete else {"success": true, "value": spontaneous_incoming}
		var spontaneous_out_sum := _checked_add(spontaneous_outgoing, regional[id].spontaneous_outgoing_people) \
			if regional[id].data_complete else {"success": true, "value": spontaneous_outgoing}
		if not incoming_sum.success or not outgoing_sum.success or not economic_in_sum.success \
				or not economic_out_sum.success or not spontaneous_in_sum.success or not spontaneous_out_sum.success:
			return _failure("overflow")
		total_incoming = incoming_sum.value
		total_outgoing = outgoing_sum.value
		economic_incoming = economic_in_sum.value
		economic_outgoing = economic_out_sum.value
		spontaneous_incoming = spontaneous_in_sum.value
		spontaneous_outgoing = spontaneous_out_sum.value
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
		"economic_incoming_people": economic_incoming, "economic_outgoing_people": economic_outgoing,
		"economic_net_migration": economic_incoming - economic_outgoing,
		"spontaneous_incoming_people": spontaneous_incoming,
		"spontaneous_outgoing_people": spontaneous_outgoing,
		"spontaneous_net_migration": spontaneous_incoming - spontaneous_outgoing,
		"spontaneous_min_bps": config.spontaneous_min_bps,
		"spontaneous_max_bps": config.spontaneous_max_bps,
		"known_regions": known_regions, "unknown_regions": unknown_regions,
		"data_complete": unknown_regions == 0, "flows": flows.duplicate(true)}
	return {"success": true, "schema_version": REPORT_SCHEMA_VERSION,
		"flows": flows, "regions": regional,
		"country": summary, "opening_population": total_population,
		"closing_population": total_closing, "total_migrants": total_migrants}


## Describes only the retained closed-month data. Current construction is returned separately.
static func explain_region(month_summary: Dictionary, region_id: String,
		has_active_investment: bool = false) -> Dictionary:
	var result := {"status": "no_closed_month", "period_label": "",
		"message": "Brak zamkniętego miesiąca. Nie ma jeszcze danych o rzeczywistych przepływach.",
		"current_note": ""}
	if has_active_investment:
		result["current_note"] = "Obecnie trwa projekt. Jego efekt zacznie działać po ukończeniu."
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
	var breakdown_available := _has_migration_breakdown(migration, row, country)
	if incoming > 0 or outgoing > 0:
		if net == 0:
			result["status"] = "zero_net_with_flows"
			result["message"] = "%s: saldo 0 mimo przepływów — napływ %d, odpływ %d osób." \
				% [heading, incoming, outgoing]
		else:
			result["status"] = "flows"
			result["message"] = "%s: napływ %d, odpływ %d, saldo %d osób." \
				% [heading, incoming, outgoing, net]
		if breakdown_available:
			result["message"] += " " + _migration_component_text("Ekonomiczna",
				row.economic_incoming_people, row.economic_outgoing_people,
				row.economic_net_migration) + ". " + _migration_component_text("Spontaniczna",
				row.spontaneous_incoming_people, row.spontaneous_outgoing_people,
				row.spontaneous_net_migration) + "."
		else:
			result["status"] = "historical_breakdown_unavailable"
			result["message"] += " Brak historycznego rozbicia na migrację ekonomiczną i spontaniczną."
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
	if breakdown_available:
		details.append(_zero_migration_component_explanation(row, country))
	else:
		details.append("brak historycznego rozbicia na migrację ekonomiczną i spontaniczną")
	result["message"] = "%s: %s." % [heading, "; ".join(details)]
	return result


static func _has_migration_breakdown(migration: Dictionary, row: Dictionary,
		country: Dictionary) -> bool:
	if migration.get("schema_version") != REPORT_SCHEMA_VERSION:
		return false
	for key in ["economic_incoming_people", "economic_outgoing_people", "economic_net_migration",
			"spontaneous_incoming_people", "spontaneous_outgoing_people", "spontaneous_net_migration"]:
		if not row.get(key) is int:
			return false
	return country.get("spontaneous_min_bps") is int and country.get("spontaneous_max_bps") is int


static func _migration_component_text(label: String, incoming: int, outgoing: int, net: int) -> String:
	return "%s: napływ %d, odpływ %d, saldo %d osób" % [label, incoming, outgoing, net]


static func _zero_migration_component_explanation(row: Dictionary,
		country: Dictionary) -> String:
	var economic_reason := "brak przepływu ekonomicznego po zastosowaniu limitu i wolnych miejsc"
	if row.get("opening_population", 0) == 0:
		economic_reason = "region nie miał mieszkańców mogących się przemieścić"
	elif row.get("eligible_destination_count", 0) == 0:
		economic_reason = "brak kwalifikującego się atrakcyjniejszego celu z miejscami na początku okresu"
	elif row.get("potential_outflow_people", 0) == 0:
		if row.get("potential_outflow_before_reserve_people", 0) > 0:
			economic_reason = "potencjał ekonomiczny zatrzymała rezerwa pracujących"
		else:
			economic_reason = "limit ekonomiczny i proporcja dni dały 0 potencjalnego odpływu"
	elif row.get("eligible_incoming_source_count", 0) == 0:
		economic_reason = "żaden region nie mógł wysłać migracji ekonomicznej do tego celu"
	elif row.get("potential_incoming_source_count", 0) == 0:
		economic_reason = "kandydaci ekonomiczni nie mieli dodatniego odpływu po limicie i rezerwie"
	var min_rate: int = country.spontaneous_min_bps
	var max_rate: int = country.spontaneous_max_bps
	var spontaneous_source_reason := "brak danych o przyczynie spontanicznego odpływu"
	if row.get("opening_population", 0) == 0:
		spontaneous_source_reason = "region nie miał mieszkańców mogących się przemieścić"
	elif min_rate == 0 and max_rate == 0:
		spontaneous_source_reason = "mechanizm był wyłączony w konfiguracji tego okresu"
	elif not row.get("spontaneous_compatible_destination_count") is int:
		spontaneous_source_reason = "brak danych o zgodnych regionach docelowych"
	elif row.spontaneous_compatible_destination_count == 0:
		spontaneous_source_reason = "brak zgodnego regionu docelowego w tym państwie i typie danych o sile roboczej"
	elif not row.get("spontaneous_eligible_destination_count") is int:
		spontaneous_source_reason = "brak danych o wolnych miejscach w zgodnych regionach docelowych"
	elif row.spontaneous_eligible_destination_count == 0:
		spontaneous_source_reason = "zgodne regiony docelowe nie miały miejsc po alokacji ekonomicznej"
	elif not row.get("spontaneous_rate_bps") is int:
		spontaneous_source_reason = "brak danych o deterministycznej stawce źródła"
	elif row.spontaneous_rate_bps == 0:
		spontaneous_source_reason = "deterministyczna stawka źródła wyniosła 0 bps w tym okresie"
	elif not row.get("spontaneous_remaining_outflow_capacity_people") is int:
		spontaneous_source_reason = "brak danych o zdolności odpływu źródła po limicie i rezerwie"
	elif row.spontaneous_remaining_outflow_capacity_people == 0:
		spontaneous_source_reason = "zdolność odpływu źródła wyniosła 0 osób po wspólnym limicie i rezerwie"
	elif not row.get("spontaneous_potential_outflow_people") is int:
		spontaneous_source_reason = "brak danych o potencjalnym odpływie źródła"
	elif row.spontaneous_potential_outflow_people == 0:
		spontaneous_source_reason = "stawka i proporcja dni dały 0 osób po zaokrągleniu"
	var spontaneous_target_reason := "brak danych o przyczynie zerowego spontanicznego napływu"
	if not row.get("spontaneous_available_destination_capacity_people") is int:
		spontaneous_target_reason = "brak danych o pojemności tego regionu jako celu"
	elif row.spontaneous_available_destination_capacity_people <= 0:
		spontaneous_target_reason = "cel nie miał wolnych miejsc po alokacji ekonomicznej"
	elif row.get("spontaneous_eligible_incoming_source_count", 0) == 0:
		spontaneous_target_reason = "brak zgodnego źródła z mieszkańcami dla tego celu"
	elif row.get("spontaneous_potential_incoming_source_count", 0) == 0:
		spontaneous_target_reason = "zgodne źródła nie miały dodatniej stawki i odpływu w tym okresie"
	elif not row.get("spontaneous_sampled_incoming_source_count") is int:
		spontaneous_target_reason = "brak danych o próbce 8 celów; nie można ustalić przyczyny zerowego napływu"
	elif row.spontaneous_sampled_incoming_source_count == 0:
		spontaneous_target_reason = "żadne źródło nie wybrało tego celu do próbki 8 regionów"
	else:
		spontaneous_target_reason = "brak danych o przyczynie: cel trafił do próbki 8 regionów, ale zapis nie wyjaśnia zerowego napływu"
	return "Ekonomiczna: %s. Spontaniczna jako źródło: %s; jako cel: %s" \
		% [economic_reason, spontaneous_source_reason, spontaneous_target_reason]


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
