extends PanelContainer

## Silent Crouch-Pickpocket Moving Sweet-Spot Ring Minigame (`1.25s` sweep, `0` emojis, `0` RID leaks).
## Cancels & alerts immediately on red-zone miss, uncrouch, `> 1.90m` drift, damage, or target alert state.

signal pickpocket_completed(target_npc: Object, peer_id: int)
signal pickpocket_failed(target_npc: Object, peer_id: int)
signal pickpocket_canceled(target_npc: Object, peer_id: int)

const SWEEP_DURATION_SEC: float = 1.25
const MAX_SAFE_DISTANCE_M: float = 1.90
const RESULT_HOLD_SEC: float = 0.35

var target_npc: Object = null
var active_peer_id: int = 1
var cursor_ratio: float = 0.0
var sweet_start_ratio: float = 0.54
var sweet_end_ratio: float = 0.78
var last_failure_reason_code: String = "missed_sweet_spot"

var _sweep_dir: float = 1.0
var _elapsed_sec: float = 0.0
var _finished: bool = false
var _result_hold_timer: float = 0.0
var _enforce_live_guardrails: bool = false
var _start_player_hp: float = -1.0
var _flash_state: int = 0 # 0 = active, 1 = win, -1 = fail
var _settings_bound: Node = null

var _ring_canvas: Control = null
var _title_lbl: Label = null
var _target_lbl: Label = null
var _hint_lbl: Label = null
var _status_lbl: Label = null
var _btn_grab: Button = null
var _btn_cancel: Button = null


func _ready() -> void:
	custom_minimum_size = Vector2(460.0, 340.0)
	UIThemeBuilder.style_panel(self, Color(0.05, 0.08, 0.12, 0.97), Color(0.26, 0.92, 0.68, 0.92), 2, 10, 16)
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
	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.text = "MÓC TÚI ÁM HÀNH // KHÔNG GÂY TIẾNG ĐỘNG"
	_title_lbl.add_theme_font_size_override("font_size", 14)
	_title_lbl.add_theme_color_override("font_color", Color(0.32, 0.96, 0.70))
	header.add_child(_title_lbl)

	_btn_cancel = Button.new()
	_btn_cancel.custom_minimum_size = Vector2(102.0, 28.0)
	_btn_cancel.focus_mode = Control.FOCUS_NONE
	_btn_cancel.text = "[ESC] RÚT TAY"
	UIThemeBuilder.style_button(_btn_cancel, Color(0.82, 0.36, 0.38), Color(0.18, 0.08, 0.10, 0.96), 11)
	_btn_cancel.pressed.connect(cancel_minigame)
	header.add_child(_btn_cancel)
	vbox.add_child(header)

	_target_lbl = Label.new()
	_target_lbl.text = "Mục tiêu: Dân Thường (Giữ ngồi rón rén <= 1.9m)"
	_target_lbl.add_theme_font_size_override("font_size", 12)
	_target_lbl.add_theme_color_override("font_color", Color(0.76, 0.84, 0.94))
	vbox.add_child(_target_lbl)

	_ring_canvas = Control.new()
	_ring_canvas.custom_minimum_size = Vector2(420.0, 178.0)
	_ring_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ring_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring_canvas.draw.connect(_on_ring_canvas_draw)
	vbox.add_child(_ring_canvas)

	_hint_lbl = Label.new()
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.add_theme_font_size_override("font_size", 12)
	_hint_lbl.add_theme_color_override("font_color", Color(0.94, 0.88, 0.42))
	vbox.add_child(_hint_lbl)

	_btn_grab = Button.new()
	_btn_grab.custom_minimum_size = Vector2(246.0, 34.0)
	_btn_grab.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_btn_grab.focus_mode = Control.FOCUS_NONE
	UIThemeBuilder.style_button(_btn_grab, Color(0.28, 0.94, 0.66), Color(0.08, 0.20, 0.16, 0.96), 12)
	_btn_grab.pressed.connect(func() -> void: attempt_grab_now(false))
	vbox.add_child(_btn_grab)

	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.add_theme_color_override("font_color", Color(0.72, 0.84, 0.96))
	_status_lbl.text = "ĐANG LUỒN TAY VÀO TÚI ÁO..."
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
	var util_key: String = _resolve_key_badge("use_utility", "F")
	var inter_key: String = _resolve_key_badge("interact", "E")
	if _hint_lbl != null:
		_hint_lbl.text = "Nhấn [%s] / [%s] / [%s] khi kim quét vào cung XANH NGỌC (1.25s)!" % [jump_key, util_key, inter_key]
	if _btn_grab != null:
		_btn_grab.text = "[%s / %s] CHỘP VÍ NGAY" % [jump_key, util_key]


