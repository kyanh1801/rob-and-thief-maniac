extends Control

## Pure-2D Zero-SubViewport "Neon Bot" Recon Drone Overwatch Scanline & Telemetry HUD (`0` emojis, `0` Texture/Shader RIDs).
## Rendered ONLY while `is_drone_active == true`; `0.00 px^2` overlap with standard HUD panels at `1280x720`.

var is_drone_active: bool = false
var battery_ratio: float = 1.0
var battery_sec: float = 45.0
var signal_ratio: float = 1.0
var distance_m: float = 0.0
var max_range_m: float = 58.0
var chirp_ready: bool = true
var chirp_cooldown_sec: float = 0.0
var tagged_count: int = 0
var intel_card_text: String = ""
var routine_summary_text: String = ""
var spotted_warning: bool = false

var _scan_phase: float = 0.0
var _last_top_right_bottom_y: float = 122.0
var _vp_bound: Viewport = null
var _syncing_layout: bool = false

var _telemetry_card: PanelContainer = null
var _title_lbl: Label = null
var _battery_lbl: Label = null
var _battery_bar: ProgressBar = null
var _signal_lbl: Label = null
var _signal_bar: ProgressBar = null
var _tags_chirp_lbl: Label = null

var _intel_card: PanelContainer = null
var _intel_header_lbl: Label = null
var _intel_body_lbl: Label = null

var _controls_banner: PanelContainer = null
var _controls_lbl: Label = null

var _battery_style_bucket: int = -1
var _signal_style_bucket: int = -1
var _banner_warn_cached: int = -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_build_overlay_cards()
	_bind_viewport_resize()
	_sync_viewport_layout(_last_top_right_bottom_y)


func _exit_tree() -> void:
	if _vp_bound != null and is_instance_valid(_vp_bound):
		var cb: Callable = Callable(self, "_on_viewport_size_changed")
		if _vp_bound.size_changed.is_connected(cb):
			_vp_bound.size_changed.disconnect(cb)
	_vp_bound = null


func _notification(what: int) -> void:
	if _syncing_layout:
		return
	if what == NOTIFICATION_RESIZED or what == NOTIFICATION_VISIBILITY_CHANGED:
		if _telemetry_card != null:
			_sync_viewport_layout(_last_top_right_bottom_y)


func _bind_viewport_resize() -> void:
	if not is_inside_tree():
		return
	var vp: Viewport = get_viewport()
	if vp != null and vp != _vp_bound:
		_vp_bound = vp
		var cb: Callable = Callable(self, "_on_viewport_size_changed")
		if not vp.size_changed.is_connected(cb):
			vp.size_changed.connect(cb)


func _on_viewport_size_changed() -> void:
	_sync_viewport_layout(_last_top_right_bottom_y)


func _resolve_target_viewport_size() -> Vector2:
	var p: Node = get_parent()
	if p is Control:
		var psz: Vector2 = (p as Control).size
		if psz.x >= 320.0 and psz.y >= 240.0:
			return psz
	if is_inside_tree() and get_viewport() != null:
		var vrect: Vector2 = get_viewport().get_visible_rect().size
		if vrect.x >= 320.0 and vrect.y >= 240.0:
			return vrect
	return Vector2(1280.0, 720.0)


