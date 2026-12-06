class_name MainMenuUI
extends Control

const MASK_PALETTE: Array[Dictionary] = [
	{"name": "Đỏ Siêu Trộm", "color": Color(0.88, 0.20, 0.24, 1.0)},
	{"name": "Xanh Ngọc Bích", "color": Color(0.16, 0.78, 0.62, 1.0)},
	{"name": "Vàng Tia Chớp", "color": Color(0.96, 0.78, 0.18, 1.0)},
	{"name": "Tím Bóng Đêm", "color": Color(0.64, 0.32, 0.94, 1.0)},
	{"name": "Cam Bốc Lửa", "color": Color(0.96, 0.48, 0.16, 1.0)},
	{"name": "Xanh Đại Dương", "color": Color(0.22, 0.56, 0.96, 1.0)},
	{"name": "Hồng Quái Kiệt", "color": Color(0.94, 0.36, 0.72, 1.0)},
	{"name": "Trắng Bóng Ma", "color": Color(0.88, 0.91, 0.96, 1.0)},
]

var is_hardcore_selected: bool = false
var selected_mask_index: int = 0
var selected_mask_color: Color = Color(0.88, 0.20, 0.24, 1.0)

@onready var main_card: PanelContainer = $CenterContainer/MainCard
@onready var left_panel: PanelContainer = $CenterContainer/MainCard/RootVBox/BodyHBox/LeftColumn/ProfileCard
@onready var mode_panel: PanelContainer = $CenterContainer/MainCard/RootVBox/BodyHBox/LeftColumn/ModeCard
@onready var right_panel: PanelContainer = $CenterContainer/MainCard/RootVBox/BodyHBox/RightColumn/PlayCard
@onready var guide_panel: PanelContainer = $CenterContainer/MainCard/RootVBox/BodyHBox/RightColumn/GuideCard

@onready var player_name_edit: LineEdit = $CenterContainer/MainCard/RootVBox/BodyHBox/LeftColumn/ProfileCard/VBox/NameRow/PlayerNameEdit
@onready var mask_preview: PillMaskPreview = $CenterContainer/MainCard/RootVBox/BodyHBox/LeftColumn/ProfileCard/VBox/MaskRow/MaskPreview
@onready var mask_color_label: Label = $CenterContainer/MainCard/RootVBox/BodyHBox/LeftColumn/ProfileCard/VBox/MaskColorLabel
@onready var swatch_grid: GridContainer = $CenterContainer/MainCard/RootVBox/BodyHBox/LeftColumn/ProfileCard/VBox/MaskRow/SwatchGrid

@onready var btn_mode_normal: Button = $CenterContainer/MainCard/RootVBox/BodyHBox/LeftColumn/ModeCard/VBox/ModeButtonsRow/BtnNormalMode
@onready var btn_mode_hardcore: Button = $CenterContainer/MainCard/RootVBox/BodyHBox/LeftColumn/ModeCard/VBox/ModeButtonsRow/BtnHardcoreMode
@onready var mode_desc_label: Label = $CenterContainer/MainCard/RootVBox/BodyHBox/LeftColumn/ModeCard/VBox/ModeDescLabel

@onready var btn_solo: Button = $CenterContainer/MainCard/RootVBox/BodyHBox/RightColumn/PlayCard/VBox/BtnSolo
@onready var btn_host: Button = $CenterContainer/MainCard/RootVBox/BodyHBox/RightColumn/PlayCard/VBox/BtnHostCoop
@onready var btn_join: Button = $CenterContainer/MainCard/RootVBox/BodyHBox/RightColumn/PlayCard/VBox/BtnJoinCoop
@onready var ip_edit: LineEdit = $CenterContainer/MainCard/RootVBox/BodyHBox/RightColumn/PlayCard/VBox/NetRow/IpEdit
@onready var port_edit: LineEdit = $CenterContainer/MainCard/RootVBox/BodyHBox/RightColumn/PlayCard/VBox/NetRow/PortEdit
@onready var btn_quit: Button = $CenterContainer/MainCard/RootVBox/FooterRow/BtnQuit
@onready var status_label: Label = $CenterContainer/MainCard/RootVBox/FooterRow/StatusLabel

var _swatch_buttons: Array[Button] = []


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_apply_theme_styles()
	_build_mask_swatches()
	_connect_signals()
	_select_game_mode(false)
	_select_mask_index(0)


