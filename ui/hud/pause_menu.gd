class_name PauseMenuUI
extends CanvasLayer

signal pause_toggled(is_open_now: bool)

var is_open: bool = false

@onready var root_control: Control = $RootControl
@onready var panel_card: PanelContainer = $RootControl/CenterContainer/PauseCard
@onready var btn_resume: Button = $RootControl/CenterContainer/PauseCard/VBox/BtnResume
@onready var btn_settings: Button = get_node_or_null("RootControl/CenterContainer/PauseCard/VBox/BtnOpenSettings") as Button
@onready var vol_label: Label = $RootControl/CenterContainer/PauseCard/VBox/VolumeBox/VolLabel
@onready var vol_slider: HSlider = $RootControl/CenterContainer/PauseCard/VBox/VolumeBox/VolSlider
@onready var gate_label: Label = $RootControl/CenterContainer/PauseCard/VBox/MicGateBox/GateLabel
@onready var gate_slider: HSlider = $RootControl/CenterContainer/PauseCard/VBox/MicGateBox/GateSlider
@onready var btn_mic_mute: Button = $RootControl/CenterContainer/PauseCard/VBox/BtnToggleMic
@onready var btn_main_menu: Button = $RootControl/CenterContainer/PauseCard/VBox/BtnMainMenu
@onready var btn_quit: Button = $RootControl/CenterContainer/PauseCard/VBox/BtnSafeQuit

var _settings_ui: Node = null
var _bound_settings_signals: bool = false


func _ready() -> void:
	add_to_group("pause_menu")
	add_to_group("pause_menu_ui")
	root_control.visible = false
	is_open = false
	_apply_styles()

	btn_resume.pressed.connect(close_pause_menu)
	if btn_settings != null:
		btn_settings.pressed.connect(_on_open_settings_pressed)
	vol_slider.value_changed.connect(_on_master_volume_changed)
	gate_slider.value_changed.connect(_on_noise_gate_changed)
	btn_mic_mute.pressed.connect(_on_toggle_mic_pressed)
	btn_main_menu.pressed.connect(_on_return_main_menu)
	btn_quit.pressed.connect(_on_safe_quit)
	var vrb: Node = AutoloadBridge.get_autoload(get_tree(), "VoiceRadioBus")
	if vrb != null and vrb.has_signal("mic_mute_changed"):
		vrb.connect("mic_mute_changed", _refresh_mic_button_text)
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager")
	if sm != null and sm.has_signal("settings_changed"):
		var scb: Callable = Callable(self, "_on_external_settings_changed")
		if not sm.is_connected("settings_changed", scb):
			sm.connect("settings_changed", scb)
	_sync_controls_from_audio()


func _apply_styles() -> void:
	UIThemeBuilder.style_panel(panel_card, UIThemeBuilder.BG_DARK, UIThemeBuilder.BORDER_WHITE, 2, 10, 18)
	UIThemeBuilder.style_button(btn_resume, UIThemeBuilder.ACCENT_GREEN, Color(0.10, 0.25, 0.16, 0.96), 16)
	if btn_settings != null:
		UIThemeBuilder.style_button(btn_settings, UIThemeBuilder.ACCENT_CYAN, Color(0.08, 0.19, 0.29, 0.97), 15)
	UIThemeBuilder.style_slider(vol_slider, UIThemeBuilder.ACCENT_CYAN, Color(0.14, 0.54, 0.80, 0.96))
	UIThemeBuilder.style_slider(gate_slider, UIThemeBuilder.ACCENT_GOLD, Color(0.56, 0.44, 0.14, 0.96))
	UIThemeBuilder.style_button(btn_mic_mute, UIThemeBuilder.ACCENT_CYAN, Color(0.09, 0.20, 0.28, 0.95), 15)
	UIThemeBuilder.style_button(btn_main_menu, UIThemeBuilder.ACCENT_GOLD, Color(0.24, 0.19, 0.08, 0.95), 15)
	UIThemeBuilder.style_button(btn_quit, UIThemeBuilder.ACCENT_RED, Color(0.28, 0.10, 0.12, 0.95), 15)


func _on_external_settings_changed(section: String, _key: String, _val: Variant) -> void:
	if section == "audio" or section == "controls" or section == "keybinds" or section == "all":
		_sync_controls_from_audio()


func toggle_pause_menu() -> void:
	if is_settings_open():
		if is_settings_capturing_keybind():
			cancel_settings_keybind_capture()
			return
		close_settings_menu()
		return
	if is_open:
		close_pause_menu()
	else:
		open_pause_menu()


func open_pause_menu() -> void:
	is_open = true
	root_control.visible = true
	panel_card.visible = not is_settings_open()
	_sync_controls_from_audio()
	AutoloadBridge.play_ui_click(get_tree())
	AutoloadBridge.set_world_labels_visible(get_tree(), false)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause_toggled.emit(true)


