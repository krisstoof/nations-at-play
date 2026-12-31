extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const Fixture = preload("res://tests/map/map_fixture.gd")
const Modes = preload("res://scripts/map/modes/map_mode_controller.gd")
const Money = preload("res://scripts/ui/finance_format.gd")
const ViewModel = preload("res://scripts/ui/region_info_view_model.gd")
const RegionState = preload("res://scripts/domain/world/region_state.gd")
const PopulationState = preload("res://scripts/domain/population/population_state.gd")
const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const CountryDefinition = preload("res://scripts/domain/geography/country_definition.gd")
const RegionDefinition = preload("res://scripts/domain/geography/region_definition.gd")
const GeometryReference = preload("res://scripts/domain/geography/geometry_reference.gd")
const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")
const InvestmentDialog = preload("res://scripts/ui/investment_dialog.gd")
const PopulationScale = preload("res://scripts/map/modes/population_color_scale.gd")
const ClockTests = preload("res://tests/simulation/run_clock_tests.gd")
const InfrastructurePanel = preload("res://scripts/ui/infrastructure_panel.gd")
const EventJournalPanel = preload("res://scripts/ui/event_journal_panel.gd")
const Attractiveness = preload("res://scripts/simulation/regional_attractiveness_calculator.gd")
const MapModeSpy = preload("res://tests/ui/map_mode_refresh_spy.gd")
const InvestmentEngineSpy = preload("res://tests/ui/investment_engine_spy.gd")
const InvestmentPanelSpy = preload("res://tests/ui/infrastructure_panel_spy.gd")
const SimulationTests = preload("res://tests/simulation/run_simulation_tests.gd")
const ACTION_WINDOW_TEST_RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1366, 768),
	Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)]
const ACTION_WINDOW_TEST_SCALES := [0.8, 0.9, 1.0, 1.1, 1.2]
const SIZES := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(1366, 768)]
const OUTLINE_CAPTURE_DIR := "res://artifacts/pr-148-outline"

var _checks := 0
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_errors += 1
		printerr("FAIL: ", message)


func _region_detail(territory, field: String) -> Control:
	var section := "region"
	if field in ["PopulationValue", "PopulationShare", "PopulationStatus", "PopulationDate", "PopulationSource"]:
		section = "population"
	elif field in ["InvestmentHistory", "InvestmentReportButton"]:
		section = "history"
	if field == "Name":
		return territory.get_node("Padding/Content/Header/Name")
	if field == "InvestmentDeadline":
		return territory.get_node("Padding/Content/ActiveInvestmentSummary")
	return territory.get_node("Padding/Content/Sections/SectionList/Section_%s/Body/%s" % [section, field])


func _settle() -> void:
	for frame in 5:
		await process_frame


func _await_layout_observation_frame() -> void:
	if DisplayServer.get_name() == "headless":
		await process_frame
	else:
		await RenderingServer.frame_post_draw


