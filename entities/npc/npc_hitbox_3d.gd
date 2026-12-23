class_name NPCHitbox3D
extends Area3D

## Collision Layer 4 (NPC_Hitbox = bit 3 -> value 8)
const LAYER_NPC_HITBOX: int = 1 << 3

signal weapon_hit_received(hit_info: Dictionary, result: Dictionary)

@export var is_head: bool = false
@export var npc_brain_path: NodePath = NodePath("..")

var npc_brain: NPCBrain3D = null
var custom_hit_owner: Node3D = null


func _init() -> void:
	collision_layer = LAYER_NPC_HITBOX
	collision_mask = 0
	monitoring = true
	monitorable = true


func _ready() -> void:
	if npc_brain == null or not npc_brain.is_being_carried:
		collision_layer = LAYER_NPC_HITBOX
	collision_mask = 0
	set_deferred("monitoring", true)
	set_deferred("monitorable", true)
	add_to_group("npc_hitbox")
	add_to_group("pingable")
	_resolve_brain()
	if npc_brain == null:
		_resolve_custom_owner()


func _resolve_brain() -> NPCBrain3D:
	if npc_brain != null and is_instance_valid(npc_brain):
		return npc_brain
	if not npc_brain_path.is_empty() and is_inside_tree():
		var target: Node = get_node_or_null(npc_brain_path)
		if target is NPCBrain3D:
			npc_brain = target as NPCBrain3D
			return npc_brain
	var cursor: Node = get_parent()
	while cursor != null:
		if cursor is NPCBrain3D:
			npc_brain = cursor as NPCBrain3D
			return npc_brain
		cursor = cursor.get_parent()
	return null


func _resolve_custom_owner() -> Node3D:
	if custom_hit_owner != null and is_instance_valid(custom_hit_owner):
		return custom_hit_owner
	if not npc_brain_path.is_empty() and is_inside_tree():
		var target: Node = get_node_or_null(npc_brain_path)
		if target is Node3D and not (target is NPCBrain3D) and (target.has_method("receive_hitbox_weapon_hit") or target.has_method("apply_vehicle_impact")):
			custom_hit_owner = target as Node3D
			return custom_hit_owner
	var cursor: Node = get_parent()
	while cursor != null:
		if cursor is Node3D and not (cursor is NPCBrain3D) and (cursor.has_method("receive_hitbox_weapon_hit") or cursor.has_method("apply_vehicle_impact")):
			custom_hit_owner = cursor as Node3D
			return custom_hit_owner
		cursor = cursor.get_parent()
	return null


func get_npc_brain() -> Node3D:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		return brain
	return _resolve_custom_owner()


