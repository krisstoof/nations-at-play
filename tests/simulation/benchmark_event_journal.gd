extends SceneTree

const Report = preload("res://scripts/domain/world/investment_completion_report.gd")
const InvestmentConfig = preload("res://scripts/simulation/infrastructure_investment_config.gd")
const ReportPanel = preload("res://scripts/ui/event_journal_panel.gd")

const RUNS := 3
const HISTORY_SIZES: Array[int] = [100, 500, 1000, 5000]
const VIEWPORTS: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]
const REGION_NAMES: Array[String] = ["Łódzkie", "Śląskie", "Mazowieckie", "Podlaskie",
	"Lubelskie", "Pomorskie", "Opolskie", "Lubuskie", "Wielkopolskie", "Małopolskie",
	"Podkarpackie", "Kujawsko-pomorskie", "Warmińsko-mazurskie", "Dolnośląskie",
	"Zachodniopomorskie", "Świętokrzyskie"]


class RegionDefinition:
	extends RefCounted
	var id := ""
	var name := ""
	var country_id := "PL"

	func _init(region_id: String, region_name: String) -> void:
		id = region_id
		name = region_name


class Catalog:
	extends RefCounted
	var regions: Dictionary = {}

	func add_region(region_id: String, name: String) -> void:
		regions[region_id] = RegionDefinition.new(region_id, name)

	func get_region(region_id: String):
		return regions.get(region_id)


var _catalog := Catalog.new()
var _active_region_ids: Array[String] = []
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for index in REGION_NAMES.size():
		var region_id := "R%04d" % index
		_active_region_ids.append(region_id)
		_catalog.add_region(region_id, REGION_NAMES[index])
	print("BENCH note=synthetic_event_journal; timings_are_wall_clock_microseconds; three_runs_per_history_and_viewport")
	for history_size in HISTORY_SIZES:
		var reports := _make_reports(history_size, "history")
		for viewport_size in VIEWPORTS:
			var samples: Array[Dictionary] = []
			for run_index in RUNS:
				samples.append(await _measure(history_size, viewport_size, reports, run_index))
			_print_summary(history_size, viewport_size, samples)
	print("Event journal benchmark: %d failures" % _failures)
	quit(1 if _failures else 0)


func _measure(history_size: int, viewport_size: Vector2i, reports: Array[Dictionary],
		run_index: int) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var nodes_before := _node_count()
	root.add_child(viewport)
	var panel := ReportPanel.new()
	viewport.add_child(panel)
	panel.layout_in_viewport(viewport_size)
	var configure_started := Time.get_ticks_usec()
	panel.configure(_catalog, reports, "PL", _active_region_ids, "2025-12-31")
	var configure_usec := Time.get_ticks_usec() - configure_started
	await _settle()
	if panel.get_result_count() != history_size or panel.get_page_count() != maxi(1, ceili(float(history_size) / 100.0)):
		_fail("configured result or page count differs for %d entries" % history_size)

	var open_started := Time.get_ticks_usec()
	panel.open_panel()
	var open_usec := Time.get_ticks_usec() - open_started
	await _settle()

	panel._region_filter.select(1)
	var region_started := Time.get_ticks_usec()
	panel._on_region_filter_selected(1)
	var region_filter_usec := Time.get_ticks_usec() - region_started
	if panel.get_result_count() <= 0 or panel.get_result_count() >= history_size:
		_fail("region filter did not reduce the result set for %d entries" % history_size)
	panel._clear_filters()

	var search_started := Time.get_ticks_usec()
	panel._search.text = "lodzkie"
	panel._on_search_changed(panel._search.text)
	var search_usec := Time.get_ticks_usec() - search_started
	if panel.get_result_count() <= 0 or panel.get_result_count() >= history_size:
		_fail("normalized region search did not reduce the result set for %d entries" % history_size)
	panel._clear_filters()

	panel._sort_filter.select(1)
	var sort_started := Time.get_ticks_usec()
	panel._on_sort_filter_selected(1)
	var sort_usec := Time.get_ticks_usec() - sort_started
	var next_page := mini(2, panel.get_page_count())
	var page_started := Time.get_ticks_usec()
	panel._change_page(next_page)
	var page_usec := Time.get_ticks_usec() - page_started
	var detail_started := Time.get_ticks_usec()
	if not panel.get_page_entries().is_empty():
		panel._on_event_selected(0)
	var detail_usec := Time.get_ticks_usec() - detail_started

	var batch := _make_reports(16, "batch-%d-%d" % [history_size, run_index])
	panel.add_reports(batch)
	await process_frame
	var batch_usec := panel._last_batch_update_usec + panel.get_last_results_refresh_usec()
	var item_count := panel._list.get_item_count()
	var table_cells := panel._table.get_child_count()
	var static_memory_bytes := OS.get_static_memory_usage()
	var list_rebuilds := panel._list_rebuild_count
	if panel.get_reports().size() != history_size + batch.size():
		_fail("batch history count differs for %d entries" % history_size)
	if item_count > 100 or table_cells != 20 or panel._table_cell_creation_count != 20:
		_fail("UI nodes are not bounded for %d entries" % history_size)
	if run_index == 0:
		print("BENCH event_journal_sample entries=%d viewport=%dx%d configure_us=%d open_us=%d region_filter_us=%d search_us=%d sort_us=%d page_us=%d detail_us=%d batch16_us=%d page_items=%d table_cells=%d list_rebuilds=%d static_memory_bytes=%d" % [
			history_size, viewport_size.x, viewport_size.y, configure_usec, open_usec,
			region_filter_usec, search_usec, sort_usec, page_usec, detail_usec,
			batch_usec, item_count, table_cells, list_rebuilds, static_memory_bytes])
	panel.queue_free()
	viewport.queue_free()
	await _settle()
	if _node_count() != nodes_before:
		_fail("temporary UI nodes did not return to baseline for %d entries" % history_size)
	return {"configure_us": configure_usec, "open_us": open_usec,
		"region_filter_us": region_filter_usec, "search_us": search_usec,
		"sort_us": sort_usec, "page_us": page_usec, "detail_us": detail_usec,
		"batch16_us": batch_usec, "static_memory_bytes": static_memory_bytes}


