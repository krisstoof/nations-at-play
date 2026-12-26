extends RefCounted

const SimulationEngine = preload("res://scripts/simulation/simulation_engine.gd")


## Benchmark funding is an opening balance, not a transaction during play.
## Only allow it before the first day or investment, preserving the existing ledgers.
static func ensure_initial_budget(engine: SimulationEngine, minimum_budget: int) -> bool:
	if engine == null or not engine.is_initialized() or minimum_budget < 0:
		return false
	var monthly: Dictionary = engine._month_finances
	var annual: Dictionary = engine._annual_report_state.get("accumulator", {})
	var budget: int = engine._budget
	if engine.get_step_index() != 0 or not engine.get_active_investments(engine._country_id).is_empty() \
			or monthly.get("days") != 0 or monthly.get("net_change_pln") != 0 \
			or annual.get("months") != 0 or annual.get("net_change_pln") != 0 \
			or monthly.get("opening_balance_pln") != budget or monthly.get("closing_balance_pln") != budget \
			or annual.get("opening_balance_pln") != budget or annual.get("closing_balance_pln") != budget:
		return false
	var opening_balance := maxi(budget, minimum_budget)
	engine._budget = opening_balance
	monthly["opening_balance_pln"] = opening_balance
	monthly["closing_balance_pln"] = opening_balance
	annual["opening_balance_pln"] = opening_balance
	annual["closing_balance_pln"] = opening_balance
	return true
