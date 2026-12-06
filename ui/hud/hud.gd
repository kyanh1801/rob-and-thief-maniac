class_name GameHUD
extends CanvasLayer

const ARMOR_DR_TABLE: Array[int] = [0, 15, 30, 45]

@onready var wanted_card: PanelContainer = $RootControl/TopCenterAnchor/WantedCard
@onready var stars_label: Label = $RootControl/TopCenterAnchor/WantedCard/VBox/StarsLabel
@onready var wanted_sub_label: Label = $RootControl/TopCenterAnchor/WantedCard/VBox/WantedSubLabel

@onready var economy_card: PanelContainer = $RootControl/TopRightCard
@onready var clock_label: Label = $RootControl/TopRightCard/VBox/ClockRow/ClockLabel
@onready var day_mode_label: Label = $RootControl/TopRightCard/VBox/ClockRow/DayModeLabel
@onready var quota_label: Label = $RootControl/TopRightCard/VBox/QuotaLabel
@onready var quota_bar: ProgressBar = $RootControl/TopRightCard/VBox/QuotaBar
@onready var wallet_cut_label: Label = $RootControl/TopRightCard/VBox/WalletCutLabel

@onready var status_card: PanelContainer = $RootControl/BottomLeftCard
@onready var stance_label: Label = $RootControl/BottomLeftCard/VBox/StanceLabel
@onready var hp_label: Label = $RootControl/BottomLeftCard/VBox/HpRow/HpLabel
@onready var hp_bar: ProgressBar = $RootControl/BottomLeftCard/VBox/HpRow/HpBar
@onready var armor_label: Label = $RootControl/BottomLeftCard/VBox/ArmorRow/ArmorLabel
@onready var armor_bar: ProgressBar = $RootControl/BottomLeftCard/VBox/ArmorRow/ArmorBar
@onready var stamina_label: Label = $RootControl/BottomLeftCard/VBox/StaminaRow/StaminaLabel
@onready var stamina_bar: ProgressBar = $RootControl/BottomLeftCard/VBox/StaminaRow/StaminaBar
@onready var mic_label: Label = $RootControl/BottomLeftCard/VBox/MicRow/MicLabel
@onready var mic_bar: ProgressBar = $RootControl/BottomLeftCard/VBox/MicRow/MicBar
@onready var mic_warn_label: Label = $RootControl/BottomLeftCard/VBox/MicWarnLabel

@onready var hotbar_card: PanelContainer = $RootControl/BottomCenterAnchor/HotbarBarCard
@onready var hotbar_slots_row: HBoxContainer = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/HotbarSlotsRow
@onready var util_lockpick_panel: PanelContainer = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/UtilityRow/UtilLockpick
@onready var util_lockpick_label: Label = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/UtilityRow/UtilLockpick/Label
@onready var util_ziptie_panel: PanelContainer = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/UtilityRow/UtilZiptie
@onready var util_ziptie_label: Label = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/UtilityRow/UtilZiptie/Label
@onready var util_glass_panel: PanelContainer = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/UtilityRow/UtilGlassCutter
@onready var util_glass_label: Label = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/UtilityRow/UtilGlassCutter/Label

@onready var prompt_card: PanelContainer = $RootControl/CenterOverlay/PromptCard
@onready var prompt_label: Label = $RootControl/CenterOverlay/PromptCard/VBox/PromptMainLabel
@onready var sub_hints_label: Label = $RootControl/CenterOverlay/PromptCard/VBox/PromptHintsLabel
@onready var toast_card: PanelContainer = $RootControl/CenterOverlay/ToastCard
@onready var toast_label: Label = $RootControl/CenterOverlay/ToastCard/ToastLabel
@onready var carry_obscure_rect: ColorRect = $RootControl/CarryObscureBanner

@onready var chat_card: PanelContainer = $RootControl/BottomRightChatCard
@onready var chat_log: RichTextLabel = $RootControl/BottomRightChatCard/VBox/ChatLog
@onready var chat_input: LineEdit = $RootControl/BottomRightChatCard/VBox/ChatInputRow/ChatInput
@onready var btn_send_chat: Button = $RootControl/BottomRightChatCard/VBox/ChatInputRow/BtnSendChat

