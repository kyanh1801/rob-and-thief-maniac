class_name WeaponSystem
extends Node3D

## Full Arsenal, Persisted Magazine & [R] Reload, Muzzle Flash + Bullet Tracers + SFX,
## Multi-Wall Barrett .50 Cal Penetration, 5s Through-Wall Red Ping, and Hacker Deck Lv1/Lv2.

signal weapon_fired(weapon_id: String, hit_count: int)
signal weapon_reloaded(weapon_id: String, mag_count: int, reserve_count: int)
signal npc_hit_confirmed(hitbox: Node, is_headshot: bool, is_kill_or_ko: bool, was_blocked: bool, hit_pos: Vector3)
signal melee_shove_performed(hit_targets: Array, origin: Vector3, dir: Vector3)
signal target_pinged(target: Node, duration: float)
signal hacker_action_performed(action_type: String, target: Node, payout: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_PLAYER_BODY: int = 1 << 2
const LAYER_NPC_HITBOX: int = 1 << 3
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6

const FALLBACK_WEAPONS: Dictionary = {
	"fists": {
		"is_ranged": false, "is_automatic": false, "is_lethal": false,
		"knockout_on_standing": false, "lethal_on_knocked_out": false,
		"headshot_oneshot": false, "headshot_multiplier": 1.0, "standing_damage": 25.0,
		"door_hits_to_break": 0, "wall_penetration_count": 0,
		"range_m": 2.25, "cooldown_sec": 0.42, "noise_radius": 2.0,
		"ammo_type": "", "mag_size": 0,
	},
	"bat": {
		"is_ranged": false, "is_automatic": false, "is_lethal": false,
		"knockout_on_standing": false, "lethal_on_knocked_out": false,
		"headshot_oneshot": false, "headshot_multiplier": 1.25, "standing_damage": 50.0,
		"door_hits_to_break": 0, "wall_penetration_count": 0,
		"range_m": 2.35, "cooldown_sec": 0.55, "noise_radius": 4.5,
		"ammo_type": "", "mag_size": 0,
	},
	"pan": {
		"is_ranged": false, "is_automatic": false, "is_lethal": false,
		"knockout_on_standing": false, "lethal_on_knocked_out": false,
		"headshot_oneshot": false, "headshot_multiplier": 1.25, "standing_damage": 50.0,
		"door_hits_to_break": 0, "wall_penetration_count": 0,
		"range_m": 2.30, "cooldown_sec": 0.50, "noise_radius": 3.8,
		"ammo_type": "", "mag_size": 0,
	},
	"crowbar": {
		"is_ranged": false, "is_automatic": false, "is_lethal": false,
		"knockout_on_standing": false, "lethal_on_knocked_out": false,
		"headshot_oneshot": false, "headshot_multiplier": 1.25, "standing_damage": 50.0,
		"door_hits_to_break": 2, "wall_penetration_count": 0,
		"range_m": 2.25, "cooldown_sec": 0.55, "noise_radius": 7.5,
		"ammo_type": "", "mag_size": 0,
	},
	"hammer": {
		"is_ranged": false, "is_automatic": false, "is_lethal": false,
		"knockout_on_standing": true, "lethal_on_knocked_out": true,
		"headshot_oneshot": false, "headshot_multiplier": 1.0, "standing_damage": 110.0,
		"door_hits_to_break": 1, "wall_penetration_count": 0,
		"range_m": 2.25, "cooldown_sec": 0.68, "noise_radius": 11.0,
		"ammo_type": "", "mag_size": 0,
	},
	"knife": {
		"is_ranged": false, "is_automatic": false, "is_lethal": true,
		"knockout_on_standing": false, "lethal_on_knocked_out": true,
		"headshot_oneshot": false, "headshot_multiplier": 2.0, "standing_damage": 34.0,
		"door_hits_to_break": 0, "wall_penetration_count": 0,
		"range_m": 2.25, "cooldown_sec": 0.28, "noise_radius": 2.2,
		"ammo_type": "", "mag_size": 0,
	},
	"axe": {
		"is_ranged": false, "is_automatic": false, "is_lethal": true,
		"knockout_on_standing": false, "lethal_on_knocked_out": true,
		"headshot_oneshot": false, "headshot_multiplier": 1.0, "standing_damage": 75.0,
		"door_hits_to_break": 1, "wall_penetration_count": 0,
		"range_m": 2.40, "cooldown_sec": 0.62, "noise_radius": 9.5,
		"ammo_type": "", "mag_size": 0,
	},
	"katana": {
		"is_ranged": false, "is_automatic": false, "is_lethal": true,
		"knockout_on_standing": false, "lethal_on_knocked_out": true,
		"headshot_oneshot": true, "headshot_multiplier": 1.0, "standing_damage": 100.0,
		"door_hits_to_break": 2, "wall_penetration_count": 0,
		"range_m": 2.90, "cooldown_sec": 0.45, "noise_radius": 4.5,
		"ammo_type": "", "mag_size": 0,
	},
	"silenced_pistol": {
		"is_ranged": true, "is_automatic": false, "is_lethal": true,
		"knockout_on_standing": false, "lethal_on_knocked_out": true,
		"headshot_oneshot": true, "headshot_multiplier": 2.0, "standing_damage": 50.0,
		"door_hits_to_break": 0, "wall_penetration_count": 0,
		"range_m": 48.0, "cooldown_sec": 0.26, "noise_radius": 4.0,
		"ammo_type": "ammo_pistol", "mag_size": 12,
	},
	"ak47": {
		"is_ranged": true, "is_automatic": true, "is_lethal": true,
		"knockout_on_standing": false, "lethal_on_knocked_out": true,
		"headshot_oneshot": true, "headshot_multiplier": 2.0, "standing_damage": 50.0,
		"door_hits_to_break": 3, "wall_penetration_count": 0,
		"range_m": 70.0, "cooldown_sec": 0.12, "noise_radius": 28.0,
		"ammo_type": "ammo_rifle", "mag_size": 30,
	},
	"barrett_50cal": {
		"is_ranged": true, "is_automatic": false, "is_lethal": true,
		"knockout_on_standing": false, "lethal_on_knocked_out": true,
		"headshot_oneshot": true, "headshot_multiplier": 2.0, "standing_damage": 250.0,
		"door_hits_to_break": 1, "wall_penetration_count": 99,
		"range_m": 130.0, "cooldown_sec": 1.05, "noise_radius": 45.0,
		"ammo_type": "ammo_50bmg", "mag_size": 5,
	},
}

const SHOVE_RANGE_M: float = 2.45
const SHOVE_CONE_DEG: float = 75.0
const SHOVE_COOLDOWN_SEC: float = 0.65
const SHOVE_STAMINA_COST: float = 14.0
const HEAVY_DAMAGE_MULT: float = 1.40
const HEAVY_ARC_MULT: float = 1.25
const BACKSTAB_DAMAGE_MULT: float = 1.60
const BULLET_MOVING_ASSIST_RADIUS: float = 0.09

const MELEE_SWEEP_PROFILES: Dictionary = {
	"fists": {"arc_deg": 36.0, "sphere_rad": 0.24, "max_cleave": 1, "stagger_dur": 0.65, "slow_ratio": 0.50, "call_interrupt": 0.90},
	"knife": {"arc_deg": 40.0, "sphere_rad": 0.25, "max_cleave": 1, "stagger_dur": 0.72, "slow_ratio": 0.54, "call_interrupt": 0.95},
	"bat": {"arc_deg": 64.0, "sphere_rad": 0.35, "max_cleave": 1, "stagger_dur": 0.98, "slow_ratio": 0.62, "call_interrupt": 1.18},
	"pan": {"arc_deg": 64.0, "sphere_rad": 0.35, "max_cleave": 1, "stagger_dur": 1.00, "slow_ratio": 0.64, "call_interrupt": 1.22},
	"crowbar": {"arc_deg": 64.0, "sphere_rad": 0.35, "max_cleave": 1, "stagger_dur": 0.98, "slow_ratio": 0.62, "call_interrupt": 1.18},
	"hammer": {"arc_deg": 68.0, "sphere_rad": 0.38, "max_cleave": 1, "stagger_dur": 1.22, "slow_ratio": 0.72, "call_interrupt": 1.45},
	"axe": {"arc_deg": 68.0, "sphere_rad": 0.38, "max_cleave": 1, "stagger_dur": 1.15, "slow_ratio": 0.68, "call_interrupt": 1.35},
	"katana": {"arc_deg": 78.0, "sphere_rad": 0.40, "max_cleave": 2, "stagger_dur": 1.08, "slow_ratio": 0.65, "call_interrupt": 1.30},
}

var owner_player: Node3D = null
var cooldown_timer: float = 0.0
var shove_cooldown_timer: float = 0.0
var last_hitmarker_state: Dictionary = {}
var impact_spark_spawn_count: int = 0
var slash_trail_spawn_count: int = 0
var _fallback_local_mag: Dictionary = {}
var _sweep_sphere_shape: SphereShape3D = null
var _slash_trail_pool: Array = []
var _slash_ribbon_mesh: ArrayMesh = null

static var _next_shot_id: int = 100


func _ready() -> void:
	add_to_group("weapon_system")
	if owner_player == null and get_parent() is Node3D:
		owner_player = get_parent() as Node3D
	_sweep_sphere_shape = SphereShape3D.new()
	_sweep_sphere_shape.radius = 0.35


func _exit_tree() -> void:
	for fx_var: Variant in _slash_trail_pool:
		if fx_var is _MeleeSlashTrailFX3D and is_instance_valid(fx_var):
			var tr: _MeleeSlashTrailFX3D = fx_var as _MeleeSlashTrailFX3D
			tr.clear_gpu_refs()
			if tr.get_parent() != self:
				tr.queue_free()
	_slash_trail_pool.clear()
	_slash_ribbon_mesh = null
	_sweep_sphere_shape = null


func _process(delta: float) -> void:
	if cooldown_timer > 0.0:
		cooldown_timer = maxf(0.0, cooldown_timer - delta)
	if shove_cooldown_timer > 0.0:
		shove_cooldown_timer = maxf(0.0, shove_cooldown_timer - delta)


func is_melee_weapon_id(item_id: String) -> bool:
	if item_id.is_empty() or item_id == "fists":
		return true
	if not is_known_weapon(item_id):
		return false
	return not bool(get_weapon_stats(item_id).get("is_ranged", false))


func get_melee_sweep_profile(weapon_id: String, is_heavy_swing: bool = false) -> Dictionary:
	var wid: String = weapon_id if MELEE_SWEEP_PROFILES.has(weapon_id) else "fists"
	var prof: Dictionary = (MELEE_SWEEP_PROFILES[wid] as Dictionary).duplicate()
	var stats: Dictionary = get_weapon_stats(wid)
	var range_m: float = float(stats.get("range_m", 2.25))
	if is_heavy_swing:
		prof["arc_deg"] = minf(float(prof["arc_deg"]) * HEAVY_ARC_MULT, 108.0)
		prof["sphere_rad"] = float(prof["sphere_rad"]) + 0.05
		prof["stagger_dur"] = float(prof["stagger_dur"]) * 1.28
		prof["slow_ratio"] = minf(float(prof["slow_ratio"]) + 0.12, 0.82)
		prof["call_interrupt"] = maxf(float(prof["call_interrupt"]) * 1.20, 1.45)
		if wid in ["katana", "bat", "crowbar", "axe", "hammer", "pan"]:
			prof["max_cleave"] = 2
		range_m += 0.20
	prof["range_m"] = range_m
	return prof


func is_weapon_automatic(weapon_id: String) -> bool:
	var stats: Dictionary = get_weapon_stats(weapon_id)
	return bool(stats.get("is_automatic", false))


func is_known_weapon(item_id: String) -> bool:
	if item_id.is_empty():
		return false
	if FALLBACK_WEAPONS.has(item_id):
		return true
	var reg: Node = ModelLoaderHelper.get_autoload(self, "GameRegistry")
	if reg != null and reg.has_method("get_weapon"):
		return reg.call("get_weapon", item_id) != null
	return false


func get_weapon_stats(weapon_id: String) -> Dictionary:
	var wid: String = weapon_id if not weapon_id.is_empty() else "fists"
	var base: Dictionary = (FALLBACK_WEAPONS.get(wid, FALLBACK_WEAPONS["fists"]) as Dictionary).duplicate(true)
	base["id"] = wid

	var reg: Node = ModelLoaderHelper.get_autoload(self, "GameRegistry")
	if reg != null and reg.has_method("get_weapon"):
		var wdef: Variant = reg.call("get_weapon", wid)
		if wdef != null and wdef is Object:
			var obj: Object = wdef as Object
			base["weapon_def"] = obj
			for key: String in [
				"is_ranged", "is_automatic", "is_lethal",
				"knockout_on_standing", "lethal_on_knocked_out",
				"headshot_oneshot", "headshot_multiplier", "standing_damage",
				"door_hits_to_break", "wall_penetration_count",
				"range_m", "cooldown_sec", "noise_radius",
				"ammo_type", "mag_size",
			]:
				if key in obj:
					base[key] = obj.get(key)
	return base


func get_current_magazine_ammo(weapon_id: String) -> int:
	var peer_id: int = _get_owner_peer_id()
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("get_magazine_ammo"):
		return int(pps.call("get_magazine_ammo", peer_id, weapon_id))
	return maxi(0, int(_fallback_local_mag.get(weapon_id, 0)))


func get_reserve_ammo_for_weapon(weapon_id: String) -> int:
	var stats: Dictionary = get_weapon_stats(weapon_id)
	var ammo_type: String = str(stats.get("ammo_type", ""))
	if ammo_type.is_empty():
		return 0
	var peer_id: int = _get_owner_peer_id()
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("get_ammo"):
		return int(pps.call("get_ammo", peer_id, ammo_type))
	return 0


func get_ammo_status(weapon_id: String) -> Dictionary:
	var stats: Dictionary = get_weapon_stats(weapon_id)
	var is_ranged: bool = bool(stats.get("is_ranged", false))
	return {
		"is_ranged": is_ranged,
		"mag": get_current_magazine_ammo(weapon_id) if is_ranged else 0,
		"mag_size": int(stats.get("mag_size", 0)),
		"reserve": get_reserve_ammo_for_weapon(weapon_id) if is_ranged else 0,
		"ammo_type": str(stats.get("ammo_type", "")),
	}


func try_reload_weapon(weapon_id: String = "") -> bool:
	var wid: String = weapon_id
	if wid.is_empty() and owner_player != null and owner_player.has_method("get_equipped_item_id"):
		wid = str(owner_player.call("get_equipped_item_id"))
	if wid.is_empty() or not is_known_weapon(wid):
		return false

	var stats: Dictionary = get_weapon_stats(wid)
	if not bool(stats.get("is_ranged", false)):
		return false

	var peer_id: int = _get_owner_peer_id()
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	var loaded: int = 0
	if pps != null and pps.has_method("reload_weapon_magazine"):
		loaded = int(pps.call("reload_weapon_magazine", peer_id, wid))
	elif pps != null and pps.has_method("get_ammo") and pps.has_method("consume_ammo"):
		var ammo_type: String = str(stats.get("ammo_type", ""))
		var mag_cap: int = maxi(1, int(stats.get("mag_size", 1)))
		var cur_mag: int = get_current_magazine_ammo(wid)
		var needed: int = maxi(0, mag_cap - cur_mag)
		var avail: int = int(pps.call("get_ammo", peer_id, ammo_type))
		var take: int = mini(needed, avail)
		if take > 0 and bool(pps.call("consume_ammo", peer_id, ammo_type, take)):
			ModelLoaderHelper.set_magazine_ammo(self, peer_id, wid, cur_mag + take)
			loaded = take

	if loaded <= 0:
		if get_reserve_ammo_for_weapon(wid) <= 0 and get_current_magazine_ammo(wid) < int(stats.get("mag_size", 1)):
			ModelLoaderHelper.play_sfx_3d(self, "reload_click", _get_muzzle_world_pos(), -4.0, 0.04, false)
			_notify_owner("Không còn đạn dự trữ để nạp!")
		return false

	cooldown_timer = maxf(cooldown_timer, 0.48)
	ModelLoaderHelper.play_sfx_3d(self, "reload_click", _get_muzzle_world_pos(), 0.0, 0.04, true)
	if owner_player != null and owner_player.has_method("play_viewmodel_reload_anim"):
		owner_player.call("play_viewmodel_reload_anim")

	var new_mag: int = get_current_magazine_ammo(wid)
	var new_res: int = get_reserve_ammo_for_weapon(wid)
	weapon_reloaded.emit(wid, new_mag, new_res)
	_notify_owner("Đã nạp đạn: %d / %d" % [new_mag, new_res])
	return true


func reload_weapon(weapon_id: String = "") -> bool:
	return try_reload_weapon(weapon_id)


func build_weapon_hit_info(
	weapon_id: String,
	is_headshot: bool,
	hit_pos: Vector3,
	hit_dir: Vector3,
	shot_id: int
) -> Dictionary:
	var stats: Dictionary = get_weapon_stats(weapon_id)
	var peer_id: int = _get_owner_peer_id()
	var wdef: Object = stats.get("weapon_def", null) as Object
	var info: Dictionary = {}
	if wdef != null and wdef.has_method("build_hit_info"):
		info = wdef.call("build_hit_info", peer_id, is_headshot, hit_dir, hit_pos) as Dictionary
	else:
		var dmg: float = float(stats.get("standing_damage", 25.0))
		var hs_mult: float = float(stats.get("headshot_multiplier", 1.0))
		if is_headshot:
			if bool(stats.get("headshot_oneshot", false)):
				dmg = maxf(dmg * hs_mult, 100.0)
			else:
				dmg = dmg * hs_mult
		info = {
			"weapon_id": weapon_id,
			"attacker_peer_id": peer_id,
			"damage": dmg,
			"standing_damage": float(stats.get("standing_damage", 25.0)),
			"is_headshot": is_headshot,
			"is_ranged": bool(stats.get("is_ranged", false)),
			"is_lethal": bool(stats.get("is_lethal", false)),
			"knockout_on_standing": bool(stats.get("knockout_on_standing", false)),
			"lethal_on_knocked_out": bool(stats.get("lethal_on_knocked_out", false)),
			"headshot_oneshot": bool(stats.get("headshot_oneshot", false)),
			"door_hits_to_break": int(stats.get("door_hits_to_break", 0)),
			"wall_penetration_count": int(stats.get("wall_penetration_count", 0)),
			"noise_radius": float(stats.get("noise_radius", 3.0)),
			"hit_dir": hit_dir,
			"hit_pos": hit_pos,
		}
	info["is_head"] = is_headshot
	info["headshot"] = is_headshot
	info["weapon_def"] = wdef
	info["attacker"] = owner_player
	info["peer_id"] = peer_id
	info["shot_id"] = shot_id
	info["impulse"] = hit_dir.normalized() * (9.5 if weapon_id == "barrett_50cal" else 6.0) + Vector3(0.0, 2.0, 0.0)
	return info


func execute_primary_action(
	active_item_id: String,
	origin: Vector3,
	dir: Vector3,
	is_heavy_swing: bool = false,
	combo_step: int = 0
) -> Dictionary:
	if cooldown_timer > 0.0:
		return {"ok": false, "reason": "cooldown"}

	if active_item_id == "hacker_deck":
		var hack_ok: bool = use_hacker_deck_primary(origin, dir)
		cooldown_timer = 0.35
		return {"ok": hack_ok, "mode": "hacker_deck"}

	if active_item_id == "medkit":
		if owner_player != null and owner_player.has_method("try_use_medkit_action"):
			var med_ok: bool = bool(owner_player.call("try_use_medkit_action"))
			if med_ok:
				cooldown_timer = 0.5
			return {"ok": med_ok, "mode": "medkit"}

	if active_item_id == "decoy_lure":
		if owner_player != null and owner_player.has_method("try_throw_decoy_lure"):
			var lure_node: Variant = owner_player.call("try_throw_decoy_lure")
			var lure_ok: bool = (lure_node != null)
			if lure_ok:
				cooldown_timer = 0.45
			return {"ok": lure_ok, "mode": "decoy_lure", "lure": lure_node}

	if active_item_id == "sleep_meat":
		if owner_player != null and owner_player.has_method("try_throw_sleep_meat"):
			var bait_node: Variant = owner_player.call("try_throw_sleep_meat")
			var bait_ok: bool = (bait_node != null)
			if bait_ok:
				cooldown_timer = 0.42
			return {"ok": bait_ok, "mode": "sleep_meat", "bait": bait_node}

	if active_item_id == "spike_strip":
		if owner_player != null and owner_player.has_method("try_deploy_spike_strip"):
			var strip_node: Variant = owner_player.call("try_deploy_spike_strip")
			var strip_ok: bool = (strip_node != null)
			if strip_ok:
				cooldown_timer = 0.40
			return {"ok": strip_ok, "mode": "spike_strip", "spike_strip": strip_node}

	if active_item_id == "blowtorch":
		var torch_res: Dictionary = _execute_blowtorch_ray(origin, dir)
		cooldown_timer = 0.045
		return torch_res

	if active_item_id == "recon_drone":
		if owner_player != null and owner_player.has_method("launch_recon_drone"):
			var drone_node: Variant = owner_player.call("launch_recon_drone", false)
			var drone_ok: bool = (drone_node != null)
			if drone_ok:
				cooldown_timer = 0.35
			return {"ok": drone_ok, "mode": "recon_drone", "drone": drone_node}
		return {"ok": false, "mode": "recon_drone"}

	if active_item_id in ["signal_cloner", "signal_hijacker"]:
		var clone_ok: bool = use_signal_cloner_ray(origin, dir)
		cooldown_timer = 0.35
		return {"ok": clone_ok, "mode": "signal_cloner"}

	if active_item_id == "micro_camera":
		var cam_node: Node3D = use_micro_camera_ray(origin, dir)
		cooldown_timer = 0.35
		return {"ok": cam_node != null, "mode": "micro_camera", "camera": cam_node}

	var weapon_id: String = active_item_id if is_known_weapon(active_item_id) else "fists"
	var stats: Dictionary = get_weapon_stats(weapon_id)
	var is_ranged: bool = bool(stats.get("is_ranged", false))

	if is_ranged:
		if not _consume_or_auto_reload_ammo(weapon_id, stats):
			ModelLoaderHelper.play_sfx_3d(self, "reload_click", _get_muzzle_world_pos(), -2.0, 0.04, false)
			_notify_owner("Hết đạn! Nhấn [R] nạp đạn hoặc mua thêm tại Căn cứ.")
			cooldown_timer = 0.25
			return {"ok": false, "reason": "no_ammo"}

	var base_cd: float = float(stats.get("cooldown_sec", 0.45))
	cooldown_timer = base_cd * (1.22 if (not is_ranged and is_heavy_swing) else 1.0)
	var range_m: float = float(stats.get("range_m", 2.25))
	var noise_rad: float = float(stats.get("noise_radius", 3.0)) * (1.25 if (not is_ranged and is_heavy_swing) else 1.0)
	var peer_id: int = _get_owner_peer_id()

	# Slight natural spread when hip-firing AK-47 / Pistol rapid bursts at long range (tightened during RMB ADS; Pistol ADS is dead-accurate 0.0 spread!)
	var fire_dir: Vector3 = dir.normalized()
	if fire_dir.length_squared() < 0.0001:
		fire_dir = Vector3.FORWARD
	var ads_blend_val: float = 0.0
	if is_ranged and owner_player != null and "_ads_blend" in owner_player:
		ads_blend_val = clampf(float(owner_player.get("_ads_blend")), 0.0, 1.0)
	var ads_mult: float = lerpf(1.0, 0.25, ads_blend_val)
	if weapon_id == "ak47":
		var sp: float = 0.012 * ads_mult
		fire_dir = (fire_dir + Vector3(randf_range(-sp, sp), randf_range(-sp * 0.85, sp * 1.15), randf_range(-sp, sp))).normalized()
	elif weapon_id == "silenced_pistol":
		var sp_p: float = 0.0018 * maxf(0.0, 1.0 - ads_blend_val * 1.25)
		if sp_p > 0.00001:
			fire_dir = (fire_dir + Vector3(randf_range(-sp_p, sp_p), randf_range(-sp_p, sp_p), randf_range(-sp_p, sp_p))).normalized()

	if noise_rad > 0.0:
		ModelLoaderHelper.emit_world_noise(self, origin, noise_rad, "weapon_" + weapon_id, peer_id)

	if owner_player != null and owner_player.has_method("play_viewmodel_attack_anim"):
		var anim_argc: int = ModelLoaderHelper.get_cached_method_arg_count(owner_player, "play_viewmodel_attack_anim")
		if anim_argc >= 4:
			owner_player.call("play_viewmodel_attack_anim", weapon_id, is_ranged, is_heavy_swing, combo_step)
		else:
			owner_player.call("play_viewmodel_attack_anim", weapon_id, is_ranged)

	var hits: Array[Dictionary] = []
	var did_backstab: bool = false
	if not is_ranged:
		var sweep_out: Dictionary = _fire_melee_arc_sweep(weapon_id, origin, fire_dir, range_m, is_heavy_swing, combo_step)
		hits = sweep_out.get("hits", []) as Array[Dictionary]
		did_backstab = bool(sweep_out.get("did_backstab", false))
	elif int(stats.get("wall_penetration_count", 0)) > 0 or weapon_id == "barrett_50cal":
		hits = fire_barrett_ray(origin, fire_dir, range_m)
	else:
		hits = _fire_standard_weapon_ray(weapon_id, origin, fire_dir, range_m)

	var end_pos: Vector3 = origin + fire_dir * range_m
	if not hits.is_empty():
		var last_h: Dictionary = hits[hits.size() - 1]
		if last_h.has("position") and not (weapon_id == "barrett_50cal"):
			end_pos = last_h["position"]

	var muzzle_origin: Vector3 = _get_muzzle_world_pos()
	_play_local_and_remote_attack_fx(weapon_id, is_ranged, muzzle_origin, end_pos, not hits.is_empty(), is_heavy_swing, combo_step, did_backstab, fire_dir)

	if not is_ranged and not hits.is_empty() and owner_player != null and owner_player.has_method("trigger_visual_hitstop"):
		owner_player.call("trigger_visual_hitstop", 0.042 if is_heavy_swing else 0.038, 1.35 if (is_heavy_swing or did_backstab) else 1.0)

	weapon_fired.emit(weapon_id, hits.size())
	return {
		"ok": true,
		"weapon_id": weapon_id,
		"hits": hits,
		"is_heavy_swing": is_heavy_swing,
		"did_backstab": did_backstab,
		"combo_step": combo_step,
	}


func execute_secondary_action(active_item_id: String, origin: Vector3, dir: Vector3) -> bool:
	if active_item_id == "hacker_deck":
		return use_hacker_deck_secondary_fake_alarm(origin, dir)
	if is_melee_weapon_id(active_item_id):
		return execute_tactical_shove(origin, dir)
	return false


## Season 5: Strict Wall / Closed-Door / Vehicle LOS Anti-Cheat for Volumetric Melee, Shove & Bullet Assist
func has_unobstructed_combat_los(origin: Vector3, target_pt: Vector3, target_actor: Node = null) -> bool:
	var world: World3D = _resolve_world_3d()
	if world == null:
		return true
	if origin.distance_squared_to(target_pt) <= 0.0025:
		return true
	var excluded: Array[RID] = []
	if owner_player is CollisionObject3D:
		excluded.append((owner_player as CollisionObject3D).get_rid())
	if target_actor is CollisionObject3D:
		excluded.append((target_actor as CollisionObject3D).get_rid())
	var occluder_mask: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	var q := PhysicsRayQueryParameters3D.create(origin, target_pt, occluder_mask)
	q.collide_with_bodies = true
	q.collide_with_areas = false
	q.exclude = excluded
	var hit: Dictionary = world.direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return true
	# If hit is an open BreakableDoor3D panel edge < 4cm before target_pt, allow only if hit position is beyond target_pt
	var hit_pt: Vector3 = hit.get("position", origin) as Vector3
	return origin.distance_to(hit_pt) >= origin.distance_to(target_pt) - 0.04


func _get_actor_torso_los_point(actor: Node) -> Vector3:
	if actor is Node3D:
		var a3d: Node3D = actor as Node3D
		var base_p: Vector3 = a3d.global_position if a3d.is_inside_tree() else a3d.position
		if actor.is_in_group("guard_dog"):
			return base_p + Vector3(0.0, 0.34, 0.0)
		if "state" in actor and int(actor.get("state")) == 0:
			return base_p + Vector3(0.0, 0.56, 0.0)
		return base_p + Vector3(0.0, 0.92, 0.0)
	return origin_fallback_pt()


func origin_fallback_pt() -> Vector3:
	return global_position if is_inside_tree() else position


func has_unobstructed_actor_los(origin: Vector3, hit_pt: Vector3, target_actor: Node = null) -> bool:
	if not has_unobstructed_combat_los(origin, hit_pt, target_actor):
		return false
	if target_actor is Node3D:
		var torso_pt: Vector3 = _get_actor_torso_los_point(target_actor)
		if not has_unobstructed_combat_los(origin, torso_pt, target_actor):
			return false
	return true


func _resolve_target_horizontal_forward(t3d: Node3D) -> Vector3:
	if t3d.has_method("get_facing_direction") and ModelLoaderHelper.get_cached_method_arg_count(t3d, "get_facing_direction") == 0:
		var fd_v: Variant = t3d.call("get_facing_direction")
		if fd_v is Vector3:
			var fd_xz := Vector3((fd_v as Vector3).x, 0.0, (fd_v as Vector3).z)
			if fd_xz.length_squared() > 0.0004:
				return fd_xz.normalized()
	var basis_src: Node3D = t3d
	var vroot: Node = t3d.get_node_or_null("VisualRoot")
	if vroot is Node3D:
		basis_src = vroot as Node3D
	elif "visual_root" in t3d and t3d.get("visual_root") is Node3D:
		basis_src = t3d.get("visual_root") as Node3D
	var t_basis: Basis = basis_src.global_transform.basis if basis_src.is_inside_tree() else basis_src.transform.basis
	var t_fwd := Vector3(-t_basis.z.x, 0.0, -t_basis.z.z)
	if t_fwd.length_squared() < 0.0004:
		t_fwd = Vector3(t_basis.y.x, 0.0, t_basis.y.z)
	if t_fwd.length_squared() < 0.0004:
		return Vector3.FORWARD
	return t_fwd.normalized()


func _is_attacker_behind_target(target_brain: Node) -> bool:
	if target_brain == null or not (target_brain is Node3D) or not is_instance_valid(target_brain):
		return false
	if owner_player == null or not is_instance_valid(owner_player):
		return false
	var t3d: Node3D = target_brain as Node3D
	var t_pos: Vector3 = t3d.global_position if t3d.is_inside_tree() else t3d.position
	var a_pos: Vector3 = owner_player.global_position if owner_player.is_inside_tree() else owner_player.position
	var to_attacker := Vector3(a_pos.x - t_pos.x, 0.0, a_pos.z - t_pos.z)
	if to_attacker.length_squared() < 0.0004:
		return false
	to_attacker = to_attacker.normalized()
	var t_fwd: Vector3 = _resolve_target_horizontal_forward(t3d)
	return t_fwd.dot(to_attacker) <= -0.10


func is_backstab_opportunity(target_brain: Node, weapon_id: String = "") -> bool:
	if target_brain == null or not is_instance_valid(target_brain):
		return false
	if _is_npc_brain_incapacitated(target_brain):
		return false
	if "immune_to_cheap_melee_ko" in target_brain and bool(target_brain.get("immune_to_cheap_melee_ko")):
		var chk_wid: String = weapon_id
		if chk_wid.is_empty() and owner_player != null and owner_player.has_method("get_equipped_item_id"):
			chk_wid = str(owner_player.call("get_equipped_item_id"))
		if chk_wid.is_empty() or chk_wid in ["fists", "bat", "pan", "crowbar"]:
			return false
	# Spotted/alerted NPCs actively tracking a player or calling 911 / chasing are NEVER unaware backstab targets!
	if "current_target_player" in target_brain and target_brain.get("current_target_player") != null:
		return false
	if "state" in target_brain:
		var st_now: int = int(target_brain.get("state"))
		# Sleeping NPCs in bed (State.SLEEPING == 0) are vulnerable to stealth ambush from any bedside angle
		if st_now == 0:
			return true
		# Reject CALLING_POLICE_5S (4), COMBAT_CHASE (5), KNOCKED_OUT (6), ZIP_TIED (7), ELIMINATED (8), or SEARCHING (>=9)
		if st_now not in [1, 2, 3]:
			return false
	if not _is_attacker_behind_target(target_brain):
		return false
	var a_pos: Vector3 = owner_player.global_position if (owner_player != null and owner_player.is_inside_tree()) else global_position
	if target_brain.has_method("is_unaware_for_backstab"):
		var argc: int = ModelLoaderHelper.get_cached_method_arg_count(target_brain, "is_unaware_for_backstab")
		if argc >= 2:
			return bool(target_brain.call("is_unaware_for_backstab", a_pos, weapon_id))
		if argc == 1:
			return bool(target_brain.call("is_unaware_for_backstab", a_pos))
		return bool(target_brain.call("is_unaware_for_backstab"))
	return true


func _apply_combat_stagger_to_target(
	npc_brain: Node,
	duration: float,
	slow_ratio: float,
	knockback_dir: Vector3,
	interrupt_call_sec: float
) -> void:
	if npc_brain == null or not is_instance_valid(npc_brain) or _is_npc_brain_incapacitated(npc_brain):
		return
	if npc_brain.has_method("apply_combat_stagger"):
		var argc: int = ModelLoaderHelper.get_cached_method_arg_count(npc_brain, "apply_combat_stagger")
		if argc >= 4:
			npc_brain.call("apply_combat_stagger", duration, slow_ratio, knockback_dir, interrupt_call_sec)
		elif argc == 3:
			npc_brain.call("apply_combat_stagger", duration, slow_ratio, knockback_dir)
		elif argc == 2:
			npc_brain.call("apply_combat_stagger", duration, slow_ratio)
		else:
			npc_brain.call("apply_combat_stagger", duration)
		return
	# Defensive fallback if target is a custom mock without apply_combat_stagger
	for timer_prop: String in ["call_timer", "police_call_timer", "police_call_elapsed"]:
		if timer_prop in npc_brain:
			npc_brain.set(timer_prop, maxf(0.0, float(npc_brain.get(timer_prop)) - interrupt_call_sec))


func _find_primary_hitbox_on_actor(actor: Node3D, want_head: bool = false) -> Node3D:
	if actor == null or not is_instance_valid(actor):
		return null
	if want_head:
		var hb_head: Node = actor.get_node_or_null("HeadHitbox")
		if hb_head is Node3D and hb_head.has_method("take_weapon_hit"):
			return hb_head as Node3D
	var hb_body: Node = actor.get_node_or_null("BodyHitbox")
	if hb_body is Node3D and hb_body.has_method("take_weapon_hit"):
		return hb_body as Node3D
	for ch: Node in actor.get_children():
		if ch is Node3D and ch.has_method("take_weapon_hit"):
			if not want_head or ("is_head" in ch and bool(ch.get("is_head"))):
				return ch as Node3D
	return null


func _sample_best_hitbox_aim_point(hbox: Node3D, fallback_actor: Node3D, origin: Vector3, norm_dir: Vector3) -> Vector3:
	var center: Vector3 = fallback_actor.global_position + Vector3(0.0, 0.92, 0.0) if fallback_actor != null else origin + norm_dir
	var axis: Vector3 = Vector3.UP
	var half_span: float = 0.36
	if hbox != null and hbox.is_inside_tree():
		center = hbox.global_position
		axis = hbox.global_transform.basis.y.normalized()
		for ch_c: Node in hbox.get_children():
			if ch_c is CollisionShape3D and (ch_c as CollisionShape3D).is_inside_tree():
				var cs_node: CollisionShape3D = ch_c as CollisionShape3D
				center = cs_node.global_position
				axis = cs_node.global_transform.basis.y.normalized()
				if cs_node.shape is CapsuleShape3D:
					var cap_s: CapsuleShape3D = cs_node.shape as CapsuleShape3D
					half_span = maxf(0.14, cap_s.height * 0.5 - cap_s.radius * 0.45)
				elif cs_node.shape is BoxShape3D:
					half_span = maxf(0.12, ((cs_node.shape as BoxShape3D).size.y) * 0.38)
				elif cs_node.shape is SphereShape3D:
					half_span = 0.0
				break
	if axis.length_squared() < 0.0004:
		axis = Vector3.UP
	if half_span <= 0.02:
		return center
	var best_pt: Vector3 = center
	var best_ang: float = INF
	for mult: float in [0.0, 1.0, -1.0]:
		var pt: Vector3 = center + axis * (half_span * mult)
		var dv: Vector3 = pt - origin
		var dlen: float = dv.length()
		if dlen < 0.04:
			return pt
		var ang: float = norm_dir.angle_to(dv / dlen)
		if ang < best_ang:
			best_ang = ang
			best_pt = pt
	return best_pt


## Probes melee range, head alignment, and backstab eligibility for HUD reticle & melee lunge
func probe_melee_reticle_target(weapon_id: String, origin: Vector3, dir: Vector3, is_heavy_swing: bool = false) -> Dictionary:
	var out: Dictionary = {
		"in_melee_range": false,
		"target_is_head": false,
		"target_is_backstab": false,
		"target_brain": null,
		"target_distance": INF,
		"target_angle_deg": 180.0,
	}
	if not is_melee_weapon_id(weapon_id):
		return out
	var world: World3D = _resolve_world_3d()
	if world == null:
		return out
	var norm_dir: Vector3 = dir.normalized()
	if norm_dir.length_squared() < 0.0001:
		norm_dir = Vector3.FORWARD
	var prof: Dictionary = get_melee_sweep_profile(weapon_id, is_heavy_swing)
	var range_m: float = float(prof.get("range_m", 2.25))
	var sphere_rad: float = float(prof.get("sphere_rad", 0.30))
	var half_arc_rad: float = deg_to_rad(float(prof.get("arc_deg", 60.0)) * 0.5)

	# 1. Dead-center ray check first (captures exact HeadHitbox aim)
	var excluded: Array[RID] = []
	if owner_player is CollisionObject3D:
		excluded.append((owner_player as CollisionObject3D).get_rid())
	var q := PhysicsRayQueryParameters3D.create(
		origin,
		origin + norm_dir * (range_m + 0.10),
		LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_NPC_HITBOX | LAYER_VEHICLE_BODY
	)
	q.collide_with_areas = true
	q.collide_with_bodies = true
	q.exclude = excluded
	var res: Dictionary = world.direct_space_state.intersect_ray(q)
	if not res.is_empty():
		var col: Object = res.get("collider")
		var brain: Node = _extract_hitbox_npc_brain(col)
		if brain is Node3D and not _is_npc_brain_incapacitated(brain):
			var hpos: Vector3 = res.get("position", (brain as Node3D).global_position) as Vector3
			if has_unobstructed_actor_los(origin, hpos, brain):
				var is_hd: bool = ("is_head" in col and bool(col.get("is_head")))
				out["in_melee_range"] = true
				out["target_is_head"] = is_hd
				out["target_is_backstab"] = is_backstab_opportunity(brain, weapon_id)
				out["target_brain"] = brain
				out["target_distance"] = origin.distance_to(hpos)
				out["target_angle_deg"] = 0.0
				return out

	# 2. Volumetric arc cone scan across live NPCs & GuardDogs (including off-center HeadHitbox detection!)
	if not is_inside_tree() or get_tree() == null:
		return out
	var best_score: float = INF
	var max_reach: float = range_m + sphere_rad
	for grp: String in ["npc", "guard_dog"]:
		for n: Node in get_tree().get_nodes_in_group(grp):
			if not (n is Node3D) or not is_instance_valid(n) or n == owner_player or _is_npc_brain_incapacitated(n):
				continue
			var n3d: Node3D = n as Node3D
			if not n3d.is_inside_tree():
				continue
			var hbox: Node3D = _find_primary_hitbox_on_actor(n3d, false)
			var sample_pt: Vector3 = _sample_best_hitbox_aim_point(hbox, n3d, origin, norm_dir)
			var delta_v: Vector3 = sample_pt - origin
			var dist: float = delta_v.length()
			if dist > max_reach or dist < 0.05:
				continue
			var ang: float = norm_dir.angle_to(delta_v / dist)
			var angular_slack: float = atan2(sphere_rad + 0.30, maxf(dist, 0.40))
			if ang > half_arc_rad + angular_slack:
				continue
			if not has_unobstructed_actor_los(origin, sample_pt, n3d):
				continue
			var is_head_aim: bool = false
			var head_hb: Node3D = _find_primary_hitbox_on_actor(n3d, true)
			if head_hb != null and head_hb != hbox:
				var head_pt: Vector3 = _sample_best_hitbox_aim_point(head_hb, n3d, origin, norm_dir)
				var to_hd: Vector3 = head_pt - origin
				var d_hd: float = to_hd.length()
				if d_hd <= max_reach and d_hd >= 0.05:
					var perp_hd: float = (head_pt - (origin + norm_dir * maxf(0.0, to_hd.dot(norm_dir)))).length()
					var ang_hd: float = norm_dir.angle_to(to_hd / d_hd)
					if (perp_hd <= 0.27 or ang_hd < ang) and ang_hd <= half_arc_rad + angular_slack and has_unobstructed_actor_los(origin, head_pt, n3d):
						is_head_aim = true
						dist = d_hd
						ang = ang_hd
			var score: float = ang * 1.6 + dist * 0.35
			if score < best_score:
				best_score = score
				out["in_melee_range"] = true
				out["target_is_head"] = is_head_aim
				out["target_is_backstab"] = is_backstab_opportunity(n3d, weapon_id)
				out["target_brain"] = n3d
				out["target_distance"] = dist
				out["target_angle_deg"] = rad_to_deg(ang)
	return out


## Season 5: Volumetric Swept Melee Arc + Sphere-Cast Fan + Cleave + Backstab + Strict Wall LOS
func _fire_melee_arc_sweep(
	weapon_id: String,
	origin: Vector3,
	dir: Vector3,
	base_range_m: float,
	is_heavy_swing: bool = false,
	_combo_step: int = 0
) -> Dictionary:
	var hits: Array[Dictionary] = []
	var world: World3D = _resolve_world_3d()
	if world == null:
		return {"hits": hits, "did_backstab": false}

	var norm_dir: Vector3 = dir.normalized()
	if norm_dir.length_squared() < 0.0001:
		norm_dir = Vector3.FORWARD

	var prof: Dictionary = get_melee_sweep_profile(weapon_id, is_heavy_swing)
	var eff_range: float = maxf(base_range_m, float(prof.get("range_m", base_range_m)))
	var sphere_rad: float = float(prof.get("sphere_rad", 0.34))
	var arc_deg: float = float(prof.get("arc_deg", 64.0))
	var half_arc_rad: float = deg_to_rad(arc_deg * 0.5)
	var max_cleave: int = maxi(1, int(prof.get("max_cleave", 1)))
	var stagger_dur: float = float(prof.get("stagger_dur", 0.90))
	var slow_ratio: float = float(prof.get("slow_ratio", 0.60))
	var call_interrupt: float = float(prof.get("call_interrupt", 1.15))

	_next_shot_id += 1
	var shot_id: int = _next_shot_id

	var excluded: Array[RID] = []
	if owner_player is CollisionObject3D:
		excluded.append((owner_player as CollisionObject3D).get_rid())

	# Candidate table keyed by npc_brain instance_id -> Dictionary
	var candidates_by_brain: Dictionary = {}
	var center_env_res: Dictionary = {}

	# Step A: Dead-Center Precision Ray First (preserves earned headshots + door/glass/clutter breaks & blocks vehicle steel hulls!)
	var ray_mask: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_NPC_HITBOX | LAYER_CARRYABLE_HEAVY | LAYER_LOOT_LIGHT | LAYER_VEHICLE_BODY
	var center_q := PhysicsRayQueryParameters3D.create(origin, origin + norm_dir * eff_range, ray_mask)
	center_q.collide_with_areas = true
	center_q.collide_with_bodies = true
	center_q.exclude = excluded
	var c_res: Dictionary = world.direct_space_state.intersect_ray(center_q)

	var guard_iters: int = 0
	while not c_res.is_empty() and c_res.get("collider") is WorldItem3D and (
		(c_res.get("collider") as WorldItem3D).freeze or (c_res.get("collider") as WorldItem3D).is_being_carried
	) and guard_iters < 6:
		guard_iters += 1
		excluded.append((c_res.get("collider") as WorldItem3D).get_rid())
		center_q.exclude = excluded
		c_res = world.direct_space_state.intersect_ray(center_q)

	if not c_res.is_empty():
		var c_col: Object = c_res.get("collider")
		var c_pos: Vector3 = c_res["position"] as Vector3
		if c_col is CharacterBody3D and not ("is_head" in c_col):
			var sub_excl: Array[RID] = excluded.duplicate()
			sub_excl.append((c_col as CharacterBody3D).get_rid())
			var sub_q := PhysicsRayQueryParameters3D.create(c_pos - norm_dir * 0.1, c_pos + norm_dir * 0.75, LAYER_NPC_HITBOX)
			sub_q.collide_with_areas = true
			sub_q.collide_with_bodies = false
			sub_q.exclude = sub_excl
			var sub_res: Dictionary = world.direct_space_state.intersect_ray(sub_q)
			if not sub_res.is_empty() and sub_res.get("collider") != null:
				c_res = sub_res
				c_col = sub_res.get("collider")
				c_pos = sub_res["position"] as Vector3

		if c_col is Node and ("is_head" in c_col) and not bool(c_col.get("is_head")):
			var hb_brain: Node = _extract_hitbox_npc_brain(c_col)
			if hb_brain != null and c_col is CollisionObject3D:
				var hs_excl: Array[RID] = excluded.duplicate()
				hs_excl.append((c_col as CollisionObject3D).get_rid())
				var hs_q := PhysicsRayQueryParameters3D.create(c_pos - norm_dir * 0.05, c_pos + norm_dir * 0.38, LAYER_NPC_HITBOX)
				hs_q.collide_with_areas = true
				hs_q.collide_with_bodies = false
				hs_q.exclude = hs_excl
				var hs_res: Dictionary = world.direct_space_state.intersect_ray(hs_q)
				if not hs_res.is_empty():
					var hs_col: Object = hs_res.get("collider")
					if hs_col is Node and ("is_head" in hs_col) and bool(hs_col.get("is_head")) and _extract_hitbox_npc_brain(hs_col) == hb_brain:
						c_res = hs_res
						c_col = hs_col
						c_pos = hs_res["position"] as Vector3

		var c_brain: Node = _extract_hitbox_npc_brain(c_col)
		if c_brain != null and c_col is Node and c_col.has_method("take_weapon_hit"):
			if has_unobstructed_actor_los(origin, c_pos, c_brain):
				var c_head: bool = bool(c_col.get("is_head")) if ("is_head" in c_col) else false
				candidates_by_brain[c_brain.get_instance_id()] = {
					"brain": c_brain,
					"hitbox": c_col as Node,
					"position": c_pos,
					"normal": c_res.get("normal", -norm_dir) as Vector3,
					"is_head": c_head,
					"score": -10.0,
					"raw_res": c_res,
				}
			else:
				# Hitbox poked through a closed door/vehicle: fall back to the obstructing door/wall/vehicle itself!
				var env_only_q := PhysicsRayQueryParameters3D.create(origin, origin + norm_dir * eff_range, ray_mask & ~LAYER_NPC_HITBOX)
				env_only_q.collide_with_areas = true
				env_only_q.collide_with_bodies = true
				env_only_q.exclude = excluded
				center_env_res = world.direct_space_state.intersect_ray(env_only_q)
		else:
			center_env_res = c_res

	# Step B: Multi-Spoke Sphere-Cast & Swept Arc Fan across [-half_arc .. +half_arc]
	var ref_up: Vector3 = Vector3.UP if absf(norm_dir.dot(Vector3.UP)) < 0.94 else Vector3.RIGHT
	var right_ax: Vector3 = norm_dir.cross(ref_up).normalized()
	var up_ax: Vector3 = right_ax.cross(norm_dir).normalized()

	if _sweep_sphere_shape == null:
		_sweep_sphere_shape = SphereShape3D.new()
	_sweep_sphere_shape.radius = sphere_rad

	for pitch_off: float in [0.0, -0.17]:
		for spoke_t: float in [0.0, -0.36, 0.36, -0.72, 0.72, -1.0, 1.0]:
			var yaw_ang: float = half_arc_rad * spoke_t
			var spoke_dir: Vector3 = (
				norm_dir * cos(yaw_ang)
				+ right_ax * sin(yaw_ang)
				+ up_ax * pitch_off
			).normalized()
			for dist_ratio: float in [0.52, 0.88]:
				var probe_center: Vector3 = origin + spoke_dir * (eff_range * dist_ratio)
				var sq := PhysicsShapeQueryParameters3D.new()
				sq.shape = _sweep_sphere_shape
				sq.transform = Transform3D(Basis.IDENTITY, probe_center)
				sq.collision_mask = LAYER_NPC_HITBOX
				sq.collide_with_areas = true
				sq.collide_with_bodies = false
				sq.exclude = excluded
				var s_hits: Array[Dictionary] = world.direct_space_state.intersect_shape(sq, 6)
				for sh: Dictionary in s_hits:
					var scol: Object = sh.get("collider")
					if scol == null or scol == owner_player or not (scol is Node) or not scol.has_method("take_weapon_hit"):
						continue
					var sbrain: Node = _extract_hitbox_npc_brain(scol)
					if sbrain == null or not is_instance_valid(sbrain):
						continue
					var bid: int = sbrain.get_instance_id()
					if candidates_by_brain.has(bid):
						continue
					var hnode: Node3D = scol as Node3D
					var hpos: Vector3 = hnode.global_position if (hnode != null and hnode.is_inside_tree()) else probe_center
					var to_h: Vector3 = hpos - origin
					var d_h: float = to_h.length()
					if d_h > eff_range + sphere_rad + 0.28:
						continue
					if not has_unobstructed_actor_los(origin, hpos, sbrain):
						continue
					var ang_h: float = norm_dir.angle_to(to_h / maxf(d_h, 0.05))
					# Prefer BodyHitbox on wide off-center sweeps unless crosshair passes close to HeadHitbox (or GuardDog3D 0.24m HeadHitbox)
					var use_hbox: Node = scol as Node
					var use_is_head: bool = false
					if "is_head" in scol and bool(scol.get("is_head")):
						var perp_head: float = (hpos - (origin + norm_dir * maxf(0.0, to_h.dot(norm_dir)))).length()
						var head_cap_m: float = 0.26 if sbrain.is_in_group("guard_dog") else 0.19
						if perp_head <= head_cap_m:
							use_is_head = true
						elif sbrain is Node3D:
							var body_fb: Node3D = _find_primary_hitbox_on_actor(sbrain as Node3D, false)
							if body_fb != null:
								use_hbox = body_fb
								hpos = body_fb.global_position
					candidates_by_brain[bid] = {
						"brain": sbrain,
						"hitbox": use_hbox,
						"position": hpos,
						"normal": -spoke_dir,
						"is_head": use_is_head,
						"score": ang_h * 1.65 + d_h * 0.35 + (1.2 if _is_npc_brain_incapacitated(sbrain) else 0.0),
						"raw_res": {"collider": use_hbox, "position": hpos, "normal": -spoke_dir},
					}

	# Step C: Fast Live-Group Cone Check (guarantees catching fast-fleeing NPCs/GuardDogs moving across Jolt ticks)
	if is_inside_tree() and get_tree() != null:
		var max_cone_dist: float = eff_range + sphere_rad + 0.18
		for grp_name: String in ["npc", "guard_dog"]:
			for actor_n: Node in get_tree().get_nodes_in_group(grp_name):
				if not (actor_n is Node3D) or not is_instance_valid(actor_n) or actor_n == owner_player:
					continue
				var bid2: int = actor_n.get_instance_id()
				if candidates_by_brain.has(bid2):
					continue
				var actor_3d: Node3D = actor_n as Node3D
				if not actor_3d.is_inside_tree():
					continue
				var body_hb: Node3D = _find_primary_hitbox_on_actor(actor_3d, false)
				if body_hb == null:
					continue
				var bpos: Vector3 = _sample_best_hitbox_aim_point(body_hb, actor_3d, origin, norm_dir)
				var to_b: Vector3 = bpos - origin
				var d_b: float = to_b.length()
				if d_b > max_cone_dist or d_b < 0.04:
					continue
				var ang_b: float = norm_dir.angle_to(to_b / d_b)
				var body_slack: float = atan2(sphere_rad + 0.32, maxf(d_b, 0.40))
				if ang_b > half_arc_rad + body_slack:
					continue
				if not has_unobstructed_actor_los(origin, bpos, actor_3d):
					continue
				var chosen_hb: Node3D = body_hb
				var chosen_pos: Vector3 = bpos
				var chosen_ang: float = ang_b
				var chosen_dist: float = d_b
				var chosen_is_head: bool = false
				var head_hb2: Node3D = _find_primary_hitbox_on_actor(actor_3d, true)
				if head_hb2 != null and head_hb2 != body_hb:
					var h_pt2: Vector3 = _sample_best_hitbox_aim_point(head_hb2, actor_3d, origin, norm_dir)
					var to_h2: Vector3 = h_pt2 - origin
					var d_h2: float = to_h2.length()
					if d_h2 <= max_cone_dist and d_h2 >= 0.04:
						var perp_h2: float = (h_pt2 - (origin + norm_dir * maxf(0.0, to_h2.dot(norm_dir)))).length()
						var ang_h2: float = norm_dir.angle_to(to_h2 / d_h2)
						if (perp_h2 <= 0.27 or ang_h2 < ang_b) and ang_h2 <= half_arc_rad + body_slack and has_unobstructed_actor_los(origin, h_pt2, actor_3d):
							chosen_hb = head_hb2
							chosen_pos = h_pt2
							chosen_ang = ang_h2
							chosen_dist = d_h2
							chosen_is_head = true
				var chosen_nrm: Vector3 = -((chosen_pos - origin) / maxf(chosen_dist, 0.04))
				candidates_by_brain[bid2] = {
					"brain": actor_3d,
					"hitbox": chosen_hb,
					"position": chosen_pos,
					"normal": chosen_nrm,
					"is_head": chosen_is_head,
					"score": chosen_ang * 1.65 + chosen_dist * 0.35 + (1.2 if _is_npc_brain_incapacitated(actor_3d) else 0.0),
					"raw_res": {"collider": chosen_hb, "position": chosen_pos, "normal": chosen_nrm},
				}

	# Step D: Sort & Apply Melee Hits up to max_cleave (Katana / Heavy cleaves up to 2 targets!)
	var did_any_backstab: bool = false
	if not candidates_by_brain.is_empty():
		var sorted_cands: Array[Dictionary] = []
		for k_var: Variant in candidates_by_brain.keys():
			sorted_cands.append(candidates_by_brain[k_var] as Dictionary)
		sorted_cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["score"]) < float(b["score"])
		)

		var hit_applied_count: int = 0
		for cand: Dictionary in sorted_cands:
			if hit_applied_count >= max_cleave:
				break
			var npc_brain: Node = cand["brain"] as Node
			var hbox_node: Node = cand["hitbox"] as Node
			if npc_brain == null or hbox_node == null or not is_instance_valid(npc_brain) or not is_instance_valid(hbox_node):
				continue
			# Never cleave onto an already-incapacitated body as a 2nd target when standing targets were primary
			if hit_applied_count > 0 and _is_npc_brain_incapacitated(npc_brain):
				continue

			var h_pos: Vector3 = cand["position"] as Vector3
			var h_nrm: Vector3 = cand["normal"] as Vector3
			var is_hd: bool = bool(cand["is_head"])
			var was_incap_before: bool = _is_npc_brain_incapacitated(npc_brain)
			var is_backstab: bool = is_backstab_opportunity(npc_brain, weapon_id)

			var hit_info: Dictionary = build_weapon_hit_info(weapon_id, is_hd, h_pos, norm_dir, shot_id)
			var base_dmg: float = float(hit_info.get("damage", 25.0))
			var dmg_mult: float = (HEAVY_DAMAGE_MULT if is_heavy_swing else 1.0) * (BACKSTAB_DAMAGE_MULT if is_backstab else 1.0)
			var scaled_dmg: float = base_dmg * dmg_mult
			var unspotted_state: bool = ("state" in npc_brain and int(npc_brain.get("state")) in [0, 1, 2, 3])
			var immune_cheap: bool = ("immune_to_cheap_melee_ko" in npc_brain and bool(npc_brain.get("immune_to_cheap_melee_ko")))
			if is_backstab and weapon_id in ["bat", "pan", "crowbar"] and unspotted_state and not immune_cheap:
				scaled_dmg = maxf(scaled_dmg, 102.0)

			hit_info["damage"] = scaled_dmg
			hit_info["damage_multiplier"] = dmg_mult
			hit_info["is_heavy_swing"] = is_heavy_swing
			hit_info["is_backstab"] = is_backstab
			if is_heavy_swing or is_backstab:
				hit_info["impulse"] = norm_dir * (9.2 if is_heavy_swing else 7.8) + Vector3(0.0, 2.3, 0.0)

			var hp_before: float = float(npc_brain.get("hp")) if ("hp" in npc_brain) else -1.0
			var ko_before: float = float(npc_brain.get("ko_hp")) if ("ko_hp" in npc_brain) else -1.0

			var hit_ret_var: Variant = hbox_node.call("take_weapon_hit", hit_info)
			var hit_ret: Dictionary = hit_ret_var as Dictionary if hit_ret_var is Dictionary else {}
			var blocked_now: bool = bool(hit_ret.get("blocked_by_armor", false))

			# Top up exact heavy/backstab bonus on fixed-damage weapons (knife/fists) if NPCHitbox3D applied unscaled base damage
			if dmg_mult > 1.01 and not blocked_now and not was_incap_before and not _is_npc_brain_incapacitated(npc_brain):
				var is_lethal_w: bool = bool(hit_info.get("is_lethal", false))
				if is_lethal_w and hp_before > 0.0 and "hp" in npc_brain and npc_brain.has_method("apply_lethal_damage"):
					var hp_after: float = float(npc_brain.get("hp"))
					var dealt_hp: float = maxf(0.0, hp_before - hp_after)
					if dealt_hp > 0.0 and dealt_hp < scaled_dmg - 0.5:
						npc_brain.call("apply_lethal_damage", scaled_dmg - dealt_hp, hit_info["impulse"], _get_owner_peer_id(), weapon_id)
						hit_ret["eliminated"] = _is_npc_brain_incapacitated(npc_brain)
				elif not is_lethal_w and ko_before > 0.0 and "ko_hp" in npc_brain and npc_brain.has_method("apply_non_lethal_stun_damage"):
					var ko_after_v: float = float(npc_brain.get("ko_hp"))
					var dealt_ko: float = maxf(0.0, ko_before - ko_after_v)
					if dealt_ko > 0.0 and dealt_ko < scaled_dmg - 0.5:
						npc_brain.call("apply_non_lethal_stun_damage", scaled_dmg - dealt_ko, hit_info["impulse"], _get_owner_peer_id(), weapon_id)
						hit_ret["knocked_out"] = _is_npc_brain_incapacitated(npc_brain)

			if not blocked_now:
				if is_backstab:
					did_any_backstab = true
					ModelLoaderHelper.play_sfx_3d(self, "backstab_crit", h_pos, 0.5, 0.05, true)
					if _is_local_shooter_authority():
						ModelLoaderHelper.play_sfx_ui(self, "backstab_crit", -1.5)
				if is_heavy_swing:
					ModelLoaderHelper.play_sfx_3d(self, "heavy_thwack", h_pos, 0.8, 0.05, true)
				# Avoid triple-stacking stagger/knockback when NPCHitbox3D already applied authoritative stagger
				if not hit_ret.has("staggered"):
					_apply_combat_stagger_to_target(npc_brain, stagger_dur, slow_ratio, norm_dir, call_interrupt)

			_process_npc_hitbox_hit_feedback(
				hbox_node,
				npc_brain,
				weapon_id,
				is_hd,
				was_incap_before,
				h_pos,
				h_nrm,
				hit_ret,
				is_backstab,
				false
			)
			hits.append(cand["raw_res"] as Dictionary)
			hit_applied_count += 1

		return {"hits": hits, "did_backstab": did_any_backstab}

	# Step E: If no NPC/Dog was hit in the arc, process dead-center environmental hit (doors, glass, clutter, world items, walls)
	if not center_env_res.is_empty():
		var env_col: Object = center_env_res.get("collider")
		var env_pos: Vector3 = center_env_res["position"] as Vector3
		var env_nrm: Vector3 = center_env_res.get("normal", -norm_dir) as Vector3
		if env_col != null and env_col != owner_player:
			if env_col.has_method("take_weapon_hit"):
				var env_info: Dictionary = build_weapon_hit_info(weapon_id, false, env_pos, norm_dir, shot_id)
				env_col.call("take_weapon_hit", env_info)
				spawn_impact_spark_burst(env_pos, env_nrm, false, false, false, true, _infer_collider_surface_kind(env_col))
				hits.append(center_env_res)
			elif env_col is WorldItem3D:
				if _try_apply_weapon_impulse_to_world_item(env_col as WorldItem3D, weapon_id, env_pos, norm_dir):
					hits.append(center_env_res)
				spawn_impact_spark_burst(env_pos, env_nrm, false, false, false, true, _infer_collider_surface_kind(env_col))
			elif weapon_id != "fists":
				spawn_impact_spark_burst(env_pos, env_nrm, false, false, false, true, _infer_collider_surface_kind(env_col))
				if weapon_id in ["crowbar", "hammer", "axe", "katana", "pan", "knife"]:
					ModelLoaderHelper.play_sfx_3d(self, "ricochet_spark", env_pos, -5.0, 0.08, false)

	return {"hits": hits, "did_backstab": false}


