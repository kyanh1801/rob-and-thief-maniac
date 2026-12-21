extends Control

## Procedural screen-center Dynamic Combat Reticle, 5-Tier Combat Hitmarker X,
## Heavy Swing Charge Arc, Shove Cooldown Tick, 3-Hit Combo Pips, ADS Tighten,
## and Directional Damage Arc Drawer.
## Pure 2D vector drawing (`0` Texture/Shader/StyleBox allocations -> `0` leaked D3D12 RIDs, `0.00 px^2` HUD card overlap).

const HIT_TIER_BODY: String = "body"
const HIT_TIER_HEADSHOT: String = "headshot"
const HIT_TIER_BACKSTAB: String = "backstab"
const HIT_TIER_SHOVE: String = "shove"
const HIT_TIER_ARMOR: String = "armor_deflect"

const _DIAG_DIRS: Array[Vector2] = [
	Vector2(0.70710678, 0.70710678),
	Vector2(-0.70710678, 0.70710678),
	Vector2(0.70710678, -0.70710678),
	Vector2(-0.70710678, -0.70710678),
]

var active_arcs: Array[Dictionary] = []
var last_hit_angle_rad: float = 0.0

var _hitmarker_timer: float = 0.0
var _hitmarker_duration: float = 0.18
var _hitmarker_tier: String = ""
var _last_hitmarker_tier: String = ""
var _hitmarker_headshot: bool = false
var _hitmarker_kill_ko: bool = false
var _hitmarker_blocked: bool = false

var _interact_focus_target: float = 0.0
var _interact_focus_blend: float = 0.0
var _interact_is_tech: bool = false
var _reticle_pulse_phase: float = 0.0

# Season 5 Dynamic Combat Reticle Targets & Smoothed Blends
var _in_melee_range_target: float = 0.0
var _melee_range_blend: float = 0.0
var _backstab_target: float = 0.0
var _backstab_blend: float = 0.0
var _head_aim_target: float = 0.0
var _head_aim_blend: float = 0.0
var _ads_target: float = 0.0
var _ads_blend: float = 0.0
var _heavy_charge_target: float = 0.0
var _heavy_charge_blend: float = 0.0
var _heavy_ready_flag: bool = false
var _low_stamina_heavy: bool = false
var _shove_cd_target: float = 0.0
var _shove_cd_blend: float = 0.0
var _combo_step: int = 0
var _last_nonzero_combo_step: int = 0
var _combo_vis_blend: float = 0.0
var _combo_pulse_timer: float = 0.0
var _charge_ready_phase: float = 0.0
var _is_melee_equipped: bool = true
var _is_ranged_equipped: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


static func normalize_hitmarker_tier(raw_tier: String) -> String:
	var low: String = raw_tier.strip_edges().to_lower()
	if low.contains("armor") or low.contains("block") or low.contains("deflect") or low == "shield":
		return HIT_TIER_ARMOR
	if low.contains("shove") or low.contains("stagger") or low.contains("tackle") or low.contains("trip") or low.contains("interrupt"):
		return HIT_TIER_SHOVE
	if low.contains("backstab") or low.contains("ambush") or low == "ko" or low.contains("_ko") or low.contains("kill") or low == "crimson":
		return HIT_TIER_BACKSTAB
	if low.contains("head") or low.contains("crit") or low == "gold":
		return HIT_TIER_HEADSHOT
	return HIT_TIER_BODY


func trigger_tiered_hitmarker(
	tier_name: String,
	is_headshot: bool = false,
	is_kill_or_ko: bool = false,
	was_blocked: bool = false
) -> void:
	var low: String = tier_name.strip_edges().to_lower()
	var norm: String = normalize_hitmarker_tier(tier_name)
	if was_blocked:
		norm = HIT_TIER_ARMOR
	elif is_headshot and not low.contains("backstab") and not low.contains("ambush") and not low.contains("shove"):
		norm = HIT_TIER_HEADSHOT
	_apply_hitmarker_tier(
		norm,
		is_headshot or (norm == HIT_TIER_HEADSHOT),
		is_kill_or_ko or (norm == HIT_TIER_BACKSTAB),
		was_blocked or (norm == HIT_TIER_ARMOR)
	)


