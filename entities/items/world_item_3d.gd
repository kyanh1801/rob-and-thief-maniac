class_name WorldItem3D
extends RigidBody3D

## Physical 3D item in the world supporting Light loot, Shop weapons/consumables,
## Utility belt items, Special Map clues, and Heavy Two-Handed loot.
## Includes Host-authoritative ENet Co-op atomic pickup lock, drop/throw sync, and SFX.

signal item_picked_up(item_id: String, peer_id: int)
signal item_impact_noise_emitted(world_pos: Vector3, radius: float)
signal item_condition_dented(new_condition_pct: float, impact_speed: float)
signal item_condition_restored(new_condition_pct: float, by_peer_id: int)
signal item_decoded_boosted(new_effective_value: int, by_peer_id: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6
const BASE_LIGHT_ITEM_VISIBILITY_RANGE_M: float = 42.0

@export var item_id: String = "gold_ring"
@export var display_name_vi: String = ""
@export var base_value: int = -1
@export var is_stolen_loot: bool = true
@export var override_stolen_flag: bool = false
@export var is_heavy_two_handed: bool = false
@export var utility_type: String = ""
@export var special_clue_id: String = ""
@export var stack_count: int = 1
@export var brought_before_heist: bool = false
@export var prior_night_extracted: bool = false
@export var stashed_from_prior_night: bool = false
@export var is_fragile: bool = false
@export var condition_pct: float = 100.0
@export var card_hidden_balance: int = -1
@export var is_decoded_boosted: bool = false

var is_being_carried: bool = false
var carrier_peer_id: int = 0
var is_sold_or_consumed: bool = false
var detached_from_container: bool = false
var carried_duffle_payload: Array[Dictionary] = []
var material_physics_class: String = "metal"
var throw_spin_rad: float = 3.2
var impact_sfx_id: String = "clutter_rattle"
var _pickup_locked: bool = false

var _prev_linear_velocity: Vector3 = Vector3.ZERO
var _peak_airborne_speed: float = 0.0
var _spawn_grace_timer: float = 0.25
var _impact_cooldown: float = 0.0
var _armed_drop_noise: bool = false
var _glint_mat: ShaderMaterial = null

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D
@onready var fallback_mesh: MeshInstance3D = get_node_or_null("VisualRoot/FallbackMesh") as MeshInstance3D


func _ready() -> void:
	add_to_group("world_item")
	add_to_group("interactable")
	can_sleep = true
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	_connect_settings_manager()
	_ensure_child_nodes()
	_apply_item_metadata()


func _physics_process(delta: float) -> void:
	if (sleeping or freeze or is_being_carried) and _spawn_grace_timer <= 0.0 and _impact_cooldown <= 0.0:
		_prev_linear_velocity = Vector3.ZERO
		_peak_airborne_speed = 0.0
		return
	if _spawn_grace_timer > 0.0:
		_spawn_grace_timer = maxf(0.0, _spawn_grace_timer - delta)
	if _impact_cooldown > 0.0:
		_impact_cooldown = maxf(0.0, _impact_cooldown - delta)
	if not sleeping and not freeze and not is_being_carried:
		_prev_linear_velocity = linear_velocity
		_peak_airborne_speed = maxf(_peak_airborne_speed, linear_velocity.length())
	else:
		_prev_linear_velocity = Vector3.ZERO
		_peak_airborne_speed = 0.0


func setup_from_id(p_item_id: String, p_brought_before_heist: bool = false) -> void:
	setup_from_item_id(p_item_id, p_brought_before_heist)


func configure(p_item_id: String, p_brought_before_heist: bool = false) -> void:
	setup_from_item_id(p_item_id, p_brought_before_heist)


func setup_from_item_id(
	p_item_id: String,
	p_brought_before_heist: bool = false,
	p_force_stolen_flag: int = -1
) -> void:
	item_id = p_item_id
	brought_before_heist = p_brought_before_heist
	stashed_from_prior_night = false
	display_name_vi = ""
	base_value = -1
	utility_type = ""
	special_clue_id = ""
	condition_pct = 100.0
	is_fragile = false
	card_hidden_balance = -1
	is_decoded_boosted = false
	detached_from_container = false
	carried_duffle_payload.clear()
	_peak_airborne_speed = 0.0
	if p_force_stolen_flag >= 0:
		override_stolen_flag = true
		is_stolen_loot = (p_force_stolen_flag > 0)
	else:
		override_stolen_flag = false
	if is_inside_tree():
		_ensure_child_nodes()
	_apply_item_metadata()


func configure_from_slot_dict(slot_data: Dictionary) -> void:
	var prev_item_id: String = item_id
	item_id = str(slot_data.get("item_id", item_id))
	if item_id != prev_item_id:
		display_name_vi = ""
		base_value = -1
		utility_type = ""
		is_fragile = false
	if slot_data.has("display_name_vi") and not str(slot_data["display_name_vi"]).is_empty():
		display_name_vi = str(slot_data["display_name_vi"])
	brought_before_heist = bool(slot_data.get("brought_before_heist", brought_before_heist))
	prior_night_extracted = bool(slot_data.get("prior_night_extracted", prior_night_extracted))
	stashed_from_prior_night = bool(slot_data.get("stashed_from_prior_night", stashed_from_prior_night))
	if stashed_from_prior_night:
		prior_night_extracted = true
		brought_before_heist = true
	if prior_night_extracted:
		brought_before_heist = true
	stack_count = maxi(1, int(slot_data.get("count", 1)))
	if slot_data.has("is_stolen_loot"):
		override_stolen_flag = true
		is_stolen_loot = bool(slot_data["is_stolen_loot"])
	if slot_data.has("base_value") and int(slot_data["base_value"]) >= 0:
		base_value = int(slot_data["base_value"])
	if slot_data.has("special_clue_id") and not str(slot_data["special_clue_id"]).is_empty():
		special_clue_id = str(slot_data["special_clue_id"])
	if slot_data.has("condition_pct"):
		condition_pct = clampf(float(slot_data["condition_pct"]), 25.0, 100.0)
	if slot_data.has("card_hidden_balance"):
		card_hidden_balance = int(slot_data["card_hidden_balance"])
	is_decoded_boosted = bool(slot_data.get("is_decoded_boosted", is_decoded_boosted))
	if slot_data.has("carried_duffle_payload") and slot_data["carried_duffle_payload"] is Array:
		carried_duffle_payload.clear()
		for raw_e: Variant in (slot_data["carried_duffle_payload"] as Array):
			if raw_e is Dictionary:
				carried_duffle_payload.append((raw_e as Dictionary).duplicate(true))
	if is_inside_tree():
		_ensure_child_nodes()
	_apply_item_metadata()


func to_slot_dict() -> Dictionary:
	var out: Dictionary = {
		"item_id": item_id,
		"display_name_vi": display_name_vi,
		"base_value": maxi(0, base_value),
		"effective_value": get_effective_value(),
		"condition_pct": condition_pct,
		"is_fragile": is_fragile,
		"is_decoded_boosted": is_decoded_boosted,
		"card_hidden_balance": get_or_roll_card_balance() if ModelLoaderHelper.is_bank_card_item(self, item_id) else -1,
		"is_stolen_loot": is_stolen_loot,
		"brought_before_heist": brought_before_heist or prior_night_extracted or stashed_from_prior_night,
		"prior_night_extracted": prior_night_extracted or stashed_from_prior_night or (brought_before_heist and is_stolen_loot),
		"stashed_from_prior_night": stashed_from_prior_night,
		"special_clue_id": special_clue_id,
		"count": stack_count,
	}
	if not carried_duffle_payload.is_empty():
		out["carried_duffle_payload"] = get_duffle_payload()
	return out


func get_effective_value() -> int:
	var raw_val: int = maxi(0, base_value)
	if raw_val <= 0:
		return 0
	var val_f: float = float(raw_val)
	if condition_pct < 99.95:
		val_f *= clampf(condition_pct / 100.0, 0.25, 1.0)
	if is_decoded_boosted:
		val_f *= 1.35
	return maxi(1, roundi(val_f))


func has_duffle_payload() -> bool:
	return not carried_duffle_payload.is_empty()


func get_duffle_payload() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in carried_duffle_payload:
		out.append(e.duplicate(true))
	return out


func get_duffle_payload_count() -> int:
	return carried_duffle_payload.size()


func get_duffle_payload_total_value() -> int:
	var sum_val: int = 0
	for e: Dictionary in carried_duffle_payload:
		sum_val += ModelLoaderHelper.compute_slot_dict_effective_value(self, e)
	return sum_val


func set_duffle_payload(items: Array) -> void:
	carried_duffle_payload.clear()
	for raw_e: Variant in items:
		if raw_e is Dictionary:
			var dup: Dictionary = (raw_e as Dictionary).duplicate(true)
			dup["effective_value"] = ModelLoaderHelper.compute_slot_dict_effective_value(self, dup)
			carried_duffle_payload.append(dup)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_duffle_payload.rpc(carried_duffle_payload)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_duffle_payload(synced_items: Array) -> void:
	carried_duffle_payload.clear()
	for raw_e: Variant in synced_items:
		if raw_e is Dictionary:
			carried_duffle_payload.append((raw_e as Dictionary).duplicate(true))


func apply_decoded_boost(by_peer_id: int = 1) -> bool:
	if is_decoded_boosted or is_sold_or_consumed:
		return false
	is_decoded_boosted = true
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "decoder_lock", pos, -0.5, 0.04, false)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_decoded_boost.rpc(true, by_peer_id)
	item_decoded_boosted.emit(get_effective_value(), by_peer_id)
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_decoded_boost(boosted_now: bool, by_peer_id: int) -> void:
	is_decoded_boosted = boosted_now
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "decoder_lock", pos, -1.0, 0.04, false)
	item_decoded_boosted.emit(get_effective_value(), by_peer_id)