## Completes a deferred melee sweep during an active 0.11s close-range lunge slide if t=0 was still slightly out of reach
func try_complete_deferred_lunge_sweep(
	weapon_id: String,
	origin: Vector3,
	dir: Vector3,
	is_heavy_swing: bool = false,
	combo_step: int = 0
) -> Dictionary:
	var wid: String = weapon_id if is_known_weapon(weapon_id) else "fists"
	var stats: Dictionary = get_weapon_stats(wid)
	if bool(stats.get("is_ranged", false)):
		return {"hits": [], "did_backstab": false}
	var probe: Dictionary = probe_melee_reticle_target(wid, origin, dir, is_heavy_swing)
	if not bool(probe.get("in_melee_range", false)):
		return {"hits": [], "did_backstab": false}
	var range_m: float = float(stats.get("range_m", 2.25))
	var sweep_out: Dictionary = _fire_melee_arc_sweep(wid, origin, dir, range_m, is_heavy_swing, combo_step)
	var hits_arr: Array = sweep_out.get("hits", []) as Array
	if not hits_arr.is_empty():
		var is_sharp: bool = wid in ["knife", "axe", "katana"]
		var hit_p: Vector3 = (hits_arr[0] as Dictionary).get("position", origin + dir.normalized() * 1.2) as Vector3
		ModelLoaderHelper.play_sfx_3d(self, "hit_blade" if is_sharp else "hit_ko_thud", hit_p, 0.5 if is_heavy_swing else 0.0, 0.07, false)
	return sweep_out