var _slot_panels: Array[PanelContainer] = []
var _slot_labels: Array[Label] = []
var _built_slot_count: int = 0
var _external_prompt_override: String = ""
var _external_prompt_timer: float = 0.0
var _toast_timer: float = 0.0
var _chat_open: bool = false
var _flash_accum: float = 0.0


func _ready() -> void:
	add_to_group("hud")
	_apply_styles()
	_rebuild_hotbar_slots(5)
	toast_card.visible = false
	carry_obscure_rect.visible = false
	chat_input.text_submitted.connect(_on_chat_submitted)
	btn_send_chat.pressed.connect(func() -> void: _on_chat_submitted(chat_input.text))
	var nm: Node = AutoloadBridge.get_autoload(get_tree(), "NetworkManager")
	if nm != null and nm.has_signal("chat_message_received"):
		nm.connect("chat_message_received", _on_network_chat_received)
	post_system_chat("Hệ thống: Chào mừng tới Rob and thief! Bấm [Enter] để chat nhóm.")


func _apply_styles() -> void:
	UIThemeBuilder.style_panel(wanted_card, UIThemeBuilder.BG_DARK, UIThemeBuilder.BORDER_WHITE, 2, 6, 8)
	UIThemeBuilder.style_panel(economy_card, UIThemeBuilder.BG_DARK, UIThemeBuilder.BORDER_WHITE, 2, 6, 10)
	UIThemeBuilder.style_panel(status_card, UIThemeBuilder.BG_DARK, UIThemeBuilder.BORDER_WHITE, 2, 6, 10)
	UIThemeBuilder.style_panel(hotbar_card, UIThemeBuilder.BG_DARK, UIThemeBuilder.BORDER_WHITE, 2, 6, 8)
	UIThemeBuilder.style_panel(prompt_card, Color(0.04, 0.06, 0.10, 0.86), UIThemeBuilder.BORDER_WHITE, 2, 6, 8)
	UIThemeBuilder.style_panel(toast_card, Color(0.14, 0.08, 0.08, 0.92), UIThemeBuilder.ACCENT_GOLD, 2, 6, 10)
	UIThemeBuilder.style_panel(chat_card, Color(0.04, 0.06, 0.10, 0.80), UIThemeBuilder.BORDER_MUTED, 1, 6, 8)

	UIThemeBuilder.style_panel(util_lockpick_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.ACCENT_GOLD, 1, 5, 6)
	UIThemeBuilder.style_panel(util_ziptie_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.ACCENT_CYAN, 1, 5, 6)
	UIThemeBuilder.style_panel(util_glass_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 5, 6)

	UIThemeBuilder.style_progress_bar(quota_bar, UIThemeBuilder.ACCENT_GOLD)
	UIThemeBuilder.style_progress_bar(hp_bar, UIThemeBuilder.ACCENT_RED)
	UIThemeBuilder.style_progress_bar(armor_bar, UIThemeBuilder.ACCENT_CYAN)
	UIThemeBuilder.style_progress_bar(stamina_bar, UIThemeBuilder.ACCENT_GREEN)
	UIThemeBuilder.style_progress_bar(mic_bar, UIThemeBuilder.ACCENT_GREEN)

	UIThemeBuilder.style_line_edit(chat_input, 13)
	UIThemeBuilder.style_button(btn_send_chat, UIThemeBuilder.BORDER_WHITE, UIThemeBuilder.BG_HEADER, 13)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			if key_ev.keycode == KEY_ENTER or key_ev.keycode == KEY_KP_ENTER:
				if not _chat_open and not _is_terminal_open():
					_set_chat_focus(true)
					get_viewport().set_input_as_handled()
			elif key_ev.keycode == KEY_ESCAPE and _chat_open:
				_set_chat_focus(false)
				get_viewport().set_input_as_handled()


func _is_terminal_open() -> bool:
	var term: Node = get_tree().get_first_node_in_group("hideout_terminals_ui")
	if term != null and "is_open" in term:
		return bool(term.get("is_open"))
	return false


