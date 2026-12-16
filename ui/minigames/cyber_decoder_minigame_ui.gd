extends PanelContainer

## Custom-Drawn 3-Dial Concentric Orbital Phase-Matrix Minigame (`open_cyber_decoder_minigame`).
## Boosts eligible stolen cards/electronics by `1.35x` clean value via `station.complete_decode_from_minigame(peer_id)`.
## Features 3 concentric rotating hex-orbital rings with escalating angular velocity (`2.25 -> 2.88 -> 3.52 rad/s`),
## randomized target receptor arcs per session, active `[A / D]` phase-gate nudging, phase-slip recoil & stage demotion,
## `[ESC]` clean cancel, zero emojis, and zero unstyled default grey buttons!

signal cyber_decode_completed(target_station: Object, peer_id: int)
signal cyber_decode_canceled(target_station: Object, peer_id: int)

const TOTAL_STAGES: int = 3
const STAGE_LABELS_VI: Array[String] = [
	"VÒNG 01/03 // ĐỊNH TUYẾN PHA RSA-512 (2.25 rad/s) — [A/D] XOAY CỔNG, [SPACE] KHÓA",
	"VÒNG 02/03 // ĐỒNG BỘ MA TRẬN AES-256 (2.88 rad/s) — [A/D] XOAY CỔNG, [SPACE] KHÓA",
	"VÒNG 03/03 // TẨY CHỮ KÝ SỐ x1.35 (3.52 rad/s) — [A/D] XOAY CỔNG, [SPACE] KHÓA",
]
const RING_RADII: Array[float] = [38.0, 64.0, 90.0]
const RING_SPEEDS_RAD: Array[float] = [2.25, 2.88, 3.52]
const RING_DIRS: Array[float] = [1.0, -1.0, 1.0]
const PHASE_NUDGE_RAD_PER_SEC: float = 2.30
const TARGET_HALF_ARC_RAD: float = 0.34

var target_station: Object = null
var active_peer_id: int = 1
var locked_stages: int = 0
var miss_count: int = 0
var cursor_angle: float = 0.0
var ring_angles: Array[float] = [0.0, 2.1, 4.2]
var target_angles: Array[float] = [0.85, 3.10, 5.15]
var target_half_arc: float = TARGET_HALF_ARC_RAD

var _holding_nudge_ccw: bool = false
var _holding_nudge_cw: bool = false
var _matrix_time: float = 0.0
var _surge_flash_timer: float = 0.0
var _surge_angle: float = 0.0
var _lock_flash_timer: float = 0.0
var _consecutive_misses: int = 0
var _completed: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _title_lbl: Label = null
var _sub_lbl: Label = null
var _canvas: Control = null
var _status_lbl: Label = null
var _btn_nudge_ccw: Button = null
var _btn_lock: Button = null
var _btn_nudge_cw: Button = null
var _btn_cancel: Button = null


func _ready() -> void:
	_rng.randomize()
	custom_minimum_size = Vector2(564.0, 412.0)
	UIThemeBuilder.style_panel(self, Color(0.04, 0.07, 0.11, 0.98), Color(0.28, 0.92, 0.88, 0.94), 2, 8, 16)
	_build_layout()


