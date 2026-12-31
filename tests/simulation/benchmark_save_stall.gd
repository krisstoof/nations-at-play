extends SceneTree

const Catalog = preload("res://scripts/domain/world/world_catalog.gd")
const Country = preload("res://scripts/domain/geography/country_definition.gd")
const Region = preload("res://scripts/domain/geography/region_definition.gd")
const Geometry = preload("res://scripts/domain/geography/geometry_reference.gd")
const PopulationSnapshot = preload("res://scripts/domain/population/population_snapshot.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const Clock = preload("res://scripts/simulation/simulation_clock.gd")
const Service = preload("res://scripts/save/save_game_service.gd")
const Repository = preload("res://scripts/save/save_game_repository.gd")
const Snapshot = preload("res://scripts/save/save_game_snapshot.gd")
const Codec = preload("res://scripts/save/save_game_codec.gd")
const Validator = preload("res://scripts/save/save_game_validator.gd")
const SavePanel = preload("res://scripts/ui/save_game_panel.gd")
const EventPanel = preload("res://scripts/ui/event_journal_panel.gd")
const SpeedConfig = preload("res://scripts/simulation/simulation_speed_config.gd")

const RUNS := 3
const REGION_COUNT := 16
const PROJECT_COUNT := 48
const INVESTMENT_COST_BY_SCALE := {"SMALL": 50_000_000, "LARGE": 500_000_000}
const INVESTMENT_DURATION_BY_SCALE := {"SMALL": 30, "LARGE": 180}

var _failures := 0
var _metrics := {}
var _investment_scale := "SMALL"
var _investment_cost := int(INVESTMENT_COST_BY_SCALE.SMALL)
var _investment_duration_days := int(INVESTMENT_DURATION_BY_SCALE.SMALL)
var _speed_level := 2


class FrameMonitor:
	extends Node
	var maximum_usec := 0
	var maximum_phase := ""
	var phase := "setup"

	func _process(_delta: float) -> void:
		var frame_usec := int(Performance.get_monitor(Performance.TIME_PROCESS) * 1_000_000.0)
		if frame_usec > maximum_usec:
			maximum_usec = frame_usec
			maximum_phase = phase


class ReportBatch:
	extends RefCounted
	var panel: EventPanel
	var pending: Array[Dictionary] = []
	var queued := false
	var maximum_update_usec := 0
	var update_count := 0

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
		var started_usec := Time.get_ticks_usec()
		panel.add_reports(batch)
		maximum_update_usec = maxi(maximum_update_usec, Time.get_ticks_usec() - started_usec)
		update_count += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--investment_scale="):
			_investment_scale = argument.get_slice("=", 1).to_upper()
		elif argument.begins_with("--speed_level="):
			_speed_level = argument.get_slice("=", 1).to_int()
	if not INVESTMENT_COST_BY_SCALE.has(_investment_scale):
		printerr("Unsupported investment scale: ", _investment_scale)
		quit(1)
		return
	if not SpeedConfig.is_valid_level(_speed_level):
		printerr("Unsupported simulation speed level: ", _speed_level)
		quit(1)
		return
	_check(is_equal_approx(SpeedConfig.days_per_second(2), 0.5)
		and is_equal_approx(SpeedConfig.days_per_second(SpeedConfig.MAX_LEVEL), 3.0),
		"benchmark simulation rates match SimulationSpeedConfig for ordinary and maximum speed")
	_investment_cost = int(INVESTMENT_COST_BY_SCALE[_investment_scale])
	_investment_duration_days = int(INVESTMENT_DURATION_BY_SCALE[_investment_scale])
	if root is Window:
		root.size = Vector2i(1280, 720)
	var background := ColorRect.new()
	background.color = Color("#172333")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(background)
	var frame_monitor := FrameMonitor.new()
	root.add_child(frame_monitor)
	_metrics = {"manual_ui": [], "quick": [], "exit": [], "month_autosave": [],
		"rotation_autosave": [], "snapshot": [], "encode": [], "validation": [],
		"thumbnail": [], "catalog": [], "ui_refresh": [], "load": [],
		"repo_write": [], "repo_verify": [], "repo_rotation": [],
		"max_speed_advance": [], "max_speed_save": [], "checkpoint32": [], "step_max": [],
		"report_update_max": [], "frame_max": []}
	print("SAVE_STALL_BENCH game_version=%s godot_version=%s os=%s display=%s renderer=%s runs=%d regions=%d projects=%d scale=%s cost_pln=%d duration_days=%d speed_level=%d speed_days_s=%.2f max_speed_level=%d max_speed_days_s=%.2f" % [
		str(ProjectSettings.get_setting("application/config/version", "unversioned")),
		str(Engine.get_version_info().string), OS.get_name(),
		DisplayServer.get_name(), RenderingServer.get_current_rendering_driver_name(),
		RUNS, REGION_COUNT, PROJECT_COUNT, _investment_scale, _investment_cost,
		_investment_duration_days, _speed_level, SpeedConfig.days_per_second(_speed_level),
		SpeedConfig.MAX_LEVEL, SpeedConfig.days_per_second(SpeedConfig.MAX_LEVEL)])
	for run_index in RUNS:
		await _run_once(run_index, frame_monitor)
	for stage: String in _metrics:
		var values: Array = _metrics[stage]
		if values.is_empty():
			continue
		values.sort()
		var median: float = float(values[values.size() / 2])
		var worst: float = float(values.back())
		print("SAVE_STALL_SUMMARY stage=%s runs=%d median_ms=%.3f worst_ms=%.3f" % [
			stage, values.size(), median / 1000.0, worst / 1000.0])
	quit(1 if _failures else 0)


func _run_once(run_index: int, frame_monitor: FrameMonitor) -> void:
	var catalog := _make_catalog()
	var engine := SimulationEngine.new()
	var config := {"scenario_id": "save-stall-benchmark", "country_id": "PL",
		"start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": REGION_COUNT}
	_check(engine.initialize(catalog, config) == OK, "engine initializes for run %d" % run_index)
	_set_stress_budget(engine)
	var clock := Clock.new()
	_check(clock.configure(engine) == OK, "clock configures for run %d" % run_index)
	clock.set_speed(_speed_level)
	clock.set_paused(false)
	var compatibility := Service.build_compatibility(engine, catalog,
		{"dataset_id": "save-stall-synthetic", "schema_version": 1,
		"administrative_reference_date": "2025-01-01"}, "save-stall-pop-v1")
	var directory := "res://.godot/save-stall-benchmark-%d-%d" % [run_index, Time.get_ticks_usec()]
	var service := Service.new()
	service.repository = Repository.new(directory)
	service.repository.set_save_diagnostics_enabled(true)
	var max_speed_engine := _make_engine(catalog, config)
	_set_stress_budget(max_speed_engine)
	var max_speed_ids: Array[String] = max_speed_engine.get_active_region_ids()
	_check(_start_batch(max_speed_engine, max_speed_ids, 0, REGION_COUNT),
		"maximum-speed investment fixture starts")
	var max_speed_clock := Clock.new()
	_check(max_speed_clock.configure(max_speed_engine) == OK, "maximum-speed clock configures")
	max_speed_clock.set_speed(SpeedConfig.MAX_LEVEL)
	max_speed_clock.set_paused(false)
	var max_advance_started := Time.get_ticks_usec()
	var max_advance: Dictionary = max_speed_clock.advance(1.0)
	var max_advance_usec := Time.get_ticks_usec() - max_advance_started
	_metrics.max_speed_advance.append(max_advance_usec)
	_check(max_advance.success and int(max_advance.steps) > 0
		and max_speed_engine.get_active_investments("PL").size() == REGION_COUNT,
		"three-day-per-second clock advances active projects without skipping a day")
	var max_speed_service := Service.new()
	max_speed_service.repository = Repository.new(directory.path_join("max-speed"))
	var max_save_started := Time.get_ticks_usec()
	var max_speed_save: Dictionary = max_speed_service.save("quicksave", max_speed_engine,
		max_speed_clock, "Maximum speed", compatibility, {}, true, _capture_thumbnail())
	var max_speed_save_usec := Time.get_ticks_usec() - max_save_started
	_metrics.max_speed_save.append(max_speed_save_usec)
	_check(max_speed_save.success, "quick save succeeds at maximum simulation speed")
	var max_restored_engine := _make_engine(catalog, config)
	var max_restored_clock := Clock.new()
	_check(max_restored_clock.configure(max_restored_engine) == OK,
		"maximum-speed restore clock configures")
	var max_restored := max_speed_service.restore("quicksave", max_restored_engine,
		max_restored_clock, compatibility)
	_check(max_restored.success and max_restored_engine.get_current_date()
		== max_speed_engine.get_current_date()
		and max_restored_engine.get_step_index() == max_speed_engine.get_step_index()
		and max_restored_engine.get_active_investments("PL").size() == REGION_COUNT,
		"maximum-speed save restores the current day and all active projects once")
	print("SAVE_STALL_RUN run=%d phase=max-speed speed_level=%d speed_days_s=%.2f steps=%d advance_ms=%.3f save_ms=%.3f date=%s" % [
		run_index, SpeedConfig.MAX_LEVEL, SpeedConfig.days_per_second(SpeedConfig.MAX_LEVEL),
		int(max_advance.steps), max_advance_usec / 1000.0,
		max_speed_save_usec / 1000.0, max_speed_engine.get_current_date()])
	var event_panel := EventPanel.new()
	root.add_child(event_panel)
	event_panel.configure(catalog)
	var report_batch := ReportBatch.new()
	report_batch.panel = event_panel
	engine.investment_report_created.connect(report_batch.queue_report)
	var save_panel := SavePanel.new()
	root.add_child(save_panel)
	save_panel.configure(service, engine, clock, compatibility,
		Callable(self, "_empty_view"), Callable(), Callable(self, "_capture_thumbnail"))
	for _warmup_frame in 3:
		await process_frame
	frame_monitor.maximum_usec = 0

	var thumbnail_usec := _measure_thumbnail()
	if thumbnail_usec >= 0:
		_metrics.thumbnail.append(thumbnail_usec)
	frame_monitor.phase = "empty-save"
	var empty_started := Time.get_ticks_usec()
	var empty_saved: Dictionary = service.save_named("empty-%d" % run_index, engine,
		clock, "Empty benchmark", compatibility, {}, true, _capture_thumbnail())
	var empty_save_usec := Time.get_ticks_usec() - empty_started
	_check(empty_saved.success, "empty campaign saves for run %d" % run_index)
	print("SAVE_STALL_RUN run=%d phase=empty save_ms=%.3f bytes=%d" % [run_index,
		empty_save_usec / 1000.0, _document_size(service, engine, clock, compatibility)])
	await process_frame

	var ids: Array[String] = engine.get_active_region_ids()
	_check(ids.size() == REGION_COUNT, "fixture has sixteen investable regions")
	_check(_start_batch(engine, ids, 0, REGION_COUNT), "same-day first investment round starts")
	_check(engine.get_active_investments("PL").size() == REGION_COUNT,
		"sixteen projects are simultaneously active")
	frame_monitor.phase = "first-active-day"
	var first_active_day := clock.advance(1.0 / float(clock.get_days_per_second()))
	_check(first_active_day.success and int(first_active_day.steps) == 1,
		"first active day advances at configured speed level %d (%.2f days/s)" % [
			_speed_level, SpeedConfig.days_per_second(_speed_level)])
	await process_frame
	frame_monitor.phase = "manual-save"
	var manual_started := Time.get_ticks_usec()
	var manual_saved: Dictionary = save_panel._save("slot_01", false)
	_metrics.manual_ui.append(Time.get_ticks_usec() - manual_started)
	_check(manual_saved.success, "manual save with sixteen active projects succeeds")
	await process_frame
	frame_monitor.phase = "quick-save"
	var quick_started := Time.get_ticks_usec()
	var quick_saved: Dictionary = service.save("quicksave", engine, clock, "Quick benchmark",
		compatibility, {}, true, _capture_thumbnail())
	_metrics.quick.append(Time.get_ticks_usec() - quick_started)
	_check(quick_saved.success, "quick save with sixteen active projects succeeds")
	await process_frame
	frame_monitor.phase = "exit-save"
	var exit_started := Time.get_ticks_usec()
	var exit_saved: Dictionary = service.save("quicksave", engine, clock, "Quick benchmark",
		compatibility, {}, true, _capture_thumbnail())
	_metrics.exit.append(Time.get_ticks_usec() - exit_started)
	_check(exit_saved.success, "save-and-exit overwrite with sixteen active projects succeeds")
	await process_frame

	var maximum_step_usec := 0
	var maximum_month_save_usec := 0
	var first_completion_day := _investment_duration_days
	var second_completion_day := _investment_duration_days * 2
	var checkpoint_day := second_completion_day + 5
	var final_completion_day := _investment_duration_days * 3 + 5
	var expected_reports := {
		first_completion_day: 16,
		second_completion_day: 24,
		checkpoint_day: 32,
		_investment_duration_days * 3: 40,
		final_completion_day: PROJECT_COUNT
	}
	var prior_month_end_date := str(engine.get_last_month_summary().get("end_date", ""))
	var step_failure_reported := false
	for day in range(2, final_completion_day + 1):
		frame_monitor.phase = "simulation-day-%d" % day
		var step_started := Time.get_ticks_usec()
		var step_result: Dictionary = clock.advance(1.0 / float(clock.get_days_per_second()))
		maximum_step_usec = maxi(maximum_step_usec, Time.get_ticks_usec() - step_started)
		if not bool(step_result.get("success", false)) and not step_failure_reported:
			printerr("SAVE_STALL_STEP_FAILURE day=%d result=%s engine_date=%s step_index=%d budget_pln=%d active=%d reports=%d" % [
				day, JSON.stringify(step_result), engine.get_current_date(), engine.get_step_index(),
				engine.get_investment_budget("PL"), engine.get_active_investments("PL").size(),
				engine.get_investment_completion_reports().size()])
			step_failure_reported = true
		_check(step_result.success and int(step_result.steps) == 1,
			"simulation day %d advances at configured speed level %d (%.2f days/s)" % [
				day, _speed_level, SpeedConfig.days_per_second(_speed_level)])
		var current_month_end_date := str(engine.get_last_month_summary().get("end_date", ""))
		if not current_month_end_date.is_empty() and current_month_end_date != prior_month_end_date:
			prior_month_end_date = current_month_end_date
			frame_monitor.phase = "month-autosave"
			var autosave_started := Time.get_ticks_usec()
			var month_save: Dictionary = service.save_autosave(engine, clock,
				"Autosave — %s" % engine.get_current_date(), compatibility, {}, true,
				_capture_thumbnail())
			var autosave_usec := Time.get_ticks_usec() - autosave_started
			maximum_month_save_usec = maxi(maximum_month_save_usec, autosave_usec)
			_check(month_save.success, "month-close autosave succeeds at %s" % engine.get_current_date())
			await process_frame
		if expected_reports.has(day):
			var reports: Array = engine.get_investment_completion_reports()
			_check(reports.size() == expected_reports[day],
				"%d reports are preserved after day %d" % [expected_reports[day], day])
			_check(_report_ids_are_unique(reports),
				"completion report IDs are unique before saving at day %d" % day)
		if day == first_completion_day:
			_check(_start_batch(engine, ids, 0, 8), "staggered 32-project round starts")
		elif day == first_completion_day + 5:
			_check(_start_batch(engine, ids, 8, 8), "second half of staggered 32-project round starts")
		elif day == second_completion_day:
			_check(_start_batch(engine, ids, 0, 8), "staggered 48-project round starts")
		elif day == checkpoint_day:
			_check(_start_batch(engine, ids, 8, 8), "second half of staggered 48-project round starts")
			_check(_report_ids_are_unique(engine.get_investment_completion_reports()),
				"32 completion report IDs are unique before checkpoint save")
			var checkpoint_started_usec := Time.get_ticks_usec()
			frame_monitor.phase = "checkpoint32-save"
			var checkpoint: Dictionary = service.save_named("after-32-%d" % run_index,
				engine, clock, "After 32 projects", compatibility, {}, true, _capture_thumbnail())
			var checkpoint_usec := Time.get_ticks_usec() - checkpoint_started_usec
			_metrics.checkpoint32.append(checkpoint_usec)
			_check(checkpoint.success, "manual save at the staggered 32-project checkpoint succeeds")
			await process_frame
			var checkpoint_engine := _make_engine(catalog, config)
			var checkpoint_clock := Clock.new()
			_check(checkpoint_clock.configure(checkpoint_engine) == OK,
				"32-project continuation clock configures")
			var checkpoint_loaded := service.restore_save("after-32-%d" % run_index,
				checkpoint_engine, checkpoint_clock, compatibility)
			frame_monitor.phase = "checkpoint32-restore"
			await process_frame
			var checkpoint_date: String = checkpoint_engine.get_current_date()
			var checkpoint_step: int = checkpoint_engine.get_step_index()
			var checkpoint_reports: Array = checkpoint_engine.get_investment_completion_reports().duplicate(true)
			_check(checkpoint_loaded.success and checkpoint_engine.get_investment_budget("PL")
				== engine.get_investment_budget("PL")
				and checkpoint_engine.get_active_investments("PL").size() == REGION_COUNT
				and checkpoint_engine.get_investment_completion_reports().size() == 32
				and _report_ids_are_unique(checkpoint_engine.get_investment_completion_reports())
				and _report_ids_match(checkpoint_engine.get_investment_completion_reports(),
					engine.get_investment_completion_reports()),
				"32-project continuation restores budget, active orders and reports")
			frame_monitor.phase = "checkpoint32-continue"
			var continuation_ok := true
			for continuation_day in range(checkpoint_day + 1, final_completion_day + 1):
				var continued := checkpoint_clock.advance_one_day()
				if not bool(continued.get("success", false)):
					continuation_ok = false
					break
			var continued_reports: Array = checkpoint_engine.get_investment_completion_reports()
			_check(continuation_ok and checkpoint_engine.get_step_index()
				== checkpoint_step + final_completion_day - checkpoint_day
				and checkpoint_engine.get_current_date() != checkpoint_date
				and continued_reports.size() == PROJECT_COUNT
				and checkpoint_engine.get_active_investments("PL").is_empty()
				and _report_ids_are_unique(continued_reports)
				and _report_ids_contain(checkpoint_reports, continued_reports),
				"restored 32-project checkpoint continues through all 48 projects without duplicate reports")
			print("SAVE_STALL_RUN run=%d phase=checkpoint-32 save_ms=%.3f date=%s active=%d reports=%d continued_to_48=%s" % [
				run_index, checkpoint_usec / 1000.0, checkpoint_date,
				checkpoint_engine.get_active_investments("PL").size(),
				continued_reports.size(), str(continuation_ok)])
		await process_frame
		if day == first_completion_day or day == second_completion_day \
				or day == checkpoint_day or day == final_completion_day:
			print("SAVE_STALL_RUN run=%d phase=completion day=%d reports=%d date=%s budget_pln=%d" % [
				run_index, day, engine.get_investment_completion_reports().size(),
				engine.get_current_date(), engine.get_investment_budget("PL")])
		if day == final_completion_day:
			_check(_report_ids_are_unique(engine.get_investment_completion_reports()),
				"48 completion report IDs are unique before final save")
			frame_monitor.phase = "after48-diagnostics"
			var stage_started := Time.get_ticks_usec()
			var captured := Snapshot.capture(engine, clock.export_save_state(), _empty_view())
			_metrics.snapshot.append(Time.get_ticks_usec() - stage_started)
			_check(captured.success, "snapshot captures all 48 projects for run %d" % run_index)
			var created_doc: Dictionary = service.create_document(engine, clock,
				"48-project benchmark", compatibility)
			_check(created_doc.success, "save document builds for the 48-project snapshot")
			stage_started = Time.get_ticks_usec()
			var encoded := Codec.encode(created_doc.document)
			_metrics.encode.append(Time.get_ticks_usec() - stage_started)
			_check(encoded.success, "codec encodes the 48-project snapshot")
			stage_started = Time.get_ticks_usec()
			var validation := Validator.validate_document(created_doc.document, compatibility)
			_metrics.validation.append(Time.get_ticks_usec() - stage_started)
			_check(validation.success, "validator accepts the 48-project snapshot")
			await process_frame
			var final_save_started := Time.get_ticks_usec()
			frame_monitor.phase = "after48-save"
			var final_save: Dictionary = service.save_named("after-48-%d" % run_index,
				engine, clock, "After 48 projects", compatibility, {}, true, _capture_thumbnail())
			_check(final_save.success, "manual save after 48 completed projects succeeds")
			var repository_diagnostics: Dictionary = service.repository.get_last_save_diagnostics()
			_metrics.repo_write.append(int(repository_diagnostics.get("temporary_write", 0)))
			_metrics.repo_verify.append(int(repository_diagnostics.get("temporary_verify", 0)))
			var final_save_usec := Time.get_ticks_usec() - final_save_started
			await process_frame
			var restore_engine := _make_engine(catalog, config)
			frame_monitor.phase = "after48-restore"
			var restore_clock := Clock.new()
			_check(restore_clock.configure(restore_engine) == OK, "restore clock configures")
			var restore_started := Time.get_ticks_usec()
			var restored := service.restore_save("after-48-%d" % run_index,
				restore_engine, restore_clock, compatibility)
			_metrics.load.append(Time.get_ticks_usec() - restore_started)
			await process_frame
			_check(restored.success and restore_engine.get_current_date() == engine.get_current_date()
				and restore_engine.get_investment_budget("PL") == engine.get_investment_budget("PL")
				and restore_engine.get_investment_completion_reports().size() == PROJECT_COUNT
				and _report_ids_are_unique(restore_engine.get_investment_completion_reports())
				and _report_ids_match(restore_engine.get_investment_completion_reports(),
					engine.get_investment_completion_reports()),
				"48-project load preserves date, budget and each completion report")
			_metrics.step_max.append(maximum_step_usec)
			_metrics.month_autosave.append(maximum_month_save_usec)
			_metrics.report_update_max.append(report_batch.maximum_update_usec)
			print("SAVE_STALL_RUN run=%d phase=after-48 total_save_ms=%.3f snapshot_ms=%.3f encode_ms=%.3f validate_ms=%.3f repo_write_ms=%.3f repo_verify_ms=%.3f load_ms=%.3f reports=%d active=%d reports_ui_max_ms=%.3f step_max_ms=%.3f" % [
				run_index, final_save_usec / 1000.0,
				float(_metrics.snapshot.back()) / 1000.0,
				float(_metrics.encode.back()) / 1000.0,
				float(_metrics.validation.back()) / 1000.0,
				float(_metrics.repo_write.back()) / 1000.0,
				float(_metrics.repo_verify.back()) / 1000.0,
				float(_metrics.load.back()) / 1000.0,
				restore_engine.get_investment_completion_reports().size(),
				restore_engine.get_active_investments("PL").size(),
				report_batch.maximum_update_usec / 1000.0,
				maximum_step_usec / 1000.0])

	_check(engine.get_investment_completion_reports().size() == PROJECT_COUNT,
		"three rounds finish exactly 48 projects")
	var autosave_count: int = service.repository.list_saves("autosave").size()
	while autosave_count < Repository.AUTOSAVE_LIMIT:
		frame_monitor.phase = "rotation-fixture-save"
		var filler := service.save_autosave(engine, clock, "Rotation fixture", compatibility,
			{}, true, _capture_thumbnail())
		_check(filler.success, "rotation fixture save succeeds")
		autosave_count += 1
		await process_frame
	frame_monitor.phase = "rotation-save"
	var rotation_started := Time.get_ticks_usec()
	var rotated := service.save_autosave(engine, clock, "Rotation stress", compatibility,
		{}, true, _capture_thumbnail())
	var rotation_elapsed_usec := Time.get_ticks_usec() - rotation_started
	_metrics.rotation_autosave.append(rotation_elapsed_usec)
	var rotation_diagnostics: Dictionary = service.repository.get_last_save_diagnostics()
	_metrics.repo_rotation.append(int(rotation_diagnostics.get("rotation", 0)))
	_check(rotated.success and service.repository.list_saves("autosave").size() == Repository.AUTOSAVE_LIMIT,
		"eleventh autosave rotates to ten without failing the campaign")
	frame_monitor.phase = "catalog-scan"
	var catalog_started := Time.get_ticks_usec()
	var catalog_records := service.repository.list_saves()
	_metrics.catalog.append(Time.get_ticks_usec() - catalog_started)
	_check(catalog_records.size() >= Repository.AUTOSAVE_LIMIT + 2,
		"catalog retains manual, quick and ten autosaves")
	frame_monitor.phase = "catalog-ui-refresh"
	var ui_started := Time.get_ticks_usec()
	save_panel._refresh_slots()
	_metrics.ui_refresh.append(Time.get_ticks_usec() - ui_started)
	await process_frame
	_metrics.frame_max.append(frame_monitor.maximum_usec)
	print("SAVE_STALL_RUN run=%d phase=rotation autosaves=%d records=%d rotation_save_ms=%.3f rotation_scan_ms=%.3f catalog_scan_ms=%.3f ui_refresh_ms=%.3f thumbnail_ms=%.3f frame_max_ms=%.3f frame_max_phase=%s" % [
		run_index, service.repository.list_saves("autosave").size(), catalog_records.size(),
		float(rotation_elapsed_usec) / 1000.0,
		float(_metrics.repo_rotation.back()) / 1000.0,
		float(_metrics.catalog.back()) / 1000.0,
		float(_metrics.ui_refresh.back()) / 1000.0,
		float(_metrics.thumbnail.back()) / 1000.0 if not _metrics.thumbnail.is_empty() else -1.0,
		frame_monitor.maximum_usec / 1000.0, frame_monitor.maximum_phase])
	service.repository = null
	save_panel.queue_free()
	event_panel.queue_free()
	await process_frame
	_remove_absolute_tree(ProjectSettings.globalize_path(directory))


func _make_catalog() -> Catalog:
	var catalog := Catalog.new()
	catalog.add_country(Country.new("PL", "Polska", "PL"))
	for index in REGION_COUNT:
		var id := "R%02d" % index
		catalog.add_region(Region.new(id, "Województwo %d" % index, "PL", "PL", 1, id,
			Geometry.new("synthetic", id, "EPSG:2180", "2025-01-01")))
		catalog.add_population_snapshot(PopulationSnapshot.new(id, 1_000_000,
			"synthetic", "2024-12-31", true))
	return catalog


func _make_engine(catalog: Catalog, config: Dictionary) -> SimulationEngine:
	var copy := SimulationEngine.new()
	if copy.initialize(catalog, config) != OK:
		return null
	return copy


func _start_batch(engine: SimulationEngine, ids: Array[String], start: int, count: int) -> bool:
	for index in range(start, start + count):
		var started: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": ids[index], "scale": _investment_scale})
		if not started.success:
			printerr("Investment setup failed in %s: %s" % [ids[index], str(started.error)])
			return false
	return true


func _set_stress_budget(engine: SimulationEngine) -> void:
	var required_budget := _investment_cost * PROJECT_COUNT
	if engine.get_investment_budget("PL") < required_budget:
		var extra: int = required_budget - engine.get_investment_budget("PL")
		engine._budget += extra
		engine._month_finances.opening_balance_pln += extra
		engine._month_finances.closing_balance_pln += extra
		var annual_state: Dictionary = engine._annual_report_state.duplicate(true)
		var annual_accumulator: Dictionary = annual_state.get("accumulator", {}).duplicate(true)
		annual_accumulator["opening_balance_pln"] = int(annual_accumulator.get("opening_balance_pln", 0)) + extra
		annual_accumulator["closing_balance_pln"] = int(annual_accumulator.get("closing_balance_pln", 0)) + extra
		annual_state["accumulator"] = annual_accumulator
		engine._annual_report_state = annual_state


func _measure_thumbnail() -> int:
	if DisplayServer.get_name() == "headless":
		return -1
	var started_usec := Time.get_ticks_usec()
	var image := _capture_thumbnail()
	if image == null or image.is_empty():
		printerr("Rendered viewport did not provide an image for save thumbnail diagnostics")
		_failures += 1
		return -1
	return Time.get_ticks_usec() - started_usec


func _capture_thumbnail() -> Image:
	if DisplayServer.get_name() == "headless":
		return null
	var texture: Texture2D = root.get_texture()
	return texture.get_image() if texture != null else null


func _empty_view() -> Dictionary:
	return {}


func _document_size(service: Service, engine: SimulationEngine, clock: Clock,
		compatibility: Dictionary) -> int:
	var created := service.create_document(engine, clock, "Size probe", compatibility)
	if not created.success:
		return 0
	var encoded: Dictionary = Codec.encode(created.document)
	return encoded.text.to_utf8_buffer().size() if encoded.success else 0


func _check(value: bool, message: String) -> void:
	if not value:
		_failures += 1
		printerr("FAIL: ", message)


func _report_ids_are_unique(reports: Array) -> bool:
	var seen := {}
	for report_value in reports:
		if not report_value is Dictionary:
			return false
		var report_id := str(report_value.get("report_id", ""))
		if report_id.is_empty() or seen.has(report_id):
			return false
		seen[report_id] = true
	return true


func _report_ids_match(left: Array, right: Array) -> bool:
	if left.size() != right.size() or not _report_ids_are_unique(left) or not _report_ids_are_unique(right):
		return false
	var left_ids: Array[String] = []
	var right_ids: Array[String] = []
	for report_value in left:
		left_ids.append(str(report_value.report_id))
	for report_value in right:
		right_ids.append(str(report_value.report_id))
	left_ids.sort()
	right_ids.sort()
	return left_ids == right_ids


func _report_ids_contain(expected: Array, actual: Array) -> bool:
	if not _report_ids_are_unique(expected) or not _report_ids_are_unique(actual):
		return false
	var actual_ids := {}
	for report_value in actual:
		actual_ids[str(report_value.report_id)] = true
	for report_value in expected:
		if not actual_ids.has(str(report_value.report_id)):
			return false
	return true


func _remove_absolute_tree(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	directory.list_dir_begin()
	var name := directory.get_next()
	while not name.is_empty():
		if name != "." and name != "..":
			var child := path.path_join(name)
			if directory.current_is_dir():
				_remove_absolute_tree(child)
			else:
				DirAccess.remove_absolute(child)
		name = directory.get_next()
	directory.list_dir_end()
	directory = null
	DirAccess.remove_absolute(path)
