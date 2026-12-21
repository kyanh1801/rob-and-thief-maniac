class_name ArmoredTruck3D
extends CharacterBody3D

## Rolling Bank Bullion Armored Convoy Truck ("armored_truck.glb").
## - Patrols Right-Hand Traffic lanes (+2.6 -> -Z North, -2.6 -> +Z South) with 0.35m..8.5m zero-blindspot
##   obstacle braking, smooth lane-change overtaking when blocked > 1.35s, and C1-continuous 180° U-turns.
## - Hitting an active SpikeStrip3D blows out its tires ("spike_tire_blowout"), immobilizes the convoy,
##   raises +1 Wanted Star + 24m ambush noise, and deploys 2 separated (±1.65m) armed npc_guard escorts
##   mirrored to ENet Clients via reliable _rpc_client_spawn_convoy_escort.
## - Rear vault doors strictly require 2.8s sustained real-time Blowtorch hold at the rear doors
##   (local_z >= +1.65m; 0 silent $5 lockpick bypass, 0 crowbar shortcut, 0 front-windshield reach,
##   and server-validated RPCs), revealing 2x "bullion_crate" ($540 each) with P0 rear raycast pickup!

enum State {
	PATROL = 0,
	UTURN = 1,
	IMMOBILIZED = 2,
	BREACHED = 3,
}

signal state_changed(old_state: int, new_state: int)
signal spike_ambush_triggered(peer_id: int, world_pos: Vector3)
signal convoy_escorts_deployed(guards: Array[Node3D], world_pos: Vector3)
signal blowtorch_progressed(progress_ratio: float, peer_id: int)
signal rear_vault_breached(peer_id: int, method: String)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_PLAYER_BODY: int = 1 << 2
const LAYER_NPC_HITBOX: int = 1 << 3
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6

const MASK_OBSTACLE_BRAKE: int = LAYER_PLAYER_BODY | LAYER_NPC_HITBOX | LAYER_VEHICLE_BODY | LAYER_CARRYABLE_HEAVY
const TRUCK_FRONT_EXTENT_M: float = 2.92
const TRUCK_ROOF_TOP_Y: float = 2.70
const TEAM_VAN_CAB_LOCAL_Z: float = -3.75
const TEAM_VAN_RAMP_LOCAL_Z: float = 5.30
const TEAM_VAN_HALF_WIDTH_M: float = 1.72
const TEAM_VAN_MIN_CLEARANCE_M: float = 4.15
const REAR_VAULT_MIN_LOCAL_Z: float = 1.65
const REAR_VAULT_MAX_LOCAL_Z: float = 5.45
const REAR_VAULT_MAX_LOCAL_X: float = 2.45

@export var display_name_vi: String = "Xe Bọc Thép Chở Vàng"
@export var guard_scene_path: String = "res://entities/npc/npc_guard.tscn"
@export var patrol_min_z: float = -30.0
@export var patrol_max_z: float = 32.0
@export var route_min_z: float = -30.0
@export var route_max_z: float = 32.0
@export var route_start_z: float = -30.0
@export var route_end_z: float = 32.0
@export var lane_x: float = 2.6
@export var patrol_lane_x: float = 2.6
@export var patrol_speed: float = 4.4
@export var uturn_linear_speed: float = 2.65
@export var brake_deceleration: float = 19.0
@export var acceleration: float = 8.5
@export var obstacle_min_dist: float = 0.35
@export var obstacle_max_dist: float = 8.5
@export var overtake_delay_sec: float = 1.35
@export var blowtorch_breach_sec: float = 2.8
@export var blowtorch_duration_sec: float:
	get:
		return blowtorch_breach_sec
	set(v):
		blowtorch_breach_sec = maxf(v, 0.2)
@export var ambush_noise_radius: float = 24.0
@export var blowtorch_noise_radius: float = 16.0
@export var escort_guard_count: int = 2
@export var escort_lateral_offset: float = 1.65
@export var vault_loot_ids: PackedStringArray = PackedStringArray(["bullion_crate", "bullion_crate"])
@export var patrol_waypoints: PackedVector3Array = PackedVector3Array()

var state: State = State.PATROL
var is_immobilized: bool = false
var is_breached: bool = false
var is_unlocked: bool = false
var is_open: bool = false
var is_braking_for_obstacle: bool = false
var is_executing_uturn: bool = false
var current_speed: float = 0.0
var heading_dir_z: float = -1.0
var blowtorch_progress: float = 0.0
var blowtorch_elapsed_sec: float = 0.0
var breach_method: String = ""

var _eff_min_z: float = -30.0
var _eff_max_z: float = 32.0
var _active_lane_x: float = 2.6
var _base_cruise_lane_x: float = 2.6
var _obstacle_blocked_timer: float = 0.0
var _is_overtaking_lane: bool = false
var _overtake_hold_timer: float = 0.0
var _gravity: float = 20.0
var _horn_cooldown: float = 0.0
var _torch_noise_cooldown: float = 0.0
var _pose_sync_timer: float = 0.0
var _beacon_phase: float = 0.0
var _last_live_blowtorch_usec: int = 0
var _host_rpc_blowtorch_usec_by_peer: Dictionary = {}
var _escort_spawned_once: bool = false
var _breach_recorded_once: bool = false
var _route_refresh_timer: float = 0.0
var _obstacle_poll_timer: float = 0.0
var _cached_obstacle_ahead: bool = false

var _uturn_start_x: float = 2.6
var _uturn_target_x: float = -2.6
var _uturn_pivot_z: float = -30.0
var _uturn_start_heading_z: float = -1.0
var _uturn_progress_rad: float = 0.0

var _deployed_escorts: Array[Node3D] = []
var _spawned_items: Array[WorldItem3D] = []
var _vault_door_left: Node3D = null
var _vault_door_right: Node3D = null
var _wheel_nodes: Array[Node3D] = []
var _front_wheel_nodes: Array[Node3D] = []
var _rear_wheel_nodes: Array[Node3D] = []
var _wheel_rest_basis: Dictionary = {}
var _beacon_light: OmniLight3D = null
var _convoy_beacon_mat: StandardMaterial3D = null
var _cab_warm_light: OmniLight3D = null
var _headlight_left_spot: SpotLight3D = null
var _headlight_right_spot: SpotLight3D = null
var _braking_dust_root: Node3D = null
var _braking_dust_puffs: Array[MeshInstance3D] = []
var _braking_dust_mat: StandardMaterial3D = null
var _braking_dust_phase: float = 0.0
var _braking_dust_alpha: float = 0.0
var _door_tween: Tween = null

var _susp_pitch: float = 0.0
var _susp_pitch_vel: float = 0.0
var _susp_roll: float = 0.0
var _susp_roll_vel: float = 0.0
var _susp_heave: float = 0.0
var _susp_heave_vel: float = 0.0
var _prev_truck_speed: float = 0.0
var _prev_truck_yaw: float = 0.0
var _susp_yaw_inited: bool = false
var _wheel_spin_angle: float = 0.0
var _wheel_steer_yaw: float = 0.0
var _engine_vib_phase: float = 0.0
var _brake_mat: StandardMaterial3D = null
var _tire_smoke_root: Node3D = null
var _tire_smoke_puffs: Array[MeshInstance3D] = []
var _tire_smoke_phase: float = 0.0

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var roof_collision_shape: CollisionShape3D = get_node_or_null("RoofCollision") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D
@onready var loot_anchor: Node3D = get_node_or_null("LootAnchor") as Node3D


func _ready() -> void:
	add_to_group("armored_truck")
	add_to_group("pingable")
	add_to_group("interactable")
	collision_layer = LAYER_VEHICLE_BODY | LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 20.0))
	_resolve_route_bounds()
	_ensure_nodes_and_visuals()
	_spawn_vault_loot_if_needed()
	_apply_vault_visual_state(false)
	call_deferred("_apply_team_van_route_clearance")


func _resolve_route_bounds() -> void:
	var z_candidates_min: Array[float] = [patrol_min_z]
	var z_candidates_max: Array[float] = [patrol_max_z]
	if absf(route_min_z - (-30.0)) > 0.01 or absf(route_max_z - 32.0) > 0.01:
		z_candidates_min.append(minf(route_min_z, route_max_z))
		z_candidates_max.append(maxf(route_min_z, route_max_z))
	if absf(route_start_z - (-30.0)) > 0.01 or absf(route_end_z - 32.0) > 0.01:
		z_candidates_min.append(minf(route_start_z, route_end_z))
		z_candidates_max.append(maxf(route_start_z, route_end_z))
	if not patrol_waypoints.is_empty():
		var wp_min: float = INF
		var wp_max: float = -INF
		for wp: Vector3 in patrol_waypoints:
			wp_min = minf(wp_min, wp.z)
			wp_max = maxf(wp_max, wp.z)
		if wp_max > wp_min + 1.0:
			_eff_min_z = wp_min
			_eff_max_z = wp_max
		else:
			_eff_min_z = minf(patrol_min_z, patrol_max_z)
			_eff_max_z = maxf(patrol_min_z, patrol_max_z)
	else:
		_eff_min_z = z_candidates_min[z_candidates_min.size() - 1]
		_eff_max_z = z_candidates_max[z_candidates_max.size() - 1]
		if _eff_max_z < _eff_min_z + 2.0:
			var mid_z: float = (_eff_min_z + _eff_max_z) * 0.5
			_eff_min_z = mid_z - 12.0
			_eff_max_z = mid_z + 12.0

	if absf(patrol_lane_x - 2.6) > 0.01 and absf(lane_x - 2.6) <= 0.01:
		lane_x = patrol_lane_x
	if absf(position.x) > 0.45:
		_active_lane_x = position.x
	else:
		_active_lane_x = lane_x if absf(lane_x) > 0.45 else 2.6
		position.x = _active_lane_x
	_base_cruise_lane_x = _active_lane_x

	# Right-Hand Traffic: East lane (+X) drives North (-Z, yaw=0); West lane (-X) drives South (+Z, yaw=PI)
	if _active_lane_x >= 0.0:
		heading_dir_z = -1.0
		rotation.y = 0.0
	else:
		heading_dir_z = 1.0
		rotation.y = PI
	_apply_team_van_route_clearance()


func get_vehicle_roof_height_m() -> float:
	return TRUCK_ROOF_TOP_Y