func get_or_roll_card_balance() -> int:
	if card_hidden_balance > 0:
		return card_hidden_balance
	var reg: Node = ModelLoaderHelper.get_autoload(self, "GameRegistry")
	if reg != null and reg.has_method("roll_card_hidden_balance"):
		card_hidden_balance = int(reg.call("roll_card_hidden_balance", item_id))
		if card_hidden_balance > 0:
			return card_hidden_balance
	var meta: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, item_id)
	var cmin: int = int(meta.get("card_min_balance", 0))
	var cmax: int = int(meta.get("card_max_balance", 0))
	if cmax > 0 and cmax >= cmin:
		card_hidden_balance = randi_range(cmin, cmax)
		return card_hidden_balance
	return maxi(130, base_value)


func is_light_carryable_loot() -> bool:
	if is_heavy_two_handed or not is_stolen_loot:
		return false
	if not utility_type.is_empty():
		return false
	if override_stolen_flag:
		return is_stolen_loot and (not is_heavy_two_handed) and utility_type.is_empty()
	return ModelLoaderHelper.is_light_carryable_loot(
		self, item_id, is_stolen_loot, is_heavy_two_handed, utility_type
	)


func is_blackbay_target_item() -> bool:
	if not is_stolen_loot or item_id.is_empty():
		return false
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs == null:
		return false
	if gs.has_method("is_blackbay_target_item"):
		return bool(gs.call("is_blackbay_target_item", item_id))
	if gs.has_method("has_active_blackbay_order_for_item"):
		return bool(gs.call("has_active_blackbay_order_for_item", item_id))
	if gs.has_method("get_blackbay_multiplier_for_item"):
		return float(gs.call("get_blackbay_multiplier_for_item", item_id)) > 1.01
	return false


