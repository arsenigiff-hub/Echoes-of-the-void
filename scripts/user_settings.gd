extends RefCounted
## Machine-wide preferences, independent of profile saves and story progression.
const SAVE_PATH := "user://echoes_settings.cfg"
static var master_volume := 1.0
static var mouse_sensitivity := 1.0
static var camera_motion_enabled := true
static var _loaded := false
static var _config_path := SAVE_PATH

static func ensure_loaded() -> void:
	if not _loaded: load_settings()

static func load_settings(path: String = SAVE_PATH) -> Error:
	_config_path = path
	master_volume = 1.0
	mouse_sensitivity = 1.0
	camera_motion_enabled = true
	var config := ConfigFile.new()
	var result := config.load(_config_path)
	if result == OK:
		master_volume = _number(config.get_value("audio", "master_volume", 1.0), 1.0, 0.0, 1.0)
		mouse_sensitivity = _number(config.get_value("controls", "mouse_sensitivity", 1.0), 1.0, 0.25, 2.5)
		var motion: Variant = config.get_value("camera", "motion_enabled", true)
		if motion is bool: camera_motion_enabled = motion
	_loaded = true
	apply_audio()
	return result

static func _number(value: Variant, fallback: float, minimum: float, maximum: float) -> float:
	if not (value is float or value is int): return fallback
	var number := float(value)
	return clampf(number, minimum, maximum) if is_finite(number) else fallback

static func set_master_volume(value: float) -> void:
	master_volume = _number(value, 1.0, 0.0, 1.0)
	apply_audio()

static func set_mouse_sensitivity(value: float) -> void:
	mouse_sensitivity = _number(value, 1.0, 0.25, 2.5)

static func set_camera_motion(value: bool) -> void:
	camera_motion_enabled = value

static func apply_audio() -> void:
	var master := AudioServer.get_bus_index("Master")
	if master < 0: return
	AudioServer.set_bus_mute(master, master_volume <= 0.0)
	AudioServer.set_bus_volume_db(master, linear_to_db(maxf(master_volume, 0.0001)))

static func save_settings() -> Error:
	var config := ConfigFile.new()
	config.set_value("audio", "master_volume", master_volume)
	config.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	config.set_value("camera", "motion_enabled", camera_motion_enabled)
	return config.save(_config_path)