func take_weapon_hit(hit_info: Dictionary = {}) -> Dictionary:
	var brain: NPCBrain3D = _resolve_brain()
	if brain == null:
		var alt_owner: Node3D = _resolve_custom_owner()
		if alt_owner == null:
			return {"handled": false, "reason": "no_npc_brain"}
		return _forward_hit_to_custom_owner(alt_owner, hit_info)

	var weapon_id: String = _extract_weapon_id(hit_info)
	if weapon_id in ["vehicle", "vehicle_bumper", "vehicle_impact", "stealable_car", "car_ram"]:
		var v_peer: int = _extract_attacker_peer_id(hit_info)
		var v_imp: Vector3 = _extract_impulse(hit_info, brain)
		var v_dmg: float = _read_damage_prop(hit_info, null, 85.0)
		return brain.apply_vehicle_impact(v_imp, v_dmg, v_peer if v_peer > 0 else 1)
	var effective_is_head: bool = (
		is_head
		or bool(hit_info.get("is_head", false))
		or bool(hit_info.get("is_headshot", false))
		or bool(hit_info.get("headshot", false))
	)
	var attacker_peer_id: int = _extract_attacker_peer_id(hit_info)
	var impulse: Vector3 = _extract_impulse(hit_info, brain)
	var shot_id: int = int(hit_info.get("shot_id", -1))
	var weapon_def: Object = _lookup_weapon_def(weapon_id, hit_info)
	var is_ranged_hit: bool = (
		_read_bool_prop(hit_info, weapon_def, "is_ranged", false)
		or weapon_id in ["silenced_pistol", "ak47", "barrett_50cal"]
	)
	var is_heavy_swing: bool = (
		not is_ranged_hit
		and bool(hit_info.get("is_heavy_swing", hit_info.get("heavy_swing", hit_info.get("is_charged_heavy", false))))
	)
	var is_backstab: bool = false
	if not is_ranged_hit:
		var alert_or_cheap_immune: bool = (
			brain.state in [NPCBrain3D.State.CALLING_POLICE_5S, NPCBrain3D.State.COMBAT_CHASE]
			or brain.current_target_player != null
			or (brain.immune_to_cheap_melee_ko and weapon_id in ["fists", "bat", "pan", "crowbar"])
		)
		if not alert_or_cheap_immune:
			if hit_info.has("is_backstab") or hit_info.has("backstab"):
				is_backstab = bool(hit_info.get("is_backstab", hit_info.get("backstab", false)))
			elif hit_info.get("attacker_pos", null) is Vector3:
				is_backstab = brain.is_unaware_for_backstab(hit_info["attacker_pos"] as Vector3, weapon_id)

	# If invoked on a remote Co-op client, forward authoritative hit calculation to Host!
	if not bool(hit_info.get("_from_network_rpc", false)) and brain.should_forward_client_action_to_host():
		var client_raw_dmg: float = float(hit_info["damage"]) if hit_info.has("damage") else -1.0
		brain.request_weapon_hit_on_host(
			weapon_id,
			effective_is_head,
			attacker_peer_id,
			impulse,
			shot_id,
			is_backstab,
			is_heavy_swing,
			client_raw_dmg
		)
		return {
			"handled": true,
			"forwarded_to_host": true,
			"weapon_id": weapon_id,
			"is_head": effective_is_head,
			"is_backstab": is_backstab,
			"is_heavy_swing": is_heavy_swing,
		}

	if shot_id >= 0 and brain.was_hit_by_shot_id(shot_id):
		return {
			"handled": true,
			"duplicate_shot": true,
			"weapon_id": weapon_id,
			"is_head": effective_is_head,
			"state": brain.state,
			"eliminated": brain.is_eliminated(),
			"knocked_out": brain.is_knocked_out(),
		}

	if shot_id >= 0:
		brain.record_shot_id(shot_id)

	var impact_world_pos: Vector3 = global_position if is_inside_tree() else position
	var raw_pos_var: Variant = hit_info.get("position", hit_info.get("hit_pos", null))
	if raw_pos_var is Vector3:
		impact_world_pos = raw_pos_var as Vector3

	if brain.is_eliminated():
		brain.trigger_hit_flinch(impact_world_pos, effective_is_head, false)
		brain.apply_ragdoll_impulse(impulse * 0.45)
		var dead_res: Dictionary = {
			"handled": true,
			"already_eliminated": true,
			"weapon_id": weapon_id,
			"is_head": effective_is_head,
			"state": brain.state,
			"eliminated": true,
			"knocked_out": false,
		}
		weapon_hit_received.emit(hit_info, dead_res)
		return dead_res

	var was_incapacitated: bool = brain.is_incapacitated_non_lethal()
	if was_incapacitated:
		is_backstab = false

	var knockout_on_standing: bool = _read_bool_prop(hit_info, weapon_def, "knockout_on_standing", false)
	var lethal_on_knocked_out: bool = _read_bool_prop(hit_info, weapon_def, "lethal_on_knocked_out", false)
	var is_lethal: bool = _read_bool_prop(hit_info, weapon_def, "is_lethal", false)
	var headshot_oneshot: bool = _read_bool_prop(hit_info, weapon_def, "headshot_oneshot", false)
	var raw_damage: float = _read_damage_prop(hit_info, weapon_def, 25.0)
	var combat_mult: float = 1.0
	if not is_ranged_hit:
		if hit_info.has("damage_multiplier"):
			combat_mult = maxf(float(hit_info["damage_multiplier"]), 0.1)
		else:
			combat_mult = (1.40 if is_heavy_swing else 1.0) * (1.60 if is_backstab else 1.0)
	var blocked_by_armor: bool = false
	var prev_call_timer: float = brain.call_timer
	var was_calling_before: bool = (brain.state == NPCBrain3D.State.CALLING_POLICE_5S)

	# Canonical GDD + Wave 1 Tiered Balance + Season 5 Heavy/Backstab Rules:
	# Civilian (100 HP / 100 KO), Guard (130 HP / 100 KO), Police (150 HP / 105 KO),
	# SWAT (240 HP / 240 KO + riot helmet immune_to_cheap_melee_ko = true)
	match weapon_id:
		"hammer":
			# Standing -> 110 KO damage (1-hit KO on Civilian 100, Guard 100, Police 105; multi-hit on 240 KO SWAT)
			# Already Knocked-out / Zip-tied -> 1-hit instant lethal ("khử thẳng")!
			if was_incapacitated:
				brain.eliminate_npc(impulse, attacker_peer_id, weapon_id)
			else:
				var hammer_ko_dmg: float = maxf(raw_damage, 110.0 * combat_mult)
				brain.apply_non_lethal_stun_damage(hammer_ko_dmg, impulse, attacker_peer_id, weapon_id, true)
		"barrett_50cal":
			# .50 BMG oneshots EVERY target including 240 HP SWAT through walls!
			brain.eliminate_npc(impulse, attacker_peer_id, weapon_id)
		"katana":
			# 1-hit lethal on Civilian/Guard/Police (<= 150 HP); 2 slashes on armored 240 HP SWAT (1 if heavy+backstab!)
			if brain.has_riot_helmet:
				var kat_swat_dmg: float = (150.0 if effective_is_head else 125.0) * combat_mult
				brain.apply_lethal_damage(kat_swat_dmg, impulse, attacker_peer_id, weapon_id)
			else:
				brain.eliminate_npc(impulse, attacker_peer_id, weapon_id)
		"silenced_pistol", "ak47":
			# 1 headshot lethal on Civilian/Guard/Police; 2 headshots (120*2=240) on riot-helmet SWAT; 50 body dmg
			if effective_is_head:
				if brain.has_riot_helmet:
					brain.apply_lethal_damage(120.0, impulse, attacker_peer_id, weapon_id)
				else:
					brain.eliminate_npc(impulse, attacker_peer_id, weapon_id)
			else:
				brain.apply_lethal_damage(50.0, impulse, attacker_peer_id, weapon_id)
		"axe":
			# 75 dmg -> 2 hits kill Civilian (100), Guard (130), and Police (150); 4 hits kill SWAT (240)
			var axe_dmg: float = maxf(raw_damage, 75.0 * combat_mult)
			brain.apply_lethal_damage(axe_dmg, impulse, attacker_peer_id, weapon_id)
		"knife":
			# 34 body dmg (3 hits Civilian); 2.0x headshot multiplier = 68 dmg (scaled by heavy/backstab!)
			var knife_dmg: float = (68.0 if effective_is_head else 34.0) * combat_mult
			brain.apply_lethal_damage(knife_dmg, impulse, attacker_peer_id, weapon_id)
		"fists":
			if brain.immune_to_cheap_melee_ko:
				blocked_by_armor = true
				brain.on_cheap_melee_deflected(impulse, attacker_peer_id)
			else:
				var fist_dmg: float = (34.0 if effective_is_head else 25.0) * combat_mult
				brain.apply_non_lethal_stun_damage(fist_dmg, impulse, attacker_peer_id, weapon_id)
		"bat", "pan", "crowbar":
			if brain.immune_to_cheap_melee_ko:
				blocked_by_armor = true
				brain.on_cheap_melee_deflected(impulse, attacker_peer_id)
			elif knockout_on_standing:
				brain.knockout_npc(impulse, brain.ko_duration_seconds, attacker_peer_id, weapon_id)
			else:
				var unspotted_ambush: bool = (
					is_backstab
					and brain.state in [
						NPCBrain3D.State.SLEEPING,
						NPCBrain3D.State.IDLE_PATROL,
						NPCBrain3D.State.ALERT_PATROL,
						NPCBrain3D.State.INVESTIGATING,
					]
					and brain.current_target_player == null
				)
				var base_blunt: float = maxf(raw_damage, 50.0 * combat_mult)
				var blunt_dmg: float = maxf(base_blunt, 62.5 * combat_mult) if effective_is_head else base_blunt
				if unspotted_ambush:
					blunt_dmg = maxf(blunt_dmg, 105.0)
				brain.apply_non_lethal_stun_damage(blunt_dmg, impulse, attacker_peer_id, weapon_id)
		_:
			if knockout_on_standing and lethal_on_knocked_out:
				if was_incapacitated:
					brain.eliminate_npc(impulse, attacker_peer_id, weapon_id)
				else:
					brain.apply_non_lethal_stun_damage(maxf(raw_damage, 110.0 * combat_mult), impulse, attacker_peer_id, weapon_id, true)
			elif is_lethal:
				if effective_is_head and headshot_oneshot and not brain.has_riot_helmet:
					brain.eliminate_npc(impulse, attacker_peer_id, weapon_id)
				else:
					var scaled_raw: float = raw_damage if hit_info.has("damage") else (raw_damage * combat_mult)
					brain.apply_lethal_damage(scaled_raw, impulse, attacker_peer_id, weapon_id)
			else:
				if brain.immune_to_cheap_melee_ko:
					blocked_by_armor = true
					brain.on_cheap_melee_deflected(impulse, attacker_peer_id)
				elif knockout_on_standing:
					brain.knockout_npc(impulse, brain.ko_duration_seconds, attacker_peer_id, weapon_id)
				else:
					var stun_base: float = raw_damage if hit_info.has("damage") else (raw_damage * combat_mult)
					var stun_dmg: float = stun_base * (1.25 if effective_is_head else 1.0)
					brain.apply_non_lethal_stun_damage(stun_dmg, impulse, attacker_peer_id, weapon_id)

	if not blocked_by_armor and not brain.is_incapacitated() and (is_heavy_swing or is_backstab):
		brain.apply_combat_stagger(
			1.22 if is_heavy_swing else 1.05,
			0.72 if is_heavy_swing else 0.65,
			impulse * 0.60,
			1.45 if is_heavy_swing else 1.20
		)

	brain.trigger_hit_flinch(impact_world_pos, effective_is_head, blocked_by_armor)
	var call_was_interrupted: bool = was_calling_before and (
		brain.is_incapacitated() or brain.call_timer < prev_call_timer - 0.01
	)

	var result: Dictionary = {
		"handled": true,
		"weapon_id": weapon_id,
		"is_head": effective_is_head,
		"is_backstab": is_backstab,
		"is_heavy_swing": is_heavy_swing,
		"staggered": brain.is_combat_staggered(),
		"call_interrupted": call_was_interrupted,
		"call_timer": brain.call_timer,
		"state": brain.state,
		"hp": brain.hp,
		"ko_hp": brain.ko_hp,
		"blocked_by_armor": blocked_by_armor,
		"eliminated": brain.is_eliminated(),
		"knocked_out": brain.is_knocked_out(),
	}
	weapon_hit_received.emit(hit_info, result)
	return result


