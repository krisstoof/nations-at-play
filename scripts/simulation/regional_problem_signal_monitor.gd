extends RefCounted
class_name RegionalProblemSignalMonitor

const CONFIG_VERSION := 1
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const SIGNAL_NEGATIVE_MIGRATION := "negative_net_migration"
const SIGNAL_BLOCKED_HOUSING := "blocked_housing_capacity"
const SIGNAL_INFRASTRUCTURE_GAP := "infrastructure_gap"
const SIGNAL_UNPAID_MAINTENANCE := "unpaid_maintenance"
const SIGNAL_TYPES := [SIGNAL_NEGATIVE_MIGRATION, SIGNAL_BLOCKED_HOUSING,
	SIGNAL_INFRASTRUCTURE_GAP, SIGNAL_UNPAID_MAINTENANCE]
const MAX_INT: int = 9223372036854775807


static func defaults() -> Dictionary:
	return {"config_version": CONFIG_VERSION,
		"negative_net_migration_threshold_people": 0,
		"no_free_housing_threshold_people": 0,
		"minimum_attractiveness_difference": 1,
		"infrastructure_gap_points": 10,
		"unpaid_maintenance_threshold_pln": 0}


static func is_valid_config(config: Dictionary) -> bool:
	if config.size() != 6 or config.get("config_version") != CONFIG_VERSION:
		return false
	for key in ["config_version", "negative_net_migration_threshold_people",
			"no_free_housing_threshold_people", "minimum_attractiveness_difference",
			"infrastructure_gap_points", "unpaid_maintenance_threshold_pln"]:
		if not config.get(key) is int:
			return false
	return config.negative_net_migration_threshold_people >= -MAX_INT \
		and config.negative_net_migration_threshold_people <= MAX_INT \
		and config.no_free_housing_threshold_people >= 0 \
		and config.no_free_housing_threshold_people <= MAX_INT \
		and config.minimum_attractiveness_difference >= 1 \
		and config.minimum_attractiveness_difference <= 100 \
		and config.infrastructure_gap_points >= 1 \
		and config.infrastructure_gap_points <= 100 \
		and config.unpaid_maintenance_threshold_pln >= 0 \
		and config.unpaid_maintenance_threshold_pln <= MAX_INT


