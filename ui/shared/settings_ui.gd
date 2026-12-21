class_name SettingsUI
extends CanvasLayer

## Sleek Dark-Glass 3-Tab Settings Overlay (`res://ui/shared/settings_ui.tscn`)
## Accessible from both MainMenuUI and in-game PauseMenuUI (`process_mode = PROCESS_MODE_ALWAYS`).
## Wave S2 Polish:
## - Custom dark-glass cyan/gold HSlider tracks & grabbers, dynamic CheckButton switches ("Đang Bật"/"Đang Tắt"),
##   styled slim VScrollBars, and 2-column compact grids so all 3 tabs fit cleanly at 1280x720.
## - Chrome/nav/action LMB click exemption during keybind capture (never hijacks [ESC] Đóng / Tabs / Reset!).
## - Zero per-frame StyleBoxFlat allocations in Tab 2 live Mic Test meter.

signal settings_closed()

const PRESET_IDS: Array[String] = ["low", "medium", "high", "ultra"]
const PRESET_NAMES_VI: Array[String] = [
	"Thấp (Tối Ưu iGPU)",
	"Trung Bình (Cân Bằng)",
	"Cao (Khuyên Dùng)",
	"Tối Đa (Ultra)",
]
const DISPLAY_MODE_IDS: Array[String] = ["windowed", "borderless", "fullscreen"]
const DISPLAY_MODE_NAMES_VI: Array[String] = [
	"Cửa Sổ (Windowed)",
	"Không Viền (Borderless)",
	"Toàn Màn Hình (Fullscreen)",
]
const FPS_CAP_VALUES: Array[int] = [0, 30, 60, 90, 120]
const FPS_CAP_NAMES_VI: Array[String] = [
	"Không Giới Hạn",
	"30 FPS",
	"60 FPS",
	"90 FPS",
	"120 FPS",
]
const VIEW_DIST_VALUES: Array[float] = [0.60, 0.85, 1.00]
const VIEW_DIST_NAMES_VI: Array[String] = [
	"Gần - 60% (Tăng FPS)",
	"Tiêu Chuẩn - 85%",
	"Xa - 100% (Mặc Định)",
]
const GRASS_DENSITY_VALUES: Array[float] = [0.35, 0.70, 1.00]
const GRASS_DENSITY_NAMES_VI: Array[String] = [
	"Thưa - 35% (Tăng FPS)",
	"Vừa - 70%",
	"Dày - 100% (Mặc Định)",
]

var is_open: bool = false
var current_tab: int = 0
var rebinding_action: String = ""
var _rebind_started_msec: int = 0
var _syncing_ui: bool = false

@onready var root_control: Control = $RootControl
@onready var settings_card: PanelContainer = $RootControl/CenterContainer/SettingsCard

var _preset_badge_label: Label = null
var _tab_buttons: Array[Button] = []
var _tab_pages: Array[ScrollContainer] = []
var _feedback_label: Label = null
var _btn_reset_all: Button = null
var _btn_apply: Button = null
var _btn_close: Button = null

# Graphics controls
var _opt_preset: OptionButton = null
var _opt_display_mode: OptionButton = null
var _slider_render_scale: HSlider = null
var _lbl_render_scale: Label = null
var _opt_fps_cap: OptionButton = null
var _chk_vsync: CheckButton = null
var _opt_msaa: OptionButton = null
var _opt_shadows: OptionButton = null
var _chk_ssao: CheckButton = null
var _chk_glow: CheckButton = null
var _chk_ssr: CheckButton = null
var _opt_view_dist: OptionButton = null
var _opt_grass_density: OptionButton = null
var _slider_fov: HSlider = null
var _lbl_fov: Label = null
var _chk_fps_overlay: CheckButton = null

# Audio controls & cached zero-allocation Mic Meter styles
var _slider_master_vol: HSlider = null
var _lbl_master_vol: Label = null
var _slider_sfx_vol: HSlider = null
var _lbl_sfx_vol: Label = null
var _slider_ambience_vol: HSlider = null
var _lbl_ambience_vol: Label = null
var _slider_voice_vol: HSlider = null
var _lbl_voice_vol: Label = null
var _btn_mic_mute: Button = null
var _slider_mic_gate: HSlider = null
var _lbl_mic_gate: Label = null
var _bar_mic_test: ProgressBar = null
var _lbl_mic_test_status: Label = null
var _mic_bar_bg_sb: StyleBoxFlat = null
var _mic_bar_fill_green: StyleBoxFlat = null
var _mic_bar_fill_red: StyleBoxFlat = null
var _mic_bar_fill_muted: StyleBoxFlat = null
var _last_mic_visual_state: int = -1
var _last_mic_status_text: String = ""

# Controls & Keybinds
var _slider_mouse_sens: HSlider = null
var _lbl_mouse_sens: Label = null
var _chk_invert_y: CheckButton = null
var _opt_crouch_mode: OptionButton = null
var _opt_sprint_mode: OptionButton = null
var _btn_reset_controls: Button = null
var _keybind_buttons: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("settings_ui")
	_build_ui_tree()
	_connect_manager_signals()
	visible = false
	if root_control != null:
		root_control.visible = false
	is_open = false


func _process(_delta: float) -> void:
	if not is_open:
		return
	if current_tab == 1:
		_update_live_mic_meter()


func _point_hits_control(ctrl: Control, global_pt: Vector2, pad: float = 2.0) -> bool:
	if ctrl == null or not is_instance_valid(ctrl) or not ctrl.is_visible_in_tree():
		return false
	return ctrl.get_global_rect().grow(pad).has_point(global_pt)


func _should_passthrough_mouse_click_during_rebind(mb: InputEventMouseButton) -> bool:
	var pt: Vector2 = mb.global_position
	# Clicking outside the settings card cancels capture instead of binding LMB/RMB
	if settings_card != null and settings_card.is_visible_in_tree():
		if not settings_card.get_global_rect().has_point(pt):
			return true

	if mb.button_index != MOUSE_BUTTON_LEFT:
		return false

	# Never hijack left-click on chrome, navigation tabs, reset/apply/close buttons, scrollbars, or OTHER keybind buttons!
	for nav_ctrl: Control in [_btn_close, _btn_apply, _btn_reset_all, _btn_reset_controls]:
		if _point_hits_control(nav_ctrl, pt):
			return true
	for tbtn: Button in _tab_buttons:
		if _point_hits_control(tbtn, pt):
			return true
	for sc: ScrollContainer in _tab_pages:
		if sc != null and sc.is_visible_in_tree():
			var vbar: VScrollBar = sc.get_v_scroll_bar()
			if _point_hits_control(vbar, pt, 5.0):
				return true
	for act_k_v: Variant in _keybind_buttons.keys():
		var act_k: String = String(act_k_v)
		if act_k == rebinding_action:
			continue
		var other_btn: Button = _keybind_buttons[act_k] as Button
		if _point_hits_control(other_btn, pt):
			return true
	return false