func trigger_hitmarker(
	is_headshot: Variant = false,
	is_kill_or_ko: bool = false,
	was_blocked: bool = false,
	is_backstab_or_tier: Variant = false,
	is_shove: bool = false,
	tier_override: String = ""
) -> void:
	if typeof(is_headshot) == TYPE_STRING:
		trigger_tiered_hitmarker(String(is_headshot), false, is_kill_or_ko, was_blocked)
		return
	if typeof(is_headshot) == TYPE_DICTIONARY:
		var d: Dictionary = is_headshot as Dictionary
		var d_head: bool = bool(d.get("is_headshot", d.get("is_head", false)))
		var d_ko: bool = bool(d.get("is_kill_or_ko", d.get("knocked_out", d.get("eliminated", false))))
		var d_blk: bool = bool(d.get("was_blocked", d.get("blocked_by_armor", false)))
		var d_bs: bool = bool(d.get("is_backstab", d.get("backstab", false)))
		var d_shv: bool = bool(d.get("is_shove", d.get("shove", false)))
		if d.has("tier") and not String(d["tier"]).is_empty():
			trigger_tiered_hitmarker(String(d["tier"]), d_head, d_ko, d_blk)
			return
		trigger_hitmarker(d_head, d_ko, d_blk, d_bs, d_shv)
		return

	var head_b: bool = bool(is_headshot)
	if not tier_override.is_empty():
		trigger_tiered_hitmarker(tier_override, head_b, is_kill_or_ko, was_blocked)
		return
	if typeof(is_backstab_or_tier) == TYPE_STRING and not String(is_backstab_or_tier).is_empty():
		trigger_tiered_hitmarker(String(is_backstab_or_tier), head_b, is_kill_or_ko, was_blocked)
		return

	var backstab_b: bool = bool(is_backstab_or_tier) if typeof(is_backstab_or_tier) == TYPE_BOOL else false
	var resolved_tier: String = HIT_TIER_BODY
	if was_blocked:
		resolved_tier = HIT_TIER_ARMOR
	elif is_shove:
		resolved_tier = HIT_TIER_SHOVE
	elif backstab_b:
		resolved_tier = HIT_TIER_BACKSTAB
	elif head_b:
		resolved_tier = HIT_TIER_HEADSHOT
	elif is_kill_or_ko:
		resolved_tier = HIT_TIER_BACKSTAB

	_apply_hitmarker_tier(resolved_tier, head_b, is_kill_or_ko or backstab_b, was_blocked)


func _apply_hitmarker_tier(tier: String, head_flag: bool, ko_flag: bool, blocked_flag: bool) -> void:
	_hitmarker_tier = tier
	_last_hitmarker_tier = tier
	_hitmarker_headshot = head_flag
	_hitmarker_kill_ko = ko_flag
	_hitmarker_blocked = blocked_flag
	match tier:
		HIT_TIER_BACKSTAB:
			_hitmarker_duration = 0.32
		HIT_TIER_HEADSHOT:
			_hitmarker_duration = 0.28
		HIT_TIER_SHOVE:
			_hitmarker_duration = 0.25
		HIT_TIER_ARMOR:
			_hitmarker_duration = 0.23
		_:
			_hitmarker_duration = 0.18
	_hitmarker_timer = _hitmarker_duration
	queue_redraw()


func get_active_hitmarker_tier() -> String:
	return _hitmarker_tier if _hitmarker_timer > 0.0 else ""


func get_last_hitmarker_tier() -> String:
	return _last_hitmarker_tier


func get_hitmarker_color(for_tier: String = "") -> Color:
	var t: String = normalize_hitmarker_tier(for_tier) if not for_tier.is_empty() else (_last_hitmarker_tier if not _last_hitmarker_tier.is_empty() else HIT_TIER_BODY)
	match t:
		HIT_TIER_HEADSHOT:
			return Color(1.0, 0.86, 0.24, 1.0)
		HIT_TIER_BACKSTAB:
			return Color(1.0, 0.20, 0.24, 1.0)
		HIT_TIER_SHOVE:
			return Color(1.0, 0.56, 0.14, 1.0)
		HIT_TIER_ARMOR:
			return Color(0.28, 0.88, 1.0, 1.0)
		_:
			return Color(0.98, 0.99, 1.0, 1.0)


