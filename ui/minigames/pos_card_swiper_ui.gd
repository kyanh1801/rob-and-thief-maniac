extends PanelContainer

## `BLACKBOX POS v2.4` Binary-Search Stolen Bank Card Swiper Terminal.
## Supports `debit_card`, `bank_card`, `gold_card`, `black_card` with 3 strikes (`LƯỢT THỬ: 3/3`),
## Hacker Lv2 narrowed scanner hint, custom brushed-gunmetal 12-key keypad, and zero emojis!

signal pos_transaction_finished(success: bool, charged_amount: int, card_item_id: String, peer_id: int)
signal pos_canceled(card_item_id: String, peer_id: int)

const FALLBACK_CARD_RANGES: Dictionary = {
	"debit_card": {"title": "THẺ GHI NỢ NỘI ĐỊA", "min": 110, "max": 260, "tint": Color(0.26, 0.68, 0.92)},
	"bank_card": {"title": "THẺ NGÂN HÀNG TIÊU CHUẨN", "min": 180, "max": 420, "tint": Color(0.32, 0.84, 0.58)},
	"gold_card": {"title": "THẺ TÍN DỤNG HẠNG VÀNG", "min": 320, "max": 720, "tint": Color(0.98, 0.78, 0.24)},
	"black_card": {"title": "THẺ ĐEN QUYỀN LỰC", "min": 600, "max": 1350, "tint": Color(0.76, 0.48, 0.98)},
}

var card_item_id: String = "bank_card"
var active_peer_id: int = 1
var hotbar_slot_index: int = -1
var auto_process_economy: bool = true

var min_balance: int = 180
var max_balance: int = 420
var hidden_balance: int = 280
var attempts_left: int = 3
var typed_digits: String = ""
var hacker_lv: int = 1
var _finished: bool = false
var _clear_on_next_digit: bool = false

var _tier_lbl: Label = null
var _scanner_lbl: Label = null
var _attempts_lbl: Label = null
var _lcd_amount_lbl: Label = null
var _feedback_lbl: Label = null
var _card_art: Control = null


func _ready() -> void:
	custom_minimum_size = Vector2(520.0, 455.0)
	UIThemeBuilder.style_panel(self, Color(0.05, 0.07, 0.10, 0.98), Color(0.34, 0.92, 0.62, 0.90), 2, 8, 16)
	_build_layout()