func is_holding_result_feedback() -> bool:
	return _result_hold_timer > 0.0


func open_session(npc_obj: Object, peer_id: int = 1) -> void:
	_bind_settings_signal()
	target_npc = npc_obj
	active_peer_id = peer_id
	cursor_ratio = 0.06
	_sweep_dir = 1.0
	_elapsed_sec = 0.0
	_finished = false
	_result_hold_timer = 0.0
	_flash_state = 0
	last_failure_reason_code = "missed_sweet_spot"

	var skill_bonus: float = 0.0
	if get_tree() != null:
		skill_bonus = 0.03 * float(AutoloadBridge.get_skill_level(get_tree(), peer_id, "lockpick_lv"))
	var is_guard_target: bool = false
	var npc_name: String = "Mục tiêu"
	if target_npc != null and is_instance_valid(target_npc):
		if "npc_display_name_vi" in target_npc:
			npc_name = str(target_npc.get("npc_display_name_vi"))
		if "role" in target_npc and int(target_npc.get("role")) >= 1:
			is_guard_target = true
	var span: float = clampf((0.21 if is_guard_target else 0.26) + skill_bonus, 0.18, 0.34)
	sweet_start_ratio = 0.50
	sweet_end_ratio = sweet_start_ratio + span

	_enforce_live_guardrails = false
	_start_player_hp = -1.0
	var ply: Node3D = _find_peer_player_3d(peer_id)
	if ply != null:
		if "current_hp" in ply:
			_start_player_hp = float(ply.get("current_hp"))
		elif "hp" in ply:
			_start_player_hp = float(ply.get("hp"))
		if target_npc is Node3D:
			var dist0: float = ply.global_position.distance_to((target_npc as Node3D).global_position)
			var crouched0: bool = bool(ply.get("is_crouching")) if ("is_crouching" in ply) else true
			if crouched0 and dist0 <= MAX_SAFE_DISTANCE_M + 0.05:
				_enforce_live_guardrails = true

	if _target_lbl != null:
		_target_lbl.text = "Mục tiêu: %s  |  Giữ ngồi rón rén (<= 1.9m)" % npc_name
	_refresh_action_labels()
	if _btn_grab != null:
		_btn_grab.disabled = false
	if _btn_cancel != null:
		_btn_cancel.disabled = false
	if _status_lbl != null:
		_status_lbl.text = "ĐANG LUỒN TAY VÀO TÚI... CẨN THẬN VÙNG ĐỎ BỊ PHÁT HIỆN!"
		_status_lbl.add_theme_color_override("font_color", Color(0.76, 0.88, 0.98))

	visible = true
	if _ring_canvas != null:
		_ring_canvas.queue_redraw()


func _find_peer_player_3d(peer_id: int) -> Node3D:
	if get_tree() == null:
		return null
	for n: Node in get_tree().get_nodes_in_group("players"):
		if n is Node3D and is_instance_valid(n):
			if "peer_id" in n and int(n.get("peer_id")) == peer_id:
				return n as Node3D
	return null