func _input(event: InputEvent) -> void:
	if not is_open:
		return

	if not rebinding_action.is_empty():
		if event is InputEventKey:
			var ek: InputEventKey = event as InputEventKey
			if not ek.pressed or ek.echo:
				return
			var kc: Key = ek.physical_keycode if ek.physical_keycode != KEY_NONE else ek.keycode
			if kc == KEY_ESCAPE:
				cancel_rebind()
				_set_feedback("Đã hủy thao tác đổi phím.", UIThemeBuilder.TEXT_SECONDARY)
				if get_viewport() != null:
					get_viewport().set_input_as_handled()
				return
			_commit_rebind_event(ek)
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
			return

		if event is InputEventMouseButton:
			var mb: InputEventMouseButton = event as InputEventMouseButton
			if not mb.pressed:
				return
			if _should_passthrough_mouse_click_during_rebind(mb):
				cancel_rebind()
				_set_feedback("Đã hủy thao tác đổi phím.", UIThemeBuilder.TEXT_SECONDARY)
				# Let Godot's normal GUI event dispatch process the click on [ESC] Đóng / Tab / Reset!
				return
			if Time.get_ticks_msec() - _rebind_started_msec < 90:
				return
			if mb.button_index in [
				MOUSE_BUTTON_LEFT,
				MOUSE_BUTTON_RIGHT,
				MOUSE_BUTTON_MIDDLE,
				MOUSE_BUTTON_XBUTTON1,
				MOUSE_BUTTON_XBUTTON2,
			]:
				_commit_rebind_event(mb)
				if get_viewport() != null:
					get_viewport().set_input_as_handled()
				return
		return

	if event is InputEventKey:
		var ek_close: InputEventKey = event as InputEventKey
		if ek_close.pressed and not ek_close.echo:
			var kc_close: Key = (
				ek_close.physical_keycode if ek_close.physical_keycode != KEY_NONE else ek_close.keycode
			)
			if kc_close == KEY_ESCAPE:
				close_settings()
				if get_viewport() != null:
					get_viewport().set_input_as_handled()


# --- Public Open / Close / Rebind Query API ---

func open_settings(tab_idx: int = 0) -> void:
	cancel_rebind()
	is_open = true
	visible = true
	if root_control != null:
		root_control.visible = true
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_last_mic_visual_state = -1
	_last_mic_status_text = ""
	_sync_all_controls_from_manager()
	select_tab(clampi(tab_idx, 0, 2))
	_set_feedback("Mọi thay đổi được áp dụng trực tiếp và lưu tự động.", UIThemeBuilder.TEXT_SECONDARY)


func open(tab_idx: int = 0) -> void:
	open_settings(tab_idx)


func open_menu(tab_idx: int = 0) -> void:
	open_settings(tab_idx)


func close_settings() -> void:
	if not is_open and not visible:
		return
	cancel_rebind()
	var sm: Node = _get_settings_manager()
	if sm != null and sm.has_method("save_settings"):
		sm.call("save_settings")
	is_open = false
	if root_control != null:
		root_control.visible = false
	visible = false
	AutoloadBridge.play_ui_click(get_tree())
	settings_closed.emit()


func close() -> void:
	close_settings()


func close_menu() -> void:
	close_settings()


func is_rebinding() -> bool:
	return not rebinding_action.is_empty()


func is_capturing_keybind() -> bool:
	return not rebinding_action.is_empty()


func cancel_rebind() -> void:
	if rebinding_action.is_empty():
		return
	rebinding_action = ""
	_refresh_keybind_button_labels()


func cancel_keybind_capture() -> void:
	cancel_rebind()


func select_tab(tab_idx: int) -> void:
	cancel_rebind()
	current_tab = clampi(tab_idx, 0, 2)
	for i: int in range(_tab_pages.size()):
		_tab_pages[i].visible = (i == current_tab)
	for i: int in range(_tab_buttons.size()):
		var active: bool = (i == current_tab)
		var accent: Color = UIThemeBuilder.ACCENT_GOLD if active else UIThemeBuilder.BORDER_MUTED
		var bg: Color = Color(0.16, 0.22, 0.34, 0.98) if active else Color(0.08, 0.11, 0.16, 0.90)
		UIThemeBuilder.style_button(_tab_buttons[i], accent, bg, 14)
	if current_tab == 1:
		_last_mic_visual_state = -1
		_update_live_mic_meter()


# --- UI Construction (Zero Emojis, Zero Default Grey Controls, Crisp 1280x720 Fit) ---

func _build_ui_tree() -> void:
	if settings_card == null:
		return
	for ch: Node in settings_card.get_children():
		ch.queue_free()

	UIThemeBuilder.style_panel(settings_card, UIThemeBuilder.BG_DARK, UIThemeBuilder.BORDER_WHITE, 2, 10, 14)

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.name = "RootVBox"
	root_vbox.add_theme_constant_override("separation", 8)
	settings_card.add_child(root_vbox)

	# Header
	var header_row: HBoxContainer = HBoxContainer.new()
	header_row.name = "HeaderRow"
	header_row.add_theme_constant_override("separation", 12)
	root_vbox.add_child(header_row)

	var title_lbl: Label = Label.new()
	title_lbl.name = "TitleLabel"
	title_lbl.text = "CÀI ĐẶT HỆ THỐNG & HIỆU NĂNG"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GOLD)
	header_row.add_child(title_lbl)

	_preset_badge_label = Label.new()
	_preset_badge_label.name = "PresetBadgeLabel"
	_preset_badge_label.text = "Cấu hình: CAO"
	_preset_badge_label.add_theme_font_size_override("font_size", 14)
	_preset_badge_label.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_CYAN)
	header_row.add_child(_preset_badge_label)

	# Tab buttons row
	var tab_row: HBoxContainer = HBoxContainer.new()
	tab_row.name = "TabButtonsRow"
	tab_row.add_theme_constant_override("separation", 10)
	root_vbox.add_child(tab_row)

	var tab_titles: Array[String] = [
		"1. ĐỒ HỌA & HIỆU NĂNG",
		"2. ÂM THANH & MIC",
		"3. ĐIỀU KHIỂN & PHÍM BẤM",
	]
	_tab_buttons.clear()
	for i: int in range(tab_titles.size()):
		var tbtn: Button = Button.new()
		tbtn.name = "BtnTab_%d" % i
		tbtn.text = tab_titles[i]
		tbtn.custom_minimum_size = Vector2(0.0, 38.0)
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tab_i: int = i
		tbtn.pressed.connect(func() -> void:
			AutoloadBridge.play_ui_click(get_tree())
			select_tab(tab_i)
		)
		tab_row.add_child(tbtn)
		_tab_buttons.append(tbtn)

	# Body Card hosting the 3 tab ScrollContainers directly
	var body_card: PanelContainer = PanelContainer.new()
	body_card.name = "TabBodyCard"
	body_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UIThemeBuilder.style_panel(body_card, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 8, 10)
	root_vbox.add_child(body_card)

	_tab_pages.clear()
	var page_graphics: ScrollContainer = _create_tab_scroll(body_card, "GraphicsScroll")
	var page_audio: ScrollContainer = _create_tab_scroll(body_card, "AudioScroll")
	var page_controls: ScrollContainer = _create_tab_scroll(body_card, "ControlsScroll")
	_tab_pages.append(page_graphics)
	_tab_pages.append(page_audio)
	_tab_pages.append(page_controls)

	_build_graphics_tab(page_graphics.get_node("ContentVBox") as VBoxContainer)
	_build_audio_tab(page_audio.get_node("ContentVBox") as VBoxContainer)
	_build_controls_tab(page_controls.get_node("ContentVBox") as VBoxContainer)

	# Footer row
	var footer_row: HBoxContainer = HBoxContainer.new()
	footer_row.name = "FooterRow"
	footer_row.add_theme_constant_override("separation", 10)
	root_vbox.add_child(footer_row)

	_feedback_label = Label.new()
	_feedback_label.name = "FeedbackLabel"
	_feedback_label.text = "Sẵn sàng tinh chỉnh cấu hình."
	_feedback_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback_label.add_theme_font_size_override("font_size", 13)
	_feedback_label.add_theme_color_override("font_color", UIThemeBuilder.TEXT_SECONDARY)
	footer_row.add_child(_feedback_label)

	_btn_reset_all = Button.new()
	_btn_reset_all.name = "BtnResetDefaults"
	_btn_reset_all.text = "Khôi Phục Mặc Định"
	_btn_reset_all.custom_minimum_size = Vector2(180.0, 38.0)
	UIThemeBuilder.style_button(_btn_reset_all, UIThemeBuilder.ACCENT_RED, Color(0.26, 0.10, 0.12, 0.95), 13)
	_btn_reset_all.pressed.connect(_on_reset_all_pressed)
	footer_row.add_child(_btn_reset_all)

	_btn_apply = Button.new()
	_btn_apply.name = "BtnApply"
	_btn_apply.text = "Áp Dụng & Lưu"
	_btn_apply.custom_minimum_size = Vector2(148.0, 38.0)
	UIThemeBuilder.style_button(_btn_apply, UIThemeBuilder.ACCENT_GREEN, Color(0.10, 0.25, 0.16, 0.96), 13)
	_btn_apply.pressed.connect(_on_apply_pressed)
	footer_row.add_child(_btn_apply)

	_btn_close = Button.new()
	_btn_close.name = "BtnClose"
	_btn_close.text = "[ESC] Đóng"
	_btn_close.custom_minimum_size = Vector2(128.0, 38.0)
	UIThemeBuilder.style_button(_btn_close, UIThemeBuilder.ACCENT_CYAN, Color(0.09, 0.19, 0.28, 0.96), 13)
	_btn_close.pressed.connect(close_settings)
	footer_row.add_child(_btn_close)


