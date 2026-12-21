extends Control

## Procedural screen-center reticle, 4-tick combat hitmarker, and directional damage arc drawer.

var active_arcs: Array[Dictionary] = []
var last_hit_angle_rad: float = 0.0

var _hitmarker_timer: float = 0.0
var _hitmarker_duration: float = 0.18
var _hitmarker_headshot: bool = false
var _hitmarker_kill_ko: bool = false
var _hitmarker_blocked: bool = false

var _interact_focus_target: float = 0.0
var _interact_focus_blend: float = 0.0
var _interact_is_tech: bool = false
var _reticle_pulse_phase: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func trigger_hitmarker(is_headshot: bool = false, is_kill_or_ko: bool = false, was_blocked: bool = false) -> void:
	_hitmarker_headshot = is_headshot
	_hitmarker_kill_ko = is_kill_or_ko
	_hitmarker_blocked = was_blocked
	_hitmarker_duration = 0.28 if (is_headshot or is_kill_or_ko) else (0.22 if was_blocked else 0.18)
	_hitmarker_timer = _hitmarker_duration
	queue_redraw()


func push_directional_hit(hit_angle_rad: float, intensity: float = 0.85, has_direction: bool = true) -> void:
	last_hit_angle_rad = hit_angle_rad
	var dur: float = 0.95
	active_arcs.append({
		"angle": hit_angle_rad,
		"time_left": dur,
		"max_time": dur,
		"intensity": clampf(intensity, 0.35, 1.0),
		"has_dir": has_direction,
	})
	if active_arcs.size() > 6:
		active_arcs.pop_front()
	queue_redraw()


func has_active_directional_arc() -> bool:
	return active_arcs.size() > 0


func has_active_hitmarker() -> bool:
	return _hitmarker_timer > 0.0


func set_interactable_focus(is_focused: bool, is_tech_target: bool = false) -> void:
	var next_target: float = 1.0 if is_focused else 0.0
	if absf(next_target - _interact_focus_target) > 0.001 or (is_focused and _interact_is_tech != is_tech_target):
		_interact_focus_target = next_target
		if is_focused:
			_interact_is_tech = is_tech_target
		queue_redraw()


func get_interactable_focus_blend() -> float:
	return _interact_focus_blend


func _process(delta: float) -> void:
	var dirty: bool = false
	if _hitmarker_timer > 0.0:
		_hitmarker_timer = maxf(0.0, _hitmarker_timer - delta)
		dirty = true

	var prev_blend: float = _interact_focus_blend
	var step_t: float = clampf(1.0 - exp(-delta * 16.0), 0.0, 1.0)
	_interact_focus_blend = lerpf(_interact_focus_blend, _interact_focus_target, step_t)
	if absf(_interact_focus_blend - _interact_focus_target) < 0.004:
		_interact_focus_blend = _interact_focus_target
	if absf(_interact_focus_blend - prev_blend) > 0.0005:
		dirty = true
	if _interact_focus_blend > 0.01:
		_reticle_pulse_phase = fmod(_reticle_pulse_phase + delta * 4.2, TAU)
		dirty = true

	var i: int = active_arcs.size() - 1
	while i >= 0:
		var entry: Dictionary = active_arcs[i]
		var tl: float = float(entry["time_left"]) - delta
		if tl <= 0.0:
			active_arcs.remove_at(i)
		else:
			entry["time_left"] = tl
			active_arcs[i] = entry
		dirty = true
		i -= 1

	if dirty:
		queue_redraw()


