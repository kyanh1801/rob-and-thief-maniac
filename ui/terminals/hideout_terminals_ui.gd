class_name HideoutTerminalsUI
extends CanvasLayer

signal terminal_closed
signal heist_map_launched(map_id: String)

const ORDERED_SHOP_IDS: Array[Dictionary] = [
	{"id": "bat", "cat": "Vũ khí đánh ngất"},
	{"id": "pan", "cat": "Vũ khí đánh ngất"},
	{"id": "crowbar", "cat": "Đánh ngất & Cạy cửa"},
	{"id": "hammer", "cat": "Vũ khí hỗn hợp"},
	{"id": "knife", "cat": "Vũ khí khử êm"},
	{"id": "axe", "cat": "Vũ khí hạng nặng"},
	{"id": "katana", "cat": "Vũ khí dứt điểm"},
	{"id": "silenced_pistol", "cat": "Súng ám sát"},
	{"id": "ak47", "cat": "Súng trường"},
	{"id": "barrett_50cal", "cat": "Đại bác xuyên tường"},
	{"id": "ammo_pistol", "cat": "Đạn tiêu hao"},
	{"id": "ammo_rifle", "cat": "Đạn tiêu hao"},
	{"id": "ammo_50bmg", "cat": "Đạn tiêu hao"},
	{"id": "lockpick", "cat": "Ô phụ trợ (Tiêu hao)"},
	{"id": "ziptie", "cat": "Ô phụ trợ (Tiêu hao)"},
	{"id": "glass_cutter", "cat": "Ô phụ trợ (Vĩnh viễn)"},
	{"id": "stethoscope", "cat": "Ô phụ trợ (Vĩnh viễn)"},
	{"id": "medkit", "cat": "Thiết bị Hotbar"},
	{"id": "walkie_talkie", "cat": "Thiết bị Hotbar"},
	{"id": "tactical_duffle", "cat": "Túi gom 4 món nhẹ"},
	{"id": "decoy_lure", "cat": "Mồi nhử âm thanh"},
	{"id": "sleep_meat", "cat": "Khắc chế chó nghiệp vụ"},
	{"id": "ac_sleep_gas", "cat": "Chiến thuật êm"},
	{"id": "spike_strip", "cat": "Phục kích xe bọc thép"},
	{"id": "blowtorch", "cat": "Phá két & Xe bọc thép"},
	{"id": "hacker_deck", "cat": "Công nghệ cao"},
	{"id": "armor_1", "cat": "Áo giáp (15% Giảm ST)"},
	{"id": "armor_2", "cat": "Áo giáp (30% Giảm ST)"},
	{"id": "armor_3", "cat": "Áo giáp (45% Giảm ST)"},
]

const SKILL_DEFS: Array[Dictionary] = [
	{
		"key": "heavy_lift_lv",
		"name": "1. Khuân Nặng & Bế Người",
		"max_lv": 2,
		"base_cost": 120,
		"step_cost": 180,
		"desc": "Cấp 0: Không bê nổi đồ nặng/xác/đồng đội | Cấp 1: Bê vật nặng 2 tay, bế xác NPC & đồng đội gục (đi bộ) | Cấp 2: Vừa bê nặng vừa chạy Sprint!",
	},
	{
		"key": "stamina_lv",
		"name": "2. Chạy Khỏe (Stamina)",
		"max_lv": 4,
		"base_cost": 90,
		"step_cost": 70,
		"desc": "Mỗi cấp cộng +25% tổng Thể lực (Cấp 4 đạt tối đa +100% Stamina).",
	},
	{
		"key": "move_speed_lv",
		"name": "3. Tốc Độ Di Chuyển",
		"max_lv": 4,
		"base_cost": 100,
		"step_cost": 80,
		"desc": "Mỗi cấp tăng +12.5% tốc độ di chuyển (Cấp 4 đạt tối đa +50% tốc độ).",
	},
	{
		"key": "lockpick_lv",
		"name": "4. Bẻ Khóa Điêu Luyện",
		"max_lv": 2,
		"base_cost": 110,
		"step_cost": 150,
		"desc": "Cấp 1: Tốc độ bẻ khóa nhanh hơn +50% | Cấp 2: Bẻ khóa hoàn toàn 0 tiếng ồn!",
	},
	{
		"key": "hotbar_slots_lv",
		"name": "5. Mở Rộng Túi Đồ (Hotbar)",
		"max_lv": 5,
		"base_cost": 100,
		"step_cost": 65,
		"desc": "Mỗi cấp mở thêm +1 ô Hotbar chính (từ 5 ô gốc lên tối đa 10 ô).",
	},
	{
		"key": "cut_bonus_lv",
		"name": "6. Đàm Phán Hoa Hồng (Cut %)",
		"max_lv": 4,
		"base_cost": 130,
		"step_cost": 95,
		"desc": "Tăng tỷ lệ tiền về Ví Riêng khi bán đồ: 20% gốc + 5%/cấp -> Trần tối đa 40% ở Cấp 4!",
	},
	{
		"key": "car_theft_lv",
		"name": "7. Siêu Đạo Chích Trộm Xe",
		"max_lv": 1,
		"base_cost": 220,
		"step_cost": 220,
		"desc": "Cho phép phá khóa/nối điện xe hơi đỗ trong Gara nhà giàu để lái ra Điểm Thu Mua Xe bán ngay trong đêm!",
	},
	{
		"key": "hacker_lv",
		"name": "8. Chuyên Gia Hacker",
		"max_lv": 2,
		"base_cost": 180,
		"step_cost": 240,
		"desc": "Cấp 1: Mở mua Máy Tính Công Nghệ Cao (tắt Camera, quẹt Thẻ ngân hàng, Ping đỏ 5s) | Cấp 2: Hack Ví Crypto & tạo Báo Động Giả trên Camera!",
	},
]

var is_open: bool = false
var active_tab_index: int = 0
var spawn_to_van_tray: bool = false
var delivery_spawn_node: Node3D = null
var active_command_van: Node3D = null
var _default_delivery_spawn_node: Node3D = null
var _suppress_tray_toggle_sfx: bool = false
var _tray_spawn_seq: int = 0
var _btn_shop_intel: Button = null

@onready var root_control: Control = $RootControl
@onready var window_card: PanelContainer = $RootControl/CenterContainer/WindowCard
@onready var terminal_title_label: Label = get_node_or_null("RootControl/CenterContainer/WindowCard/MainVBox/HeaderRow/TerminalTitle") as Label
@onready var wallet_header_label: Label = $RootControl/CenterContainer/WindowCard/MainVBox/HeaderRow/WalletHeaderLabel
@onready var btn_close: Button = $RootControl/CenterContainer/WindowCard/MainVBox/HeaderRow/BtnClose

@onready var btn_tab_shop: Button = $RootControl/CenterContainer/WindowCard/MainVBox/TabButtonsRow/BtnTabShop
@onready var btn_tab_skills: Button = $RootControl/CenterContainer/WindowCard/MainVBox/TabButtonsRow/BtnTabSkills
@onready var btn_tab_maps: Button = $RootControl/CenterContainer/WindowCard/MainVBox/TabButtonsRow/BtnTabMaps
@onready var btn_tab_contracts: Button = get_node_or_null("RootControl/CenterContainer/WindowCard/MainVBox/TabButtonsRow/BtnTabContracts") as Button
@onready var btn_tab_van_upgrades: Button = get_node_or_null("RootControl/CenterContainer/WindowCard/MainVBox/TabButtonsRow/BtnTabVanUpgrades") as Button

@onready var shop_view: VBoxContainer = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/ShopView
@onready var chk_deliver_tray: Button = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/ShopView/ShopTopBar/ChkDeliverTray
@onready var shop_grid: GridContainer = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/ShopView/ShopScroll/ShopGrid

@onready var skills_view: VBoxContainer = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/SkillsView
@onready var skills_list: VBoxContainer = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/SkillsView/SkillsScroll/SkillsList

@onready var maps_view: VBoxContainer = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/MapsView
@onready var clue_summary_label: Label = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/MapsView/ClueBanner/ClueSummaryLabel
@onready var maps_list: VBoxContainer = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/MapsView/MapsScroll/MapsList

@onready var contracts_view: VBoxContainer = get_node_or_null("RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/ContractsView") as VBoxContainer
@onready var contracts_list: Container = get_node_or_null("RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/ContractsView/ContractsScroll/ContractsList") as Container

@onready var van_upgrades_view: VBoxContainer = get_node_or_null("RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/VanUpgradesView") as VBoxContainer
@onready var van_upgrades_list: VBoxContainer = get_node_or_null("RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/VanUpgradesView/VanUpgradesScroll/VanUpgradesList") as VBoxContainer

@onready var feedback_label: Label = $RootControl/CenterContainer/WindowCard/MainVBox/FeedbackLabel


func _ready() -> void:
	add_to_group("hideout_terminals_ui")
	_ensure_van_upgrades_tab_nodes()
	_apply_base_styles()
	btn_close.pressed.connect(close_terminal)
	btn_tab_shop.pressed.connect(func() -> void:
		AutoloadBridge.play_ui_click(get_tree())
		switch_tab(0)
	)
	btn_tab_skills.pressed.connect(func() -> void:
		AutoloadBridge.play_ui_click(get_tree())
		switch_tab(1)
	)
	btn_tab_maps.pressed.connect(func() -> void:
		AutoloadBridge.play_ui_click(get_tree())
		switch_tab(2)
	)
	if btn_tab_contracts != null:
		btn_tab_contracts.pressed.connect(func() -> void:
			AutoloadBridge.play_ui_click(get_tree())
			switch_tab(3)
		)
	if btn_tab_van_upgrades != null:
		btn_tab_van_upgrades.pressed.connect(func() -> void:
			AutoloadBridge.play_ui_click(get_tree())
			switch_tab(4)
		)
	chk_deliver_tray.toggled.connect(_on_deliver_tray_toggled)
	_ensure_shop_insider_intel_button()
	_connect_live_session_signals()
	_refresh_deliver_tray_button()
	root_control.visible = false
	is_open = false
	refresh_all_tabs()


func _connect_live_session_signals() -> void:
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	if gs != null and gs.has_signal("van_upgraded"):
		var cb: Callable = Callable(self, "_on_external_van_upgraded")
		if not gs.is_connected("van_upgraded", cb):
			gs.connect("van_upgraded", cb)


func _on_external_van_upgraded(_uid: String, _lv: int, _pid: int) -> void:
	if is_open:
		refresh_all_tabs()


