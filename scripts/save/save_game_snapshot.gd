extends RefCounted

## Save snapshots contain only values; no Godot objects or scene references.
static func capture(engine, clock_state: Dictionary = {}, view_state: Dictionary = {}) -> Dictionary:
	if engine == null or not engine.is_initialized():
		return {"success": false, "error": "UNINITIALIZED"}
	return {"success": true, "simulation": engine.export_save_state(),
		"clock": clock_state.duplicate(true), "view": view_state.duplicate(true)}
