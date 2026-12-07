extends PanelContainer

## Under-Dash Ignition Hotwire Minigame (`Đỏ`, `Vàng`, `Xanh` Copper Wires + Spark Feedback).
## Zero emojis, zero unstyled default buttons, ESC cancels cleanly!

signal hotwire_completed(target_car: Object, peer_id: int)
signal hotwire_canceled(target_car: Object, peer_id: int)

const WIRE_SPECS: Array[Dictionary] = [
	{"id": "red", "name_vi": "ĐỎ", "label": "DÂY ĐỎ (NGUỒN 12V)", "col": Color(0.96, 0.24, 0.24)},
	{"id": "yellow", "name_vi": "VÀNG", "label": "DÂY VÀNG (ĐÁNH LỬA)", "col": Color(0.98, 0.80, 0.20)},
	{"id": "blue", "name_vi": "XANH", "label": "DÂY XANH (MÔ-TƠ ĐỀ)", "col": Color(0.24, 0.68, 1.0)},
]

var target_car: Object = null
var active_peer_id: int = 1
var selected_wire_id: String = "red"
var connected_wires: Dictionary = {}
var right_terminal_order: Array[int] = [1, 2, 0]
var _spark_timer: float = 0.0
var _spark_pos: Vector2 = Vector2.ZERO
var _completed: bool = false

var _left_buttons: Dictionary = {}
var _right_buttons: Array[Button] = []
var _wire_canvas: Control = null
var _status_lbl: Label = null


func _ready() -> void:
	custom_minimum_size = Vector2(560.0, 360.0)
	UIThemeBuilder.style_panel(self, Color(0.06, 0.08, 0.11, 0.98), Color(0.32, 0.82, 0.98, 0.90), 2, 8, 16)
	_build_layout()


func _build_layout() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	add_child(vbox)

	var header: HBoxContainer = HBoxContainer.new()
	var title: Label = Label.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text = "ĐẤU NỐI Ổ ĐIỆN GẦM VÔ-LĂNG // NỔ MÁY XE TRỘM"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color(0.36, 0.88, 1.0))
	header.add_child(title)

	var btn_cancel: Button = Button.new()
	btn_cancel.custom_minimum_size = Vector2(108.0, 30.0)
	btn_cancel.text = "[ESC] HỦY"
	UIThemeBuilder.style_button(btn_cancel, Color(0.76, 0.34, 0.36), Color(0.20, 0.09, 0.11, 0.96), 12)
	btn_cancel.pressed.connect(cancel_minigame)
	header.add_child(btn_cancel)
	vbox.add_child(header)

	var sub: Label = Label.new()
	sub.text = "Chọn từng đầu dây đồng bên trái rồi nối đúng cực đồng màu bên phải để kích nổ động cơ."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.74, 0.82, 0.90))
	vbox.add_child(sub)

	var board_hbox: HBoxContainer = HBoxContainer.new()
	board_hbox.add_theme_constant_override("separation", 8)
	vbox.add_child(board_hbox)

	var left_col: VBoxContainer = VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 18)
	for i: int in range(WIRE_SPECS.size()):
		var spec: Dictionary = WIRE_SPECS[i]
		var wid: String = str(spec["id"])
		var btn_l: Button = Button.new()
		btn_l.custom_minimum_size = Vector2(172.0, 48.0)
		btn_l.text = "[%d] %s" % [i + 1, str(spec["label"])]
		UIThemeBuilder.style_button(btn_l, spec["col"] as Color, Color(0.11, 0.14, 0.19, 0.96), 12)
		var cap_id: String = wid
		btn_l.pressed.connect(func() -> void: select_left_wire(cap_id))
		left_col.add_child(btn_l)
		_left_buttons[wid] = btn_l
	board_hbox.add_child(left_col)

	_wire_canvas = Control.new()
	_wire_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wire_canvas.custom_minimum_size = Vector2(168.0, 184.0)
	_wire_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wire_canvas.draw.connect(_on_wire_canvas_draw)
	board_hbox.add_child(_wire_canvas)

	var right_col: VBoxContainer = VBoxContainer.new()
	right_col.add_theme_constant_override("separation", 18)
	for r_slot: int in range(3):
		var btn_r: Button = Button.new()
		btn_r.custom_minimum_size = Vector2(172.0, 48.0)
		var cap_slot: int = r_slot
		btn_r.pressed.connect(func() -> void: click_right_terminal(cap_slot))
		right_col.add_child(btn_r)
		_right_buttons.append(btn_r)
	board_hbox.add_child(right_col)

	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.add_theme_font_size_override("font_size", 13)
	_status_lbl.add_theme_color_override("font_color", Color(0.96, 0.84, 0.34))
	vbox.add_child(_status_lbl)


