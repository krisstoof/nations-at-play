extends SceneTree

const Report = preload("res://scripts/domain/world/investment_completion_report.gd")
const CancellationReport = preload("res://scripts/domain/world/investment_cancellation_report.gd")
const ViewModel = preload("res://scripts/ui/event_journal_view_model.gd")
const EffectPresentation = preload("res://scripts/ui/investment_effect_presentation.gd")
const Filter = preload("res://scripts/ui/event_journal_filter.gd")
const DomainDate = preload("res://scripts/domain/domain_date.gd")

var _checks := 0
var _failures := 0


class RegionDefinition:
	extends RefCounted
	var id := ""
	var name := ""
	var country_id := "T"

	func _init(region_id: String, region_name: String, country: String = "T") -> void:
		id = region_id
		name = region_name
		country_id = country


class Catalog:
	extends RefCounted
	var regions: Dictionary = {}

	func add_region(region_id: String, name: String, country: String = "T") -> void:
		regions[region_id] = RegionDefinition.new(region_id, name, country)

	func get_region(region_id: String):
		return regions.get(region_id)


func _initialize() -> void:
	_run()
	print("Event journal model tests: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _run() -> void:
	var catalog := Catalog.new()
	catalog.add_region("R1", "Łódzkie")
	catalog.add_region("R2", "Śląskie")
	catalog.add_region("R3", "Mazowieckie")
	var model := ViewModel.new()
	model.configure([], catalog)
	_check(model.get_entries().is_empty(), "empty history produces no entries")
	_check(model.get_sorted_entries(Filter.SORT_NEWEST).is_empty(), "empty history sorts safely")

	var single := _make_report("one", "R3", "2025-01-01", "SMALL", 2)
	single["maintenance_cost_after_pln"] = 2_000
	var original := single.duplicate(true)
	model.configure([single], catalog)
	var single_entries := model.get_entries()
	_check(single_entries.size() == 1, "one report creates one presentation entry")
	_check(single_entries[0].event_id == "INVESTMENT_COMPLETED:one"
		and single_entries[0].event_type == "INVESTMENT_COMPLETED"
		and single_entries[0].report_id == "one", "entry uses a stable type and source report ID")
	_check(single_entries[0].occurrence_date == "2025-01-01"
		and single_entries[0].country_id == "T" and single_entries[0].region_id == "R3"
		and single_entries[0].region_name == "Mazowieckie", "entry exposes date and catalog names")
	_check(single_entries[0].occurrence_ordinal == DomainDate.ordinal_day("2025-01-01"),
		"presentation entry caches its Gregorian ordinal once")
	_check(single_entries[0].summary.contains("Mała")
		and single_entries[0].summary.contains("Transport")
		and single_entries[0].summary.contains("+2 pkt infrastruktury")
		and single_entries[0].summary.contains("utrzymanie")
		and single_entries[0].summary.contains("zł/d"),
		"transport entry summarizes its infrastructure delta and separate upkeep cause")
	var economic_report := _make_report("economic", "R1", "2025-01-02", "SMALL", 0, "ECONOMIC_SITE")
	var economic_entry: Dictionary = ViewModel.build_entry(economic_report, catalog)
	_check(economic_entry.summary.contains("Teren inwestycyjny")
		and economic_entry.summary.contains("+25 pb bonusu zatrudnienia")
		and not economic_entry.summary.contains("infrastruktury"),
		"economic site history describes its employment effect")
	var housing_report := _make_report("housing", "R1", "2025-01-03", "SMALL", 0, "HOUSING")
	var housing_project_entry: Dictionary = ViewModel.build_entry(housing_report, catalog)
	_check(housing_project_entry.summary.contains("Mieszkania")
		and housing_project_entry.summary.contains("+500 miejsc mieszkaniowych")
		and EffectPresentation.map_marker_caption(housing_report).contains("+500 miejsc"),
		"housing history and map marker describe added resident capacity")
	_check(single == original, "preparing and reading an entry does not mutate its report")
	var missing_region := _make_report("missing-region", "NO-CATALOG-ENTRY", "2025-01-01", "SMALL", 2)
	_check(ViewModel.build_entry(missing_region, catalog).region_name == "Nieznany region",
		"missing catalog names use a safe user-facing fallback")
	var cancellation := CancellationReport.create({"order_id": "investment-00000001",
		"region_id": "R1", "country_id": "T", "investment_scale": "SMALL",
		"start_date": "2025-01-01", "cost_pln": 50_000_000,
		"duration_days": 30, "completed_days": 29}, "2025-01-30", 1_333_333).to_dictionary()
	var cancellation_entry: Dictionary = ViewModel.build_cancellation_entry(cancellation, catalog)
	_check(cancellation_entry.event_id == "INVESTMENT_CANCELLED:investment-00000001"
		and cancellation_entry.event_type == ViewModel.EVENT_INVESTMENT_CANCELLED
		and cancellation_entry.occurrence_date == "2025-01-30"
		and cancellation_entry.region_name == "Łódzkie"
		and cancellation_entry.report.cost_pln == 50_000_000
		and cancellation_entry.report.refund_pln == 1_333_333
		and cancellation_entry.infrastructure_delta == 0,
		"cancellation journal entry preserves its date, financial result and lack of an infrastructure effect")
	model.configure([single], catalog, [cancellation])
	_check(model.get_entries().size() == 2
		and model.get_entry_by_event_id("INVESTMENT_CANCELLED:investment-00000001").report == cancellation,
		"configuration restores completion and cancellation entries in one campaign history")
	_check(not model.add_reports([], [cancellation]),
		"incremental cancellation history deduplicates the same order ID")
	var regional_signal := {"signal_id": "negative_net_migration:R1:T",
		"event_id": "REGIONAL_PROBLEM:negative_net_migration:R1:T:2025-01-31",
		"signal_type": "negative_net_migration", "scope": "region",
		"country_id": "T", "region_id": "R1", "region_name": "Łódzkie",
		"title": "Odpływ netto · Łódzkie", "metric_id": "net_migration_people",
		"metric_label": "Saldo migracji", "metric_value": -20, "threshold": 0,
		"threshold_label": "saldo < 0 osób", "context": "Napływ 0, odpływ 20.",
		"occurrence_date": "2025-01-31", "evaluation_date": "2025-01-31",
		"period_start_date": "2025-01-01", "period_end_date": "2025-01-31",
		"condition_change": "started"}
	model.configure([single], catalog, [cancellation], [regional_signal])
	var signal_entry := model.get_entry_by_event_id(regional_signal.event_id)
	_check(signal_entry.get("event_type") == ViewModel.EVENT_REGIONAL_PROBLEM
		and signal_entry.get("region_name") == "Łódzkie"
		and signal_entry.get("metric_label") == "Saldo migracji"
		and signal_entry.get("summary") == regional_signal.context,
		"current regional signal appears in the shared event journal with metric, context, place, and date")
	_check(model.get_entries().size() == 3 and model.get_report_dictionaries().size() == 2,
		"current signals share journal presentation without entering the saved investment report history")
	var housing_explanation_signal: Dictionary = regional_signal.duplicate(true)
	housing_explanation_signal["signal_id"] = "blocked_housing_capacity:R1:T"
	housing_explanation_signal["event_id"] = "REGIONAL_PROBLEM:blocked_housing_capacity:R1:T:2025-01-31"
	housing_explanation_signal["signal_type"] = "blocked_housing_capacity"
	housing_explanation_signal["title"] = "Brak wolnej pojemności · Łódzkie"
	housing_explanation_signal["metric_label"] = "Wolna pojemność mieszkaniowa"
	var housing_entry: Dictionary = ViewModel.build_regional_signal_entry(
		housing_explanation_signal, catalog)
	_check(housing_entry.summary.contains("Projekt mieszkaniowy może ją zwiększyć")
		and housing_entry.summary.contains("nie tworzy ludności"),
		"housing signal explains the completed effect without promising population growth")
	var persistent_signal: Dictionary = regional_signal.duplicate(true)
	persistent_signal["context"] = "Napływ 0, odpływ 22."
	persistent_signal["metric_value"] = -22
	persistent_signal["occurrence_date"] = "2025-01-31"
	persistent_signal["evaluation_date"] = "2025-02-28"
	persistent_signal["period_start_date"] = "2025-02-01"
	persistent_signal["period_end_date"] = "2025-02-28"
	persistent_signal["condition_change"] = "persisted"
	var revision_before_signal_refresh := model.get_revision()
	_check(model.set_regional_signals([persistent_signal])
		and model.get_entry_by_event_id(regional_signal.event_id).context == persistent_signal.context
		and model.get_entry_by_event_id(regional_signal.event_id).metric_value == -22
		and model.get_entries().size() == 3
		and model.get_revision() == revision_before_signal_refresh + 1,
		"a continuing signal refreshes its current context under the original occurrence ID")
	var revision_after_signal_refresh := model.get_revision()
	_check(not model.set_regional_signals([persistent_signal])
		and model.get_revision() == revision_after_signal_refresh,
		"an unchanged signal update is deduplicated by the journal model")
	var unavailable_signal: Dictionary = persistent_signal.duplicate(true)
	unavailable_signal["evaluation_status"] = "unavailable"
	unavailable_signal["evaluation_unavailable_since_date"] = "2025-03-31"
	_check(model.set_regional_signals([unavailable_signal])
		and model.get_entry_by_event_id(regional_signal.event_id).summary.contains("Brak danych do oceny")
		and model.get_entry_by_event_id(regional_signal.event_id).evaluation_status == "unavailable",
		"missing evaluation data is included in the journal entry and tooltip summary")
	_check(model.set_regional_signals([]) and model.get_entries().size() == 2,
		"a resolved signal closes and disappears from the current journal list")
	var returned_signal: Dictionary = persistent_signal.duplicate(true)
	returned_signal["event_id"] = "REGIONAL_PROBLEM:negative_net_migration:R1:T:2025-03-31"
	returned_signal["occurrence_date"] = "2025-03-31"
	returned_signal["evaluation_date"] = "2025-03-31"
	returned_signal["period_start_date"] = "2025-03-01"
	returned_signal["period_end_date"] = "2025-03-31"
	returned_signal["condition_change"] = "started"
	_check(model.set_regional_signals([returned_signal])
		and model.get_entry_by_event_id(returned_signal.event_id).get("occurrence_date") == "2025-03-31",
		"a signal that returns after resolution gets one new journal occurrence")

	var reports: Array[Dictionary] = [
		_make_report("z-last", "R2", "2025-02-01", "LARGE", 10),
		_make_report("b-same", "R1", "2025-02-01", "MEDIUM", 5),
		_make_report("a-same", "R1", "2025-02-01", "SMALL", 2),
		_make_report("old", "R3", "2025-01-01", "SMALL", 2),
	]
	model.configure(reports, catalog)
	var newest := model.get_sorted_entries(Filter.SORT_NEWEST)
	_check(newest.size() == 4 and newest[0].report_id == "a-same"
		and newest[1].report_id == "b-same" and newest[2].report_id == "z-last"
		and newest[3].report_id == "old", "newest sort is stable by region name and report ID")
	var oldest := model.get_sorted_entries(Filter.SORT_OLDEST)
	_check(oldest[0].report_id == "old" and oldest[1].report_id == "a-same"
		and oldest[2].report_id == "b-same" and oldest[3].report_id == "z-last",
		"oldest sort preserves the same deterministic tie order")
	_check(newest[0].region_name == "Łódzkie", "tie ordering uses the catalog region name")
	var incremental := _make_report("incremental-new", "R3", "2025-03-01", "SMALL", 2)
	_check(model.add_reports([incremental]), "new reports update an existing presentation model")
	var newest_after_increment := model.get_sorted_entries(Filter.SORT_NEWEST)
	var oldest_after_increment := model.get_sorted_entries(Filter.SORT_OLDEST)
	_check(newest_after_increment[0].report_id == "incremental-new"
		and oldest_after_increment[-1].report_id == "incremental-new",
		"cached newest and oldest orders merge newly arrived reports deterministically")

	var filter := Filter.new()
	filter.current_date = "2025-02-01"
	filter.region_id = "R1"
	_check(filter.filter_entries(newest).size() == 2, "region filter selects both matching reports")
	filter.region_id = ""
	filter.investment_scale = "LARGE"
	_check(filter.filter_entries(newest).size() == 1
		and filter.filter_entries(newest)[0].report_id == "z-last", "scale filter uses the report value")
	filter.region_id = "R1"
	_check(filter.filter_entries(newest).is_empty(), "region and scale filters combine with AND")
	filter.region_id = ""
	filter.investment_scale = ""
	filter.search_text = "  lodzkie  "
	_check(filter.filter_entries(newest).size() == 2, "search trims edges and ignores Polish diacritics")
	filter.search_text = "SLASK"
	_check(filter.filter_entries(newest).size() == 1
		and filter.filter_entries(newest)[0].region_name == "Śląskie", "search ignores case and Polish diacritics")
	filter.search_text = "region-404"
	_check(filter.filter_entries(newest).is_empty(), "an unmatched search returns an empty result")
	filter.clear()
	_check(filter.search_text.is_empty() and filter.region_id.is_empty()
		and filter.investment_scale.is_empty() and filter.period == Filter.PERIOD_ALL
		and filter.sort_order == Filter.SORT_NEWEST, "clear resets all filter and sort criteria")

	var date_reports: Array[Dictionary] = [
		_make_report("d-current", "R3", "2024-03-01", "SMALL", 2),
		_make_report("d-first", "R3", "2024-02-01", "SMALL", 2),
		_make_report("d-before", "R3", "2024-01-31", "SMALL", 2),
		_make_report("d-year", "R3", "2023-12-31", "SMALL", 2),
		_make_report("d-future", "R3", "2024-12-31", "SMALL", 2),
	]
	model.configure(date_reports, catalog)
	filter.current_date = "2024-03-01"
	filter.period = Filter.PERIOD_30_DAYS
	_check(filter.filter_entries(model.get_sorted_entries(Filter.SORT_NEWEST)).size() == 2,
		"last 30 days includes today and the 29 previous days across leap February")
	filter.period = Filter.PERIOD_90_DAYS
	_check(filter.filter_entries(model.get_sorted_entries(Filter.SORT_NEWEST)).size() == 4,
		"last 90 days uses simulation dates across a month boundary")
	filter.period = Filter.PERIOD_CURRENT_YEAR
	_check(filter.filter_entries(model.get_sorted_entries(Filter.SORT_NEWEST)).size() == 4,
		"current year keeps its full-year semantics, including later dates in that year")
	_check(filter.set_current_date("2025-01-01"), "active date filter reports a date change")
	_check(filter.filter_entries(model.get_sorted_entries(Filter.SORT_NEWEST)).is_empty(),
		"changing the simulation year updates the active period filter")
	filter.period = Filter.PERIOD_ALL
	_check(not filter.set_current_date("2025-01-01"), "all-history mode does not request date refiltering")

	var rolling_model := ViewModel.new()
	rolling_model.configure([
		_make_report("rolling-boundary", "R3", "2024-02-01", "SMALL", 2),
		_make_report("rolling-stable", "R3", "2024-02-28", "SMALL", 2),
		_make_report("rolling-leap-a", "R3", "2024-02-29", "SMALL", 2),
		_make_report("rolling-leap-b", "R3", "2024-02-29", "SMALL", 2),
		_make_report("rolling-leap-c", "R3", "2024-02-29", "SMALL", 2),
		_make_report("rolling-today", "R3", "2024-03-01", "SMALL", 2),
	], catalog)
	var rolling_filter := Filter.new()
	rolling_filter.current_date = "2024-03-01"
	rolling_filter.period = Filter.PERIOD_30_DAYS
	var rolling_entries := rolling_model.get_sorted_entries(Filter.SORT_NEWEST)
	var rolling_revision := rolling_model.get_revision()
	_check(rolling_filter.filter_entries(rolling_entries, rolling_revision).size() == 6,
		"rolling filter includes leap-day entries inside the initial 30-day range")
	_check(rolling_filter.set_current_date("2024-03-02"), "rolling filter accepts next campaign day")
	_check(rolling_filter.filter_entries(rolling_entries, rolling_revision).size() == 5
		and rolling_filter.result_set_changed, "exactly one boundary event expires when the window moves")
	_check(rolling_filter.set_current_date("2024-03-03"), "rolling filter advances beyond the boundary")
	_check(rolling_filter.filter_entries(rolling_entries, rolling_revision).size() == 5
		and not rolling_filter.result_set_changed,
		"date changes with no entering or expiring events leave cached results untouched")
	_check(rolling_filter.set_current_date("2024-03-30"), "rolling filter crosses a month boundary")
	var after_leap_expiry := rolling_filter.filter_entries(rolling_entries, rolling_revision)
	_check(after_leap_expiry.size() == 1 and after_leap_expiry[0].report_id == "rolling-today"
		and rolling_filter.result_set_changed,
		"multiple events on leap day expire together while the inclusive current-day boundary remains")
	rolling_filter.sort_order = Filter.SORT_OLDEST
	var oldest_rolling := rolling_filter.filter_entries(
		rolling_model.get_sorted_entries(Filter.SORT_OLDEST), rolling_revision)
	_check(oldest_rolling.size() == 1 and oldest_rolling[0].report_id == "rolling-today",
		"cached range filtering preserves oldest-first sort results")

	var duplicate := _make_report("repeat", "R1", "2025-01-01", "SMALL", 2)
	var duplicate_with_other_value := _make_report("repeat", "R1", "2025-01-01", "LARGE", 10)
	model.configure([duplicate, duplicate_with_other_value], catalog)
	_check(model.get_entries().size() == 1 and model.get_entries()[0].infrastructure_delta == 2,
		"a repeated report ID is deduplicated deterministically")
	var next_campaign := _make_report("repeat", "R2", "2025-03-01", "LARGE", 10)
	model.configure([next_campaign], catalog)
	_check(model.get_entries().size() == 1 and model.get_entries()[0].region_id == "R2"
		and model.get_entries()[0].infrastructure_delta == 10,
		"configuring another campaign replaces same-ID history with its own data")
	var ai_record := {"decision_id": "ai-decision-00000001", "date": "2025-03-02",
		"country_id": "T", "goal_id": "social_stability", "action_id": "policy_housing",
		"region_id": "R1", "rationale": "Public forecast improved social stability.",
		"rejected_alternative": {"action_id": "wait", "reason": "lower_score"},
		"cost_pln": 100, "outcome": "EXECUTED"}
	var ai_model := ViewModel.new()
	ai_model.configure([next_campaign], catalog, [], [], [ai_record])
	var ai_entries := ai_model.get_entries()
	var ai_filter := Filter.new()
	ai_filter.search_text = "stabilność"
	var ai_filtered := ai_filter.filter_entries(ai_model.get_sorted_entries(Filter.SORT_NEWEST),
		ai_model.get_revision())
	_check(ai_entries.size() == 2 and ai_entries[0].event_type == ViewModel.EVENT_INVESTMENT_COMPLETED
		and ai_entries[1].event_type == ViewModel.EVENT_AI_DECISION
		and ai_entries[1].summary.contains("stabilność społeczna")
		and ai_entries[1].summary.contains("ocena niższa od oczekiwania")
		and not ai_entries[1].summary.contains("social_stability")
		and not ai_entries[1].summary.contains("lower_score")
		and ai_filtered.size() == 1 and ai_filtered[0].event_type == ViewModel.EVENT_AI_DECISION,
		"AI decisions share the event journal, retain rationale, and support text filtering")
	_check(ai_model.get_report_dictionaries().size() == 1
		and ai_model.add_ai_decision(ai_record).is_empty()
		and ai_model.set_ai_decisions([])
		and ai_model.get_entries().size() == 1,
		"AI history deduplicates replayed entries and can refresh from a loaded save")

	for count in [0, 1, 99, 100, 101, 200, 201, 1000]:
		var sample: Array[Dictionary] = []
		for index in count:
			sample.append({"event_id": str(index)})
		var expected_pages := maxi(1, ceili(float(count) / Filter.PAGE_SIZE))
		_check(Filter.page_count(count) == expected_pages, "page count for %d entries" % count)
		var first_page := Filter.page_entries(sample, 1)
		_check(first_page.size() == mini(count, Filter.PAGE_SIZE), "first page length for %d entries" % count)
		var last_page := Filter.page_entries(sample, expected_pages)
		var expected_last: int = count if count == 0 else count - (expected_pages - 1) * Filter.PAGE_SIZE
		_check(last_page.size() == expected_last, "last page length for %d entries" % count)
		var page_range := Filter.pagination(count, expected_pages)
		_check(page_range.total == count and page_range.page == expected_pages
			and page_range.last == count, "pagination range for %d entries" % count)
	_check(Filter.page_entries([], 1).is_empty(), "empty history has a safe empty page")


func _make_report(report_id: String, region_id: String, completion_date: String,
		investment_scale: String, infrastructure_change: int,
		investment_type_id: String = "TRANSPORT") -> Dictionary:
	var before := 20
	var effect: Dictionary = {
		"TRANSPORT": {"infrastructure_gain": infrastructure_change},
		"ECONOMIC_SITE": {"employment_bonus_bps": 25},
		"HOUSING": {"housing_capacity_people": 500},
	}.get(investment_type_id, {})
	var after := before + int(effect.get("infrastructure_gain", 0))
	var population := 1000
	var order := {"order_id": report_id, "region_id": region_id, "country_id": "T",
		"investment_type_id": investment_type_id, "investment_scale": investment_scale,
		"start_date": completion_date,
		"cost_pln": 100, "infrastructure_before": before}
	var economy_before := {"success": true, "complete": true,
		"daily_production_pln": 10000, "daily_tax_revenue_pln": 1000,
		"daily_investment_contribution_pln": 100, "population_people": population,
		"infrastructure_index": before}
	var economy_after := {"success": true, "complete": true,
		"daily_production_pln": 10000 + infrastructure_change * 100,
		"daily_tax_revenue_pln": 1000 + infrastructure_change * 10,
		"daily_investment_contribution_pln": 100 + infrastructure_change,
		"population_people": population, "infrastructure_index": after}
	var employment_before := 0
	var employment_after: int = int(effect.get("employment_bonus_bps", 0))
	var housing_before: Variant = 10_000 if investment_type_id == "HOUSING" else null
	var housing_after: Variant = 10_000 + int(effect.get("housing_capacity_people", 0)) \
		if investment_type_id == "HOUSING" else null
	return Report.create(order, completion_date, population, before, after,
		economy_before, economy_after, 0, 0, employment_before, employment_after,
		housing_before, housing_after).to_dictionary()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)
