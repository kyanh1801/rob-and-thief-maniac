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
signal npc_bumper_impacted(npc: Node3D, impact_speed: float, damage: float, driver_peer_id: int)
signal car_signal_cloned(peer_id: int)
signal car_strip_started(peer_id: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_PLAYER_BODY: int = 1 << 2
const LAYER_NPC_HITBOX: int = 1 << 3
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6
const MAX_TRUNK_LOOT_ITEMS: int = 3
const MAX_TRUNK_ITEMS: int = 3
const BUMPER_MIN_IMPACT_SPEED: float = 2.5

@export var car_id: String = "stealable_sedan"
@export var display_name_vi: String = "Xe hơi sang trọng"
@export var car_value: int = 450
@export var max_forward_speed: float = 15.0
@export var max_reverse_speed: float = 6.5
@export var acceleration: float = 14.0
@export var brake_deceleration: float = 18.0
@export var steer_rate_rad: float = 2.1
@export var linked_house_id: String = ""

var is_hotwired: bool = false
var is_signal_cloned: bool = false
var is_being_stripped: bool = false
var is_on_hydraulic_lift: bool = false
var is_sold: bool = false
var is_trunk_open: bool = false
var trunk_loot_manifest: Array[Dictionary] = []
var trunk_stored_items: Array[Dictionary]:
	get:
		return trunk_loot_manifest
var driver: Node3D = null
var driver_peer_id: int = 0
var current_speed: float = 0.0
var bumper_impact_count: int = 0
var last_bumper_impact_npc: Node3D = null

var _engine_noise_timer: float = 0.0
var _pose_sync_timer: float = 0.0
var _gravity: float = 20.0
var _npc_hit_cooldowns: Dictionary = {}
var _bumper_sweep_box: BoxShape3D = null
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
var _smoothed_steer_input: float = 0.0
var _is_braking_visual: bool = false
var _is_reversing_visual: bool = false
var _headlights_active_visual: bool = false
var _wheel_fl: Node3D = null
var _wheel_fr: Node3D = null
var _wheel_rl: Node3D = null
var _wheel_rr: Node3D = null
var _wheel_rest_basis: Dictionary = {}
var _brake_glow_l: MeshInstance3D = null
var _brake_glow_r: MeshInstance3D = null
var _brake_bar_glow: MeshInstance3D = null
var _brake_tail_omni: OmniLight3D = null
var _brake_mat: StandardMaterial3D = null
var _reverse_glow_l: MeshInstance3D = null
var _reverse_glow_r: MeshInstance3D = null
var _reverse_mat: StandardMaterial3D = null
var _headlight_spot_l: SpotLight3D = null
var _headlight_spot_r: SpotLight3D = null
var _headlight_halo_l: MeshInstance3D = null
var _headlight_halo_r: MeshInstance3D = null
var _headlight_halo_mat: StandardMaterial3D = null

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
	if is_sold or is_being_stripped:
		current_speed = 0.0
		velocity = Vector3.ZERO
		return

	if is_trunk_open and ModelLoaderHelper.is_host_authority(self) and trunk_loot_manifest.size() < MAX_TRUNK_LOOT_ITEMS:
		_scan_open_trunk_for_thrown_loot()

	var throttle_input: float = 0.0
	var steer_input: float = 0.0
	var is_local_driver: bool = _is_driver_local_authority()
	var ui_blocked: bool = _is_ui_blocking_vehicle_input()

	if driver != null and is_instance_valid(driver):
		if is_local_driver and not ui_blocked:
			throttle_input = Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
			steer_input = Input.get_action_strength("move_left") - Input.get_action_strength("move_right")
		elif is_local_driver and ui_blocked and absf(current_speed) > 0.01:
			current_speed = move_toward(current_speed, 0.0, brake_deceleration * 1.5 * delta)
			if absf(current_speed) < 0.05:
				current_speed = 0.0
		_sync_driver_transform()

	if driver == null or is_local_driver:
		drive_step(throttle_input, steer_input, delta)
		if is_local_driver and ModelLoaderHelper.is_online_multiplayer(self):
			_pose_sync_timer -= delta
			if _pose_sync_timer <= 0.0:
				_pose_sync_timer = 0.05
				_rpc_sync_car_pose.rpc(global_position, rotation.y, current_speed)


static func _read_ui_bool_flag(node: Node, flag_name: String) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if node.has_method(flag_name) and ModelLoaderHelper.get_cached_method_arg_count(node, flag_name) == 0:
		return ModelLoaderHelper.to_bool_safe(node.call(flag_name), false)
	return ModelLoaderHelper.to_bool_safe(node.get(flag_name), false)


func _is_ui_blocking_vehicle_input() -> bool:
	if driver != null and is_instance_valid(driver) and driver.has_method("_is_ui_blocking_gameplay_input"):
		if ModelLoaderHelper.to_bool_safe(driver.call("_is_ui_blocking_gameplay_input"), false):
			return true
	if not is_inside_tree() or get_tree() == null:
		return false
	var vp: Viewport = get_viewport()
	if vp != null:
		var focus_owner: Control = vp.gui_get_focus_owner()
		if focus_owner is LineEdit or focus_owner is TextEdit:
			return true
	var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
	if _read_ui_bool_flag(mg, "is_minigame_active"):
		return true
	if _read_ui_bool_flag(get_tree().get_first_node_in_group("night_summary_ui"), "is_open"):
		return true
	if _read_ui_bool_flag(get_tree().get_first_node_in_group("hideout_terminals_ui"), "is_open"):
		return true
	var pause_ui: Node = get_tree().get_first_node_in_group("pause_menu_ui")
	if _read_ui_bool_flag(pause_ui, "is_open") or _read_ui_bool_flag(pause_ui, "is_settings_open"):
		return true
	for s_ui: Node in get_tree().get_nodes_in_group("settings_ui"):
		if s_ui == null or not is_instance_valid(s_ui):
			continue
		if _read_ui_bool_flag(s_ui, "is_open"):
			return true
		if not ("is_open" in s_ui):
			if s_ui is CanvasItem and (s_ui as CanvasItem).is_visible_in_tree():
				return true
			if s_ui is CanvasLayer and (s_ui as CanvasLayer).visible:
				return true
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if _read_ui_bool_flag(hud, "_chat_open") or _read_ui_bool_flag(hud, "is_pause_menu_open"):
		return true
	return false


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
	if is_being_stripped:
		return "Xe đang trên Cầu Nâng Tháo Rã — Nhấn [E] vào từng cụm phụ tùng để tháo!"
	var trunk_hint: String = (
		"[F] Đóng cốp (%d/%d món: +$%d)" % [trunk_loot_manifest.size(), MAX_TRUNK_LOOT_ITEMS, get_trunk_loot_total_value()]
		if is_trunk_open
		else "[F] Mở cốp sau hứng đồ (%d/%d)" % [trunk_loot_manifest.size(), MAX_TRUNK_LOOT_ITEMS]
	)
	if is_aiming_at_open_trunk(player):
		var near_van: Node3D = find_nearby_team_van(9.5)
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
	if is_signal_cloned or _has_crew_car_fob():
		return "[E] Mở khóa êm & Lái %s [KHÓA RF ĐÃ SAO CHÉP] ($%d)  |  %s" % [display_name_vi, car_value, trunk_hint]
	if can_player_steal(peer_id):
		return "[E] Nối điện & Lái trộm %s ($%d)  |  %s" % [display_name_vi, car_value, trunk_hint]
	return "Xe hơi khóa điện (Cần Skill Trộm Xe Cấp 1 hoặc Máy Sao Chép Khóa RF)  |  %s" % trunk_hint


func use_utility(player: Node = null) -> bool:
	if is_sold or is_being_stripped:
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


func find_nearby_team_van(max_dist: float = 9.5) -> Node3D:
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
	var target_van: Node = van_node if (van_node != null and is_instance_valid(van_node)) else find_nearby_team_van(9.5)
	if target_van == null or not target_van.has_method("unload_car_trunk"):
		return 0
	var res: Variant = target_van.call("unload_car_trunk", self, peer_id)
	if res is Array:
		return (res as Array).size()
	return int(res)


func unload_trunk_to_nearby_van(max_dist: float = 9.5, peer_id: int = 1) -> int:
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
		Vector3(-0.36, 0.90, 1.56),
		Vector3(0.36, 0.90, 1.56),
		Vector3(0.0, 0.98, 1.46),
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


func _has_crew_car_fob() -> bool:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null:
		if gs.has_method("has_car_key_fob") and bool(gs.call("has_car_key_fob", car_id)):
			return true
		if not linked_house_id.is_empty() and gs.has_method("has_car_key_fob") and bool(gs.call("has_car_key_fob", linked_house_id)):
			return true
		if gs.has_meta("collected_car_fobs"):
			var fobs_v: Variant = gs.get_meta("collected_car_fobs")
			if fobs_v is Dictionary:
				var fobs_d: Dictionary = fobs_v as Dictionary
				if bool(fobs_d.get("any", false)) or bool(fobs_d.get(car_id, false)):
					return true
				if not linked_house_id.is_empty() and bool(fobs_d.get(linked_house_id, false)):
					return true
	return false


func clone_key_fob_signal(peer_id: int = 1) -> bool:
	if is_sold or is_being_stripped:
		return false
	if is_signal_cloned:
		is_hotwired = true
		return true
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_signal_clone.rpc_id(1, peer_id)
		is_signal_cloned = true
		is_hotwired = true
		return true
	is_signal_cloned = true
	is_hotwired = true
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "signal_clone", pos, -1.0, 0.04, true)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_signal_cloned.rpc(true, peer_id)
	car_signal_cloned.emit(peer_id)
	return true


