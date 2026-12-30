extends SceneTree

class FinanceReader:
	extends RefCounted
	var state := {"investment_budget_pln": 107970000, "daily_investment_forecast_pln": 3370000,
		"daily_infrastructure_maintenance_pln": 10000,
		"daily_economic_balance_delta_pln": 3360000,
		"daily_available_funds_delta_pln": 3360000,
		"daily_actual_balance_delta_pln": 3360000,
		"daily_unpaid_maintenance_forecast_pln": 0,
		"forecast_success": true, "forecast_complete": true, "known_regions": 16, "unknown_regions": 0}
	var current := {"year": 2025, "month": 2, "net_change_pln": -496630000}
	func get_country_finances(_id: String) -> Dictionary: return state
	func get_current_month_finances(_id: String) -> Dictionary: return current
	func get_last_month_finances(_id: String) -> Dictionary: return {}

const SIZES := [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440)]
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", message)

func _settle() -> void:
	for _frame in 5:
		await process_frame

func _run() -> void:
	var viewport := SubViewport.new()
	viewport.size = SIZES[0]
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var top = load("res://scripts/ui/top_bar.gd").new()
	top.anchor_right = 1.0
	top.offset_bottom = 64.0
	viewport.add_child(top)
	top.set_country("Polska")
	top.set_game_date("2025-02-01")
	top.set_time_controls_enabled(true)
	top.configure_finances(FinanceReader.new(), "PL")
	await _settle()
	_check(top._pause.text == "▶ Wznów" and top._pause.tooltip_text.contains("Wznów")
		and top._speed_label.text == "Pauza · 1"
		and top._speed_label.tooltip_text.contains("0,25 dnia/s"),
		"paused state shows the selected level and its rate in a tooltip")
	top.set_paused(false)
	_check(top._pause.text == "Ⅱ Wstrzymaj" and top._pause.tooltip_text.contains("Wstrzymaj")
		and top._speed_label.text == "Tempo · 1"
		and top._speed_label.tooltip_text.contains("0,25 dnia/s"),
		"running state shows the selected level and its rate in a tooltip")
	top.set_paused(true)
	_check(top._finance_button.custom_minimum_size.x > 310.0, "long finance values expand button")
	_check(top._finance_button.custom_minimum_size.y == 46.0, "finance button preserves its minimum height")
	_check(top._navigation_menu_button.visible and top.get_navigation_item_button(301) != null,
		"event journal remains available in the navigation menu")
	top.set_active_investment_count(2)
	var investment_item: Button = top.get_navigation_item_button(202)
	_check(top._navigation_menu_button.text == "Panele (2)"
		and investment_item.text.contains("2 aktywne"),
		"active investments show a count in the navigation menu")
	for size in SIZES:
		viewport.size = size
		await _settle()
		top.set_speed(3)
		_check(top.get_navigation_item_button(201) != null,
			"region comparison remains available from the navigation menu at %s" % size)
		_check(top.get_navigation_item_button(101) != null
			and viewport.get_visible_rect().encloses(top._navigation_menu_button.get_global_rect()),
			"development program action remains available from Panele at %s" % size)
		_check(viewport.get_visible_rect().encloses(top._game_menu.get_global_rect())
			and not top._navigation_menu_button.get_global_rect().intersects(top._game_menu.get_global_rect()),
			"game menu remains in the upper-right without colliding at %s" % size)
		var menu_right_margin: float = top.get_global_rect().end.x - top._game_menu.get_global_rect().end.x
		_check(menu_right_margin >= 0.0 and menu_right_margin <= 32.0,
			"game menu aligns with the right edge at %s (margin %.1f)" % [size, menu_right_margin])
		_check(top._brand_title.visible == (size.x >= 1400.0),
			"brand title adapts to available width at %s" % size)
		var button_rect: Rect2 = top._finance_button.get_global_rect()
		_check(viewport.get_visible_rect().encloses(button_rect), "finance button accessible at %s (rect=%s viewport=%s)" % [size, str(button_rect), str(viewport.get_visible_rect())])
		if "--capture-finance-topbar" in OS.get_cmdline_user_args():
			var image := viewport.get_texture().get_image()
			var image_path := "res://artifacts/pr-78-finances/long-values-%dx%d.png" % [size.x, size.y]
			_check(image.save_png(image_path) == OK, "finance screenshot at %s" % size)
		for label in top._finance_hints + top._finance_values:
			_check(button_rect.encloses(label.get_global_rect()), "finance label contained at %s: %s" % [size, label.text])
		_check(not button_rect.intersects(top._date.get_global_rect()), "finance values do not overlap date at %s" % size)
		for control in [top._pause, top._step, top._slower, top._speed_label, top._faster]:
			_check(viewport.get_visible_rect().encloses(control.get_global_rect()), "time control accessible at %s" % size)
		_check(not top._slower.disabled and not top._faster.disabled
			and top._speed_label.text == "Pauza · 3"
			and top._speed_label.tooltip_text.contains("1 dzień/s"),
			"selected speed level and rate tooltip stay clear across viewport sizes")
		top.set_speed(4)
		_check(not top._slower.disabled and top._faster.disabled and top._speed_label.tooltip_text.contains("3 dni/s"),
			"fast boundary shows the three-day rate")
		top.set_speed(3)
	var edge: Vector2 = top._finance_values[2].get_global_rect().end - Vector2(2, 2)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.button_mask = MOUSE_BUTTON_MASK_LEFT
	down.position = edge
	down.global_position = edge
	viewport.push_input(down, true)
	await _settle()
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = edge
	up.global_position = edge
	viewport.push_input(up, true)
	await _settle()
	_check(top._finance_panel.visible, "right edge of forecast opens panel by mouse input")
	top._finance_panel.hide()
	var expanded_width: float = top._finance_button.custom_minimum_size.x
	var reader := FinanceReader.new()
	reader.state.investment_budget_pln = 0
	reader.current.net_change_pln = 0
	reader.state.daily_investment_forecast_pln = 0
	top.configure_finances(reader, "PL")
	await _settle()
	_check(top._finance_button.custom_minimum_size.x < expanded_width, "shorter amounts update button width")
	_check(top._finance_button.custom_minimum_size.x >= 310.0, "button preserves minimum width")
	print("Finance TopBar layout: %d checks, %d failed" % [checks, failures])
	quit(1 if failures else 0)
