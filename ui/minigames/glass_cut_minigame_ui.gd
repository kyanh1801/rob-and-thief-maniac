extends PanelContainer

## Tactile Diamond-Cutter Continuous U-Channel Scoring Minigame (`open_glass_cut_minigame`).
## Traces a continuous 3-edge perimeter U-cut anchored by top vacuum suction-cup hinges (zero blade teleportation!):
##   - Edge 0 (`Xuống` — Left vertical): `[S]` / `[↓]` or drag mouse DOWN
##   - Edge 1 (`Phải` — Bottom horizontal): `[D]` / `[→]` or drag mouse RIGHT
##   - Edge 2 (`Lên` — Right vertical): `[W]` / `[↑]` or drag mouse UP
## Enforces real elapsed-time anti-spam hold rate cap (cannot be bypassed in 9 taps / <0.4s!) AND real wrong-direction
## progress setback (`-18%`) + 3-strike glass-crack shatter penalty (`12.0m` NoiseBus alert!).

signal glass_cut_completed(target_glass: Object, peer_id: int)
signal glass_cut_canceled(target_glass: Object, peer_id: int)

const EDGE_NAMES_VI: Array[String] = [
	"CẠNH 1/3: KÉO XUỐNG (CẠNH TRÁI) — GIỮ [S / ↓] HOẶC KÉO CHUỘT XUỐNG",
	"CẠNH 2/3: KÉO SANG PHẢI (CẠNH ĐÁY) — GIỮ [D / →] HOẶC KÉO CHUỘT PHẢI",
	"CẠNH 3/3: KÉO LÊN (CẠNH PHẢI) — GIỮ [W / ↑] HOẶC KÉO CHUỘT LÊN",
]
const SCORE_SPEED_PER_SEC: float = 1.26
const WRONG_DIR_SETBACK: float = 0.18
const MAX_WRONG_STRIKES: int = 3
const TAP_COOLDOWN_MSEC: int = 180
const TAP_NUDGE_AMOUNT: float = 0.035

var target_glass: Object = null
var active_peer_id: int = 1
var current_edge_index: int = 0
var edge_progress: float = 0.0
var wrong_direction_strikes: int = 0
var _dragging_mouse: bool = false
var _holding_down_btn: bool = false
var _holding_right_btn: bool = false
var _holding_up_btn: bool = false
var _wrong_dir_flash: float = 0.0
var _drag_budget: float = 0.08
var _last_tap_msec: int = 0
var _pulse_time: float = 0.0
var _sfx_edge_played: int = -1
var _completed: bool = false
var _shattered_on_slip: bool = false

var _title_lbl: Label = null
var _sub_lbl: Label = null
var _canvas: Control = null
var _status_lbl: Label = null
var _btn_dir_down: Button = null
var _btn_dir_right: Button = null
var _btn_dir_up: Button = null
var _btn_cancel: Button = null


func _ready() -> void:
	custom_minimum_size = Vector2(560.0, 404.0)
	UIThemeBuilder.style_panel(self, Color(0.05, 0.08, 0.12, 0.98), Color(0.34, 0.88, 1.0, 0.92), 2, 8, 16)
	_build_layout()


