extends RefCounted
class_name EventJournalViewModel

const Report = preload("res://scripts/domain/world/investment_completion_report.gd")
const CancellationReport = preload("res://scripts/domain/world/investment_cancellation_report.gd")
const Filter = preload("res://scripts/ui/event_journal_filter.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const EffectPresentation = preload("res://scripts/ui/investment_effect_presentation.gd")
const GeographicNameResolver = preload("res://scripts/data/geographic_name_resolver.gd")

const EVENT_INVESTMENT_COMPLETED := "INVESTMENT_COMPLETED"
const EVENT_INVESTMENT_CANCELLED := "INVESTMENT_CANCELLED"
const EVENT_REGIONAL_PROBLEM := "REGIONAL_PROBLEM"
const EVENT_AI_DECISION := "AI_DECISION"
const REGIONAL_SIGNAL_TYPES := ["negative_net_migration", "blocked_housing_capacity",
	"infrastructure_gap", "unpaid_maintenance"]


static func ai_goal_name(goal_id: String) -> String:
	return {
		"social_stability": "stabilność społeczna",
		"regional_development": "rozwój regionalny",
		"diplomatic_security": "bezpieczeństwo dyplomatyczne",
	}.get(goal_id, "cel strategiczny")


static func ai_action_name(action_id: String) -> String:
	return {
		"policy_housing": "Projekt mieszkaniowy",
		"policy_transport": "Projekt transportowy",
		"policy_options": "Dostępne inwestycje",
		"diplomacy_accept": "Przyjęcie oferty",
		"diplomacy_reject": "Odrzucenie oferty",
		"diplomacy_counter": "Kontrpropozycja",
		"wait": "Oczekiwanie",
	}.get(action_id, "inne działanie")


static func ai_reason_name(reason_id: String) -> String:
	return {
		"lower_score": "ocena niższa od oczekiwania",
		"lower_score_than_wait": "ocena niższa od oczekiwania",
		"insufficient_resources": "niewystarczające środki",
		"insufficient_funds": "niewystarczające środki",
		"mandate_limit_exceeded": "przekroczony limit mandatu",
		"executor_not_authorized": "brak uprawnień wykonawcy",
		"outside_mandate": "poza zakresem mandatu",
		"not_permitted": "niedozwolone działanie",
		"mandate_expired": "minął termin mandatu",
		"no_legal_action": "brak legalnego działania",
		"already_in_force": "umowa już obowiązuje",
	}.get(reason_id, "inne ograniczenie")


var _entries: Array[Dictionary] = []
var _reports_by_id: Dictionary = {}
var _entries_by_event_id: Dictionary = {}
var _regional_signal_entries_by_id: Dictionary = {}
var _ai_decision_entries_by_id: Dictionary = {}
var _sorted_cache: Dictionary = {}
var _catalog
var _revision := 0


func configure(reports: Array[Dictionary], catalog,
		cancellation_reports: Array[Dictionary] = [],
		regional_signals: Array[Dictionary] = [],
		ai_decisions: Array[Dictionary] = []) -> void:
	_revision += 1
	_entries.clear()
	_reports_by_id.clear()
	_entries_by_event_id.clear()
	_regional_signal_entries_by_id.clear()
	_ai_decision_entries_by_id.clear()
	_sorted_cache.clear()
	_catalog = catalog
	add_reports(reports, cancellation_reports)
	set_regional_signals(regional_signals)
	set_ai_decisions(ai_decisions)


func add_reports(reports: Array[Dictionary], cancellation_reports: Array[Dictionary] = []) -> bool:
	var changed := false
	var added_entries: Array[Dictionary] = []
	for report: Dictionary in reports:
		if not Report.is_valid(report):
			continue
		var report_id := str(report.report_id)
		if _reports_by_id.has(report_id):
			continue
		var entry := build_entry(report, _catalog)
		_entries.append(entry)
		_reports_by_id[report_id] = entry
		_entries_by_event_id[str(entry.event_id)] = entry
		added_entries.append(entry)
		changed = true
	for report: Dictionary in cancellation_reports:
		if not CancellationReport.is_valid(report):
			continue
		var report_id := str(report.report_id)
		if _reports_by_id.has(report_id):
			continue
		var entry := build_cancellation_entry(report, _catalog)
		_entries.append(entry)
		_reports_by_id[report_id] = entry
		_entries_by_event_id[str(entry.event_id)] = entry
		added_entries.append(entry)
		changed = true
	if changed:
		_revision += 1
		for order_variant in _sorted_cache.keys():
			var order := str(order_variant)
			var additions := added_entries.duplicate()
			additions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return _precedes(a, b, order)
			)
			var existing: Array[Dictionary] = _sorted_cache[order]
			_sorted_cache[order] = _merge_sorted(existing, additions, order)
	return changed