func _run() -> void:
	var real := "--real" in OS.get_cmdline_user_args()
	var region_id := "PL-ADM1-28" if real else Fixture.ID
	var fixture := Fixture.new()
	var viewport := SubViewport.new()
	viewport.size = SIZES[0]
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var main := MainScene.instantiate()
	if main.get_script() == null:
		printerr("Main scene script failed to load")
		main.free()
		quit(1)
		return
	if not real:
		if fixture.setup() != OK or fixture.load_mesh(fixture.source) != OK:
			printerr("Cannot prepare HUD fixture")
			quit(1)
			return
		fixture.remove_map_labels()
		main.data_directory = fixture.directory
	else:
		main.data_directory = main.LEGACY_POLAND_DATA_DIRECTORY
	viewport.add_child(main)
	await _settle()
	if not main._data_initialized:
		printerr("HUD fixture did not initialize")
		quit(1)
		return
	_diag("main-ready", main)

	var top: PanelContainer = main.get_node("TopBar")
	var scale_overlay: PanelContainer = main.get_node("MapScaleOverlay")
	var selector: MapModeSelector = main.map_mode_selector
	var territory: RegionInfoPanel = main.region_info_panel
	var selection = main.selection_controller.get_selection_state()
	var outline: Node2D = main.renderer.get_selection_overlay()
	if "--only-action-bar-150" in OS.get_cmdline_user_args():
		await _verify_action_bar_150_smoke(viewport, main, region_id)
		main.free()
		viewport.free()
		if not real:
			fixture.cleanup()
		for _frame in 4:
			await process_frame
		print("HUD #150 tests: %d passed, %d failed" % [_checks - _errors, _errors])
		quit(0 if _errors == 0 else 1)
		return
	selection.select(region_id)
	await _settle()
	_check(main.region_management_panel.visible
		and main.region_management_panel.get_region_id() == region_id
		and not main._investment_dialog.visible,
		"selecting a managed region opens its panel without opening the investment dialog")
	var ui_layers: Array[CanvasItem] = [territory, main.region_management_panel, selector, top,
		scale_overlay, main.status, main._event_journal_panel,
		main._monthly_country_report_panel, main._active_investment_panel,
		main._region_comparison_panel]
	for control: CanvasItem in ui_layers:
		_check(_effective_canvas_z(control) > _effective_canvas_z(outline),
			"%s renders above the selected-region outline" % control.name)
	_check(_effective_canvas_z(selector.get_legend_panel()) > _effective_canvas_z(outline),
		"map legend renders above the selected-region outline")
	_check(territory.is_visible_in_tree() and outline.visible and selection.get_selected_region_id() == region_id,
		"region panel opens with the selected outline still visible on the exposed map")
	_check(main.region_management_panel.visible
		and main.region_management_panel.get_region_id() == region_id,
		"managed-region selection opens the contextual bottom panel automatically")
	_check(top.is_visible_in_tree() and scale_overlay.is_visible_in_tree(),
		"top bar and zoom ruler are visible over the selected map")
	_check(top._navigation_menu_button.visible
		and top.get_navigation_item_button(301) != null
		and main._event_journal_panel.get_reports().is_empty(),
		"event journal remains available in a campaign with no completed projects")
	_check(scale_overlay._ruler._meters_per_pixel > 0.0 and not scale_overlay._zoom.visible
		and not scale_overlay._credits.visible and is_equal_approx(scale_overlay.modulate.a, 0.5),
		"map ruler stays text-free and half-transparent while tracking the current projection")
	_check(scale_overlay._ruler.tooltip_text.contains("TERYT"),
		"map source attribution remains available in the ruler tooltip")
	if "--capture" in OS.get_cmdline_user_args():
		await _capture_outline_layering(viewport, main, region_id)
	if "--capture-outline-only" in OS.get_cmdline_user_args():
		main.queue_free()
		quit(0 if _errors == 0 else 1)
		return
	top._toggle_navigation_menu()
	await _settle()
	top._on_navigation_menu_item_pressed(301)
	await _settle()
	_check(not top.navigation_menu_is_open()
		and main._event_journal_panel.visible and main._event_journal_panel._empty_message.visible,
		"empty journal opens and explains where future events will appear")
	_check(_effective_canvas_z(main._event_journal_panel) > _effective_canvas_z(outline),
		"event journal renders above the selected-region outline")
	await _capture_event_journal(viewport, "01-empty-1280x720.png")
	var journal_key := InputEventKey.new()
	journal_key.keycode = KEY_J
	journal_key.physical_keycode = KEY_J
	journal_key.pressed = true
	var journal_escape := InputEventKey.new()
	journal_escape.keycode = KEY_ESCAPE
	journal_escape.pressed = true
	main._input(journal_key)
	_check(main._event_journal_panel.visible, "J does not toggle the journal while search has text focus")
	journal_key.echo = true
	main._event_journal_panel._search.release_focus()
	main._input(journal_key)
	_check(main._event_journal_panel.visible, "key repeat does not toggle the event journal")
	journal_key.echo = false
	main._input(journal_escape)
	_check(not main._event_journal_panel.visible and not main._save_panel.visible,
		"Escape closes the journal before opening the game menu")
	main._input(journal_key)
	_check(main._event_journal_panel.visible, "J opens the event journal")
	main._event_journal_panel._search.release_focus()
	main._input(journal_key)
	_check(not main._event_journal_panel.visible, "J toggles the event journal closed without text focus")
	main._monthly_country_report_panel.open_panel()
	await _settle()
	_check(main._monthly_country_report_panel.visible
		and _effective_canvas_z(main._monthly_country_report_panel) > _effective_canvas_z(outline),
		"monthly report renders above the selected-region outline")
	main._monthly_country_report_panel.close_panel()
	main._active_investment_panel.open_panel()
	await _settle()
	_check(main._active_investment_panel.visible
		and _effective_canvas_z(main._active_investment_panel) > _effective_canvas_z(outline),
		"active investment list renders above the selected-region outline")
	main._active_investment_panel.close_panel()
	var other_id := "PL-ADM1-04"
	_check(top.get_theme_stylebox("panel") == scale_overlay.get_theme_stylebox("panel"), "map scale overlay shares the HUD theme")
	_check(selector.get_theme_stylebox("panel") == territory.get_theme_stylebox("panel"), "panels share the theme")
	_check(top._date.text == "01.01.2025" and not top._pause.disabled and not top._faster.disabled
		and top._slower.disabled and top._speed_label.text == "Pauza · 1"
		and top._speed_label.tooltip_text.contains("0,25 dnia/s")
		and top._pause.text == "▶ Wznów" and top._pause.tooltip_text.contains("Wznów"),
		"paused clock shows level one, its tooltip rate, and the resume action")
	var default_speed_one_events: Array = InputMap.action_get_events("time_speed_1")
	var remapped_speed_key := InputEventKey.new()
	remapped_speed_key.physical_keycode = KEY_Q
	InputMap.action_erase_events("time_speed_1")
	InputMap.action_add_event("time_speed_1", remapped_speed_key)
	top.set_speed(1)
	_check(top._speed_label.tooltip_text.contains("klawisz Q"),
		"speed tooltip follows the remapped user shortcut")
	InputMap.action_erase_events("time_speed_1")
	for speed_event in default_speed_one_events:
		InputMap.action_add_event("time_speed_1", speed_event)
	top.set_speed(1)
	top._step.pressed.emit()
	_check(top._date.text == "02.01.2025" and main.simulation_engine.get_step_index() == 1, "manual day updates date")
	top._slower.pressed.emit()
	_check(main.simulation_runner.clock.get_speed() == 1 and top._slower.disabled
		and top._speed_label.text == "Pauza · 1"
		and top._speed_label.tooltip_text.contains("0,25 dnia/s"),
		"slowest level is clear and disables the slower control")
	top._faster.pressed.emit()
	_check(main.simulation_runner.clock.get_speed() == 2 and main.simulation_runner.clock.is_paused()
		and top._speed_label.text == "Pauza · 2" and top._speed_label.tooltip_text.contains("0,5 dnia/s")
		and top._date.text == "02.01.2025",
		"faster control changes level without resuming or advancing a day")
	top._faster.pressed.emit()
	_check(main.simulation_runner.clock.get_speed() == 3
		and top._speed_label.text == "Pauza · 3"
		and top._speed_label.tooltip_text.contains("1 dzień/s"),
		"speed control reaches level three and exposes its rate in a tooltip")
	top._faster.pressed.emit()
	_check(main.simulation_runner.clock.get_speed() == 4 and top._faster.disabled
		and top._speed_label.text == "Pauza · 4"
		and top._faster.tooltip_text.contains("3 dni/s"),
		"fastest control stops at level four and shows its rate in a tooltip")
	top._slower.pressed.emit()
	_check(main.simulation_runner.clock.get_speed() == 3 and main.simulation_runner.clock.is_paused(),
		"slower control changes speed and preserves the paused state")
	top._pause.pressed.emit()
	_check(not main.simulation_runner.clock.is_paused() and top._pause.text == "Ⅱ Wstrzymaj"
		and top._speed_label.text == "Tempo · 3"
		and top._speed_label.tooltip_text.contains("1 dzień/s")
		and top._pause.tooltip_text.contains("Wstrzymaj"),
		"pause button resumes and shows active level, rate tooltip, and pause action")
	top._slower.pressed.emit()
	_check(main.simulation_runner.clock.get_speed() == 2 and not main.simulation_runner.clock.is_paused(),
		"slower control changes speed and preserves the running state")
	top._pause.pressed.emit()
	_check(main.simulation_runner.clock.is_paused() and not top._step.disabled
		and top._pause.text == "▶ Wznów" and top._speed_label.text == "Pauza · 2"
		and top._speed_label.tooltip_text.contains("0,5 dnia/s"),
		"pause enables manual step and shows level two with its tooltip rate")
	main.simulation_runner.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(main.simulation_runner.clock.is_paused(), "focus loss pauses clock")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_SPACE
	key.pressed = true
	main.simulation_runner._input(key)
	_check(not main.simulation_runner.clock.is_paused(), "space resumes clock once")
	key.echo = true
	main.simulation_runner._input(key)
	_check(not main.simulation_runner.clock.is_paused(), "key repeat ignored")
	main.simulation_runner.clock.set_paused(true)
	await _test_clock_input(viewport, main, top, selection, region_id)
	if "--clock-capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await _capture_clock_states(viewport, main, top)
	_check(selector.get_mode_button(Modes.Mode.ADMINISTRATIVE).button_pressed, "administrative mode starts active")
	_check(main.atlas_overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE, "compass ignores mouse")
	_check(ViewModel.format_decimal(35558.5, 1) == "35 558,5", "Polish decimal formatting")
	_check(ViewModel.format_population(5508322) == "5 508 322", "Polish grouping")
	_check((main.map_label_layer != null) == real, "optional labels")
	if not real:
		_check(main.status.is_warning(), "missing optional layers show warning")
		main.status._toggle.pressed.emit()
		_check(not main.status._message.visible, "warnings can be dismissed")
		main.status._toggle.pressed.emit()
		_check(main.status._message.visible, "warnings can be reopened")

	for resolution: Vector2i in SIZES:
		viewport.size = resolution
		for mode in [Modes.Mode.ADMINISTRATIVE, Modes.Mode.POPULATION]:
			selector.get_mode_button(mode).pressed.emit()
			_check(selector.get_mode_button(mode).button_pressed, "requested mode becomes active")
			for collapsed in [false, true]:
				selector.set_collapsed(collapsed)
				for opened in [false, true]:
					if opened:
						if selection.get_selected_region_id() == region_id and not territory.visible:
							selection.clear()
							await _settle()
						selection.select(region_id)
					else:
						territory.close_requested.emit()
					await _settle()
					_check(territory.visible == opened, "territory follows selection")
					_check(selector.get_legend_panel().is_visible_in_tree() == (not collapsed and mode == Modes.Mode.POPULATION), "legend visibility")
					if selector.get_legend_panel().is_visible_in_tree():
						_check(_effective_canvas_z(selector.get_legend_panel())
							> _effective_canvas_z(main.renderer.get_selection_overlay()),
							"visible map legend renders above the selected-region outline")
					_check(selector.size.x < 80.0 if collapsed else selector.size.x >= 240.0, "selector width")
					_check(not selector.get_global_rect().intersects(top.get_global_rect())
						and not selector.get_global_rect().intersects(scale_overlay.get_global_rect()),
						"selector and map scale occupy separate areas")
					_check(viewport.get_visible_rect().encloses(scale_overlay.get_global_rect())
						and (not territory.visible or not scale_overlay.get_global_rect().intersects(territory.get_global_rect())),
						"map scale stays visible and clear of the region panel")
					if opened:
						_check(not selector.get_global_rect().intersects(territory.get_global_rect()), "side panels do not collide")
					for zoom in [1.0, 2.0, 4.0, 8.0, 16.0]:
						main.camera.reset_view()
						if zoom > 1.0:
							main.camera.zoom_at(main.camera.size / 2.0, zoom)
							main.camera._process(2.0)
						var fit: Rect2 = main.get_camera_fit_rect()
						_check(fit.is_equal_approx(main.camera.camera_state.fit_rect), "camera uses current HUD geometry")
						_check(is_equal_approx(main.camera.camera_state.zoom, zoom), "logical zoom")
						_check(main.renderer.find_child("ADM2BorderLOD", true, false) == null,
							"county borders are absent at every zoom")
						if main.map_label_layer != null:
							_check_label_exclusions(main)
						if zoom == 1.0:
							var bounds: Rect2 = main.renderer.get_map_bounds()
							var projected := Rect2(main.camera.map_to_screen(bounds.position), bounds.size * main.camera.get_effective_scale())
							_check(fit.encloses(projected), "Home fits the whole map between the panels")
						else:
							selector.set_collapsed(not collapsed)
							await _settle()
							_check(is_equal_approx(main.camera.camera_state.zoom, zoom), "collapse preserves logical zoom")
							selector.set_collapsed(collapsed)
							await _settle()

	await _verify_legend_scroll(viewport, main)
	_diag("legend-and-layout-checks", main)
	selection.select(region_id)
	await _settle()
	var population: Label = _region_detail(territory, "PopulationValue")
	_check(territory.find_child("CountyCount", true, false) == null, "strategic region details omit county count")
	_check((population.text != ViewModel.NO_DATA) == real, "optional population is not converted to zero")
	if real:
		var reader = main.simulation_engine.get_reader()
		_check(reader.aggregate_population("PL").total_population == 37489087, "production population aggregate")
		_check(reader.get_active_region_ids().size() == 16, "only ADM1 is active")
		var old_population: int = reader.get_region_population(region_id)
		var old_total: int = reader.aggregate_population("PL").total_population
		var changed_ids: Array[String] = [region_id]
		main.map_mode_controller.set_mode(Modes.Mode.POPULATION)
		_check(main.simulation_engine._world.update_population(region_id, PopulationState.new(5000000)) == OK,
			"test fixture changes one simulation state")
		main.simulation_engine.regions_changed.emit(changed_ids)
		await process_frame
		_check(population.text == ViewModel.format_population(5000000), "selected panel refreshes")
		_check(_region_detail(territory, "PopulationStatus").text == "Stan symulacji", "changed value is labeled")
		_check(reader.aggregate_population("PL").total_population == old_total - old_population + 5000000,
			"country aggregate refreshes")
		_check(main.map_mode_controller.get_legend().total_population == old_total - old_population + 5000000,
			"legend uses current population")
		_check(main.renderer.get_region(region_id).get_base_fill_color() == PopulationScale.color_for(5000000),
			"map color uses current population")
		_check(_region_detail(territory, "Density").text.contains(ViewModel.format_decimal(
			5000000.0 / (main.region_info_controller._map_data.get_projected_area_m2(region_id) / 1000000.0), 1)),
			"density uses current population")
		_check(selection.get_selected_region_id() == region_id, "refresh keeps selection")
		_check(main.simulation_engine._world.update_population(region_id, PopulationState.new(old_population)) == OK,
			"restore test population")
		main.simulation_engine.regions_changed.emit(changed_ids)
		await process_frame
		_check(_region_detail(territory, "Area").text.ends_with("km²"), "projected area from PRG")
		_check(_region_detail(territory, "Density").text.ends_with("os./km²"), "derived population density")
		_check(_region_detail(territory, "PopulationShare").visible, "complete population share")
		var region_name: Label = _region_detail(territory, "Name")
		var previous := region_name.text
		selection.select(other_id)
		_check(region_name.text != previous and territory.visible, "same panel updates on selection")
		if "--capture" in OS.get_cmdline_user_args():
			await _capture(viewport, main, region_id)
			await _verify_window_resize()
	selection.select(region_id)
	await _settle()
	await _test_management_panel_position_stability(viewport, main, region_id)
	await _verify_three_click_investment(viewport, main, territory, region_id)
	await _verify_modal_project_choices(main, territory, selection, region_id)
	var investment = main._investment_dialog.get_investment_panel()
	var budget_country := "PL" if real else "T"
	var expected_balance: int = main.simulation_engine.get_reader().get_investment_budget(budget_country) - 50_000_000
	investment._confirm.pressed.emit()
	await process_frame
	var before_completion: Dictionary = main.simulation_engine.export_save_state()
	_check(main.simulation_engine.get_reader().get_investment_budget(budget_country) == expected_balance, "investment budget reflected in engine")
	_check(investment._progress.visible and top._finance_button.visible \
		and top._finance_button.tooltip_text.contains(Money.exact(expected_balance)), "investment progress and visible finance balance tooltip")
	main._investment_dialog.close_dialog()
	for target in top._finance_hints + top._finance_values:
		var finance_point: Vector2 = target.get_global_rect().get_center()
		for down in [true, false]:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = down
			click.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
			click.position = finance_point
			click.global_position = finance_point
			viewport.push_input(click, true)
			await _settle()
		_check(top._finance_panel.visible, "finance caption and value respond to mouse")
		if target != top._finance_values.back():
			top._finance_panel.hide()
			await _settle()
	_check(top._finance_panel.visible and top._finance_rows["Wydatki inwestycyjne"].text == "50 000 000 zł",
		"finance panel shows investment expense")
	if "--finance-capture" in OS.get_cmdline_user_args():
		for size in SIZES:
			viewport.size = size
			await _settle()
			await RenderingServer.frame_post_draw
			var path := "res://.godot/finance-%dx%d.png" % [size.x, size.y]
			_check(viewport.get_texture().get_image().save_png(path) == OK, "finance screenshot")
			var panel_path := "res://.godot/finance-panel-%dx%d.png" % [size.x, size.y]
			_check(top._finance_panel.get_texture().get_image().save_png(panel_path) == OK, "finance panel screenshot")

	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	top._unhandled_key_input(escape)
	_check(not top._finance_panel.visible, "Escape closes finance popup")
	var map_clicks: Array[Vector2] = []
	main.camera.click_requested.connect(func(point): map_clicks.append(point))
	var map_point: Vector2 = main.camera.get_global_rect().get_center()
	_push_click(viewport, map_point)
	await _settle()
	_check(not map_clicks.is_empty(), "map accepts clicks after finance panel closes")
	territory.close_requested.emit()
	selection.select(region_id)
	territory.select_investment_tab()
	main.region_management_panel.get_development_panel()._open.pressed.emit()
	await _settle()
	_check(main._investment_dialog.visible and investment._progress.visible,
		"active investment survives reopening the dialog from its region tile")
	if "--capture" in OS.get_cmdline_user_args():
		viewport.size = Vector2i(1600, 900)
		await _settle()
		await RenderingServer.frame_post_draw
		_check(viewport.get_texture().get_image().save_png("res://.godot/investment-before-1600x900.png") == OK,
			"pre-completion gameplay screenshot")
	for i in 30:
		main.simulation_engine.step()
	await process_frame
	_check(investment._index.text == "27 / 100" and not investment._progress.visible
		and investment._confirm.visible,
		"investment completion refreshes the open dialog quote (index=%s; progress=%s; confirm=%s)" % [
		investment._index.text, str(investment._progress.visible), str(investment._confirm.visible)])
	main._input(escape)
	_check(not main._investment_dialog.visible and main.region_info_controller.is_open(),
		"Escape closes the investment dialog before the region panel")
	main.simulation_engine.step()
	top._finance_button.pressed.emit()
	var completeness := "kompletne" if real else "niekompletne"
	_check(top._finance_panel.visible and top._finance_rows["Poprzednie podatki"].text.ends_with("zł") \
		and top._finance_rows["Poprzedni wynik"].text.ends_with("zł") and top._finance_rows["Poprzednia kompletność"].text == completeness,
		"last month finance summary includes taxes, net change and completeness")
	_check(top._finance_rows["Utrzymanie infrastruktury"].text == Money.exact(2_000) + "/d"
		and top._finance_rows["Prognozowany bilans ekonomiczny"].text == "Brak danych"
		and top._finance_rows["Zmiana salda po rozliczeniu"].text == "Brak danych"
		and top._finance_rows["Niedobór utrzymania w prognozie"].text == "Brak danych"
		and top._finance_rows["Utrzymanie zapłacone"].text == Money.exact(2_000)
		and top._finance_rows["Niedobór utrzymania"].text == Money.exact(0)
		and top._finance_rows["Poprzednie utrzymanie zapłacone"].text == Money.exact(0),
		"finance panel shows current upkeep, unknown-population forecast and period payment (%s | %s | %s | %s | %s)" % [
			top._finance_rows["Utrzymanie infrastruktury"].text,
			top._finance_rows["Prognozowany bilans ekonomiczny"].text,
			top._finance_rows["Utrzymanie zapłacone"].text,
			top._finance_rows["Niedobór utrzymania"].text,
			top._finance_rows["Poprzednie utrzymanie zapłacone"].text,
			])
	top._finance_panel.hide()
	_check(main._investment_notice.visible, "completion notification")
	_check(top.get_navigation_item_button(301).visible and main._event_journal_panel.get_reports().size() == 1,
		"completed investment has persistent report access after notification")
	_check(main._event_journal_panel._list.get_item_count() == 1
		and main._event_journal_panel._list.get_item_text(0).contains("Mała · Transport · +2 pkt infrastruktury"),
		"the completed report appears as one compact event row")
	var first_report: Dictionary = main.simulation_engine.get_investment_completion_reports()[0]
	_check(first_report.get("maintenance_cost_before_pln") == 0
		and first_report.get("maintenance_cost_after_pln") == 2_000,
		"completion snapshot records the project's separate daily public upkeep")
	var actual_notice: Control = main._investment_notice.get_child(0)
	main._event_journal_panel.open_panel()
	main._event_journal_panel._search.text = "no-matching-region"
	main._event_journal_panel._on_search_changed(main._event_journal_panel._search.text)
	await _settle()
	_check(main._event_journal_panel.get_result_count() == 0,
		"search can hide the report while the completion notification remains active")
	await _capture_event_journal(viewport, "02-no-results-1600x900.png")
	main._event_journal_panel.close_panel()
	await _settle()
	_push_click(viewport, actual_notice.get_global_rect().get_center())
	await _settle()
	_check(main._event_journal_panel.visible
		and main._event_journal_panel._selected_report_id == str(first_report.report_id)
		and main._event_journal_panel.get_result_count() == 1
		and main._event_journal_panel._search.text.is_empty()
		and main._event_journal_panel._table_cells[10].text.contains(ViewModel.format_population(2_000)),
		"clicking a completion notification opens its exact historical report (visible=%s, selected=%s, expected=%s, results=%d, search=%s, cell10=%s)" % [
			str(main._event_journal_panel.visible), main._event_journal_panel._selected_report_id,
			str(first_report.report_id), main._event_journal_panel.get_result_count(),
			main._event_journal_panel._search.text,
			main._event_journal_panel._table_cells[10].text])
	await _capture_event_journal(viewport, "03-notification-opens-report-1600x900.png")
	main._event_journal_panel.close_panel()
	await _test_event_journal_scroll(viewport, main, first_report, region_id)
	await _verify_investment_notice_mouse(viewport, main)
	await _test_notice_action_collisions(viewport, main, territory, region_id)
	_diag("first-completion", main)
	var parallel_report_panel := EventJournalPanel.new()
	main.add_child(parallel_report_panel)
	parallel_report_panel.configure(main.simulation_engine._catalog, [])
	var completed_campaign: Dictionary = main.simulation_engine.export_save_state()
	var old_campaign: Dictionary = before_completion.duplicate(true)
	old_campaign.erase("investment_completion_reports")
	_check(main.simulation_engine.restore_save_state(old_campaign) == OK, "restore old save without reports")
	main._restore_view_state({})
	_check(main._event_journal_panel.get_reports().is_empty() and top.get_navigation_item_button(301).visible
		and not main._event_journal_panel.visible
		and main._event_journal_panel._details.text.contains("Brak raportu"),
		"loading old campaign clears report UI")
	_check(main.simulation_engine.restore_save_state(completed_campaign) == OK, "restore campaign with report")
	main._restore_view_state({})
	_check(main._event_journal_panel.get_reports().size() == 1 and top.get_navigation_item_button(301).visible,
		"loading completed campaign replaces report history")
	_check(main.simulation_engine.restore_save_state(before_completion) == OK, "switch back to active campaign")
	main._restore_view_state({})
	for i in 30:
		main.simulation_engine.step()
	await process_frame
	_check(main._event_journal_panel.get_reports().size() == 1
		and main.simulation_engine.get_investment_completion_reports().size() == 1
		and main._event_journal_panel._list.get_item_count() == 1,
		"completion after restoring active campaign creates one fresh report")
	parallel_report_panel.add_report(first_report)
	var second_report: Dictionary = first_report.duplicate(true)
	second_report.report_id = "investment-parallel-ui-test"
	second_report.order_id = second_report.report_id
	parallel_report_panel.add_report(second_report)
	_check(parallel_report_panel.get_reports().size() == 2,
		"completion report list retains multiple same-day projects")
	var rebuild_count: int = parallel_report_panel._list_rebuild_count
	var render_count: int = parallel_report_panel._detail_render_count
	var report_batch: Array[Dictionary] = []
	for index in 16:
		var report: Dictionary = first_report.duplicate(true)
		report.report_id = "investment-batch-ui-%02d" % index
		report.order_id = report.report_id
		report_batch.append(report)
	parallel_report_panel.add_reports(report_batch)
	_check(parallel_report_panel.get_reports().size() == 18
		and parallel_report_panel._list.get_item_count() == 18,
		"batched report arrivals append every item without replacing history")
	_check(parallel_report_panel._list.get_item_text(0).contains("Mała · Transport · +2 pkt infrastruktury"),
		"journal rows show the project type and its signed effect")
	_check(parallel_report_panel._table.get_child_count() == 20
		and parallel_report_panel._table_cell_creation_count == 20
		and parallel_report_panel._list_rebuild_count == rebuild_count
		and parallel_report_panel._detail_render_count == render_count,
		"hidden report panel reuses table cells and skips unnecessary detail renders")
	var page_batch: Array[Dictionary] = []
	for index in 185:
		var report: Dictionary = first_report.duplicate(true)
		report.report_id = "event-journal-page-%03d" % index
		report.order_id = report.report_id
		if index % 2 == 1:
			report.investment_scale = "LARGE"
			report.infrastructure_after = report.infrastructure_before + 10
			if not report.economy_after.is_empty():
				report.economy_after.infrastructure_index = report.infrastructure_after
			var score := Attractiveness.calculate(report.infrastructure_after,
				int(report.get("employment_bonus_after_bps", 0)))
			if score.success and report.get("attractiveness_after") != null:
				report.attractiveness_after = score.attractiveness_score
			if report.has("maintenance_cost_before_pln"):
				report.maintenance_cost_after_pln = report.maintenance_cost_before_pln + 10_000
		page_batch.append(report)
	parallel_report_panel.add_reports(page_batch)
	_check(parallel_report_panel.get_reports().size() == 203
		and parallel_report_panel.get_page_count() == 3
		and parallel_report_panel.get_page_entries().size() == 100
		and parallel_report_panel._list.get_item_count() == 100,
		"a 203-event journal shows exactly 100 rows on its first page")
	parallel_report_panel._change_page(2)
	_check(parallel_report_panel.get_page_entries().size() == 100
		and parallel_report_panel._current_page == 2,
		"the second journal page contains the next 100 events")
	parallel_report_panel._change_page(3)
	_check(parallel_report_panel.get_page_entries().size() == 3
		and parallel_report_panel._list.get_item_count() == 3,
		"the final journal page contains only the remaining events")
	parallel_report_panel._change_page(1)
	parallel_report_panel._scale_filter.select(1)
	parallel_report_panel._on_scale_filter_selected(1)
	_check(parallel_report_panel.get_result_count() > 0
		and parallel_report_panel.get_result_count() < 203,
		"the visible investment-scale selector filters a long journal")
	parallel_report_panel._clear_filters()
	parallel_report_panel.select_report(first_report.report_id)
	parallel_report_panel.show()
	await process_frame
	var selected_report_id: String = parallel_report_panel._selected_report_id
	var renders_after_open: int = parallel_report_panel._detail_render_count
	var newest_report: Dictionary = first_report.duplicate(true)
	newest_report.report_id = "investment-newest-ui-test"
	newest_report.order_id = newest_report.report_id
	parallel_report_panel.add_reports([newest_report])
	_check(parallel_report_panel._selected_report_id == selected_report_id
		and parallel_report_panel._detail_render_count == renders_after_open,
		"visible report selection persists and an unchanged selection is not rendered twice")
	var regional_signal := {"signal_id": "infrastructure_gap:%s:%s" % [region_id,
		main.simulation_engine.get_country_id()],
		"event_id": "REGIONAL_PROBLEM:infrastructure_gap:%s:%s:2025-01-31" % [region_id,
			main.simulation_engine.get_country_id()],
		"signal_type": "infrastructure_gap", "scope": "region",
		"country_id": main.simulation_engine.get_country_id(), "region_id": region_id,
		"region_name": "Test region", "title": "Infrastruktura poniżej średniej",
		"metric_id": "infrastructure_gap_points", "metric_label": "Różnica infrastruktury od średniej",
		"metric_value": 12.5, "threshold": 10,
		"threshold_label": "co najmniej 10 pkt poniżej średniej",
		"context": "Infrastruktura 10 pkt; okres 01.01.2025–31.01.2025.",
		"occurrence_date": "2025-01-31", "evaluation_date": "2025-01-31",
		"period_start_date": "2025-01-01", "period_end_date": "2025-01-31",
		"condition_change": "started"}
	parallel_report_panel.configure(main.simulation_engine._catalog, [],
		main.simulation_engine.get_country_id(), main.simulation_engine.get_active_region_ids(),
		"2025-01-31", [], [regional_signal])
	parallel_report_panel.open_panel()
	_check(parallel_report_panel.select_event(str(regional_signal.event_id))
		and parallel_report_panel._list.get_item_count() == 1
		and parallel_report_panel._list.get_item_text(0).contains("Infrastruktura poniżej średniej")
		and parallel_report_panel._title.text == "Infrastruktura poniżej średniej"
		and parallel_report_panel._details.text.contains("Okres danych")
		and parallel_report_panel._impact.text.contains("Infrastruktura 10 pkt")
		and parallel_report_panel._table_cells[5].text == "12.5"
		and not parallel_report_panel._show_region_button.disabled,
		"journal opens current signal context, measured threshold and region navigation")
	var signal_navigation: Array[Dictionary] = []
	parallel_report_panel.show_region_requested.connect(
		func(report: Dictionary) -> void: signal_navigation.append(report))
	parallel_report_panel._show_region_button.pressed.emit()
	_check(signal_navigation.size() == 1
		and signal_navigation[0].get("event_type") == "REGIONAL_PROBLEM"
		and signal_navigation[0].get("region_id") == region_id,
		"regional signal journal action navigates to its source region without investment data")
	parallel_report_panel.investment_requested.connect(main._open_investment_dialog)
	_check(parallel_report_panel._investment_button.visible
		and parallel_report_panel._investment_button.text == "Sprawdź transport"
		and parallel_report_panel._investment_button.get_meta("preferred_type_id") == "TRANSPORT",
		"confirmed infrastructure signals offer the matching investment choice")
	parallel_report_panel._investment_button.pressed.emit()
	_check(main._investment_dialog.visible and main._investment_dialog.get_region_id() == region_id
		and main._investment_dialog.get_investment_panel()._selected_type == 0,
		"the regional signal opens the shared investment dialog with transport preselected")
	main._investment_dialog.close_dialog()
	var housing_signal: Dictionary = regional_signal.duplicate(true)
	housing_signal["signal_id"] = "blocked_housing_capacity:%s:%s" % [region_id,
		main.simulation_engine.get_country_id()]
	housing_signal["event_id"] = "REGIONAL_PROBLEM:" + str(housing_signal.signal_id) + ":2025-01-31"
	housing_signal["signal_type"] = "blocked_housing_capacity"
	housing_signal["title"] = "Brak wolnej pojemności mieszkaniowej"
	parallel_report_panel.configure(main.simulation_engine._catalog, [],
		main.simulation_engine.get_country_id(), main.simulation_engine.get_active_region_ids(),
		"2025-01-31", [], [housing_signal])
	parallel_report_panel.open_panel()
	_check(parallel_report_panel.select_event(str(housing_signal.event_id))
		and parallel_report_panel._investment_button.text == "Sprawdź mieszkalnictwo"
		and parallel_report_panel._investment_button.get_meta("preferred_type_id") == "HOUSING",
		"confirmed housing-capacity signals open the matching project choice")
	var migration_signal: Dictionary = regional_signal.duplicate(true)
	migration_signal["signal_id"] = "negative_net_migration:%s:%s" % [region_id,
		main.simulation_engine.get_country_id()]
	migration_signal["event_id"] = "REGIONAL_PROBLEM:" + str(migration_signal.signal_id) + ":2025-01-31"
	migration_signal["signal_type"] = "negative_net_migration"
	migration_signal["title"] = "Odpływ netto"
	parallel_report_panel.configure(main.simulation_engine._catalog, [],
		main.simulation_engine.get_country_id(), main.simulation_engine.get_active_region_ids(),
		"2025-01-31", [], [migration_signal])
	parallel_report_panel.open_panel()
	_check(parallel_report_panel.select_event(str(migration_signal.event_id))
		and parallel_report_panel._investment_button.text == "Otwórz wybór inwestycji"
		and str(parallel_report_panel._investment_button.get_meta("preferred_type_id", "")).is_empty(),
		"negative migration opens a neutral choice without assigning a cause")
	parallel_report_panel.free()
	top.get_navigation_item_button(301).pressed.emit()
	await _settle()
	_check(main._event_journal_panel.visible and main._event_journal_panel._title.text.contains("Ukończono inwestycję"),
		"Dziennik menu action reopens the report after notification")
	main._event_journal_panel._show_region_button.pressed.emit()
	_check(main.selection_controller.get_selected_region_id() == region_id,
		"report can navigate to the correct selected region")
	_check(main.region_info_controller.is_open(), "report opens the selected region panel")
	await _settle()
	territory.select_information_tab()
	var report_link: Button = _region_detail(territory, "InvestmentReportButton")
	_check(report_link.visible, "selected region exposes its latest completed report link")
	territory.select_investment_tab()
	_check(main.region_management_panel.visible, "region action window can open beside its information panel")
	report_link.pressed.emit()
	_check(main._event_journal_panel.visible
		and main._event_journal_panel._selected_report_id == str(first_report.report_id)
		and not main.region_management_panel.visible,
		"region link opens the matching report and closes the action window to avoid overlap")
	main._event_journal_panel.close_panel()
	await _capture_event_journal(viewport, "04-map-region-from-report-1600x900.png")
	# The offline fixture contains only one region whose bounds equal the whole map.
	# Add surrounding map space so that panning can move this region out of view.
	var original_map_bounds: Rect2 = main.camera.camera_state.map_bounds
	var original_camera_bounds: Rect2 = main.camera.camera_state.camera_bounds
	if not real:
		var expanded_bounds := original_map_bounds.grow(20.0)
		main.camera.camera_state.map_bounds = expanded_bounds
		main.camera.camera_state.camera_bounds = expanded_bounds
	main.camera.zoom_at(main.camera.size / 2.0, 16.0)
	main.camera._process(2.0)
	var selected_bounds: Rect2 = main.selection_controller.get_selected_region_bounds()
	main.camera.pan_by(Vector2(-100000, -100000))
	var outside: bool = not main.camera.get_visible_map_rect().intersects(selected_bounds)
	if not outside:
		main.camera.pan_by(Vector2(200000, 200000))
		outside = not main.camera.get_visible_map_rect().intersects(selected_bounds)
	_check(outside, "selected region moved completely outside camera")
	top.get_navigation_item_button(301).pressed.emit()
	main._event_journal_panel._show_region_button.pressed.emit()
	await _settle()
	_check(main.camera.get_visible_map_rect().intersects(selected_bounds), "show region reveals already selected region")
	_check(main.camera.map_to_screen(selected_bounds.get_center()).distance_to(main.camera.camera_state.fit_rect.get_center()) < 2.0,
		"show region centers selected region within available camera area")
	top.get_navigation_item_button(301).pressed.emit()
	main._input(escape)
	_check(not main._event_journal_panel.visible and main.region_info_controller.is_open()
		and main.selection_controller.get_selected_region_id() == region_id, "Escape closes report while retaining region panel and selection")
	main.camera.camera_state.map_bounds = original_map_bounds
	main.camera.camera_state.camera_bounds = original_camera_bounds
	main.camera.reset_view()
	for i in 3:
		var long_notice := Label.new()
		long_notice.text = "zachodniopomorskie: inwestycja ukończona · otwórz raport"
		long_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		main._investment_notice.add_child(long_notice)
	for resolution: Vector2i in [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		main._queue_investment_notice_layout()
		top.get_navigation_item_button(301).pressed.emit()
		await _settle()
		if resolution in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]:
			await _capture_event_journal(viewport, "journal-%dx%d.png" % [resolution.x, resolution.y])
		var notice_rect: Rect2 = main._investment_notice_scroll.get_global_rect()
		_check(viewport.get_visible_rect().encloses(notice_rect), "notifications fit viewport %s" % resolution)
		for obstacle in [top, selector, territory, main.status, scale_overlay,
			main.region_management_panel, main._event_journal_panel, main._monthly_country_report_panel]:
			if obstacle.visible and main._investment_notice_scroll.visible:
				_check(not notice_rect.intersects(obstacle.get_global_rect()),
					"notifications avoid overlay %s at %s (notice=%s overlay=%s)" % [
					obstacle.name, resolution, str(notice_rect), str(obstacle.get_global_rect())])
		if "--capture" in OS.get_cmdline_user_args():
			main._event_journal_panel.hide()
			await RenderingServer.frame_post_draw
			var notice_path := "res://artifacts/pr-81-event-journal/notifications-%dx%d.png" % [resolution.x, resolution.y]
			_check(viewport.get_texture().get_image().save_png(notice_path) == OK, "%s notices screenshot" % resolution)
			main._event_journal_panel.show()
		var navigation_rect: Rect2 = top._navigation_menu_button.get_global_rect()
		_check(top.get_global_rect().encloses(navigation_rect), "navigation button inside top bar %s" % resolution)
		for control in [top._game_menu, top._finance_button, top._date, top._pause,
			top._step, top._slower, top._speed_label, top._faster]:
			_check(not navigation_rect.intersects(control.get_global_rect()),
				"navigation button does not overlap %s at %s" % [control.name, resolution])
			if not viewport.get_visible_rect().encloses(control.get_global_rect()):
				print("OUT OF BOUNDS %s %s" % [control.name, str(control.get_global_rect())])
			_check(viewport.get_visible_rect().encloses(control.get_global_rect()), "top bar control accessible at %s" % resolution)
		_check(viewport.get_visible_rect().encloses(main._event_journal_panel.get_global_rect()),
			"investment report fits %s" % resolution)
		_check(main._event_journal_panel._signed(1) == "+1",
			"small non-zero report deltas retain their sign and value")
		if "--capture" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			var path := "res://artifacts/pr-81-event-journal/details-%dx%d.png" % [resolution.x, resolution.y]
			_check(viewport.get_texture().get_image().save_png(path) == OK, "%s report screenshot" % resolution)
		main._event_journal_panel.hide()
	main._event_journal_panel.hide()
	await _test_investment_quote_layout(viewport, main, territory, selection, region_id)
	if real:
		_diag("before-parallel-refresh", main)
		await _test_parallel_investment_refresh(main, selection, region_id, other_id)
		_diag("after-parallel-refresh", main)
	await _test_region_panel_clock_state(viewport, main, selection, territory, top, region_id)
	_diag("before-viewport-teardown", main)
	if is_instance_valid(main):
		main.free()
	await process_frame
	viewport.queue_free()
	for _frame in 4:
		await process_frame
	_diag("after-viewport-teardown", null)
	if not real:
		fixture.cleanup()
	print("HUD tests: %d passed, %d failed" % [_checks - _errors, _errors])
	quit(0 if _errors == 0 else 1)


