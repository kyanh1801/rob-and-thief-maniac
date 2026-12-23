extends PanelContainer

## Street ATM 3-Pulse Waveform Skimmer Minigame (`HackerDeck` Lv1+ silent roadside skim).
## Lock 3 sequential frequency pulses; 2nd missed strike trips street ATM siren (`fail_atm_skim_from_minigame`)!
## Persists `skim_fail_strikes` onto `target_atm` immediately so `[ESC]` NEVER resets `1/2 -> 0/2`!

signal atm_skim_completed(target_atm: Object, peer_id: int)
signal atm_skim_failed(target_atm: Object, peer_id: int)
signal atm_skim_canceled(target_atm: Object, peer_id: int)

const TOTAL_PULSES: int = 3
const MAX_STRIKES: int = 2
const RESULT_HOLD_SEC: float = 0.35

var target_atm: Object = null
var active_peer_id: int = 1
var current_pulse_idx: int = 0
var strike_count: int = 0
var pulse_cursor: float = 0.15
var _pulse_dir: float = 1.0
var _window_centers: Array[float] = [0.52, 0.66, 0.38]
var _window_half_widths: Array[float] = [0.13, 0.115, 0.10]
var _wave_phase: float = 0.0
var _finished: bool = false
var _result_hold_timer: float = 0.0
var _settings_bound: Node = null

var _scope_canvas: Control = null
var _header_lbl: Label = null
var _sub_lbl: Label = null
var _status_lbl: Label = null
var _btn_lock: Button = null
var _btn_cancel: Button = null


func _ready() -> void:
	custom_minimum_size = Vector2(540.0, 356.0)
	UIThemeBuilder.style_panel(self, Color(0.04, 0.08, 0.12, 0.98), Color(0.24, 0.90, 0.84, 0.94), 2, 10, 16)
	_build_layout()
	_bind_settings_signal()
	_refresh_action_labels()


func _exit_tree() -> void:
	if _settings_bound != null and is_instance_valid(_settings_bound):
		var cb: Callable = Callable(self, "_on_settings_changed")
		if _settings_bound.is_connected("settings_changed", cb):
			_settings_bound.disconnect("settings_changed", cb)
	_settings_bound = null


func _bind_settings_signal() -> void:
	if get_tree() == null:
		return
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager")
	if sm != null and sm != _settings_bound and sm.has_signal("settings_changed"):
		_settings_bound = sm
		var cb: Callable = Callable(self, "_on_settings_changed")
		if not sm.is_connected("settings_changed", cb):
			sm.connect("settings_changed", cb)


func _on_settings_changed(section: String, _key: String, _val: Variant) -> void:
	if section in ["controls", "keybinds", "all"]:
		_refresh_action_labels()


func _build_layout() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	add_child(vbox)

	var header: HBoxContainer = HBoxContainer.new()
	_header_lbl = Label.new()
	_header_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_lbl.text = "HACKER DECK // TRÍCH XUẤT XUNG TỪ CÂY ATM ĐƯỜNG PHỐ"
	_header_lbl.add_theme_font_size_override("font_size", 14)
	_header_lbl.add_theme_color_override("font_color", Color(0.30, 0.95, 0.88))
	header.add_child(_header_lbl)

	_btn_cancel = Button.new()
	_btn_cancel.custom_minimum_size = Vector2(104.0, 28.0)
	_btn_cancel.focus_mode = Control.FOCUS_NONE
	_btn_cancel.text = "[ESC] NGẮT"
	UIThemeBuilder.style_button(_btn_cancel, Color(0.82, 0.36, 0.38), Color(0.18, 0.08, 0.10, 0.96), 11)
	_btn_cancel.pressed.connect(cancel_minigame)
	header.add_child(_btn_cancel)
	vbox.add_child(header)

	_sub_lbl = Label.new()
	_sub_lbl.add_theme_font_size_override("font_size", 12)
	_sub_lbl.add_theme_color_override("font_color", Color(0.76, 0.86, 0.94))
	vbox.add_child(_sub_lbl)

	_scope_canvas = Control.new()
	_scope_canvas.custom_minimum_size = Vector2(500.0, 188.0)
	_scope_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scope_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scope_canvas.draw.connect(_on_scope_draw)
	vbox.add_child(_scope_canvas)

	_btn_lock = Button.new()
	_btn_lock.custom_minimum_size = Vector2(262.0, 34.0)
	_btn_lock.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_btn_lock.focus_mode = Control.FOCUS_NONE
	UIThemeBuilder.style_button(_btn_lock, Color(0.28, 0.94, 0.80), Color(0.07, 0.19, 0.20, 0.96), 12)
	_btn_lock.pressed.connect(func() -> void: lock_current_pulse(false))
	vbox.add_child(_btn_lock)

	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.add_theme_color_override("font_color", Color(0.96, 0.86, 0.36))
	_status_lbl.text = "XUNG ĐÃ KHÓA: 0 / 3  |  LỖI BẢO MẬT: 0 / 2"
	vbox.add_child(_status_lbl)