func get_revision() -> int:
	return _revision


func get_entries() -> Array[Dictionary]:
	return _entries.duplicate()


func get_report_dictionaries() -> Array[Dictionary]:
	var reports: Array[Dictionary] = []
	for entry: Dictionary in _entries:
		if entry.has("report"):
			reports.append(entry.report)
	return reports


## Regional signals are current simulation state, not a second persisted event history.
## Replacing them removes resolved conditions and refreshes ongoing context under the same ID.
func set_regional_signals(signals: Array[Dictionary]) -> bool:
	var next_by_id: Dictionary = {}
	for signal_record: Dictionary in signals:
		var entry := build_regional_signal_entry(signal_record, _catalog)
		if entry.is_empty():
			continue
		next_by_id[str(entry.event_id)] = entry
	if next_by_id == _regional_signal_entries_by_id:
		return false
	var retained_entries: Array[Dictionary] = []
	for entry: Dictionary in _entries:
		if str(entry.get("event_type", "")) != EVENT_REGIONAL_PROBLEM:
			retained_entries.append(entry)
	_entries = retained_entries
	for entry: Dictionary in next_by_id.values():
		_entries.append(entry)
	_regional_signal_entries_by_id = next_by_id
	_entries_by_event_id.clear()
	for entry: Dictionary in _entries:
		_entries_by_event_id[str(entry.get("event_id", ""))] = entry
	_revision += 1
	_sorted_cache.clear()
	return true


func get_report_by_id(report_id: String) -> Dictionary:
	var entry: Dictionary = _reports_by_id.get(report_id, {})
	return entry.get("report", {})


func get_entry_by_report_id(report_id: String) -> Dictionary:
	return _reports_by_id.get(report_id, {})


func get_entry_by_event_id(event_id: String) -> Dictionary:
	return _entries_by_event_id.get(event_id, {})


## AI decisions are durable simulation history. Replacing this bounded set also
## keeps the journal in sync after loading a save.
func set_ai_decisions(decisions: Array[Dictionary]) -> bool:
	var next_by_id: Dictionary = {}
	for decision: Dictionary in decisions:
		var entry := build_ai_decision_entry(decision, _catalog)
		if not entry.is_empty():
			next_by_id[str(entry.event_id)] = entry
	if next_by_id == _ai_decision_entries_by_id:
		return false
	var retained_entries: Array[Dictionary] = []
	for entry: Dictionary in _entries:
		if str(entry.get("event_type", "")) != EVENT_AI_DECISION:
			retained_entries.append(entry)
	_entries = retained_entries
	for entry: Dictionary in next_by_id.values():
		_entries.append(entry)
	_ai_decision_entries_by_id = next_by_id
	_entries_by_event_id.clear()
	for entry: Dictionary in _entries:
		_entries_by_event_id[str(entry.get("event_id", ""))] = entry
	_revision += 1
	_sorted_cache.clear()
	return true


func add_ai_decision(decision: Dictionary) -> Dictionary:
	var entry := build_ai_decision_entry(decision, _catalog)
	if entry.is_empty():
		return {}
	var event_id := str(entry.event_id)
	if _ai_decision_entries_by_id.has(event_id):
		return {}
	_entries.append(entry)
	_ai_decision_entries_by_id[event_id] = entry
	_entries_by_event_id[event_id] = entry
	_revision += 1
	_sorted_cache.clear()
	return entry


