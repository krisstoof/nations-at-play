class_name UserPreferences
extends RefCounted

const DEFAULT_CONFIG_PATH := "user://user_preferences.cfg"
const DEFAULT_RESOLUTION := Vector2i(1600, 900)
const WINDOW_MODES := ["windowed", "borderless", "fullscreen"]
const FPS_LIMITS := [0, 30, 60, 90, 120, 144, 240]
const UI_SCALE_VALUES := [0.8, 0.9, 1.0, 1.1, 1.2]
const TEXTURE_FILTERS := ["linear", "nearest"]

const SHORTCUT_DEFINITIONS := [
	{"id": "time_pause", "label": "Pauza / wznowienie", "default": KEY_SPACE},
	{"id": "time_speed_1", "label": "Prędkość · poziom 1", "default": KEY_1},
	{"id": "time_speed_2", "label": "Prędkość · poziom 2", "default": KEY_2},
	{"id": "time_speed_3", "label": "Prędkość · poziom 3", "default": KEY_3},
	{"id": "time_speed_4", "label": "Prędkość · poziom 4", "default": KEY_4},
	{"id": "time_speed_5", "label": "Prędkość · poziom 4 · skrót 5", "default": KEY_5},
	{"id": "time_step", "label": "Jeden dzień", "default": KEY_N},
	{"id": "time_advance_event", "label": "Do ukończenia inwestycji", "default": KEY_E},
	{"id": "toggle_event_journal", "label": "Dziennik zdarzeń", "default": KEY_J},
	{"id": "map_home", "label": "Pokaż całą mapę", "default": KEY_HOME},
]

const AUTO_PAUSE_DEFINITIONS := [
	{"id": "focus_lost", "label": "Po przełączeniu do innego okna", "default": true},
	{"id": "investment_completed", "label": "Po ukończeniu inwestycji", "default": false},
	{"id": "month_changed", "label": "Po rozpoczęciu nowego miesiąca", "default": false},
]

var _config_path := DEFAULT_CONFIG_PATH
var _settings: Dictionary
var load_warning := ""


func _init(config_path: String = DEFAULT_CONFIG_PATH) -> void:
	_config_path = config_path
	_settings = default_settings()


func load_from_disk() -> Error:
	_settings = default_settings()
	load_warning = ""
	if not FileAccess.file_exists(_config_path):
		return OK
	var config := ConfigFile.new()
	var error := config.load(_config_path)
	if error != OK:
		load_warning = "Nie udało się odczytać ustawień. Uruchomiono bezpieczne wartości domyślne."
		return OK
	var raw: Variant = config.get_value("preferences", "settings", null)
	if not raw is Dictionary:
		load_warning = "Plik ustawień nie zawiera poprawnych danych. Uruchomiono bezpieczne wartości domyślne."
		return OK
	_settings = _sanitize_settings(raw)
	return OK


func get_settings() -> Dictionary:
	return _settings.duplicate(true)


func get_graphics() -> Dictionary:
	return _settings.graphics.duplicate(true)


func persist_settings(settings: Dictionary) -> Error:
	var previous_warning := load_warning
	load_warning = ""
	var validated_settings := _sanitize_settings(settings)
	if not load_warning.is_empty() or validated_settings != settings:
		if load_warning.is_empty():
			_mark_invalid_value()
		return ERR_INVALID_DATA
	var previous_settings := _settings.duplicate(true)
	_settings = validated_settings
	var error := save()
	if error != OK:
		_settings = previous_settings
		load_warning = previous_warning
	return error


func set_graphics_value(key: String, value: Variant) -> Error:
	var graphics: Dictionary = _settings.graphics
	if not graphics.has(key) or not _is_valid_graphics_value(key, value):
		return ERR_INVALID_PARAMETER
	var previous: Variant = graphics[key]
	graphics[key] = value
	var error := save()
	if error != OK:
		graphics[key] = previous
	return error


func set_map_value(key: String, value: bool) -> Error:
	var map_settings: Dictionary = _settings.map
	if not map_settings.has(key):
		return ERR_INVALID_PARAMETER
	var previous: bool = map_settings[key]
	map_settings[key] = value
	var error := save()
	if error != OK:
		map_settings[key] = previous
	return error


func set_auto_pause_value(key: String, value: bool) -> Error:
	var auto_pause: Dictionary = _settings.auto_pause
	if not auto_pause.has(key):
		return ERR_INVALID_PARAMETER
	var previous: bool = auto_pause[key]
	auto_pause[key] = value
	var error := save()
	if error != OK:
		auto_pause[key] = previous
	return error


