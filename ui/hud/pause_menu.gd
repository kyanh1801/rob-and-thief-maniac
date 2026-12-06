class_name PauseMenuUI
extends CanvasLayer

signal pause_toggled(is_open_now: bool)

var is_open: bool = false

@onready var root_control: Control = $RootControl
@onready var panel_card: PanelContainer = $RootControl/CenterContainer/PauseCard
@onready var btn_resume: Button = $RootControl/CenterContainer/PauseCard/VBox/BtnResume
@onready var vol_label: Label = $RootControl/CenterContainer/PauseCard/VBox/VolumeBox/VolLabel
@onready var vol_slider: HSlider = $RootControl/CenterContainer/PauseCard/VBox/VolumeBox/VolSlider
@onready var gate_label: Label = $RootControl/CenterContainer/PauseCard/VBox/MicGateBox/GateLabel
@onready var gate_slider: HSlider = $RootControl/CenterContainer/PauseCard/VBox/MicGateBox/GateSlider
@onready var btn_mic_mute: Button = $RootControl/CenterContainer/PauseCard/VBox/BtnToggleMic
@onready var btn_main_menu: Button = $RootControl/CenterContainer/PauseCard/VBox/BtnMainMenu
@onready var btn_quit: Button = $RootControl/CenterContainer/PauseCard/VBox/BtnSafeQuit


func _ready() -> void:
	add_to_group("pause_menu")
	add_to_group("pause_menu_ui")
	root_control.visible = false
	is_open = false
	_apply_styles()

	btn_resume.pressed.connect(close_pause_menu)
	vol_slider.value_changed.connect(_on_master_volume_changed)
	gate_slider.value_changed.connect(_on_noise_gate_changed)
	btn_mic_mute.pressed.connect(_on_toggle_mic_pressed)
	btn_main_menu.pressed.connect(_on_return_main_menu)
	btn_quit.pressed.connect(_on_safe_quit)
	var vrb: Node = AutoloadBridge.get_autoload(get_tree(), "VoiceRadioBus")
	if vrb != null and vrb.has_signal("mic_mute_changed"):
		vrb.connect("mic_mute_changed", _refresh_mic_button_text)
	_sync_controls_from_audio()


func _apply_styles() -> void:
	UIThemeBuilder.style_panel(panel_card, UIThemeBuilder.BG_DARK, UIThemeBuilder.BORDER_WHITE, 2, 10, 18)
	UIThemeBuilder.style_button(btn_resume, UIThemeBuilder.ACCENT_GREEN, Color(0.10, 0.25, 0.16, 0.96), 16)
	UIThemeBuilder.style_button(btn_mic_mute, UIThemeBuilder.ACCENT_CYAN, Color(0.09, 0.20, 0.28, 0.95), 15)
	UIThemeBuilder.style_button(btn_main_menu, UIThemeBuilder.ACCENT_GOLD, Color(0.24, 0.19, 0.08, 0.95), 15)
	UIThemeBuilder.style_button(btn_quit, UIThemeBuilder.ACCENT_RED, Color(0.28, 0.10, 0.12, 0.95), 15)


func toggle_pause_menu() -> void:
	if is_open:
		close_pause_menu()
	else:
		open_pause_menu()


func open_pause_menu() -> void:
	is_open = true
	root_control.visible = true
	_sync_controls_from_audio()
	AutoloadBridge.play_ui_click(get_tree())
	AutoloadBridge.set_world_labels_visible(get_tree(), false)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause_toggled.emit(true)


func close_pause_menu() -> void:
	is_open = false
	root_control.visible = false
	AutoloadBridge.play_ui_click(get_tree())
	var term_open: bool = _is_terminal_open()
	if not term_open:
		AutoloadBridge.set_world_labels_visible(get_tree(), true)
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	pause_toggled.emit(false)


func _is_terminal_open() -> bool:
	var term: Node = get_tree().get_first_node_in_group("hideout_terminals_ui")
	if term != null and "is_open" in term:
		return bool(term.get("is_open"))
	return false


func _sync_controls_from_audio() -> void:
	var master_idx: int = AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		var db_now: float = AudioServer.get_bus_volume_db(master_idx)
		var lin: float = clampf(db_to_linear(db_now) * 100.0, 0.0, 100.0)
		vol_slider.set_value_no_signal(lin)
		vol_label.text = "🔊 Âm Lượng Tổng: %d%%" % roundi(lin)

	var vrb: Node = AutoloadBridge.get_autoload(get_tree(), "VoiceRadioBus")
	var gate_offset: float = 0.0
	var muted: bool = false
	if vrb != null:
		if "noise_gate_offset_db" in vrb:
			gate_offset = float(vrb.get("noise_gate_offset_db"))
		if "is_mic_muted" in vrb:
			muted = bool(vrb.get("is_mic_muted"))
	gate_slider.set_value_no_signal(gate_offset)
	gate_label.text = "🎙 Lọc Ồn Mic (Noise Gate): %+.0f dB (tăng lên nếu quạt máy ồn)" % gate_offset
	_refresh_mic_button_text(muted)


func _refresh_mic_button_text(muted: bool) -> void:
	if muted:
		btn_mic_mute.text = "🔇 Microphone: ĐANG TẮT (Bấm hoặc [M] để Bật lại)"
		UIThemeBuilder.style_button(btn_mic_mute, UIThemeBuilder.ACCENT_RED, Color(0.26, 0.11, 0.13, 0.95), 15)
	else:
		btn_mic_mute.text = "🎙 Microphone: ĐANG BẬT (Bấm hoặc [M] để Tắt tiếng)"
		UIThemeBuilder.style_button(btn_mic_mute, UIThemeBuilder.ACCENT_CYAN, Color(0.09, 0.20, 0.28, 0.95), 15)


func _on_master_volume_changed(pct: float) -> void:
	var master_idx: int = AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		if pct <= 0.5:
			AudioServer.set_bus_mute(master_idx, true)
		else:
			AudioServer.set_bus_mute(master_idx, false)
			AudioServer.set_bus_volume_db(master_idx, linear_to_db(pct / 100.0))
	vol_label.text = "🔊 Âm Lượng Tổng: %d%%" % roundi(pct)


func _on_noise_gate_changed(offset_db: float) -> void:
	var vrb: Node = AutoloadBridge.get_autoload(get_tree(), "VoiceRadioBus")
	if vrb != null:
		if vrb.has_method("set_noise_gate_offset_db"):
			vrb.call("set_noise_gate_offset_db", offset_db)
		elif "noise_gate_offset_db" in vrb:
			vrb.set("noise_gate_offset_db", offset_db)
	gate_label.text = "🎙 Lọc Ồn Mic (Noise Gate): %+.0f dB (tăng lên nếu quạt máy ồn)" % offset_db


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
	_refresh_mic_button_text(muted)


func _on_return_main_menu() -> void:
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