func set_combat_reticle_state(state: Dictionary) -> void:
	if state.is_empty():
		reset_combat_reticle_state()
		return

	var melee_eq: bool = bool(state.get("is_melee_equipped", not bool(state.get("is_ranged_equipped", false))))
	var ranged_eq: bool = bool(state.get("is_ranged_equipped", not melee_eq and state.has("is_melee_equipped")))
	var in_range: bool = bool(state.get("in_melee_range", state.get("target_in_range", state.get("melee_in_range", false))))
	var is_head: bool = bool(state.get("target_is_head", state.get("is_head_aim", false)))
	var is_bs: bool = bool(state.get("target_is_backstab", state.get("is_backstab_ready", state.get("can_backstab", false))))
	var charge_r: float = clampf(float(state.get("heavy_charge_ratio", state.get("charge_ratio", 0.0))), 0.0, 1.0)
	var low_stam: bool = bool(state.get("low_stamina_for_heavy", false))
	if not low_stam and state.has("can_heavy_swing") and not bool(state["can_heavy_swing"]):
		low_stam = true
	if not low_stam and (state.has("stamina") or state.has("current_stamina")):
		var st_v: float = float(state.get("current_stamina", state.get("stamina", 100.0)))
		var cost_v: float = float(state.get("heavy_stamina_cost", 18.0))
		if st_v + 0.01 < cost_v:
			low_stam = true

	var heavy_ready: bool = false
	if low_stam:
		charge_r = minf(charge_r, 0.62)
		heavy_ready = false
	elif state.has("is_heavy_ready"):
		heavy_ready = bool(state["is_heavy_ready"])
		if heavy_ready:
			charge_r = 1.0
		else:
			charge_r = minf(charge_r, 0.96)
	else:
		heavy_ready = charge_r >= 0.98

	var shove_r: float = clampf(float(state.get("shove_cooldown_ratio", 0.0)), 0.0, 1.0)
	var next_combo: int = clampi(int(state.get("combo_step", state.get("melee_combo_step", 0))), 0, 3)
	var ads_val: float = 0.0
	if state.has("ads_blend"):
		ads_val = clampf(float(state["ads_blend"]), 0.0, 1.0)
	elif bool(state.get("is_ads", false)):
		ads_val = 1.0

	var next_range_t: float = 1.0 if (in_range and melee_eq) else 0.0
	var next_bs_t: float = 1.0 if (in_range and melee_eq and is_bs) else 0.0
	var next_head_t: float = 1.0 if (in_range and is_head) else 0.0

	var changed: bool = (
		_is_melee_equipped != melee_eq
		or _is_ranged_equipped != ranged_eq
		or _heavy_ready_flag != heavy_ready
		or _low_stamina_heavy != low_stam
		or absf(_in_melee_range_target - next_range_t) > 0.001
		or absf(_backstab_target - next_bs_t) > 0.001
		or absf(_head_aim_target - next_head_t) > 0.001
		or absf(_heavy_charge_target - charge_r) > 0.001
		or absf(_shove_cd_target - shove_r) > 0.001
		or absf(_ads_target - ads_val) > 0.001
		or _combo_step != next_combo
	)
	_is_melee_equipped = melee_eq
	_is_ranged_equipped = ranged_eq
	_heavy_ready_flag = heavy_ready
	_low_stamina_heavy = low_stam
	_in_melee_range_target = next_range_t
	_backstab_target = next_bs_t
	_head_aim_target = next_head_t
	_heavy_charge_target = charge_r
	_shove_cd_target = shove_r
	_ads_target = ads_val
	if next_combo != _combo_step:
		if next_combo > 0:
			_last_nonzero_combo_step = next_combo
			_combo_pulse_timer = 0.28
		_combo_step = next_combo
	if changed:
		queue_redraw()


func reset_combat_reticle_state() -> void:
	if (
		_in_melee_range_target > 0.0
		or _backstab_target > 0.0
		or _head_aim_target > 0.0
		or _heavy_charge_target > 0.0
		or _heavy_ready_flag
		or _low_stamina_heavy
		or _shove_cd_target > 0.0
		or _ads_target > 0.0
		or _combo_step != 0
		or _is_ranged_equipped
	):
		_in_melee_range_target = 0.0
		_backstab_target = 0.0
		_head_aim_target = 0.0
		_heavy_charge_target = 0.0
		_heavy_ready_flag = false
		_low_stamina_heavy = false
		_shove_cd_target = 0.0
		_ads_target = 0.0
		_combo_step = 0
		_is_ranged_equipped = false
		queue_redraw()