func validate_shortcut_value(action_id: String, keycode: int,
		settings: Dictionary = {}) -> Dictionary:
	var shortcut_settings: Dictionary = settings.get("shortcuts", _settings.shortcuts)
	if not _has_shortcut(action_id) or not _is_valid_shortcut_key(keycode):
		return {"success": false, "error": "INVALID_KEY"}
	for definition in SHORTCUT_DEFINITIONS:
		var other_id: String = definition.id
		if other_id == action_id:
			continue
		if int(shortcut_settings.get(other_id, definition.default)) == keycode:
			return {"success": false, "error": "KEY_CONFLICT", "conflict_id": other_id,
				"conflict_label": str(definition.label)}
	return {"success": true, "error": OK}


func set_shortcut_value(action_id: String, keycode: int) -> Dictionary:
	var validation := validate_shortcut_value(action_id, keycode, _settings)
	if not validation.get("success", false):
		return validation
	var previous: int = _settings.shortcuts[action_id]
	_settings.shortcuts[action_id] = keycode
	var error := save()
	if error != OK:
		_settings.shortcuts[action_id] = previous
	return {"success": error == OK, "error": error}


func restore_default_shortcuts() -> Error:
	var previous: Dictionary = _settings.shortcuts.duplicate(true)
	_settings.shortcuts = default_shortcuts()
	var error := save()
	if error != OK:
		_settings.shortcuts = previous
	return error


func commit_display(window_mode: String, resolution: Vector2i) -> Error:
	if window_mode not in WINDOW_MODES or not _is_supported_resolution(resolution):
		return ERR_INVALID_PARAMETER
	var previous_mode: String = _settings.graphics.window_mode
	var previous_resolution: Vector2i = _settings.graphics.resolution
	_settings.graphics.window_mode = window_mode
	_settings.graphics.resolution = resolution
	var error := save()
	if error != OK:
		_settings.graphics.window_mode = previous_mode
		_settings.graphics.resolution = previous_resolution
	return error


func reset_to_defaults() -> Error:
	var previous: Dictionary = _settings.duplicate(true)
	_settings = default_settings()
	var error := save()
	if error != OK:
		_settings = previous
	return error


func save() -> Error:
	var config := ConfigFile.new()
	config.set_value("preferences", "version", 1)
	config.set_value("preferences", "settings", _settings)
	var error := config.save(_config_path)
	if error == OK:
		load_warning = ""
	return error


func apply_shortcuts(settings: Dictionary = {}) -> void:
	var shortcut_settings: Dictionary = settings.get("shortcuts", _settings.shortcuts)
	for definition in SHORTCUT_DEFINITIONS:
		var action_id: String = definition.id
		if not InputMap.has_action(action_id):
			InputMap.add_action(action_id)
		InputMap.action_erase_events(action_id)
		var key := InputEventKey.new()
		key.physical_keycode = int(shortcut_settings.get(action_id, definition.default))
		InputMap.action_add_event(action_id, key)


static func default_settings() -> Dictionary:
	return {
		"graphics": {
			"window_mode": "windowed",
			"resolution": DEFAULT_RESOLUTION,
			"vsync": true,
			"fps_limit": 0,
			"ui_scale": 1.0,
			"texture_filter": "linear",
			"animate_menu": true,
		},
		"audio": {"music": 65, "effects": 55},
		"map": {"labels": true, "effects": true, "animate_effects": true, "terrain_relief": true},
		"shortcuts": default_shortcuts(),
		"auto_pause": default_auto_pause(),
	}


static func default_shortcuts() -> Dictionary:
	var result := {}
	for definition in SHORTCUT_DEFINITIONS:
		result[definition.id] = definition.default
	return result


static func default_auto_pause() -> Dictionary:
	var result := {}
	for definition in AUTO_PAUSE_DEFINITIONS:
		result[definition.id] = definition.default
	return result


static func shortcut_label(action_id: String, keycode: int) -> String:
	return OS.get_keycode_string(keycode) if keycode > 0 else "Brak"