func is_blackbay_order_match() -> bool:
	return is_blackbay_target_item()


func get_blackbay_multiplier() -> float:
	if not is_stolen_loot or item_id.is_empty():
		return 1.0
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("get_blackbay_multiplier_for_item"):
		var mult: float = float(gs.call("get_blackbay_multiplier_for_item", item_id))
		return maxf(1.0, mult)
	return 1.85 if is_blackbay_target_item() else 1.0


func get_blackbay_badge_text() -> String:
	if not is_stolen_loot or item_id.is_empty():
		return ""
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("get_blackbay_badge_text"):
		var badge: String = str(gs.call("get_blackbay_badge_text", item_id)).strip_edges()
		if not badge.is_empty():
			return badge
	var mult: float = get_blackbay_multiplier()
	if mult > 1.01:
		return "[BLACKBAY x%.2f]" % mult
	return ""


func get_interaction_prompt() -> String:
	var label: String = display_name_vi if not display_name_vi.is_empty() else item_id
	if ModelLoaderHelper.is_duffle_bag_item(item_id) and not carried_duffle_payload.is_empty():
		return "[E] Nhặt %s (%d/4 món • +$%d)" % [label, carried_duffle_payload.size(), get_duffle_payload_total_value()]
	var cond_suffix: String = ""
	if is_fragile and condition_pct < 99.5:
		cond_suffix = " [Độ mới: %d%%]" % roundi(condition_pct)
	if is_decoded_boosted:
		cond_suffix += " [Giải mã x1.35]"
	var bb_badge: String = get_blackbay_badge_text()
	if not bb_badge.is_empty():
		cond_suffix += " " + bb_badge
	if is_heavy_two_handed:
		return "[E] Bê %s%s (Vật nặng 2 tay)" % [label, cond_suffix]
	if is_light_carryable_loot():
		return "[E] Nhặt cầm tay %s%s" % [label, cond_suffix]
	return "[E] Nhặt %s%s" % [label, cond_suffix]


func interact(player: Node) -> bool:
	return try_pickup_or_carry(player)


