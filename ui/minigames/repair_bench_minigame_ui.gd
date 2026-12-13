extends PanelContainer

## Tactile Brushed-Gunmetal Soldering & Resonance Calibration Minigame (`open_repair_minigame`).
## Hitting 3 emerald phosphor resonance zones restores a dented item's `condition_pct` to `100%`.
## Zero emojis, zero unstyled default buttons, ESC cancels cleanly!

signal repair_completed(target_obj: Object, peer_id: int)
signal repair_canceled(target_obj: Object, peer_id: int)

const TOTAL_STAGES: int = 3

var target_object: Object = null
var active_peer_id: int = 1
var calibrated_stages: int = 0
var start_condition_pct: float = 75.0
var sweep_pos: float = 0.14
var sweep_dir: float = 1.0
var sweep_speed: float = 1.28
var sweet_centers: Array[float] = [0.30, 0.70, 0.48]
var sweet_width: float = 0.24
var _wave_phase: float = 0.0
var _flash_timer: float = 0.0
var _flash_ok: bool = true
var _completed: bool = false

var _title_lbl: Label = null
var _sub_lbl: Label = null
var _canvas: Control = null
var _status_lbl: Label = null
var _btn_calibrate: Button = null
var _btn_cancel: Button = null


func _ready() -> void:
	custom_minimum_size = Vector2(540.0, 382.0)
	UIThemeBuilder.style_panel(self, Color(0.06, 0.08, 0.11, 0.98), Color(0.96, 0.76, 0.28, 0.92), 2, 8, 16)
	_build_layout()


func _build_layout() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	add_child(vbox)

	var header: HBoxContainer = HBoxContainer.new()
	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.text = "BÀN HÀN PHỤC HỒI ĐỒ VỠ // HIỆU CHUẨN 3 MẠCH"
	_title_lbl.add_theme_font_size_override("font_size", 15)
	_title_lbl.add_theme_color_override("font_color", Color(1.0, 0.82, 0.30))
	header.add_child(_title_lbl)

	_btn_cancel = Button.new()
	_btn_cancel.custom_minimum_size = Vector2(108.0, 30.0)
	_btn_cancel.text = "[ESC] HỦY"
	UIThemeBuilder.style_button(_btn_cancel, Color(0.76, 0.34, 0.36), Color(0.20, 0.09, 0.11, 0.96), 12)
	_btn_cancel.pressed.connect(cancel_minigame)
	header.add_child(_btn_cancel)
	vbox.add_child(header)

	_sub_lbl = Label.new()
	_sub_lbl.text = "Canh mũi hàn đúng 3 Vùng Cộng Hưởng Xanh để khôi phục Độ Mới chiến lợi phẩm lên 100%."
	_sub_lbl.add_theme_font_size_override("font_size", 12)
	_sub_lbl.add_theme_color_override("font_color", Color(0.74, 0.82, 0.90))
	vbox.add_child(_sub_lbl)

	_canvas = Control.new()
	_canvas.custom_minimum_size = Vector2(500.0, 202.0)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_on_canvas_draw)
	_canvas.gui_input.connect(_on_canvas_gui_input)
	vbox.add_child(_canvas)

	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.text = "MẠCH ĐÃ HÀN: 0 / 3  |  BẤM [SPACE] HOẶC CLICK CHUỘT TRÁI"
	_status_lbl.add_theme_font_size_override("font_size", 13)
	_status_lbl.add_theme_color_override("font_color", Color(0.34, 0.94, 0.62))
	vbox.add_child(_status_lbl)

	_btn_calibrate = Button.new()
	_btn_calibrate.custom_minimum_size = Vector2(0.0, 38.0)
	_btn_calibrate.text = "[SPACE / CLICK] HÀN ĐIỂM CỘNG HƯỞNG HIỆN TẠI"
	UIThemeBuilder.style_button(_btn_calibrate, Color(0.30, 0.92, 0.58), Color(0.09, 0.22, 0.15, 0.96), 14)
	_btn_calibrate.pressed.connect(attempt_calibration_pulse)
	vbox.add_child(_btn_calibrate)


func open_session(bench_or_item: Object, peer_id: int) -> void:
	target_object = bench_or_item
	active_peer_id = peer_id
	calibrated_stages = 0
	_completed = false
	_flash_timer = 0.0
	sweep_pos = 0.12
	sweep_dir = 1.0
	sweet_centers = [0.30, 0.70, 0.48]
	sweet_width = 0.24
	start_condition_pct = _detect_target_condition_pct(bench_or_item)
	if _sub_lbl != null:
		_sub_lbl.text = "Độ mới hiện tại: %d%% -> Phục hồi 100%% sau 3 mối hàn cộng hưởng. [ESC] Hủy." % roundi(start_condition_pct)
	_set_status("MẠCH ĐÃ HÀN: 0 / 3  |  ĐỘ MỚI: %d%% -> 100%%" % roundi(start_condition_pct), false)
	visible = true
	if _canvas != null:
		_canvas.queue_redraw()


