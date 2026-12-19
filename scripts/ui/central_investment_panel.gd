extends PanelContainer
class_name CentralInvestmentPanel

signal order_selected(order_id: String, region_id: String)
signal active_count_changed(count: int)

const Formatter = preload("res://scripts/ui/region_info_view_model.gd")

const SCALE_NAMES := {
	"SMALL": "Mała",
	"MEDIUM": "Średnia",
	"LARGE": "Duża",
}
const UNKNOWN_DEADLINE := "9999-12-31"

var _reader
var _catalog
var _country_id := ""
var _orders: Array[Dictionary] = []
var _row_buttons: Dictionary = {}
var _rows_container: VBoxContainer
var _empty_message := Label.new()
var _count_label := Label.new()
var _close_button := Button.new()
var _layout_viewport_size := Vector2.ZERO
var _layout_refresh_queued := false
var _refresh_queued := false
var _refresh_count := 0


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
	_orders = sort_orders(source, _catalog)
	_row_buttons.clear()
	for child in _rows_container.get_children():
		_rows_container.remove_child(child)
		child.queue_free()
	for order in _orders:
		var button := _make_order_row(order)
		_rows_container.add_child(button)
		_row_buttons[str(order.order_id)] = button
	_empty_message.visible = _orders.is_empty()
	_count_label.text = "Aktywne projekty: %d" % _orders.size()
	active_count_changed.emit(_orders.size())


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
		if region != null and not str(region.name).is_empty():
			return str(region.name)
	return region_id


func _make_order_row(order: Dictionary) -> Button:
	var order_id := str(order.get("order_id", ""))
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

	var button := Button.new()
	button.name = "Order_%s" % order_id
	button.text = ""
	button.custom_minimum_size = Vector2(0.0, 98.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(func() -> void: order_selected.emit(order_id, region_id))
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
	region_label.text = region_name
	region_label.theme_type_variation = &"Heading"
	region_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	region_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	identity_row.add_child(region_label)
	var project_label_control := Label.new()
	project_label_control.name = "ProjectType"
	project_label_control.text = "%s · %s" % [project_label, str(SCALE_NAMES.get(scale, scale))]
	project_label_control.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	project_label_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	identity_row.add_child(project_label_control)
	content.add_child(identity_row)
	var cost_label := Label.new()
	cost_label.name = "CostLabel"
	cost_label.text = "Koszt poniesiony (opłacony przy zleceniu): %s zł" % Formatter.format_population(cost)
	cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(cost_label)
	var progress_label := Label.new()
	progress_label.name = "ProgressLabel"
	progress_label.text = "Postęp: %d/%d dni · %d%%    Termin: %s · pozostało %d dni" % [
		completed_days, duration_days, roundi(100.0 * float(completed_days) / float(duration_days)),
		Formatter.format_date(end_date), remaining_days]
	progress_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(progress_label)
	var progress_bar := ProgressBar.new()
	progress_bar.name = "ProgressBar"
	progress_bar.max_value = duration_days
	progress_bar.value = mini(completed_days, duration_days)
	progress_bar.show_percentage = false
	progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(progress_bar)
	button.add_child(content)
	return button


func open_panel() -> void:
	_apply_viewport_layout()
	show()
	_close_button.grab_focus()


func close_panel() -> void:
	hide()


func layout_in_viewport(viewport_size: Vector2) -> void:
	_layout_viewport_size = viewport_size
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
	var panel_size := Vector2(minf(1120.0, viewport_size.x - 48.0), minf(700.0, available_height))
	panel_size.x = maxf(0.0, panel_size.x)
	panel_size.y = maxf(0.0, panel_size.y)
	size = panel_size
	position = Vector2((viewport_size.x - panel_size.x) * 0.5,
		safe_top + (available_height - panel_size.y) * 0.5)


func get_active_count() -> int:
	return _orders.size()


func get_displayed_order_ids() -> Array[String]:
	var result: Array[String] = []
	for order in _orders:
		result.append(str(order.get("order_id", "")))
	return result


func get_row_button(order_id: String) -> Button:
	return _row_buttons.get(order_id) as Button


func get_refresh_count() -> int:
	return _refresh_count