func _make_reports(count: int, id_prefix: String) -> Array[Dictionary]:
	var reports: Array[Dictionary] = []
	for index in count:
		var report_id := "%s-%05d" % [id_prefix, index]
		var region_index := index % REGION_NAMES.size()
		var region_id := "R%04d" % region_index
		var month := index % 12 + 1
		var day := index % 28 + 1
		var date := "2025-%02d-%02d" % [month, day]
		var before := 25
		var scale := "SMALL" if index % 3 == 0 else "MEDIUM"
		var scale_config: Dictionary = InvestmentConfig.get_scale(scale)
		var effect: Dictionary = InvestmentConfig.get_effect(InvestmentConfig.DEFAULT_PROJECT_TYPE_ID, scale)
		var after := before + int(effect.get("infrastructure_gain", 0))
		var population := 1_000_000
		var order := {"order_id": report_id, "region_id": region_id, "country_id": "PL",
			"investment_scale": scale,
			"start_date": date, "cost_pln": int(scale_config.get("cost_pln", 0)),
			"infrastructure_before": before}
		var economy_before := {"success": true, "complete": true,
			"daily_production_pln": 9_000_000, "daily_tax_revenue_pln": 900_000,
			"daily_investment_contribution_pln": 90_000, "population_people": population,
			"infrastructure_index": before}
		var economy_after := {"success": true, "complete": true,
			"daily_production_pln": 9_090_000, "daily_tax_revenue_pln": 909_000,
			"daily_investment_contribution_pln": 90_900, "population_people": population,
			"infrastructure_index": after}
		reports.append(Report.create(order, date, population, before, after,
			economy_before, economy_after).to_dictionary())
	return reports


func _print_summary(history_size: int, viewport_size: Vector2i, samples: Array[Dictionary]) -> void:
	var keys := ["configure_us", "open_us", "region_filter_us", "search_us", "sort_us",
		"page_us", "detail_us", "batch16_us", "static_memory_bytes"]
	var parts: Array[String] = []
	for key: String in keys:
		var values: Array[float] = []
		for sample: Dictionary in samples:
			values.append(float(sample[key]))
		var summary := _summary(values)
		parts.append("%s_median=%.1f_range=%.1f..%.1f" % [key, summary.median,
			summary.minimum, summary.maximum])
	print("BENCH event_journal_summary entries=%d viewport=%dx%d runs=%d %s" % [
		history_size, viewport_size.x, viewport_size.y, RUNS, " ".join(parts)])


func _summary(values: Array[float]) -> Dictionary:
	var sorted := values.duplicate()
	sorted.sort()
	return {"median": sorted[sorted.size() / 2], "minimum": sorted[0], "maximum": sorted[-1]}


func _node_count() -> int:
	return root.find_children("*", "Node", true, false).size()


func _settle() -> void:
	for _frame in 3:
		await process_frame


func _fail(message: String) -> void:
	_failures += 1
	printerr("FAIL: ", message)