func apply_weapon_hit(hit_info: Dictionary = {}) -> Dictionary:
	return take_weapon_hit(hit_info)


func apply_hit(hit_info: Dictionary = {}) -> Dictionary:
	return take_weapon_hit(hit_info)


func take_damage(amount: float, is_lethal_hit: bool = true, attacker_peer_id: int = -1) -> Dictionary:
	return take_weapon_hit({
		"damage": amount,
		"is_lethal": is_lethal_hit,
		"peer_id": attacker_peer_id,
	})


func apply_ping_highlight(duration: float = 5.0) -> void:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		brain.apply_ping_highlight(duration)
		return
	var alt_owner: Node3D = _resolve_custom_owner()
	if alt_owner != null and alt_owner.has_method("apply_ping_highlight"):
		alt_owner.call("apply_ping_highlight", duration)


func is_unaware_for_backstab(attacker_pos: Vector3 = Vector3.INF, weapon_id: String = "") -> bool:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		return brain.is_unaware_for_backstab(attacker_pos, weapon_id)
	var alt_owner: Node3D = _resolve_custom_owner()
	if alt_owner != null and alt_owner.has_method("is_unaware_for_backstab"):
		var arity: Vector2i = NPCBrain3D.get_cached_method_arity(alt_owner, "is_unaware_for_backstab")
		if arity.y >= 2:
			return bool(alt_owner.call("is_unaware_for_backstab", attacker_pos, weapon_id))
		return bool(alt_owner.call("is_unaware_for_backstab", attacker_pos))
	return false