func _apply_theme_styles() -> void:
	UIThemeBuilder.style_panel(main_card, UIThemeBuilder.BG_DARK, UIThemeBuilder.BORDER_WHITE, 2, 10, 18)
	UIThemeBuilder.style_panel(left_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 8, 12)
	UIThemeBuilder.style_panel(mode_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 8, 12)
	UIThemeBuilder.style_panel(right_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 8, 12)
	UIThemeBuilder.style_panel(guide_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 8, 12)

	UIThemeBuilder.style_line_edit(player_name_edit, 15)
	UIThemeBuilder.style_line_edit(ip_edit, 15)
	UIThemeBuilder.style_line_edit(port_edit, 15)

	UIThemeBuilder.style_button(btn_solo, UIThemeBuilder.ACCENT_GREEN, Color(0.10, 0.24, 0.16, 0.95), 17)
	UIThemeBuilder.style_button(btn_host, UIThemeBuilder.ACCENT_GOLD, Color(0.24, 0.19, 0.08, 0.95), 17)
	UIThemeBuilder.style_button(btn_join, UIThemeBuilder.ACCENT_CYAN, Color(0.09, 0.19, 0.28, 0.95), 16)
	UIThemeBuilder.style_button(btn_quit, UIThemeBuilder.ACCENT_RED, Color(0.24, 0.10, 0.12, 0.92), 15)


func _build_mask_swatches() -> void:
	for child: Node in swatch_grid.get_children():
		child.queue_free()
	_swatch_buttons.clear()

	for i: int in range(MASK_PALETTE.size()):
		var entry: Dictionary = MASK_PALETTE[i]
		var col: Color = entry["color"] as Color
		var swatch_btn: Button = Button.new()
		swatch_btn.custom_minimum_size = Vector2(40.0, 40.0)
		swatch_btn.tooltip_text = str(entry["name"])
		swatch_btn.text = ""
		var idx: int = i
		swatch_btn.pressed.connect(func() -> void: _select_mask_index(idx))
		swatch_grid.add_child(swatch_btn)
		_swatch_buttons.append(swatch_btn)
		_refresh_swatch_style(swatch_btn, col, i == selected_mask_index)