func _build_layout() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 9)
	add_child(vbox)

	var header: HBoxContainer = HBoxContainer.new()
	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.text = "TRẠM GIẢI MÃ ĐIỆN TỬ // MA TRẬN XOAY PHA 3 VÒNG x1.35"
	_title_lbl.add_theme_font_size_override("font_size", 15)
	_title_lbl.add_theme_color_override("font_color", Color(0.32, 0.96, 0.90))
	header.add_child(_title_lbl)

	_btn_cancel = Button.new()
	_btn_cancel.custom_minimum_size = Vector2(108.0, 30.0)
	_btn_cancel.text = "[ESC] HỦY"
	UIThemeBuilder.style_button(_btn_cancel, Color(0.76, 0.34, 0.36), Color(0.20, 0.09, 0.11, 0.96), 12)
	_btn_cancel.pressed.connect(cancel_minigame)
	header.add_child(_btn_cancel)
	vbox.add_child(header)

	_sub_lbl = Label.new()
	_sub_lbl.text = "Dùng [A / D] xoay cổng thu đón tia pha trên 3 vòng quỹ đạo tăng tốc, bấm [SPACE / CLICK] để khóa mạch (+35% giá trị)."
	_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_lbl.add_theme_font_size_override("font_size", 12)
	_sub_lbl.add_theme_color_override("font_color", Color(0.74, 0.84, 0.92))
	vbox.add_child(_sub_lbl)

	_canvas = Control.new()
	_canvas.custom_minimum_size = Vector2(524.0, 224.0)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_on_canvas_draw)
	_canvas.gui_input.connect(_on_canvas_gui_input)
	vbox.add_child(_canvas)

	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.text = STAGE_LABELS_VI[0]
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.add_theme_color_override("font_color", Color(0.34, 0.96, 0.86))
	vbox.add_child(_status_lbl)

	var ctrl_row: HBoxContainer = HBoxContainer.new()
	ctrl_row.add_theme_constant_override("separation", 8)

	_btn_nudge_ccw = Button.new()
	_btn_nudge_ccw.custom_minimum_size = Vector2(126.0, 38.0)
	_btn_nudge_ccw.text = "[A / <-] XOAY TRÁI"
	UIThemeBuilder.style_button(_btn_nudge_ccw, Color(0.36, 0.78, 0.96), Color(0.07, 0.16, 0.24, 0.96), 12)
	_btn_nudge_ccw.button_down.connect(func() -> void:
		_holding_nudge_ccw = true
		nudge_target_phase(-0.16)
	)
	_btn_nudge_ccw.button_up.connect(func() -> void: _holding_nudge_ccw = false)
	ctrl_row.add_child(_btn_nudge_ccw)

	_btn_lock = Button.new()
	_btn_lock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_lock.custom_minimum_size = Vector2(0.0, 38.0)
	_btn_lock.text = "[SPACE / CLICK] KHÓA PHA VÒNG"
	UIThemeBuilder.style_button(_btn_lock, Color(0.28, 0.94, 0.82), Color(0.07, 0.22, 0.22, 0.96), 13)
	_btn_lock.pressed.connect(attempt_parity_lock)
	ctrl_row.add_child(_btn_lock)

	_btn_nudge_cw = Button.new()
	_btn_nudge_cw.custom_minimum_size = Vector2(126.0, 38.0)
	_btn_nudge_cw.text = "[D / ->] XOAY PHẢI"
	UIThemeBuilder.style_button(_btn_nudge_cw, Color(0.36, 0.78, 0.96), Color(0.07, 0.16, 0.24, 0.96), 12)
	_btn_nudge_cw.button_down.connect(func() -> void:
		_holding_nudge_cw = true
		nudge_target_phase(0.16)
	)
	_btn_nudge_cw.button_up.connect(func() -> void: _holding_nudge_cw = false)
	ctrl_row.add_child(_btn_nudge_cw)

	vbox.add_child(ctrl_row)


func _roll_randomized_target_angles() -> void:
	target_angles.clear()
	var base_a: float = _rng.randf_range(0.25, TAU - 0.25)
	target_angles.append(wrapf(base_a, 0.0, TAU))
	var step_1: float = _rng.randf_range(1.35, 2.75)
	target_angles.append(wrapf(base_a + step_1, 0.0, TAU))
	var step_2: float = _rng.randf_range(1.35, 2.75)
	target_angles.append(wrapf(base_a + step_1 + step_2, 0.0, TAU))


func open_session(station_obj: Object, peer_id: int) -> void:
	target_station = station_obj
	active_peer_id = peer_id
	locked_stages = 0
	miss_count = 0
	_consecutive_misses = 0
	_holding_nudge_ccw = false
	_holding_nudge_cw = false
	_surge_flash_timer = 0.0
	_lock_flash_timer = 0.0
	_completed = false
	target_half_arc = TARGET_HALF_ARC_RAD
	_roll_randomized_target_angles()
	ring_angles = [
		wrapf(target_angles[0] + PI, 0.0, TAU),
		wrapf(target_angles[1] + PI * 0.75, 0.0, TAU),
		wrapf(target_angles[2] + PI * 1.25, 0.0, TAU),
	]
	cursor_angle = ring_angles[0]
	_set_status(STAGE_LABELS_VI[0], false)
	visible = true
	if _canvas != null:
		_canvas.queue_redraw()