func _resolve_key_badge(action_name: String, fallback_txt: String) -> String:
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager") if get_tree() != null else null
	if sm != null and sm.has_method("get_action_key_label"):
		var s: String = str(sm.call("get_action_key_label", action_name)).strip_edges().trim_prefix("[").trim_suffix("]")
		if not s.is_empty() and s != "?":
			return s
	if InputMap.has_action(action_name):
		for ev: InputEvent in InputMap.action_get_events(action_name):
			if ev is InputEventKey:
				var kev: InputEventKey = ev as InputEventKey
				var kc: Key = kev.physical_keycode if kev.physical_keycode != KEY_NONE else kev.keycode
				if kc != KEY_NONE:
					var ks: String = OS.get_keycode_string(kc).strip_edges().to_upper()
					if not ks.is_empty():
						return ks
	return fallback_txt


static func _matches_action_key(event: InputEvent, action_name: String, fallback_kc: Key) -> bool:
	if not (event is InputEventKey):
		return false
	var kev: InputEventKey = event as InputEventKey
	var ev_kc: Key = kev.physical_keycode if kev.physical_keycode != KEY_NONE else kev.keycode
	if InputMap.has_action(action_name):
		if event.is_action_pressed(action_name):
			return true
		var bound_events: Array[InputEvent] = InputMap.action_get_events(action_name)
		if not bound_events.is_empty():
			for aev: InputEvent in bound_events:
				if aev is InputEventKey:
					var ak: InputEventKey = aev as InputEventKey
					var act_kc: Key = ak.physical_keycode if ak.physical_keycode != KEY_NONE else ak.keycode
					if ev_kc != KEY_NONE and ev_kc == act_kc:
						return true
			return false
	return ev_kc == fallback_kc


func _refresh_action_labels() -> void:
	var jump_key: String = _resolve_key_badge("jump", "SPACE")
	var inter_key: String = _resolve_key_badge("interact", "E")
	if _sub_lbl != null:
		_sub_lbl.text = "Khóa 3 xung tần số liên tiếp ([%s] / [%s]) để rút tiền êm — Sai 2 lần sẽ hú còi báo động phố!" % [jump_key, inter_key]
	if _btn_lock != null:
		var step_num: int = clampi(current_pulse_idx + 1, 1, TOTAL_PULSES)
		_btn_lock.text = "[%s / %s] KHÓA XUNG TÍN HIỆU (%d/%d)" % [jump_key, inter_key, step_num, TOTAL_PULSES]


func is_holding_result_feedback() -> bool:
	return _result_hold_timer > 0.0


static func _get_method_arg_count(obj: Object, method_name: String) -> int:
	if obj == null:
		return -1
	for md: Dictionary in obj.get_method_list():
		if str(md.get("name", "")) == method_name:
			return (md.get("args", []) as Array).size()
	return -1


