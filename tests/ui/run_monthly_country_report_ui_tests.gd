extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const Fixture = preload("res://tests/map/map_fixture.gd")
const Money = preload("res://scripts/ui/finance_format.gd")
const SIZES := [Vector2i(1600, 900), Vector2i(1920, 1080)]

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)


func _settle() -> void:
	for _frame in 5:
		await process_frame


func _run() -> void:
	var capture_directory := OS.get_environment("NATIONS82_MONTHLY_REPORT_CAPTURE_DIR")
	var capture_requested := "--capture" in OS.get_cmdline_user_args() or not capture_directory.is_empty()
	var capture := capture_requested and DisplayServer.get_name() != "headless"
	var fixture := Fixture.new()
	var viewport := SubViewport.new()
	viewport.size = SIZES[0]
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var main = MainScene.instantiate()
	if main.get_script() == null or fixture.setup() != OK \
			or fixture.load_mesh(fixture.source) != OK:
		printerr("Cannot prepare monthly report UI fixture")
		quit(1)
		return
	fixture.remove_map_labels()
	main.data_directory = fixture.directory
	viewport.add_child(main)
	await _settle()
	if not main._data_initialized:
		printerr("Monthly report UI fixture did not initialize")
		quit(1)
		return
	var region_id: String = Fixture.ID
	var engine = main.simulation_engine
	var clock = main.simulation_runner.clock
	main._save_service = null
	_check(engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": region_id, "scale": "SMALL"}).success,
		"synthetic region accepts a project for the monthly report")
	clock.set_speed(3)
	clock.set_paused(false)
	for _day in 31:
		var advanced: Dictionary = clock.advance(1.0 / float(clock.get_days_per_second()))
		_check(advanced.success and advanced.steps == 1,
			"maximum-speed clock advances to a closed period")
	var report: Dictionary = engine.get_reader().get_last_month_summary()
	_check(report.get("end_date") == "2025-01-31"
		and report.monthly_completed_projects.size() == 1,
		"closed report exposes the completed project to the UI")
	_check(report.monthly_completed_projects[0].maintenance_cost_before_pln == 0
		and report.monthly_completed_projects[0].maintenance_cost_after_pln == 2_000,
		"closed report preserves the project's separate daily public upkeep change")
	_check(not main._monthly_country_report_panel.visible
		and not main._event_journal_panel._monthly_report_button.disabled,
		"journal enables report access after the first month closes")
	main._event_journal_panel.open_panel()
	main._event_journal_panel._monthly_report_button.pressed.emit()
	_check(main._monthly_country_report_panel.visible
		and not main._event_journal_panel.visible,
		"journal action opens the country report")
	var report_text := _collect_label_text(main._monthly_country_report_panel)
	_check(report_text.contains("Migracja ekonomiczna · napływ")
		and report_text.contains("Migracja spontaniczna · napływ")
		and report_text.contains("Stawka spontaniczna: 1–2 bps")
		and report_text.contains("Napływ brutto") and report_text.contains("Saldo kraju"),
		"country report shows migration components, the configured rate and combined flows")
	_check(report_text.contains("Utrzymanie należne")
		and report_text.contains("Utrzymanie zapłacone")
		and report_text.contains("Niedobór utrzymania")
		and report_text.contains("nie przechodzi dalej jako dług")
		and report_text.contains("Stały koszt publicznego utrzymania: 0 zł/dzień → 2 000 zł/dzień"),
		"country report separates due upkeep, paid upkeep, shortfall and project cause")
	var report_with_refund: Dictionary = report.duplicate(true)
	report_with_refund["investment_refunds_pln"] = 8_000_000
	report_with_refund["net_change_pln"] += 8_000_000
	report_with_refund["closing_balance_pln"] += 8_000_000
	main._monthly_country_report_panel.configure(report_with_refund, engine._catalog)
	var refund_text := _collect_label_text(main._monthly_country_report_panel)
	_check(refund_text.contains("Zwroty inwestycyjne")
		and refund_text.contains(Money.exact(8_000_000))
		and refund_text.contains("zwroty")
		and report_with_refund.net_change_pln == report.net_change_pln + 8_000_000,
		"monthly country report displays cancellation refunds and their reconciled formula")
	main._monthly_country_report_panel.configure(report, engine._catalog)
	_check(not clock.is_paused(), "opening the report does not pause maximum-speed play")
	var report_date: String = engine.get_current_date()
	for size in SIZES:
		viewport.size = size
		await _settle()
		_check(main._monthly_country_report_panel.get_global_rect().position.x >= 0.0
			and main._monthly_country_report_panel.get_global_rect().end.x <= size.x
			and main._monthly_country_report_panel.get_global_rect().end.y <= size.y,
			"report panel remains in the %dx%d viewport" % [size.x, size.y])
		_check(main._monthly_country_report_panel.get_region_buttons().size() == 1,
			"completed project exposes a direct region button")
		if capture:
			var directory := capture_directory if not capture_directory.is_empty() \
				else ProjectSettings.globalize_path("res://artifacts/pr-82-monthly-report")
			DirAccess.make_dir_recursive_absolute(directory)
			var path := "%s/monthly-country-report-%dx%d.png" % [directory, size.x, size.y]
			_check(viewport.get_texture().get_image().save_png(path) == OK,
				"report screenshot saved at %dx%d" % [size.x, size.y])
	_check(not clock.is_paused(), "report remains nonmodal while simulation runs")
	var region_buttons: Array[Button] = main._monthly_country_report_panel.get_region_buttons()
	if not region_buttons.is_empty():
		region_buttons[0].pressed.emit()
		await _settle()
	_check(not main._monthly_country_report_panel.visible
		and main.selection_controller.get_selected_region_id() == region_id
		and main.region_info_controller.is_open(),
		"region button closes the report and opens its region")
	_check(not clock.is_paused(), "opening a reported region does not force a pause")
	_check(engine.get_reader().get_last_month_summary() == report,
		"opening the report and region leaves the closed snapshot unchanged")
	var reached_year_boundary := true
	var boundary_steps := 0
	while engine.get_current_date().substr(0, 4) == "2025" and boundary_steps < 400:
		var advanced: Dictionary = clock.advance(1.0 / float(clock.get_days_per_second()))
		if not advanced.get("success", false) or advanced.get("steps", 0) != 1:
			reached_year_boundary = false
			break
		boundary_steps += 1
	var annual_report: Dictionary = engine.get_reader().get_last_annual_report()
	_check(reached_year_boundary and engine.get_current_date() == "2026-01-01"
		and annual_report.get("end_date") == "2025-12-31"
		and annual_report.get("days") == 365 and annual_report.get("months") == 12,
		"annual report becomes available after settling the full year through December 31 (%s / %s / days=%s / months=%s)" % [
			str(reached_year_boundary), engine.get_current_date(), str(annual_report.get("days")),
			str(annual_report.get("months"))])
	main._event_journal_panel.open_panel()
	main._event_journal_panel._monthly_report_button.pressed.emit()
	_check(main._monthly_country_report_panel.visible
		and not main._event_journal_panel.visible,
		"annual report remains reachable from the existing event journal report action")
	main._monthly_country_report_panel._annual_report_button.pressed.emit()
	var annual_text := _collect_label_text(main._monthly_country_report_panel)
	_check(annual_text.contains("RAPORT PAŃSTWA · ROCZNY")
		and annual_text.contains("365 dni · 12 zamkniętych miesięcy")
		and annual_text.contains("Produkcja modelowa na mieszkańca")
		and annual_text.contains("Wpływ przydzielony do budżetu")
		and annual_text.contains("Podatki modelowe")
		and annual_text.contains("Wydatki budowlane")
		and annual_text.contains("Największa zmiana infrastruktury")
		and annual_text.contains("Najmniejsza zmiana infrastruktury")
		and annual_text.contains("Największa zmiana produkcji na mieszkańca")
		and annual_text.contains("Najmniejsza zmiana produkcji na mieszkańca")
		and annual_text.contains("Program rozwoju na koniec roku"),
		"annual panel labels regional changes, model output, program status and budget ledger")
	var annual_report_date: String = engine.get_current_date()
	for size in SIZES:
		viewport.size = size
		await _settle()
		_check(main._monthly_country_report_panel.get_global_rect().position.x >= 0.0
			and main._monthly_country_report_panel.get_global_rect().end.x <= size.x
			and main._monthly_country_report_panel.get_global_rect().end.y <= size.y,
			"annual report panel remains in the %dx%d viewport" % [size.x, size.y])
	main._monthly_country_report_panel._monthly_report_button.pressed.emit()
	var monthly_return_text := _collect_label_text(main._monthly_country_report_panel)
	_check(monthly_return_text.contains("RAPORT PAŃSTWA · MIESIĘCZNY")
		and not clock.is_paused(),
		"report switch returns to the monthly report without pausing the running campaign")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	main._input(escape)
	_check(engine.get_current_date() >= report_date and engine.get_current_date() >= annual_report_date,
		"simulation date remains monotonic while the report is open")
	print("Monthly country report UI tests: %d checks, %d failures" % [_checks, _failures])
	fixture.cleanup()
	quit(0 if _failures == 0 else 1)


func _collect_label_text(node: Node) -> String:
	var result := ""
	if node is Label:
		result += node.text + "\n"
	for child in node.get_children():
		result += _collect_label_text(child)
	return result
