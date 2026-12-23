extends Node

# SettingsManager Autoload ("*res://autoloads/settings_manager.gd")
# Persistent user settings manager (`user://settings.cfg`) covering:
# 1. Graphics & Performance (`quality_preset`, `render_scale`, `display_mode`, `vsync`,
#    `fps_cap`, `msaa`, `shadow_quality`, `ssao_enabled`, `glow_enabled`, `ssr_enabled`,
#    `view_distance_scale`, `grass_density`, `base_fov`, `show_fps_overlay`)
# 2. Audio & Microphone (`master_vol`, `sfx_vol`, `ambience_vol`, `voice_vol`,
#    `mic_muted`, `mic_noise_gate_db`)
# 3. Controls & Live Keybinds (`mouse_sensitivity`, `invert_y`, `toggle_crouch`,
#    `toggle_sprint`, plus full rebindable `InputMap` for all 18 gameplay actions
#    with conflict detection/swap and Vietnamese key labels).

signal settings_changed(section: String, key: String, value: Variant)
signal keybind_changed(action_name: String, key_label: String, swapped_with_action: String)
signal quality_preset_applied(preset_id: String)

const SETTINGS_FILE_PATH: String = "user://settings.cfg"

const SCENE_GRAPHICS_KEYS: Array[String] = [
	"quality_preset",
	"shadow_quality",
	"ssao_enabled",
	"glow_enabled",
	"ssr_enabled",
	"view_distance_scale",
	"grass_density",
]

const VIEWPORT_GRAPHICS_KEYS: Array[String] = [
	"quality_preset",
	"render_scale",
	"display_mode",
	"vsync",
	"fps_cap",
	"msaa",
	"shadow_quality",
]

const QUALITY_PRESETS: Dictionary = {
	"low": {
		"render_scale": 0.65,
		"msaa": 0,
		"shadow_quality": 0,
		"ssao_enabled": false,
		"glow_enabled": false,
		"ssr_enabled": false,
		"view_distance_scale": 0.60,
		"grass_density": 0.35,
	},
	"medium": {
		"render_scale": 0.85,
		"msaa": 0,
		"shadow_quality": 1,
		"ssao_enabled": false,
		"glow_enabled": true,
		"ssr_enabled": false,
		"view_distance_scale": 0.85,
		"grass_density": 0.70,
	},
	"high": {
		"render_scale": 1.00,
		"msaa": 0,
		"shadow_quality": 2,
		"ssao_enabled": true,
		"glow_enabled": true,
		"ssr_enabled": false,
		"view_distance_scale": 1.00,
		"grass_density": 1.00,
	},
	"ultra": {
		"render_scale": 1.00,
		"msaa": 2,
		"shadow_quality": 3,
		"ssao_enabled": true,
		"glow_enabled": true,
		"ssr_enabled": true,
		"view_distance_scale": 1.00,
		"grass_density": 1.00,
	},
}

const DEFAULT_GRAPHICS: Dictionary = {
	"quality_preset": "high",
	"render_scale": 1.00,
	"display_mode": "windowed",
	"vsync": true,
	"fps_cap": 0,
	"msaa": 0,
	"shadow_quality": 2,
	"ssao_enabled": true,
	"glow_enabled": true,
	"ssr_enabled": false,
	"view_distance_scale": 1.00,
	"grass_density": 1.00,
	"base_fov": 75.0,
	"show_fps_overlay": false,
}

const DEFAULT_AUDIO: Dictionary = {
	"master_vol": 100.0,
	"sfx_vol": 100.0,
	"ambience_vol": 85.0,
	"voice_vol": 100.0,
	"mic_muted": false,
	"mic_noise_gate_db": 0.0,
}

const DEFAULT_CONTROLS: Dictionary = {
	"mouse_sensitivity": 1.00,
	"invert_y": false,
	"toggle_crouch": false,
	"toggle_sprint": false,
}

const REBINDABLE_ACTIONS_ORDER: Array[String] = [
	"move_forward",
	"move_back",
	"move_left",
	"move_right",
	"sprint",
	"crouch",
	"jump",
	"interact",
	"use_utility",
	"pocket_item",
	"drop_throw",
	"ping_mark",
	"reload",
	"toggle_camera",
	"toggle_mic_mute",
	"push_to_radio",
	"primary_attack",
	"aim_secondary",
]

const ACTION_LABELS_VI: Dictionary = {
	"move_forward": "Tiến lên phía trước",
	"move_back": "Lùi lại phía sau",
	"move_left": "Di chuyển sang trái",
	"move_right": "Di chuyển sang phải",
	"sprint": "Chạy nước rút",
	"crouch": "Ngồi lén lút",
	"jump": "Nhảy vượt chướng ngại",
	"interact": "Tương tác / Nhặt đồ / Mở cửa",
	"use_utility": "Bẻ khóa / Trói NPC / Công cụ phụ",
	"pocket_item": "Cất đồ vào túi / Duffle",
	"drop_throw": "Vứt / Ném đồ đang cầm",
	"ping_mark": "Đánh dấu mục tiêu (Ping)",
	"reload": "Nạp đạn súng",
	"toggle_camera": "Đổi góc nhìn Thứ 1 / Thứ 3",
	"toggle_mic_mute": "Bật / Tắt Micro nhanh",
	"push_to_radio": "Bấm giữ nói Bộ đàm",
	"primary_attack": "Tấn công / Bắn",
	"aim_secondary": "Ngắm bắn / Đỡ đòn",
}

