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


func clear() -> void:
	search_text = ""
	region_id = ""
	investment_scale = ""
	period = PERIOD_ALL
	sort_order = SORT_NEWEST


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


func filter_entries(entries: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var query := normalize_search(search_text)
	var date_range := _date_range()
	for entry: Dictionary in entries:
		if not region_id.is_empty() and str(entry.get("region_id", "")) != region_id:
			continue
		if not investment_scale.is_empty() \
				and str(entry.get("investment_scale", "")) != investment_scale:
			continue
		if not _matches_period(entry, date_range):
			continue
		if not query.is_empty():
			var normalized_region_name := str(entry.get("_normalized_region_name", ""))
			if normalized_region_name.is_empty():
				normalized_region_name = normalize_search(str(entry.get("region_name", "")))
			if not normalized_region_name.contains(query):
				continue
		result.append(entry)
	return result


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


func _matches_period(entry: Dictionary, date_range: Vector2i) -> bool:
	if period == PERIOD_ALL:
		return true
	var occurrence_date := str(entry.get("occurrence_date", ""))
	if not DomainDate.is_valid(occurrence_date) or not DomainDate.is_valid(current_date):
		return false
	if period == PERIOD_CURRENT_YEAR:
		return occurrence_date.substr(0, 4) == current_date.substr(0, 4)
	var occurrence_ordinal := DomainDate.ordinal_day(occurrence_date)
	return occurrence_ordinal >= date_range.x and occurrence_ordinal <= date_range.y


func _date_range() -> Vector2i:
	if not DomainDate.is_valid(current_date):
		return Vector2i(-1, -1)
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