func get_miss_count() -> int:
	return miss_count


func get_locked_stages() -> int:
	return locked_stages


func get_current_ring_speed() -> float:
	var idx: int = clampi(locked_stages, 0, TOTAL_STAGES - 1)
	return RING_SPEEDS_RAD[idx]


func nudge_target_phase(delta_rad: float) -> void:
	if not visible or _completed or locked_stages >= TOTAL_STAGES:
		return
	target_angles[locked_stages] = wrapf(target_angles[locked_stages] + delta_rad, 0.0, TAU)
	if _canvas != null:
		_canvas.queue_redraw()


func _process(delta: float) -> void:
	if not visible or _completed:
		return
	_matrix_time += delta
	if _surge_flash_timer > 0.0:
		_surge_flash_timer = maxf(0.0, _surge_flash_timer - delta * 2.8)
	if _lock_flash_timer > 0.0:
		_lock_flash_timer = maxf(0.0, _lock_flash_timer - delta * 3.4)

	var ccw_held: bool = _holding_nudge_ccw or Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
	var cw_held: bool = _holding_nudge_cw or Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
	if ccw_held and not cw_held and locked_stages < TOTAL_STAGES:
		target_angles[locked_stages] = wrapf(target_angles[locked_stages] - PHASE_NUDGE_RAD_PER_SEC * delta, 0.0, TAU)
	elif cw_held and not ccw_held and locked_stages < TOTAL_STAGES:
		target_angles[locked_stages] = wrapf(target_angles[locked_stages] + PHASE_NUDGE_RAD_PER_SEC * delta, 0.0, TAU)

	for r_i: int in range(TOTAL_STAGES):
		if r_i < locked_stages:
			ring_angles[r_i] = target_angles[r_i]
		else:
			var spd: float = RING_SPEEDS_RAD[r_i] * (1.0 if r_i == locked_stages else 0.45)
			ring_angles[r_i] = wrapf(ring_angles[r_i] + RING_DIRS[r_i] * spd * delta, 0.0, TAU)

	if locked_stages < TOTAL_STAGES:
		cursor_angle = ring_angles[locked_stages]

	if _canvas != null:
		_canvas.queue_redraw()


func handle_key_input(event: InputEvent) -> bool:
	if not visible or _completed:
		return false
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo:
			if kev.keycode == KEY_ESCAPE:
				cancel_minigame()
				return true
			if kev.keycode in [KEY_A, KEY_LEFT]:
				nudge_target_phase(-0.18)
				return true
			if kev.keycode in [KEY_D, KEY_RIGHT]:
				nudge_target_phase(0.18)
				return true
			if kev.keycode in [KEY_SPACE, KEY_E, KEY_ENTER, KEY_KP_ENTER]:
				attempt_parity_lock()
				return true
	return false


func _on_canvas_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			attempt_parity_lock()


func _shortest_angle_diff(a: float, b: float) -> float:
	return wrapf(a - b, -PI, PI)


