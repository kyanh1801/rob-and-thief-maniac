class_name StealableCar3D
extends CharacterBody3D

## Civilian / Rich-house garage car requiring car_theft_lv >= 1 to hotwire & drive.
## Cabin-height DriverSeatMarker (FPCamera at ~1.12m < 1.38m roof), 360° 3rd-person [V] camera,
## Co-op RPC sync, and car_engine SFX.

signal car_hotwired(peer_id: int)
signal driver_entered(peer_id: int)
signal driver_exited(peer_id: int)
signal trunk_toggled(is_open_now: bool, peer_id: int)
signal trunk_loot_latched(item_id: String, effective_value: int, stored_count: int)
signal trunk_item_unloaded(item_node: Node3D, remaining_count: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6
const MAX_TRUNK_LOOT_ITEMS: int = 3
const MAX_TRUNK_ITEMS: int = 3

@export var car_id: String = "stealable_sedan"
@export var display_name_vi: String = "Xe hơi sang trọng"
@export var car_value: int = 450
@export var max_forward_speed: float = 15.0
@export var max_reverse_speed: float = 6.5
@export var acceleration: float = 14.0
@export var brake_deceleration: float = 18.0
@export var steer_rate_rad: float = 2.1

var is_hotwired: bool = false
var is_sold: bool = false
var is_trunk_open: bool = false
var trunk_loot_manifest: Array[Dictionary] = []
var trunk_stored_items: Array[Dictionary]:
	get:
		return trunk_loot_manifest
var driver: Node3D = null
var driver_peer_id: int = 0
var current_speed: float = 0.0

var _engine_noise_timer: float = 0.0
var _pose_sync_timer: float = 0.0
var _gravity: float = 20.0
var _trunk_lid_pivot: Node3D = null
var _trunk_well_mesh: MeshInstance3D = null
var _trunk_cargo_visuals: Node3D = null
var _trunk_tween: Tween = null
var _unload_seq_counter: int = 0

var _susp_pitch: float = 0.0
var _susp_pitch_vel: float = 0.0
var _susp_roll: float = 0.0
var _susp_roll_vel: float = 0.0
var _susp_heave: float = 0.0
var _susp_heave_vel: float = 0.0
var _prev_speed_for_susp: float = 0.0
var _engine_vib_phase: float = 0.0
var _wheel_spin_angle: float = 0.0
var _wheel_steer_yaw: float = 0.0
var _is_braking_visual: bool = false
var _wheel_fl: Node3D = null
var _wheel_fr: Node3D = null
var _wheel_rl: Node3D = null
var _wheel_rr: Node3D = null
var _wheel_rest_basis: Dictionary = {}
var _brake_glow_l: MeshInstance3D = null
var _brake_glow_r: MeshInstance3D = null
var _brake_mat: StandardMaterial3D = null

@onready var driver_seat_marker: Marker3D = get_node_or_null("DriverSeatMarker") as Marker3D
@onready var exit_marker: Marker3D = get_node_or_null("ExitMarker") as Marker3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D
@onready var trunk_catch_area: Area3D = get_node_or_null("TrunkCatchArea") as Area3D


func _ready() -> void:
	add_to_group("stealable_car")
	add_to_group("interactable")
	collision_layer = LAYER_VEHICLE_BODY | LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 20.0))
	_ensure_nodes()


func _physics_process(delta: float) -> void:
	if is_sold:
		return

	if is_trunk_open and ModelLoaderHelper.is_host_authority(self) and trunk_loot_manifest.size() < MAX_TRUNK_LOOT_ITEMS:
		_scan_open_trunk_for_thrown_loot()

	var throttle_input: float = 0.0
	var steer_input: float = 0.0
	var is_local_driver: bool = _is_driver_local_authority()

	if driver != null and is_instance_valid(driver):
		if is_local_driver:
			throttle_input = Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
			steer_input = Input.get_action_strength("move_left") - Input.get_action_strength("move_right")
		_sync_driver_transform()

	if driver == null or is_local_driver:
		drive_step(throttle_input, steer_input, delta)
		if is_local_driver and ModelLoaderHelper.is_online_multiplayer(self):
			_pose_sync_timer -= delta
			if _pose_sync_timer <= 0.0:
				_pose_sync_timer = 0.05
				_rpc_sync_car_pose.rpc(global_position, rotation.y, current_speed)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_sync_car_pose(pos: Vector3, yaw: float, spd: float) -> void:
	var prev_yaw: float = rotation.y
	global_position = global_position.lerp(pos, 0.55)
	rotation.y = lerp_angle(rotation.y, yaw, 0.55)
	current_speed = spd
	var est_steer: float = clampf(wrapf(rotation.y - prev_yaw, -PI, PI) * 8.0, -1.0, 1.0)
	_update_chassis_suspension_visuals(0.0, est_steer, 0.05)
	_sync_driver_transform()


func get_interaction_prompt(player: Node = null) -> String:
	if is_sold:
		return ""
	var trunk_hint: String = (
		"[F] Đóng cốp (%d/%d món: +$%d)" % [trunk_loot_manifest.size(), MAX_TRUNK_LOOT_ITEMS, get_trunk_loot_total_value()]
		if is_trunk_open
		else "[F] Mở cốp sau hứng đồ (%d/%d)" % [trunk_loot_manifest.size(), MAX_TRUNK_LOOT_ITEMS]
	)
	if is_aiming_at_open_trunk(player):
		var near_van: Node3D = find_nearby_team_van(6.5)
		if near_van != null:
			return "[E] Lấy đồ cốp sau / Chuyển sang Xe Tải (%d/%d món)  |  %s" % [
				trunk_loot_manifest.size(), MAX_TRUNK_LOOT_ITEMS, trunk_hint
			]
		return "[E] Lấy đồ từ cốp sau (%d/%d món)  |  %s" % [
			trunk_loot_manifest.size(), MAX_TRUNK_LOOT_ITEMS, trunk_hint
		]
	if driver != null:
		return "Xe đang có người lái  |  %s" % trunk_hint
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if can_player_steal(peer_id):
		return "[E] Nối điện & Lái trộm %s ($%d)  |  %s" % [display_name_vi, car_value, trunk_hint]
	return "Xe hơi khóa điện (Cần Skill Trộm Xe Cấp 1)  |  %s" % trunk_hint