func try_pickup_or_carry(player: Node) -> bool:
	if is_sold_or_consumed or is_being_carried or _pickup_locked or player == null:
		return false

	var peer_id: int = int(player.get("peer_id")) if "peer_id" in player else 1

	# In online Co-op, Clients request atomic pickup/carry on Host (peer 1) to prevent duplication!
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_pickup.rpc_id(1, peer_id)
		return true

	return _execute_authoritative_pickup(peer_id, player)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_pickup(requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender_id: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender_id if sender_id > 0 else requester_peer_id
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
	_execute_authoritative_pickup(pid, ply)


func _execute_authoritative_pickup(peer_id: int, player: Node) -> bool:
	if is_sold_or_consumed or is_being_carried or _pickup_locked:
		return false

	if is_heavy_two_handed:
		if player == null:
			player = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
		if player != null and player.has_method("try_start_heavy_carry"):
			var carried_ok: bool = bool(player.call("try_start_heavy_carry", self))
			if carried_ok and ModelLoaderHelper.is_online_multiplayer(self):
				_rpc_sync_carried_state.rpc(true, peer_id)
			return carried_ok
		return false

	# Wave 3: Stolen Light Loot physically lifts & floats in front of hands at 100% move speed!
	if is_light_carryable_loot():
		if player == null:
			player = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
		if player != null and player.has_method("try_start_light_carry"):
			var light_ok: bool = bool(player.call("try_start_light_carry", self))
			if light_ok:
				if not special_clue_id.is_empty():
					ModelLoaderHelper.register_special_clue(self, special_clue_id)
				if ModelLoaderHelper.is_online_multiplayer(self):
					_rpc_sync_carried_state.rpc(true, peer_id)
				return true
			return false

	_pickup_locked = true

	# 1. Utility belt items do not occupy main hotbar slots
	if utility_type in ["lockpick", "ziptie", "glass_cutter", "stethoscope"]:
		if ModelLoaderHelper.add_utility_item(self, peer_id, utility_type, stack_count):
			_consume_and_despawn_everywhere(peer_id)
			return true
		_pickup_locked = false
		return false

	# 2. Ammo packs replenish player's reserve directly
	if item_id in ["ammo_pistol", "ammo_rifle", "ammo_50bmg"]:
		var added_ammo: int = 12
		if item_id == "ammo_rifle":
			added_ammo = 30
		elif item_id == "ammo_50bmg":
			added_ammo = 5
		var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
		if pps != null and pps.has_method("add_ammo"):
			pps.call("add_ammo", peer_id, item_id, added_ammo * stack_count)
			_consume_and_despawn_everywhere(peer_id)
			return true
		elif player != null and player.has_method("add_ammo_reserve"):
			player.call("add_ammo_reserve", item_id, added_ammo * stack_count)
			_consume_and_despawn_everywhere(peer_id)
			return true
		_pickup_locked = false
		return false

	# 3. Light loot, clues, weapons, medkit, walkie-talkie, hacker_deck -> Hotbar
	var added_to_hb: bool = false
	if player != null and player.has_method("try_add_world_item_to_hotbar"):
		added_to_hb = bool(player.call("try_add_world_item_to_hotbar", self))
	else:
		var pps2: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
		if pps2 != null and pps2.has_method("add_hotbar_item"):
			added_to_hb = int(pps2.call("add_hotbar_item", peer_id, item_id)) >= 0

	if added_to_hb:
		if not special_clue_id.is_empty():
			ModelLoaderHelper.register_special_clue(self, special_clue_id)
		if ModelLoaderHelper.is_duffle_bag_item(item_id) and not carried_duffle_payload.is_empty():
			var overflow_entries: Array[Dictionary] = []
			for p_entry: Dictionary in carried_duffle_payload:
				if not ModelLoaderHelper.pack_item_into_duffle(self, peer_id, p_entry, 4):
					overflow_entries.append(p_entry)
			if not overflow_entries.is_empty() and is_inside_tree() and get_parent() != null:
				var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
				if item_ps != null:
					for ov_idx: int in range(overflow_entries.size()):
						var ov_wi: WorldItem3D = item_ps.instantiate() as WorldItem3D
						ov_wi.name = "DuffleOverflow_%d_%d" % [peer_id, ov_idx]
						get_parent().add_child(ov_wi)
						ov_wi.global_position = global_position + Vector3(float(ov_idx) * 0.18, 0.22, 0.0)
						ov_wi.configure_from_slot_dict(overflow_entries[ov_idx])
		_consume_and_despawn_everywhere(peer_id)
		return true

	_pickup_locked = false
	return false


func consume_and_despawn_authoritative(peer_id: int = 1, play_pickup_sfx: bool = false) -> void:
	if is_sold_or_consumed:
		return
	if play_pickup_sfx:
		ModelLoaderHelper.play_sfx_3d(self, "item_pickup", global_position, -2.0, 0.08, false)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_consume_and_despawn.rpc(peer_id, play_pickup_sfx)
	else:
		_apply_local_consume(peer_id)


func _consume_and_despawn_everywhere(peer_id: int) -> void:
	consume_and_despawn_authoritative(peer_id, true)


@rpc("authority", "call_local", "reliable")
func _rpc_consume_and_despawn(peer_id: int, play_sfx: bool) -> void:
	if play_sfx:
		ModelLoaderHelper.play_sfx_3d(self, "item_pickup", global_position, -2.0, 0.08, false)
	_apply_local_consume(peer_id)


func request_authoritative_pocket(
	requester_peer_id: int,
	select_slot_after: int = -1,
	player_hint: Node = null
) -> bool:
	if is_sold_or_consumed:
		return false
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_pocket.rpc_id(1, requester_peer_id, select_slot_after)
		return true
	return _execute_authoritative_pocket(requester_peer_id, select_slot_after, player_hint)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_pocket(requester_peer_id: int, select_slot_after: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender_id: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender_id if sender_id > 0 else requester_peer_id
	_execute_authoritative_pocket(pid, select_slot_after, null)


func _execute_authoritative_pocket(
	peer_id: int,
	select_slot_after: int = -1,
	player_hint: Node = null
) -> bool:
	if is_sold_or_consumed:
		return false
	var ply: Node3D = player_hint as Node3D if (player_hint is Node3D and is_instance_valid(player_hint)) else null
	if ply == null:
		ply = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	if ply == null:
		return false

	var slot_idx: int = -1
	if ply.has_method("add_world_item_to_hotbar_slot"):
		slot_idx = int(ply.call("add_world_item_to_hotbar_slot", self))
	elif ply.has_method("try_add_world_item_to_hotbar"):
		slot_idx = 0 if bool(ply.call("try_add_world_item_to_hotbar", self)) else -1
	if slot_idx < 0:
		return false

	if not special_clue_id.is_empty():
		ModelLoaderHelper.register_special_clue(self, special_clue_id)
	if select_slot_after >= 0 and ply.has_method("select_hotbar_slot"):
		ply.call("select_hotbar_slot", select_slot_after)
	var sfx_pos: Vector3 = ply.global_position if ply.is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "pocket_stash", sfx_pos, -1.5, 0.05, true)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_confirm_pocket_and_despawn.rpc(peer_id, slot_idx, select_slot_after)
	else:
		if ply.has_method("on_carried_light_pocketed_locally"):
			ply.call("on_carried_light_pocketed_locally", self, slot_idx, select_slot_after)
		_apply_local_consume(peer_id)
	return true


@rpc("any_peer", "call_local", "reliable")
func _rpc_confirm_pocket_and_despawn(peer_id: int, slot_idx: int, select_slot_after: int) -> void:
	if multiplayer != null and multiplayer.get_remote_sender_id() > 1:
		return
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	if ply != null and ply.has_method("on_carried_light_pocketed_locally"):
		ply.call("on_carried_light_pocketed_locally", self, slot_idx, select_slot_after)
	_apply_local_consume(peer_id)


func _apply_local_consume(peer_id: int) -> void:
	is_sold_or_consumed = true
	detached_from_container = true
	_pickup_locked = true
	if carrier_peer_id > 0:
		var carrier: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, carrier_peer_id)
		if carrier != null and carrier.has_method("detach_if_carrying_target"):
			carrier.call("detach_if_carrying_target", self)
	item_picked_up.emit(item_id, peer_id)
	queue_free()


@rpc("any_peer", "call_local", "reliable")
func _rpc_sync_carried_state(carried: bool, by_peer_id: int) -> void:
	set_carried_state(carried, by_peer_id)
	var carrier: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, by_peer_id)
	if carrier != null:
		if carried:
			if is_heavy_two_handed:
				if carrier.has_method("attach_synced_heavy_item"):
					carrier.call("attach_synced_heavy_item", self)
			else:
				if carrier.has_method("attach_synced_light_item"):
					carrier.call("attach_synced_light_item", self)
		else:
			if carrier.has_method("detach_if_carrying_target"):
				carrier.call("detach_if_carrying_target", self)


func set_carried_state(carried: bool, by_peer_id: int = 0) -> void:
	is_being_carried = carried
	if carried:
		detached_from_container = true
		_pickup_locked = true
		carrier_peer_id = by_peer_id
		freeze = true
		collision_layer = 0
		collision_mask = 0
		ModelLoaderHelper.play_sfx_3d(self, "item_pickup", global_position, -3.0, 0.06, false)
	else:
		_pickup_locked = false
		freeze = false
		_armed_drop_noise = true
		_spawn_grace_timer = 0.0
		_apply_physics_layers()
	apply_visibility_range_from_settings()


