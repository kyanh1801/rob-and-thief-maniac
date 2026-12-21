extends PanelContainer

## Tactile 3-Pin Brass Tumbler Lockpick Minigame (Brushed Gunmetal + Amber/Emerald Phosphor).
## Zero emojis, zero unstyled default buttons, ESC cancels cleanly without consuming a lockpick!

signal lockpick_completed(target_door: Object, peer_id: int)
signal lockpick_canceled(target_door: Object, peer_id: int)

const TOTAL_PINS: int = 3

var target_door: Object = null
var active_peer_id: int = 1
var lockpick_skill_lv: int = 0
var current_pin_index: int = 0
var sweep_pos: float = 0.15
var sweep_dir: float = 1.0
var sweet_centers: Array[float] = [0.42, 0.64, 0.36]
var sweet_width: float = 0.22
var sweep_speed: float = 1.25
var _flash_state: float = 0.0
var _flash_success: bool = true
var _completed_lock: bool = false

var _title_lbl: Label = null
var _sub_lbl: Label = null
var _canvas: Control = null
var _status_lbl: Label = null
var _btn_strike: Button = null
var _btn_cancel: Button = null


func _ready() -> void:
	custom_minimum_size = Vector2(520.0, 370.0)
	UIThemeBuilder.style_panel(self, Color(0.07, 0.09, 0.12, 0.97), Color(0.82, 0.68, 0.32, 0.92), 2, 8, 16)
	_build_layout()


func _build_layout() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	add_child(vbox)

	var header: HBoxContainer = HBoxContainer.new()
	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.text = "CẠY KHÓA BI ĐỒNG // 3 CHỐT BẢO MẬT"
	_title_lbl.add_theme_font_size_override("font_size", 16)
	_title_lbl.add_theme_color_override("font_color", Color(0.98, 0.82, 0.34))
	header.add_child(_title_lbl)

	_btn_cancel = Button.new()
	_btn_cancel.focus_mode = Control.FOCUS_NONE
	_btn_cancel.custom_minimum_size = Vector2(108.0, 30.0)
	_btn_cancel.text = "[ESC] HỦY"
	UIThemeBuilder.style_button(_btn_cancel, Color(0.75, 0.32, 0.34), Color(0.20, 0.09, 0.11, 0.96), 12)
	_btn_cancel.pressed.connect(cancel_minigame)
	header.add_child(_btn_cancel)
	vbox.add_child(header)

	_sub_lbl = Label.new()
	_sub_lbl.text = "Canh kim quét đúng Vùng Xanh để gạt từng bi khóa lên vạch cắt. [ESC] Hủy không tốn kẹp."
	_sub_lbl.add_theme_font_size_override("font_size", 12)
	_sub_lbl.add_theme_color_override("font_color", Color(0.72, 0.80, 0.90))
	vbox.add_child(_sub_lbl)

	_canvas = Control.new()
	_canvas.custom_minimum_size = Vector2(480.0, 195.0)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_on_canvas_draw)
	_canvas.gui_input.connect(_on_canvas_gui_input)
	vbox.add_child(_canvas)

	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.text = "CHỐT ĐÃ MỞ: 0 / 3  |  BẤM [SPACE] HOẶC CLICK CHUỘT TRÁI"
	_status_lbl.add_theme_font_size_override("font_size", 13)
	_status_lbl.add_theme_color_override("font_color", Color(0.32, 0.92, 0.62))
	vbox.add_child(_status_lbl)

	_btn_strike = Button.new()
	_btn_strike.focus_mode = Control.FOCUS_NONE
	_btn_strike.custom_minimum_size = Vector2(0.0, 38.0)
	_btn_strike.text = "[SPACE / CLICK] GẠT CHỐT BI HIỆN TẠI"
	UIThemeBuilder.style_button(_btn_strike, Color(0.28, 0.90, 0.56), Color(0.09, 0.22, 0.15, 0.96), 14)
	_btn_strike.pressed.connect(attempt_pin_strike)
	vbox.add_child(_btn_strike)


func open_session(door_obj: Object, peer_id: int) -> void:
	target_door = door_obj
	active_peer_id = peer_id
	lockpick_skill_lv = AutoloadBridge.get_skill_level(get_tree(), peer_id, "lockpick_lv")
	current_pin_index = 0
	_completed_lock = false
	_flash_state = 0.0
	sweep_pos = 0.12
	sweep_dir = 1.0
	sweet_width = clampf(0.22 + 0.07 * float(lockpick_skill_lv), 0.20, 0.38)
	sweep_speed = 1.18 + 0.18 * float(lockpick_skill_lv)
	sweet_centers = [0.34, 0.68, 0.48]
	var lv_note: String = "0 tiếng ồn" if lockpick_skill_lv >= 2 else ("Tăng tốc +50%" if lockpick_skill_lv == 1 else "Cơ bản")
	if _sub_lbl != null:
		_sub_lbl.text = "Kỹ năng Bẻ Khóa Cấp %d (%s)  |  Độ rộng điểm ngọt: %d%%" % [
			lockpick_skill_lv, lv_note, roundi(sweet_width * 100.0)
		]
	var strike_tag: String = _get_strike_key_tag()
	if _btn_strike != null:
		_btn_strike.text = "[%s / CLICK] GẠT CHỐT BI HIỆN TẠI" % strike_tag
	_refresh_status_text("CHỐT ĐÃ MỞ: 0 / 3  |  BẤM [%s] ĐỂ GẠT BI #1" % strike_tag, false)
	visible = true
	if _canvas != null:
		_canvas.queue_redraw()