func _create_tab_scroll(parent: Control, node_name: String) -> ScrollContainer:
	var sc: ScrollContainer = ScrollContainer.new()
	sc.name = node_name
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(sc)
	UIThemeBuilder.style_scrollbar(sc, UIThemeBuilder.ACCENT_CYAN)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.name = "ContentVBox"
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 6)
	sc.add_child(vbox)
	return sc


func _add_section_header(parent: VBoxContainer, title_text: String) -> void:
	var lbl: Label = Label.new()
	lbl.text = title_text
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GOLD)
	parent.add_child(lbl)


func _make_setting_row(parent: Control, row_name: String, label_text: String) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.name = row_name
	row.custom_minimum_size = Vector2(0.0, 31.0)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)

	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", UIThemeBuilder.TEXT_PRIMARY)
	row.add_child(lbl)

	if parent is GridContainer:
		var cell: PanelContainer = PanelContainer.new()
		cell.name = "Card_" + row_name
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UIThemeBuilder.style_panel(cell, Color(0.06, 0.09, 0.15, 0.94), UIThemeBuilder.BORDER_MUTED, 1, 6, 6)
		cell.add_child(row)
		parent.add_child(cell)
	else:
		parent.add_child(row)
	return row


func _style_option_button(opt: OptionButton, min_w: float = 196.0) -> void:
	opt.custom_minimum_size = Vector2(min_w, 30.0)
	UIThemeBuilder.style_button(opt, UIThemeBuilder.BORDER_MUTED, Color(0.10, 0.14, 0.22, 0.96), 12)


func _make_styled_check_button(
	node_name: String,
	cb: Callable,
	on_text: String = "Đang Bật",
	off_text: String = "Đang Tắt"
) -> CheckButton:
	var chk: CheckButton = CheckButton.new()
	chk.name = node_name
	chk.custom_minimum_size = Vector2(138.0, 30.0)
	UIThemeBuilder.style_check_button(chk, false, on_text, off_text, 12)
	chk.toggled.connect(cb)
	return chk


func _build_graphics_tab(vbox: VBoxContainer) -> void:
	_add_section_header(vbox, "CẤU HÌNH HIỂN THỊ, ÁNH SÁNG & TỐI ƯU KHUNG HÌNH (FPS)")

	var g_grid: GridContainer = GridContainer.new()
	g_grid.name = "GraphicsGrid"
	g_grid.columns = 2
	g_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g_grid.add_theme_constant_override("h_separation", 12)
	g_grid.add_theme_constant_override("v_separation", 6)
	vbox.add_child(g_grid)

	var r_preset: HBoxContainer = _make_setting_row(g_grid, "RowQualityPreset", "Mức Đồ Họa (Preset):")
	_opt_preset = OptionButton.new()
	_opt_preset.name = "OptQualityPreset"
	for p_vi: String in PRESET_NAMES_VI:
		_opt_preset.add_item(p_vi)
	_opt_preset.add_item("Tùy Chỉnh (Custom)")
	_style_option_button(_opt_preset)
	_opt_preset.item_selected.connect(_on_preset_selected)
	r_preset.add_child(_opt_preset)

	var r_disp: HBoxContainer = _make_setting_row(g_grid, "RowDisplayMode", "Chế Độ Màn Hình:")
	_opt_display_mode = OptionButton.new()
	_opt_display_mode.name = "OptDisplayMode"
	for d_vi: String in DISPLAY_MODE_NAMES_VI:
		_opt_display_mode.add_item(d_vi)
	_style_option_button(_opt_display_mode)
	_opt_display_mode.item_selected.connect(_on_display_mode_selected)
	r_disp.add_child(_opt_display_mode)

	var r_scale: HBoxContainer = _make_setting_row(g_grid, "RowRenderScale", "Độ Phân Giải 3D (Scale):")
	_slider_render_scale = HSlider.new()
	_slider_render_scale.name = "SliderRenderScale"
	_slider_render_scale.min_value = 50.0
	_slider_render_scale.max_value = 100.0
	_slider_render_scale.step = 5.0
	_slider_render_scale.custom_minimum_size = Vector2(138.0, 24.0)
	UIThemeBuilder.style_slider(_slider_render_scale, UIThemeBuilder.ACCENT_CYAN)
	_slider_render_scale.value_changed.connect(_on_render_scale_changed)
	r_scale.add_child(_slider_render_scale)
	_lbl_render_scale = _make_value_readout_label(r_scale, "90%", 52.0)

	var r_fps: HBoxContainer = _make_setting_row(g_grid, "RowFpsCap", "Giới Hạn FPS:")
	_opt_fps_cap = OptionButton.new()
	_opt_fps_cap.name = "OptFpsCap"
	for f_vi: String in FPS_CAP_NAMES_VI:
		_opt_fps_cap.add_item(f_vi)
	_style_option_button(_opt_fps_cap)
	_opt_fps_cap.item_selected.connect(_on_fps_cap_selected)
	r_fps.add_child(_opt_fps_cap)

	var r_vsync: HBoxContainer = _make_setting_row(g_grid, "RowVsync", "Đồng Bộ Dọc (V-Sync):")
	_chk_vsync = _make_styled_check_button("ChkVsync", _on_vsync_toggled)
	r_vsync.add_child(_chk_vsync)

	var r_msaa: HBoxContainer = _make_setting_row(g_grid, "RowMsaa", "Khử Răng Cưa (AA / MSAA):")
	_opt_msaa = OptionButton.new()
	_opt_msaa.name = "OptMsaa"
	_opt_msaa.add_item("FXAA Nhẹ (Tối Ưu FPS)")
	_opt_msaa.add_item("2x MSAA")
	_opt_msaa.add_item("4x MSAA (Sắc Nét)")
	_style_option_button(_opt_msaa)
	_opt_msaa.item_selected.connect(_on_msaa_selected)
	r_msaa.add_child(_opt_msaa)

	var r_shadow: HBoxContainer = _make_setting_row(g_grid, "RowShadows", "Chất Lượng Đổ Bóng:")
	_opt_shadows = OptionButton.new()
	_opt_shadows.name = "OptShadowQuality"
	_opt_shadows.add_item("Tắt Bóng (Tăng Mạnh FPS)")
	_opt_shadows.add_item("Thấp (50m / 1024)")
	_opt_shadows.add_item("Cao (72m / 2048)")
	_opt_shadows.add_item("Tối Đa (110m / 4096)")
	_style_option_button(_opt_shadows)
	_opt_shadows.item_selected.connect(_on_shadow_quality_selected)
	r_shadow.add_child(_opt_shadows)

	var r_ssao: HBoxContainer = _make_setting_row(g_grid, "RowSsao", "Đổ Bóng Góc Khuất (SSAO):")
	_chk_ssao = _make_styled_check_button("ChkSsao", _on_ssao_toggled)
	r_ssao.add_child(_chk_ssao)

	var r_glow: HBoxContainer = _make_setting_row(g_grid, "RowGlow", "Ánh Đèn Phát Sáng (Glow):")
	_chk_glow = _make_styled_check_button("ChkGlow", _on_glow_toggled)
	r_glow.add_child(_chk_glow)

	var r_ssr: HBoxContainer = _make_setting_row(g_grid, "RowSsr", "Phản Chiếu Mặt Đường (SSR):")
	_chk_ssr = _make_styled_check_button("ChkSsr", _on_ssr_toggled)
	r_ssr.add_child(_chk_ssr)

	var r_vdist: HBoxContainer = _make_setting_row(g_grid, "RowViewDist", "Tầm Nhìn Chi Tiết Vật Thể:")
	_opt_view_dist = OptionButton.new()
	_opt_view_dist.name = "OptViewDistance"
	for vd_vi: String in VIEW_DIST_NAMES_VI:
		_opt_view_dist.add_item(vd_vi)
	_style_option_button(_opt_view_dist)
	_opt_view_dist.item_selected.connect(_on_view_dist_selected)
	r_vdist.add_child(_opt_view_dist)

	var r_grass: HBoxContainer = _make_setting_row(g_grid, "RowGrassDensity", "Mật Độ Cỏ Gió Ngoài Trời:")
	_opt_grass_density = OptionButton.new()
	_opt_grass_density.name = "OptGrassDensity"
	for gd_vi: String in GRASS_DENSITY_NAMES_VI:
		_opt_grass_density.add_item(gd_vi)
	_style_option_button(_opt_grass_density)
	_opt_grass_density.item_selected.connect(_on_grass_density_selected)
	r_grass.add_child(_opt_grass_density)

	var r_fov: HBoxContainer = _make_setting_row(g_grid, "RowBaseFov", "Góc Nhìn Camera (FOV):")
	_slider_fov = HSlider.new()
	_slider_fov.name = "SliderBaseFov"
	_slider_fov.min_value = 65.0
	_slider_fov.max_value = 100.0
	_slider_fov.step = 1.0
	_slider_fov.custom_minimum_size = Vector2(138.0, 24.0)
	UIThemeBuilder.style_slider(_slider_fov, UIThemeBuilder.ACCENT_CYAN)
	_slider_fov.value_changed.connect(_on_fov_changed)
	r_fov.add_child(_slider_fov)
	_lbl_fov = _make_value_readout_label(r_fov, "75 độ", 52.0)

	var r_fps_ov: HBoxContainer = _make_setting_row(g_grid, "RowFpsOverlay", "Hiện Bộ Đếm FPS & ms HUD:")
	_chk_fps_overlay = _make_styled_check_button("ChkShowFpsOverlay", _on_fps_overlay_toggled, "Đang Hiện", "Đang Ẩn")
	r_fps_ov.add_child(_chk_fps_overlay)