func _diag(stage: String, main) -> void:
	if OS.get_environment("NATIONS_CAMPAIGN_DIAGNOSTICS") != "1":
		return
	if main == null:
		print("HUD_DIAG stage=%s" % stage)
		return
	print("HUD_DIAG stage=%s date=%s step=%d reports=%d notices=%d markers=%d table_cells=%d" % [
		stage, main.simulation_engine.get_current_date(), main.simulation_engine.get_step_index(),
		main._event_journal_panel.get_reports().size(),
		main._investment_notice.get_child_count(),
		main.map_change_overlay._effects.size(), main._event_journal_panel._table.get_child_count()])


func _test_management_panel_position_stability(viewport: SubViewport, main, region_id: String) -> void:
	var management_panel = main.region_management_panel
	var selection = main.selection_controller.get_selection_state()
	var initial_viewport_size := viewport.size
	var initial_ui_scale: float = main._user_ui_scale
	var region = main.simulation_engine._catalog.get_region(region_id)
	management_panel.close_panel()
	await _settle()
	_check(region != null and not management_panel.visible,
		"investment action panel can be closed before its layout checks")
	if region == null:
		return

	for resolution: Vector2i in ACTION_WINDOW_TEST_RESOLUTIONS:
		viewport.size = resolution
		for ui_scale: float in ACTION_WINDOW_TEST_SCALES:
			main._user_ui_scale = ui_scale
			main._on_main_resized()
			await _settle()
			selection.select(region_id)
			_check(main.region_info_panel.visible
				and _effective_canvas_z(main.region_info_panel) > _effective_canvas_z(main.renderer.get_selection_overlay()),
				"selected-region outline stays below the region panel at %s with UI scale %.1f" % [
					resolution, ui_scale])
			management_panel.set_region(region_id, region.name, true)
			_check(management_panel.open_for_region(region_id, region.name),
				"action window opens at %s with UI scale %.1f" % [resolution, ui_scale])
			_check(_effective_canvas_z(management_panel) > _effective_canvas_z(main.renderer.get_selection_overlay()),
				"action window renders above the selected outline at %s with UI scale %.1f" % [
					resolution, ui_scale])
			await _await_layout_observation_frame()
			var first_display_rect: Rect2 = management_panel.get_global_rect()
			await _await_layout_observation_frame()
			_check(first_display_rect.is_equal_approx(management_panel.get_global_rect()),
				"action window does not jump after display at %s, UI scale %.1f" % [resolution, ui_scale])
			var viewport_rect := viewport.get_visible_rect()
			_check(first_display_rect.position.x >= viewport_rect.position.x - 0.1
				and first_display_rect.position.y >= viewport_rect.position.y - 0.1
				and viewport_rect.end.x - first_display_rect.end.x >= -0.1
				and viewport_rect.end.y - first_display_rect.end.y >= -0.1,
				"first action window position is on screen at %s, UI scale %.1f (panel=%s viewport=%s)" % [
					resolution, ui_scale, first_display_rect, viewport_rect])
			for obstacle: Control in [main.get_node("TopBar"), main.get_node("MapScaleOverlay")]:
				if obstacle.is_visible_in_tree():
					_check(not first_display_rect.intersects(obstacle.get_global_rect()),
						"full-width region panel avoids %s at %s, UI scale %.1f (panel=%s obstacle=%s)" % [
							obstacle.name, resolution, ui_scale, first_display_rect, obstacle.get_global_rect()])
			_check(is_equal_approx(first_display_rect.position.x, 0.0)
				and float(resolution.x) - first_display_rect.end.x < 1.5,
				"region panel fills viewport width at %s, UI scale %.1f" % [resolution, ui_scale])
			var side_panel_rect: Rect2 = main.region_info_panel.get_global_rect()
			_check(main.region_info_panel.visible
				and side_panel_rect.end.y <= first_display_rect.position.y + 0.1,
				"side region panel lifts above the full-width panel at %s, UI scale %.1f" % [
					resolution, ui_scale])
			for mode in [Modes.Mode.ADMINISTRATIVE, Modes.Mode.POPULATION,
					Modes.Mode.POPULATION_CHANGE, Modes.Mode.TERRITORIAL_CONTROL]:
				var mode_button: Button = main.map_mode_selector.get_mode_button(mode)
				_check(not first_display_rect.intersects(mode_button.get_global_rect()),
					"full-width panel leaves map mode %s accessible at %s, UI scale %.1f" % [
						mode_button.tooltip_text, resolution, ui_scale])
			var scale_rect: Rect2 = main.get_node("MapScaleOverlay").get_global_rect()
			_check(scale_rect.end.y <= first_display_rect.position.y - 15.0
				and float(resolution.y) - first_display_rect.end.y >= 0.0
				and float(resolution.y) - first_display_rect.end.y < 1.0,
				"region panel stays at the screen bottom below the map scale at %s, UI scale %.1f" % [
					resolution, ui_scale])
			var tabs: TabContainer = management_panel.get_node("Padding/Content/ManagementTabs")
			management_panel.set_collapsed(true)
			await _await_layout_observation_frame()
			var collapsed_rect: Rect2 = management_panel.get_global_rect()
			var collapsed_side_rect: Rect2 = main.region_info_panel.get_global_rect()
			_check(management_panel.is_collapsed() and not tabs.visible
				and collapsed_rect.size.y < first_display_rect.size.y
				and is_equal_approx(collapsed_rect.position.x, 0.0)
				and float(resolution.x) - collapsed_rect.end.x < 1.5,
				"region management panel collapses its tabs at %s, UI scale %.1f" % [resolution, ui_scale])
			_check(collapsed_side_rect.end.y <= collapsed_rect.position.y + 0.1,
				"side region panel follows the collapsed panel height at %s, UI scale %.1f" % [
					resolution, ui_scale])
			_check(float(resolution.y) - collapsed_rect.end.y >= 0.0
				and float(resolution.y) - collapsed_rect.end.y < 1.0,
				"collapsed region panel remains attached to the screen bottom at %s, UI scale %.1f" % [
					resolution, ui_scale])
			management_panel.set_collapsed(false)
			await _await_layout_observation_frame()
			_check(first_display_rect.is_equal_approx(management_panel.get_global_rect()),
				"expanding the region panel restores its anchored layout at %s, UI scale %.1f" % [
					resolution, ui_scale])

			for reopen_index in 10:
				management_panel.close_panel()
				selection.select(region_id)
				await _settle()
				management_panel.set_region(region_id, region.name, true)
				_check(management_panel.open_for_region(region_id, region.name),
					"action window reopens cycle %d at %s, UI scale %.1f" % [
						reopen_index + 1, resolution, ui_scale])
				await _await_layout_observation_frame()
				var reopen_rect: Rect2 = management_panel.get_global_rect()
				_check(first_display_rect.is_equal_approx(reopen_rect),
					"action window position matches first opening after cycle %d at %s, UI scale %.1f" % [
						reopen_index + 1, resolution, ui_scale])
				await _await_layout_observation_frame()
				_check(reopen_rect.is_equal_approx(management_panel.get_global_rect()),
					"action window position stays stable after reopen %d at %s, UI scale %.1f" % [
						reopen_index + 1, resolution, ui_scale])
		management_panel.close_panel()
		selection.select(region_id)
		await _settle()

	main._user_ui_scale = initial_ui_scale
	viewport.size = initial_viewport_size
	main._on_main_resized()
	await _settle()