func _build_layout() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	add_child(vbox)

	var header: HBoxContainer = HBoxContainer.new()
	var title: Label = Label.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text = "BLACKBOX POS v2.4 // MÁY QUẸT THẺ NGẦM"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color(0.34, 0.96, 0.62))
	header.add_child(title)

	var btn_cancel: Button = Button.new()
	btn_cancel.focus_mode = Control.FOCUS_NONE
	btn_cancel.custom_minimum_size = Vector2(108.0, 30.0)
	btn_cancel.text = "[ESC] ĐÓNG"
	UIThemeBuilder.style_button(btn_cancel, Color(0.76, 0.34, 0.36), Color(0.20, 0.09, 0.11, 0.96), 12)
	btn_cancel.pressed.connect(cancel_minigame)
	header.add_child(btn_cancel)
	vbox.add_child(header)

	var top_info: HBoxContainer = HBoxContainer.new()
	top_info.add_theme_constant_override("separation", 12)
	_card_art = Control.new()
	_card_art.custom_minimum_size = Vector2(132.0, 78.0)
	_card_art.draw.connect(_on_card_art_draw)
	top_info.add_child(_card_art)

	var meta_vbox: VBoxContainer = VBoxContainer.new()
	meta_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta_vbox.add_theme_constant_override("separation", 4)
	_tier_lbl = Label.new()
	_tier_lbl.add_theme_font_size_override("font_size", 13)
	_tier_lbl.add_theme_color_override("font_color", Color(0.96, 0.86, 0.36))
	meta_vbox.add_child(_tier_lbl)

	_attempts_lbl = Label.new()
	_attempts_lbl.add_theme_font_size_override("font_size", 13)
	_attempts_lbl.add_theme_color_override("font_color", Color(0.42, 0.88, 1.0))
	meta_vbox.add_child(_attempts_lbl)

	_scanner_lbl = Label.new()
	_scanner_lbl.add_theme_font_size_override("font_size", 12)
	_scanner_lbl.add_theme_color_override("font_color", Color(0.34, 0.96, 0.64))
	meta_vbox.add_child(_scanner_lbl)
	top_info.add_child(meta_vbox)
	vbox.add_child(top_info)

	# Phosphor LCD Screen
	var lcd_panel: PanelContainer = PanelContainer.new()
	UIThemeBuilder.style_panel(lcd_panel, Color(0.02, 0.06, 0.05, 1.0), Color(0.24, 0.68, 0.48, 0.90), 2, 6, 10)
	var lcd_vbox: VBoxContainer = VBoxContainer.new()
	lcd_vbox.add_theme_constant_override("separation", 3)
	_lcd_amount_lbl = Label.new()
	_lcd_amount_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lcd_amount_lbl.add_theme_font_size_override("font_size", 24)
	_lcd_amount_lbl.add_theme_color_override("font_color", Color(0.36, 1.0, 0.64))
	lcd_vbox.add_child(_lcd_amount_lbl)

	_feedback_lbl = Label.new()
	_feedback_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_feedback_lbl.add_theme_font_size_override("font_size", 12)
	_feedback_lbl.add_theme_color_override("font_color", Color(0.76, 0.90, 0.84))
	lcd_vbox.add_child(_feedback_lbl)
	lcd_panel.add_child(lcd_vbox)
	vbox.add_child(lcd_panel)

	# 12-Key Brushed Gunmetal Keypad (`1..9`, `CLR`, `0`, `CHARGE`)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	var keys: Array[String] = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "CLR", "0", "CHARGE"]
	for k: String in keys:
		var btn: Button = Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0.0, 42.0)
		if k == "CLR":
			btn.text = "XÓA (CLR)"
			UIThemeBuilder.style_button(btn, Color(0.95, 0.64, 0.28), Color(0.20, 0.14, 0.08, 0.96), 13)
			btn.pressed.connect(_on_clear_pressed)
		elif k == "CHARGE":
			btn.text = "QUẸT RÚT TIỀN"
			UIThemeBuilder.style_button(btn, Color(0.32, 0.96, 0.60), Color(0.08, 0.24, 0.15, 0.98), 13)
			btn.pressed.connect(func() -> void: submit_charge())
		else:
			btn.text = k
			UIThemeBuilder.style_button(btn, Color(0.56, 0.66, 0.78), Color(0.11, 0.14, 0.19, 0.96), 16)
			var cap_d: String = k
			btn.pressed.connect(func() -> void: _append_digit(cap_d))
		grid.add_child(btn)
	vbox.add_child(grid)


func open_session(
	p_card_id: String,
	peer_id: int,
	slot_idx: int = -1,
	balance_override: int = -1,
	p_auto_economy: bool = true
) -> void:
	open_pos_session(p_card_id, peer_id, slot_idx, balance_override, p_auto_economy)


