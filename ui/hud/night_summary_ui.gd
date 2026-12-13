extends Control

## High-Craft `HỒ SƠ TỔNG KẾT PHI VỤ ĐÊM` Dossier Receipt Modal (`group "night_summary_ui"`).
## Auto-displays on returning to Hideout when `GameSession.has_pending_night_summary == true`,
## featuring geometric `_draw()` Star Crest + angled rubber stamp (`HẠNG S / A / B / C / THẤT BẠI`),
## itemized night telemetry, `summary_stamp` SFX, and custom-styled `[SPACE / ĐÓNG HỒ SƠ]` button!

signal summary_closed

var is_open: bool = false
var current_summary: Dictionary = {}

var _card: PanelContainer = null
var _crest_canvas: Control = null
var _stamp_lbl: Label = null
var _subtitle_lbl: Label = null
var _line_loot: Label = null
var _line_cond: Label = null
var _line_stealth: Label = null
var _line_tools: Label = null
var _line_bonus: Label = null
var _line_quota: Label = null
var _btn_close: Button = null


func _ready() -> void:
	add_to_group("night_summary_ui")
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_layout()

	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	if gs != null and gs.has_signal("night_summary_ready"):
		var cb: Callable = Callable(self, "_on_night_summary_ready")
		if not gs.is_connected("night_summary_ready", cb):
			gs.connect("night_summary_ready", cb)


func _build_layout() -> void:
	var dimmer: ColorRect = ColorRect.new()
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0.01, 0.02, 0.05, 0.84)
	dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dimmer)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(620.0, 460.0)
	UIThemeBuilder.style_panel(_card, Color(0.06, 0.08, 0.12, 0.98), Color(0.92, 0.78, 0.34, 0.92), 2, 10, 20)
	center.add_child(_card)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_card.add_child(vbox)

	var title_lbl: Label = Label.new()
	title_lbl.text = "HỒ SƠ TỔNG KẾT PHI VỤ ĐÊM"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 21)
	title_lbl.add_theme_color_override("font_color", Color(0.98, 0.84, 0.32))
	vbox.add_child(title_lbl)

	_subtitle_lbl = Label.new()
	_subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_lbl.add_theme_font_size_override("font_size", 12)
	_subtitle_lbl.add_theme_color_override("font_color", Color(0.68, 0.78, 0.90))
	vbox.add_child(_subtitle_lbl)

	# Geometric Star Crest + Rubber Stamp Header Row
	var crest_row: HBoxContainer = HBoxContainer.new()
	crest_row.alignment = BoxContainer.ALIGNMENT_CENTER
	crest_row.add_theme_constant_override("separation", 20)
	_crest_canvas = Control.new()
	_crest_canvas.custom_minimum_size = Vector2(96.0, 84.0)
	_crest_canvas.draw.connect(_on_crest_draw)
	crest_row.add_child(_crest_canvas)

	var stamp_panel: PanelContainer = PanelContainer.new()
	stamp_panel.custom_minimum_size = Vector2(240.0, 64.0)
	UIThemeBuilder.style_panel(stamp_panel, Color(0.14, 0.11, 0.06, 0.96), Color(1.0, 0.82, 0.28, 0.95), 2, 6, 10)
	_stamp_lbl = Label.new()
	_stamp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stamp_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stamp_lbl.add_theme_font_size_override("font_size", 24)
	stamp_panel.add_child(_stamp_lbl)
	crest_row.add_child(stamp_panel)
	vbox.add_child(crest_row)

	# Itemized Dossier Ledger
	var ledger: PanelContainer = PanelContainer.new()
	UIThemeBuilder.style_panel(ledger, Color(0.04, 0.06, 0.09, 0.96), Color(0.28, 0.36, 0.48, 0.85), 1, 6, 12)
	var lvbox: VBoxContainer = VBoxContainer.new()
	lvbox.add_theme_constant_override("separation", 7)
	ledger.add_child(lvbox)

	_line_loot = _make_ledger_row(lvbox, Color(0.92, 0.96, 1.0))
	_line_cond = _make_ledger_row(lvbox, Color(0.86, 0.92, 0.98))
	_line_stealth = _make_ledger_row(lvbox, Color(0.86, 0.92, 0.98))
	_line_tools = _make_ledger_row(lvbox, Color(0.76, 0.88, 0.98))
	_line_bonus = _make_ledger_row(lvbox, Color(0.34, 0.96, 0.62))
	_line_quota = _make_ledger_row(lvbox, Color(1.0, 0.84, 0.32))
	vbox.add_child(ledger)

	_btn_close = Button.new()
	_btn_close.custom_minimum_size = Vector2(0.0, 42.0)
	_btn_close.text = "[SPACE / ĐÓNG] XÁC NHẬN HỒ SƠ PHI VỤ"
	UIThemeBuilder.style_button(_btn_close, Color(0.34, 0.94, 0.60), Color(0.09, 0.24, 0.16, 0.96), 14)
	_btn_close.pressed.connect(close_summary)
	vbox.add_child(_btn_close)


func _make_ledger_row(parent: VBoxContainer, col: Color) -> Label:
	var lbl: Label = Label.new()
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", col)
	parent.add_child(lbl)
	return lbl


func _process(_delta: float) -> void:
	if is_open:
		return
	if get_tree() == null or get_tree().get_nodes_in_group("hideout_map").is_empty():
		return
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	if gs == null:
		return
	if "has_pending_night_summary" in gs and bool(gs.get("has_pending_night_summary")):
		var sum_dict: Dictionary = {}
		if gs.has_method("consume_pending_night_summary"):
			var c_var: Variant = gs.call("consume_pending_night_summary")
			if c_var is Dictionary:
				sum_dict = c_var as Dictionary
		elif "last_night_summary" in gs and gs.get("last_night_summary") is Dictionary:
			sum_dict = gs.get("last_night_summary") as Dictionary
			gs.set("has_pending_night_summary", false)
		open_with_summary(sum_dict)