func can_be_backstabbed(attacker_pos: Vector3 = Vector3.INF, weapon_id: String = "") -> bool:
	return is_unaware_for_backstab(attacker_pos, weapon_id)


func apply_combat_stagger(
	duration: float = 0.85,
	slow_ratio: float = 0.60,
	knockback_dir: Vector3 = Vector3.ZERO,
	interrupt_call_sec: float = 1.05
) -> Dictionary:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		return brain.apply_combat_stagger(duration, slow_ratio, knockback_dir, interrupt_call_sec)
	var alt_owner: Node3D = _resolve_custom_owner()
	if alt_owner != null and alt_owner.has_method("apply_combat_stagger"):
		var res: Variant = alt_owner.call("apply_combat_stagger", duration, slow_ratio, knockback_dir, interrupt_call_sec)
		return res as Dictionary if res is Dictionary else {"handled": true}
	return {"handled": false, "reason": "no_npc_brain"}


func receive_shove_impact(
	shove_dir: Vector3,
	attacker_peer_id: int = 1,
	from_behind: bool = false
) -> Dictionary:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		return brain.receive_shove_impact(shove_dir, attacker_peer_id, from_behind)
	var alt_owner: Node3D = _resolve_custom_owner()
	if alt_owner != null and alt_owner.has_method("receive_shove_impact"):
		var res: Variant = alt_owner.call("receive_shove_impact", shove_dir, attacker_peer_id, from_behind)
		return res as Dictionary if res is Dictionary else {"handled": true}
	return {"handled": false, "reason": "no_npc_brain"}


