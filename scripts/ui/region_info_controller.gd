extends Node
class_name RegionInfoController

signal panel_open_changed(is_open: bool)

const WorldCatalog = preload("res://scripts/domain/world/world_catalog.gd")
const SelectionController = preload("res://scripts/map/region_selection_controller.gd")
const RegionInfoPanelScript = preload("res://scripts/ui/region_info_panel.gd")
const RegionInfoViewModelScript = preload("res://scripts/ui/region_info_view_model.gd")

const PopulationMode = preload("res://scripts/map/modes/population_map_mode.gd")

const MapData = preload("res://scripts/data/map_data_loader.gd")
const InfrastructurePanel = preload("res://scripts/ui/infrastructure_panel.gd")

var _map_data: MapData
var _catalog: WorldCatalog
var _selection_controller: SelectionController
var _panel: RegionInfoPanelScript
var _configured := false
var _reader
var _investment_engine
var _development_panel
var _management_panel
var _state_refresh_count := 0
var _pending_state_refresh_id := ""
var _state_refresh_queued := false
var _preserve_management_panel_target := false


func configure_development(engine, management_panel = null) -> void:
	_disconnect_investment_engine()
	_investment_engine = engine
	_management_panel = management_panel
	if _management_panel != null:
		_development_panel = _management_panel.get_development_panel()
		_management_panel.configure(engine)
		_panel.manage_investment_requested.connect(_on_manage_investment_requested)
	else:
		_development_panel = InfrastructurePanel.new()
		_panel.get_node("Padding/Content/Sections/SectionList").add_child(_development_panel)
		_development_panel.configure(engine)
	if not engine.investment_started.is_connected(_on_investment_progressed):
		engine.investment_started.connect(_on_investment_progressed)
	if not engine.investment_progressed.is_connected(_on_investment_progressed):
		engine.investment_progressed.connect(_on_investment_progressed)
	if not engine.investment_completed.is_connected(_on_investment_progressed):
		engine.investment_completed.connect(_on_investment_progressed)
	if not engine.investment_cancelled.is_connected(_on_investment_cancelled):
		engine.investment_cancelled.connect(_on_investment_cancelled)


func _exit_tree() -> void:
	_disconnect_investment_engine()


func _disconnect_investment_engine() -> void:
	if _investment_engine == null or not is_instance_valid(_investment_engine):
		_investment_engine = null
		return
	if _investment_engine.investment_started.is_connected(_on_investment_progressed):
		_investment_engine.investment_started.disconnect(_on_investment_progressed)
	if _investment_engine.investment_progressed.is_connected(_on_investment_progressed):
		_investment_engine.investment_progressed.disconnect(_on_investment_progressed)
	if _investment_engine.investment_completed.is_connected(_on_investment_progressed):
		_investment_engine.investment_completed.disconnect(_on_investment_progressed)
	if _investment_engine.investment_cancelled.is_connected(_on_investment_cancelled):
		_investment_engine.investment_cancelled.disconnect(_on_investment_cancelled)
	_investment_engine = null


func configure(catalog: WorldCatalog, selection_controller: SelectionController, panel: RegionInfoPanelScript,
		map_data: MapData = null, reader = null) -> Error:
	if _configured or catalog == null or selection_controller == null or panel == null:
		return ERR_INVALID_PARAMETER
	_catalog = catalog
	_reader = reader
	_map_data = map_data
	_selection_controller = selection_controller
	_panel = panel
	_selection_controller.selection_changed.connect(_on_selection_changed)
	_selection_controller.region_reclicked.connect(_on_region_reclicked)
	_panel.close_requested.connect(_on_close_requested)
	_configured = true
	_on_selection_changed("", _selection_controller.get_selected_region_id())
	return OK


func is_open() -> bool:
	return _panel != null and _panel.visible


func open_selected_region(region_id: String) -> bool:
	if not _configured or region_id.is_empty() \
			or _selection_controller.get_selected_region_id() != region_id:
		return false
	if is_open():
		return true
	if not _refresh_region_state(region_id, true):
		return false
	_set_open(true)
	return true


func get_panel() -> RegionInfoPanelScript:
	return _panel


func close_panel() -> bool:
	if not is_open():
		return false
	if _management_panel != null and _management_panel.visible:
		_management_panel.close_panel()
	elif _development_panel != null:
		_development_panel.close_form()
	_set_open(false)
	return true


func close_infrastructure_form() -> bool:
	return _development_panel.close_form() if _development_panel != null else false


func close_management_panel() -> bool:
	if _management_panel == null or not _management_panel.visible:
		return false
	_management_panel.close_panel()
	return true


func is_management_panel_open() -> bool:
	return _management_panel != null and _management_panel.visible


func set_management_panel_target_preserved(preserved: bool) -> void:
	_preserve_management_panel_target = preserved


func refresh_management_panel_after_campaign_restore() -> void:
	if _management_panel == null or not _management_panel.visible:
		return
	var target_region_id: String = _management_panel.get_region_id()
	var view_model: RegionInfoViewModelScript = RegionInfoViewModelScript.new(_catalog, target_region_id, _reader)
	if not view_model.is_available or not view_model.can_manage_investment:
		_management_panel.close_panel()
		_management_panel.set_region("", "", false)
		return
	_management_panel.refresh_target()


func get_management_panel():
	return _management_panel


func _on_selection_changed(_previous_region_id: String, current_region_id: String,
		refresh_infrastructure := true) -> void:
	if not _configured:
		return
	_state_refresh_count += 1
	if current_region_id.is_empty():
		_clear_selection_details()
		_set_open(false)
		return
	_set_open(_refresh_region_state(current_region_id, refresh_infrastructure, true))