func _draw() -> void:
	var center: Vector2 = size * 0.5
	if center.x <= 1.0 or center.y <= 1.0:
		center = Vector2(640.0, 360.0)

	# 1. Crisp Minimalist Center Crosshair Dot + High-Contrast Dynamic Interactable Reticle Ring Expansion (#334 #6)
	var focus_ease: float = 1.0 - pow(1.0 - clampf(_interact_focus_blend, 0.0, 1.0), 2.2)
	var accent_rgb: Color = Color(0.36, 0.90, 1.0, 1.0) if _interact_is_tech else Color(1.0, 0.86, 0.32, 1.0)
	if focus_ease > 0.01:
		var pulse_px: float = sin(_reticle_pulse_phase) * 0.42 * focus_ease
		var ring_r: float = lerpf(4.8, 10.8, focus_ease) + pulse_px
		draw_arc(center, ring_r, 0.0, TAU, 32, Color(0.01, 0.02, 0.05, 0.56 * focus_ease), 4.6, true)
		var arc_span: float = deg_to_rad(56.0)
		var shadow_span: float = deg_to_rad(60.0)
		for q_i: int in range(4):
			var mid_a: float = PI * 0.25 + float(q_i) * (PI * 0.5)
			draw_arc(
				center,
				ring_r,
				mid_a - shadow_span * 0.5,
				mid_a + shadow_span * 0.5,
				10,
				Color(0.0, 0.0, 0.0, 0.82 * focus_ease),
				4.4,
				true
			)
			draw_arc(
				center,
				ring_r,
				mid_a - arc_span * 0.5,
				mid_a + arc_span * 0.5,
				10,
				Color(accent_rgb.r, accent_rgb.g, accent_rgb.b, 0.96 * focus_ease),
				2.5,
				true
			)

	var dot_core_col: Color = Color(0.98, 0.99, 1.0, 0.95).lerp(accent_rgb, focus_ease * 0.60)
	draw_circle(center, lerpf(3.4, 4.1, focus_ease), Color(0.0, 0.0, 0.0, 0.76))
	draw_circle(center, lerpf(2.0, 2.35, focus_ease), dot_core_col)

	# 2. 4-Tick Combat Hitmarker
	if _hitmarker_timer > 0.0 and _hitmarker_duration > 0.001:
		var t_ratio: float = clampf(_hitmarker_timer / _hitmarker_duration, 0.0, 1.0)
		var alpha: float = pow(t_ratio, 0.65)
		var pop: float = (1.0 - t_ratio) * 2.5

		if _hitmarker_blocked:
			var blk_col: Color = Color(0.68, 0.78, 0.92, alpha)
			var r_blk: float = 11.0 + pop
			draw_arc(center, r_blk, -PI * 0.30, PI * 0.30, 10, blk_col, 2.4, true)
			draw_arc(center, r_blk, PI * 0.70, PI * 1.30, 10, blk_col, 2.4, true)
		else:
			var inner_gap: float = (6.5 if (_hitmarker_headshot or _hitmarker_kill_ko) else 5.5) + pop
			var outer_len: float = (17.5 if (_hitmarker_headshot or _hitmarker_kill_ko) else 13.0) + pop
			var width_px: float = 3.0 if (_hitmarker_headshot or _hitmarker_kill_ko) else 2.1
			var main_col: Color = Color(0.98, 0.98, 1.0, alpha)
			if _hitmarker_headshot:
				main_col = Color(1.0, 0.24, 0.22, alpha)
			elif _hitmarker_kill_ko:
				main_col = Color(1.0, 0.84, 0.26, alpha)

			for diag: Vector2 in [
				Vector2(0.7071, 0.7071),
				Vector2(-0.7071, 0.7071),
				Vector2(0.7071, -0.7071),
				Vector2(-0.7071, -0.7071),
			]:
				var p0: Vector2 = center + diag * inner_gap
				var p1: Vector2 = center + diag * outer_len
				draw_line(p0, p1, Color(0.0, 0.0, 0.0, alpha * 0.65), width_px + 1.8, true)
				draw_line(p0, p1, main_col, width_px, true)
				if _hitmarker_headshot or _hitmarker_kill_ko:
					var p2: Vector2 = center + diag * (inner_gap + 2.5)
					var p3: Vector2 = center + diag * (outer_len - 2.5)
					draw_line(p2, p3, Color(1.0, 0.92, 0.52, alpha * 0.9), 1.4, true)

	# 3. Directional Damage Indicator Arcs (`0` = front/up, `+PI/2` = right, `PI` = behind/down, `-PI/2` = left)
	for entry: Dictionary in active_arcs:
		var ratio: float = clampf(float(entry["time_left"]) / maxf(float(entry["max_time"]), 0.01), 0.0, 1.0)
		var inten: float = float(entry["intensity"])
		var a_val: float = pow(ratio, 0.75) * inten
		var radius: float = 92.0 + (1.0 - ratio) * 6.0

		if bool(entry["has_dir"]):
			var mid_ang: float = -PI * 0.5 + float(entry["angle"])
			var half_span: float = deg_to_rad(26.0)
			draw_arc(center, radius, mid_ang - half_span, mid_ang + half_span, 20, Color(0.35, 0.02, 0.04, a_val * 0.75), 9.0, true)
			draw_arc(center, radius, mid_ang - half_span, mid_ang + half_span, 20, Color(1.0, 0.16, 0.18, a_val), 5.5, true)
			draw_arc(center, radius - 1.0, mid_ang - half_span * 0.55, mid_ang + half_span * 0.55, 14, Color(1.0, 0.68, 0.58, a_val * 0.85), 2.2, true)

			# Outward directional chevron tip pointing directly toward the attacker
			var dir_v: Vector2 = Vector2(cos(mid_ang), sin(mid_ang))
			var tang_v: Vector2 = Vector2(-dir_v.y, dir_v.x)
			var tip_pt: Vector2 = center + dir_v * (radius + 13.0)
			var base_l: Vector2 = center + dir_v * (radius + 3.0) - tang_v * 8.0
			var base_r: Vector2 = center + dir_v * (radius + 3.0) + tang_v * 8.0
			var pts: PackedVector2Array = PackedVector2Array([tip_pt, base_r, base_l])
			draw_colored_polygon(pts, Color(1.0, 0.20, 0.22, a_val))
		else:
			draw_arc(center, radius, 0.0, TAU, 36, Color(1.0, 0.16, 0.18, a_val * 0.45), 4.0, true)