func _ensure_van_upgrades_tab_nodes() -> void:
	if btn_tab_van_upgrades == null and btn_tab_shop != null and btn_tab_shop.get_parent() != null:
		btn_tab_van_upgrades = Button.new()
		btn_tab_van_upgrades.name = "BtnTabVanUpgrades"
		btn_tab_van_upgrades.custom_minimum_size = Vector2(0.0, 40.0)
		btn_tab_van_upgrades.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn_tab_van_upgrades.text = "5. NÂNG CẤP XE TẢI"
		btn_tab_shop.get_parent().add_child(btn_tab_van_upgrades)

	if van_upgrades_view == null and shop_view != null and shop_view.get_parent() != null:
		van_upgrades_view = VBoxContainer.new()
		van_upgrades_view.name = "VanUpgradesView"
		van_upgrades_view.visible = false
		van_upgrades_view.set_anchors_preset(Control.PRESET_FULL_RECT)
		van_upgrades_view.add_theme_constant_override("separation", 8)

		var note_lbl: Label = Label.new()
		note_lbl.name = "VanUpgradesNote"
		note_lbl.text = "Nâng cấp Xe Tải Chỉ Huy áp dụng cho toàn bộ đội hình ở cả Căn Cứ lẫn ngay tại trận Phi Vụ Đêm (đồng bộ Co-op trực tiếp):"
		note_lbl.add_theme_font_size_override("font_size", 13)
		note_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GREEN)
		van_upgrades_view.add_child(note_lbl)

		var sc: ScrollContainer = ScrollContainer.new()
		sc.name = "VanUpgradesScroll"
		sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		van_upgrades_view.add_child(sc)

		van_upgrades_list = VBoxContainer.new()
		van_upgrades_list.name = "VanUpgradesList"
		van_upgrades_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		van_upgrades_list.add_theme_constant_override("separation", 10)
		sc.add_child(van_upgrades_list)
		shop_view.get_parent().add_child(van_upgrades_view)


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if (InputMap.has_action("pause_menu") and event.is_action_pressed("pause_menu")) or (
		event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and (event as InputEventKey).keycode == KEY_ESCAPE
	):
		close_terminal()
		get_viewport().set_input_as_handled()


func _on_deliver_tray_toggled(pressed: bool) -> void:
	spawn_to_van_tray = pressed
	if not _suppress_tray_toggle_sfx:
		AutoloadBridge.play_ui_click(get_tree())
	_refresh_deliver_tray_button()


func _set_tray_toggle_silent(enabled: bool) -> void:
	spawn_to_van_tray = enabled
	if chk_deliver_tray != null:
		_suppress_tray_toggle_sfx = true
		chk_deliver_tray.button_pressed = enabled
		_suppress_tray_toggle_sfx = false
	_refresh_deliver_tray_button()


func _refresh_deliver_tray_button() -> void:
	if chk_deliver_tray == null:
		return
	var in_van_mode: bool = (active_command_van != null and is_instance_valid(active_command_van))
	if spawn_to_van_tray:
		chk_deliver_tray.text = (
			"[DANG BAT] Xuất thẳng lên Khay Tiếp Tế Trong Xe Tải"
			if in_van_mode
			else "[DANG BAT] Xuất ra Bàn Nhận Đồ (chất lên Xe Tải)"
		)
		UIThemeBuilder.style_button(chk_deliver_tray, UIThemeBuilder.ACCENT_GREEN, Color(0.10, 0.28, 0.16, 0.96), 13)
	else:
		chk_deliver_tray.text = (
			"[ ] Xuất lên Khay Tiếp Tế Trong Xe (Tắt = vào Túi Hotbar)"
			if in_van_mode
			else "[ ] Xuất ra Bàn Nhận Đồ (để chất sẵn lên Xe Tải)"
		)
		UIThemeBuilder.style_button(chk_deliver_tray, UIThemeBuilder.ACCENT_GOLD, Color(0.16, 0.19, 0.26, 0.95), 13)


func _apply_base_styles() -> void:
	UIThemeBuilder.style_panel(window_card, UIThemeBuilder.BG_DARK, UIThemeBuilder.BORDER_WHITE, 2, 10, 16)
	UIThemeBuilder.style_button(btn_close, UIThemeBuilder.ACCENT_RED, Color(0.28, 0.10, 0.12, 0.95), 14)


func open_terminal(tab_idx: int = 0) -> void:
	if _default_delivery_spawn_node == null and delivery_spawn_node != null and active_command_van == null:
		_default_delivery_spawn_node = delivery_spawn_node
	active_command_van = null
	if _default_delivery_spawn_node != null and is_instance_valid(_default_delivery_spawn_node):
		delivery_spawn_node = _default_delivery_spawn_node
	if terminal_title_label != null:
		terminal_title_label.text = "HỆ THỐNG ĐIỀU HÀNH CĂN CỨ"
	_refresh_deliver_tray_button()
	_open_modal_common(tab_idx)


func open_for_van(van_node: Node3D, tab_idx: int = 0) -> void:
	var tray: Node3D = null
	if van_node != null and van_node.has_method("get_supply_tray_node"):
		tray = van_node.call("get_supply_tray_node") as Node3D
	open_van_command_terminal(van_node, tab_idx, tray)


func open_van_ops_terminal(tab_idx: int = 0, van_node: Node3D = null, tray_node: Node3D = null) -> void:
	open_van_command_terminal(van_node, tab_idx, tray_node)


func open_van_command_terminal(van_node: Node3D, tab_idx: int = 0, tray_node: Node3D = null) -> void:
	if _default_delivery_spawn_node == null and delivery_spawn_node != null and active_command_van == null:
		_default_delivery_spawn_node = delivery_spawn_node
	active_command_van = van_node
	if tray_node != null and is_instance_valid(tray_node):
		delivery_spawn_node = tray_node
	elif van_node != null and is_instance_valid(van_node) and van_node.has_method("get_supply_tray_node"):
		delivery_spawn_node = van_node.call("get_supply_tray_node") as Node3D

	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var in_heist_night: bool = (gs != null and "is_in_heist_night" in gs and bool(gs.get("is_in_heist_night")))
	if terminal_title_label != null:
		if in_heist_night or (van_node != null and "is_in_hideout" in van_node and not bool(van_node.get("is_in_hideout"))):
			terminal_title_label.text = "BÀN CHỈ HUY XE TẢI DÃ CHIẾN — TIẾP TẾ & NÂNG CẤP TẠI TRẬN"
		else:
			terminal_title_label.text = "BÀN CHỈ HUY XE TẢI ĐỘI — KHOANG TIẾP TẾ & NÂNG CẤP XE"

	_set_tray_toggle_silent(true)
	_open_modal_common(tab_idx)


func _open_modal_common(tab_idx: int) -> void:
	is_open = true
	root_control.visible = true
	AutoloadBridge.play_ui_click(get_tree())
	AutoloadBridge.set_world_labels_visible(get_tree(), false)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	switch_tab(tab_idx)


func close_terminal() -> void:
	is_open = false
	root_control.visible = false
	AutoloadBridge.play_ui_click(get_tree())
	if not AutoloadBridge.is_any_blocking_modal_open(get_tree(), self):
		AutoloadBridge.set_world_labels_visible(get_tree(), true)
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	terminal_closed.emit()


func switch_tab(tab_idx: int) -> void:
	active_tab_index = clampi(tab_idx, 0, 4)
	shop_view.visible = (active_tab_index == 0)
	skills_view.visible = (active_tab_index == 1)
	maps_view.visible = (active_tab_index == 2)
	if contracts_view != null:
		contracts_view.visible = (active_tab_index == 3)
	if van_upgrades_view != null:
		van_upgrades_view.visible = (active_tab_index == 4)

	UIThemeBuilder.style_button(
		btn_tab_shop,
		UIThemeBuilder.ACCENT_GOLD if active_tab_index == 0 else UIThemeBuilder.BORDER_MUTED,
		Color(0.22, 0.18, 0.08, 0.96) if active_tab_index == 0 else UIThemeBuilder.BG_CARD,
		13
	)
	UIThemeBuilder.style_button(
		btn_tab_skills,
		UIThemeBuilder.ACCENT_CYAN if active_tab_index == 1 else UIThemeBuilder.BORDER_MUTED,
		Color(0.08, 0.20, 0.28, 0.96) if active_tab_index == 1 else UIThemeBuilder.BG_CARD,
		13
	)
	UIThemeBuilder.style_button(
		btn_tab_maps,
		UIThemeBuilder.ACCENT_GREEN if active_tab_index == 2 else UIThemeBuilder.BORDER_MUTED,
		Color(0.09, 0.24, 0.16, 0.96) if active_tab_index == 2 else UIThemeBuilder.BG_CARD,
		13
	)
	if btn_tab_contracts != null:
		UIThemeBuilder.style_button(
			btn_tab_contracts,
			UIThemeBuilder.ACCENT_PURPLE if active_tab_index == 3 else UIThemeBuilder.BORDER_MUTED,
			Color(0.19, 0.10, 0.26, 0.96) if active_tab_index == 3 else UIThemeBuilder.BG_CARD,
			13
		)
	if btn_tab_van_upgrades != null:
		UIThemeBuilder.style_button(
			btn_tab_van_upgrades,
			UIThemeBuilder.ACCENT_GREEN if active_tab_index == 4 else UIThemeBuilder.BORDER_MUTED,
			Color(0.08, 0.24, 0.20, 0.96) if active_tab_index == 4 else UIThemeBuilder.BG_CARD,
			13
		)
	refresh_all_tabs()


func refresh_all_tabs() -> void:
	var peer_id: int = AutoloadBridge.get_local_peer_id(get_tree())
	var wallet: int = AutoloadBridge.get_wallet_cash(get_tree(), peer_id)
	var cut_pct: int = AutoloadBridge.get_cut_percent_display(get_tree(), peer_id)
	wallet_header_label.text = "Ví Riêng: $%d  |  Hoa Hồng: %d%%" % [wallet, cut_pct]
	_populate_shop_tab(peer_id, wallet)
	_populate_skills_tab(peer_id, wallet)
	_populate_maps_tab(peer_id, wallet)
	_populate_contracts_tab(peer_id, wallet)
	_populate_van_upgrades_tab(peer_id, wallet)


func _set_feedback(msg: String, is_err: bool = false) -> void:
	if feedback_label != null:
		feedback_label.text = msg
		feedback_label.modulate = UIThemeBuilder.ACCENT_RED if is_err else UIThemeBuilder.ACCENT_GREEN