static func build_ai_decision_entry(decision: Dictionary, catalog) -> Dictionary:
	var decision_id := str(decision.get("decision_id", ""))
	var occurrence_date := str(decision.get("date", ""))
	var country_id := str(decision.get("country_id", ""))
	var action_id := str(decision.get("action_id", ""))
	var goal_id := str(decision.get("goal_id", ""))
	var outcome := str(decision.get("outcome", ""))
	if decision_id.is_empty() or not DomainDate.is_valid(occurrence_date) \
			or country_id.is_empty() or action_id not in ["policy_housing", "policy_transport",
			"diplomacy_accept", "diplomacy_reject", "diplomacy_counter", "wait"] \
			or goal_id.is_empty() or outcome not in ["EXECUTED", "WAITED", "ESCALATED", "EXPIRED", "BLOCKED"]:
		return {}
	var region_id := str(decision.get("region_id", ""))
	var region_name := "Kraj " + country_id
	if catalog != null and not region_id.is_empty():
		var region = catalog.get_region(region_id)
		if region != null:
			region_name = GeographicNameResolver.region_name(region)
	var action_name := ai_action_name(action_id)
	var outcome_name := "wykonano" if outcome == "EXECUTED" else \
		"przekazano graczowi" if outcome == "ESCALATED" else \
		"wstrzymano" if outcome == "WAITED" else \
		"wygasło" if outcome == "EXPIRED" else "zablokowano"
	var rejected: Dictionary = decision.get("rejected_alternative", {})
	var rejected_text := ai_action_name(str(rejected.get("action_id", "")))
	if rejected.has("reason"):
		rejected_text += " (%s)" % ai_reason_name(str(rejected.reason))
	var summary := "%s · cel %s · koszt %s zł · alternatywa %s · %s" % [
		str(decision.get("rationale", "")), ai_goal_name(goal_id),
		Formatter.format_population(int(decision.get("cost_pln", 0))), rejected_text, outcome_name]
	return {"event_id": EVENT_AI_DECISION + ":" + decision_id,
		"event_type": EVENT_AI_DECISION,
		"occurrence_date": occurrence_date,
		"occurrence_ordinal": DomainDate.ordinal_day(occurrence_date),
		"country_id": country_id,
		"region_id": region_id,
		"region_name": region_name,
		"short_title": "Decyzja AI · %s · %s" % [action_name, country_id],
		"summary": summary,
		"report_id": EVENT_AI_DECISION + ":" + decision_id,
		"ai_decision": decision.duplicate(true),
		"_normalized_region_name": Filter.normalize_search(region_name)}


func get_sorted_entries(sort_order: String) -> Array[Dictionary]:
	var key := Filter.SORT_OLDEST if sort_order == Filter.SORT_OLDEST else Filter.SORT_NEWEST
	if _sorted_cache.has(key):
		return _sorted_cache[key]
	var sorted := _entries.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _precedes(a, b, key)
	)
	_sorted_cache[key] = sorted
	return sorted