func _set_chat_focus(open_chat: bool) -> void:
	_chat_open = open_chat
	if open_chat:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		chat_input.grab_focus()
	else:
		chat_input.release_focus()
		if not _is_terminal_open():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	_flash_accum += delta
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			toast_card.visible = false
	if _external_prompt_timer > 0.0:
		_external_prompt_timer -= delta
		if _external_prompt_timer <= 0.0:
			_external_prompt_override = ""

	var peer_id: int = AutoloadBridge.get_local_peer_id(get_tree())
	var local_player: Node = _find_local_player(peer_id)

	_update_wanted_stars()
	_update_clock_and_economy(peer_id)
	_update_player_vitals_and_mic(peer_id, local_player)
	_update_hotbar_and_utilities(peer_id, local_player)
	_update_contextual_prompts(local_player)


func _find_local_player(peer_id: int) -> Node:
	var candidates: Array[Node] = get_tree().get_nodes_in_group("players")
	for node: Node in candidates:
		if node == null or not is_instance_valid(node):
			continue
		if "peer_id" in node and int(node.get("peer_id")) == peer_id:
			return node
		if node.get_multiplayer_authority() == peer_id:
			return node
	if candidates.size() == 1:
		return candidates[0]
	var direct_local: Node = get_tree().get_first_node_in_group("local_player")
	return direct_local


func _update_wanted_stars() -> void:
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var stars: int = 0
	if gs != null:
		if gs.has_method("get_wanted_stars"):
			stars = int(gs.call("get_wanted_stars"))
		elif "wanted_stars" in gs:
			stars = int(gs.get("wanted_stars"))
	stars = clampi(stars, 0, 3)

	var star_text: String = ""
	for i: int in range(3):
		star_text += "★ " if i < stars else "☆ "
	stars_label.text = star_text.strip_edges()

	if stars == 0:
		stars_label.modulate = Color(0.82, 0.88, 0.96, 0.95)
		wanted_sub_label.text = "0 Sao: Khu phố bình thường"
		wanted_sub_label.modulate = UIThemeBuilder.TEXT_SECONDARY
	elif stars == 1:
		stars_label.modulate = UIThemeBuilder.ACCENT_GOLD
		wanted_sub_label.text = "1 Sao: Cảnh sát tuần tra đang kiểm tra!"
		wanted_sub_label.modulate = UIThemeBuilder.ACCENT_GOLD
	elif stars == 2:
		stars_label.modulate = Color(1.0, 0.52, 0.18, 1.0)
		wanted_sub_label.text = "2 Sao: Cảnh sát mang súng điện & còng tay vây bắt!"
		wanted_sub_label.modulate = Color(1.0, 0.58, 0.25, 1.0)
	else:
		var pulse: float = 0.65 + 0.35 * absf(sin(_flash_accum * 7.0))
		stars_label.modulate = Color(1.0, 0.22 * pulse, 0.22 * pulse, 1.0)
		wanted_sub_label.text = "3 Sao: SWAT! Đặc nhiệm hạng nặng xuất kích!"
		wanted_sub_label.modulate = Color(1.0, 0.30, 0.30, 1.0)


