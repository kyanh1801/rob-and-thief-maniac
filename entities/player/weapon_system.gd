class_name WeaponSystem
extends Node3D

## Full Arsenal, Multi-Wall Barrett .50 Cal Penetration, 5s Through-Wall Red Ping,
## and Hacker Deck Lv1/Lv2 Controller for PlayerController3D.

signal weapon_fired(weapon_id: String, hit_count: int)
signal target_pinged(target: Node, duration: float)
signal hacker_action_performed(action_type: String, target: Node, payout: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_PLAYER_BODY: int = 1 << 2
const LAYER_NPC_HITBOX: int = 1 << 3
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5

const FALLBACK_WEAPONS: Dictionary = {
	"fists": {
		"is_ranged": false, "is_automatic": false, "is_lethal": false,
		"knockout_on_standing": false, "lethal_on_knocked_out": false,
		"headshot_oneshot": false, "standing_damage": 25.0,
		"door_hits_to_break": 0, "wall_penetration_count": 0,
		"range_m": 1.9, "cooldown_sec": 0.40, "noise_radius": 2.0,
		"ammo_type": "", "mag_size": 0,
	},
	"bat": {
		"is_ranged": false, "is_automatic": false, "is_lethal": false,
		"knockout_on_standing": false, "lethal_on_knocked_out": false,
		"headshot_oneshot": false, "standing_damage": 50.0,
		"door_hits_to_break": 0, "wall_penetration_count": 0,
		"range_m": 2.35, "cooldown_sec": 0.55, "noise_radius": 4.5,
		"ammo_type": "", "mag_size": 0,
	},
	"pan": {
		"is_ranged": false, "is_automatic": false, "is_lethal": false,
		"knockout_on_standing": false, "lethal_on_knocked_out": false,
		"headshot_oneshot": false, "standing_damage": 50.0,
		"door_hits_to_break": 0, "wall_penetration_count": 0,
		"range_m": 2.1, "cooldown_sec": 0.50, "noise_radius": 6.0,
		"ammo_type": "", "mag_size": 0,
	},
	"crowbar": {
		"is_ranged": false, "is_automatic": false, "is_lethal": false,
		"knockout_on_standing": false, "lethal_on_knocked_out": false,
		"headshot_oneshot": false, "standing_damage": 50.0,
		"door_hits_to_break": 2, "wall_penetration_count": 0,
		"range_m": 2.25, "cooldown_sec": 0.55, "noise_radius": 16.0,
		"ammo_type": "", "mag_size": 0,
	},
	"hammer": {
		"is_ranged": false, "is_automatic": false, "is_lethal": false,
		"knockout_on_standing": true, "lethal_on_knocked_out": true,
		"headshot_oneshot": false, "standing_damage": 100.0,
		"door_hits_to_break": 1, "wall_penetration_count": 0,
		"range_m": 2.25, "cooldown_sec": 0.65, "noise_radius": 11.0,
		"ammo_type": "", "mag_size": 0,
	},
	"knife": {
		"is_ranged": false, "is_automatic": false, "is_lethal": true,
		"knockout_on_standing": false, "lethal_on_knocked_out": true,
		"headshot_oneshot": false, "standing_damage": 34.0,
		"door_hits_to_break": 0, "wall_penetration_count": 0,
		"range_m": 1.85, "cooldown_sec": 0.28, "noise_radius": 2.2,
		"ammo_type": "", "mag_size": 0,
	},
	"axe": {
		"is_ranged": false, "is_automatic": false, "is_lethal": true,
		"knockout_on_standing": false, "lethal_on_knocked_out": true,
		"headshot_oneshot": false, "standing_damage": 50.0,
		"door_hits_to_break": 1, "wall_penetration_count": 0,
		"range_m": 2.4, "cooldown_sec": 0.62, "noise_radius": 9.5,
		"ammo_type": "", "mag_size": 0,
	},
	"katana": {
		"is_ranged": false, "is_automatic": false, "is_lethal": true,
		"knockout_on_standing": false, "lethal_on_knocked_out": true,
		"headshot_oneshot": true, "standing_damage": 100.0,
		"door_hits_to_break": 2, "wall_penetration_count": 0,
		"range_m": 2.9, "cooldown_sec": 0.45, "noise_radius": 4.5,
		"ammo_type": "", "mag_size": 0,
	},
	"silenced_pistol": {
		"is_ranged": true, "is_automatic": false, "is_lethal": true,
		"knockout_on_standing": false, "lethal_on_knocked_out": true,
		"headshot_oneshot": true, "standing_damage": 50.0,
		"door_hits_to_break": 0, "wall_penetration_count": 0,
		"range_m": 48.0, "cooldown_sec": 0.26, "noise_radius": 4.0,
		"ammo_type": "ammo_pistol", "mag_size": 12,
	},
	"ak47": {
		"is_ranged": true, "is_automatic": true, "is_lethal": true,
		"knockout_on_standing": false, "lethal_on_knocked_out": true,
		"headshot_oneshot": true, "standing_damage": 50.0,
		"door_hits_to_break": 3, "wall_penetration_count": 0,
		"range_m": 70.0, "cooldown_sec": 0.12, "noise_radius": 28.0,
		"ammo_type": "ammo_rifle", "mag_size": 30,
	},
	"barrett_50cal": {
		"is_ranged": true, "is_automatic": false, "is_lethal": true,
		"knockout_on_standing": false, "lethal_on_knocked_out": true,
		"headshot_oneshot": true, "standing_damage": 250.0,
		"door_hits_to_break": 1, "wall_penetration_count": 99,
		"range_m": 130.0, "cooldown_sec": 1.05, "noise_radius": 45.0,
		"ammo_type": "ammo_50bmg", "mag_size": 5,
	},
}

var owner_player: Node3D = null
var cooldown_timer: float = 0.0
var magazine_ammo: Dictionary = {
	"silenced_pistol": 12,
	"ak47": 30,
	"barrett_50cal": 5,
}

static var _next_shot_id: int = 100


func _ready() -> void:
	add_to_group("weapon_system")
	if owner_player == null and get_parent() is Node3D:
		owner_player = get_parent() as Node3D


func _process(delta: float) -> void:
	if cooldown_timer > 0.0:
		cooldown_timer = maxf(0.0, cooldown_timer - delta)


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
				"headshot_oneshot", "standing_damage",
				"door_hits_to_break", "wall_penetration_count",
				"range_m", "cooldown_sec", "noise_radius",
				"ammo_type", "mag_size",
			]:
				if key in obj:
					base[key] = obj.get(key)
	return base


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
		if is_headshot and bool(stats.get("headshot_oneshot", false)):
			dmg = maxf(dmg * 2.0, 100.0)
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


