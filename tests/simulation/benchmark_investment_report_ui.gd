extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const Snapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const SimulationRunner = preload("res://scripts/simulation_runner.gd")
const ReportPanel = preload("res://scripts/ui/event_journal_panel.gd")

const RUNS := 3
const REGION_COUNT := 16
const LARGE_COST := 500_000_000

class BenchmarkTopBar:
	extends Node
	signal pause_requested
	signal speed_adjust_requested(speed: int)
	signal step_requested
	signal event_requested
	var status_updates := 0
	func set_game_date(_date: String) -> void: pass
	func set_paused(_paused: bool) -> void: pass
	func set_speed(_speed: int) -> void: pass
	func set_time_controls_enabled(_enabled: bool) -> void: pass
	func set_event_target(_target: Dictionary, _region_name: String = "") -> void: pass
	func set_event_scroll(_active: bool, _target: Dictionary = {}, _region_name: String = "",
			_message: String = "") -> void:
		status_updates += 1

class BatchReportSink:
	extends RefCounted
	var panel: ReportPanel
	var pending: Array[Dictionary] = []
	var queued := false
	var flush_count := 0
	var maximum_table_children := 0

	func queue_report(report: Dictionary) -> void:
		pending.append(report.duplicate(true))
		if queued:
			return
		queued = true
		call_deferred("_flush")

	func _flush() -> void:
		queued = false
		var batch := pending
		pending = []
		panel.add_reports(batch)
		flush_count += 1
		maximum_table_children = maxi(maximum_table_children, panel._table.get_child_count())

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("BENCH note=synthetic_16_region_engine_and_hidden_report_panel; wall_clock_frame_cost_excludes_vsync")
	for history_count in [16, 32, 48, 64, 80]:
		await _measure_history_size(history_count)
	quit(1 if failures else 0)


