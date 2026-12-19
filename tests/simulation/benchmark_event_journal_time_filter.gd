extends SceneTree

const Report = preload("res://scripts/domain/world/investment_completion_report.gd")
const ReportPanel = preload("res://scripts/ui/event_journal_panel.gd")
const SimulationClock = preload("res://scripts/simulation/simulation_clock.gd")

const RUNS := 3
const DAY_UPDATES := 30
const CLOCK_FRAME_DELTA := 1.0 / 60.0
const MAX_DATE_WAIT_ADVANCES := 12
const HISTORY_SIZES: Array[int] = [100, 1000, 5000]
const SCENARIOS: Array[String] = ["none_expire", "one_expires", "many_expire_same_day", "new_reports"]


class RegionDefinition:
	extends RefCounted
	var id := "R0"
	var name := "Region"
	var country_id := "PL"


class Catalog:
	extends RefCounted
	var definition := RegionDefinition.new()

	func get_region(region_id: String):
		return definition if region_id == definition.id else null


class SyntheticEngine:
	extends RefCounted
	signal date_changed(value: String)
	const Date = preload("res://scripts/domain/domain_date.gd")
	var current_date := "2025-01-01"

	func is_initialized() -> bool:
		return true

	func step() -> Dictionary:
		var parts := current_date.split("-")
		var year := int(parts[0])
		var month := int(parts[1])
		var day := int(parts[2]) + 1
		if day > Date.days_in_month(year, month):
			day = 1
			month += 1
			if month > 12:
				month = 1
				year += 1
		current_date = "%04d-%02d-%02d" % [year, month, day]
		date_changed.emit(current_date)
		return {"success": true, "error": OK}


var _catalog := Catalog.new()
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("BENCH note=event_journal_open_30_day_filter; clock=SimulationClock; speed_level=3; days_per_second=7; cadence=60_fps; max_date_wait_advances=%d; ui_refresh_settle_frames=3; updates_per_run=%d; runs=%d; reported_unit=ms_per_simulation_day" % [MAX_DATE_WAIT_ADVANCES, DAY_UPDATES, RUNS])
	for history_size in HISTORY_SIZES:
		for scenario in SCENARIOS:
			var samples: Array[Dictionary] = []
			for run_index in RUNS:
				var sample := await _measure(history_size, scenario, run_index)
				if sample.is_empty():
					print("Event journal temporal filter benchmark: %d failures" % _failures)
					quit(1)
					return
				samples.append(sample)
			_print_summary(history_size, scenario, samples)
	print("Event journal temporal filter benchmark: %d failures" % _failures)
	quit(1 if _failures else 0)


func _measure(history_size: int, scenario: String, run_index: int) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var panel := ReportPanel.new()
	viewport.add_child(panel)
	panel.layout_in_viewport(viewport.size)
	var reports := _make_history(history_size, scenario)
	panel.configure(_catalog, reports, "PL", ["R0"], "2025-01-01")
	panel._period_filter.select(1)
	panel._on_period_filter_selected(1)
	panel.open_panel()
	await _settle()
	if panel.get_filter().period != "30_DAYS":
		_fail("30-day filter was not active for %s/%d" % [scenario, history_size])
	var engine := SyntheticEngine.new()
	engine.date_changed.connect(panel.set_current_date)
	var clock := SimulationClock.new()
	if clock.configure(engine) != OK:
		_fail("synthetic simulation clock failed to configure")
	clock.set_speed(3)
	clock.set_paused(false)
	var before := int(panel.get_result_count())
	var timings: Array[float] = []
	for day_index in DAY_UPDATES:
		var previous_date: String = engine.current_date
		var date_refreshes_before := _property_int(panel, "_date_filter_refresh_count")
		if not _advance_to_next_date(clock, engine, previous_date):
			_fail("SimulationClock did not advance a date within %d frame advances for %s/%d" % [
				MAX_DATE_WAIT_ADVANCES, scenario, history_size])
			panel.queue_free()
			viewport.queue_free()
			await _settle()
			return {}
		if scenario == "new_reports":
			panel.add_report(_make_report("arrive-%02d" % day_index, engine.current_date))
		await _settle()
		var date_refresh_count := _property_int(panel, "_date_filter_refresh_count")
		if date_refresh_count != date_refreshes_before + 1:
			_fail("date change and report update produced %d filter refreshes; expected one" % [
				date_refresh_count - date_refreshes_before])
		var measured_usec := panel.get_last_date_filter_update_usec()
		if measured_usec <= 0:
			_fail("UI refresh was not measured after date %s for %s/%d" % [
				engine.current_date, scenario, history_size])
		if scenario == "new_reports" and panel.get_result_count() != history_size + day_index + 1:
			_fail("new report was not visible after the queued refresh on day %d" % (day_index + 1))
		timings.append(float(measured_usec) / 1000.0)
	var after := panel.get_result_count()
	var expected := _expected_count(history_size, scenario)
	if after != expected:
		_fail("%s/%d result count %d did not match expected %d" % [scenario, history_size, after, expected])
	var timing_summary := _summary(timings)
	if run_index == 0:
		print("BENCH temporal_sample scenario=%s entries=%d before=%d after=%d days=%d date_update_median_ms=%.4f date_update_range_ms=%.4f..%.4f filter_refreshes=%d result_refreshes=%d" % [
			scenario, history_size, before, after, DAY_UPDATES, timing_summary.median,
			timing_summary.minimum, timing_summary.maximum,
			_property_int(panel, "_date_filter_refresh_count"),
			_property_int(panel, "_result_refresh_count")])
	panel.queue_free()
	viewport.queue_free()
	await _settle()
	return {"median_ms": timing_summary.median,
		"minimum_ms": timing_summary.minimum, "maximum_ms": timing_summary.maximum}