## Queries 100% single-source item name, description, and shop_price directly from GameRegistry!
func _resolve_shop_entry_from_registry(item_id: String, category_label: String) -> Dictionary:
	var reg: Node = AutoloadBridge.get_autoload(get_tree(), "GameRegistry")
	if item_id.begins_with("armor_"):
		var tier: int = int(item_id.trim_prefix("armor_"))
		var dr_pct: int = tier * 15
		var a_price: int = 150 * tier
		var a_name: String = "Áo Giáp Cấp %d (%d%%)" % [tier, dr_pct]
		var a_desc: String = "Mặc trực tiếp lên người — Giảm %d%% sát thương nhận vào." % dr_pct
		if reg != null:
			if reg.has_method("get_armor_price"):
				var rp: int = int(reg.call("get_armor_price", tier))
				if rp > 0:
					a_price = rp
			if reg.has_method("get_armor_meta"):
				var ameta: Variant = reg.call("get_armor_meta", tier)
				if typeof(ameta) == TYPE_DICTIONARY:
					var ad: Dictionary = ameta
					if ad.has("display_name_vi") and not str(ad["display_name_vi"]).is_empty():
						a_name = str(ad["display_name_vi"])
					if ad.has("description_vi") and not str(ad["description_vi"]).is_empty():
						a_desc = str(ad["description_vi"])
		return {"id": item_id, "cat": category_label, "name": a_name, "desc": a_desc, "price": a_price}

	if reg != null and reg.has_method("get_item"):
		var obj: Variant = reg.call("get_item", item_id)
		if obj != null:
			var r_name: String = str(obj.get("display_name_vi")) if "display_name_vi" in obj else item_id
			var r_desc: String = str(obj.get("description_vi")) if "description_vi" in obj else ""
			var r_price: int = int(obj.get("shop_price")) if "shop_price" in obj else 100
			return {"id": item_id, "cat": category_label, "name": r_name, "desc": r_desc, "price": r_price}

	if item_id == "tactical_duffle":
		return {
			"id": "tactical_duffle",
			"cat": category_label,
			"name": "Túi Duffle Chiến Thuật (4 Ngăn)",
			"desc": "Đựng tới 4 món đồ nhẹ ([F] kéo khóa nhét vào túi). Bấm [G] ném cả túi qua cửa sổ vào cốp xe hoặc Khu Bán Đồ.",
			"price": 125,
		}
	if item_id == "decoy_lure":
		return {
			"id": "decoy_lure",
			"cat": category_label,
			"name": "Đồng Hồ Dụ Cảnh Sát",
			"desc": "Ném ra sàn để hẹn giờ đổ chuông lớn (22m), dụ Bảo vệ & Cảnh sát rời chốt canh.",
			"price": 45,
		}
	if item_id == "sleep_meat":
		return {
			"id": "sleep_meat",
			"cat": category_label,
			"name": "Bả Thịt Gây Mê Chó",
			"desc": "Ném ra sân dụ Chó Nghiệp Vụ chạy lại ăn và ngủ say 75 giây (0 tiếng sủa báo động).",
			"price": 55,
		}
	if item_id == "spike_strip":
		return {
			"id": "spike_strip",
			"cat": category_label,
			"name": "Bàn Đinh Chặn Xe Bọc Thép",
			"desc": "Rải ngang mặt đường nhựa để đâm nổ lốp Xe Bọc Thép Chở Vàng hoặc Xe Tuần Tra Cảnh Sát.",
			"price": 140,
		}
	if item_id == "blowtorch":
		return {
			"id": "blowtorch",
			"cat": category_label,
			"name": "Đèn Khò Phá Két & Xe Vàng",
			"desc": "Giữ khò 2.8s cắt bản lề cửa hậu Xe Bọc Thép Chở Vàng hoặc phá khóa Két Sắt hạng nặng.",
			"price": 165,
		}
	return {"id": item_id, "cat": category_label, "name": item_id, "desc": "", "price": 100}


func _populate_shop_tab(peer_id: int, wallet: int) -> void:
	for child: Node in shop_grid.get_children():
		child.queue_free()

	var hacker_lv: int = AutoloadBridge.get_skill_level(get_tree(), peer_id, "hacker_lv")
	var armor_tier: int = AutoloadBridge.get_armor_tier(get_tree(), peer_id)
	var utils: Dictionary = AutoloadBridge.get_utility_counts(get_tree(), peer_id)
	var has_cutter: bool = bool(utils["has_glass_cutter"])
	var has_stetho: bool = bool(utils.get("has_stethoscope", false))
	_refresh_shop_insider_intel_button(wallet)

	for slot_spec: Dictionary in ORDERED_SHOP_IDS:
		var item_id: String = str(slot_spec["id"])
		var entry: Dictionary = _resolve_shop_entry_from_registry(item_id, str(slot_spec["cat"]))
		var price: int = int(entry["price"])

		var card: PanelContainer = PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UIThemeBuilder.style_panel(card, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 6, 10)

		var vbox: VBoxContainer = VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 5)

		var top_row: HBoxContainer = HBoxContainer.new()
		var title_lbl: Label = Label.new()
		title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_lbl.text = str(entry["name"])
		title_lbl.add_theme_font_size_override("font_size", 15)
		title_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GOLD)

		var cat_lbl: Label = Label.new()
		cat_lbl.text = "[%s]" % str(entry["cat"])
		cat_lbl.add_theme_font_size_override("font_size", 11)
		cat_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_CYAN)
		top_row.add_child(title_lbl)
		top_row.add_child(cat_lbl)
		vbox.add_child(top_row)

		var desc_lbl: Label = Label.new()
		desc_lbl.text = str(entry["desc"])
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.custom_minimum_size = Vector2(360.0, 36.0)
		desc_lbl.add_theme_font_size_override("font_size", 12)
		desc_lbl.add_theme_color_override("font_color", UIThemeBuilder.TEXT_SECONDARY)
		vbox.add_child(desc_lbl)

		var buy_btn: Button = Button.new()
		buy_btn.custom_minimum_size = Vector2(0.0, 34.0)

		var locked_reason: String = ""
		if item_id == "hacker_deck" and hacker_lv < 1:
			locked_reason = "[Khóa] Cần Kỹ Năng Hacker Cấp 1"
		elif item_id == "glass_cutter" and has_cutter:
			locked_reason = "✓ Đã sở hữu Dao cắt kính vĩnh viễn"
		elif item_id == "stethoscope" and has_stetho:
			locked_reason = "✓ Đã sở hữu Ống nghe phá két vĩnh viễn"
		elif item_id.begins_with("armor_"):
			var target_tier: int = int(item_id.trim_prefix("armor_"))
			if armor_tier >= target_tier:
				locked_reason = "✓ Đã mặc Áo Giáp Cấp %d" % armor_tier

		if not locked_reason.is_empty():
			buy_btn.text = locked_reason
			buy_btn.disabled = true
			UIThemeBuilder.style_button(buy_btn, UIThemeBuilder.BORDER_MUTED, UIThemeBuilder.BG_DARK, 13)
		else:
			buy_btn.text = "Mua — $%d" % price
			buy_btn.disabled = (wallet < price)
			UIThemeBuilder.style_button(buy_btn, UIThemeBuilder.ACCENT_GREEN, Color(0.10, 0.23, 0.15, 0.95), 14)
			var captured_id: String = item_id
			var captured_name: String = str(entry["name"])
			var captured_price: int = price
			buy_btn.pressed.connect(func() -> void: _on_buy_shop_item(captured_id, captured_name, captured_price))

		vbox.add_child(buy_btn)
		card.add_child(vbox)
		shop_grid.add_child(card)


func purchase_shop_item_from_ui(item_id: String) -> bool:
	var entry: Dictionary = _resolve_shop_entry_from_registry(item_id, "Trang bị")
	var price: int = int(entry.get("price", 100))
	var peer_id: int = AutoloadBridge.get_local_peer_id(get_tree())
	var before_wallet: int = AutoloadBridge.get_wallet_cash(get_tree(), peer_id)
	if before_wallet < price:
		return false
	_on_buy_shop_item(item_id, String(entry.get("name", item_id)), price)
	return AutoloadBridge.get_wallet_cash(get_tree(), peer_id) < before_wallet


func _on_buy_shop_item(item_id: String, item_name: String, price: int) -> void:
	AutoloadBridge.play_ui_click(get_tree())
	var peer_id: int = AutoloadBridge.get_local_peer_id(get_tree())
	var pps: Node = AutoloadBridge.get_autoload(get_tree(), "PlayerProfileStore")
	var wallet: int = AutoloadBridge.get_wallet_cash(get_tree(), peer_id)
	if wallet < price:
		_set_feedback("Ví riêng không đủ tiền để mua %s ($%d)!" % [item_name, price], true)
		return
	if item_id == "hacker_deck" and AutoloadBridge.get_skill_level(get_tree(), peer_id, "hacker_lv") < 1:
		_set_feedback("Bạn cần nâng Skill Hacker Cấp 1 trước khi mua Máy Tính Công Nghệ Cao!", true)
		return

	if item_id.begins_with("armor_") and pps != null and pps.has_method("purchase_armor"):
		var tier_req: int = int(item_id.trim_prefix("armor_"))
		if bool(pps.call("purchase_armor", peer_id, tier_req)):
			var local_ply: Node = _find_local_player(peer_id)
			if local_ply != null and local_ply.has_method("refresh_from_profile"):
				local_ply.call("refresh_from_profile")
			_set_feedback("✓ Đã mua & mặc %s (-$%d)!" % [item_name, price], false)
			refresh_all_tabs()
			return

	if not spawn_to_van_tray:
		var reg: Node = AutoloadBridge.get_autoload(get_tree(), "GameRegistry")
		if reg != null and reg.has_method("get_item") and pps != null and pps.has_method("has_hotbar_free_slot"):
			var def_obj: Variant = reg.call("get_item", item_id)
			if def_obj != null and "occupies_hotbar" in def_obj and bool(def_obj.get("occupies_hotbar")):
				if not bool(pps.call("has_hotbar_free_slot", peer_id)):
					_set_feedback("Túi Hotbar đã đầy! Hãy cất/vứt bớt đồ hoặc bật 'Xuất ra Bàn Nhận Đồ'.", true)
					return

		if pps != null and pps.has_method("purchase_shop_item"):
			if bool(pps.call("purchase_shop_item", peer_id, item_id)):
				var local_ply2: Node = _find_local_player(peer_id)
				if local_ply2 != null and local_ply2.has_method("refresh_from_profile"):
					local_ply2.call("refresh_from_profile")
				_set_feedback("✓ Đã mua %s (-$%d) vào túi trang bị!" % [item_name, price], false)
				refresh_all_tabs()
				return
			_set_feedback("Không thể mua %s (kiểm tra túi đồ hoặc số dư Ví Riêng)!" % item_name, true)
			return

	# ChkDeliverTray enabled -> deduct wallet cash and spawn authoritatively on BOTH Host and Client!
	if not _spend_wallet_cash(pps, peer_id, price):
		_set_feedback("Không thể thanh toán từ Ví Riêng!", true)
		return

	var reg2: Node = AutoloadBridge.get_autoload(get_tree(), "GameRegistry")
	if reg2 != null and reg2.has_method("get_weapon") and pps != null:
		var w_def_obj: Variant = reg2.call("get_weapon", item_id)
		if w_def_obj != null and "is_ranged" in w_def_obj and bool(w_def_obj.get("is_ranged")):
			var msize: int = int(w_def_obj.get("mag_size"))
			var atype: String = str(w_def_obj.get("ammo_type"))
			if msize > 0:
				if (
					pps.has_method("get_magazine_ammo")
					and pps.has_method("set_magazine_ammo")
					and int(pps.call("get_magazine_ammo", peer_id, item_id)) <= 0
				):
					pps.call("set_magazine_ammo", peer_id, item_id, msize)
				elif not atype.is_empty() and pps.has_method("add_ammo"):
					pps.call("add_ammo", peer_id, atype, msize)

	_request_synced_tray_spawn(item_id, peer_id)
	var tray_dest_vi: String = (
		"Khay Tiếp Tế bên trong Xe Tải Chỉ Huy"
		if (active_command_van != null and is_instance_valid(active_command_van))
		else "Bàn Nhận Đồ cạnh máy tính"
	)
	_set_feedback(
		"Đã mua %s (-$%d): Đã xuất hàng ra %s (hàng hợp pháp, bảo toàn khi rút lui)!"
		% [item_name, price, tray_dest_vi],
		false
	)
	refresh_all_tabs()