func _detect_target_condition_pct(obj: Object) -> float:
	if obj != null and is_instance_valid(obj):
		if "condition_pct" in obj:
			return clampf(float(obj.get("condition_pct")), 1.0, 99.0)
		if "_pending_minigame_item" in obj and obj.get("_pending_minigame_item") is WeakRef:
			var pending_ref: Object = (obj.get("_pending_minigame_item") as WeakRef).get_ref()
			if pending_ref != null and is_instance_valid(pending_ref) and "condition_pct" in pending_ref:
				return clampf(float(pending_ref.get("condition_pct")), 1.0, 99.0)
		if obj.has_method("find_repairable_item"):
			var rep_v: Variant = obj.call("find_repairable_item")
			if rep_v is Object and rep_v != null and is_instance_valid(rep_v) and "condition_pct" in (rep_v as Object):
				return clampf(float((rep_v as Object).get("condition_pct")), 1.0, 99.0)
		if obj.has_method("find_nearest_damaged_item"):
			var item_v: Variant = obj.call("find_nearest_damaged_item")
			if item_v is Object and item_v != null and is_instance_valid(item_v) and "condition_pct" in (item_v as Object):
				return clampf(float((item_v as Object).get("condition_pct")), 1.0, 99.0)
	return 82.0


func get_preview_condition_pct() -> float:
	var ratio: float = clampf(float(calibrated_stages) / float(TOTAL_STAGES), 0.0, 1.0)
	return lerpf(start_condition_pct, 100.0, ratio)


func get_calibrated_stages() -> int:
	return calibrated_stages


func _process(delta: float) -> void:
	if not visible or _completed:
		return
	_wave_phase += delta * 7.2
	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta * 3.4)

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
	if not visible or _completed:
		return false
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo:
			if kev.keycode == KEY_ESCAPE:
				cancel_minigame()
				return true
			if kev.keycode in [KEY_SPACE, KEY_E, KEY_ENTER, KEY_KP_ENTER]:
				attempt_calibration_pulse()
				return true
	return false


func _on_canvas_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			attempt_calibration_pulse()


func attempt_calibration_pulse() -> bool:
	if not visible or _completed or calibrated_stages >= TOTAL_STAGES:
		return false
	var target_c: float = sweet_centers[calibrated_stages]
	if absf(sweep_pos - target_c) <= sweet_width * 0.5:
		calibrated_stages += 1
		_flash_timer = 1.0
		_flash_ok = true
		AutoloadBridge.play_sfx_ui(get_tree(), "wrench_repair", -1.5)
		if calibrated_stages >= TOTAL_STAGES:
			_completed = true
			_set_status("PHỤC HỒI HOÀN TẤT! ĐỘ MỚI ĐẠT 100% (100% GIÁ TRỊ BÁN)", false)
			if _canvas != null:
				_canvas.queue_redraw()
			repair_completed.emit(target_object, active_peer_id)
			return true
		_set_status(
			"MẠCH ĐÃ HÀN: %d / 3  |  ĐỘ MỚI TẠM TÍNH: %d%%" % [calibrated_stages, roundi(get_preview_condition_pct())],
			false
		)
		return true

	_flash_timer = 0.9
	_flash_ok = false
	AutoloadBridge.play_sfx_ui(get_tree(), "reload_click", -3.0)
	_set_status("LỆCH TẦN SỐ HÀN! CANH ĐÚNG VÙNG XANH CỘNG HƯỞNG (%d / 3)" % calibrated_stages, true)
	return false


## Deterministic QA / Playtester helper: aligns soldering cursor to current resonance zone and pulses once.
func force_align_and_calibrate_current_stage() -> bool:
	if calibrated_stages < TOTAL_STAGES:
		sweep_pos = sweet_centers[calibrated_stages]
	return attempt_calibration_pulse()


func solve_instantly_for_test() -> void:
	while not _completed and calibrated_stages < TOTAL_STAGES:
		force_align_and_calibrate_current_stage()


func cancel_minigame() -> void:
	if not visible:
		return
	AutoloadBridge.play_ui_click(get_tree())
	visible = false
	repair_canceled.emit(target_object, active_peer_id)


func _set_status(msg: String, is_err: bool) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg
		_status_lbl.add_theme_color_override(
			"font_color",
			Color(1.0, 0.36, 0.34) if is_err else Color(0.34, 0.96, 0.62)
		)