func _compute_uturn_outer_sweep_z() -> float:
	var half_dx: float = maxf(absf(_base_cruise_lane_x), 2.6)
	var rad_z: float = maxf(half_dx, 2.2) + 1.13
	return sqrt(rad_z * rad_z + TRUCK_FRONT_EXTENT_M * TRUCK_FRONT_EXTENT_M)


func _apply_team_van_route_clearance() -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	var route_mid_z: float = (_eff_min_z + _eff_max_z) * 0.5
	var required_margin_z: float = _compute_uturn_outer_sweep_z() + TEAM_VAN_MIN_CLEARANCE_M
	for v_node: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), "team_van"):
		if not (v_node is Node3D) or not is_instance_valid(v_node):
			continue
		var van3d: Node3D = v_node as Node3D
		if not van3d.is_inside_tree():
			continue
		if "is_in_hideout" in van3d and bool(van3d.get("is_in_hideout")):
			continue
		if absf(van3d.global_position.x) > 7.8:
			continue
		var pt_cab: Vector3 = van3d.to_global(Vector3(0.0, 0.0, TEAM_VAN_CAB_LOCAL_Z))
		var pt_ramp: Vector3 = van3d.to_global(Vector3(0.0, 0.0, TEAM_VAN_RAMP_LOCAL_Z))
		var van_min_z: float = minf(pt_cab.z, pt_ramp.z)
		var van_max_z: float = maxf(pt_cab.z, pt_ramp.z)
		if van_min_z >= route_mid_z:
			var cand_max: float = van_min_z - required_margin_z
			if cand_max < _eff_max_z and (cand_max - _eff_min_z) >= 8.0:
				_eff_max_z = cand_max
		elif van_max_z <= route_mid_z:
			var cand_min: float = van_max_z + required_margin_z
			if cand_min > _eff_min_z and (_eff_max_z - cand_min) >= 8.0:
				_eff_min_z = cand_min


func _is_approaching_team_van_turnaround() -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	var cur_pos: Vector3 = global_position
	var required_margin_z: float = _compute_uturn_outer_sweep_z() + TEAM_VAN_MIN_CLEARANCE_M
	for v_node: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), "team_van"):
		if not (v_node is Node3D) or not is_instance_valid(v_node):
			continue
		var van3d: Node3D = v_node as Node3D
		if not van3d.is_inside_tree():
			continue
		if "is_in_hideout" in van3d and bool(van3d.get("is_in_hideout")):
			continue
		if absf(van3d.global_position.x) > 7.8:
			continue
		var pt_cab: Vector3 = van3d.to_global(Vector3(0.0, 0.0, TEAM_VAN_CAB_LOCAL_Z))
		var pt_ramp: Vector3 = van3d.to_global(Vector3(0.0, 0.0, TEAM_VAN_RAMP_LOCAL_Z))
		var van_min_z: float = minf(pt_cab.z, pt_ramp.z)
		var van_max_z: float = maxf(pt_cab.z, pt_ramp.z)
		if heading_dir_z > 0.0 and van_min_z > cur_pos.z - 1.0 and (van_min_z - cur_pos.z) <= required_margin_z:
			return true
		if heading_dir_z < 0.0 and van_max_z < cur_pos.z + 1.0 and (cur_pos.z - van_max_z) <= required_margin_z:
			return true
	return false


func _process(delta: float) -> void:
	if _horn_cooldown > 0.0:
		_horn_cooldown = maxf(0.0, _horn_cooldown - delta)
	if _torch_noise_cooldown > 0.0:
		_torch_noise_cooldown = maxf(0.0, _torch_noise_cooldown - delta)
	_animate_convoy_rooftop_beacon(delta)
	_animate_tire_blowout_smoke(delta)


func _animate_convoy_rooftop_beacon(delta: float) -> void:
	if is_breached:
		if _beacon_light != null:
			_beacon_light.visible = false
		if _convoy_beacon_mat != null:
			_convoy_beacon_mat.emission_energy_multiplier = 0.05
		return

	# Clean Rhythmic Double-Blink Convoy Warning Beacon (1.15 Hz calm patrol vs 2.8 Hz immobilized distress)
	var freq_hz: float = 2.80 if is_immobilized else 1.15
	_beacon_phase = fmod(_beacon_phase + delta * freq_hz, 1.0)
	var pulse_on: bool = (_beacon_phase >= 0.02 and _beacon_phase < 0.14) or (_beacon_phase >= 0.22 and _beacon_phase < 0.36)
	var pulse_strength: float = (1.55 if is_immobilized else 0.95) if pulse_on else (0.18 if is_immobilized else 0.0)

	if _beacon_light != null:
		_beacon_light.visible = pulse_strength > 0.05
		_beacon_light.light_energy = pulse_strength
		_beacon_light.omni_range = 8.5 if is_immobilized else 6.2
	if _convoy_beacon_mat != null:
		_convoy_beacon_mat.albedo_color = Color(1.0, 0.70, 0.16, 1.0) if pulse_on else Color(0.42, 0.26, 0.08, 1.0)
		_convoy_beacon_mat.emission_energy_multiplier = 2.25 if pulse_on else 0.14


func _physics_process(delta: float) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		step_truck(delta)
		if ModelLoaderHelper.is_online_multiplayer(self) and is_inside_tree():
			_pose_sync_timer -= delta
			if _pose_sync_timer <= 0.0:
				_pose_sync_timer = 0.06
				_rpc_sync_truck_pose.rpc(
					global_position,
					rotation.y,
					current_speed,
					int(state),
					is_braking_for_obstacle,
					is_executing_uturn
				)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_truck_pose(
	pos: Vector3,
	yaw: float,
	spd: float,
	state_int: int,
	braking_now: bool,
	uturn_now: bool
) -> void:
	global_position = global_position.lerp(pos, 0.55)
	rotation.y = lerp_angle(rotation.y, yaw, 0.55)
	current_speed = spd
	is_braking_for_obstacle = braking_now
	is_executing_uturn = uturn_now
	state = state_int as State
	_spin_wheels(0.05)
	_update_truck_suspension_visuals(0.05)


func step_truck(delta: float) -> void:
	var dt: float = maxf(delta, 0.0)
	if dt <= 0.0:
		return

	if is_immobilized or is_breached or state in [State.IMMOBILIZED, State.BREACHED]:
		current_speed = move_toward(current_speed, 0.0, brake_deceleration * 1.6 * dt)
		is_braking_for_obstacle = false
		is_executing_uturn = false
		velocity.x = 0.0
		velocity.z = 0.0
		_apply_vertical_gravity_and_move(dt)
		_update_truck_suspension_visuals(dt)
		return

	# Continuous tire contact scan against deployed SpikeStrip3Ds along the road
	if _check_and_trigger_overlapping_spike_strips():
		return

	var cur_pos: Vector3 = global_position if is_inside_tree() else position

	# Smooth return from overtake lane once hold expires and cruise lane is clear
	if _is_overtaking_lane and state == State.PATROL:
		_overtake_hold_timer = maxf(0.0, _overtake_hold_timer - dt)
		if _overtake_hold_timer <= 0.0 and _is_adjacent_lane_clear(_base_cruise_lane_x):
			_active_lane_x = _base_cruise_lane_x
			_is_overtaking_lane = false

	# While actively steering diagonally into the clear overtake lane, check obstacles along target overtake lane
	# so the parked vehicle in the old lane never freezes lateral overtaking at 0.00 m/s!
	var changing_lanes_now: bool = _is_overtaking_lane and absf(cur_pos.x - _active_lane_x) > 0.35
	_obstacle_poll_timer -= dt
	var check_obs_now: bool = (
		changing_lanes_now
		or is_braking_for_obstacle
		or _obstacle_poll_timer <= 0.0
		or not Engine.is_in_physics_frame()
		or dt >= 0.05
	)
	if check_obs_now:
		_obstacle_poll_timer = 0.065
		_cached_obstacle_ahead = (
			_has_obstacle_ahead_at_x(_active_lane_x)
			if changing_lanes_now
			else has_obstacle_ahead()
		)
	var blocked_now: bool = _cached_obstacle_ahead

	if blocked_now:
		_obstacle_blocked_timer += dt
		if state == State.PATROL and _obstacle_blocked_timer >= maxf(overtake_delay_sec, 0.5):
			var opp_lane_x: float = -_active_lane_x
			if absf(opp_lane_x) < 1.0:
				opp_lane_x = -2.6 if _active_lane_x >= 0.0 else 2.6
			if _is_adjacent_lane_clear(opp_lane_x):
				_active_lane_x = opp_lane_x
				_is_overtaking_lane = true
				_overtake_hold_timer = 3.4
				_obstacle_blocked_timer = 0.0
				blocked_now = false
		elif state in [State.PATROL, State.UTURN] and _obstacle_blocked_timer >= 2.2:
			_obstacle_blocked_timer = 0.0
			is_braking_for_obstacle = false
			if state == State.UTURN:
				_uturn_progress_rad = PI
				_step_uturn(dt)
			else:
				_begin_uturn()
				_step_uturn(dt)
			return

	if blocked_now:
		is_braking_for_obstacle = true
		current_speed = move_toward(current_speed, 0.0, brake_deceleration * dt)
		if _horn_cooldown <= 0.0:
			_horn_cooldown = 2.8
			var h_pos: Vector3 = global_position if is_inside_tree() else position
			ModelLoaderHelper.play_sfx_3d(self, "truck_horn_alarm", h_pos, 0.5, 0.03, true)
		var fwd_b: Vector3 = _get_forward_dir()
		velocity.x = fwd_b.x * current_speed
		velocity.z = fwd_b.z * current_speed
		_apply_vertical_gravity_and_move(dt)
		_spin_wheels(dt)
		_update_truck_suspension_visuals(dt)
		return

	_obstacle_blocked_timer = 0.0
	is_braking_for_obstacle = false

	if state == State.UTURN or is_executing_uturn:
		_step_uturn(dt)
		_check_and_trigger_overlapping_spike_strips()
		return

	# Straight / overtaking lane patrol
	_route_refresh_timer -= dt
	if _route_refresh_timer <= 0.0 or not Engine.is_in_physics_frame() or dt >= 0.10:
		_route_refresh_timer = 0.18
		_apply_team_van_route_clearance()
	if (heading_dir_z < 0.0 and (cur_pos.z <= _eff_min_z or _is_approaching_team_van_turnaround())) or (heading_dir_z > 0.0 and (cur_pos.z >= _eff_max_z or _is_approaching_team_van_turnaround())):
		_begin_uturn()
		_step_uturn(dt)
		return

	var target_spd: float = patrol_speed * (0.82 if changing_lanes_now else 1.0)
	current_speed = move_toward(current_speed, target_spd, acceleration * dt)
	var lane_err_x: float = _active_lane_x - cur_pos.x
	var lat_vel: float = clampf(lane_err_x * 2.8, -3.4, 3.4)
	var base_yaw: float = 0.0 if heading_dir_z < 0.0 else PI
	var steer_lean_yaw: float = clampf(-lat_vel * 0.08 * (-heading_dir_z), -0.26, 0.26)
	rotation.y = lerp_angle(rotation.y, base_yaw + steer_lean_yaw, minf(1.0, dt * 6.5))
	velocity.x = lat_vel
	velocity.z = heading_dir_z * current_speed
	_apply_vertical_gravity_and_move(dt)
	_spin_wheels(dt)
	_update_truck_suspension_visuals(dt)
	if not Engine.is_in_physics_frame() or dt >= 0.05:
		_check_and_trigger_overlapping_spike_strips()