func _spend_wallet_cash(pps: Node, peer_id: int, amount: int) -> bool:
	if pps == null:
		return false
	if pps.has_method("spend_wallet_cash"):
		return bool(pps.call("spend_wallet_cash", peer_id, amount))
	if pps.has_method("add_wallet_cash"):
		pps.call("add_wallet_cash", peer_id, -amount)
		return true
	return false


func _deliver_purchased_item(pps: Node, peer_id: int, item_id: String) -> String:
	var local_player: Node = _find_local_player(peer_id)

	if item_id.begins_with("armor_"):
		var tier: int = int(item_id.trim_prefix("armor_"))
		if pps != null and pps.has_method("set_armor_tier"):
			pps.call("set_armor_tier", peer_id, tier)
		if local_player != null and local_player.has_method("refresh_from_profile"):
			local_player.call("refresh_from_profile")
		return "Đã mặc lên người!"

	if not spawn_to_van_tray:
		if item_id == "lockpick" and pps != null and pps.has_method("add_lockpicks"):
			pps.call("add_lockpicks", peer_id, 1)
			return "Đã thêm vào Ô phụ trợ Kẹp khóa!"
		elif item_id == "ziptie" and pps != null and pps.has_method("add_zipties"):
			pps.call("add_zipties", peer_id, 1)
			return "Đã thêm vào Ô phụ trợ Dây rút!"
		elif item_id == "glass_cutter" and pps != null and pps.has_method("set_has_glass_cutter"):
			pps.call("set_has_glass_cutter", peer_id, true)
			return "Đã trang bị vào Ô phụ trợ vĩnh viễn!"
		elif item_id in ["ammo_pistol", "ammo_rifle", "ammo_50bmg"]:
			var rounds: int = 12 if item_id == "ammo_pistol" else (30 if item_id == "ammo_rifle" else 5)
			if pps != null and pps.has_method("add_ammo"):
				pps.call("add_ammo", peer_id, item_id, rounds)
				return "Đã nạp +%d viên vào kho đạn!" % rounds
		elif pps != null and pps.has_method("add_hotbar_item"):
			var slot_idx: int = int(pps.call("add_hotbar_item", peer_id, item_id))
			if slot_idx >= 0:
				if local_player != null and local_player.has_method("refresh_from_profile"):
					local_player.call("refresh_from_profile")
				return "Đã cất vào thanh Hotbar!"

	if _spawn_shop_world_item(item_id):
		return "Đã xuất hàng ra Bàn Nhận Đồ cạnh máy tính (hàng hợp pháp, có thể xếp sẵn lên Xe Tải)!"
	return "Đã nhận trang bị!"


func _request_synced_tray_spawn(item_id: String, buyer_peer_id: int) -> bool:
	var target_van: Node = null
	if active_command_van != null and is_instance_valid(active_command_van):
		target_van = active_command_van
	elif is_inside_tree() and get_tree() != null and not get_tree().get_nodes_in_group("heist_map").is_empty():
		target_van = get_tree().get_first_node_in_group("team_van")

	if target_van != null and target_van.has_method("request_supply_tray_delivery"):
		return bool(target_van.call("request_supply_tray_delivery", item_id, buyer_peer_id))

	var nm: Node = AutoloadBridge.get_autoload(get_tree(), "NetworkManager")
	var is_online: bool = (
		nm != null
		and "is_online_multiplayer" in nm
		and bool(nm.get("is_online_multiplayer"))
		and multiplayer != null
		and multiplayer.has_multiplayer_peer()
	)
	if is_online:
		if multiplayer.is_server():
			_host_execute_tray_spawn(item_id, buyer_peer_id, true)
		else:
			_rpc_request_host_tray_spawn.rpc_id(1, item_id, buyer_peer_id)
		return true

	_host_execute_tray_spawn(item_id, buyer_peer_id, false)
	return true


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_host_tray_spawn(item_id: String, buyer_peer_id: int) -> void:
	if multiplayer != null and multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id() if (multiplayer != null and multiplayer.has_multiplayer_peer()) else buyer_peer_id
	var resolved_buyer: int = sender_id if sender_id > 0 else buyer_peer_id
	_host_execute_tray_spawn(item_id, resolved_buyer, true)


func _host_execute_tray_spawn(item_id: String, buyer_peer_id: int, broadcast_rpc: bool) -> void:
	_tray_spawn_seq += 1
	var det_name: String = "ShopTrayItem_%d_%d" % [buyer_peer_id, _tray_spawn_seq]
	var base_pos: Vector3 = Vector3(-9.8, 1.15, -7.6)
	if delivery_spawn_node != null and is_instance_valid(delivery_spawn_node):
		base_pos = delivery_spawn_node.global_position
	var col_idx: int = (_tray_spawn_seq - 1) % 3
	var row_idx: int = ((_tray_spawn_seq - 1) / 3) % 3
	var spawn_pos: Vector3 = base_pos + Vector3(
		float(col_idx - 1) * 0.28,
		0.18 + float(row_idx) * 0.14,
		float(_tray_spawn_seq % 2) * 0.22 - 0.11
	)
	if broadcast_rpc and multiplayer != null and multiplayer.has_multiplayer_peer():
		_rpc_spawn_tray_item_deterministic.rpc(det_name, item_id, spawn_pos)
	else:
		_spawn_tray_item_local_deterministic(det_name, item_id, spawn_pos)


@rpc("authority", "call_local", "reliable")
func _rpc_spawn_tray_item_deterministic(det_name: String, item_id: String, world_pos: Vector3) -> void:
	_spawn_tray_item_local_deterministic(det_name, item_id, world_pos)


func _spawn_tray_item_local_deterministic(det_name: String, item_id: String, world_pos: Vector3) -> bool:
	var path: String = "res://entities/items/world_item_3d.tscn"
	if not ResourceLoader.exists(path):
		return false
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		return false
	var parent_scene: Node = get_parent()
	if parent_scene == null:
		parent_scene = get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	if parent_scene.get_node_or_null(det_name) != null:
		return true

	var inst: Node3D = ps.instantiate() as Node3D
	if inst == null:
		return false
	inst.name = det_name
	inst.set_multiplayer_authority(1)
	if inst.has_method("setup_from_item_id"):
		inst.call("setup_from_item_id", item_id, true, 0)
	else:
		inst.set("item_id", item_id)
		inst.set("is_stolen_loot", false)
		inst.set("brought_before_heist", true)

	parent_scene.add_child(inst, true)
	inst.global_position = world_pos
	return true


func _spawn_shop_world_item(item_id: String) -> bool:
	return _request_synced_tray_spawn(item_id, AutoloadBridge.get_local_peer_id(get_tree()))


func _populate_skills_tab(peer_id: int, wallet: int) -> void:
	for child: Node in skills_list.get_children():
		child.queue_free()

	var pps: Node = AutoloadBridge.get_autoload(get_tree(), "PlayerProfileStore")
	var reg: Node = AutoloadBridge.get_autoload(get_tree(), "GameRegistry")

	for sdef: Dictionary in SKILL_DEFS:
		var skey: String = str(sdef["key"])
		var max_lv: int = int(sdef["max_lv"])
		if reg != null and reg.has_method("get_skill_max_level"):
			var rmax: int = int(reg.call("get_skill_max_level", skey))
			if rmax > 0:
				max_lv = rmax
		var cur_lv: int = clampi(AutoloadBridge.get_skill_level(get_tree(), peer_id, skey), 0, max_lv)
		var up_cost: int = int(sdef["base_cost"]) + cur_lv * int(sdef["step_cost"])
		if reg != null and reg.has_method("get_skill_upgrade_cost"):
			var reg_cost: int = int(reg.call("get_skill_upgrade_cost", skey, cur_lv))
			if reg_cost > 0:
				up_cost = reg_cost
		elif pps != null and pps.has_method("get_skill_upgrade_cost"):
			var custom_cost: int = int(pps.call("get_skill_upgrade_cost", peer_id, skey))
			if custom_cost > 0:
				up_cost = custom_cost

		var row_card: PanelContainer = PanelContainer.new()
		UIThemeBuilder.style_panel(row_card, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 6, 10)

		var hbox: HBoxContainer = HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 14)

		var info_vbox: VBoxContainer = VBoxContainer.new()
		info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_vbox.add_theme_constant_override("separation", 4)

		var name_lbl: Label = Label.new()
		name_lbl.text = "%s   [Cấp %d / %d]" % [str(sdef["name"]), cur_lv, max_lv]
		name_lbl.add_theme_font_size_override("font_size", 16)
		name_lbl.add_theme_color_override(
			"font_color",
			UIThemeBuilder.ACCENT_GREEN if cur_lv >= max_lv else UIThemeBuilder.ACCENT_GOLD
		)
		info_vbox.add_child(name_lbl)

		var desc_lbl: Label = Label.new()
		desc_lbl.text = str(sdef["desc"])
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.add_theme_font_size_override("font_size", 12)
		desc_lbl.add_theme_color_override("font_color", UIThemeBuilder.TEXT_SECONDARY)
		info_vbox.add_child(desc_lbl)
		hbox.add_child(info_vbox)

		var up_btn: Button = Button.new()
		up_btn.custom_minimum_size = Vector2(195.0, 44.0)
		if cur_lv >= max_lv:
			up_btn.text = "★ ĐÃ ĐẠT TỐI ĐA"
			up_btn.disabled = true
			UIThemeBuilder.style_button(up_btn, UIThemeBuilder.ACCENT_GREEN, UIThemeBuilder.BG_DARK, 13)
		else:
			up_btn.text = "Nâng lên Cấp %d ($%d)" % [cur_lv + 1, up_cost]
			up_btn.disabled = (wallet < up_cost)
			UIThemeBuilder.style_button(up_btn, UIThemeBuilder.ACCENT_CYAN, Color(0.09, 0.20, 0.30, 0.96), 14)
			var cap_key: String = skey
			var cap_name: String = str(sdef["name"])
			var cap_cost: int = up_cost
			var cap_next: int = cur_lv + 1
			up_btn.pressed.connect(func() -> void: _on_upgrade_skill(cap_key, cap_name, cap_next, cap_cost))

		hbox.add_child(up_btn)
		row_card.add_child(hbox)
		skills_list.add_child(row_card)