## Season 5: Fast Wide-Cone RMB Tactical Shove (75 deg, 2.45m, 14 stamina, 0.65s cooldown, strict wall LOS)
func execute_tactical_shove(origin: Vector3, dir: Vector3) -> bool:
	if shove_cooldown_timer > 0.0:
		return false
	if owner_player != null and is_instance_valid(owner_player):
		if "stamina" in owner_player and float(owner_player.get("stamina")) < SHOVE_STAMINA_COST:
			_notify_owner("Không đủ thể lực để Đẩy Ngã (Cần %d Stamina)!" % int(SHOVE_STAMINA_COST))
			return false
		if owner_player.has_method("consume_combat_stamina"):
			if not bool(owner_player.call("consume_combat_stamina", SHOVE_STAMINA_COST)):
				return false
		elif "stamina" in owner_player:
			var new_st: float = maxf(0.0, float(owner_player.get("stamina")) - SHOVE_STAMINA_COST)
			owner_player.set("stamina", new_st)
			if "current_stamina" in owner_player:
				owner_player.set("current_stamina", new_st)

	shove_cooldown_timer = SHOVE_COOLDOWN_SEC
	cooldown_timer = maxf(cooldown_timer, 0.24)
	var norm_dir: Vector3 = dir.normalized()
	if norm_dir.length_squared() < 0.0001:
		norm_dir = Vector3.FORWARD
	var flat_shove_dir := Vector3(norm_dir.x, 0.0, norm_dir.z)
	if flat_shove_dir.length_squared() < 0.0004:
		flat_shove_dir = norm_dir
	else:
		flat_shove_dir = flat_shove_dir.normalized()

	var peer_id: int = _get_owner_peer_id()
	var muzzle_pos: Vector3 = _get_muzzle_world_pos()
	ModelLoaderHelper.play_sfx_3d(self, "melee_whoosh", muzzle_pos, -1.5, 0.07, true)
	ModelLoaderHelper.play_sfx_3d(self, "melee_swing", muzzle_pos, -4.5, 0.07, false)
	ModelLoaderHelper.emit_world_noise(self, origin, 3.4, "melee_shove", peer_id)

	if owner_player != null and owner_player.has_method("play_viewmodel_shove_anim"):
		owner_player.call("play_viewmodel_shove_anim")

	var hit_targets: Array[Node3D] = []
	var half_cone_rad: float = deg_to_rad(SHOVE_CONE_DEG * 0.5)
	if is_inside_tree() and get_tree() != null:
		var cand_list: Array[Dictionary] = []
		for grp_nm: String in ["npc", "guard_dog"]:
			for n: Node in get_tree().get_nodes_in_group(grp_nm):
				if not (n is Node3D) or not is_instance_valid(n) or n == owner_player or _is_npc_brain_incapacitated(n):
					continue
				var n3d: Node3D = n as Node3D
				if not n3d.is_inside_tree():
					continue
				var hb: Node3D = _find_primary_hitbox_on_actor(n3d, false)
				var sample_pos: Vector3 = _sample_best_hitbox_aim_point(hb, n3d, origin, norm_dir)
				var to_t: Vector3 = sample_pos - origin
				var d_t: float = to_t.length()
				if d_t > SHOVE_RANGE_M + 0.34 or d_t < 0.04:
					continue
				var ang_t: float = norm_dir.angle_to(to_t / d_t)
				var cone_slack: float = atan2(0.36, maxf(d_t, 0.40))
				if ang_t > half_cone_rad + cone_slack:
					continue
				if not has_unobstructed_actor_los(origin, sample_pos, n3d):
					continue
				cand_list.append({"node": n3d, "pos": sample_pos, "score": ang_t * 1.5 + d_t * 0.4})

		cand_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["score"]) < float(b["score"])
		)

		for entry: Dictionary in cand_list:
			if hit_targets.size() >= 2:
				break
			var tgt: Node3D = entry["node"] as Node3D
			var h_pos: Vector3 = entry["pos"] as Vector3
			var from_behind: bool = _is_attacker_behind_target(tgt)
			if tgt.has_method("receive_shove_impact"):
				var s_argc: int = ModelLoaderHelper.get_cached_method_arg_count(tgt, "receive_shove_impact")
				if s_argc >= 3:
					tgt.call("receive_shove_impact", flat_shove_dir, peer_id, from_behind)
				elif s_argc == 2:
					tgt.call("receive_shove_impact", flat_shove_dir, peer_id)
				else:
					tgt.call("receive_shove_impact", flat_shove_dir)
			else:
				var heavy_armor: bool = ("immune_to_cheap_melee_ko" in tgt and bool(tgt.get("immune_to_cheap_melee_ko")))
				_apply_combat_stagger_to_target(tgt, 0.40 if heavy_armor else (1.50 if from_behind else 1.20), 0.35 if heavy_armor else 0.70, flat_shove_dir, 0.45 if heavy_armor else 1.30)

			ModelLoaderHelper.play_sfx_3d(self, "shove_thud", h_pos, 0.5, 0.06, true)
			ModelLoaderHelper.play_sfx_3d(self, "hit_ko_thud", h_pos, -3.5, 0.06, false)
			spawn_impact_spark_burst(h_pos, -flat_shove_dir, false, false, false, true, "default")
			hit_targets.append(tgt)

		# Also shove physics clutter props directly in front of player for physical feedback
		for cl_n: Node in get_tree().get_nodes_in_group("physics_clutter"):
			if cl_n is RigidBody3D and is_instance_valid(cl_n) and (cl_n as Node3D).is_inside_tree():
				var cl_rb: RigidBody3D = cl_n as RigidBody3D
				var cl_delta: Vector3 = cl_rb.global_position - origin
				var cl_d: float = cl_delta.length()
				if cl_d <= SHOVE_RANGE_M and cl_d > 0.05 and norm_dir.angle_to(cl_delta / cl_d) <= half_cone_rad:
					if has_unobstructed_combat_los(origin, cl_rb.global_position + Vector3(0.0, 0.18, 0.0), cl_rb):
						cl_rb.sleeping = false
						cl_rb.apply_central_impulse((flat_shove_dir + Vector3(0.0, 0.22, 0.0)).normalized() * maxf(cl_rb.mass * 4.2, 1.8))

	if not hit_targets.is_empty():
		var primary_pos: Vector3 = hit_targets[0].global_position + Vector3(0.0, 0.95, 0.0)
		last_hitmarker_state = {
			"weapon_id": "shove",
			"tier": "shove_stagger",
			"is_headshot": false,
			"is_kill_or_ko": false,
			"was_blocked": false,
			"is_backstab": false,
			"is_shove": true,
			"hit_pos": primary_pos,
		}
		if _is_local_shooter_authority():
			_notify_hud_hitmarker("shove_stagger", false, false, false, false, true)
			ModelLoaderHelper.play_sfx_ui(self, "hitmarker_tick", -2.0)
		if owner_player != null and owner_player.has_method("trigger_visual_hitstop"):
			owner_player.call("trigger_visual_hitstop", 0.038, 1.15)

	melee_shove_performed.emit(hit_targets, origin, norm_dir)
	return true