const DEFAULT_KEYBIND_CODES: Dictionary = {
	"move_forward": "KEY:87",
	"move_back": "KEY:83",
	"move_left": "KEY:65",
	"move_right": "KEY:68",
	"sprint": "KEY:4194325",
	"crouch": "KEY:4194326",
	"jump": "KEY:32",
	"interact": "KEY:69",
	"use_utility": "KEY:70",
	"pocket_item": "KEY:66",
	"drop_throw": "KEY:71",
	"ping_mark": "KEY:81",
	"reload": "KEY:82",
	"toggle_camera": "KEY:86",
	"toggle_mic_mute": "KEY:77",
	"push_to_radio": "KEY:84",
	"primary_attack": "MOUSE:1",
	"aim_secondary": "MOUSE:2",
}

const ALLOWED_FPS_CAPS: Array[int] = [0, 30, 60, 90, 120]

# Direct member properties for fast zero-allocation reads by PlayerController3D, HUD, and maps:
var quality_preset: String = "high"
var render_scale: float = 1.00
var display_mode: String = "windowed"
var vsync: bool = true
var fps_cap: int = 0
var msaa: int = 0
var shadow_quality: int = 2
var ssao_enabled: bool = true
var glow_enabled: bool = true
var ssr_enabled: bool = false
var view_distance_scale: float = 1.00
var grass_density: float = 1.00
var base_fov: float = 75.0
var show_fps_overlay: bool = false

var master_vol: float = 100.0
var sfx_vol: float = 100.0
var ambience_vol: float = 85.0
var voice_vol: float = 100.0
var mic_muted: bool = false
var mic_noise_gate_db: float = 0.0

var mouse_sensitivity: float = 1.00
var invert_y: bool = false
var toggle_crouch: bool = false
var toggle_sprint: bool = false

var keybinds: Dictionary = {}

var _graphics_data: Dictionary = {}
var _audio_data: Dictionary = {}
var _controls_data: Dictionary = {}
var _syncing_mic_mute: bool = false
var _applying_preset: bool = false
var _last_applied_scene_id: int = 0


func _init() -> void:
	_reset_dictionaries_in_memory()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()
	_connect_voice_bus_signals()
	apply_all_settings(get_tree())


func _process(_delta: float) -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.current_scene == null:
		return
	var cur_scene: Node = tree.current_scene
	if not is_instance_valid(cur_scene):
		return
	var sid: int = cur_scene.get_instance_id()
	if sid != _last_applied_scene_id:
		_last_applied_scene_id = sid
		apply_graphics_to_scene(cur_scene)


func _reset_dictionaries_in_memory() -> void:
	_graphics_data = DEFAULT_GRAPHICS.duplicate(true)
	_audio_data = DEFAULT_AUDIO.duplicate(true)
	_controls_data = DEFAULT_CONTROLS.duplicate(true)
	keybinds = DEFAULT_KEYBIND_CODES.duplicate(true)
	_sync_properties_from_dicts()


func _sync_properties_from_dicts() -> void:
	quality_preset = String(_graphics_data.get("quality_preset", "high"))
	render_scale = clampf(float(_graphics_data.get("render_scale", 1.0)), 0.50, 1.00)
	display_mode = _sanitize_display_mode(String(_graphics_data.get("display_mode", "windowed")))
	vsync = bool(_graphics_data.get("vsync", true))
	fps_cap = _sanitize_fps_cap(int(_graphics_data.get("fps_cap", 0)))
	msaa = clampi(int(_graphics_data.get("msaa", 1)), 0, 2)
	shadow_quality = clampi(int(_graphics_data.get("shadow_quality", 2)), 0, 3)
	ssao_enabled = bool(_graphics_data.get("ssao_enabled", true))
	glow_enabled = bool(_graphics_data.get("glow_enabled", true))
	ssr_enabled = bool(_graphics_data.get("ssr_enabled", false))
	view_distance_scale = clampf(float(_graphics_data.get("view_distance_scale", 1.0)), 0.50, 1.25)
	grass_density = clampf(float(_graphics_data.get("grass_density", 1.0)), 0.15, 1.00)
	base_fov = clampf(float(_graphics_data.get("base_fov", 75.0)), 65.0, 100.0)
	show_fps_overlay = bool(_graphics_data.get("show_fps_overlay", false))

	_graphics_data["quality_preset"] = quality_preset
	_graphics_data["render_scale"] = render_scale
	_graphics_data["display_mode"] = display_mode
	_graphics_data["vsync"] = vsync
	_graphics_data["fps_cap"] = fps_cap
	_graphics_data["msaa"] = msaa
	_graphics_data["shadow_quality"] = shadow_quality
	_graphics_data["ssao_enabled"] = ssao_enabled
	_graphics_data["glow_enabled"] = glow_enabled
	_graphics_data["ssr_enabled"] = ssr_enabled
	_graphics_data["view_distance_scale"] = view_distance_scale
	_graphics_data["grass_density"] = grass_density
	_graphics_data["base_fov"] = base_fov
	_graphics_data["show_fps_overlay"] = show_fps_overlay

	master_vol = clampf(float(_audio_data.get("master_vol", 100.0)), 0.0, 100.0)
	sfx_vol = clampf(float(_audio_data.get("sfx_vol", 100.0)), 0.0, 100.0)
	ambience_vol = clampf(float(_audio_data.get("ambience_vol", 85.0)), 0.0, 100.0)
	voice_vol = clampf(float(_audio_data.get("voice_vol", 100.0)), 0.0, 100.0)
	mic_muted = bool(_audio_data.get("mic_muted", false))
	mic_noise_gate_db = clampf(float(_audio_data.get("mic_noise_gate_db", 0.0)), -12.0, 18.0)

	_audio_data["master_vol"] = master_vol
	_audio_data["sfx_vol"] = sfx_vol
	_audio_data["ambience_vol"] = ambience_vol
	_audio_data["voice_vol"] = voice_vol
	_audio_data["mic_muted"] = mic_muted
	_audio_data["mic_noise_gate_db"] = mic_noise_gate_db

	mouse_sensitivity = clampf(float(_controls_data.get("mouse_sensitivity", 1.0)), 0.20, 2.50)
	invert_y = bool(_controls_data.get("invert_y", false))
	toggle_crouch = bool(_controls_data.get("toggle_crouch", false))
	toggle_sprint = bool(_controls_data.get("toggle_sprint", false))

	_controls_data["mouse_sensitivity"] = mouse_sensitivity
	_controls_data["invert_y"] = invert_y
	_controls_data["toggle_crouch"] = toggle_crouch
	_controls_data["toggle_sprint"] = toggle_sprint


