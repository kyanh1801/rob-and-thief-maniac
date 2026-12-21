extends PanelContainer

## Precision Rotary `0–99` Steel Safe Dial + Stethoscope Acoustic `dB` Oscilloscope Minigame.
## Features `D -> A -> D` direction indicator, 3 `[ __ ]` digit slots preserving cracked progress on ESC,
## and live `18 dB -> 24 dB -> 30 dB` phosphor waveform bar + `safe_dial_tick` audio clicks!

signal safe_crack_completed(target_safe: Object, peer_id: int)
signal safe_crack_canceled(target_safe: Object, peer_id: int)

var target_safe: Object = null
var active_peer_id: int = 1
var has_stethoscope: bool = false
var combo_digits: Array[int] = [24, 68, 15]
var unlocked_stage: int = 0
var current_dial_float: float = 0.0
var current_dial_int: int = 0
var current_db_reading: float = 18.0

var _wave_phase: float = 0.0
var _last_tick_int: int = 0
var _completed: bool = false

var _dir_banner_lbl: Label = null
var _slots_lbl: Label = null
var _scope_lbl: Label = null
var _canvas: Control = null
var _status_lbl: Label = null
var _btn_ccw: Button = null
var _btn_cw: Button = null
var _btn_lock: Button = null
var _btn_cancel: Button = null


func _ready() -> void:
	custom_minimum_size = Vector2(580.0, 430.0)
	UIThemeBuilder.style_panel(self, Color(0.06, 0.08, 0.11, 0.98), Color(0.76, 0.82, 0.90, 0.90), 2, 8, 16)
	_build_layout()


func _build_layout() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	add_child(vbox)

	var header: HBoxContainer = HBoxContainer.new()
	var title: Label = Label.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text = "MỞ KHÓA KÉT SẮT CƠ HỌC // NÚM XOAY 0-99 & ỐNG NGHE dB"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color(0.96, 0.84, 0.34))
	header.add_child(title)

	_btn_cancel = Button.new()
	_btn_cancel.focus_mode = Control.FOCUS_NONE
	_btn_cancel.custom_minimum_size = Vector2(124.0, 30.0)
	_btn_cancel.text = "[ESC] LƯU & RỜI"
	UIThemeBuilder.style_button(_btn_cancel, Color(0.76, 0.34, 0.36), Color(0.20, 0.09, 0.11, 0.96), 12)
	_btn_cancel.pressed.connect(cancel_minigame)
	header.add_child(_btn_cancel)
	vbox.add_child(header)

	_dir_banner_lbl = Label.new()
	_dir_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dir_banner_lbl.add_theme_font_size_override("font_size", 13)
	_dir_banner_lbl.add_theme_color_override("font_color", Color(0.36, 0.88, 1.0))
	vbox.add_child(_dir_banner_lbl)

	_slots_lbl = Label.new()
	_slots_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_slots_lbl.add_theme_font_size_override("font_size", 16)
	_slots_lbl.add_theme_color_override("font_color", Color(0.34, 0.96, 0.62))
	vbox.add_child(_slots_lbl)

	_canvas = Control.new()
	_canvas.custom_minimum_size = Vector2(540.0, 225.0)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_on_canvas_draw)
	vbox.add_child(_canvas)

	_scope_lbl = Label.new()
	_scope_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_scope_lbl.add_theme_font_size_override("font_size", 12)
	vbox.add_child(_scope_lbl)

	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.add_theme_font_size_override("font_size", 13)
	_status_lbl.add_theme_color_override("font_color", Color(0.84, 0.90, 0.98))
	vbox.add_child(_status_lbl)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	_btn_ccw = Button.new()
	_btn_ccw.focus_mode = Control.FOCUS_NONE
	_btn_ccw.custom_minimum_size = Vector2(128.0, 36.0)
	_btn_ccw.text = "[A] QUAY TRÁI (-1)"
	UIThemeBuilder.style_button(_btn_ccw, Color(0.45, 0.62, 0.82), Color(0.10, 0.14, 0.20, 0.96), 12)
	_btn_ccw.pressed.connect(func() -> void: step_dial(-1))
	btn_row.add_child(_btn_ccw)

	_btn_lock = Button.new()
	_btn_lock.focus_mode = Control.FOCUS_NONE
	_btn_lock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_lock.custom_minimum_size = Vector2(0.0, 36.0)
	_btn_lock.text = "[SPACE / E] CHỐT MÃ SỐ ĐANG CHỌN"
	UIThemeBuilder.style_button(_btn_lock, Color(0.32, 0.92, 0.58), Color(0.09, 0.22, 0.15, 0.96), 13)
	_btn_lock.pressed.connect(lock_current_dial_digit)
	btn_row.add_child(_btn_lock)

	_btn_cw = Button.new()
	_btn_cw.focus_mode = Control.FOCUS_NONE
	_btn_cw.custom_minimum_size = Vector2(128.0, 36.0)
	_btn_cw.text = "[D] QUAY PHẢI (+1)"
	UIThemeBuilder.style_button(_btn_cw, Color(0.45, 0.62, 0.82), Color(0.10, 0.14, 0.20, 0.96), 12)
	_btn_cw.pressed.connect(func() -> void: step_dial(1))
	btn_row.add_child(_btn_cw)
	vbox.add_child(btn_row)