func open_session(car_obj: Object, peer_id: int) -> void:
	target_car = car_obj
	active_peer_id = peer_id
	connected_wires.clear()
	_completed = false
	_spark_timer = 0.0
	selected_wire_id = "red"
	right_terminal_order = [1, 2, 0]
	_refresh_terminal_buttons()
	_status_lbl.text = "ĐÃ ĐẤU NỐI: 0 / 3 DÂY  |  ĐANG CHỌN: DÂY ĐỎ"
	visible = true
	if _wire_canvas != null:
		_wire_canvas.queue_redraw()


func _process(delta: float) -> void:
	if not visible:
		return
	if _spark_timer > 0.0:
		_spark_timer = maxf(0.0, _spark_timer - delta * 3.8)
		if _wire_canvas != null:
			_wire_canvas.queue_redraw()


func handle_key_input(event: InputEvent) -> bool:
	if not visible or _completed:
		return false
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo:
			if kev.keycode == KEY_ESCAPE:
				cancel_minigame()
				return true
			if kev.keycode == KEY_1:
				select_left_wire("red")
				return true
			if kev.keycode == KEY_2:
				select_left_wire("yellow")
				return true
			if kev.keycode == KEY_3:
				select_left_wire("blue")
				return true
	return false


func select_left_wire(wire_id: String) -> void:
	if connected_wires.has(wire_id):
		return
	selected_wire_id = wire_id
	AutoloadBridge.play_ui_click(get_tree())
	_refresh_terminal_buttons()
	if _status_lbl != null and not _completed:
		var sel_vi: String = "ĐỎ"
		for s: Dictionary in WIRE_SPECS:
			if str(s["id"]) == wire_id:
				sel_vi = str(s.get("name_vi", "ĐỎ"))
				break
		_status_lbl.text = "ĐÃ ĐẤU NỐI: %d / 3 DÂY  |  ĐANG CHỌN: DÂY %s" % [connected_wires.size(), sel_vi]
		_status_lbl.add_theme_color_override("font_color", Color(0.96, 0.84, 0.34))
	if _wire_canvas != null:
		_wire_canvas.queue_redraw()


func click_right_terminal(right_slot_idx: int) -> bool:
	if _completed or right_slot_idx < 0 or right_slot_idx >= right_terminal_order.size():
		return false
	var spec_idx: int = right_terminal_order[right_slot_idx]
	var term_spec: Dictionary = WIRE_SPECS[spec_idx]
	var term_id: String = str(term_spec["id"])

	if term_id == selected_wire_id:
		connected_wires[term_id] = right_slot_idx
		_spark_timer = 1.0
		_spark_pos = Vector2(_wire_canvas.size.x - 8.0, 24.0 + float(right_slot_idx) * 66.0)
		AutoloadBridge.play_sfx_ui(get_tree(), "wire_spark", -1.5)

		for s: Dictionary in WIRE_SPECS:
			var next_id: String = str(s["id"])
			if not connected_wires.has(next_id):
				selected_wire_id = next_id
				break

		_refresh_terminal_buttons()
		if _wire_canvas != null:
			_wire_canvas.queue_redraw()

		if connected_wires.size() >= 3:
			_completed = true
			AutoloadBridge.play_sfx_ui(get_tree(), "car_engine", -1.5)
			_status_lbl.text = "ĐỘNG CƠ ĐÃ NỔ MÁY! (3 / 3 MẠCH ĐIỆN HOÀN TẤT)"
			_status_lbl.add_theme_color_override("font_color", Color(0.32, 0.96, 0.60))
			hotwire_completed.emit(target_car, active_peer_id)
			return true

		_status_lbl.text = "ĐÃ ĐẤU NỐI: %d / 3 DÂY  |  TIẾP TỤC NỐI DÂY TIẾP THEO!" % connected_wires.size()
		_status_lbl.add_theme_color_override("font_color", Color(0.96, 0.84, 0.34))
		return true

	_spark_timer = 0.8
	_spark_pos = Vector2(_wire_canvas.size.x * 0.5, 92.0)
	AutoloadBridge.play_sfx_ui(get_tree(), "taser_zap", -3.5)
	_status_lbl.text = "CHẬP MẠCH! HÃY NỐI ĐÚNG CỰC ĐỒNG MÀU VỚI DÂY ĐANG CHỌN!"
	_status_lbl.add_theme_color_override("font_color", Color(1.0, 0.34, 0.34))
	return false