func open_session(atm_obj: Object, peer_id: int = 1, initial_strikes: int = -1) -> void:
	_bind_settings_signal()
	target_atm = atm_obj
	active_peer_id = peer_id
	current_pulse_idx = 0
	var persisted_strikes: int = initial_strikes
	if persisted_strikes < 0 and target_atm != null and is_instance_valid(target_atm) and "skim_fail_strikes" in target_atm:
		persisted_strikes = int(target_atm.get("skim_fail_strikes"))
	strike_count = clampi(maxi(0, persisted_strikes), 0, MAX_STRIKES - 1)
	pulse_cursor = 0.10
	_pulse_dir = 1.0
	_wave_phase = 0.0
	_finished = false
	_result_hold_timer = 0.0

	var hacker_bonus: float = 0.0
	if get_tree() != null:
		hacker_bonus = 0.02 * float(AutoloadBridge.get_skill_level(get_tree(), peer_id, "hacker_lv"))
	_window_centers = [0.52, 0.68, 0.36]
	_window_half_widths = [
		clampf(0.13 + hacker_bonus, 0.10, 0.20),
		clampf(0.115 + hacker_bonus, 0.095, 0.19),
		clampf(0.10 + hacker_bonus, 0.09, 0.18),
	]

	_refresh_action_labels()
	if _btn_lock != null:
		_btn_lock.disabled = false
	if _btn_cancel != null:
		_btn_cancel.disabled = false
	if strike_count > 0:
		_refresh_status_text(
			"XUNG ĐÃ KHÓA: 0 / %d  |  LỖI BẢO MẬT ĐÃ GHI NHẬN: %d / %d (SAI THÊM SẼ HÚ CÒI!)" % [TOTAL_PULSES, strike_count, MAX_STRIKES],
			Color(1.0, 0.52, 0.36)
		)
	else:
		_refresh_status_text("XUNG ĐÃ KHÓA: 0 / 3  |  LỖI BẢO MẬT: 0 / 2", Color(0.96, 0.86, 0.36))
	visible = true
	if _scope_canvas != null:
		_scope_canvas.queue_redraw()


func _refresh_status_text(msg: String, col: Color) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg
		_status_lbl.add_theme_color_override("font_color", col)


func _process(delta: float) -> void:
	if not visible:
		return
	if _finished:
		if _result_hold_timer > 0.0:
			_result_hold_timer = maxf(0.0, _result_hold_timer - delta)
			if _result_hold_timer <= 0.0:
				visible = false
		return
	_wave_phase = fmod(_wave_phase + delta * 6.4, TAU)
	var speed: float = 0.92 + float(current_pulse_idx) * 0.24
	pulse_cursor += _pulse_dir * speed * delta
	if pulse_cursor >= 0.96:
		pulse_cursor = 0.96
		_pulse_dir = -1.0
	elif pulse_cursor <= 0.04:
		pulse_cursor = 0.04
		_pulse_dir = 1.0
	if _scope_canvas != null:
		_scope_canvas.queue_redraw()


func handle_key_input(event: InputEvent) -> bool:
	if not visible:
		return false
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo:
			var kc: Key = kev.keycode if kev.keycode != KEY_NONE else kev.physical_keycode
			if _finished:
				if kc == KEY_ESCAPE:
					_result_hold_timer = 0.0
					return false
				return true
			if kc == KEY_ESCAPE:
				cancel_minigame()
				return true
			if _matches_action_key(event, "jump", KEY_SPACE) or _matches_action_key(event, "interact", KEY_E):
				lock_current_pulse(false)
				return true
			if (
				kc in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_ENTER, KEY_KP_ENTER]
				or _matches_action_key(event, "use_utility", KEY_F)
				or _matches_action_key(event, "move_forward", KEY_W)
				or _matches_action_key(event, "move_left", KEY_A)
				or _matches_action_key(event, "move_back", KEY_S)
				or _matches_action_key(event, "move_right", KEY_D)
			):
				return true
	return false


