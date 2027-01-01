extends PanelContainer
class_name CentralInvestmentPanel

signal order_selected(order_id: String, region_id: String)
signal cancellation_requested(order_id: String, region_id: String)
signal active_count_changed(count: int)

const Formatter = preload("res://scripts/ui/region_info_view_model.gd")
const GeographicNameResolver = preload("res://scripts/data/geographic_name_resolver.gd")

const SCALE_NAMES := {
	"SMALL": "Mała",
	"MEDIUM": "Średnia",
	"LARGE": "Duża",
}
const UNKNOWN_DEADLINE := "9999-12-31"

var _reader
var _catalog
var _country_id := ""
var _active_count := 0
var _orders: Array[Dictionary] = []
var _row_buttons: Dictionary = {}
var _row_cancel_buttons: Dictionary = {}
var _row_containers: Dictionary = {}
var _orders_by_id: Dictionary = {}
var _rows_container: VBoxContainer
var _empty_message := Label.new()
var _count_label := Label.new()
var _close_button := Button.new()
var _layout_viewport_size := Vector2.ZERO
var _layout_refresh_queued := false
var _layout_ui_scale := 1.0
var _refresh_queued := false
var _refresh_count := 0
var _row_update_count := 0
var _row_creation_count := 0


func _ready() -> void:
	custom_minimum_size = Vector2(620.0, 300.0)
	z_index = 32
	mouse_filter = Control.MOUSE_FILTER_STOP
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	var title := Label.new()
	title.text = "Aktywne inwestycje"
	title.theme_type_variation = &"Heading"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_count_label.theme_type_variation = &"Secondary"
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_count_label)
	_close_button.text = "Zamknij"
	_close_button.pressed.connect(close_panel)
	header.add_child(_close_button)
	column.add_child(header)
	var scroll := ScrollContainer.new()
	scroll.name = "ActiveInvestmentScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rows_container = VBoxContainer.new()
	_rows_container.name = "ActiveInvestmentRows"
	_rows_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_container.add_theme_constant_override("separation", 8)
	scroll.add_child(_rows_container)
	column.add_child(scroll)
	_empty_message.text = "Brak aktywnych inwestycji."
	_empty_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_message.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_message.hide()
	column.add_child(_empty_message)
	add_child(margin)
	minimum_size_changed.connect(_queue_viewport_layout)
	visibility_changed.connect(_queue_viewport_layout)
	hide()


func configure(reader, catalog, country_id: String) -> void:
	_reader = reader
	_catalog = catalog
	_country_id = country_id
	refresh_from_reader()


func queue_reader_refresh() -> void:
	if _refresh_queued or not is_inside_tree():
		return
	_refresh_queued = true
	call_deferred("_flush_reader_refresh")


func _flush_reader_refresh() -> void:
	_refresh_queued = false
	if is_inside_tree():
		refresh_from_reader()


func refresh_from_reader() -> void:
	_refresh_count += 1
	var source: Array = _reader.get_active_investments(_country_id) if _reader != null else []
	var count := 0
	for value in source:
		if value is Dictionary and not str(value.get("order_id", "")).is_empty():
			count += 1
	_set_active_count(count)
	if visible:
		_refresh_visible_rows(source)


func _set_active_count(count: int) -> void:
	var safe_count := maxi(0, count)
	var changed := _active_count != safe_count
	_active_count = safe_count
	_count_label.text = "Aktywne projekty: %d" % _active_count
	if changed:
		active_count_changed.emit(_active_count)


