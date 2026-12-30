extends SceneTree

const DecisionGuide = preload("res://scripts/ui/decision_guide_panel.gd")

var _checks := 0
var _failures := 0
var _compare_requests := 0
var _quote_request: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)


func _settle() -> void:
	for _frame in 4:
		await process_frame


func _on_compare_requested() -> void:
	_compare_requests += 1


func _on_quote_requested(region_id: String, type_id: String, scale_id: String) -> void:
	_quote_request = [region_id, type_id, scale_id]


func _run() -> void:
	var guide = DecisionGuide.new()
	root.add_child(guide)
	await _settle()
	guide.compare_regions_requested.connect(_on_compare_requested)
	guide.investment_quote_requested.connect(_on_quote_requested)
	var context := {
		"country_name": "Polska",
		"current_date": "2025-01-01",
		"investment_budget_pln": 9_000_000,
		"region_id": "PL-ADM1-01",
		"region_name": "Mazowieckie",
		"region_summary": "Ludność: 5 000 000 osób\nInfrastruktura: 62/100\nDane gospodarcze: wartości modelowe",
		"region_manageable": true,
		"region_missing_data": false,
		"regional_signals": ["Niska dostępność transportowa · 42/100"],
		"active_orders": [{
			"region_name": "Mazowieckie",
			"investment_type_id": "TRANSPORT",
			"investment_scale": "LARGE",
			"completed_days": 12,
			"duration_days": 30,
			"end_date": "2025-01-31",
		}],
		"monthly_report_available": true,
		"month_end_date": "31.01.2025",
		"latest_completion_text": "30.01.2025 · Transport · koszt 500 000 zł",
		"quote_snapshot": {
			"region_id": "PL-ADM1-01",
			"project_type_id": "TRANSPORT",
			"project_type_name": "Transport",
			"scale_id": "LARGE",
			"scale_name": "Duża",
			"effect_text": "+10 pkt infrastruktury",
			"reason_text": "brak środków na wybraną skalę",
			"quote": {
				"available": false,
				"cost_pln": 1_200_000,
				"budget_pln": 9_000_000,
				"balance_after_pln": 7_800_000,
				"end_date": "2025-02-01",
				"duration_days": 31,
				"production_delta_pln": 120,
				"tax_delta_pln": 40,
				"investment_delta_pln": 160,
				"daily_maintenance_delta_pln": 25,
				"daily_available_funds_delta_pln": 135,
			},
		},
	}
	guide.show_introduction(context)
	_check(guide.visible and guide.is_introduction()
		and guide.get_dismiss_button().text == "Pomiń wprowadzenie",
		"introduction is optional and has a visible skip action")
	guide.get_dismiss_button().pressed.emit()
	_check(not guide.visible, "skipping closes the introduction")
	guide.open_help(context, true)
	_check(guide.get_body_text().contains("Polska")
		and guide.get_body_text().contains("Mazowieckie")
		and guide.get_body_text().contains("Dostępna pula inwestycyjna")
		and guide.get_body_text().contains("zł"),
		"first step reads current country, selected region, and investment pool")
	guide.get_action_button().pressed.emit()
	_check(_compare_requests == 1 and not guide.visible,
		"guide action opens the existing comparison route without making a decision")
	guide.open_help(context, true)
	var next_button: Button = guide.find_child("DecisionGuideNextButton", true, false)
	next_button.pressed.emit()
	_check(guide.get_body_text().contains("Niska dostępność transportowa")
		and guide.get_body_text().contains("Nie wybiera projektu"),
		"signal step uses current signal data and explains its limits")
	var political_context := context.duplicate(true)
	political_context["political_groups"] = [
		{"name": "Mieszkańcy", "region_name": "Mazowieckie",
			"support_reason": "Projekt mieszkaniowy zatwierdzono (+6 pkt skali testowej)."},
		{"name": "Firmy regionalne", "region_name": "Pomorskie",
			"support_reason": "Wydatek chwilowo blokuje dostępny projekt transportowy (-6 pkt skali testowej)."},
	]
	guide.set_context(political_context)
	_check(guide.get_body_text().contains("Zyskują w modelu")
		and guide.get_body_text().contains("Mieszkańcy")
		and guide.get_body_text().contains("Mogą być niezadowoleni w modelu")
		and guide.get_body_text().contains("Firmy regionalne")
		and guide.get_body_text().contains("blokuje")
		and guide.get_body_text().contains("Ocena modelowa, nie sondaż"),
		"social group reactions name potential gains, discontent, and the available reason")
	guide.set_context(context)
	next_button.pressed.emit()
	_check(guide.get_body_text().contains("Koszt jednorazowy")
		and guide.get_body_text().contains("podatki")
		and guide.get_body_text().contains("wpływ do puli")
		and guide.get_body_text().contains("Pozostałe typy i skale")
		and guide.get_body_text().contains("Dodatkowe utrzymanie")
		and guide.get_body_text().contains("brak środków")
		and not guide.get_body_text().contains("zł zł"),
		"quote step explains the real price, forecast, maintenance, and blocker")
	var no_quote_context := context.duplicate(true)
	no_quote_context["quote_snapshot"] = {}
	guide.set_context(no_quote_context)
	_check(guide.get_body_text().contains("Transport")
		and guide.get_body_text().contains("Tereny inwestycyjne")
		and guide.get_body_text().contains("Mieszkalnictwo")
		and guide.get_body_text().contains("Mała, Średnia i Duża"),
		"quote entry explains existing project types and scales before a choice")
	guide.set_context(context)
	guide.get_action_button().pressed.emit()
	_check(_quote_request == ["PL-ADM1-01", "TRANSPORT", "LARGE"],
		"quote action forwards the displayed region, project type, and scale")
	guide.open_help(context, true)
	next_button = guide.find_child("DecisionGuideNextButton", true, false)
	next_button.pressed.emit()
	next_button.pressed.emit()
	var progress_context := context.duplicate(true)
	progress_context["quote_snapshot"] = {}
	guide.set_context(progress_context)
	next_button.pressed.emit()
	_check(guide.get_body_text().contains("12/30 dni")
		and guide.get_body_text().contains("Transport · Duża skala"),
		"progress step reads active project type, scale, and completion")
	next_button.pressed.emit()
	_check(guide.get_body_text().contains("31.01.2025")
		and guide.get_body_text().contains("Ostatni wynik projektu"),
		"last step reads the monthly report and latest completed investment")
	guide.set_context({"region_missing_data": true})
	guide.open_help({"region_missing_data": true}, true)
	next_button.pressed.emit()
	_check(guide.get_body_text().contains("Brak aktywnego sygnału")
		and guide.get_body_text().contains("Brak danych")
		and guide.get_body_text().contains("Ocena reakcji grup społecznych: brak danych"),
		"missing signals and data stay explicit instead of becoming zero")
	guide.queue_free()
	await _settle()
	print("Decision guide: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures else 0)