static func build_entry(report: Dictionary, catalog) -> Dictionary:
	if not Report.is_valid(report):
		return {}
	var report_id := str(report.report_id)
	var region_id := str(report.region_id)
	var region_name := ""
	if catalog != null:
		var definition = catalog.get_region(region_id)
		if definition != null:
			region_name = GeographicNameResolver.region_name(definition)
	if region_name.is_empty():
		region_name = "Nieznany region"
	var scale := scale_name(str(report.investment_scale))
	var project_type := EffectPresentation.project_type_name(str(report.get("investment_type_id", "TRANSPORT")))
	var effect_text := EffectPresentation.report_effect_text(report)
	var delta := int(report.infrastructure_after) - int(report.infrastructure_before)
	var maintenance_delta := int(report.get("maintenance_cost_after_pln", 0)) \
		- int(report.get("maintenance_cost_before_pln", 0))
	var normalized_region_name := Filter.normalize_search(region_name)
	var summary := "%s · %s · %s" % [scale, project_type, effect_text]
	if str(report.get("investment_type_id", "TRANSPORT")) == "TRANSPORT":
		summary += " · utrzymanie %s zł/d" % signed_number(maintenance_delta)
	return {
		"event_id": EVENT_INVESTMENT_COMPLETED + ":" + report_id,
		"event_type": EVENT_INVESTMENT_COMPLETED,
		"occurrence_date": str(report.completion_date),
		"occurrence_ordinal": DomainDate.ordinal_day(str(report.completion_date)),
		"country_id": str(report.country_id),
		"region_id": region_id,
		"region_name": region_name,
		"short_title": "Ukończono inwestycję · %s" % region_name,
		"summary": summary,
		"report_id": report_id,
		"investment_scale": str(report.investment_scale),
		"scale_name": scale,
		"project_type_name": project_type,
		"project_effect_text": effect_text,
		"infrastructure_delta": delta,
		"report": report,
		"_normalized_region_name": normalized_region_name,
	}


static func build_cancellation_entry(report: Dictionary, catalog) -> Dictionary:
	if not CancellationReport.is_valid(report):
		return {}
	var report_id := str(report.report_id)
	var region_id := str(report.region_id)
	var region_name := ""
	if catalog != null:
		var definition = catalog.get_region(region_id)
		if definition != null:
			region_name = GeographicNameResolver.region_name(definition)
	if region_name.is_empty():
		region_name = "Nieznany region"
	var scale := scale_name(str(report.investment_scale))
	var normalized_region_name := Filter.normalize_search(region_name)
	return {
		"event_id": EVENT_INVESTMENT_CANCELLED + ":" + report_id,
		"event_type": EVENT_INVESTMENT_CANCELLED,
		"occurrence_date": str(report.cancellation_date),
		"occurrence_ordinal": DomainDate.ordinal_day(str(report.cancellation_date)),
		"country_id": str(report.country_id),
		"region_id": region_id,
		"region_name": region_name,
		"short_title": "Anulowano inwestycję · %s" % region_name,
		"summary": "%s · koszt %s zł · zwrot %s zł" % [scale,
			Formatter.format_population(int(report.cost_pln)),
			Formatter.format_population(int(report.refund_pln))],
		"report_id": report_id,
		"investment_scale": str(report.investment_scale),
		"scale_name": scale,
		"infrastructure_delta": 0,
		"refund_pln": int(report.refund_pln),
		"net_cost_pln": int(report.net_cost_pln),
		"report": report,
		"_normalized_region_name": normalized_region_name,
	}