func arm_throw_or_drop(by_peer_id: int, impulse: Vector3) -> void:
	set_carried_state(false, by_peer_id)
	carrier_peer_id = by_peer_id
	var init_vel: Vector3 = impulse / maxf(mass, 0.1)
	if init_vel.length() > 3.5 and has_meta("trunk_reentry_block_until_msec"):
		remove_meta("trunk_reentry_block_until_msec")
	_prev_linear_velocity = init_vel
	_peak_airborne_speed = init_vel.length()
	apply_central_impulse(impulse)
	_apply_throw_tumble_torque(init_vel)
	if ModelLoaderHelper.is_online_multiplayer(self):
		_rpc_sync_drop_impulse.rpc(global_position, global_rotation, impulse, by_peer_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_sync_drop_impulse(pos: Vector3, rot: Vector3, impulse: Vector3, by_peer_id: int) -> void:
	var carrier: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, by_peer_id)
	if carrier != null and carrier.has_method("detach_if_carrying_target"):
		carrier.call("detach_if_carrying_target", self)
	global_position = pos
	global_rotation = rot
	set_carried_state(false, by_peer_id)
	var init_vel: Vector3 = impulse / maxf(mass, 0.1)
	_prev_linear_velocity = init_vel
	_peak_airborne_speed = init_vel.length()
	apply_central_impulse(impulse)
	_apply_throw_tumble_torque(init_vel)


func _apply_throw_tumble_torque(init_vel: Vector3) -> void:
	var speed_mag: float = init_vel.length()
	if speed_mag < 1.1 or throw_spin_rad <= 0.01:
		return
	var tumble_axis: Vector3 = init_vel.cross(Vector3.UP)
	if tumble_axis.length_squared() < 0.001:
		tumble_axis = Vector3.RIGHT
	else:
		tumble_axis = (tumble_axis.normalized() + Vector3(0.22, 0.16, -0.18)).normalized()
	var box_sz: Vector3 = Vector3(0.30, 0.25, 0.30)
	if collision_shape != null and collision_shape.shape is BoxShape3D:
		box_sz = (collision_shape.shape as BoxShape3D).size
	var approx_inertia: float = maxf(
		(1.0 / 12.0) * mass * (box_sz.x * box_sz.x + box_sz.y * box_sz.y + box_sz.z * box_sz.z),
		0.0015
	)
	var target_omega: float = throw_spin_rad * clampf(speed_mag / 5.0, 0.25, 1.35)
	apply_torque_impulse(tumble_axis * (approx_inertia * target_omega))


func emit_manual_drop_impact(impact_speed: float = 6.0) -> float:
	if _spawn_grace_timer <= 0.0 and not is_being_carried and is_fragile and impact_speed > 5.5:
		apply_impact_dent(impact_speed)
	var radius: float = _compute_impact_noise_radius(impact_speed)
	if radius > 0.0:
		var sfx_key: String = _resolve_impact_sfx_key()
		var vol_db: float = _compute_impact_volume_db(impact_speed)
		ModelLoaderHelper.emit_world_noise(self, global_position, radius, "item_impact", carrier_peer_id)
		ModelLoaderHelper.play_sfx_3d(self, sfx_key, global_position, vol_db, 0.08, false)
		if impact_speed > 2.4:
			_spawn_landing_impact_burst(impact_speed)
		item_impact_noise_emitted.emit(global_position, radius)
	return radius


func apply_impact_dent(impact_speed: float) -> float:
	if not is_fragile or is_being_carried or is_sold_or_consumed or impact_speed <= 5.5:
		return condition_pct
	var dent: float = clampf((impact_speed - 5.0) * 6.5, 8.0, 35.0)
	var new_cond: float = clampf(condition_pct - dent, 25.0, 100.0)
	if absf(new_cond - condition_pct) < 0.05:
		return condition_pct
	condition_pct = new_cond
	_peak_airborne_speed = 0.0
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "electronics_dent", pos, -0.5, 0.06, false)
	_spawn_fragile_dent_sparks()
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_condition_dent.rpc(condition_pct, impact_speed)
	item_condition_dented.emit(condition_pct, impact_speed)
	return condition_pct


@rpc("any_peer", "call_remote", "reliable")
func _rpc_sync_condition_dent(cond_now: float, impact_speed: float) -> void:
	condition_pct = clampf(cond_now, 25.0, 100.0)
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "electronics_dent", pos, -1.0, 0.06, false)
	_spawn_fragile_dent_sparks()
	item_condition_dented.emit(condition_pct, impact_speed)


func restore_full_condition(by_peer_id: int = 1) -> float:
	condition_pct = 100.0
	_peak_airborne_speed = 0.0
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "wrench_repair", pos, -0.5, 0.05, false)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_condition_restored.rpc(100.0, by_peer_id)
	item_condition_restored.emit(condition_pct, by_peer_id)
	return condition_pct


@rpc("any_peer", "call_remote", "reliable")
func _rpc_sync_condition_restored(cond_now: float, by_peer_id: int) -> void:
	condition_pct = clampf(cond_now, 25.0, 100.0)
	_peak_airborne_speed = 0.0
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "wrench_repair", pos, -1.0, 0.05, false)
	item_condition_restored.emit(condition_pct, by_peer_id)


func _spawn_fragile_dent_sparks() -> void:
	if not is_inside_tree():
		return
	var fx := _FragileDentSparkFX.new()
	fx.top_level = true
	add_child(fx)
	fx.global_position = global_position + Vector3(0.0, 0.16, 0.0)


