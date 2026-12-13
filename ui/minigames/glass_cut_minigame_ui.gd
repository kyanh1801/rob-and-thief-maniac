extends PanelContainer

## Tactile Diamond-Cutter Laser Scoring Frame Minigame (`open_glass_cut_minigame`).
## Traces 3 window pane edges (`Xuống -> Phải -> Xuống` in ~2.5s) with `glass_score_trace` SFX.
## Zero emojis, zero unstyled default buttons, ESC cancels cleanly with 0 noise!

signal glass_cut_completed(target_glass: Object, peer_id: int)
signal glass_cut_canceled(target_glass: Object, peer_id: int)

const EDGE_NAMES_VI: Array[String] = [
	"CẠNH 1/3: KÉO XUỐNG (CẠNH TRÁI) — GIỮ [SPACE / S / CHUỘT TRÁI]",
	"CẠNH 2/3: KÉO SANG PHẢI (CẠNH ĐÁY) — GIỮ [SPACE / D / CHUỘT TRÁI]",
	"CẠNH 3/3: KÉO XUỐNG (CẠNH PHẢI) — GIỮ [SPACE / S / CHUỘT TRÁI]",
]
# Total trace duration across 3 edges = 3 / 1.22 ~= 2.46s (~2.5s)
const SCORE_SPEED_PER_SEC: float = 1.22

var target_glass: Object = null
var active_peer_id: int = 1
var current_edge_index: int = 0
var edge_progress: float = 0.0
var _holding_cutter: bool = false
var _holding_btn: bool = false
var _pulse_time: float = 0.0
var _sfx_edge_played: int = -1
var _completed: bool = false

var _title_lbl: Label = null
var _sub_lbl: Label = null
var _canvas: Control = null
var _status_lbl: Label = null
var _btn_trace: Button = null
var _btn_cancel: Button = null


func _ready() -> void:
	custom_minimum_size = Vector2(540.0, 392.0)
	UIThemeBuilder.style_panel(self, Color(0.05, 0.08, 0.12, 0.98), Color(0.34, 0.88, 1.0, 0.92), 2, 8, 16)
	_build_layout()


func _build_layout() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	add_child(vbox)

	var header: HBoxContainer = HBoxContainer.new()
	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.text = "DAO KIM CƯƠNG CẮT KÍNH ÊM // RẠCH KHUNG 3 CẠNH"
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
	_sub_lbl.text = "Rạch theo thứ tự: Xuống -> Phải -> Xuống (~2.5s) để tháo tấm kính 0 tiếng ồn. [ESC] Hủy."
	_sub_lbl.add_theme_font_size_override("font_size", 12)
	_sub_lbl.add_theme_color_override("font_color", Color(0.74, 0.84, 0.92))
	vbox.add_child(_sub_lbl)

	_canvas = Control.new()
	_canvas.custom_minimum_size = Vector2(500.0, 212.0)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_on_canvas_draw)
	_canvas.gui_input.connect(_on_canvas_gui_input)
	vbox.add_child(_canvas)

	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.text = EDGE_NAMES_VI[0]
	_status_lbl.add_theme_font_size_override("font_size", 13)
	_status_lbl.add_theme_color_override("font_color", Color(0.38, 0.94, 1.0))
	vbox.add_child(_status_lbl)

	_btn_trace = Button.new()
	_btn_trace.custom_minimum_size = Vector2(0.0, 38.0)
	_btn_trace.text = "[GIỮ SPACE / S-D-S / CHUỘT TRÁI] RẠCH ĐƯỜNG DAO KIM CƯƠNG"
	UIThemeBuilder.style_button(_btn_trace, Color(0.32, 0.90, 1.0), Color(0.07, 0.18, 0.24, 0.96), 13)
	_btn_trace.button_down.connect(func() -> void: _holding_btn = true)
	_btn_trace.button_up.connect(func() -> void: _holding_btn = false)
	_btn_trace.pressed.connect(func() -> void: advance_score_trace(0.42))
	vbox.add_child(_btn_trace)