func _execute_blowtorch_ray(origin: Vector3, dir: Vector3) -> Dictionary:
	var world: World3D = _resolve_world_3d()
	if world == null:
		return {"ok": false, "mode": "blowtorch"}
	var norm_dir: Vector3 = dir.normalized()
	if norm_dir.length_squared() < 0.0001:
		norm_dir = Vector3.FORWARD
	var excluded: Array[RID] = []
	if owner_player is CollisionObject3D:
		excluded.append((owner_player as CollisionObject3D).get_rid())
	var q := PhysicsRayQueryParameters3D.create(
		origin,
		origin + norm_dir * 3.45,
		LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	)
	q.collide_with_bodies = true
	q.collide_with_areas = true
	q.exclude = excluded
	var res: Dictionary = world.direct_space_state.intersect_ray(q)
	if res.is_empty():
		return {"ok": false, "mode": "blowtorch"}
	var col: Object = res.get("collider")
	if col is Node:
		var target_n: Node = col as Node
		if target_n.has_method("try_blowtorch_from_player"):
			var ok_t: bool = bool(target_n.call("try_blowtorch_from_player", owner_player))
			return {"ok": ok_t, "mode": "blowtorch", "target": target_n}
		if target_n is MountedSafe3D and owner_player != null:
			var ok_s: bool = (target_n as MountedSafe3D).interact(owner_player)
			return {"ok": ok_s, "mode": "blowtorch", "target": target_n}
	return {"ok": false, "mode": "blowtorch"}


## Multi-step raycast for Barrett .50 Cal: penetrates Layer 1 (World_Wall) and hits multiple targets!
func fire_barrett_ray(origin: Vector3, dir: Vector3, max_dist: float = 130.0) -> Array[Dictionary]:
	return fire_penetrating_ray_with_weapon("barrett_50cal", origin, dir, max_dist, 99)


func fire_penetrating_ray(origin: Vector3, dir: Vector3, max_dist: float = 130.0) -> Array[Dictionary]:
	return fire_barrett_ray(origin, dir, max_dist)


func fire_weapon_ray(origin: Vector3, dir: Vector3, max_dist: float = 130.0) -> Array[Dictionary]:
	return fire_barrett_ray(origin, dir, max_dist)


