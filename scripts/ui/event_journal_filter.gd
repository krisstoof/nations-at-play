extends RefCounted
class_name EventJournalFilter

const DomainDate = preload("res://scripts/domain/domain_date.gd")

## The display limit is deliberately separate from the campaign's saved history.
const PAGE_SIZE := 100

const PERIOD_ALL := "ALL"
const PERIOD_30_DAYS := "30_DAYS"
const PERIOD_90_DAYS := "90_DAYS"
const PERIOD_365_DAYS := "365_DAYS"
const PERIOD_CURRENT_YEAR := "CURRENT_YEAR"

const SORT_NEWEST := "NEWEST"
const SORT_OLDEST := "OLDEST"

var search_text := ""
var region_id := ""
var investment_scale := ""
var period := PERIOD_ALL
var sort_order := SORT_NEWEST
var current_date := ""

## True only when the matching event IDs changed since the previous query.
var result_set_changed := true

var _base_entries: Array[Dictionary] = []
var _base_ordinals: Array[int] = []
var _cached_results: Array[Dictionary] = []
var _cache_ready := false
var _cache_search := ""
var _cache_region_id := ""
var _cache_investment_scale := ""
var _cache_sort_order := ""
var _cache_source_revision := -1
var _cache_source_count := 0
var _base_ordinals_monotonic := true
var _cached_first_id := ""
var _cached_last_id := ""
var _cached_result_count := -1
var _cached_signature_valid := false
var _pending_result_change := false


func clear() -> void:
	search_text = ""
	region_id = ""
	investment_scale = ""
	period = PERIOD_ALL
	sort_order = SORT_NEWEST
	invalidate_cache()


func invalidate_cache() -> void:
	_cache_ready = false
	_cached_signature_valid = false
	_pending_result_change = false
	result_set_changed = true


func set_current_date(value: String) -> bool:
	if not DomainDate.is_valid(value) or value == current_date:
		return false
	var previous_date := current_date
	current_date = value
	if period == PERIOD_ALL:
		return false
	if period == PERIOD_CURRENT_YEAR:
		return not DomainDate.is_valid(previous_date) \
			or previous_date.substr(0, 4) != current_date.substr(0, 4)
	return true


func filter_entries(entries: Array[Dictionary], source_revision: int = -1) -> Array[Dictionary]:
	var context_changed := not _cache_ready or not _matches_cached_context()
	var source_changed := source_revision >= 0 \
		and source_revision != _cache_source_revision
	if source_revision < 0:
		# Callers without a revision token cannot tell a replacement array from an
		# in-place campaign change, so keep the public fallback fully defensive.
		source_changed = true
	if context_changed or source_changed:
		_rebuild_base(entries, source_revision)
	return _filter_cached_base()


## Add just-arrived report entries to a warm cache. This keeps the rolling
## period result incremental during simulation without rescanning old history.
func add_entries_to_cache(entries: Array[Dictionary], previous_revision: int,
		new_revision: int) -> void:
	if not _cache_ready or previous_revision != _cache_source_revision \
			or not _matches_cached_context() or new_revision != previous_revision + 1:
		_cache_ready = false
		_cached_signature_valid = false
		result_set_changed = true
		return
	for entry: Dictionary in entries:
		_cache_source_count += 1
		if not _matches_non_time_filters(entry, _cache_search):
			continue
		var ordinal := _entry_ordinal(entry)
		_insert_base_entry(entry, ordinal)
		if period == PERIOD_ALL:
			_cached_first_id = str(_base_entries[0].get("event_id", ""))
			_cached_last_id = str(_base_entries[-1].get("event_id", ""))
			_cached_result_count = _base_entries.size()
			_cached_signature_valid = true
			_pending_result_change = true
		elif _matches_current_period(ordinal):
			_insert_cached_result(entry)
	_cache_source_revision = new_revision


static func normalize_search(value: String) -> String:
	var normalized := value.strip_edges().to_lower()
	for pair: Array in [
		["ą", "a"], ["ć", "c"], ["ę", "e"], ["ł", "l"], ["ń", "n"],
		["ó", "o"], ["ś", "s"], ["ź", "z"], ["ż", "z"],
		["\t", " "], ["\r", " "], ["\n", " "],
	]:
		normalized = normalized.replace(pair[0], pair[1])
	while normalized.contains("  "):
		normalized = normalized.replace("  ", " ")
	return normalized


