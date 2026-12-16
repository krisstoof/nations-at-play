extends PanelContainer

signal exclusions_changed

const MESSAGE_WIDTH := 300.0

var _message := Label.new()
var _toggle := Button.new()
var _warning := false
var text: String:
	get: return _message.tooltip_text if _warning else _message.text


func _ready() -> void:
	var row := HBoxContainer.new()
	add_child(row)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_message.theme_type_variation = &"Secondary"
	row.add_child(_message)
	_toggle.pressed.connect(_toggle_details)
	row.add_child(_toggle)
	_toggle.hide()
	_message.text = "Wczytywanie mapy Polski…"
	resized.connect(func() -> void: exclusions_changed.emit())


func show_error(message: String) -> void:
	_message.text = message
	_message.theme_type_variation = &"ErrorText"
	show()


func show_warning(summary: String, details: String) -> void:
	_warning = true
	_message.text = summary
	_message.tooltip_text = details
	_message.mouse_filter = Control.MOUSE_FILTER_STOP
	_message.theme_type_variation = &"WarningText"
	_toggle.show()
	_update_toggle()
	show()
	exclusions_changed.emit()


func is_warning() -> bool:
	return visible and _warning


func _toggle_details() -> void:
	_message.visible = not _message.visible
	_update_toggle()
	exclusions_changed.emit()


func _update_toggle() -> void:
	_toggle.text = "×" if _message.visible else "Ostrzeżenia"
	_toggle.tooltip_text = "Zwiń ostrzeżenia" if _message.visible else "Pokaż ostrzeżenia"
	_toggle.tooltip_text += "\n" + _message.tooltip_text
	custom_minimum_size.x = MESSAGE_WIDTH if _message.visible else 0.0
	reset_size()