## Deterministic QA / Playtester helper to connect one color wire (`"red"`, `"yellow"`, `"blue"`).
func connect_wire_pair(color_id: String) -> bool:
	selected_wire_id = color_id
	for r_i: int in range(right_terminal_order.size()):
		if str(WIRE_SPECS[right_terminal_order[r_i]]["id"]) == color_id:
			return click_right_terminal(r_i)
	return false


func solve_all_wires_for_test() -> void:
	for s: Dictionary in WIRE_SPECS:
		connect_wire_pair(str(s["id"]))


func cancel_minigame() -> void:
	if not visible:
		return
	AutoloadBridge.play_ui_click(get_tree())
	visible = false
	hotwire_canceled.emit(target_car, active_peer_id)


func _refresh_terminal_buttons() -> void:
	for i: int in range(WIRE_SPECS.size()):
		var spec: Dictionary = WIRE_SPECS[i]
		var wid: String = str(spec["id"])
		var btn_l: Button = _left_buttons[wid] as Button
		var col: Color = spec["col"] as Color
		var done: bool = connected_wires.has(wid)
		btn_l.disabled = done
		var bg: Color = Color(0.14, 0.24, 0.16, 0.96) if done else (Color(0.22, 0.26, 0.34, 0.98) if wid == selected_wire_id else Color(0.09, 0.12, 0.16, 0.96))
		UIThemeBuilder.style_button(btn_l, Color(0.36, 0.94, 0.58) if done else col, bg, 12)

	for r_slot: int in range(_right_buttons.size()):
		var spec_idx: int = right_terminal_order[r_slot]
		var r_spec: Dictionary = WIRE_SPECS[spec_idx]
		var r_id: String = str(r_spec["id"])
		var r_col: Color = r_spec["col"] as Color
		var r_done: bool = connected_wires.has(r_id)
		var btn_r: Button = _right_buttons[r_slot]
		btn_r.disabled = r_done
		var r_name_vi: String = str(r_spec.get("name_vi", "ĐỎ"))
		btn_r.text = ("✓ ĐÃ NỐI: " if r_done else "CỰC TIẾP ĐIỆN: ") + r_name_vi
		UIThemeBuilder.style_button(btn_r, Color(0.36, 0.94, 0.58) if r_done else r_col, Color(0.10, 0.14, 0.19, 0.96), 12)


func _on_wire_canvas_draw() -> void:
	var w: float = _wire_canvas.size.x if _wire_canvas.size.x > 10.0 else 168.0
	var h: float = _wire_canvas.size.y if _wire_canvas.size.y > 10.0 else 184.0
	_wire_canvas.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.04, 0.05, 0.08, 1.0), true)
	_wire_canvas.draw_rect(Rect2(1.0, 1.0, w - 2.0, h - 2.0), Color(0.22, 0.28, 0.36, 0.85), false, 1.5)

	for i: int in range(WIRE_SPECS.size()):
		var spec: Dictionary = WIRE_SPECS[i]
		var wid: String = str(spec["id"])
		var col: Color = spec["col"] as Color
		var y_left: float = 24.0 + float(i) * 66.0
		_wire_canvas.draw_circle(Vector2(8.0, y_left), 5.0, col)

		if connected_wires.has(wid):
			var r_slot: int = int(connected_wires[wid])
			var y_right: float = 24.0 + float(r_slot) * 66.0
			var prev: Vector2 = Vector2(8.0, y_left)
			for s_i: int in range(1, 17):
				var t: float = float(s_i) / 16.0
				var p0: Vector2 = Vector2(8.0, y_left)
				var c1: Vector2 = Vector2(w * 0.42, y_left + 10.0)
				var c2: Vector2 = Vector2(w * 0.58, y_right - 10.0)
				var p3: Vector2 = Vector2(w - 8.0, y_right)
				var omt: float = 1.0 - t
				var pt: Vector2 = omt * omt * omt * p0 + 3.0 * omt * omt * t * c1 + 3.0 * omt * t * t * c2 + t * t * t * p3
				_wire_canvas.draw_line(prev, pt, Color(0.0, 0.0, 0.0, 0.7), 6.5, true)
				_wire_canvas.draw_line(prev, pt, col, 4.0, true)
				prev = pt
			_wire_canvas.draw_circle(Vector2(w - 8.0, y_right), 5.5, col)

	if _spark_timer > 0.0:
		for ray_i: int in range(8):
			var ang: float = float(ray_i) * (TAU / 8.0) + _spark_timer * 3.0
			var ray_dir: Vector2 = Vector2(cos(ang), sin(ang))
			_wire_canvas.draw_line(
				_spark_pos + ray_dir * 3.0,
				_spark_pos + ray_dir * (16.0 * _spark_timer),
				Color(1.0, 0.92, 0.36, _spark_timer),
				2.2
			)