func _get_strike_key_tag() -> String:
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager") if is_inside_tree() else null
	if sm != null and sm.has_method("get_action_key_label"):
		var j_lbl: String = str(sm.call("get_action_key_label", "jump")).strip_edges().to_upper()
		var e_lbl: String = str(sm.call("get_action_key_label", "interact")).strip_edges().to_upper()
		if not j_lbl.is_empty() and j_lbl != "?" and not e_lbl.is_empty() and e_lbl != "?" and j_lbl != e_lbl:
			return "%s / %s" % [j_lbl, e_lbl]
		if not j_lbl.is_empty() and j_lbl != "?":
			return j_lbl
	return "SPACE"


func _process(delta: float) -> void:
	if not visible or _completed_lock:
		return
	if _flash_state > 0.0:
		_flash_state = maxf(0.0, _flash_state - delta * 3.2)

	sweep_pos += sweep_dir * sweep_speed * delta
	if sweep_pos >= 0.96:
		sweep_pos = 0.96
		sweep_dir = -1.0
	elif sweep_pos <= 0.04:
		sweep_pos = 0.04
		sweep_dir = 1.0

	if _canvas != null:
		_canvas.queue_redraw()


func handle_key_input(event: InputEvent) -> bool:
	if not visible or _completed_lock:
		return false
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo:
			var kc: Key = kev.keycode if kev.keycode != KEY_NONE else kev.physical_keycode
			if kc == KEY_ESCAPE:
				cancel_minigame()
				return true
			var action_hit: bool = (
				(InputMap.has_action("jump") and event.is_action_pressed("jump"))
				or (InputMap.has_action("interact") and event.is_action_pressed("interact"))
				or (InputMap.has_action("use_utility") and event.is_action_pressed("use_utility"))
			)
			if kc == KEY_SPACE or kc == KEY_E or kc == KEY_ENTER or kc == KEY_KP_ENTER or action_hit:
				attempt_pin_strike()
				return true
	return false


func _on_canvas_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			attempt_pin_strike()


func attempt_pin_strike() -> bool:
	if not visible or _completed_lock or current_pin_index >= TOTAL_PINS:
		return false
	var target_c: float = sweet_centers[current_pin_index]
	var half_w: float = sweet_width * 0.5
	if absf(sweep_pos - target_c) <= half_w:
		current_pin_index += 1
		_flash_state = 1.0
		_flash_success = true
		AutoloadBridge.play_sfx_ui(get_tree(), "lockpick_tick", -2.0)
		if current_pin_index >= TOTAL_PINS:
			_completed_lock = true
			AutoloadBridge.play_sfx_ui(get_tree(), "safe_unlock_clunk", -1.5)
			_refresh_status_text("ĐÃ MỞ KHÓA THÀNH CÔNG 3 / 3 CHỐT BI!", false)
			if _canvas != null:
				_canvas.queue_redraw()
			lockpick_completed.emit(target_door, active_peer_id)
			return true
		_refresh_status_text("CHỐT ĐÃ MỞ: %d / 3  |  TIẾP TỤC CHỐT BI #%d" % [current_pin_index, current_pin_index + 1], false)
		return true

	# Missed sweet-spot: slip back 1 pin if > 0 (without breaking pick!) and emit subtle metallic click if < Lv2
	_flash_state = 1.0
	_flash_success = false
	AutoloadBridge.play_sfx_ui(get_tree(), "reload_click", -3.0)
	if lockpick_skill_lv < 2 and target_door is Node3D:
		var nb: Node = AutoloadBridge.get_autoload(get_tree(), "NoiseBus")
		if nb != null and nb.has_method("emit_noise"):
			nb.call("emit_noise", (target_door as Node3D).global_position, 3.5, "lockpick_slip", active_peer_id)
	if current_pin_index > 0:
		current_pin_index -= 1
	_refresh_status_text("TRƯỢT ĐIỂM NGỌT! CANH LẠI CHỐT BI #%d (%d / 3)" % [current_pin_index + 1, current_pin_index], true)
	return false


## Deterministic QA / Playtester helper: aligns needle to current pin sweet-spot and strikes once.
func force_align_and_strike_current_pin() -> bool:
	if current_pin_index < TOTAL_PINS:
		sweep_pos = sweet_centers[current_pin_index]
	return attempt_pin_strike()


func solve_instantly_for_test() -> void:
	while not _completed_lock and current_pin_index < TOTAL_PINS:
		force_align_and_strike_current_pin()


func cancel_minigame() -> void:
	if not visible:
		return
	AutoloadBridge.play_ui_click(get_tree())
	visible = false
	lockpick_canceled.emit(target_door, active_peer_id)