func _verify_three_click_investment(viewport: SubViewport, main, territory, region_id: String) -> void:
	var engine = main.simulation_engine
	var selection = main.selection_controller.get_selection_state()
	var state_before: Dictionary = engine.export_save_state()
	var camera_center: Vector2 = main.camera.screen_to_map(main.camera.size * 0.5)
	var camera_zoom: float = main.camera.camera_state.zoom
	var actual_clicks: Array[String] = []
	territory._manage_button.pressed.connect(func(): actual_clicks.append("manage"))
	_push_click(viewport, territory._manage_button.get_global_rect().get_center())
	await _settle()
	var management_panel = main.region_management_panel
	_check(management_panel.visible and not main._investment_dialog.visible,
		"quick manage reveals the development tab without opening an investment dialog")
	var launcher = management_panel.get_development_panel()
	launcher._open.pressed.connect(func(): actual_clicks.append("investment"))
	_push_click(viewport, launcher._open.get_global_rect().get_center())
	await _settle()
	var dialog = main._investment_dialog
	var investment = dialog.get_investment_panel()
	_check(dialog.visible and dialog.get_region_id() == region_id,
		"investment tile opens the shared dialog for the selected region")
	_check(actual_clicks == ["manage", "investment"],
		"first two physical clicks open region management and its investment tile")
	_check(investment._type_buttons.size() == 3
		and investment._type_buttons[0].name == "TransportInvestmentTile"
		and investment._type_buttons[1].name == "EconomicSiteInvestmentTile"
		and investment._type_buttons[2].name == "HousingInvestmentTile",
		"dialog presents three project type tiles")
	_check(investment._scale_buttons.size() == 3
		and investment._scale_buttons[0].text.begins_with("Ma")
		and investment._scale_buttons[1].text.contains("red")
		and investment._scale_buttons[2].text.begins_with("Du"),
		"dialog presents three named project scales")
	var dialog_scroll: ScrollContainer = dialog.get_node(
		"InvestmentDialogPanel/DialogPadding/DialogContent/InvestmentDialogScroll")
	_check(investment._confirm.get_parent().name == "InvestmentDialogActions"
		and not dialog_scroll.is_ancestor_of(investment._confirm),
		"confirmation stays outside the scrollable choices")
	var scale_details_are_complete := true
	for detail: Label in investment._scale_details:
		scale_details_are_complete = scale_details_are_complete and detail.text.contains("dni")
	_check(scale_details_are_complete and investment.get_quote_summary_text().contains("Koszt jednorazowy:")
		and investment.get_quote_summary_text().contains("Koszt stały:")
		and not investment._details_text.visible,
		"scale cards and the collapsed selected quote show the essential decision values")
	_check(investment._reason("insufficient_funds").length() > 5
		and investment._reason("investment_in_progress").contains("trwa")
		and investment._reason("effect_exceeds_maximum").contains("limit infrastruktury")
		and investment._reason("not_controlled").contains("kontrol"),
		"unavailable quotes explain funds, occupied region, infrastructure limit and control")
	_check(main.camera.screen_to_map(main.camera.size * 0.5).is_equal_approx(camera_center)
		and is_equal_approx(main.camera.camera_state.zoom, camera_zoom),
		"opening the investment dialog preserves camera position and zoom")
	if "--capture" in OS.get_cmdline_user_args() or "--capture-118" in OS.get_cmdline_user_args():
		await _capture_investment_quote(viewport, main)
	if "--capture-investment-details-real-data" in OS.get_cmdline_user_args():
		await _capture_real_investment_details_210(viewport, main)
	var previous_size: Vector2i = viewport.size
	var previous_ui_scale: float = main._user_ui_scale
	for resolution: Vector2i in [Vector2i(800, 480), Vector2i(1280, 720), Vector2i(1366, 768),
			Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		main._on_main_resized()
		await _settle()
		for ui_scale: float in [0.8, 1.0, 1.2]:
			main._user_ui_scale = ui_scale
			main._on_main_resized()
			await _settle()
			var dialog_rect: Rect2 = dialog.get_dialog_rect()
			_check(viewport.get_visible_rect().encloses(dialog_rect),
				"dialog fits %s at UI scale %.1f (dialog=%s viewport=%s)" % [
				resolution, ui_scale, dialog_rect, viewport.get_visible_rect()])
			if resolution.x >= 1280:
				for tile: Button in investment._type_buttons:
					_check(tile.visible and dialog_rect.encloses(tile.get_global_rect()),
						"type tile remains inside dialog at %s and scale %.1f" % [resolution, ui_scale])
			if resolution == Vector2i(1600, 900) or resolution == Vector2i(1920, 1080):
				var content_scroll: ScrollContainer = investment.get_parent() as ScrollContainer
				for detail: Label in investment._scale_details:
					_check(not detail.clip_text and content_scroll.get_global_rect().encloses(detail.get_global_rect()),
						"scale quote is not clipped or scrolled at %s and scale %.1f" % [resolution, ui_scale])
				_check(content_scroll.get_global_rect().encloses(investment._quote.get_global_rect()),
					"cost, deadline, effect, upkeep and net forecast fit without scrolling at %s and scale %.1f (quote=%s scroll=%s dialog=%s)" % [
					resolution, ui_scale, investment._quote.get_global_rect(), content_scroll.get_global_rect(), dialog_rect])
			_check(investment._confirm.visible and dialog_rect.encloses(investment._confirm.get_global_rect()),
				"primary action remains visible at %s and scale %.1f" % [resolution, ui_scale])
			_check(absf(dialog_rect.get_center().x - viewport.size.x * 0.5) <= 1.0
				and absf(dialog_rect.get_center().y - viewport.size.y * 0.5) <= 1.0,
				"dialog remains centered at %s and scale %.1f (dialog=%s main=%s)" % [
				resolution, ui_scale, dialog_rect, main.get_global_rect()])
	main._user_ui_scale = previous_ui_scale
	viewport.size = previous_size
	main._on_main_resized()
	await _settle()
	for resolution: Vector2i in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		main._user_ui_scale = 1.0
		main._on_main_resized()
		await _settle()
		var content_scroll: ScrollContainer = investment.get_parent() as ScrollContainer
		for type_index in investment._type_buttons.size():
			for scale_index in investment._scale_buttons.size():
				investment.set_project_choice(InfrastructurePanel.TYPE_IDS[type_index],
					InfrastructurePanel.SCALE_IDS[scale_index])
				await _settle()
				var expected_quote: Dictionary = engine.quote_infrastructure_investment(
					investment._command())
				var summary_fits := content_scroll.get_global_rect().encloses(investment._quote.get_global_rect())
				var details_button_fits: bool = dialog.get_dialog_rect().encloses(
					investment._details_toggle.get_global_rect())
				var summary_matches: bool = investment.get_quote_summary_text().contains(ViewModel.format_population(
					int(expected_quote.get("cost_pln", 0)))) \
					and investment.get_quote_summary_text().contains(investment._quote_effect_text(expected_quote))
				_check(summary_fits
					and details_button_fits and summary_matches,
					"all investment summaries fit and match the shared type/scale quote at %s (%s/%s) fit=%s button=%s match=%s" % [
					resolution, InfrastructurePanel.TYPE_IDS[type_index],
					InfrastructurePanel.SCALE_IDS[scale_index], summary_fits, details_button_fits,
					summary_matches])
				for detail: Label in investment._scale_details:
					_check(not detail.clip_text and content_scroll.get_global_rect().encloses(detail.get_global_rect()),
						"all scale quotes fit at %s for type %d" % [resolution, type_index])
				investment._details_toggle.button_pressed = true
				investment._details_toggle.pressed.emit()
				_check(investment._details_text.visible
					and investment._details_text.text.contains("Założenia i źródło:")
					and investment._details_text.text.contains("Historia regionu:"),
					"on-demand details remain available for %s/%s at %s" % [
					InfrastructurePanel.TYPE_IDS[type_index],
					InfrastructurePanel.SCALE_IDS[scale_index], resolution])
				if scale_index == 0 and DisplayServer.get_name() != "headless" \
						and "--capture-investment-details-210" in OS.get_cmdline_user_args():
					await _capture_investment_details_210(viewport, type_index, resolution, "expanded")
					if type_index == 0:
						content_scroll.scroll_vertical = int(content_scroll.get_v_scroll_bar().max_value)
						await _settle()
						await _capture_investment_details_210(viewport, type_index,
							resolution, "details-bottom")
						content_scroll.scroll_vertical = 0
				investment._details_toggle.button_pressed = false
				investment._details_toggle.pressed.emit()
				if scale_index == 0 and DisplayServer.get_name() != "headless" \
						and "--capture-investment-details-210" in OS.get_cmdline_user_args():
					await _capture_investment_details_210(viewport, type_index, resolution, "summary")
	investment.set_project_choice("TRANSPORT", "SMALL")
	viewport.size = previous_size
	main._user_ui_scale = previous_ui_scale
	main._on_main_resized()
	await _settle()
	if "--capture-investment-dialog-106" in OS.get_cmdline_user_args():
		await _capture_investment_dialog_106(viewport, main)
	var clock = main.simulation_runner.clock
	clock.set_paused(true)
	var zoom_before_map_zoom: float = main.camera.camera_state.zoom
	main.camera.zoom_at(main.camera.size * 0.5, 1.5)
	main.camera._process(1.0)
	_check(dialog.visible and management_panel.visible
		and selection.get_selected_region_id() == region_id and clock.is_paused()
		and not is_equal_approx(main.camera.camera_state.zoom, zoom_before_map_zoom),
		"investment dialog remains open through map zoom while the clock stays paused")
	var medium_button: Button = investment._scale_buttons[1]
	medium_button.pressed.connect(func(): actual_clicks.append("medium"))
	_push_click(viewport, medium_button.get_global_rect().get_center())
	await _settle()
	_check(investment.get_quote_summary_text().contains("Koszt jednorazowy:") and not investment._confirm.disabled,
		"third physical click chooses a scale and refreshes the shared quote")
	investment._confirm.pressed.connect(func(): actual_clicks.append("confirm"))
	_push_click(viewport, investment._confirm.get_global_rect().get_center())
	await _settle()
	_check(actual_clicks == ["manage", "investment", "medium", "confirm"]
		and engine.get_active_investment(region_id).get("investment_scale", "") == "MEDIUM",
		"confirmation starts the selected order only after all four physical clicks "
		+ "(clicks=%s order=%s)" % [actual_clicks, engine.get_active_investment(region_id)])
	_check(selection.get_selected_region_id() == region_id,
		"investment confirmation retains the selected region")
	_check(engine.restore_save_state(state_before) == OK, "quick action fixture restores the original campaign state")
	main._on_game_loaded()
	var active_regions: Array[String] = engine.get_active_region_ids()
	if active_regions.size() > 1:
		var other_region := active_regions[1] if active_regions[0] == region_id else active_regions[0]
		selection.select(other_region)
		await _settle()
		_check(dialog.get_region_id() == region_id,
			"selection changes do not silently retarget an open dialog")
		_check(main._open_investment_dialog(other_region)
			and dialog.get_region_id() == other_region,
			"an explicit shared-dialog request can retarget to another region")
	var camera_after_restore: Vector2 = main.camera.screen_to_map(main.camera.size * 0.5)
	var zoom_after_restore: float = main.camera.camera_state.zoom
	dialog.close_dialog()
	management_panel.close_panel()
	await _settle()
	_check(not dialog.visible and not management_panel.visible
		and main.camera.screen_to_map(main.camera.size * 0.5).is_equal_approx(camera_after_restore)
		and is_equal_approx(main.camera.camera_state.zoom, zoom_after_restore),
		"closing the dialog and region window leaves camera unchanged")


func _verify_modal_project_choices(main, territory, selection, region_id: String) -> void:
	var engine = main.simulation_engine
	var dialog = main._investment_dialog
	_check(not dialog.visible, "selection and quick management leave the investment dialog closed")
	_check(main._open_investment_dialog(region_id), "explicit region action opens the shared investment dialog")
	var investment = dialog.get_investment_panel()
	_check(dialog.visible and dialog.get_region_id() == region_id
		and investment._type_buttons.size() == 3 and investment._scale_buttons.size() == 3,
		"shared dialog shows one region, three project types and three scales")
	_check(investment._type_buttons[0].custom_minimum_size.x >= 180.0
		and investment._type_buttons[0].custom_minimum_size.y >= 96.0,
		"project types use compact, equal tiles with readable room for their summary")
	investment._type_buttons[1].pressed.emit()
	_check(investment._command().investment_type_id == "ECONOMIC_SITE"
		and investment.get_quote_summary_text().contains("Modelowy bonus zatrudnienia"),
		"economic site selection uses the existing quote engine and shows its employment effect")
	_check(investment.get_quote_summary_text().contains("Prognoza dodatkowych pracujących:")
		and investment.get_quote_summary_text().contains(investment._quote_employment_delta_text(
			engine.quote_infrastructure_investment(investment._command()))),
		"economic site summary shows the quote's predicted change in employed people")
	investment._type_buttons[2].pressed.emit()
	var housing_quote: Dictionary = engine.quote_infrastructure_investment(investment._command())
	_check(investment._command().investment_type_id == "HOUSING"
		and ((housing_quote.has("housing_capacity_people")
			and int(housing_quote.get("housing_capacity_people", 0)) > 0
			and investment.get_quote_summary_text().contains("Pojemno"))
			or (not housing_quote.available
				and investment.get_quote_summary_text().contains("Niedostępna:"))),
		"housing selection shows its effect or the quote engine's unavailability reason")
	investment._type_buttons[0].pressed.emit()
	investment._scale_buttons[0].pressed.emit()
	var transport_quote: Dictionary = engine.quote_infrastructure_investment(investment._command())
	_check(investment._command().investment_type_id == "TRANSPORT"
		and transport_quote.available and not investment._confirm.disabled,
		"transport selection restores an available shared quote")
	_check(investment.get_quote_summary_text().contains("Koszt jednorazowy:")
		and investment.get_quote_summary_text().contains("Termin:")
		and investment.get_quote_summary_text().contains("Efekt po ukończeniu")
		and investment.get_quote_summary_text().contains("Koszt stały:")
		and not investment.get_quote_summary_text().contains("Produkcja:")
		and not investment.get_quote_summary_text().contains("Prognoza dodatkowych pracujących:")
		and investment._details_toggle.visible and not investment._details_text.visible,
		"primary transport quote shows decision essentials without extra employment details")
	_check(not investment._quote.tooltip_text.contains("/d/dzień"),
		"net forecast tooltip does not repeat the daily time unit")
	var details_budget_before: int = engine.get_reader().get_investment_budget(engine.get_country_id())
	var details_step_before: int = engine.get_step_index()
	var details_camera_before: Vector2 = main.camera.camera_state.position
	investment._details_toggle.button_pressed = true
	investment._details_toggle.pressed.emit()
	_check(investment._details_text.visible
		and investment._details_text.text.contains("Prognoza budżetu (na dzień):")
		and investment._details_text.text.contains("Założenia i źródło:")
		and investment._details_text.text.contains("Historia regionu:")
		and investment._details_text.text.contains("Budżet po zleceniu:")
		and investment._details_text.text.contains("Warunkowo po ukończeniu")
		and investment._details_text.text.contains("Grupy społeczne:")
		and investment._details_text.text.contains("Zatwierdzenie:"),
		"expanded quote explains budget, assumptions, source, approval and available history")
	investment._details_toggle.button_pressed = false
	investment._details_toggle.pressed.emit()
	_check(not investment._details_text.visible
		and engine.get_reader().get_investment_budget(engine.get_country_id()) == details_budget_before
		and engine.get_step_index() == details_step_before
		and main.camera.camera_state.position == details_camera_before
		and engine.get_reader().get_active_investment(region_id).is_empty(),
		"expanding and collapsing details does not issue a command, advance time or move the camera")
	_check(investment._details_text.text.contains("zmiana netto "
			+ InfrastructurePanel.format_daily_delta(transport_quote.get("daily_available_funds_delta_pln")))
		and investment._details_text.text.contains("wpływ do puli "
			+ InfrastructurePanel.format_daily_delta(transport_quote.get("investment_delta_pln")))
		and investment._quote.tooltip_text.contains("Dostępne środki:"),
		"expanded quote exposes net funds, investment pool and available balance")
	var zero_forecast := InfrastructurePanel.format_daily_delta(0)
	var positive_forecast := InfrastructurePanel.format_daily_delta(12_000)
	_check(InfrastructurePanel.format_daily_delta(null) == "Brak danych"
		and zero_forecast.contains("0") and not zero_forecast.begins_with("+")
		and positive_forecast.begins_with("+") and positive_forecast.contains("12")
		and positive_forecast.ends_with("/d")
		and InfrastructurePanel._net_change_warning(-12_000).contains("ujemna")
		and InfrastructurePanel._net_change_warning(0).is_empty(),
		"unknown investment forecast values stay distinct from measured zero")
	_check(investment._scale_effect_for_type(1, {}) == "Efekt: brak danych"
		and investment._scale_effect_for_type(1, {"employment_bonus_bps": 0}).contains("0 pb"),
		"scale cards distinguish an unknown effect from a measured zero effect")
	var workforce_limit_text: String = investment._quote_employment_limit_text({
		"current_employed_people": 50, "predicted_employed_people": 50,
		"available_workforce_people": 50})
	_check(workforce_limit_text.contains("50") and workforce_limit_text.contains("dostępna siła robocza"),
		"quote names the actual modeled workforce cap")
	var original_state = engine._world.get_region_state(region_id)
	var unconstrained_population := PopulationState.new(1_000_000, 900_000, 0, true)
	_check(engine._world.replace_region_state(RegionState.new(region_id,
		original_state.territorial_control, original_state.infrastructure_index, unconstrained_population,
		original_state.active_order_ids, original_state.employment_bonus_bps)) == OK,
		"prepare a known workforce capacity above the modelled employment forecast")
	investment.set_project_choice("ECONOMIC_SITE", "MEDIUM")
	var unconstrained_quote: Dictionary = engine.quote_infrastructure_investment(investment._command())
	_check(not unconstrained_quote.get("workforce_limited", true)
		and investment._quote_workforce_warning(unconstrained_quote).is_empty(),
		"a workforce above modelled employment does not create a limiting warning")
	var constrained_population := PopulationState.new(1_000_000, 300, 250, true)
	_check(engine._world.replace_region_state(RegionState.new(region_id,
		original_state.territorial_control, original_state.infrastructure_index, constrained_population,
		original_state.active_order_ids, original_state.employment_bonus_bps)) == OK,
		"prepare a known 50-person workforce limit for the quote")
	investment.set_project_choice("ECONOMIC_SITE", "MEDIUM")
	var constrained_quote: Dictionary = engine.quote_infrastructure_investment(investment._command())
	investment._details_toggle.button_pressed = true
	investment._details_toggle.pressed.emit()
	_check(constrained_quote.get("current_employed_people") == 50
		and constrained_quote.get("predicted_employed_people") == 50
		and constrained_quote.get("available_workforce_people") == 50
		and constrained_quote.get("workforce_limited", false)
		and investment.get_quote_summary_text().contains("Efekt po ukończeniu")
		and investment.get_quote_summary_text().contains("Prognoza dodatkowych pracujących: 0 osób")
		and investment.get_quote_summary_text().contains("dostępna siła robocza ogranicza")
		and investment._details_text.text.contains("Pracujący modelowo 50 → 50 osób")
		and investment._details_text.text.contains("dostępna siła robocza 50 osób"),
		"summary shows additional employment and warns when available workforce caps the effect")
	_check(engine._world.replace_region_state(original_state) == OK,
		"restore the original population state after the workforce quote")
	investment._details_toggle.button_pressed = false
	investment._details_toggle.pressed.emit()
	for type_index in InfrastructurePanel.TYPE_IDS.size():
		for scale_index in InfrastructurePanel.SCALE_IDS.size():
			investment.set_project_choice(InfrastructurePanel.TYPE_IDS[type_index],
				InfrastructurePanel.SCALE_IDS[scale_index])
			var expected_quote: Dictionary = engine.quote_infrastructure_investment(investment._command())
			var expected_effect: String = investment._scale_effect_for_type(type_index, expected_quote)
			var card_text: String = investment._scale_details[scale_index].text
			_check(expected_quote.has("cost_pln") and expected_quote.has("duration_days")
				and card_text.contains(ViewModel.format_population(int(expected_quote.get("cost_pln", 0))))
				and card_text.contains("%d dni" % int(expected_quote.get("duration_days", 0)))
				and card_text.contains(ViewModel.format_date(str(expected_quote.get("end_date", ""))))
				and card_text.contains(expected_effect),
				"type %s and scale %s display their matching domain quote" % [
				InfrastructurePanel.TYPE_IDS[type_index], InfrastructurePanel.SCALE_IDS[scale_index]])
			_check(investment.get_quote_summary_text().contains(ViewModel.format_population(
				int(expected_quote.get("cost_pln", 0))))
				and investment.get_quote_summary_text().contains(ViewModel.format_date(str(expected_quote.end_date)))
				and investment.get_quote_summary_text().contains(investment._quote_effect_text(expected_quote)),
				"selected summary stays aligned with the shared quote for %s / %s" % [
				InfrastructurePanel.TYPE_IDS[type_index], InfrastructurePanel.SCALE_IDS[scale_index]])
	investment.set_project_choice("TRANSPORT", "SMALL")
	investment._details_toggle.button_pressed = false
	investment._details_toggle.pressed.emit()
	_check(engine.get_reader().get_active_investment(region_id).is_empty(),
		"changing project tiles never starts an order")
	investment._details_toggle.button_pressed = true
	investment._details_toggle.pressed.emit()
	investment._cancel_form.pressed.emit()
	await _settle()
	_check(not dialog.visible and not investment._details_expanded
		and not investment._details_toggle.button_pressed
		and investment._details_toggle.text == "Pokaż szczegóły decyzji"
		and not investment._details_text.visible,
		"Wróć closes and resets expanded details and its toggle label")
	_check(main._open_investment_dialog(region_id) and dialog.visible
		and not investment._details_expanded and not investment._details_toggle.button_pressed
		and investment._details_toggle.text == "Pokaż szczegóły decyzji"
		and not investment._details_text.visible,
		"reopening after Wróć starts with collapsed details")
	investment._details_toggle.button_pressed = true
	investment._details_toggle.pressed.emit()
	dialog._close_button.pressed.emit()
	await _settle()
	_check(not dialog.visible and not investment._details_expanded
		and not investment._details_toggle.button_pressed
		and investment._details_toggle.text == "Pokaż szczegóły decyzji"
		and not investment._details_text.visible,
		"X closes and resets expanded details and its toggle label")
	_check(main._open_investment_dialog(region_id), "reopen the dialog after X")
	investment._details_toggle.button_pressed = true
	investment._details_toggle.pressed.emit()
	var investment_escape := InputEventKey.new()
	investment_escape.keycode = KEY_ESCAPE
	investment_escape.pressed = true
	dialog._unhandled_key_input(investment_escape)
	await _settle()
	_check(not dialog.visible and not investment._details_expanded
		and not investment._details_toggle.button_pressed
		and investment._details_toggle.text == "Pokaż szczegóły decyzji"
		and not investment._details_text.visible,
		"Escape closes and resets expanded details and its toggle label")
	_check(main._open_investment_dialog(region_id), "reopen the dialog after Escape")
	investment._details_toggle.button_pressed = true
	investment._details_toggle.pressed.emit()
	investment.set_region(region_id + "-OTHER", "Inny region")
	_check(not investment._details_expanded and not investment._details_toggle.button_pressed
		and investment._details_toggle.text == "Pokaż szczegóły decyzji"
		and not investment._details_text.visible,
		"changing the region resets expanded details and its toggle label")
	_check(main._open_investment_dialog(region_id), "reopen the original region after change")
	_check(not investment._details_expanded and not investment._details_toggle.button_pressed
		and investment._details_toggle.text == "Pokaż szczegóły decyzji"
		and not investment._details_text.visible,
		"reopening after region change starts with collapsed details")
	var confirmation_state_before: Dictionary = engine.export_save_state()
	investment._details_toggle.button_pressed = true
	investment._details_toggle.pressed.emit()
	investment._confirm.pressed.emit()
	await _settle()
	_check(not engine.get_reader().get_active_investment(region_id).is_empty()
		and not investment._details_expanded and not investment._details_toggle.button_pressed
		and investment._details_toggle.text == "Pokaż szczegóły decyzji"
		and not investment._details_text.visible,
		"confirming an investment resets expanded details and its toggle label")
	_check(engine.restore_save_state(confirmation_state_before) == OK,
		"restore campaign after the detail reset confirmation regression")
	main._on_game_loaded()
	_check(main._open_investment_dialog(region_id) and not investment._details_expanded
		and not investment._details_toggle.button_pressed
		and investment._details_toggle.text == "Pokaż szczegóły decyzji"
		and not investment._details_text.visible,
		"reopening after confirmation starts with collapsed details")
	var history_state_before: Dictionary = engine.export_save_state()
	var history_order: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
		"region_id": region_id, "investment_type_id": "TRANSPORT", "scale": "SMALL"})
	_check(history_order.get("success", false), "start a scoped investment to verify report history")
	if history_order.get("success", false):
		for day in 30:
			engine.step()
		var latest_report: Dictionary = engine.get_reader().get_latest_investment_completion_report(region_id)
		investment.refresh()
		investment._details_toggle.button_pressed = true
		investment._details_toggle.pressed.emit()
		_check(not latest_report.is_empty()
			and investment._details_text.text.contains("Ostatni raport regionu:")
			and investment._details_text.text.contains("Transport"),
			"expanded details show the completed region investment report when history exists")
		investment._details_toggle.button_pressed = false
		investment._details_toggle.pressed.emit()
	_check(engine.restore_save_state(history_state_before) == OK,
		"restore campaign after the report history detail check")
	main._on_game_loaded()
	var active_regions: Array[String] = engine.get_active_region_ids()
	if active_regions.size() > 1:
		var other_region := active_regions[1] if active_regions[0] == region_id else active_regions[0]
		selection.select(other_region)
		await _settle()
		_check(dialog.get_region_id() == region_id,
			"selection changes do not silently retarget an open dialog")
		_check(main._open_investment_dialog(other_region) and dialog.get_region_id() == other_region,
			"explicit advisor or journal requests can target a different region")
		selection.select(region_id)
		await _settle()
		main._open_investment_dialog(region_id)
	investment._cancel_form.pressed.emit()
	await _settle()
	_check(not dialog.visible and engine.get_reader().get_active_investment(region_id).is_empty(),
		"closing an unconfirmed dialog preserves campaign state")
	main._open_investment_dialog(region_id)