func open_session(glass_obj: Object, peer_id: int) -> void:
	target_glass = glass_obj
	active_peer_id = peer_id
	current_edge_index = 0
	edge_progress = 0.0
	_holding_cutter = false
	_holding_btn = false
	_sfx_edge_played = -1
	_completed = false
	_refresh_status()
	visible = true
	if _canvas != null:
		_canvas.queue_redraw()


func get_current_edge_index() -> int:
	return current_edge_index


func _process(delta: float) -> void:
	if not visible or _completed:
		return
	_pulse_time += delta * 6.0

	var key_active: bool = _is_matching_trace_key_held()
	if _holding_cutter or _holding_btn or key_active:
		advance_score_trace(SCORE_SPEED_PER_SEC * delta)
	elif _canvas != null:
		_canvas.queue_redraw()


func _is_matching_trace_key_held() -> bool:
	if Input.is_physical_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_SPACE):
		return true
	if current_edge_index in [0, 2]:
		return Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
	if current_edge_index == 1:
		return Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
	return false


func handle_key_input(event: InputEvent) -> bool:
	if not visible or _completed:
		return false
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo:
			if kev.keycode == KEY_ESCAPE:
				cancel_minigame()
				return true
			if current_edge_index in [0, 2] and kev.keycode in [KEY_S, KEY_DOWN, KEY_SPACE]:
				advance_score_trace(0.38)
				return true
			if current_edge_index == 1 and kev.keycode in [KEY_D, KEY_RIGHT, KEY_SPACE]:
				advance_score_trace(0.38)
				return true
	return false


func _on_canvas_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_holding_cutter = mb.pressed
			if mb.pressed:
				advance_score_trace(0.20)


func advance_score_trace(amount: float) -> bool:
	if not visible or _completed or amount <= 0.0:
		return false
	if _sfx_edge_played != current_edge_index:
		_sfx_edge_played = current_edge_index
		AutoloadBridge.play_sfx_ui(get_tree(), "glass_score_trace", -2.0)

	edge_progress += amount
	while edge_progress >= 1.0 and not _completed:
		edge_progress -= 1.0
		current_edge_index += 1
		if current_edge_index >= 3:
			current_edge_index = 3
			edge_progress = 1.0
			_completed = true
			_holding_cutter = false
			_holding_btn = false
			AutoloadBridge.play_sfx_ui(get_tree(), "glass_cut", -2.0)
			if _status_lbl != null:
				_status_lbl.text = "ĐÃ RẠCH ĐỨT 3 / 3 CẠNH KÍNH (0 TIẾNG ỒN)!"
				_status_lbl.add_theme_color_override("font_color", Color(0.34, 0.98, 0.64))
			if _canvas != null:
				_canvas.queue_redraw()
			glass_cut_completed.emit(target_glass, active_peer_id)
			return true
		else:
			_sfx_edge_played = current_edge_index
			AutoloadBridge.play_sfx_ui(get_tree(), "glass_score_trace", -2.0)

	_refresh_status()
	if _canvas != null:
		_canvas.queue_redraw()
	return true


## Deterministic QA / Playtester helper: completes the current scoring edge (`Xuống`, `Phải`, or `Xuống`).
func trace_current_edge_for_test() -> bool:
	return advance_score_trace(1.02 - edge_progress)


func solve_instantly_for_test() -> void:
	while not _completed and current_edge_index < 3:
		trace_current_edge_for_test()


func cancel_minigame() -> void:
	if not visible:
		return
	_holding_cutter = false
	_holding_btn = false
	AutoloadBridge.play_ui_click(get_tree())
	visible = false
	glass_cut_canceled.emit(target_glass, active_peer_id)


func _refresh_status() -> void:
	if _status_lbl != null and current_edge_index >= 0 and current_edge_index < EDGE_NAMES_VI.size():
		var pct: int = clampi(roundi(((float(current_edge_index) + edge_progress) / 3.0) * 100.0), 0, 100)
		_status_lbl.text = "%s  (%d%%)" % [EDGE_NAMES_VI[current_edge_index], pct]
		_status_lbl.add_theme_color_override("font_color", Color(0.38, 0.94, 1.0))