func _update_clock_and_economy(peer_id: int) -> void:
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var clock_str: String = "BAN NGÀY — CĂN CỨ"
	var day_num: int = 1
	var quota_cur: int = 0
	var quota_target: int = 300
	var hardcore: bool = AutoloadBridge.is_hardcore_mode(get_tree())

	if gs != null:
		var in_night: bool = false
		if "is_in_heist_night" in gs:
			in_night = bool(gs.get("is_in_heist_night"))
		elif "is_heist_active" in gs:
			in_night = bool(gs.get("is_heist_active"))
		if in_night and gs.has_method("get_formatted_clock"):
			clock_str = "ĐÊM %s -> 07:00" % str(gs.call("get_formatted_clock"))
		if "current_day_in_cycle" in gs:
			day_num = clampi(int(gs.get("current_day_in_cycle")), 1, 3)
		elif "current_day" in gs:
			day_num = clampi(int(gs.get("current_day")), 1, 3)
		if "current_quota_progress" in gs:
			quota_cur = int(gs.get("current_quota_progress"))
		if "current_quota_target" in gs:
			quota_target = maxi(int(gs.get("current_quota_target")), 1)
		elif gs.has_method("refresh_quota_target"):
			quota_target = maxi(int(gs.call("refresh_quota_target")), 1)

	clock_label.text = "🕒 %s" % clock_str
	var mode_tag: String = "HARDCORE" if hardcore else "THƯỜNG"
	day_mode_label.text = "Ngày %d/3 [%s]" % [day_num, mode_tag]
	day_mode_label.modulate = UIThemeBuilder.ACCENT_RED if hardcore else UIThemeBuilder.ACCENT_CYAN

	quota_label.text = "Quota Nhóm: $%d / $%d" % [quota_cur, quota_target]
	quota_bar.max_value = float(maxi(quota_target, 1))
	quota_bar.value = float(clampi(quota_cur, 0, quota_target))

	var wallet: int = AutoloadBridge.get_wallet_cash(get_tree(), peer_id)
	var cut_pct: int = AutoloadBridge.get_cut_percent_display(get_tree(), peer_id)
	wallet_cut_label.text = "Ví Riêng: $%d  |  Hoa Hồng: %d%%" % [wallet, cut_pct]


func _update_player_vitals_and_mic(peer_id: int, local_player: Node) -> void:
	var hp_cur: float = 100.0
	var hp_max: float = 100.0
	var stam_cur: float = 100.0
	var stam_max: float = 100.0 + 25.0 * float(AutoloadBridge.get_skill_level(get_tree(), peer_id, "stamina_lv"))
	var stance_vi: String = "Đứng bình thường"
	var is_carrying_heavy: bool = false

	if local_player != null:
		if "current_hp" in local_player:
			hp_cur = float(local_player.get("current_hp"))
		elif "hp" in local_player:
			hp_cur = float(local_player.get("hp"))
		if "max_hp" in local_player:
			hp_max = maxf(float(local_player.get("max_hp")), 1.0)
		if "current_stamina" in local_player:
			stam_cur = float(local_player.get("current_stamina"))
		elif "stamina" in local_player:
			stam_cur = float(local_player.get("stamina"))
		if "max_stamina" in local_player:
			stam_max = maxf(float(local_player.get("max_stamina")), 1.0)

		if local_player.has_method("get_stance_display_vi"):
			stance_vi = str(local_player.call("get_stance_display_vi"))
		else:
			stance_vi = _derive_stance_text(local_player)

		if "carried_heavy_node" in local_player and local_player.get("carried_heavy_node") != null:
			is_carrying_heavy = true
		elif "is_carrying_heavy" in local_player and bool(local_player.get("is_carrying_heavy")):
			is_carrying_heavy = true

	carry_obscure_rect.visible = is_carrying_heavy
	stance_label.text = "Tư thế: %s" % stance_vi

	hp_bar.max_value = hp_max
	hp_bar.value = clampf(hp_cur, 0.0, hp_max)
	hp_label.text = "Máu: %d / %d" % [roundi(hp_cur), roundi(hp_max)]

	var armor_tier: int = clampi(AutoloadBridge.get_armor_tier(get_tree(), peer_id), 0, 3)
	var armor_dr: int = ARMOR_DR_TABLE[armor_tier]
	armor_bar.max_value = 45.0
	armor_bar.value = float(armor_dr)
	armor_label.text = "Giáp Cấp %d (%d%% Giảm ST)" % [armor_tier, armor_dr]

	stamina_bar.max_value = stam_max
	stamina_bar.value = clampf(stam_cur, 0.0, stam_max)
	stamina_label.text = "Thể lực: %d / %d" % [roundi(stam_cur), roundi(stam_max)]

	# Live Mic Loudness / Noise Meter
	var vrb: Node = AutoloadBridge.get_autoload(get_tree(), "VoiceRadioBus")
	var mic_norm: float = 0.0
	var radio_active: bool = Input.is_action_pressed("push_to_radio")
	var is_loud: bool = false
	if vrb != null:
		if "current_mic_normalized" in vrb:
			mic_norm = clampf(float(vrb.get("current_mic_normalized")), 0.0, 1.0)
		elif vrb.has_method("get_mic_level_normalized"):
			mic_norm = clampf(float(vrb.call("get_mic_level_normalized")), 0.0, 1.0)
		if "is_radio_transmitting" in vrb:
			radio_active = bool(vrb.get("is_radio_transmitting"))
		if "is_speaking_loudly" in vrb:
			is_loud = bool(vrb.get("is_speaking_loudly"))
		else:
			is_loud = mic_norm >= 0.45

	mic_bar.max_value = 100.0
	mic_bar.value = mic_norm * 100.0
	var radio_txt: String = " [Bộ đàm ĐANG PHÁT]" if radio_active else ""
	mic_label.text = "🎙 Độ Ồn Mic: %d%%%s" % [roundi(mic_norm * 100.0), radio_txt]
	if is_loud:
		UIThemeBuilder.style_progress_bar(mic_bar, UIThemeBuilder.ACCENT_RED)
		mic_warn_label.visible = true
		mic_warn_label.text = "⚠ CẢNH BÁO: BẠN ĐANG NÓI QUÁ TO! NPC SẼ NGHE THẤY!"
	else:
		UIThemeBuilder.style_progress_bar(mic_bar, UIThemeBuilder.ACCENT_GREEN)
		mic_warn_label.visible = false