func _sync_viewport_layout(top_right_bottom_y: float = -1.0) -> void:
	if _syncing_layout:
		return
	_syncing_layout = true
	if top_right_bottom_y > 0.0:
		_last_top_right_bottom_y = top_right_bottom_y
	var vp_sz: Vector2 = _resolve_target_viewport_size()

	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2.ZERO
	size = vp_sz

	if _telemetry_card != null:
		_telemetry_card.set_anchors_preset(Control.PRESET_TOP_LEFT)
		var tel_sz: Vector2 = Vector2(332.0, 136.0)
		_telemetry_card.custom_minimum_size = tel_sz
		_telemetry_card.position = Vector2(16.0, 46.0)
		_telemetry_card.size = tel_sz

	if _intel_card != null:
		_intel_card.set_anchors_preset(Control.PRESET_TOP_LEFT)
		var intel_w: float = 352.0
		var intel_h: float = 156.0
		var intel_y: float = clampf(maxf(178.0, _last_top_right_bottom_y + 10.0), 132.0, maxf(vp_sz.y - intel_h - 90.0, 178.0))
		var intel_x: float = maxf(vp_sz.x - intel_w - 12.0, 364.0)
		_intel_card.custom_minimum_size = Vector2(intel_w, intel_h)
		_intel_card.position = Vector2(intel_x, intel_y)
		_intel_card.size = Vector2(intel_w, intel_h)

	if _controls_banner != null:
		_controls_banner.set_anchors_preset(Control.PRESET_TOP_LEFT)
		var ban_w: float = minf(620.0, maxf(vp_sz.x - 40.0, 360.0))
		var ban_h: float = 36.0
		var ban_x: float = roundf((vp_sz.x - ban_w) * 0.5)
		var ban_y: float = maxf(vp_sz.y - ban_h - 16.0, 340.0)
		_controls_banner.custom_minimum_size = Vector2(ban_w, ban_h)
		_controls_banner.position = Vector2(ban_x, ban_y)
		_controls_banner.size = Vector2(ban_w, ban_h)
	_syncing_layout = false