func _refresh_status_text(txt: String, is_err: bool) -> void:
	if _status_lbl != null:
		_status_lbl.text = txt
		_status_lbl.add_theme_color_override(
			"font_color",
			Color(1.0, 0.36, 0.34) if is_err else Color(0.32, 0.94, 0.62)
		)


func _on_canvas_draw() -> void:
	var w: float = _canvas.size.x if _canvas.size.x > 10.0 else 480.0
	var h: float = _canvas.size.y if _canvas.size.y > 10.0 else 195.0

	# Brushed gunmetal housing backdrop
	_canvas.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.05, 0.07, 0.10, 1.0), true)
	_canvas.draw_rect(Rect2(1.0, 1.0, w - 2.0, h - 2.0), Color(0.26, 0.32, 0.40, 0.9), false, 2.0)

	# Brass cylinder core & shear line
	var cyl_rect: Rect2 = Rect2(44.0, 16.0, w - 88.0, 118.0)
	_canvas.draw_rect(cyl_rect, Color(0.11, 0.13, 0.17, 1.0), true)
	_canvas.draw_rect(cyl_rect, Color(0.68, 0.56, 0.28, 0.85), false, 2.0)
	var shear_y: float = 78.0
	_canvas.draw_line(Vector2(cyl_rect.position.x + 6.0, shear_y), Vector2(cyl_rect.end.x - 6.0, shear_y), Color(0.95, 0.78, 0.32, 0.65), 1.5)

	# 3 Brass Tumbler Stacks
	for i: int in range(TOTAL_PINS):
		var px: float = w * 0.5 + float(i - 1) * 112.0
		var is_locked: bool = i < current_pin_index
		var is_active: bool = (i == current_pin_index) and not _completed_lock
		var ch_rect: Rect2 = Rect2(px - 22.0, 22.0, 44.0, 104.0)
		_canvas.draw_rect(ch_rect, Color(0.06, 0.08, 0.11, 1.0), true)
		_canvas.draw_rect(ch_rect, Color(0.42, 0.92, 0.58) if is_locked else (Color(0.98, 0.82, 0.30) if is_active else Color(0.32, 0.36, 0.44)), false, 2.0 if (is_locked or is_active) else 1.0)

		var lift: float = 26.0 if is_locked else (sin(sweep_pos * PI) * 8.0 if is_active else 0.0)
		# Spring coils at top
		for sp_i: int in range(4):
			var sy: float = 26.0 + float(sp_i) * (6.0 if is_locked else 9.0)
			_canvas.draw_line(Vector2(px - 12.0, sy), Vector2(px + 12.0, sy + 3.0), Color(0.56, 0.62, 0.70, 0.85), 1.6)

		# Driver pin (top brass) & Key pin (bottom brass)
		var driver_col: Color = Color(0.34, 0.92, 0.58) if is_locked else Color(0.86, 0.68, 0.28)
		var key_col: Color = Color(0.26, 0.78, 0.48) if is_locked else Color(0.96, 0.80, 0.36)
		_canvas.draw_rect(Rect2(px - 14.0, 62.0 - lift, 28.0, 26.0), driver_col, true)
		_canvas.draw_rect(Rect2(px - 14.0, 92.0 - lift, 28.0, 28.0), key_col, true)

	# Bottom Tension Sweep Track (`y = 148..178`)
	var bar_rect: Rect2 = Rect2(44.0, 148.0, w - 88.0, 28.0)
	_canvas.draw_rect(bar_rect, Color(0.08, 0.10, 0.14, 1.0), true)
	_canvas.draw_rect(bar_rect, Color(0.38, 0.45, 0.56, 0.9), false, 1.5)

	var active_idx: int = mini(current_pin_index, TOTAL_PINS - 1)
	var sc: float = sweet_centers[active_idx]
	var sw_x0: float = bar_rect.position.x + clampf(sc - sweet_width * 0.5, 0.0, 1.0) * bar_rect.size.x
	var sw_w: float = sweet_width * bar_rect.size.x
	_canvas.draw_rect(Rect2(sw_x0, bar_rect.position.y + 3.0, sw_w, bar_rect.size.y - 6.0), Color(0.18, 0.82, 0.48, 0.45), true)
	_canvas.draw_rect(Rect2(sw_x0, bar_rect.position.y + 3.0, sw_w, bar_rect.size.y - 6.0), Color(0.34, 0.96, 0.62, 0.95), false, 2.0)

	# Oscillating Phosphor Needle
	var needle_x: float = bar_rect.position.x + sweep_pos * bar_rect.size.x
	var needle_col: Color = Color(1.0, 0.86, 0.30, 1.0)
	if _flash_state > 0.0:
		needle_col = Color(0.32, 1.0, 0.62, 1.0) if _flash_success else Color(1.0, 0.28, 0.28, 1.0)
	_canvas.draw_line(Vector2(needle_x, bar_rect.position.y - 5.0), Vector2(needle_x, bar_rect.end.y + 5.0), needle_col, 3.5)