func _sanitize_display_mode(mode_str: String) -> String:
	var m: String = mode_str.strip_edges().to_lower()
	if m in ["windowed", "borderless", "fullscreen"]:
		return m
	return "windowed"


func _sanitize_fps_cap(cap_val: int) -> int:
	if ALLOWED_FPS_CAPS.has(cap_val):
		return cap_val
	if cap_val <= 0:
		return 0
	return clampi(cap_val, 30, 240)


func _canonical_action_name(action_name: String) -> String:
	var clean: String = action_name.strip_edges()
	if clean == "reload_weapon":
		return "reload"
	return clean


func _connect_voice_bus_signals() -> void:
	if VoiceRadioBus != null and not VoiceRadioBus.mic_mute_changed.is_connected(_on_voice_bus_mic_mute_changed):
		VoiceRadioBus.mic_mute_changed.connect(_on_voice_bus_mic_mute_changed)


func _on_voice_bus_mic_mute_changed(muted_state: bool) -> void:
	if _syncing_mic_mute:
		return
	if mic_muted == muted_state:
		return
	_syncing_mic_mute = true
	mic_muted = muted_state
	_audio_data["mic_muted"] = muted_state
	save_settings()
	settings_changed.emit("audio", "mic_muted", muted_state)
	_syncing_mic_mute = false


# --- ConfigFile Persistence (`user://settings.cfg`) ---

func load_settings(file_path: String = SETTINGS_FILE_PATH) -> bool:
	_reset_dictionaries_in_memory()
	var cfg: ConfigFile = ConfigFile.new()
	if not FileAccess.file_exists(file_path):
		_apply_all_keybinds_to_input_map()
		save_settings(file_path)
		return true

	var err: Error = cfg.load(file_path)
	if err != OK:
		_apply_all_keybinds_to_input_map()
		return false

	for g_key_v: Variant in DEFAULT_GRAPHICS.keys():
		var g_key: String = String(g_key_v)
		if cfg.has_section_key("graphics", g_key):
			_graphics_data[g_key] = cfg.get_value("graphics", g_key, DEFAULT_GRAPHICS[g_key])

	for a_key_v: Variant in DEFAULT_AUDIO.keys():
		var a_key: String = String(a_key_v)
		if cfg.has_section_key("audio", a_key):
			_audio_data[a_key] = cfg.get_value("audio", a_key, DEFAULT_AUDIO[a_key])

	for c_key_v: Variant in DEFAULT_CONTROLS.keys():
		var c_key: String = String(c_key_v)
		if cfg.has_section_key("controls", c_key):
			_controls_data[c_key] = cfg.get_value("controls", c_key, DEFAULT_CONTROLS[c_key])

	for act: String in REBINDABLE_ACTIONS_ORDER:
		if cfg.has_section_key("keybinds", act):
			var raw_code: String = String(cfg.get_value("keybinds", act, DEFAULT_KEYBIND_CODES[act])).strip_edges()
			if _is_valid_binding_code(raw_code):
				keybinds[act] = raw_code

	_sync_properties_from_dicts()
	_apply_all_keybinds_to_input_map()
	return true


func save_settings(file_path: String = SETTINGS_FILE_PATH) -> bool:
	_sync_properties_from_dicts()
	var cfg: ConfigFile = ConfigFile.new()

	for g_key_v: Variant in _graphics_data.keys():
		var g_key: String = String(g_key_v)
		cfg.set_value("graphics", g_key, _graphics_data[g_key])

	for a_key_v: Variant in _audio_data.keys():
		var a_key: String = String(a_key_v)
		cfg.set_value("audio", a_key, _audio_data[a_key])

	for c_key_v: Variant in _controls_data.keys():
		var c_key: String = String(c_key_v)
		cfg.set_value("controls", c_key, _controls_data[c_key])

	for act: String in REBINDABLE_ACTIONS_ORDER:
		cfg.set_value("keybinds", act, String(keybinds.get(act, DEFAULT_KEYBIND_CODES[act])))

	return cfg.save(file_path) == OK


# --- Generic & Typed Getters / Setters ---

func get_setting(section: String, key: String, default_val: Variant = null) -> Variant:
	var sec: String = section.strip_edges().to_lower()
	if sec == "graphics":
		return _graphics_data.get(key, default_val)
	if sec == "audio":
		return _audio_data.get(key, default_val)
	if sec == "controls":
		return _controls_data.get(key, default_val)
	if sec == "keybinds":
		var canon: String = _canonical_action_name(key)
		return keybinds.get(canon, default_val)
	return default_val


