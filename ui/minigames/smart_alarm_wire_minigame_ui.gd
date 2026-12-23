extends PanelContainer

## Villa Exterior Smart Alarm Junction Box 3-Wire Cut Sabotage UI (`0` emojis, `0` RID leaks).
## Cutting `correct_wire_index` silently disables linked indoor `LaserTripwire3D`s WITHOUT cutting `BreakerBox3D` power!

signal smart_alarm_wire_cut(target_box: Object, wire_index: int, is_correct: bool, peer_id: int)
signal smart_alarm_wire_canceled(target_box: Object, peer_id: int)

const RESULT_HOLD_SEC: float = 0.35
const DEFAULT_WIRE_SPECS: Array[Dictionary] = [
	{"idx": 0, "name_vi": "ĐỎ", "bus_label": "MẠCH #1 — DÂY ĐỎ (CAO ÁP LASER)", "col": Color(0.96, 0.24, 0.26)},
	{"idx": 1, "name_vi": "XANH LAM", "bus_label": "MẠCH #2 — DÂY XANH LAM (XUNG QUANG HỌC)", "col": Color(0.24, 0.68, 1.0)},
	{"idx": 2, "name_vi": "VÀNG", "bus_label": "MẠCH #3 — DÂY VÀNG (RƠ-LE CẢM BIẾN)", "col": Color(0.98, 0.84, 0.20)},
]

var target_box: Object = null
var active_peer_id: int = 1
var correct_wire_index: int = 1
var is_wire_revealed: bool = false
var cut_wire_index: int = -1
var _finished: bool = false
var _result_hold_timer: float = 0.0
var _wire_names_vi: Array[String] = ["ĐỎ", "XANH LAM", "VÀNG"]
var _settings_bound: Node = null

var _intel_banner: PanelContainer = null
var _intel_lbl: Label = null
var _wire_canvas: Control = null
var _wire_buttons: Array[Button] = []
var _status_lbl: Label = null
var _btn_cancel: Button = null


func _ready() -> void:
	custom_minimum_size = Vector2(548.0, 364.0)
	UIThemeBuilder.style_panel(self, Color(0.05, 0.07, 0.11, 0.98), Color(0.32, 0.88, 0.98, 0.92), 2, 10, 16)
	_build_layout()
	_bind_settings_signal()
	_refresh_hint_label()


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
	if section in ["controls", "keybinds", "all"] and not _finished:
		_refresh_hint_label()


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


func _refresh_hint_label() -> void:
	if _status_lbl == null or _finished:
		return
	if is_wire_revealed:
		var inter_key: String = _resolve_key_badge("interact", "E")
		_status_lbl.text = "Nhấn [1] / [2] / [3] (hoặc [%s] để cắt ngay dây an toàn đã quét) trên mạch tương ứng." % inter_key
	else:
		_status_lbl.text = "Nhấn [1] / [2] / [3] hoặc bấm kìm cắt trên mạch dây tương ứng."
	_status_lbl.add_theme_color_override("font_color", Color(0.94, 0.86, 0.36))


func is_holding_result_feedback() -> bool:
	return _result_hold_timer > 0.0