func attempt_parity_lock() -> bool:
	if not visible or _completed or locked_stages >= TOTAL_STAGES:
		return false
	var target_a: float = target_angles[locked_stages]
	var cur_a: float = cursor_angle
	if absf(_shortest_angle_diff(cur_a, target_a)) <= target_half_arc:
		ring_angles[locked_stages] = target_a
		locked_stages += 1
		_consecutive_misses = 0
		_lock_flash_timer = 1.0
		AutoloadBridge.play_sfx_ui(get_tree(), "decoder_lock", -1.5)
		if locked_stages >= TOTAL_STAGES:
			_completed = true
			_set_status("ĐÃ ĐỒNG BỘ 3/3 VÒNG QUỸ ĐẠO! TOÀN BỘ ĐỒ ĐIỆN TỬ TĂNG GIÁ x1.35!", false)
			if _canvas != null:
				_canvas.queue_redraw()
			cyber_decode_completed.emit(target_station, active_peer_id)
			return true
		cursor_angle = ring_angles[locked_stages]
		_set_status(STAGE_LABELS_VI[locked_stages], false)
		if _canvas != null:
			_canvas.queue_redraw()
		return true

	# Phase-slip miss penalty: kicks rotor AWAY from target arc (never warps into green!) + stage demotion on repeated slip!
	miss_count += 1
	_consecutive_misses += 1
	_surge_angle = cur_a
	_surge_flash_timer = 1.0
	var kick_a: float = wrapf(target_a + PI * 0.88 * RING_DIRS[locked_stages], 0.0, TAU)
	ring_angles[locked_stages] = kick_a
	cursor_angle = kick_a
	if locked_stages > 0 and _consecutive_misses >= 2:
		locked_stages -= 1
		ring_angles[locked_stages] = wrapf(target_angles[locked_stages] + PI, 0.0, TAU)
		cursor_angle = ring_angles[locked_stages]
		_consecutive_misses = 0
	AutoloadBridge.play_sfx_ui(get_tree(), "pos_denied", -2.5)
	_set_status("LỆCH PHA QUỸ ĐẠO! DỘI NGƯỢC ROTOR — XOAY [A/D] CANH LẠI CỔNG (%d / 3)" % locked_stages, true)
	if _canvas != null:
		_canvas.queue_redraw()
	return false


## Deterministic QA / Playtester helpers:
func lock_current_stage_for_test() -> bool:
	if locked_stages < TOTAL_STAGES:
		cursor_angle = target_angles[locked_stages]
		ring_angles[locked_stages] = cursor_angle
	return attempt_parity_lock()


func trigger_miss_for_test() -> bool:
	if locked_stages < TOTAL_STAGES:
		cursor_angle = wrapf(target_angles[locked_stages] + PI, 0.0, TAU)
		ring_angles[locked_stages] = cursor_angle
	return attempt_parity_lock()


func solve_instantly_for_test() -> void:
	while not _completed and locked_stages < TOTAL_STAGES:
		lock_current_stage_for_test()


func cancel_minigame() -> void:
	if not visible:
		return
	_holding_nudge_ccw = false
	_holding_nudge_cw = false
	AutoloadBridge.play_ui_click(get_tree())
	visible = false
	cyber_decode_canceled.emit(target_station, active_peer_id)


func _set_status(msg: String, is_err: bool) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg
		_status_lbl.add_theme_color_override(
			"font_color",
			Color(1.0, 0.36, 0.36) if is_err else Color(0.34, 0.96, 0.86)
		)