func _refresh_visible_rows(source: Array) -> void:
	var sorted_orders := sort_orders(source, _catalog)
	var next_orders_by_id := {}
	var focused_control: Control = get_viewport().gui_get_focus_owner()
	var removed_focused_row := false
	for index in sorted_orders.size():
		var order: Dictionary = sorted_orders[index]
		var order_id := str(order.get("order_id", ""))
		var row: HBoxContainer
		var button: Button
		if _row_containers.has(order_id):
			row = _row_containers[order_id] as HBoxContainer
			button = _row_buttons[order_id] as Button
			var previous_order: Dictionary = _orders_by_id.get(order_id, {})
			if previous_order != order:
				_update_order_row(button, order)
				_row_update_count += 1
		else:
			row = HBoxContainer.new()
			row.name = "OrderRow_%s" % order_id
			row.add_theme_constant_override("separation", 8)
			button = _make_order_row(order)
			row.add_child(button)
			_row_buttons[order_id] = button
			var cancel_button := Button.new()
			cancel_button.name = "Cancel_%s" % order_id
			cancel_button.text = "Anuluj"
			cancel_button.tooltip_text = "Pokaż koszt, postęp i kwotę zwrotu przed potwierdzeniem"
			cancel_button.custom_minimum_size.x = 96.0
			cancel_button.pressed.connect(_on_cancel_pressed.bind(order_id))
			row.add_child(cancel_button)
			_row_cancel_buttons[order_id] = cancel_button
			_row_containers[order_id] = row
			_rows_container.add_child(row)
			_row_creation_count += 1
		_rows_container.move_child(row, index)
		next_orders_by_id[order_id] = order.duplicate(true)
	for existing_id in _row_buttons.keys():
		if next_orders_by_id.has(existing_id):
			continue
		var removed_button := _row_buttons[existing_id] as Button
		var removed_cancel_button := _row_cancel_buttons[existing_id] as Button
		var removed_row := _row_containers[existing_id] as HBoxContainer
		if focused_control == removed_button or focused_control == removed_cancel_button:
			removed_focused_row = true
		_rows_container.remove_child(removed_row)
		removed_row.queue_free()
		_row_buttons.erase(existing_id)
		_row_cancel_buttons.erase(existing_id)
		_row_containers.erase(existing_id)
	_orders = sorted_orders
	_orders_by_id = next_orders_by_id
	_empty_message.visible = _orders.is_empty()
	if removed_focused_row:
		_close_button.grab_focus()


static func sort_orders(orders: Array, catalog) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for value in orders:
		if value is Dictionary and not str(value.get("order_id", "")).is_empty():
			result.append(value.duplicate(true))
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var date_a := str(a.get("end_date", UNKNOWN_DEADLINE))
		var date_b := str(b.get("end_date", UNKNOWN_DEADLINE))
		if date_a != date_b:
			return date_a < date_b
		var region_a := _region_name(catalog, str(a.get("region_id", "")))
		var region_b := _region_name(catalog, str(b.get("region_id", "")))
		if region_a != region_b:
			return region_a < region_b
		var region_id_a := str(a.get("region_id", ""))
		var region_id_b := str(b.get("region_id", ""))
		if region_id_a != region_id_b:
			return region_id_a < region_id_b
		return str(a.get("order_id", "")) < str(b.get("order_id", ""))
	)
	return result


static func _region_name(catalog, region_id: String) -> String:
	if catalog != null and not region_id.is_empty():
		var region = catalog.get_region(region_id)
		if region != null:
			var display_name := GeographicNameResolver.region_name(region)
			if not display_name.is_empty():
				return display_name
	return region_id


func _make_order_row(order: Dictionary) -> Button:
	var order_id := str(order.get("order_id", ""))

	var button := Button.new()
	button.name = "Order_%s" % order_id
	button.text = ""
	button.custom_minimum_size = Vector2(0.0, 98.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(_on_order_pressed.bind(order_id))
	var content := VBoxContainer.new()
	content.name = "OrderDetails"
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 3)
	var identity_row := HBoxContainer.new()
	identity_row.name = "IdentityRow"
	identity_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var region_label := Label.new()
	region_label.name = "RegionName"
	region_label.theme_type_variation = &"Heading"
	region_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	region_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	identity_row.add_child(region_label)
	var project_label_control := Label.new()
	project_label_control.name = "ProjectType"
	project_label_control.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	project_label_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	identity_row.add_child(project_label_control)
	content.add_child(identity_row)
	var cost_label := Label.new()
	cost_label.name = "CostLabel"
	cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(cost_label)
	var progress_label := Label.new()
	progress_label.name = "ProgressLabel"
	progress_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(progress_label)
	var progress_bar := ProgressBar.new()
	progress_bar.name = "ProgressBar"
	progress_bar.max_value = 1.0
	progress_bar.value = 0.0
	progress_bar.show_percentage = false
	progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(progress_bar)
	button.add_child(content)
	_update_order_row(button, order)
	return button


