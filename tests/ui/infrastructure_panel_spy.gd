extends "res://scripts/ui/infrastructure_panel.gd"

var refresh_calls := 0


func refresh() -> void:
	refresh_calls += 1
	super.refresh()
