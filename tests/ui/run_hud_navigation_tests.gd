extends SceneTree

const MainScene = preload("res://scenes/main.tscn")
const Fixture = preload("res://tests/map/map_fixture.gd")
const TEST_SIZES := [Vector2i(1600, 900), Vector2i(1920, 1080)]
const UI_SCALES := [0.8, 1.0, 1.2]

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
	for _frame in 6:
		await process_frame


func _push_click(viewport: Viewport, point: Vector2) -> void:
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		click.position = point
		click.global_position = point
		viewport.push_input(click, true)


func _push_key(viewport: Viewport, keycode: Key) -> void:
	var key_down := InputEventKey.new()
	key_down.keycode = keycode
	key_down.physical_keycode = keycode
	key_down.pressed = true
	viewport.push_input(key_down)
	var key_up := InputEventKey.new()
	key_up.keycode = keycode
	key_up.physical_keycode = keycode
	key_up.pressed = false
	viewport.push_input(key_up)


func _ensure_navigation_menu_open(top) -> void:
	if not top.navigation_menu_is_open():
		top._toggle_navigation_menu()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var live_window := "--live" in args
	var capture_label := ""
	if "--capture-after" in args:
		capture_label = "after"
	var capture_guide := "--capture-guide" in args

	var fixture := Fixture.new()
	if fixture.setup() != OK or fixture.load_mesh(fixture.source) != OK:
		printerr("Cannot prepare HUD navigation fixture")
		quit(1)
		return
	fixture.remove_map_labels()

	var viewport: Viewport
	if live_window:
		root.size = TEST_SIZES[0]
		viewport = root
	else:
		var subviewport := SubViewport.new()
		subviewport.size = TEST_SIZES[0]
		subviewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(subviewport)
		viewport = subviewport
	var main = MainScene.instantiate()
	main.data_directory = fixture.directory
	viewport.add_child(main)
	await _settle()
	if not main._data_initialized:
		printerr("HUD navigation fixture did not initialize")
		main.queue_free()
		viewport.queue_free()
		fixture.cleanup()
		quit(1)
		return

	var top: Control = main.get_node("TopBar")
	main.simulation_runner.set_process(false)
	main.simulation_runner.clock.set_paused(true)
	top.set_country("Polska")
	top.set_active_investment_count(3)
	top.set_event_target({
		"available": true,
		"target_date": "2025-02-14",
		"days_remaining": 13,
		"order_count": 3,
		"region_ids": ["PL-ADM1-01", "PL-ADM1-02", "PL-ADM1-03"],
	}, "Mazowieckie")
	main.camera.reset_view()
	await _settle()

	for resolution: Vector2i in TEST_SIZES:
		viewport.size = resolution
		for ui_scale: float in UI_SCALES:
			main._user_ui_scale = ui_scale
			main._apply_ui_scale()
			main._layout_hud()
			await _settle()
			_check(top._country.visible, "country name remains visible at %s and %.1f UI scale" % [resolution, ui_scale])
			_check(top._brand_title.visible == (resolution.x >= 1400),
				"brand visibility follows available width at %s and %.1f UI scale" % [resolution, ui_scale])
			_check(viewport.get_visible_rect().encloses(top._date.get_global_rect()),
				"date remains inside the viewport at %s and %.1f UI scale" % [resolution, ui_scale])
			_check(viewport.get_visible_rect().encloses(top._finance_button.get_global_rect()),
				"finance and forecast remain inside the viewport at %s and %.1f UI scale" % [resolution, ui_scale])
			_check(viewport.get_visible_rect().encloses(top._navigation_menu_button.get_global_rect())
				and viewport.get_visible_rect().encloses(top._game_menu.get_global_rect()),
				"navigation and game menus remain inside the viewport at %s and %.1f UI scale" % [resolution, ui_scale])
			_check(top._navigation_menu_button.get_global_rect().position.x < top._date.get_global_rect().position.x,
				"navigation button stays in the left group at %s and %.1f UI scale" % [resolution, ui_scale])
			_check(not top._finance_button.get_global_rect().intersects(top._navigation_menu_button.get_global_rect())
				and not top._navigation_menu_button.get_global_rect().intersects(top._game_menu.get_global_rect()),
				"finance and menu controls do not collide at %s and %.1f UI scale" % [resolution, ui_scale])
			main._decision_guide_panel.open_help(main._build_decision_guide_context(), true)
			await _settle()
			var guide_rect: Rect2 = main._decision_guide_panel.get_global_rect()
			_check(viewport.get_visible_rect().encloses(guide_rect)
				and not guide_rect.intersects(top.get_global_rect()),
				"decision guide fits below the top bar at %s and %.1f UI scale" % [resolution, ui_scale])
			if capture_guide and is_equal_approx(ui_scale, 1.0):
				var directory := "res://artifacts/pr-183-decision-guide"
				_check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory)) == OK,
					"create decision guide screenshot directory")
				var guide_path := "%s/guide-%dx%d.png" % [directory, resolution.x, resolution.y]
				_check(viewport.get_texture().get_image().save_png(guide_path) == OK,
					"save decision guide layout at %s" % resolution)
			main._decision_guide_panel.close_panel()
			await _settle()
			if not capture_label.is_empty():
				var directory := "res://artifacts/pr-182-hud-navigation/%s" % capture_label
				_check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory)) == OK,
					"create %s screenshot directory" % capture_label)
				var path := "%s/hud-%dx%d-ui-%.1f.png" % [directory, resolution.x, resolution.y, ui_scale]
				_check(viewport.get_texture().get_image().save_png(path) == OK,
					"save closed HUD comparison at %s and %.1f UI scale" % [resolution, ui_scale])
			top._toggle_navigation_menu()
			await _settle()
			_check(viewport.get_visible_rect().encloses(top._navigation_menu.get_global_rect()),
				"navigation dropdown fits below the bar at %s and %.1f UI scale" % [resolution, ui_scale])
			_check(top._navigation_menu.size.x < viewport.size.x * 0.5,
				"navigation dropdown stays compact at %s and %.1f UI scale (size=%s rect=%s minimum=%s anchors=%s,%s offsets=%s,%s)" % [
				resolution, ui_scale, str(top._navigation_menu.size),
				str(top._navigation_menu.get_global_rect()), str(top._navigation_menu.get_combined_minimum_size()),
				str(top._navigation_menu.anchor_left), str(top._navigation_menu.anchor_right),
				str(top._navigation_menu.offset_left), str(top._navigation_menu.offset_right)])
			var menu_rect: Rect2 = top._navigation_menu.get_global_rect()
			var first_heading_rect: Rect2 = (top._navigation_content.get_child(0) as Control).get_global_rect()
			var first_item_rect: Rect2 = top.get_navigation_item_button(101).get_global_rect()
			var menu_left_inset := first_item_rect.position.x - menu_rect.position.x
			var menu_right_inset := menu_rect.end.x - first_item_rect.end.x
			_check(is_equal_approx(first_heading_rect.position.x, first_item_rect.position.x)
				and is_equal_approx(first_heading_rect.end.x, first_item_rect.end.x)
				and absf(menu_left_inset - menu_right_inset) <= 1.0,
				"menu headings and rows share aligned, even margins at %s and %.1f UI scale" % [resolution, ui_scale])
			for item_id in [101, 102, 202, 201, 301, 401]:
				var nav_item: Button = top.get_navigation_item_button(item_id)
				_check(nav_item.icon.get_width() == 24 and nav_item.icon.get_height() == 24,
					"navigation row icons use equal dimensions so text aligns at %s and %.1f UI scale" % [resolution, ui_scale])
			for control in [top._pause, top._step, top._slower, top._speed_label, top._faster]:
				_check(viewport.get_visible_rect().encloses(control.get_global_rect()),
					"time control remains inside the viewport at %s and %.1f UI scale" % [resolution, ui_scale])
			if capture_label == "after":
				var directory := "res://artifacts/pr-182-hud-navigation/%s" % capture_label
				var menu_path := "%s/panels-%dx%d-ui-%.1f.png" % [
					directory, resolution.x, resolution.y, ui_scale]
				_check(viewport.get_texture().get_image().save_png(menu_path) == OK,
					"save open navigation menu at %s and %.1f UI scale" % [resolution, ui_scale])
			top.close_navigation_menu()

	var investment_item: Button = top.get_navigation_item_button(202)
	top.set_active_investment_count(0)
	_check(top._navigation_menu_button.text == "Panele"
		and investment_item.text.contains("brak aktywnych projektów"),
		"empty investment state stays clear without an alert count")
	top.set_active_investment_count(3)
	_check(top._navigation_menu_button.text == "Panele (3)"
		and investment_item.text.contains("3 aktywne projekty")
		and top._navigation_menu_button.tooltip_text.contains("3 aktywne inwestycje"),
		"active project count is visible on the menu and its investment row")
	top.set_development_program({
		"type": "COUNTRY_PRODUCTION_GROWTH",
		"status": "ACTIVE",
		"progress_basis_points": 3450,
	})
	var program_item: Button = top.get_navigation_item_button(101)
	_check(program_item.text.contains("w toku")
		and program_item.tooltip_text.contains("34.50%"),
		"active development program status and progress are discoverable")
	top.set_political_assessment({"metrics": {"government_approval": {"score": 42.5}}})
	_check(top.get_navigation_item_button(102).tooltip_text.contains("42.5/100"),
		"political assessment details remain available from the navigation menu")
	_check(top.get_navigation_item_button(301).text.contains("· 3")
		and top.get_navigation_item_button(301).tooltip_text.contains("Nadchodzące zakończenia"),
		"upcoming investment events appear as a clear journal badge")

	top._toggle_navigation_menu()
	await _settle()
	_check(top.navigation_menu_is_open(), "navigation menu opens from the left-side Panele button")
	var date_before_escape: String = top._date.text
	var center_before_escape: Vector2 = main.camera.screen_to_map(main.camera.size * 0.5)
	var zoom_before_escape: float = main.camera.camera_state.zoom
	var was_paused: bool = main.simulation_runner.clock.is_paused()
	_push_key(viewport, KEY_ESCAPE)
	await _settle()
	_check(not top.navigation_menu_is_open() and not main._shell_menu_open,
		"Escape dismisses the dropdown before it can open the game menu")
	_check(main.simulation_runner.clock.is_paused() == was_paused and top._date.text == date_before_escape
		and main.camera.screen_to_map(main.camera.size * 0.5).is_equal_approx(center_before_escape)
		and is_equal_approx(main.camera.camera_state.zoom, zoom_before_escape),
		"Escape from the dropdown leaves the clock and map unchanged")

	top._toggle_navigation_menu()
	await _settle()
	var selected_region_before: String = main.selection_controller.get_selection_state().get_selected_region_id()
	var outside_position := viewport.get_visible_rect().size * 0.5
	for pressed in [true, false]:
		var outside_click := InputEventMouseButton.new()
		outside_click.button_index = MOUSE_BUTTON_LEFT
		outside_click.pressed = pressed
		outside_click.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		outside_click.position = outside_position
		outside_click.global_position = outside_position
		viewport.push_input(outside_click, true)
	await _settle()
	_check(not top.navigation_menu_is_open(),
		"a click outside the dropdown dismisses it")
	_check(main.selection_controller.get_selection_state().get_selected_region_id() == selected_region_before
		and main.simulation_runner.clock.is_paused() == was_paused
		and main.camera.screen_to_map(main.camera.size * 0.5).is_equal_approx(center_before_escape),
		"the outside click does not select on the map, move the camera, or change pause")

	top._toggle_navigation_menu()
	await _settle()
	_ensure_navigation_menu_open(top)
	_push_key(viewport, KEY_J)
	await _settle()
	_check(not top.navigation_menu_is_open() and main._event_journal_panel.visible,
		"J still opens the event journal from the navigation dropdown")
	_push_key(viewport, KEY_ESCAPE)
	await _settle()
	_check(not main._event_journal_panel.visible and not main._shell_menu_open,
		"Escape closes the journal through the existing modal order")

	var runner = main.simulation_runner
	main.set_process_input(false)
	runner.clock.set_paused(true)
	_ensure_navigation_menu_open(top)
	await _settle()
	_push_key(viewport, KEY_SPACE)
	await _settle()
	_check(not top.navigation_menu_is_open() and not runner.clock.is_paused(),
		"SimulationRunner consumes Space, resumes the clock, and closes the navigation menu")
	for pair in [[KEY_1, 1], [KEY_2, 2], [KEY_3, 3], [KEY_4, 4], [KEY_5, 4]]:
		_ensure_navigation_menu_open(top)
		await _settle()
		_push_key(viewport, pair[0])
		await _settle()
		_check(not top.navigation_menu_is_open() and runner.clock.get_speed() == pair[1],
			"SimulationRunner consumes speed shortcut %d and closes the navigation menu" % pair[0])

	runner.clock.set_paused(true)
	var step_before_n: int = main.simulation_engine.get_step_index()
	_ensure_navigation_menu_open(top)
	await _settle()
	_push_key(viewport, KEY_N)
	await _settle()
	_check(not top.navigation_menu_is_open()
		and main.simulation_engine.get_step_index() == step_before_n + 1,
		"SimulationRunner consumes N, advances one day, and closes the navigation menu")
	_ensure_navigation_menu_open(top)
	await _settle()
	_push_key(viewport, KEY_E)
	await _settle()
	_check(not top.navigation_menu_is_open() and not runner._event_active
		and top._event_status.text.contains("Brak aktywnych inwestycji"),
		"SimulationRunner consumes E and closes the navigation menu when no event is available")
	main.set_process_input(true)
	top.close_navigation_menu()

	await _push_click(viewport, top._navigation_menu_button.get_global_rect().get_center())
	await _settle()
	_check(top.navigation_menu_is_open(), "clicking Panele opens the dropdown")
	var region_item_button: Button = top.get_navigation_item_button(201)
	await _push_click(viewport, region_item_button.get_global_rect().get_center())
	await _settle()
	_check(not top.navigation_menu_is_open() and main._region_comparison_panel.visible,
		"clicking a menu item closes the dropdown and opens the requested panel")
	_push_key(viewport, KEY_ESCAPE)
	await _settle()
	var guide_pause_before: bool = main.simulation_runner.clock.is_paused()
	var guide_date_before: String = top._date.text
	var guide_center_before: Vector2 = main.camera.screen_to_map(main.camera.size * 0.5)
	top._toggle_navigation_menu()
	await _settle()
	var guide_item: Button = top.get_navigation_item_button(401)
	await _push_click(viewport, guide_item.get_global_rect().get_center())
	await _settle()
	_check(not top.navigation_menu_is_open() and main._decision_guide_panel.visible,
		"Panels menu reopens the optional decision guide")
	_push_key(viewport, KEY_ESCAPE)
	await _settle()
	_check(not main._decision_guide_panel.visible
		and main.simulation_runner.clock.is_paused() == guide_pause_before
		and top._date.text == guide_date_before
		and main.camera.screen_to_map(main.camera.size * 0.5).is_equal_approx(guide_center_before),
		"Escape dismisses the guide without changing pause, date, or map position")

	main.simulation_runner.set_process(true)
	if live_window:
		root.size = TEST_SIZES[0]
		main._user_ui_scale = 1.0
		main._apply_ui_scale()
		await _settle()
		top.set_active_investment_count(3)
		top._toggle_navigation_menu()
		print("HUD navigation layout: %d checks, %d failed" % [_checks, _failures])
		print("Live HUD is open with the navigation menu for visual verification")
		await create_timer(120.0).timeout
	else:
		main.queue_free()
		viewport.queue_free()
	await _settle()
	fixture.cleanup()
	if not live_window:
		print("HUD navigation layout: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures else 0)