func apply_shove_impact(
	shove_dir: Vector3,
	attacker_peer_id: int = 1,
	from_behind: bool = false
) -> Dictionary:
	return receive_shove_impact(shove_dir, attacker_peer_id, from_behind)


func can_be_pickpocketed_by(player: Node = null, max_distance: float = 1.90) -> bool:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		return brain.can_be_pickpocketed_by(player, max_distance)
	var alt_owner: Node3D = _resolve_custom_owner()
	if alt_owner != null and alt_owner.has_method("can_be_pickpocketed_by"):
		return bool(alt_owner.call("can_be_pickpocketed_by", player, max_distance))
	return false


func can_be_pickpocketed(player: Node = null) -> bool:
	return can_be_pickpocketed_by(player, 1.90)


func get_pickpocket_prompt(player: Node = null) -> String:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		return brain.get_pickpocket_prompt(player)
	return ""


func complete_pickpocket(peer_id: int = 1, thief_node: Node = null) -> Dictionary:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		return brain.complete_pickpocket(peer_id, thief_node)
	return {"ok": false, "reason": "no_npc_brain"}


func complete_pickpocket_from_minigame(peer_id: int = 1) -> Dictionary:
	return complete_pickpocket(peer_id, null)


func on_pickpocket_failed(peer_id: int = 1, reason: String = "missed_sweet_spot", thief_node: Node = null) -> Dictionary:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		return brain.on_pickpocket_failed(peer_id, reason, thief_node)
	return {"ok": false, "reason": "no_npc_brain"}