func close_pause_menu() -> void:
	if is_settings_open():
		close_settings_menu()
	is_open = false
	panel_card.visible = true
	root_control.visible = false
	AutoloadBridge.play_ui_click(get_tree())
	if not _is_other_blocking_modal_open():
		AutoloadBridge.set_world_labels_visible(get_tree(), true)
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	pause_toggled.emit(false)


func _on_open_settings_pressed() -> void:
	open_settings_menu()


func _ensure_settings_ui() -> Node:
	if _settings_ui != null and is_instance_valid(_settings_ui):
		return _settings_ui
	_bound_settings_signals = false
	if get_tree() != null:
		var existing: Node = get_tree().get_first_node_in_group("settings_ui")
		if existing != null and is_instance_valid(existing):
			_settings_ui = existing
			_bind_settings_ui_signals(_settings_ui)
			return _settings_ui

	var inst: Node = null
	var scene_path: String = "res://ui/shared/settings_ui.tscn"
	var script_path: String = "res://ui/shared/settings_ui.gd"
	if ResourceLoader.exists(scene_path):
		var ps: PackedScene = load(scene_path) as PackedScene
		if ps != null:
			inst = ps.instantiate()
	if inst == null and ResourceLoader.exists(script_path):
		var scr: GDScript = load(script_path) as GDScript
		if scr != null:
			var obj: Variant = scr.new()
			if obj is Node:
				inst = obj as Node
	if inst == null:
		return null

	_settings_ui = inst
	if not _settings_ui.is_in_group("settings_ui"):
		_settings_ui.add_to_group("settings_ui")
	if _settings_ui is CanvasLayer:
		var cl: CanvasLayer = _settings_ui as CanvasLayer
		cl.layer = maxi(cl.layer, layer + 8)
		add_child(cl)
	elif _settings_ui is Control:
		var ctrl: Control = _settings_ui as Control
		ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
		root_control.add_child(ctrl)
	else:
		add_child(_settings_ui)
	_bind_settings_ui_signals(_settings_ui)
	return _settings_ui


func _bind_settings_ui_signals(s_node: Node) -> void:
	if s_node == null or _bound_settings_signals:
		return
	_bound_settings_signals = true
	for sig_name: String in ["settings_closed", "closed"]:
		if s_node.has_signal(sig_name):
			var cb: Callable = Callable(self, "_on_settings_ui_closed")
			if not s_node.is_connected(sig_name, cb):
				s_node.connect(sig_name, cb)
	if s_node is CanvasItem:
		var ci: CanvasItem = s_node as CanvasItem
		var vcb: Callable = Callable(self, "_on_settings_ui_visibility_changed")
		if not ci.visibility_changed.is_connected(vcb):
			ci.visibility_changed.connect(vcb)


func _on_settings_ui_visibility_changed() -> void:
	if not is_settings_open():
		_on_settings_ui_closed()


func _on_settings_ui_closed() -> void:
	if is_open:
		root_control.visible = true
		panel_card.visible = true
		_sync_controls_from_audio()
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func open_settings_menu() -> Node:
	if not is_open:
		open_pause_menu()
	var s_ui: Node = _ensure_settings_ui()
	if s_ui == null:
		return null
	AutoloadBridge.play_ui_click(get_tree())
	panel_card.visible = false
	if s_ui.has_method("open_settings"):
		s_ui.call("open_settings")
	elif s_ui.has_method("open_menu"):
		s_ui.call("open_menu")
	elif s_ui.has_method("open"):
		s_ui.call("open")
	elif s_ui.has_method("show_settings"):
		s_ui.call("show_settings")
	else:
		if "is_open" in s_ui:
			s_ui.set("is_open", true)
		if s_ui is CanvasLayer:
			(s_ui as CanvasLayer).visible = true
		elif s_ui is CanvasItem:
			(s_ui as CanvasItem).visible = true
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return s_ui


func close_settings_menu() -> bool:
	var s_ui: Node = _settings_ui
	if (s_ui == null or not is_instance_valid(s_ui)) and get_tree() != null:
		s_ui = get_tree().get_first_node_in_group("settings_ui")
	if s_ui == null or not is_settings_open():
		_on_settings_ui_closed()
		return false
	if s_ui.has_method("close_settings"):
		s_ui.call("close_settings")
	elif s_ui.has_method("close_menu"):
		s_ui.call("close_menu")
	elif s_ui.has_method("close"):
		s_ui.call("close")
	elif s_ui.has_method("hide_settings"):
		s_ui.call("hide_settings")
	else:
		if "is_open" in s_ui:
			s_ui.set("is_open", false)
		if s_ui is CanvasLayer:
			(s_ui as CanvasLayer).visible = false
		elif s_ui is CanvasItem:
			(s_ui as CanvasItem).visible = false
	_on_settings_ui_closed()
	return true