func _on_night_summary_ready(summary: Dictionary) -> void:
	if get_tree() != null and not get_tree().get_nodes_in_group("hideout_map").is_empty():
		var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
		if gs != null and "has_pending_night_summary" in gs:
			gs.set("has_pending_night_summary", false)
		open_with_summary(summary)


func open_with_summary(summary: Dictionary) -> void:
	current_summary = summary.duplicate(true)
	is_open = true
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var rating: String = str(current_summary.get("star_rating", "B")).to_upper()
	var wiped: bool = bool(current_summary.get("was_team_wipe", rating == "F"))
	var stamp_col: Color = Color(1.0, 0.84, 0.26)
	var stamp_txt: String = "HẠNG %s" % rating
	if wiped or rating == "F":
		stamp_txt = "THẤT BẠI"
		stamp_col = Color(1.0, 0.28, 0.28)
	elif rating == "S":
		stamp_txt = "HẠNG S // SIÊU TRỘM"
		stamp_col = Color(0.32, 1.0, 0.62)
	elif rating == "A":
		stamp_txt = "HẠNG A // XUẤT SẮC"
		stamp_col = Color(0.38, 0.88, 1.0)

	_stamp_lbl.text = stamp_txt
	_stamp_lbl.add_theme_color_override("font_color", stamp_col)

	var reason_str: String = str(current_summary.get("reason", "early_retreat"))
	var reason_vi: String = "Rút lui an toàn về Căn cứ"
	if wiped:
		reason_vi = "Cả đội bị bắt / gục trong đêm"
	elif reason_str.contains("0700") or reason_str.contains("morning"):
		reason_vi = "Trời sáng 07:00 — Kết thúc ca đêm"
	_subtitle_lbl.text = "Kết quả ca đêm: %s" % reason_vi

	var loot_val: int = int(current_summary.get("loot_sold_or_secured_value", current_summary.get("loot_value", 0)))
	var items_cnt: int = int(current_summary.get("items_stolen_count", 0))
	var avg_cond: int = roundi(float(current_summary.get("avg_condition_pct", 100.0)))
	var spotted_cnt: int = int(current_summary.get("times_spotted", 0))
	var max_stars: int = int(current_summary.get("max_wanted_stars", 0))
	var safes_cnt: int = int(current_summary.get("safes_cracked", 0))
	var locks_cnt: int = int(current_summary.get("doors_lockpicked", 0))
	var stealth_bonus: int = int(current_summary.get("stealth_bonus", 0))

	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var q_cur: int = int(current_summary.get("quota_progress", int(gs.get("current_quota_progress")) if (gs != null and "current_quota_progress" in gs) else 0))
	var q_max: int = int(current_summary.get("quota_target", int(gs.get("current_quota_target")) if (gs != null and "current_quota_target" in gs) else 650))

	_line_loot.text = "Chiến lợi phẩm thu về:   $%d  (%d món)" % [loot_val, items_cnt]
	_line_cond.text = "Độ nguyên vẹn TB:        %d%%" % clampi(avg_cond, 0, 100)
	_line_stealth.text = "Số lần bị lộ:            %d lần   |   Truy nã đỉnh điểm: %d Sao" % [spotted_cnt, max_stars]
	_line_tools.text = "Két sắt / Khóa đã phá:   %d Két sắt   |   %d Ổ khóa" % [safes_cnt, locks_cnt]
	var perk_bonus: int = int(current_summary.get("perk_bonus", 0))
	if perk_bonus > 0:
		_line_bonus.text = "Thưởng Ẩn Thân & Đặc Quyền: +$%d  (Gồm +$%d Đặc Quyền)" % [stealth_bonus, perk_bonus]
	else:
		_line_bonus.text = "Thưởng Ẩn Thân:          +$%d" % stealth_bonus
	_line_quota.text = "Tiến độ Quota Nhóm:      $%d / $%d" % [q_cur, maxi(q_max, 1)]

	AutoloadBridge.play_sfx_ui(get_tree(), "summary_stamp", -1.5)
	if _crest_canvas != null:
		_crest_canvas.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE]:
			close_summary()
			get_viewport().set_input_as_handled()


func close_summary() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	AutoloadBridge.play_ui_click(get_tree())
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	summary_closed.emit()


func _on_crest_draw() -> void:
	var c: Vector2 = _crest_canvas.size * 0.5
	if c.x <= 5.0:
		c = Vector2(48.0, 42.0)
	var rating: String = str(current_summary.get("star_rating", "B")).to_upper()
	var wiped: bool = bool(current_summary.get("was_team_wipe", rating == "F"))
	var star_col: Color = Color(1.0, 0.28, 0.28) if wiped else (Color(0.32, 1.0, 0.62) if rating == "S" else Color(1.0, 0.84, 0.28))

	_crest_canvas.draw_arc(c, 36.0, 0.0, TAU, 36, star_col.darkened(0.25), 2.5, true)
	_crest_canvas.draw_arc(c, 30.0, 0.0, TAU, 32, Color(0.26, 0.34, 0.46, 0.8), 1.5, true)

	# 5-point geometric vector star
	var pts: PackedVector2Array = PackedVector2Array()
	for i: int in range(10):
		var r: float = 24.0 if (i % 2 == 0) else 10.0
		var ang: float = -PI * 0.5 + float(i) * (TAU / 10.0)
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	_crest_canvas.draw_colored_polygon(pts, star_col)
