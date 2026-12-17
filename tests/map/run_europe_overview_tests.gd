extends SceneTree

const Overview = preload("res://scripts/map/europe_overview.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var host := Control.new()
	host.size = Vector2(1280, 720)
	root.add_child(host)
	var overview := Overview.new()
	host.add_child(overview)
	await process_frame
	await process_frame
	var ids: PackedStringArray = overview.get_country_ids()
	if ids.size() != 51 or not ids.has("PL") or not ids.has("DE"):
		push_error("European ADM0 overview must load Poland, Germany, and all 51 registered countries")
		quit(1)
		return
	if not overview.get_last_error().is_empty():
		push_error(overview.get_last_error())
		quit(1)
		return
	print("Europe ADM0 overview tests: 2 passed, 0 failed")
	quit(0)