func _test_investment_quote_layout(viewport: SubViewport, main, territory, selection, region_id: String) -> void:
	var fixture = ClockTests.new()
	var scroll: ScrollContainer = main.region_management_panel.get_node(
		"Padding/Content/ManagementTabs/Development")
	var existing = main.region_info_controller._development_panel
	var management_panel_was_visible: bool = main.region_management_panel.visible
	main.region_management_panel.show()
	await _settle()
	selection.select(region_id)
	await _settle()
	territory.select_investment_tab()
	existing.hide()
	for resolution: Vector2i in [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		var engine = fixture.make_engine()
		var panel = InfrastructurePanel.new()
		panel.set_compact_mode(false)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.get_node("DevelopmentTiles").add_child(panel)
		panel.configure(engine)
		panel.set_region("R00", "Region testowy")
		panel.open_form()
		await _settle()
		_check(panel.get_quote_summary_text().contains("31.01.2025"), "%s initial quote" % resolution)
		panel._on_scale_button_pressed(1)
		engine.step()
		await process_frame
		_check(panel._selected_scale == 1 and panel.get_quote_summary_text().contains("02.04.2025"), "%s selected scale survives date change" % resolution)
		panel._on_scale_button_pressed(0)
		scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
		await _settle()
		var position := scroll.scroll_vertical
		for i in 4:
			engine.step()
		await _settle()
		_check(panel.get_quote_summary_text().contains("05.02.2025") and panel._selected_scale == 0 and not panel._confirm.disabled, "%s quote follows date" % resolution)
		_check(scroll.scroll_vertical == position, "%s quote preserves scroll" % resolution)
		_check(scroll.get_global_rect().encloses(panel._confirm.get_global_rect()), "%s confirmation reachable by scrolling" % resolution)
		if "--capture" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			var path := "res://.godot/investment-form-%dx%d.png" % [resolution.x, resolution.y]
			_check(viewport.get_texture().get_image().save_png(path) == OK, "%s form screenshot" % resolution)
		panel._confirm.pressed.emit()
		_check(engine.get_active_investment("R00").get("end_date") == "2025-02-05", "%s confirmed quote date" % resolution)
		panel.queue_free()
		await _settle()
	existing.show()
	fixture.free()
	var synthetic = SimulationTests.new()
	var engine := InvestmentEngineSpy.new()
	var config: Dictionary = synthetic.config(2)
	config.start_date = "9999-12-01"
	_check(engine.initialize(synthetic.make_catalog(2), config) == OK, "near-limit form fixture")
	var spy := InvestmentPanelSpy.new()
	scroll.get_node("DevelopmentTiles").add_child(spy)
	spy.configure(engine)
	spy.set_region("R0000", "Region")
	spy.open_form()
	_check(not spy._confirm.disabled, "near-limit investment initially available")
	engine.step()
	await process_frame
	_check(spy._confirm.disabled and spy.get_quote_summary_text().contains("poza zakresem scenariusza"),
		"date refresh updates availability")
	var boundary_fixture = ClockTests.new()
	for infrastructure_index in [98, 99, 100]:
		var boundary_engine = boundary_fixture.make_engine()
		var boundary_state = boundary_engine._world.get_region_state("R00")
		_check(boundary_engine._world.replace_region_state(RegionState.new("R00",
			boundary_state.territorial_control, infrastructure_index, boundary_state.population,
			boundary_state.active_order_ids)) == OK,
			"infrastructure %d quote fixture" % infrastructure_index)
		var boundary_panel := InvestmentPanelSpy.new()
		scroll.get_node("DevelopmentTiles").add_child(boundary_panel)
		boundary_panel.configure(boundary_engine)
		boundary_panel.set_region("R00", "Region graniczny")
		boundary_panel.open_form()
		boundary_panel._scale_buttons[1].pressed.emit()
		var predicted_index: int = infrastructure_index + 5
		var expected_reason := "region osiągnął limit infrastruktury" if infrastructure_index == 100 \
			else "wybrana skala przekroczyłaby limit infrastruktury"
		_check(boundary_panel.get_quote_summary_text().contains("Infrastruktura %d → %d/100" % [
			infrastructure_index, predicted_index])
			and boundary_panel.get_quote_summary_text().contains(expected_reason)
			and boundary_panel._confirm.disabled,
			"medium quote at infrastructure %d renders its indices and disables an invalid order" % infrastructure_index)
		boundary_panel.queue_free()
		await _settle()
	boundary_fixture.free()
	spy._cancel_form.pressed.emit()
	var quotes_before: int = engine.quote_calls
	var refresh_before: int = spy.refresh_calls
	engine.step()
	engine.investment_progressed.emit({"region_id": "R0001"})
	_check(engine.quote_calls == quotes_before and spy.refresh_calls == refresh_before, "closed form and unrelated progress do not refresh")
	spy.queue_free()
	synthetic.free()
	if not management_panel_was_visible:
		main.region_management_panel.close_panel()


func _test_parallel_investment_refresh(main, selection, first: String, second: String) -> void:
	var engine = main.simulation_engine
	var previous = main.map_mode_controller
	var spy := MapModeSpy.new()
	_check(spy.configure(previous._catalog, main.renderer, engine.get_reader()) == OK, "map spy configured")
	_check(spy.set_mode(Modes.Mode.POPULATION) == OK, "map spy population mode")
	main.map_mode_controller = spy
	await process_frame
	var map_refreshes_before := spy.refresh_calls
	selection.select(first)
	var first_command := {"type": "start_infrastructure_investment", "region_id": first, "scale": "SMALL"}
	var second_command := {"type": "start_infrastructure_investment", "region_id": second, "scale": "SMALL"}
	_check(engine.execute_command(first_command).success and engine.execute_command(second_command).success, "parallel UI orders")
	var notices_before: int = main._investment_notice.get_child_count()
	for i in 30:
		engine.step()
	await _settle()
	# The 30-day run crosses one month close, which refreshes changed population data.
	# The completion reports must not add another population-map refresh.
	_check(spy.refresh_calls == map_refreshes_before + 1,
		"investment events add no population-map refresh beyond the month close")
	_check(main._investment_notice.get_child_count() == notices_before + 2, "simultaneous completion displays both notices")
	var selected_index: int = engine.get_reader().get_infrastructure_index(first)
	_check(main.region_info_panel._summary_metrics.text.contains("Infrastruktura: %d/100" % selected_index),
		"selected region completion updates the visible information summary")
	main.map_mode_controller = previous


func _verify_legend_scroll(viewport: SubViewport, main: Control) -> void:
	var previous_size := viewport.size
	main.region_management_panel.close_panel()
	await _settle()
	viewport.size = Vector2i(1280, 400)
	main.map_mode_controller.set_mode(Modes.Mode.POPULATION)
	main.map_mode_selector.set_collapsed(false)
	main.camera.reset_view()
	await _settle()
	var scroll: ScrollContainer = main.map_mode_selector.get_legend_panel().get_parent()
	_check(scroll.get_v_scroll_bar().visible, "short viewport makes legend scrollable")
	_check(not scroll.get_global_rect().intersects(main.get_node("MapScaleOverlay").get_global_rect()),
		"map scale stays clear of the legend in a short viewport")
	var point := scroll.get_global_rect().get_center()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.position = point
	wheel.global_position = point
	viewport.push_input(wheel, true)
	await _settle()
	_check(scroll.scroll_vertical > 0,
		"wheel scrolls the legend (scroll=%d max=%d point=%s rect=%s scale=%s)" % [
		scroll.scroll_vertical, scroll.get_v_scroll_bar().max_value, str(point),
		str(scroll.get_global_rect()), str(main.get_node("MapScaleOverlay").get_global_rect())])
	_check(is_equal_approx(main.camera.camera_state.target_zoom, 1.0), "legend wheel does not zoom map")
	wheel.pressed = false
	viewport.push_input(wheel, true)
	viewport.size = previous_size
	await _settle()


func _verify_investment_notice_mouse(viewport: SubViewport, main) -> void:
	var clicks: Array[Vector2] = []
	main.camera.click_requested.connect(func(point): clicks.append(point))
	for child in main._investment_notice.get_children():
		child.free()
	await _settle()
	main._investment_notice_scroll.hide()
	var point: Vector2 = main.camera.get_global_rect().get_center()
	_push_click(viewport, point)
	_check(not clicks.is_empty(), "map receives click while notice list is empty")
	var notification := Label.new()
	notification.text = "Aktywne powiadomienie"
	main._investment_notice.add_child(notification)
	await _settle()
	_check(main._investment_notice_scroll.visible, "notice scroll becomes visible with a notice")
	var count := clicks.size()
	var notice_point := notification.get_global_rect().get_center()
	_push_click(viewport, notice_point)
	_check(clicks.size() == count, "active notice intercepts click")
	notification.free()
	await _settle()
	_check(main._investment_notice.get_child_count() == 0 and not main._investment_notice_scroll.visible,
		"expired notice hides empty scroll")
	count = clicks.size()
	_push_click(viewport, point)
	_check(clicks.size() == count + 1, "map receives click after notice expires")
	main._investment_notice.add_child(Label.new())
	await _settle()
	main._sync_investment_reports()
	await _settle()
	_check(main._investment_notice.get_child_count() == 0 and not main._investment_notice_scroll.visible,
		"campaign restore clears notices and hides empty scroll")
	clicks.clear()
	_push_click(viewport, point)
	_check(not clicks.is_empty(), "map receives click after campaign restore clears notices")


func _test_notice_action_collisions(viewport: SubViewport, main, territory, region_id: String) -> void:
	var previous_size: Vector2i = viewport.size
	main._event_journal_panel.close_panel()
	main._monthly_country_report_panel.close_panel()
	main.selection_controller.get_selection_state().select(region_id)
	await _settle()
	_push_click(viewport, territory._manage_button.get_global_rect().get_center())
	await _settle()
	var management_panel: Control = main.region_management_panel
	_check(management_panel.visible, "quick action opens before notification collision check (selected=%s disabled=%s)" % [
		main.selection_controller.get_selected_region_id(), str(territory._manage_button.disabled)])
	for child in main._investment_notice.get_children():
		child.free()
	for index in 3:
		var notification := Label.new()
		notification.text = "Region %d: inwestycja ukończona · otwórz raport" % index
		notification.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		main._investment_notice.add_child(notification)
	var resolutions := [Vector2i(1600, 900), Vector2i(1920, 1080)]
	for resolution: Vector2i in resolutions:
		viewport.size = resolution
		await _settle()
		var label_refresh_before: int = main.map_label_layer._layout_refresh_count if main.map_label_layer != null else 0
		var label_flush_before: int = main._label_layout_flush_count
		main._queue_investment_notice_layout()
		await _settle()
		var notice_rect: Rect2 = main._investment_notice_scroll.get_global_rect()
		var action_rect: Rect2 = management_panel.get_global_rect()
		_check(main._investment_notice_scroll.visible and viewport.get_visible_rect().encloses(notice_rect),
			"notifications remain accessible and inside viewport at %s (visible=%s rect=%s action=%s)" % [
			resolution, str(main._investment_notice_scroll.visible), str(notice_rect), str(action_rect)])
		_check(not notice_rect.intersects(action_rect),
			"notification list avoids the independent action window at %s (notice=%s action=%s)" % [
			resolution, str(notice_rect), str(action_rect)])
		_check(main._label_layout_flush_count > label_flush_before,
			"notification geometry schedules a map-label exclusion refresh at %s" % resolution)
		if main.map_label_layer != null:
			_check(main.map_label_layer._layout_refresh_count == label_refresh_before,
				"notification geometry reuses cached label layout at %s" % resolution)
			_check(main.map_label_layer._active_exclusions == main.map_label_layer._get_current_exclusions(),
				"cached label positions use the current notification exclusion at %s" % resolution)
			_check_label_exclusions(main)
	main.region_management_panel.close_panel()
	for child in main._investment_notice.get_children():
		child.free()
	main._queue_investment_notice_layout()
	viewport.size = previous_size
	await _settle()


func _push_click(viewport: Viewport, point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		viewport.push_input(event, true)


func _capture_event_journal(viewport: SubViewport, filename: String) -> void:
	if "--capture" not in OS.get_cmdline_user_args():
		return
	await RenderingServer.frame_post_draw
	var directory := ProjectSettings.globalize_path("res://artifacts/pr-81-event-journal")
	var directory_error := DirAccess.make_dir_recursive_absolute(directory)
	_check(directory_error == OK, "create event journal screenshot directory")
	var path := directory.path_join(filename)
	var image := viewport.get_texture().get_image()
	_check(image.get_size() == viewport.size, "event journal screenshot has requested viewport dimensions")
	_check(image.save_png(path) == OK, "save event journal screenshot %s" % filename)


func _test_event_journal_scroll(viewport: SubViewport, main, template_report: Dictionary,
		region_id: String) -> void:
	var panel := EventJournalPanel.new()
	main.add_child(panel)
	var reports: Array[Dictionary] = []
	for index in 100:
		var report: Dictionary = template_report.duplicate(true)
		report.report_id = "scroll-%03d" % index
		report.order_id = report.report_id
		reports.append(report)
	panel.configure(main.simulation_engine._catalog, reports, "PL", [region_id],
		str(template_report.completion_date))
	var old_size: Vector2i = viewport.size
	for resolution: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 900)]:
		viewport.size = resolution
		panel.layout_in_viewport(resolution)
		panel.open_panel()
		await _settle()
		_check(panel.select_report("scroll-099"), "%s selects the last report" % resolution)
		await _settle()
		_check(panel._current_page == 1 and _selected_journal_item_index(panel) == 99,
			"%s selected last report remains on its original page" % resolution)
		_check(_selected_journal_item_is_visible(panel),
			"%s selected item rectangle is inside the scrolled ItemList viewport" % resolution)
		if resolution == Vector2i(1280, 720):
			await _capture_event_journal(viewport, "selected-last-1280x720.png")
	panel._period_filter.select(1)
	panel._on_period_filter_selected(1)
	await _settle()
	var date_refreshes_before: int = panel._date_filter_refresh_count
	var result_refreshes_before: int = panel._result_refresh_count
	var batch_date: String = panel._filter.current_date
	for _day in 5:
		batch_date = _next_iso_date(batch_date)
		panel.set_current_date(batch_date)
	await _settle()
	_check(panel._date_filter_refresh_count == date_refreshes_before + 1,
		"multiple dates in one frame coalesce into one journal refresh")
	_check(panel._result_refresh_count == result_refreshes_before,
		"date batches with the same matching events skip presentation rebuilding")
	panel.close_panel()
	panel.configure(main.simulation_engine._catalog, _make_scroll_reports(template_report, 203),
		"PL", [region_id], str(template_report.completion_date))
	panel.layout_in_viewport(Vector2(1280, 720))
	panel.open_panel()
	await _settle()
	_check(panel.select_report("scroll-150"), "notification can select an event from another page")
	await _settle()
	_check(panel._current_page == 2 and panel._selected_report_id == "scroll-150"
		and _selected_journal_item_is_visible(panel),
		"selection on another page is paged and scrolled into the visible viewport")
	panel._search.text = "no-such-region"
	panel._on_search_changed(panel._search.text)
	await _settle()
	_check(panel.get_result_count() == 0, "active search hides the target report")
	_check(panel.select_report("scroll-202"), "selecting a filtered report clears the active filter")
	await _settle()
	_check(panel._search.text.is_empty() and panel._current_page == 3
		and panel._selected_report_id == "scroll-202" and _selected_journal_item_is_visible(panel),
		"filtered report selection changes page and becomes visible")
	panel.close_panel()
	panel._list.get_v_scroll_bar().value = 0
	panel.open_panel()
	await _settle()
	_check(_selected_journal_item_is_visible(panel),
		"reopening the journal restores visibility of the selected report")
	panel.close_panel()
	panel.configure(main.simulation_engine._catalog, _make_scroll_reports(template_report, 100),
		"PL", [region_id], str(template_report.completion_date))
	panel.layout_in_viewport(Vector2(1280, 720))
	panel.open_panel()
	await _settle()
	_check(panel.select_report("scroll-000"), "selects an older event before a new arrival")
	await _settle()
	var scroll_bar: VScrollBar = panel._list.get_v_scroll_bar()
	scroll_bar.value = scroll_bar.max_value
	var previous_scroll := scroll_bar.value
	var incoming: Dictionary = template_report.duplicate(true)
	incoming.report_id = "scroll-arrival"
	incoming.order_id = incoming.report_id
	incoming.completion_date = "9999-12-31"
	panel.add_report(incoming)
	await _settle()
	_check(panel._selected_report_id == "scroll-000" and is_equal_approx(scroll_bar.value, previous_scroll),
		"incoming reports do not force-scroll while the player browses older history")
	panel.queue_free()
	await _settle()
	await _test_same_id_regional_signal_refresh(main, region_id)
	viewport.size = old_size


