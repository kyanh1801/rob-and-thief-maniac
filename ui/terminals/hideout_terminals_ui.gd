class_name HideoutTerminalsUI
extends CanvasLayer

signal terminal_closed
signal heist_map_launched(map_id: String)

const SHOP_CATALOG: Array[Dictionary] = [
	{"id": "bat", "cat": "Vũ khí đánh ngất", "name": "Gậy Bóng Chày", "price": 60, "desc": "Đánh ngất NPC ~60 giây (không giết)."},
	{"id": "pan", "cat": "Vũ khí đánh ngất", "name": "Chảo Gang", "price": 65, "desc": "Đập choáng ngất ragdoll ~60 giây."},
	{"id": "crowbar", "cat": "Đánh ngất & Cạy cửa", "name": "Xà Beng", "price": 90, "desc": "Đánh ngất NPC + nạy bung cửa gỗ nhanh nhưng gây tiếng ồn lớn."},
	{"id": "hammer", "cat": "Vũ khí hỗn hợp", "name": "Búa Tạ Đa Dụng", "price": 140, "desc": "1 phát bay cửa gỗ! Đập người đứng = Ngất; đập bồi người đang ngất = Khử thẳng!"},
	{"id": "knife", "cat": "Vũ khí khử êm", "name": "Dao Găm", "price": 110, "desc": "Tốc độ chém nhanh, cực êm, 3 nhát khử mục tiêu."},
	{"id": "axe", "cat": "Vũ khí hạng nặng", "name": "Rìu Chiến", "price": 180, "desc": "1 bổ bay cửa gỗ, 2 nhát bổ khử mục tiêu."},
	{"id": "katana", "cat": "Vũ khí dứt điểm", "name": "Kiếm Katana", "price": 320, "desc": "Tầm chém rộng, 1 nhát chém Oneshot khử ngay, 2 chém bay cửa."},
	{"id": "silenced_pistol", "cat": "Súng ám sát", "name": "Súng Lục Giảm Thanh", "price": 280, "desc": "Tiếng nổ rất êm. 2 viên vào thân hoặc 1 viên Headshot khử."},
	{"id": "ak47", "cat": "Súng trường", "name": "Súng Trường AK-47", "price": 450, "desc": "Xả liên thanh mạnh, bắn nát cửa mỏng. 2 viên thân / 1 Headshot (tiếng nổ lớn)."},
	{"id": "barrett_50cal", "cat": "Đại bác bắn tỉa", "name": "Barrett .50 Cal", "price": 950, "desc": "1 viên Oneshot mọi vị trí + ĐỤC XUYÊN TƯỜNG & xuyên nhiều kẻ địch (cực hợp với Ping đỏ 5s)!"},
	{"id": "ammo_pistol", "cat": "Đạn tiêu hao", "name": "Hộp Đạn Lục (x12)", "price": 35, "desc": "Tiếp thêm 12 viên đạn cho Súng lục giảm thanh."},
	{"id": "ammo_rifle", "cat": "Đạn tiêu hao", "name": "Băng Đạn Trường (x30)", "price": 55, "desc": "Tiếp thêm 30 viên đạn trường cho AK-47."},
	{"id": "ammo_50bmg", "cat": "Đạn tiêu hao", "name": "Hộp Đạn .50 BMG (x5)", "price": 120, "desc": "Tiếp thêm 5 viên đại bác xuyên tường cho Barrett .50 Cal."},
	{"id": "lockpick", "cat": "Ô phụ trợ (Tiêu hao)", "name": "Kẹp Cạy Khóa (x1)", "price": 20, "desc": "Không tốn ô Hotbar. Dùng để mở khóa cửa êm ái."},
	{"id": "ziptie", "cat": "Ô phụ trợ (Tiêu hao)", "name": "Dây Rút Nhựa (x1)", "price": 25, "desc": "Không tốn ô Hotbar. Bấm [F] trói chặt NPC đang bất tỉnh để không tỉnh lại."},
	{"id": "glass_cutter", "cat": "Ô phụ trợ (Vĩnh viễn)", "name": "Dao Cắt Kính Vĩnh Viễn", "price": 150, "desc": "Mua 1 lần dùng mãi! Cắt cửa sổ kính không phát tiếng động (chỉ mất nếu bị bắt bỏ tù không ai cứu)."},
	{"id": "medkit", "cat": "Thiết bị Hotbar", "name": "Túi Cứu Thương Medkit", "price": 80, "desc": "Tự băng bó đứng dậy khi đang bò lết (Solo/Co-op) hoặc cứu đồng đội bị gục."},
	{"id": "walkie_talkie", "cat": "Thiết bị Hotbar", "name": "Bộ Đàm Từ Xa", "price": 95, "desc": "Bền vĩnh viễn. Nhấn giữ [T] để đàm thoại giọng nói xuyên bản đồ với đồng đội."},
	{"id": "hacker_deck", "cat": "Công nghệ cao", "name": "Máy Tính Công Nghệ Cao", "price": 260, "desc": "[Cần Hacker Cấp 1] Tắt Camera, rút Thẻ ngân hàng, Ping đỏ xuyên tường 5s; Cấp 2 hack Ví Crypto & tạo Báo Động Giả!"},
	{"id": "armor_1", "cat": "Áo giáp", "name": "Áo Giáp Nhẹ Cấp 1 (15%)", "price": 150, "desc": "Mặc trực tiếp lên người — Giảm 15% sát thương nhận vào."},
	{"id": "armor_2", "cat": "Áo giáp", "name": "Áo Giáp Trung Cấp 2 (30%)", "price": 320, "desc": "Mặc trực tiếp lên người — Giảm 30% sát thương nhận vào."},
	{"id": "armor_3", "cat": "Áo giáp", "name": "Áo Giáp Hạng Nặng Cấp 3 (45%)", "price": 550, "desc": "Mặc trực tiếp lên người — Giảm 45% sát thương nhận vào."},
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

@onready var root_control: Control = $RootControl
@onready var window_card: PanelContainer = $RootControl/CenterContainer/WindowCard
@onready var wallet_header_label: Label = $RootControl/CenterContainer/WindowCard/MainVBox/HeaderRow/WalletHeaderLabel
@onready var btn_close: Button = $RootControl/CenterContainer/WindowCard/MainVBox/HeaderRow/BtnClose

@onready var btn_tab_shop: Button = $RootControl/CenterContainer/WindowCard/MainVBox/TabButtonsRow/BtnTabShop
@onready var btn_tab_skills: Button = $RootControl/CenterContainer/WindowCard/MainVBox/TabButtonsRow/BtnTabSkills
@onready var btn_tab_maps: Button = $RootControl/CenterContainer/WindowCard/MainVBox/TabButtonsRow/BtnTabMaps

@onready var shop_view: VBoxContainer = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/ShopView
@onready var chk_deliver_tray: CheckBox = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/ShopView/ShopTopBar/ChkDeliverTray
@onready var shop_grid: GridContainer = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/ShopView/ShopScroll/ShopGrid

@onready var skills_view: VBoxContainer = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/SkillsView
@onready var skills_list: VBoxContainer = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/SkillsView/SkillsScroll/SkillsList

@onready var maps_view: VBoxContainer = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/MapsView
@onready var clue_summary_label: Label = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/MapsView/ClueBanner/ClueSummaryLabel
@onready var maps_list: VBoxContainer = $RootControl/CenterContainer/WindowCard/MainVBox/ContentStack/MapsView/MapsScroll/MapsList

@onready var feedback_label: Label = $RootControl/CenterContainer/WindowCard/MainVBox/FeedbackLabel


func _ready() -> void:
	add_to_group("hideout_terminals_ui")
	_apply_base_styles()
	btn_close.pressed.connect(close_terminal)
	btn_tab_shop.pressed.connect(func() -> void: switch_tab(0))
	btn_tab_skills.pressed.connect(func() -> void: switch_tab(1))
	btn_tab_maps.pressed.connect(func() -> void: switch_tab(2))
	chk_deliver_tray.toggled.connect(func(pressed: bool) -> void: spawn_to_van_tray = pressed)
	root_control.visible = false
	is_open = false
	refresh_all_tabs()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode == KEY_ESCAPE:
			close_terminal()
			get_viewport().set_input_as_handled()


func _apply_base_styles() -> void:
	UIThemeBuilder.style_panel(window_card, UIThemeBuilder.BG_DARK, UIThemeBuilder.BORDER_WHITE, 2, 10, 16)
	UIThemeBuilder.style_button(btn_close, UIThemeBuilder.ACCENT_RED, Color(0.28, 0.10, 0.12, 0.95), 14)


func open_terminal(tab_idx: int = 0) -> void:
	is_open = true
	root_control.visible = true
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	switch_tab(tab_idx)


func close_terminal() -> void:
	is_open = false
	root_control.visible = false
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	terminal_closed.emit()


func switch_tab(tab_idx: int) -> void:
	active_tab_index = clampi(tab_idx, 0, 2)
	shop_view.visible = (active_tab_index == 0)
	skills_view.visible = (active_tab_index == 1)
	maps_view.visible = (active_tab_index == 2)

	UIThemeBuilder.style_button(
		btn_tab_shop,
		UIThemeBuilder.ACCENT_GOLD if active_tab_index == 0 else UIThemeBuilder.BORDER_MUTED,
		Color(0.22, 0.18, 0.08, 0.96) if active_tab_index == 0 else UIThemeBuilder.BG_CARD,
		15
	)
	UIThemeBuilder.style_button(
		btn_tab_skills,
		UIThemeBuilder.ACCENT_CYAN if active_tab_index == 1 else UIThemeBuilder.BORDER_MUTED,
		Color(0.08, 0.20, 0.28, 0.96) if active_tab_index == 1 else UIThemeBuilder.BG_CARD,
		15
	)
	UIThemeBuilder.style_button(
		btn_tab_maps,
		UIThemeBuilder.ACCENT_GREEN if active_tab_index == 2 else UIThemeBuilder.BORDER_MUTED,
		Color(0.09, 0.24, 0.16, 0.96) if active_tab_index == 2 else UIThemeBuilder.BG_CARD,
		15
	)
	refresh_all_tabs()


func refresh_all_tabs() -> void:
	var peer_id: int = AutoloadBridge.get_local_peer_id(get_tree())
	var wallet: int = AutoloadBridge.get_wallet_cash(get_tree(), peer_id)
	var cut_pct: int = AutoloadBridge.get_cut_percent_display(get_tree(), peer_id)
	wallet_header_label.text = "💰 Ví Riêng: $%d  |  Hoa Hồng: %d%%" % [wallet, cut_pct]
	_populate_shop_tab(peer_id, wallet)
	_populate_skills_tab(peer_id, wallet)
	_populate_maps_tab(peer_id, wallet)


func _set_feedback(msg: String, is_err: bool = false) -> void:
	if feedback_label != null:
		feedback_label.text = msg
		feedback_label.modulate = UIThemeBuilder.ACCENT_RED if is_err else UIThemeBuilder.ACCENT_GREEN


func _resolve_shop_price(item_id: String, default_price: int) -> int:
	var reg: Node = AutoloadBridge.get_autoload(get_tree(), "GameRegistry")
	if reg != null:
		if item_id.begins_with("armor_") and reg.has_method("get_armor_price"):
			var tier: int = int(item_id.trim_prefix("armor_"))
			var ap: int = int(reg.call("get_armor_price", tier))
			if ap > 0:
				return ap
		if reg.has_method("get_item"):
			var obj: Variant = reg.call("get_item", item_id)
			if obj != null and "shop_price" in obj and int(obj.get("shop_price")) > 0:
				return int(obj.get("shop_price"))
		if reg.has_method("get_weapon"):
			var wobj: Variant = reg.call("get_weapon", item_id)
			if wobj != null and "shop_price" in wobj and int(wobj.get("shop_price")) > 0:
				return int(wobj.get("shop_price"))
	return default_price


func _populate_shop_tab(peer_id: int, wallet: int) -> void:
	for child: Node in shop_grid.get_children():
		child.queue_free()

	var hacker_lv: int = AutoloadBridge.get_skill_level(get_tree(), peer_id, "hacker_lv")
	var armor_tier: int = AutoloadBridge.get_armor_tier(get_tree(), peer_id)
	var utils: Dictionary = AutoloadBridge.get_utility_counts(get_tree(), peer_id)
	var has_cutter: bool = bool(utils["has_glass_cutter"])

	for entry: Dictionary in SHOP_CATALOG:
		var item_id: String = str(entry["id"])
		var price: int = _resolve_shop_price(item_id, int(entry["price"]))
		var card: PanelContainer = PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UIThemeBuilder.style_panel(card, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 6, 10)

		var vbox: VBoxContainer = VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 5)

		var top_row: HBoxContainer = HBoxContainer.new()
		var title_lbl: Label = Label.new()
		title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_lbl.text = "%s" % str(entry["name"])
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
		desc_lbl.custom_minimum_size = Vector2(360.0, 38.0)
		desc_lbl.add_theme_font_size_override("font_size", 12)
		desc_lbl.add_theme_color_override("font_color", UIThemeBuilder.TEXT_SECONDARY)
		vbox.add_child(desc_lbl)

		var buy_btn: Button = Button.new()
		buy_btn.custom_minimum_size = Vector2(0.0, 34.0)

		var locked_reason: String = ""
		if item_id == "hacker_deck" and hacker_lv < 1:
			locked_reason = "🔒 Cần học Skill Hacker Cấp 1"
		elif item_id == "glass_cutter" and has_cutter:
			locked_reason = "✓ Đã sở hữu Dao cắt kính vĩnh viễn"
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


