extends "res://scripts/map/modes/map_mode_controller.gd"

var refresh_calls := 0


func refresh() -> Error:
	refresh_calls += 1
	return super.refresh()