func is_heavy_halo_active() -> bool:
	return _heavy_ready_flag and (not _low_stamina_heavy) and (_heavy_charge_blend >= 0.98)


func is_headshot_kill_marker_active() -> bool:
	return _hitmarker_timer > 0.0 and _hitmarker_tier == HIT_TIER_HEADSHOT and _hitmarker_kill_ko


func get_combat_reticle_state() -> Dictionary:
	return {
		"in_melee_range": _in_melee_range_target > 0.5,
		"melee_range_blend": _melee_range_blend,
		"target_is_backstab": _backstab_target > 0.5,
		"backstab_blend": _backstab_blend,
		"target_is_head": _head_aim_target > 0.5,
		"head_aim_blend": _head_aim_blend,
		"heavy_charge_ratio": _heavy_charge_blend,
		"is_heavy_ready": is_heavy_halo_active(),
		"low_stamina_for_heavy": _low_stamina_heavy,
		"shove_cooldown_ratio": _shove_cd_blend,
		"combo_step": _combo_step,
		"last_nonzero_combo_step": _last_nonzero_combo_step,
		"is_ads": _ads_target > 0.5,
		"ads_blend": _ads_blend,
		"is_melee_equipped": _is_melee_equipped,
		"is_ranged_equipped": _is_ranged_equipped,
		"active_hitmarker_tier": get_active_hitmarker_tier(),
		"last_hitmarker_tier": _last_hitmarker_tier,
	}


func get_melee_range_blend() -> float:
	return _melee_range_blend


func get_ads_blend() -> float:
	return _ads_blend


func get_heavy_charge_blend() -> float:
	return _heavy_charge_blend


func get_shove_cooldown_blend() -> float:
	return _shove_cd_blend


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


static func _step_smooth(cur: float, target: float, speed: float, delta: float) -> float:
	if absf(cur - target) <= 0.003:
		return target
	var t: float = clampf(1.0 - exp(-delta * speed), 0.0, 1.0)
	var next_v: float = lerpf(cur, target, t)
	return target if absf(next_v - target) <= 0.003 else next_v