func _build_overlay_cards() -> void:
	# 1. Top-Left Drone Telemetry Card (`x = 16..348, y = 46..182` -> 10px below FpsOverlayCard, 122px left of WantedCard)
	_telemetry_card = PanelContainer.new()
	_telemetry_card.name = "DroneTelemetryCard"
	_telemetry_card.custom_minimum_size = Vector2(332.0, 136.0)
	_telemetry_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIThemeBuilder.style_panel(_telemetry_card, Color(0.02, 0.07, 0.10, 0.88), Color(0.24, 0.94, 0.84, 0.90), 2, 7, 8)
	add_child(_telemetry_card)

	var t_vbox: VBoxContainer = VBoxContainer.new()
	t_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t_vbox.add_theme_constant_override("separation", 4)
	_telemetry_card.add_child(t_vbox)

	_title_lbl = Label.new()
	_title_lbl.text = "NEON-BOT RECON // TRINH SÁT TRÊN KHÔNG"
	_title_lbl.add_theme_font_size_override("font_size", 12)
	_title_lbl.add_theme_color_override("font_color", Color(0.30, 0.98, 0.86))
	t_vbox.add_child(_title_lbl)

	var bat_row: HBoxContainer = HBoxContainer.new()
	bat_row.add_theme_constant_override("separation", 6)
	_battery_lbl = Label.new()
	_battery_lbl.custom_minimum_size = Vector2(142.0, 0.0)
	_battery_lbl.add_theme_font_size_override("font_size", 11)
	_battery_lbl.text = "PIN DRONE: 100% (45s)"
	bat_row.add_child(_battery_lbl)

	_battery_bar = ProgressBar.new()
	_battery_bar.custom_minimum_size = Vector2(0.0, 10.0)
	_battery_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_battery_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_battery_bar.max_value = 100.0
	_battery_bar.value = 100.0
	_battery_bar.show_percentage = false
	_battery_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIThemeBuilder.style_progress_bar(_battery_bar, UIThemeBuilder.ACCENT_GREEN)
	bat_row.add_child(_battery_bar)
	t_vbox.add_child(bat_row)

	var sig_row: HBoxContainer = HBoxContainer.new()
	sig_row.add_theme_constant_override("separation", 6)
	_signal_lbl = Label.new()
	_signal_lbl.custom_minimum_size = Vector2(142.0, 0.0)
	_signal_lbl.add_theme_font_size_override("font_size", 11)
	_signal_lbl.text = "SÓNG RF: 100% (0/58m)"
	sig_row.add_child(_signal_lbl)

	_signal_bar = ProgressBar.new()
	_signal_bar.custom_minimum_size = Vector2(0.0, 10.0)
	_signal_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_signal_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_signal_bar.max_value = 100.0
	_signal_bar.value = 100.0
	_signal_bar.show_percentage = false
	_signal_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIThemeBuilder.style_progress_bar(_signal_bar, UIThemeBuilder.ACCENT_CYAN)
	sig_row.add_child(_signal_bar)
	t_vbox.add_child(sig_row)

	_tags_chirp_lbl = Label.new()
	_tags_chirp_lbl.add_theme_font_size_override("font_size", 11)
	_tags_chirp_lbl.add_theme_color_override("font_color", Color(0.84, 0.94, 1.0))
	_tags_chirp_lbl.text = "ĐÃ QUÉT: 0 MỤC TIÊU  |  [R] MỒI ÂM: SẴN SÀNG"
	t_vbox.add_child(_tags_chirp_lbl)

	# 2. Mid-Right Routine & Security Intel Dossier Card (`x = 916..1268, y = 178..334` -> clear of TopRightCard & ChatCard)
	_intel_card = PanelContainer.new()
	_intel_card.name = "DroneIntelCard"
	_intel_card.custom_minimum_size = Vector2(352.0, 156.0)
	_intel_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIThemeBuilder.style_panel(_intel_card, Color(0.03, 0.08, 0.12, 0.88), Color(0.26, 0.94, 0.70, 0.88), 1, 7, 8)
	add_child(_intel_card)

	var i_vbox: VBoxContainer = VBoxContainer.new()
	i_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	i_vbox.add_theme_constant_override("separation", 4)
	_intel_card.add_child(i_vbox)

	_intel_header_lbl = Label.new()
	_intel_header_lbl.text = "HỒ SƠ LỊCH TRÌNH & AN NINH MỤC TIÊU"
	_intel_header_lbl.add_theme_font_size_override("font_size", 11)
	_intel_header_lbl.add_theme_color_override("font_color", Color(0.32, 0.98, 0.74))
	i_vbox.add_child(_intel_header_lbl)

	_intel_body_lbl = Label.new()
	_intel_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_intel_body_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_intel_body_lbl.clip_text = true
	_intel_body_lbl.add_theme_font_size_override("font_size", 11)
	_intel_body_lbl.add_theme_color_override("font_color", Color(0.86, 0.93, 0.98))
	_intel_body_lbl.text = "Bay qua cửa sổ để quét lịch trình chủ nhà, vị trí chìa khóa phụ, màu dây báo động & đồ [BLACKBAY]."
	i_vbox.add_child(_intel_body_lbl)

	# 3. Bottom-Center Drone Flight Controls / Spotted Alert Strip (`x = 330..950, y = 668..704` while on-foot Hotbar/Vitals hide)
	_controls_banner = PanelContainer.new()
	_controls_banner.name = "DroneControlsBanner"
	_controls_banner.custom_minimum_size = Vector2(620.0, 36.0)
	_controls_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIThemeBuilder.style_panel(_controls_banner, Color(0.03, 0.08, 0.12, 0.86), Color(0.32, 0.90, 0.98, 0.85), 1, 6, 5)
	add_child(_controls_banner)

	_controls_lbl = Label.new()
	_controls_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_controls_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_controls_lbl.clip_text = true
	_controls_lbl.add_theme_font_size_override("font_size", 11)
	_controls_lbl.add_theme_color_override("font_color", Color(0.88, 0.96, 1.0))
	_controls_banner.add_child(_controls_lbl)