func open_session(safe_obj: Object, peer_id: int) -> void:
	target_safe = safe_obj
	active_peer_id = peer_id
	has_stethoscope = AutoloadBridge.has_stethoscope(get_tree(), peer_id)
	_completed = false
	combo_digits = [24, 68, 15]
	unlocked_stage = 0

	if target_safe != null:
		if "combo_digits" in target_safe:
			var raw_c: Variant = target_safe.get("combo_digits")
			if raw_c is PackedInt32Array and (raw_c as PackedInt32Array).size() >= 3:
				var p_arr: PackedInt32Array = raw_c as PackedInt32Array
				combo_digits = [int(p_arr[0]), int(p_arr[1]), int(p_arr[2])]
			elif raw_c is Array and (raw_c as Array).size() >= 3:
				var a_arr: Array = raw_c as Array
				combo_digits = [int(a_arr[0]), int(a_arr[1]), int(a_arr[2])]
		if "unlocked_stage" in target_safe:
			unlocked_stage = clampi(int(target_safe.get("unlocked_stage")), 0, 3)

	_last_tick_int = current_dial_int
	_recompute_db()
	var k_left: String = _get_action_key_tag("move_left", "A")
	var k_right: String = _get_action_key_tag("move_right", "D")
	var k_fast: String = _get_action_key_tag("sprint", "SHIFT")
	var k_jump: String = _get_action_key_tag("jump", "SPACE")
	var k_inter: String = _get_action_key_tag("interact", "E")
	if _btn_ccw != null:
		_btn_ccw.text = "[%s] QUAY TRÁI (-1)" % k_left
	if _btn_cw != null:
		_btn_cw.text = "[%s] QUAY PHẢI (+1)" % k_right
	if _btn_lock != null:
		_btn_lock.text = "[%s / %s] CHỐT MÃ SỐ ĐANG CHỌN" % [k_jump, k_inter]
	_refresh_labels("Giữ [%s]/[%s] để xoay núm (giữ [%s] xoay nhanh). Đóng [ESC] vẫn giữ nguyên các số đã dò được!" % [k_left, k_right, k_fast])
	visible = true
	if _canvas != null:
		_canvas.queue_redraw()


func _get_action_key_tag(action_name: String, fallback_key: String) -> String:
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager") if is_inside_tree() else null
	if sm != null and sm.has_method("get_action_key_label"):
		var lbl: String = str(sm.call("get_action_key_label", action_name)).strip_edges().to_upper()
		if not lbl.is_empty() and lbl != "?":
			return lbl.trim_prefix("[").trim_suffix("]")
	return fallback_key


func _process(delta: float) -> void:
	if not visible or _completed:
		return
	_wave_phase += delta * (14.0 if current_db_reading >= 29.0 else (8.5 if current_db_reading >= 23.0 else 4.5))

	var rot_axis: float = 0.0
	var go_right: bool = (
		Input.is_key_pressed(KEY_D)
		or Input.is_key_pressed(KEY_RIGHT)
		or (InputMap.has_action("move_right") and Input.is_action_pressed("move_right"))
	)
	var go_left: bool = (
		Input.is_key_pressed(KEY_A)
		or Input.is_key_pressed(KEY_LEFT)
		or (InputMap.has_action("move_left") and Input.is_action_pressed("move_left"))
	)
	if go_right:
		rot_axis += 1.0
	if go_left:
		rot_axis -= 1.0

	if absf(rot_axis) > 0.01:
		var fast_spin: bool = Input.is_key_pressed(KEY_SHIFT) or (InputMap.has_action("sprint") and Input.is_action_pressed("sprint"))
		var spd: float = 34.0 if fast_spin else 11.5
		current_dial_float = fposmod(current_dial_float + rot_axis * spd * delta, 100.0)
		var next_int: int = posmod(roundi(current_dial_float), 100)
		if next_int != _last_tick_int:
			_last_tick_int = next_int
			current_dial_int = next_int
			_recompute_db()
			var tick_vol: float = -0.5 if current_db_reading >= 29.5 else (-3.5 if current_db_reading >= 23.5 else -7.0)
			AutoloadBridge.play_sfx_ui(get_tree(), "safe_dial_tick", tick_vol)
			_refresh_labels()

	if _canvas != null:
		_canvas.queue_redraw()