func use_utility(player: Node = null) -> bool:
	if is_sold:
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var open_now: bool = toggle_trunk(peer_id)
	if player != null and player.has_method("notify_message"):
		if open_now:
			player.call(
				"notify_message",
				"Đã MỞ cốp xe (%d/%d món) — Đậu dưới cửa sổ và ném [G] đồ vào cốp sau!" % [trunk_loot_manifest.size(), MAX_TRUNK_LOOT_ITEMS]
			)
		else:
			player.call(
				"notify_message",
				"Đã ĐÓNG cốp xe (%d/%d món, +$%d giá trị cốp)!" % [trunk_loot_manifest.size(), MAX_TRUNK_LOOT_ITEMS, get_trunk_loot_total_value()]
			)
	return true


func toggle_trunk(peer_id: int = 1) -> bool:
	return set_trunk_open(not is_trunk_open, peer_id)


func set_trunk_open(open_now: bool, peer_id: int = 1) -> bool:
	if is_sold:
		return false
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_set_trunk_open.rpc_id(1, open_now, peer_id)
		is_trunk_open = open_now
		_apply_trunk_visual_state(true)
		return is_trunk_open

	is_trunk_open = open_now
	var pos: Vector3 = get_trunk_catch_world_position()
	ModelLoaderHelper.play_sfx_3d(self, "door_open", pos, -2.0, 0.06, false)
	_apply_trunk_visual_state(true)
	if is_trunk_open and trunk_loot_manifest.size() < MAX_TRUNK_LOOT_ITEMS:
		_scan_open_trunk_for_thrown_loot()
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_trunk_state.rpc(is_trunk_open, trunk_loot_manifest, peer_id)
	trunk_toggled.emit(is_trunk_open, peer_id)
	return is_trunk_open


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_set_trunk_open(open_now: bool, requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		set_trunk_open(open_now, sender if sender > 0 else requester_peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_trunk_state(open_now: bool, synced_manifest: Array, peer_id: int) -> void:
	var toggled: bool = (is_trunk_open != open_now)
	is_trunk_open = open_now
	trunk_loot_manifest.clear()
	for entry: Variant in synced_manifest:
		if entry is Dictionary:
			trunk_loot_manifest.append((entry as Dictionary).duplicate(true))
	_apply_trunk_visual_state(toggled)
	_rebuild_trunk_cargo_visuals()
	if toggled:
		ModelLoaderHelper.play_sfx_3d(self, "door_open", get_trunk_catch_world_position(), -2.5, 0.06, false)
		trunk_toggled.emit(is_trunk_open, peer_id)


func get_trunk_catch_world_position() -> Vector3:
	if trunk_catch_area != null and trunk_catch_area.is_inside_tree():
		return trunk_catch_area.global_position
	if is_inside_tree():
		return to_global(Vector3(0.0, 1.02, 1.58))
	return position + Vector3(0.0, 1.02, 1.58)


func get_trunk_loot_count() -> int:
	return trunk_loot_manifest.size()


func get_trunk_loot_total_value() -> int:
	var sum_val: int = 0
	for entry: Dictionary in trunk_loot_manifest:
		var ev: int = ModelLoaderHelper.compute_slot_dict_effective_value(self, entry)
		sum_val += maxi(0, ev)
	return sum_val


func clear_trunk_loot(peer_id: int = 1) -> Array[Dictionary]:
	var taken: Array[Dictionary] = []
	for e: Dictionary in trunk_loot_manifest:
		taken.append(e.duplicate(true))
	trunk_loot_manifest.clear()
	_apply_trunk_visual_state(false)
	_rebuild_trunk_cargo_visuals()
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_trunk_state.rpc(is_trunk_open, trunk_loot_manifest, peer_id)
	return taken


func is_aiming_at_open_trunk(player: Node) -> bool:
	if not is_trunk_open or trunk_loot_manifest.is_empty() or player == null or not is_instance_valid(player):
		return false
	var peer_id: int = int(player.get("peer_id")) if ("peer_id" in player) else 1
	if not can_player_steal(peer_id):
		# car_theft_lv == 0 cannot drive anyway -> [E] on car with open non-empty trunk always retrieves loot!
		return true
	if player.has_method("_get_aim_origin") and player.has_method("_get_aim_direction"):
		var ro: Vector3 = player.call("_get_aim_origin") as Vector3
		var rd: Vector3 = (player.call("_get_aim_direction") as Vector3).normalized()
		if rd.length_squared() > 0.0001:
			var trunk_pt: Vector3 = get_trunk_catch_world_position()
			var along: float = clampf((trunk_pt - ro).dot(rd), 0.0, 4.0)
			if trunk_pt.distance_to(ro + rd * along) <= 1.05:
				return true
	if player is Node3D and is_inside_tree() and (player as Node3D).is_inside_tree():
		var local_p: Vector3 = to_local((player as Node3D).global_position)
		if local_p.z >= 0.65:
			return true
	return false


func find_nearby_team_van(max_dist: float = 6.5) -> Node3D:
	if not is_inside_tree() or get_tree() == null:
		return null
	var my_pos: Vector3 = global_position
	var best_van: Node3D = null
	var best_d: float = max_dist
	for v_node: Node in get_tree().get_nodes_in_group("team_van"):
		if v_node is Node3D and is_instance_valid(v_node) and (v_node as Node3D).is_inside_tree():
			var d: float = my_pos.distance_to((v_node as Node3D).global_position)
			if d <= best_d:
				best_d = d
				best_van = v_node as Node3D
	return best_van


func unload_trunk_to_van(van_node: Node = null, peer_id: int = 1) -> int:
	if is_sold or trunk_loot_manifest.is_empty():
		return 0
	var target_van: Node = van_node if (van_node != null and is_instance_valid(van_node)) else find_nearby_team_van(6.5)
	if target_van == null or not target_van.has_method("unload_car_trunk"):
		return 0
	var res: Variant = target_van.call("unload_car_trunk", self, peer_id)
	if res is Array:
		return (res as Array).size()
	return int(res)


func unload_trunk_to_nearby_van(max_dist: float = 6.5, peer_id: int = 1) -> int:
	var target_van: Node3D = find_nearby_team_van(max_dist)
	if target_van == null:
		return 0
	return unload_trunk_to_van(target_van, peer_id)


func unload_one_trunk_item(player: Node = null) -> WorldItem3D:
	if is_sold or trunk_loot_manifest.is_empty():
		return null
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_unload_one_trunk_item.rpc_id(1, peer_id)
		return null

	var item_dict: Dictionary = (trunk_loot_manifest.pop_back() as Dictionary).duplicate(true)
	_unload_seq_counter += 1
	var node_name: String = "UnloadedTrunkLoot_%d_%d" % [peer_id, _unload_seq_counter]
	var drop_pos: Vector3 = to_global(Vector3(0.0, 0.78, 2.75)) if is_inside_tree() else (position + Vector3(0.0, 0.78, 2.75))
	var spawned_wi: WorldItem3D = _spawn_unloaded_trunk_item_local(node_name, item_dict, drop_pos)

	# Broadcast reliable Client spawn RPC BEFORE spawned_wi.interact(player) so Client has identical NodePath!
	if spawned_wi != null and ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_client_spawn_unloaded_trunk_item.rpc(spawned_wi.name, item_dict, drop_pos)

	_apply_trunk_visual_state(false)
	_rebuild_trunk_cargo_visuals()
	ModelLoaderHelper.play_sfx_3d(self, "item_pickup", get_trunk_catch_world_position(), -1.0, 0.05, true)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_trunk_state.rpc(is_trunk_open, trunk_loot_manifest, peer_id)

	if spawned_wi != null and player != null and is_instance_valid(player):
		if "state" in player and int(player.get("state")) == 0:
			spawned_wi.interact(player)
		if player.has_method("notify_message"):
			var lbl: String = str(item_dict.get("display_name_vi", item_dict.get("item_id", "đồ")))
			player.call("notify_message", "Đã lấy %s ra khỏi cốp xe (%d/%d còn lại)!" % [lbl, trunk_loot_manifest.size(), MAX_TRUNK_LOOT_ITEMS])

	trunk_item_unloaded.emit(spawned_wi, trunk_loot_manifest.size())
	return spawned_wi


func _spawn_unloaded_trunk_item_local(node_name: String, item_dict: Dictionary, drop_pos: Vector3) -> WorldItem3D:
	var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var target_parent: Node = (
		get_tree().current_scene
		if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null)
		else get_parent()
	)
	if item_ps == null or target_parent == null:
		return null
	var existing: Node = target_parent.get_node_or_null(node_name)
	if existing is WorldItem3D:
		return existing as WorldItem3D
	var wi: WorldItem3D = item_ps.instantiate() as WorldItem3D
	wi.name = node_name
	wi.set_meta("trunk_reentry_block_until_msec", Time.get_ticks_msec() + 1500)
	target_parent.add_child(wi)
	if wi.is_inside_tree():
		wi.global_position = drop_pos
	else:
		wi.position = drop_pos
	wi.configure_from_slot_dict(item_dict)
	return wi


@rpc("authority", "call_remote", "reliable")
func _rpc_client_spawn_unloaded_trunk_item(node_name: String, item_dict: Dictionary, drop_pos: Vector3) -> void:
	var wi: WorldItem3D = _spawn_unloaded_trunk_item_local(node_name, item_dict, drop_pos)
	if wi != null:
		trunk_item_unloaded.emit(wi, trunk_loot_manifest.size())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_unload_one_trunk_item(requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
	unload_one_trunk_item(ply)


func _on_trunk_catch_body_entered(body: Node3D) -> void:
	if not is_trunk_open or is_sold or not ModelLoaderHelper.is_host_authority(self):
		return
	if body is WorldItem3D:
		try_catch_world_item_in_trunk(body as WorldItem3D)


func _scan_open_trunk_for_thrown_loot() -> void:
	if not is_trunk_open or is_sold or trunk_loot_manifest.size() >= MAX_TRUNK_LOOT_ITEMS:
		return
	if trunk_catch_area != null and trunk_catch_area.monitoring:
		for body: Node3D in trunk_catch_area.get_overlapping_bodies():
			if body is WorldItem3D:
				try_catch_world_item_in_trunk(body as WorldItem3D)
				if trunk_loot_manifest.size() >= MAX_TRUNK_LOOT_ITEMS:
					return
	if is_inside_tree() and get_tree() != null:
		for node: Node in get_tree().get_nodes_in_group("world_item"):
			if node is WorldItem3D and is_instance_valid(node) and (node as Node3D).is_inside_tree():
				var wi: WorldItem3D = node as WorldItem3D
				var local_pt: Vector3 = to_local(wi.global_position)
				if absf(local_pt.x) <= 1.05 and local_pt.y >= 0.15 and local_pt.y <= 2.05 and local_pt.z >= 0.65 and local_pt.z <= 2.55:
					try_catch_world_item_in_trunk(wi)
					if trunk_loot_manifest.size() >= MAX_TRUNK_LOOT_ITEMS:
						return


func try_catch_world_item_in_trunk(wi: WorldItem3D) -> bool:
	if not is_trunk_open or is_sold or wi == null or not is_instance_valid(wi):
		return false
	if not ModelLoaderHelper.is_host_authority(self):
		return false
	if trunk_loot_manifest.size() >= MAX_TRUNK_LOOT_ITEMS:
		return false
	if wi.is_sold_or_consumed or wi.is_being_carried or wi._pickup_locked:
		return false
	if wi.has_meta("trunk_reentry_block_until_msec") and Time.get_ticks_msec() < int(wi.get_meta("trunk_reentry_block_until_msec")):
		return false

	# Wave C2: Physical 3D TacticalDuffle carrying 1..4 packed items — clamp strictly to remaining capacity!
	if ModelLoaderHelper.is_duffle_bag_item(wi.item_id) and wi.has_method("has_duffle_payload") and bool(wi.call("has_duffle_payload")):
		var cap_left: int = MAX_TRUNK_LOOT_ITEMS - trunk_loot_manifest.size()
		if cap_left <= 0:
			return false
		var raw_payload: Array = wi.call("get_duffle_payload") as Array
		var latched_any: bool = false
		var leftover: Array[Dictionary] = []
		var by_pid_bag: int = wi.carrier_peer_id if wi.carrier_peer_id > 0 else 1
		for raw_entry: Variant in raw_payload:
			if not (raw_entry is Dictionary):
				continue
			var entry_d: Dictionary = (raw_entry as Dictionary).duplicate(true)
			var is_stolen_entry: bool = bool(entry_d.get("is_stolen_loot", true)) and not bool(entry_d.get("brought_before_heist", false))
			if is_stolen_entry and trunk_loot_manifest.size() < MAX_TRUNK_LOOT_ITEMS:
				var ev_entry: int = ModelLoaderHelper.compute_slot_dict_effective_value(self, entry_d)
				entry_d["effective_value"] = ev_entry
				var clue_str: String = str(entry_d.get("special_clue_id", ""))
				if not clue_str.is_empty():
					ModelLoaderHelper.register_special_clue(self, clue_str)
				trunk_loot_manifest.append(entry_d)
				trunk_loot_latched.emit(str(entry_d.get("item_id", "")), ev_entry, trunk_loot_manifest.size())
				latched_any = true
			else:
				leftover.append(entry_d)
		if not latched_any:
			return false
		wi.call("set_duffle_payload", leftover)
		wi.set_meta("trunk_reentry_block_until_msec", Time.get_ticks_msec() + 1500)
		var bounce_pos: Vector3 = to_global(Vector3(0.0, 0.58, 2.75)) if is_inside_tree() else (position + Vector3(0.0, 0.58, 2.75))
		if wi.is_inside_tree():
			wi.global_position = bounce_pos
		else:
			wi.position = bounce_pos
		wi.linear_velocity = Vector3.ZERO
		ModelLoaderHelper.play_sfx_3d(self, "duffle_zip", get_trunk_catch_world_position(), 0.0, 0.05, true)
		trigger_suspension_jolt(-0.30, 0.26)
		_apply_trunk_visual_state(false)
		_rebuild_trunk_cargo_visuals()
		if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
			_rpc_sync_trunk_state.rpc(is_trunk_open, trunk_loot_manifest, by_pid_bag)
		return true

	if not wi.is_stolen_loot or wi.brought_before_heist:
		return false

	var snap: Dictionary = wi.to_slot_dict()
	var eff_val: int = maxi(0, ModelLoaderHelper.compute_slot_dict_effective_value(self, snap))
	snap["effective_value"] = eff_val
	var item_id_str: String = wi.item_id
	var by_pid: int = wi.carrier_peer_id if wi.carrier_peer_id > 0 else 1

	var item_mass_jolt: float = wi.mass
	trunk_loot_manifest.append(snap)
	wi.consume_and_despawn_authoritative(by_pid, not wi.special_clue_id.is_empty())

	var pos: Vector3 = get_trunk_catch_world_position()
	ModelLoaderHelper.play_sfx_3d(self, "item_pickup", pos, 0.0, 0.05, true)
	var w_ratio: float = clampf(item_mass_jolt / 28.0, 0.12, 1.35)
	trigger_suspension_jolt(-0.18 - 0.36 * w_ratio, 0.16 + 0.34 * w_ratio)
	_apply_trunk_visual_state(false)
	_rebuild_trunk_cargo_visuals()
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_trunk_state.rpc(is_trunk_open, trunk_loot_manifest, by_pid)
	trunk_loot_latched.emit(item_id_str, eff_val, trunk_loot_manifest.size())
	return true


func _apply_trunk_visual_state(animate: bool) -> void:
	if _trunk_lid_pivot == null:
		return
	if _trunk_tween != null and _trunk_tween.is_valid():
		_trunk_tween.kill()
	_trunk_lid_pivot.visible = is_trunk_open
	if _trunk_well_mesh != null:
		_trunk_well_mesh.visible = is_trunk_open
	var target_rx: float = deg_to_rad(-56.0) if is_trunk_open else 0.0
	if animate and is_inside_tree() and is_trunk_open:
		_trunk_lid_pivot.rotation.x = 0.0
		_trunk_tween = create_tween()
		_trunk_tween.tween_property(_trunk_lid_pivot, "rotation:x", target_rx, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		_trunk_lid_pivot.rotation.x = target_rx
	if _trunk_cargo_visuals != null:
		_trunk_cargo_visuals.visible = is_trunk_open and not trunk_loot_manifest.is_empty()


func _rebuild_trunk_cargo_visuals() -> void:
	if _trunk_cargo_visuals == null:
		return
	for ch in _trunk_cargo_visuals.get_children():
		ch.queue_free()
	var offsets: Array[Vector3] = [
		Vector3(-0.36, 1.03, 1.58),
		Vector3(0.36, 1.03, 1.58),
		Vector3(0.0, 1.12, 1.48),
	]
	for i: int in range(mini(trunk_loot_manifest.size(), offsets.size())):
		var entry: Dictionary = trunk_loot_manifest[i]
		var iid: String = str(entry.get("item_id", "gold_ring"))
		var meta: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, iid)
		var col: Color = meta.get("color", Color(0.88, 0.72, 0.24)) as Color
		var is_heavy_entry: bool = bool(meta.get("is_heavy", false))

		var parcel_holder := Node3D.new()
		parcel_holder.name = "TrunkParcel_%d" % i
		parcel_holder.position = offsets[i]
		parcel_holder.rotation_degrees = Vector3(0.0, -10.0 + float(i) * 11.0, 0.0)

		var cushion := MeshInstance3D.new()
		cushion.name = "ParcelTray"
		var c_bm := BoxMesh.new()
		c_bm.size = Vector3(0.34, 0.08, 0.30)
		cushion.mesh = c_bm
		cushion.material_override = ModelLoaderHelper.make_flat_material(col.lerp(Color(0.18, 0.20, 0.24), 0.35), 0.35, 0.55)
		parcel_holder.add_child(cushion)

		var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null(meta.get("glb_paths", []) as Array)
		if glb_inst != null:
			glb_inst.name = "ParcelItemGLB"
			glb_inst.position = Vector3(0.0, 0.06, 0.0)
			var sc: float = 0.46 if is_heavy_entry else 1.05
			glb_inst.scale = Vector3.ONE * sc
			parcel_holder.add_child(glb_inst)
		else:
			var top_box := MeshInstance3D.new()
			top_box.name = "ParcelTopBox"
			var t_bm := BoxMesh.new()
			t_bm.size = Vector3(0.30, 0.16, 0.26)
			top_box.mesh = t_bm
			top_box.position = Vector3(0.0, 0.10, 0.0)
			top_box.material_override = ModelLoaderHelper.make_flat_material(col, 0.45, 0.42)
			parcel_holder.add_child(top_box)

		_trunk_cargo_visuals.add_child(parcel_holder)


func can_player_steal(peer_id: int) -> bool:
	return ModelLoaderHelper.get_skill_level(self, peer_id, "car_theft_lv") >= 1


func can_enter_car(peer_id: int = 1) -> bool:
	var ok: bool = can_player_steal(peer_id)
	if ok:
		is_hotwired = true
	return ok


func can_drive(peer_id: int = 1) -> bool:
	return can_player_steal(peer_id)


func try_hotwire(peer_id: int = 1) -> bool:
	if not can_player_steal(peer_id):
		return false
	if not is_hotwired:
		is_hotwired = true
		ModelLoaderHelper.emit_world_noise(self, global_position, 18.0, "car_hotwire", peer_id)
		ModelLoaderHelper.play_sfx_3d(self, "car_engine", global_position, 0.0, 0.05, false)
		car_hotwired.emit(peer_id)
	return true


func interact(player: Node) -> bool:
	if is_sold or player == null or not (player is Node3D):
		return false
	var peer_id: int = int(player.get("peer_id")) if "peer_id" in player else 1

	# Wave C2: Manual [E] open-trunk retrieval (works even at car_theft_lv == 0 so loot is NEVER trapped!)
	if is_aiming_at_open_trunk(player):
		return unload_one_trunk_item(player) != null

	if driver != null and is_instance_valid(driver):
		return false

	if not can_player_steal(peer_id):
		if player.has_method("notify_message"):
			player.call("notify_message", "Cần Skill Trộm Xe Cấp 1")
		return false

	var is_live: bool = ("_is_live_input_interaction" in player) and bool(player.get("_is_live_input_interaction"))
	if is_live and not is_hotwired and is_inside_tree() and get_tree() != null:
		var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
		if mg != null and _open_hotwire_minigame_on_host(mg, player, peer_id):
			return true

	return try_enter_car(player)


func _open_hotwire_minigame_on_host(mg: Node, player: Node, peer_id: int) -> bool:
	for fn_name: String in ["open_hotwire_minigame", "open_hotwire", "start_hotwire_minigame"]:
		if mg.has_method(fn_name):
			for md: Dictionary in mg.get_method_list():
				if String(md.get("name", "")) == fn_name:
					var args_meta: Array = md.get("args", []) as Array
					if args_meta.size() >= 2:
						var arg1: Dictionary = args_meta[1] as Dictionary
						if int(arg1.get("type", 0)) == TYPE_INT or String(arg1.get("name", "")).contains("peer"):
							mg.call(fn_name, self, peer_id)
						else:
							mg.call(fn_name, self, player)
					elif args_meta.size() == 1:
						mg.call(fn_name, self)
					else:
						mg.call(fn_name)
					return true
	return false


func complete_hotwire_from_minigame(peer_id: int = 1) -> bool:
	return complete_hotwire_and_enter(peer_id)


func complete_hotwire_and_enter(player_or_peer: Variant = 1) -> bool:
	var ply: Node3D = null
	var pid: int = 1
	if player_or_peer is Node3D and is_instance_valid(player_or_peer):
		ply = player_or_peer as Node3D
		pid = int(ply.get("peer_id")) if ("peer_id" in ply) else 1
	else:
		pid = int(player_or_peer)
		ply = ModelLoaderHelper.find_player_by_peer_id(self, pid)
	if ply == null:
		return try_hotwire(pid)
	return try_enter_car(ply)


func try_enter_car(player: Node) -> bool:
	if is_sold or player == null or not (player is Node3D):
		return false
	if driver != null and is_instance_valid(driver):
		return false

	var peer_id: int = int(player.get("peer_id")) if "peer_id" in player else 1
	if not can_player_steal(peer_id):
		if player.has_method("notify_message"):
			player.call("notify_message", "Cần Skill Trộm Xe Cấp 1")
		return false

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_enter_car.rpc_id(1, peer_id)
		return true

	return _authoritative_enter_car(peer_id, player as Node3D)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_enter_car(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		var pid: int = sender if sender > 0 else requester_peer_id
		var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
		_authoritative_enter_car(pid, ply)


func _authoritative_enter_car(peer_id: int, player_node: Node3D) -> bool:
	if is_sold or driver != null or player_node == null:
		return false
	if not can_player_steal(peer_id):
		return false

	var just_hotwired: bool = not is_hotwired
	is_hotwired = true
	if just_hotwired:
		ModelLoaderHelper.emit_world_noise(self, global_position, 18.0, "car_hotwire", peer_id)
		car_hotwired.emit(peer_id)

	_apply_driver_state(peer_id, player_node)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_car_driver.rpc(peer_id, true, Vector3.ZERO)
	return true


func exit_car() -> Node3D:
	if driver == null or not is_instance_valid(driver):
		driver = null
		driver_peer_id = 0
		return null

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_exit_car.rpc_id(1, driver_peer_id)
		return driver

	var prev_driver: Node3D = driver
	var exit_pos: Vector3 = exit_marker.global_position if exit_marker != null else (global_position + global_transform.basis.x * -1.8 + Vector3(0.0, 0.35, 0.0))
	var prev_pid: int = driver_peer_id
	_clear_driver_state(exit_pos)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_car_driver.rpc(prev_pid, false, exit_pos)
	return prev_driver


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_exit_car(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self) and driver != null:
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		if sender == driver_peer_id or requester_peer_id == driver_peer_id:
			exit_car()


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_car_driver(peer_id: int, entering: bool, exit_pos: Vector3) -> void:
	if entering:
		is_hotwired = true
		var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
		if ply != null:
			_apply_driver_state(peer_id, ply)
	else:
		_clear_driver_state(exit_pos)


func _apply_driver_state(peer_id: int, player_node: Node3D) -> void:
	driver = player_node
	driver_peer_id = peer_id
	ModelLoaderHelper.play_sfx_3d(self, "car_engine", global_position, -1.0, 0.05, false)
	if player_node.has_method("on_entered_vehicle"):
		player_node.call("on_entered_vehicle", self)
	_sync_driver_transform()
	driver_entered.emit(peer_id)


func _clear_driver_state(exit_pos: Vector3) -> void:
	var prev_driver: Node3D = driver
	var prev_pid: int = driver_peer_id
	driver = null
	driver_peer_id = 0
	current_speed = 0.0
	if prev_driver != null and is_instance_valid(prev_driver):
		if prev_driver.has_method("on_exited_vehicle"):
			prev_driver.call("on_exited_vehicle", exit_pos)
		else:
			prev_driver.global_position = exit_pos
	if prev_pid > 0:
		driver_exited.emit(prev_pid)


func despawn_sold_everywhere() -> void:
	is_sold = true
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_despawn_sold.rpc()
	else:
		queue_free()


@rpc("authority", "call_local", "reliable")
func _rpc_despawn_sold() -> void:
	is_sold = true
	if driver != null:
		var exit_pos: Vector3 = exit_marker.global_position if exit_marker != null else (global_position + Vector3(-1.8, 0.35, 0.0))
		_clear_driver_state(exit_pos)
	queue_free()


func drive_step(throttle: float, steer: float, delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.1)
	var prev_spd: float = current_speed
	if absf(throttle) > 0.01:
		var target_spd: float = max_forward_speed * throttle if throttle > 0.0 else max_reverse_speed * throttle
		current_speed = move_toward(current_speed, target_spd, acceleration * delta)
	else:
		current_speed = move_toward(current_speed, 0.0, brake_deceleration * delta)

	# Parked Zero-Drift Invariant: unoccupied stopped cars hold exact 0.00 m/s
	var is_parked_idle: bool = (driver == null and absf(throttle) <= 0.01 and absf(current_speed) < 0.05)
	if is_parked_idle:
		current_speed = 0.0
		velocity.x = 0.0
		velocity.z = 0.0
		if not is_on_floor():
			velocity.y -= _gravity * delta
			move_and_slide()
		else:
			velocity.y = 0.0
		_update_chassis_suspension_visuals(0.0, 0.0, dt, prev_spd)
		return

	if absf(current_speed) > 0.35 and absf(steer) > 0.01:
		var dir_sign: float = 1.0 if current_speed >= 0.0 else -1.0
		var speed_factor: float = clampf(absf(current_speed) / 6.0, 0.35, 1.0)
		rotate_y(steer * steer_rate_rad * speed_factor * dir_sign * delta)

	var forward_dir: Vector3 = -global_transform.basis.z
	velocity.x = forward_dir.x * current_speed
	velocity.z = forward_dir.z * current_speed
	if not is_on_floor():
		velocity.y -= _gravity * delta
	else:
		velocity.y = -0.1

	move_and_slide()
	_update_chassis_suspension_visuals(throttle, steer, dt, prev_spd)

	if driver != null and is_instance_valid(driver):
		_sync_driver_transform()
		if absf(current_speed) > 2.0:
			_engine_noise_timer -= delta
			if _engine_noise_timer <= 0.0:
				_engine_noise_timer = 0.70
				ModelLoaderHelper.emit_world_noise(self, global_position, 18.0, "car_engine", driver_peer_id)
				ModelLoaderHelper.play_sfx_3d(self, "car_engine", global_position, -4.0, 0.08, false)


func trigger_suspension_jolt(heave_impulse: float = -0.32, pitch_impulse: float = 0.25) -> void:
	_susp_heave_vel += heave_impulse
	_susp_pitch_vel += pitch_impulse


func get_suspension_state() -> Dictionary:
	return {
		"pitch_rad": _susp_pitch,
		"roll_rad": _susp_roll,
		"heave_m": _susp_heave,
		"steer_yaw_rad": _wheel_steer_yaw,
		"wheel_spin_rad": _wheel_spin_angle,
		"braking": _is_braking_visual,
	}


func _update_chassis_suspension_visuals(
	throttle: float,
	steer: float,
	dt: float,
	prev_spd_override: float = INF
) -> void:
	if dt <= 0.0001 or visual_root == null:
		return
	var prev_s: float = _prev_speed_for_susp if is_inf(prev_spd_override) else prev_spd_override
	var long_accel: float = clampf((current_speed - prev_s) / maxf(dt, 0.004), -24.0, 24.0)
	_prev_speed_for_susp = current_speed

	# Longitudinal weight transfer: accel > 0 -> rear squat (+pitch); braking (accel < 0) -> nose dive (-pitch)
	var target_pitch: float = clampf(long_accel / 18.0, -1.0, 1.0) * deg_to_rad(3.4)
	var turn_intensity: float = clampf(absf(current_speed) / 9.5, 0.0, 1.0)
	var dir_sign: float = 1.0 if current_speed >= -0.05 else -1.0
	var target_roll: float = -clampf(steer, -1.0, 1.0) * dir_sign * turn_intensity * deg_to_rad(4.6)

	var stiffness: float = 105.0
	var damping: float = 14.5
	_susp_pitch_vel += ((target_pitch - _susp_pitch) * stiffness - _susp_pitch_vel * damping) * dt
	_susp_pitch = clampf(_susp_pitch + _susp_pitch_vel * dt, -deg_to_rad(5.5), deg_to_rad(5.5))

	_susp_roll_vel += ((target_roll - _susp_roll) * stiffness - _susp_roll_vel * damping) * dt
	_susp_roll = clampf(_susp_roll + _susp_roll_vel * dt, -deg_to_rad(6.8), deg_to_rad(6.8))

	_susp_heave_vel += ((-_susp_heave) * 120.0 - _susp_heave_vel * 16.0) * dt
	_susp_heave = clampf(_susp_heave + _susp_heave_vel * dt, -0.08, 0.06)

	var idle_vib: float = 0.0
	if driver != null and is_hotwired:
		_engine_vib_phase = fmod(_engine_vib_phase + dt * (38.0 + absf(current_speed) * 2.5), TAU)
		idle_vib = sin(_engine_vib_phase) * 0.0028

	visual_root.rotation = Vector3(_susp_pitch, 0.0, _susp_roll)
	visual_root.position.y = _susp_heave + idle_vib

	# Wheel steering yaw & rolling spin
	var desired_steer_yaw: float = clampf(steer, -1.0, 1.0) * deg_to_rad(26.0)
	_wheel_steer_yaw = move_toward(_wheel_steer_yaw, desired_steer_yaw, dt * 5.2)
	if absf(current_speed) > 0.02:
		_wheel_spin_angle = fmod(_wheel_spin_angle - (current_speed / 0.34) * dt, TAU)

	var spin_rot := Basis(Vector3.RIGHT, _wheel_spin_angle)
	var steer_rot := Basis(Vector3.UP, _wheel_steer_yaw)
	for fw: Node3D in [_wheel_fl, _wheel_fr]:
		if fw != null and is_instance_valid(fw):
			var rest_f: Basis = _wheel_rest_basis.get(fw.get_instance_id(), Basis.IDENTITY) as Basis
			fw.transform.basis = (steer_rot * spin_rot * rest_f).orthonormalized()
	for rw: Node3D in [_wheel_rl, _wheel_rr]:
		if rw != null and is_instance_valid(rw):
			var rest_r: Basis = _wheel_rest_basis.get(rw.get_instance_id(), Basis.IDENTITY) as Basis
			rw.transform.basis = (spin_rot * rest_r).orthonormalized()

	# Live brake-light emissive surge
	var actively_braking: bool = (
		(current_speed > 0.4 and (throttle < -0.05 or long_accel < -3.5))
		or (current_speed < -0.4 and throttle > 0.05)
		or (driver != null and absf(current_speed) <= 0.4 and absf(throttle) <= 0.05)
	)
	if actively_braking != _is_braking_visual and _brake_mat != null:
		_is_braking_visual = actively_braking
		_brake_mat.albedo_color = (
			Color(1.0, 0.16, 0.14, 0.96)
			if actively_braking
			else Color(0.45, 0.05, 0.06, 0.55)
		)


func _sync_driver_transform() -> void:
	if driver == null or not is_instance_valid(driver):
		return
	var seat_pos: Vector3 = driver_seat_marker.global_position if driver_seat_marker != null else (global_position + Vector3(-0.40, 0.24, -0.05))
	driver.global_position = seat_pos
	driver.rotation.y = rotation.y


func _is_driver_local_authority() -> bool:
	if driver == null:
		return false
	if driver.has_method("is_local_player_authority"):
		return bool(driver.call("is_local_player_authority"))
	return true


func _ensure_nodes() -> void:
	if get_node_or_null("CollisionShape3D") == null:
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.95, 1.35, 4.2)
		cs.shape = box
		cs.position = Vector3(0.0, 0.75, 0.0)
		add_child(cs)

	if driver_seat_marker == null:
		driver_seat_marker = Marker3D.new()
		driver_seat_marker.name = "DriverSeatMarker"
		add_child(driver_seat_marker)
	# Fix P1.2: DriverSeatMarker y=0.24 + Player HeadPivot y=0.88 -> FPCamera y=1.12m (strictly inside 1.38m roof!)
	driver_seat_marker.position = Vector3(-0.40, 0.24, -0.05)

	if exit_marker == null:
		exit_marker = Marker3D.new()
		exit_marker.name = "ExitMarker"
		exit_marker.position = Vector3(-1.65, 0.35, 0.0)
		add_child(exit_marker)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
		"res://assets/models/props/stealable_sedan.glb",
		"res://assets/models/props/stealable_car.glb",
		"res://assets/models/loot_vehicles_props/stealable_car.glb",
	])
	if glb_inst != null:
		glb_inst.name = "SedanGLB"
		visual_root.add_child(glb_inst)
		var fb: Node = visual_root.get_node_or_null("FallbackCarMesh")
		if fb is Node3D:
			(fb as Node3D).visible = false
	else:
		if visual_root.get_node_or_null("FallbackCarMesh") == null:
			var car_mesh := MeshInstance3D.new()
			car_mesh.name = "FallbackCarMesh"
			var bm := BoxMesh.new()
			bm.size = Vector3(1.9, 1.15, 4.1)
			car_mesh.mesh = bm
			car_mesh.position = Vector3(0.0, 0.72, 0.0)
			car_mesh.material_override = ModelLoaderHelper.make_flat_material(Color(0.84, 0.16, 0.18), 0.78, 0.24)
			visual_root.add_child(car_mesh)

	if trunk_catch_area == null:
		trunk_catch_area = Area3D.new()
		trunk_catch_area.name = "TrunkCatchArea"
		trunk_catch_area.position = Vector3(0.0, 1.05, 1.58)
		trunk_catch_area.collision_layer = 0
		trunk_catch_area.collision_mask = LAYER_CARRYABLE_HEAVY | LAYER_LOOT_LIGHT
		trunk_catch_area.monitoring = true
		trunk_catch_area.monitorable = false
		var t_cs := CollisionShape3D.new()
		t_cs.name = "CollisionShape3D"
		var t_box := BoxShape3D.new()
		t_box.size = Vector3(1.92, 1.55, 1.72)
		t_cs.shape = t_box
		trunk_catch_area.add_child(t_cs)
		add_child(trunk_catch_area)
	if not trunk_catch_area.body_entered.is_connected(_on_trunk_catch_body_entered):
		trunk_catch_area.body_entered.connect(_on_trunk_catch_body_entered)

	if _trunk_well_mesh == null:
		_trunk_well_mesh = visual_root.get_node_or_null("TrunkWellMesh") as MeshInstance3D
		if _trunk_well_mesh == null:
			_trunk_well_mesh = MeshInstance3D.new()
			_trunk_well_mesh.name = "TrunkWellMesh"
			var well_bm := BoxMesh.new()
			well_bm.size = Vector3(1.34, 0.055, 0.76)
			_trunk_well_mesh.mesh = well_bm
			_trunk_well_mesh.position = Vector3(0.0, 0.95, 1.57)
			_trunk_well_mesh.material_override = ModelLoaderHelper.make_flat_material(Color(0.07, 0.08, 0.10), 0.12, 0.88)
			visual_root.add_child(_trunk_well_mesh)

	if _trunk_lid_pivot == null:
		_trunk_lid_pivot = visual_root.get_node_or_null("TrunkLidPivot") as Node3D
		if _trunk_lid_pivot == null:
			_trunk_lid_pivot = Node3D.new()
			_trunk_lid_pivot.name = "TrunkLidPivot"
			_trunk_lid_pivot.position = Vector3(0.0, 0.97, 1.18)
			var lid_mi := MeshInstance3D.new()
			lid_mi.name = "TrunkLidMesh"
			var lid_bm := BoxMesh.new()
			lid_bm.size = Vector3(1.42, 0.055, 0.78)
			lid_mi.mesh = lid_bm
			lid_mi.position = Vector3(0.0, 0.02, 0.39)
			lid_mi.material_override = ModelLoaderHelper.make_flat_material(Color(0.18, 0.21, 0.26), 0.72, 0.28)
			_trunk_lid_pivot.add_child(lid_mi)
			visual_root.add_child(_trunk_lid_pivot)

	if _trunk_cargo_visuals == null:
		_trunk_cargo_visuals = visual_root.get_node_or_null("TrunkCargoVisuals") as Node3D
		if _trunk_cargo_visuals == null:
			_trunk_cargo_visuals = Node3D.new()
			_trunk_cargo_visuals.name = "TrunkCargoVisuals"
			visual_root.add_child(_trunk_cargo_visuals)

	_wheel_fl = visual_root.find_child("WheelFL", true, false) as Node3D
	_wheel_fr = visual_root.find_child("WheelFR", true, false) as Node3D
	_wheel_rl = visual_root.find_child("WheelRL", true, false) as Node3D
	_wheel_rr = visual_root.find_child("WheelRR", true, false) as Node3D
	for wn_ref: Node3D in [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]:
		if wn_ref != null and not _wheel_rest_basis.has(wn_ref.get_instance_id()):
			_wheel_rest_basis[wn_ref.get_instance_id()] = wn_ref.transform.basis.orthonormalized()

	if _brake_mat == null:
		_brake_mat = StandardMaterial3D.new()
		_brake_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_brake_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_brake_mat.albedo_color = Color(0.45, 0.05, 0.06, 0.55)
	for side_idx: int in [-1, 1]:
		var b_name: String = "BrakeLightGlowL" if side_idx < 0 else "BrakeLightGlowR"
		var existing_b: MeshInstance3D = visual_root.get_node_or_null(b_name) as MeshInstance3D
		if existing_b == null:
			existing_b = MeshInstance3D.new()
			existing_b.name = b_name
			var b_box := BoxMesh.new()
			b_box.size = Vector3(0.32, 0.09, 0.04)
			existing_b.mesh = b_box
			existing_b.position = Vector3(float(side_idx) * 0.62, 0.72, 2.06)
			existing_b.material_override = _brake_mat
			visual_root.add_child(existing_b)
		if side_idx < 0:
			_brake_glow_l = existing_b
		else:
			_brake_glow_r = existing_b

	_apply_trunk_visual_state(false)
