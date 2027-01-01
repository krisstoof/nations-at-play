extends SceneTree

const UserPreferencesScript = preload("res://scripts/settings/user_preferences.gd")

var _checks := 0
var _errors := 0
var _settings_directory := ""
var _settings_path := ""
var _corrupt_path := ""
var _typed_path := ""
var _transactional_path := ""


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_errors += 1
		printerr("FAIL: ", message)


func _run() -> void:
	var unique_id := str(Time.get_ticks_usec())
	_settings_directory = "res://.godot/preferences-test-%s" % unique_id
	_settings_path = _settings_directory.path_join("user_preferences.cfg")
	_corrupt_path = _settings_directory.path_join("corrupt.cfg")
	_typed_path = _settings_directory.path_join("typed.cfg")
	_transactional_path = _settings_directory.path_join("transactional.cfg")
	var directory_error := DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path(_settings_directory))
	_check(directory_error == OK, "isolated preferences test directory can be created")

	var preferences := UserPreferencesScript.new(_settings_path)
	_check(preferences.load_from_disk() == OK
		and preferences.get_settings() == UserPreferencesScript.default_settings(),
		"missing preferences load safe defaults")
	var resolution_error: Error = preferences.set_graphics_value("resolution", Vector2i(1280, 720))
	_check(resolution_error == OK,
		"supported resolution is persisted (error %d, path %s)" % [resolution_error, _settings_path])
	var vsync_error: Error = preferences.set_graphics_value("vsync", false)
	var fps_error: Error = preferences.set_graphics_value("fps_limit", 60)
	var scale_error: Error = preferences.set_graphics_value("ui_scale", 1.1)
	var filter_error: Error = preferences.set_graphics_value("texture_filter", "nearest")
	_check(vsync_error == OK and fps_error == OK and scale_error == OK and filter_error == OK,
		"supported graphics preferences are persisted (errors %s)" % str([vsync_error, fps_error, scale_error, filter_error]))
	var labels_error: Error = preferences.set_map_value("labels", false)
	_check(preferences.set_map_value("terrain_relief", false) == OK, "relief can be disabled")
	var effects_error: Error = preferences.set_map_value("effects", false)
	var pause_error: Error = preferences.set_auto_pause_value("investment_completed", true)
	_check(labels_error == OK and effects_error == OK and pause_error == OK,
		"map and automatic pause preferences are persisted (errors %s)" % str([labels_error, effects_error, pause_error]))

	var shortcut_result: Dictionary = preferences.set_shortcut_value("time_step", KEY_P)
	var conflict_result: Dictionary = preferences.set_shortcut_value("time_speed_1", KEY_P)
	var invalid_result: Dictionary = preferences.set_shortcut_value("time_pause", KEY_ESCAPE)
	_check(shortcut_result.get("success", false)
		and conflict_result.get("error") == "KEY_CONFLICT"
		and conflict_result.get("conflict_id") == "time_step"
		and not invalid_result.get("success", false),
		"shortcut conflict and forbidden-key checks reject invalid assignments (%s / %s / %s)" %
		[str(shortcut_result), str(conflict_result), str(invalid_result)])

	preferences.apply_shortcuts()
	var step_events := InputMap.action_get_events("time_step")
	_check(not step_events.is_empty() and step_events[0] is InputEventKey
		and (step_events[0] as InputEventKey).physical_keycode == KEY_P,
		"confirmed shortcut updates the active InputMap")

	var restarted_preferences := UserPreferencesScript.new(_settings_path)
	_check(restarted_preferences.load_from_disk() == OK
		and restarted_preferences.get_graphics().resolution == Vector2i(1280, 720)
		and not restarted_preferences.get_graphics().vsync
		and restarted_preferences.get_graphics().fps_limit == 60
		and is_equal_approx(restarted_preferences.get_graphics().ui_scale, 1.1)
		and restarted_preferences.get_graphics().texture_filter == "nearest"
		and not restarted_preferences.get_settings().map.labels
		and not restarted_preferences.get_settings().map.terrain_relief
		and not restarted_preferences.get_settings().map.effects
		and restarted_preferences.get_settings().auto_pause.investment_completed
		and restarted_preferences.get_settings().shortcuts.time_step == KEY_P,
		"confirmed preferences survive a fresh preferences instance")
	_check(restarted_preferences.restore_default_shortcuts() == OK
		and restarted_preferences.get_settings().shortcuts == UserPreferencesScript.default_shortcuts(),
		"restore default shortcuts replaces custom bindings")
	var transactional_preferences := UserPreferencesScript.new(_transactional_path)
	var transactional_settings: Dictionary = UserPreferencesScript.default_settings()
	transactional_settings.graphics.ui_scale = 1.2
	transactional_settings.graphics.animate_menu = false
	transactional_settings.audio = {"music": 0, "effects": 100}
	transactional_settings.map.labels = false
	transactional_settings.shortcuts.time_step = KEY_P
	_check(transactional_preferences.persist_settings(transactional_settings) == OK,
		"persist_settings writes one validated full settings snapshot")
	var persisted_transaction := UserPreferencesScript.new(_transactional_path)
	var invalid_transaction: Dictionary = transactional_settings.duplicate(true)
	invalid_transaction.graphics.ui_scale = "1.2"
	_check(persisted_transaction.load_from_disk() == OK
		and persisted_transaction.get_settings() == transactional_settings
		and persisted_transaction.persist_settings(invalid_transaction) == ERR_INVALID_DATA
		and persisted_transaction.get_settings() == transactional_settings,
		"invalid full settings snapshots are rejected without changing saved preferences")
	for level in [-1, 101, "loud", 0.4]:
		invalid_transaction = transactional_settings.duplicate(true)
		invalid_transaction.audio.music = level
		_check(persisted_transaction.persist_settings(invalid_transaction) == ERR_INVALID_DATA
			and persisted_transaction.get_settings() == transactional_settings,
			"volume must be an integer percentage")
	_check(restarted_preferences.reset_to_defaults() == OK,
		"restore all preferences succeeds")
	var reset_preferences := UserPreferencesScript.new(_settings_path)
	_check(reset_preferences.load_from_disk() == OK
		and reset_preferences.get_settings() == UserPreferencesScript.default_settings(),
		"restored defaults survive another fresh preferences instance")

	var corrupt_config := ConfigFile.new()
	corrupt_config.set_value("preferences", "settings", {
		"graphics": {
			"window_mode": 9,
			"resolution": ["1280", 720],
			"vsync": "false",
			"fps_limit": "60",
			"ui_scale": "1.2",
			"texture_filter": 1,
		},
		"map": {"labels": "false", "effects": false},
		"auto_pause": {"month_changed": 1},
		"shortcuts": {"time_pause": str(KEY_SPACE)},
	})
	_check(corrupt_config.save(_corrupt_path) == OK,
		"invalid preferences fixture can be created")
	var corrupt_preferences := UserPreferencesScript.new(_corrupt_path)
	var corrupt_load_error: Error = corrupt_preferences.load_from_disk()
	var corrupt_settings: Dictionary = corrupt_preferences.get_settings()
	var default_settings: Dictionary = UserPreferencesScript.default_settings()
	_check(corrupt_load_error == OK and not corrupt_preferences.load_warning.is_empty()
		and corrupt_settings.graphics == default_settings.graphics
		and corrupt_settings.shortcuts == default_settings.shortcuts,
		"invalid graphics and shortcut types fall back to their defaults")
	_check(corrupt_settings.map.labels and not corrupt_settings.map.effects and corrupt_settings.map.terrain_relief
		and not corrupt_settings.auto_pause.month_changed,
		"invalid booleans fall back individually while valid preferences survive")

	var typed_config := ConfigFile.new()
	typed_config.set_value("preferences", "settings", {
		"graphics": {
			"window_mode": "borderless",
			"resolution": [1280, 720],
			"fps_limit": 60,
			"ui_scale": 1.1,
		},
	})
	_check(typed_config.save(_typed_path) == OK,
		"typed preferences fixture can be created")
	var typed_preferences := UserPreferencesScript.new(_typed_path)
	_check(typed_preferences.load_from_disk() == OK
		and typed_preferences.get_graphics().window_mode == "borderless"
		and typed_preferences.get_graphics().resolution == Vector2i(1280, 720)
		and typed_preferences.get_graphics().fps_limit == 60
		and is_equal_approx(typed_preferences.get_graphics().ui_scale, 1.1)
		and typed_preferences.load_warning.is_empty(),
		"valid serialized integer arrays and numeric preference types still load")

	_remove_test_file(_settings_path)
	_remove_test_file(_corrupt_path)
	_remove_test_file(_typed_path)
	_remove_test_file(_transactional_path)
	var absolute_directory := ProjectSettings.globalize_path(_settings_directory)
	if DirAccess.dir_exists_absolute(absolute_directory):
		_check(DirAccess.remove_absolute(absolute_directory) == OK,
			"remove isolated preferences test directory")
	print("user preferences: %d checks, %d failures" % [_checks, _errors])
	quit(0 if _errors == 0 else 1)


func _remove_test_file(path: String) -> void:
	var absolute_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		_check(DirAccess.remove_absolute(absolute_path) == OK,
			"remove isolated preferences test file")
