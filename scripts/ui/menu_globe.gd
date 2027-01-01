extends ColorRect

const ROTATION_SECONDS := 240.0
var animated := true:
	set(value):
		animated = value
		set_process(animated and is_visible_in_tree())
var _angle := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var globe := ShaderMaterial.new()
	globe.shader = preload("res://shaders/menu_globe.gdshader")
	globe.set_shader_parameter("earth_mask", preload("res://assets/ui/earth_mask.png"))
	material = globe
	visibility_changed.connect(func(): set_process(animated and is_visible_in_tree()))
	set_process(animated and is_visible_in_tree())


func _process(delta: float) -> void:
	_angle = fmod(_angle + delta * TAU / ROTATION_SECONDS, TAU)
	material.set_shader_parameter("angle", _angle)