func set_setting(section: String, key: String, value: Variant, save_now: bool = true) -> void:
	var sec: String = section.strip_edges().to_lower()
	if sec == "graphics":
		if key == "quality_preset":
			var preset_str: String = String(value).strip_edges().to_lower()
			if QUALITY_PRESETS.has(preset_str):
				apply_quality_preset(preset_str, save_now)
				return
			_graphics_data["quality_preset"] = "custom"
			_sync_properties_from_dicts()
			if save_now:
				save_settings()
			settings_changed.emit("graphics", "quality_preset", quality_preset)
			return
		if not _graphics_data.has(key):
			return
		_graphics_data[key] = value
		if not _applying_preset and key in [
			"render_scale",
			"msaa",
			"shadow_quality",
			"ssao_enabled",
			"glow_enabled",
			"ssr_enabled",
			"view_distance_scale",
			"grass_density",
		]:
			var matching_preset: String = _detect_matching_quality_preset()
			_graphics_data["quality_preset"] = matching_preset if not matching_preset.is_empty() else "custom"
		_sync_properties_from_dicts()
		if VIEWPORT_GRAPHICS_KEYS.has(key):
			_apply_display_and_viewport_settings(get_tree())
		if SCENE_GRAPHICS_KEYS.has(key):
			var tree: SceneTree = get_tree()
			if tree != null and tree.current_scene != null:
				apply_graphics_to_scene(tree.current_scene)
		if save_now:
			save_settings()
		settings_changed.emit("graphics", key, _graphics_data[key])
		return

	if sec == "audio":
		if not _audio_data.has(key):
			return
		_audio_data[key] = value
		_sync_properties_from_dicts()
		_apply_audio_settings()
		if save_now:
			save_settings()
		settings_changed.emit("audio", key, _audio_data[key])
		return

	if sec == "controls":
		if not _controls_data.has(key):
			return
		_controls_data[key] = value
		_sync_properties_from_dicts()
		if save_now:
			save_settings()
		settings_changed.emit("controls", key, _controls_data[key])
		return

	if sec == "keybinds":
		var canon: String = _canonical_action_name(key)
		rebind_action_code(canon, String(value), save_now)


func _detect_matching_quality_preset() -> String:
	for preset_name_v: Variant in QUALITY_PRESETS.keys():
		var preset_name: String = String(preset_name_v)
		var p_dict: Dictionary = QUALITY_PRESETS[preset_name] as Dictionary
		var all_match: bool = (
			is_equal_approx(float(_graphics_data.get("render_scale", 1.0)), float(p_dict["render_scale"]))
			and int(_graphics_data.get("msaa", 1)) == int(p_dict["msaa"])
			and int(_graphics_data.get("shadow_quality", 2)) == int(p_dict["shadow_quality"])
			and bool(_graphics_data.get("ssao_enabled", true)) == bool(p_dict["ssao_enabled"])
			and bool(_graphics_data.get("glow_enabled", true)) == bool(p_dict["glow_enabled"])
			and bool(_graphics_data.get("ssr_enabled", false)) == bool(p_dict["ssr_enabled"])
			and is_equal_approx(float(_graphics_data.get("view_distance_scale", 1.0)), float(p_dict["view_distance_scale"]))
			and is_equal_approx(float(_graphics_data.get("grass_density", 1.0)), float(p_dict["grass_density"]))
		)
		if all_match:
			return preset_name
	return ""


func apply_quality_preset(preset_id: String, save_now: bool = true) -> bool:
	var clean_id: String = preset_id.strip_edges().to_lower()
	if not QUALITY_PRESETS.has(clean_id):
		return false
	var p_dict: Dictionary = QUALITY_PRESETS[clean_id] as Dictionary
	_applying_preset = true
	_graphics_data["quality_preset"] = clean_id
	for k_v: Variant in p_dict.keys():
		var k: String = String(k_v)
		_graphics_data[k] = p_dict[k]
	_sync_properties_from_dicts()
	_applying_preset = false

	_apply_display_and_viewport_settings(get_tree())
	var tree: SceneTree = get_tree()
	if tree != null and tree.current_scene != null:
		apply_graphics_to_scene(tree.current_scene)
	if save_now:
		save_settings()

	quality_preset_applied.emit(quality_preset)
	settings_changed.emit("graphics", "quality_preset", quality_preset)
	return true


# Typed Graphics Getters & Setters
func get_quality_preset() -> String:
	return quality_preset


func set_quality_preset(val: String) -> void:
	set_setting("graphics", "quality_preset", val)


func get_render_scale() -> float:
	return render_scale


func set_render_scale(val: float) -> void:
	set_setting("graphics", "render_scale", clampf(val, 0.50, 1.00))


func get_display_mode() -> String:
	return display_mode


func set_display_mode(val: String) -> void:
	set_setting("graphics", "display_mode", _sanitize_display_mode(val))


func get_vsync() -> bool:
	return vsync


func set_vsync(val: bool) -> void:
	set_setting("graphics", "vsync", val)


func get_fps_cap() -> int:
	return fps_cap


func set_fps_cap(val: int) -> void:
	set_setting("graphics", "fps_cap", _sanitize_fps_cap(val))


func get_msaa() -> int:
	return msaa


func set_msaa(val: int) -> void:
	set_setting("graphics", "msaa", clampi(val, 0, 2))


func get_shadow_quality() -> int:
	return shadow_quality


func set_shadow_quality(val: int) -> void:
	set_setting("graphics", "shadow_quality", clampi(val, 0, 3))


func get_ssao_enabled() -> bool:
	return ssao_enabled


func set_ssao_enabled(val: bool) -> void:
	set_setting("graphics", "ssao_enabled", val)


func get_glow_enabled() -> bool:
	return glow_enabled


func set_glow_enabled(val: bool) -> void:
	set_setting("graphics", "glow_enabled", val)


func get_ssr_enabled() -> bool:
	return ssr_enabled


func set_ssr_enabled(val: bool) -> void:
	set_setting("graphics", "ssr_enabled", val)


func get_view_distance_scale() -> float:
	return view_distance_scale