func _update_order_row(button: Button, order: Dictionary) -> void:
	var region_id := str(order.get("region_id", ""))
	var region_name := _region_name(_catalog, region_id)
	var scale := str(order.get("investment_scale", order.get("scale", "")))
	var project_type := str(order.get("project_type", "infrastructure"))
	var project_label := "Infrastruktura" if project_type in ["infrastructure", "INFRASTRUCTURE"] else project_type
	var cost := int(order.get("cost_pln", 0))
	var completed_days := maxi(0, int(order.get("completed_days", 0)))
	var duration_days := maxi(1, int(order.get("duration_days", 1)))
	var remaining_days := maxi(0, duration_days - completed_days)
	var end_date := str(order.get("end_date", ""))
	button.get_node("OrderDetails/IdentityRow/RegionName").text = region_name
	button.get_node("OrderDetails/IdentityRow/ProjectType").text = "%s · %s" % [
		project_label, str(SCALE_NAMES.get(scale, scale))]
	button.get_node("OrderDetails/CostLabel").text = "Koszt poniesiony (opłacony przy zleceniu): %s zł" % Formatter.format_population(cost)
	button.get_node("OrderDetails/ProgressLabel").text = "Postęp: %d/%d dni · %d%%    Termin: %s · pozostało %d dni" % [
		completed_days, duration_days, roundi(100.0 * float(completed_days) / float(duration_days)),
		Formatter.format_date(end_date), remaining_days]
	var progress_bar: ProgressBar = button.get_node("OrderDetails/ProgressBar")
	progress_bar.max_value = duration_days
	progress_bar.value = mini(completed_days, duration_days)


func _on_order_pressed(order_id: String) -> void:
	if not _orders_by_id.has(order_id):
		return
	var order: Dictionary = _orders_by_id[order_id]
	order_selected.emit(order_id, str(order.get("region_id", "")))


func _on_cancel_pressed(order_id: String) -> void:
	if not _orders_by_id.has(order_id):
		return
	var order: Dictionary = _orders_by_id[order_id]
	cancellation_requested.emit(order_id, str(order.get("region_id", "")))


func open_panel() -> void:
	show()
	_apply_viewport_layout()
	refresh_from_reader()
	_close_button.grab_focus()


func close_panel() -> void:
	hide()


func layout_in_viewport(viewport_size: Vector2, ui_scale: float = 1.0) -> void:
	_layout_viewport_size = viewport_size
	_layout_ui_scale = maxf(ui_scale, 0.01)
	_apply_viewport_layout()


func _queue_viewport_layout() -> void:
	if _layout_viewport_size == Vector2.ZERO or _layout_refresh_queued:
		return
	_layout_refresh_queued = true
	get_tree().process_frame.connect(_apply_deferred_viewport_layout, CONNECT_ONE_SHOT)


func _apply_deferred_viewport_layout() -> void:
	_layout_refresh_queued = false
	if is_inside_tree():
		call_deferred("_apply_viewport_layout")


func _apply_viewport_layout() -> void:
	if _layout_viewport_size == Vector2.ZERO:
		return
	var viewport_size := _layout_viewport_size
	var safe_top := 8.0
	var safe_bottom := viewport_size.y - 8.0
	var parent := get_parent()
	if parent != null:
		var top_bar := parent.get_node_or_null("TopBar") as Control
		if is_instance_valid(top_bar) and top_bar.visible:
			safe_top = maxf(safe_top, top_bar.get_global_rect().end.y + 8.0)
		var map_scale := parent.get_node_or_null("MapScaleOverlay") as Control
		if is_instance_valid(map_scale) and map_scale.visible:
			safe_bottom = minf(safe_bottom, map_scale.get_global_rect().position.y - 8.0)
	var available_height := maxf(0.0, safe_bottom - safe_top)
	var available_width := maxf(0.0, viewport_size.x - 48.0)
	var panel_size := Vector2(minf(1120.0, available_width / _layout_ui_scale),
		minf(700.0, available_height / _layout_ui_scale))
	panel_size.x = maxf(0.0, panel_size.x)
	panel_size.y = maxf(0.0, panel_size.y)
	custom_minimum_size = panel_size
	size = panel_size
	position = Vector2((viewport_size.x - panel_size.x * _layout_ui_scale) * 0.5,
		safe_top + (available_height - panel_size.y * _layout_ui_scale) * 0.5)


func get_active_count() -> int:
	return _active_count


func get_displayed_order_ids() -> Array[String]:
	var result: Array[String] = []
	for order in _orders:
		result.append(str(order.get("order_id", "")))
	return result


func get_row_button(order_id: String) -> Button:
	return _row_buttons.get(order_id) as Button


func get_cancel_button(order_id: String) -> Button:
	return _row_cancel_buttons.get(order_id) as Button


func get_refresh_count() -> int:
	return _refresh_count


func get_row_update_count() -> int:
	return _row_update_count


func get_row_creation_count() -> int:
	return _row_creation_count