func _on_body_entered(_body: Node) -> void:
	if is_being_carried or is_sold_or_consumed:
		return
	if _spawn_grace_timer > 0.0 and not _armed_drop_noise:
		return
	if _impact_cooldown > 0.0:
		return

	var raw_impact_speed: float = maxf(
		maxf(linear_velocity.length(), _prev_linear_velocity.length()),
		_peak_airborne_speed
	)
	_peak_airborne_speed = 0.0
	var speed: float = raw_impact_speed
	if _armed_drop_noise and speed < 3.0:
		speed = 4.5 if is_heavy_two_handed else 2.8
	if speed < 2.2:
		return

	if _spawn_grace_timer <= 0.0 and is_fragile and raw_impact_speed > 5.5 and ModelLoaderHelper.is_host_authority(self):
		apply_impact_dent(raw_impact_speed)

	var radius: float = _compute_impact_noise_radius(speed)
	if radius > 0.0:
		_impact_cooldown = 0.25
		_armed_drop_noise = false
		var sfx_key: String = _resolve_impact_sfx_key()
		var vol_db: float = _compute_impact_volume_db(speed)
		ModelLoaderHelper.emit_world_noise(self, global_position, radius, "item_impact", carrier_peer_id)
		ModelLoaderHelper.play_sfx_3d(
			self,
			sfx_key,
			global_position,
			vol_db,
			0.09,
			false
		)
		if speed > 2.4:
			_spawn_landing_impact_burst(speed)
		item_impact_noise_emitted.emit(global_position, radius)


func _resolve_impact_sfx_key() -> String:
	if not impact_sfx_id.is_empty():
		return impact_sfx_id
	return "metallic_safe_thud" if is_heavy_two_handed else "clutter_rattle"


func _compute_impact_volume_db(speed: float) -> float:
	var t: float = clampf((speed - 2.2) / 6.5, 0.0, 1.0)
	if is_heavy_two_handed:
		return lerpf(-2.2, 1.4, t)
	return lerpf(-7.2, -0.5, t)


func _spawn_landing_impact_burst(impact_speed: float) -> void:
	if not is_inside_tree():
		return
	var fx := _ItemImpactBurst3D.new()
	fx.configure(material_physics_class, is_heavy_two_handed, impact_speed)
	fx.top_level = true
	add_child(fx)
	fx.global_position = global_position + Vector3(0.0, 0.08, 0.0)


func get_physics_profile() -> Dictionary:
	var reg: Node = ModelLoaderHelper.get_autoload(self, "GameRegistry")
	if reg != null and reg.has_method("get_item_physics_profile") and (not reg.has_method("has_item") or bool(reg.call("has_item", item_id))):
		var raw_prof: Variant = reg.call("get_item_physics_profile", item_id)
		if raw_prof is Dictionary and not (raw_prof as Dictionary).is_empty():
			return raw_prof as Dictionary
	var fallback_class: String = "metal"
	if item_id in ["gold_ring", "gold_watch", "gold_statue", "diamond_necklace"]:
		fallback_class = "jewelry"
	elif is_fragile or item_id in ["laptop", "crypto_wallet", "hacker_deck", "card_decoder", "big_tv", "painting", "walkie_talkie", "decoy_lure"]:
		fallback_class = "glass_electronics"
	elif ModelLoaderHelper.is_duffle_bag_item(item_id) or item_id in ["cash_bundle", "secret_dossier_1", "secret_dossier_2", "secret_dossier_3", "medkit", "sleep_meat"]:
		fallback_class = "fabric"
	elif item_id in ["baseball_bat", "guitar", "chair_wood"]:
		fallback_class = "wood"

	var fallback_mass: float = 42.0 if item_id == "heavy_safe" else (22.0 if is_heavy_two_handed else 1.2)
	var friction_val: float = 0.72
	var bounce_val: float = 0.14
	var lin_damp: float = 0.12
	var ang_damp: float = 0.45
	var spin_val: float = 3.2
	var sfx_val: String = "clutter_rattle"
	if fallback_class == "metal":
		if is_heavy_two_handed:
			friction_val = 0.86
			bounce_val = 0.08
			lin_damp = 0.22
			ang_damp = 0.88
			spin_val = 1.15
			sfx_val = "metallic_safe_thud"
		else:
			friction_val = 0.68
			bounce_val = 0.18
			ang_damp = 0.48
			spin_val = 4.2
	elif fallback_class == "glass_electronics":
		friction_val = 0.52
		bounce_val = 0.18
		lin_damp = 0.10
		ang_damp = 0.38
		spin_val = 1.25 if is_heavy_two_handed else 2.4
		sfx_val = "electronics_dent" if is_fragile else "clutter_rattle"
	elif fallback_class == "jewelry":
		friction_val = 0.44
		bounce_val = 0.32
		lin_damp = 0.08
		ang_damp = 0.30
		spin_val = 5.4
		sfx_val = "jewelry_clink"
	elif fallback_class == "fabric":
		friction_val = 0.90
		bounce_val = 0.14
		lin_damp = 0.18
		ang_damp = 0.82
		spin_val = 2.2
		sfx_val = "fabric_duffle_thud"
	elif fallback_class == "wood":
		friction_val = 0.74
		bounce_val = 0.20
		ang_damp = 0.50
		spin_val = 4.6
		sfx_val = "wood_splinter_crack"
	return {
		"item_id": item_id,
		"material_physics_class": fallback_class,
		"is_heavy": is_heavy_two_handed,
		"mass": fallback_mass,
		"friction": friction_val,
		"bounce": bounce_val,
		"linear_damp": lin_damp,
		"angular_damp": ang_damp,
		"throw_spin": spin_val,
		"impact_sfx": sfx_val,
	}


func _compute_impact_noise_radius(speed: float) -> float:
	if speed < 2.0:
		return 0.0
	if is_heavy_two_handed:
		return clampf(speed * 2.8, 10.0, 22.0)
	# Wave 1 balance (#21): Light item drop noise strictly 2.5m..5.5m
	return clampf(speed * 0.95, 2.5, 5.5)