## Evaluates only facts available at a monthly close. The returned state contains the current
## active signals only; transitions are a one-period projection for downstream consumers.
static func update(region_snapshots: Array[Dictionary], month_summary: Dictionary,
		country_id: String, config: Dictionary,
		previous_active: Array[Dictionary]) -> Dictionary:
	if not is_valid_config(config) or country_id.is_empty():
		return {"success": false, "error": "invalid_signal_config"}
	var period_start := str(month_summary.get("period_start_date", ""))
	var period_end := str(month_summary.get("end_date", ""))
	if not DomainDate.is_valid(period_start) or not DomainDate.is_valid(period_end) \
			or period_start > period_end:
		return {"success": false, "error": "invalid_signal_period"}
	var previous_by_id := {}
	for signal_record: Dictionary in previous_active:
		var signal_id := str(signal_record.get("signal_id", ""))
		if not signal_id.is_empty():
			previous_by_id[signal_id] = signal_record
	var current_by_id := {}
	var resolution_by_id := {}
	var migration: Variant = month_summary.get("migration", {})
	var migration_regions: Dictionary = migration.get("regions", {}) \
		if migration is Dictionary and migration.get("regions") is Dictionary else {}
	var country_rows: Array[Dictionary] = []
	var infrastructure_rows: Array[Dictionary] = []
	var infrastructure_sum := 0
	for row: Dictionary in region_snapshots:
		if str(row.get("country_id", "")) != country_id:
			continue
		country_rows.append(row)
		var infrastructure: Variant = row.get("infrastructure_index")
		if infrastructure is int and infrastructure >= 0 and infrastructure <= 100:
			infrastructure_rows.append(row)
			infrastructure_sum += infrastructure

	var average_available: bool = infrastructure_rows.size() >= 2
	for row: Dictionary in region_snapshots:
		var region_id := str(row.get("region_id", ""))
		if region_id.is_empty() or str(row.get("country_id", "")) != country_id:
			continue
		var region_name := str(row.get("region_name", region_id))
		var migration_row: Variant = migration_regions.get(region_id)
		var migration_signal_id := _signal_id(SIGNAL_NEGATIVE_MIGRATION, region_id, country_id)
		var migration_known: bool = migration_row is Dictionary \
			and migration_row.get("data_complete", false) \
				and migration_row.get("net_migration") is int \
				and migration_row.get("incoming_people") is int \
				and migration_row.get("outgoing_people") is int
		if migration_known and migration_row.net_migration < config.negative_net_migration_threshold_people:
			var net: int = migration_row.net_migration
			var migration_context := "W okresie %s–%s odpływ wyniósł %d osób, napływ %d, saldo %d." \
				% [period_start, period_end, migration_row.outgoing_people,
					migration_row.incoming_people, net]
			_add_candidate(current_by_id, SIGNAL_NEGATIVE_MIGRATION, region_id, country_id,
				region_name, "net_migration_people", "Saldo migracji",
				net, config.negative_net_migration_threshold_people,
				migration_context, period_start, period_end, previous_by_id)
		elif migration_known:
			resolution_by_id[migration_signal_id] = {
				"metric_value": migration_row.net_migration,
				"context": "W okresie %s–%s odpływ wyniósł %d osób, napływ %d, saldo %d."
					% [period_start, period_end, migration_row.outgoing_people,
						migration_row.incoming_people, migration_row.net_migration]}

		var housing: Variant = row.get("available_housing_people")
		var attractiveness: Variant = row.get("attractiveness_score")
		var housing_signal_id := _signal_id(SIGNAL_BLOCKED_HOUSING, region_id, country_id)
		if housing is int and housing >= 0 \
				and housing > config.no_free_housing_threshold_people:
			resolution_by_id[housing_signal_id] = {
				"metric_value": housing,
				"context": "Dostępne miejsca: %d; próg: %d. Pojemność mieszkaniowa wynika z parametrów scenariusza."
					% [housing, config.no_free_housing_threshold_people]}
		if housing is int and housing >= 0 and attractiveness is int:
			var lower_regions: Array[String] = []
			for other: Dictionary in infrastructure_rows:
				var other_id := str(other.get("region_id", ""))
				var other_attractiveness: Variant = other.get("attractiveness_score",
					other.get("infrastructure_index"))
				if other_id != region_id and other_attractiveness is int \
						and attractiveness - other_attractiveness \
						>= config.minimum_attractiveness_difference:
					lower_regions.append(str(other.get("region_name", other_id)))
			lower_regions.sort()
			if housing <= config.no_free_housing_threshold_people and not lower_regions.is_empty():
				_add_candidate(current_by_id, SIGNAL_BLOCKED_HOUSING, region_id, country_id,
					region_name, "available_housing_people", "Wolna pojemność mieszkaniowa",
					housing, config.no_free_housing_threshold_people,
					"Dostępne miejsca: %d. Atrakcyjność: %d pkt; niższa atrakcyjność ma co najmniej jeden znany region (%s). To nie dowodzi, że brak miejsc spowodował odpływ."
					% [housing, attractiveness, ", ".join(lower_regions)],
					period_start, period_end, previous_by_id)
			elif housing <= config.no_free_housing_threshold_people:
				var all_other_attractiveness_known := country_rows.size() > 1
				for other: Dictionary in country_rows:
					if str(other.get("region_id", "")) == region_id:
						continue
					var other_attractiveness: Variant = other.get("attractiveness_score",
						other.get("infrastructure_index"))
					if not other_attractiveness is int:
						all_other_attractiveness_known = false
						break
				if all_other_attractiveness_known:
					resolution_by_id[housing_signal_id] = {
						"metric_value": housing,
						"context": "Dostępne miejsca: %d; próg: %d. Nie stwierdzono regionu o niższej atrakcyjności w wymaganej różnicy %d pkt."
							% [housing, config.no_free_housing_threshold_people,
								config.minimum_attractiveness_difference]}

		var infrastructure_value: Variant = row.get("infrastructure_index")
		if average_available and infrastructure_value is int \
				and infrastructure_value >= 0 and infrastructure_value <= 100:
			var infrastructure_signal_id := _signal_id(SIGNAL_INFRASTRUCTURE_GAP, region_id,
				country_id)
			var gap_numerator: int = infrastructure_sum - infrastructure_value * infrastructure_rows.size()
			var gap := float(gap_numerator) / float(infrastructure_rows.size())
			var average := float(infrastructure_sum) / float(infrastructure_rows.size())
			var infrastructure_context := "Infrastruktura: %d pkt; średnia %0.1f pkt wśród %d regionów ze znanymi danymi." \
				% [infrastructure_value, average, infrastructure_rows.size()]
			if gap_numerator >= config.infrastructure_gap_points * infrastructure_rows.size():
				_add_candidate(current_by_id, SIGNAL_INFRASTRUCTURE_GAP, region_id, country_id,
					region_name, "infrastructure_gap_points", "Różnica infrastruktury od średniej",
					gap, config.infrastructure_gap_points,
					infrastructure_context,
					period_start, period_end, previous_by_id)
			else:
				resolution_by_id[infrastructure_signal_id] = {
					"metric_value": gap, "context": infrastructure_context}

	var unpaid: Variant = month_summary.get("infrastructure_maintenance_unpaid_pln")
	var upkeep_signal_id := _signal_id(SIGNAL_UNPAID_MAINTENANCE, "", country_id)
	if unpaid is int and unpaid > config.unpaid_maintenance_threshold_pln:
		_add_candidate(current_by_id, SIGNAL_UNPAID_MAINTENANCE, "", country_id,
			str(month_summary.get("country_name", country_id)),
			"unpaid_maintenance_pln", "Niezaspokojony koszt utrzymania", unpaid,
			config.unpaid_maintenance_threshold_pln,
			"W okresie %s–%s nie pokryto %s zł kosztu utrzymania infrastruktury. Wartość dotyczy kraju; nie wskazuje regionu ani przyczyny braku środków."
			% [period_start, period_end, _format_integer(unpaid)],
			period_start, period_end, previous_by_id)
	elif unpaid is int:
		resolution_by_id[upkeep_signal_id] = {
			"metric_value": unpaid,
			"context": "W okresie %s–%s niepokryty koszt utrzymania infrastruktury wyniósł %s zł (próg: %s zł). Wartość dotyczy kraju."
				% [period_start, period_end, _format_integer(unpaid),
					_format_integer(config.unpaid_maintenance_threshold_pln)]}

	var active: Array[Dictionary] = []
	var changes: Array[Dictionary] = []
	var ids: Array[String] = []
	for signal_id in current_by_id:
		ids.append(str(signal_id))
	ids.sort()
	for signal_id in ids:
		var signal_record: Dictionary = current_by_id[signal_id]
		if previous_by_id.has(signal_id):
			var previous: Dictionary = previous_by_id[signal_id]
			signal_record["occurrence_date"] = str(previous.get("occurrence_date", period_end))
			signal_record["condition_change"] = "persisted"
		else:
			signal_record["occurrence_date"] = period_end
			signal_record["condition_change"] = "started"
			signal_record["change_date"] = period_end
			signal_record["event_id"] = "REGIONAL_PROBLEM:%s:%s" % [signal_id, period_end]
			changes.append(signal_record.duplicate(true))
		signal_record["evaluation_status"] = "confirmed"
		active.append(signal_record)
	for previous_id in previous_by_id:
		if current_by_id.has(previous_id):
			continue
		if not resolution_by_id.has(previous_id):
			var unavailable: Dictionary = previous_by_id[previous_id].duplicate(true)
			if str(unavailable.get("evaluation_status", "confirmed")) != "unavailable":
				unavailable["evaluation_unavailable_since_date"] = period_end
			unavailable["evaluation_status"] = "unavailable"
			unavailable["condition_change"] = "persisted"
			active.append(unavailable)
			continue
		var resolved: Dictionary = previous_by_id[previous_id].duplicate(true)
		var resolution: Dictionary = resolution_by_id[previous_id]
		resolved["last_confirmed_metric_value"] = previous_by_id[previous_id].get("metric_value")
		resolved["last_confirmed_context"] = str(previous_by_id[previous_id].get("context", ""))
		resolved["last_confirmed_evaluation_date"] = str(previous_by_id[previous_id].get("evaluation_date", ""))
		resolved["last_confirmed_period_start_date"] = str(previous_by_id[previous_id].get("period_start_date", ""))
		resolved["last_confirmed_period_end_date"] = str(previous_by_id[previous_id].get("period_end_date", ""))
		resolved["resolution_metric_value"] = resolution.get("metric_value")
		resolved["resolution_context"] = str(resolution.get("context", ""))
		resolved["resolution_evaluation_date"] = period_end
		resolved["resolution_period_start_date"] = period_start
		resolved["resolution_period_end_date"] = period_end
		resolved["condition_change"] = "resolved"
		resolved["evaluation_status"] = "confirmed"
		resolved["change_date"] = period_end
		resolved["transition_period_start_date"] = period_start
		resolved["transition_period_end_date"] = period_end
		changes.append(resolved)
	active.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("signal_id", "")) < str(b.get("signal_id", "")))
	changes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("signal_id", "")) < str(b.get("signal_id", "")))
	return {"success": true, "active_signals": active, "changes": changes}