func _measure_history_size(history_count: int) -> void:
	var path_samples: Array[float] = []
	var completion_frame_samples: Array[float] = []
	var history_step_samples: Array[float] = []
	var panel_batch_samples: Array[float] = []
	var static_memory_samples: Array[int] = []
	var node_deltas: Array[int] = []
	for _run_index in RUNS:
		var engine = _new_engine()
		if engine == null:
			_fail("engine setup")
			return
		var top_bar := BenchmarkTopBar.new()
		var runner := SimulationRunner.new()
		var panel := ReportPanel.new()
		var nodes_before := root.find_children("*", "Node", true, false).size()
		root.add_child(top_bar)
		root.add_child(runner)
		root.add_child(panel)
		panel.configure(engine._catalog)
		var sink := BatchReportSink.new()
		sink.panel = panel
		engine.investment_report_created.connect(sink.queue_report)
		if runner.configure(engine, top_bar) != OK:
			_fail("runner setup")
			runner.free()
			top_bar.free()
			panel.free()
			return
		runner.set_process(false)
		_set_stress_budget(engine)
		await process_frame
		var completed_before := 0
		while completed_before < history_count:
			for index in REGION_COUNT:
				var result: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
					"region_id": "R%04d" % index, "scale": "LARGE"})
				if not result.success:
					_fail("project setup at report history %d: %s" % [completed_before, str(result.error)])
					break
			var previous_target: int = engine.get_step_index() + 180
			runner._toggle_event_scroll()
			while runner._event_active:
				runner._process(1.0 / 60.0)
				await process_frame
			if runner._event_active or not runner.clock.is_paused() \
						or engine.get_step_index() != previous_target:
				_fail("runner did not stop at the investment completion")
				break
			completed_before += REGION_COUNT
		var history_step_started := Time.get_ticks_usec()
		var history_step_result: Dictionary = engine.step()
		history_step_samples.append(float(Time.get_ticks_usec() - history_step_started))
		if not history_step_result.success:
			_fail("history-only step failed for benchmark %d" % history_count)
		var target_step: int = engine.get_step_index() + 180
		for index in REGION_COUNT:
			var result: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
				"region_id": "R%04d" % index, "scale": "LARGE"})
			if not result.success:
				_fail("final project setup at report history %d: %s" % [history_count, str(result.error)])
				break
		var path_started := Time.get_ticks_usec()
		var completion_frame_usec := 0
		runner._toggle_event_scroll()
		while runner._event_active:
			var frame_started := Time.get_ticks_usec()
			runner._process(1.0 / 60.0)
			var frame_usec := Time.get_ticks_usec() - frame_started
			if engine.get_step_index() == target_step:
				completion_frame_usec = frame_usec
			await process_frame
		if runner._event_active or not runner.clock.is_paused() \
					or engine.get_step_index() != target_step:
			_fail("runner did not stop at the final investment completion")
		var path_usec := Time.get_ticks_usec() - path_started
		path_samples.append(float(path_usec))
		completion_frame_samples.append(float(completion_frame_usec))
		panel_batch_samples.append(float(panel._last_batch_update_usec))
		static_memory_samples.append(OS.get_static_memory_usage())
		if engine.get_investment_completion_reports().size() != history_count + REGION_COUNT \
				or panel.get_reports().size() != history_count + REGION_COUNT:
			_fail("report history count mismatch for benchmark %d" % history_count)
		var report_count: int = panel.get_reports().size()
		var table_cells := panel._table.get_child_count()
		var created_cells := panel._table_cell_creation_count
		var list_rebuilds := panel._list_rebuild_count
		var detail_renders := panel._detail_render_count
		var report_batches := sink.flush_count
		var max_table_children: int = maxi(table_cells, sink.maximum_table_children)
		var expected_batches := int(history_count / REGION_COUNT) + 1
		if created_cells != 20 or table_cells != 20 or list_rebuilds != 0 \
				or detail_renders != 0 or report_batches != expected_batches:
			_fail("hidden report UI did not preserve its fixed controls and batch count")
		runner.queue_free()
		top_bar.queue_free()
		panel.queue_free()
		sink.panel = null
		await process_frame
		node_deltas.append(root.find_children("*", "Node", true, false).size() - nodes_before)
		sink = null
		panel = null
		runner = null
		top_bar = null
		engine = null
		await process_frame
		var summary_path := _summary(path_samples)
		var summary_completion := _summary(completion_frame_samples)
		var summary_history_step := _summary(history_step_samples)
		var summary_panel_batch := _summary(panel_batch_samples)
		var summary_memory := _summary_int(static_memory_samples)
		var summary_nodes := _summary_int(node_deltas)
		if summary_nodes.median != 0:
			_fail("benchmark scene node count did not return to baseline")
		print("BENCH report_history_before=%d simultaneous_reports=%d runs=%d median_event_path_ms=%.3f median_completion_frame_ms=%.3f median_history_only_step_us=%.1f median_panel_batch_us=%.1f report_entries=%d report_batches=%d list_rebuilds=%d detail_renders=%d table_cells=%d table_cells_created=%d node_count_delta=%d median_static_memory_bytes=%d" % [
			history_count, REGION_COUNT, RUNS, summary_path.median / 1000.0,
			summary_completion.median / 1000.0, summary_history_step.median,
			summary_panel_batch.median, report_count, report_batches, list_rebuilds,
			detail_renders, max_table_children, created_cells, summary_nodes.median,
			summary_memory.median])
		return


func _new_engine():
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for index in REGION_COUNT:
		var id := "R%04d" % index
		var geometry := Geometry.new("report-benchmark", id, "EPSG:2180", "2025-01-01")
		catalog.add_region(Region.new(id, "Województwo %d" % index, "PL", "PL", 1, id, geometry))
		catalog.add_population_snapshot(Snapshot.new(id, 1_000_000, "benchmark", "2024-12-31", true))
	var engine := SimulationEngine.new()
	if engine.initialize(catalog, {"scenario_id": "report-panel-benchmark", "country_id": "PL",
			"start_date": "2025-01-01", "admin_level": 1, "infrastructure_index": 25,
			"expected_region_count": REGION_COUNT}) != OK:
		return null
	return engine


func _set_stress_budget(engine) -> void:
	var required := LARGE_COST * 6 * REGION_COUNT
	var extra: int = maxi(0, required - engine.get_investment_budget("PL"))
	engine._budget += extra
	engine._month_finances.opening_balance_pln += extra
	engine._month_finances.closing_balance_pln += extra


func _summary(values: Array[float]) -> Dictionary:
	var sorted := values.duplicate()
	sorted.sort()
	return {"median": sorted[sorted.size() / 2]}


func _summary_int(values: Array[int]) -> Dictionary:
	var converted: Array[float] = []
	for value in values:
		converted.append(float(value))
	return _summary(converted)


func _fail(message: String) -> void:
	failures += 1
	printerr("FAIL: ", message)