func _on_buy_shop_item(item_id: String, item_name: String, price: int) -> void:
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

	if not spawn_to_van_tray and pps != null and pps.has_method("purchase_shop_item"):
		if bool(pps.call("purchase_shop_item", peer_id, item_id)):
			var local_ply2: Node = _find_local_player(peer_id)
			if local_ply2 != null and local_ply2.has_method("refresh_from_profile"):
				local_ply2.call("refresh_from_profile")
			_set_feedback("✓ Đã mua %s (-$%d) vào túi trang bị!" % [item_name, price], false)
			refresh_all_tabs()
			return

	# Deduct cash from personal wallet ONLY (never touches shared Quota!) and spawn on Hideout tray
	if not _spend_wallet_cash(pps, peer_id, price):
		_set_feedback("Không thể thanh toán từ Ví Riêng!", true)
		return

	var delivered_desc: String = _deliver_purchased_item(pps, peer_id, item_id)
	_set_feedback("✓ Đã mua %s (-$%d): %s" % [item_name, price, delivered_desc], false)
	refresh_all_tabs()


func _spend_wallet_cash(pps: Node, peer_id: int, amount: int) -> bool:
	if pps == null:
		return false
	if pps.has_method("spend_wallet_cash"):
		return bool(pps.call("spend_wallet_cash", peer_id, amount))
	if pps.has_method("try_spend_cash"):
		return bool(pps.call("try_spend_cash", peer_id, amount))
	if pps.has_method("add_wallet_cash"):
		pps.call("add_wallet_cash", peer_id, -amount)
		return true
	if pps.has_method("set_wallet_cash") and pps.has_method("get_wallet_cash"):
		var cur: int = int(pps.call("get_wallet_cash", peer_id))
		if cur < amount:
			return false
		pps.call("set_wallet_cash", peer_id, cur - amount)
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
		if item_id == "lockpick":
			if pps != null and pps.has_method("add_lockpicks"):
				pps.call("add_lockpicks", peer_id, 1)
				return "Đã thêm vào Ô phụ trợ Kẹp khóa!"
		elif item_id == "ziptie":
			if pps != null and pps.has_method("add_zipties"):
				pps.call("add_zipties", peer_id, 1)
				return "Đã thêm vào Ô phụ trợ Dây rút!"
		elif item_id == "glass_cutter":
			if pps != null and pps.has_method("set_has_glass_cutter"):
				pps.call("set_has_glass_cutter", peer_id, true)
				return "Đã trang bị vào Ô phụ trợ vĩnh viễn!"
			elif pps != null and pps.has_method("grant_glass_cutter"):
				pps.call("grant_glass_cutter", peer_id)
				return "Đã trang bị vào Ô phụ trợ vĩnh viễn!"
		elif item_id in ["ammo_pistol", "ammo_rifle", "ammo_50bmg"]:
			var rounds: int = 12
			if item_id == "ammo_rifle":
				rounds = 30
			elif item_id == "ammo_50bmg":
				rounds = 5
			if local_player != null and local_player.has_method("add_ammo_reserve"):
				local_player.call("add_ammo_reserve", item_id, rounds)
				return "Đã nạp +%d viên vào kho đạn!" % rounds
			if pps != null and pps.has_method("add_ammo"):
				pps.call("add_ammo", peer_id, item_id, rounds)
				return "Đã nạp +%d viên vào kho đạn!" % rounds
		else:
			if pps != null:
				for hm: String in ["add_hotbar_item", "try_add_hotbar_item", "give_item"]:
					if pps.has_method(hm):
						var added: Variant = pps.call(hm, peer_id, item_id)
						if typeof(added) != TYPE_BOOL or bool(added):
							if local_player != null and local_player.has_method("refresh_from_profile"):
								local_player.call("refresh_from_profile")
							return "Đã cất vào thanh Hotbar!"

	# Spawn physical shop item (is_stolen_loot = false, brought_before_heist = true) on Hideout tray
	if _spawn_shop_world_item(item_id):
		return "Đã xuất hàng ra Bàn Nhận Đồ cạnh máy tính (hàng hợp pháp, có thể xếp sẵn lên Xe Tải)!"
	return "Đã nhận trang bị!"