func _build_audio_tab(vbox: VBoxContainer) -> void:
	_add_section_header(vbox, "ÂM LƯỢNG KÊNH ÂM THANH")

	var r_master: HBoxContainer = _make_setting_row(vbox, "RowMasterVol", "Âm Lượng Tổng (Master Volume):")
	_slider_master_vol = _make_percent_slider("SliderMasterVol", _on_master_vol_changed)
	r_master.add_child(_slider_master_vol)
	_lbl_master_vol = _make_value_readout_label(r_master, "100%")

	var r_sfx: HBoxContainer = _make_setting_row(vbox, "RowSfxVol", "Âm Lượng Hiệu Ứng (SFX Volume):")
	_slider_sfx_vol = _make_percent_slider("SliderSfxVol", _on_sfx_vol_changed)
	r_sfx.add_child(_slider_sfx_vol)
	_lbl_sfx_vol = _make_value_readout_label(r_sfx, "100%")

	var r_amb: HBoxContainer = _make_setting_row(vbox, "RowAmbienceVol", "Âm Lượng Không Gian Đêm (Ambience Volume):")
	_slider_ambience_vol = _make_percent_slider("SliderAmbienceVol", _on_ambience_vol_changed)
	r_amb.add_child(_slider_ambience_vol)
	_lbl_ambience_vol = _make_value_readout_label(r_amb, "85%")

	var r_voice: HBoxContainer = _make_setting_row(vbox, "RowVoiceVol", "Âm Lượng Giọng Nói & Bộ Đàm Co-op (Voice Volume):")
	_slider_voice_vol = _make_percent_slider("SliderVoiceVol", _on_voice_vol_changed)
	r_voice.add_child(_slider_voice_vol)
	_lbl_voice_vol = _make_value_readout_label(r_voice, "100%")

	var sep: HSeparator = HSeparator.new()
	vbox.add_child(sep)
	_add_section_header(vbox, "MICROPHONE THỰC TẾ & KIỂM TRA TIẾNG ỒN LỘ VỊ TRÍ")

	var r_mute: HBoxContainer = _make_setting_row(vbox, "RowMicMute", "Trạng Thái Thu Âm Micro:")
	_btn_mic_mute = Button.new()
	_btn_mic_mute.name = "BtnMicMuteToggle"
	_btn_mic_mute.custom_minimum_size = Vector2(245.0, 32.0)
	_btn_mic_mute.pressed.connect(_on_mic_mute_button_pressed)
	r_mute.add_child(_btn_mic_mute)

	var r_gate: HBoxContainer = _make_setting_row(vbox, "RowMicGate", "Ngưỡng Lọc Tạp Âm Micro (Noise Gate Offset):")
	_slider_mic_gate = HSlider.new()
	_slider_mic_gate.name = "SliderMicNoiseGate"
	_slider_mic_gate.min_value = -12.0
	_slider_mic_gate.max_value = 18.0
	_slider_mic_gate.step = 1.0
	_slider_mic_gate.custom_minimum_size = Vector2(210.0, 24.0)
	UIThemeBuilder.style_slider(_slider_mic_gate, UIThemeBuilder.ACCENT_GOLD, Color(0.56, 0.42, 0.12, 0.96))
	_slider_mic_gate.value_changed.connect(_on_mic_gate_changed)
	r_gate.add_child(_slider_mic_gate)
	_lbl_mic_gate = _make_value_readout_label(r_gate, "+0 dB", 82.0)

	var mic_card: PanelContainer = PanelContainer.new()
	mic_card.name = "MicLiveTestCard"
	UIThemeBuilder.style_panel(mic_card, Color(0.05, 0.08, 0.13, 0.96), UIThemeBuilder.BORDER_MUTED, 1, 8, 10)
	vbox.add_child(mic_card)

	var mic_v: VBoxContainer = VBoxContainer.new()
	mic_v.add_theme_constant_override("separation", 6)
	mic_card.add_child(mic_v)

	var mic_hdr: Label = Label.new()
	mic_hdr.text = "THANH KIỂM TRA ĐỘ ỒN MICRO TRỰC TIẾP (NÓI THỬ ĐỂ CÂN CHỈNH):"
	mic_hdr.add_theme_font_size_override("font_size", 13)
	mic_hdr.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_CYAN)
	mic_v.add_child(mic_hdr)

	_mic_bar_bg_sb = UIThemeBuilder.make_panel_style(Color(0.04, 0.05, 0.08, 0.92), UIThemeBuilder.BORDER_MUTED, 1, 4, 2)
	_mic_bar_fill_green = StyleBoxFlat.new()
	_mic_bar_fill_green.bg_color = UIThemeBuilder.ACCENT_GREEN
	_mic_bar_fill_green.set_corner_radius_all(3)
	_mic_bar_fill_red = StyleBoxFlat.new()
	_mic_bar_fill_red.bg_color = UIThemeBuilder.ACCENT_RED
	_mic_bar_fill_red.set_corner_radius_all(3)
	_mic_bar_fill_muted = StyleBoxFlat.new()
	_mic_bar_fill_muted.bg_color = UIThemeBuilder.BORDER_MUTED
	_mic_bar_fill_muted.set_corner_radius_all(3)

	_bar_mic_test = ProgressBar.new()
	_bar_mic_test.name = "MicTestMeterBar"
	_bar_mic_test.min_value = 0.0
	_bar_mic_test.max_value = 100.0
	_bar_mic_test.value = 0.0
	_bar_mic_test.show_percentage = false
	_bar_mic_test.custom_minimum_size = Vector2(0.0, 18.0)
	_bar_mic_test.add_theme_stylebox_override("background", _mic_bar_bg_sb)
	_bar_mic_test.add_theme_stylebox_override("fill", _mic_bar_fill_green)
	mic_v.add_child(_bar_mic_test)

	_lbl_mic_test_status = Label.new()
	_lbl_mic_test_status.name = "MicTestStatusLabel"
	_lbl_mic_test_status.text = "Mức thu: -80.0 dB  |  Ngưỡng an toàn: -26.0 dB  |  TRẠNG THÁI: YÊN TĨNH"
	_lbl_mic_test_status.add_theme_font_size_override("font_size", 12)
	_lbl_mic_test_status.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GREEN)
	mic_v.add_child(_lbl_mic_test_status)