func unlock_with_cloned_signal(peer_id: int = 1) -> bool:
	return clone_key_fob_signal(peer_id)


func apply_signal_clone(peer_id: int = 1) -> bool:
	return clone_key_fob_signal(peer_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_signal_clone(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		clone_key_fob_signal(sender if sender > 0 else requester_peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_signal_cloned(cloned_now: bool, peer_id: int) -> void:
	is_signal_cloned = cloned_now
	if cloned_now:
		is_hotwired = true
		var pos: Vector3 = global_position if is_inside_tree() else position
		ModelLoaderHelper.play_sfx_3d(self, "signal_clone", pos, -1.5, 0.04, false)
		car_signal_cloned.emit(peer_id)


func lock_for_hydraulic_strip(peer_id: int = 1) -> void:
	if driver != null and is_instance_valid(driver):
		exit_car()
	is_being_stripped = true
	is_on_hydraulic_lift = true
	current_speed = 0.0
	velocity = Vector3.ZERO
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_strip_lock.rpc(true, peer_id)
	car_strip_started.emit(peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_strip_lock(stripping_now: bool, peer_id: int) -> void:
	if stripping_now and driver != null and is_instance_valid(driver):
		exit_car()
	is_being_stripped = stripping_now
	is_on_hydraulic_lift = stripping_now
	current_speed = 0.0
	velocity = Vector3.ZERO
	if stripping_now:
		car_strip_started.emit(peer_id)


func can_player_steal(peer_id: int) -> bool:
	if is_sold or is_being_stripped:
		return false
	if is_signal_cloned or _has_crew_car_fob():
		return true
	return ModelLoaderHelper.get_skill_level(self, peer_id, "car_theft_lv") >= 1


func can_enter_car(peer_id: int = 1) -> bool:
	if is_sold or is_being_stripped:
		return false
	var ok: bool = can_player_steal(peer_id)
	if ok:
		is_hotwired = true
	return ok


func can_drive(peer_id: int = 1) -> bool:
	return can_player_steal(peer_id)


func try_hotwire(peer_id: int = 1) -> bool:
	if is_sold or is_being_stripped or not can_player_steal(peer_id):
		return false
	if is_signal_cloned or _has_crew_car_fob():
		is_signal_cloned = true
		is_hotwired = true
		return true
	if not is_hotwired:
		is_hotwired = true
		ModelLoaderHelper.emit_world_noise(self, global_position, 18.0, "car_hotwire", peer_id)
		ModelLoaderHelper.play_sfx_3d(self, "car_engine", global_position, 0.0, 0.05, false)
		car_hotwired.emit(peer_id)
	return true


func set_wheels_stripped_visual(stripped_now: bool) -> void:
	if visual_root != null:
		if _wheel_fl == null:
			_wheel_fl = visual_root.find_child("WheelFL", true, false) as Node3D
		if _wheel_fr == null:
			_wheel_fr = visual_root.find_child("WheelFR", true, false) as Node3D
		if _wheel_rl == null:
			_wheel_rl = visual_root.find_child("WheelRL", true, false) as Node3D
		if _wheel_rr == null:
			_wheel_rr = visual_root.find_child("WheelRR", true, false) as Node3D
	for w_node: Node3D in [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]:
		if w_node != null and is_instance_valid(w_node):
			w_node.visible = not stripped_now


static func _is_player_piloting_drone(player: Node) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if player.has_method("is_piloting_drone") and bool(player.call("is_piloting_drone")):
		return true
	if "is_piloting_recon_drone" in player and bool(player.get("is_piloting_recon_drone")):
		return true
	return false


func interact(player: Node) -> bool:
	if is_sold or is_being_stripped or player == null or not (player is Node3D):
		return false
	if _is_player_piloting_drone(player):
		return false
	var peer_id: int = int(player.get("peer_id")) if "peer_id" in player else 1

	# Wave C2: Manual [E] open-trunk retrieval (works even at car_theft_lv == 0 so loot is NEVER trapped!)
	if is_aiming_at_open_trunk(player):
		return unload_one_trunk_item(player) != null

	if driver != null and is_instance_valid(driver):
		return false

	if _has_crew_car_fob() and not is_signal_cloned:
		is_signal_cloned = true
		is_hotwired = true

	if not can_player_steal(peer_id):
		if player.has_method("notify_message"):
			player.call("notify_message", "Cần Skill Trộm Xe Cấp 1 hoặc Máy Sao Chép Khóa RF!")
		return false

	var is_live: bool = ("_is_live_input_interaction" in player) and bool(player.get("_is_live_input_interaction"))
	if is_live and not is_hotwired and not is_signal_cloned and is_inside_tree() and get_tree() != null:
		var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
		if mg != null and _open_hotwire_minigame_on_host(mg, player, peer_id):
			return true

	return try_enter_car(player)


func _open_hotwire_minigame_on_host(mg: Node, player: Node, peer_id: int) -> bool:
	for fn_name: String in ["open_hotwire_minigame", "open_hotwire", "start_hotwire_minigame"]:
		if mg.has_method(fn_name):
			var args_meta: Array = ModelLoaderHelper.get_cached_method_args_meta(mg, fn_name)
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
	if is_sold or is_being_stripped or player == null or not (player is Node3D):
		return false
	if _is_player_piloting_drone(player):
		return false
	if driver != null and is_instance_valid(driver):
		return false

	if _has_crew_car_fob() and not is_signal_cloned:
		is_signal_cloned = true
		is_hotwired = true

	var peer_id: int = int(player.get("peer_id")) if "peer_id" in player else 1
	if not can_player_steal(peer_id):
		if player.has_method("notify_message"):
			player.call("notify_message", "Cần Skill Trộm Xe Cấp 1 hoặc Máy Sao Chép Khóa RF!")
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
	if is_sold or is_being_stripped or driver != null or player_node == null:
		return false
	if _is_player_piloting_drone(player_node):
		return false
	if _has_crew_car_fob() and not is_signal_cloned:
		is_signal_cloned = true
		is_hotwired = true
	if not can_player_steal(peer_id):
		return false

	var silent_rf_entry: bool = is_signal_cloned or _has_crew_car_fob()
	var just_hotwired: bool = (not is_hotwired) and (not silent_rf_entry)
	is_hotwired = true
	if just_hotwired:
		ModelLoaderHelper.emit_world_noise(self, global_position, 18.0, "car_hotwire", peer_id)
		car_hotwired.emit(peer_id)
	elif silent_rf_entry:
		ModelLoaderHelper.play_sfx_3d(self, "door_open", global_position, -2.5, 0.04, false)

	_apply_driver_state(peer_id, player_node)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_car_driver.rpc(peer_id, true, Vector3.ZERO)
	return true


func resolve_safe_exit_world_position() -> Vector3:
	var default_left: Vector3 = (
		exit_marker.global_position
		if (exit_marker != null and exit_marker.is_inside_tree())
		else (to_global(Vector3(-1.65, 0.35, 0.0)) if is_inside_tree() else (position + Vector3(-1.65, 0.35, 0.0)))
	)
	if not is_inside_tree() or get_world_3d() == null:
		return default_left

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var mask: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	var excl: Array[RID] = [get_rid()]
	if driver is CollisionObject3D and is_instance_valid(driver):
		excl.append((driver as CollisionObject3D).get_rid())

	var cabin_low: Vector3 = to_global(Vector3(0.0, 0.58, 0.0))
	var cabin_high: Vector3 = to_global(Vector3(0.0, 1.24, 0.0))
	var candidates: Array[Vector3] = [
		default_left,
		to_global(Vector3(1.65, 0.35, 0.0)),
		to_global(Vector3(0.0, 0.35, 2.86)),
		to_global(Vector3(0.0, 0.35, -2.86)),
		to_global(Vector3(0.0, 1.50, 0.0)),
	]
	var probe_cap := CapsuleShape3D.new()
	probe_cap.radius = 0.31
	probe_cap.height = 1.44

	for cand: Vector3 in candidates:
		var q_low := PhysicsRayQueryParameters3D.create(cabin_low, cand + Vector3(0.0, 0.30, 0.0), mask)
		q_low.exclude = excl
		if not space.intersect_ray(q_low).is_empty():
			continue
		var q_high := PhysicsRayQueryParameters3D.create(cabin_high, cand + Vector3(0.0, 1.02, 0.0), mask)
		q_high.exclude = excl
		if not space.intersect_ray(q_high).is_empty():
			continue

		var sq := PhysicsShapeQueryParameters3D.new()
		sq.shape = probe_cap
		sq.transform = Transform3D(Basis.IDENTITY, cand + Vector3(0.0, 0.94, 0.0))
		sq.collision_mask = mask
		sq.collide_with_bodies = true
		sq.collide_with_areas = false
		sq.exclude = excl
		if space.intersect_shape(sq, 4).is_empty():
			return cand

	# Boxed-in fallback: exit onto car roof clamped below any low garage ceiling
	var roof_cand: Vector3 = to_global(Vector3(0.0, 1.50, 0.0))
	var q_roof := PhysicsRayQueryParameters3D.create(cabin_high, roof_cand + Vector3(0.0, 0.90, 0.0), LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE)
	q_roof.exclude = excl
	var roof_hit: Dictionary = space.intersect_ray(q_roof)
	if not roof_hit.is_empty():
		var hp: Vector3 = roof_hit["position"] as Vector3
		roof_cand.y = maxf(0.45, hp.y - 1.76)
	return roof_cand


func exit_car() -> Node3D:
	if driver == null or not is_instance_valid(driver):
		driver = null
		driver_peer_id = 0
		return null

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_exit_car.rpc_id(1, driver_peer_id)
		return driver

	var prev_driver: Node3D = driver
	var exit_pos: Vector3 = resolve_safe_exit_world_position()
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
		var exit_pos: Vector3 = resolve_safe_exit_world_position()
		_clear_driver_state(exit_pos)
	queue_free()


func drive_step(throttle: float, steer: float, delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.1)
	_tick_npc_bumper_cooldowns(dt)
	var prev_spd: float = current_speed
	if absf(throttle) > 0.01:
		var target_spd: float = max_forward_speed * throttle if throttle > 0.0 else max_reverse_speed * throttle
		current_speed = move_toward(current_speed, target_spd, acceleration * delta)
	else:
		current_speed = move_toward(current_speed, 0.0, brake_deceleration * delta)

	var steer_Target: float = clampf(steer, -1.0, 1.0)
	var steer_rate_in: float = 10.5 if absf(steer_Target) > absf(_smoothed_steer_input) else 13.5
	_smoothed_steer_input = move_toward(_smoothed_steer_input, steer_Target, steer_rate_in * dt)

	# Parked Zero-Drift Invariant: unoccupied stopped cars hold exact 0.00 m/s
	var is_parked_idle: bool = (driver == null and absf(throttle) <= 0.01 and absf(current_speed) < 0.05)
	if is_parked_idle:
		current_speed = 0.0
		_smoothed_steer_input = 0.0
		velocity.x = 0.0
		velocity.z = 0.0
		if not is_on_floor():
			velocity.y -= _gravity * delta
			move_and_slide()
		else:
			velocity.y = 0.0
		_update_chassis_suspension_visuals(0.0, 0.0, dt, prev_spd)
		return

	if absf(current_speed) > 0.35 and absf(_smoothed_steer_input) > 0.005:
		var dir_sign: float = 1.0 if current_speed >= 0.0 else -1.0
		var speed_norm: float = absf(current_speed)
		var speed_factor: float = clampf(speed_norm / 5.6, 0.38, 1.0) * lerpf(1.0, 0.84, clampf((speed_norm - 9.0) / 7.0, 0.0, 1.0))
		rotate_y(_smoothed_steer_input * steer_rate_rad * speed_factor * dir_sign * delta)

	var forward_dir: Vector3 = -global_transform.basis.z
	velocity.x = forward_dir.x * current_speed
	velocity.z = forward_dir.z * current_speed
	if not is_on_floor():
		velocity.y -= _gravity * delta
	else:
		velocity.y = -0.1

	var pre_move_pos: Vector3 = global_position if is_inside_tree() else position
	var pre_impact_speed: float = current_speed
	move_and_slide()
	var post_move_pos: Vector3 = global_position if is_inside_tree() else position
	if absf(pre_impact_speed) >= BUMPER_MIN_IMPACT_SPEED:
		_sweep_and_resolve_npc_bumper_impacts(pre_move_pos, post_move_pos, pre_impact_speed)
	_update_chassis_suspension_visuals(throttle, _smoothed_steer_input, dt, prev_spd)

	if driver != null and is_instance_valid(driver):
		_sync_driver_transform()
		if absf(current_speed) > 2.0:
			_engine_noise_timer -= delta
			if _engine_noise_timer <= 0.0:
				_engine_noise_timer = 0.70
				ModelLoaderHelper.emit_world_noise(self, global_position, 18.0, "car_engine", driver_peer_id)
				ModelLoaderHelper.play_sfx_3d(self, "car_engine", global_position, -4.0, 0.08, false)


func _tick_npc_bumper_cooldowns(dt: float) -> void:
	if _npc_hit_cooldowns.is_empty() or dt <= 0.0:
		return
	var expired: Array = []
	for k: Variant in _npc_hit_cooldowns.keys():
		var rem: float = float(_npc_hit_cooldowns[k]) - dt
		if rem <= 0.0:
			expired.append(k)
		else:
			_npc_hit_cooldowns[k] = rem
	for ek: Variant in expired:
		_npc_hit_cooldowns.erase(ek)


func _resolve_hit_npc_actor(candidate: Object) -> Node3D:
	if candidate == null or not (candidate is Node) or not is_instance_valid(candidate):
		return null
	var n: Node = candidate as Node
	if n == self or n == driver:
		return null
	if n.has_method("get_npc_brain"):
		var b: Variant = n.call("get_npc_brain")
		if b is Node3D and is_instance_valid(b):
			return b as Node3D
	if n.has_method("_resolve_brain"):
		var b2: Variant = n.call("_resolve_brain")
		if b2 is Node3D and is_instance_valid(b2):
			return b2 as Node3D
	if (n.is_in_group("npc") or n.is_in_group("guard_dog")) and n is Node3D:
		return n as Node3D
	if n.get_parent() != null and (n.get_parent().is_in_group("npc") or n.get_parent().is_in_group("guard_dog")) and n.get_parent() is Node3D:
		return n.get_parent() as Node3D
	return null


func _sweep_and_resolve_npc_bumper_impacts(
	pre_move_pos: Vector3,
	post_move_pos: Vector3,
	signed_speed: float
) -> int:
	if not is_inside_tree() or get_tree() == null:
		return 0
	var candidates: Array[Node3D] = []
	var car_basis: Basis = global_transform.basis
	var inv_basis: Basis = car_basis.inverse()
	var lead_z_offset: float = -1.25 if signed_speed >= 0.0 else 1.25

	# 1. Jolt PhysicsShapeQueryParameters3D swept bumper box against LAYER_NPC_HITBOX + body layers
	if get_world_3d() != null:
		if _bumper_sweep_box == null:
			_bumper_sweep_box = BoxShape3D.new()
			_bumper_sweep_box.size = Vector3(2.14, 1.38, 2.55)
		var sq := PhysicsShapeQueryParameters3D.new()
		sq.shape = _bumper_sweep_box
		sq.transform = Transform3D(car_basis, post_move_pos + car_basis * Vector3(0.0, 0.78, lead_z_offset))
		sq.collision_mask = LAYER_NPC_HITBOX | LAYER_PLAYER_BODY | LAYER_CARRYABLE_HEAVY
		sq.collide_with_areas = true
		sq.collide_with_bodies = true
		var excl: Array[RID] = [get_rid()]
		if driver is CollisionObject3D and is_instance_valid(driver):
			excl.append((driver as CollisionObject3D).get_rid())
		sq.exclude = excl
		var hits: Array[Dictionary] = get_world_3d().direct_space_state.intersect_shape(sq, 16)
		for h: Dictionary in hits:
			var actor: Node3D = _resolve_hit_npc_actor(h.get("collider") as Object)
			if actor != null and not candidates.has(actor):
				candidates.append(actor)

	# 2. Deterministic swept local-OBB check across all live "npc" & "guard_dog" group nodes (zero high-speed tunneling!)
	for grp_name: String in ["npc", "guard_dog"]:
		for g_node: Node in get_tree().get_nodes_in_group(grp_name):
			if not (g_node is Node3D) or not is_instance_valid(g_node) or not (g_node as Node3D).is_inside_tree():
				continue
			var npc_node: Node3D = g_node as Node3D
			if candidates.has(npc_node):
				continue
			var npc_pos: Vector3 = npc_node.global_position
			for seg_t: float in [0.0, 0.5, 1.0]:
				var sample_car_pos: Vector3 = pre_move_pos.lerp(post_move_pos, seg_t)
				var rel_local: Vector3 = inv_basis * (npc_pos - sample_car_pos)
				if absf(rel_local.x) <= 1.18 and rel_local.y >= -0.45 and rel_local.y <= 1.68:
					var z_hit: bool = (
						(signed_speed >= 0.0 and rel_local.z >= -2.56 and rel_local.z <= 0.45)
						or (signed_speed < 0.0 and rel_local.z >= -0.45 and rel_local.z <= 2.56)
					)
					if z_hit:
						candidates.append(npc_node)
						break

	var hit_cnt: int = 0
	for npc: Node3D in candidates:
		if try_apply_bumper_impact_to_npc(npc, signed_speed):
			hit_cnt += 1
	return hit_cnt


func try_apply_bumper_impact_to_npc(npc: Node3D, override_signed_speed: float = INF) -> bool:
	if npc == null or not is_instance_valid(npc) or npc == driver:
		return false
	if "is_being_carried" in npc and bool(npc.get("is_being_carried")):
		return false
	var signed_speed: float = current_speed if is_inf(override_signed_speed) else override_signed_speed
	var spd_mag: float = absf(signed_speed)
	if spd_mag < BUMPER_MIN_IMPACT_SPEED:
		return false

	var npc_id: int = npc.get_instance_id()
	if _npc_hit_cooldowns.has(npc_id):
		return false
	_npc_hit_cooldowns[npc_id] = 0.85

	var was_already_down: bool = npc.has_method("is_incapacitated") and bool(npc.call("is_incapacitated"))
	var car_pos: Vector3 = global_position if is_inside_tree() else position
	var car_basis: Basis = global_transform.basis if is_inside_tree() else transform.basis
	var travel_dir: Vector3 = (-car_basis.z if signed_speed >= 0.0 else car_basis.z).normalized()
	var right_dir: Vector3 = car_basis.x.normalized()
	var npc_pos: Vector3 = npc.global_position if npc.is_inside_tree() else npc.position
	var rel_local: Vector3 = car_basis.inverse() * (npc_pos - car_pos)
	var side_sign: float = 1.0 if rel_local.x >= -0.02 else -1.0
	var knock_dir: Vector3 = (travel_dir * 0.76 + right_dir * (side_sign * 0.65)).normalized()

	var impulse: Vector3 = knock_dir * clampf(spd_mag * 1.48, 6.0, 18.5) + Vector3(0.0, clampf(spd_mag * 0.30, 1.15, 3.4), 0.0)
	var damage: float = clampf(28.0 + (spd_mag - BUMPER_MIN_IMPACT_SPEED) * 9.2, 28.0, 125.0)
	var by_pid: int = driver_peer_id if driver_peer_id > 0 else 1

	# Physically deflect NPC clear of bumper OBB (wall-clamped against LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE so 0 wall-clip!)
	_displace_hit_npc_clear_of_bumper(npc, car_pos, travel_dir, right_dir, side_sign)

	# Visceral vehicle momentum transfer & hood suspension jolt (car NEVER ghost-glides untouched!)
	current_speed *= (0.80 if was_already_down else 0.58)
	var fwd_now: Vector3 = -car_basis.z
	velocity.x = fwd_now.x * current_speed
	velocity.z = fwd_now.z * current_speed
	var pitch_sign: float = -1.0 if signed_speed >= 0.0 else 1.0
	trigger_suspension_jolt(-0.34 * clampf(spd_mag / 9.0, 0.45, 1.25), 0.28 * pitch_sign)

	if was_already_down:
		if npc.has_method("apply_ragdoll_impulse"):
			npc.call("apply_ragdoll_impulse", impulse * 0.60)
		ModelLoaderHelper.play_sfx_3d(self, "ragdoll_body_thud", npc_pos, -2.0, 0.08, false)
		return true

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		ModelLoaderHelper.play_sfx_3d(self, "ragdoll_body_thud", npc_pos, 1.0, 0.06, false)
		ModelLoaderHelper.play_sfx_3d(self, "metallic_safe_thud", npc_pos, -3.2, 0.08, false)
		_rpc_notify_host_bumper_impact.rpc_id(1, npc.get_path(), impulse, damage, spd_mag, by_pid)
		bumper_impact_count += 1
		last_bumper_impact_npc = npc
		npc_bumper_impacted.emit(npc, spd_mag, damage, by_pid)
		return true

	_apply_authoritative_bumper_impact_on_npc(npc, impulse, damage, spd_mag, by_pid)
	return true


func _displace_hit_npc_clear_of_bumper(
	npc: Node3D,
	car_pos: Vector3,
	travel_dir: Vector3,
	right_dir: Vector3,
	side_sign: float
) -> void:
	if npc == null or not is_instance_valid(npc):
		return
	var start_pt: Vector3 = npc.global_position if npc.is_inside_tree() else npc.position
	var desired_pt := Vector3(
		car_pos.x + travel_dir.x * 2.48 + right_dir.x * (side_sign * 1.28),
		start_pt.y,
		car_pos.z + travel_dir.z * 2.48 + right_dir.z * (side_sign * 1.28)
	)
	var safe_pt: Vector3 = desired_pt
	if is_inside_tree() and get_world_3d() != null:
		var ray_from: Vector3 = start_pt + Vector3(0.0, 0.55, 0.0)
		var ray_to: Vector3 = desired_pt + Vector3(0.0, 0.55, 0.0)
		var q := PhysicsRayQueryParameters3D.create(ray_from, ray_to, LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE)
		var excl: Array[RID] = [get_rid()]
		if npc is CollisionObject3D:
			excl.append((npc as CollisionObject3D).get_rid())
		q.exclude = excl
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var h_pos: Vector3 = hit["position"] as Vector3
			var h_nrm: Vector3 = (hit.get("normal", Vector3.ZERO) as Vector3)
			if h_nrm.length_squared() > 0.001:
				h_nrm = Vector3(h_nrm.x, 0.0, h_nrm.z).normalized()
			var pulled: Vector3 = h_pos + h_nrm * 0.52
			safe_pt = Vector3(pulled.x, start_pt.y, pulled.z)
	if npc.is_inside_tree():
		npc.global_position = safe_pt
	else:
		npc.position = safe_pt


@rpc("any_peer", "call_remote", "reliable")
func _rpc_notify_host_bumper_impact(
	npc_path: NodePath,
	impulse: Vector3,
	damage: float,
	spd_mag: float,
	by_peer_id: int
) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var target_npc: Node3D = get_node_or_null(npc_path) as Node3D
	if target_npc == null or not is_instance_valid(target_npc):
		return
	var npc_id: int = target_npc.get_instance_id()
	if _npc_hit_cooldowns.has(npc_id):
		return
	_npc_hit_cooldowns[npc_id] = 0.85
	var car_pos: Vector3 = global_position if is_inside_tree() else position
	var car_basis: Basis = global_transform.basis if is_inside_tree() else transform.basis
	var flat_imp := Vector3(impulse.x, 0.0, impulse.z)
	var travel_dir: Vector3 = flat_imp.normalized() if flat_imp.length_squared() > 0.001 else (-car_basis.z).normalized()
	var right_dir: Vector3 = car_basis.x.normalized()
	var side_sign: float = 1.0 if right_dir.dot(travel_dir) >= 0.0 else -1.0
	_displace_hit_npc_clear_of_bumper(target_npc, car_pos, (-car_basis.z).normalized(), right_dir, side_sign)
	_apply_authoritative_bumper_impact_on_npc(target_npc, impulse, damage, spd_mag, by_peer_id)


func _apply_authoritative_bumper_impact_on_npc(
	npc: Node3D,
	impulse: Vector3,
	damage: float,
	spd_mag: float,
	by_pid: int
) -> void:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	var stars_before: int = (
		int(gs.call("get_wanted_stars"))
		if (gs != null and gs.has_method("get_wanted_stars"))
		else 0
	)

	if npc.has_method("apply_vehicle_impact"):
		var argc: int = ModelLoaderHelper.get_cached_method_arg_count(npc, "apply_vehicle_impact")
		if argc >= 4:
			npc.call("apply_vehicle_impact", impulse, damage, by_pid, self)
		elif argc == 3 or argc < 0:
			npc.call("apply_vehicle_impact", impulse, damage, by_pid)
		elif argc == 2:
			npc.call("apply_vehicle_impact", impulse, damage)
		elif argc == 1:
			npc.call("apply_vehicle_impact", impulse)
		else:
			npc.call("apply_vehicle_impact")
	else:
		if spd_mag >= 10.5 and npc.has_method("apply_lethal_damage"):
			npc.call("apply_lethal_damage", maxf(damage, 115.0), impulse, by_pid)
		elif npc.has_method("apply_non_lethal_stun_damage"):
			npc.call("apply_non_lethal_stun_damage", maxf(damage * 2.2, 125.0), impulse, by_pid)
		elif npc.has_method("take_damage"):
			npc.call("take_damage", damage, spd_mag >= 10.5, by_pid)
		if npc.has_method("apply_ragdoll_impulse"):
			npc.call("apply_ragdoll_impulse", impulse)
		if "velocity" in npc:
			npc.set("velocity", impulse * 0.65)

	var hit_pt: Vector3 = npc.global_position if npc.is_inside_tree() else global_position
	ModelLoaderHelper.play_sfx_3d(self, "ragdoll_body_thud", hit_pt, 1.2, 0.06, true)
	ModelLoaderHelper.play_sfx_3d(self, "metallic_safe_thud", hit_pt, -3.2, 0.08, false)
	ModelLoaderHelper.emit_world_noise(self, hit_pt, 22.0, "vehicle_npc_impact", by_pid)

	# Guarantee +1★ Wanted escalation on vehicle hit-and-run without double-incrementing if apply_vehicle_impact already added +1★
	if gs != null and gs.has_method("add_wanted_stars") and gs.has_method("get_wanted_stars"):
		if int(gs.call("get_wanted_stars")) <= stars_before:
			gs.call("add_wanted_stars", 1, 1)

	bumper_impact_count += 1
	last_bumper_impact_npc = npc
	npc_bumper_impacted.emit(npc, spd_mag, damage, by_pid)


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
		"reversing": _is_reversing_visual,
		"headlights_on": _headlights_active_visual,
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

	# Live brake-light, reverse-light & twin projector headlight response
	var actively_braking: bool = (
		(current_speed > 0.35 and (throttle < -0.05 or long_accel < -3.2))
		or (current_speed < -0.35 and throttle > 0.05)
		or (driver != null and absf(current_speed) <= 0.35 and absf(throttle) <= 0.05)
	)
	if actively_braking != _is_braking_visual and _brake_mat != null:
		_is_braking_visual = actively_braking
		_brake_mat.albedo_color = (
			Color(1.0, 0.14, 0.12, 0.96)
			if actively_braking
			else Color(0.46, 0.05, 0.06, 0.54)
		)
	if _brake_tail_omni != null:
		var show_brake_bounce: bool = actively_braking and (driver != null or is_hotwired or absf(current_speed) > 0.35)
		_brake_tail_omni.visible = show_brake_bounce
		if show_brake_bounce:
			_brake_tail_omni.light_energy = 0.85 if driver != null else 0.45

	var actively_reversing: bool = (
		current_speed < -0.22
		or (driver != null and throttle < -0.15 and current_speed <= 0.12)
	)
	if actively_reversing != _is_reversing_visual and _reverse_mat != null:
		_is_reversing_visual = actively_reversing
		_reverse_mat.albedo_color = (
			Color(1.0, 0.97, 0.90, 0.94)
			if actively_reversing
			else Color(0.26, 0.27, 0.30, 0.18)
		)

	var wants_headlights: bool = (driver != null or is_hotwired or absf(current_speed) > 0.25)
	if wants_headlights != _headlights_active_visual or (wants_headlights and _headlight_spot_l != null):
		_headlights_active_visual = wants_headlights
		var beam_energy: float = 1.68 if driver != null else (0.72 if is_hotwired else 0.0)
		for hs: SpotLight3D in [_headlight_spot_l, _headlight_spot_r]:
			if hs != null:
				hs.visible = wants_headlights
				hs.light_energy = beam_energy
		if _headlight_halo_mat != null:
			_headlight_halo_mat.albedo_color = (
				Color(1.0, 0.96, 0.88, 0.92)
				if wants_headlights
				else Color(0.75, 0.78, 0.84, 0.22)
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
	var body_cs: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if body_cs == null:
		body_cs = CollisionShape3D.new()
		body_cs.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.94, 1.40, 4.36)
		body_cs.shape = box
		body_cs.position = Vector3(0.0, 0.71, 0.0)
		add_child(body_cs)
	elif body_cs.shape is BoxShape3D:
		(body_cs.shape as BoxShape3D).size = Vector3(1.94, 1.40, 4.36)
		body_cs.position = Vector3(0.0, 0.71, 0.0)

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
		"res://assets/models/props/stealable_car.glb",
		"res://assets/models/props/stealable_sedan.glb",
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
			_trunk_well_mesh.position = Vector3(0.0, 0.855, 1.52)
			_trunk_well_mesh.material_override = ModelLoaderHelper.make_flat_material(Color(0.07, 0.08, 0.10), 0.12, 0.88)
			visual_root.add_child(_trunk_well_mesh)

	if _trunk_lid_pivot == null:
		_trunk_lid_pivot = visual_root.get_node_or_null("TrunkLidPivot") as Node3D
		if _trunk_lid_pivot == null:
			_trunk_lid_pivot = Node3D.new()
			_trunk_lid_pivot.name = "TrunkLidPivot"
			_trunk_lid_pivot.position = Vector3(0.0, 0.872, 1.14)
			var lid_mi := MeshInstance3D.new()
			lid_mi.name = "TrunkLidMesh"
			var lid_bm := BoxMesh.new()
			lid_bm.size = Vector3(1.40, 0.05, 0.78)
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
		_brake_mat.albedo_color = Color(0.46, 0.05, 0.06, 0.54)
	for side_idx: int in [-1, 1]:
		var b_name: String = "BrakeLightGlowL" if side_idx < 0 else "BrakeLightGlowR"
		var existing_b: MeshInstance3D = visual_root.get_node_or_null(b_name) as MeshInstance3D
		if existing_b == null:
			existing_b = MeshInstance3D.new()
			existing_b.name = b_name
			var b_box := BoxMesh.new()
			b_box.size = Vector3(0.36, 0.095, 0.024)
			existing_b.mesh = b_box
			existing_b.material_override = _brake_mat
			visual_root.add_child(existing_b)
		existing_b.position = Vector3(float(side_idx) * 0.64, 0.67, 2.168)
		if side_idx < 0:
			_brake_glow_l = existing_b
		else:
			_brake_glow_r = existing_b

	if _brake_bar_glow == null:
		_brake_bar_glow = visual_root.get_node_or_null("BrakeLightBarGlow") as MeshInstance3D
		if _brake_bar_glow == null:
			_brake_bar_glow = MeshInstance3D.new()
			_brake_bar_glow.name = "BrakeLightBarGlow"
			var bar_bm := BoxMesh.new()
			bar_bm.size = Vector3(1.62, 0.042, 0.022)
			_brake_bar_glow.mesh = bar_bm
			_brake_bar_glow.position = Vector3(0.0, 0.70, 2.166)
			_brake_bar_glow.material_override = _brake_mat
			visual_root.add_child(_brake_bar_glow)

	if _brake_tail_omni == null:
		_brake_tail_omni = visual_root.get_node_or_null("BrakeTailOmni") as OmniLight3D
		if _brake_tail_omni == null:
			_brake_tail_omni = OmniLight3D.new()
			_brake_tail_omni.name = "BrakeTailOmni"
			_brake_tail_omni.position = Vector3(0.0, 0.56, 2.38)
			_brake_tail_omni.light_color = Color(1.0, 0.16, 0.14)
			_brake_tail_omni.light_energy = 0.0
			_brake_tail_omni.light_specular = 0.32
			_brake_tail_omni.omni_range = 2.6
			_brake_tail_omni.shadow_enabled = false
			_brake_tail_omni.distance_fade_enabled = true
			_brake_tail_omni.distance_fade_begin = 24.0
			_brake_tail_omni.distance_fade_length = 8.0
			_brake_tail_omni.visible = false
			visual_root.add_child(_brake_tail_omni)

	if _reverse_mat == null:
		_reverse_mat = StandardMaterial3D.new()
		_reverse_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_reverse_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_reverse_mat.albedo_color = Color(0.26, 0.27, 0.30, 0.18)
	for r_side: int in [-1, 1]:
		var r_name: String = "ReverseLightGlowL" if r_side < 0 else "ReverseLightGlowR"
		var existing_r: MeshInstance3D = visual_root.get_node_or_null(r_name) as MeshInstance3D
		if existing_r == null:
			existing_r = MeshInstance3D.new()
			existing_r.name = r_name
			var r_box := BoxMesh.new()
			r_box.size = Vector3(0.14, 0.034, 0.022)
			existing_r.mesh = r_box
			existing_r.material_override = _reverse_mat
			visual_root.add_child(existing_r)
		existing_r.position = Vector3(float(r_side) * 0.64, 0.61, 2.168)
		if r_side < 0:
			_reverse_glow_l = existing_r
		else:
			_reverse_glow_r = existing_r

	if _headlight_halo_mat == null:
		_headlight_halo_mat = StandardMaterial3D.new()
		_headlight_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_headlight_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_headlight_halo_mat.albedo_color = Color(0.75, 0.78, 0.84, 0.22)
	for h_side: int in [-1, 1]:
		var halo_nm: String = "HeadlightHaloL" if h_side < 0 else "HeadlightHaloR"
		var halo_mi: MeshInstance3D = visual_root.get_node_or_null(halo_nm) as MeshInstance3D
		if halo_mi == null:
			halo_mi = MeshInstance3D.new()
			halo_mi.name = halo_nm
			var h_bm := BoxMesh.new()
			h_bm.size = Vector3(0.32, 0.088, 0.024)
			halo_mi.mesh = h_bm
			halo_mi.material_override = _headlight_halo_mat
			visual_root.add_child(halo_mi)
		halo_mi.position = Vector3(float(h_side) * 0.68, 0.60, -2.155)
		halo_mi.rotation_degrees = Vector3(0.0, -8.0 * float(h_side), -5.0 * float(h_side))
		if h_side < 0:
			_headlight_halo_l = halo_mi
		else:
			_headlight_halo_r = halo_mi

		var spot_nm: String = "HeadlightSpotL" if h_side < 0 else "HeadlightSpotR"
		var spot_l: SpotLight3D = visual_root.get_node_or_null(spot_nm) as SpotLight3D
		if spot_l == null:
			spot_l = SpotLight3D.new()
			spot_l.name = spot_nm
			spot_l.position = Vector3(float(h_side) * 0.68, 0.60, -2.18)
			spot_l.rotation_degrees = Vector3(-4.5, 0.0, 0.0)
			spot_l.light_color = Color(1.0, 0.95, 0.86)
			spot_l.light_energy = 0.0
			spot_l.light_specular = 0.42
			spot_l.spot_range = 19.5
			spot_l.spot_angle = 31.0
			spot_l.spot_attenuation = 1.25
			spot_l.shadow_enabled = false
			spot_l.distance_fade_enabled = true
			spot_l.distance_fade_begin = 30.0
			spot_l.distance_fade_length = 10.0
			spot_l.visible = false
			visual_root.add_child(spot_l)
		if h_side < 0:
			_headlight_spot_l = spot_l
		else:
			_headlight_spot_r = spot_l

	_apply_trunk_visual_state(false)