func _is_adjacent_lane_clear(candidate_x: float) -> bool:
	if not is_inside_tree() or get_tree() == null:
		return true
	var my_pos: Vector3 = global_position
	var fwd_z: float = heading_dir_z
	for grp: String in ["players", "player", "npc", "guard_dog", "stealable_car", "team_van", "police_interceptor", "armored_truck"]:
		for node: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), grp):
			if node == self or not (node is Node3D) or not is_instance_valid(node):
				continue
			var n3d: Node3D = node as Node3D
			if not n3d.is_inside_tree():
				continue
			var c_pos: Vector3 = n3d.global_position
			if absf(c_pos.y - my_pos.y) > 2.8:
				continue
			var lat_lim: float = 2.85 if grp == "team_van" else 1.85
			if absf(c_pos.x - candidate_x) > lat_lim:
				continue
			var dz_fwd: float = (c_pos.z - my_pos.z) * fwd_z
			var back_pad: float = -6.2 if grp == "team_van" else -4.2
			var fwd_pad: float = TRUCK_FRONT_EXTENT_M + obstacle_max_dist + (5.4 if grp == "team_van" else 2.0)
			if dz_fwd >= back_pad and dz_fwd <= fwd_pad:
				return false
	return true


func _has_obstacle_ahead_at_x(probe_x: float) -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	var my_pos: Vector3 = global_position
	var fwd_z: float = heading_dir_z
	var min_d: float = maxf(obstacle_min_dist, 0.25)
	var max_d: float = TRUCK_FRONT_EXTENT_M + maxf(obstacle_max_dist, 1.0)
	for grp: String in ["players", "player", "npc", "guard_dog", "stealable_car", "team_van", "police_interceptor", "armored_truck"]:
		for node: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), grp):
			if node == self or not (node is Node3D) or not is_instance_valid(node):
				continue
			var n3d: Node3D = node as Node3D
			if not n3d.is_inside_tree():
				continue
			var c_pos: Vector3 = n3d.global_position
			var lat_probe_lim: float = 2.85 if grp == "team_van" else 1.85
			if absf(c_pos.y - my_pos.y) > 2.8 or absf(c_pos.x - probe_x) > lat_probe_lim:
				continue
			var dz_fwd: float = (c_pos.z - my_pos.z) * fwd_z
			var eff_max_d: float = max_d + (3.2 if grp == "team_van" else 0.0)
			if dz_fwd >= min_d and dz_fwd <= eff_max_d:
				return true
	return false


func _begin_uturn() -> void:
	var old_s: int = int(state)
	state = State.UTURN
	is_executing_uturn = true
	_is_overtaking_lane = false
	_overtake_hold_timer = 0.0
	var cur_pos: Vector3 = global_position if is_inside_tree() else position
	_uturn_start_x = cur_pos.x
	# Always complete 180° U-turn into the proper Right-Hand Traffic lane (+2.6 for Northbound -Z, -2.6 for Southbound +Z)
	var next_heading_z: float = -heading_dir_z
	var std_mag_x: float = absf(_base_cruise_lane_x) if absf(_base_cruise_lane_x) >= 1.2 else 2.6
	var opp_x: float = std_mag_x if next_heading_z < 0.0 else -std_mag_x
	if absf(opp_x - _uturn_start_x) < 0.8:
		opp_x = -2.6 if _uturn_start_x >= 0.0 else 2.6
	_uturn_target_x = opp_x
	_uturn_pivot_z = cur_pos.z
	_uturn_start_heading_z = heading_dir_z
	_uturn_progress_rad = 0.0
	if old_s != int(state):
		state_changed.emit(old_s, int(state))


func _step_uturn(dt: float) -> void:
	var mid_x: float = (_uturn_start_x + _uturn_target_x) * 0.5
	var half_dx: float = (_uturn_start_x - _uturn_target_x) * 0.5
	var rad_z: float = maxf(absf(half_dx), 2.2)
	var arc_radius: float = maxf(absf(half_dx), 1.8)

	current_speed = move_toward(current_speed, uturn_linear_speed, acceleration * dt)
	var d_theta: float = (maxf(current_speed, 0.8) / arc_radius) * dt
	_uturn_progress_rad = minf(PI, _uturn_progress_rad + d_theta)

	var desired_x: float = mid_x + half_dx * cos(_uturn_progress_rad)
	var desired_z: float = _uturn_pivot_z + _uturn_start_heading_z * rad_z * sin(_uturn_progress_rad)
	var tan_x: float = -half_dx * sin(_uturn_progress_rad)
	var tan_z: float = _uturn_start_heading_z * rad_z * cos(_uturn_progress_rad)
	var tan_vec := Vector3(tan_x, 0.0, tan_z)
	if tan_vec.length_squared() > 0.0001:
		var fwd_n: Vector3 = tan_vec.normalized()
		rotation.y = atan2(-fwd_n.x, -fwd_n.z)

	var cur_pos: Vector3 = global_position if is_inside_tree() else position
	var step_vec := Vector3(desired_x - cur_pos.x, 0.0, desired_z - cur_pos.z)
	if dt > 0.0001:
		velocity.x = step_vec.x / dt
		velocity.z = step_vec.z / dt
	_apply_vertical_gravity_and_move(dt)
	_spin_wheels(dt)
	_update_truck_suspension_visuals(dt)

	if _uturn_progress_rad >= PI - 0.001:
		_active_lane_x = _uturn_target_x
		_base_cruise_lane_x = _active_lane_x
		lane_x = _active_lane_x
		heading_dir_z = -_uturn_start_heading_z
		rotation.y = 0.0 if heading_dir_z < 0.0 else PI
		is_executing_uturn = false
		var old_s: int = int(state)
		state = State.PATROL
		if old_s != int(state):
			state_changed.emit(old_s, int(state))


func _apply_vertical_gravity_and_move(dt: float) -> void:
	var horiz_disp := Vector3(velocity.x * dt, 0.0, velocity.z * dt)
	if is_inside_tree():
		if horiz_disp.length_squared() > 0.0000001:
			move_and_collide(horiz_disp)
		if global_position.y > 0.02:
			var grav_hit: KinematicCollision3D = move_and_collide(Vector3(0.0, -_gravity * dt, 0.0))
			if grav_hit != null:
				velocity.y = 0.0
	else:
		position += horiz_disp


func _spin_wheels(dt: float) -> void:
	if _wheel_nodes.is_empty():
		return
	if absf(current_speed) > 0.05:
		_wheel_spin_angle = fmod(_wheel_spin_angle - (current_speed / 0.42) * dt, TAU)
	var spin_rot := Basis(Vector3.RIGHT, _wheel_spin_angle)
	var steer_rot := Basis(Vector3.UP, _wheel_steer_yaw)
	for fw: Node3D in _front_wheel_nodes:
		if fw != null and is_instance_valid(fw):
			var rest_f: Basis = _wheel_rest_basis.get(fw.get_instance_id(), Basis.IDENTITY) as Basis
			fw.transform.basis = (steer_rot * spin_rot * rest_f).orthonormalized()
	for rw: Node3D in _rear_wheel_nodes:
		if rw != null and is_instance_valid(rw):
			var rest_r: Basis = _wheel_rest_basis.get(rw.get_instance_id(), Basis.IDENTITY) as Basis
			rw.transform.basis = (spin_rot * rest_r).orthonormalized()


func get_suspension_state() -> Dictionary:
	return {
		"pitch_rad": _susp_pitch,
		"roll_rad": _susp_roll,
		"heave_m": _susp_heave,
		"steer_yaw_rad": _wheel_steer_yaw,
		"wheel_spin_rad": _wheel_spin_angle,
		"tire_smoke_active": is_tire_smoke_active(),
	}


func is_tire_smoke_active() -> bool:
	return _tire_smoke_root != null and is_instance_valid(_tire_smoke_root) and _tire_smoke_root.visible