func _build_controls_tab(vbox: VBoxContainer) -> void:
	var c_grid: GridContainer = GridContainer.new()
	c_grid.name = "ControlsFeelGrid"
	c_grid.columns = 2
	c_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c_grid.add_theme_constant_override("h_separation", 12)
	c_grid.add_theme_constant_override("v_separation", 5)
	vbox.add_child(c_grid)

	var r_sens: HBoxContainer = _make_setting_row(c_grid, "RowMouseSens", "Độ Nhạy Chuột:")
	_slider_mouse_sens = HSlider.new()
	_slider_mouse_sens.name = "SliderMouseSensitivity"
	_slider_mouse_sens.min_value = 0.20
	_slider_mouse_sens.max_value = 2.50
	_slider_mouse_sens.step = 0.05
	_slider_mouse_sens.custom_minimum_size = Vector2(142.0, 24.0)
	UIThemeBuilder.style_slider(_slider_mouse_sens, UIThemeBuilder.ACCENT_CYAN)
	_slider_mouse_sens.value_changed.connect(_on_mouse_sens_changed)
	r_sens.add_child(_slider_mouse_sens)
	_lbl_mouse_sens = _make_value_readout_label(r_sens, "1.00x", 54.0)

	var r_inv: HBoxContainer = _make_setting_row(c_grid, "RowInvertY", "Đảo Trục Nhìn Dọc (Y):")
	_chk_invert_y = _make_styled_check_button("ChkInvertY", _on_invert_y_toggled)
	r_inv.add_child(_chk_invert_y)

	var r_crouch: HBoxContainer = _make_setting_row(c_grid, "RowCrouchMode", "Kiểu Ngồi Lén Lút:")
	_opt_crouch_mode = OptionButton.new()
	_opt_crouch_mode.name = "OptCrouchMode"
	_opt_crouch_mode.add_item("Nhấn Giữ (Hold)")
	_opt_crouch_mode.add_item("Bấm Chuyển (Toggle)")
	_style_option_button(_opt_crouch_mode, 186.0)
	_opt_crouch_mode.item_selected.connect(_on_crouch_mode_selected)
	r_crouch.add_child(_opt_crouch_mode)

	var r_sprint: HBoxContainer = _make_setting_row(c_grid, "RowSprintMode", "Kiểu Chạy Nước Rút:")
	_opt_sprint_mode = OptionButton.new()
	_opt_sprint_mode.name = "OptSprintMode"
	_opt_sprint_mode.add_item("Nhấn Giữ (Hold)")
	_opt_sprint_mode.add_item("Bấm Chuyển (Toggle)")
	_style_option_button(_opt_sprint_mode, 186.0)
	_opt_sprint_mode.item_selected.connect(_on_sprint_mode_selected)
	r_sprint.add_child(_opt_sprint_mode)

	var kb_hdr_row: HBoxContainer = HBoxContainer.new()
	kb_hdr_row.add_theme_constant_override("separation", 10)
	vbox.add_child(kb_hdr_row)

	var kb_hdr_lbl: Label = Label.new()
	kb_hdr_lbl.text = "BẢNG GÁN PHÍM TÙY CHỈNH (BẤM Ô PHÍM ĐỂ ĐỔI — NHẤN [ESC] ĐỂ HỦY)"
	kb_hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kb_hdr_lbl.add_theme_font_size_override("font_size", 13)
	kb_hdr_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GOLD)
	kb_hdr_row.add_child(kb_hdr_lbl)

	_btn_reset_controls = Button.new()
	_btn_reset_controls.name = "BtnResetKeybinds"
	_btn_reset_controls.text = "Đặt Lại Phím Mặc Định"
	_btn_reset_controls.custom_minimum_size = Vector2(188.0, 28.0)
	UIThemeBuilder.style_button(_btn_reset_controls, UIThemeBuilder.ACCENT_GOLD, Color(0.22, 0.17, 0.08, 0.95), 12)
	_btn_reset_controls.pressed.connect(_on_reset_controls_pressed)
	kb_hdr_row.add_child(_btn_reset_controls)

	_keybind_buttons.clear()
	var sm: Node = _get_settings_manager()
	var actions: Array[String] = [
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
	if sm != null and sm.has_method("get_rebindable_actions"):
		var from_sm: Variant = sm.call("get_rebindable_actions")
		if from_sm is Array and not (from_sm as Array).is_empty():
			actions.clear()
			for a_v: Variant in (from_sm as Array):
				actions.append(String(a_v))

	var grid: GridContainer = GridContainer.new()
	grid.name = "KeybindsGrid"
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 4)
	vbox.add_child(grid)

	for act: String in actions:
		var cell_card: PanelContainer = PanelContainer.new()
		cell_card.name = "KeyRow_%s" % act
		cell_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UIThemeBuilder.style_panel(cell_card, Color(0.06, 0.09, 0.14, 0.94), UIThemeBuilder.BORDER_MUTED, 1, 5, 5)
		grid.add_child(cell_card)

		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		cell_card.add_child(row)

		var act_vi: String = act
		if sm != null and sm.has_method("get_action_display_name_vi"):
			act_vi = String(sm.call("get_action_display_name_vi", act))

		var name_lbl: Label = Label.new()
		name_lbl.text = act_vi
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.add_theme_font_size_override("font_size", 12)
		name_lbl.add_theme_color_override("font_color", UIThemeBuilder.TEXT_PRIMARY)
		row.add_child(name_lbl)

		var bind_btn: Button = Button.new()
		bind_btn.name = "BtnBind_%s" % act
		bind_btn.custom_minimum_size = Vector2(144.0, 26.0)
		var captured_act: String = act
		bind_btn.pressed.connect(func() -> void: _begin_rebind_for_action(captured_act))
		row.add_child(bind_btn)
		_keybind_buttons[act] = bind_btn

	_refresh_keybind_button_labels()


func _make_percent_slider(node_name: String, cb: Callable) -> HSlider:
	var sl: HSlider = HSlider.new()
	sl.name = node_name
	sl.min_value = 0.0
	sl.max_value = 100.0
	sl.step = 1.0
	sl.custom_minimum_size = Vector2(210.0, 24.0)
	UIThemeBuilder.style_slider(sl, UIThemeBuilder.ACCENT_CYAN)
	sl.value_changed.connect(cb)
	return sl


func _make_value_readout_label(parent: HBoxContainer, init_text: String, min_w: float = 74.0) -> Label:
	var lbl: Label = Label.new()
	lbl.text = init_text
	lbl.custom_minimum_size = Vector2(min_w, 0.0)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_CYAN)
	parent.add_child(lbl)
	return lbl


# --- Sync From SettingsManager ---

func _get_settings_manager() -> Node:
	return AutoloadBridge.get_autoload(get_tree(), "SettingsManager")