static func is_valid_active_signals(value: Variant, country_id: String,
		active_region_ids: Array[String], current_date: String) -> bool:
	if not value is Array or not DomainDate.is_valid(current_date):
		return false
	var seen := {}
	for signal_record in value:
		if not signal_record is Dictionary or not signal_record.has_all(["signal_id", "event_id",
				"signal_type", "scope", "country_id", "region_id", "region_name",
				"metric_id", "metric_label", "metric_value", "threshold", "context",
				"occurrence_date", "evaluation_date", "period_start_date", "period_end_date",
				"condition_change"]):
			return false
		var signal_id: Variant = signal_record.get("signal_id")
		var event_id: Variant = signal_record.get("event_id")
		var signal_type: Variant = signal_record.get("signal_type")
		var scope: Variant = signal_record.get("scope")
		var region_id: Variant = signal_record.get("region_id")
		var occurrence_date: Variant = signal_record.get("occurrence_date")
		var evaluation_date: Variant = signal_record.get("evaluation_date")
		var period_start: Variant = signal_record.get("period_start_date")
		var period_end: Variant = signal_record.get("period_end_date")
		if not signal_id is String or signal_id.is_empty() or seen.has(signal_id) \
				or not event_id is String or not signal_type is String \
				or not SIGNAL_TYPES.has(signal_type) \
				or signal_record.get("country_id") != country_id \
				or not region_id is String or not scope is String \
				or not signal_record.get("region_name") is String \
				or not signal_record.get("metric_id") is String or not signal_record.get("metric_label") is String \
				or not (signal_record.get("metric_value") is int or signal_record.get("metric_value") is float) \
				or not signal_record.get("threshold") is int or not signal_record.get("context") is String \
				or not signal_record.get("condition_change") in ["started", "persisted"] \
				or not occurrence_date is String or not DomainDate.is_valid(occurrence_date) \
				or not evaluation_date is String or not DomainDate.is_valid(evaluation_date) \
				or not period_start is String or not DomainDate.is_valid(period_start) \
				or not period_end is String or not DomainDate.is_valid(period_end) \
				or occurrence_date > evaluation_date or evaluation_date > current_date \
				or period_start > period_end or period_end > evaluation_date:
			return false
		var evaluation_status := str(signal_record.get("evaluation_status", "confirmed"))
		if not ["confirmed", "unavailable"].has(evaluation_status):
			return false
		if evaluation_status == "unavailable":
			var unavailable_since: Variant = signal_record.get("evaluation_unavailable_since_date")
			if not unavailable_since is String or not DomainDate.is_valid(unavailable_since) \
					or unavailable_since < evaluation_date or unavailable_since > current_date:
				return false
		if signal_type == SIGNAL_UNPAID_MAINTENANCE:
			if scope != "country" or not region_id.is_empty():
				return false
		else:
			if scope != "region" or region_id.is_empty() or not active_region_ids.has(region_id):
				return false
		if signal_id != _signal_id(signal_type, region_id, country_id) \
				or event_id != "REGIONAL_PROBLEM:%s:%s" % [signal_id, occurrence_date]:
			return false
		seen[signal_id] = true
	return true