func _derive_stance_text(player: Node) -> String:
	if "is_jailed" in player and typeof(player.get("is_jailed")) == TYPE_BOOL and bool(player.get("is_jailed")):
		return "BỊ CÒNG TAY TRONG ĐỒN!"
	if player.has_method("is_downed") and bool(player.call("is_downed")):
		return "BỊ GỤC — Đang bò lết! ([V] Đổi góc nhìn)"
	if "state" in player and typeof(player.get("state")) == TYPE_INT:
		var st: int = int(player.get("state"))
		if st == 4:
			return "BỊ CÒNG TAY TRONG ĐỒN!"
		if st == 3:
			return "BỊ GỤC — Đang bò lết! ([V] Đổi góc nhìn)"
		if st == 2:
			return "Đang lái xe ([V] Đổi góc nhìn 1st/3rd)"
		if st == 1:
			return "Đang bê vật nặng 2 tay"
	if "is_crouching" in player and typeof(player.get("is_crouching")) == TYPE_BOOL and bool(player.get("is_crouching")):
		return "Ngồi rón rén (Không gây tiếng động)"
	if "is_sprinting" in player and typeof(player.get("is_sprinting")) == TYPE_BOOL and bool(player.get("is_sprinting")):
		return "Chạy nước rút (Phát tiếng chân!)"
	return "Đứng đi bộ"


func _rebuild_hotbar_slots(slot_count: int) -> void:
	if _built_slot_count == slot_count:
		return
	_built_slot_count = slot_count
	for child: Node in hotbar_slots_row.get_children():
		child.queue_free()
	_slot_panels.clear()
	_slot_labels.clear()

	for i: int in range(slot_count):
		var key_num: int = (i + 1) % 10
		var slot_panel: PanelContainer = PanelContainer.new()
		slot_panel.custom_minimum_size = Vector2(74.0, 58.0)
		UIThemeBuilder.style_panel(slot_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 5, 5)
		var lbl: Label = Label.new()
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.text = "[%d]\nTrống" % key_num
		slot_panel.add_child(lbl)
		hotbar_slots_row.add_child(slot_panel)
		_slot_panels.append(slot_panel)
		_slot_labels.append(lbl)