func get_visual_height_above_origin() -> float:
	if collision_shape != null and collision_shape.shape is BoxShape3D:
		return ((collision_shape.shape as BoxShape3D).size.y * 0.5) + maxf(collision_shape.position.y, 0.0)
	return 0.26


func _ensure_child_nodes() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.3, 0.25, 0.3)
		collision_shape.shape = box
		add_child(collision_shape)
	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)
	if fallback_mesh == null:
		fallback_mesh = MeshInstance3D.new()
		fallback_mesh.name = "FallbackMesh"
		var bm := BoxMesh.new()
		bm.size = Vector3(0.3, 0.25, 0.3)
		fallback_mesh.mesh = bm
		visual_root.add_child(fallback_mesh)


func _apply_item_metadata() -> void:
	var meta: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, item_id)
	if display_name_vi.is_empty():
		display_name_vi = str(meta.get("display_name_vi", item_id))
	if base_value < 0:
		base_value = int(meta.get("base_value", 50))
	if not override_stolen_flag:
		is_stolen_loot = bool(meta.get("is_stolen_loot", false))
	is_heavy_two_handed = bool(meta.get("is_heavy", is_heavy_two_handed))
	is_fragile = bool(meta.get("is_fragile", is_fragile))
	var reg_chk: Node = ModelLoaderHelper.get_autoload(self, "GameRegistry")
	if reg_chk != null and reg_chk.has_method("is_fragile_item") and (not reg_chk.has_method("has_item") or bool(reg_chk.call("has_item", item_id))):
		is_fragile = bool(reg_chk.call("is_fragile_item", item_id))
	condition_pct = clampf(condition_pct, 25.0, 100.0)
	if utility_type.is_empty():
		utility_type = str(meta.get("utility_type", ""))
	if special_clue_id.is_empty():
		special_clue_id = str(meta.get("special_clue_id", ""))
		if special_clue_id.is_empty() and item_id.begins_with("secret_dossier_"):
			special_clue_id = item_id

	if is_heavy_two_handed:
		add_to_group("heavy_carryable")
	elif is_in_group("heavy_carryable"):
		remove_from_group("heavy_carryable")

	var phys_prof: Dictionary = get_physics_profile()
	material_physics_class = str(phys_prof.get("material_physics_class", "metal"))
	var default_mass: float = 42.0 if item_id == "heavy_safe" else (22.0 if is_heavy_two_handed else 1.2)
	mass = clampf(float(phys_prof.get("mass", default_mass)), 0.15, 80.0)
	linear_damp = clampf(float(phys_prof.get("linear_damp", 0.12)), 0.02, 2.0)
	angular_damp = clampf(float(phys_prof.get("angular_damp", 0.45)), 0.05, 4.0)
	throw_spin_rad = clampf(float(phys_prof.get("throw_spin", 3.2)), 0.0, 12.0)
	impact_sfx_id = str(phys_prof.get("impact_sfx", "metallic_safe_thud" if is_heavy_two_handed else "clutter_rattle"))
	if physics_material_override == null:
		physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = clampf(float(phys_prof.get("friction", 0.72)), 0.05, 1.0)
	physics_material_override.bounce = clampf(float(phys_prof.get("bounce", 0.14)), 0.0, 0.85)

	if is_stolen_loot:
		add_to_group("stolen_loot")
	elif is_in_group("stolen_loot"):
		remove_from_group("stolen_loot")

	if not is_being_carried:
		_apply_physics_layers()

	_rebuild_visuals(meta)


func _apply_physics_layers() -> void:
	if is_heavy_two_handed:
		collision_layer = LAYER_CARRYABLE_HEAVY
		collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_CARRYABLE_HEAVY | LAYER_VEHICLE_BODY
	else:
		collision_layer = LAYER_LOOT_LIGHT
		collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_LOOT_LIGHT | LAYER_VEHICLE_BODY


func _rebuild_visuals(meta: Dictionary) -> void:
	if collision_shape == null or visual_root == null:
		return
	var box_size: Vector3 = meta.get("size", Vector3(0.3, 0.25, 0.3))
	var new_box := BoxShape3D.new()
	new_box.size = box_size
	collision_shape.shape = new_box

	for child in visual_root.get_children():
		if child != fallback_mesh:
			child.queue_free()

	var glb_paths: Array = meta.get("glb_paths", [])
	var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null(glb_paths)
	if glb_inst != null:
		glb_inst.name = "ModelGLB"
		visual_root.add_child(glb_inst)
		if fallback_mesh != null:
			fallback_mesh.visible = false
	elif fallback_mesh != null:
		var bm := BoxMesh.new()
		bm.size = box_size
		fallback_mesh.mesh = bm
		var col: Color = meta.get("color", Color(0.8, 0.8, 0.8))
		var is_gold: bool = item_id in ["gold_ring", "gold_watch", "gold_statue"]
		fallback_mesh.material_override = ModelLoaderHelper.make_flat_material(
			col,
			0.92 if is_gold else 0.18,
			0.20 if is_gold else 0.82
		)
		fallback_mesh.visible = true

	_apply_loot_glint_if_eligible()
	apply_visibility_range_from_settings()


func _connect_settings_manager() -> void:
	var sm: Node = ModelLoaderHelper.get_autoload(self, "SettingsManager")
	if sm != null and sm.has_signal("settings_changed"):
		var cb := Callable(self, "_on_settings_manager_changed")
		if not sm.is_connected("settings_changed", cb):
			sm.connect("settings_changed", cb)


func _on_settings_manager_changed(_a: Variant = null, _b: Variant = null, _c: Variant = null, _d: Variant = null) -> void:
	apply_visibility_range_from_settings()