static func page_count(result_count: int) -> int:
	return maxi(1, ceili(float(maxi(0, result_count)) / PAGE_SIZE))


static func page_entries(entries: Array[Dictionary], page_number: int) -> Array[Dictionary]:
	var page_total := page_count(entries.size())
	var safe_page := clampi(page_number, 1, page_total)
	var first_index := (safe_page - 1) * PAGE_SIZE
	var last_index := mini(first_index + PAGE_SIZE, entries.size())
	return entries.slice(first_index, last_index)


static func pagination(result_count: int, page_number: int) -> Dictionary:
	var page_total := page_count(result_count)
	var safe_page := clampi(page_number, 1, page_total)
	var first_index := (safe_page - 1) * PAGE_SIZE
	return {
		"page": safe_page,
		"page_count": page_total,
		"first": first_index + 1 if result_count > 0 else 0,
		"last": mini(first_index + PAGE_SIZE, result_count),
		"total": result_count,
	}


func _matches_cached_context() -> bool:
	return _cache_search == normalize_search(search_text) \
		and _cache_region_id == region_id \
		and _cache_investment_scale == investment_scale \
		and _cache_sort_order == sort_order


func _rebuild_base(entries: Array[Dictionary], source_revision: int) -> void:
	_base_entries.clear()
	_base_ordinals.clear()
	_cached_results.clear()
	_cache_search = normalize_search(search_text)
	_cache_region_id = region_id
	_cache_investment_scale = investment_scale
	_cache_sort_order = sort_order
	_cache_source_revision = source_revision
	_cache_source_count = entries.size()
	_base_ordinals_monotonic = true
	for entry: Dictionary in entries:
		if not _matches_non_time_filters(entry, _cache_search):
			continue
		var ordinal := _entry_ordinal(entry)
		_base_entries.append(entry)
		_base_ordinals.append(ordinal)
		if ordinal < 0:
			_base_ordinals_monotonic = false
	for index in range(1, _base_ordinals.size()):
		var previous := _base_ordinals[index - 1]
		var current := _base_ordinals[index]
		if sort_order == SORT_NEWEST and previous < current \
				or sort_order == SORT_OLDEST and previous > current:
			_base_ordinals_monotonic = false
	_cache_ready = true
	_cached_signature_valid = false
	_pending_result_change = false


func _filter_cached_base() -> Array[Dictionary]:
	var start_index := 0
	var end_index := _base_entries.size()
	var valid_range := period == PERIOD_ALL
	if period != PERIOD_ALL:
		var range := _date_range()
		if range.x >= 0 and range.y >= range.x:
			valid_range = true
			if _base_ordinals_monotonic:
				var bounds := _find_date_bounds(range)
				start_index = bounds.x
				end_index = bounds.y
			else:
				var matching: Array[Dictionary] = []
				for index in _base_entries.size():
					var ordinal := _base_ordinals[index]
					if ordinal >= range.x and ordinal <= range.y:
						matching.append(_base_entries[index])
				return _cache_result(matching)
		else:
			valid_range = false
	if not valid_range:
		return _cache_result([])
	if period == PERIOD_ALL:
		return _cache_result(_base_entries)
	return _cache_result(_base_entries.slice(start_index, end_index), start_index, end_index)


func _cache_result(candidate: Array[Dictionary], start_index: int = -1,
		end_index: int = -1) -> Array[Dictionary]:
	var first_id := str(candidate[0].get("event_id", "")) if not candidate.is_empty() else ""
	var last_id := str(candidate[-1].get("event_id", "")) if not candidate.is_empty() else ""
	var candidate_count := candidate.size()
	if _cached_signature_valid and first_id == _cached_first_id \
			and last_id == _cached_last_id and candidate_count == _cached_result_count:
		result_set_changed = _pending_result_change
		_pending_result_change = false
		return _cached_results
	_cached_results = candidate
	_cached_first_id = first_id
	_cached_last_id = last_id
	_cached_result_count = candidate_count
	_cached_signature_valid = true
	result_set_changed = true
	_pending_result_change = false
	return _cached_results