func _sanitize_settings(raw: Dictionary) -> Dictionary:
	var result := default_settings()
	var raw_graphics: Variant = raw.get("graphics", {})
	if raw_graphics is Dictionary:
		var window_mode: Variant = raw_graphics.get("window_mode", "windowed")
		if window_mode is String and window_mode in WINDOW_MODES:
			result.graphics.window_mode = window_mode
		else:
			_mark_invalid_value()
		var resolution: Variant = raw_graphics.get("resolution", DEFAULT_RESOLUTION)
		if resolution is Vector2i and _is_supported_resolution(resolution):
			result.graphics.resolution = resolution
		elif resolution is Array and resolution.size() == 2 \
				and resolution[0] is int and resolution[1] is int:
			var parsed_resolution := Vector2i(int(resolution[0]), int(resolution[1]))
			if _is_supported_resolution(parsed_resolution):
				result.graphics.resolution = parsed_resolution
			else:
				_mark_invalid_value()
		else:
			_mark_invalid_value()
		var animate_menu: Variant = raw_graphics.get("animate_menu", true)
		if animate_menu is bool:
			result.graphics.animate_menu = animate_menu
		else:
			_mark_invalid_value()
		var vsync: Variant = raw_graphics.get("vsync", true)
		if vsync is bool:
			result.graphics.vsync = vsync
		else:
			_mark_invalid_value()
		var fps_limit: Variant = raw_graphics.get("fps_limit", 0)
		if fps_limit is int and fps_limit in FPS_LIMITS:
			result.graphics.fps_limit = fps_limit
		else:
			_mark_invalid_value()
		var ui_scale: Variant = raw_graphics.get("ui_scale", 1.0)
		if ui_scale is float and ui_scale in UI_SCALE_VALUES:
			result.graphics.ui_scale = ui_scale
		else:
			_mark_invalid_value()
		var texture_filter: Variant = raw_graphics.get("texture_filter", "linear")
		if texture_filter is String and texture_filter in TEXTURE_FILTERS:
			result.graphics.texture_filter = texture_filter
		else:
			_mark_invalid_value()
	else:
		_mark_invalid_value()

	var raw_audio: Variant = raw.get("audio", {})
	if raw_audio is Dictionary:
		for key in result.audio:
			var level: Variant = raw_audio.get(key, result.audio[key])
			if level is int and level >= 0 and level <= 100:
				result.audio[key] = level
			else:
				_mark_invalid_value()
	else:
		_mark_invalid_value()

	var raw_map: Variant = raw.get("map", {})
	if raw_map is Dictionary:
		for key in result.map.keys():
			var value: Variant = raw_map.get(key, result.map[key])
			if value is bool:
				result.map[key] = value
			else:
				_mark_invalid_value()
	else:
		_mark_invalid_value()

	var raw_auto_pause: Variant = raw.get("auto_pause", {})
	if raw_auto_pause is Dictionary:
		for key in result.auto_pause.keys():
			var value: Variant = raw_auto_pause.get(key, result.auto_pause[key])
			if value is bool:
				result.auto_pause[key] = value
			else:
				_mark_invalid_value()
	else:
		_mark_invalid_value()

	var raw_shortcuts: Variant = raw.get("shortcuts", {})
	if raw_shortcuts is Dictionary:
		var seen_keys := {}
		var candidate := default_shortcuts()
		var invalid_shortcut := false
		for definition in SHORTCUT_DEFINITIONS:
			var action_id: String = definition.id
			var raw_keycode: Variant = raw_shortcuts.get(action_id, definition.default)
			if not raw_keycode is int:
				invalid_shortcut = true
				break
			var keycode: int = raw_keycode
			if not _is_valid_shortcut_key(keycode) or seen_keys.has(keycode):
				invalid_shortcut = true
				break
			seen_keys[keycode] = true
			candidate[action_id] = keycode
		if invalid_shortcut:
			_mark_invalid_value()
		else:
			result.shortcuts = candidate
	else:
		_mark_invalid_value()
	return result


func _mark_invalid_value() -> void:
	load_warning = "Część ustawień była nieprawidłowa. Zastosowano bezpieczne wartości domyślne."


func is_valid_graphics_value(key: String, value: Variant) -> bool:
	match key:
		"window_mode":
			return value is String and value in WINDOW_MODES
		"resolution":
			return value is Vector2i and _is_supported_resolution(value)
		"vsync", "animate_menu":
			return value is bool
		"fps_limit":
			return value is int and value in FPS_LIMITS
		"ui_scale":
			return value is float and value in UI_SCALE_VALUES
		"texture_filter":
			return value is String and value in TEXTURE_FILTERS
	return false


func _is_valid_graphics_value(key: String, value: Variant) -> bool:
	return is_valid_graphics_value(key, value)


func _is_valid_shortcut_key(keycode: int) -> bool:
	return keycode > 0 and keycode not in [KEY_ESCAPE, KEY_F5, KEY_F9, KEY_SHIFT,
		KEY_CTRL, KEY_ALT, KEY_META, KEY_TAB]


func _has_shortcut(action_id: String) -> bool:
	for definition in SHORTCUT_DEFINITIONS:
		if definition.id == action_id:
			return true
	return false


static func _is_supported_resolution(resolution: Vector2i) -> bool:
	return resolution.x >= 640 and resolution.y >= 480 \
		and resolution.x <= 7680 and resolution.y <= 4320