static func build_regional_signal_entry(signal_record: Dictionary, catalog) -> Dictionary:
	var event_id := str(signal_record.get("event_id", ""))
	var signal_id := str(signal_record.get("signal_id", ""))
	var signal_type := str(signal_record.get("signal_type", ""))
	var occurrence_date := str(signal_record.get("occurrence_date", ""))
	var country_id := str(signal_record.get("country_id", ""))
	var region_id := str(signal_record.get("region_id", ""))
	if event_id.is_empty() or signal_id.is_empty() or country_id.is_empty() \
			or not REGIONAL_SIGNAL_TYPES.has(signal_type) \
			or not signal_id.begins_with(signal_type + ":") \
			or not DomainDate.is_valid(occurrence_date):
		return {}
	var region_name := str(signal_record.get("region_name", "")).strip_edges()
	if not region_id.is_empty() and catalog != null:
		var definition = catalog.get_region(region_id)
		if definition != null and not GeographicNameResolver.region_name(definition).is_empty():
			region_name = GeographicNameResolver.region_name(definition)
	if region_name.is_empty():
		region_name = "Kraj %s" % country_id if region_id.is_empty() else "Nieznany region"
	var title := str(signal_record.get("title",
		signal_record.get("short_title", "Sygnał regionalny")))
	var evaluation_status := str(signal_record.get("evaluation_status", "confirmed"))
	var summary := str(signal_record.get("context", ""))
	if signal_type == "blocked_housing_capacity":
		summary += "\nPojemność wynika ze scenariusza i ukończonych projektów. Projekt mieszkaniowy może ją zwiększyć po ukończeniu, ale nie tworzy ludności; migracje rozliczane są przy zamknięciu miesiąca."
	if evaluation_status == "unavailable":
		summary += "\nBrak danych do oceny od %s; ostatnia potwierdzona ocena: %s." % [
			str(signal_record.get("evaluation_unavailable_since_date", "")),
			str(signal_record.get("evaluation_date", occurrence_date))]
	return {"event_id": event_id, "event_type": EVENT_REGIONAL_PROBLEM,
		"signal_id": signal_id, "signal_type": signal_type,
		"scope": str(signal_record.get("scope", "region")),
		"occurrence_date": occurrence_date,
		"occurrence_ordinal": DomainDate.ordinal_day(occurrence_date),
		"country_id": country_id, "region_id": region_id, "region_name": region_name,
		"short_title": title, "summary": summary,
		"report_id": event_id, "metric_id": str(signal_record.get("metric_id", "")),
		"metric_label": str(signal_record.get("metric_label", "")),
		"metric_value": signal_record.get("metric_value"),
		"threshold": signal_record.get("threshold"),
		"threshold_label": str(signal_record.get("threshold_label", "")),
		"context": str(signal_record.get("context", "")),
		"evaluation_date": str(signal_record.get("evaluation_date", occurrence_date)),
		"period_start_date": str(signal_record.get("period_start_date", occurrence_date)),
		"period_end_date": str(signal_record.get("period_end_date", occurrence_date)),
		"condition_change": str(signal_record.get("condition_change", "persisted")),
		"evaluation_status": evaluation_status,
		"evaluation_unavailable_since_date": str(signal_record.get(
			"evaluation_unavailable_since_date", "")),
		"signal": signal_record.duplicate(true),
		"_normalized_region_name": Filter.normalize_search(region_name)}


static func scale_name(value: String) -> String:
	return EffectPresentation.scale_name(value)


static func signed_number(value: int) -> String:
	if value > 0:
		return "+%s" % value
	if value < 0:
		return "−%s" % absi(value)
	return "0"


static func _precedes(a: Dictionary, b: Dictionary, order: String) -> bool:
	var a_date := str(a.get("occurrence_date", ""))
	var b_date := str(b.get("occurrence_date", ""))
	if a_date != b_date:
		return a_date > b_date if order == Filter.SORT_NEWEST else a_date < b_date
	var a_region := str(a.get("_normalized_region_name", ""))
	var b_region := str(b.get("_normalized_region_name", ""))
	if a_region != b_region:
		return a_region < b_region
	var a_region_id := str(a.get("region_id", ""))
	var b_region_id := str(b.get("region_id", ""))
	if a_region_id != b_region_id:
		return a_region_id < b_region_id
	var a_report_id := str(a.get("report_id", a.get("event_id", "")))
	var b_report_id := str(b.get("report_id", b.get("event_id", "")))
	return a_report_id < b_report_id


static func _merge_sorted(existing: Array[Dictionary], additions: Array[Dictionary],
		order: String) -> Array[Dictionary]:
	var merged: Array[Dictionary] = []
	merged.resize(existing.size() + additions.size())
	var existing_index := 0
	var added_index := 0
	var merged_index := 0
	while existing_index < existing.size() and added_index < additions.size():
		if _precedes(existing[existing_index], additions[added_index], order):
			merged[merged_index] = existing[existing_index]
			existing_index += 1
		else:
			merged[merged_index] = additions[added_index]
			added_index += 1
		merged_index += 1
	while existing_index < existing.size():
		merged[merged_index] = existing[existing_index]
		existing_index += 1
		merged_index += 1
	while added_index < additions.size():
		merged[merged_index] = additions[added_index]
		added_index += 1
		merged_index += 1
	return merged