static func _add_candidate(target: Dictionary, signal_type: String, region_id: String,
		country_id: String, region_name: String, metric_id: String, metric_label: String,
		metric_value: Variant, threshold: int, context: String, period_start: String,
		period_end: String, previous_by_id: Dictionary) -> void:
	var signal_id := _signal_id(signal_type, region_id, country_id)
	var occurrence_date := period_end
	if previous_by_id.has(signal_id):
		occurrence_date = str(previous_by_id[signal_id].get("occurrence_date", period_end))
	var title := _title_for_type(signal_type, region_name)
	target[signal_id] = {"signal_id": signal_id,
		"event_id": "REGIONAL_PROBLEM:%s:%s" % [signal_id, occurrence_date],
		"signal_type": signal_type,
		"scope": "country" if signal_type == SIGNAL_UNPAID_MAINTENANCE else "region",
		"country_id": country_id, "region_id": region_id, "region_name": region_name,
		"title": title, "short_title": title,
		"metric_id": metric_id, "metric_label": metric_label,
		"metric_value": metric_value, "threshold": threshold,
		"threshold_label": _threshold_label(signal_type, threshold),
		"context": context, "summary": context,
		"occurrence_date": occurrence_date, "evaluation_date": period_end,
		"period_start_date": period_start, "period_end_date": period_end,
		"condition_change": "persisted" if previous_by_id.has(signal_id) else "started",
		"evaluation_status": "confirmed"}