func _resolve_live_key_tag(action_name: String, fallback_key: String) -> String:
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager") if (is_inside_tree() and get_tree() != null) else null
	if sm != null and sm.has_method("get_action_key_label"):
		var lbl_s: String = str(sm.call("get_action_key_label", action_name)).strip_edges().trim_prefix("[").trim_suffix("]")
		if not lbl_s.is_empty() and lbl_s != "?":
			return lbl_s
	if InputMap.has_action(action_name):
		for ev: InputEvent in InputMap.action_get_events(action_name):
			if ev is InputEventKey:
				var kev: InputEventKey = ev as InputEventKey
				var kc: Key = kev.physical_keycode if kev.physical_keycode != KEY_NONE else kev.keycode
				if kc != KEY_NONE:
					var ks: String = OS.get_keycode_string(kc).strip_edges().to_upper()
					if not ks.is_empty():
						return ks
	return fallback_key


func _resolve_live_move_tag() -> String:
	var kw: String = _resolve_live_key_tag("move_forward", "W")
	var ka: String = _resolve_live_key_tag("move_left", "A")
	var ks: String = _resolve_live_key_tag("move_back", "S")
	var kd: String = _resolve_live_key_tag("move_right", "D")
	if kw == "W" and ka == "A" and ks == "S" and kd == "D":
		return "WASD"
	return "%s/%s/%s/%s" % [kw, ka, ks, kd]