func _refresh_swatch_style(btn: Button, col: Color, selected: bool) -> void:
	var border_col: Color = Color.WHITE if selected else Color(0.15, 0.18, 0.22, 0.9)
	var bw: int = 3 if selected else 1
	var normal_sb: StyleBoxFlat = UIThemeBuilder.make_panel_style(col, border_col, bw, 6, 4)
	var hover_sb: StyleBoxFlat = UIThemeBuilder.make_panel_style(col.lightened(0.12), Color.WHITE, 3, 6, 4)
	btn.add_theme_stylebox_override("normal", normal_sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", hover_sb)


func _connect_signals() -> void:
	btn_mode_normal.pressed.connect(func() -> void: _select_game_mode(false))
	btn_mode_hardcore.pressed.connect(func() -> void: _select_game_mode(true))
	btn_solo.pressed.connect(_on_solo_pressed)
	btn_host.pressed.connect(_on_host_pressed)
	btn_join.pressed.connect(_on_join_pressed)
	btn_quit.pressed.connect(_on_quit_pressed)

	var nm: Node = AutoloadBridge.get_autoload(get_tree(), "NetworkManager")
	if nm != null:
		if nm.has_signal("connection_failed_event"):
			nm.connect("connection_failed_event", _on_connection_failed_reason)
		if nm.has_signal("connection_succeeded_event"):
			nm.connect("connection_succeeded_event", _on_connected_to_server)


func _select_game_mode(hardcore: bool) -> void:
	is_hardcore_selected = hardcore
	if not hardcore:
		UIThemeBuilder.style_button(
			btn_mode_normal,
			UIThemeBuilder.ACCENT_GREEN,
			Color(0.11, 0.28, 0.18, 0.96),
			15
		)
		UIThemeBuilder.style_button(
			btn_mode_hardcore,
			UIThemeBuilder.BORDER_MUTED,
			Color(0.10, 0.12, 0.16, 0.85),
			15
		)
		mode_desc_label.text = "✓ CHẾ ĐỘ THƯỜNG (Checkpoint): Đầu mỗi chu kỳ Quota tự lưu Snapshot. Nếu hết Ngày 3 thiếu Quota, cả đội chỉ tua về Ngày 1 của chính mốc hiện tại (giữ nguyên thành quả mốc trước, chống cày tiền vô hạn)."
		mode_desc_label.modulate = Color(0.82, 0.98, 0.88, 1.0)
	else:
		UIThemeBuilder.style_button(
			btn_mode_normal,
			UIThemeBuilder.BORDER_MUTED,
			Color(0.10, 0.12, 0.16, 0.85),
			15
		)
		UIThemeBuilder.style_button(
			btn_mode_hardcore,
			UIThemeBuilder.ACCENT_RED,
			Color(0.32, 0.10, 0.12, 0.96),
			15
		)
		mode_desc_label.text = "☠ CHẾ ĐỘ HARDCORE (Xóa Trắng): Trượt bất kỳ mốc Quota nào sẽ XÓA TRẮNG 100% tiền ví riêng, vũ khí, bản đồ đã mở và toàn bộ 8 nhánh Skill về con số 0!"
		mode_desc_label.modulate = Color(1.0, 0.72, 0.72, 1.0)


func _select_mask_index(idx: int) -> void:
	if idx < 0 or idx >= MASK_PALETTE.size():
		return
	selected_mask_index = idx
	var entry: Dictionary = MASK_PALETTE[idx]
	selected_mask_color = entry["color"] as Color
	if mask_preview != null:
		mask_preview.mask_color = selected_mask_color
	if mask_color_label != null:
		mask_color_label.text = "Màu mặt nạ đã chọn: %s" % str(entry["name"])
	for i: int in range(_swatch_buttons.size()):
		var c: Color = MASK_PALETTE[i]["color"] as Color
		_refresh_swatch_style(_swatch_buttons[i], c, i == selected_mask_index)


func _parse_port() -> int:
	var raw: String = port_edit.text.strip_edges()
	if raw.is_valid_int():
		var p: int = raw.to_int()
		if p >= 1024 and p <= 65535:
			return p
	return 24560


func _get_clean_player_name() -> String:
	var n: String = player_name_edit.text.strip_edges()
	if n.is_empty():
		return "Siêu Trộm"
	return n.left(20)


func _apply_local_customization() -> void:
	AutoloadBridge.set_local_player_customization(
		get_tree(),
		_get_clean_player_name(),
		selected_mask_color
	)


func _set_status(msg: String, color: Color = UIThemeBuilder.ACCENT_GOLD) -> void:
	if status_label != null:
		status_label.text = msg
		status_label.modulate = color


func _on_solo_pressed() -> void:
	AutoloadBridge.play_ui_click(get_tree())
	var p_name: String = _get_clean_player_name()
	_set_status("Đang khởi tạo Chơi Đơn và vào Căn cứ (Hideout)...", UIThemeBuilder.ACCENT_GREEN)
	var ok: bool = AutoloadBridge.start_solo_session(get_tree(), is_hardcore_selected, p_name, selected_mask_color)
	if not ok:
		_set_status("Không thể mở Căn cứ — vui lòng kiểm tra lại file bản đồ!", UIThemeBuilder.ACCENT_RED)


func _on_host_pressed() -> void:
	AutoloadBridge.play_ui_click(get_tree())
	var port: int = _parse_port()
	var p_name: String = _get_clean_player_name()
	_set_status("Đang mở Phòng Co-op (Cổng %d, tối đa 4 người)..." % port, UIThemeBuilder.ACCENT_GOLD)
	var ok: bool = AutoloadBridge.host_coop_session(get_tree(), port, is_hardcore_selected, p_name, selected_mask_color)
	if not ok:
		_set_status("Không thể mở cổng %d (có thể đang bận bởi cửa sổ khác)!" % port, UIThemeBuilder.ACCENT_RED)


func _on_join_pressed() -> void:
	AutoloadBridge.play_ui_click(get_tree())
	var ip: String = ip_edit.text.strip_edges()
	if ip.is_empty():
		ip = "127.0.0.1"
	var port: int = _parse_port()
	var p_name: String = _get_clean_player_name()
	_set_status("Đang kết nối tới phòng %s:%d ..." % [ip, port], UIThemeBuilder.ACCENT_CYAN)
	var ok: bool = AutoloadBridge.join_coop_session(get_tree(), ip, port, p_name, selected_mask_color)
	if not ok:
		_set_status("Kết nối thất bại tới %s:%d!" % [ip, port], UIThemeBuilder.ACCENT_RED)


func _on_connected_to_server() -> void:
	_apply_local_customization()
	_set_status("Đã kết nối thành công! Đang đồng bộ vào bản đồ phòng...", UIThemeBuilder.ACCENT_GREEN)


func _on_connection_failed_reason(reason: String = "") -> void:
	if reason.is_empty():
		_set_status("Không kết nối được tới phòng Host! Hãy kiểm tra IP/Port.", UIThemeBuilder.ACCENT_RED)
	else:
		_set_status(reason, UIThemeBuilder.ACCENT_RED)


func _on_quit_pressed() -> void:
	AutoloadBridge.safe_quit_game(get_tree())