func _update_hotbar_and_utilities(peer_id: int, local_player: Node) -> void:
	var max_slots: int = AutoloadBridge.get_hotbar_max_slots(get_tree(), peer_id)
	_rebuild_hotbar_slots(max_slots)

	var active_idx: int = 0
	var items_arr: Array = []

	if local_player != null:
		if "selected_slot" in local_player:
			active_idx = int(local_player.get("selected_slot"))
		elif "active_slot_index" in local_player:
			active_idx = int(local_player.get("active_slot_index"))
		if "hotbar_items" in local_player and typeof(local_player.get("hotbar_items")) == TYPE_ARRAY:
			items_arr = local_player.get("hotbar_items")
		elif "hotbar" in local_player and typeof(local_player.get("hotbar")) == TYPE_ARRAY:
			items_arr = local_player.get("hotbar")

	if items_arr.is_empty():
		var pps: Node = AutoloadBridge.get_autoload(get_tree(), "PlayerProfileStore")
		if pps != null and pps.has_method("get_hotbar_items"):
			var raw_hb: Variant = pps.call("get_hotbar_items", peer_id)
			if typeof(raw_hb) == TYPE_ARRAY:
				items_arr = raw_hb

	for i: int in range(_built_slot_count):
		var key_num: int = (i + 1) % 10
		var is_sel: bool = (i == active_idx)
		var item_name: String = "Trống"
		if i < items_arr.size() and items_arr[i] != null:
			item_name = _resolve_item_short_name(items_arr[i])
		_slot_labels[i].text = "[%d]\n%s" % [key_num, item_name]
		if is_sel:
			UIThemeBuilder.style_panel(
				_slot_panels[i],
				Color(0.20, 0.24, 0.14, 0.96),
				UIThemeBuilder.ACCENT_GOLD,
				2,
				5,
				5
			)
			_slot_labels[i].modulate = UIThemeBuilder.ACCENT_GOLD
		else:
			UIThemeBuilder.style_panel(
				_slot_panels[i],
				UIThemeBuilder.BG_CARD,
				UIThemeBuilder.BORDER_MUTED,
				1,
				5,
				5
			)
			_slot_labels[i].modulate = UIThemeBuilder.TEXT_PRIMARY

	var utils: Dictionary = AutoloadBridge.get_utility_counts(get_tree(), peer_id)
	var lp_count: int = int(utils["lockpick_count"])
	var zt_count: int = int(utils["ziptie_count"])
	var has_cutter: bool = bool(utils["has_glass_cutter"])

	util_lockpick_label.text = "🔑 Kẹp khóa\nx%d" % lp_count
	util_ziptie_label.text = "➰ Dây rút\nx%d" % zt_count
	if has_cutter:
		util_glass_label.text = "💎 Dao cắt kính\nĐã có"
		util_glass_label.modulate = UIThemeBuilder.ACCENT_GREEN
		UIThemeBuilder.style_panel(util_glass_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.ACCENT_GREEN, 2, 5, 6)
	else:
		util_glass_label.text = "💎 Dao cắt kính\nChưa có"
		util_glass_label.modulate = UIThemeBuilder.TEXT_SECONDARY
		UIThemeBuilder.style_panel(util_glass_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 5, 6)


func _resolve_item_short_name(entry: Variant) -> String:
	var item_id: String = ""
	if typeof(entry) == TYPE_STRING:
		item_id = str(entry)
	elif typeof(entry) == TYPE_DICTIONARY:
		var d: Dictionary = entry
		if d.has("display_name_vi"):
			return str(d["display_name_vi"])
		if d.has("id"):
			item_id = str(d["id"])
		elif d.has("item_id"):
			item_id = str(d["item_id"])
	if item_id.is_empty():
		return "Trống"

	var reg: Node = AutoloadBridge.get_autoload(get_tree(), "GameRegistry")
	if reg != null:
		if reg.has_method("get_display_name_vi"):
			var reg_name: String = str(reg.call("get_display_name_vi", item_id))
			if not reg_name.is_empty():
				return reg_name
		if reg.has_method("get_item_def"):
			var idef: Variant = reg.call("get_item_def", item_id)
			if idef != null and "display_name_vi" in idef:
				return str(idef.get("display_name_vi"))
		if reg.has_method("get_weapon_def"):
			var wdef: Variant = reg.call("get_weapon_def", item_id)
			if wdef != null and "display_name_vi" in wdef:
				return str(wdef.get("display_name_vi"))

	var fallback_names: Dictionary = {
		"fists": "Tay Không",
		"bat": "Gậy Bóng Chày",
		"pan": "Chảo Gang",
		"crowbar": "Xà Beng",
		"hammer": "Búa Tạ",
		"knife": "Dao Găm",
		"axe": "Rìu Chiến",
		"katana": "Katana",
		"silenced_pistol": "Súng Giảm Thanh",
		"ak47": "AK-47",
		"barrett_50cal": "Barrett .50",
		"medkit": "Medkit",
		"walkie_talkie": "Bộ Đàm",
		"hacker_deck": "Máy Hacker",
		"gold_ring": "Nhẫn Vàng",
		"gold_watch": "Đồng Hồ Vàng",
		"bank_card": "Thẻ Ngân Hàng",
		"crypto_wallet": "Ví Crypto",
		"secret_dossier_1": "Hồ Sơ Mật #1",
		"secret_dossier_2": "Hồ Sơ Mật #2",
		"secret_dossier_3": "Hồ Sơ Mật #3",
	}
	if fallback_names.has(item_id):
		return str(fallback_names[item_id])
	return item_id