func apply_drone_state(
	state: Dictionary,
	move_tag: String = "",
	chirp_tag: String = "",
	up_tag: String = "",
	down_tag: String = "",
	recall_tag: String = "",
	top_right_bottom_y: float = -1.0
) -> void:
	var next_active: bool = bool(state.get("active", state.get("is_active", false)))
	if not next_active:
		if is_drone_active or visible:
			is_drone_active = false
			visible = false
		return

	_bind_viewport_resize()
	_sync_viewport_layout(top_right_bottom_y)
	is_drone_active = true
	if not visible:
		visible = true
		_sync_viewport_layout(top_right_bottom_y)

	var eff_move: String = move_tag if not move_tag.is_empty() else _resolve_live_move_tag()
	var eff_chirp: String = chirp_tag if not chirp_tag.is_empty() else _resolve_live_key_tag("reload", "R")
	var eff_up: String = up_tag if not up_tag.is_empty() else _resolve_live_key_tag("jump", "SPACE")
	var eff_down: String = down_tag if not down_tag.is_empty() else _resolve_live_key_tag("crouch", "CTRL")
	var eff_recall: String = recall_tag if not recall_tag.is_empty() else _resolve_live_key_tag("interact", "E")

	battery_ratio = clampf(float(state.get("battery_ratio", 1.0)), 0.0, 1.0)
	battery_sec = maxf(0.0, float(state.get("battery_sec", battery_ratio * 45.0)))
	max_range_m = maxf(1.0, float(state.get("max_range_m", 58.0)))
	distance_m = clampf(float(state.get("distance_m", (1.0 - float(state.get("signal_ratio", 1.0))) * max_range_m)), 0.0, max_range_m * 1.25)
	if state.has("signal_ratio"):
		signal_ratio = clampf(float(state["signal_ratio"]), 0.0, 1.0)
	else:
		signal_ratio = clampf(1.0 - (distance_m / max_range_m), 0.0, 1.0)

	chirp_cooldown_sec = maxf(0.0, float(state.get("chirp_cooldown_sec", state.get("chirp_cooldown", 0.0))))
	chirp_ready = bool(state.get("chirp_ready", chirp_cooldown_sec <= 0.05))
	tagged_count = maxi(0, int(state.get("tagged_count", 0)))
	spotted_warning = bool(state.get("spotted_warning", state.get("is_spotted", false)))

	var raw_intel: String = str(state.get("intel_card_text", "")).strip_edges()
	var raw_routine: String = str(state.get("latest_routine_summary", state.get("routine_summary", ""))).strip_edges()
	routine_summary_text = raw_routine
	var combined_intel: String = ""
	if not raw_intel.is_empty() and not raw_routine.is_empty():
		if raw_intel.contains(raw_routine):
			combined_intel = raw_intel
		elif raw_routine.contains(raw_intel):
			combined_intel = raw_routine
		else:
			combined_intel = "%s\n%s" % [raw_intel, raw_routine]
	elif not raw_routine.is_empty():
		combined_intel = raw_routine
	else:
		combined_intel = raw_intel

	intel_card_text = (
		combined_intel
		if not combined_intel.is_empty()
		else "Bay sát cửa sổ để quét lịch trình chủ nhà, vị trí chìa phụ, màu dây báo động & hàng [BLACKBAY]."
	)

	var bat_pct: int = clampi(roundi(battery_ratio * 100.0), 0, 100)
	var sig_pct: int = clampi(roundi(signal_ratio * 100.0), 0, 100)
	_battery_lbl.text = "PIN DRONE: %d%% (%.0fs)" % [bat_pct, battery_sec]
	_battery_bar.value = float(bat_pct)
	var bat_b: int = 0 if bat_pct <= 22 else (1 if bat_pct <= 50 else 2)
	if bat_b != _battery_style_bucket:
		_battery_style_bucket = bat_b
		var bc: Color = UIThemeBuilder.ACCENT_RED if bat_b == 0 else (UIThemeBuilder.ACCENT_GOLD if bat_b == 1 else UIThemeBuilder.ACCENT_GREEN)
		UIThemeBuilder.style_progress_bar(_battery_bar, bc)

	_signal_lbl.text = "SÓNG RF: %d%% (%.0f/%.0fm)" % [sig_pct, distance_m, max_range_m]
	_signal_bar.value = float(sig_pct)
	var sig_b: int = 0 if sig_pct <= 25 else (1 if sig_pct <= 55 else 2)
	if sig_b != _signal_style_bucket:
		_signal_style_bucket = sig_b
		var sc: Color = UIThemeBuilder.ACCENT_RED if sig_b == 0 else (UIThemeBuilder.ACCENT_GOLD if sig_b == 1 else UIThemeBuilder.ACCENT_CYAN)
		UIThemeBuilder.style_progress_bar(_signal_bar, sc)

	var chirp_txt: String = "SẴN SÀNG" if chirp_ready else ("HỒI %.1fs" % chirp_cooldown_sec)
	_tags_chirp_lbl.text = "ĐÃ QUÉT: %d MỤC TIÊU  |  [%s] MỒI ÂM: %s" % [tagged_count, eff_chirp, chirp_txt]
	_intel_body_lbl.text = intel_card_text

	var warn_mode: int = 2 if spotted_warning else (1 if (signal_ratio <= 0.25 or battery_ratio <= 0.20) else 0)
	if warn_mode != _banner_warn_cached:
		_banner_warn_cached = warn_mode
		if warn_mode == 2:
			UIThemeBuilder.style_panel(_controls_banner, Color(0.26, 0.04, 0.06, 0.94), UIThemeBuilder.ACCENT_RED, 2, 6, 5)
			_controls_lbl.add_theme_color_override("font_color", Color(1.0, 0.40, 0.40))
		elif warn_mode == 1:
			UIThemeBuilder.style_panel(_controls_banner, Color(0.22, 0.14, 0.04, 0.92), UIThemeBuilder.ACCENT_GOLD, 2, 6, 5)
			_controls_lbl.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GOLD)
		else:
			UIThemeBuilder.style_panel(_controls_banner, Color(0.03, 0.08, 0.12, 0.86), Color(0.32, 0.90, 0.98, 0.85), 1, 6, 5)
			_controls_lbl.add_theme_color_override("font_color", Color(0.88, 0.96, 1.0))

	if warn_mode == 2:
		_controls_lbl.text = "CẢNH BÁO: NPC PHÁT HIỆN DRONE (< 3.8M)! [%s] BAY LÊN CAO HOẶC [%s/ESC] THU HỒI!" % [eff_up, eff_recall]
	elif warn_mode == 1:
		_controls_lbl.text = "CẢNH BÁO SÓNG / PIN DRONE YẾU!  |  [%s] Mồi Âm (14m)  |  [%s/ESC] Thu Hồi" % [eff_chirp, eff_recall]
	else:
		_controls_lbl.text = "[%s] Bay  |  [%s/%s] Độ cao  |  [%s] Mồi Âm (14m)  |  [%s/ESC] Thu Hồi" % [
			eff_move,
			eff_up,
			eff_down,
			eff_chirp,
			eff_recall,
		]

	queue_redraw()