func open_pos_session(
	p_card_id: String,
	peer_id: int,
	slot_idx: int = -1,
	balance_override: int = -1,
	p_auto_economy: bool = true
) -> void:
	card_item_id = p_card_id if not p_card_id.is_empty() else "bank_card"
	active_peer_id = peer_id
	hotbar_slot_index = slot_idx
	auto_process_economy = p_auto_economy
	hacker_lv = AutoloadBridge.get_skill_level(get_tree(), peer_id, "hacker_lv")
	attempts_left = 3
	typed_digits = ""
	_finished = false
	_clear_on_next_digit = false

	var spec: Dictionary = FALLBACK_CARD_RANGES.get(card_item_id, FALLBACK_CARD_RANGES["bank_card"]) as Dictionary
	min_balance = int(spec["min"])
	max_balance = int(spec["max"])
	var card_title: String = str(spec["title"])

	var reg: Node = AutoloadBridge.get_autoload(get_tree(), "GameRegistry")
	if reg != null and reg.has_method("get_item"):
		var idef: Variant = reg.call("get_item", card_item_id)
		if idef != null:
			if "display_name_vi" in idef and not str(idef.get("display_name_vi")).is_empty():
				card_title = str(idef.get("display_name_vi")).to_upper()
			if "card_min_balance" in idef and int(idef.get("card_min_balance")) > 0:
				min_balance = int(idef.get("card_min_balance"))
			if "card_max_balance" in idef and int(idef.get("card_max_balance")) >= min_balance:
				max_balance = int(idef.get("card_max_balance"))

	if balance_override > 0:
		hidden_balance = balance_override
	else:
		hidden_balance = randi_range(min_balance, max_balance)

	_tier_lbl.text = "%s  ($%d - $%d)" % [card_title, min_balance, max_balance]
	if hacker_lv >= 2:
		var spread: int = maxi(roundi(float(max_balance - min_balance) * 0.16), 20)
		var hint_lo: int = maxi(min_balance, hidden_balance - spread)
		var hint_hi: int = mini(max_balance, hidden_balance + spread)
		_scanner_lbl.text = "GỢI Ý SCANNER: ~$%d - $%d" % [hint_lo, hint_hi]
	else:
		_scanner_lbl.text = "SCANNER CẤP 2: CHƯA MỞ KHÓA (Dò nhị phân trong 3 lượt)"

	_refresh_lcd("NHẬP SỐ TIỀN MUỐN RÚT RỒI BẤM QUẸT (TỐI ĐA 3 LƯỢT THỬ)", Color(0.76, 0.90, 0.84))
	visible = true
	if _card_art != null:
		_card_art.queue_redraw()


func handle_key_input(event: InputEvent) -> bool:
	if not visible or _finished:
		return false
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo:
			var kc: Key = kev.keycode if kev.keycode != KEY_NONE else kev.physical_keycode
			if kc == KEY_ESCAPE:
				cancel_minigame()
				return true
			if kc == KEY_BACKSPACE or kc == KEY_DELETE:
				_clear_on_next_digit = false
				if not typed_digits.is_empty():
					typed_digits = typed_digits.left(typed_digits.length() - 1)
					AutoloadBridge.play_ui_click(get_tree())
					_refresh_lcd()
				return true
			if kc == KEY_ENTER or kc == KEY_KP_ENTER:
				submit_charge()
				return true
			var num_str: String = ""
			if kc >= KEY_0 and kc <= KEY_9:
				num_str = str(kc - KEY_0)
			elif kc >= KEY_KP_0 and kc <= KEY_KP_9:
				num_str = str(kc - KEY_KP_0)
			if not num_str.is_empty():
				_append_digit(num_str)
				return true
	return false


func _append_digit(d: String) -> void:
	if _finished:
		return
	if _clear_on_next_digit:
		typed_digits = ""
		_clear_on_next_digit = false
	var max_digits: int = maxi(str(max_balance).length(), 4)
	if typed_digits.length() >= max_digits:
		return
	if typed_digits == "0":
		typed_digits = d
	else:
		typed_digits += d
	AutoloadBridge.play_sfx_ui(get_tree(), "pos_beep", -5.0)
	_refresh_lcd()


func _on_clear_pressed() -> void:
	if _finished:
		return
	typed_digits = ""
	_clear_on_next_digit = false
	AutoloadBridge.play_ui_click(get_tree())
	_refresh_lcd("ĐÃ XÓA SỐ NHẬP — NHẬP MỨC RÚT MỚI", Color(0.76, 0.90, 0.84))


## Deterministic QA / Playtester helpers
func set_typed_amount(amount: int) -> void:
	typed_digits = str(maxi(amount, 0))
	_clear_on_next_digit = false
	_refresh_lcd()


func get_hidden_balance() -> int:
	return hidden_balance