func apply_visibility_range_from_settings() -> void:
	if visual_root == null:
		return
	if is_being_carried or is_heavy_two_handed:
		ModelLoaderHelper.apply_visibility_range_recursive(visual_root, 0.0, 4.0, 0.0)
	else:
		var end_dist: float = BASE_LIGHT_ITEM_VISIBILITY_RANGE_M * ModelLoaderHelper.get_view_distance_scale(self)
		ModelLoaderHelper.apply_visibility_range_recursive(visual_root, end_dist, 4.5, BASE_LIGHT_ITEM_VISIBILITY_RANGE_M)


func _apply_loot_glint_if_eligible() -> void:
	if visual_root == null:
		return
	var want_glint: bool = is_light_carryable_loot() and ResourceLoader.exists("res://assets/shaders/loot_glint.gdshader")
	if not want_glint:
		_glint_mat = null
		_set_glint_overlay_recursive(visual_root, null)
		return
	if _glint_mat == null:
		var sh: Shader = load("res://assets/shaders/loot_glint.gdshader") as Shader
		if sh != null:
			_glint_mat = ShaderMaterial.new()
			_glint_mat.shader = sh
			_glint_mat.set_shader_parameter("glint_intensity", 0.18)
	if _glint_mat != null:
		_set_glint_overlay_recursive(visual_root, _glint_mat)


func _set_glint_overlay_recursive(node: Node, overlay_mat: Material) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.visible:
			mi.material_overlay = overlay_mat
	for ch: Node in node.get_children():
		_set_glint_overlay_recursive(ch, overlay_mat)


class _FragileDentSparkFX extends Node3D:
	var _elapsed: float = 0.0
	var _cubes: Array[MeshInstance3D] = []
	var _vels: Array[Vector3] = []

	func _ready() -> void:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.38, 0.92, 1.0, 0.95)
		var bm := BoxMesh.new()
		bm.size = Vector3(0.032, 0.032, 0.032)
		for d: Vector3 in [
			Vector3(0.9, 1.2, 0.4),
			Vector3(-0.8, 1.1, -0.5),
			Vector3(0.3, 1.4, -0.8),
			Vector3(-0.4, 0.9, 0.9),
			Vector3(0.0, 1.5, 0.0),
		]:
			var mi := MeshInstance3D.new()
			mi.mesh = bm
			mi.material_override = mat
			add_child(mi)
			_cubes.append(mi)
			_vels.append(d * 2.1)

	func _process(delta: float) -> void:
		_elapsed += delta
		var fade: float = clampf(1.0 - (_elapsed / 0.22), 0.1, 1.0)
		for i: int in range(_cubes.size()):
			_vels[i].y -= 9.5 * delta
			_cubes[i].position += _vels[i] * delta
			_cubes[i].scale = Vector3.ONE * fade
		if _elapsed >= 0.22:
			queue_free()


class _ItemImpactBurst3D extends Node3D:
	var _elapsed: float = 0.0
	var _lifetime: float = 0.26
	var _motels: Array[MeshInstance3D] = []
	var _vels: Array[Vector3] = []
	var _mat_class: String = "metal"
	var _is_heavy: bool = false
	var _speed: float = 4.0

	func configure(p_class: String, p_heavy: bool, p_speed: float) -> void:
		_mat_class = p_class
		_is_heavy = p_heavy
		_speed = p_speed

	func _ready() -> void:
		var dust_col := Color(0.66, 0.63, 0.58, 0.85)
		var spark_col := Color(1.0, 0.84, 0.36, 0.95)
		if _mat_class == "jewelry":
			spark_col = Color(1.0, 0.92, 0.44, 0.98)
		elif _mat_class == "glass_electronics":
			spark_col = Color(0.46, 0.92, 1.0, 0.95)
		elif _mat_class == "wood":
			dust_col = Color(0.56, 0.40, 0.24, 0.90)
			spark_col = Color(0.72, 0.54, 0.32, 0.92)
		elif _mat_class == "fabric":
			spark_col = dust_col

		var dust_mat := StandardMaterial3D.new()
		dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dust_mat.albedo_color = dust_col
		var spark_mat := StandardMaterial3D.new()
		spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		spark_mat.albedo_color = spark_col

		var dust_mesh := SphereMesh.new()
		var base_r: float = 0.055 if _is_heavy else 0.030
		dust_mesh.radius = base_r
		dust_mesh.height = base_r * 1.7
		dust_mesh.radial_segments = 6
		dust_mesh.rings = 3

		var spark_mesh := BoxMesh.new()
		spark_mesh.size = Vector3(0.026, 0.026, 0.026) if not _is_heavy else Vector3(0.038, 0.038, 0.038)

		var spd_scale: float = clampf(_speed / 5.5, 0.65, 1.75) * (1.35 if _is_heavy else 0.90)
		var dirs: Array[Vector3] = [
			Vector3(1.0, 0.55, 0.25),
			Vector3(-0.95, 0.60, -0.35),
			Vector3(0.30, 0.65, 0.95),
			Vector3(-0.35, 0.50, -0.92),
			Vector3(0.72, 1.15, -0.58),
			Vector3(-0.68, 1.25, 0.62),
		]
		for idx: int in range(dirs.size()):
			var mi := MeshInstance3D.new()
			var use_spark: bool = (idx >= 4) and (_mat_class in ["metal", "jewelry", "glass_electronics"])
			mi.mesh = spark_mesh if use_spark else dust_mesh
			mi.material_override = spark_mat if use_spark else dust_mat
			add_child(mi)
			_motels.append(mi)
			_vels.append(dirs[idx] * (1.55 * spd_scale))

	func _process(delta: float) -> void:
		_elapsed += delta
		var t: float = clampf(_elapsed / _lifetime, 0.0, 1.0)
		var fade: float = maxf(1.0 - t, 0.05)
		for i: int in range(_motels.size()):
			_vels[i].y -= 7.8 * delta
			_motels[i].position += _vels[i] * delta
			_motels[i].scale = Vector3.ONE * fade
		if _elapsed >= _lifetime:
			queue_free()