func fail_pickpocket_from_minigame(peer_id: int = 1) -> Dictionary:
	return on_pickpocket_failed(peer_id, "minigame_failed", null)


func on_drone_spotted(drone_or_pos: Variant = null, max_spot_range: float = 3.8) -> bool:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		return brain.on_drone_spotted(drone_or_pos, max_spot_range)
	var alt_owner: Node3D = _resolve_custom_owner()
	if alt_owner != null and alt_owner.has_method("on_drone_spotted"):
		return bool(alt_owner.call("on_drone_spotted", drone_or_pos, max_spot_range))
	return false


func on_drone_sonic_chirp(chirp_pos: Vector3, radius: float = 14.0, drone_owner_peer_id: int = 1) -> bool:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		return brain.on_drone_sonic_chirp(chirp_pos, radius, drone_owner_peer_id)
	var alt_owner: Node3D = _resolve_custom_owner()
	if alt_owner != null and alt_owner.has_method("on_drone_sonic_chirp"):
		return bool(alt_owner.call("on_drone_sonic_chirp", chirp_pos, radius, drone_owner_peer_id))
	return false


func get_routine_intel_summary() -> Dictionary:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		return brain.get_routine_intel_summary()
	var alt_owner: Node3D = _resolve_custom_owner()
	if alt_owner != null and alt_owner.has_method("get_routine_intel_summary"):
		var res: Variant = alt_owner.call("get_routine_intel_summary")
		return res as Dictionary if res is Dictionary else {}
	return {}


func get_routine_intel_text() -> String:
	var summary: Dictionary = get_routine_intel_summary()
	return String(summary.get("intel_card_text", summary.get("summary_line_vi", "")))


func apply_vehicle_impact(
	impulse: Vector3 = Vector3.ZERO,
	damage: float = 85.0,
	by_peer_id: int = 1,
	vehicle_node: Node = null
) -> Dictionary:
	var brain: NPCBrain3D = _resolve_brain()
	if brain != null:
		return brain.apply_vehicle_impact(impulse, damage, by_peer_id, vehicle_node)
	var alt_owner: Node3D = _resolve_custom_owner()
	if alt_owner != null and alt_owner.has_method("apply_vehicle_impact"):
		var arity: Vector2i = NPCBrain3D.get_cached_method_arity(alt_owner, "apply_vehicle_impact")
		var res: Variant = null
		if arity.y >= 4:
			res = alt_owner.call("apply_vehicle_impact", impulse, damage, by_peer_id, vehicle_node)
		elif arity.y == 3:
			res = alt_owner.call("apply_vehicle_impact", impulse, damage, by_peer_id)
		elif arity.y == 2:
			res = alt_owner.call("apply_vehicle_impact", impulse, damage)
		else:
			res = alt_owner.call("apply_vehicle_impact", impulse)
		return res as Dictionary if res is Dictionary else {"handled": true}
	return {"handled": false, "reason": "no_npc_brain"}


func on_vehicle_impact(
	impulse: Vector3 = Vector3.ZERO,
	damage: float = 85.0,
	by_peer_id: int = 1,
	vehicle_node: Node = null
) -> Dictionary:
	return apply_vehicle_impact(impulse, damage, by_peer_id, vehicle_node)