func lock_current_pulse(immediate_close: bool = false) -> bool:
	if _finished or not visible:
		return false
	var win_c: float = _window_centers[current_pulse_idx]
	var win_hw: float = _window_half_widths[current_pulse_idx]
	if absf(pulse_cursor - win_c) <= win_hw:
		current_pulse_idx += 1
		AutoloadBridge.play_sfx_ui(get_tree(), "signal_clone", -1.6)
		if current_pulse_idx >= TOTAL_PULSES:
			_finished = true
			if _btn_lock != null:
				_btn_lock.disabled = true
			if _btn_cancel != null:
				_btn_cancel.disabled = true
			_refresh_status_text("ĐÃ BẺ KHÓA 3/3 XUNG ATM — RÚT TIỀN MẶT ÊM RU!", Color(0.28, 0.98, 0.66))
			if _scope_canvas != null:
				_scope_canvas.queue_redraw()
			if immediate_close:
				_result_hold_timer = 0.0
				visible = false
			else:
				_result_hold_timer = RESULT_HOLD_SEC
			atm_skim_completed.emit(target_atm, active_peer_id)
			return true

		pulse_cursor = 0.08 if (current_pulse_idx % 2 == 1) else 0.92
		_pulse_dir = 1.0 if pulse_cursor < 0.5 else -1.0
		_refresh_action_labels()
		_refresh_status_text("XUNG ĐÃ KHÓA: %d / 3  |  LỖI BẢO MẬT: %d / %d" % [current_pulse_idx, strike_count, MAX_STRIKES], Color(0.32, 0.96, 0.78))
		if _scope_canvas != null:
			_scope_canvas.queue_redraw()
		return true

	strike_count += 1
	AutoloadBridge.play_sfx_ui(get_tree(), "alarm_beep", -2.2)
	if strike_count >= MAX_STRIKES:
		_finished = true
		if _btn_lock != null:
			_btn_lock.disabled = true
		if _btn_cancel != null:
			_btn_cancel.disabled = true
		_refresh_status_text("LỖI 2/2 — CÒI BÁO ĐỘNG CÂY ATM ĐÃ KÍCH HOẠT!", Color(1.0, 0.30, 0.32))
		if _scope_canvas != null:
			_scope_canvas.queue_redraw()
		if immediate_close:
			_result_hold_timer = 0.0
			visible = false
		else:
			_result_hold_timer = RESULT_HOLD_SEC
		atm_skim_failed.emit(target_atm, active_peer_id)
		return false

	# Persist non-terminal strike #1 onto target_atm immediately so [ESC] cannot wipe 1/2 -> 0/2!
	if target_atm != null and is_instance_valid(target_atm):
		if target_atm.has_method("fail_atm_skim_from_minigame") and _get_method_arg_count(target_atm, "fail_atm_skim_from_minigame") >= 2:
			target_atm.call("fail_atm_skim_from_minigame", active_peer_id, false)
		elif "skim_fail_strikes" in target_atm:
			target_atm.set("skim_fail_strikes", strike_count)

	_refresh_status_text("LỆCH TẦN SỐ! CẢNH BÁO: %d / %d (SAI THÊM 1 LẦN SẼ HÚ CÒI!)" % [strike_count, MAX_STRIKES], Color(1.0, 0.44, 0.34))
	if _scope_canvas != null:
		_scope_canvas.queue_redraw()
	return false


func solve_all_pulses_for_test() -> bool:
	while not _finished and current_pulse_idx < TOTAL_PULSES:
		pulse_cursor = _window_centers[current_pulse_idx]
		lock_current_pulse(true)
	return current_pulse_idx >= TOTAL_PULSES


func trigger_fail_strike_for_test() -> bool:
	pulse_cursor = 0.02
	return lock_current_pulse(true)


func cancel_minigame() -> void:
	if not visible or _finished:
		return
	_finished = true
	_result_hold_timer = 0.0
	AutoloadBridge.play_ui_click(get_tree())
	visible = false
	atm_skim_canceled.emit(target_atm, active_peer_id)