func _connect_manager_signals() -> void:
	var sm: Node = _get_settings_manager()
	if sm == null:
		return
	if sm.has_signal("settings_changed"):
		var cb: Callable = Callable(self, "_on_manager_settings_changed")
		if not sm.is_connected("settings_changed", cb):
			sm.connect("settings_changed", cb)
	if sm.has_signal("keybind_changed"):
		var kcb: Callable = Callable(self, "_on_manager_keybind_changed")
		if not sm.is_connected("keybind_changed", kcb):
			sm.connect("keybind_changed", kcb)


func _on_manager_settings_changed(_section: String, _key: String, _val: Variant) -> void:
	if is_open and not _syncing_ui:
		_sync_all_controls_from_manager()


func _on_manager_keybind_changed(_act: String, _lbl: String, _swapped: String) -> void:
	if is_open:
		_refresh_keybind_button_labels()


func _refresh_preset_selector_and_badge(sm: Node) -> void:
	if sm == null:
		return
	var preset: String = String(sm.get("quality_preset")).to_lower()
	var preset_idx: int = PRESET_IDS.find(preset)
	if _opt_preset != null:
		_opt_preset.selected = preset_idx if preset_idx >= 0 else PRESET_IDS.size()
	if _preset_badge_label != null:
		var badge_names: Dictionary = {
			"low": "THẤP (TỐI ƯU iGPU)",
			"medium": "TRUNG BÌNH",
			"high": "CAO",
			"ultra": "TỐI ĐA (ULTRA)",
			"custom": "TÙY CHỈNH",
		}
		var is_custom: bool = (preset_idx < 0)
		_preset_badge_label.text = "Cấu hình: %s" % String(badge_names.get(preset, "TÙY CHỈNH"))
		_preset_badge_label.add_theme_color_override(
			"font_color",
			UIThemeBuilder.ACCENT_GOLD if is_custom else UIThemeBuilder.ACCENT_CYAN
		)


func _sync_all_controls_from_manager() -> void:
	var sm: Node = _get_settings_manager()
	if sm == null:
		return
	_syncing_ui = true

	_refresh_preset_selector_and_badge(sm)

	var dmode: String = String(sm.get("display_mode")).to_lower()
	var d_idx: int = DISPLAY_MODE_IDS.find(dmode)
	if _opt_display_mode != null:
		_opt_display_mode.selected = maxi(d_idx, 0)

	var rscale_pct: float = roundf(float(sm.get("render_scale")) * 100.0)
	if _slider_render_scale != null:
		_slider_render_scale.set_value_no_signal(rscale_pct)
	if _lbl_render_scale != null:
		_lbl_render_scale.text = "%d%%" % roundi(rscale_pct)

	var fcap: int = int(sm.get("fps_cap"))
	var f_idx: int = FPS_CAP_VALUES.find(fcap)
	if _opt_fps_cap != null:
		_opt_fps_cap.selected = maxi(f_idx, 0)

	var vs_on: bool = bool(sm.get("vsync"))
	if _chk_vsync != null:
		_chk_vsync.set_pressed_no_signal(vs_on)
		UIThemeBuilder.refresh_check_button_state(_chk_vsync, vs_on, "Đang Bật", "Đang Tắt", 12)

	if _opt_msaa != null:
		_opt_msaa.selected = clampi(int(sm.get("msaa")), 0, 2)
	if _opt_shadows != null:
		_opt_shadows.selected = clampi(int(sm.get("shadow_quality")), 0, 3)

	var ssao_on: bool = bool(sm.get("ssao_enabled"))
	if _chk_ssao != null:
		_chk_ssao.set_pressed_no_signal(ssao_on)
		UIThemeBuilder.refresh_check_button_state(_chk_ssao, ssao_on, "Đang Bật", "Đang Tắt", 12)

	var glow_on: bool = bool(sm.get("glow_enabled"))
	if _chk_glow != null:
		_chk_glow.set_pressed_no_signal(glow_on)
		UIThemeBuilder.refresh_check_button_state(_chk_glow, glow_on, "Đang Bật", "Đang Tắt", 12)

	var ssr_on: bool = bool(sm.get("ssr_enabled"))
	if _chk_ssr != null:
		_chk_ssr.set_pressed_no_signal(ssr_on)
		UIThemeBuilder.refresh_check_button_state(_chk_ssr, ssr_on, "Đang Bật", "Đang Tắt", 12)

	var vdist: float = float(sm.get("view_distance_scale"))
	if _opt_view_dist != null:
		_opt_view_dist.selected = _nearest_float_option_index(VIEW_DIST_VALUES, vdist)

	var gden: float = float(sm.get("grass_density"))
	if _opt_grass_density != null:
		_opt_grass_density.selected = _nearest_float_option_index(GRASS_DENSITY_VALUES, gden)

	var fov_val: float = float(sm.get("base_fov"))
	if _slider_fov != null:
		_slider_fov.set_value_no_signal(fov_val)
	if _lbl_fov != null:
		_lbl_fov.text = "%d độ" % roundi(fov_val)

	var fps_ov_on: bool = bool(sm.get("show_fps_overlay"))
	if _chk_fps_overlay != null:
		_chk_fps_overlay.set_pressed_no_signal(fps_ov_on)
		UIThemeBuilder.refresh_check_button_state(_chk_fps_overlay, fps_ov_on, "Đang Hiện", "Đang Ẩn", 12)

	# Audio
	var m_vol: float = float(sm.get("master_vol"))
	var s_vol: float = float(sm.get("sfx_vol"))
	var a_vol: float = float(sm.get("ambience_vol"))
	var v_vol: float = float(sm.get("voice_vol"))
	if _slider_master_vol != null:
		_slider_master_vol.set_value_no_signal(m_vol)
	if _lbl_master_vol != null:
		_lbl_master_vol.text = "%d%%" % roundi(m_vol)
	if _slider_sfx_vol != null:
		_slider_sfx_vol.set_value_no_signal(s_vol)
	if _lbl_sfx_vol != null:
		_lbl_sfx_vol.text = "%d%%" % roundi(s_vol)
	if _slider_ambience_vol != null:
		_slider_ambience_vol.set_value_no_signal(a_vol)
	if _lbl_ambience_vol != null:
		_lbl_ambience_vol.text = "%d%%" % roundi(a_vol)
	if _slider_voice_vol != null:
		_slider_voice_vol.set_value_no_signal(v_vol)
	if _lbl_voice_vol != null:
		_lbl_voice_vol.text = "%d%%" % roundi(v_vol)

	_refresh_mic_mute_button(bool(sm.get("mic_muted")))

	var gate_db: float = float(sm.get("mic_noise_gate_db"))
	if _slider_mic_gate != null:
		_slider_mic_gate.set_value_no_signal(gate_db)
	if _lbl_mic_gate != null:
		_lbl_mic_gate.text = "%+d dB" % roundi(gate_db)

	# Controls
	var sens_val: float = float(sm.get("mouse_sensitivity"))
	if _slider_mouse_sens != null:
		_slider_mouse_sens.set_value_no_signal(sens_val)
	if _lbl_mouse_sens != null:
		_lbl_mouse_sens.text = "%.2fx" % sens_val

	var inv_on: bool = bool(sm.get("invert_y"))
	if _chk_invert_y != null:
		_chk_invert_y.set_pressed_no_signal(inv_on)
		UIThemeBuilder.refresh_check_button_state(_chk_invert_y, inv_on, "Đang Bật", "Đang Tắt", 12)

	if _opt_crouch_mode != null:
		_opt_crouch_mode.selected = 1 if bool(sm.get("toggle_crouch")) else 0
	if _opt_sprint_mode != null:
		_opt_sprint_mode.selected = 1 if bool(sm.get("toggle_sprint")) else 0

	_refresh_keybind_button_labels()
	_syncing_ui = false


func _nearest_float_option_index(options: Array[float], target: float) -> int:
	var best_idx: int = 0
	var best_diff: float = 999.0
	for i: int in range(options.size()):
		var d: float = absf(options[i] - target)
		if d < best_diff:
			best_diff = d
			best_idx = i
	return best_idx