static func _signal_id(signal_type: String, region_id: String, country_id: String) -> String:
	return "%s:%s:%s" % [signal_type, "country" if region_id.is_empty() else region_id, country_id]


static func _title_for_type(signal_type: String, region_name: String) -> String:
	match signal_type:
		SIGNAL_NEGATIVE_MIGRATION:
			return "Odpływ netto · %s" % region_name
		SIGNAL_BLOCKED_HOUSING:
			return "Brak wolnej pojemności · %s" % region_name
		SIGNAL_INFRASTRUCTURE_GAP:
			return "Infrastruktura poniżej średniej · %s" % region_name
		SIGNAL_UNPAID_MAINTENANCE:
			return "Niezaspokojone utrzymanie infrastruktury · %s" % region_name
	return "Sygnał regionalny · %s" % region_name


static func _threshold_label(signal_type: String, threshold: int) -> String:
	match signal_type:
		SIGNAL_NEGATIVE_MIGRATION:
			return "saldo < %d osób" % threshold
		SIGNAL_BLOCKED_HOUSING:
			return "wolna pojemność ≤ %d osób" % threshold
		SIGNAL_INFRASTRUCTURE_GAP:
			return "co najmniej %d pkt poniżej średniej" % threshold
		SIGNAL_UNPAID_MAINTENANCE:
			return "niezaspokojony koszt > %s zł" % _format_integer(threshold)
	return str(threshold)


static func _format_integer(value: int) -> String:
	return str(value)