func _update_truck_suspension_visuals(dt: float) -> void:
	if dt <= 0.0001 or visual_root == null:
		return
	if not _susp_yaw_inited:
		_prev_truck_yaw = rotation.y
		_prev_truck_speed = current_speed
		_susp_yaw_inited = true

	var long_accel: float = clampf((current_speed - _prev_truck_speed) / maxf(dt, 0.004), -22.0, 22.0)
	var yaw_rate: float = clampf(wrapf(rotation.y - _prev_truck_yaw, -PI, PI) / maxf(dt, 0.004), -3.5, 3.5)
	_prev_truck_speed = current_speed
	_prev_truck_yaw = rotation.y

	var target_pitch: float = clampf(long_accel / 15.0, -1.0, 1.0) * deg_to_rad(2.5)
	if is_braking_for_obstacle and current_speed > 0.25:
		target_pitch = minf(target_pitch, -deg_to_rad(2.9))
	if is_immobilized:
		target_pitch = -deg_to_rad(2.2)

	var target_roll: float = -clampf(yaw_rate * maxf(current_speed, 1.0) * 0.14, -1.0, 1.0) * deg_to_rad(4.3)
	var target_heave: float = -0.045 if is_immobilized else 0.0

	var stiffness: float = 82.0
	var damping: float = 12.2
	_susp_pitch_vel += ((target_pitch - _susp_pitch) * stiffness - _susp_pitch_vel * damping) * dt
	_susp_pitch = clampf(_susp_pitch + _susp_pitch_vel * dt, -deg_to_rad(5.2), deg_to_rad(4.2))

	_susp_roll_vel += ((target_roll - _susp_roll) * stiffness - _susp_roll_vel * damping) * dt
	_susp_roll = clampf(_susp_roll + _susp_roll_vel * dt, -deg_to_rad(6.0), deg_to_rad(6.0))

	_susp_heave_vel += ((target_heave - _susp_heave) * 95.0 - _susp_heave_vel * 13.5) * dt
	_susp_heave = clampf(_susp_heave + _susp_heave_vel * dt, -0.10, 0.05)

	var idle_vib: float = 0.0
	if not is_immobilized:
		_engine_vib_phase = fmod(_engine_vib_phase + dt * (32.0 + current_speed * 2.2), TAU)
		idle_vib = sin(_engine_vib_phase) * 0.0025

	visual_root.rotation = Vector3(_susp_pitch, 0.0, _susp_roll)
	visual_root.position.y = _susp_heave + idle_vib

	var target_steer: float = clampf(yaw_rate * 0.34, -deg_to_rad(24.0), deg_to_rad(24.0))
	_wheel_steer_yaw = move_toward(_wheel_steer_yaw, target_steer, dt * 4.2)

	if _brake_mat != null:
		var brake_on: bool = is_braking_for_obstacle or is_immobilized
		_brake_mat.albedo_color = (
			Color(1.0, 0.16, 0.12, 0.96)
			if brake_on
			else Color(0.42, 0.06, 0.06, 0.52)
		)
	if _tire_smoke_root != null:
		_tire_smoke_root.visible = is_immobilized
	if _headlight_left_spot != null:
		_headlight_left_spot.light_energy = 0.75 if is_immobilized else 1.52
	if _headlight_right_spot != null:
		_headlight_right_spot.light_energy = 0.75 if is_immobilized else 1.52
	if _cab_warm_light != null:
		_cab_warm_light.light_energy = 0.32 if is_breached else 0.46
	_update_truck_braking_dust(dt)


func _update_truck_braking_dust(dt: float) -> void:
	if _braking_dust_root == null or _braking_dust_mat == null:
		return
	var scrubbing_now: bool = is_braking_for_obstacle and current_speed > 0.45 and not is_immobilized
	var target_alpha: float = 0.34 if scrubbing_now else 0.0
	_braking_dust_alpha = move_toward(_braking_dust_alpha, target_alpha, dt * (1.8 if scrubbing_now else 1.2))
	if _braking_dust_alpha <= 0.015:
		_braking_dust_root.visible = false
		return
	_braking_dust_root.visible = true
	_braking_dust_mat.albedo_color = Color(0.56, 0.60, 0.66, _braking_dust_alpha)
	_braking_dust_phase = fmod(_braking_dust_phase + dt * 2.5, 1.0)
	for idx: int in range(_braking_dust_puffs.size()):
		var puff: MeshInstance3D = _braking_dust_puffs[idx]
		if puff == null or not is_instance_valid(puff):
			continue
		var side_s: float = -1.0 if (idx % 2 == 0) else 1.0
		var t: float = fmod(_braking_dust_phase + float(idx) * 0.25, 1.0)
		puff.position = Vector3(side_s * (1.02 + t * 0.20), 0.14 + t * 0.30, 1.62 + t * 0.60)
		puff.scale = Vector3.ONE * lerpf(0.60, 1.55, t)


func _animate_tire_blowout_smoke(dt: float) -> void:
	if _tire_smoke_root == null:
		return
	_tire_smoke_root.visible = is_immobilized
	if not is_immobilized or _tire_smoke_puffs.is_empty():
		return
	_tire_smoke_phase = fmod(_tire_smoke_phase + dt * 0.85, 1.0)
	for idx: int in range(_tire_smoke_puffs.size()):
		var puff: MeshInstance3D = _tire_smoke_puffs[idx]
		if puff == null or not is_instance_valid(puff):
			continue
		var side_sign: float = -1.0 if (idx % 2 == 0) else 1.0
		var cycle_t: float = fmod(_tire_smoke_phase + float(idx) * 0.166, 1.0)
		var base_x: float = side_sign * (1.06 + cycle_t * 0.34)
		var base_y: float = 0.34 + cycle_t * 1.38
		var base_z: float = -1.58 + sin(cycle_t * PI * 2.0 + float(idx)) * 0.18
		puff.position = Vector3(base_x, base_y, base_z)
		var puff_scale: float = lerpf(0.55, 1.85, cycle_t) * clampf(1.25 - cycle_t * 0.95, 0.25, 1.0)
		puff.scale = Vector3.ONE * puff_scale


func _get_forward_dir() -> Vector3:
	var b: Basis = global_transform.basis if is_inside_tree() else transform.basis
	var fwd := Vector3(-b.z.x, 0.0, -b.z.z)
	if fwd.length_squared() < 0.0001:
		return Vector3(0.0, 0.0, heading_dir_z)
	return fwd.normalized()


func has_obstacle_ahead() -> bool:
	var my_pos: Vector3 = global_position if is_inside_tree() else position
	var b: Basis = global_transform.basis if is_inside_tree() else transform.basis
	var fwd: Vector3 = _get_forward_dir()
	var right := Vector3(b.x.x, 0.0, b.x.z).normalized()
	if right.length_squared() < 0.0001:
		right = Vector3.RIGHT

	var min_from_origin: float = maxf(obstacle_min_dist, 0.25)
	var max_from_origin: float = TRUCK_FRONT_EXTENT_M + maxf(obstacle_max_dist, 1.0)

	# 1. Direct projection check across players & vehicles (0.35m..8.5m zero-blindspot)
	if is_inside_tree() and get_tree() != null:
		for grp: String in ["players", "player", "npc", "guard_dog", "stealable_car", "team_van", "police_interceptor", "armored_truck"]:
			for node: Node in get_tree().get_nodes_in_group(grp):
				if node == self or not (node is Node3D) or not is_instance_valid(node):
					continue
				var n3d: Node3D = node as Node3D
				if not n3d.is_inside_tree() or _deployed_escorts.has(n3d):
					continue
				if grp in ["npc", "guard_dog"] and "being_carried_by" in n3d and n3d.get("being_carried_by") != null:
					continue
				if grp in ["players", "player"]:
					if "state" in n3d and int(n3d.get("state")) in [4, 5]:
						continue
					if "is_hidden_in_spot" in n3d and bool(n3d.get("is_hidden_in_spot")):
						continue
				var c_pos: Vector3 = n3d.global_position
				if absf(c_pos.y - my_pos.y) > 2.8:
					continue
				if grp == "team_van" and state in [State.PATROL, State.UTURN]:
					var pt_cab_v: Vector3 = n3d.to_global(Vector3(0.0, 0.0, TEAM_VAN_CAB_LOCAL_Z))
					var pt_ramp_v: Vector3 = n3d.to_global(Vector3(0.0, 0.0, TEAM_VAN_RAMP_LOCAL_Z))
					var nearest_van_face_d: float = minf(absf(pt_cab_v.z - my_pos.z), absf(pt_ramp_v.z - my_pos.z)) - TRUCK_FRONT_EXTENT_M
					if nearest_van_face_d >= 3.45:
						continue
				var delta_v := Vector3(c_pos.x - my_pos.x, 0.0, c_pos.z - my_pos.z)
				var along_fwd: float = delta_v.dot(fwd)
				var lateral: float = absf(delta_v.dot(right))
				var half_w: float = (TEAM_VAN_HALF_WIDTH_M + 1.13) if grp == "team_van" else (1.95 if grp in ["stealable_car", "police_interceptor", "armored_truck"] else 1.48)
				var grp_max_fwd: float = max_from_origin + (1.5 if grp == "team_van" else 0.0)
				if along_fwd >= min_from_origin and along_fwd <= grp_max_fwd and lateral <= half_w:
					return true

	# 2. 3-lane physics raycast starting strictly inside self at +0.35m (self RID excluded -> 0 near-bumper blindspot)
	if is_inside_tree() and get_world_3d() != null:
		var excl: Array[RID] = [get_rid()]
		if state in [State.PATROL, State.UTURN] and get_tree() != null:
			for v_n: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), "team_van"):
				if v_n is CollisionObject3D and is_instance_valid(v_n) and (v_n as Node3D).is_inside_tree():
					var v3d: Node3D = v_n as Node3D
					var pt_c: Vector3 = v3d.to_global(Vector3(0.0, 0.0, TEAM_VAN_CAB_LOCAL_Z))
					var pt_r: Vector3 = v3d.to_global(Vector3(0.0, 0.0, TEAM_VAN_RAMP_LOCAL_Z))
					var gap_to_van: float = minf(absf(pt_c.z - my_pos.z), absf(pt_r.z - my_pos.z)) - TRUCK_FRONT_EXTENT_M
					if gap_to_van >= 3.45:
						excl.append((v_n as CollisionObject3D).get_rid())
		for escort: Node3D in _deployed_escorts:
			if escort is CollisionObject3D and is_instance_valid(escort):
				excl.append((escort as CollisionObject3D).get_rid())
		for lat_off: float in [0.0, -0.86, 0.86]:
			var ray_start: Vector3 = my_pos + Vector3(0.0, 0.82, 0.0) + right * lat_off + fwd * min_from_origin
			var ray_end: Vector3 = my_pos + Vector3(0.0, 0.82, 0.0) + right * lat_off + fwd * max_from_origin
			var q := PhysicsRayQueryParameters3D.create(ray_start, ray_end, MASK_OBSTACLE_BRAKE)
			q.exclude = excl
			q.collide_with_bodies = true
			q.collide_with_areas = false
			var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				var col: Variant = hit.get("collider")
				if col != null and col != self:
					return true

	return false