func _on_canvas_draw() -> void:
	var w: float = _canvas.size.x if _canvas.size.x > 10.0 else 524.0
	var h: float = _canvas.size.y if _canvas.size.y > 10.0 else 224.0
	var center: Vector2 = Vector2(w * 0.5, h * 0.5)

	_canvas.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.02, 0.05, 0.08, 1.0), true)
	var frame_col: Color = Color(1.0, 0.34, 0.34, 0.95) if _surge_flash_timer > 0.05 else Color(0.22, 0.62, 0.72, 0.92)
	_canvas.draw_rect(Rect2(1.0, 1.0, w - 2.0, h - 2.0), frame_col, false, 2.0)

	# 12 radial radar spokes & outer compass bezel
	for sp_i: int in range(12):
		var sp_a: float = float(sp_i) * (TAU / 12.0)
		var dir_v: Vector2 = Vector2(cos(sp_a), sin(sp_a))
		_canvas.draw_line(center + dir_v * 20.0, center + dir_v * 102.0, Color(0.10, 0.28, 0.34, 0.38), 1.0)
	_canvas.draw_arc(center, 102.0, 0.0, TAU, 48, Color(0.16, 0.42, 0.50, 0.55), 1.4, true)

	# Side Telemetry Readout Cards (Left: CH-01..03 Lock Status, Right: Angular Speed & Live Δφ Phase Error!)
	var ui_font: Font = ThemeDB.fallback_font
	var ch_names: Array[String] = ["CH-01 // RSA", "CH-02 // AES", "CH-03 // x1.35"]
	for n_i: int in range(TOTAL_STAGES):
		var box_l: Rect2 = Rect2(14.0, 20.0 + float(n_i) * 62.0, 124.0, 50.0)
		var is_done: bool = n_i < locked_stages or _completed
		var is_cur: bool = (n_i == locked_stages) and not _completed
		var cur_ang_i: float = target_angles[n_i] if is_done else (cursor_angle if is_cur else ring_angles[n_i])
		var abs_err_rad: float = 0.0 if is_done else absf(_shortest_angle_diff(cur_ang_i, target_angles[n_i]))
		var in_gate_i: bool = is_done or (abs_err_rad <= target_half_arc)
		var align_ratio: float = 1.0 if is_done else clampf(1.0 - (abs_err_rad / PI), 0.10, 1.0)

		var b_col: Color = Color(0.28, 0.98, 0.66) if is_done else (Color(0.32, 0.92, 1.0) if is_cur else Color(0.26, 0.38, 0.48))
		_canvas.draw_rect(box_l, Color(0.04, 0.09, 0.13, 0.96), true)
		_canvas.draw_rect(box_l, b_col, false, 2.0 if (is_done or is_cur) else 1.2)
		if ui_font != null:
			var st_tag: String = "OK" if is_done else ("QUAY" if is_cur else "CHỜ")
			_canvas.draw_string(
				ui_font,
				Vector2(box_l.position.x + 8.0, box_l.position.y + 19.0),
				"%s [%s]" % [ch_names[n_i], st_tag],
				HORIZONTAL_ALIGNMENT_LEFT,
				110.0,
				10,
				b_col
			)
		var bar_fill_w: float = 106.0 * (1.0 if is_done else (align_ratio if is_cur else 0.18))
		_canvas.draw_rect(Rect2(box_l.position.x + 9.0, box_l.position.y + 30.0, 106.0, 10.0), Color(0.08, 0.15, 0.20, 0.9), true)
		_canvas.draw_rect(Rect2(box_l.position.x + 9.0, box_l.position.y + 30.0, bar_fill_w, 10.0), b_col, true)

		var box_r: Rect2 = Rect2(w - 138.0, 20.0 + float(n_i) * 62.0, 124.0, 50.0)
		var r_border: Color = Color(0.30, 1.0, 0.68, 0.92) if (is_cur and in_gate_i) else Color(0.22, 0.46, 0.56, 0.85)
		_canvas.draw_rect(box_r, Color(0.04, 0.09, 0.13, 0.96), true)
		_canvas.draw_rect(box_r, r_border, false, 1.8 if is_cur else 1.2)
		if ui_font != null:
			var err_deg: int = roundi(rad_to_deg(abs_err_rad))
			var r_txt: String = "%.1fr/s | Δφ:%03d°" % [RING_SPEEDS_RAD[n_i], err_deg]
			var r_tcol: Color = Color(0.34, 1.0, 0.70) if in_gate_i else (Color(1.0, 0.86, 0.36) if is_cur else Color(0.58, 0.72, 0.82))
			_canvas.draw_string(
				ui_font,
				Vector2(box_r.position.x + 8.0, box_r.position.y + 19.0),
				r_txt,
				HORIZONTAL_ALIGNMENT_LEFT,
				110.0,
				10,
				r_tcol
			)
		var err_bar_col: Color = Color(0.30, 0.98, 0.68, 0.95) if in_gate_i else Color(0.96, 0.78, 0.28, 0.88 if is_cur else 0.36)
		_canvas.draw_rect(Rect2(box_r.position.x + 9.0, box_r.position.y + 30.0, 106.0, 10.0), Color(0.08, 0.15, 0.20, 0.9), true)
		_canvas.draw_rect(Rect2(box_r.position.x + 9.0, box_r.position.y + 30.0, 106.0 * align_ratio, 10.0), err_bar_col, true)

	# 3 Concentric Orbital Phase Rings + Target Receptor Arcs + Orbiting Phase Cursors
	for r_i: int in range(TOTAL_STAGES):
		var rad: float = RING_RADII[r_i]
		var is_locked_ring: bool = r_i < locked_stages or _completed
		var is_active_ring: bool = (r_i == locked_stages) and not _completed
		var track_col: Color = Color(0.18, 0.56, 0.44, 0.55) if is_locked_ring else (Color(0.22, 0.56, 0.70, 0.85) if is_active_ring else Color(0.14, 0.24, 0.32, 0.55))
		_canvas.draw_arc(center, rad, 0.0, TAU, 48, track_col, 3.0 if is_active_ring else 2.0, true)

		var t_ang: float = target_angles[r_i]
		var arc_col: Color = Color(0.28, 1.0, 0.68, 0.88) if is_locked_ring else (Color(0.26, 0.98, 0.80, 0.92) if is_active_ring else Color(0.20, 0.52, 0.50, 0.42))
		_canvas.draw_arc(center, rad, t_ang - target_half_arc, t_ang + target_half_arc, 18, arc_col, 8.0 if is_active_ring else 5.5, true)

		var c_ang: float = target_angles[r_i] if is_locked_ring else (cursor_angle if is_active_ring else ring_angles[r_i])
		var c_dir: Vector2 = Vector2(cos(c_ang), sin(c_ang))
		var c_pos: Vector2 = center + c_dir * rad
		var in_gate: bool = absf(_shortest_angle_diff(c_ang, t_ang)) <= target_half_arc

		if is_locked_ring:
			_canvas.draw_line(center + c_dir * 16.0, c_pos, Color(0.32, 1.0, 0.68, 0.85), 2.6, true)
			_canvas.draw_circle(c_pos, 5.2, Color(0.38, 1.0, 0.72, 1.0))
		elif is_active_ring:
			var beam_col: Color = Color(0.36, 1.0, 0.70, 0.95) if in_gate else Color(1.0, 0.84, 0.30, 0.92)
			if _surge_flash_timer > 0.05:
				beam_col = Color(1.0, 0.32, 0.34, 0.98)
			_canvas.draw_line(center + c_dir * 18.0, c_pos, beam_col, 2.8, true)
			_canvas.draw_circle(c_pos, 8.5, Color(beam_col.r, beam_col.g, beam_col.b, 0.28))
			_canvas.draw_circle(c_pos, 5.0, Color(0.95, 1.0, 1.0, 1.0))
		else:
			_canvas.draw_circle(c_pos, 3.6, Color(0.46, 0.68, 0.80, 0.65))

	# Central Hexagonal Decryptor Core
	var hex_pts: PackedVector2Array = PackedVector2Array()
	for h_i: int in range(6):
		var ha: float = float(h_i) * (TAU / 6.0) + _matrix_time * 0.6
		hex_pts.append(center + Vector2(cos(ha), sin(ha)) * 16.0)
	var core_col: Color = Color(0.30, 1.0, 0.68, 0.96) if _completed else (Color(1.0, 0.32, 0.34, 0.95) if _surge_flash_timer > 0.05 else Color(0.24, 0.86, 0.94, 0.92))
	_canvas.draw_colored_polygon(hex_pts, core_col.darkened(0.45))
	for h_i: int in range(6):
		_canvas.draw_line(hex_pts[h_i], hex_pts[(h_i + 1) % 6], core_col, 2.2, true)

	# Crimson Surge Rays on Phase-Slip Miss
	if _surge_flash_timer > 0.05:
		var act_rad: float = RING_RADII[clampi(locked_stages, 0, TOTAL_STAGES - 1)]
		var sp_pt: Vector2 = center + Vector2(cos(_surge_angle), sin(_surge_angle)) * act_rad
		for r_i: int in range(8):
			var ang: float = float(r_i) * (TAU / 8.0) + _surge_flash_timer * 4.0
			var r_dir: Vector2 = Vector2(cos(ang), sin(ang))
			_canvas.draw_line(
				sp_pt + r_dir * 3.0,
				sp_pt + r_dir * (18.0 * _surge_flash_timer),
				Color(1.0, 0.38, 0.28, _surge_flash_timer),
				2.2
			)