func _on_upgrade_skill(skill_key: String, skill_name: String, next_lv: int, cost: int) -> void:
	AutoloadBridge.play_ui_click(get_tree())
	var peer_id: int = AutoloadBridge.get_local_peer_id(get_tree())
	var pps: Node = AutoloadBridge.get_autoload(get_tree(), "PlayerProfileStore")
	if pps == null:
		return

	var upgraded: bool = false
	if pps.has_method("purchase_skill_upgrade"):
		upgraded = bool(pps.call("purchase_skill_upgrade", peer_id, skill_key))
	else:
		if not _spend_wallet_cash(pps, peer_id, cost):
			_set_feedback("Ví riêng không đủ $%d để nâng %s!" % [cost, skill_name], true)
			return
		if pps.has_method("set_skill_level"):
			pps.call("set_skill_level", peer_id, skill_key, next_lv)
			upgraded = true

	if upgraded:
		var local_player: Node = _find_local_player(peer_id)
		if local_player != null and local_player.has_method("refresh_from_profile"):
			local_player.call("refresh_from_profile")
		_set_feedback("✓ Đã nâng %s lên Cấp %d!" % [skill_name, next_lv], false)
		refresh_all_tabs()
	else:
		_set_feedback("Không thể nâng cấp %s (kiểm tra số dư hoặc cấp tối đa)." % skill_name, true)


func _populate_maps_tab(peer_id: int, wallet: int) -> void:
	for child: Node in maps_list.get_children():
		child.queue_free()

	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var is_host: bool = AutoloadBridge.is_host_authority(get_tree())

	var c1: bool = _has_clue(gs, "secret_dossier_1")
	var c2: bool = _has_clue(gs, "secret_dossier_2")
	var c3: bool = _has_clue(gs, "secret_dossier_3")
	var clue_cnt: int = int(c1) + int(c2) + int(c3)
	clue_summary_label.text = (
		"TIẾN ĐỘ HỒ SƠ MẬT MỞ MAP ĐẶC BIỆT: %d / 3   |   [%s] Hồ Sơ #1 (Khu Ngoại Ô)   [%s] Hồ Sơ #2 (Biệt Thự)   [%s] Hồ Sơ #3 (Biệt Thự)"
		% [clue_cnt, "✓" if c1 else "✗", "✓" if c2 else "✗", "✓" if c3 else "✗"]
	)

	_add_insider_intel_card(maps_list, gs, wallet)

	var map_entries: Array[Dictionary] = [
		{
			"id": "suburb_01",
			"scene": "res://maps/suburb_01/suburb_01_map.tscn",
			"title": "MAP 1: KHU NGOẠI Ô NHỎ (Mở sẵn từ đầu)",
			"desc": "Đầu phố đỗ Xe Tải (có Nút Rút Lui Sớm) + Điểm Thu Mua Xe. Giữa phố có 3 nhà dân ngủ say + 2 Căn Nhà Giàu bảo vệ gắt (có Gara xe hơi để trộm, Camera, Két sắt, Tượng vàng & Hồ Sơ Mật #1). Cuối phố là Đồn Cảnh Sát (Buồng giam & Bàn tang vật).",
			"type": "default",
			"cost": 0,
		},
		{
			"id": "mansion_district",
			"scene": "res://maps/extra_maps/mansion_district_map.tscn",
			"title": "MAP 2: KHU BIỆT THỰ CAO CẤP (Đạt Mốc Quota 1 + Góp $800)",
			"desc": "Khu dinh thự thượng lưu (~$8,500 chiến lợi phẩm) tuần tra dày đặc bảo vệ có vũ trang & Camera chồng chéo, 3 Gara xe sang để trộm, Két sắt nặng, Ví Crypto và cất giấu Hồ Sơ Mật #2 & #3.",
			"type": "quota_cash",
			"cost": 800,
		},
		{
			"id": "secret_vault",
			"scene": "res://maps/extra_maps/secret_vault_map.tscn",
			"title": "MAP ĐẶC BIỆT: KHO BẠC NGẦM BÍ MẬT (Thu thập đủ 3/3 Hồ Sơ Mật)",
			"desc": "Không thể mua bằng tiền! Chỉ mở khóa khi cả đội thu thập đủ cả 3 Hồ Sơ Mật (#1, #2, #3). Hầm ngầm (~$12,000 chiến lợi phẩm) chứa 8 Tượng Vàng ròng, 6 Két Sắt Đại Gia, 6 Ví Crypto và lưới SWAT tinh nhuệ!",
			"type": "clues_only",
			"cost": 0,
		},
	]

	var milestones_done: int = _get_completed_milestones(gs)

	for mdata: Dictionary in map_entries:
		var mid: String = str(mdata["id"])
		var mscene: String = str(mdata["scene"])
		var mtype: String = str(mdata["type"])
		var unlocked: bool = _check_map_unlocked(gs, mid, mtype, clue_cnt)

		var card: PanelContainer = PanelContainer.new()
		var border_c: Color = UIThemeBuilder.ACCENT_GREEN if unlocked else UIThemeBuilder.BORDER_MUTED
		UIThemeBuilder.style_panel(card, UIThemeBuilder.BG_CARD, border_c, 2 if unlocked else 1, 8, 12)

		var vbox: VBoxContainer = VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 6)

		var t_lbl: Label = Label.new()
		t_lbl.text = str(mdata["title"])
		t_lbl.add_theme_font_size_override("font_size", 17)
		t_lbl.add_theme_color_override(
			"font_color",
			UIThemeBuilder.ACCENT_GREEN if unlocked else UIThemeBuilder.ACCENT_GOLD
		)
		vbox.add_child(t_lbl)

		var d_lbl: Label = Label.new()
		d_lbl.text = str(mdata["desc"])
		d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d_lbl.add_theme_font_size_override("font_size", 13)
		d_lbl.add_theme_color_override("font_color", UIThemeBuilder.TEXT_SECONDARY)
		vbox.add_child(d_lbl)

		var action_row: HBoxContainer = HBoxContainer.new()
		action_row.add_theme_constant_override("separation", 10)

		if mtype == "quota_cash" and not unlocked:
			var target_cost: int = int(mdata["cost"])
			var paid: int = _get_map_contributed_cash(gs, mid)
			var req_lbl: Label = Label.new()
			req_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var quota_ok_str: String = "✓ Đã đạt Mốc Quota 1" if milestones_done >= 1 else "✗ Cần hoàn thành Mốc Quota 1 trước"
			req_lbl.text = "%s  |  Quỹ mở Map: $%d / $%d" % [quota_ok_str, paid, target_cost]
			req_lbl.add_theme_font_size_override("font_size", 13)
			req_lbl.add_theme_color_override(
				"font_color",
				UIThemeBuilder.ACCENT_CYAN if milestones_done >= 1 else UIThemeBuilder.ACCENT_RED
			)
			action_row.add_child(req_lbl)

			var btn_100: Button = Button.new()
			btn_100.text = "Góp $100"
			btn_100.disabled = (milestones_done < 1 or wallet < 100)
			UIThemeBuilder.style_button(btn_100, UIThemeBuilder.ACCENT_GOLD, UIThemeBuilder.BG_HEADER, 13)
			btn_100.pressed.connect(func() -> void: _on_contribute_map(mid, 100))
			action_row.add_child(btn_100)

			var rem: int = maxi(target_cost - paid, 0)
			var btn_all: Button = Button.new()
			btn_all.text = "Góp đủ $%d" % rem
			btn_all.disabled = (milestones_done < 1 or rem <= 0 or wallet < rem)
			UIThemeBuilder.style_button(btn_all, UIThemeBuilder.ACCENT_GREEN, Color(0.10, 0.24, 0.16, 0.95), 13)
			btn_all.pressed.connect(func() -> void: _on_contribute_map(mid, rem))
			action_row.add_child(btn_all)

		elif mtype == "clues_only" and not unlocked:
			var lock_lbl: Label = Label.new()
			lock_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lock_lbl.text = "[Đang khóa] Tìm đủ 3 Hồ Sơ Mật trong két sắt các phi vụ trước (%d/3 đã thu thập)." % clue_cnt
			lock_lbl.add_theme_font_size_override("font_size", 13)
			lock_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_PURPLE)
			action_row.add_child(lock_lbl)

		if unlocked:
			var in_heist_now: bool = (gs != null and "is_in_heist_night" in gs and bool(gs.get("is_in_heist_night")))
			var status_ok: Label = Label.new()
			status_ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			status_ok.text = (
				"Đang thực hiện ca phi vụ đêm — Dùng Bảng Rút Lui ở cửa sau Xe Tải để về Căn cứ"
				if in_heist_now
				else "Đã mở khóa — Sẵn sàng xuất phát (21:00 -> 07:00)"
			)
			status_ok.add_theme_font_size_override("font_size", 13)
			status_ok.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_CYAN if in_heist_now else UIThemeBuilder.ACCENT_GREEN)
			action_row.add_child(status_ok)

			var btn_launch: Button = Button.new()
			btn_launch.custom_minimum_size = Vector2(260.0, 40.0)
			if in_heist_now:
				btn_launch.text = "ĐANG TRONG CA PHI VỤ ĐÊM"
				btn_launch.disabled = true
			elif is_host:
				btn_launch.text = "BẮT ĐẦU PHI VỤ ĐÊM (21:00)"
				btn_launch.disabled = false
			else:
				btn_launch.text = "Chờ Chủ Phòng (Host) chọn Map"
				btn_launch.disabled = true
			UIThemeBuilder.style_button(btn_launch, UIThemeBuilder.ACCENT_GREEN, Color(0.10, 0.28, 0.17, 0.96), 14)
			var cap_mid: String = mid
			var cap_scene: String = mscene
			btn_launch.pressed.connect(func() -> void: _on_launch_heist_map(cap_mid, cap_scene))
			action_row.add_child(btn_launch)

		vbox.add_child(action_row)
		card.add_child(vbox)
		maps_list.add_child(card)