func is_player_at_rear_vault(player: Node) -> bool:
	if player == null or not (player is Node3D) or not is_instance_valid(player):
		return false
	var p3d: Node3D = player as Node3D
	var local_p: Vector3 = (
		to_local(p3d.global_position)
		if (is_inside_tree() and p3d.is_inside_tree())
		else (p3d.position - position)
	)
	return (
		local_p.z >= REAR_VAULT_MIN_LOCAL_Z
		and local_p.z <= REAR_VAULT_MAX_LOCAL_Z
		and absf(local_p.x) <= REAR_VAULT_MAX_LOCAL_X
	)


func _check_and_trigger_overlapping_spike_strips() -> bool:
	if is_immobilized or is_breached or not is_inside_tree() or get_tree() == null:
		return false
	var strips: Array[Node] = NPCBrain3D.get_cached_group_nodes(get_tree(), "spike_strip")
	if strips.is_empty():
		return false
	for s_node: Node in strips:
		if not (s_node is Node3D) or not is_instance_valid(s_node):
			continue
		var s3d: Node3D = s_node as Node3D
		if not s3d.is_inside_tree():
			continue
		if "is_spent" in s3d and bool(s3d.get("is_spent")):
			continue
		if "is_active" in s3d and not bool(s3d.get("is_active")):
			continue
		var local_pt: Vector3 = to_local(s3d.global_position)
		if absf(local_pt.x) <= 2.15 and absf(local_pt.y) <= 1.15 and local_pt.z >= -3.05 and local_pt.z <= 2.75:
			var pid: int = int(s3d.get("deployed_by_peer_id")) if ("deployed_by_peer_id" in s3d) else 1
			return trigger_spike_ambush(pid, s3d)
	return false


func on_spike_strip_area_contact(spike_node: Node, by_peer_id: int = 1) -> void:
	if not is_immobilized and not is_breached and ModelLoaderHelper.is_host_authority(self):
		trigger_spike_ambush(by_peer_id, spike_node)


func hit_spike_strip(by_peer_id: int = 1, spike_node: Node = null) -> bool:
	return trigger_spike_ambush(by_peer_id, spike_node)


func immobilize_by_spike_strip(by_peer_id: int = 1, spike_node: Node = null) -> bool:
	return trigger_spike_ambush(by_peer_id, spike_node)


func trigger_spike_ambush(by_peer_id: int = 1, spike_node: Node = null) -> bool:
	if is_immobilized or is_breached:
		return false

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		var ply_req: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, by_peer_id)
		if ply_req != null and is_inside_tree() and ply_req.global_position.distance_to(global_position) <= 16.0:
			_rpc_request_spike_ambush.rpc_id(1, by_peer_id)
		return true

	if spike_node != null and is_instance_valid(spike_node) and spike_node.has_method("consume_on_vehicle_hit"):
		spike_node.call("consume_on_vehicle_hit", self, by_peer_id)

	var old_s: int = int(state)
	is_immobilized = true
	is_executing_uturn = false
	is_braking_for_obstacle = false
	_is_overtaking_lane = false
	current_speed = 0.0
	velocity = Vector3.ZERO
	state = State.IMMOBILIZED
	_susp_pitch_vel -= 1.35
	_susp_heave_vel -= 0.55
	_susp_roll_vel += 0.65
	_update_truck_suspension_visuals(0.02)
	_animate_tire_blowout_smoke(0.02)
	_spawn_tire_rim_spark_burst()

	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "spike_tire_blowout", pos, 2.2, 0.04, true)
	ModelLoaderHelper.play_sfx_3d(self, "truck_horn_alarm", pos, 1.2, 0.03, true)
	ModelLoaderHelper.emit_world_noise(self, pos, ambush_noise_radius, "armored_truck_ambush", by_peer_id)
	ModelLoaderHelper.add_wanted_stars(self, 1, false)
	ModelLoaderHelper.record_tactical_counterplay(self, "armored_ambush")

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_spike_ambush.rpc(by_peer_id, pos)

	_deploy_convoy_escorts_authoritative(by_peer_id)

	if old_s != int(state):
		state_changed.emit(old_s, int(state))
	spike_ambush_triggered.emit(by_peer_id, pos)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_spike_ambush(requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self) or is_immobilized or is_breached:
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	# Server-side verification: only trigger if an active SpikeStrip3D is actually near the truck!
	if is_inside_tree() and get_tree() != null:
		for s_node: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), "spike_strip"):
			if s_node is Node3D and is_instance_valid(s_node) and (s_node as Node3D).is_inside_tree():
				var spent_now: bool = bool(s_node.get("is_spent")) if ("is_spent" in s_node and s_node.get("is_spent") != null) else false
				if not spent_now and (s_node as Node3D).global_position.distance_to(global_position) <= 4.5:
					trigger_spike_ambush(pid, s_node)
					return


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_spike_ambush(by_peer_id: int, pos: Vector3) -> void:
	var old_s: int = int(state)
	is_immobilized = true
	is_executing_uturn = false
	is_braking_for_obstacle = false
	_is_overtaking_lane = false
	current_speed = 0.0
	velocity = Vector3.ZERO
	state = State.IMMOBILIZED
	_susp_pitch_vel -= 1.35
	_susp_heave_vel -= 0.55
	_susp_roll_vel += 0.65
	_update_truck_suspension_visuals(0.02)
	_animate_tire_blowout_smoke(0.02)
	_spawn_tire_rim_spark_burst()
	ModelLoaderHelper.play_sfx_3d(self, "spike_tire_blowout", pos, 2.0, 0.04, false)
	ModelLoaderHelper.play_sfx_3d(self, "truck_horn_alarm", pos, 1.0, 0.03, false)
	if old_s != int(state):
		state_changed.emit(old_s, int(state))
	spike_ambush_triggered.emit(by_peer_id, pos)


func get_deployed_escort_guards() -> Array[Node3D]:
	var valid: Array[Node3D] = []
	for g: Node3D in _deployed_escorts:
		if g != null and is_instance_valid(g):
			valid.append(g)
	return valid


func get_escort_guards() -> Array[Node3D]:
	return get_deployed_escort_guards()


func _deploy_convoy_escorts_authoritative(alert_peer_id: int = 1) -> void:
	if _escort_spawned_once:
		return
	_escort_spawned_once = true

	var target_parent: Node = (
		get_tree().current_scene
		if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null)
		else get_parent()
	)
	if target_parent == null:
		return

	var base_pos: Vector3 = global_position if is_inside_tree() else position
	var b: Basis = global_transform.basis if is_inside_tree() else transform.basis
	var right_dir := Vector3(b.x.x, 0.0, b.x.z).normalized()
	if right_dir.length_squared() < 0.0001:
		right_dir = Vector3.RIGHT
	var rear_dir := Vector3(b.z.x, 0.0, b.z.z).normalized()
	if rear_dir.length_squared() < 0.0001:
		rear_dir = Vector3.BACK

	var lat: float = maxf(escort_lateral_offset, 1.55)
	var count: int = maxi(escort_guard_count, 2)
	for idx: int in range(count):
		var side_sign: float = -1.0 if (idx % 2 == 0) else 1.0
		var tier_back: float = -0.55 + float(idx / 2) * 1.45
		var spawn_pos: Vector3 = base_pos + right_dir * (side_sign * lat) + rear_dir * tier_back
		spawn_pos.y = maxf(base_pos.y, 0.02)
		var escort_yaw: float = rotation.y + (side_sign * deg_to_rad(35.0))
		var escort_name: String = "%s_ConvoyEscort_%d" % [name, idx]

		var guard_node: Node3D = _spawn_convoy_escort_local(escort_name, spawn_pos, escort_yaw)
		if guard_node == null:
			continue

		if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
			_rpc_client_spawn_convoy_escort.rpc(guard_node.name, spawn_pos, escort_yaw)

		var ambush_noise_pt: Vector3 = base_pos + rear_dir * 2.8
		if guard_node.has_method("hear_noise"):
			guard_node.call("hear_noise", ambush_noise_pt, 20.0, "armored_truck_ambush", alert_peer_id)
		elif guard_node.has_method("receive_noise_event"):
			guard_node.call("receive_noise_event", ambush_noise_pt, 20.0, "armored_truck_ambush", alert_peer_id)

	convoy_escorts_deployed.emit(get_deployed_escort_guards(), base_pos)


func _spawn_convoy_escort_local(escort_name: String, spawn_pos: Vector3, yaw_rad: float) -> Node3D:
	var target_parent: Node = (
		get_tree().current_scene
		if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null)
		else get_parent()
	)
	if target_parent == null:
		return null
	var existing: Node = target_parent.get_node_or_null(escort_name)
	if existing is Node3D:
		if not _deployed_escorts.has(existing as Node3D):
			_deployed_escorts.append(existing as Node3D)
		return existing as Node3D

	if not ResourceLoader.exists(guard_scene_path):
		return null
	var guard_ps: PackedScene = load(guard_scene_path) as PackedScene
	if guard_ps == null:
		return null
	var guard_inst: Node3D = guard_ps.instantiate() as Node3D
	if guard_inst == null:
		return null
	guard_inst.name = escort_name
	target_parent.add_child(guard_inst)
	if guard_inst.is_inside_tree():
		guard_inst.global_position = spawn_pos
		guard_inst.global_rotation = Vector3(0.0, yaw_rad, 0.0)
	else:
		guard_inst.position = spawn_pos
		guard_inst.rotation = Vector3(0.0, yaw_rad, 0.0)
	_deployed_escorts.append(guard_inst)
	return guard_inst


@rpc("authority", "call_remote", "reliable")
func _rpc_client_spawn_convoy_escort(escort_name: String, spawn_pos: Vector3, yaw_rad: float) -> void:
	_spawn_convoy_escort_local(escort_name, spawn_pos, yaw_rad)


func take_weapon_hit(_hit_info: Dictionary) -> Dictionary:
	var pos: Vector3 = get_rear_vault_world_position()
	ModelLoaderHelper.play_sfx_3d(self, "armor_deflect", pos, -1.5, 0.06, false)
	return {"ok": false, "blocked_by_armor": true, "breached": is_breached}


func get_rear_vault_world_position() -> Vector3:
	if is_inside_tree():
		return to_global(Vector3(0.0, 1.35, 2.65))
	return position + Vector3(0.0, 1.35, 2.65)