func set_view_distance_scale(val: float) -> void:
	set_setting("graphics", "view_distance_scale", clampf(val, 0.50, 1.25))


func get_grass_density() -> float:
	return grass_density


func set_grass_density(val: float) -> void:
	set_setting("graphics", "grass_density", clampf(val, 0.15, 1.00))


func get_base_fov() -> float:
	return base_fov


func set_base_fov(val: float) -> void:
	set_setting("graphics", "base_fov", clampf(val, 65.0, 100.0))


func get_show_fps_overlay() -> bool:
	return show_fps_overlay


func set_show_fps_overlay(val: bool) -> void:
	set_setting("graphics", "show_fps_overlay", val)


# Typed Audio Getters & Setters
func get_master_vol() -> float:
	return master_vol


func set_master_vol(val: float) -> void:
	set_setting("audio", "master_vol", clampf(val, 0.0, 100.0))


func get_sfx_vol() -> float:
	return sfx_vol


func set_sfx_vol(val: float) -> void:
	set_setting("audio", "sfx_vol", clampf(val, 0.0, 100.0))


func get_ambience_vol() -> float:
	return ambience_vol


func set_ambience_vol(val: float) -> void:
	set_setting("audio", "ambience_vol", clampf(val, 0.0, 100.0))


func get_voice_vol() -> float:
	return voice_vol


func set_voice_vol(val: float) -> void:
	set_setting("audio", "voice_vol", clampf(val, 0.0, 100.0))


func get_mic_muted() -> bool:
	return mic_muted


func set_mic_muted(val: bool) -> void:
	set_setting("audio", "mic_muted", val)


func get_mic_noise_gate_db() -> float:
	return mic_noise_gate_db


func set_mic_noise_gate_db(val: float) -> void:
	set_setting("audio", "mic_noise_gate_db", clampf(val, -12.0, 18.0))


# Typed Controls Getters & Setters
func get_mouse_sensitivity() -> float:
	return mouse_sensitivity


func set_mouse_sensitivity(val: float) -> void:
	set_setting("controls", "mouse_sensitivity", clampf(val, 0.20, 2.50))


func get_invert_y() -> bool:
	return invert_y


func set_invert_y(val: bool) -> void:
	set_setting("controls", "invert_y", val)


func get_toggle_crouch() -> bool:
	return toggle_crouch


func set_toggle_crouch(val: bool) -> void:
	set_setting("controls", "toggle_crouch", val)


func get_toggle_sprint() -> bool:
	return toggle_sprint


func set_toggle_sprint(val: bool) -> void:
	set_setting("controls", "toggle_sprint", val)


# --- Live Engine, Audio, Display & Scene Graphics Application ---

func apply_all_settings(tree: SceneTree = null) -> void:
	_sync_properties_from_dicts()
	var resolved_tree: SceneTree = tree if tree != null else get_tree()
	_apply_all_keybinds_to_input_map()
	_apply_audio_settings()
	_apply_display_and_viewport_settings(resolved_tree)
	if resolved_tree != null and resolved_tree.current_scene != null:
		_last_applied_scene_id = resolved_tree.current_scene.get_instance_id()
		apply_graphics_to_scene(resolved_tree.current_scene)


func _apply_audio_settings() -> void:
	var master_lin: float = clampf(master_vol / 100.0, 0.0, 1.0)
	var sfx_lin: float = clampf(sfx_vol / 100.0, 0.0, 1.0)
	var amb_lin: float = clampf(ambience_vol / 100.0, 0.0, 1.0)
	var voice_lin: float = clampf(voice_vol / 100.0, 0.0, 1.0)

	if SfxManager != null:
		SfxManager.set_master_volume_linear(master_lin)
		SfxManager.set_sfx_volume_linear(sfx_lin)
		SfxManager.set_ambience_volume_linear(amb_lin)
	else:
		_set_bus_linear_fallback("Master", master_lin)
		_set_bus_linear_fallback("SFX", sfx_lin)
		_set_bus_linear_fallback("Ambience", amb_lin)

	if VoiceRadioBus != null:
		VoiceRadioBus.set_voice_volume_linear(voice_lin)
		VoiceRadioBus.set_noise_gate_offset_db(mic_noise_gate_db)
		if VoiceRadioBus.is_mic_muted != mic_muted:
			_syncing_mic_mute = true
			VoiceRadioBus.set_mic_muted(mic_muted)
			_syncing_mic_mute = false
	else:
		_set_bus_linear_fallback("VoiceProximity", voice_lin)
		_set_bus_linear_fallback("RadioWalkie", voice_lin)


func _set_bus_linear_fallback(bus_name: String, linear_val: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	if linear_val <= 0.001:
		AudioServer.set_bus_volume_db(idx, -80.0)
		AudioServer.set_bus_mute(idx, true)
	else:
		AudioServer.set_bus_mute(idx, false)
		AudioServer.set_bus_volume_db(idx, linear_to_db(linear_val))


func _apply_display_and_viewport_settings(tree: SceneTree) -> void:
	Engine.max_fps = maxi(fps_cap, 0)
	var is_headless: bool = DisplayServer.get_name() == "headless"

	if not is_headless:
		var vsync_mode: DisplayServer.VSyncMode = (
			DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED
		)
		DisplayServer.window_set_vsync_mode(vsync_mode)

		if display_mode == "fullscreen":
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		elif display_mode == "borderless":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		else:
			if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)

		if shadow_quality <= 0:
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
			RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
		elif shadow_quality == 1:
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW)
			RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
		elif shadow_quality == 2:
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
			RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW)
		else:
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
			RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)

	if tree != null and tree.root != null:
		var vp: Window = tree.root
		vp.scaling_3d_scale = clampf(render_scale, 0.50, 1.00)
		if msaa <= 0:
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		elif msaa == 1:
			vp.msaa_3d = Viewport.MSAA_2X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		else:
			vp.msaa_3d = Viewport.MSAA_4X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED

		if shadow_quality <= 0:
			vp.positional_shadow_atlas_size = 0
		elif shadow_quality == 1:
			vp.positional_shadow_atlas_size = 1024
		elif shadow_quality == 2:
			vp.positional_shadow_atlas_size = 2048
		else:
			vp.positional_shadow_atlas_size = 4096