func _has_clue(gs: Node, clue_id: String) -> bool:
	if gs == null:
		return false
	if gs.has_method("has_collected_clue"):
		return bool(gs.call("has_collected_clue", clue_id))
	return false


func _get_completed_milestones(gs: Node) -> int:
	if gs == null:
		return 0
	for prop: String in ["highest_quota_milestone_reached", "completed_quota_milestones", "current_cycle_index"]:
		if prop in gs:
			return int(gs.get(prop))
	return 0


func _get_map_contributed_cash(gs: Node, map_id: String) -> int:
	if gs == null:
		return 0
	if gs.has_method("get_map_unlock_progress"):
		return int(gs.call("get_map_unlock_progress", map_id))
	return 0


func _check_map_unlocked(gs: Node, map_id: String, map_type: String, clue_cnt: int) -> bool:
	if map_id == "suburb_01":
		return true
	if gs != null and gs.has_method("is_map_unlocked"):
		return bool(gs.call("is_map_unlocked", map_id))
	if map_type == "clues_only":
		return clue_cnt >= 3
	return false


func _on_contribute_map(map_id: String, amount: int) -> void:
	AutoloadBridge.play_ui_click(get_tree())
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var peer_id: int = AutoloadBridge.get_local_peer_id(get_tree())
	if gs == null or amount <= 0:
		return
	var ok: bool = false
	if gs.has_method("contribute_map_unlock"):
		var paid_now: int = int(gs.call("contribute_map_unlock", peer_id, map_id, amount))
		ok = paid_now > 0

	if ok:
		_set_feedback("✓ Đã đóng góp vào quỹ mở khóa bản đồ!", false)
	else:
		_set_feedback("Chưa thể góp tiền (cần hoàn thành Mốc Quota 1 và đủ tiền trong Ví Riêng).", true)
	refresh_all_tabs()


func _on_launch_heist_map(map_id: String, scene_path: String) -> void:
	AutoloadBridge.play_ui_click(get_tree())
	if not AutoloadBridge.is_host_authority(get_tree()):
		_set_feedback("Chỉ Chủ Phòng (Host) mới có thể phát lệnh khởi hành!", true)
		return
	close_terminal()
	heist_map_launched.emit(map_id)
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	if gs != null and gs.has_method("start_heist_night"):
		if bool(gs.call("start_heist_night", map_id)):
			return
	AutoloadBridge.transition_to_map(get_tree(), map_id, scene_path)


func _find_local_player(peer_id: int) -> Node:
	for node: Node in get_tree().get_nodes_in_group("players"):
		if node != null and is_instance_valid(node):
			if "peer_id" in node and int(node.get("peer_id")) == peer_id:
				return node
			if node.get_multiplayer_authority() == peer_id:
				return node
	return get_tree().get_first_node_in_group("local_player")


func _has_active_insider_intel(gs: Node) -> bool:
	if gs == null:
		return false
	if "has_insider_intel" in gs and bool(gs.get("has_insider_intel")):
		return true
	return false


func _ensure_shop_insider_intel_button() -> void:
	if _btn_shop_intel != null or chk_deliver_tray == null:
		return
	var top_bar: Node = chk_deliver_tray.get_parent()
	if top_bar == null:
		return
	_btn_shop_intel = Button.new()
	_btn_shop_intel.name = "BtnShopInsiderIntel"
	_btn_shop_intel.custom_minimum_size = Vector2(236.0, 34.0)
	_btn_shop_intel.pressed.connect(buy_insider_intel_from_ui)
	top_bar.add_child(_btn_shop_intel)


func _refresh_shop_insider_intel_button(wallet: int) -> void:
	if _btn_shop_intel == null:
		return
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var bought: bool = _has_active_insider_intel(gs)
	if bought:
		_btn_shop_intel.text = "✓ ĐÃ MUA MẬT BÁO ($80)"
		_btn_shop_intel.disabled = true
		UIThemeBuilder.style_button(_btn_shop_intel, UIThemeBuilder.ACCENT_CYAN, Color(0.08, 0.20, 0.24, 0.95), 12)
	else:
		_btn_shop_intel.text = "MẬT BÁO NỘI GIÁN — $80"
		_btn_shop_intel.disabled = (wallet < 80)
		UIThemeBuilder.style_button(_btn_shop_intel, UIThemeBuilder.ACCENT_CYAN, Color(0.08, 0.22, 0.28, 0.96), 12)


func _add_insider_intel_card(parent_list: VBoxContainer, gs: Node, wallet: int) -> void:
	var bought: bool = _has_active_insider_intel(gs)
	var icard: PanelContainer = PanelContainer.new()
	icard.name = "InsiderIntelCard"
	UIThemeBuilder.style_panel(icard, Color(0.06, 0.11, 0.16, 0.96), UIThemeBuilder.ACCENT_CYAN, 2 if bought else 1, 8, 12)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)

	var info_v: VBoxContainer = VBoxContainer.new()
	info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_v.add_theme_constant_override("separation", 4)

	var t_lbl: Label = Label.new()
	t_lbl.text = "MẬT BÁO NỘI GIÁN PHI VỤ ($80) — ĐÁNH DẤU KÉT SẮT & HỒ SƠ MẬT (25S)"
	t_lbl.add_theme_font_size_override("font_size", 15)
	t_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_CYAN)
	info_v.add_child(t_lbl)

	var d_lbl: Label = Label.new()
	d_lbl.text = "Khi vào đêm phi vụ, tự động soi sáng xuyên tường toàn bộ vị trí Két Sắt & Hồ Sơ Mật trong 25 giây đầu."
	d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d_lbl.add_theme_font_size_override("font_size", 12)
	d_lbl.add_theme_color_override("font_color", UIThemeBuilder.TEXT_SECONDARY)
	info_v.add_child(d_lbl)
	hbox.add_child(info_v)

	var btn_intel: Button = Button.new()
	btn_intel.name = "BtnBuyInsiderIntel"
	btn_intel.custom_minimum_size = Vector2(250.0, 40.0)
	if bought:
		btn_intel.text = "✓ ĐÃ CÓ MẬT BÁO ĐÊM NAY"
		btn_intel.disabled = true
		UIThemeBuilder.style_button(btn_intel, UIThemeBuilder.ACCENT_GREEN, Color(0.09, 0.22, 0.16, 0.95), 13)
	else:
		btn_intel.text = "MUA MẬT BÁO NỘI GIÁN — $80"
		btn_intel.disabled = (wallet < 80)
		UIThemeBuilder.style_button(btn_intel, UIThemeBuilder.ACCENT_CYAN, Color(0.08, 0.24, 0.30, 0.96), 13)
		btn_intel.pressed.connect(buy_insider_intel_from_ui)
	hbox.add_child(btn_intel)

	icard.add_child(hbox)
	parent_list.add_child(icard)


func buy_insider_intel_from_ui() -> bool:
	AutoloadBridge.play_ui_click(get_tree())
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var peer_id: int = AutoloadBridge.get_local_peer_id(get_tree())
	if gs == null:
		return false
	if _has_active_insider_intel(gs):
		_set_feedback("Đội đã mua Mật Báo Nội Gián cho đêm nay rồi!", false)
		return false
	var ok: bool = false
	if gs.has_method("purchase_insider_intel"):
		ok = bool(gs.call("purchase_insider_intel", peer_id))
	if ok:
		_set_feedback("✓ Đã mua Mật Báo Nội Gián (-$80)! Vị trí Két Sắt & Hồ Sơ Mật sẽ hiện xuyên tường 25s đầu đêm!", false)
		refresh_all_tabs()
		return true
	_set_feedback("Chưa đủ $80 trong Ví Riêng để mua Mật Báo Nội Gián!", true)
	refresh_all_tabs()
	return false


func _get_bounty_contracts_catalog(gs: Node) -> Array[Dictionary]:
	if gs != null and gs.has_method("get_available_bounty_contracts"):
		var raw_v: Variant = gs.call("get_available_bounty_contracts")
		if raw_v is Array and not (raw_v as Array).is_empty():
			var out: Array[Dictionary] = []
			for entry_v: Variant in (raw_v as Array):
				if entry_v is Dictionary:
					out.append(entry_v as Dictionary)
			if not out.is_empty():
				return out
	return [
		{
			"id": "contract_ghost_electronics",
			"title_vi": "HỢP ĐỒNG #1: PHI VỤ TIN TẶC BÓNG MA",
			"short_title_vi": "Tin Tặc Êm",
			"desc_vi": "Thu hồi chiến lợi phẩm >= $550 và rút lui an toàn với 0 lần bị lộ diện.",
			"stake_cost": 0,
			"reward_bonus": 220,
		},
		{
			"id": "contract_kennel_laser",
			"title_vi": "HỢP ĐỒNG #2: CHUYÊN GIA KHẮC CHẾ CHÓ & LASER",
			"short_title_vi": "Khắc Chế Chó/Laser",
			"desc_vi": "Thu hồi chiến lợi phẩm >= $650 kèm ít nhất 1 pha ru ngủ Chó Nghiệp Vụ hoặc vô hiệu hóa Laser.",
			"stake_cost": 0,
			"reward_bonus": 260,
		},
		{
			"id": "contract_kingpin_stake",
			"title_vi": "HỢP ĐỒNG #3: CƯỢC TRÙM ĐẠO CHÍCH (CỌC TRƯỚC $90)",
			"short_title_vi": "Cược Trùm",
			"desc_vi": "Đặt cọc trước $90 Ví Riêng! Thắng lớn >= $850 chiến lợi phẩm mới trong đêm & 0 lần bị lộ -> Hoàn cọc $90 + Thưởng +$420 (Thất bại mất cọc $90).",
			"stake_cost": 90,
			"reward_bonus": 420,
		},
		{
			"id": "contract_armored_ambush",
			"title_vi": "HỢP ĐỒNG #4: PHỤC KÍCH ĐOÀN XE BỌC THÉP CHỞ VÀNG",
			"short_title_vi": "Chặn Xe Vàng",
			"desc_vi": "Dùng Bàn Đinh & Đèn Khò phá tung cửa hậu ít nhất 1 Xe Bọc Thép Chở Vàng trong đêm và rút lui an toàn.",
			"stake_cost": 0,
			"reward_bonus": 280,
		},
	]