func _spawn_shop_world_item(item_id: String) -> bool:
	var path: String = "res://entities/items/world_item_3d.tscn"
	if not ResourceLoader.exists(path):
		return false
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		return false
	var inst: Node3D = ps.instantiate() as Node3D
	if inst == null:
		return false
	if inst.has_method("setup_from_item_id"):
		inst.call("setup_from_item_id", item_id, true, 0)
	else:
		inst.set("item_id", item_id)
		inst.set("is_stolen_loot", false)
		inst.set("brought_before_heist", true)

	var parent_scene: Node = get_tree().current_scene
	if parent_scene == null:
		parent_scene = get_tree().root
	parent_scene.add_child(inst)

	if delivery_spawn_node != null and is_instance_valid(delivery_spawn_node):
		var jitter: Vector3 = Vector3(randf_range(-0.35, 0.35), 0.25, randf_range(-0.25, 0.25))
		inst.global_position = delivery_spawn_node.global_position + jitter
	else:
		inst.global_position = Vector3(-2.5, 1.2, -1.5)
	return true


func _populate_skills_tab(peer_id: int, wallet: int) -> void:
	for child: Node in skills_list.get_children():
		child.queue_free()

	var pps: Node = AutoloadBridge.get_autoload(get_tree(), "PlayerProfileStore")

	for sdef: Dictionary in SKILL_DEFS:
		var skey: String = str(sdef["key"])
		var max_lv: int = int(sdef["max_lv"])
		var cur_lv: int = clampi(AutoloadBridge.get_skill_level(get_tree(), peer_id, skey), 0, max_lv)
		var up_cost: int = int(sdef["base_cost"]) + cur_lv * int(sdef["step_cost"])
		var reg: Node = AutoloadBridge.get_autoload(get_tree(), "GameRegistry")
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
	var peer_id: int = AutoloadBridge.get_local_peer_id(get_tree())
	var pps: Node = AutoloadBridge.get_autoload(get_tree(), "PlayerProfileStore")
	if pps == null:
		return

	var upgraded: bool = false
	if pps.has_method("purchase_skill_upgrade"):
		upgraded = bool(pps.call("purchase_skill_upgrade", peer_id, skey_or_id(skill_key)))
	elif pps.has_method("try_upgrade_skill"):
		upgraded = bool(pps.call("try_upgrade_skill", peer_id, skill_key))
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
		"📂 TIẾN ĐỘ HỒ SƠ MẬT MỞ MAP ĐẶC BIỆT: %d / 3   |   [%s] Hồ Sơ #1 (Khu Ngoại Ô)   [%s] Hồ Sơ #2 (Biệt Thự)   [%s] Hồ Sơ #3 (Biệt Thự)"
		% [clue_cnt, "✓" if c1 else "✗", "✓" if c2 else "✗", "✓" if c3 else "✗"]
	)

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
			"desc": "Khu dinh thự thượng lưu tuần tra dày đặc bảo vệ có vũ trang & Camera chồng chéo, nhiều Gara xe sang để trộm, Két sắt nặng, Ví Crypto và cất giấu Hồ Sơ Mật #2 & #3.",
			"type": "quota_cash",
			"cost": 800,
		},
		{
			"id": "secret_vault",
			"scene": "res://maps/extra_maps/secret_vault_map.tscn",
			"title": "MAP ĐẶC BIỆT: KHO BẠC NGẦM BÍ MẬT (Thu thập đủ 3/3 Hồ Sơ Mật)",
			"desc": "Không thể mua bằng tiền! Chỉ mở khóa khi cả đội thu thập đủ cả 3 Hồ Sơ Mật (#1, #2, #3). Hầm ngầm chứa đầy Tượng Vàng ròng, Két Sắt Đại Gia, Ví Crypto cấp cao và lưới laser SWAT tinh nhuệ!",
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
			lock_lbl.text = "🔒 Đang khóa — Hãy tìm đủ 3 Hồ Sơ Mật trong két sắt các phi vụ trước (%d/3 đã thu thập)." % clue_cnt
			lock_lbl.add_theme_font_size_override("font_size", 13)
			lock_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_PURPLE)
			action_row.add_child(lock_lbl)

		if unlocked:
			var status_ok: Label = Label.new()
			status_ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			status_ok.text = "✓ Đã mở khóa — Sẵn sàng xuất phát (21:00 -> 07:00)"
			status_ok.add_theme_font_size_override("font_size", 13)
			status_ok.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GREEN)
			action_row.add_child(status_ok)

			var btn_launch: Button = Button.new()
			btn_launch.custom_minimum_size = Vector2(260.0, 40.0)
			if is_host:
				btn_launch.text = "🚐 BẮT ĐẦU PHI VỤ ĐÊM (21:00)"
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
	if gs.has_method("has_clue"):
		return bool(gs.call("has_clue", clue_id))
	for prop: String in ["collected_clues", "clues_collected"]:
		if prop in gs:
			var raw: Variant = gs.get(prop)
			if typeof(raw) == TYPE_ARRAY:
				return (raw as Array).has(clue_id)
			if typeof(raw) == TYPE_DICTIONARY:
				return bool((raw as Dictionary).get(clue_id, false))
	return false