func _build_layout() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 9)
	add_child(vbox)

	var header: HBoxContainer = HBoxContainer.new()
	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.text = "DAO KIM CƯƠNG CẮT KÍNH ÊM // RẠCH LIỀN MẠCH CHỮ U + GIÁC HÍT"
	_title_lbl.add_theme_font_size_override("font_size", 15)
	_title_lbl.add_theme_color_override("font_color", Color(0.38, 0.92, 1.0))
	header.add_child(_title_lbl)

	_btn_cancel = Button.new()
	_btn_cancel.custom_minimum_size = Vector2(108.0, 30.0)
	_btn_cancel.text = "[ESC] HỦY"
	UIThemeBuilder.style_button(_btn_cancel, Color(0.76, 0.34, 0.36), Color(0.20, 0.09, 0.11, 0.96), 12)
	_btn_cancel.pressed.connect(cancel_minigame)
	header.add_child(_btn_cancel)
	vbox.add_child(header)

	_sub_lbl = Label.new()
	_sub_lbl.text = "Giữ phím rạch liền mạch: [S/↓] Xuống -> [D/→] Sang Phải -> [W/↑] Kéo Lên (Trượt sai hướng 3 lần làm nứt vỡ kính 12m!)."
	_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_lbl.add_theme_font_size_override("font_size", 12)
	_sub_lbl.add_theme_color_override("font_color", Color(0.74, 0.84, 0.92))
	vbox.add_child(_sub_lbl)

	_canvas = Control.new()
	_canvas.custom_minimum_size = Vector2(520.0, 212.0)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_on_canvas_draw)
	_canvas.gui_input.connect(_on_canvas_gui_input)
	vbox.add_child(_canvas)

	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.text = EDGE_NAMES_VI[0]
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.add_theme_color_override("font_color", Color(0.38, 0.94, 1.0))
	vbox.add_child(_status_lbl)

	var dir_row: HBoxContainer = HBoxContainer.new()
	dir_row.add_theme_constant_override("separation", 8)

	_btn_dir_down = Button.new()
	_btn_dir_down.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_dir_down.custom_minimum_size = Vector2(0.0, 38.0)
	_btn_dir_down.text = "[GIỮ S / ↓] XUỐNG"
	_btn_dir_down.button_down.connect(func() -> void: _on_directional_button_state("down", true))
	_btn_dir_down.button_up.connect(func() -> void: _on_directional_button_state("down", false))
	dir_row.add_child(_btn_dir_down)

	_btn_dir_right = Button.new()
	_btn_dir_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_dir_right.custom_minimum_size = Vector2(0.0, 38.0)
	_btn_dir_right.text = "[GIỮ D / →] PHẢI"
	_btn_dir_right.button_down.connect(func() -> void: _on_directional_button_state("right", true))
	_btn_dir_right.button_up.connect(func() -> void: _on_directional_button_state("right", false))
	dir_row.add_child(_btn_dir_right)

	_btn_dir_up = Button.new()
	_btn_dir_up.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_dir_up.custom_minimum_size = Vector2(0.0, 38.0)
	_btn_dir_up.text = "[GIỮ W / ↑] LÊN"
	_btn_dir_up.button_down.connect(func() -> void: _on_directional_button_state("up", true))
	_btn_dir_up.button_up.connect(func() -> void: _on_directional_button_state("up", false))
	dir_row.add_child(_btn_dir_up)

	vbox.add_child(dir_row)
	_refresh_directional_buttons()


func open_session(glass_obj: Object, peer_id: int) -> void:
	target_glass = glass_obj
	active_peer_id = peer_id
	current_edge_index = 0
	edge_progress = 0.0
	wrong_direction_strikes = 0
	if glass_obj is Object and is_instance_valid(glass_obj) and glass_obj.has_meta("glass_cut_strikes"):
		wrong_direction_strikes = clampi(int(glass_obj.get_meta("glass_cut_strikes")), 0, MAX_WRONG_STRIKES - 1)
	_dragging_mouse = false
	_holding_down_btn = false
	_holding_right_btn = false
	_holding_up_btn = false
	_wrong_dir_flash = 0.0
	_drag_budget = 0.08
	_last_tap_msec = 0
	_sfx_edge_played = -1
	_completed = false
	_shattered_on_slip = false
	_refresh_directional_buttons()
	_refresh_status()
	visible = true
	if _canvas != null:
		_canvas.queue_redraw()


func get_current_edge_index() -> int:
	return current_edge_index


func get_wrong_direction_strikes() -> int:
	return wrong_direction_strikes


func get_required_direction_for_current_edge() -> String:
	if current_edge_index == 0:
		return "down"
	if current_edge_index == 1:
		return "right"
	return "up"


func _try_apply_anti_spam_tap_nudge() -> void:
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _last_tap_msec < TAP_COOLDOWN_MSEC:
		return
	_last_tap_msec = now_ms
	_advance_current_edge_clamped(TAP_NUDGE_AMOUNT)


func _on_directional_button_state(dir_id: String, pressed_now: bool) -> void:
	if dir_id == "down":
		_holding_down_btn = pressed_now
	elif dir_id == "right":
		_holding_right_btn = pressed_now
	elif dir_id == "up":
		_holding_up_btn = pressed_now
	if pressed_now and not _completed and not _shattered_on_slip:
		if dir_id == get_required_direction_for_current_edge():
			_try_apply_anti_spam_tap_nudge()
		else:
			_trigger_wrong_direction_feedback()