func _on_scope_draw() -> void:
	var sz: Vector2 = _scope_canvas.size
	if sz.x < 10.0:
		sz = Vector2(500.0, 188.0)

	_scope_canvas.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.02, 0.05, 0.08, 0.96), true)
	_scope_canvas.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.22, 0.72, 0.78, 0.55), false, 1.5)

	for gx: int in range(1, 10):
		var px: float = sz.x * float(gx) / 10.0
		_scope_canvas.draw_line(Vector2(px, 6.0), Vector2(px, sz.y - 6.0), Color(0.14, 0.32, 0.40, 0.25), 1.0)

	var pad_x: float = 22.0
	var track_w: float = sz.x - pad_x * 2.0
	for lane_i: int in range(TOTAL_PULSES):
		var lane_y: float = 34.0 + float(lane_i) * 56.0
		var lane_rect: Rect2 = Rect2(Vector2(pad_x, lane_y - 16.0), Vector2(track_w, 32.0))
		var is_done: bool = lane_i < current_pulse_idx
		var is_cur: bool = (lane_i == current_pulse_idx) and not _finished
		var is_fail_lane: bool = _finished and strike_count >= MAX_STRIKES and lane_i == current_pulse_idx
		var bg_c: Color = (
			Color(0.22, 0.05, 0.07, 0.95)
			if is_fail_lane
			else (Color(0.06, 0.18, 0.14, 0.92) if is_done else (Color(0.05, 0.11, 0.17, 0.95) if is_cur else Color(0.03, 0.06, 0.10, 0.78)))
		)
		var brd_c: Color = (
			Color(1.0, 0.30, 0.32, 0.95)
			if is_fail_lane
			else (Color(0.26, 0.92, 0.72, 0.88) if is_done else (Color(0.32, 0.88, 0.98, 0.85) if is_cur else Color(0.22, 0.36, 0.48, 0.45)))
		)
		_scope_canvas.draw_rect(lane_rect, bg_c, true)
		_scope_canvas.draw_rect(lane_rect, brd_c, false, 1.5)

		var wc: float = _window_centers[lane_i]
		var whw: float = _window_half_widths[lane_i]
		var wx0: float = pad_x + clampf(wc - whw, 0.0, 1.0) * track_w
		var ww: float = clampf(whw * 2.0, 0.05, 1.0) * track_w
		var win_col: Color = Color(0.20, 0.96, 0.64, 0.55 if is_done else 0.38)
		_scope_canvas.draw_rect(Rect2(Vector2(wx0, lane_y - 14.0), Vector2(ww, 28.0)), win_col, true)
		_scope_canvas.draw_rect(Rect2(Vector2(wx0, lane_y - 14.0), Vector2(ww, 28.0)), Color(0.38, 1.0, 0.76, 0.92), false, 1.8)

		if is_cur:
			var prev_pt: Vector2 = Vector2(pad_x, lane_y)
			var steps: int = 36
			for s_i: int in range(1, steps + 1):
				var t_x: float = float(s_i) / float(steps)
				var sx_pt: float = pad_x + t_x * track_w
				var amp: float = 9.0 if absf(t_x - pulse_cursor) < 0.14 else 3.5
				var sy_pt: float = lane_y + sin(t_x * 26.0 + _wave_phase + float(lane_i)) * amp
				var cur_pt: Vector2 = Vector2(sx_pt, sy_pt)
				_scope_canvas.draw_line(prev_pt, cur_pt, Color(0.36, 0.94, 1.0, 0.86), 1.8, true)
				prev_pt = cur_pt

			var cx: float = pad_x + pulse_cursor * track_w
			var in_win: bool = absf(pulse_cursor - wc) <= whw
			var bar_c: Color = Color(0.30, 1.0, 0.70, 1.0) if in_win else Color(1.0, 0.86, 0.30, 1.0)
			_scope_canvas.draw_line(Vector2(cx, lane_y - 18.0), Vector2(cx, lane_y + 18.0), Color(0.0, 0.0, 0.0, 0.92), 5.4)
			_scope_canvas.draw_line(Vector2(cx, lane_y - 18.0), Vector2(cx, lane_y + 18.0), bar_c, 2.8)
		elif is_done:
			var lx: float = pad_x + wc * track_w
			_scope_canvas.draw_line(Vector2(lx, lane_y - 14.0), Vector2(lx, lane_y + 14.0), Color(0.38, 1.0, 0.74, 0.96), 2.8)