func fire_penetrating_ray_with_weapon(
	weapon_id: String,
	origin: Vector3,
	dir: Vector3,
	max_dist: float = 130.0,
	max_penetrations: int = 99
) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	var world: World3D = _resolve_world_3d()
	if world == null:
		return hits

	var norm_dir: Vector3 = dir.normalized()
	if norm_dir.length_squared() < 0.0001:
		norm_dir = Vector3.FORWARD

	_next_shot_id += 1
	var shot_id: int = _next_shot_id

	var excluded: Array[RID] = []
	if owner_player is CollisionObject3D:
		excluded.append((owner_player as CollisionObject3D).get_rid())

	var cursor: Vector3 = origin
	var remaining: float = max_dist
	var steps: int = 0
	var max_steps: int = clampi(max_penetrations + 16, 4, 128)
	var ray_mask: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_NPC_HITBOX | LAYER_CARRYABLE_HEAVY | LAYER_LOOT_LIGHT
	var hit_brains: Array[Node] = []

	while remaining > 0.08 and steps < max_steps:
		steps += 1
		var query := PhysicsRayQueryParameters3D.create(cursor, cursor + norm_dir * remaining, ray_mask)
		query.collide_with_areas = true
		query.collide_with_bodies = true
		query.exclude = excluded

		var res: Dictionary = world.direct_space_state.intersect_ray(query)
		if res.is_empty():
			break

		var hit_rid: RID = res["rid"]
		excluded.append(hit_rid)

		var hit_pos: Vector3 = res["position"]
		var hit_normal: Vector3 = res.get("normal", -norm_dir) as Vector3
		var collider: Object = res.get("collider")

		if collider != null and collider != owner_player:
			var is_head: bool = false
			if "is_head" in collider:
				is_head = bool(collider.get("is_head"))

			if collider.has_method("take_weapon_hit"):
				var npc_brain: Node = _extract_hitbox_npc_brain(collider)
				var was_incap_before: bool = _is_npc_brain_incapacitated(npc_brain)
				var hit_info: Dictionary = build_weapon_hit_info(weapon_id, is_head, hit_pos, norm_dir, shot_id)
				var hit_ret_var: Variant = collider.call("take_weapon_hit", hit_info)
				if npc_brain != null:
					if not hit_brains.has(npc_brain):
						hit_brains.append(npc_brain)
					_process_npc_hitbox_hit_feedback(
						collider as Node,
						npc_brain,
						weapon_id,
						is_head,
						was_incap_before,
						hit_pos,
						hit_normal,
						hit_ret_var
					)
				else:
					var surf_kind: String = _infer_collider_surface_kind(collider)
					spawn_impact_spark_burst(hit_pos, hit_normal, false, false, false, true, surf_kind)
				hits.append(res)
			else:
				var wall_surf: String = _infer_collider_surface_kind(collider)
				if collider is WorldItem3D:
					_try_apply_weapon_impulse_to_world_item(collider as WorldItem3D, weapon_id, hit_pos, norm_dir)
					hits.append(res)
				spawn_impact_spark_burst(hit_pos, hit_normal, false, false, false, true, wall_surf)
				ModelLoaderHelper.play_sfx_3d(self, "bullet_spark", hit_pos, -4.0, 0.08, false)

		cursor = hit_pos + norm_dir * 0.03
		remaining = max_dist - origin.distance_to(cursor)

	# .50 BMG anti-materiel shockwave envelope catches prone/horizontal sleeping targets within 15cm of bore axis
	if weapon_id == "barrett_50cal":
		for off_y: float in [-0.16, 0.12]:
			var sw_orig: Vector3 = origin + Vector3(0.0, off_y, 0.0)
			var sw_cursor: Vector3 = sw_orig
			var sw_rem: float = max_dist
			var sw_excl: Array[RID] = excluded.duplicate()
			var sw_steps: int = 0
			while sw_rem > 0.08 and sw_steps < 24:
				sw_steps += 1
				var sw_q := PhysicsRayQueryParameters3D.create(sw_cursor, sw_cursor + norm_dir * sw_rem, LAYER_NPC_HITBOX)
				sw_q.collide_with_areas = true
				sw_q.collide_with_bodies = false
				sw_q.exclude = sw_excl
				var sw_res: Dictionary = world.direct_space_state.intersect_ray(sw_q)
				if sw_res.is_empty():
					break
				sw_excl.append(sw_res["rid"] as RID)
				var sw_pos: Vector3 = sw_res["position"] as Vector3
				var sw_nrm: Vector3 = sw_res.get("normal", -norm_dir) as Vector3
				var sw_col: Object = sw_res.get("collider")
				if sw_col != null and sw_col != owner_player and sw_col.has_method("take_weapon_hit"):
					var sw_brain: Node = _extract_hitbox_npc_brain(sw_col)
					if sw_brain != null and not hit_brains.has(sw_brain):
						hit_brains.append(sw_brain)
						var sw_head: bool = bool(sw_col.get("is_head")) if ("is_head" in sw_col) else false
						var sw_was_incap: bool = _is_npc_brain_incapacitated(sw_brain)
						var sw_info: Dictionary = build_weapon_hit_info(weapon_id, sw_head, sw_pos, norm_dir, shot_id)
						var sw_ret: Variant = sw_col.call("take_weapon_hit", sw_info)
						_process_npc_hitbox_hit_feedback(
							sw_col as Node,
							sw_brain,
							weapon_id,
							sw_head,
							sw_was_incap,
							sw_pos,
							sw_nrm,
							sw_ret
						)
						hits.append(sw_res)
				sw_cursor = sw_pos + norm_dir * 0.03
				sw_rem = max_dist - sw_orig.distance_to(sw_cursor)

	return hits


func _fire_standard_weapon_ray(
	weapon_id: String,
	origin: Vector3,
	dir: Vector3,
	max_dist: float
) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	var world: World3D = _resolve_world_3d()
	if world == null:
		return hits

	var norm_dir: Vector3 = dir.normalized()
	if norm_dir.length_squared() < 0.0001:
		norm_dir = Vector3.FORWARD

	_next_shot_id += 1
	var shot_id: int = _next_shot_id

	var excluded: Array[RID] = []
	if owner_player is CollisionObject3D:
		excluded.append((owner_player as CollisionObject3D).get_rid())

	var ray_mask: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_NPC_HITBOX | LAYER_CARRYABLE_HEAVY | LAYER_LOOT_LIGHT | LAYER_VEHICLE_BODY
	var query := PhysicsRayQueryParameters3D.create(origin, origin + norm_dir * max_dist, ray_mask)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.exclude = excluded

	var res: Dictionary = world.direct_space_state.intersect_ray(query)
	var is_ranged_weapon: bool = bool(get_weapon_stats(weapon_id).get("is_ranged", false))
	if res.is_empty():
		if is_ranged_weapon:
			var assist_miss: Dictionary = _find_moving_bullet_assist_hitbox(origin, norm_dir, max_dist, BULLET_MOVING_ASSIST_RADIUS)
			if not assist_miss.is_empty():
				res = assist_miss
			else:
				return hits
		else:
			return hits

	var collider: Object = res.get("collider")
	var hit_pos: Vector3 = res["position"]

	# Pass through frozen container/shelf WorldItem3Ds so shooting past open drawers/safes never blocks combat rays
	var guard_iters: int = 0
	while collider is WorldItem3D and ((collider as WorldItem3D).freeze or (collider as WorldItem3D).is_being_carried) and guard_iters < 6:
		guard_iters += 1
		excluded.append((collider as WorldItem3D).get_rid())
		query.exclude = excluded
		res = world.direct_space_state.intersect_ray(query)
		if res.is_empty():
			return hits
		collider = res.get("collider")
		hit_pos = res["position"]

	if collider is CharacterBody3D and not ("is_head" in collider):
		var char_body: CharacterBody3D = collider as CharacterBody3D
		var sub_excl: Array[RID] = excluded.duplicate()
		sub_excl.append(char_body.get_rid())
		var sub_q := PhysicsRayQueryParameters3D.create(hit_pos - norm_dir * 0.1, hit_pos + norm_dir * 0.75, LAYER_NPC_HITBOX)
		sub_q.collide_with_areas = true
		sub_q.collide_with_bodies = false
		sub_q.exclude = sub_excl
		var sub_res: Dictionary = world.direct_space_state.intersect_ray(sub_q)
		if not sub_res.is_empty() and sub_res.get("collider") != null:
			res = sub_res
			collider = sub_res.get("collider")
			hit_pos = sub_res["position"]

	if collider is Node and ("is_head" in collider) and not bool(collider.get("is_head")):
		var hit_brain: Node = _extract_hitbox_npc_brain(collider)
		if hit_brain != null and collider is CollisionObject3D:
			var hs_excl: Array[RID] = excluded.duplicate()
			hs_excl.append((collider as CollisionObject3D).get_rid())
			var hs_q := PhysicsRayQueryParameters3D.create(hit_pos - norm_dir * 0.05, hit_pos + norm_dir * 0.38, LAYER_NPC_HITBOX)
			hs_q.collide_with_areas = true
			hs_q.collide_with_bodies = false
			hs_q.exclude = hs_excl
			var hs_res: Dictionary = world.direct_space_state.intersect_ray(hs_q)
			if not hs_res.is_empty():
				var hs_col: Object = hs_res.get("collider")
				if hs_col is Node and ("is_head" in hs_col) and bool(hs_col.get("is_head")):
					if _extract_hitbox_npc_brain(hs_col) == hit_brain:
						res = hs_res
						collider = hs_col
						hit_pos = hs_res["position"]

	# Guard against oversized 0.34m BodyHitbox poking through a closed BreakableDoor3D or TeamVan3D/PoliceInterceptor3D hull!
	var pre_brain_check: Node = _extract_hitbox_npc_brain(collider)
	if pre_brain_check != null and not has_unobstructed_actor_los(origin, hit_pos, pre_brain_check):
		var env_q := PhysicsRayQueryParameters3D.create(origin, origin + norm_dir * max_dist, ray_mask & ~LAYER_NPC_HITBOX)
		env_q.collide_with_areas = true
		env_q.collide_with_bodies = true
		env_q.exclude = excluded
		var env_res_fb: Dictionary = world.direct_space_state.intersect_ray(env_q)
		if env_res_fb.is_empty():
			return hits
		res = env_res_fb
		collider = env_res_fb.get("collider")
		hit_pos = env_res_fb["position"] as Vector3

	# Season 5: Strictly wall-occluded 0.09m moving-target bullet assist if dead-center ray hit background geometry past a moving NPC/Dog
	if is_ranged_weapon and (collider == null or _extract_hitbox_npc_brain(collider) == null):
		var wall_cap_dist: float = minf(max_dist, origin.distance_to(hit_pos))
		var assist_hit: Dictionary = _find_moving_bullet_assist_hitbox(origin, norm_dir, wall_cap_dist, BULLET_MOVING_ASSIST_RADIUS)
		if not assist_hit.is_empty():
			res = assist_hit
			collider = assist_hit.get("collider")
			hit_pos = assist_hit["position"] as Vector3

	if collider != null and collider != owner_player and collider.has_method("take_weapon_hit"):
		var hit_normal: Vector3 = res.get("normal", -norm_dir) as Vector3
		var is_head: bool = bool(collider.get("is_head")) if ("is_head" in collider) else false
		var npc_brain: Node = _extract_hitbox_npc_brain(collider)
		var was_incap_before: bool = _is_npc_brain_incapacitated(npc_brain)
		var hit_info: Dictionary = build_weapon_hit_info(weapon_id, is_head, hit_pos, norm_dir, shot_id)
		var hit_ret_var: Variant = collider.call("take_weapon_hit", hit_info)
		if npc_brain != null:
			var hit_ret_dict: Dictionary = hit_ret_var as Dictionary if hit_ret_var is Dictionary else {}
			if not bool(hit_ret_dict.get("blocked_by_armor", false)) and not hit_ret_dict.has("staggered"):
				_apply_combat_stagger_to_target(npc_brain, 0.78, 0.56, norm_dir, 1.15)
			_process_npc_hitbox_hit_feedback(
				collider as Node,
				npc_brain,
				weapon_id,
				is_head,
				was_incap_before,
				hit_pos,
				hit_normal,
				hit_ret_var
			)
		else:
			var prop_surf: String = _infer_collider_surface_kind(collider)
			spawn_impact_spark_burst(hit_pos, hit_normal, false, false, false, true, prop_surf)
		hits.append(res)
	elif collider is WorldItem3D and collider != owner_player:
		var wi_hit: WorldItem3D = collider as WorldItem3D
		var wi_normal: Vector3 = res.get("normal", -norm_dir) as Vector3
		if _try_apply_weapon_impulse_to_world_item(wi_hit, weapon_id, hit_pos, norm_dir):
			hits.append(res)
		spawn_impact_spark_burst(hit_pos, wi_normal, false, false, false, true, _infer_collider_surface_kind(wi_hit))
	elif collider != null and collider != owner_player:
		var wall_normal: Vector3 = res.get("normal", -norm_dir) as Vector3
		var wall_surf2: String = _infer_collider_surface_kind(collider)
		var is_ranged_w: bool = bool(get_weapon_stats(weapon_id).get("is_ranged", false))
		if is_ranged_w or weapon_id != "fists":
			spawn_impact_spark_burst(hit_pos, wall_normal, false, false, false, true, wall_surf2)
			if is_ranged_w:
				ModelLoaderHelper.play_sfx_3d(self, "bullet_spark", hit_pos, -3.5, 0.08, false)
			elif weapon_id in ["crowbar", "hammer", "axe", "katana", "pan", "knife"]:
				ModelLoaderHelper.play_sfx_3d(self, "ricochet_spark", hit_pos, -5.0, 0.08, false)

	return hits


func _find_moving_bullet_assist_hitbox(
	origin: Vector3,
	norm_dir: Vector3,
	capped_dist: float,
	assist_radius: float = BULLET_MOVING_ASSIST_RADIUS
) -> Dictionary:
	if not is_inside_tree() or get_tree() == null or capped_dist <= 0.25:
		return {}
	var best_res: Dictionary = {}
	var best_perp: float = assist_radius + 0.001
	for hb_node: Node in get_tree().get_nodes_in_group("npc_hitbox"):
		if not (hb_node is Area3D) or not is_instance_valid(hb_node) or not hb_node.has_method("take_weapon_hit"):
			continue
		var hb_3d: Area3D = hb_node as Area3D
		if not hb_3d.is_inside_tree() or hb_3d.collision_layer == 0:
			continue
		var brain: Node = _extract_hitbox_npc_brain(hb_3d)
		if brain == null or not (brain is Node3D) or _is_npc_brain_incapacitated(brain):
			continue
		# Prefer moving targets (or panicking/chasing targets)
		if "velocity" in brain:
			var vel_v: Vector3 = brain.get("velocity") as Vector3
			var st_v: int = int(brain.get("state")) if ("state" in brain) else 0
			if vel_v.length_squared() < 0.04 and st_v not in [4, 5]:
				continue

		var shape_rad: float = 0.26
		var shape_half_h: float = 0.0
		var hb_center: Vector3 = hb_3d.global_position
		var spine_axis: Vector3 = hb_3d.global_transform.basis.y.normalized()
		for ch_s: Node in hb_3d.get_children():
			if ch_s is CollisionShape3D and (ch_s as CollisionShape3D).shape != null:
				var cs_3d: CollisionShape3D = ch_s as CollisionShape3D
				hb_center = cs_3d.global_position
				spine_axis = cs_3d.global_transform.basis.y.normalized()
				var shp: Shape3D = cs_3d.shape
				if shp is SphereShape3D:
					shape_rad = (shp as SphereShape3D).radius
				elif shp is CapsuleShape3D:
					shape_rad = (shp as CapsuleShape3D).radius
					shape_half_h = maxf(0.0, (shp as CapsuleShape3D).height * 0.5 - shape_rad)
				elif shp is BoxShape3D:
					var bsz: Vector3 = (shp as BoxShape3D).size
					shape_rad = maxf(bsz.x, bsz.z) * 0.5
					shape_half_h = bsz.y * 0.35
				break
		if spine_axis.length_squared() < 0.0004:
			spine_axis = Vector3.UP

		# Closest distance between ray segment [origin .. origin + norm_dir * capped_dist] and capsule spine
		var best_seg_perp: float = INF
		var best_pt_on_target: Vector3 = hb_center
		for axis_off: float in ([0.0] if shape_half_h <= 0.02 else [-shape_half_h * 0.7, 0.0, shape_half_h * 0.7]):
			var pt: Vector3 = hb_center + spine_axis * axis_off
			var along: float = (pt - origin).dot(norm_dir)
			if along < 0.20 or along > capped_dist:
				continue
			var closest_ray_pt: Vector3 = origin + norm_dir * along
			var dist_to_surface: float = maxf(0.0, closest_ray_pt.distance_to(pt) - shape_rad)
			if dist_to_surface < best_seg_perp:
				best_seg_perp = dist_to_surface
				best_pt_on_target = pt.lerp(closest_ray_pt, clampf(shape_rad / maxf(closest_ray_pt.distance_to(pt), 0.001), 0.0, 0.85))

		if best_seg_perp <= best_perp:
			if has_unobstructed_actor_los(origin, best_pt_on_target, brain):
				best_perp = best_seg_perp
				best_res = {
					"collider": hb_3d,
					"position": best_pt_on_target,
					"normal": -norm_dir,
				}
	return best_res


## Muzzle Flash, Bullet Tracer, Melee Slash Ribbon Trail, Hit SFX & Co-op Broadcast

func _play_local_and_remote_attack_fx(
	weapon_id: String,
	is_ranged: bool,
	muzzle_pos: Vector3,
	end_pos: Vector3,
	did_hit: bool,
	is_heavy_swing: bool = false,
	combo_step: int = 0,
	did_backstab: bool = false,
	swing_dir: Vector3 = Vector3.ZERO
) -> void:
	_spawn_attack_fx_and_sfx(weapon_id, is_ranged, muzzle_pos, end_pos, did_hit, is_heavy_swing, combo_step, did_backstab, swing_dir)
	if ModelLoaderHelper.is_online_multiplayer(self) and is_inside_tree():
		_rpc_play_remote_attack_fx.rpc(weapon_id, is_ranged, muzzle_pos, end_pos, did_hit, is_heavy_swing, combo_step, did_backstab, swing_dir)


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_play_remote_attack_fx(
	weapon_id: String,
	is_ranged: bool,
	muzzle_pos: Vector3,
	end_pos: Vector3,
	did_hit: bool,
	is_heavy_swing: bool = false,
	combo_step: int = 0,
	did_backstab: bool = false,
	swing_dir: Vector3 = Vector3.ZERO
) -> void:
	_spawn_attack_fx_and_sfx(weapon_id, is_ranged, muzzle_pos, end_pos, did_hit, is_heavy_swing, combo_step, did_backstab, swing_dir)


func _spawn_attack_fx_and_sfx(
	weapon_id: String,
	is_ranged: bool,
	muzzle_pos: Vector3,
	end_pos: Vector3,
	did_hit: bool,
	is_heavy_swing: bool = false,
	combo_step: int = 0,
	did_backstab: bool = false,
	swing_dir: Vector3 = Vector3.ZERO
) -> void:
	if is_ranged:
		var shot_sfx: String = "shot_ak47"
		var shot_vol: float = 0.0
		if weapon_id == "silenced_pistol":
			shot_sfx = "shot_silenced"
			shot_vol = -3.5
		elif weapon_id == "barrett_50cal":
			shot_sfx = "shot_barrett"
			shot_vol = 2.5
		ModelLoaderHelper.play_sfx_3d(self, shot_sfx, muzzle_pos, shot_vol, 0.04, false)
		if did_hit:
			ModelLoaderHelper.play_sfx_3d(self, "hit_blade", end_pos, -2.5, 0.08, false)
		_spawn_transient_muzzle_and_tracer(weapon_id, muzzle_pos, end_pos)
	else:
		ModelLoaderHelper.play_sfx_3d(self, "melee_whoosh", muzzle_pos, -0.8 if is_heavy_swing else -2.2, 0.07, false)
		ModelLoaderHelper.play_sfx_3d(self, "melee_swing", muzzle_pos, -3.5, 0.08, false)
		if did_hit:
			var is_sharp: bool = weapon_id in ["knife", "axe", "katana"]
			ModelLoaderHelper.play_sfx_3d(self, "hit_blade" if is_sharp else "hit_ko_thud", end_pos, 0.5 if is_heavy_swing else 0.0, 0.07, false)
		_spawn_pooled_melee_slash_trail(weapon_id, muzzle_pos, end_pos, is_heavy_swing, combo_step, did_backstab, swing_dir)