func get_interaction_prompt(player: Node = null) -> String:
	if not is_immobilized and not is_breached:
		return "%s (Đang di chuyển — Rải Bàn Đinh Chặn Xe để làm nổ lốp!)" % display_name_vi

	if player != null and not is_player_at_rear_vault(player):
		return "%s (Vòng ra cửa két phía đuôi xe để khò cắt / lấy vàng)" % display_name_vi

	if is_breached:
		var items: Array[WorldItem3D] = get_spawned_items()
		if not items.is_empty():
			var aimed: WorldItem3D = null
			if player != null and player.has_method("_get_aim_origin") and player.has_method("_get_aim_direction"):
				aimed = find_aimed_contained_item(
					player.call("_get_aim_origin") as Vector3,
					player.call("_get_aim_direction") as Vector3
				)
			if aimed == null:
				aimed = items[0]
			return aimed.get_interaction_prompt()
		return "%s (Khoang Két Vàng Đã Phá Trống)" % display_name_vi

	var eq_id: String = ""
	if player != null and player.has_method("get_equipped_item_id"):
		eq_id = str(player.call("get_equipped_item_id"))
	if eq_id == "blowtorch":
		return "[Giữ LMB / E] Khò cắt khóa cửa sau %s (%d%% / %.1fs — Ồn 16m)" % [
			display_name_vi,
			roundi(blowtorch_progress * 100.0),
			blowtorch_breach_sec
		]
	return "%s (Cửa thép chống đạn — Phải cầm Đèn Khò giữ 2.8s ở đuôi xe để cắt mở)" % display_name_vi


func interact(player: Node = null) -> bool:
	if is_breached:
		if player == null or not is_player_at_rear_vault(player):
			if player != null and player.has_method("notify_message"):
				player.call("notify_message", "Phải đứng ở cửa két phía đuôi Xe Bọc Thép mới lấy được Thùng Vàng!")
			return false
		var items: Array[WorldItem3D] = get_spawned_items()
		if not items.is_empty():
			var target_item: WorldItem3D = null
			if player.has_method("_get_aim_origin") and player.has_method("_get_aim_direction"):
				target_item = find_aimed_contained_item(
					player.call("_get_aim_origin") as Vector3,
					player.call("_get_aim_direction") as Vector3
				)
			if target_item == null:
				target_item = items[0]
			if target_item != null:
				return target_item.interact(player)
		return false

	if not is_immobilized:
		ModelLoaderHelper.play_sfx_ui(self, "ui_click", -5.0)
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Xe Bọc Thép đang chạy — Hãy rải Bàn Đinh Chặn Xe (Spike Strip) làm nổ lốp trước!")
		return false

	if player != null and not is_player_at_rear_vault(player):
		ModelLoaderHelper.play_sfx_ui(self, "ui_click", -5.0)
		if player.has_method("notify_message"):
			player.call("notify_message", "Hãy vòng ra cửa két phía đuôi Xe Bọc Thép để dùng Đèn Khò cắt khóa!")
		return false

	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var eq_id: String = ""
	if player != null and player.has_method("get_equipped_item_id"):
		eq_id = str(player.call("get_equipped_item_id"))

	var is_live: bool = (
		player != null
		and ("_is_live_input_interaction" in player)
		and bool(player.get("_is_live_input_interaction"))
	)

	if eq_id == "blowtorch":
		if is_live:
			return try_blowtorch_from_player(player)
		var res_prog: Dictionary = apply_blowtorch_step(peer_id, 0.35)
		return bool(res_prog.get("ok", false))

	# Ballistic vault doors strictly require Blowtorch (zero $5 silent lockpick or crowbar bypass!)
	ModelLoaderHelper.play_sfx_3d(self, "armor_deflect", get_rear_vault_world_position(), -1.5, 0.05, false)
	if player != null and player.has_method("notify_message"):
		player.call(
			"notify_message",
			"Cửa két thép chống đạn khóa cứng — Phải mua và cầm Đèn Khò (giữ 2.8s) để cắt mở!"
		)
	return false


func try_blowtorch_from_player(player: Node) -> bool:
	if is_breached:
		return true
	if not is_immobilized:
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Phải dùng Bàn Đinh chặn đứng Xe Bọc Thép trước khi khò cắt cửa két!")
		return false
	if player != null and not is_player_at_rear_vault(player):
		if player.has_method("notify_message"):
			player.call("notify_message", "Hãy vòng ra cửa két phía đuôi Xe Bọc Thép để khò cắt khóa!")
		return false

	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var is_live: bool = (
		player != null
		and ("_is_live_input_interaction" in player)
		and bool(player.get("_is_live_input_interaction"))
	)

	var step_dt: float = 0.10
	if is_live:
		var now_usec: int = Time.get_ticks_usec()
		if _last_live_blowtorch_usec <= 0:
			step_dt = 0.05
		else:
			var elapsed_sec: float = float(now_usec - _last_live_blowtorch_usec) / 1000000.0
			if elapsed_sec > 0.35:
				step_dt = 0.05
			else:
				step_dt = clampf(elapsed_sec, 0.0, 0.15)
		_last_live_blowtorch_usec = now_usec
		if step_dt <= 0.0005:
			return false

	var res: Dictionary = apply_blowtorch_step(peer_id, step_dt)
	return bool(res.get("ok", false))


func apply_blowtorch_step(peer_id: int, delta: float) -> Dictionary:
	if is_breached:
		return {"ok": true, "progress": 1.0, "is_breached": true, "breached": true}
	if not is_immobilized or delta <= 0.0:
		return {"ok": false, "progress": blowtorch_progress, "is_breached": false, "breached": false}

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_blowtorch_step.rpc_id(1, peer_id, clampf(delta, 0.0, 0.15))
		var pred: float = clampf(blowtorch_progress + delta / maxf(blowtorch_breach_sec, 0.2), 0.0, 1.0)
		_spawn_blowtorch_spark_fx()
		return {"ok": true, "progress": pred, "is_breached": pred >= 0.9999, "breached": pred >= 0.9999}

	var req_sec: float = maxf(blowtorch_breach_sec, 0.2)
	blowtorch_elapsed_sec = clampf(blowtorch_elapsed_sec + delta, 0.0, req_sec)
	blowtorch_progress = clampf(blowtorch_elapsed_sec / req_sec, 0.0, 1.0)

	var pos: Vector3 = get_rear_vault_world_position()
	if _torch_noise_cooldown <= 0.0:
		_torch_noise_cooldown = 0.36
		var torch_sfx: String = (
			"blowtorch_hiss"
			if ResourceLoader.exists("res://assets/audio/sfx/blowtorch_hiss.wav") or FileAccess.file_exists("res://assets/audio/sfx/blowtorch_hiss.wav")
			else "blowtorch_loop"
		)
		ModelLoaderHelper.play_sfx_3d(self, torch_sfx, pos, 0.5, 0.05, true)
		ModelLoaderHelper.emit_world_noise(self, pos, blowtorch_noise_radius, "armored_truck_blowtorch", peer_id)
	_spawn_blowtorch_spark_fx()
	blowtorch_progressed.emit(blowtorch_progress, peer_id)

	if blowtorch_progress >= 0.9999:
		breach_rear_vault(peer_id, "blowtorch")
	elif ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_vault_state.rpc(is_breached, blowtorch_elapsed_sec, blowtorch_progress, peer_id, "torch")

	return {
		"ok": true,
		"progress": blowtorch_progress,
		"elapsed_sec": blowtorch_elapsed_sec,
		"is_breached": is_breached,
		"breached": is_breached,
	}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_blowtorch_step(requester_peer_id: int, requested_delta: float) -> void:
	if not ModelLoaderHelper.is_host_authority(self) or not is_immobilized or is_breached:
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
	if ply == null or not is_player_at_rear_vault(ply):
		return
	if ply.has_method("get_equipped_item_id") and str(ply.call("get_equipped_item_id")) != "blowtorch":
		return
	# Server-side wall-clock anti-spam gate against flooded Client RPC packets
	var now_usec: int = Time.get_ticks_usec()
	var prev_usec: int = int(_host_rpc_blowtorch_usec_by_peer.get(pid, 0))
	var allowed_dt: float = 0.05
	if prev_usec > 0:
		var elapsed: float = float(now_usec - prev_usec) / 1000000.0
		allowed_dt = 0.05 if elapsed > 0.35 else clampf(elapsed, 0.0, 0.15)
	_host_rpc_blowtorch_usec_by_peer[pid] = now_usec
	var eff_dt: float = minf(clampf(requested_delta, 0.0, 0.15), allowed_dt)
	if eff_dt > 0.0005:
		apply_blowtorch_step(pid, eff_dt)


func breach_rear_vault(peer_id: int = 1, method: String = "blowtorch") -> bool:
	if is_breached:
		return true
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		return false

	var old_s: int = int(state)
	is_immobilized = true
	is_breached = true
	is_unlocked = true
	is_open = true
	state = State.BREACHED
	breach_method = method
	blowtorch_elapsed_sec = maxf(blowtorch_breach_sec, 0.2)
	blowtorch_progress = 1.0

	if not _breach_recorded_once:
		_breach_recorded_once = true
		ModelLoaderHelper.record_armored_truck_breached(self, 1)

	var pos: Vector3 = get_rear_vault_world_position()
	ModelLoaderHelper.play_sfx_3d(self, "safe_clunk_open", pos, 1.5, 0.03, true)
	ModelLoaderHelper.emit_world_noise(self, pos, blowtorch_noise_radius, "armored_truck_breach", peer_id)
	_apply_vault_visual_state(true)

	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	if ply != null and ply.has_method("notify_message"):
		ply.call("notify_message", "ĐÃ PHÁ CỬA KÉT XE BỌC THÉP! Lộ diện 2 Thùng Vàng Thỏi ($540 x 2)!")

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_vault_state.rpc(true, blowtorch_elapsed_sec, 1.0, peer_id, method)

	if old_s != int(state):
		state_changed.emit(old_s, int(state))
	rear_vault_breached.emit(peer_id, method)
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_vault_state(
	breached_now: bool,
	torch_sec: float,
	torch_prog: float,
	peer_id: int,
	event_tag: String
) -> void:
	var newly_breached: bool = (not is_breached) and breached_now
	blowtorch_elapsed_sec = torch_sec
	blowtorch_progress = torch_prog
	if breached_now:
		var old_s: int = int(state)
		is_immobilized = true
		is_breached = true
		is_unlocked = true
		is_open = true
		state = State.BREACHED
		breach_method = event_tag
		_apply_vault_visual_state(true)
		if newly_breached:
			ModelLoaderHelper.play_sfx_3d(self, "safe_clunk_open", get_rear_vault_world_position(), 1.2, 0.03, false)
			if old_s != int(state):
				state_changed.emit(old_s, int(state))
			rear_vault_breached.emit(peer_id, event_tag)
	elif event_tag == "torch":
		_spawn_blowtorch_spark_fx()
		blowtorch_progressed.emit(blowtorch_progress, peer_id)