func submit_charge() -> Dictionary:
	if _finished:
		return {"ok": false, "reason": "finished"}
	var req_amount: int = typed_digits.to_int() if not typed_digits.is_empty() else 0
	if req_amount <= 0:
		typed_digits = ""
		_clear_on_next_digit = true
		AutoloadBridge.play_sfx_ui(get_tree(), "pos_denied", -4.0)
		_refresh_lcd("VUI LÒNG NHẬP SỐ TIỀN > $0!", Color(1.0, 0.78, 0.28))
		return {"ok": false, "reason": "zero_amount", "attempts_left": attempts_left}

	if req_amount <= hidden_balance:
		_finished = true
		AutoloadBridge.play_sfx_ui(get_tree(), "pos_beep", -1.0)
		AutoloadBridge.play_sfx_ui(get_tree(), "cash_rain", -2.0)
		_refresh_lcd("GIAO DỊCH THÀNH CÔNG +$%d!" % req_amount, Color(0.32, 1.0, 0.60))
		if auto_process_economy:
			_consume_card_from_hotbar()
			AutoloadBridge.process_loot_sale(get_tree(), req_amount)
		pos_transaction_finished.emit(true, req_amount, card_item_id, active_peer_id)
		return {"ok": true, "charged": req_amount, "locked": false, "attempts_left": attempts_left}

	# Overcharged!
	attempts_left -= 1
	typed_digits = ""
	_clear_on_next_digit = true
	AutoloadBridge.play_sfx_ui(get_tree(), "pos_denied", -1.5)

	if attempts_left <= 0:
		_finished = true
		_refresh_lcd("THẺ BỊ KHÓA (LOCKED)! MẤT TRẮNG $0", Color(1.0, 0.28, 0.28))
		if auto_process_economy:
			_consume_card_from_hotbar()
		pos_transaction_finished.emit(false, 0, card_item_id, active_peer_id)
		return {"ok": false, "charged": 0, "locked": true, "attempts_left": 0}

	_refresh_lcd("SỐ DƯ KHÔNG ĐỦ - THỬ THẤP HƠN! (TRƯỚC ĐÓ: $%d)" % req_amount, Color(1.0, 0.76, 0.26))
	return {"ok": false, "charged": 0, "locked": false, "attempts_left": attempts_left}


func _consume_card_from_hotbar() -> void:
	var pps: Node = AutoloadBridge.get_autoload(get_tree(), "PlayerProfileStore")
	if pps == null:
		return
	if hotbar_slot_index >= 0 and pps.has_method("get_hotbar_items") and pps.has_method("remove_hotbar_item_at"):
		var hb: Array = pps.call("get_hotbar_items", active_peer_id) as Array
		if hotbar_slot_index < hb.size() and str(hb[hotbar_slot_index]) == card_item_id:
			pps.call("remove_hotbar_item_at", active_peer_id, hotbar_slot_index)
			return
	if pps.has_method("remove_hotbar_item"):
		pps.call("remove_hotbar_item", active_peer_id, card_item_id)


func cancel_minigame() -> void:
	if not visible:
		return
	AutoloadBridge.play_ui_click(get_tree())
	visible = false
	pos_canceled.emit(card_item_id, active_peer_id)


func _refresh_lcd(feedback_text: String = "", feedback_col: Color = Color(0.76, 0.90, 0.84)) -> void:
	if _attempts_lbl != null:
		_attempts_lbl.text = "LƯỢT THỬ: %d/3" % maxi(attempts_left, 0)
		_attempts_lbl.add_theme_color_override("font_color", Color(1.0, 0.36, 0.36) if attempts_left <= 1 else Color(0.42, 0.88, 1.0))
	if _lcd_amount_lbl != null:
		var shown_num: String = typed_digits if not typed_digits.is_empty() else "0"
		_lcd_amount_lbl.text = "SỐ TIỀN RÚT:  $%s" % shown_num
	if _feedback_lbl != null and not feedback_text.is_empty():
		_feedback_lbl.text = feedback_text
		_feedback_lbl.add_theme_color_override("font_color", feedback_col)


func _on_card_art_draw() -> void:
	var spec: Dictionary = FALLBACK_CARD_RANGES.get(card_item_id, FALLBACK_CARD_RANGES["bank_card"]) as Dictionary
	var c_tint: Color = spec["tint"] as Color
	var r: Rect2 = Rect2(2.0, 2.0, 128.0, 74.0)
	_card_art.draw_rect(r, c_tint.darkened(0.62), true)
	_card_art.draw_rect(Rect2(2.0, 12.0, 128.0, 14.0), Color(0.06, 0.07, 0.09, 0.95), true)
	_card_art.draw_rect(Rect2(14.0, 36.0, 22.0, 16.0), Color(0.94, 0.80, 0.34, 0.95), true)
	_card_art.draw_rect(r, c_tint, false, 2.0)