func _get_or_build_slash_ribbon_mesh() -> ArrayMesh:
	if _slash_ribbon_mesh != null:
		return _slash_ribbon_mesh
	var pooled_v: Variant = ModelLoaderHelper.get_pooled_slash_ribbon_mesh(0.58, 0.12, 74.0, 10, self)
	if pooled_v is ArrayMesh and pooled_v != null:
		_slash_ribbon_mesh = pooled_v as ArrayMesh
		return _slash_ribbon_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 10
	var arc_rad: float = deg_to_rad(74.0)
	var outer_r: float = 0.56
	var inner_r: float = 0.42
	for i: int in range(segs):
		var t0: float = float(i) / float(segs)
		var t1: float = float(i + 1) / float(segs)
		var a0: float = lerpf(-arc_rad * 0.5, arc_rad * 0.5, t0)
		var a1: float = lerpf(-arc_rad * 0.5, arc_rad * 0.5, t1)
		var taper0: float = sin(t0 * PI)
		var taper1: float = sin(t1 * PI)
		var w0: float = lerpf(0.015, outer_r - inner_r, taper0)
		var w1: float = lerpf(0.015, outer_r - inner_r, taper1)
		var p0_out := Vector3(sin(a0) * outer_r, 0.0, -cos(a0) * outer_r)
		var p0_in := Vector3(sin(a0) * (outer_r - w0), 0.0, -cos(a0) * (outer_r - w0))
		var p1_out := Vector3(sin(a1) * outer_r, 0.0, -cos(a1) * outer_r)
		var p1_in := Vector3(sin(a1) * (outer_r - w1), 0.0, -cos(a1) * (outer_r - w1))
		var c0 := Color(1.0, 1.0, 1.0, clampf(0.18 + 0.82 * taper0, 0.0, 1.0))
		var c1 := Color(1.0, 1.0, 1.0, clampf(0.18 + 0.82 * taper1, 0.0, 1.0))
		st.set_color(c0)
		st.add_vertex(p0_in)
		st.set_color(c0)
		st.add_vertex(p0_out)
		st.set_color(c1)
		st.add_vertex(p1_out)

		st.set_color(c0)
		st.add_vertex(p0_in)
		st.set_color(c1)
		st.add_vertex(p1_out)
		st.set_color(c1)
		st.add_vertex(p1_in)
	_slash_ribbon_mesh = st.commit()
	return _slash_ribbon_mesh


func _spawn_pooled_melee_slash_trail(
	weapon_id: String,
	muzzle_pos: Vector3,
	end_pos: Vector3,
	is_heavy_swing: bool,
	combo_step: int,
	did_backstab: bool,
	swing_dir: Vector3 = Vector3.ZERO
) -> Node3D:
	if not is_inside_tree():
		return null
	slash_trail_spawn_count += 1
	var trail: _MeleeSlashTrailFX3D = null
	for fx_var: Variant in _slash_trail_pool:
		if fx_var is _MeleeSlashTrailFX3D and is_instance_valid(fx_var) and not (fx_var as _MeleeSlashTrailFX3D).is_active:
			trail = fx_var as _MeleeSlashTrailFX3D
			break
	if trail == null:
		if _slash_trail_pool.size() < 4:
			trail = _MeleeSlashTrailFX3D.new()
			trail.name = "PooledSlashTrail_%d" % _slash_trail_pool.size()
			trail.top_level = true
			trail.init_mesh(_get_or_build_slash_ribbon_mesh())
			add_child(trail)
			_slash_trail_pool.append(trail)
		else:
			trail = _slash_trail_pool[slash_trail_spawn_count % _slash_trail_pool.size()] as _MeleeSlashTrailFX3D

	# Orient strictly along camera fire_dir (never (end_pos - muzzle_pos), which pitched downward on close/low GuardDog3D hits!)
	var aim_dir: Vector3 = swing_dir.normalized()
	if aim_dir.length_squared() < 0.001 and owner_player != null and owner_player.has_method("_get_aim_direction"):
		aim_dir = (owner_player.call("_get_aim_direction") as Vector3).normalized()
	if aim_dir.length_squared() < 0.001:
		aim_dir = (end_pos - muzzle_pos).normalized()
	if aim_dir.length_squared() < 0.001:
		aim_dir = Vector3.FORWARD
	var anchor_pos: Vector3 = muzzle_pos - aim_dir * 0.12
	if owner_player != null and owner_player.has_method("_get_aim_origin"):
		anchor_pos = (owner_player.call("_get_aim_origin") as Vector3) + Vector3(0.0, -0.06, 0.0)
	trail.trigger_slash(anchor_pos, aim_dir, weapon_id, is_heavy_swing, combo_step, did_backstab, owner_player)
	return trail


func _try_apply_weapon_impulse_to_world_item(
	wi: WorldItem3D,
	weapon_id: String,
	hit_pos: Vector3,
	norm_dir: Vector3
) -> bool:
	if wi == null or not is_instance_valid(wi) or wi.freeze or wi.is_being_carried or wi.is_sold_or_consumed:
		return false
	wi.sleeping = false
	var stats: Dictionary = get_weapon_stats(weapon_id)
	var is_ranged: bool = bool(stats.get("is_ranged", false))
	var launch_spd: float = 4.2
	if weapon_id == "barrett_50cal":
		launch_spd = 7.6
	elif weapon_id in ["hammer", "axe", "bat"]:
		launch_spd = 5.8
	elif weapon_id in ["ak47", "crowbar", "katana", "pan"]:
		launch_spd = 4.8
	if wi.is_heavy_two_handed:
		launch_spd *= 0.28
	var push_dir: Vector3 = (norm_dir + Vector3(0.0, 0.24, 0.0)).normalized()
	var imp: Vector3 = push_dir * clampf(wi.mass * launch_spd, 0.6, 36.0)
	var rel: Vector3 = (hit_pos - wi.global_position).limit_length(0.35)
	wi.apply_impulse(imp, rel)
	var spin_ax: Vector3 = push_dir.cross(Vector3.UP)
	if spin_ax.length_squared() < 0.001:
		spin_ax = Vector3.RIGHT
	wi.apply_torque_impulse(spin_ax.normalized() * clampf(wi.mass * 0.08 * launch_spd, 0.02, 1.2))
	if is_ranged and wi.is_fragile and wi.has_method("apply_impact_dent"):
		wi.apply_impact_dent(6.8)
	ModelLoaderHelper.play_sfx_3d(self, "clutter_rattle", hit_pos, -2.5, 0.08, false)
	return true


func _infer_collider_surface_kind(collider: Object) -> String:
	if collider == null:
		return "concrete"
	if collider is BreakableDoor3D:
		return "wood"
	if collider is CuttableGlass3D:
		return "glass"
	if collider is Node and (collider as Node).is_in_group("physics_clutter"):
		var pk: String = str(collider.get("prop_kind")) if ("prop_kind" in collider) else ""
		if pk == "glass_bottle":
			return "glass"
		if pk == "cardboard_box":
			return "wood"
		if pk == "trash_bin":
			return "metal"
		return "concrete"
	if collider is WorldItem3D:
		var mc: String = (collider as WorldItem3D).material_physics_class
		if mc == "wood":
			return "wood"
		if mc == "glass_electronics":
			return "glass"
		return "metal"
	if collider is Node:
		var nm: String = (collider as Node).name.to_lower()
		if nm.contains("wood") or nm.contains("door") or nm.contains("desk") or nm.contains("cabinet"):
			return "wood"
		if nm.contains("car") or nm.contains("van") or nm.contains("truck") or nm.contains("safe") or nm.contains("metal") or nm.contains("cam"):
			return "metal"
	return "concrete"


func _spawn_transient_muzzle_and_tracer(weapon_id: String, start_pos: Vector3, end_pos: Vector3) -> void:
	if not is_inside_tree():
		return
	var fx_root := _MuzzleAndTracerFX3D.new()
	fx_root.name = "ShotFX"
	fx_root.top_level = true
	add_child(fx_root)
	fx_root.global_position = start_pos
	fx_root.setup_shot(weapon_id, start_pos, end_pos)


## Wave 3: Crisp Combat Hitmarkers, Confirmation SFX, & 3D Impact Spark / Dust Bursts

func _extract_hitbox_npc_brain(collider: Object) -> Node:
	if collider == null or not (collider is Node):
		return null
	var n: Node = collider as Node
	if n.has_method("get_npc_brain"):
		var b: Variant = n.call("get_npc_brain")
		if b is Node and is_instance_valid(b):
			return b as Node
	if n.is_in_group("npc_hitbox") and n.get_parent() != null and n.get_parent().is_in_group("npc"):
		return n.get_parent()
	return null


func _is_npc_brain_incapacitated(npc_brain: Node) -> bool:
	if npc_brain == null or not is_instance_valid(npc_brain):
		return false
	if npc_brain.has_method("is_incapacitated"):
		return bool(npc_brain.call("is_incapacitated"))
	if npc_brain.has_method("is_eliminated") and bool(npc_brain.call("is_eliminated")):
		return true
	if npc_brain.has_method("is_knocked_out") and bool(npc_brain.call("is_knocked_out")):
		return true
	return false


func _is_local_shooter_authority() -> bool:
	if owner_player != null and is_instance_valid(owner_player):
		if owner_player.has_method("is_local_player_authority"):
			return bool(owner_player.call("is_local_player_authority"))
	return true


func _notify_hud_hitmarker(
	tier: String,
	is_headshot: bool,
	is_kill_or_ko: bool,
	was_blocked: bool,
	is_backstab: bool = false,
	is_shove: bool = false
) -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	for hud: Node in get_tree().get_nodes_in_group("hud"):
		if hud == null or not is_instance_valid(hud):
			continue
		if hud.has_method("show_combat_hitmarker"):
			var c_argc: int = ModelLoaderHelper.get_cached_method_arg_count(hud, "show_combat_hitmarker")
			if c_argc >= 4:
				hud.call("show_combat_hitmarker", tier, is_headshot, is_kill_or_ko, was_blocked)
			else:
				hud.call("show_combat_hitmarker", tier)
		elif hud.has_method("show_hitmarker"):
			var h_argc: int = ModelLoaderHelper.get_cached_method_arg_count(hud, "show_hitmarker")
			if h_argc >= 5:
				hud.call("show_hitmarker", is_headshot, is_kill_or_ko, was_blocked, is_backstab, is_shove)
			elif h_argc == 4:
				hud.call("show_hitmarker", is_headshot, is_kill_or_ko, was_blocked, is_backstab)
			else:
				hud.call("show_hitmarker", is_headshot, is_kill_or_ko, was_blocked)


func _process_npc_hitbox_hit_feedback(
	hitbox_node: Node,
	npc_brain: Node,
	weapon_id: String,
	raw_is_head: bool,
	was_incap_before: bool,
	hit_pos: Vector3,
	hit_normal: Vector3,
	hit_ret_var: Variant,
	is_backstab: bool = false,
	is_shove: bool = false
) -> void:
	var hit_ret: Dictionary = hit_ret_var as Dictionary if hit_ret_var is Dictionary else {}
	if bool(hit_ret.get("duplicate_shot", false)):
		return

	var already_dead: bool = bool(hit_ret.get("already_eliminated", false))
	var was_blocked: bool = bool(hit_ret.get("blocked_by_armor", false))
	var effective_head: bool = bool(hit_ret.get("is_head", raw_is_head))
	var eliminated_after: bool = bool(hit_ret.get("eliminated", false))
	var ko_after: bool = bool(hit_ret.get("knocked_out", false))

	# Client-side prediction when forwarding hit to Host so Co-op Clients get zero-latency hitmarkers!
	if bool(hit_ret.get("forwarded_to_host", false)) and npc_brain != null and is_instance_valid(npc_brain):
		var immune_cheap: bool = bool(npc_brain.get("immune_to_cheap_melee_ko")) if ("immune_to_cheap_melee_ko" in npc_brain) else false
		var riot_helm: bool = bool(npc_brain.get("has_riot_helmet")) if ("has_riot_helmet" in npc_brain) else false
		if weapon_id in ["fists", "bat", "pan", "crowbar"] and immune_cheap:
			was_blocked = true
		elif weapon_id == "barrett_50cal" or (weapon_id == "katana" and not riot_helm):
			eliminated_after = true
		elif effective_head and weapon_id in ["silenced_pistol", "ak47"] and not riot_helm:
			eliminated_after = true
		elif weapon_id == "hammer" and not immune_cheap and not was_incap_before:
			ko_after = true

	var is_headshot: bool = effective_head and (not was_blocked) and (not already_dead)
	var is_kill_or_ko: bool = (not was_blocked) and (not already_dead) and (eliminated_after or (ko_after and not was_incap_before))

	var tier: String = "body"
	if was_blocked:
		tier = "armor_deflect"
	elif is_backstab:
		tier = "backstab"
	elif is_headshot:
		tier = "headshot"
	elif is_kill_or_ko:
		tier = "kill_or_ko"
	elif is_shove:
		tier = "shove_stagger"

	spawn_impact_spark_burst(hit_pos, hit_normal, is_headshot or is_backstab, is_kill_or_ko, was_blocked, already_dead)
	if ModelLoaderHelper.is_online_multiplayer(self) and is_inside_tree():
		_rpc_spawn_remote_impact_spark.rpc(hit_pos, hit_normal, is_headshot or is_backstab, is_kill_or_ko, was_blocked, already_dead)

	if already_dead:
		return

	last_hitmarker_state = {
		"weapon_id": weapon_id,
		"tier": tier,
		"is_headshot": is_headshot,
		"is_kill_or_ko": is_kill_or_ko,
		"was_blocked": was_blocked,
		"is_backstab": is_backstab,
		"is_shove": is_shove,
		"hit_pos": hit_pos,
	}

	if _is_local_shooter_authority():
		_notify_hud_hitmarker(tier, is_headshot, is_kill_or_ko, was_blocked, is_backstab, is_shove)
		if was_blocked:
			ModelLoaderHelper.play_sfx_ui(self, "armor_deflect", -1.5)
			ModelLoaderHelper.play_sfx_3d(self, "armor_deflect", hit_pos, -1.5, 0.05, false)
		elif is_headshot or is_kill_or_ko:
			ModelLoaderHelper.play_sfx_ui(self, "headshot_ding", -1.5)
		else:
			ModelLoaderHelper.play_sfx_ui(self, "hitmarker_tick", -2.5)

	npc_hit_confirmed.emit(hitbox_node, is_headshot, is_kill_or_ko, was_blocked, hit_pos)


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_spawn_remote_impact_spark(
	hit_pos: Vector3,
	hit_normal: Vector3,
	is_headshot: bool,
	is_kill_or_ko: bool,
	was_blocked: bool,
	dust_only: bool
) -> void:
	spawn_impact_spark_burst(hit_pos, hit_normal, is_headshot, is_kill_or_ko, was_blocked, dust_only)


func spawn_impact_spark_burst(
	hit_pos: Vector3,
	hit_normal: Vector3 = Vector3.UP,
	is_headshot: bool = false,
	is_kill_or_ko: bool = false,
	was_blocked: bool = false,
	dust_only: bool = false,
	surface_kind: String = "default"
) -> Node3D:
	if not is_inside_tree():
		return null
	impact_spark_spawn_count += 1

	var burst := _ImpactSparkBurst3D.new()
	burst.name = "ImpactSparkFX_%d" % impact_spark_spawn_count
	burst.top_level = true
	burst.setup_burst(hit_normal, is_headshot, is_kill_or_ko, was_blocked, dust_only, surface_kind)
	add_child(burst)
	burst.global_position = hit_pos + (hit_normal.normalized() if hit_normal.length_squared() > 0.0004 else Vector3.UP) * 0.025
	return burst


## 5-Second Red Unshaded no_depth_test Through-Wall Ping (Q key or Hacker Deck)

func ping_from_ray(origin: Vector3, dir: Vector3, max_dist: float = 75.0, duration: float = 5.0) -> Node:
	var world: World3D = _resolve_world_3d()
	if world == null:
		return null
	var norm_dir: Vector3 = dir.normalized()
	var excluded: Array[RID] = []
	if owner_player is CollisionObject3D:
		excluded.append((owner_player as CollisionObject3D).get_rid())

	var q := PhysicsRayQueryParameters3D.create(
		origin,
		origin + norm_dir * max_dist,
		LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_NPC_HITBOX
	)
	q.collide_with_areas = true
	q.collide_with_bodies = true
	q.exclude = excluded

	var res: Dictionary = world.direct_space_state.intersect_ray(q)
	var max_los_dist: float = max_dist
	if not res.is_empty() and res.has("position"):
		max_los_dist = minf(max_dist, origin.distance_to(res["position"] as Vector3) + 0.15)
	if not res.is_empty():
		var col: Object = res.get("collider")
		if col is Node:
			var target_node: Node = col as Node
			if target_node.has_method("get_npc_brain"):
				var brain: Variant = target_node.call("get_npc_brain")
				if brain is Node:
					target_node = brain as Node
			if target_node.is_in_group("pingable") or target_node.is_in_group("npc") or target_node.is_in_group("security_camera"):
				ModelLoaderHelper.play_sfx_ui(self, "ping_mark", -2.0)
				apply_ping_outline(target_node, duration)
				return target_node
	var aimed_laser_ping: LaserTripwire3D = _find_aimed_laser_tripwire_by_beam(origin, norm_dir, max_los_dist)
	if aimed_laser_ping != null:
		ModelLoaderHelper.play_sfx_ui(self, "ping_mark", -2.0)
		apply_ping_outline(aimed_laser_ping, duration)
		return aimed_laser_ping
	return null


func apply_ping_outline(target: Node, duration: float = 5.0) -> bool:
	if target == null or not is_instance_valid(target):
		return false

	var resolved: Node = target
	if resolved.has_method("get_npc_brain"):
		var brain: Variant = resolved.call("get_npc_brain")
		if brain is Node and brain != null:
			resolved = brain as Node

	resolved.set_meta("ping_highlight_active", true)
	if resolved.has_method("apply_ping_highlight"):
		resolved.call("apply_ping_highlight", duration)

	var ping_mat := StandardMaterial3D.new()
	ping_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ping_mat.no_depth_test = true
	ping_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ping_mat.albedo_color = Color(1.0, 0.12, 0.12, 0.60)
	ping_mat.grow = true
	ping_mat.grow_amount = 0.032
	_apply_overlay_to_meshes(resolved, ping_mat)

	var marker: Node = resolved.get_node_or_null("PingHighlight")
	if marker == null:
		marker = Node3D.new()
		marker.name = "PingHighlight"
		resolved.add_child(marker)

	if resolved.is_inside_tree() and resolved.get_tree() != null:
		var tree_ref: SceneTree = resolved.get_tree()
		var weak_target: WeakRef = weakref(resolved)
		tree_ref.create_timer(maxf(duration, 0.1)).timeout.connect(func() -> void:
			var tgt: Object = weak_target.get_ref()
			if tgt is Node and is_instance_valid(tgt):
				var n: Node = tgt as Node
				n.set_meta("ping_highlight_active", false)
				_apply_overlay_to_meshes(n, null)
				var mk: Node = n.get_node_or_null("PingHighlight")
				if mk != null:
					mk.queue_free()
		)

	target_pinged.emit(resolved, duration)
	return true


func apply_ping_highlight(target: Node, duration: float = 5.0) -> bool:
	return apply_ping_outline(target, duration)


func ping_target(target: Node, duration: float = 5.0) -> bool:
	return apply_ping_outline(target, duration)


## Hacker Deck Lv1 & Lv2 Operations + Wave 5 Multi-Tier Bank Card POS Swiper

func _find_aimed_laser_tripwire_by_beam(
	origin: Vector3,
	dir: Vector3,
	max_los_dist: float = 26.0
) -> LaserTripwire3D:
	if not is_inside_tree() or get_tree() == null:
		return null
	var best_lt: LaserTripwire3D = null
	var best_d: float = 0.34
	for node: Node in get_tree().get_nodes_in_group("laser_tripwire"):
		if not (node is LaserTripwire3D) or not is_instance_valid(node):
			continue
		var lt: LaserTripwire3D = node as LaserTripwire3D
		if lt.is_disabled or not lt.is_inside_tree():
			continue
		var d: float = lt.get_closest_beam_distance_to_ray(origin, dir, max_los_dist)
		if d <= best_d:
			best_d = d
			best_lt = lt
	return best_lt


