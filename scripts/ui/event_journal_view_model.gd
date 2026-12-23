extends RefCounted
class_name EventJournalViewModel

const Report = preload("res://scripts/domain/world/investment_completion_report.gd")
const CancellationReport = preload("res://scripts/domain/world/investment_cancellation_report.gd")
const Filter = preload("res://scripts/ui/event_journal_filter.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")
const Formatter = preload("res://scripts/ui/region_info_view_model.gd")

const EVENT_INVESTMENT_COMPLETED := "INVESTMENT_COMPLETED"
const EVENT_INVESTMENT_CANCELLED := "INVESTMENT_CANCELLED"

var _entries: Array[Dictionary] = []
var _reports_by_id: Dictionary = {}
var _entries_by_event_id: Dictionary = {}
var _sorted_cache: Dictionary = {}
var _catalog
var _revision := 0


func configure(reports: Array[Dictionary], catalog,
		cancellation_reports: Array[Dictionary] = []) -> void:
	_revision += 1
	_entries.clear()
	_reports_by_id.clear()
	_entries_by_event_id.clear()
	_sorted_cache.clear()
	_catalog = catalog
	add_reports(reports, cancellation_reports)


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
		reports.append(entry.report)
	return reports


func get_report_by_id(report_id: String) -> Dictionary:
	var entry: Dictionary = _reports_by_id.get(report_id, {})
	return entry.get("report", {})


func get_entry_by_report_id(report_id: String) -> Dictionary:
	return _reports_by_id.get(report_id, {})


func get_entry_by_event_id(event_id: String) -> Dictionary:
	return _entries_by_event_id.get(event_id, {})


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
			region_name = str(definition.name).strip_edges()
	if region_name.is_empty():
		region_name = "Nieznany region"
	var scale := scale_name(str(report.investment_scale))
	var delta := int(report.infrastructure_after) - int(report.infrastructure_before)
	var delta_text := signed_number(delta)
	var maintenance_delta := int(report.get("maintenance_cost_after_pln", 0)) \
		- int(report.get("maintenance_cost_before_pln", 0))
	var normalized_region_name := Filter.normalize_search(region_name)
	return {
		"event_id": EVENT_INVESTMENT_COMPLETED + ":" + report_id,
		"event_type": EVENT_INVESTMENT_COMPLETED,
		"occurrence_date": str(report.completion_date),
		"occurrence_ordinal": DomainDate.ordinal_day(str(report.completion_date)),
		"country_id": str(report.country_id),
		"region_id": region_id,
		"region_name": region_name,
		"short_title": "Ukończono inwestycję · %s" % region_name,
		"summary": "%s · %s pkt infrastruktury · utrzymanie %s zł/d" % [
			scale, delta_text, signed_number(maintenance_delta)],
		"report_id": report_id,
		"investment_scale": str(report.investment_scale),
		"scale_name": scale,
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
			region_name = str(definition.name).strip_edges()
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


static func scale_name(value: String) -> String:
	return {
		"SMALL": "Mała inwestycja infrastrukturalna",
		"MEDIUM": "Średnia inwestycja infrastrukturalna",
		"LARGE": "Duża inwestycja infrastrukturalna",
	}.get(value, "Inwestycja infrastrukturalna")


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
	return str(a.get("report_id", "")) < str(b.get("report_id", ""))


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