func apply_graphics_to_scene(root_node: Node = null) -> void:
	var target_root: Node = root_node
	if target_root == null and is_inside_tree() and get_tree() != null:
		target_root = get_tree().current_scene
	if target_root == null or not is_instance_valid(target_root):
		return
	var is_secret_vault: bool = _is_secret_vault_context(target_root)
	_apply_graphics_recursive(target_root, is_secret_vault)


func _is_secret_vault_context(node: Node) -> bool:
	var cur: Node = node
	while cur != null:
		if "map_preset" in cur and String(cur.get("map_preset")) == "secret_vault":
			return true
		if cur.name.to_lower().contains("secretvault") or cur.name.to_lower().contains("secret_vault"):
			return true
		cur = cur.get_parent()
	return false


func _apply_graphics_recursive(node: Node, is_secret_vault: bool) -> void:
	if node == null or not is_instance_valid(node):
		return

	if node is WorldEnvironment:
		var we: WorldEnvironment = node as WorldEnvironment
		if we.environment != null:
			var env: Environment = we.environment
			env.ssao_enabled = ssao_enabled
			env.glow_enabled = glow_enabled
			# Preserve SecretVault SSR=false anti-speckle invariant (#272)
			env.ssr_enabled = false if is_secret_vault else ssr_enabled

	elif node is DirectionalLight3D:
		var dl: DirectionalLight3D = node as DirectionalLight3D
		if shadow_quality <= 0:
			dl.shadow_enabled = false
		else:
			dl.shadow_enabled = true
			if shadow_quality == 1:
				dl.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
				dl.directional_shadow_max_distance = 50.0
			elif shadow_quality == 2:
				dl.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
				dl.directional_shadow_max_distance = 72.0
			else:
				dl.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				dl.directional_shadow_max_distance = 110.0

	elif node is OmniLight3D or node is SpotLight3D:
		var lt: Light3D = node as Light3D
		if not lt.has_meta("base_shadow_enabled"):
			lt.set_meta("base_shadow_enabled", lt.shadow_enabled)
		var orig_shad: bool = bool(lt.get_meta("base_shadow_enabled", false))
		lt.shadow_enabled = false if shadow_quality <= 1 else orig_shad
		var lname_lt: String = lt.name.to_lower()
		var is_player_flashlight: bool = lname_lt.contains("playerflashlight") or lname_lt.contains("fpflashlight")
		if not is_player_flashlight:
			if not lt.has_meta("base_light_fade_begin"):
				var base_begin: float = lt.distance_fade_begin if lt.distance_fade_enabled and lt.distance_fade_begin > 1.0 else 26.0
				var base_len: float = lt.distance_fade_length if lt.distance_fade_enabled and lt.distance_fade_length > 1.0 else 9.0
				lt.set_meta("base_light_fade_begin", base_begin)
				lt.set_meta("base_light_fade_length", base_len)
			var scaled_begin: float = maxf(12.0, float(lt.get_meta("base_light_fade_begin", 26.0)) * view_distance_scale)
			lt.distance_fade_enabled = true
			lt.distance_fade_begin = scaled_begin
			lt.distance_fade_length = maxf(5.0, float(lt.get_meta("base_light_fade_length", 9.0)) * view_distance_scale)
			lt.distance_fade_shadow = maxf(10.0, scaled_begin * 0.70)

	elif node is MultiMeshInstance3D:
		var mmi: MultiMeshInstance3D = node as MultiMeshInstance3D
		var lname: String = mmi.name.to_lower()
		var is_grass: bool = (
			(lname.contains("grass") or mmi.is_in_group("wind_grass") or mmi.has_meta("is_wind_grass"))
			and not lname.contains("starfield")
		)
		if is_grass and mmi.multimesh != null and mmi.multimesh.instance_count > 0:
			mmi.multimesh.visible_instance_count = clampi(
				roundi(float(mmi.multimesh.instance_count) * grass_density),
				1,
				mmi.multimesh.instance_count
			)
		_scale_geometry_visibility_range(mmi)

	elif node is GeometryInstance3D:
		_scale_geometry_visibility_range(node as GeometryInstance3D)

	# Note: ReflectionProbes are intentionally NEVER re-enabled on D3D12 (#256 zero-leak invariant).

	for child: Node in node.get_children():
		_apply_graphics_recursive(child, is_secret_vault)


func _scale_geometry_visibility_range(gi: GeometryInstance3D) -> void:
	if gi == null:
		return
	var base_end: float = 0.0
	if gi.has_meta("base_visibility_range_end"):
		base_end = float(gi.get_meta("base_visibility_range_end"))
	elif gi.visibility_range_end > 0.01:
		base_end = gi.visibility_range_end
		gi.set_meta("base_visibility_range_end", base_end)

	if base_end > 0.01:
		var scaled_end: float = maxf(6.0, base_end * view_distance_scale)
		gi.visibility_range_end = scaled_end
		if gi.material_override is ShaderMaterial:
			gi.visibility_range_end_margin = 0.0
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		else:
			gi.visibility_range_end_margin = clampf(scaled_end * 0.14, 1.0, 6.0)
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


# --- Keybinding Management, Conflict Swap & Vietnamese Key Formatting ---

