extends "res://scripts/simulation/simulation_engine.gd"

var quote_calls := 0


func quote_infrastructure_investment(command: Dictionary) -> Dictionary:
	quote_calls += 1
	return super.quote_infrastructure_investment(command)