func get_spawned_items() -> Array[WorldItem3D]:
	var valid: Array[WorldItem3D] = []
	for item: WorldItem3D in _spawned_items:
		if item != null and is_instance_valid(item) and not item.is_sold_or_consumed and not item.is_being_carried:
			if item.detached_from_container or item.get_parent() != loot_anchor:
				continue
			valid.append(item)
	return valid


func find_aimed_contained_item(ray_origin: Vector3, ray_dir: Vector3, max_perp_dist: float = 0.65) -> WorldItem3D:
	if not is_breached:
		return null
	if is_inside_tree() and to_local(ray_origin).z < REAR_VAULT_MIN_LOCAL_Z - 0.10:
		return null
	var items: Array[WorldItem3D] = get_spawned_items()
	if items.is_empty():
		return null
	var norm_dir: Vector3 = ray_dir.normalized()
	if norm_dir.length_squared() < 0.0001:
		return items[0]
	var best_item: WorldItem3D = null
	var best_perp: float = max_perp_dist
	for wi: WorldItem3D in items:
		if not wi.is_inside_tree():
			continue
		var item_pos: Vector3 = wi.global_position + Vector3(0.0, 0.16, 0.0)
		var to_item: Vector3 = item_pos - ray_origin
		var along: float = to_item.dot(norm_dir)
		if along < -0.15 or along > 4.2:
			continue
		var closest_pt: Vector3 = ray_origin + norm_dir * clampf(along, 0.0, 4.2)
		var perp_dist: float = item_pos.distance_to(closest_pt)
		if perp_dist <= best_perp:
			best_perp = perp_dist
			best_item = wi
	return best_item


func _spawn_vault_loot_if_needed() -> void:
	if loot_anchor == null or not _spawned_items.is_empty():
		return
	var ids_to_spawn: PackedStringArray = vault_loot_ids
	if ids_to_spawn.is_empty():
		ids_to_spawn = PackedStringArray(["bullion_crate", "bullion_crate"])

	var world_item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var offsets: Array[Vector3] = [
		Vector3(-0.44, 0.0, 0.0),
		Vector3(0.44, 0.0, 0.0),
		Vector3(0.0, 0.36, -0.34),
	]
	for i: int in range(ids_to_spawn.size()):
		var iid: String = String(ids_to_spawn[i]).strip_edges()
		if iid.is_empty():
			continue
		var wi: WorldItem3D = (world_item_ps.instantiate() as WorldItem3D) if world_item_ps != null else WorldItem3D.new()
		wi.name = "VaultBullion_%d_%s" % [i, iid]
		wi.item_id = iid
		wi.position = offsets[i % offsets.size()]
		loot_anchor.add_child(wi)
		wi.setup_from_id(iid, false)
		wi.freeze = true
		wi.visible = is_breached
		_spawned_items.append(wi)


func _apply_vault_visual_state(animate: bool) -> void:
	if _door_tween != null and _door_tween.is_valid():
		_door_tween.kill()

	var left_target_y: float = deg_to_rad(-108.0 if is_breached else 0.0)
	var right_target_y: float = deg_to_rad(108.0 if is_breached else 0.0)
	if animate and is_inside_tree() and (_vault_door_left != null or _vault_door_right != null):
		_door_tween = create_tween().set_parallel(true)
		if _vault_door_left != null:
			_door_tween.tween_property(_vault_door_left, "rotation:y", left_target_y, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if _vault_door_right != null:
			_door_tween.tween_property(_vault_door_right, "rotation:y", right_target_y, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		if _vault_door_left != null:
			_vault_door_left.rotation.y = left_target_y
		if _vault_door_right != null:
			_vault_door_right.rotation.y = right_target_y

	for item: WorldItem3D in _spawned_items:
		if item == null or not is_instance_valid(item) or item.is_sold_or_consumed or item.is_being_carried:
			continue
		if item.detached_from_container or item.get_parent() != loot_anchor:
			continue
		item.visible = is_breached
		item.freeze = true
		item._pickup_locked = not is_breached
		if is_breached:
			item.collision_layer = LAYER_CARRYABLE_HEAVY if item.is_heavy_two_handed else LAYER_LOOT_LIGHT
			item.collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
		else:
			item.collision_layer = 0
			item.collision_mask = 0


func _spawn_blowtorch_spark_fx() -> void:
	if not is_inside_tree():
		return
	var spark := _VaultTorchSparkBurst3D.new()
	spark.top_level = true
	add_child(spark)
	spark.global_position = get_rear_vault_world_position() + Vector3(0.0, 0.05, 0.12)


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(2.26, 1.40, 5.66)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, 0.70, -0.06)
		add_child(collision_shape)
	else:
		if collision_shape.shape is BoxShape3D:
			(collision_shape.shape as BoxShape3D).size = Vector3(2.26, 1.40, 5.66)
		collision_shape.position = Vector3(0.0, 0.70, -0.06)

	if roof_collision_shape == null:
		roof_collision_shape = get_node_or_null("RoofCollision") as CollisionShape3D
	if roof_collision_shape == null:
		roof_collision_shape = CollisionShape3D.new()
		roof_collision_shape.name = "RoofCollision"
		var roof_box := BoxShape3D.new()
		roof_box.size = Vector3(2.24, 1.30, 4.24)
		roof_collision_shape.shape = roof_box
		roof_collision_shape.position = Vector3(0.0, 2.05, 0.52)
		add_child(roof_collision_shape)
	else:
		if roof_collision_shape.shape is BoxShape3D:
			(roof_collision_shape.shape as BoxShape3D).size = Vector3(2.24, 1.30, 4.24)
		roof_collision_shape.position = Vector3(0.0, 2.05, 0.52)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if loot_anchor == null:
		loot_anchor = Node3D.new()
		loot_anchor.name = "LootAnchor"
		add_child(loot_anchor)
	loot_anchor.position = Vector3(0.0, 0.74, 1.92)

	if visual_root.get_child_count() == 0:
		var glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/armored_truck.glb"
		])
		if glb != null:
			glb.name = "ArmoredTruckGLB"
			visual_root.add_child(glb)
		else:
			_build_procedural_fallback()

	_vault_door_left = visual_root.find_child("VaultDoorLeft", true, false) as Node3D
	_vault_door_right = visual_root.find_child("VaultDoorRight", true, false) as Node3D
	_wheel_nodes.clear()
	_front_wheel_nodes.clear()
	_rear_wheel_nodes.clear()
	for w_name: String in ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]:
		var wn: Node3D = visual_root.find_child(w_name, true, false) as Node3D
		if wn != null:
			_wheel_nodes.append(wn)
			if not _wheel_rest_basis.has(wn.get_instance_id()):
				_wheel_rest_basis[wn.get_instance_id()] = wn.transform.basis.orthonormalized()
			if w_name in ["WheelFL", "WheelFR"]:
				_front_wheel_nodes.append(wn)
			else:
				_rear_wheel_nodes.append(wn)

	if _brake_mat == null:
		_brake_mat = StandardMaterial3D.new()
		_brake_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_brake_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_brake_mat.albedo_color = Color(0.42, 0.06, 0.06, 0.52)
	for side_b: int in [-1, 1]:
		var b_nm: String = "TruckBrakeGlowL" if side_b < 0 else "TruckBrakeGlowR"
		if visual_root.get_node_or_null(b_nm) == null:
			var bmi := MeshInstance3D.new()
			bmi.name = b_nm
			var bbx := BoxMesh.new()
			bbx.size = Vector3(0.16, 0.22, 0.03)
			bmi.mesh = bbx
			bmi.position = Vector3(float(side_b) * 1.04, 1.01, 2.645)
			bmi.material_override = _brake_mat
			visual_root.add_child(bmi)

	# Aligned Forward Twin Headlight Beams (matching armored_truck.glb (±0.80, 1.06, -2.65) headlamps!)
	_headlight_left_spot = visual_root.get_node_or_null("TruckHeadlightLeftSpot") as SpotLight3D
	if _headlight_left_spot == null:
		_headlight_left_spot = SpotLight3D.new()
		_headlight_left_spot.name = "TruckHeadlightLeftSpot"
		_headlight_left_spot.position = Vector3(-0.80, 1.06, -2.68)
		_headlight_left_spot.rotation.x = deg_to_rad(-8.0)
		_headlight_left_spot.light_color = Color(0.98, 0.94, 0.84, 1.0)
		_headlight_left_spot.light_energy = 1.52
		_headlight_left_spot.light_specular = 0.36
		_headlight_left_spot.spot_range = 15.0
		_headlight_left_spot.spot_angle = 32.0
		_headlight_left_spot.spot_attenuation = 1.25
		_headlight_left_spot.shadow_enabled = false
		visual_root.add_child(_headlight_left_spot)

	_headlight_right_spot = visual_root.get_node_or_null("TruckHeadlightRightSpot") as SpotLight3D
	if _headlight_right_spot == null:
		_headlight_right_spot = SpotLight3D.new()
		_headlight_right_spot.name = "TruckHeadlightRightSpot"
		_headlight_right_spot.position = Vector3(0.80, 1.06, -2.68)
		_headlight_right_spot.rotation.x = deg_to_rad(-8.0)
		_headlight_right_spot.light_color = Color(0.98, 0.94, 0.84, 1.0)
		_headlight_right_spot.light_energy = 1.52
		_headlight_right_spot.light_specular = 0.36
		_headlight_right_spot.spot_range = 15.0
		_headlight_right_spot.spot_angle = 32.0
		_headlight_right_spot.spot_attenuation = 1.25
		_headlight_right_spot.shadow_enabled = false
		visual_root.add_child(_headlight_right_spot)

	# Warm Amber Armored Crew-Cab Interior Glow (strictly inside y=0.66..2.46m cab -> 0 roof clipping!)
	_cab_warm_light = visual_root.get_node_or_null("CabInteriorWarmOmni") as OmniLight3D
	if _cab_warm_light == null:
		_cab_warm_light = OmniLight3D.new()
		_cab_warm_light.name = "CabInteriorWarmOmni"
		_cab_warm_light.position = Vector3(0.0, 1.74, -1.00)
		_cab_warm_light.light_color = Color(1.0, 0.72, 0.34, 1.0)
		_cab_warm_light.light_energy = 0.46
		_cab_warm_light.light_specular = 0.14
		_cab_warm_light.omni_range = 1.85
		_cab_warm_light.omni_attenuation = 1.45
		_cab_warm_light.shadow_enabled = false
		visual_root.add_child(_cab_warm_light)

	if visual_root.get_node_or_null("CabDashClusterMesh") == null:
		var dash_mi := MeshInstance3D.new()
		dash_mi.name = "CabDashClusterMesh"
		var dash_box := BoxMesh.new()
		dash_box.size = Vector3(0.38, 0.11, 0.024)
		dash_mi.mesh = dash_box
		dash_mi.position = Vector3(0.0, 1.56, -1.36)
		dash_mi.rotation.x = deg_to_rad(-24.0)
		var dash_mat := StandardMaterial3D.new()
		dash_mat.albedo_color = Color(0.22, 0.15, 0.08, 1.0)
		dash_mat.roughness = 0.85
		dash_mat.emission_enabled = true
		dash_mat.emission = Color(0.95, 0.62, 0.20, 1.0)
		dash_mat.emission_energy_multiplier = 0.68
		dash_mi.material_override = dash_mat
		visual_root.add_child(dash_mi)

	# Smooth Rear-Axle Braking Tire-Scrub Dust Puffs
	_braking_dust_root = visual_root.get_node_or_null("TruckBrakingDustRoot") as Node3D
	if _braking_dust_root == null:
		_braking_dust_root = Node3D.new()
		_braking_dust_root.name = "TruckBrakingDustRoot"
		_braking_dust_root.visible = false
		visual_root.add_child(_braking_dust_root)
		_braking_dust_puffs.clear()
		_braking_dust_mat = StandardMaterial3D.new()
		_braking_dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_braking_dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_braking_dust_mat.albedo_color = Color(0.56, 0.60, 0.66, 0.0)
		var dust_sph := SphereMesh.new()
		dust_sph.radius = 0.16
		dust_sph.height = 0.28
		dust_sph.radial_segments = 8
		dust_sph.rings = 4
		for bd_i: int in range(4):
			var bd_mi := MeshInstance3D.new()
			bd_mi.name = "TruckBrakeDustPuff_%d" % bd_i
			bd_mi.mesh = dust_sph
			bd_mi.material_override = _braking_dust_mat
			_braking_dust_root.add_child(bd_mi)
			_braking_dust_puffs.append(bd_mi)

	_tire_smoke_root = visual_root.get_node_or_null("TireBlowoutSmokeRoot") as Node3D
	if _tire_smoke_root == null:
		_tire_smoke_root = Node3D.new()
		_tire_smoke_root.name = "TireBlowoutSmokeRoot"
		_tire_smoke_root.visible = is_immobilized
		visual_root.add_child(_tire_smoke_root)
		_tire_smoke_puffs.clear()
		var smoke_mat := StandardMaterial3D.new()
		smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smoke_mat.albedo_color = Color(0.24, 0.25, 0.28, 0.44)
		var smoke_mesh := SphereMesh.new()
		smoke_mesh.radius = 0.20
		smoke_mesh.height = 0.36
		smoke_mesh.radial_segments = 8
		smoke_mesh.rings = 4
		for p_idx: int in range(6):
			var puff_mi := MeshInstance3D.new()
			puff_mi.name = "BlowoutSmokePuff_%d" % p_idx
			puff_mi.mesh = smoke_mesh
			puff_mi.material_override = smoke_mat
			_tire_smoke_root.add_child(puff_mi)
			_tire_smoke_puffs.append(puff_mi)
		_animate_tire_blowout_smoke(0.01)

	if _convoy_beacon_mat == null:
		_convoy_beacon_mat = StandardMaterial3D.new()
		_convoy_beacon_mat.albedo_color = Color(0.42, 0.26, 0.08, 1.0)
		_convoy_beacon_mat.roughness = 0.26
		_convoy_beacon_mat.emission_enabled = true
		_convoy_beacon_mat.emission = Color(1.0, 0.66, 0.14, 1.0)
		_convoy_beacon_mat.emission_energy_multiplier = 0.14
	var glb_beacon: MeshInstance3D = visual_root.find_child("RoofBeacon", true, false) as MeshInstance3D
	if glb_beacon != null and glb_beacon.mesh != null:
		for sb_idx: int in range(glb_beacon.mesh.get_surface_count()):
			var sb_mat: BaseMaterial3D = glb_beacon.mesh.surface_get_material(sb_idx) as BaseMaterial3D
			if sb_mat != null and (sb_mat.emission_enabled or sb_mat.albedo_color.r > 0.65):
				glb_beacon.set_surface_override_material(sb_idx, _convoy_beacon_mat)

	_beacon_light = visual_root.get_node_or_null("ConvoyBeaconLight") as OmniLight3D
	if _beacon_light == null:
		_beacon_light = get_node_or_null("ConvoyBeaconLight") as OmniLight3D
	if _beacon_light == null:
		_beacon_light = OmniLight3D.new()
		_beacon_light.name = "ConvoyBeaconLight"
		_beacon_light.position = Vector3(0.0, 2.74, -0.96)
		_beacon_light.light_color = Color(1.0, 0.66, 0.16, 1.0)
		_beacon_light.light_energy = 0.0
		_beacon_light.light_specular = 0.26
		_beacon_light.omni_range = 6.5
		_beacon_light.shadow_enabled = false
		_beacon_light.visible = false
		visual_root.add_child(_beacon_light)

	for spot_t: SpotLight3D in [_headlight_left_spot, _headlight_right_spot]:
		if spot_t != null:
			spot_t.distance_fade_enabled = true
			spot_t.distance_fade_begin = 32.0
			spot_t.distance_fade_length = 12.0
	if _cab_warm_light != null:
		_cab_warm_light.distance_fade_enabled = true
		_cab_warm_light.distance_fade_begin = 20.0
		_cab_warm_light.distance_fade_length = 8.0
	if _beacon_light != null:
		_beacon_light.distance_fade_enabled = true
		_beacon_light.distance_fade_begin = 30.0
		_beacon_light.distance_fade_length = 10.0