func _on_canvas_draw() -> void:
	var w: float = _canvas.size.x if _canvas.size.x > 10.0 else 500.0
	var h: float = _canvas.size.y if _canvas.size.y > 10.0 else 212.0

	# Brushed gunmetal window sash backdrop
	_canvas.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.04, 0.06, 0.10, 1.0), true)
	_canvas.draw_rect(Rect2(1.0, 1.0, w - 2.0, h - 2.0), Color(0.26, 0.36, 0.48, 0.9), false, 2.0)

	# Window Pane Glass Area
	var pane: Rect2 = Rect2(94.0, 20.0, w - 188.0, h - 42.0)
	_canvas.draw_rect(pane, Color(0.10, 0.22, 0.30, 0.65), true)
	_canvas.draw_rect(pane, Color(0.36, 0.44, 0.54, 0.85), false, 3.0)

	# Diagonal glass specular sheen lines
	_canvas.draw_line(pane.position + Vector2(36.0, 14.0), pane.position + Vector2(96.0, 74.0), Color(0.70, 0.92, 1.0, 0.16), 3.0)
	_canvas.draw_line(pane.position + Vector2(56.0, 14.0), pane.position + Vector2(132.0, 90.0), Color(0.70, 0.92, 1.0, 0.10), 2.0)

	# 3-Edge Score Track (`Xuống` left -> `Phải` bottom -> `Xuống` right)
	var m: float = 18.0
	var e0_start: Vector2 = Vector2(pane.position.x + m, pane.position.y + m)
	var e0_end: Vector2 = Vector2(pane.position.x + m, pane.end.y - m)
	var e1_start: Vector2 = e0_end
	var e1_end: Vector2 = Vector2(pane.end.x - m, pane.end.y - m)
	var e2_start: Vector2 = Vector2(pane.end.x - m, pane.position.y + m)
	var e2_end: Vector2 = e1_end

	var starts: Array[Vector2] = [e0_start, e1_start, e2_start]
	var ends: Array[Vector2] = [e0_end, e1_end, e2_end]

	# Dashed guide tracks + directional arrowheads
	for i: int in range(3):
		var guide_col: Color = Color(0.28, 0.48, 0.62, 0.55)
		_canvas.draw_line(starts[i], ends[i], guide_col, 2.0)
		var dir_v: Vector2 = (ends[i] - starts[i]).normalized()
		var perp_v: Vector2 = Vector2(-dir_v.y, dir_v.x)
		var mid_p: Vector2 = starts[i].lerp(ends[i], 0.5)
		var arr_col: Color = Color(0.42, 0.94, 1.0, 0.85) if i == current_edge_index else Color(0.32, 0.54, 0.66, 0.55)
		_canvas.draw_line(mid_p + dir_v * 6.0, mid_p - dir_v * 5.0 + perp_v * 5.0, arr_col, 2.0)
		_canvas.draw_line(mid_p + dir_v * 6.0, mid_p - dir_v * 5.0 - perp_v * 5.0, arr_col, 2.0)

	# Scored frosted diamond laser lines & active cutter head
	var tip_pos: Vector2 = e2_end
	for i: int in range(3):
		if i < current_edge_index or _completed:
			_canvas.draw_line(starts[i], ends[i], Color(0.44, 0.98, 0.88, 0.96), 3.6, true)
		elif i == current_edge_index:
			var cur_end: Vector2 = starts[i].lerp(ends[i], clampf(edge_progress, 0.0, 1.0))
			_canvas.draw_line(starts[i], cur_end, Color(0.38, 0.96, 1.0, 0.98), 4.0, true)
			tip_pos = cur_end

	if not _completed:
		var pulse_r: float = 7.0 + sin(_pulse_time) * 1.8
		_canvas.draw_circle(tip_pos, pulse_r, Color(0.32, 0.96, 1.0, 0.28))
		_canvas.draw_circle(tip_pos, 4.2, Color(0.92, 1.0, 1.0, 1.0))