func _process(delta: float) -> void:
	if not visible or _completed or _shattered_on_slip:
		return
	_pulse_time += delta * 6.0
	_drag_budget = minf(_drag_budget + delta * 1.45, 0.14)
	if _wrong_dir_flash > 0.0:
		_wrong_dir_flash = maxf(0.0, _wrong_dir_flash - delta * 3.2)

	var req_dir: String = get_required_direction_for_current_edge()
	var down_held: bool = _holding_down_btn or Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
	var right_held: bool = _holding_right_btn or Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
	var up_held: bool = _holding_up_btn or Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)

	var matching_held: bool = false
	if req_dir == "down":
		matching_held = down_held and not right_held and not up_held
	elif req_dir == "right":
		matching_held = right_held and not down_held and not up_held
	else:
		matching_held = up_held and not down_held and not right_held

	if matching_held:
		_advance_current_edge_clamped(SCORE_SPEED_PER_SEC * minf(delta, 0.08))
	elif _canvas != null:
		_canvas.queue_redraw()


func handle_key_input(event: InputEvent) -> bool:
	if not visible or _completed or _shattered_on_slip:
		return false
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo:
			if kev.keycode == KEY_ESCAPE:
				cancel_minigame()
				return true
			var req_dir: String = get_required_direction_for_current_edge()
			if kev.keycode in [KEY_S, KEY_DOWN]:
				if req_dir == "down":
					_try_apply_anti_spam_tap_nudge()
				else:
					_trigger_wrong_direction_feedback()
				return true
			if kev.keycode in [KEY_D, KEY_RIGHT]:
				if req_dir == "right":
					_try_apply_anti_spam_tap_nudge()
				else:
					_trigger_wrong_direction_feedback()
				return true
			if kev.keycode in [KEY_W, KEY_UP]:
				if req_dir == "up":
					_try_apply_anti_spam_tap_nudge()
				else:
					_trigger_wrong_direction_feedback()
				return true
			if kev.keycode in [KEY_A, KEY_LEFT, KEY_SPACE]:
				_trigger_wrong_direction_feedback()
				return true
	return false


func _on_canvas_gui_input(event: InputEvent) -> void:
	if _completed or _shattered_on_slip:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging_mouse = mb.pressed
	elif event is InputEventMouseMotion and _dragging_mouse:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		var req_dir: String = get_required_direction_for_current_edge()
		if req_dir == "down":
			if mm.relative.y > 0.6 and mm.relative.y >= absf(mm.relative.x) * 0.65:
				var step_d: float = minf(mm.relative.y / 145.0, _drag_budget)
				_drag_budget = maxf(0.0, _drag_budget - step_d)
				_advance_current_edge_clamped(step_d)
			elif mm.relative.length() > 9.0 and (mm.relative.y < -4.0 or absf(mm.relative.x) > absf(mm.relative.y) * 1.5):
				_trigger_wrong_direction_feedback()
		elif req_dir == "right":
			if mm.relative.x > 0.6 and mm.relative.x >= absf(mm.relative.y) * 0.65:
				var step_r: float = minf(mm.relative.x / 260.0, _drag_budget)
				_drag_budget = maxf(0.0, _drag_budget - step_r)
				_advance_current_edge_clamped(step_r)
			elif mm.relative.length() > 9.0 and (mm.relative.x < -4.0 or absf(mm.relative.y) > absf(mm.relative.x) * 1.5):
				_trigger_wrong_direction_feedback()
		else:
			if mm.relative.y < -0.6 and absf(mm.relative.y) >= absf(mm.relative.x) * 0.65:
				var step_u: float = minf(absf(mm.relative.y) / 145.0, _drag_budget)
				_drag_budget = maxf(0.0, _drag_budget - step_u)
				_advance_current_edge_clamped(step_u)
			elif mm.relative.length() > 9.0 and (mm.relative.y > 4.0 or absf(mm.relative.x) > absf(mm.relative.y) * 1.5):
				_trigger_wrong_direction_feedback()


func _emit_glass_slip_noise(radius_m: float, source_tag: String) -> void:
	if get_tree() == null:
		return
	var nb: Node = AutoloadBridge.get_autoload(get_tree(), "NoiseBus")
	if nb == null or not nb.has_method("emit_noise"):
		return
	var pos: Vector3 = Vector3.ZERO
	if target_glass is Node3D and is_instance_valid(target_glass):
		pos = (target_glass as Node3D).global_position
	nb.call("emit_noise", pos, radius_m, source_tag, active_peer_id)