func handle_key_input(event: InputEvent) -> bool:
	if not visible or _completed:
		return false
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo:
			var kc: Key = kev.keycode if kev.keycode != KEY_NONE else kev.physical_keycode
			if kc == KEY_ESCAPE:
				cancel_minigame()
				return true
			var lock_action_hit: bool = (
				(InputMap.has_action("jump") and event.is_action_pressed("jump"))
				or (InputMap.has_action("interact") and event.is_action_pressed("interact"))
			)
			if kc == KEY_SPACE or kc == KEY_E or kc == KEY_ENTER or kc == KEY_KP_ENTER or lock_action_hit:
				lock_current_dial_digit()
				return true
	return false


func step_dial(delta_steps: int) -> void:
	set_dial_value(posmod(current_dial_int + delta_steps, 100))


## Deterministic QA / Playtester helper to position dial at an exact `0..99` integer and update acoustic `dB`.
func set_dial_value(val: int) -> void:
	current_dial_int = posmod(val, 100)
	current_dial_float = float(current_dial_int)
	_last_tick_int = current_dial_int
	_recompute_db()
	AutoloadBridge.play_sfx_ui(get_tree(), "safe_dial_tick", -2.5)
	_refresh_labels()
	if _canvas != null:
		_canvas.queue_redraw()


func get_current_db_reading() -> float:
	return current_db_reading


func _recompute_db() -> void:
	if target_safe != null and target_safe.has_method("get_acoustic_db_at_dial"):
		current_db_reading = float(target_safe.call("get_acoustic_db_at_dial", current_dial_int, has_stethoscope))
		return

	if unlocked_stage >= combo_digits.size():
		current_db_reading = 30.0
		return
	var target_digit: int = combo_digits[unlocked_stage]
	var diff: int = absi(current_dial_int - target_digit)
	var circ_diff: int = mini(diff, 100 - diff)
	if has_stethoscope:
		if circ_diff == 0:
			current_db_reading = 30.0
		elif circ_diff <= 5:
			current_db_reading = 24.0
		else:
			current_db_reading = 18.0
	else:
		current_db_reading = 20.0 if circ_diff == 0 else 18.0


func lock_current_dial_digit() -> bool:
	if not visible or _completed:
		return false

	var matched: bool = false
	if target_safe != null and target_safe.has_method("submit_dial_digit"):
		var res_var: Variant = target_safe.call("submit_dial_digit", active_peer_id, current_dial_int)
		if res_var is Dictionary:
			var rd: Dictionary = res_var as Dictionary
			matched = bool(rd.get("matched", rd.get("ok", false)))
			if rd.has("unlocked_stage"):
				unlocked_stage = int(rd["unlocked_stage"])
			elif "unlocked_stage" in target_safe:
				unlocked_stage = int(target_safe.get("unlocked_stage"))
		elif typeof(res_var) == TYPE_BOOL:
			matched = bool(res_var)
			if "unlocked_stage" in target_safe:
				unlocked_stage = int(target_safe.get("unlocked_stage"))
	else:
		if unlocked_stage < combo_digits.size() and current_dial_int == combo_digits[unlocked_stage]:
			matched = true
			unlocked_stage += 1
			if target_safe != null and "unlocked_stage" in target_safe:
				target_safe.set("unlocked_stage", unlocked_stage)

	if matched:
		AutoloadBridge.play_sfx_ui(get_tree(), "safe_unlock_clunk", -1.0)
		_recompute_db()
		if unlocked_stage >= 3 or (target_safe != null and "is_unlocked" in target_safe and bool(target_safe.get("is_unlocked"))):
			_completed = true
			if target_safe != null and target_safe.has_method("unlock_safe"):
				if not ("is_unlocked" in target_safe and bool(target_safe.get("is_unlocked"))):
					target_safe.call("unlock_safe", active_peer_id, "stethoscope_dial")
			_refresh_labels("ĐÃ MỞ KHÓA KÉT SẮT THÀNH CÔNG (3/3 MÃ SỐ)!")
			safe_crack_completed.emit(target_safe, active_peer_id)
			return true

		_refresh_labels("CHỐT ĐÚNG MÃ SỐ #%d! TIẾP TỤC DÒ MÃ SỐ #%d." % [unlocked_stage, unlocked_stage + 1])
		if _canvas != null:
			_canvas.queue_redraw()
		return true

	AutoloadBridge.play_sfx_ui(get_tree(), "pos_denied", -3.0)
	_refresh_labels("SAI VỊ TRÍ SỐ %02d — LẮNG NGHE XUNG 30 dB RỒI BẤM CHỐT!" % current_dial_int, true)
	return false