func _get_active_bounty_contract_id(gs: Node) -> String:
	if gs == null:
		return ""
	if "active_bounty_contract_id" in gs:
		var cid: String = str(gs.get("active_bounty_contract_id")).strip_edges()
		if not cid.is_empty():
			return cid
	if "active_bounty_contract" in gs and gs.get("active_bounty_contract") is Dictionary:
		return str((gs.get("active_bounty_contract") as Dictionary).get("id", "")).strip_edges()
	return ""


func _populate_contracts_tab(_peer_id: int, wallet: int) -> void:
	if contracts_list == null:
		return
	for child: Node in contracts_list.get_children():
		child.queue_free()

	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var active_cid: String = _get_active_bounty_contract_id(gs)
	var catalog: Array[Dictionary] = _get_bounty_contracts_catalog(gs)

	for c_dict: Dictionary in catalog:
		var cid: String = str(c_dict.get("id", ""))
		var title_str: String = str(c_dict.get("title_vi", c_dict.get("title", cid)))
		var desc_str: String = str(c_dict.get("desc_vi", c_dict.get("description_vi", c_dict.get("desc", ""))))
		var stake: int = int(c_dict.get("stake_cost", 0))
		var reward: int = int(c_dict.get("reward_bonus", 220))
		var is_active: bool = (cid == active_cid and not cid.is_empty())

		var card: PanelContainer = PanelContainer.new()
		card.name = "ContractCard_%s" % cid
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var border_col: Color = UIThemeBuilder.ACCENT_GREEN if is_active else (UIThemeBuilder.ACCENT_GOLD if stake > 0 else UIThemeBuilder.ACCENT_PURPLE)
		UIThemeBuilder.style_panel(card, UIThemeBuilder.BG_CARD, border_col, 2 if (is_active or stake > 0) else 1, 8, 9)

		var vbox: VBoxContainer = VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 4)

		var top_r: HBoxContainer = HBoxContainer.new()
		var t_lbl: Label = Label.new()
		t_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t_lbl.text = title_str
		t_lbl.clip_text = true
		t_lbl.add_theme_font_size_override("font_size", 14)
		t_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GREEN if is_active else (UIThemeBuilder.ACCENT_GOLD if stake > 0 else UIThemeBuilder.ACCENT_CYAN))
		top_r.add_child(t_lbl)

		var terms_lbl: Label = Label.new()
		if stake > 0:
			terms_lbl.text = "CỌC: -$%d | +$%d" % [stake, reward]
			terms_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GOLD)
		else:
			terms_lbl.text = "CỌC $0 | +$%d" % reward
			terms_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GREEN)
		terms_lbl.add_theme_font_size_override("font_size", 12)
		top_r.add_child(terms_lbl)
		vbox.add_child(top_r)

		var d_lbl: Label = Label.new()
		d_lbl.text = desc_str
		d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d_lbl.custom_minimum_size = Vector2(0.0, 36.0)
		d_lbl.add_theme_font_size_override("font_size", 12)
		d_lbl.add_theme_color_override("font_color", UIThemeBuilder.TEXT_SECONDARY)
		vbox.add_child(d_lbl)

		var btn_accept: Button = Button.new()
		btn_accept.name = "BtnAccept_%s" % cid
		btn_accept.custom_minimum_size = Vector2(0.0, 32.0)
		if is_active:
			btn_accept.text = "[ĐANG NHẬN] HỢP ĐỒNG CA ĐÊM TỚI"
			btn_accept.disabled = true
			UIThemeBuilder.style_button(btn_accept, UIThemeBuilder.ACCENT_GREEN, Color(0.09, 0.24, 0.16, 0.96), 12)
		elif stake > 0 and wallet < stake:
			btn_accept.text = "CẦN $%d TRONG VÍ RIÊNG ĐỂ ĐẶT CỌC TRÙM" % stake
			btn_accept.disabled = true
			UIThemeBuilder.style_button(btn_accept, UIThemeBuilder.BORDER_MUTED, UIThemeBuilder.BG_DARK, 12)
		else:
			btn_accept.text = ("ĐẶT CỌC -$%d & KÝ HỢP ĐỒNG (+$%d)" % [stake, reward]) if stake > 0 else ("KÝ NHẬN HỢP ĐỒNG ĐÊM (+$%d)" % reward)
			var btn_col: Color = UIThemeBuilder.ACCENT_GOLD if stake > 0 else UIThemeBuilder.ACCENT_PURPLE
			var btn_bg: Color = Color(0.24, 0.18, 0.07, 0.96) if stake > 0 else Color(0.18, 0.10, 0.26, 0.96)
			UIThemeBuilder.style_button(btn_accept, btn_col, btn_bg, 12)
			var cap_cid: String = cid
			btn_accept.pressed.connect(func() -> void: accept_bounty_contract_from_ui(cap_cid))

		vbox.add_child(btn_accept)
		card.add_child(vbox)
		contracts_list.add_child(card)


func accept_bounty_contract_from_ui(contract_id: String) -> bool:
	AutoloadBridge.play_ui_click(get_tree())
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var peer_id: int = AutoloadBridge.get_local_peer_id(get_tree())
	if gs == null:
		return false
	var ok: bool = false
	var err_reason: String = "Không thể ký hợp đồng (kiểm tra số dư tiền cọc hoặc hợp đồng đang kích hoạt)!"
	if gs.has_method("accept_bounty_contract"):
		var res_v: Variant = gs.call("accept_bounty_contract", contract_id, peer_id)
		if res_v is Dictionary:
			var rd: Dictionary = res_v as Dictionary
			ok = bool(rd.get("ok", rd.get("success", false)))
			if not ok and rd.has("reason"):
				err_reason = str(rd["reason"])
		elif typeof(res_v) == TYPE_BOOL:
			ok = bool(res_v)
	elif gs.has_method("accept_contract"):
		ok = bool(gs.call("accept_contract", contract_id))

	if ok:
		AutoloadBridge.play_sfx_ui(get_tree(), "summary_stamp", -2.5)
		_set_feedback("✓ Đã ký nhận Hợp Đồng Đêm! Hãy hoàn thành mục tiêu trước khi rút lui!", false)
		refresh_all_tabs()
		return true

	_set_feedback(err_reason, true)
	refresh_all_tabs()
	return false


func _get_van_upgrades_catalog(gs: Node) -> Array[Dictionary]:
	if gs != null and gs.has_method("get_van_upgrade_catalog"):
		var raw_v: Variant = gs.call("get_van_upgrade_catalog")
		if raw_v is Array and not (raw_v as Array).is_empty():
			var out: Array[Dictionary] = []
			for entry_v: Variant in (raw_v as Array):
				if entry_v is Dictionary:
					out.append(entry_v as Dictionary)
			if not out.is_empty():
				return out
	return [
		{
			"id": "armored_cargo_shelves",
			"display_name_vi": "Giá Đỡ Đệm Chống Sốc & Gia Cố Khoang Hàng",
			"max_level": 2,
			"costs": [160, 280],
			"description_vi": "Cấp 1: Phục hồi +15% độ mới cho đồ dễ vỡ chất lên Xe Tải + thưởng +8% hàng rút an toàn | Cấp 2: Phục hồi +30% độ mới, thưởng +15% & Hộc Khóa Bọc Thép giữ lại 1 món giá trị nhất khi cả đội bị bắt!",
		},
		{
			"id": "field_scanner_radar",
			"display_name_vi": "Radar Quét Tần Số Cảnh Sát & Nội Gián Dã Chiến",
			"max_level": 2,
			"costs": [175, 310],
			"description_vi": "Cấp 1: Anten mái xe rút ngắn thời gian cắt đuôi Sao Truy Nã nhanh hơn +20% & hiện Telemetry Truy Nã trong xe | Cấp 2: Cắt đuôi nhanh hơn +35% & tự động kích hoạt Mật Báo Nội Gián miễn phí mỗi đêm!",
		},
		{
			"id": "quick_extract_booster",
			"display_name_vi": "Động Cơ Tăng Áp & Tời Bốc Hàng Nhanh",
			"max_level": 2,
			"costs": [150, 270],
			"description_vi": "Cấp 1: Mở rộng bán kính hút đồ cốp xe hơi sang Xe Tải (6.5m -> 10.5m) + thưởng +$45 Rút Lui Nhanh | Cấp 2: Bán kính tời hút cốp xe 14.5m, bật Đèn Pha Hậu Sân Bốc Hàng & thưởng +$95 Rút Lui Nhanh!",
		},
	]