func take_vehicle_hit(
	impulse: Vector3 = Vector3.ZERO,
	damage: float = 85.0,
	by_peer_id: int = 1,
	vehicle_node: Node = null
) -> Dictionary:
	return apply_vehicle_impact(impulse, damage, by_peer_id, vehicle_node)


func hit_by_vehicle(
	impulse: Vector3 = Vector3.ZERO,
	damage: float = 85.0,
	by_peer_id: int = 1,
	vehicle_node: Node = null
) -> Dictionary:
	return apply_vehicle_impact(impulse, damage, by_peer_id, vehicle_node)


func _forward_hit_to_custom_owner(alt_owner: Node3D, hit_info: Dictionary) -> Dictionary:
	var weapon_id: String = _extract_weapon_id(hit_info)
	if weapon_id in ["vehicle", "vehicle_bumper", "vehicle_impact", "stealable_car", "car_ram"] and alt_owner.has_method("apply_vehicle_impact"):
		var v_peer: int = _extract_attacker_peer_id(hit_info)
		var v_imp: Vector3 = _extract_impulse_for_node(hit_info, alt_owner)
		var v_dmg: float = _read_damage_prop(hit_info, null, 85.0)
		var v_res: Variant = alt_owner.call("apply_vehicle_impact", v_imp, v_dmg, v_peer if v_peer > 0 else 1)
		return v_res as Dictionary if v_res is Dictionary else {"handled": true}
	var effective_is_head: bool = (
		is_head
		or bool(hit_info.get("is_head", false))
		or bool(hit_info.get("is_headshot", false))
		or bool(hit_info.get("headshot", false))
	)
	var attacker_peer_id: int = _extract_attacker_peer_id(hit_info)
	var impulse: Vector3 = _extract_impulse_for_node(hit_info, alt_owner)
	var shot_id: int = int(hit_info.get("shot_id", -1))
	var weapon_def: Object = _lookup_weapon_def(weapon_id, hit_info)

	var knockout_on_standing: bool = _read_bool_prop(hit_info, weapon_def, "knockout_on_standing", false)
	var lethal_on_knocked_out: bool = _read_bool_prop(hit_info, weapon_def, "lethal_on_knocked_out", false)
	var is_lethal: bool = _read_bool_prop(hit_info, weapon_def, "is_lethal", false)
	var headshot_oneshot: bool = _read_bool_prop(hit_info, weapon_def, "headshot_oneshot", false)
	var raw_damage: float = _read_damage_prop(hit_info, weapon_def, 25.0)

	var res_var: Variant = alt_owner.call(
		"receive_hitbox_weapon_hit",
		hit_info,
		weapon_id,
		effective_is_head,
		attacker_peer_id,
		impulse,
		shot_id,
		knockout_on_standing,
		lethal_on_knocked_out,
		is_lethal,
		headshot_oneshot,
		raw_damage
	)
	var result: Dictionary = res_var as Dictionary if res_var is Dictionary else {"handled": true}
	weapon_hit_received.emit(hit_info, result)
	return result


func set_ping_highlighted(duration: float = 5.0) -> void:
	apply_ping_highlight(duration)


func ping(duration: float = 5.0) -> void:
	apply_ping_highlight(duration)


func _extract_weapon_id(hit_info: Dictionary) -> String:
	for key: String in ["weapon_id", "id", "item_id", "weapon"]:
		if hit_info.has(key) and hit_info[key] is String:
			var s: String = (hit_info[key] as String).strip_edges().to_lower()
			if not s.is_empty():
				return s
	var wdef: Variant = hit_info.get("weapon_def", null)
	if wdef is Object and wdef != null:
		var def_obj: Object = wdef as Object
		var raw_id: Variant = def_obj.get("id")
		if raw_id is String and not (raw_id as String).is_empty():
			return (raw_id as String).strip_edges().to_lower()
	return ""