func _build_layout() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	add_child(vbox)

	var header: HBoxContainer = HBoxContainer.new()
	var title: Label = Label.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text = "HỘP CÁP BÁO ĐỘNG THÔNG MINH // CẮT DÂY TẮT LASER NGẦM"
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.36, 0.90, 1.0))
	header.add_child(title)

	_btn_cancel = Button.new()
	_btn_cancel.custom_minimum_size = Vector2(104.0, 28.0)
	_btn_cancel.focus_mode = Control.FOCUS_NONE
	_btn_cancel.text = "[ESC] ĐÓNG"
	UIThemeBuilder.style_button(_btn_cancel, Color(0.82, 0.36, 0.38), Color(0.18, 0.08, 0.10, 0.96), 11)
	_btn_cancel.pressed.connect(cancel_minigame)
	header.add_child(_btn_cancel)
	vbox.add_child(header)

	var sub: Label = Label.new()
	sub.text = "Cắt đúng dây tín hiệu Laser để vô hiệu hóa hàng rào tia đỏ mà KHÔNG ngắt điện tổng biệt thự!"
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.76, 0.84, 0.94))
	vbox.add_child(sub)

	_intel_banner = PanelContainer.new()
	UIThemeBuilder.style_panel(_intel_banner, Color(0.06, 0.16, 0.13, 0.94), Color(0.24, 0.94, 0.66), 1, 6, 6)
	_intel_lbl = Label.new()
	_intel_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_intel_lbl.add_theme_font_size_override("font_size", 12)
	_intel_banner.add_child(_intel_lbl)
	vbox.add_child(_intel_banner)

	var body_hbox: HBoxContainer = HBoxContainer.new()
	body_hbox.add_theme_constant_override("separation", 12)
	vbox.add_child(body_hbox)

	_wire_canvas = Control.new()
	_wire_canvas.custom_minimum_size = Vector2(210.0, 174.0)
	_wire_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wire_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wire_canvas.draw.connect(_on_wire_schematic_draw)
	body_hbox.add_child(_wire_canvas)

	var btn_col: VBoxContainer = VBoxContainer.new()
	btn_col.add_theme_constant_override("separation", 12)
	for i: int in range(3):
		var spec: Dictionary = DEFAULT_WIRE_SPECS[i]
		var btn_w: Button = Button.new()
		btn_w.custom_minimum_size = Vector2(286.0, 48.0)
		btn_w.focus_mode = Control.FOCUS_NONE
		var cap_idx: int = i
		btn_w.pressed.connect(func() -> void: cut_wire(cap_idx, false))
		UIThemeBuilder.style_button(btn_w, spec["col"] as Color, Color(0.10, 0.13, 0.18, 0.96), 12)
		btn_col.add_child(btn_w)
		_wire_buttons.append(btn_w)
	body_hbox.add_child(btn_col)

	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.add_theme_color_override("font_color", Color(0.94, 0.86, 0.36))
	vbox.add_child(_status_lbl)


func open_session(box_obj: Object, peer_id: int = 1) -> void:
	_bind_settings_signal()
	target_box = box_obj
	active_peer_id = peer_id
	correct_wire_index = 1
	is_wire_revealed = false
	cut_wire_index = -1
	_finished = false
	_result_hold_timer = 0.0
	_wire_names_vi = ["ĐỎ", "XANH LAM", "VÀNG"]

	if target_box != null and is_instance_valid(target_box):
		if "correct_wire_index" in target_box:
			correct_wire_index = clampi(int(target_box.get("correct_wire_index")), 0, 2)
		for rev_prop: String in ["is_wire_revealed", "wire_revealed", "is_intel_revealed", "intel_revealed", "revealed_by_intel"]:
			if rev_prop in target_box and bool(target_box.get(rev_prop)):
				is_wire_revealed = true
				break
		if not is_wire_revealed and target_box.has_method("is_safe_wire_known"):
			is_wire_revealed = bool(target_box.call("is_safe_wire_known"))
		if not is_wire_revealed and target_box.has_method("is_safe_wire_revealed"):
			is_wire_revealed = bool(target_box.call("is_safe_wire_revealed"))
		if not is_wire_revealed and "house_id" in target_box and get_tree() != null:
			var hid: String = str(target_box.get("house_id")).strip_edges()
			var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
			if not hid.is_empty() and gs != null and gs.has_method("is_house_intel_revealed"):
				is_wire_revealed = bool(gs.call("is_house_intel_revealed", hid))
		if target_box.has_method("get_wire_color_name_vi"):
			for w_i: int in range(3):
				var nm: String = str(target_box.call("get_wire_color_name_vi", w_i)).strip_edges().to_upper()
				if not nm.is_empty():
					_wire_names_vi[w_i] = nm

	if _btn_cancel != null:
		_btn_cancel.disabled = false
	_refresh_wire_controls()
	_refresh_hint_label()
	visible = true
	if _wire_canvas != null:
		_wire_canvas.queue_redraw()