func skey_or_id(skill_key: String) -> String:
	return skill_key


func _get_completed_milestones(gs: Node) -> int:
	if gs == null:
		return 0
	for prop: String in ["highest_quota_milestone_reached", "completed_quota_milestones", "quota_milestones_cleared", "current_cycle_index"]:
		if prop in gs:
			return int(gs.get(prop))
	return 0


func _get_map_contributed_cash(gs: Node, map_id: String) -> int:
	if gs == null:
		return 0
	if gs.has_method("get_map_unlock_progress"):
		return int(gs.call("get_map_unlock_progress", map_id))
	if gs.has_method("get_map_unlock_contribution"):
		return int(gs.call("get_map_unlock_contribution", map_id))
	for prop: String in ["map_unlock_contributions", "map_contributions"]:
		if prop in gs and typeof(gs.get(prop)) == TYPE_DICTIONARY:
			var d: Dictionary = gs.get(prop)
			return int(d.get(map_id, 0))
	return 0


func _check_map_unlocked(gs: Node, map_id: String, map_type: String, clue_cnt: int) -> bool:
	if map_id == "suburb_01":
		return true
	if gs != null:
		for m: String in ["is_map_unlocked", "has_unlocked_map"]:
			if gs.has_method(m):
				return bool(gs.call(m, map_id))
	if map_type == "clues_only":
		return clue_cnt >= 3
	return false


func _on_contribute_map(map_id: String, amount: int) -> void:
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