func get_rebindable_actions() -> Array[String]:
	return REBINDABLE_ACTIONS_ORDER.duplicate()


func get_action_display_name_vi(action_name: String) -> String:
	var canon: String = _canonical_action_name(action_name)
	return String(ACTION_LABELS_VI.get(canon, canon))


func get_action_binding_code(action_name: String) -> String:
	var canon: String = _canonical_action_name(action_name)
	if keybinds.has(canon):
		return String(keybinds[canon])
	return String(DEFAULT_KEYBIND_CODES.get(canon, ""))


func get_action_key_label(action_name: String) -> String:
	var canon: String = _canonical_action_name(action_name)
	if keybinds.has(canon):
		var lbl: String = format_binding_code_label(String(keybinds[canon]))
		if not lbl.is_empty():
			return lbl

	var probe_action: String = canon
	if not InputMap.has_action(probe_action) and canon == "reload" and InputMap.has_action("reload_weapon"):
		probe_action = "reload_weapon"
	if InputMap.has_action(probe_action):
		for ev: InputEvent in InputMap.action_get_events(probe_action):
			var code: String = input_event_to_binding_code(ev)
			if not code.is_empty():
				return format_binding_code_label(code)
	return "?"


func get_action_prompt_bracket(action_name: String) -> String:
	return "[%s]" % get_action_key_label(action_name)


func get_keybind_display_label(action_name: String) -> String:
	return get_action_key_label(action_name)


func get_keybind_label(action_name: String) -> String:
	return get_action_key_label(action_name)


func is_valid_rebind_event(event: InputEvent) -> bool:
	return not input_event_to_binding_code(event).is_empty()


func rebind_action(action_name: String, event: InputEvent, save_now: bool = true) -> bool:
	var res: Dictionary = rebind_action_from_event(action_name, event, save_now)
	return bool(res.get("ok", false))


func rebind_action_detailed(action_name: String, event: InputEvent, save_now: bool = true) -> Dictionary:
	return rebind_action_from_event(action_name, event, save_now)


func format_binding_code_label(code: String) -> String:
	var clean: String = code.strip_edges().to_upper()
	if clean.begins_with("KEY:"):
		var kc_int: int = int(clean.trim_prefix("KEY:"))
		return _format_keycode_vi(kc_int as Key)
	if clean.begins_with("MOUSE:"):
		var mb_int: int = int(clean.trim_prefix("MOUSE:"))
		return _format_mouse_button_vi(mb_int as MouseButton)
	return clean


func _format_keycode_vi(kc: Key) -> String:
	match kc:
		KEY_SHIFT:
			return "Shift"
		KEY_CTRL:
			return "Ctrl"
		KEY_ALT:
			return "Alt"
		KEY_SPACE:
			return "Space"
		KEY_TAB:
			return "Tab"
		KEY_CAPSLOCK:
			return "CapsLock"
		KEY_ENTER, KEY_KP_ENTER:
			return "Enter"
		KEY_BACKSPACE:
			return "Backspace"
		KEY_UP:
			return "Mũi Tên Lên"
		KEY_DOWN:
			return "Mũi Tên Xuống"
		KEY_LEFT:
			return "Mũi Tên Trái"
		KEY_RIGHT:
			return "Mũi Tên Phải"
		_:
			var raw: String = OS.get_keycode_string(kc).strip_edges()
			return raw if not raw.is_empty() else ("Key %d" % int(kc))


func _format_mouse_button_vi(btn: MouseButton) -> String:
	match btn:
		MOUSE_BUTTON_LEFT:
			return "Chuột Trái"
		MOUSE_BUTTON_RIGHT:
			return "Chuột Phải"
		MOUSE_BUTTON_MIDDLE:
			return "Chuột Giữa"
		MOUSE_BUTTON_XBUTTON1:
			return "Chuột Phụ 1"
		MOUSE_BUTTON_XBUTTON2:
			return "Chuột Phụ 2"
		_:
			return "Chuột %d" % int(btn)


func input_event_to_binding_code(event: InputEvent) -> String:
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		var kc: Key = ek.physical_keycode if ek.physical_keycode != KEY_NONE else ek.keycode
		if kc in [KEY_NONE, KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER]:
			return ""
		return "KEY:%d" % int(kc)
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index in [
			MOUSE_BUTTON_LEFT,
			MOUSE_BUTTON_RIGHT,
			MOUSE_BUTTON_MIDDLE,
			MOUSE_BUTTON_XBUTTON1,
			MOUSE_BUTTON_XBUTTON2,
		]:
			return "MOUSE:%d" % int(mb.button_index)
	return ""


func _is_valid_binding_code(code: String) -> bool:
	var clean: String = code.strip_edges().to_upper()
	if clean.begins_with("KEY:"):
		var kc: int = int(clean.trim_prefix("KEY:"))
		return kc > 0 and not (kc in [int(KEY_ESCAPE), int(KEY_ENTER), int(KEY_KP_ENTER)])
	if clean.begins_with("MOUSE:"):
		var mb: int = int(clean.trim_prefix("MOUSE:"))
		return mb in [
			int(MOUSE_BUTTON_LEFT),
			int(MOUSE_BUTTON_RIGHT),
			int(MOUSE_BUTTON_MIDDLE),
			int(MOUSE_BUTTON_XBUTTON1),
			int(MOUSE_BUTTON_XBUTTON2),
		]
	return false