func _on_canvas_draw() -> void:
	var w: float = _canvas.size.x if _canvas.size.x > 10.0 else 500.0
	var h: float = _canvas.size.y if _canvas.size.y > 10.0 else 202.0

	# Brushed gunmetal bench enclosure
	_canvas.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.05, 0.07, 0.10, 1.0), true)
	_canvas.draw_rect(Rect2(1.0, 1.0, w - 2.0, h - 2.0), Color(0.30, 0.36, 0.44, 0.92), false, 2.0)

	# Upper Phosphor Oscilloscope Screen (`y = 14..132`)
	var crt_rect: Rect2 = Rect2(24.0, 14.0, w - 48.0, 118.0)
	_canvas.draw_rect(crt_rect, Color(0.03, 0.07, 0.06, 1.0), true)
	_canvas.draw_rect(crt_rect, Color(0.24, 0.68, 0.48, 0.85), false, 1.8)

	# Subtle oscilloscope graticule grid
	for gx: int in range(1, 8):
		var lx: float = crt_rect.position.x + (crt_rect.size.x / 8.0) * float(gx)
		_canvas.draw_line(Vector2(lx, crt_rect.position.y + 4.0), Vector2(lx, crt_rect.end.y - 4.0), Color(0.14, 0.32, 0.24, 0.45), 1.0)
	var mid_y: float = crt_rect.position.y + crt_rect.size.y * 0.54
	_canvas.draw_line(Vector2(crt_rect.position.x + 4.0, mid_y), Vector2(crt_rect.end.x - 4.0, mid_y), Color(0.18, 0.42, 0.30, 0.55), 1.0)

	# Live resonance sine trace (stabilizes as stages complete!)
	var active_idx: int = mini(calibrated_stages, TOTAL_STAGES - 1)
	var dist_to_sweet: float = absf(sweep_pos - sweet_centers[active_idx])
	var in_sweet: bool = dist_to_sweet <= sweet_width * 0.5
	var amp: float = 10.0 if _completed else lerpf(13.0, 30.0, clampf(dist_to_sweet * 2.0, 0.0, 1.0))
	var wave_col: Color = Color(0.32, 1.0, 0.64, 0.95) if (in_sweet or _completed) else Color(1.0, 0.78, 0.26, 0.90)
	var prev_pt: Vector2 = Vector2(crt_rect.position.x + 8.0, mid_y)
	var segs: int = 44
	for s_i: int in range(1, segs + 1):
		var t: float = float(s_i) / float(segs)
		var px: float = crt_rect.position.x + 8.0 + t * (crt_rect.size.x - 16.0)
		var freq: float = 12.0 if (in_sweet or _completed) else 21.0
		var py: float = mid_y + sin(t * freq + _wave_phase) * amp * sin(t * PI)
		var cur_pt: Vector2 = Vector2(px, py)
		_canvas.draw_line(prev_pt, cur_pt, wave_col, 2.2, true)
		prev_pt = cur_pt

	# 3 Circuit Node Pads along top of CRT
	for n_i: int in range(TOTAL_STAGES):
		var nx: float = w * 0.5 + float(n_i - 1) * 124.0
		var ny: float = crt_rect.position.y + 22.0
		var done: bool = n_i < calibrated_stages
		var pad_col: Color = Color(0.30, 0.96, 0.60) if done else (Color(1.0, 0.82, 0.28) if n_i == calibrated_stages else Color(0.28, 0.34, 0.40))
		_canvas.draw_circle(Vector2(nx, ny), 10.0, Color(0.08, 0.12, 0.14))
		_canvas.draw_arc(Vector2(nx, ny), 10.0, 0.0, TAU, 20, pad_col, 2.2, true)
		if done:
			_canvas.draw_circle(Vector2(nx, ny), 5.5, pad_col)

	# Bottom Soldering Sweep Track (`y = 152..184`)
	var bar_rect: Rect2 = Rect2(24.0, 152.0, w - 48.0, 30.0)
	_canvas.draw_rect(bar_rect, Color(0.08, 0.10, 0.14, 1.0), true)
	_canvas.draw_rect(bar_rect, Color(0.42, 0.48, 0.58, 0.9), false, 1.6)

	for z_i: int in range(TOTAL_STAGES):
		var zc: float = sweet_centers[z_i]
		var zx: float = bar_rect.position.x + clampf(zc - sweet_width * 0.5, 0.0, 1.0) * bar_rect.size.x
		var zw: float = sweet_width * bar_rect.size.x
		var z_rect: Rect2 = Rect2(zx, bar_rect.position.y + 3.0, zw, bar_rect.size.y - 6.0)
		if z_i < calibrated_stages:
			_canvas.draw_rect(z_rect, Color(0.20, 0.55, 0.36, 0.25), true)
		elif z_i == calibrated_stages:
			_canvas.draw_rect(z_rect, Color(0.20, 0.88, 0.52, 0.46), true)
			_canvas.draw_rect(z_rect, Color(0.36, 1.0, 0.66, 0.96), false, 2.0)

	var needle_x: float = bar_rect.position.x + sweep_pos * bar_rect.size.x
	var needle_col: Color = Color(1.0, 0.84, 0.28, 1.0)
	if _flash_timer > 0.0:
		needle_col = Color(0.34, 1.0, 0.64, 1.0) if _flash_ok else Color(1.0, 0.30, 0.30, 1.0)
	_canvas.draw_line(Vector2(needle_x, bar_rect.position.y - 5.0), Vector2(needle_x, bar_rect.end.y + 5.0), needle_col, 3.6)