func cancel_minigame() -> void:
	if not visible:
		return
	AutoloadBridge.play_ui_click(get_tree())
	visible = false
	safe_crack_canceled.emit(target_safe, active_peer_id)


func _refresh_labels(status_override: String = "", is_err: bool = false) -> void:
	var k_left: String = _get_action_key_tag("move_left", "A")
	var k_right: String = _get_action_key_tag("move_right", "D")
	var dirs: Array[String] = [
		"BƯỚC 1: QUAY PHẢI [%s]" % k_right,
		"BƯỚC 2: QUAY TRÁI [%s]" % k_left,
		"BƯỚC 3: QUAY PHẢI [%s]" % k_right,
	]
	var dir_parts: PackedStringArray = PackedStringArray()
	for i: int in range(3):
		if i < unlocked_stage:
			dir_parts.append("[OK] %s" % dirs[i])
		elif i == unlocked_stage:
			dir_parts.append(">> %s <<" % dirs[i])
		else:
			dir_parts.append(dirs[i])
	if _dir_banner_lbl != null:
		_dir_banner_lbl.text = "  ->  ".join(dir_parts)

	var slot_strs: PackedStringArray = PackedStringArray()
	for s_i: int in range(3):
		if s_i < unlocked_stage and s_i < combo_digits.size():
			slot_strs.append("[ %02d ]" % combo_digits[s_i])
		else:
			slot_strs.append("[ __ ]")
	if _slots_lbl != null:
		_slots_lbl.text = "MÃ KÉT ĐÃ DÒ:   %s     |     NÚM HIỆN TẠI: %02d" % ["   ".join(slot_strs), current_dial_int]

	if _scope_lbl != null:
		if has_stethoscope:
			_scope_lbl.text = "ỐNG NGHE PHÁ KÉT: ĐANG ĐO XUNG CƠ HỌC  %.0f dB  (18 dB Nền -> 24 dB Gần -> 30 dB Đúng Số!)" % current_db_reading
			_scope_lbl.add_theme_color_override(
				"font_color",
				Color(0.32, 1.0, 0.58) if current_db_reading >= 29.5 else (Color(1.0, 0.84, 0.28) if current_db_reading >= 23.5 else Color(0.58, 0.72, 0.86))
			)
		else:
			_scope_lbl.text = "CHƯA CÓ ỐNG NGHE (Tín hiệu mờ %.0f dB — Hãy mua Ống Nghe $130 ở Căn cứ để bắt xung 30 dB!)" % current_db_reading
			_scope_lbl.add_theme_color_override("font_color", Color(0.92, 0.62, 0.34))

	if _status_lbl != null and not status_override.is_empty():
		_status_lbl.text = status_override
		_status_lbl.add_theme_color_override("font_color", Color(1.0, 0.36, 0.34) if is_err else Color(0.84, 0.92, 1.0))