func _refresh_region_state(current_region_id: String, refresh_infrastructure := true,
		open_management_panel := false) -> bool:
	var view_model: RegionInfoViewModelScript = RegionInfoViewModelScript.new(_catalog, current_region_id, _reader)
	if not view_model.is_available:
		if _management_panel != null and not _preserve_management_panel_target:
			_management_panel.set_region("", "", false)
		_panel.set_view_model(null)
		return false
	var region = _catalog.get_region(current_region_id)
	if region == null:
		if _management_panel != null and not _preserve_management_panel_target:
			_management_panel.set_region("", "", false)
		elif _development_panel != null:
			_development_panel.set_region("", "")
	elif _development_panel != null:
		if _management_panel != null:
			if not _preserve_management_panel_target:
				if refresh_infrastructure:
					_management_panel.set_region(current_region_id, region.name, view_model.can_manage_investment)
				elif _management_panel.get_region_id() == current_region_id:
					_management_panel.refresh_target()
				if open_management_panel and view_model.can_manage_investment:
					_management_panel.open_for_region(current_region_id, region.name)
		else:
			_development_panel.set_region(current_region_id, region.name, refresh_infrastructure)
	var country_id: String = view_model.country_id
	var country_summary := PopulationMode.country_summary(_catalog, country_id, _reader)
	var area := 0.0
	var area_matches_population := false
	if _map_data != null:
		if region != null and region.admin_level > 0:
			area = _map_data.get_projected_area_m2(current_region_id)
			area_matches_population = area > 0.0
		else:
			var child_ids := _catalog.get_region_ids_at_level(country_id, 1)
			if not child_ids.is_empty():
				var complete_area := true
				for child_id in child_ids:
					var child_area := _map_data.get_projected_area_m2(child_id)
					if child_area <= 0.0:
						complete_area = false
						break
					area += child_area
				if not complete_area:
					area = 0.0
				else:
					area_matches_population = true
	view_model.set_derived_statistics(_catalog, area, country_summary, area_matches_population)
	_panel.set_view_model(view_model)
	return true


func _clear_selection_details() -> void:
	if _development_panel != null and _management_panel == null:
		_development_panel.set_region("", "")
	if _management_panel != null and not _preserve_management_panel_target:
		_management_panel.set_region("", "", false)
	_panel.set_view_model(null)


func _on_region_reclicked(region_id: String) -> void:
	if not _configured or region_id != _selection_controller.get_selected_region_id():
		return
	if is_open():
		if _management_panel != null and not _management_panel.visible:
			_refresh_region_state(region_id, true, true)
		return
	if _refresh_region_state(region_id, true, true):
		_set_open(true)


func refresh_state(changed_ids: Array[String]) -> void:
	var selected := _selection_controller.get_selected_region_id()
	if selected in changed_ids:
		_queue_selected_state_refresh(selected)
		return
	if selected.begins_with("ADM0-"):
		var selected_country_id := selected.trim_prefix("ADM0-")
		for changed_id in changed_ids:
			var changed_region = _catalog.get_region(changed_id)
			if changed_region != null and changed_region.country_id == selected_country_id:
				_queue_selected_state_refresh(selected)
				return


func _on_investment_cancelled(order: Dictionary, _report: Dictionary) -> void:
	_on_investment_progressed(order)


func _on_investment_progressed(order: Dictionary) -> void:
	if _selection_controller == null:
		return
	var region_id := str(order.get("region_id", ""))
	if not region_id.is_empty() and region_id == _selection_controller.get_selected_region_id():
		_queue_selected_state_refresh(region_id)


func queue_refresh_selected_state() -> void:
	if _selection_controller == null:
		return
	_queue_selected_state_refresh(_selection_controller.get_selected_region_id())


func refresh_selected_state() -> void:
	if _selection_controller == null:
		return
	var selected := _selection_controller.get_selected_region_id()
	if not selected.is_empty():
		_pending_state_refresh_id = ""
		_state_refresh_count += 1
		_refresh_region_state(selected, true)


func cancel_queued_state_refresh() -> void:
	_pending_state_refresh_id = ""


func _queue_selected_state_refresh(region_id: String) -> void:
	if region_id.is_empty() or not is_inside_tree():
		return
	_pending_state_refresh_id = region_id
	if _state_refresh_queued:
		return
	_state_refresh_queued = true
	call_deferred("_flush_selected_state_refresh")


func _flush_selected_state_refresh() -> void:
	_state_refresh_queued = false
	var region_id := _pending_state_refresh_id
	_pending_state_refresh_id = ""
	if region_id.is_empty() or _selection_controller.get_selected_region_id() != region_id:
		return
	_state_refresh_count += 1
	_refresh_region_state(region_id, false)


func _on_close_requested() -> void:
	close_panel()


func _on_manage_investment_requested(region_id: String) -> void:
	if _management_panel == null or _selection_controller == null \
			or _selection_controller.get_selected_region_id() != region_id:
		return
	var view_model: RegionInfoViewModelScript = RegionInfoViewModelScript.new(_catalog, region_id, _reader)
	if not view_model.is_available or not view_model.can_manage_investment:
		return
	var region = _catalog.get_region(region_id)
	if region == null:
		return
	_management_panel.set_region(region_id, region.name, view_model.can_manage_investment)
	_management_panel.open_for_region(region_id, region.name)


func _set_open(value: bool) -> void:
	if _panel.visible == value:
		return
	_panel.visible = value
	panel_open_changed.emit(value)