func is_settings_open() -> bool:
	var s_ui: Node = _settings_ui
	if (s_ui == null or not is_instance_valid(s_ui)) and get_tree() != null:
		s_ui = get_tree().get_first_node_in_group("settings_ui")
	if s_ui == null or not is_instance_valid(s_ui):
		return false
	if "is_open" in s_ui:
		return bool(s_ui.get("is_open"))
	if s_ui is CanvasLayer:
		var cl: CanvasLayer = s_ui as CanvasLayer
		if not cl.visible:
			return false
		var rc: Node = cl.get_node_or_null("RootControl")
		if rc is CanvasItem:
			return (rc as CanvasItem).visible
		return true
	if s_ui is CanvasItem:
		return (s_ui as CanvasItem).visible
	return false


func is_settings_capturing_keybind() -> bool:
	var s_ui: Node = _settings_ui
	if (s_ui == null or not is_instance_valid(s_ui)) and get_tree() != null:
		s_ui = get_tree().get_first_node_in_group("settings_ui")
	if s_ui == null or not is_instance_valid(s_ui):
		return false
	for fn_name: String in ["is_rebinding", "is_capturing_keybind", "is_waiting_for_key", "is_listening_for_key"]:
		if s_ui.has_method(fn_name):
			return bool(s_ui.call(fn_name))
	for prop_b: String in ["is_rebinding", "is_waiting_for_key", "waiting_for_key", "_is_rebinding"]:
		if prop_b in s_ui and typeof(s_ui.get(prop_b)) == TYPE_BOOL:
			return bool(s_ui.get(prop_b))
	for prop_s: String in ["_rebinding_action", "rebinding_action", "_waiting_rebind_action", "_listening_action", "awaiting_action"]:
		if prop_s in s_ui and not str(s_ui.get(prop_s)).is_empty():
			return true
	return false


func cancel_settings_keybind_capture() -> bool:
	var s_ui: Node = _settings_ui
	if (s_ui == null or not is_instance_valid(s_ui)) and get_tree() != null:
		s_ui = get_tree().get_first_node_in_group("settings_ui")
	if s_ui == null or not is_instance_valid(s_ui):
		return false
	for fn_name: String in ["cancel_rebind", "cancel_keybind_capture", "_cancel_rebind"]:
		if s_ui.has_method(fn_name):
			s_ui.call(fn_name)
			return true
	return false


func _is_terminal_open() -> bool:
	var term: Node = get_tree().get_first_node_in_group("hideout_terminals_ui")
	if term != null and "is_open" in term:
		return bool(term.get("is_open"))
	return false


func _is_other_blocking_modal_open() -> bool:
	if _is_terminal_open() or is_settings_open():
		return true
	if get_tree() == null:
		return false
	for grp: String in ["minigame_overlay_host", "night_summary_ui"]:
		var n: Node = get_tree().get_first_node_in_group(grp)
		if n != null and "is_open" in n and bool(n.get("is_open")):
			return true
	var hud_n: Node = get_tree().get_first_node_in_group("hud")
	if hud_n != null and "_chat_open" in hud_n and bool(hud_n.get("_chat_open")):
		return true
	return false


func _sync_controls_from_audio() -> void:
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager")
	var master_idx: int = AudioServer.get_bus_index("Master")
	var lin: float = 100.0
	if master_idx >= 0 and AudioServer.is_bus_mute(master_idx):
		lin = 0.0
	elif sm != null and "master_vol" in sm:
		lin = clampf(float(sm.get("master_vol")), 0.0, 100.0)
	elif master_idx >= 0:
		var db_now: float = AudioServer.get_bus_volume_db(master_idx)
		lin = clampf(db_to_linear(db_now) * 100.0, 0.0, 100.0)
	vol_slider.set_value_no_signal(lin)
	vol_label.text = "Âm Lượng Tổng: %d%%" % roundi(lin)

	var vrb: Node = AutoloadBridge.get_autoload(get_tree(), "VoiceRadioBus")
	var gate_offset: float = 0.0
	var muted: bool = false
	if sm != null and "mic_noise_gate_db" in sm:
		gate_offset = float(sm.get("mic_noise_gate_db"))
	if vrb != null:
		if "noise_gate_offset_db" in vrb and sm == null:
			gate_offset = float(vrb.get("noise_gate_offset_db"))
		if "is_mic_muted" in vrb:
			muted = bool(vrb.get("is_mic_muted"))
	elif sm != null and "mic_muted" in sm:
		muted = bool(sm.get("mic_muted"))
	gate_slider.set_value_no_signal(gate_offset)
	gate_label.text = "Lọc Ồn Mic (Noise Gate): %+.0f dB (tăng lên nếu quạt máy ồn)" % gate_offset
	_refresh_mic_button_text(muted)