func _process(delta: float) -> void:
	var dirty: bool = false
	if _hitmarker_timer > 0.0:
		_hitmarker_timer = maxf(0.0, _hitmarker_timer - delta)
		if _hitmarker_timer <= 0.0:
			_hitmarker_tier = ""
		dirty = true

	var next_focus: float = _step_smooth(_interact_focus_blend, _interact_focus_target, 16.0, delta)
	if absf(next_focus - _interact_focus_blend) > 0.0004:
		_interact_focus_blend = next_focus
		dirty = true
	if _interact_focus_blend > 0.01:
		_reticle_pulse_phase = fmod(_reticle_pulse_phase + delta * 4.2, TAU)
		dirty = true

	var next_range: float = _step_smooth(_melee_range_blend, _in_melee_range_target, 18.0, delta)
	if absf(next_range - _melee_range_blend) > 0.0004:
		_melee_range_blend = next_range
		dirty = true

	var next_bs: float = _step_smooth(_backstab_blend, _backstab_target, 20.0, delta)
	if absf(next_bs - _backstab_blend) > 0.0004:
		_backstab_blend = next_bs
		dirty = true

	var next_head: float = _step_smooth(_head_aim_blend, _head_aim_target, 18.0, delta)
	if absf(next_head - _head_aim_blend) > 0.0004:
		_head_aim_blend = next_head
		dirty = true

	var next_ads: float = _step_smooth(_ads_blend, _ads_target, 20.0, delta)
	if absf(next_ads - _ads_blend) > 0.0004:
		_ads_blend = next_ads
		dirty = true

	var next_charge: float = _step_smooth(_heavy_charge_blend, _heavy_charge_target, 28.0, delta)
	if absf(next_charge - _heavy_charge_blend) > 0.0004:
		_heavy_charge_blend = next_charge
		dirty = true
	if _heavy_charge_blend >= 0.96 or _melee_range_blend > 0.01:
		_charge_ready_phase = fmod(_charge_ready_phase + delta * 7.5, TAU)
		dirty = true

	var next_shove: float = _step_smooth(_shove_cd_blend, _shove_cd_target, 26.0, delta)
	if absf(next_shove - _shove_cd_blend) > 0.0004:
		_shove_cd_blend = next_shove
		dirty = true

	var combo_target: float = 1.0 if _combo_step > 0 else 0.0
	var combo_speed: float = 18.0 if combo_target > 0.5 else 6.5
	var next_combo_vis: float = _step_smooth(_combo_vis_blend, combo_target, combo_speed, delta)
	if absf(next_combo_vis - _combo_vis_blend) > 0.0004:
		_combo_vis_blend = next_combo_vis
		dirty = true
	if _combo_pulse_timer > 0.0:
		_combo_pulse_timer = maxf(0.0, _combo_pulse_timer - delta)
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

	# 1. High-Contrast Dynamic Interactable 4-Quadrant Reticle Ring (#334 #6)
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

	# 2. Ranged Crosshair & Smooth ADS Reticle Tighten
	if _is_ranged_equipped or _ads_blend > 0.01:
		var ads_t: float = clampf(_ads_blend, 0.0, 1.0)
		var hip_vis: float = 1.0 if _is_ranged_equipped else ads_t
		var gap_px: float = lerpf(11.5, 4.4, ads_t)
		var len_px: float = lerpf(6.2, 4.6, ads_t)
		var hair_col: Color = Color(0.92, 0.96, 1.0, 0.72 * hip_vis).lerp(Color(0.38, 0.94, 1.0, 0.96), ads_t)
		var out_col: Color = Color(0.0, 0.0, 0.0, 0.76 * hip_vis)
		for ortho: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
			var h0: Vector2 = center + ortho * gap_px
			var h1: Vector2 = center + ortho * (gap_px + len_px)
			draw_line(h0, h1, out_col, 3.2, true)
			draw_line(h0, h1, hair_col, 1.6, true)

	# 3. Melee In-Range Snap Brackets (Amber-Gold lock; Crimson-Gold ambush fangs on Backstab!)
	if _melee_range_blend > 0.01:
		var mr: float = clampf(_melee_range_blend, 0.0, 1.0)
		var bs: float = clampf(_backstab_blend, 0.0, 1.0)
		var charge_pull: float = _heavy_charge_blend * 1.4
		var br_x: float = lerpf(21.5, 13.6, mr) - charge_pull
		var br_half_h: float = lerpf(6.5, 8.2, mr)
		var wing_dx: float = 3.8
		var amber_col: Color = Color(1.0, 0.80, 0.24, 0.95 * mr)
		var crimson_col: Color = Color(1.0, 0.18, 0.24, 0.98 * mr)
		var bracket_col: Color = amber_col.lerp(crimson_col, bs)
		var outline_c: Color = Color(0.0, 0.0, 0.0, 0.84 * mr)

		for side_s: float in [-1.0, 1.0]:
			var apex_top: Vector2 = center + Vector2(side_s * (br_x - wing_dx), -br_half_h)
			var mid_knuckle: Vector2 = center + Vector2(side_s * br_x, 0.0)
			var apex_bot: Vector2 = center + Vector2(side_s * (br_x - wing_dx), br_half_h)
			draw_line(apex_top, mid_knuckle, outline_c, 4.2, true)
			draw_line(mid_knuckle, apex_bot, outline_c, 4.2, true)
			draw_line(apex_top, mid_knuckle, bracket_col, 2.3, true)
			draw_line(mid_knuckle, apex_bot, bracket_col, 2.3, true)

			# Crimson-Gold Backstab Ambush Inner Fangs
			if bs > 0.04:
				var fang_in: Vector2 = center + Vector2(side_s * (br_x - 5.2), 0.0)
				var fang_u: Vector2 = center + Vector2(side_s * (br_x - 2.4), -3.2)
				var fang_d: Vector2 = center + Vector2(side_s * (br_x - 2.4), 3.2)
				var gold_fang: Color = Color(1.0, 0.88, 0.34, 0.95 * mr * bs)
				draw_line(fang_u, fang_in, Color(0.0, 0.0, 0.0, 0.78 * mr * bs), 3.2, true)
				draw_line(fang_d, fang_in, Color(0.0, 0.0, 0.0, 0.78 * mr * bs), 3.2, true)
				draw_line(fang_u, fang_in, gold_fang, 1.7, true)
				draw_line(fang_d, fang_in, gold_fang, 1.7, true)

		# Head-elevation precision ticks when aiming at HeadHitbox inside melee reach
		if _head_aim_blend > 0.05:
			var ha: float = clampf(_head_aim_blend * mr, 0.0, 1.0)
			var head_c: Color = Color(1.0, 0.90, 0.36, 0.94 * ha)
			for v_sign: float in [-1.0, 1.0]:
				var t0: Vector2 = center + Vector2(-3.2, v_sign * 11.8)
				var t1: Vector2 = center + Vector2(3.2, v_sign * 11.8)
				draw_line(t0, t1, Color(0.0, 0.0, 0.0, 0.78 * ha), 3.2, true)
				draw_line(t0, t1, head_c, 1.7, true)

	# 4. Circular Heavy Swing Charge Arc (Hold-LMB 0.0 -> 1.0; strictly gated against low-stamina fake Heavy Halo!)
	if _heavy_charge_blend > 0.01:
		var chg: float = clampf(_heavy_charge_blend, 0.0, 1.0)
		var chg_r: float = 19.5
		var start_a: float = -PI * 0.5
		var end_a: float = start_a + TAU * chg
		draw_arc(center, chg_r, 0.0, TAU, 36, Color(0.02, 0.04, 0.08, 0.70), 4.4, true)
		var is_full: bool = is_heavy_halo_active()
		var pulse_ready: float = 0.5 + 0.5 * sin(_charge_ready_phase) if is_full else 0.0
		var chg_col: Color = (
			Color(0.68, 0.56, 0.36, 0.78)
			if _low_stamina_heavy
			else Color(1.0, 0.70, 0.18, 0.95).lerp(Color(1.0, 0.94, 0.40, 1.0), chg)
		)
		if is_full:
			draw_arc(center, chg_r + 1.4, 0.0, TAU, 36, Color(1.0, 0.26, 0.18, 0.38 + 0.32 * pulse_ready), 3.6, true)
		draw_arc(center, chg_r, start_a, end_a, maxi(int(roundf(32.0 * chg)), 4), chg_col, 3.1 if is_full else 2.5, true)

	# 5. Subtle Lower Shove Cooldown Tick (RMB Shove Recharge)
	if _shove_cd_blend > 0.01:
		var cd_rem: float = clampf(_shove_cd_blend, 0.0, 1.0)
		var cd_fill: float = clampf(1.0 - cd_rem, 0.04, 1.0)
		var cd_r: float = 23.5
		var span_cd: float = deg_to_rad(56.0)
		var a0: float = PI * 0.5 + span_cd * 0.5
		var a1: float = PI * 0.5 - span_cd * 0.5
		var a_cur: float = lerpf(a0, a1, cd_fill)
		draw_arc(center, cd_r, a1, a0, 14, Color(0.01, 0.02, 0.05, 0.78), 3.8, true)
		draw_arc(center, cd_r, a_cur, a0, 12, Color(1.0, 0.58, 0.16, 0.92), 2.1, true)

	# 6. 3-Hit Alternating Combo Micro-Pips
	if _combo_vis_blend > 0.02:
		var cv: float = clampf(_combo_vis_blend, 0.0, 1.0)
		var active_steps: int = _combo_step if _combo_step > 0 else _last_nonzero_combo_step
		var pop_s: float = (_combo_pulse_timer / 0.28) * 0.9 if _combo_pulse_timer > 0.0 else 0.0
		for p_i: int in range(3):
			var pip_pos: Vector2 = center + Vector2(float(p_i - 1) * 7.2, 27.2)
			var is_lit: bool = (p_i + 1) <= active_steps
			var r_pip: float = (2.3 + (pop_s if (p_i + 1) == active_steps else 0.0)) if is_lit else 1.6
			draw_circle(pip_pos, r_pip + 1.1, Color(0.0, 0.0, 0.0, 0.76 * cv))
			var pip_c: Color = (Color(1.0, 0.34, 0.22, 0.96 * cv) if p_i == 2 else Color(1.0, 0.84, 0.28, 0.96 * cv)) if is_lit else Color(0.42, 0.50, 0.62, 0.48 * cv)
			draw_circle(pip_pos, r_pip, pip_c)

	# 7. Crisp Center Crosshair Dot
	var melee_tint_t: float = clampf(_melee_range_blend * 0.65, 0.0, 0.65)
	var melee_dot_tint: Color = Color(1.0, 0.82, 0.26, 1.0).lerp(Color(1.0, 0.26, 0.26, 1.0), _backstab_blend)
	var dot_core_col: Color = Color(0.98, 0.99, 1.0, 0.95).lerp(accent_rgb, focus_ease * 0.60).lerp(melee_dot_tint, melee_tint_t)
	var dot_r: float = lerpf(lerpf(2.0, 2.35, focus_ease), 1.55, _ads_blend)
	draw_circle(center, dot_r + 1.4, Color(0.0, 0.0, 0.0, 0.78))
	draw_circle(center, dot_r, dot_core_col)

	# 8. 5-Tier Animated Combat Hitmarker X (White Body | Gold Headshot | Crimson Backstab/KO | Orange Shove | Cyan Armor Deflect)
	if _hitmarker_timer > 0.0 and _hitmarker_duration > 0.001:
		var t_ratio: float = clampf(_hitmarker_timer / _hitmarker_duration, 0.0, 1.0)
		var alpha: float = pow(t_ratio, 0.62)
		var pop: float = (1.0 - t_ratio) * 3.0
		var tier_now: String = _hitmarker_tier if not _hitmarker_tier.is_empty() else HIT_TIER_BODY

		if tier_now == HIT_TIER_ARMOR or _hitmarker_blocked:
			var cyan_col: Color = Color(0.28, 0.88, 1.0, alpha)
			var r_blk: float = 11.5 + pop
			draw_arc(center, r_blk, -PI * 0.30, PI * 0.30, 10, Color(0.0, 0.0, 0.0, alpha * 0.72), 4.2, true)
			draw_arc(center, r_blk, PI * 0.70, PI * 1.30, 10, Color(0.0, 0.0, 0.0, alpha * 0.72), 4.2, true)
			draw_arc(center, r_blk, -PI * 0.30, PI * 0.30, 10, cyan_col, 2.4, true)
			draw_arc(center, r_blk, PI * 0.70, PI * 1.30, 10, cyan_col, 2.4, true)
			for diag_a: Vector2 in _DIAG_DIRS:
				var a0: Vector2 = center + diag_a * (5.2 + pop * 0.6)
				var a1: Vector2 = center + diag_a * (9.2 + pop * 0.6)
				draw_line(a0, a1, Color(0.0, 0.0, 0.0, alpha * 0.68), 3.4, true)
				draw_line(a0, a1, cyan_col, 1.8, true)
		elif tier_now == HIT_TIER_SHOVE:
			var orange_col: Color = Color(1.0, 0.56, 0.14, alpha)
			var s_in: float = 5.8 + pop
			var s_out: float = 14.2 + pop * 1.2
			for diag_s: Vector2 in _DIAG_DIRS:
				var p0_s: Vector2 = center + diag_s * s_in
				var p1_s: Vector2 = center + diag_s * s_out
				draw_line(p0_s, p1_s, Color(0.0, 0.0, 0.0, alpha * 0.72), 4.2, true)
				draw_line(p0_s, p1_s, orange_col, 2.4, true)
			# Outward stagger-break shockwave chevrons
			var sh_x: float = 14.5 + pop * 1.8
			for side_sh: float in [-1.0, 1.0]:
				var c_top: Vector2 = center + Vector2(side_sh * (sh_x - 3.2), -5.0)
				var c_tip: Vector2 = center + Vector2(side_sh * sh_x, 0.0)
				var c_bot: Vector2 = center + Vector2(side_sh * (sh_x - 3.2), 5.0)
				draw_line(c_top, c_tip, Color(0.0, 0.0, 0.0, alpha * 0.74), 3.8, true)
				draw_line(c_tip, c_bot, Color(0.0, 0.0, 0.0, alpha * 0.74), 3.8, true)
				draw_line(c_top, c_tip, Color(1.0, 0.76, 0.30, alpha), 2.1, true)
				draw_line(c_tip, c_bot, Color(1.0, 0.76, 0.30, alpha), 2.1, true)
		else:
			var is_heavy_tier: bool = (tier_now == HIT_TIER_HEADSHOT or tier_now == HIT_TIER_BACKSTAB)
			var inner_gap: float = (6.6 if is_heavy_tier else 5.4) + pop
			var outer_len: float = (18.2 if tier_now == HIT_TIER_BACKSTAB else (17.2 if tier_now == HIT_TIER_HEADSHOT else 13.0)) + pop
			var width_px: float = 3.3 if tier_now == HIT_TIER_BACKSTAB else (3.0 if tier_now == HIT_TIER_HEADSHOT else 2.2)
			var main_col: Color = Color(0.98, 0.99, 1.0, alpha)
			var spine_col: Color = Color(1.0, 0.96, 0.78, alpha * 0.92)
			if tier_now == HIT_TIER_HEADSHOT:
				main_col = Color(1.0, 0.86, 0.24, alpha)
				spine_col = Color(1.0, 0.98, 0.82, alpha * 0.95)
			elif tier_now == HIT_TIER_BACKSTAB:
				main_col = Color(1.0, 0.18, 0.24, alpha)
				spine_col = Color(1.0, 0.86, 0.32, alpha * 0.94)

			for diag: Vector2 in _DIAG_DIRS:
				var p0: Vector2 = center + diag * inner_gap
				var p1: Vector2 = center + diag * outer_len
				draw_line(p0, p1, Color(0.0, 0.0, 0.0, alpha * 0.72), width_px + 1.9, true)
				draw_line(p0, p1, main_col, width_px, true)
				if is_heavy_tier:
					var p2: Vector2 = center + diag * (inner_gap + 2.4)
					var p3: Vector2 = center + diag * (outer_len - 2.4)
					draw_line(p2, p3, spine_col, 1.4, true)

			if tier_now == HIT_TIER_HEADSHOT:
				var dm_r: float = 5.0 + pop * 0.4
				var dm_pts: PackedVector2Array = PackedVector2Array([
					center + Vector2(0.0, -dm_r),
					center + Vector2(dm_r, 0.0),
					center + Vector2(0.0, dm_r),
					center + Vector2(-dm_r, 0.0),
					center + Vector2(0.0, -dm_r),
				])
				draw_polyline(dm_pts, Color(1.0, 0.92, 0.42, alpha * 0.85), 1.5, true)
				if _hitmarker_kill_ko:
					var h_ko_r: float = outer_len + 2.2
					for q_hko: int in range(4):
						var h_ka: float = PI * 0.25 + float(q_hko) * (PI * 0.5)
						draw_arc(center, h_ko_r, h_ka - 0.16, h_ka + 0.16, 5, Color(1.0, 0.90, 0.34, alpha * 0.90), 2.0, true)
			elif tier_now == HIT_TIER_BACKSTAB:
				var ko_r: float = outer_len + 2.2
				for q_ko: int in range(4):
					var ka: float = PI * 0.25 + float(q_ko) * (PI * 0.5)
					draw_arc(center, ko_r, ka - 0.16, ka + 0.16, 5, Color(1.0, 0.84, 0.30, alpha * 0.88), 2.0, true)

	# 9. Directional Damage Indicator Arcs (`0` = front/up, `+PI/2` = right, `PI` = behind/down, `-PI/2` = left)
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

			var dir_v: Vector2 = Vector2(cos(mid_ang), sin(mid_ang))
			var tang_v: Vector2 = Vector2(-dir_v.y, dir_v.x)
			var tip_pt: Vector2 = center + dir_v * (radius + 13.0)
			var base_l: Vector2 = center + dir_v * (radius + 3.0) - tang_v * 8.0
			var base_r: Vector2 = center + dir_v * (radius + 3.0) + tang_v * 8.0
			var pts: PackedVector2Array = PackedVector2Array([tip_pt, base_r, base_l])
			draw_colored_polygon(pts, Color(1.0, 0.20, 0.22, a_val))
		else:
			draw_arc(center, radius, 0.0, TAU, 36, Color(1.0, 0.16, 0.18, a_val * 0.45), 4.0, true)