func _test_same_id_regional_signal_refresh(main, region_id: String) -> void:
	var panel := EventJournalPanel.new()
	main.add_child(panel)
	var signal_id := "negative_net_migration:%s:PL" % region_id
	var event_id := "REGIONAL_PROBLEM:%s:2025-01-31" % signal_id
	var signal_record := {"signal_id": signal_id, "event_id": event_id,
		"signal_type": "negative_net_migration", "scope": "region", "country_id": "PL",
		"region_id": region_id, "region_name": "Testowy region",
		"title": "Odpływ netto · Testowy region", "metric_id": "net_migration_people",
		"metric_label": "Saldo migracji", "metric_value": -20, "threshold": 0,
		"threshold_label": "saldo < 0 osób", "context": "Odpływ: 20 osób.",
		"occurrence_date": "2025-01-31", "evaluation_date": "2025-01-31",
		"period_start_date": "2025-01-01", "period_end_date": "2025-01-31",
		"condition_change": "started", "evaluation_status": "confirmed"}
	panel.configure(main.simulation_engine._catalog, [], "PL", [region_id], "2025-01-31",
		[], [signal_record])
	panel.open_panel()
	await _settle()
	var initial_rebuild_count: int = panel._list_rebuild_count
	var initial_detail_render_count: int = panel._detail_render_count
	var updated_signal: Dictionary = signal_record.duplicate(true)
	updated_signal["context"] = "Odpływ: 24 osoby; napływ: 3 osoby."
	updated_signal["metric_value"] = -21
	updated_signal["evaluation_date"] = "2025-02-28"
	updated_signal["period_start_date"] = "2025-02-01"
	updated_signal["period_end_date"] = "2025-02-28"
	updated_signal["condition_change"] = "persisted"
	panel.set_regional_signals([updated_signal])
	await _settle()
	_check(panel._selected_event_id == event_id
		and _selected_journal_item_index(panel) == 0,
		"refreshing a selected signal under the same ID preserves journal selection")
	_check(panel._list_rebuild_count == initial_rebuild_count
		and panel._list.get_item_tooltip(0).contains(updated_signal.context),
		"same-ID signal updates refresh the existing tooltip without rebuilding the list")
	_check(panel._detail_render_count == initial_detail_render_count + 1
		and panel._impact.text.contains(updated_signal.context)
		and panel._table_cells[5].text == "-21",
		"same-ID signal updates refresh selected details and measurements")
	var unavailable_signal: Dictionary = updated_signal.duplicate(true)
	unavailable_signal["evaluation_status"] = "unavailable"
	unavailable_signal["evaluation_unavailable_since_date"] = "2025-03-31"
	panel.set_regional_signals([unavailable_signal])
	await _settle()
	_check(panel._selected_event_id == event_id
		and panel._details.text.contains("Brak danych od:")
		and panel._list.get_item_tooltip(0).contains("Brak danych do oceny"),
		"unavailable evaluation is explained in the selected details and tooltip")
	panel.queue_free()
	await _settle()


func _make_scroll_reports(template_report: Dictionary, count: int) -> Array[Dictionary]:
	var reports: Array[Dictionary] = []
	for index in count:
		var report: Dictionary = template_report.duplicate(true)
		report.report_id = "scroll-%03d" % index
		report.order_id = report.report_id
		reports.append(report)
	return reports


func _selected_journal_item_is_visible(panel: EventJournalPanel) -> bool:
	var selected_index := _selected_journal_item_index(panel)
	if selected_index < 0:
		return false
	var item_rect: Rect2 = panel._list.get_item_rect(selected_index)
	var vertical_scroll := panel._list.get_v_scroll_bar().value
	var visible_top := vertical_scroll
	var visible_bottom := visible_top + panel._list.size.y
	return item_rect.position.y >= visible_top \
		and item_rect.end.y <= visible_bottom


func _selected_journal_item_index(panel: EventJournalPanel) -> int:
	for index in panel._page_entries.size():
		if str(panel._page_entries[index].get("report_id", "")) == panel._selected_report_id:
			return index
	return -1


func _next_iso_date(value: String) -> String:
	var parts := value.split("-")
	var year := int(parts[0])
	var month := int(parts[1])
	var day := int(parts[2]) + 1
	var leap := year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)
	var days_by_month := [31, 29 if leap else 28, 31, 30, 31, 30,
		31, 31, 30, 31, 30, 31]
	if day > days_by_month[month - 1]:
		day = 1
		month += 1
		if month > 12:
			month = 1
			year += 1
	return "%04d-%02d-%02d" % [year, month, day]


func _check_label_exclusions(main: Control) -> void:
	for label_id in main.map_label_layer.get_visible_label_ids():
		var rect: Rect2 = main.map_label_layer.get_label_rect(label_id)
		for exclusion in main.get_map_exclusion_rects():
			_check(not exclusion.intersects(rect), "map label avoids HUD")


func _effective_canvas_z(item: CanvasItem) -> int:
	var effective_z := item.z_index
	var current := item
	while current.z_as_relative:
		var parent := current.get_parent() as CanvasItem
		if parent == null:
			break
		effective_z += parent.z_index
		current = parent
	return effective_z


func _capture_outline_layering(viewport: SubViewport, main: Control, region_id: String) -> void:
	var output_directory := ProjectSettings.globalize_path(OUTLINE_CAPTURE_DIR)
	_check(DirAccess.make_dir_recursive_absolute(output_directory) == OK,
		"create #148 outline screenshot directory")
	var selection = main.selection_controller.get_selection_state()
	var territory: RegionInfoPanel = main.region_info_panel
	var original_size := viewport.size
	var original_z := territory.z_index
	var original_ui_scale: float = main._user_ui_scale
	var camera = main.camera
	var original_map_bounds: Rect2 = camera.camera_state.map_bounds
	var original_camera_position: Vector2 = camera.camera_state.position
	var original_camera_zoom: float = camera.camera_state.zoom
	for resolution: Vector2i in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		for ui_scale: float in [1.0, 1.2]:
			var suffix := "%dx%d-scale-%.1f" % [resolution.x, resolution.y, ui_scale]
			main._user_ui_scale = ui_scale
			main._on_main_resized()
			await _settle()
			selection.clear()
			await _settle()
			camera.reset_view()
			selection.select(region_id)
			await _settle()
			camera.zoom_at(camera.size * 0.5, 4.0)
			camera._process(2.0)
			var selected_bounds: Rect2 = main.selection_controller.get_selected_region_bounds()
			var rightmost_outline_point := Vector2(selected_bounds.end.x, selected_bounds.position.y)
			var panel_rect: Rect2 = territory.get_global_rect()
			var panel_overlap_point := panel_rect.position + Vector2(80.0, panel_rect.size.y * 0.35)
			camera.camera_state.map_bounds = original_map_bounds.grow(4.0)
			camera.pan_by(panel_overlap_point - camera.map_to_viewport(rightmost_outline_point))
			await _settle()
			var overlap_point_screen: Vector2 = camera.map_to_viewport(rightmost_outline_point)
			_check(territory.get_global_rect().has_point(overlap_point_screen),
				"capture moves the selected border underneath the panel at " + suffix
				+ " (point=%s panel=%s)" % [str(overlap_point_screen), str(territory.get_global_rect())])
			var camera_center: Vector2 = camera.screen_to_map(camera.size * 0.5)
			var camera_zoom: float = camera.camera_state.zoom
			territory.z_index = 0
			await RenderingServer.frame_post_draw
			var before_image := viewport.get_texture().get_image()
			_check(before_image.save_png(
				OUTLINE_CAPTURE_DIR.path_join("before-%s.png" % suffix)) == OK,
				"capture pre-fix selected outline at " + suffix)
			territory.z_index = 10
			await RenderingServer.frame_post_draw
			var after_image := viewport.get_texture().get_image()
			_check(_count_occluded_outline_pixels(before_image, after_image, territory.get_global_rect()) > 0,
				"fixed region panel hides the pre-fix outline pixels at " + suffix)
			_check(after_image.save_png(
				OUTLINE_CAPTURE_DIR.path_join("after-%s.png" % suffix)) == OK,
				"capture fixed selected outline at " + suffix)
			_check(selection.get_selected_region_id() == region_id and outline_is_visible(main),
				"selection outline remains visible on exposed map at " + suffix)
			territory.close_requested.emit()
			await RenderingServer.frame_post_draw
			var closed_image := viewport.get_texture().get_image()
			_check(selection.get_selected_region_id() == region_id and outline_is_visible(main),
				"panel close preserves the selected-region outline at " + suffix)
			_check(closed_image.save_png(
				OUTLINE_CAPTURE_DIR.path_join("closed-%s.png" % suffix)) == OK,
				"capture region panel after closing at " + suffix)
			var overlay: CanvasItem = main.renderer.get_selection_overlay()
			overlay.hide()
			await RenderingServer.frame_post_draw
			var unselected_image := viewport.get_texture().get_image()
			overlay.show()
			await RenderingServer.frame_post_draw
			_check(_count_exposed_outline_pixels(closed_image, unselected_image,
				camera.get_global_rect(), territory.get_global_rect()) > 0,
				"closed panel leaves visible outline pixels on exposed map at " + suffix)
			var closed_center: Vector2 = camera.screen_to_map(camera.size * 0.5)
			_check(closed_center.is_equal_approx(camera_center)
				and is_equal_approx(camera.camera_state.zoom, camera_zoom),
				"panel close preserves map center and zoom at " + suffix
				+ " (center=%s/%s zoom=%.3f/%.3f)" % [
					str(camera_center), str(closed_center), camera_zoom, camera.camera_state.zoom])
	territory.z_index = original_z
	main._user_ui_scale = original_ui_scale
	viewport.size = original_size
	main._on_main_resized()
	camera.camera_state.map_bounds = original_map_bounds
	camera.restore_view(original_camera_position, original_camera_zoom)
	await _settle()


func outline_is_visible(main: Control) -> bool:
	var selection = main.selection_controller.get_selection_state()
	var overlay = main.renderer.get_selection_overlay()
	return selection.get_selected_region_id() != "" and overlay.visible


func _count_occluded_outline_pixels(before: Image, after: Image, rect: Rect2) -> int:
	var clipped := rect.intersection(Rect2(Vector2.ZERO, before.get_size()))
	if before.is_empty() or after.is_empty() or not clipped.has_area():
		return 0
	var start := Vector2i(floori(clipped.position.x), floori(clipped.position.y))
	var finish := Vector2i(ceili(clipped.end.x), ceili(clipped.end.y))
	var count := 0
	for y in range(start.y, finish.y):
		for x in range(start.x, finish.x):
			var before_color := before.get_pixel(x, y)
			var after_color := after.get_pixel(x, y)
			if _is_outline_gold(before_color) and not _is_outline_gold(after_color):
				count += 1
	return count


func _count_exposed_outline_pixels(selected: Image, unselected: Image,
		map_rect: Rect2, panel_rect: Rect2) -> int:
	var clipped := map_rect.intersection(Rect2(Vector2.ZERO, selected.get_size()))
	if selected.is_empty() or unselected.is_empty() or not clipped.has_area():
		return 0
	var start := Vector2i(floori(clipped.position.x), floori(clipped.position.y))
	var finish := Vector2i(ceili(clipped.end.x), ceili(clipped.end.y))
	var count := 0
	for y in range(start.y, finish.y):
		for x in range(start.x, finish.x):
			var point := Vector2(x, y)
			if not panel_rect.has_point(point) and _is_outline_gold(selected.get_pixel(x, y)) \
					and not _is_outline_gold(unselected.get_pixel(x, y)):
				count += 1
	return count


func _is_outline_gold(color: Color) -> bool:
	return color.r > 0.78 and color.g > 0.48 and color.b < 0.62 and color.r > color.g


func _capture(viewport: SubViewport, main: Control, region_id: String) -> void:
	var selection = main.selection_controller.get_selection_state()
	for resolution: Vector2i in [SIZES[1], SIZES[2]]:
		viewport.size = resolution
		for state in ["administracyjna", "ludnosc", "terytorium", "oba-panele", "zwiniety", "powiaty"]:
			var population_mode: bool = state in ["ludnosc", "oba-panele", "zwiniety"]
			main.map_mode_controller.set_mode(Modes.Mode.POPULATION if population_mode else Modes.Mode.ADMINISTRATIVE)
			main.map_mode_selector.set_collapsed(state == "zwiniety")
			if state in ["terytorium", "oba-panele", "zwiniety"]:
				selection.select(region_id)
			else:
				selection.clear()
			await _settle()
			main.camera.reset_view()
			if state == "powiaty":
				main.camera.zoom_at(main.camera.size / 2.0, 8.0)
				main.camera._process(2.0)
			await RenderingServer.frame_post_draw
			var path := "res://.godot/hud-%d-%s.png" % [resolution.x, state]
			_check(viewport.get_texture().get_image().save_png(path) == OK, "saved " + path)


func _capture_clock_states(viewport: SubViewport, main, top) -> void:
	var output_directory := "res://artifacts/pr-149-clock-state"
	_check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_directory)) == OK,
		"create clock-state screenshot directory")
	var runner = main.simulation_runner
	var was_processing: bool = runner.is_processing()
	runner.set_process(false)
	runner.clock.set_speed(2)
	for resolution: Vector2i in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		for paused in [true, false]:
			runner.clock.set_paused(paused)
			await _settle()
			var state := "pause" if paused else "tempo"
			var path := "%s/%s-%dx%d.png" % [output_directory, state, resolution.x, resolution.y]
			_check(top._speed_label.text == ("Pauza · 2" if paused else "Tempo · 2"),
				"clock status matches the %s clock at %dx%d" % [state, resolution.x, resolution.y])
			_check(viewport.get_texture().get_image().save_png(path) == OK, "saved " + path)
	runner.clock.set_paused(true)
	runner.set_process(was_processing)