func execute_primary_action(active_item_id: String, origin: Vector3, dir: Vector3) -> Dictionary:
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

	var weapon_id: String = active_item_id if is_known_weapon(active_item_id) else "fists"
	var stats: Dictionary = get_weapon_stats(weapon_id)

	if bool(stats.get("is_ranged", false)):
		if not _consume_or_reload_ammo(weapon_id, stats):
			if owner_player != null and owner_player.has_method("notify_message"):
				owner_player.call("notify_message", "Hết đạn! Hãy mua thêm đạn tại Căn cứ.")
			cooldown_timer = 0.25
			return {"ok": false, "reason": "no_ammo"}

	cooldown_timer = float(stats.get("cooldown_sec", 0.45))
	var range_m: float = float(stats.get("range_m", 2.2))
	var noise_rad: float = float(stats.get("noise_radius", 3.0))
	var peer_id: int = _get_owner_peer_id()

	if noise_rad > 0.0:
		ModelLoaderHelper.emit_world_noise(self, origin, noise_rad, "weapon_" + weapon_id, peer_id)

	if int(stats.get("wall_penetration_count", 0)) > 0 or weapon_id == "barrett_50cal":
		var pen_hits: Array[Dictionary] = fire_barrett_ray(origin, dir, range_m)
		weapon_fired.emit(weapon_id, pen_hits.size())
		return {"ok": true, "weapon_id": weapon_id, "hits": pen_hits}

	var single_hits: Array[Dictionary] = _fire_standard_weapon_ray(weapon_id, origin, dir, range_m)
	weapon_fired.emit(weapon_id, single_hits.size())
	return {"ok": true, "weapon_id": weapon_id, "hits": single_hits}


func execute_secondary_action(active_item_id: String, origin: Vector3, dir: Vector3) -> bool:
	if active_item_id == "hacker_deck":
		return use_hacker_deck_secondary_fake_alarm(origin, dir)
	return false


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
	var ray_mask: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_NPC_HITBOX | LAYER_CARRYABLE_HEAVY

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
		var collider: Object = res.get("collider")

		if collider != null and collider != owner_player:
			var is_head: bool = false
			if "is_head" in collider:
				is_head = bool(collider.get("is_head"))

			if collider.has_method("take_weapon_hit"):
				var hit_info: Dictionary = build_weapon_hit_info(weapon_id, is_head, hit_pos, norm_dir, shot_id)
				collider.call("take_weapon_hit", hit_info)
				hits.append(res)

		cursor = hit_pos + norm_dir * 0.03
		remaining = max_dist - origin.distance_to(cursor)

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

	var ray_mask: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_NPC_HITBOX | LAYER_CARRYABLE_HEAVY
	var query := PhysicsRayQueryParameters3D.create(origin, origin + norm_dir * max_dist, ray_mask)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.exclude = excluded

	var res: Dictionary = world.direct_space_state.intersect_ray(query)
	if res.is_empty():
		return hits

	var collider: Object = res.get("collider")
	var hit_pos: Vector3 = res["position"]

	# If ray touched an NPC's outer CharacterBody3D before its Head/Body Area3D hitbox,
	# probe 0.75m deeper to hit the exact HeadHitbox / BodyHitbox for accurate headshots!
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

	if collider != null and collider != owner_player and collider.has_method("take_weapon_hit"):
		var is_head: bool = bool(collider.get("is_head")) if ("is_head" in collider) else false
		var hit_info: Dictionary = build_weapon_hit_info(weapon_id, is_head, hit_pos, norm_dir, shot_id)
		collider.call("take_weapon_hit", hit_info)
		hits.append(res)

	return hits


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
	if res.is_empty():
		return null
	var col: Object = res.get("collider")
	if not (col is Node):
		return null
	var target_node: Node = col as Node
	if target_node.has_method("get_npc_brain"):
		var brain: Variant = target_node.call("get_npc_brain")
		if brain is Node:
			target_node = brain as Node
	if target_node.is_in_group("pingable") or target_node.is_in_group("npc") or target_node.is_in_group("security_camera"):
		apply_ping_outline(target_node, duration)
		return target_node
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

	# Ensure red unshaded no_depth_test material overlay + PingHighlight marker node exist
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