func _trigger_wrong_direction_feedback() -> void:
	if _completed or _shattered_on_slip:
		return
	_wrong_dir_flash = 1.0
	edge_progress = maxf(0.0, edge_progress - WRONG_DIR_SETBACK)
	wrong_direction_strikes += 1
	if target_glass is Object and is_instance_valid(target_glass):
		target_glass.set_meta("glass_cut_strikes", wrong_direction_strikes)
	AutoloadBridge.play_sfx_ui(get_tree(), "electronics_dent", -2.5)

	if wrong_direction_strikes >= MAX_WRONG_STRIKES:
		_shattered_on_slip = true
		_dragging_mouse = false
		_holding_down_btn = false
		_holding_right_btn = false
		_holding_up_btn = false
		_emit_glass_slip_noise(12.0, "glass_crack_shatter")
		if target_glass is Node and is_instance_valid(target_glass):
			var g_node: Node = target_glass as Node
			var prev_rad: float = 22.0
			var had_rad: bool = ("smash_noise_radius" in g_node)
			if had_rad:
				prev_rad = float(g_node.get("smash_noise_radius"))
				g_node.set("smash_noise_radius", 12.0)
			if g_node.has_method("smash_glass"):
				g_node.call("smash_glass", active_peer_id)
			if had_rad:
				g_node.set("smash_noise_radius", prev_rad)
		if get_tree() != null:
			get_tree().call_group("hud", "show_toast", "TRƯỢT DAO 3 LẦN — KÍNH NỨT VỠ PHÁT TIẾNG ĐỘNG (12M)!", true)
		visible = false
		glass_cut_canceled.emit(target_glass, active_peer_id)
		return

	_emit_glass_slip_noise(4.5, "glass_scrape_slip")
	var req_d: String = get_required_direction_for_current_edge()
	var req_str: String = "[S / ↓] KÉO XUỐNG" if req_d == "down" else ("[D / →] SANG PHẢI" if req_d == "right" else "[W / ↑] KÉO LÊN")
	if _status_lbl != null:
		_status_lbl.text = "TRƯỢT DAO (-18%%, RẠN KÍNH %d/%d)! CẠNH %d/3 CẦN %s!" % [
			wrong_direction_strikes, MAX_WRONG_STRIKES, current_edge_index + 1, req_str
		]
		_status_lbl.add_theme_color_override("font_color", Color(1.0, 0.40, 0.36))
	if _canvas != null:
		_canvas.queue_redraw()


## Advances ONLY the current edge (`Xuống` -> `Phải` -> `Lên`) and stops cleanly at each corner!
func _advance_current_edge_clamped(amount: float) -> bool:
	if not visible or _completed or _shattered_on_slip or amount <= 0.0:
		return false
	if _sfx_edge_played != current_edge_index:
		_sfx_edge_played = current_edge_index
		AutoloadBridge.play_sfx_ui(get_tree(), "glass_score_trace", -2.0)

	edge_progress += amount
	if edge_progress >= 1.0:
		current_edge_index += 1
		edge_progress = 0.0
		_holding_down_btn = false
		_holding_right_btn = false
		_holding_up_btn = false
		if current_edge_index >= 3:
			current_edge_index = 3
			edge_progress = 1.0
			_completed = true
			_dragging_mouse = false
			AutoloadBridge.play_sfx_ui(get_tree(), "glass_cut", -2.0)
			if _status_lbl != null:
				_status_lbl.text = "ĐÃ RẠCH LIỀN MẠCH 3/3 CẠNH & NHẤC TẤM KÍNH ÊM (0 TIẾNG ỒN)!"
				_status_lbl.add_theme_color_override("font_color", Color(0.34, 0.98, 0.64))
			_refresh_directional_buttons()
			if _canvas != null:
				_canvas.queue_redraw()
			glass_cut_completed.emit(target_glass, active_peer_id)
			return true
		AutoloadBridge.play_sfx_ui(get_tree(), "glass_score_trace", -2.0)
		_refresh_directional_buttons()

	_refresh_status()
	if _canvas != null:
		_canvas.queue_redraw()
	return true


## Directional step API (`"down"` Edge 0, `"right"` Edge 1, `"up"` Edge 2) for gameplay & unit tests.
func apply_directional_trace_input(dir_id: String, amount: float = 0.5) -> bool:
	if dir_id == get_required_direction_for_current_edge():
		return _advance_current_edge_clamped(amount)
	_trigger_wrong_direction_feedback()
	return false