func _get_default_card_base_value(card_item_id: String) -> int:
	var reg: Node = ModelLoaderHelper.get_autoload(self, "GameRegistry")
	if reg != null and reg.has_method("get_item"):
		var idef: Variant = reg.call("get_item", card_item_id)
		if idef != null and "base_value" in idef and int(idef.get("base_value")) > 0:
			return int(idef.get("base_value"))
	match card_item_id:
		"debit_card":
			return 85
		"gold_card":
			return 210
		"black_card":
			return 380
		_:
			return 130


func _is_owner_live_input() -> bool:
	if owner_player != null and is_instance_valid(owner_player) and "_is_live_input_interaction" in owner_player:
		return bool(owner_player.get("_is_live_input_interaction"))
	return false


func _find_hotbar_bank_card_entry(peer_id: int) -> Dictionary:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null:
		return {}
	var hb_items: Array = []
	if pps.has_method("get_hotbar_items"):
		var raw_hb: Variant = pps.call("get_hotbar_items", peer_id)
		if raw_hb is Array:
			hb_items = raw_hb as Array

	# Priority order: black_card > gold_card > bank_card > debit_card
	for tier_id: String in ["black_card", "gold_card", "bank_card", "debit_card"]:
		for idx: int in range(hb_items.size()):
			if str(hb_items[idx]) == tier_id:
				var hidden_bal: int = -1
				if owner_player != null and "_slot_item_metadata" in owner_player:
					var meta_dict: Variant = owner_player.get("_slot_item_metadata")
					if meta_dict is Dictionary and (meta_dict as Dictionary).has(idx):
						var entry_meta: Variant = (meta_dict as Dictionary)[idx]
						if entry_meta is Dictionary and str((entry_meta as Dictionary).get("item_id", "")) == tier_id:
							hidden_bal = int((entry_meta as Dictionary).get("card_hidden_balance", -1))
				return {"card_id": tier_id, "slot_idx": idx, "hidden_balance": hidden_bal}
		if pps.has_method("has_hotbar_item") and bool(pps.call("has_hotbar_item", peer_id, tier_id)):
			return {"card_id": tier_id, "slot_idx": -1, "hidden_balance": -1}
	return {}


func _try_open_live_pos_swiper(
	card_id: String,
	peer_id: int,
	slot_idx: int = -1,
	hidden_bal: int = -1,
	world_card: Node = null
) -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
	if mg == null:
		return false

	var weak_wc: WeakRef = weakref(world_card) if world_card != null else null
	var on_done := func(success: bool, charged_amount: int) -> void:
		var wc_node: Node = (weak_wc.get_ref() as Node) if (weak_wc != null and weak_wc.get_ref() is Node) else null
		complete_pos_card_charge(peer_id, card_id, charged_amount if success else 0, not success, slot_idx, wc_node)

	for fn_name: String in ["open_pos_card_swiper", "open_pos_swiper", "start_pos_card_swiper"]:
		if mg.has_method(fn_name):
			var argc: int = ModelLoaderHelper.get_cached_method_arg_count(mg, fn_name)
			if argc >= 5:
				mg.call(fn_name, card_id, peer_id, slot_idx, hidden_bal, on_done)
			elif argc == 4:
				mg.call(fn_name, card_id, peer_id, slot_idx, hidden_bal)
			elif argc == 3:
				mg.call(fn_name, card_id, peer_id, slot_idx)
			elif argc == 2:
				mg.call(fn_name, card_id, peer_id)
			else:
				mg.call(fn_name, card_id)
			return true
	return false


func complete_pos_card_charge(
	peer_id: int,
	card_item_id: String,
	charged_amount: int,
	locked_out: bool = false,
	slot_idx: int = -1,
	world_card: Node = null
) -> bool:
	if world_card != null and is_instance_valid(world_card) and world_card.has_method("consume_and_despawn_authoritative"):
		world_card.call("consume_and_despawn_authoritative", peer_id, false)
	else:
		var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
		if pps != null:
			var removed_at_slot: bool = false
			if slot_idx >= 0 and pps.has_method("get_hotbar_items") and pps.has_method("remove_hotbar_item_at"):
				var hb_arr: Variant = pps.call("get_hotbar_items", peer_id)
				if hb_arr is Array and slot_idx < (hb_arr as Array).size() and str((hb_arr as Array)[slot_idx]) == card_item_id:
					pps.call("remove_hotbar_item_at", peer_id, slot_idx)
					removed_at_slot = true
			if not removed_at_slot and pps.has_method("remove_hotbar_item"):
				pps.call("remove_hotbar_item", peer_id, card_item_id)
		if owner_player != null and is_instance_valid(owner_player):
			if slot_idx >= 0 and "_slot_item_metadata" in owner_player:
				var m_dict: Variant = owner_player.get("_slot_item_metadata")
				if m_dict is Dictionary:
					(m_dict as Dictionary).erase(slot_idx)
			if owner_player.has_method("refresh_from_profile"):
				owner_player.call("refresh_from_profile")

	if locked_out or charged_amount <= 0:
		ModelLoaderHelper.play_sfx_ui(self, "pos_denied", -1.5)
		_notify_owner("Thẻ ngân hàng bị KHÓA sau 3 lần quẹt quá số dư ($0)!")
		hacker_action_performed.emit("bank_card_locked", null, 0)
		return false

	ModelLoaderHelper.play_sfx_ui(self, "cash_lever", -1.5)
	ModelLoaderHelper.process_loot_sale(self, charged_amount)
	ModelLoaderHelper.record_heist_stat(self, "loot_sold_or_secured_value", float(charged_amount))
	ModelLoaderHelper.record_heist_stat(self, "items_stolen_count", 1.0)
	_notify_owner("Đã quẹt rút nóng POS thành công: +%d$ Quota!" % charged_amount)
	hacker_action_performed.emit("cashout_bank_card", null, charged_amount)
	return true


func use_hacker_deck_primary(origin: Vector3, dir: Vector3) -> bool:
	var peer_id: int = _get_owner_peer_id()
	var hacker_lv: int = ModelLoaderHelper.get_skill_level(self, peer_id, "hacker_lv")
	if hacker_lv < 1:
		_notify_owner("Cần Skill Hacker Cấp 1 để dùng Máy tính công nghệ cao!")
		return false

	var is_live: bool = _is_owner_live_input()
	var world: World3D = _resolve_world_3d()
	if world != null:
		var excluded: Array[RID] = []
		if owner_player is CollisionObject3D:
			excluded.append((owner_player as CollisionObject3D).get_rid())
		var q := PhysicsRayQueryParameters3D.create(
			origin,
			origin + dir.normalized() * 26.0,
			LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_NPC_HITBOX | LAYER_LOOT_LIGHT
		)
		q.collide_with_areas = true
		q.collide_with_bodies = true
		q.exclude = excluded
		var res: Dictionary = world.direct_space_state.intersect_ray(q)
		if not res.is_empty():
			var col: Object = res.get("collider")
			if col is SecurityCamera3D:
				var cam: SecurityCamera3D = col as SecurityCamera3D
				if cam.hack_disable(peer_id, hacker_lv):
					apply_ping_outline(cam, 5.0)
					_notify_owner("Đã vô hiệu hóa Camera an ninh!")
					hacker_action_performed.emit("disable_camera", cam, 0)
					return true
			elif col is SmokeDetector3D:
				var sdet: SmokeDetector3D = col as SmokeDetector3D
				if sdet.hack_disable(peer_id, hacker_lv):
					apply_ping_outline(sdet, 5.0)
					_notify_owner("Đã hack tắt Đầu Báo Khói Trần Nhà từ xa!")
					hacker_action_performed.emit("disable_smoke_detector", sdet, 0)
					return true
			elif col is LaserTripwire3D:
				var ltrip: LaserTripwire3D = col as LaserTripwire3D
				if ltrip.hack_disable(peer_id, hacker_lv):
					apply_ping_outline(ltrip, 5.0)
					_notify_owner("Đã hack vô hiệu hóa Hàng Rào Laser An Ninh!")
					hacker_action_performed.emit("disable_laser_tripwire", ltrip, 0)
					return true
			elif col is WorldItem3D:
				var wi: WorldItem3D = col as WorldItem3D
				if ModelLoaderHelper.is_bank_card_item(self, wi.item_id):
					if is_live and _try_open_live_pos_swiper(wi.item_id, peer_id, -1, wi.get_or_roll_card_balance(), wi):
						return true
					var payout: int = maxi(wi.get_effective_value(), _get_default_card_base_value(wi.item_id))
					wi.consume_and_despawn_authoritative(peer_id, false)
					ModelLoaderHelper.play_sfx_ui(self, "cash_lever", -2.0)
					ModelLoaderHelper.process_loot_sale(self, payout)
					ModelLoaderHelper.record_heist_stat(self, "loot_sold_or_secured_value", float(payout))
					ModelLoaderHelper.record_heist_stat(self, "items_stolen_count", 1.0)
					_notify_owner("Đã quẹt rút nóng Thẻ ngân hàng: +%d$ Quota!" % payout)
					hacker_action_performed.emit("cashout_bank_card", null, payout)
					return true
				elif wi.item_id == "crypto_wallet":
					if hacker_lv < 2:
						_notify_owner("Cần Skill Hacker Cấp 2 để giải mã Ví Crypto!")
						return false
					var crypto_payout: int = roundi(float(maxi(wi.get_effective_value(), 320)) * 1.5)
					wi.consume_and_despawn_authoritative(peer_id, false)
					ModelLoaderHelper.play_sfx_ui(self, "cash_lever", -1.0)
					ModelLoaderHelper.process_loot_sale(self, crypto_payout)
					ModelLoaderHelper.record_heist_stat(self, "loot_sold_or_secured_value", float(crypto_payout))
					ModelLoaderHelper.record_heist_stat(self, "items_stolen_count", 1.0)
					_notify_owner("Đã hack Ví Crypto thành công: +%d$ Quota!" % crypto_payout)
					hacker_action_performed.emit("hack_crypto_wallet", null, crypto_payout)
					return true
			elif col is Node:
				var n: Node = col as Node
				if n.is_in_group("pingable") or n.is_in_group("npc") or n.has_method("get_npc_brain"):
					ModelLoaderHelper.play_sfx_ui(self, "ping_mark", -2.0)
					apply_ping_outline(n, 5.0)
					_notify_owner("Đã Ping đánh dấu mục tiêu xuyên tường (5s)!")
					hacker_action_performed.emit("ping", n, 0)
					return true

		# Allow hacking an active LaserTripwire3D by aiming directly at its red beam across an archway!
		var max_los_dist: float = 26.0
		if not res.is_empty() and res.has("position"):
			max_los_dist = minf(26.0, origin.distance_to(res["position"] as Vector3) + 0.15)
		var aimed_laser: LaserTripwire3D = _find_aimed_laser_tripwire_by_beam(origin, dir, max_los_dist)
		if aimed_laser != null and aimed_laser.hack_disable(peer_id, hacker_lv):
			apply_ping_outline(aimed_laser, 5.0)
			_notify_owner("Đã hack vô hiệu hóa Hàng Rào Laser An Ninh!")
			hacker_action_performed.emit("disable_laser_tripwire", aimed_laser, 0)
			return true

	if is_live:
		var card_entry: Dictionary = _find_hotbar_bank_card_entry(peer_id)
		if not card_entry.is_empty():
			if _try_open_live_pos_swiper(
				str(card_entry["card_id"]),
				peer_id,
				int(card_entry["slot_idx"]),
				int(card_entry["hidden_balance"]),
				null
			):
				return true

	return hack_cashout_from_hotbar(peer_id)


func hack_cashout_from_hotbar(peer_id: int = 1) -> bool:
	var hacker_lv: int = ModelLoaderHelper.get_skill_level(self, peer_id, "hacker_lv")
	if hacker_lv < 1:
		return false
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null:
		return false

	if hacker_lv >= 2 and pps.has_method("has_hotbar_item") and bool(pps.call("has_hotbar_item", peer_id, "crypto_wallet")):
		pps.call("remove_hotbar_item", peer_id, "crypto_wallet")
		var payout_crypto: int = 480
		ModelLoaderHelper.play_sfx_ui(self, "cash_lever", -1.0)
		ModelLoaderHelper.process_loot_sale(self, payout_crypto)
		ModelLoaderHelper.record_heist_stat(self, "loot_sold_or_secured_value", float(payout_crypto))
		ModelLoaderHelper.record_heist_stat(self, "items_stolen_count", 1.0)
		if owner_player != null and owner_player.has_method("refresh_from_profile"):
			owner_player.call("refresh_from_profile")
		_notify_owner("Đã giải mã Ví Crypto trong túi: +%d$ Quota!" % payout_crypto)
		hacker_action_performed.emit("hack_crypto_wallet", null, payout_crypto)
		return true

	if pps.has_method("has_hotbar_item"):
		for card_id: String in ["black_card", "gold_card", "bank_card", "debit_card"]:
			if bool(pps.call("has_hotbar_item", peer_id, card_id)):
				pps.call("remove_hotbar_item", peer_id, card_id)
				var payout_card: int = _get_default_card_base_value(card_id)
				ModelLoaderHelper.play_sfx_ui(self, "cash_lever", -2.0)
				ModelLoaderHelper.process_loot_sale(self, payout_card)
				ModelLoaderHelper.record_heist_stat(self, "loot_sold_or_secured_value", float(payout_card))
				ModelLoaderHelper.record_heist_stat(self, "items_stolen_count", 1.0)
				if owner_player != null and owner_player.has_method("refresh_from_profile"):
					owner_player.call("refresh_from_profile")
				_notify_owner("Đã quẹt rút tiền Thẻ ngân hàng: +%d$ Quota!" % payout_card)
				hacker_action_performed.emit("cashout_bank_card", null, payout_card)
				return true

	if pps.has_method("has_hotbar_item") and bool(pps.call("has_hotbar_item", peer_id, "crypto_wallet")) and hacker_lv < 2:
		_notify_owner("Cần Skill Hacker Cấp 2 để hack Ví Crypto!")
	return false


func use_hacker_deck_secondary_fake_alarm(origin: Vector3, dir: Vector3) -> bool:
	var peer_id: int = _get_owner_peer_id()
	var hacker_lv: int = ModelLoaderHelper.get_skill_level(self, peer_id, "hacker_lv")
	if hacker_lv < 2:
		_notify_owner("Cần Skill Hacker Cấp 2 để kích hoạt Báo Động Giả!")
		return false

	var world: World3D = _resolve_world_3d()
	if world == null:
		return false
	var excluded: Array[RID] = []
	if owner_player is CollisionObject3D:
		excluded.append((owner_player as CollisionObject3D).get_rid())
	var q := PhysicsRayQueryParameters3D.create(
		origin,
		origin + dir.normalized() * 32.0,
		LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	)
	q.collide_with_bodies = true
	q.exclude = excluded
	var res: Dictionary = world.direct_space_state.intersect_ray(q)
	if res.is_empty():
		return false
	var col: Object = res.get("collider")
	if col is SecurityCamera3D:
		var cam: SecurityCamera3D = col as SecurityCamera3D
		if cam.trigger_fake_alarm(peer_id):
			_notify_owner("Đã kích hoạt Báo Động Giả tại Camera để dụ bảo vệ/cảnh sát!")
			hacker_action_performed.emit("fake_camera_alarm", cam, 0)
			return true
	return false


func use_signal_cloner_ray(origin: Vector3, dir: Vector3) -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	var peer_id: int = _get_owner_peer_id()
	var norm_dir: Vector3 = dir.normalized()
	if norm_dir.length_squared() < 0.0001:
		norm_dir = Vector3.FORWARD

	# 1. Direct RF Key-Fob Relay Scan (<= 9.5m through windows/walls toward a StealableCar3D!)
	var best_car: Node3D = null
	var best_score: float = INF
	for c_node: Node in get_tree().get_nodes_in_group("stealable_car"):
		if not (c_node is Node3D) or not is_instance_valid(c_node) or not (c_node as Node3D).is_inside_tree():
			continue
		if bool(c_node.get("is_sold")) or bool(c_node.get("is_being_stripped")):
			continue
		var c3d: Node3D = c_node as Node3D
		var c_pt: Vector3 = c3d.global_position + Vector3(0.0, 0.75, 0.0)
		var d: float = origin.distance_to(c_pt)
		if d > 9.5:
			continue
		var dot_val: float = norm_dir.dot((c_pt - origin) / maxf(d, 0.05))
		if d > 3.2 and dot_val < 0.32:
			continue
		var already_cloned: bool = bool(c_node.get("is_signal_cloned"))
		var score: float = d - dot_val * 2.5 + (25.0 if already_cloned else 0.0)
		if score < best_score:
			best_score = score
			best_car = c3d

	# 2. Through-Window Resident Keyfob Relay (<= 9.5m from house owner -> relays to nearest parked StealableCar3D <= 28m!)
	if best_car == null:
		var relay_resident: Node3D = null
		var best_res_d: float = 9.5
		for n_node: Node in get_tree().get_nodes_in_group("npc"):
			if not (n_node is Node3D) or not is_instance_valid(n_node) or not (n_node as Node3D).is_inside_tree():
				continue
			var n3d: Node3D = n_node as Node3D
			var n_pt: Vector3 = n3d.global_position + Vector3(0.0, 1.0, 0.0)
			var nd: float = origin.distance_to(n_pt)
			if nd <= best_res_d and norm_dir.dot((n_pt - origin) / maxf(nd, 0.05)) >= 0.38:
				best_res_d = nd
				relay_resident = n3d
		if relay_resident != null:
			var res_house: String = str(relay_resident.get("house_id")) if ("house_id" in relay_resident) else ""
			var best_car_d: float = 28.0
			for c_node2: Node in get_tree().get_nodes_in_group("stealable_car"):
				if not (c_node2 is Node3D) or not is_instance_valid(c_node2) or not (c_node2 as Node3D).is_inside_tree():
					continue
				if bool(c_node2.get("is_sold")) or bool(c_node2.get("is_being_stripped")):
					continue
				var c3d2: Node3D = c_node2 as Node3D
				var cd: float = relay_resident.global_position.distance_to(c3d2.global_position)
				var c_house: String = str(c_node2.get("linked_house_id")) if ("linked_house_id" in c_node2) else ""
				if not res_house.is_empty() and c_house == res_house:
					best_car = c3d2
					break
				if cd <= best_car_d:
					best_car_d = cd
					best_car = c3d2

	if best_car == null or not best_car.has_method("clone_key_fob_signal"):
		ModelLoaderHelper.play_sfx_ui(self, "reload_click", -5.0)
		_notify_owner("Không bắt được sóng Khóa Từ RF trong tầm 9.5m — Hãy đứng gần xe hơi hoặc cửa sổ chủ nhà!")
		return false

	var ok: bool = bool(best_car.call("clone_key_fob_signal", peer_id))
	if ok:
		apply_ping_outline(best_car, 8.0)
		if owner_player != null and owner_player.has_method("play_viewmodel_attack_anim"):
			owner_player.call("play_viewmodel_attack_anim", "signal_cloner", false)
		var car_lbl: String = str(best_car.get("display_name_vi")) if ("display_name_vi" in best_car) else "Xe hơi"
		_notify_owner("Đã sao chép sóng Khóa Từ RF (%s) — Mở cửa lái êm 0 tiếng ồn!" % car_lbl)
		hacker_action_performed.emit("signal_clone_car", best_car, 0)
	return ok