func _build_procedural_fallback() -> void:
	var navy_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.14, 0.18, 0.26), 0.55, 0.42)
	var steel_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.28, 0.31, 0.36), 0.75, 0.34)
	var gold_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.95, 0.76, 0.18), 0.80, 0.25)

	var cab := MeshInstance3D.new()
	cab.name = "TruckChassis"
	var cm := BoxMesh.new()
	cm.size = Vector3(2.16, 1.85, 2.20)
	cab.mesh = cm
	cab.position = Vector3(0.0, 1.35, -1.45)
	cab.material_override = navy_mat
	visual_root.add_child(cab)

	var floor_p := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(2.16, 0.22, 5.20)
	floor_p.mesh = fm
	floor_p.position = Vector3(0.0, 0.62, 0.0)
	floor_p.material_override = steel_mat
	visual_root.add_child(floor_p)

	for side_i: int in [-1, 1]:
		var wall := MeshInstance3D.new()
		var wm := BoxMesh.new()
		wm.size = Vector3(0.14, 1.80, 2.95)
		wall.mesh = wm
		wall.position = Vector3(float(side_i) * 1.02, 1.56, 1.12)
		wall.material_override = navy_mat
		visual_root.add_child(wall)

		var stripe := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.04, 0.16, 2.90)
		stripe.mesh = sm
		stripe.position = Vector3(float(side_i) * 1.10, 1.50, 1.12)
		stripe.material_override = gold_mat
		visual_root.add_child(stripe)

		var door_piv := Node3D.new()
		door_piv.name = "VaultDoorLeft" if side_i < 0 else "VaultDoorRight"
		door_piv.position = Vector3(float(side_i) * 0.96, 1.56, 2.60)
		var door_mi := MeshInstance3D.new()
		var dm := BoxMesh.new()
		dm.size = Vector3(0.94, 1.72, 0.08)
		door_mi.mesh = dm
		door_mi.position = Vector3(float(-side_i) * 0.47, 0.0, 0.0)
		door_mi.material_override = steel_mat
		door_piv.add_child(door_mi)
		visual_root.add_child(door_piv)


func _spawn_tire_rim_spark_burst() -> void:
	if not is_inside_tree():
		return
	for side_s: float in [-1.05, 1.05]:
		var spark := _VaultTorchSparkBurst3D.new()
		spark.rim_orange = true
		spark.top_level = true
		add_child(spark)
		spark.global_position = to_global(Vector3(side_s, 0.28, -1.58))


class _VaultTorchSparkBurst3D extends Node3D:
	var rim_orange: bool = false
	var _elapsed: float = 0.0
	var _sparks: Array[MeshInstance3D] = []
	var _vels: Array[Vector3] = []

	func _ready() -> void:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.72, 0.22, 0.98) if rim_orange else Color(0.45, 0.88, 1.0, 0.96)
		var bm := BoxMesh.new()
		bm.size = Vector3(0.032, 0.032, 0.032)
		for dir_v: Vector3 in [
			Vector3(0.7, 1.2, 0.9),
			Vector3(-0.7, 1.3, 0.8),
			Vector3(0.3, 1.6, 0.7),
			Vector3(-0.4, 0.9, 1.0),
		]:
			var mi := MeshInstance3D.new()
			mi.mesh = bm
			mi.material_override = mat
			add_child(mi)
			_sparks.append(mi)
			_vels.append(dir_v * 1.7)

	func _process(delta: float) -> void:
		_elapsed += delta
		var fade: float = clampf(1.0 - (_elapsed / 0.24), 0.1, 1.0)
		for i: int in range(_sparks.size()):
			_vels[i].y -= 7.5 * delta
			_sparks[i].position += _vels[i] * delta
			_sparks[i].scale = Vector3.ONE * fade
		if _elapsed >= 0.24:
			queue_free()