func _refresh_wire_controls() -> void:
	if _intel_banner != null and _intel_lbl != null:
		if is_wire_revealed:
			var safe_name: String = _wire_names_vi[clampi(correct_wire_index, 0, 2)]
			UIThemeBuilder.style_panel(_intel_banner, Color(0.06, 0.20, 0.14, 0.96), Color(0.24, 0.96, 0.66), 2, 6, 6)
			_intel_lbl.text = "MẬT BÁO DRONE / CAMERA MINI: HÃY CẮT DÂY [%d] MÀU %s!" % [correct_wire_index + 1, safe_name]
			_intel_lbl.add_theme_color_override("font_color", Color(0.32, 0.98, 0.68))
		else:
			UIThemeBuilder.style_panel(_intel_banner, Color(0.18, 0.13, 0.06, 0.96), Color(0.96, 0.76, 0.26), 1, 6, 6)
			_intel_lbl.text = "CHƯA QUÉT DRONE / CAMERA MINI — CẮT MÙ CÓ 67% NGUY CƠ HÚ CÒI BÁO ĐỘNG!"
			_intel_lbl.add_theme_color_override("font_color", Color(0.98, 0.82, 0.34))

	for i: int in range(_wire_buttons.size()):
		var btn: Button = _wire_buttons[i]
		var spec: Dictionary = DEFAULT_WIRE_SPECS[i]
		var col: Color = spec["col"] as Color
		var w_name: String = _wire_names_vi[i]
		var tag_suffix: String = "  [NÊN CẮT]" if (is_wire_revealed and i == correct_wire_index) else ""
		btn.disabled = _finished
		btn.text = "[%d] CẮT DÂY %s%s" % [i + 1, w_name, tag_suffix]
		var bg: Color = Color(0.09, 0.22, 0.16, 0.98) if (is_wire_revealed and i == correct_wire_index) else Color(0.10, 0.13, 0.18, 0.96)
		UIThemeBuilder.style_button(btn, col, bg, 12)


func _process(delta: float) -> void:
	if not visible or not _finished:
		return
	if _result_hold_timer > 0.0:
		_result_hold_timer = maxf(0.0, _result_hold_timer - delta)
		if _result_hold_timer <= 0.0:
			visible = false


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
			if kc == KEY_1 or kc == KEY_KP_1:
				cut_wire(0, false)
				return true
			if kc == KEY_2 or kc == KEY_KP_2:
				cut_wire(1, false)
				return true
			if kc == KEY_3 or kc == KEY_KP_3:
				cut_wire(2, false)
				return true
			if is_wire_revealed and (_matches_action_key(event, "interact", KEY_E) or _matches_action_key(event, "jump", KEY_SPACE)):
				cut_wire(correct_wire_index, false)
				return true
			if (
				kc in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]
				or _matches_action_key(event, "move_forward", KEY_W)
				or _matches_action_key(event, "move_left", KEY_A)
				or _matches_action_key(event, "move_back", KEY_S)
				or _matches_action_key(event, "move_right", KEY_D)
			):
				return true
	return false


