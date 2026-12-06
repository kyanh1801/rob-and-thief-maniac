class_name NPCHitbox3D
extends Area3D

## Collision Layer 4 (NPC_Hitbox = bit 3 -> value 8)
const LAYER_NPC_HITBOX: int = 1 << 3

signal weapon_hit_received(hit_info: Dictionary, result: Dictionary)

@export var is_head: bool = false
@export var npc_brain_path: NodePath = NodePath("..")

var npc_brain: NPCBrain3D = null


func _init() -> void:
	collision_layer = LAYER_NPC_HITBOX
	collision_mask = 0
	monitoring = true
	monitorable = true


func _ready() -> void:
	collision_layer = LAYER_NPC_HITBOX
	collision_mask = 0
	monitoring = true
	monitorable = true
	add_to_group("npc_hitbox")
	add_to_group("pingable")
	_resolve_brain()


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


func get_npc_brain() -> NPCBrain3D:
	return _resolve_brain()


func take_weapon_hit(hit_info: Dictionary = {}) -> Dictionary:
	var brain: NPCBrain3D = _resolve_brain()
	if brain == null:
		return {"handled": false, "reason": "no_npc_brain"}

	var weapon_id: String = _extract_weapon_id(hit_info)
	var weapon_def: Object = _lookup_weapon_def(weapon_id, hit_info)
	var effective_is_head: bool = (
		is_head
		or bool(hit_info.get("is_head", false))
		or bool(hit_info.get("is_headshot", false))
		or bool(hit_info.get("headshot", false))
	)
	var attacker_peer_id: int = _extract_attacker_peer_id(hit_info)
	var impulse: Vector3 = _extract_impulse(hit_info, brain)
	var shot_id: int = int(hit_info.get("shot_id", -1))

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

	if brain.is_eliminated():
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

	# Read explicit or WeaponDef flags
	var knockout_on_standing: bool = _read_bool_prop(hit_info, weapon_def, "knockout_on_standing", false)
	var lethal_on_knocked_out: bool = _read_bool_prop(hit_info, weapon_def, "lethal_on_knocked_out", false)
	var is_lethal: bool = _read_bool_prop(hit_info, weapon_def, "is_lethal", false)
	var headshot_oneshot: bool = _read_bool_prop(hit_info, weapon_def, "headshot_oneshot", false)
	var raw_damage: float = _read_damage_prop(hit_info, weapon_def, 25.0)

	# Enforce exact canonical GDD weapon rules by weapon_id
	match weapon_id:
		"hammer":
			# GDD: Standing -> 1-hit KO; Knocked-out / Zip-tied -> 1-hit instant lethal ("khử thẳng")
			if was_incapacitated:
				brain.eliminate_npc(impulse, attacker_peer_id, weapon_id)
			else:
				brain.knockout_npc(impulse, brain.ko_duration_seconds, attacker_peer_id, weapon_id)
		"barrett_50cal", "katana":
			# GDD: 1 hit anywhere = instant lethal oneshot
			brain.eliminate_npc(impulse, attacker_peer_id, weapon_id)
		"silenced_pistol", "ak47":
			# GDD: 1 headshot = instant lethal; 2 body hits = lethal (50.0 * 2 = 100.0)
			if effective_is_head:
				brain.eliminate_npc(impulse, attacker_peer_id, weapon_id)
			else:
				brain.apply_lethal_damage(50.0, impulse, attacker_peer_id, weapon_id)
		"axe":
			# GDD: 2 hits = lethal (50.0 * 2 = 100.0)
			brain.apply_lethal_damage(50.0, impulse, attacker_peer_id, weapon_id)
		"knife":
			# GDD: 3 hits = lethal (34.0 * 3 = 102.0 >= 100.0)
			brain.apply_lethal_damage(34.0, impulse, attacker_peer_id, weapon_id)
		"fists":
			# GDD: Weak non-lethal KO (multiple punches to knock out ~60s, never lethal)
			var fist_dmg: float = 34.0 if effective_is_head else 25.0
			brain.apply_non_lethal_stun_damage(fist_dmg, impulse, attacker_peer_id, weapon_id)
		"bat", "pan", "crowbar":
			# GDD: Non-lethal KO (~60s ragdoll, 2 hits base, never lethal even on downed targets)
			if knockout_on_standing:
				brain.knockout_npc(impulse, brain.ko_duration_seconds, attacker_peer_id, weapon_id)
			else:
				var blunt_dmg: float = maxf(raw_damage, 50.0)
				brain.apply_non_lethal_stun_damage(blunt_dmg, impulse, attacker_peer_id, weapon_id)
		_:
			# Fallback for custom WeaponDef or synthetic test dictionaries
			if knockout_on_standing and lethal_on_knocked_out:
				if was_incapacitated:
					brain.eliminate_npc(impulse, attacker_peer_id, weapon_id)
				else:
					brain.knockout_npc(impulse, brain.ko_duration_seconds, attacker_peer_id, weapon_id)
			elif is_lethal:
				if effective_is_head and headshot_oneshot:
					brain.eliminate_npc(impulse, attacker_peer_id, weapon_id)
				else:
					brain.apply_lethal_damage(raw_damage, impulse, attacker_peer_id, weapon_id)
			else:
				if knockout_on_standing:
					brain.knockout_npc(impulse, brain.ko_duration_seconds, attacker_peer_id, weapon_id)
				else:
					var stun_dmg: float = raw_damage * (1.5 if effective_is_head else 1.0)
					brain.apply_non_lethal_stun_damage(stun_dmg, impulse, attacker_peer_id, weapon_id)

	var result: Dictionary = {
		"handled": true,
		"weapon_id": weapon_id,
		"is_head": effective_is_head,
		"state": brain.state,
		"hp": brain.hp,
		"ko_hp": brain.ko_hp,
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
	if hit_info.has("standing_damage"):
		return float(hit_info["standing_damage"])
	if hit_info.has("damage"):
		return float(hit_info["damage"])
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
	if attacker is Node3D and is_instance_valid(attacker) and brain.is_inside_tree():
		var attacker_3d: Node3D = attacker as Node3D
		var away: Vector3 = (brain.global_position - attacker_3d.global_position)
		away.y = 0.0
		if away.length_squared() > 0.001:
			return away.normalized() * 5.5 + Vector3(0.0, 2.0, 0.0)
	return Vector3(0.0, 2.2, 4.5)