func _refresh_mic_mute_button(muted: bool) -> void:
	if _btn_mic_mute == null:
		return
	if muted:
		_btn_mic_mute.text = "MICRO: ĐANG TẮT (MUTE)"
		UIThemeBuilder.style_button(_btn_mic_mute, UIThemeBuilder.ACCENT_RED, Color(0.28, 0.10, 0.12, 0.96), 13)
	else:
		_btn_mic_mute.text = "MICRO: ĐANG BẬT"
		UIThemeBuilder.style_button(_btn_mic_mute, UIThemeBuilder.ACCENT_GREEN, Color(0.10, 0.25, 0.16, 0.96), 13)


func _refresh_keybind_button_labels() -> void:
	var sm: Node = _get_settings_manager()
	for act_v: Variant in _keybind_buttons.keys():
		var act: String = String(act_v)
		var btn: Button = _keybind_buttons[act] as Button
		if btn == null:
			continue
		if rebinding_action == act:
			btn.text = "NHẤN PHÍM... [ESC]"
			UIThemeBuilder.style_button(btn, UIThemeBuilder.ACCENT_GOLD, Color(0.32, 0.24, 0.08, 0.98), 11)
		else:
			var key_lbl: String = "?"
			if sm != null and sm.has_method("get_action_key_label"):
				key_lbl = String(sm.call("get_action_key_label", act))
			btn.text = "[%s]" % key_lbl
			UIThemeBuilder.style_button(btn, UIThemeBuilder.ACCENT_CYAN, Color(0.09, 0.15, 0.24, 0.95), 12)


func _update_live_mic_meter() -> void:
	if _bar_mic_test == null or _lbl_mic_test_status == null:
		return
	var vrb: Node = AutoloadBridge.get_autoload(get_tree(), "VoiceRadioBus")
	if vrb == null:
		return
	var muted: bool = bool(vrb.get("is_mic_muted"))
	var db_val: float = float(vrb.get("current_mic_db"))
	var norm_val: float = clampf(float(vrb.get("current_mic_normalized")), 0.0, 1.0)
	var loud: bool = bool(vrb.get("is_speaking_loudly"))
	var thresh_db: float = -26.0
	if vrb.has_method("get_effective_whisper_threshold_db"):
		thresh_db = float(vrb.call("get_effective_whisper_threshold_db"))

	_bar_mic_test.value = 0.0 if muted else roundf(norm_val * 100.0)

	# Zero per-frame StyleBoxFlat allocations: only swap pre-built fill stylebox when state transitions!
	var next_state: int = 0 if muted else (2 if loud else 1)
	if next_state != _last_mic_visual_state:
		_last_mic_visual_state = next_state
		if next_state == 0:
			_bar_mic_test.add_theme_stylebox_override("fill", _mic_bar_fill_muted)
			_lbl_mic_test_status.add_theme_color_override("font_color", UIThemeBuilder.TEXT_SECONDARY)
		elif next_state == 2:
			_bar_mic_test.add_theme_stylebox_override("fill", _mic_bar_fill_red)
			_lbl_mic_test_status.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_RED)
		else:
			_bar_mic_test.add_theme_stylebox_override("fill", _mic_bar_fill_green)
			_lbl_mic_test_status.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GREEN)

	var next_txt: String = ""
	if muted:
		next_txt = "Micro đang TẮT (MUTE) — Nhân vật hoàn toàn không phát tiếng động giọng nói."
	elif loud:
		next_txt = (
			"Mức thu: %.1f dB  |  Ngưỡng lộ: %.1f dB  |  CẢNH BÁO: TIẾNG ỒN LỚN LỘ VỊ TRÍ!"
			% [db_val, thresh_db]
		)
	else:
		next_txt = (
			"Mức thu: %.1f dB  |  Ngưỡng lộ: %.1f dB  |  TRẠNG THÁI: THÌ THẦM AN TOÀN"
			% [db_val, thresh_db]
		)
	if next_txt != _last_mic_status_text:
		_last_mic_status_text = next_txt
		_lbl_mic_test_status.text = next_txt


# --- Control Callbacks ---

func _set_feedback(msg: String, col: Color = UIThemeBuilder.ACCENT_GREEN) -> void:
	if _feedback_label != null:
		_feedback_label.text = msg
		_feedback_label.add_theme_color_override("font_color", col)


func _set_manager_value(section: String, key: String, val: Variant) -> void:
	var sm: Node = _get_settings_manager()
	if sm != null and sm.has_method("set_setting"):
		sm.call("set_setting", section, key, val, true)


func _on_preset_selected(idx: int) -> void:
	if _syncing_ui:
		return
	AutoloadBridge.play_ui_click(get_tree())
	if idx >= 0 and idx < PRESET_IDS.size():
		_set_manager_value("graphics", "quality_preset", PRESET_IDS[idx])
		_sync_all_controls_from_manager()
		_set_feedback("Đã áp dụng cấu hình đồ họa: %s." % PRESET_NAMES_VI[idx], UIThemeBuilder.ACCENT_GREEN)
	elif idx == PRESET_IDS.size():
		_set_manager_value("graphics", "quality_preset", "custom")
		_sync_preset_dropdown_only()
		_set_feedback("Đang ở chế độ cấu hình Tùy Chỉnh.", UIThemeBuilder.ACCENT_GOLD)


func _on_display_mode_selected(idx: int) -> void:
	if _syncing_ui or idx < 0 or idx >= DISPLAY_MODE_IDS.size():
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("graphics", "display_mode", DISPLAY_MODE_IDS[idx])
	_set_feedback("Đã chuyển chế độ màn hình: %s." % DISPLAY_MODE_NAMES_VI[idx])


func _on_render_scale_changed(val_pct: float) -> void:
	if _lbl_render_scale != null:
		_lbl_render_scale.text = "%d%%" % roundi(val_pct)
	if _syncing_ui:
		return
	_set_manager_value("graphics", "render_scale", clampf(val_pct / 100.0, 0.50, 1.00))
	_sync_preset_dropdown_only()


func _on_fps_cap_selected(idx: int) -> void:
	if _syncing_ui or idx < 0 or idx >= FPS_CAP_VALUES.size():
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("graphics", "fps_cap", FPS_CAP_VALUES[idx])
	_set_feedback("Đã cập nhật giới hạn FPS: %s." % FPS_CAP_NAMES_VI[idx])


func _on_vsync_toggled(pressed: bool) -> void:
	UIThemeBuilder.refresh_check_button_state(_chk_vsync, pressed, "Đang Bật", "Đang Tắt", 12)
	if _syncing_ui:
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("graphics", "vsync", pressed)


func _on_msaa_selected(idx: int) -> void:
	if _syncing_ui:
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("graphics", "msaa", clampi(idx, 0, 2))
	_sync_preset_dropdown_only()


func _on_shadow_quality_selected(idx: int) -> void:
	if _syncing_ui:
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("graphics", "shadow_quality", clampi(idx, 0, 3))
	_sync_preset_dropdown_only()


func _on_ssao_toggled(pressed: bool) -> void:
	UIThemeBuilder.refresh_check_button_state(_chk_ssao, pressed, "Đang Bật", "Đang Tắt", 12)
	if _syncing_ui:
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("graphics", "ssao_enabled", pressed)
	_sync_preset_dropdown_only()


func _on_glow_toggled(pressed: bool) -> void:
	UIThemeBuilder.refresh_check_button_state(_chk_glow, pressed, "Đang Bật", "Đang Tắt", 12)
	if _syncing_ui:
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("graphics", "glow_enabled", pressed)
	_sync_preset_dropdown_only()


func _on_ssr_toggled(pressed: bool) -> void:
	UIThemeBuilder.refresh_check_button_state(_chk_ssr, pressed, "Đang Bật", "Đang Tắt", 12)
	if _syncing_ui:
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("graphics", "ssr_enabled", pressed)
	_sync_preset_dropdown_only()