func _on_canvas_draw() -> void:
	var w: float = _canvas.size.x if _canvas.size.x > 10.0 else 540.0
	var h: float = _canvas.size.y if _canvas.size.y > 10.0 else 225.0
	_canvas.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.04, 0.06, 0.09, 1.0), true)
	_canvas.draw_rect(Rect2(1.0, 1.0, w - 2.0, h - 2.0), Color(0.24, 0.30, 0.38, 0.9), false, 1.5)

	# Left Side: Precision Rotary 0-99 Steel Safe Dial
	var dial_c: Vector2 = Vector2(142.0, h * 0.5 + 4.0)
	var outer_r: float = 92.0
	_canvas.draw_circle(dial_c, outer_r + 7.0, Color(0.16, 0.19, 0.24, 1.0))
	_canvas.draw_arc(dial_c, outer_r + 7.0, 0.0, TAU, 48, Color(0.76, 0.62, 0.28, 0.9), 2.5, true)
	_canvas.draw_circle(dial_c, outer_r, Color(0.09, 0.11, 0.15, 1.0))

	# Top Red Index Notch
	var notch_pts: PackedVector2Array = PackedVector2Array([
		dial_c + Vector2(0.0, -outer_r - 2.0),
		dial_c + Vector2(-6.0, -outer_r - 13.0),
		dial_c + Vector2(6.0, -outer_r - 13.0),
	])
	_canvas.draw_colored_polygon(notch_pts, Color(1.0, 0.24, 0.24, 1.0))

	var rot_offset: float = -float(current_dial_int) / 100.0 * TAU - PI * 0.5
	for tick_i: int in range(100):
		var ang: float = float(tick_i) / 100.0 * TAU + rot_offset
		var dir_v: Vector2 = Vector2(cos(ang), sin(ang))
		var is_major: bool = (tick_i % 10 == 0)
		var is_mid: bool = (tick_i % 5 == 0)
		var r_in: float = outer_r - (15.0 if is_major else (10.0 if is_mid else 5.5))
		var col_t: Color = Color(0.98, 0.86, 0.38, 0.95) if tick_i == current_dial_int else (Color(0.82, 0.88, 0.96, 0.85) if is_major else Color(0.45, 0.52, 0.62, 0.65))
		_canvas.draw_line(dial_c + dir_v * r_in, dial_c + dir_v * (outer_r - 2.0), col_t, 2.2 if is_major else 1.1)

	# Knurled center spindle
	_canvas.draw_circle(dial_c, 34.0, Color(0.18, 0.22, 0.28, 1.0))
	_canvas.draw_arc(dial_c, 34.0, 0.0, TAU, 32, Color(0.84, 0.72, 0.34, 0.9), 2.0, true)

	# Right Side: Stethoscope Acoustic dB Oscilloscope & Segmented Level Bar
	var scope_rect: Rect2 = Rect2(272.0, 20.0, w - 290.0, 128.0)
	_canvas.draw_rect(scope_rect, Color(0.02, 0.05, 0.04, 1.0), true)
	_canvas.draw_rect(scope_rect, Color(0.20, 0.48, 0.38, 0.85), false, 1.5)

	# Grid lines
	for gy: int in range(1, 4):
		var ly: float = scope_rect.position.y + scope_rect.size.y * (float(gy) / 4.0)
		_canvas.draw_line(Vector2(scope_rect.position.x, ly), Vector2(scope_rect.end.x, ly), Color(0.12, 0.28, 0.22, 0.55), 1.0)

	# Phosphor acoustic waveform
	var amp_ratio: float = clampf((current_db_reading - 16.0) / 14.0, 0.08, 1.0)
	var wave_col: Color = Color(0.28, 1.0, 0.58, 0.95) if current_db_reading >= 29.5 else (Color(1.0, 0.84, 0.26, 0.95) if current_db_reading >= 23.5 else Color(0.26, 0.78, 0.62, 0.75))
	var prev_pt: Vector2 = Vector2.ZERO
	var steps: int = 56
	for s_i: int in range(steps + 1):
		var t_x: float = float(s_i) / float(steps)
		var env_win: float = sin(t_x * PI)
		var y_off: float = sin(t_x * 18.0 + _wave_phase) * cos(t_x * 7.0 - _wave_phase * 0.5) * env_win * (scope_rect.size.y * 0.42 * amp_ratio)
		var pt: Vector2 = Vector2(scope_rect.position.x + t_x * scope_rect.size.x, scope_rect.position.y + scope_rect.size.y * 0.5 + y_off)
		if s_i > 0:
			_canvas.draw_line(prev_pt, pt, wave_col, 2.2, true)
		prev_pt = pt

	# 18 dB -> 24 dB -> 30 dB Meter Bar
	var meter_rect: Rect2 = Rect2(272.0, 166.0, w - 290.0, 32.0)
	_canvas.draw_rect(meter_rect, Color(0.07, 0.09, 0.12, 1.0), true)
	_canvas.draw_rect(meter_rect, Color(0.32, 0.40, 0.50, 0.9), false, 1.5)
	var fill_ratio: float = clampf((current_db_reading - 15.0) / 15.0, 0.08, 1.0)
	_canvas.draw_rect(Rect2(meter_rect.position.x + 3.0, meter_rect.position.y + 3.0, (meter_rect.size.x - 6.0) * fill_ratio, meter_rect.size.y - 6.0), wave_col, true)