func advance_score_trace(amount: float) -> bool:
	return _advance_current_edge_clamped(amount)


## Deterministic QA / Playtester helper: completes the current scoring edge (`Xuống`, `Phải`, or `Lên`).
func trace_current_edge_for_test() -> bool:
	return _advance_current_edge_clamped(1.02 - edge_progress)


func solve_instantly_for_test() -> void:
	while not _completed and not _shattered_on_slip and current_edge_index < 3:
		trace_current_edge_for_test()


func cancel_minigame() -> void:
	if not visible:
		return
	_dragging_mouse = false
	_holding_down_btn = false
	_holding_right_btn = false
	_holding_up_btn = false
	AutoloadBridge.play_ui_click(get_tree())
	visible = false
	glass_cut_canceled.emit(target_glass, active_peer_id)


func _refresh_directional_buttons() -> void:
	if _btn_dir_down == null or _btn_dir_right == null or _btn_dir_up == null:
		return
	var cur_d: String = get_required_direction_for_current_edge()
	var req_down: bool = (not _completed) and cur_d == "down"
	var req_right: bool = (not _completed) and cur_d == "right"
	var req_up: bool = (not _completed) and cur_d == "up"
	UIThemeBuilder.style_button(
		_btn_dir_down,
		Color(0.34, 0.96, 1.0) if req_down else UIThemeBuilder.BORDER_MUTED,
		Color(0.08, 0.24, 0.32, 0.98) if req_down else Color(0.07, 0.10, 0.14, 0.92),
		12
	)
	UIThemeBuilder.style_button(
		_btn_dir_right,
		Color(0.34, 0.96, 1.0) if req_right else UIThemeBuilder.BORDER_MUTED,
		Color(0.08, 0.24, 0.32, 0.98) if req_right else Color(0.07, 0.10, 0.14, 0.92),
		12
	)
	UIThemeBuilder.style_button(
		_btn_dir_up,
		Color(0.34, 0.96, 1.0) if req_up else UIThemeBuilder.BORDER_MUTED,
		Color(0.08, 0.24, 0.32, 0.98) if req_up else Color(0.07, 0.10, 0.14, 0.92),
		12
	)


func _refresh_status() -> void:
	if _status_lbl != null and current_edge_index >= 0 and current_edge_index < EDGE_NAMES_VI.size():
		var pct: int = clampi(roundi(((float(current_edge_index) + edge_progress) / 3.0) * 100.0), 0, 100)
		_status_lbl.text = "%s  (%d%%)" % [EDGE_NAMES_VI[current_edge_index], pct]
		_status_lbl.add_theme_color_override("font_color", Color(0.38, 0.94, 1.0))