func _advance_to_next_date(clock, engine, previous_date: String) -> bool:
	for _attempt in MAX_DATE_WAIT_ADVANCES:
		var advance_result: Dictionary = clock.advance(CLOCK_FRAME_DELTA)
		if not advance_result.success:
			return false
		if engine.current_date != previous_date:
			return true
	return false


func _make_history(count: int, scenario: String) -> Array[Dictionary]:
	var reports: Array[Dictionary] = []
	var expiring_count := 0
	if scenario == "one_expires":
		expiring_count = 1
	elif scenario == "many_expire_same_day":
		expiring_count = maxi(2, ceili(float(count) * 0.2))
	for index in count:
		var date := "2025-01-02"
		if index < expiring_count:
			date = "2024-12-03"
		reports.append(_make_report("history-%05d" % index, date))
	return reports


func _expected_count(count: int, scenario: String) -> int:
	match scenario:
		"one_expires":
			return count - 1
		"many_expire_same_day":
			return count - maxi(2, ceili(float(count) * 0.2))
		"new_reports":
			return count + DAY_UPDATES
		_:
			return count


func _make_report(report_id: String, completion_date: String) -> Dictionary:
	var order := {"order_id": report_id, "region_id": "R0", "country_id": "PL",
		"investment_scale": "SMALL", "start_date": completion_date,
		"cost_pln": 100, "infrastructure_before": 20}
	var economy_before := {"success": true, "complete": true,
		"daily_production_pln": 10000, "daily_tax_revenue_pln": 1000,
		"daily_investment_contribution_pln": 100, "population_people": 1000,
		"infrastructure_index": 20}
	var economy_after := {"success": true, "complete": true,
		"daily_production_pln": 10200, "daily_tax_revenue_pln": 1020,
		"daily_investment_contribution_pln": 102, "population_people": 1000,
		"infrastructure_index": 22}
	return Report.create(order, completion_date, 1000, 20, 22,
		economy_before, economy_after).to_dictionary()


func _print_summary(history_size: int, scenario: String, samples: Array[Dictionary]) -> void:
	var values: Array[float] = []
	for sample: Dictionary in samples:
		values.append(float(sample.median_ms))
	var summary := _summary(values)
	print("BENCH temporal_summary scenario=%s entries=%d runs=%d updates_per_run=%d median_ms_per_day=%.4f run_range_ms_per_day=%.4f..%.4f" % [
		scenario, history_size, RUNS, DAY_UPDATES, summary.median,
		summary.minimum, summary.maximum])


func _summary(values: Array[float]) -> Dictionary:
	var sorted := values.duplicate()
	sorted.sort()
	return {"median": sorted[sorted.size() / 2], "minimum": sorted[0], "maximum": sorted[-1]}


func _property_int(object: Object, property_name: String) -> int:
	for property: Dictionary in object.get_property_list():
		if str(property.name) == property_name:
			return int(object.get(property_name))
	return 0


func _settle() -> void:
	for _frame in 3:
		await process_frame


func _fail(message: String) -> void:
	_failures += 1
	printerr("FAIL: ", message)