func _check_live_abort_conditions() -> String:
	if target_npc != null and is_instance_valid(target_npc):
		if "has_been_pickpocketed" in target_npc and bool(target_npc.get("has_been_pickpocketed")):
			last_failure_reason_code = "already_pickpocketed"
			return "TÚI ĐÃ TRỐNG!"
		if "state" in target_npc and int(target_npc.get("state")) in [4, 5, 6, 7, 8]:
			last_failure_reason_code = "target_alerted"
			return "MỤC TIÊU ĐÃ BÁO ĐỘNG!"
		if "current_target_player" in target_npc:
			var ctp: Variant = target_npc.get("current_target_player")
			if typeof(ctp) == TYPE_OBJECT and is_instance_valid(ctp):
				last_failure_reason_code = "target_spotted_player"
				return "MỤC TIÊU ĐÃ PHÁT HIỆN!"
	var ply: Node3D = _find_peer_player_3d(active_peer_id)
	if ply != null:
		if _start_player_hp > 0.0:
			var cur_hp: float = float(ply.get("current_hp")) if ("current_hp" in ply) else (float(ply.get("hp")) if ("hp" in ply) else _start_player_hp)
			if cur_hp < _start_player_hp - 0.5:
				last_failure_reason_code = "player_damaged"
				return "BỊ TẤN CÔNG — ĐỨT QUÃNG MÓC TÚI!"
		if "state" in ply and typeof(ply.get("state")) == TYPE_INT and int(ply.get("state")) in [2, 3, 4]:
			last_failure_reason_code = "player_incapacitated"
			return "TRẠNG THÁI BỊ GIÁN ĐOẠN!"
		if _enforce_live_guardrails and target_npc is Node3D and is_instance_valid(target_npc):
			if "is_crouching" in ply and not bool(ply.get("is_crouching")):
				last_failure_reason_code = "player_uncrouched"
				return "BẠN ĐÃ ĐỨNG DẬY — LỘ TIẾNG ĐỘNG!"
			var dist_now: float = ply.global_position.distance_to((target_npc as Node3D).global_position)
			if dist_now > MAX_SAFE_DISTANCE_M:
				last_failure_reason_code = "out_of_range"
				return "MỤC TIÊU ĐI QUÁ 1.9M — TUỘT TAY!"
	return ""


func _process(delta: float) -> void:
	if not visible:
		return
	if _finished:
		if _result_hold_timer > 0.0:
			_result_hold_timer = maxf(0.0, _result_hold_timer - delta)
			if _result_hold_timer <= 0.0:
				visible = false
		return

	var abort_reason: String = _check_live_abort_conditions()
	if not abort_reason.is_empty():
		_trigger_failure(abort_reason, false)
		return

	_elapsed_sec += delta
	var speed: float = 1.0 / SWEEP_DURATION_SEC
	cursor_ratio += _sweep_dir * speed * delta
	if cursor_ratio >= 1.0:
		cursor_ratio = 1.0
		last_failure_reason_code = "timeout_1_25s"
		_trigger_failure("QUÁ 1.25 GIÂY — MỤC TIÊU GIẬT MÌNH PHÁT HIỆN!", false)
		return
	elif cursor_ratio < 0.0:
		cursor_ratio = 0.0
		_sweep_dir = 1.0

	if _ring_canvas != null:
		_ring_canvas.queue_redraw()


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
			if (
				_matches_action_key(event, "jump", KEY_SPACE)
				or _matches_action_key(event, "use_utility", KEY_F)
				or _matches_action_key(event, "interact", KEY_E)
			):
				attempt_grab_now(false)
				return true
			if (
				kc in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_ENTER, KEY_KP_ENTER]
				or _matches_action_key(event, "move_forward", KEY_W)
				or _matches_action_key(event, "move_left", KEY_A)
				or _matches_action_key(event, "move_back", KEY_S)
				or _matches_action_key(event, "move_right", KEY_D)
			):
				return true
	return false


func attempt_grab_now(immediate_close: bool = false) -> bool:
	if _finished or not visible:
		return false
	var abort_reason: String = _check_live_abort_conditions()
	if not abort_reason.is_empty():
		_trigger_failure(abort_reason, immediate_close)
		return false

	if cursor_ratio >= sweet_start_ratio and cursor_ratio <= sweet_end_ratio:
		_finished = true
		_flash_state = 1
		if _btn_grab != null:
			_btn_grab.disabled = true
		if _btn_cancel != null:
			_btn_cancel.disabled = true
		AutoloadBridge.play_sfx_ui(get_tree(), "pickpocket_zip", -1.2)
		if _status_lbl != null:
			_status_lbl.text = "MÓC TÚI ÊM RU! KHÔNG AI HAY BIẾT!"
			_status_lbl.add_theme_color_override("font_color", Color(0.30, 0.98, 0.66))
		if _ring_canvas != null:
			_ring_canvas.queue_redraw()
		if immediate_close:
			_result_hold_timer = 0.0
			visible = false
		else:
			_result_hold_timer = RESULT_HOLD_SEC
		pickpocket_completed.emit(target_npc, active_peer_id)
		return true

	last_failure_reason_code = "missed_sweet_spot"
	_trigger_failure("CHẠM LỆCH VÙNG ĐỎ — MỤC TIÊU QUAY LẠI HÔ TRỘM!", immediate_close)
	return false