func get_drone_overlay_rects() -> Dictionary:
	return {
		"root": get_global_rect(),
		"telemetry": _telemetry_card.get_global_rect() if _telemetry_card != null else Rect2(),
		"intel": _intel_card.get_global_rect() if _intel_card != null else Rect2(),
		"controls": _controls_banner.get_global_rect() if _controls_banner != null else Rect2(),
	}


func _process(delta: float) -> void:
	if not visible or not is_drone_active:
		return
	var target_vp_sz: Vector2 = _resolve_target_viewport_size()
	if not size.is_equal_approx(target_vp_sz):
		_sync_viewport_layout(_last_top_right_bottom_y)
	_scan_phase = fmod(_scan_phase + delta * 36.0, 18.0)
	queue_redraw()


func _draw() -> void:
	if not is_drone_active:
		return
	var vp_sz: Vector2 = size
	if vp_sz.x < 100.0 or vp_sz.y < 100.0:
		vp_sz = _resolve_target_viewport_size()
	var center: Vector2 = vp_sz * 0.5

	# 1. Subtle peripheral night-vision scanlines (0 SubViewport, pure 2D vector lines)
	var scan_col: Color = Color(0.18, 0.88, 0.78, 0.035) if not spotted_warning else Color(1.0, 0.24, 0.26, 0.055)
	var y_line: float = _scan_phase
	while y_line < vp_sz.y:
		draw_line(Vector2(0.0, y_line), Vector2(vp_sz.x, y_line), scan_col, 1.0)
		y_line += 18.0

	# 2. Corner drone visor brackets
	var frame_col: Color = Color(1.0, 0.28, 0.30, 0.86) if spotted_warning else Color(0.26, 0.96, 0.84, 0.72)
	var m_pad: float = 10.0
	var arm: float = 28.0
	var corners: Array[Vector2] = [
		Vector2(m_pad, m_pad),
		Vector2(vp_sz.x - m_pad, m_pad),
		Vector2(m_pad, vp_sz.y - m_pad),
		Vector2(vp_sz.x - m_pad, vp_sz.y - m_pad),
	]
	for idx: int in range(4):
		var cp: Vector2 = corners[idx]
		var sx: float = 1.0 if (idx % 2 == 0) else -1.0
		var sy: float = 1.0 if (idx < 2) else -1.0
		draw_line(cp, cp + Vector2(sx * arm, 0.0), frame_col, 2.2)
		draw_line(cp, cp + Vector2(0.0, sy * arm), frame_col, 2.2)

	# 3. Center Gimbal Rangefinder Reticle
	var ret_col: Color = Color(1.0, 0.30, 0.30, 0.92) if spotted_warning else Color(0.32, 0.98, 0.86, 0.88)
	draw_arc(center, 34.0, -PI * 0.22, PI * 0.22, 12, ret_col, 1.8, true)
	draw_arc(center, 34.0, PI * 0.78, PI * 1.22, 12, ret_col, 1.8, true)
	for ortho: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		draw_line(center + ortho * 9.0, center + ortho * 19.0, Color(0.0, 0.0, 0.0, 0.75), 3.0, true)
		draw_line(center + ortho * 9.0, center + ortho * 19.0, ret_col, 1.5, true)
	draw_circle(center, 2.2, ret_col)
