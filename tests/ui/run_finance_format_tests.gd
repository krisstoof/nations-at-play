extends SceneTree

const Money = preload("res://scripts/ui/finance_format.gd")

class FinanceReader:
	extends RefCounted
	var state := {"investment_budget_pln": 5052000000, "daily_investment_forecast_pln": 3400000,
		"daily_infrastructure_maintenance_pln": 10000,
		"daily_economic_balance_delta_pln": 3390000,
		"daily_available_funds_delta_pln": 3390000,
		"daily_actual_balance_delta_pln": 3390000,
		"daily_unpaid_maintenance_forecast_pln": 0,
		"forecast_success": true, "forecast_complete": true, "known_regions": 16, "unknown_regions": 0}
	var current := {"year": 2025, "month": 1, "days": 1, "opening_balance_pln": 5000000000, "investment_income_pln": 102000000, "investment_expenses_pln": 50000000, "tax_revenue_pln": 10200000000, "net_change_pln": 52000000, "closing_balance_pln": 5052000000, "complete": true}
	func get_country_finances(_id: String) -> Dictionary: return state
	func get_current_month_finances(_id: String) -> Dictionary: return current
	func get_last_month_finances(_id: String) -> Dictionary: return {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var cases := [[5000000000, false, "5 mld zł"], [5052000000, false, "5,05 mld zł"], [52000000, true, "+52 mln zł"], [-50000000, true, "−50 mln zł"], [125000, true, "+125 tys. zł"], [90, true, "+90 zł"], [0, true, "0 zł"]]
	var errors := 0
	for item in cases:
		var actual: String = Money.short(item[0], item[1])
		if actual != item[2]:
			printerr("FAIL: format %s expected %s got %s" % [item[0], item[2], actual])
			errors += 1
	if Money.exact(-50000000, true) != "−50 000 000 zł":
		printerr("FAIL: exact negative amount")
		errors += 1
	var top = load("res://scripts/ui/top_bar.gd").new()
	root.add_child(top)
	await process_frame
	var reader := FinanceReader.new()
	top.configure_finances(reader, "PL")
	var complete_current: Dictionary = reader.current.duplicate(true)
	reader.current = {}
	top._refresh_finances()
	if top._finance_rows["Kraj i okres"].text != "Brak danych":
		printerr("FAIL: empty finances should show missing period")
		errors += 1
	reader.current = complete_current
	top._refresh_finances()
	if top._finance_values[0].text != "5,05 mld zł" or top._finance_values[1].text != "+52 mln zł" \
			or top._finance_values[2].text != Money.short(reader.state.daily_economic_balance_delta_pln, true) + "/d":
		printerr("FAIL: reference finance summary")
		errors += 1
	top._toggle_finance_panel()
	await process_frame
	reader.current.net_change_pln = 51000000
	top._refresh_finances()
	if not top._finance_panel.visible or top._finance_rows["Wynik miesiąca"].text != "+51 000 000 zł":
		printerr("FAIL: open panel refresh")
		errors += 1
	top.close_finances()
	reader.state.investment_budget_pln = 4952000000
	reader.current.net_change_pln = -48000000
	reader.state.forecast_complete = false
	reader.state.known_regions = 14
	reader.state.unknown_regions = 2
	reader.state.daily_economic_balance_delta_pln = -48000000
	reader.state.daily_available_funds_delta_pln = -48000000
	top._refresh_finances()
	if top._finance_values[1].text != "−48 mln zł" or not top._finance_values[2].text.ends_with("*") \
			or top._finance_values[2].get_theme_color("font_color") != Color("ed8585") \
			or not top._finance_rows["Kompletność danych"].text.contains("14 z 16"):
		printerr("FAIL: negative result and partial forecast")
		errors += 1
	reader.state.forecast_complete = true
	reader.state.known_regions = 16
	reader.state.unknown_regions = 0
	reader.state.daily_investment_forecast_pln = 0
	reader.state.daily_economic_balance_delta_pln = 0
	reader.state.daily_available_funds_delta_pln = 0
	reader.state.daily_actual_balance_delta_pln = 0
	reader.state.daily_unpaid_maintenance_forecast_pln = 0
	reader.current.net_change_pln = 0
	top._refresh_finances()
	if top._finance_values[1].text != "0 zł" or top._finance_values[2].text != "0 zł/d" or top._finance_rows["Okres"].text != "Brak zakończonego miesiąca.":
		printerr("FAIL: known zero and empty history")
		errors += 1
	reader.state.investment_budget_pln = 20000
	reader.state.daily_infrastructure_maintenance_pln = 75000
	reader.state.daily_economic_balance_delta_pln = -75000
	reader.state.daily_available_funds_delta_pln = -75000
	reader.state.daily_actual_balance_delta_pln = -20000
	reader.state.daily_unpaid_maintenance_forecast_pln = 55000
	top._refresh_finances()
	if top._finance_values[2].text != Money.short(-75000, true) + "/d" \
			or top._finance_rows["Prognozowany bilans ekonomiczny"].text != Money.exact(-75000, true) + "/d" \
			or top._finance_rows["Zmiana salda po rozliczeniu"].text != Money.exact(-20000, true) + "/d" \
			or top._finance_rows["Niedobór utrzymania w prognozie"].text != Money.exact(55000) + "/d" \
			or not top._finance_values[2].tooltip_text.contains("bilans ekonomiczny") \
			or not top._finance_values[2].tooltip_text.contains("Zmiana salda po rozliczeniu"):
		printerr("FAIL: economic forecast is distinct from the balance movement under an upkeep shortfall")
		errors += 1
	reader.state.forecast_complete = false
	reader.state.known_regions = 0
	reader.state.unknown_regions = 16
	reader.state.investment_budget_pln = 4952000000
	top._refresh_finances()
	if top._finance_values[2].text != "—" or top._finance_values[0].text != "4,95 mld zł":
		printerr("FAIL: missing forecast must not hide budget")
		errors += 1
	top.queue_free()
	await process_frame
	print("Finance format and view tests: %d failed" % errors)
	quit(1 if errors else 0)