func _on_view_dist_selected(idx: int) -> void:
	if _syncing_ui or idx < 0 or idx >= VIEW_DIST_VALUES.size():
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("graphics", "view_distance_scale", VIEW_DIST_VALUES[idx])
	_sync_preset_dropdown_only()


func _on_grass_density_selected(idx: int) -> void:
	if _syncing_ui or idx < 0 or idx >= GRASS_DENSITY_VALUES.size():
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("graphics", "grass_density", GRASS_DENSITY_VALUES[idx])
	_sync_preset_dropdown_only()


func _on_fov_changed(val: float) -> void:
	if _lbl_fov != null:
		_lbl_fov.text = "%d độ" % roundi(val)
	if _syncing_ui:
		return
	_set_manager_value("graphics", "base_fov", val)


func _on_fps_overlay_toggled(pressed: bool) -> void:
	UIThemeBuilder.refresh_check_button_state(_chk_fps_overlay, pressed, "Đang Hiện", "Đang Ẩn", 12)
	if _syncing_ui:
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("graphics", "show_fps_overlay", pressed)


func _sync_preset_dropdown_only() -> void:
	var sm: Node = _get_settings_manager()
	if sm == null:
		return
	_syncing_ui = true
	_refresh_preset_selector_and_badge(sm)
	_syncing_ui = false


func _on_master_vol_changed(val: float) -> void:
	if _lbl_master_vol != null:
		_lbl_master_vol.text = "%d%%" % roundi(val)
	if _syncing_ui:
		return
	_set_manager_value("audio", "master_vol", val)


func _on_sfx_vol_changed(val: float) -> void:
	if _lbl_sfx_vol != null:
		_lbl_sfx_vol.text = "%d%%" % roundi(val)
	if _syncing_ui:
		return
	_set_manager_value("audio", "sfx_vol", val)


func _on_ambience_vol_changed(val: float) -> void:
	if _lbl_ambience_vol != null:
		_lbl_ambience_vol.text = "%d%%" % roundi(val)
	if _syncing_ui:
		return
	_set_manager_value("audio", "ambience_vol", val)


func _on_voice_vol_changed(val: float) -> void:
	if _lbl_voice_vol != null:
		_lbl_voice_vol.text = "%d%%" % roundi(val)
	if _syncing_ui:
		return
	_set_manager_value("audio", "voice_vol", val)


func _on_mic_mute_button_pressed() -> void:
	AutoloadBridge.play_ui_click(get_tree())
	var sm: Node = _get_settings_manager()
	var next_muted: bool = not bool(sm.get("mic_muted")) if sm != null else true
	_set_manager_value("audio", "mic_muted", next_muted)
	_refresh_mic_mute_button(next_muted)
	_update_live_mic_meter()


func _on_mic_gate_changed(val: float) -> void:
	if _lbl_mic_gate != null:
		_lbl_mic_gate.text = "%+d dB" % roundi(val)
	if _syncing_ui:
		return
	_set_manager_value("audio", "mic_noise_gate_db", val)
	_update_live_mic_meter()


func _on_mouse_sens_changed(val: float) -> void:
	if _lbl_mouse_sens != null:
		_lbl_mouse_sens.text = "%.2fx" % val
	if _syncing_ui:
		return
	_set_manager_value("controls", "mouse_sensitivity", val)


func _on_invert_y_toggled(pressed: bool) -> void:
	UIThemeBuilder.refresh_check_button_state(_chk_invert_y, pressed, "Đang Bật", "Đang Tắt", 12)
	if _syncing_ui:
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("controls", "invert_y", pressed)


func _on_crouch_mode_selected(idx: int) -> void:
	if _syncing_ui:
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("controls", "toggle_crouch", idx == 1)


func _on_sprint_mode_selected(idx: int) -> void:
	if _syncing_ui:
		return
	AutoloadBridge.play_ui_click(get_tree())
	_set_manager_value("controls", "toggle_sprint", idx == 1)


# --- Click-to-Rebind & Reset Flows ---

func _begin_rebind_for_action(action_name: String) -> void:
	AutoloadBridge.play_ui_click(get_tree())
	rebinding_action = action_name
	_rebind_started_msec = Time.get_ticks_msec()
	_refresh_keybind_button_labels()
	var sm: Node = _get_settings_manager()
	var act_vi: String = action_name
	if sm != null and sm.has_method("get_action_display_name_vi"):
		act_vi = String(sm.call("get_action_display_name_vi", action_name))
	_set_feedback(
		"Đang chờ gán phím cho [%s] — Nhấn phím hoặc chuột bất kỳ ([ESC] để hủy)." % act_vi,
		UIThemeBuilder.ACCENT_GOLD
	)


func _commit_rebind_event(event: InputEvent) -> void:
	var target_act: String = rebinding_action
	rebinding_action = ""
	var sm: Node = _get_settings_manager()
	if sm == null or not sm.has_method("rebind_action_from_event"):
		_refresh_keybind_button_labels()
		return
	var res: Dictionary = sm.call("rebind_action_from_event", target_act, event, true) as Dictionary
	_refresh_keybind_button_labels()
	if not bool(res.get("ok", false)):
		var reason: String = String(res.get("reason", ""))
		if reason == "reserved_enter":
			_set_feedback("Phím [Enter] được dành riêng cho khung Chat đội — hãy chọn phím khác.", UIThemeBuilder.ACCENT_RED)
		else:
			_set_feedback("Phím này không hợp lệ hoặc được dành riêng cho hệ thống.", UIThemeBuilder.ACCENT_RED)
		return

	AutoloadBridge.play_ui_click(get_tree())
	var act_vi: String = String(sm.call("get_action_display_name_vi", target_act))
	var new_lbl: String = String(res.get("key_label", ""))
	var swapped_act: String = String(res.get("swapped_with", ""))
	if not swapped_act.is_empty():
		var swapped_vi: String = String(res.get("swapped_action_vi", swapped_act))
		var swapped_lbl: String = String(res.get("swapped_new_label", ""))
		_set_feedback(
			"Đã gán [%s] cho %s (hoán đổi %s sang [%s])." % [new_lbl, act_vi, swapped_vi, swapped_lbl],
			UIThemeBuilder.ACCENT_GOLD
		)
	else:
		_set_feedback("Đã gán phím [%s] cho %s." % [new_lbl, act_vi], UIThemeBuilder.ACCENT_GREEN)


func _on_reset_controls_pressed() -> void:
	cancel_rebind()
	AutoloadBridge.play_ui_click(get_tree())
	var sm: Node = _get_settings_manager()
	if sm != null and sm.has_method("reset_controls_to_defaults"):
		sm.call("reset_controls_to_defaults", true)
	_sync_all_controls_from_manager()
	_set_feedback("Đã khôi phục toàn bộ cảm giác chuột và bảng phím mặc định.", UIThemeBuilder.ACCENT_GOLD)


func _on_reset_all_pressed() -> void:
	cancel_rebind()
	AutoloadBridge.play_ui_click(get_tree())
	var sm: Node = _get_settings_manager()
	if sm != null and sm.has_method("reset_all_to_defaults"):
		sm.call("reset_all_to_defaults", true)
	_sync_all_controls_from_manager()
	_set_feedback("Đã khôi phục toàn bộ Đồ Họa, Âm Thanh và Phím Bấm về mặc định.", UIThemeBuilder.ACCENT_GOLD)


func _on_apply_pressed() -> void:
	cancel_rebind()
	AutoloadBridge.play_ui_click(get_tree())
	var sm: Node = _get_settings_manager()
	if sm != null:
		if sm.has_method("apply_all_settings"):
			sm.call("apply_all_settings", get_tree())
		if sm.has_method("save_settings"):
			sm.call("save_settings")
	_set_feedback("Đã áp dụng và lưu cấu hình thành công!", UIThemeBuilder.ACCENT_GREEN)