func _send_key(viewport: SubViewport, code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	viewport.push_input(event)
	event = InputEventKey.new()
	event.physical_keycode = code
	event.pressed = false
	viewport.push_input(event)


func _test_region_panel_clock_state(viewport: SubViewport, main, selection, territory, top, region_id: String) -> void:
	var runner = main.simulation_runner
	var clock = runner.clock
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	runner.set_process(false)
	selection.clear()
	await _settle()
	main.camera.reset_view()
	main.camera.zoom_at(main.camera.size * 0.5, 4.0)
	main.camera._process(2.0)
	clock.set_paused(true)
	selection.select(region_id)
	territory.select_information_tab()
	await _settle()
	var paused_date: String = main.simulation_engine.get_current_date()
	var paused_center: Vector2 = main.camera.screen_to_map(main.camera.size * 0.5)
	var paused_zoom: float = main.camera.camera_state.zoom
	main._open_investment_dialog(region_id)
	main._input(escape)
	await _settle()
	_check(not main._investment_dialog.visible
		and main.region_management_panel.visible and main.region_info_controller.is_open(),
		"Escape closes the investment dialog before the region management panel")
	main._input(escape)
	await _settle()
	_check(not main.region_management_panel.visible and main.region_info_controller.is_open(),
		"Escape closes the bottom management panel before region details")
	main._input(escape)
	await _settle()
	_check(selection.get_selected_region_id() == region_id and outline_is_visible(main),
		"Escape keeps the selected-region outline visible after closing the panel")
	_check(not main.region_info_controller.is_open() and clock.is_paused()
		and main.simulation_engine.get_current_date() == paused_date and top._pause.text.contains("Wzn")
		and top._speed_label.text.begins_with("Pauza"),
		"Escape closes the region panel and preserves a manual pause")
	_check(main.camera.screen_to_map(main.camera.size * 0.5).is_equal_approx(paused_center)
		and is_equal_approx(main.camera.camera_state.zoom, paused_zoom),
		"closing the region panel preserves map center and zoom (before=%s; after=%s; zoom=%s/%s)" % [
		str(paused_center), str(main.camera.screen_to_map(main.camera.size * 0.5)),
		str(paused_zoom), str(main.camera.camera_state.zoom)])
	selection.clear()
	await _settle()
	selection.select(region_id)
	await _settle()
	territory.select_information_tab()
	clock.set_paused(false)
	var running_date: String = main.simulation_engine.get_current_date()
	var running_center: Vector2 = main.camera.screen_to_map(main.camera.size * 0.5)
	var running_zoom: float = main.camera.camera_state.zoom
	main._input(escape)
	await _settle()
	main._input(escape)
	await _settle()
	main._input(escape)
	await _settle()
	_check(not main.region_info_controller.is_open() and not clock.is_paused()
		and main.simulation_engine.get_current_date() == running_date and top._pause.text.contains("Wstrzymaj")
		and top._speed_label.text.begins_with("Tempo"),
		"Escape closes the region panel without stopping a running clock")
	_check(main.camera.screen_to_map(main.camera.size * 0.5).is_equal_approx(running_center)
		and is_equal_approx(main.camera.camera_state.zoom, running_zoom),
		"closing the panel while running preserves the map center")
	selection.clear()
	await _settle()
	selection.select(region_id)
	await _settle()
	territory.select_information_tab()
	runner.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var focus_loss_date: String = main.simulation_engine.get_current_date()
	_check(clock.is_paused() and top._pause.text.contains("Wzn")
		and top._speed_label.text.begins_with("Pauza"), "focus loss pauses the clock and shows the resume state")
	main._input(escape)
	await _settle()
	main._input(escape)
	await _settle()
	main._input(escape)
	await _settle()
	_check(not main.region_info_controller.is_open() and clock.is_paused()
		and main.simulation_engine.get_current_date() == focus_loss_date,
		"closing after focus loss retains the focus-loss pause")
	var order_region := region_id
	selection.clear()
	await _settle()
	selection.select(order_region)
	await _settle()
	territory.select_investment_tab()
	var investment_launcher = main.region_management_panel.get_development_panel()
	investment_launcher._open.pressed.emit()
	var active_build_panel = main._investment_dialog.get_investment_panel()
	_check(main.region_management_panel.visible and main._investment_dialog.visible
		and active_build_panel._form.visible,
		"investment tile opens the action dialog without scrolling the development tab")
	territory.select_information_tab()
	_check(active_build_panel.is_visible_in_tree() and active_build_panel._form.visible,
		"investment dialog remains independent of collapsible information sections")
	var action_camera_center: Vector2 = main.camera.screen_to_map(main.camera.size * 0.5)
	var action_camera_zoom: float = main.camera.camera_state.zoom
	main._input(escape)
	_check(main.region_management_panel.visible and not main._investment_dialog.visible
		and main.region_info_controller.is_open(),
		"Escape closes the unconfirmed dialog and retains region selection and management")
	main._input(escape)
	await _settle()
	_check(not main.region_management_panel.visible and main.region_info_controller.is_open()
		and selection.get_selected_region_id() == order_region,
		"Escape closes region management without clearing the region selection")
	_check(main.camera.screen_to_map(main.camera.size * 0.5).is_equal_approx(action_camera_center)
		and is_equal_approx(main.camera.camera_state.zoom, action_camera_zoom),
		"closing the action window preserves camera position and zoom")
	main._input(escape)
	await _settle()
	_check(not main.region_info_controller.is_open() and not main._investment_dialog.visible,
		"Escape then closes the information panel after the independent investment dialog")
	selection.clear()
	await _settle()
	selection.select(order_region)
	await _settle()
	territory.select_information_tab()
	var command := {"type": "start_infrastructure_investment", "region_id": order_region, "scale": "SMALL"}
	var engine = main.simulation_engine
	var started: Dictionary = engine.execute_command(command)
	_check(started.success, "progress regression starts a build in the selected region")
	selection.select(order_region)
	await _settle()
	territory.select_information_tab()
	var order: Dictionary = engine.get_reader().get_active_investment(order_region)
	var history: Label = _region_detail(territory, "InvestmentHistory")
	var deadline: Label = _region_detail(territory, "InvestmentDeadline")
	_check(history.text.contains("Ukończono:")
		and deadline.text.contains(ViewModel.format_date(order.end_date))
		and deadline.text.contains("30 dni"),
		"panel shows the latest completed report and next active build together (history=%s; deadline=%s; due=%s)" % [
		history.text, deadline.text, ViewModel.format_date(order.end_date)])
	territory.select_investment_tab()
	await _settle()
	investment_launcher._open.pressed.emit()
	await _settle()
	_check(main._investment_dialog.visible and active_build_panel._progress.visible
		and active_build_panel._progress.text.contains("0/30 dni"),
		"opening the investment tile shows a build started while information was selected")
	_check(investment_launcher._launcher_preview.visible
		and investment_launcher._launcher_preview.text.contains("0/30 dni")
		and investment_launcher._launcher_progress.value == 0
		and main.region_management_panel._region_summary.text.contains("Bonus zatrudnienia +0 pb"),
		"Development tile previews active progress and region header shows the current employment bonus "
		+ "(preview=%s summary=%s value=%s)" % [investment_launcher._launcher_preview.text,
			main.region_management_panel._region_summary.text, investment_launcher._launcher_progress.value])
	var development_tab: ScrollContainer = main.region_management_panel.get_node(
		"Padding/Content/ManagementTabs/Development")
	var active_card: Control = investment_launcher
	var active_card_rect: Rect2 = active_card.get_global_rect()
	var cancel_rect: Rect2 = active_build_panel._cancel_order.get_global_rect()
	_check(active_card_rect.size.x < development_tab.get_global_rect().size.x
		and main._investment_dialog.get_dialog_rect().encloses(cancel_rect)
		and active_card_rect.size.y == 128.0
		and development_tab.scroll_vertical == 0,
		"active infrastructure stays in its compact tile with cancellation in the dialog "
		+ "(card=%s cancel=%s page=%s scroll=%d)" % [
		active_card_rect, cancel_rect,
		development_tab.get_global_rect(), development_tab.scroll_vertical])
	territory.select_information_tab()
	var refresh_count_before_steps: int = main.region_info_controller._state_refresh_count
	engine.step()
	engine.investment_progressed.emit({"region_id": "UNSELECTED-REGION"})
	engine.step()
	engine.investment_progressed.emit({"region_id": "UNSELECTED-REGION"})
	await _settle()
	_check(deadline.text.contains("28 dni"),
		"information deadline decreases with investment progress (deadline=%s)" % deadline.text)
	_check(main.region_info_controller._state_refresh_count == refresh_count_before_steps + 1,
		"selected progress refreshes once while unrelated progress signals are ignored")
	territory.select_investment_tab()
	_check(active_build_panel._progress.text.contains("2/30 dni"),
		"actions tab reflects progress accumulated while information was selected")
	territory.select_information_tab()
	var selected_before_hidden_refresh: String = selection.get_selected_region_id()
	var camera_before_hidden_refresh: Vector2 = main.camera.screen_to_map(main.camera.size * 0.5)
	var zoom_before_hidden_refresh: float = main.camera.camera_state.zoom
	main._investment_dialog.close_dialog()
	main.region_info_controller.close_panel()
	await _settle()
	_check(not main.region_info_controller.is_open() and selected_before_hidden_refresh == order_region
		and selection.get_selected_region_id() == order_region,
		"closing the region panel keeps the investment region selected")
	var changed_region_ids: Array[String] = [order_region]
	main.region_info_controller.refresh_state(changed_region_ids)
	await _settle()
	_check(not main.region_info_controller.is_open() and selection.get_selected_region_id() == order_region,
		"simulation state update does not reopen the closed selected-region panel")
	engine.investment_progressed.emit({"region_id": order_region})
	await _settle()
	_check(not main.region_info_controller.is_open() and selection.get_selected_region_id() == order_region,
		"investment progress signal does not reopen the closed selected-region panel")
	_check(main.camera.screen_to_map(main.camera.size * 0.5).is_equal_approx(camera_before_hidden_refresh)
		and is_equal_approx(main.camera.camera_state.zoom, zoom_before_hidden_refresh),
		"simulation and investment refreshes preserve the map camera")
	main.selection_controller.region_reclicked.emit(order_region)
	await _settle()
	_check(main.region_info_controller.is_open() and selection.get_selected_region_id() == order_region,
		"reclicking the retained selection reopens the region panel without changing selection")
	_check(main.camera.screen_to_map(main.camera.size * 0.5).is_equal_approx(camera_before_hidden_refresh)
		and is_equal_approx(main.camera.camera_state.zoom, zoom_before_hidden_refresh),
		"reopening the panel for the same selection preserves the map camera")
	main.region_info_controller.close_management_panel()
	if "--capture" in OS.get_cmdline_user_args() or "--capture-118" in OS.get_cmdline_user_args():
		await _capture_region_panel(viewport, main, territory, order_region)
	runner._toggle_event_scroll()
	_check(runner._event_active and not clock.is_paused(), "event scroll transitions into running state")
	var event_date: String = main.simulation_engine.get_current_date()
	main._input(escape)
	_check(not main.region_info_controller.is_open() and runner._event_active and not clock.is_paused()
		and main.simulation_engine.get_current_date() == event_date,
		"Escape closes the region panel without interrupting event scroll")
	var event_advance_calls := 0
	while runner._event_active and event_advance_calls < 10:
		runner._advance_event_scroll()
		event_advance_calls += 1
	_check(not runner._event_active and clock.is_paused()
		and main.simulation_engine.get_current_date() == order.end_date
		and main.simulation_engine.get_latest_investment_completion_report(order_region).get("report_id", "") == order.order_id,
		"event completion returns the clock to pause and creates the exact regional report (active=%s; paused=%s; date=%s; due=%s; report=%s; order=%s; calls=%d)" % [
		str(runner._event_active), str(clock.is_paused()), main.simulation_engine.get_current_date(), order.end_date,
		str(main.simulation_engine.get_latest_investment_completion_report(order_region).get("report_id", "")),
		str(order.order_id), event_advance_calls])
	selection.select(order_region)
	await _settle()
	territory.select_information_tab()
	var completed_date: String = main.simulation_engine.get_current_date()
	main._input(escape)
	await _settle()
	_check(not main.region_info_controller.is_open() and clock.is_paused()
		and main.simulation_engine.get_current_date() == completed_date,
		"Escape after event completion keeps the clock paused")
	runner.set_process(true)


func _capture_region_panel(viewport: SubViewport, main, territory, region_id: String) -> void:
	var output_dir := ProjectSettings.globalize_path("res://artifacts/pr-118-region-actions")
	_check(DirAccess.make_dir_recursive_absolute(output_dir) == OK,
		"create #118 regional panel evidence directory")
	for resolution: Vector2i in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		main.selection_controller.get_selection_state().select(region_id)
		main.region_management_panel.close_panel()
		territory.select_information_tab()
		await _settle()
		var info_scroll: ScrollContainer = territory.get_node("Padding/Content/Sections")
		info_scroll.scroll_vertical = 0
		await RenderingServer.frame_post_draw
		var info_path := "res://artifacts/pr-118-region-actions/region-info-%dx%d.png" % [resolution.x, resolution.y]
		_check(viewport.get_texture().get_image().save_png(info_path) == OK, "information panel screenshot at %s" % resolution)
		info_scroll.scroll_vertical = int(info_scroll.get_v_scroll_bar().max_value)
		await RenderingServer.frame_post_draw
		var history_path := "res://artifacts/pr-118-region-actions/region-info-history-%dx%d.png" % [resolution.x, resolution.y]
		_check(viewport.get_texture().get_image().save_png(history_path) == OK, "information history screenshot at %s" % resolution)
		territory.select_investment_tab()
		await _settle()
		await RenderingServer.frame_post_draw
		var action_path := "res://artifacts/pr-118-region-actions/region-actions-progress-%dx%d.png" % [resolution.x, resolution.y]
		_check(viewport.get_texture().get_image().save_png(action_path) == OK, "independent action window screenshot at %s" % resolution)
		_check(viewport.get_visible_rect().encloses(territory.get_global_rect()),
			"region panel remains inside viewport at %s" % resolution)
		_check(viewport.get_visible_rect().encloses(main.region_management_panel.get_global_rect()),
			"action window remains inside viewport at %s" % resolution)
		_check(not main.region_management_panel.get_global_rect().intersects(territory.get_global_rect()),
			"action window does not overlap the region panel at %s" % resolution)
	main.region_management_panel.close_panel()


func _capture_investment_quote(viewport: SubViewport, main) -> void:
	var output_dir := ProjectSettings.globalize_path("res://artifacts/pr-118-region-actions")
	_check(DirAccess.make_dir_recursive_absolute(output_dir) == OK,
		"create #118 investment quote evidence directory")
	var previous_size: Vector2i = viewport.size
	for resolution: Vector2i in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		await _settle()
		await RenderingServer.frame_post_draw
		var path := "res://artifacts/pr-118-region-actions/region-actions-quote-%dx%d.png" % [resolution.x, resolution.y]
		_check(viewport.get_texture().get_image().save_png(path) == OK,
			"investment quote screenshot at %s" % resolution)
	viewport.size = previous_size
	await _settle()


func _capture_investment_dialog_106(viewport: SubViewport, main) -> void:
	var output_dir := ProjectSettings.globalize_path("res://artifacts/pr-106-investment-dialog")
	_check(DirAccess.make_dir_recursive_absolute(output_dir) == OK,
		"create #106 investment dialog evidence directory")
	var previous_size: Vector2i = viewport.size
	var previous_ui_scale: float = main._user_ui_scale
	var engine = main.simulation_engine
	var state_before: Dictionary = engine.export_save_state()
	var region_id: String = main._investment_dialog.get_region_id()
	var management_panel = main.region_management_panel
	var development_tab: TabContainer = management_panel.get_node("Padding/Content/ManagementTabs")
	var launcher = management_panel.get_development_panel()
	var dialog = main._investment_dialog
	var investment = dialog.get_investment_panel()
	main._user_ui_scale = 1.0
	for resolution: Vector2i in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		main._on_main_resized()
		await _settle()
		await _await_layout_observation_frame()
		development_tab.current_tab = 0
		dialog.close_dialog()
		await _settle()
		await _save_106_screenshot(viewport,
			"res://artifacts/pr-106-investment-dialog/development-tile-after-%dx%d.png" % [
			resolution.x, resolution.y], "Development investment tile")
		_check(main._open_investment_dialog(region_id),
			"reopen the investment dialog for #106 screenshot at %s" % resolution)
		await _settle()
		await _save_106_screenshot(viewport,
			"res://artifacts/pr-106-investment-dialog/investment-dialog-after-%dx%d.png" % [
			resolution.x, resolution.y], "investment dialog")
		investment.set_project_choice("ECONOMIC_SITE", "MEDIUM")
		var quote_state = engine._world.get_region_state(region_id)
		var constrained_population := PopulationState.new(1_000_000, 300, 250, true)
		_check(engine._world.replace_region_state(RegionState.new(region_id,
			quote_state.territorial_control, quote_state.infrastructure_index, constrained_population,
			quote_state.active_order_ids, quote_state.employment_bonus_bps)) == OK,
			"prepare the known workforce cap for the #106 quote screenshot")
		investment.refresh()
		await _settle()
		await _save_106_screenshot(viewport,
			"res://artifacts/pr-106-investment-dialog/investment-dialog-choice-after-%dx%d.png" % [
			resolution.x, resolution.y], "economic site and medium quote")
		var current_state = engine._world.get_region_state(region_id)
		_check(engine._world.replace_region_state(RegionState.new(region_id,
			current_state.territorial_control, 100, current_state.population,
			current_state.active_order_ids, current_state.employment_bonus_bps)) == OK,
			"prepare an unavailable transport quote for #106 screenshot")
		investment.set_project_choice("TRANSPORT", "LARGE")
		await _settle()
		await _save_106_screenshot(viewport,
			"res://artifacts/pr-106-investment-dialog/investment-dialog-unavailable-after-%dx%d.png" % [
			resolution.x, resolution.y], "unavailable transport quote")
		_check(engine.restore_save_state(state_before) == OK,
			"restore campaign after the unavailable quote screenshot")
		main._on_game_loaded()
		_check(main._open_investment_dialog(region_id),
			"reopen the investment dialog for active progress screenshot at %s" % resolution)
		var started: Dictionary = engine.execute_command({"type": "start_infrastructure_investment",
			"region_id": region_id, "investment_type_id": "TRANSPORT", "scale": "SMALL"})
		_check(started.get("success", false), "start a disposable order for #106 active screenshot")
		await _settle()
		await _save_106_screenshot(viewport,
			"res://artifacts/pr-106-investment-dialog/investment-dialog-active-after-%dx%d.png" % [
			resolution.x, resolution.y], "active investment dialog")
		dialog.close_dialog()
		development_tab.current_tab = 0
		await _settle()
		await _save_106_screenshot(viewport,
			"res://artifacts/pr-106-investment-dialog/development-active-after-%dx%d.png" % [
			resolution.x, resolution.y], "active investment preview in Development")
		_check(engine.restore_save_state(state_before) == OK,
			"restore campaign after active investment screenshots")
		main._on_game_loaded()
		dialog.close_dialog()
	main._user_ui_scale = previous_ui_scale
	viewport.size = previous_size
	main._on_main_resized()
	await _settle()
	_check(main._open_investment_dialog(region_id),
		"restore the open dialog after completing #106 screenshot capture")


func _capture_investment_details_210(viewport: SubViewport, type_index: int,
		resolution: Vector2i, state_name: String) -> void:
	var output_dir := ProjectSettings.globalize_path("res://artifacts/pr-210-investment-details")
	_check(DirAccess.make_dir_recursive_absolute(output_dir) == OK,
		"create #210 investment details evidence directory")
	await _await_layout_observation_frame()
	var type_name: String = InfrastructurePanel.TYPE_IDS[type_index].to_lower()
	var path := "res://artifacts/pr-210-investment-details/%s-%s-%dx%d.png" % [
		type_name, state_name, resolution.x, resolution.y]
	_check(viewport.get_texture().get_image().save_png(path) == OK,
		"#210 %s quote screenshot for %s at %s" % [state_name, type_name, resolution])


func _capture_real_investment_details_210(viewport: SubViewport, main) -> void:
	const region_id := "PL-ADM1-28"
	const country_catalog_path := "res://data/europe/country_catalog.json"
	const population_path := "res://data/population/pl-adm1-2024/population.json"
	var region_data := _find_data_row(country_catalog_path, "id", region_id)
	var population_data := _find_data_row(population_path, "region_id", region_id)
	var region_name := str(region_data.get("name", ""))
	var population_people := int(population_data.get("population_people", 0))
	_check(not region_name.is_empty() and population_people > 0,
		"real-data capture reads the Warmian-Masurian region and its published population")
	if region_name.is_empty() or population_people <= 0:
		return

	var catalog := WorldCatalog.new()
	catalog.add_country(CountryDefinition.new("PL", "Polska", "PL"))
	catalog.add_region(RegionDefinition.new(region_id, region_name, "PL", "PL", 1, "28",
		GeometryReference.new("prg-pl-2025", "28", "EPSG:4258", "2025-01-01")))
	var engine := SimulationEngine.new()
	var initialized: int = engine.initialize(catalog, {"scenario_id": "pl-adm1-investment-ui",
		"country_id": "PL", "start_date": "2025-01-01", "admin_level": 1,
		"infrastructure_index": 25, "expected_region_count": 1})
	_check(initialized == OK, "real-data capture engine initializes from the actual region record")
	if initialized != OK:
		return
	var original_state = engine._world.get_region_state(region_id)
	var population_state := PopulationState.new(population_people, 0, 0, false)
	_check(engine._world.replace_region_state(RegionState.new(region_id,
		original_state.territorial_control, original_state.infrastructure_index, population_state,
		original_state.active_order_ids, original_state.employment_bonus_bps)) == OK,
		"real-data capture uses the published 2024 population and leaves workforce unknown")

	var capture_layer := CanvasLayer.new()
	capture_layer.name = "InvestmentScreenshotLayer"
	capture_layer.layer = 100
	viewport.add_child(capture_layer)
	var cover := ColorRect.new()
	cover.name = "InvestmentScreenshotBackground"
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.color = Color(0.008, 0.016, 0.028, 1.0)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	capture_layer.add_child(cover)
	var dialog := InvestmentDialog.new()
	dialog.theme = main.theme
	capture_layer.add_child(dialog)
	dialog.configure(engine, catalog)
	var panel = dialog.get_investment_panel()
	var scroll: ScrollContainer = dialog.get_node(
		"InvestmentDialogPanel/DialogPadding/DialogContent/InvestmentDialogScroll")
	var previous_size: Vector2i = viewport.size
	var output_dir := ProjectSettings.globalize_path("res://artifacts/pr-210-investment-details")
	_check(DirAccess.make_dir_recursive_absolute(output_dir) == OK,
		"create actual-data investment screenshot directory")
	for resolution: Vector2i in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		await _settle()
		dialog.layout_in_viewport(resolution, 1.0)
		_check(dialog.open_for_region(region_id, region_name),
			"open the real %s investment quote at %s" % [region_name, resolution])
		for type_index in InfrastructurePanel.TYPE_IDS.size():
			panel.set_project_choice(InfrastructurePanel.TYPE_IDS[type_index], "SMALL")
			scroll.scroll_vertical = 0
			await _await_layout_observation_frame()
			await _save_real_investment_screenshot(viewport, type_index, resolution, "summary")
			panel._details_toggle.button_pressed = true
			panel._details_toggle.pressed.emit()
			await _settle()
			await _save_real_investment_screenshot(viewport, type_index, resolution, "expanded")
			scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
			await _await_layout_observation_frame()
			await _save_real_investment_screenshot(viewport, type_index,
				resolution, "details-bottom")
			scroll.scroll_vertical = 0
			panel._details_toggle.button_pressed = false
			panel._details_toggle.pressed.emit()
			await _settle()
	dialog.close_dialog()
	capture_layer.queue_free()
	await _settle()
	viewport.size = previous_size
	main._on_main_resized()
	await _settle()


func _find_data_row(path: String, key: String, value: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var document: Variant = JSON.parse_string(file.get_as_text())
	if not document is Dictionary:
		return {}
	var rows: Variant = document.get("regions", document.get("records", []))
	if not rows is Array:
		return {}
	for row: Variant in rows:
		if row is Dictionary and str(row.get(key, "")) == value:
			return row.duplicate(true)
	return {}


func _save_real_investment_screenshot(viewport: SubViewport, type_index: int,
		resolution: Vector2i, state_name: String) -> void:
	var image := viewport.get_texture().get_image()
	_check(image.get_size() == resolution,
		"actual-data screenshot has requested dimensions at %s" % resolution)
	var type_name: String = InfrastructurePanel.TYPE_IDS[type_index].to_lower()
	var path := "res://artifacts/pr-210-investment-details/%s-%s-%dx%d.png" % [
		type_name, state_name, resolution.x, resolution.y]
	_check(image.save_png(path) == OK,
		"save %s actual-data investment screenshot for %s at %s" % [state_name, type_name, resolution])


func _save_106_screenshot(viewport: SubViewport, path: String, description: String) -> void:
	if DisplayServer.get_name() == "headless":
		await process_frame
	else:
		await RenderingServer.frame_post_draw
	var texture: Texture2D = viewport.get_texture()
	if texture == null:
		_check(false, "%s renderer provides a viewport texture" % description)
		return
	_check(texture.get_image().save_png(path) == OK, "save %s at %s" % [description, path])


func _capture_region_action_bar_150(viewport: SubViewport, main, management_panel: Control) -> void:
	var output_dir := ProjectSettings.globalize_path("res://artifacts/pr-150-bottom-action-bar")
	_check(DirAccess.make_dir_recursive_absolute(output_dir) == OK,
		"create #150 action bar evidence directory")
	var previous_size: Vector2i = viewport.size
	var previous_ui_scale: float = main._user_ui_scale
	main._user_ui_scale = 1.0
	for resolution: Vector2i in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		main._on_main_resized()
		await _settle()
		await _await_layout_observation_frame()
		var path := "res://artifacts/pr-150-bottom-action-bar/bar-%dx%d.png" % [resolution.x, resolution.y]
		var texture: Texture2D = viewport.get_texture()
		if texture == null:
			_check(false, "render target is unavailable for bottom action bar screenshot at %s" % resolution)
			continue
		_check(texture.get_image().save_png(path) == OK,
			"save bottom action bar screenshot at %s" % resolution)
		var rect: Rect2 = management_panel.get_global_rect()
		var map_left: float = main.map_mode_selector.get_global_rect().end.x
		var map_right: float = main.region_info_panel.get_global_rect().position.x
		var map_top: float = main.get_node("TopBar").get_global_rect().end.y
		var map_rect := Rect2(Vector2(map_left, map_top),
			Vector2(maxf(0.0, map_right - map_left), maxf(0.0, resolution.y - map_top)))
		var overlap := rect.intersection(map_rect)
		print("ACTION_BAR_LAYOUT variant=bar resolution=%s rect=%s panel_area_px2=%.0f map_overlap_px2=%.0f" % [
			resolution, rect, rect.size.x * rect.size.y, overlap.size.x * overlap.size.y])
	viewport.size = previous_size
	main._user_ui_scale = previous_ui_scale
	main._on_main_resized()
	await _settle()


func _capture_active_investment_cards(viewport: SubViewport, main, region_id: String) -> void:
	var engine = main.simulation_engine
	var state_before: Dictionary = engine.export_save_state()
	var result: Dictionary = engine.execute_command({
		"type": "start_infrastructure_investment", "region_id": region_id, "scale": "SMALL"})
	_check(result.success, "start and capture an active infrastructure investment tile")
	if not result.success:
		return
	await _settle()
	var management_panel = main.region_management_panel
	var investment = main.region_info_controller._development_panel
	_check(management_panel.visible and investment._active_investments.visible
		and investment._cancel_order.is_visible_in_tree(),
		"active investment opens its tile and exposes cancellation")
	var previous_size: Vector2i = viewport.size
	var previous_ui_scale: float = main._user_ui_scale
	main._user_ui_scale = 1.0
	for resolution: Vector2i in [Vector2i(1600, 900), Vector2i(1920, 1080)]:
		viewport.size = resolution
		main._on_main_resized()
		await _settle()
		await _await_layout_observation_frame()
		var path := "res://artifacts/pr-150-bottom-action-bar/active-%dx%d.png" % [resolution.x, resolution.y]
		var texture: Texture2D = viewport.get_texture()
		if texture == null:
			_check(false, "render target is unavailable for active investment tile at %s" % resolution)
			continue
		_check(texture.get_image().save_png(path) == OK,
			"save active investment tile at %s" % resolution)
		var card_rect: Rect2 = investment._active_card.get_global_rect()
		var cancel_rect: Rect2 = investment._cancel_order.get_global_rect()
		_check(card_rect.encloses(cancel_rect),
			"active investment cancellation remains inside its card at %s" % resolution)
	viewport.size = previous_size
	main._user_ui_scale = previous_ui_scale
	main._on_main_resized()
	var restore_result: Error = engine.restore_save_state(state_before)
	_check(restore_result == OK, "restore campaign after capturing active investment tiles")
	management_panel.refresh_target()
	await _settle()


func _verify_action_bar_150_smoke(viewport: SubViewport, main, region_id: String) -> void:
	var selection = main.selection_controller.get_selection_state()
	var territory: RegionInfoPanel = main.region_info_panel
	selection.select(region_id)
	await _settle()
	var management_panel = main.region_management_panel
	var launcher = management_panel.get_development_panel()
	var dialog = main._investment_dialog
	var investment = dialog.get_investment_panel()
	_check(management_panel.visible and management_panel.get_region_id() == region_id
		and launcher._open.visible and not dialog.visible and launcher._type_buttons.is_empty(),
		"managed-region selection shows only the compact tile")
	var other_id := "PL-ADM1-04"
	var other_region = main.simulation_engine._catalog.get_region(other_id)
	if other_region != null:
		selection.select(other_id)
		await _settle()
		_check(management_panel.get_region_id() == other_id and not dialog.visible,
			"selection changes update the region tile without opening the dialog")
		selection.select(region_id)
		await _settle()
	management_panel.set_collapsed(true)
	await _settle()
	territory.select_investment_tab()
	await _settle()
	_check(not management_panel.is_collapsed() and launcher._open.visible and not dialog.visible,
		"quick management expands the development tab without opening investments")
	var budget_before: int = main.simulation_engine.get_reader().get_investment_budget(
		main.simulation_engine.get_country_id())
	launcher._open.pressed.emit()
	await _settle()
	var scroll: ScrollContainer = dialog.get_node(
		"InvestmentDialogPanel/DialogPadding/DialogContent/InvestmentDialogScroll")
	_check(dialog.visible and dialog.get_region_id() == region_id
		and investment._confirm.get_parent().name == "InvestmentDialogActions"
		and not scroll.is_ancestor_of(investment._confirm),
		"the tile opens a dialog with confirmation outside its scrolling choices")
	investment._cancel_form.pressed.emit()
	await _settle()
	_check(not dialog.visible and main.simulation_engine.get_reader().get_investment_budget(
			main.simulation_engine.get_country_id()) == budget_before,
		"closing the dialog leaves the campaign budget unchanged")
	selection.clear()
	await _settle()
	_check(not management_panel.visible, "clearing the selection hides the management tile")
	var restored_scale_rect: Rect2 = main.get_node("MapScaleOverlay").get_global_rect()
	_check(is_equal_approx(float(viewport.size.y) - restored_scale_rect.end.y, 24.0),
		"hiding the region panel restores the map ruler to the bottom map margin")


func _test_clock_input(viewport: SubViewport, main, top, selection, region_id: String) -> void:
	var runner = main.simulation_runner
	runner.set_process(false)
	selection.select(region_id)
	main.map_mode_selector.get_mode_button(Modes.Mode.POPULATION).pressed.emit()
	await _settle()
	main.camera.zoom_at(main.camera.size / 2.0, 4.0)
	main.camera._process(2.0)
	main.camera.pan_by(Vector2(35.0, 20.0))
	var position: Vector2 = main.camera.camera_state.position
	var zoom: float = main.camera.camera_state.zoom
	var before: int = main.simulation_engine.get_step_index()
	_send_key(viewport, KEY_N)
	_check(main.simulation_engine.get_step_index() == before + 1 and top._date.text == "03.01.2025", "keyboard N updates HUD")
	for pair in [[KEY_1, 1], [KEY_2, 2], [KEY_3, 3], [KEY_4, 4], [KEY_5, 4]]:
		_send_key(viewport, pair[0])
		_check(runner.clock.get_speed() == pair[1] and not runner.clock.is_paused(), "keyboard speed shortcut %d" % pair[0])
	_send_key(viewport, KEY_N)
	_check(main.simulation_engine.get_step_index() == before + 1, "keyboard N does not step while running")
	_send_key(viewport, KEY_SPACE)
	_check(runner.clock.is_paused(), "keyboard space pauses")
	top._pause.grab_focus()
	_send_key(viewport, KEY_SPACE)
	_check(not runner.clock.is_paused(), "space with button focus toggles once")
	var edit := LineEdit.new()
	main.add_child(edit)
	edit.grab_focus()
	_send_key(viewport, KEY_SPACE)
	_send_key(viewport, KEY_N)
	_check(not runner.clock.is_paused() and main.simulation_engine.get_step_index() == before + 1, "text focus suppresses shortcuts")
	edit.queue_free()
	var multiline := TextEdit.new()
	main.add_child(multiline)
	multiline.grab_focus()
	_send_key(viewport, KEY_1)
	_check(runner.clock.get_speed() == 4, "multiline text focus suppresses shortcuts")
	multiline.queue_free()
	runner.clock.advance(4.0 / 3.0 + 0.000001)
	_check(main.simulation_engine.get_step_index() == before + 5 and top._date.text == "07.01.2025", "running clock updates HUD after a multi-day delta")
	runner.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(runner.clock.is_paused(), "window focus loss pauses")
	_check(selection.get_selected_region_id() == region_id and main.region_info_panel.visible, "selection survives clock input")
	_check(main.camera.camera_state.position.is_equal_approx(position) and is_equal_approx(main.camera.camera_state.zoom, zoom), "camera survives clock input")
	selection.clear()
	main.map_mode_selector.get_mode_button(Modes.Mode.ADMINISTRATIVE).pressed.emit()
	main.camera.reset_view()
	runner.set_process(true)


func _verify_window_resize() -> void:
	root.mode = Window.MODE_WINDOWED
	root.size = SIZES[1]
	var main := MainScene.instantiate()
	root.add_child(main)
	await _settle()
	if not main._data_initialized:
		_check(false, "HUD opens in native window")
		main.queue_free()
		return
	main.camera.zoom_at(main.camera.size / 2.0, 4.0)
	main.camera._process(2.0)
	var before: Vector2i = root.size
	var zoom: float = main.camera.camera_state.zoom
	root.size = SIZES[2]
	await _settle()
	_check(before != root.size, "running Godot window changes size")
	_check(main.camera.camera_state.fit_rect.is_equal_approx(main.get_camera_fit_rect()), "camera refits after native resize: %s vs %s" % [main.camera.camera_state.fit_rect, main.get_camera_fit_rect()])
	_check(is_equal_approx(main.camera.camera_state.zoom, zoom), "native resize preserves logical zoom")
	main.queue_free()