func _binding_code_to_input_event(code: String) -> InputEvent:
	var clean: String = code.strip_edges().to_upper()
	if clean.begins_with("KEY:"):
		var kc_int: int = int(clean.trim_prefix("KEY:"))
		if kc_int <= 0:
			return null
		var ek: InputEventKey = InputEventKey.new()
		ek.physical_keycode = kc_int as Key
		ek.keycode = KEY_NONE
		return ek
	if clean.begins_with("MOUSE:"):
		var mb_int: int = int(clean.trim_prefix("MOUSE:"))
		if mb_int <= 0:
			return null
		var emb: InputEventMouseButton = InputEventMouseButton.new()
		emb.button_index = mb_int as MouseButton
		emb.pressed = true
		return emb
	return null


func find_conflicting_action(binding_code: String, ignore_action: String = "") -> String:
	var clean_code: String = binding_code.strip_edges().to_upper()
	var canon_ignore: String = _canonical_action_name(ignore_action)
	for act: String in REBINDABLE_ACTIONS_ORDER:
		if act == canon_ignore:
			continue
		if String(keybinds.get(act, "")).to_upper() == clean_code:
			return act
	return ""


func rebind_action_from_event(action_name: String, event: InputEvent, save_now: bool = true) -> Dictionary:
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		var kc: Key = ek.physical_keycode if ek.physical_keycode != KEY_NONE else ek.keycode
		if kc == KEY_ESCAPE:
			return {"ok": false, "reason": "reserved_escape"}
		if kc in [KEY_ENTER, KEY_KP_ENTER]:
			return {"ok": false, "reason": "reserved_enter"}
	var code: String = input_event_to_binding_code(event)
	if code.is_empty():
		return {"ok": false, "reason": "unsupported_event"}
	return rebind_action_code(action_name, code, save_now)


func rebind_action_code(action_name: String, new_code: String, save_now: bool = true) -> Dictionary:
	var canon: String = _canonical_action_name(action_name)
	if not REBINDABLE_ACTIONS_ORDER.has(canon):
		return {"ok": false, "reason": "unknown_action"}
	var clean_code: String = new_code.strip_edges().to_upper()
	if not _is_valid_binding_code(clean_code):
		return {"ok": false, "reason": "invalid_code"}

	var old_code: String = String(keybinds.get(canon, DEFAULT_KEYBIND_CODES.get(canon, "")))
	var swapped_with: String = find_conflicting_action(clean_code, canon)

	keybinds[canon] = clean_code
	_apply_single_keybind_to_input_map(canon, clean_code)

	if not swapped_with.is_empty() and not old_code.is_empty():
		keybinds[swapped_with] = old_code
		_apply_single_keybind_to_input_map(swapped_with, old_code)

	if save_now:
		save_settings()

	var new_lbl: String = get_action_key_label(canon)
	keybind_changed.emit(canon, new_lbl, swapped_with)
	settings_changed.emit("keybinds", canon, clean_code)
	if not swapped_with.is_empty():
		var swapped_lbl: String = get_action_key_label(swapped_with)
		keybind_changed.emit(swapped_with, swapped_lbl, canon)
		settings_changed.emit("keybinds", swapped_with, old_code)

	return {
		"ok": true,
		"action": canon,
		"binding_code": clean_code,
		"key_label": new_lbl,
		"swapped_with": swapped_with,
		"swapped_action_vi": get_action_display_name_vi(swapped_with) if not swapped_with.is_empty() else "",
		"swapped_new_label": get_action_key_label(swapped_with) if not swapped_with.is_empty() else "",
	}


func _apply_all_keybinds_to_input_map() -> void:
	for act: String in REBINDABLE_ACTIONS_ORDER:
		var code: String = String(keybinds.get(act, DEFAULT_KEYBIND_CODES[act]))
		_apply_single_keybind_to_input_map(act, code)


func _apply_single_keybind_to_input_map(canon_action: String, code: String) -> void:
	var ev: InputEvent = _binding_code_to_input_event(code)
	if ev == null:
		return
	var targets: Array[String] = [canon_action]
	if canon_action == "reload":
		targets.append("reload_weapon")
	for act_name: String in targets:
		if not InputMap.has_action(act_name):
			InputMap.add_action(act_name, 0.2)
		InputMap.action_erase_events(act_name)
		InputMap.action_add_event(act_name, ev.duplicate() as InputEvent)


# --- Reset Controls & Full Reset ---

func reset_controls_to_defaults(save_now: bool = true) -> void:
	_controls_data = DEFAULT_CONTROLS.duplicate(true)
	keybinds = DEFAULT_KEYBIND_CODES.duplicate(true)
	_sync_properties_from_dicts()
	_apply_all_keybinds_to_input_map()
	if save_now:
		save_settings()
	for c_key_v: Variant in _controls_data.keys():
		var c_key: String = String(c_key_v)
		settings_changed.emit("controls", c_key, _controls_data[c_key])
	for act: String in REBINDABLE_ACTIONS_ORDER:
		var lbl: String = get_action_key_label(act)
		keybind_changed.emit(act, lbl, "")
		settings_changed.emit("keybinds", act, String(keybinds[act]))


func reset_all_to_defaults(save_now: bool = true) -> void:
	_reset_dictionaries_in_memory()
	apply_all_settings(get_tree())
	if save_now:
		save_settings()
	quality_preset_applied.emit(quality_preset)
	settings_changed.emit("graphics", "quality_preset", quality_preset)
	for a_key_v: Variant in _audio_data.keys():
		var a_key: String = String(a_key_v)
		settings_changed.emit("audio", a_key, _audio_data[a_key])
	for c_key_v: Variant in _controls_data.keys():
		var c_key: String = String(c_key_v)
		settings_changed.emit("controls", c_key, _controls_data[c_key])
	for act: String in REBINDABLE_ACTIONS_ORDER:
		keybind_changed.emit(act, get_action_key_label(act), "")
		settings_changed.emit("keybinds", act, String(keybinds[act]))