func _on_canvas_draw() -> void:
	var w: float = _canvas.size.x if _canvas.size.x > 10.0 else 520.0
	var h: float = _canvas.size.y if _canvas.size.y > 10.0 else 212.0

	_canvas.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.04, 0.06, 0.10, 1.0), true)
	var border_col: Color = Color(1.0, 0.36, 0.34, 0.95) if _wrong_dir_flash > 0.05 else Color(0.26, 0.36, 0.48, 0.9)
	_canvas.draw_rect(Rect2(1.0, 1.0, w - 2.0, h - 2.0), border_col, false, 2.0)

	var pane: Rect2 = Rect2(96.0, 22.0, w - 192.0, h - 44.0)
	_canvas.draw_rect(pane, Color(0.10, 0.22, 0.30, 0.65), true)
	_canvas.draw_rect(pane, Color(0.36, 0.44, 0.54, 0.85), false, 3.0)

	_canvas.draw_line(pane.position + Vector2(36.0, 18.0), pane.position + Vector2(96.0, 78.0), Color(0.70, 0.92, 1.0, 0.16), 3.0)
	_canvas.draw_line(pane.position + Vector2(58.0, 18.0), pane.position + Vector2(134.0, 94.0), Color(0.70, 0.92, 1.0, 0.10), 2.0)

	var m: float = 18.0
	var top_l: Vector2 = Vector2(pane.position.x + m, pane.position.y + m)
	var bot_l: Vector2 = Vector2(pane.position.x + m, pane.end.y - m)
	var bot_r: Vector2 = Vector2(pane.end.x - m, pane.end.y - m)
	var top_r: Vector2 = Vector2(pane.end.x - m, pane.position.y + m)

	# Continuous 3-edge U-cut (`top_l -> bot_l -> bot_r -> top_r`) + Top Suction-Cup Hinge Fold Line (`top_l .. top_r`)!
	var starts: Array[Vector2] = [top_l, bot_l, bot_r]
	var ends: Array[Vector2] = [bot_l, bot_r, top_r]

	# Draw 4th Top Hinge Fold Line & Dual Cyan Vacuum Suction Clamps
	var seg_cnt: int = 12
	for s_i: int in range(seg_cnt):
		if s_i % 2 == 0:
			var p_a: Vector2 = top_l.lerp(top_r, float(s_i) / float(seg_cnt))
			var p_b: Vector2 = top_l.lerp(top_r, float(s_i + 1) / float(seg_cnt))
			_canvas.draw_line(p_a, p_b, Color(0.36, 0.82, 0.78, 0.55), 1.8)
	for cup_t: float in [0.30, 0.70]:
		var cup_p: Vector2 = top_l.lerp(top_r, cup_t)
		_canvas.draw_circle(cup_p, 8.0, Color(0.14, 0.48, 0.54, 0.88))
		_canvas.draw_arc(cup_p, 8.0, 0.0, TAU, 16, Color(0.36, 0.96, 0.88, 0.92), 1.8, true)
		_canvas.draw_rect(Rect2(cup_p.x - 3.0, cup_p.y - 14.0, 6.0, 10.0), Color(0.78, 0.88, 0.94, 0.9), true)

	for i: int in range(3):
		var is_cur: bool = (i == current_edge_index and not _completed)
		var guide_col: Color = Color(0.42, 0.86, 1.0, 0.78) if is_cur else Color(0.28, 0.48, 0.62, 0.45)
		_canvas.draw_line(starts[i], ends[i], guide_col, 2.4 if is_cur else 1.8)
		var dir_v: Vector2 = (ends[i] - starts[i]).normalized()
		var perp_v: Vector2 = Vector2(-dir_v.y, dir_v.x)
		var mid_p: Vector2 = starts[i].lerp(ends[i], 0.5)
		var arr_col: Color = Color(0.98, 0.88, 0.34, 0.95) if is_cur else Color(0.32, 0.54, 0.66, 0.55)
		_canvas.draw_line(mid_p + dir_v * 7.0, mid_p - dir_v * 5.0 + perp_v * 5.5, arr_col, 2.2)
		_canvas.draw_line(mid_p + dir_v * 7.0, mid_p - dir_v * 5.0 - perp_v * 5.5, arr_col, 2.2)

	var tip_pos: Vector2 = top_r
	for i: int in range(3):
		if i < current_edge_index or _completed:
			_canvas.draw_line(starts[i], ends[i], Color(0.44, 0.98, 0.88, 0.96), 3.6, true)
		elif i == current_edge_index:
			var cur_end: Vector2 = starts[i].lerp(ends[i], clampf(edge_progress, 0.0, 1.0))
			_canvas.draw_line(starts[i], cur_end, Color(0.38, 0.96, 1.0, 0.98), 4.0, true)
			tip_pos = cur_end

	# Stress fracture cracks when player slips wrong direction (1..2 strikes)
	for cr_i: int in range(wrong_direction_strikes):
		var cr_origin: Vector2 = pane.position + Vector2(64.0 + float(cr_i) * 110.0, 78.0 + float(cr_i % 2) * 38.0)
		_canvas.draw_line(cr_origin, cr_origin + Vector2(18.0, -14.0), Color(1.0, 0.62, 0.62, 0.85), 1.8)
		_canvas.draw_line(cr_origin + Vector2(18.0, -14.0), cr_origin + Vector2(34.0, -4.0), Color(1.0, 0.44, 0.44, 0.85), 1.5)
		_canvas.draw_line(cr_origin, cr_origin + Vector2(-14.0, 16.0), Color(1.0, 0.62, 0.62, 0.78), 1.6)

	if not _completed:
		var pulse_r: float = 7.5 + sin(_pulse_time) * 1.8
		var tip_aura: Color = Color(1.0, 0.34, 0.34, 0.36) if _wrong_dir_flash > 0.05 else Color(0.32, 0.96, 1.0, 0.30)
		_canvas.draw_circle(tip_pos, pulse_r, tip_aura)
		_canvas.draw_circle(tip_pos, 4.2, Color(0.92, 1.0, 1.0, 1.0))