func _trigger_failure(reason_vi: String, immediate_close: bool = false) -> void:
	if _finished:
		return
	_finished = true
	_flash_state = -1
	if _btn_grab != null:
		_btn_grab.disabled = true
	if _btn_cancel != null:
		_btn_cancel.disabled = true
	AutoloadBridge.play_sfx_ui(get_tree(), "alarm_beep", -2.0)
	if _status_lbl != null:
		_status_lbl.text = reason_vi
		_status_lbl.add_theme_color_override("font_color", Color(1.0, 0.32, 0.34))
	if _ring_canvas != null:
		_ring_canvas.queue_redraw()
	if immediate_close:
		_result_hold_timer = 0.0
		visible = false
	else:
		_result_hold_timer = RESULT_HOLD_SEC
	pickpocket_failed.emit(target_npc, active_peer_id)


func hit_sweet_spot_for_test() -> bool:
	cursor_ratio = (sweet_start_ratio + sweet_end_ratio) * 0.5
	return attempt_grab_now(true)


func miss_for_test() -> bool:
	cursor_ratio = 0.12
	return attempt_grab_now(true)


func cancel_minigame() -> void:
	if not visible or _finished:
		return
	_finished = true
	_result_hold_timer = 0.0
	AutoloadBridge.play_ui_click(get_tree())
	visible = false
	pickpocket_canceled.emit(target_npc, active_peer_id)


func _on_ring_canvas_draw() -> void:
	var sz: Vector2 = _ring_canvas.size
	if sz.x < 10.0:
		sz = Vector2(420.0, 178.0)
	var center: Vector2 = Vector2(sz.x * 0.5, sz.y * 0.54)
	var radius: float = 64.0
	var a_min: float = deg_to_rad(-205.0)
	var a_max: float = deg_to_rad(25.0)
	var span: float = a_max - a_min

	# Danger red outer track
	var red_track: Color = Color(0.96, 0.24, 0.28, 0.94) if _flash_state == -1 else Color(0.68, 0.18, 0.22, 0.80)
	_ring_canvas.draw_arc(center, radius, a_min, a_max, 56, Color(0.08, 0.11, 0.16, 0.96), 20.0, true)
	_ring_canvas.draw_arc(center, radius, a_min, a_max, 56, red_track, 13.0, true)

	# Sweet-spot emerald arc
	var sw_a0: float = a_min + sweet_start_ratio * span
	var sw_a1: float = a_min + sweet_end_ratio * span
	var sweet_col: Color = Color(0.36, 1.0, 0.74, 1.0) if _flash_state == 1 else Color(0.20, 0.94, 0.64, 0.96)
	_ring_canvas.draw_arc(center, radius, sw_a0, sw_a1, 24, sweet_col, 16.0, true)

	# Moving needle cursor
	var cur_a: float = a_min + clampf(cursor_ratio, 0.0, 1.0) * span
	var dir_v: Vector2 = Vector2(cos(cur_a), sin(cur_a))
	var p_in: Vector2 = center + dir_v * (radius - 16.0)
	var p_out: Vector2 = center + dir_v * (radius + 16.0)
	var in_sweet: bool = cursor_ratio >= sweet_start_ratio and cursor_ratio <= sweet_end_ratio
	var needle_col: Color = Color(0.38, 1.0, 0.74) if in_sweet else Color(1.0, 0.92, 0.36)
	_ring_canvas.draw_line(p_in, p_out, Color(0.0, 0.0, 0.0, 0.92), 6.0, true)
	_ring_canvas.draw_line(p_in, p_out, needle_col, 3.2, true)
	_ring_canvas.draw_circle(center, 6.5, needle_col)