func _get_mic_hotkey_tag() -> String:
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager")
	if sm != null and sm.has_method("get_action_key_label"):
		var lbl: String = str(sm.call("get_action_key_label", "toggle_mic_mute")).strip_edges()
		if not lbl.is_empty() and lbl != "?":
			return lbl.trim_prefix("[").trim_suffix("]")
	if InputMap.has_action("toggle_mic_mute"):
		for ev: InputEvent in InputMap.action_get_events("toggle_mic_mute"):
			if ev is InputEventKey:
				var kev: InputEventKey = ev as InputEventKey
				var kc: Key = kev.physical_keycode if kev.physical_keycode != KEY_NONE else kev.keycode
				if kc != KEY_NONE:
					var ks: String = OS.get_keycode_string(kc).strip_edges().to_upper()
					if not ks.is_empty():
						return ks
	return "M"


func _refresh_mic_button_text(muted: bool) -> void:
	var m_tag: String = _get_mic_hotkey_tag()
	if muted:
		btn_mic_mute.text = "Microphone: ĐANG TẮT (Bấm hoặc [%s] để Bật lại)" % m_tag
		UIThemeBuilder.style_button(btn_mic_mute, UIThemeBuilder.ACCENT_RED, Color(0.26, 0.11, 0.13, 0.95), 15)
	else:
		btn_mic_mute.text = "Microphone: ĐANG BẬT (Bấm hoặc [%s] để Tắt tiếng)" % m_tag
		UIThemeBuilder.style_button(btn_mic_mute, UIThemeBuilder.ACCENT_CYAN, Color(0.09, 0.20, 0.28, 0.95), 15)


func _on_master_volume_changed(pct: float) -> void:
	var master_idx: int = AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		if pct <= 0.5:
			AudioServer.set_bus_mute(master_idx, true)
		else:
			AudioServer.set_bus_mute(master_idx, false)
			AudioServer.set_bus_volume_db(master_idx, linear_to_db(pct / 100.0))
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager")
	if sm != null:
		if sm.has_method("set_setting"):
			sm.call("set_setting", "audio", "master_vol", pct)
		elif "master_vol" in sm:
			sm.set("master_vol", pct)
	vol_label.text = "Âm Lượng Tổng: %d%%" % roundi(pct)


func _on_noise_gate_changed(offset_db: float) -> void:
	var vrb: Node = AutoloadBridge.get_autoload(get_tree(), "VoiceRadioBus")
	if vrb != null:
		if vrb.has_method("set_noise_gate_offset_db"):
			vrb.call("set_noise_gate_offset_db", offset_db)
		elif "noise_gate_offset_db" in vrb:
			vrb.set("noise_gate_offset_db", offset_db)
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager")
	if sm != null:
		if sm.has_method("set_setting"):
			sm.call("set_setting", "audio", "mic_noise_gate_db", offset_db)
		elif "mic_noise_gate_db" in sm:
			sm.set("mic_noise_gate_db", offset_db)
	gate_label.text = "Lọc Ồn Mic (Noise Gate): %+.0f dB (tăng lên nếu quạt máy ồn)" % offset_db


func _on_toggle_mic_pressed() -> void:
	AutoloadBridge.play_ui_click(get_tree())
	var vrb: Node = AutoloadBridge.get_autoload(get_tree(), "VoiceRadioBus")
	var muted: bool = false
	if vrb != null:
		if vrb.has_method("toggle_mic_mute"):
			var res: Variant = vrb.call("toggle_mic_mute")
			if typeof(res) == TYPE_BOOL:
				muted = bool(res)
			elif "is_mic_muted" in vrb:
				muted = bool(vrb.get("is_mic_muted"))
		elif "is_mic_muted" in vrb:
			muted = not bool(vrb.get("is_mic_muted"))
			vrb.set("is_mic_muted", muted)
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager")
	if sm != null:
		if sm.has_method("set_setting"):
			sm.call("set_setting", "audio", "mic_muted", muted)
		elif "mic_muted" in sm:
			sm.set("mic_muted", muted)
	_refresh_mic_button_text(muted)


func _on_return_main_menu() -> void:
	if is_settings_open():
		close_settings_menu()
	is_open = false
	root_control.visible = false
	AutoloadBridge.play_ui_click(get_tree())
	AutoloadBridge.set_world_labels_visible(get_tree(), true)
	var nm: Node = AutoloadBridge.get_autoload(get_tree(), "NetworkManager")
	if nm != null and nm.has_method("disconnect_network"):
		nm.call("disconnect_network")
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if ResourceLoader.exists("res://ui/main_menu/main_menu.tscn"):
		get_tree().change_scene_to_file("res://ui/main_menu/main_menu.tscn")


func _on_safe_quit() -> void:
	AutoloadBridge.safe_quit_game(get_tree())