func _lookup_weapon_def(weapon_id: String, hit_info: Dictionary) -> Object:
	var provided: Variant = hit_info.get("weapon_def", null)
	if provided is Object and provided != null:
		return provided as Object
	if weapon_id.is_empty() or not is_inside_tree():
		return null
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	var reg: Node = tree.root.get_node_or_null("GameRegistry")
	if reg == null:
		return null
	if reg.has_method("get_weapon_def"):
		var def_res: Variant = reg.call("get_weapon_def", weapon_id)
		if def_res is Object:
			return def_res as Object
	if reg.has_method("get_weapon"):
		var def_res2: Variant = reg.call("get_weapon", weapon_id)
		if def_res2 is Object:
			return def_res2 as Object
	var weapons_dict: Variant = reg.get("weapons")
	if weapons_dict is Dictionary and (weapons_dict as Dictionary).has(weapon_id):
		var entry: Variant = (weapons_dict as Dictionary)[weapon_id]
		if entry is Object:
			return entry as Object
	return null


func _read_bool_prop(hit_info: Dictionary, weapon_def: Object, prop_name: String, default_val: bool) -> bool:
	if hit_info.has(prop_name):
		return bool(hit_info[prop_name])
	if weapon_def != null:
		var v: Variant = weapon_def.get(prop_name)
		if v != null:
			return bool(v)
	return default_val


func _read_damage_prop(hit_info: Dictionary, weapon_def: Object, default_val: float) -> float:
	if hit_info.has("damage"):
		return float(hit_info["damage"])
	if hit_info.has("standing_damage"):
		return float(hit_info["standing_damage"])
	if weapon_def != null:
		var sd: Variant = weapon_def.get("standing_damage")
		if sd != null:
			return float(sd)
		var dmg: Variant = weapon_def.get("damage")
		if dmg != null:
			return float(dmg)
	return default_val


func _extract_attacker_peer_id(hit_info: Dictionary) -> int:
	if hit_info.has("peer_id"):
		return int(hit_info["peer_id"])
	if hit_info.has("attacker_peer_id"):
		return int(hit_info["attacker_peer_id"])
	var attacker: Variant = hit_info.get("attacker", hit_info.get("source", null))
	if attacker is Node and is_instance_valid(attacker):
		var attacker_node: Node = attacker as Node
		var pid: Variant = attacker_node.get("peer_id")
		if pid != null:
			return int(pid)
		return attacker_node.get_multiplayer_authority()
	return 1


func _extract_impulse(hit_info: Dictionary, brain: NPCBrain3D) -> Vector3:
	return _extract_impulse_for_node(hit_info, brain)


func _extract_impulse_for_node(hit_info: Dictionary, owner_3d: Node3D) -> Vector3:
	var raw_imp: Variant = hit_info.get("impulse", hit_info.get("knockback", null))
	if raw_imp is Vector3:
		var v: Vector3 = raw_imp as Vector3
		if v.length_squared() > 0.001:
			return v
	var raw_dir: Variant = hit_info.get("direction", hit_info.get("hit_dir", null))
	if raw_dir is Vector3:
		var d: Vector3 = (raw_dir as Vector3).normalized()
		if d.length_squared() > 0.001:
			return d * 6.0 + Vector3(0.0, 2.2, 0.0)
	var attacker: Variant = hit_info.get("attacker", null)
	if attacker is Node3D and is_instance_valid(attacker) and owner_3d != null and owner_3d.is_inside_tree():
		var attacker_3d: Node3D = attacker as Node3D
		var away: Vector3 = (owner_3d.global_position - attacker_3d.global_position)
		away.y = 0.0
		if away.length_squared() > 0.001:
			return away.normalized() * 5.5 + Vector3(0.0, 2.0, 0.0)
	return Vector3(0.0, 2.2, 4.5)
