extends RefCounted
class_name RegionSelection

signal selection_changed(previous_region_id: String, current_region_id: String)

var _valid_ids := {}
var _selected_id := ""


func configure(region_ids: Array[String]) -> void:
	_valid_ids.clear()
	for id in region_ids:
		if not id.strip_edges().is_empty():
			_valid_ids[id] = true
	if not _selected_id.is_empty() and not _valid_ids.has(_selected_id):
		_set_selected("")


func select(region_id: String) -> void:
	if _valid_ids.has(region_id):
		_set_selected(region_id)


func is_valid_id(region_id: String) -> bool:
	return _valid_ids.has(region_id)


func clear() -> void:
	_set_selected("")


func get_selected_region_id() -> String:
	return _selected_id


func has_selection() -> bool:
	return not _selected_id.is_empty()


func is_selected(region_id: String) -> bool:
	return not region_id.is_empty() and _selected_id == region_id


func _set_selected(next_id: String) -> void:
	if next_id == _selected_id:
		return
	var previous := _selected_id
	_selected_id = next_id
	selection_changed.emit(previous, _selected_id)