func _update_contextual_prompts(local_player: Node) -> void:
	var prompt_str: String = _external_prompt_override
	if prompt_str.is_empty() and local_player != null:
		if local_player.has_method("get_interaction_prompt"):
			prompt_str = str(local_player.call("get_interaction_prompt"))
		elif "current_prompt_text" in local_player:
			prompt_str = str(local_player.get("current_prompt_text"))
		elif "interaction_prompt" in local_player:
			prompt_str = str(local_player.get("interaction_prompt"))

	if not prompt_str.is_empty():
		prompt_card.visible = true
		prompt_label.text = prompt_str
	else:
		prompt_card.visible = false

	sub_hints_label.text = "[E] Nhặt / Tương tác  |  [F] Cạy khóa / Trói dây rút  |  [Q] Ping đánh dấu  |  [G] Ném đồ"


func set_interaction_prompt(text: String, hold_sec: float = 0.25) -> void:
	_external_prompt_override = text
	_external_prompt_timer = hold_sec


func show_toast(message: String, is_warning: bool = false) -> void:
	if toast_card == null or toast_label == null:
		return
	toast_label.text = message
	var border_col: Color = UIThemeBuilder.ACCENT_RED if is_warning else UIThemeBuilder.ACCENT_GOLD
	UIThemeBuilder.style_panel(toast_card, Color(0.08, 0.10, 0.16, 0.94), border_col, 2, 6, 10)
	toast_label.modulate = UIThemeBuilder.ACCENT_RED if is_warning else UIThemeBuilder.ACCENT_GOLD
	toast_card.visible = true
	_toast_timer = 3.2


func show_notification(message: String) -> void:
	show_toast(message, true)


func post_system_chat(text: String) -> void:
	if chat_log != null:
		chat_log.append_text("[color=#ffd147]%s[/color]\n" % text)


func _on_chat_submitted(raw_text: String) -> void:
	var clean: String = raw_text.strip_edges()
	chat_input.text = ""
	_set_chat_focus(false)
	if clean.is_empty():
		return

	var nm: Node = AutoloadBridge.get_autoload(get_tree(), "NetworkManager")
	if nm != null and nm.has_method("send_chat_message"):
		nm.call("send_chat_message", clean.left(140))
		return

	var sender_name: String = "Trộm #%d" % AutoloadBridge.get_local_peer_id(get_tree())
	_append_chat_message(sender_name, clean.left(140))


func _on_network_chat_received(_sender_peer_id: int, sender_name: String, message: String) -> void:
	_append_chat_message(sender_name, message)


@rpc("any_peer", "call_local", "reliable")
func _rpc_broadcast_chat(sender: String, msg: String) -> void:
	_append_chat_message(sender, msg)


func _append_chat_message(sender: String, msg: String) -> void:
	if chat_log == null:
		return
	var safe_sender: String = sender.replace("[", "(").replace("]", ")")
	var safe_msg: String = msg.replace("[", "(").replace("]", ")")
	chat_log.append_text("[b][color=#47d1ff]%s:[/color][/b] %s\n" % [safe_sender, safe_msg])