func _find_date_bounds(date_range: Vector2i) -> Vector2i:
	var start := 0
	var finish := _base_ordinals.size()
	if sort_order == SORT_NEWEST:
		var low := start
		var high := finish
		while low < high:
			var middle := (low + high) / 2
			if _base_ordinals[middle] <= date_range.y:
				high = middle
			else:
				low = middle + 1
		start = low
		low = start
		high = finish
		while low < high:
			var middle := (low + high) / 2
			if _base_ordinals[middle] < date_range.x:
				high = middle
			else:
				low = middle + 1
		finish = low
	else:
		var low := start
		var high := finish
		while low < high:
			var middle := (low + high) / 2
			if _base_ordinals[middle] < date_range.x:
				low = middle + 1
			else:
				high = middle
		start = low
		low = start
		high = finish
		while low < high:
			var middle := (low + high) / 2
			if _base_ordinals[middle] <= date_range.y:
				low = middle + 1
			else:
				high = middle
		finish = low
	return Vector2i(start, finish)


func _date_range() -> Vector2i:
	if not DomainDate.is_valid(current_date):
		return Vector2i(-1, -1)
	if period == PERIOD_CURRENT_YEAR:
		var year := int(current_date.substr(0, 4))
		return Vector2i(DomainDate.ordinal_day("%04d-01-01" % year),
			DomainDate.ordinal_day("%04d-12-31" % year))
	var days := 0
	match period:
		PERIOD_30_DAYS:
			days = 30
		PERIOD_90_DAYS:
			days = 90
		PERIOD_365_DAYS:
			days = 365
		_:
			return Vector2i(-1, -1)
	var last_day := DomainDate.ordinal_day(current_date)
	return Vector2i(maxi(0, last_day - days + 1), last_day)


func _matches_non_time_filters(entry: Dictionary, query: String) -> bool:
	if not region_id.is_empty() and str(entry.get("region_id", "")) != region_id:
		return false
	if not investment_scale.is_empty() \
			and str(entry.get("investment_scale", "")) != investment_scale:
		return false
	if query.is_empty():
		return true
	var normalized_region_name := str(entry.get("_normalized_region_name", ""))
	if normalized_region_name.is_empty():
		normalized_region_name = normalize_search(str(entry.get("region_name", "")))
	var searchable_text := normalize_search("%s %s %s" % [
		str(entry.get("short_title", "")), str(entry.get("summary", "")), normalized_region_name])
	return searchable_text.contains(query)


func _entry_ordinal(entry: Dictionary) -> int:
	if entry.has("occurrence_ordinal"):
		return int(entry.occurrence_ordinal)
	return DomainDate.ordinal_day(str(entry.get("occurrence_date", "")))


func _matches_current_period(ordinal: int) -> bool:
	if period == PERIOD_ALL:
		return true
	if ordinal < 0 or not DomainDate.is_valid(current_date):
		return false
	var date_range := _date_range()
	return ordinal >= date_range.x and ordinal <= date_range.y


func _insert_base_entry(entry: Dictionary, ordinal: int) -> void:
	var low := 0
	var high := _base_entries.size()
	while low < high:
		var middle := (low + high) / 2
		if _entry_precedes(_base_entries[middle], entry, sort_order):
			low = middle + 1
		else:
			high = middle
	_base_entries.insert(low, entry)
	_base_ordinals.insert(low, ordinal)
	if ordinal < 0:
		_base_ordinals_monotonic = false


func _insert_cached_result(entry: Dictionary) -> void:
	var low := 0
	var high := _cached_results.size()
	while low < high:
		var middle := (low + high) / 2
		if _entry_precedes(_cached_results[middle], entry, sort_order):
			low = middle + 1
		else:
			high = middle
	_cached_results.insert(low, entry)
	_cached_first_id = str(_cached_results[0].get("event_id", ""))
	_cached_last_id = str(_cached_results[-1].get("event_id", ""))
	_cached_result_count = _cached_results.size()
	_cached_signature_valid = true
	_pending_result_change = true


func _entry_precedes(a: Dictionary, b: Dictionary, order: String) -> bool:
	var a_date := str(a.get("occurrence_date", ""))
	var b_date := str(b.get("occurrence_date", ""))
	if a_date != b_date:
		return a_date > b_date if order == SORT_NEWEST else a_date < b_date
	var a_region := str(a.get("_normalized_region_name", ""))
	var b_region := str(b.get("_normalized_region_name", ""))
	if a_region != b_region:
		return a_region < b_region
	var a_region_id := str(a.get("region_id", ""))
	var b_region_id := str(b.get("region_id", ""))
	if a_region_id != b_region_id:
		return a_region_id < b_region_id
	return str(a.get("report_id", "")) < str(b.get("report_id", ""))