func _populate_van_upgrades_tab(_peer_id: int, wallet: int) -> void:
	if van_upgrades_list == null:
		return
	for child: Node in van_upgrades_list.get_children():
		child.queue_free()

	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var catalog: Array[Dictionary] = _get_van_upgrades_catalog(gs)

	for u_def: Dictionary in catalog:
		var uid: String = String(u_def.get("id", ""))
		var uname: String = String(u_def.get("display_name_vi", uid))
		var udesc: String = String(u_def.get("description_vi", ""))
		var max_lv: int = maxi(1, int(u_def.get("max_level", 2)))
		var cur_lv: int = 0
		if gs != null and gs.has_method("get_van_upgrade_level"):
			cur_lv = clampi(int(gs.call("get_van_upgrade_level", uid)), 0, max_lv)

		var next_cost: int = -1
		if gs != null and gs.has_method("get_van_upgrade_cost"):
			next_cost = int(gs.call("get_van_upgrade_cost", uid, cur_lv))
		elif cur_lv < max_lv and u_def.get("costs") is Array:
			var c_arr: Array = u_def.get("costs") as Array
			if cur_lv < c_arr.size():
				next_cost = int(c_arr[cur_lv])

		var row_card: PanelContainer = PanelContainer.new()
		row_card.name = "VanUpgradeCard_%s" % uid
		var border_c: Color = UIThemeBuilder.ACCENT_GREEN if cur_lv >= max_lv else (UIThemeBuilder.ACCENT_CYAN if cur_lv > 0 else UIThemeBuilder.BORDER_MUTED)
		UIThemeBuilder.style_panel(row_card, UIThemeBuilder.BG_CARD, border_c, 2 if cur_lv > 0 else 1, 8, 12)

		var hbox: HBoxContainer = HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 14)

		var info_v: VBoxContainer = VBoxContainer.new()
		info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_v.add_theme_constant_override("separation", 5)

		var title_lbl: Label = Label.new()
		title_lbl.text = "%s   [Cấp %d / %d]" % [uname, cur_lv, max_lv]
		title_lbl.add_theme_font_size_override("font_size", 16)
		title_lbl.add_theme_color_override(
			"font_color",
			UIThemeBuilder.ACCENT_GREEN if cur_lv >= max_lv else UIThemeBuilder.ACCENT_GOLD
		)
		info_v.add_child(title_lbl)

		var desc_lbl: Label = Label.new()
		desc_lbl.text = udesc
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.add_theme_font_size_override("font_size", 12)
		desc_lbl.add_theme_color_override("font_color", UIThemeBuilder.TEXT_SECONDARY)
		info_v.add_child(desc_lbl)
		hbox.add_child(info_v)

		var up_btn: Button = Button.new()
		up_btn.name = "BtnVanUpgrade_%s" % uid
		up_btn.custom_minimum_size = Vector2(220.0, 46.0)
		if cur_lv >= max_lv:
			up_btn.text = "[ĐÃ ĐẠT CẤP TỐI ĐA]"
			up_btn.disabled = true
			UIThemeBuilder.style_button(up_btn, UIThemeBuilder.ACCENT_GREEN, UIThemeBuilder.BG_DARK, 13)
		else:
			up_btn.text = "Nâng lên Cấp %d ($%d)" % [cur_lv + 1, maxi(next_cost, 0)]
			up_btn.disabled = (next_cost <= 0 or wallet < next_cost)
			UIThemeBuilder.style_button(up_btn, UIThemeBuilder.ACCENT_GREEN, Color(0.08, 0.24, 0.18, 0.96), 14)
			var cap_uid: String = uid
			var cap_uname: String = uname
			up_btn.pressed.connect(func() -> void: purchase_van_upgrade_from_ui(cap_uid, cap_uname))

		hbox.add_child(up_btn)
		row_card.add_child(hbox)
		van_upgrades_list.add_child(row_card)

	_append_van_telemetry_status_card(gs)


func _append_van_telemetry_status_card(gs: Node) -> void:
	if van_upgrades_list == null:
		return

	var target_van: Node = null
	if active_command_van != null and is_instance_valid(active_command_van):
		target_van = active_command_van
	elif is_inside_tree() and get_tree() != null:
		target_van = get_tree().get_first_node_in_group("team_van")

	var stolen_cnt: int = 0
	var stolen_val: int = 0
	var gear_cnt: int = 0
	if target_van != null and target_van.has_method("get_cargo_tally_summary"):
		var csum: Dictionary = target_van.call("get_cargo_tally_summary") as Dictionary
		stolen_cnt = int(csum.get("stolen_count", 0))
		stolen_val = int(csum.get("stolen_value", 0))
		gear_cnt = int(csum.get("gear_count", 0))

	var shelves_lv: int = 0
	var radar_lv: int = 0
	var extract_lv: int = 0
	var cond_restore: int = 0
	var sec_bonus_pct: int = 0
	var evasion_pct: int = 0
	var winch_radius: float = 6.5
	var extract_cash: int = 0
	if gs != null:
		if gs.has_method("get_van_upgrade_level"):
			shelves_lv = int(gs.call("get_van_upgrade_level", "armored_cargo_shelves"))
			radar_lv = int(gs.call("get_van_upgrade_level", "field_scanner_radar"))
			extract_lv = int(gs.call("get_van_upgrade_level", "quick_extract_booster"))
		if gs.has_method("get_van_cargo_condition_restore_pct"):
			cond_restore = roundi(float(gs.call("get_van_cargo_condition_restore_pct")))
		if gs.has_method("get_van_cargo_secured_bonus_pct"):
			sec_bonus_pct = roundi(float(gs.call("get_van_cargo_secured_bonus_pct")) * 100.0)
		if gs.has_method("get_van_wanted_evasion_speed_multiplier"):
			evasion_pct = roundi((float(gs.call("get_van_wanted_evasion_speed_multiplier")) - 1.0) * 100.0)
		if gs.has_method("get_van_trunk_unload_radius"):
			winch_radius = float(gs.call("get_van_trunk_unload_radius"))
		if gs.has_method("get_van_quick_extract_bonus_cash"):
			extract_cash = int(gs.call("get_van_quick_extract_bonus_cash"))

	var status_card: PanelContainer = PanelContainer.new()
	status_card.name = "VanTelemetryStatusCard"
	UIThemeBuilder.style_panel(status_card, Color(0.05, 0.11, 0.14, 0.96), UIThemeBuilder.ACCENT_CYAN, 2, 8, 12)

	var v_outer: VBoxContainer = VBoxContainer.new()
	v_outer.add_theme_constant_override("separation", 8)

	var hdr_row: HBoxContainer = HBoxContainer.new()
	var hdr_lbl: Label = Label.new()
	hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_lbl.text = "TRẠNG THÁI XE TẢI CHỈ HUY & KHOANG TIẾP TẾ DÃ CHIẾN"
	hdr_lbl.add_theme_font_size_override("font_size", 15)
	hdr_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_CYAN)
	hdr_row.add_child(hdr_lbl)

	var total_lv: int = shelves_lv + radar_lv + extract_lv
	var badge_lbl: Label = Label.new()
	badge_lbl.text = "[TỔNG CẤP ĐỘ NÂNG CẤP XE: %d / 6]" % total_lv
	badge_lbl.add_theme_font_size_override("font_size", 13)
	badge_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GREEN if total_lv > 0 else UIThemeBuilder.ACCENT_GOLD)
	hdr_row.add_child(badge_lbl)
	v_outer.add_child(hdr_row)

	var cols_grid: GridContainer = GridContainer.new()
	cols_grid.columns = 3
	cols_grid.add_theme_constant_override("h_separation", 12)
	cols_grid.add_theme_constant_override("v_separation", 6)

	var lockbox_txt: String = "ĐÃ KÍCH HOẠT (Bảo vệ 1 món đắt nhất)" if shelves_lv >= 2 else "Chưa lắp (Yêu cầu Kệ Hàng Cấp 2)"
	var auto_intel_txt: String = "TỰ ĐỘNG MẬT BÁO MỖI ĐÊM" if radar_lv >= 2 else ("Đang quét Telemetry Truy Nã" if radar_lv == 1 else "Chế độ cơ bản")
	var tray_mode_txt: String = "ĐANG BẬT — Xuất thẳng lên Khay Tiếp Tế trong xe" if spawn_to_van_tray else "Xuất trực tiếp vào Túi Hotbar / Đai Phụ Trợ"

	var col_specs: Array[Dictionary] = [
		{
			"title": "1. KHOANG HÀNG TRÊN XE",
			"color": UIThemeBuilder.ACCENT_GOLD,
			"body": "Chiến lợi phẩm: %d món ($%d)\nTrang bị tiếp tế: %d món hợp pháp\nKhay Tiếp Tế: %s" % [stolen_cnt, stolen_val, gear_cnt, tray_mode_txt],
		},
		{
			"title": "2. GIÁP KỆ & RADAR MÁI",
			"color": UIThemeBuilder.ACCENT_GREEN,
			"body": "Đệm phục hồi đồ dễ vỡ: +%d%% (+%d%% thưởng rút)\nHộc khóa chống Wipe: %s\nCắt đuôi Truy Nã: +%d%% (%s)" % [cond_restore, sec_bonus_pct, lockbox_txt, evasion_pct, auto_intel_txt],
		},
		{
			"title": "3. TỜI HÚT CỐP & RÚT QUÂN",
			"color": UIThemeBuilder.ACCENT_CYAN,
			"body": "Bán kính hút cốp xe hơi: %.1fm\nThưởng rút quân an toàn: +$%d\nĐèn pha sân bốc hàng: %s" % [winch_radius, extract_cash, "ĐANG SÁNG (Cấp 2)" if extract_lv >= 2 else "Mở ở Cấp 2"],
		},
	]

	for cspec: Dictionary in col_specs:
		var sub_panel: PanelContainer = PanelContainer.new()
		sub_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UIThemeBuilder.style_panel(sub_panel, Color(0.08, 0.14, 0.19, 0.94), UIThemeBuilder.BORDER_MUTED, 1, 6, 8)
		var sv: VBoxContainer = VBoxContainer.new()
		sv.add_theme_constant_override("separation", 4)
		var st: Label = Label.new()
		st.text = String(cspec["title"])
		st.add_theme_font_size_override("font_size", 13)
		st.add_theme_color_override("font_color", cspec["color"] as Color)
		sv.add_child(st)
		var sb: Label = Label.new()
		sb.text = String(cspec["body"])
		sb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sb.add_theme_font_size_override("font_size", 11)
		sb.add_theme_color_override("font_color", UIThemeBuilder.TEXT_SECONDARY)
		sv.add_child(sb)
		sub_panel.add_child(sv)
		cols_grid.add_child(sub_panel)

	v_outer.add_child(cols_grid)
	status_card.add_child(v_outer)
	van_upgrades_list.add_child(status_card)


func purchase_van_upgrade_from_ui(upgrade_id: String, upgrade_name_vi: String = "") -> bool:
	AutoloadBridge.play_ui_click(get_tree())
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var peer_id: int = AutoloadBridge.get_local_peer_id(get_tree())
	if gs == null or not gs.has_method("purchase_van_upgrade"):
		return false

	var res_v: Variant = gs.call("purchase_van_upgrade", peer_id, upgrade_id)
	var ok: bool = false
	var new_lv: int = 0
	if res_v is Dictionary:
		var rd: Dictionary = res_v as Dictionary
		ok = bool(rd.get("ok", rd.get("success", false)))
		new_lv = int(rd.get("new_level", rd.get("level", 0)))

	if ok:
		for van_n: Node in get_tree().get_nodes_in_group("team_van"):
			if van_n != null and is_instance_valid(van_n) and van_n.has_method("apply_van_upgrade"):
				van_n.call("apply_van_upgrade", upgrade_id, new_lv)
		var label_str: String = upgrade_name_vi if not upgrade_name_vi.is_empty() else upgrade_id
		_set_feedback("Đã nâng cấp Xe Tải Chỉ Huy: %s -> Cấp %d!" % [label_str, new_lv], false)
		refresh_all_tabs()
		return true

	_set_feedback("Chưa thể nâng cấp %s (kiểm tra số dư Ví Riêng hoặc cấp tối đa)!" % (upgrade_name_vi if not upgrade_name_vi.is_empty() else upgrade_id), true)
	refresh_all_tabs()
	return false