func use_micro_camera_ray(origin: Vector3, dir: Vector3) -> Node3D:
	var world: World3D = _resolve_world_3d()
	if world == null:
		return null
	var norm_dir: Vector3 = dir.normalized()
	if norm_dir.length_squared() < 0.0001:
		norm_dir = Vector3.FORWARD
	var excluded: Array[RID] = []
	if owner_player is CollisionObject3D:
		excluded.append((owner_player as CollisionObject3D).get_rid())

	var q := PhysicsRayQueryParameters3D.create(
		origin,
		origin + norm_dir * 3.2,
		LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	)
	q.collide_with_bodies = true
	q.collide_with_areas = false
	q.exclude = excluded
	var hit: Dictionary = world.direct_space_state.intersect_ray(q)
	if hit.is_empty():
		_notify_owner("Hãy nhắm gần vào Hộp thư hoặc Tường nhà (<= 3.2m) để gắn Camera Siêu Nhỏ!")
		return null

	var col: Variant = hit.get("collider")
	if col is Node and (col as Node).is_in_group("micro_camera") and not bool((col as Node).get("is_planted")):
		if (col as Node).has_method("try_plant_from_player") and bool((col as Node).call("try_plant_from_player", owner_player)):
			return col as Node3D
		return null

	var peer_id: int = _get_owner_peer_id()
	var consumed: bool = false
	if owner_player != null and owner_player.has_method("consume_hotbar_item_by_id"):
		consumed = bool(owner_player.call("consume_hotbar_item_by_id", "micro_camera"))
	else:
		var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
		if pps != null and pps.has_method("remove_hotbar_item"):
			consumed = bool(pps.call("remove_hotbar_item", peer_id, "micro_camera"))
	if not consumed:
		return null

	var cam_ps: PackedScene = load("res://entities/security/micro_camera_3d.tscn") as PackedScene
	var target_parent: Node = (
		get_tree().current_scene
		if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null)
		else (owner_player.get_parent() if owner_player != null else get_parent())
	)
	if cam_ps == null or target_parent == null:
		return null

	var hit_pos: Vector3 = hit["position"] as Vector3
	var hit_nrm: Vector3 = (hit.get("normal", -norm_dir) as Vector3).normalized()
	if hit_nrm.length_squared() < 0.01:
		hit_nrm = -norm_dir

	var cam_inst: Node3D = cam_ps.instantiate() as Node3D
	cam_inst.name = "PlantedMicroCamera_%d_%d" % [peer_id, Time.get_ticks_msec()]
	cam_inst.set("is_dynamic_wall_plant", true)
	cam_inst.set("house_id", _infer_nearest_house_id(hit_pos))
	target_parent.add_child(cam_inst)
	cam_inst.global_position = hit_pos + hit_nrm * 0.04
	var look_tgt: Vector3 = cam_inst.global_position + hit_nrm
	if absf(hit_nrm.dot(Vector3.UP)) < 0.96:
		cam_inst.look_at(look_tgt, Vector3.UP)
	if cam_inst.has_method("plant_camera_authoritative"):
		cam_inst.call("plant_camera_authoritative", peer_id, owner_player)
	return cam_inst


func _infer_nearest_house_id(world_pt: Vector3) -> String:
	if not is_inside_tree() or get_tree() == null:
		return "house_1"
	var best_id: String = "house_1"
	var best_d: float = 26.0
	for grp: String in ["micro_camera", "smart_alarm_box", "spare_key_pickup"]:
		for n: Node in get_tree().get_nodes_in_group(grp):
			if n is Node3D and is_instance_valid(n) and (n as Node3D).is_inside_tree() and ("house_id" in n):
				var hid: String = str(n.get("house_id"))
				var d: float = world_pt.distance_to((n as Node3D).global_position)
				if not hid.is_empty() and d < best_d:
					best_d = d
					best_id = hid
	return best_id


func _consume_or_auto_reload_ammo(weapon_id: String, stats: Dictionary) -> bool:
	var ammo_type: String = str(stats.get("ammo_type", ""))
	if ammo_type.is_empty():
		return true

	var peer_id: int = _get_owner_peer_id()
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("consume_magazine_ammo"):
		if bool(pps.call("consume_magazine_ammo", peer_id, weapon_id, 1)):
			return true
		if try_reload_weapon(weapon_id):
			return bool(pps.call("consume_magazine_ammo", peer_id, weapon_id, 1))
		return false

	var cur_local: int = int(_fallback_local_mag.get(weapon_id, 0))
	if cur_local > 0:
		_fallback_local_mag[weapon_id] = cur_local - 1
		return true
	return false


func _get_muzzle_world_pos() -> Vector3:
	if owner_player != null:
		if owner_player.has_method("get_muzzle_world_position"):
			return owner_player.call("get_muzzle_world_position")
		return owner_player.global_position + Vector3(0.0, 1.42, 0.0)
	return global_position


func _get_owner_peer_id() -> int:
	if owner_player != null and "peer_id" in owner_player:
		return int(owner_player.get("peer_id"))
	return 1


func _notify_owner(msg: String) -> void:
	if owner_player != null and owner_player.has_method("notify_message"):
		owner_player.call("notify_message", msg)


func _resolve_world_3d() -> World3D:
	if is_inside_tree():
		var w: World3D = get_world_3d()
		if w != null:
			return w
	if owner_player != null and owner_player.is_inside_tree():
		return owner_player.get_world_3d()
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree and (main_loop as SceneTree).root != null:
		return (main_loop as SceneTree).root.world_3d
	return null


func _apply_overlay_to_meshes(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_overlay = mat
	for child in node.get_children():
		_apply_overlay_to_meshes(child, mat)


class _MuzzleAndTracerFX3D extends Node3D:
	const LIFETIME_SEC: float = 0.075
	var _elapsed: float = 0.0
	var _flash_light: OmniLight3D = null
	var _base_energy: float = 2.0

	func setup_shot(weapon_id: String, start_pos: Vector3, end_pos: Vector3) -> void:
		_base_energy = 0.65 if weapon_id == "silenced_pistol" else (3.8 if weapon_id == "barrett_50cal" else 2.4)
		if DisplayServer.get_name() != "headless":
			_flash_light = OmniLight3D.new()
			_flash_light.shadow_enabled = false
			_flash_light.light_color = Color(1.0, 0.76, 0.30)
			_flash_light.light_energy = _base_energy
			_flash_light.omni_range = 2.2 if weapon_id == "silenced_pistol" else (6.8 if weapon_id == "barrett_50cal" else 4.4)
			add_child(_flash_light)

		if weapon_id != "silenced_pistol":
			var flash_mesh := MeshInstance3D.new()
			var fm := SphereMesh.new()
			var rad: float = 0.13 if weapon_id == "barrett_50cal" else 0.075
			fm.radius = rad
			fm.height = rad * 2.0
			fm.radial_segments = 6
			fm.rings = 3
			flash_mesh.mesh = fm
			var fmat := StandardMaterial3D.new()
			fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			fmat.albedo_color = Color(1.0, 0.85, 0.35, 0.92)
			fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			flash_mesh.material_override = fmat
			add_child(flash_mesh)

		var dist: float = start_pos.distance_to(end_pos)
		if dist > 0.35:
			var tracer := MeshInstance3D.new()
			var bm := BoxMesh.new()
			var thick: float = 0.038 if weapon_id == "barrett_50cal" else 0.016
			bm.size = Vector3(thick, thick, minf(dist, 55.0))
			tracer.mesh = bm
			var tmat := StandardMaterial3D.new()
			tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			tmat.albedo_color = Color(1.0, 0.55, 0.16, 0.88) if weapon_id == "barrett_50cal" else Color(1.0, 0.90, 0.45, 0.72)
			tracer.material_override = tmat
			add_child(tracer)
			var mid_pt: Vector3 = start_pos + (end_pos - start_pos).normalized() * (minf(dist, 55.0) * 0.5)
			tracer.global_position = mid_pt
			if absf((end_pos - start_pos).normalized().dot(Vector3.UP)) < 0.99:
				tracer.look_at(end_pos, Vector3.UP)

	func _process(delta: float) -> void:
		_elapsed += delta
		if _flash_light != null and is_instance_valid(_flash_light):
			var fade: float = clampf(1.0 - (_elapsed / LIFETIME_SEC), 0.0, 1.0)
			_flash_light.light_energy = _base_energy * fade
		if _elapsed >= LIFETIME_SEC:
			queue_free()


class _ImpactSparkBurst3D extends Node3D:
	var lifetime: float = 0.22
	var _elapsed: float = 0.0
	var _particles: Array[Dictionary] = []
	var _flash_light: OmniLight3D = null

	func _ready() -> void:
		add_to_group("impact_spark_fx")

	func setup_burst(
		hit_normal: Vector3,
		is_headshot: bool,
		is_kill_or_ko: bool,
		was_blocked: bool,
		dust_only: bool,
		surface_kind: String = "default"
	) -> void:
		var nrm: Vector3 = hit_normal.normalized() if hit_normal.length_squared() > 0.0004 else Vector3.UP
		var ref_up: Vector3 = Vector3.UP if absf(nrm.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
		var tang_a: Vector3 = nrm.cross(ref_up).normalized()
		var tang_b: Vector3 = nrm.cross(tang_a).normalized()

		var spark_color: Color = Color(1.0, 0.80, 0.28, 0.95)
		var dust_color: Color = Color(0.78, 0.74, 0.68, 0.65)
		if was_blocked:
			spark_color = Color(0.42, 0.88, 1.0, 0.98)
			dust_color = Color(0.70, 0.82, 0.94, 0.62)
		elif is_headshot:
			spark_color = Color(1.0, 0.30, 0.24, 0.98)
			dust_color = Color(1.0, 0.76, 0.30, 0.82)
		elif is_kill_or_ko:
			spark_color = Color(1.0, 0.88, 0.32, 0.98)
		elif surface_kind == "wood":
			spark_color = Color(0.72, 0.48, 0.24, 0.94)
			dust_color = Color(0.64, 0.48, 0.32, 0.72)
		elif surface_kind == "metal":
			spark_color = Color(1.0, 0.88, 0.44, 0.98)
			dust_color = Color(0.72, 0.74, 0.78, 0.58)
		elif surface_kind == "glass":
			spark_color = Color(0.62, 0.92, 1.0, 0.95)
			dust_color = Color(0.78, 0.94, 1.0, 0.65)
		elif dust_only:
			spark_color = Color(0.95, 0.80, 0.48, 0.88)
			dust_color = Color(0.74, 0.71, 0.66, 0.72)

		var spark_mat := StandardMaterial3D.new()
		spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		spark_mat.albedo_color = spark_color

		var dust_mat := StandardMaterial3D.new()
		dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dust_mat.albedo_color = dust_color

		var spark_mesh := BoxMesh.new()
		spark_mesh.size = Vector3(0.026, 0.026, 0.095 if (is_headshot or is_kill_or_ko or was_blocked) else 0.068)

		var dust_mesh := BoxMesh.new()
		dust_mesh.size = Vector3(0.052, 0.052, 0.052)

		var dirs: Array[Vector3] = [
			(nrm + tang_a * 0.65 + tang_b * 0.25).normalized(),
			(nrm - tang_a * 0.60 + tang_b * 0.35).normalized(),
			(nrm + tang_a * 0.20 - tang_b * 0.68).normalized(),
			(nrm - tang_a * 0.45 - tang_b * 0.48).normalized(),
			(nrm + Vector3(0.0, 0.45, 0.0)).normalized(),
		]
		if is_headshot or is_kill_or_ko or was_blocked:
			dirs.append((nrm + tang_a * 0.85).normalized())
			dirs.append((nrm - tang_b * 0.85).normalized())

		var speed_scale: float = 4.2 if (is_headshot or is_kill_or_ko or was_blocked) else (2.6 if dust_only else 3.3)
		for i: int in range(dirs.size()):
			var mi := MeshInstance3D.new()
			var is_dust: bool = (dust_only and i >= 2) or (i == dirs.size() - 1)
			mi.mesh = dust_mesh if is_dust else spark_mesh
			mi.material_override = dust_mat if is_dust else spark_mat
			add_child(mi)
			var vel: Vector3 = dirs[i] * (speed_scale * (0.65 if is_dust else (0.85 + float(i % 3) * 0.22)))
			if not is_dust and vel.length_squared() > 0.01 and absf(vel.normalized().dot(Vector3.UP)) < 0.98:
				mi.basis = Basis.looking_at(vel.normalized(), Vector3.UP)
			_particles.append({"node": mi, "vel": vel, "is_dust": is_dust})

		if DisplayServer.get_name() != "headless" and not dust_only:
			_flash_light = OmniLight3D.new()
			_flash_light.shadow_enabled = false
			_flash_light.light_color = spark_color
			_flash_light.light_energy = 1.65 if (is_headshot or was_blocked) else 1.05
			_flash_light.omni_range = 2.1
			add_child(_flash_light)

	func _process(delta: float) -> void:
		_elapsed += delta
		var ratio: float = clampf(1.0 - (_elapsed / maxf(lifetime, 0.01)), 0.0, 1.0)
		for p: Dictionary in _particles:
			var mi: MeshInstance3D = p["node"] as MeshInstance3D
			if mi == null or not is_instance_valid(mi):
				continue
			var vel: Vector3 = p["vel"] as Vector3
			var is_dust: bool = bool(p["is_dust"])
			vel.y -= (3.5 if is_dust else 9.5) * delta
			p["vel"] = vel
			mi.position += vel * delta
			var s: float = (1.0 + (1.0 - ratio) * 0.8) * ratio if is_dust else maxf(ratio, 0.12)
			mi.scale = Vector3.ONE * s
		if _flash_light != null and is_instance_valid(_flash_light):
			_flash_light.light_energy = 1.4 * ratio * ratio
		if _elapsed >= lifetime:
			queue_free()


class _MeleeSlashTrailFX3D extends Node3D:
	const TRAIL_DURATION: float = 0.135
	var is_active: bool = false
	var _elapsed: float = 0.0
	var _mesh_inst: MeshInstance3D = null
	var _mat: StandardMaterial3D = null
	var _base_color: Color = Color(0.95, 0.96, 1.0, 0.62)
	var _start_yaw: float = 0.0
	var _end_yaw: float = 0.0
	var _plane_roll: float = 0.0
	var _aim_basis: Basis = Basis.IDENTITY
	var _follow_player: Node3D = null

	func _ready() -> void:
		add_to_group("melee_slash_trail_fx")
		add_to_group("combat_vfx_transient")
		set_process(false)
		visible = false

	func _exit_tree() -> void:
		clear_gpu_refs()

	func clear_gpu_refs() -> void:
		is_active = false
		set_process(false)
		visible = false
		_follow_player = null
		if _mesh_inst != null and is_instance_valid(_mesh_inst):
			_mesh_inst.material_override = null
			_mesh_inst.mesh = null
		_mat = null

	func init_mesh(shared_mesh: ArrayMesh) -> void:
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat.vertex_color_use_as_albedo = true
		_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_mesh_inst = MeshInstance3D.new()
		_mesh_inst.mesh = shared_mesh
		_mesh_inst.material_override = _mat
		_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_mesh_inst)

	func trigger_slash(
		anchor_pos: Vector3,
		aim_dir: Vector3,
		weapon_id: String,
		is_heavy: bool,
		combo_step: int,
		is_backstab: bool,
		follow_player: Node3D = null
	) -> void:
		is_active = true
		_elapsed = 0.0
		visible = true
		set_process(true)
		_follow_player = follow_player
		global_position = anchor_pos

		var ref_up: Vector3 = Vector3.UP if absf(aim_dir.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
		_aim_basis = Basis.looking_at(aim_dir, ref_up)

		if is_backstab:
			_base_color = Color(1.0, 0.22, 0.20, 0.86)
		elif is_heavy:
			_base_color = Color(1.0, 0.72, 0.22, 0.82)
		elif weapon_id in ["katana", "knife", "axe"]:
			_base_color = Color(0.76, 0.94, 1.0, 0.68)
		else:
			_base_color = Color(1.0, 0.88, 0.56, 0.54)

		var step_mod: int = posmod(combo_step, 3)
		if is_heavy or step_mod == 2:
			_plane_roll = deg_to_rad(74.0 if not is_heavy else 82.0)
			_start_yaw = deg_to_rad(28.0)
			_end_yaw = deg_to_rad(-28.0)
		elif step_mod == 1:
			_plane_roll = deg_to_rad(-16.0)
			_start_yaw = deg_to_rad(-32.0)
			_end_yaw = deg_to_rad(30.0)
		else:
			_plane_roll = deg_to_rad(16.0)
			_start_yaw = deg_to_rad(32.0)
			_end_yaw = deg_to_rad(-30.0)

		var scale_mult: float = 1.32 if weapon_id == "katana" else (0.78 if weapon_id in ["fists", "knife"] else 1.08)
		if is_heavy:
			scale_mult *= 1.24
		scale = Vector3.ONE * scale_mult
		_apply_frame(0.0)

	func _apply_frame(t01: float) -> void:
		if _mat != null:
			var fade: float = sin(clampf(t01, 0.0, 1.0) * PI)
			_mat.albedo_color = Color(_base_color.r, _base_color.g, _base_color.b, _base_color.a * clampf(1.15 - t01 * 0.95, 0.0, 1.0) * maxf(fade, 0.35))
		var cur_yaw: float = lerpf(_start_yaw, _end_yaw, clampf(t01, 0.0, 1.0))
		global_transform.basis = (_aim_basis * Basis(Vector3.FORWARD, _plane_roll) * Basis(Vector3.UP, cur_yaw)).scaled(scale)

	func _process(delta: float) -> void:
		if not is_active:
			set_process(false)
			return
		_elapsed += delta
		var t01: float = _elapsed / TRAIL_DURATION
		if t01 >= 1.0:
			is_active = false
			visible = false
			_follow_player = null
			set_process(false)
			return
		if _follow_player != null and is_instance_valid(_follow_player) and _follow_player.is_inside_tree() and _follow_player.has_method("_get_aim_origin"):
			global_position = (_follow_player.call("_get_aim_origin") as Vector3) + Vector3(0.0, -0.06, 0.0)
		_apply_frame(t01)