func cut_wire(wire_idx: int, immediate_close: bool = false) -> bool:
	if _finished or not visible or wire_idx < 0 or wire_idx > 2:
		return false
	_finished = true
	cut_wire_index = wire_idx
	var is_ok: bool = (wire_idx == correct_wire_index)
	for btn: Button in _wire_buttons:
		btn.disabled = true
	if _btn_cancel != null:
		_btn_cancel.disabled = true
	AutoloadBridge.play_sfx_ui(get_tree(), "wire_snip", -1.2)
	if not is_ok:
		AutoloadBridge.play_sfx_ui(get_tree(), "alarm_beep", -2.0)

	if _status_lbl != null:
		if is_ok:
			_status_lbl.text = "ĐÃ CẮT ĐỨT MẠCH LASER NGẦM — ĐÈN BIỆT THỰ VẪN SÁNG BÌNH THƯỜNG!"
			_status_lbl.add_theme_color_override("font_color", Color(0.30, 0.98, 0.66))
		else:
			_status_lbl.text = "CẮT NHẦM DÂY CHỐNG TRỘM — CÒI BÁO ĐỘNG ĐÃ KÍCH HOẠT!"
			_status_lbl.add_theme_color_override("font_color", Color(1.0, 0.32, 0.34))

	if _wire_canvas != null:
		_wire_canvas.queue_redraw()
	if immediate_close:
		_result_hold_timer = 0.0
		visible = false
	else:
		_result_hold_timer = RESULT_HOLD_SEC
	smart_alarm_wire_cut.emit(target_box, wire_idx, is_ok, active_peer_id)
	return is_ok


func solve_correct_wire_for_test() -> bool:
	return cut_wire(correct_wire_index, true)


func cancel_minigame() -> void:
	if not visible or _finished:
		return
	_finished = true
	_result_hold_timer = 0.0
	AutoloadBridge.play_ui_click(get_tree())
	visible = false
	smart_alarm_wire_canceled.emit(target_box, active_peer_id)


func _on_wire_schematic_draw() -> void:
	var sz: Vector2 = _wire_canvas.size
	if sz.x < 10.0:
		sz = Vector2(210.0, 174.0)

	_wire_canvas.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.03, 0.05, 0.09, 0.96), true)
	_wire_canvas.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.24, 0.56, 0.72, 0.62), false, 1.5)

	for i: int in range(3):
		var wy: float = 34.0 + float(i) * 53.0
		var col: Color = DEFAULT_WIRE_SPECS[i]["col"] as Color
		var p_left: Vector2 = Vector2(16.0, wy)
		var p_right: Vector2 = Vector2(sz.x - 16.0, wy)

		_wire_canvas.draw_circle(p_left, 5.5, Color(0.68, 0.74, 0.82))
		_wire_canvas.draw_circle(p_right, 5.5, Color(0.68, 0.74, 0.82))

		if cut_wire_index == i:
			var mid_l: Vector2 = Vector2(sz.x * 0.42, wy - 6.0)
			var mid_r: Vector2 = Vector2(sz.x * 0.58, wy + 6.0)
			_wire_canvas.draw_line(p_left, mid_l, col, 4.2, true)
			_wire_canvas.draw_line(mid_r, p_right, col, 4.2, true)
			var spark_c: Color = Color(0.32, 1.0, 0.72, 0.95) if (i == correct_wire_index) else Color(1.0, 0.36, 0.34, 0.96)
			_wire_canvas.draw_circle(Vector2(sz.x * 0.5, wy), 4.5, spark_c)
		else:
			var c1: Vector2 = Vector2(sz.x * 0.35, wy + (4.0 if i == 1 else -3.0))
			var c2: Vector2 = Vector2(sz.x * 0.65, wy + (-4.0 if i == 1 else 3.0))
			_wire_canvas.draw_line(p_left, c1, Color(0.0, 0.0, 0.0, 0.82), 6.4, true)
			_wire_canvas.draw_line(c1, c2, Color(0.0, 0.0, 0.0, 0.82), 6.4, true)
			_wire_canvas.draw_line(c2, p_right, Color(0.0, 0.0, 0.0, 0.82), 6.4, true)
			_wire_canvas.draw_line(p_left, c1, col, 3.8, true)
			_wire_canvas.draw_line(c1, c2, col, 3.8, true)
			_wire_canvas.draw_line(c2, p_right, col, 3.8, true)

			if is_wire_revealed and i == correct_wire_index:
				var m_pt: Vector2 = Vector2(sz.x * 0.5, wy)
				_wire_canvas.draw_arc(m_pt, 10.5, 0.0, TAU, 20, Color(0.26, 0.98, 0.68, 0.95), 2.0, true)