## Hacker Deck Lv1 & Lv2 Operations

func use_hacker_deck_primary(origin: Vector3, dir: Vector3) -> bool:
	var peer_id: int = _get_owner_peer_id()
	var hacker_lv: int = ModelLoaderHelper.get_skill_level(self, peer_id, "hacker_lv")
	if hacker_lv < 1:
		_notify_owner("Cần Skill Hacker Cấp 1 để dùng Máy tính công nghệ cao!")
		return false

	# 1. Check raycast target first (Camera, WorldItem bank_card/crypto_wallet, or NPC to ping)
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
			elif col is WorldItem3D:
				var wi: WorldItem3D = col as WorldItem3D
				if wi.item_id == "bank_card":
					var payout: int = maxi(wi.get_effective_value(), 130)
					wi.is_sold_or_consumed = true
					wi.queue_free()
					ModelLoaderHelper.process_loot_sale(self, payout)
					_notify_owner("Đã quẹt rút nóng Thẻ ngân hàng: +%d$ Quota!" % payout)
					hacker_action_performed.emit("cashout_bank_card", null, payout)
					return true
				elif wi.item_id == "crypto_wallet":
					if hacker_lv < 2:
						_notify_owner("Cần Skill Hacker Cấp 2 để giải mã Ví Crypto!")
						return false
					var crypto_payout: int = roundi(float(maxi(wi.get_effective_value(), 320)) * 1.5)
					wi.is_sold_or_consumed = true
					wi.queue_free()
					ModelLoaderHelper.process_loot_sale(self, crypto_payout)
					_notify_owner("Đã hack Ví Crypto thành công: +%d$ Quota!" % crypto_payout)
					hacker_action_performed.emit("hack_crypto_wallet", null, crypto_payout)
					return true
			elif col is Node:
				var n: Node = col as Node
				if n.is_in_group("pingable") or n.is_in_group("npc") or n.has_method("get_npc_brain"):
					apply_ping_outline(n, 5.0)
					_notify_owner("Đã Ping đánh dấu mục tiêu xuyên tường (5s)!")
					hacker_action_performed.emit("ping", n, 0)
					return true

	# 2. Check Hotbar for crypto_wallet (Lv2) or bank_card (Lv1) to cash out directly!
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
		ModelLoaderHelper.process_loot_sale(self, payout_crypto)
		_notify_owner("Đã giải mã Ví Crypto trong túi: +%d$ Quota!" % payout_crypto)
		hacker_action_performed.emit("hack_crypto_wallet", null, payout_crypto)
		return true

	if pps.has_method("has_hotbar_item") and bool(pps.call("has_hotbar_item", peer_id, "bank_card")):
		pps.call("remove_hotbar_item", peer_id, "bank_card")
		var payout_card: int = 130
		ModelLoaderHelper.process_loot_sale(self, payout_card)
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


func _consume_or_reload_ammo(weapon_id: String, stats: Dictionary) -> bool:
	var ammo_type: String = str(stats.get("ammo_type", ""))
	if ammo_type.is_empty():
		return true
	var cur_mag: int = int(magazine_ammo.get(weapon_id, int(stats.get("mag_size", 1))))
	if cur_mag > 0:
		magazine_ammo[weapon_id] = cur_mag - 1
		return true

	# Reload from PlayerProfileStore ammo reserve
	var peer_id: int = _get_owner_peer_id()
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("get_ammo") and pps.has_method("consume_ammo"):
		var reserve: int = int(pps.call("get_ammo", peer_id, ammo_type))
		if reserve > 0:
			var take: int = mini(reserve, maxi(1, int(stats.get("mag_size", 1))))
			if bool(pps.call("consume_ammo", peer_id, ammo_type, take)):
				magazine_ammo[weapon_id] = take - 1
				return true
	return false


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
