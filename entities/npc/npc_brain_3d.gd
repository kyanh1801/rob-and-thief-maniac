class_name NPCBrain3D
extends CharacterBody3D

enum NPCRole {
	CIVILIAN = 0,
	GUARD = 1,
	POLICE = 2,
	SWAT = 3,
}

enum State {
	SLEEPING = 0,
	IDLE_PATROL = 1,
	ALERT_PATROL = 2,
	INVESTIGATING = 3,
	CALLING_POLICE_5S = 4,
	COMBAT_CHASE = 5,
	KNOCKED_OUT = 6,
	ZIP_TIED = 7,
	ELIMINATED = 8,
}

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_PLAYER_BODY: int = 1 << 2
const LAYER_NPC_HITBOX: int = 1 << 3
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_VEHICLE_BODY: int = 1 << 6
const LAYER_ZONE_TRIGGER: int = 1 << 7

const MASK_VISION_AND_COVER: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY

const NPC_BATON_GLB_PATH: String = "res://assets/models/weapons/npc_baton.glb"
const NPC_TASER_GLB_PATH: String = "res://assets/models/weapons/npc_taser.glb"
const NPC_SWAT_RIFLE_GLB_PATH: String = "res://assets/models/weapons/npc_swat_rifle.glb"
const NPC_FLASHLIGHT_GLB_PATH: String = "res://assets/models/weapons/npc_flashlight.glb"

const WALL_SOUND_OCCLUSION_FACTOR: float = 0.45
const HOURLY_ROUTINE_DURATION_SECONDS: float = 20.0
const HOURLY_ROUTINE_WALK_SPEED: float = 1.45
const HOURLY_ROUTINE_WALK_DISTANCE: float = 3.5

signal state_changed(old_state: int, new_state: int)
signal woke_up_from_noise(noise_pos: Vector3, source_type: String)
signal police_call_started(caller: NPCBrain3D, is_lethal: bool, target_body: NPCBrain3D)
signal police_call_canceled(caller: NPCBrain3D)
signal police_call_completed(caller: NPCBrain3D, wanted_stars: int, is_lethal: bool, target_body: NPCBrain3D)
signal npc_knocked_out(npc: NPCBrain3D, duration: float)
signal npc_zip_tied(npc: NPCBrain3D)
signal npc_eliminated(npc: NPCBrain3D, weapon_id: String)
signal handcuff_windup_started(officer: NPCBrain3D, player: Node3D)
signal handcuff_windup_canceled(officer: NPCBrain3D)
signal player_handcuffed(officer: NPCBrain3D, player: Node3D)
signal open_door_investigated(npc: NPCBrain3D, door: Node3D)
signal decoy_lure_investigated(npc: NPCBrain3D, lure_pos: Vector3)
signal clutter_noise_investigated(npc: NPCBrain3D, clutter_pos: Vector3, source_type: String)
signal missing_vip_loot_noticed(npc: NPCBrain3D, item_id: String, pedestal_pos: Vector3)
signal hourly_routine_started(npc: NPCBrain3D, hour: int, target_pos: Vector3)
signal hourly_routine_completed(npc: NPCBrain3D, hour: int)
signal vehicle_impact_received(npc: NPCBrain3D, impulse: Vector3, damage: float, by_peer_id: int)
signal combat_stagger_applied(npc: NPCBrain3D, duration: float, slow_ratio: float, call_pushback: float)
signal shove_impact_received(npc: NPCBrain3D, shove_dir: Vector3, attacker_peer_id: int, from_behind: bool)
signal pickpocket_completed(npc: NPCBrain3D, peer_id: int, reward: Dictionary)
signal pickpocket_failed(npc: NPCBrain3D, peer_id: int, reason: String)
signal drone_spotted(npc: NPCBrain3D, drone_pos: Vector3)
signal drone_sonic_chirp_heard(npc: NPCBrain3D, chirp_pos: Vector3)
signal flee_door_opened(npc: NPCBrain3D, door: Node3D)

@export var role: NPCRole = NPCRole.CIVILIAN
@export var npc_display_name_vi: String = "Dân Thường"
@export var model_glb_path: String = "res://assets/models/characters/npc_civilian.glb"
@export var max_hp: float = 100.0
@export var max_ko_hp: float = 100.0
@export var immune_to_cheap_melee_ko: bool = false
@export var has_riot_helmet: bool = false
@export var ko_duration_seconds: float = 60.0
@export var call_duration_seconds: float = 5.0
@export var vision_range: float = 8.0
@export var vision_fov_deg: float = 68.0
@export var instant_spot_enabled: bool = false
@export var pursuit_give_up_seconds: float = 6.5
@export var guard_leash_distance: float = 26.0
@export var hearing_sensitivity: float = 1.0
@export var noise_wake_threshold: float = 0.5
@export var patrol_speed: float = 2.4
@export var panic_run_speed: float = 3.40
@export var chase_speed: float = 4.65
@export var arrest_range: float = 1.65
@export var handcuff_windup_duration: float = 1.8
@export var swat_aim_delay_duration: float = 0.45
@export var patrol_waypoints: PackedVector3Array = PackedVector3Array()
@export var patrol_waypoint_nodes: Array[NodePath] = []
@export var is_station_officer: bool = false

var state: State = State.SLEEPING
var hp: float = 100.0
var ko_hp: float = 100.0
var ko_recovery_timer: float = 0.0
var call_timer: float = 0.0

## Strict One-Time Anti-Infinite-Loop Report Flags
var incident_reported_once: bool = false
var self_wakeup_reported_once: bool = false
var intruder_reported_once: bool = false
var was_reported_as_corpse: bool = false

## Sleep / Carry / Cover / Gas Flags
var has_woken_permanently: bool = false
var is_zip_tied: bool = false
var is_hidden_in_cover: bool = false
var is_being_carried: bool = false
var is_heavy_carryable: bool = false
var dispatched_by_spawner: bool = false
var was_gassed_silently: bool = false
var weight_class: String = "HEAVY_TWO_HAND"

## Active Police Call Tracking
var pending_report_target: NPCBrain3D = null
var pending_report_lethal: bool = false
var pending_report_self_wakeup: bool = false
var pending_report_intruder: bool = false

## Handcuff 1.8s Windup & SWAT Aim Delay
var is_handcuffing: bool = false
var handcuff_windup_timer: float = 0.0
var handcuff_target_player: Node3D = null
var swat_aim_timer: float = 0.45
var _had_swat_los: bool = false

## Combat, Suspicion, Pursuit Give-Up, Hearing & Navigation State
var suspicion_level: float = 0.0
var lost_los_timer: float = 0.0
var current_target_player: Node3D = null
var last_known_threat_pos: Vector3 = Vector3.ZERO
var has_threat_pos: bool = false
var investigation_target: Vector3 = Vector3.ZERO
var investigate_timer: float = 0.0
var last_lure_investigated_pos: Vector3 = Vector3.INF
var _active_decoy_lure: bool = false
var _decoy_arrival_yaw: float = 0.0
var _has_decoy_arrival_yaw: bool = false
var _active_smoke_alarm_alert: bool = false
var _active_clutter_alert: bool = false
var last_clutter_investigated_pos: Vector3 = Vector3.INF
var _active_missing_loot_check: bool = false
var _memorized_vip_loot: Array[Dictionary] = []
var _vip_loot_memorized_once: bool = false
var last_missing_loot_spot: Vector3 = Vector3.INF
var _was_ever_knocked_out: bool = false
var _is_in_hourly_routine: bool = false
var _hourly_routine_hour: int = -1
var _hourly_routine_timer: float = 0.0
var _routine_bed_pos: Vector3 = Vector3.ZERO
var _routine_bed_yaw: float = 0.0
var _routine_kitchen_pos: Vector3 = Vector3.ZERO
var _routine_light_switch: Node3D = null
var _routine_power_cut: bool = false
var _investigating_open_door: Node3D = null
var _last_ragdoll_impulse: Vector3 = Vector3.ZERO
var _ragdoll_settle_tween: Tween = null
var _hit_stagger_timer: float = 0.0
var _hit_stagger_vel: Vector3 = Vector3.ZERO
var _combat_stagger_timer: float = 0.0
var _combat_stagger_duration: float = 0.0
var _combat_stagger_slow_ratio: float = 0.0
var _stumble_lean_dir_local: Vector2 = Vector2.ZERO
var _last_call_interrupt_msec: int = -9999
var _last_call_interrupt_requested: float = 0.0
var _last_stagger_kb_msec: int = -9999
var _swat_shove_dr_timer: float = 0.0
var _call_fumble_flash_timer: float = 0.0
var has_been_pickpocketed: bool = false
var last_pickpocket_loot: Dictionary = {}
var doors_opened_while_fleeing: int = 0
var _shout_banner_timer: float = 0.0
var _shout_banner_text: String = ""
var _drone_spot_cooldown: float = 0.0
var _ko_stars_root: Node3D = null
var _ko_stars_phase: float = 0.0
var _ragdoll_wall_bounced: bool = false
var _dropped_weapon_spawned: bool = false
var _dropped_weapon_prop: RigidBody3D = null
var _dropped_flashlight_prop: RigidBody3D = null
var _vehicle_impact_cooldown: float = 0.0
var attack_cooldown_timer: float = 0.0
var vision_scan_timer: float = 0.0
var ping_highlight_timer: float = 0.0
var is_ping_highlighted: bool = false
var last_effective_noise_radius: float = 0.0
var last_noise_was_wall_occluded: bool = false
var carrier_node: Node3D = null

var head_hitbox: NPCHitbox3D = null
var body_hitbox: NPCHitbox3D = null
var body_collider: CollisionShape3D = null
var nav_agent: NavigationAgent3D = null
var visual_root: Node3D = null
var ziptie_visual: MeshInstance3D = null
var call_billboard_root: Node3D = null
var call_label_3d: Label3D = null
var call_bar_fill_pivot: Node3D = null
var suspicion_billboard_root: Node3D = null
var suspicion_qmark_label: Label3D = null
var suspicion_bar_fill_pivot: Node3D = null
var suspicion_bar_fill_mat: StandardMaterial3D = null
var sleep_indicator_label: Label3D = null
var _sleep_z_small_1: Label3D = null
var _sleep_z_small_2: Label3D = null
var _sleep_bob_time: float = 0.0

## Rig Limb Nodes, Visible Held Weapons, Flashlight SpotLight3D & SWAT Laser Sight
var _head_node: Node3D = null
var _torso_node: Node3D = null
var _left_arm_node: Node3D = null
var _right_arm_node: Node3D = null
var _left_leg_node: Node3D = null
var _right_leg_node: Node3D = null
var weapon_grip_socket: Node3D = null
var weapon_muzzle_marker: Marker3D = null
var _held_baton_visual: Node3D = null
var _held_taser_visual: Node3D = null
var _held_rifle_visual: Node3D = null
var flashlight_socket: Node3D = null
var flashlight_spotlight: SpotLight3D = null
var laser_sight_beam: MeshInstance3D = null

var _walk_cycle_phase: float = 0.0
var _melee_swing_timer: float = 0.0
var _recoil_kick_timer: float = 0.0
var _hit_flinch_timer: float = 0.0
var _hit_flinch_head: bool = false
var _hit_flinch_roll_sign: float = 1.0
var _client_prev_pos: Vector3 = Vector3.ZERO
var _client_horiz_speed: float = 0.0

var _resolved_waypoints: Array[Vector3] = []
var _waypoint_index: int = 0
var _panic_target_pos: Vector3 = Vector3.ZERO
var _panic_retarget_timer: float = 0.0
var _panic_vel_horiz: Vector3 = Vector3.ZERO
var _panic_move_dir: Vector3 = Vector3.FORWARD
var _panic_turn_slow_timer: float = 0.0
var _panic_hesitate_timer: float = 0.0
var _panic_glance_cooldown: float = 0.0
var _spawn_origin: Vector3 = Vector3.ZERO
var _recent_shot_ids: Array[int] = []
var _ping_overlay_material: StandardMaterial3D = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

## Navigation & Anti-Wall-Rubbing State
var _nav_repath_timer: float = 0.0
var _last_nav_target: Vector3 = Vector3.INF
var _stuck_check_timer: float = 0.0
var _stuck_anchor_pos: Vector3 = Vector3.ZERO
var _wall_rub_frames: int = 0
var _waypoints_sanitized_in_physics: bool = false
var _net_sync_timer: float = 0.0

## Season 4 Static Method-Arity & Per-Physics-Frame Group Caches + Anti-Lag LOD State
static var _method_arity_cache: Dictionary = {}
static var _frame_group_cache: Dictionary = {}
static var _frame_group_phys_tick: int = -1
static var _frame_group_node_count: int = -1
static var _frame_player_cache: Array[Node3D] = []
static var _frame_player_phys_tick: int = -1
static var _frame_player_node_count: int = -1

var _player_vision_timer: float = 0.0
var _cached_visible_player: Node3D = null
var _arm_tuck_ray_timer: float = 0.0
var _cached_arm_tuck_ratio: float = 0.0
var _far_lod_pose_timer: float = 0.0
var _visual_pose_settled: bool = false
var _last_settled_pos: Vector3 = Vector3.INF


static func get_cached_method_arity(obj: Object, method_name: String) -> Vector2i:
	if obj == null or not is_instance_valid(obj):
		return Vector2i(-1, -1)
	var scr: Variant = obj.get_script()
	var type_key: String = str((scr as Script).get_instance_id()) if (scr is Script) else obj.get_class()
	var cache_key: String = type_key + "::" + method_name
	if _method_arity_cache.has(cache_key):
		return _method_arity_cache[cache_key] as Vector2i
	var found_arity := Vector2i(-1, -1)
	for md: Dictionary in obj.get_method_list():
		if String(md.get("name", "")) == method_name:
			var max_args: int = (md.get("args", []) as Array).size()
			var def_args: int = (md.get("default_args", []) as Array).size()
			var flags: int = int(md.get("flags", 0))
			if (flags & METHOD_FLAG_VARARG) != 0:
				found_arity = Vector2i(maxi(0, max_args - def_args), 99)
			else:
				found_arity = Vector2i(maxi(0, max_args - def_args), max_args)
			break
	_method_arity_cache[cache_key] = found_arity
	return found_arity


static func get_cached_group_nodes(tree: SceneTree, group_name: String) -> Array[Node]:
	if tree == null:
		var empty_nodes: Array[Node] = []
		return empty_nodes
	if not Engine.is_in_physics_frame():
		return tree.get_nodes_in_group(group_name)
	var phys_tick: int = Engine.get_physics_frames()
	var node_cnt: int = tree.get_node_count()
	if phys_tick != _frame_group_phys_tick or node_cnt != _frame_group_node_count:
		_frame_group_cache.clear()
		_frame_group_phys_tick = phys_tick
		_frame_group_node_count = node_cnt
	if _frame_group_cache.has(group_name):
		return _frame_group_cache[group_name] as Array[Node]
	var fetched: Array[Node] = tree.get_nodes_in_group(group_name)
	_frame_group_cache[group_name] = fetched
	return fetched


static func get_cached_player_nodes(tree: SceneTree) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if tree == null:
		return out
	if Engine.is_in_physics_frame():
		var phys_tick: int = Engine.get_physics_frames()
		var node_cnt: int = tree.get_node_count()
		if phys_tick == _frame_player_phys_tick and node_cnt == _frame_player_node_count:
			return _frame_player_cache
		_frame_player_cache.clear()
		for g: String in ["players", "player"]:
			for n: Node in get_cached_group_nodes(tree, g):
				if n is Node3D and is_instance_valid(n) and not _frame_player_cache.has(n as Node3D):
					_frame_player_cache.append(n as Node3D)
		_frame_player_phys_tick = phys_tick
		_frame_player_node_count = node_cnt
		return _frame_player_cache
	for g_direct: String in ["players", "player"]:
		for n_direct: Node in tree.get_nodes_in_group(g_direct):
			if n_direct is Node3D and is_instance_valid(n_direct) and not out.has(n_direct as Node3D):
				out.append(n_direct as Node3D)
	return out


func _get_stagger_phase(span: float) -> float:
	if span <= 0.0001:
		return 0.0
	return fmod(float(absi(get_instance_id() % 997)) * 0.0173, span)


func _get_far_lod_threshold_sq() -> float:
	var base_dist: float = 42.0
	if is_inside_tree() and get_tree() != null:
		var sm: Node = get_tree().root.get_node_or_null("SettingsManager")
		if sm != null and "view_distance_scale" in sm:
			base_dist *= clampf(float(sm.get("view_distance_scale")), 0.60, 1.50)
	return base_dist * base_dist


func _get_min_observer_distance_sq() -> float:
	if not is_inside_tree() or get_tree() == null:
		return 0.0
	var self_pos: Vector3 = global_position
	var min_d_sq: float = INF
	var vp: Viewport = get_viewport()
	if vp != null:
		var cam: Camera3D = vp.get_camera_3d()
		if cam != null and is_instance_valid(cam) and cam.is_inside_tree():
			min_d_sq = minf(min_d_sq, self_pos.distance_squared_to(cam.global_position))
	for p: Node3D in _get_all_player_nodes():
		if p != null and is_instance_valid(p) and p.is_inside_tree():
			min_d_sq = minf(min_d_sq, self_pos.distance_squared_to(p.global_position))
	return 0.0 if is_inf(min_d_sq) else min_d_sq


func _init() -> void:
	collision_layer = 0
	collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	_rng.randomize()


func _ready() -> void:
	_spawn_origin = _safe_world_pos()
	_stuck_anchor_pos = _spawn_origin
	collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	add_to_group("npc")
	add_to_group("npcs")
	add_to_group("pingable")
	add_to_group("interactable")
	_apply_role_defaults()
	hp = max_hp
	ko_hp = max_ko_hp
	_ensure_structure()
	_build_default_waypoints()
	_connect_noise_bus()
	_connect_night_hour_chime()
	_initialize_starting_state()
	_update_physics_layers_for_state()
	_update_sleep_visuals()
	_update_call_billboard()
	_update_suspicion_billboard()
	_update_equipment_visibility()
	_client_prev_pos = _safe_world_pos()
	sync_hitboxes_to_visuals()
	if role in [NPCRole.CIVILIAN, NPCRole.GUARD]:
		call_deferred("memorize_nearby_vip_loot")


func _exit_tree() -> void:
	_cleanup_dropped_weapon_props()
	_free_ko_dizzy_stars()


func _apply_role_defaults() -> void:
	match role:
		NPCRole.CIVILIAN:
			if npc_display_name_vi.is_empty():
				npc_display_name_vi = "Dân Thường"
			if model_glb_path.is_empty():
				model_glb_path = "res://assets/models/characters/npc_civilian.glb"
			max_hp = 100.0 if is_equal_approx(max_hp, 100.0) else max_hp
			max_ko_hp = 100.0 if is_equal_approx(max_ko_hp, 100.0) else max_ko_hp
			if vision_range >= 13.5 or is_equal_approx(vision_range, 8.0):
				vision_range = 8.0
			if vision_fov_deg >= 110.0 or is_equal_approx(vision_fov_deg, 68.0):
				vision_fov_deg = 68.0
			pursuit_give_up_seconds = 6.5 if is_equal_approx(pursuit_give_up_seconds, 6.5) else pursuit_give_up_seconds
			patrol_speed = 2.35
			if is_equal_approx(panic_run_speed, 4.5) or panic_run_speed > 3.60:
				panic_run_speed = 3.40
			chase_speed = 4.20
			add_to_group("npc_civilian")
		NPCRole.GUARD:
			if npc_display_name_vi == "Dân Thường" or npc_display_name_vi.is_empty():
				npc_display_name_vi = "Bảo Vệ Nhà Giàu"
			if model_glb_path.ends_with("npc_civilian.glb") or model_glb_path.is_empty():
				model_glb_path = "res://assets/models/characters/npc_guard.glb"
			if is_equal_approx(max_hp, 100.0):
				max_hp = 130.0
			if is_equal_approx(max_ko_hp, 100.0):
				max_ko_hp = 100.0
			if vision_range >= 16.0 or is_equal_approx(vision_range, 8.0):
				vision_range = 10.0
			if vision_fov_deg >= 110.0 or is_equal_approx(vision_fov_deg, 68.0):
				vision_fov_deg = 72.0
			pursuit_give_up_seconds = 6.5 if is_equal_approx(pursuit_give_up_seconds, 6.5) else pursuit_give_up_seconds
			patrol_speed = 2.80
			if is_equal_approx(panic_run_speed, 4.6) or is_equal_approx(panic_run_speed, 4.5) or panic_run_speed > 3.90:
				panic_run_speed = 3.70
			chase_speed = 4.65
			add_to_group("npc_guard")
		NPCRole.POLICE:
			if npc_display_name_vi == "Dân Thường" or npc_display_name_vi.is_empty():
				npc_display_name_vi = "Cảnh Sát Tuần Tra"
			if model_glb_path.ends_with("npc_civilian.glb") or model_glb_path.is_empty():
				model_glb_path = "res://assets/models/characters/npc_police.glb"
			if is_equal_approx(max_hp, 100.0):
				max_hp = 150.0
			if is_equal_approx(max_ko_hp, 100.0):
				max_ko_hp = 105.0
			if vision_range >= 16.0 or is_equal_approx(vision_range, 8.0):
				vision_range = 11.0
			if vision_fov_deg >= 110.0 or is_equal_approx(vision_fov_deg, 68.0):
				vision_fov_deg = 74.0
			pursuit_give_up_seconds = 6.5 if is_equal_approx(pursuit_give_up_seconds, 6.5) else pursuit_give_up_seconds
			patrol_speed = 3.00
			chase_speed = 5.05
			add_to_group("npc_police")
		NPCRole.SWAT:
			if npc_display_name_vi == "Dân Thường" or npc_display_name_vi.is_empty():
				npc_display_name_vi = "Đặc Nhiệm SWAT"
			if model_glb_path.ends_with("npc_civilian.glb") or model_glb_path.is_empty():
				model_glb_path = "res://assets/models/characters/npc_swat.glb"
			if is_equal_approx(max_hp, 100.0):
				max_hp = 240.0
			if is_equal_approx(max_ko_hp, 100.0):
				max_ko_hp = 240.0
			immune_to_cheap_melee_ko = true
			has_riot_helmet = true
			if vision_range >= 18.0 or is_equal_approx(vision_range, 8.0):
				vision_range = 13.5
			if vision_fov_deg >= 110.0 or is_equal_approx(vision_fov_deg, 68.0):
				vision_fov_deg = 82.0
			if is_equal_approx(pursuit_give_up_seconds, 6.5):
				pursuit_give_up_seconds = 8.5
			patrol_speed = 3.50
			chase_speed = 5.35
			swat_aim_timer = swat_aim_delay_duration
			add_to_group("npc_swat")


func _initialize_starting_state() -> void:
	if role == NPCRole.CIVILIAN and not has_woken_permanently:
		_set_state(State.SLEEPING)
	elif role == NPCRole.SWAT and (dispatched_by_spawner or _get_wanted_stars() >= 3):
		has_woken_permanently = true
		_set_state(State.COMBAT_CHASE)
	else:
		# Guards, Street/Station Police, and pre-placed Vault Sentinel SWAT start awake patrolling
		has_woken_permanently = true
		_set_state(State.ALERT_PATROL)


func _ensure_structure() -> void:
	# 1. Inner CharacterBody3D physics capsule
	var existing_col: Node = get_node_or_null("BodyCollider")
	if existing_col is CollisionShape3D:
		body_collider = existing_col as CollisionShape3D
	else:
		body_collider = CollisionShape3D.new()
		body_collider.name = "BodyCollider"
		var cap := CapsuleShape3D.new()
		cap.radius = 0.26
		cap.height = 1.24
		body_collider.shape = cap
		body_collider.position = Vector3(0.0, 0.62, 0.0)
		add_child(body_collider)

	# 2. NavigationAgent3D for doorway & corridor pathing
	var existing_nav: Node = get_node_or_null("NavigationAgent3D")
	if existing_nav is NavigationAgent3D:
		nav_agent = existing_nav as NavigationAgent3D
	else:
		nav_agent = NavigationAgent3D.new()
		nav_agent.name = "NavigationAgent3D"
		nav_agent.path_desired_distance = 0.55
		nav_agent.target_desired_distance = 0.60
		nav_agent.radius = 0.36
		nav_agent.height = 1.72
		add_child(nav_agent)

	# 3. HeadHitbox (Layer 4 NPC_Hitbox, crisp 0.22m sphere locked 1:1 to 3D Head mesh)
	var existing_head: Node = get_node_or_null("HeadHitbox")
	if existing_head is NPCHitbox3D:
		head_hitbox = existing_head as NPCHitbox3D
		var exist_hcs: CollisionShape3D = head_hitbox.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if exist_hcs != null and exist_hcs.shape is SphereShape3D:
			var hs: SphereShape3D = exist_hcs.shape as SphereShape3D
			if hs.radius < 0.215 or hs.radius > 0.235:
				var crisp_hs := SphereShape3D.new()
				crisp_hs.radius = 0.22
				exist_hcs.shape = crisp_hs
	else:
		head_hitbox = NPCHitbox3D.new()
		head_hitbox.name = "HeadHitbox"
		head_hitbox.position = Vector3(0.0, 1.51, 0.0)
		var head_shape := CollisionShape3D.new()
		head_shape.name = "CollisionShape3D"
		var sphere := SphereShape3D.new()
		sphere.radius = 0.22
		head_shape.shape = sphere
		head_hitbox.add_child(head_shape)
		add_child(head_hitbox)
	head_hitbox.is_head = true
	head_hitbox.npc_brain = self

	# 4. BodyHitbox (Layer 4 NPC_Hitbox, ergonomic full-shoulder 0.34x1.22m capsule locked 1:1 to 3D Torso mesh)
	var existing_body: Node = get_node_or_null("BodyHitbox")
	if existing_body is NPCHitbox3D:
		body_hitbox = existing_body as NPCHitbox3D
		var exist_bcs: CollisionShape3D = body_hitbox.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if exist_bcs != null and exist_bcs.shape is CapsuleShape3D:
			var bc: CapsuleShape3D = exist_bcs.shape as CapsuleShape3D
			if bc.radius < 0.33 or bc.radius > 0.36 or bc.height < 1.20 or bc.height > 1.26:
				var ergo_bc := CapsuleShape3D.new()
				ergo_bc.radius = 0.34
				ergo_bc.height = 1.22
				exist_bcs.shape = ergo_bc
	else:
		body_hitbox = NPCHitbox3D.new()
		body_hitbox.name = "BodyHitbox"
		body_hitbox.position = Vector3(0.0, 0.88, 0.0)
		var body_shape := CollisionShape3D.new()
		body_shape.name = "CollisionShape3D"
		var torso_cap := CapsuleShape3D.new()
		torso_cap.radius = 0.34
		torso_cap.height = 1.22
		body_shape.shape = torso_cap
		body_hitbox.add_child(body_shape)
		add_child(body_hitbox)
	body_hitbox.is_head = false
	body_hitbox.npc_brain = self

	# 5. VisualRoot (.glb model if imported, otherwise procedural low-poly character mesh)
	var existing_vis: Node = get_node_or_null("VisualRoot")
	if existing_vis is Node3D:
		visual_root = existing_vis as Node3D
	else:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)
	if visual_root.get_child_count() == 0:
		_populate_visual_model()
	_cache_rig_nodes()
	_setup_held_equipment()

	# 6. Zip-tie visual indicator on back/wrists
	var existing_zt: Node = visual_root.get_node_or_null("ZiptieVisual")
	if existing_zt is MeshInstance3D:
		ziptie_visual = existing_zt as MeshInstance3D
	else:
		ziptie_visual = MeshInstance3D.new()
		ziptie_visual.name = "ZiptieVisual"
		var zt_mesh := BoxMesh.new()
		zt_mesh.size = Vector3(0.32, 0.06, 0.12)
		ziptie_visual.mesh = zt_mesh
		var zt_mat := StandardMaterial3D.new()
		zt_mat.albedo_color = Color(0.95, 0.85, 0.15, 1.0)
		zt_mat.roughness = 0.4
		ziptie_visual.material_override = zt_mat
		ziptie_visual.position = Vector3(0.0, 0.78, 0.22)
		ziptie_visual.visible = false
		visual_root.add_child(ziptie_visual)

	# 7. 3D Billboard Progress Bar (5s Police Call & 1.8s Handcuff Windup)
	var existing_bb: Node = get_node_or_null("CallProgressBillboard")
	if existing_bb is Node3D:
		call_billboard_root = existing_bb as Node3D
		call_label_3d = call_billboard_root.get_node_or_null("CallLabel") as Label3D
		call_bar_fill_pivot = call_billboard_root.get_node_or_null("BarFillPivot") as Node3D
	else:
		call_billboard_root = Node3D.new()
		call_billboard_root.name = "CallProgressBillboard"
		call_billboard_root.position = Vector3(0.0, 2.22, 0.0)
		add_child(call_billboard_root)

		call_label_3d = Label3D.new()
		call_label_3d.name = "CallLabel"
		call_label_3d.position = Vector3(0.0, 0.20, 0.0)
		call_label_3d.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		call_label_3d.font_size = 28
		call_label_3d.outline_size = 8
		call_label_3d.modulate = Color(1.0, 0.28, 0.20, 1.0)
		call_label_3d.text = "ĐANG GỌI CẢNH SÁT!"
		call_billboard_root.add_child(call_label_3d)

		var bar_bg := MeshInstance3D.new()
		bar_bg.name = "BarBg"
		var bg_quad := QuadMesh.new()
		bg_quad.size = Vector2(1.04, 0.14)
		bar_bg.mesh = bg_quad
		var bg_mat := StandardMaterial3D.new()
		bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bg_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		bg_mat.albedo_color = Color(0.08, 0.08, 0.10, 0.92)
		bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bar_bg.material_override = bg_mat
		call_billboard_root.add_child(bar_bg)

		call_bar_fill_pivot = Node3D.new()
		call_bar_fill_pivot.name = "BarFillPivot"
		call_bar_fill_pivot.position = Vector3(0.0, 0.0, 0.01)
		call_billboard_root.add_child(call_bar_fill_pivot)

		var bar_fill := MeshInstance3D.new()
		bar_fill.name = "BarFill"
		var fill_quad := QuadMesh.new()
		fill_quad.size = Vector2(1.0, 0.10)
		bar_fill.mesh = fill_quad
		var fill_mat := StandardMaterial3D.new()
		fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fill_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		fill_mat.albedo_color = Color(1.0, 0.22, 0.15, 1.0)
		bar_fill.material_override = fill_mat
		call_bar_fill_pivot.add_child(bar_fill)

		call_billboard_root.visible = false

	# 7B. Gradual "?" Suspicion Meter Billboard (Yellow -> Orange "?" + sleek progress bar)
	var existing_susp: Node = get_node_or_null("SuspicionBillboard")
	if existing_susp is Node3D:
		suspicion_billboard_root = existing_susp as Node3D
		suspicion_qmark_label = suspicion_billboard_root.get_node_or_null("SuspicionQMark") as Label3D
		suspicion_bar_fill_pivot = suspicion_billboard_root.get_node_or_null("SuspicionBarFillPivot") as Node3D
	else:
		suspicion_billboard_root = Node3D.new()
		suspicion_billboard_root.name = "SuspicionBillboard"
		suspicion_billboard_root.position = Vector3(0.0, 2.16, 0.0)
		suspicion_billboard_root.visible = false
		add_child(suspicion_billboard_root)

		suspicion_qmark_label = Label3D.new()
		suspicion_qmark_label.name = "SuspicionQMark"
		suspicion_qmark_label.position = Vector3(0.0, 0.17, 0.0)
		suspicion_qmark_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		suspicion_qmark_label.font_size = 34
		suspicion_qmark_label.outline_size = 8
		suspicion_qmark_label.modulate = Color(1.0, 0.90, 0.18, 0.96)
		suspicion_qmark_label.text = "?"
		suspicion_billboard_root.add_child(suspicion_qmark_label)

		var s_bg := MeshInstance3D.new()
		s_bg.name = "SuspicionBarBg"
		var s_bg_quad := QuadMesh.new()
		s_bg_quad.size = Vector2(0.56, 0.075)
		s_bg.mesh = s_bg_quad
		var s_bg_mat := StandardMaterial3D.new()
		s_bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		s_bg_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		s_bg_mat.albedo_color = Color(0.08, 0.08, 0.10, 0.90)
		s_bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		s_bg.material_override = s_bg_mat
		suspicion_billboard_root.add_child(s_bg)

		suspicion_bar_fill_pivot = Node3D.new()
		suspicion_bar_fill_pivot.name = "SuspicionBarFillPivot"
		suspicion_bar_fill_pivot.position = Vector3(0.0, 0.0, 0.01)
		suspicion_billboard_root.add_child(suspicion_bar_fill_pivot)

		var s_fill := MeshInstance3D.new()
		s_fill.name = "SuspicionBarFill"
		var s_fill_quad := QuadMesh.new()
		s_fill_quad.size = Vector2(0.52, 0.048)
		s_fill.mesh = s_fill_quad
		suspicion_bar_fill_mat = StandardMaterial3D.new()
		suspicion_bar_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		suspicion_bar_fill_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		suspicion_bar_fill_mat.albedo_color = Color(1.0, 0.88, 0.18, 1.0)
		s_fill.material_override = suspicion_bar_fill_mat
		suspicion_bar_fill_pivot.add_child(s_fill)

	# 8. Sleeping Civilian minimal floating "Z" "z" "z" glyph letters (zero emojis!)
	var existing_sleep_lbl: Node = get_node_or_null("SleepZzzLabel")
	if existing_sleep_lbl is Label3D:
		sleep_indicator_label = existing_sleep_lbl as Label3D
		sleep_indicator_label.text = "Z"
		_sleep_z_small_1 = sleep_indicator_label.get_node_or_null("SleepZSmall1") as Label3D
		_sleep_z_small_2 = sleep_indicator_label.get_node_or_null("SleepZSmall2") as Label3D
	else:
		sleep_indicator_label = Label3D.new()
		sleep_indicator_label.name = "SleepZzzLabel"
		sleep_indicator_label.position = Vector3(0.0, 1.34, -0.42)
		sleep_indicator_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sleep_indicator_label.font_size = 24
		sleep_indicator_label.outline_size = 5
		sleep_indicator_label.modulate = Color(0.70, 0.88, 1.0, 0.86)
		sleep_indicator_label.text = "Z"
		sleep_indicator_label.visible = false
		add_child(sleep_indicator_label)

		_sleep_z_small_1 = Label3D.new()
		_sleep_z_small_1.name = "SleepZSmall1"
		_sleep_z_small_1.position = Vector3(0.14, 0.16, 0.0)
		_sleep_z_small_1.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_sleep_z_small_1.font_size = 18
		_sleep_z_small_1.outline_size = 4
		_sleep_z_small_1.modulate = Color(0.70, 0.88, 1.0, 0.72)
		_sleep_z_small_1.text = "z"
		sleep_indicator_label.add_child(_sleep_z_small_1)

		_sleep_z_small_2 = Label3D.new()
		_sleep_z_small_2.name = "SleepZSmall2"
		_sleep_z_small_2.position = Vector3(0.26, 0.30, 0.0)
		_sleep_z_small_2.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_sleep_z_small_2.font_size = 13
		_sleep_z_small_2.outline_size = 3
		_sleep_z_small_2.modulate = Color(0.70, 0.88, 1.0, 0.56)
		_sleep_z_small_2.text = "z"
		sleep_indicator_label.add_child(_sleep_z_small_2)


func _populate_visual_model() -> void:
	var loaded_model: bool = false
	if not model_glb_path.is_empty() and ResourceLoader.exists(model_glb_path):
		var packed: Resource = load(model_glb_path)
		if packed is PackedScene:
			var inst: Node = (packed as PackedScene).instantiate()
			if inst is Node3D:
				inst.name = "ModelInstance"
				visual_root.add_child(inst)
				loaded_model = true
	if loaded_model:
		return

	var outfit_color: Color = Color(0.46, 0.58, 0.72, 1.0)
	var head_color: Color = Color(0.88, 0.73, 0.60, 1.0)
	var emissive_visor: bool = false
	var visor_color: Color = Color(1.0, 0.2, 0.1, 1.0)

	match role:
		NPCRole.CIVILIAN:
			outfit_color = Color(0.46, 0.58, 0.72, 1.0)
		NPCRole.GUARD:
			outfit_color = Color(0.20, 0.22, 0.26, 1.0)
			emissive_visor = true
			visor_color = Color(1.0, 0.65, 0.12, 1.0)
		NPCRole.POLICE:
			outfit_color = Color(0.12, 0.24, 0.56, 1.0)
		NPCRole.SWAT:
			outfit_color = Color(0.10, 0.11, 0.13, 1.0)
			head_color = Color(0.12, 0.13, 0.16, 1.0)
			emissive_visor = true
			visor_color = Color(1.0, 0.16, 0.12, 1.0)

	var cloth_mat := StandardMaterial3D.new()
	cloth_mat.albedo_color = outfit_color
	cloth_mat.roughness = 0.88

	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = head_color
	skin_mat.roughness = 0.85

	var torso := Node3D.new()
	torso.name = "Torso"
	torso.position = Vector3(0.0, 0.96, 0.0)
	visual_root.add_child(torso)
	var torso_mesh := MeshInstance3D.new()
	var torso_box := BoxMesh.new()
	torso_box.size = Vector3(0.46, 0.54, 0.28)
	torso_mesh.mesh = torso_box
	torso_mesh.material_override = cloth_mat
	torso_mesh.position = Vector3(0.0, 0.04, 0.0)
	torso.add_child(torso_mesh)

	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0.0, 1.30, 0.0)
	visual_root.add_child(head)
	var head_mesh := MeshInstance3D.new()
	var head_cap := CapsuleMesh.new()
	head_cap.radius = 0.165
	head_cap.height = 0.38
	head_mesh.mesh = head_cap
	head_mesh.material_override = skin_mat
	head_mesh.position = Vector3(0.0, 0.21, 0.0)
	head.add_child(head_mesh)

	if emissive_visor:
		var visor := MeshInstance3D.new()
		visor.name = "Visor"
		var v_box := BoxMesh.new()
		v_box.size = Vector3(0.26, 0.07, 0.08)
		visor.mesh = v_box
		var v_mat := StandardMaterial3D.new()
		v_mat.albedo_color = visor_color
		v_mat.emission_enabled = true
		v_mat.emission = visor_color
		v_mat.emission_energy_multiplier = 2.4
		visor.material_override = v_mat
		visor.position = Vector3(0.0, 0.22, -0.15)
		head.add_child(visor)

	var arm_x: float = 0.33 if role == NPCRole.SWAT else 0.31
	for side_idx: int in [-1, 1]:
		var arm_pivot := Node3D.new()
		arm_pivot.name = "LeftArm" if side_idx < 0 else "RightArm"
		arm_pivot.position = Vector3(float(side_idx) * arm_x, 1.24, 0.0)
		visual_root.add_child(arm_pivot)
		var arm_mesh := MeshInstance3D.new()
		var arm_box := BoxMesh.new()
		arm_box.size = Vector3(0.14, 0.50, 0.14)
		arm_mesh.mesh = arm_box
		arm_mesh.material_override = cloth_mat
		arm_mesh.position = Vector3(0.0, -0.24, 0.0)
		arm_pivot.add_child(arm_mesh)

		var leg_pivot := Node3D.new()
		leg_pivot.name = "LeftLeg" if side_idx < 0 else "RightLeg"
		leg_pivot.position = Vector3(float(side_idx) * 0.13, 0.72, 0.0)
		visual_root.add_child(leg_pivot)
		var leg_mesh := MeshInstance3D.new()
		var leg_box := BoxMesh.new()
		leg_box.size = Vector3(0.17, 0.68, 0.18)
		leg_mesh.mesh = leg_box
		leg_mesh.material_override = cloth_mat
		leg_mesh.position = Vector3(0.0, -0.34, 0.0)
		leg_pivot.add_child(leg_mesh)


func _cache_rig_nodes() -> void:
	if visual_root == null:
		return
	_head_node = visual_root.find_child("Head", true, false) as Node3D
	_torso_node = visual_root.find_child("Torso", true, false) as Node3D
	_left_arm_node = visual_root.find_child("LeftArm", true, false) as Node3D
	_right_arm_node = visual_root.find_child("RightArm", true, false) as Node3D
	_left_leg_node = visual_root.find_child("LeftLeg", true, false) as Node3D
	_right_leg_node = visual_root.find_child("RightLeg", true, false) as Node3D


func _setup_held_equipment() -> void:
	# 1. RightArm Held Weapons (Baton, Taser, SWAT Rifle)
	if _right_arm_node != null and weapon_grip_socket == null:
		var existing_grip: Node = _right_arm_node.get_node_or_null("WeaponGripSocket")
		if existing_grip is Node3D:
			weapon_grip_socket = existing_grip as Node3D
		else:
			weapon_grip_socket = Node3D.new()
			weapon_grip_socket.name = "WeaponGripSocket"
			weapon_grip_socket.position = Vector3(0.0, -0.43, -0.02)
			weapon_grip_socket.rotation.x = deg_to_rad(-82.0)
			_right_arm_node.add_child(weapon_grip_socket)

			weapon_muzzle_marker = Marker3D.new()
			weapon_muzzle_marker.name = "MuzzlePoint"
			weapon_muzzle_marker.position = Vector3(0.0, 0.08, -0.56) if role == NPCRole.SWAT else Vector3(0.0, 0.06, -0.26)
			weapon_grip_socket.add_child(weapon_muzzle_marker)

			match role:
				NPCRole.GUARD:
					_held_baton_visual = _build_or_load_npc_weapon(NPC_BATON_GLB_PATH, "baton")
					_held_baton_visual.name = "HeldBaton"
					weapon_grip_socket.add_child(_held_baton_visual)
				NPCRole.POLICE:
					_held_taser_visual = _build_or_load_npc_weapon(NPC_TASER_GLB_PATH, "taser")
					_held_taser_visual.name = "HeldTaser"
					weapon_grip_socket.add_child(_held_taser_visual)
					_held_baton_visual = _build_or_load_npc_weapon(NPC_BATON_GLB_PATH, "baton")
					_held_baton_visual.name = "HeldBaton"
					_held_baton_visual.visible = false
					weapon_grip_socket.add_child(_held_baton_visual)
				NPCRole.SWAT:
					_held_rifle_visual = _build_or_load_npc_weapon(NPC_SWAT_RIFLE_GLB_PATH, "swat_rifle")
					_held_rifle_visual.name = "HeldSwatRifle"
					weapon_grip_socket.add_child(_held_rifle_visual)

	# 2. LeftArm Held Tactical Flashlight + Real SpotLight3D Cone on Guard & Police
	if _left_arm_node != null and flashlight_socket == null and role in [NPCRole.GUARD, NPCRole.POLICE]:
		var existing_fl: Node = _left_arm_node.get_node_or_null("FlashlightSocket")
		if existing_fl is Node3D:
			flashlight_socket = existing_fl as Node3D
			flashlight_spotlight = flashlight_socket.get_node_or_null("FlashlightCone") as SpotLight3D
		else:
			flashlight_socket = Node3D.new()
			flashlight_socket.name = "FlashlightSocket"
			flashlight_socket.position = Vector3(0.0, -0.43, -0.02)
			flashlight_socket.rotation.x = deg_to_rad(-74.0)
			_left_arm_node.add_child(flashlight_socket)

			var fl_vis: Node3D = _build_or_load_npc_weapon(NPC_FLASHLIGHT_GLB_PATH, "flashlight")
			fl_vis.name = "HeldFlashlight"
			flashlight_socket.add_child(fl_vis)

			flashlight_spotlight = SpotLight3D.new()
			flashlight_spotlight.name = "FlashlightCone"
			flashlight_spotlight.position = Vector3(0.0, 0.0, -0.15)
			flashlight_spotlight.shadow_enabled = false
			flashlight_spotlight.spot_range = 11.5
			flashlight_spotlight.spot_angle = 36.0
			flashlight_spotlight.spot_attenuation = 1.25
			flashlight_spotlight.light_energy = 2.15
			flashlight_spotlight.light_color = Color(1.0, 0.95, 0.82, 1.0)
			flashlight_socket.add_child(flashlight_spotlight)
		if flashlight_spotlight != null:
			flashlight_spotlight.distance_fade_enabled = true
			flashlight_spotlight.distance_fade_begin = 26.0
			flashlight_spotlight.distance_fade_length = 10.0

	# 3. SWAT Red Laser Sight Telegraph Beam (unshaded red line stretched to first hit point)
	if role == NPCRole.SWAT and laser_sight_beam == null:
		var existing_laser: Node = get_node_or_null("LaserSightBeam")
		if existing_laser is MeshInstance3D:
			laser_sight_beam = existing_laser as MeshInstance3D
		else:
			laser_sight_beam = MeshInstance3D.new()
			laser_sight_beam.name = "LaserSightBeam"
			laser_sight_beam.top_level = true
			var lbox := BoxMesh.new()
			lbox.size = Vector3(0.016, 0.016, 1.0)
			laser_sight_beam.mesh = lbox
			var lmat := StandardMaterial3D.new()
			lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			lmat.albedo_color = Color(1.0, 0.10, 0.10, 0.88)
			laser_sight_beam.material_override = lmat
			laser_sight_beam.visible = false
			add_child(laser_sight_beam)


func _build_or_load_npc_weapon(glb_path: String, fallback_kind: String) -> Node3D:
	var holder := Node3D.new()
	if not glb_path.is_empty() and ResourceLoader.exists(glb_path):
		var res: Resource = load(glb_path)
		if res is PackedScene:
			var inst: Node = (res as PackedScene).instantiate()
			if inst is Node3D:
				holder.add_child(inst)
				return holder

	var dark_mat := StandardMaterial3D.new()
	dark_mat.albedo_color = Color(0.14, 0.16, 0.19, 1.0)
	dark_mat.metallic = 0.55
	dark_mat.roughness = 0.42

	match fallback_kind:
		"baton":
			var shaft := MeshInstance3D.new()
			var b_box := BoxMesh.new()
			b_box.size = Vector3(0.042, 0.042, 0.52)
			shaft.mesh = b_box
			shaft.position = Vector3(0.0, 0.02, -0.22)
			shaft.material_override = dark_mat
			holder.add_child(shaft)
		"taser":
			var yellow_mat := StandardMaterial3D.new()
			yellow_mat.albedo_color = Color(0.96, 0.80, 0.12, 1.0)
			yellow_mat.roughness = 0.35
			var body := MeshInstance3D.new()
			var t_box := BoxMesh.new()
			t_box.size = Vector3(0.048, 0.075, 0.22)
			body.mesh = t_box
			body.position = Vector3(0.0, 0.05, -0.09)
			body.material_override = yellow_mat
			holder.add_child(body)
			var grip := MeshInstance3D.new()
			var g_box := BoxMesh.new()
			g_box.size = Vector3(0.038, 0.11, 0.05)
			grip.mesh = g_box
			grip.material_override = dark_mat
			holder.add_child(grip)
		"swat_rifle":
			var rec := MeshInstance3D.new()
			var r_box := BoxMesh.new()
			r_box.size = Vector3(0.052, 0.095, 0.46)
			rec.mesh = r_box
			rec.position = Vector3(0.0, 0.07, -0.16)
			rec.material_override = dark_mat
			holder.add_child(rec)
			var brl := MeshInstance3D.new()
			var brl_box := BoxMesh.new()
			brl_box.size = Vector3(0.028, 0.028, 0.24)
			brl.mesh = brl_box
			brl.position = Vector3(0.0, 0.08, -0.48)
			brl.material_override = dark_mat
			holder.add_child(brl)
		"flashlight":
			var tube := MeshInstance3D.new()
			var f_box := BoxMesh.new()
			f_box.size = Vector3(0.045, 0.045, 0.20)
			tube.mesh = f_box
			tube.position = Vector3(0.0, 0.0, -0.06)
			tube.material_override = dark_mat
			holder.add_child(tube)
			var lens_mat := StandardMaterial3D.new()
			lens_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			lens_mat.albedo_color = Color(1.0, 0.96, 0.84, 1.0)
			var lens := MeshInstance3D.new()
			var l_box := BoxMesh.new()
			l_box.size = Vector3(0.052, 0.052, 0.02)
			lens.mesh = l_box
			lens.position = Vector3(0.0, 0.0, -0.165)
			lens.material_override = lens_mat
			holder.add_child(lens)
	return holder


func _build_default_waypoints() -> void:
	_waypoints_sanitized_in_physics = false
	_resolved_waypoints.clear()
	for np: NodePath in patrol_waypoint_nodes:
		if not np.is_empty() and is_inside_tree():
			var marker: Node = get_node_or_null(np)
			if marker is Node3D:
				_resolved_waypoints.append((marker as Node3D).global_position)
	for wp: Vector3 in patrol_waypoints:
		_resolved_waypoints.append(wp)
	if _resolved_waypoints.is_empty():
		var o: Vector3 = _spawn_origin
		_resolved_waypoints = [
			o + Vector3(2.2, 0.0, 0.0),
			o + Vector3(2.2, 0.0, 2.2),
			o + Vector3(-2.2, 0.0, 2.2),
			o + Vector3(-2.2, 0.0, -1.8),
		]


func sanitize_patrol_waypoints() -> int:
	if not is_inside_tree() or get_world_3d() == null:
		return 0
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return 0
	var excl: Array[RID] = [get_rid()]
	var probe_sphere := SphereShape3D.new()
	probe_sphere.radius = 0.28
	var relocated_count: int = 0

	# Keep awake standing NPCs clear if a newly placed decorative table/chair/rack overlaps spawn
	if state != State.SLEEPING and not is_incapacitated() and not is_being_carried:
		if _is_point_obstructed_by_world_prop(space, global_position, probe_sphere, excl):
			var clear_spawn: Vector3 = _find_nearest_unobstructed_waypoint(space, global_position, _spawn_origin, probe_sphere, excl)
			if clear_spawn.distance_squared_to(global_position) > 0.001:
				global_position = clear_spawn
				_spawn_origin = clear_spawn

	for idx: int in range(_resolved_waypoints.size()):
		var wp: Vector3 = _resolved_waypoints[idx]
		if _is_point_obstructed_by_world_prop(space, wp, probe_sphere, excl):
			var clear_wp: Vector3 = _find_nearest_unobstructed_waypoint(space, wp, _spawn_origin, probe_sphere, excl)
			if clear_wp.distance_squared_to(wp) > 0.001:
				_resolved_waypoints[idx] = clear_wp
				relocated_count += 1
	return relocated_count


func _is_point_obstructed_by_world_prop(
	space: PhysicsDirectSpaceState3D,
	pt: Vector3,
	probe_sphere: SphereShape3D,
	excl: Array[RID]
) -> bool:
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = probe_sphere
	sq.transform = Transform3D(Basis.IDENTITY, pt + Vector3(0.0, 0.64, 0.0))
	sq.collision_mask = LAYER_WORLD_WALL | LAYER_VEHICLE_BODY
	sq.collide_with_bodies = true
	sq.collide_with_areas = false
	sq.exclude = excl
	return not space.intersect_shape(sq, 1).is_empty()


func _find_nearest_unobstructed_waypoint(
	space: PhysicsDirectSpaceState3D,
	blocked_pt: Vector3,
	room_anchor: Vector3,
	probe_sphere: SphereShape3D,
	excl: Array[RID]
) -> Vector3:
	var radii: Array[float] = [0.65, 1.15, 1.65]
	var dirs: Array[Vector3] = [
		Vector3(1.0, 0.0, 0.0),
		Vector3(-1.0, 0.0, 0.0),
		Vector3(0.0, 0.0, 1.0),
		Vector3(0.0, 0.0, -1.0),
		Vector3(0.707, 0.0, 0.707),
		Vector3(-0.707, 0.0, 0.707),
		Vector3(0.707, 0.0, -0.707),
		Vector3(-0.707, 0.0, -0.707),
	]
	var ref_pt: Vector3 = room_anchor if room_anchor.distance_to(blocked_pt) <= 8.5 else blocked_pt
	for r: float in radii:
		for d: Vector3 in dirs:
			var cand: Vector3 = blocked_pt + d * r
			if _is_point_obstructed_by_world_prop(space, cand, probe_sphere, excl):
				continue
			# Verify candidate stays on the same room side (does not jump through an exterior wall!)
			var ray_q := PhysicsRayQueryParameters3D.create(
				ref_pt + Vector3(0.0, 1.35, 0.0),
				cand + Vector3(0.0, 1.35, 0.0),
				LAYER_WORLD_WALL
			)
			ray_q.collide_with_bodies = true
			ray_q.collide_with_areas = false
			ray_q.exclude = excl
			if space.intersect_ray(ray_q).is_empty():
				return cand
	return blocked_pt


## NoiseBus & Wall Sound Occlusion (0.45x through LAYER_WORLD_WALL)

func _connect_noise_bus() -> void:
	if not is_inside_tree():
		return
	var nb: Node = get_tree().root.get_node_or_null("NoiseBus")
	if nb != null and nb.has_signal("noise_emitted"):
		var cb: Callable = Callable(self, "_on_noise_bus_emitted")
		if not nb.is_connected("noise_emitted", cb):
			nb.connect("noise_emitted", cb)


func _on_noise_bus_emitted(
	arg0: Variant = null,
	arg1: Variant = null,
	arg2: Variant = "",
	arg3: Variant = -1,
	_arg4: Variant = null
) -> void:
	if not is_network_authority():
		return
	if arg0 is Dictionary:
		var d: Dictionary = arg0 as Dictionary
		var d_pos: Vector3 = d.get("position", d.get("pos", Vector3.ZERO)) as Vector3
		var d_rad: float = float(d.get("radius", 0.0))
		var d_src: String = String(d.get("source_type", d.get("type", "")))
		var d_pid: int = int(d.get("peer_id", -1))
		hear_noise(d_pos, d_rad, d_src, d_pid)
		return
	if arg0 is Vector3:
		var n_pos: Vector3 = arg0 as Vector3
		var n_rad: float = float(arg1) if arg1 != null else 0.0
		var n_src: String = String(arg2) if arg2 != null else ""
		var n_pid: int = int(arg3) if arg3 != null else -1
		hear_noise(n_pos, n_rad, n_src, n_pid)


func is_noise_occluded_by_wall(noise_pos: Vector3) -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return false

	var self_pos: Vector3 = _safe_world_pos()
	var ear_pos: Vector3 = self_pos + Vector3(0.0, 1.45, 0.0)
	var src_y: float = maxf(noise_pos.y + 0.75, self_pos.y + 0.75)
	var src_pos: Vector3 = Vector3(noise_pos.x, src_y, noise_pos.z)
	if src_pos.distance_squared_to(ear_pos) < 0.04:
		return false

	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		src_pos,
		ear_pos,
		LAYER_WORLD_WALL
	)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.exclude = [get_rid()]
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return false
	var hit_normal: Vector3 = hit.get("normal", Vector3.ZERO) as Vector3
	# Only attenuate on vertical/sloped architectural walls, never horizontal floor slabs
	return absf(hit_normal.y) < 0.75


func is_lured_by_decoy() -> bool:
	return (not is_incapacitated()) and state == State.INVESTIGATING and _active_decoy_lure and investigate_timer > 0.0


func _is_ghost_soles_perk_active() -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs == null:
		return false
	if "active_daily_perk" in gs and String(gs.get("active_daily_perk")) == "ghost_soles":
		return true
	if gs.has_method("get_active_daily_perk") and String(gs.call("get_active_daily_perk")) == "ghost_soles":
		return true
	return false


func compute_effective_noise_radius(noise_pos: Vector3, base_radius: float, source_type: String = "") -> float:
	if base_radius <= 0.0:
		last_noise_was_wall_occluded = false
		last_effective_noise_radius = 0.0
		return 0.0
	var src_lower: String = source_type.to_lower()
	var adjusted_base: float = base_radius

	# Ghost Soles daily perk: halve raw footstep noise radius (guarded against double-halving if already halved upstream)
	if src_lower.contains("footstep") and _is_ghost_soles_perk_active():
		if (src_lower.contains("sprint") and adjusted_base > 5.5) or (not src_lower.contains("sprint") and adjusted_base > 2.5):
			adjusted_base *= 0.50

	# Fake camera alarms broadcast electronically; smoke_alarm / dog_bark / laser_alarm pierce partitions at 0.85x
	var occluded: bool = false
	if not src_lower.contains("fake_camera"):
		occluded = is_noise_occluded_by_wall(noise_pos)
	last_noise_was_wall_occluded = occluded
	var wall_mult: float = 1.0
	if occluded:
		var is_piercing_alarm: bool = (
			src_lower.contains("smoke_alarm")
			or src_lower.contains("dog_bark")
			or src_lower.contains("laser_alarm")
		)
		var is_sharp_clutter: bool = (
			src_lower.contains("clutter")
			or src_lower.contains("bottle_shatter")
			or src_lower.contains("glass_shatter")
		)
		if is_piercing_alarm:
			wall_mult = 0.85
		elif is_sharp_clutter:
			wall_mult = 0.58
		else:
			wall_mult = WALL_SOUND_OCCLUSION_FACTOR
	last_effective_noise_radius = adjusted_base * wall_mult * hearing_sensitivity
	return last_effective_noise_radius


func hear_noise(noise_pos: Vector3, radius: float, source_type: String = "", _peer_id: int = -1) -> bool:
	if is_incapacitated():
		return false
	if radius <= 0.0:
		return false
	var src_lower: String = source_type.to_lower()
	if src_lower.contains("drone_chirp") or src_lower.contains("sonic_chirp"):
		return on_drone_sonic_chirp(noise_pos, radius, _peer_id)
	if src_lower == "npc_footstep" or src_lower == "ambient":
		return false

	var effective_radius: float = compute_effective_noise_radius(noise_pos, radius, source_type)
	var dist: float = _safe_world_pos().distance_to(noise_pos)
	if dist > effective_radius or effective_radius < noise_wake_threshold:
		return false

	var is_decoy_lure: bool = src_lower == "audio_decoy_lure" or src_lower.contains("decoy_lure")
	var is_clutter_noise: bool = (
		src_lower == "clutter_noise"
		or src_lower.contains("clutter")
		or src_lower.contains("bottle_shatter")
		or src_lower.contains("trash_bin")
	)
	var is_high_alert_alarm: bool = (
		src_lower.contains("smoke_alarm")
		or src_lower.contains("dog_bark")
		or src_lower.contains("laser_alarm")
	)

	# Civilian asleep at 21:00 -> wakes up permanently for the night!
	if state == State.SLEEPING:
		wake_up_permanently(noise_pos, source_type)
		if is_decoy_lure:
			_apply_decoy_lure_investigation(noise_pos)
		elif is_high_alert_alarm:
			_apply_smoke_alarm_investigation(noise_pos)
		elif is_clutter_noise:
			_apply_clutter_noise_investigation(noise_pos, source_type)
		return true

	# 1. Audio Decoy Lure Priority: lures awake Civilian/Guard/Police directly to ringing clock when not seeing a player!
	if is_decoy_lure:
		if state in [State.IDLE_PATROL, State.ALERT_PATROL, State.INVESTIGATING]:
			if _find_nearest_visible_active_player(vision_range) == null:
				_apply_decoy_lure_investigation(noise_pos)
				return true
		return false

	# 2. SmokeDetector3D / GuardDog3D bark / LaserTripwire3D alarm: overrides decoys & rushes nearby NPCs!
	if is_high_alert_alarm and state not in [State.CALLING_POLICE_5S, State.COMBAT_CHASE]:
		_apply_smoke_alarm_investigation(noise_pos)
		return true

	# 3. Hacker Lv2 Fake Camera Alarm lures Guards & Police directly to the camera's coordinates!
	var is_fake_camera_alarm: bool = src_lower.contains("fake") or src_lower.contains("camera")
	if is_fake_camera_alarm and state != State.CALLING_POLICE_5S:
		investigate_point(noise_pos, 9.0)
		return true

	# 4. Emergent Physics Clutter Noise ("clutter_noise" — knocked-over trash cans, cones, mugs, or shattered bottles!):
	#    Alert guards/civilians/police snap toward the clatter, raise suspicion, and walk over to inspect!
	if is_clutter_noise and not is_lured_by_decoy():
		if state in [State.IDLE_PATROL, State.ALERT_PATROL, State.INVESTIGATING]:
			_apply_clutter_noise_investigation(noise_pos, source_type)
			return true

	# Keep NPC focused on an active ringing decoy unless a loud gunshot/explosion (>= 18m) overrides it
	if is_lured_by_decoy() and radius < 18.0:
		return false

	if state in [State.IDLE_PATROL, State.ALERT_PATROL, State.INVESTIGATING]:
		investigate_point(noise_pos, 5.5)
		return true

	return false


func receive_noise_event(noise_pos: Vector3, radius: float, source_type: String = "", peer_id: int = -1) -> bool:
	return hear_noise(noise_pos, radius, source_type, peer_id)


func _apply_decoy_lure_investigation(lure_pos: Vector3) -> void:
	_investigating_open_door = null
	last_lure_investigated_pos = lure_pos
	investigate_point(lure_pos, 7.0)
	_active_decoy_lure = true
	_has_decoy_arrival_yaw = false
	_active_smoke_alarm_alert = false
	suspicion_level = maxf(suspicion_level, 0.34)
	_update_suspicion_billboard()
	_face_world_point(lure_pos, 14.0, 0.22)
	decoy_lure_investigated.emit(self, lure_pos)


func _apply_smoke_alarm_investigation(alarm_pos: Vector3) -> void:
	_investigating_open_door = null
	last_known_threat_pos = alarm_pos
	has_threat_pos = true
	investigate_point(alarm_pos, 10.0)
	_active_smoke_alarm_alert = true
	suspicion_level = maxf(suspicion_level, 0.65)
	_update_suspicion_billboard()
	_face_world_point(alarm_pos, 12.0, 0.16)


func _apply_clutter_noise_investigation(clutter_pos: Vector3, source_type: String = "clutter_noise") -> void:
	_investigating_open_door = null
	last_clutter_investigated_pos = clutter_pos
	investigate_point(clutter_pos, 6.8)
	_active_clutter_alert = true
	suspicion_level = maxf(suspicion_level, 0.38)
	_update_suspicion_billboard()
	_face_world_point(clutter_pos, 15.0, 0.25)
	clutter_noise_investigated.emit(self, clutter_pos, source_type)


func is_investigating_clutter_noise() -> bool:
	return state == State.INVESTIGATING and _active_clutter_alert


func wake_up_permanently(first_check_pos: Vector3 = Vector3.INF, source_type: String = "noise") -> void:
	if is_incapacitated():
		return
	has_woken_permanently = true
	var self_pos: Vector3 = _safe_world_pos()
	var check_pt: Vector3 = self_pos if first_check_pos == Vector3.INF else first_check_pos
	if _resolved_waypoints.is_empty():
		_build_default_waypoints()

	# Only prepend first_check_pos if unobstructed by wall/closed door, else pick a clear interior room point!
	if first_check_pos != Vector3.INF:
		var flat_check: Vector3 = Vector3(check_pt.x, self_pos.y, check_pt.z)
		if _ray_unobstructed_by_wall(self_pos + Vector3(0.0, 0.9, 0.0), flat_check + Vector3(0.0, 0.9, 0.0)):
			_resolved_waypoints.insert(0, flat_check)
			_waypoint_index = 0
		else:
			var interior_pt: Vector3 = _pick_unobstructed_escape_point()
			_resolved_waypoints.insert(0, interior_pt)
			_waypoint_index = 0

	_set_state(State.ALERT_PATROL)
	_set_ragdoll_pose(false)
	woke_up_from_noise.emit(check_pt, source_type)


func investigate_point(target_pos: Vector3, duration: float = 6.0) -> void:
	if is_incapacitated() or state == State.CALLING_POLICE_5S:
		return
	has_woken_permanently = true
	_active_decoy_lure = false
	_has_decoy_arrival_yaw = false
	_active_smoke_alarm_alert = false
	_active_clutter_alert = false
	_active_missing_loot_check = false
	var self_pos: Vector3 = _safe_world_pos()
	investigation_target = Vector3(target_pos.x, self_pos.y, target_pos.z)
	investigate_timer = maxf(duration, 1.5)
	_set_state(State.INVESTIGATING)


## Physics Process, NavigationAgent3D + 5-Ray Jolt Wall Avoidance & Co-op Sync

func _physics_process(delta: float) -> void:
	if ping_highlight_timer > 0.0:
		ping_highlight_timer = maxf(0.0, ping_highlight_timer - delta)
		if ping_highlight_timer <= 0.0:
			_clear_ping_overlay()

	if attack_cooldown_timer > 0.0:
		attack_cooldown_timer = maxf(0.0, attack_cooldown_timer - delta)
	if _vehicle_impact_cooldown > 0.0:
		_vehicle_impact_cooldown = maxf(0.0, _vehicle_impact_cooldown - delta)
	if _swat_shove_dr_timer > 0.0:
		_swat_shove_dr_timer = maxf(0.0, _swat_shove_dr_timer - delta)
	if _melee_swing_timer > 0.0:
		_melee_swing_timer = maxf(0.0, _melee_swing_timer - delta)
	if _recoil_kick_timer > 0.0:
		_recoil_kick_timer = maxf(0.0, _recoil_kick_timer - delta)
	if _hit_flinch_timer > 0.0:
		_hit_flinch_timer = maxf(0.0, _hit_flinch_timer - delta)
	if _hit_stagger_timer > 0.0:
		_hit_stagger_timer = maxf(0.0, _hit_stagger_timer - delta)
		_hit_stagger_vel = _hit_stagger_vel.move_toward(Vector3.ZERO, 16.0 * delta)
	if _combat_stagger_timer > 0.0:
		_combat_stagger_timer = maxf(0.0, _combat_stagger_timer - delta)
		if _combat_stagger_timer <= 0.0:
			_combat_stagger_slow_ratio = 0.0
			_stumble_lean_dir_local = Vector2.ZERO
			if visual_root != null and not is_incapacitated() and state != State.SLEEPING:
				visual_root.rotation.x = 0.0
				visual_root.rotation.z = 0.0
	if _call_fumble_flash_timer > 0.0:
		_call_fumble_flash_timer = maxf(0.0, _call_fumble_flash_timer - delta)
		if _call_fumble_flash_timer <= 0.0 and state == State.CALLING_POLICE_5S:
			_update_call_billboard()
	if _shout_banner_timer > 0.0:
		_shout_banner_timer = maxf(0.0, _shout_banner_timer - delta)
		if _shout_banner_timer <= 0.0:
			_shout_banner_text = ""
			_update_call_billboard()
	if _drone_spot_cooldown > 0.0:
		_drone_spot_cooldown = maxf(0.0, _drone_spot_cooldown - delta)
	if _panic_turn_slow_timer > 0.0:
		_panic_turn_slow_timer = maxf(0.0, _panic_turn_slow_timer - delta)
	if _panic_hesitate_timer > 0.0:
		_panic_hesitate_timer = maxf(0.0, _panic_hesitate_timer - delta)
	if _panic_glance_cooldown > 0.0:
		_panic_glance_cooldown = maxf(0.0, _panic_glance_cooldown - delta)

	if is_being_carried:
		_update_ko_dizzy_stars(delta)
		if carrier_node != null and is_instance_valid(carrier_node):
			var forward_dir: Vector3 = -carrier_node.global_transform.basis.z.normalized()
			global_position = carrier_node.global_position + Vector3(0.0, 0.72, 0.0) + forward_dir * 0.88
		_update_equipment_visibility()
		if laser_sight_beam != null:
			laser_sight_beam.visible = false
		sync_hitboxes_to_visuals()
		return

	if not is_network_authority():
		var cur_pos: Vector3 = _safe_world_pos()
		if delta > 0.0001:
			var step_h: float = Vector2(cur_pos.x - _client_prev_pos.x, cur_pos.z - _client_prev_pos.z).length() / delta
			_client_horiz_speed = lerpf(_client_horiz_speed, clampf(step_h, 0.0, 8.0), minf(1.0, 12.0 * delta))
		_client_prev_pos = cur_pos
		if state == State.SLEEPING:
			_update_sleep_visuals()
			_animate_sleep_glyphs(delta)
		_update_procedural_limb_poses(delta, _client_horiz_speed)
		_update_equipment_visibility()
		_update_swat_laser_sight()
		_update_call_billboard()
		_update_suspicion_billboard()
		sync_hitboxes_to_visuals()
		return

	if not _waypoints_sanitized_in_physics:
		_waypoints_sanitized_in_physics = true
		sanitize_patrol_waypoints()

	match state:
		State.SLEEPING:
			if not (_visual_pose_settled and is_on_floor() and velocity.length_squared() <= 0.0001):
				_apply_gravity_and_friction(delta)
				_update_sleep_visuals()
				_update_procedural_limb_poses(delta, 0.0)
				var cur_sleep_pos: Vector3 = _safe_world_pos()
				if velocity.length_squared() <= 0.0001 and cur_sleep_pos.distance_squared_to(_last_settled_pos) <= 0.00001:
					_visual_pose_settled = true
				_last_settled_pos = cur_sleep_pos
			if _get_min_observer_distance_sq() <= 1444.0:
				_animate_sleep_glyphs(delta)
			_broadcast_npc_net_tick(delta)
			return
		State.IDLE_PATROL, State.ALERT_PATROL:
			_visual_pose_settled = false
			_process_patrol(delta)
			_process_vision_checks(delta)
		State.INVESTIGATING:
			_visual_pose_settled = false
			_process_investigating(delta)
			_process_vision_checks(delta)
		State.CALLING_POLICE_5S:
			_visual_pose_settled = false
			_process_calling_police_5s(delta)
		State.COMBAT_CHASE:
			_visual_pose_settled = false
			_process_combat_chase(delta)
			_process_vision_checks(delta)
		State.KNOCKED_OUT:
			if not is_zip_tied:
				ko_recovery_timer -= delta
				if ko_recovery_timer <= 0.0:
					_recover_from_knockout()
			if is_incapacitated():
				_update_ko_dizzy_stars(delta)
				var tween_busy: bool = (_ragdoll_settle_tween != null and _ragdoll_settle_tween.is_valid() and _ragdoll_settle_tween.is_running())
				if _visual_pose_settled and not tween_busy and velocity.length_squared() <= 0.0001:
					_broadcast_npc_net_tick(delta)
					return
				_apply_gravity_and_friction(delta)
				var cur_ko_pos: Vector3 = _safe_world_pos()
				if not tween_busy and velocity.length_squared() <= 0.0001 and cur_ko_pos.distance_squared_to(_last_settled_pos) <= 0.00001:
					_visual_pose_settled = true
				_last_settled_pos = cur_ko_pos
		State.ZIP_TIED, State.ELIMINATED:
			_update_ko_dizzy_stars(delta)
			var tween_busy_dead: bool = (_ragdoll_settle_tween != null and _ragdoll_settle_tween.is_valid() and _ragdoll_settle_tween.is_running())
			if _visual_pose_settled and not tween_busy_dead and velocity.length_squared() <= 0.0001:
				_broadcast_npc_net_tick(delta)
				return
			_apply_gravity_and_friction(delta)
			var cur_dead_pos: Vector3 = _safe_world_pos()
			if not tween_busy_dead and velocity.length_squared() <= 0.0001 and cur_dead_pos.distance_squared_to(_last_settled_pos) <= 0.00001:
				_visual_pose_settled = true
			_last_settled_pos = cur_dead_pos

	var horiz_spd: float = Vector2(velocity.x, velocity.z).length()
	var skip_far_pose: bool = false
	if Engine.is_in_physics_frame() and state in [State.IDLE_PATROL, State.ALERT_PATROL] and _hit_flinch_timer <= 0.0:
		if _get_min_observer_distance_sq() > _get_far_lod_threshold_sq():
			_far_lod_pose_timer -= delta
			if _far_lod_pose_timer > 0.0:
				skip_far_pose = true
			else:
				_far_lod_pose_timer = 0.16 + _get_stagger_phase(0.04)
		else:
			_far_lod_pose_timer = 0.0

	if not skip_far_pose:
		_update_procedural_limb_poses(delta, horiz_spd)
		_update_equipment_visibility()
		_update_swat_laser_sight()
		sync_hitboxes_to_visuals()
	elif role == NPCRole.SWAT and laser_sight_beam != null and laser_sight_beam.visible:
		laser_sight_beam.visible = false
	_update_suspicion_billboard()
	_broadcast_npc_net_tick(delta)


func _apply_gravity_and_friction(delta: float) -> void:
	if not is_on_floor():
		if (state == State.SLEEPING or is_incapacitated()) and not _has_floor_below_point(_safe_world_pos()):
			velocity.y = 0.0
		else:
			velocity.y -= 18.0 * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0

	var friction_rate: float = 9.2 if is_incapacitated() else 14.0
	velocity.x = move_toward(velocity.x, 0.0, friction_rate * delta)
	velocity.z = move_toward(velocity.z, 0.0, friction_rate * delta)

	if velocity.length_squared() > 0.0004:
		var pre_horiz: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
		var pre_spd: float = pre_horiz.length()
		if (_is_in_hourly_routine or is_incapacitated()) and not Engine.is_in_physics_frame():
			var horiz_hit: KinematicCollision3D = move_and_collide(Vector3(velocity.x, 0.0, velocity.z) * delta)
			if horiz_hit != null and is_incapacitated() and pre_spd > 1.35:
				var wn: Vector3 = horiz_hit.get_normal()
				if absf(wn.y) < 0.55:
					var bounce_v: Vector3 = pre_horiz.bounce(Vector3(wn.x, 0.0, wn.z).normalized()) * 0.45
					velocity.x = bounce_v.x
					velocity.z = bounce_v.z
					if not _ragdoll_wall_bounced:
						_ragdoll_wall_bounced = true
						_play_sfx_3d("ragdoll_body_thud", _safe_world_pos(), -3.0)
			if is_incapacitated():
				_clamp_ragdoll_head_clear_of_walls()
			if absf(velocity.y) > 0.0001:
				var v_hit: KinematicCollision3D = move_and_collide(Vector3(0.0, velocity.y * delta, 0.0))
				if v_hit != null and velocity.y < 0.0:
					velocity.y = 0.0
		else:
			move_and_slide()
			if is_incapacitated() and is_on_wall() and pre_spd > 1.35:
				var wn2: Vector3 = get_wall_normal()
				if absf(wn2.y) < 0.55:
					var bounce_v2: Vector3 = pre_horiz.bounce(Vector3(wn2.x, 0.0, wn2.z).normalized()) * 0.45
					velocity.x = bounce_v2.x
					velocity.z = bounce_v2.z
					if not _ragdoll_wall_bounced:
						_ragdoll_wall_bounced = true
						_play_sfx_3d("ragdoll_body_thud", _safe_world_pos(), -3.0)
			if is_incapacitated():
				_clamp_ragdoll_head_clear_of_walls()


func _reroute_target_around_team_van(target_pos: Vector3) -> Vector3:
	if not is_inside_tree() or get_tree() == null:
		return target_pos
	for v_node: Node in get_cached_group_nodes(get_tree(), "team_van"):
		if not (v_node is Node3D) or not is_instance_valid(v_node):
			continue
		var van3d: Node3D = v_node as Node3D
		if not van3d.is_inside_tree():
			continue
		var tgt_local: Vector3 = van3d.to_local(target_pos)
		if absf(tgt_local.x) > 1.95 or tgt_local.z < -3.95 or tgt_local.z > 3.85:
			continue
		var self_local: Vector3 = van3d.to_local(global_position)
		# Already inside the van deck or aligned behind the open rear ramp -> walk straight in!
		var already_inside: bool = absf(self_local.x) <= 1.56 and self_local.z >= -1.65 and self_local.z <= 3.75 and self_local.y >= 0.30
		var aligned_at_ramp: bool = absf(self_local.x) <= 1.32 and self_local.z >= 3.60
		if already_inside or aligned_at_ramp:
			return target_pos
		# Outside steel side/cab walls -> flank wide (>= 0.75m clear of x=+-1.70 hull) to the open +Z rear ramp toe!
		if self_local.z < 4.95:
			var side_s: float = -1.0 if self_local.x < 0.0 else 1.0
			return van3d.to_global(Vector3(side_s * 2.48, 0.0, 5.65))
		return van3d.to_global(Vector3(0.0, 0.0, 5.65))
	return target_pos


func _move_toward_point(target_pos: Vector3, move_spd: float, delta: float) -> float:
	var raw_direct_dist: float = Vector2(target_pos.x - global_position.x, target_pos.z - global_position.z).length()
	var eff_target: Vector3 = _reroute_target_around_team_van(target_pos)
	var flat_delta: Vector3 = Vector3(eff_target.x - global_position.x, 0.0, eff_target.z - global_position.z)
	var direct_dist: float = flat_delta.length()

	if move_spd <= 0.01 or raw_direct_dist <= 0.16 or direct_dist <= 0.16:
		velocity.x = 0.0
		velocity.z = 0.0
		_wall_rub_frames = 0
		if not is_on_floor():
			velocity.y -= 18.0 * delta
		elif velocity.y < 0.0:
			velocity.y = 0.0
		move_and_slide()
		return raw_direct_dist

	var desired_dir: Vector3 = _compute_nav_and_steered_dir(eff_target, flat_delta / direct_dist, delta)
	var stagger_damp: float = get_combat_stagger_speed_multiplier()
	if _hit_stagger_timer > 0.0:
		stagger_damp = minf(stagger_damp, 0.42)
	velocity.x = desired_dir.x * move_spd * stagger_damp + _hit_stagger_vel.x
	velocity.z = desired_dir.z * move_spd * stagger_damp + _hit_stagger_vel.z
	if _combat_stagger_timer > 0.0 or _hit_stagger_timer > 0.0:
		var stag_h := Vector2(velocity.x, velocity.z)
		if stag_h.length() > 1.50:
			stag_h = stag_h.normalized() * 1.50
			velocity.x = stag_h.x
			velocity.z = stag_h.y

	if visual_root != null and not is_incapacitated() and desired_dir.length_squared() > 0.001:
		var target_yaw: float = atan2(-desired_dir.x, -desired_dir.z) - rotation.y
		visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, minf(1.0, 10.0 * delta))

	if not is_on_floor():
		if _is_in_hourly_routine and not _has_floor_below_point(_routine_bed_pos):
			velocity.y = 0.0
		else:
			velocity.y -= 18.0 * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0

	if _is_in_hourly_routine and not Engine.is_in_physics_frame():
		move_and_collide(velocity * delta)
	else:
		move_and_slide()

	# Anti-wall-rubbing telemetry & stuck recovery
	if is_on_wall():
		_wall_rub_frames += 1
	else:
		_wall_rub_frames = 0

	_stuck_check_timer += delta
	if _stuck_check_timer >= 0.36:
		var moved_dist: float = Vector2(global_position.x - _stuck_anchor_pos.x, global_position.z - _stuck_anchor_pos.z).length()
		_stuck_anchor_pos = global_position
		_stuck_check_timer = 0.0
		if moved_dist < 0.14 or _wall_rub_frames >= 4:
			_handle_stuck_against_obstacle()

	return direct_dist


func _compute_nav_and_steered_dir(target_pos: Vector3, fallback_dir: Vector3, delta: float) -> Vector3:
	var steer_dir: Vector3 = fallback_dir

	# 1. Query NavigationAgent3D whenever a baked NavigationMesh exists on the map
	if nav_agent != null and is_inside_tree():
		var nav_map: RID = nav_agent.get_navigation_map()
		if nav_map.is_valid() and NavigationServer3D.map_get_iteration_id(nav_map) > 0:
			_nav_repath_timer -= delta
			if _nav_repath_timer <= 0.0 or _last_nav_target.distance_squared_to(target_pos) > 0.36:
				_nav_repath_timer = 0.18
				_last_nav_target = target_pos
				nav_agent.target_position = target_pos
			if not nav_agent.is_navigation_finished():
				var next_pt: Vector3 = nav_agent.get_next_path_position()
				var nav_vec: Vector3 = Vector3(next_pt.x - global_position.x, 0.0, next_pt.z - global_position.z)
				if nav_vec.length_squared() > 0.0025:
					steer_dir = nav_vec.normalized()

	# 2. 5-Ray Jolt Wall-Avoidance & Doorway Steering (0°, +32°, -32°, +68°, -68°)
	if not is_inside_tree() or get_world_3d() == null:
		return steer_dir
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return steer_dir

	var ray_origin: Vector3 = global_position + Vector3(0.0, 0.85, 0.0)
	var low_ray_origin: Vector3 = global_position + Vector3(0.0, 0.42, 0.0)
	var mask: int = MASK_VISION_AND_COVER
	var excl: Array[RID] = [get_rid()]

	var fwd_hit: Dictionary = _cast_steer_ray(space, ray_origin, steer_dir, 1.25, mask, excl)
	if fwd_hit.is_empty():
		var low_hit: Dictionary = _cast_steer_ray(space, low_ray_origin, steer_dir, 1.05, mask, excl)
		if not low_hit.is_empty():
			var low_nrm: Vector3 = low_hit.get("normal", Vector3.UP) as Vector3
			if absf(low_nrm.y) < 0.65:
				fwd_hit = low_hit
	if fwd_hit.is_empty():
		return steer_dir

	# Season 6 (#438 Pillar 3 Fix): Panicked fleeing / chasing NPCs pop open closed unlocked doors instead of swerving away!
	if state in [State.CALLING_POLICE_5S, State.COMBAT_CHASE]:
		var fwd_col: Variant = fwd_hit.get("collider")
		if _is_unlocked_fleeable_door(fwd_col):
			var door_3d: Node3D = fwd_col as Node3D
			if not bool(door_3d.get("is_open")):
				_try_open_unlocked_door_while_fleeing(door_3d)
			return steer_dir

	var angles_deg: Array[float] = [32.0, -32.0, 68.0, -68.0, 105.0, -105.0]
	var best_dir: Vector3 = Vector3.ZERO
	var best_clearance: float = -1.0

	for ang: float in angles_deg:
		var cand_dir: Vector3 = steer_dir.rotated(Vector3.UP, deg_to_rad(ang)).normalized()
		var probe_len: float = 1.45
		var hit: Dictionary = _cast_steer_ray(space, ray_origin, cand_dir, probe_len, mask, excl)
		var clearance: float = probe_len
		if not hit.is_empty():
			clearance = ray_origin.distance_to(hit["position"] as Vector3)
		var low_cand_hit: Dictionary = _cast_steer_ray(space, low_ray_origin, cand_dir, 1.20, mask, excl)
		if not low_cand_hit.is_empty():
			var lc_nrm: Vector3 = low_cand_hit.get("normal", Vector3.UP) as Vector3
			if absf(lc_nrm.y) < 0.65:
				clearance = minf(clearance, low_ray_origin.distance_to(low_cand_hit["position"] as Vector3))
		# Reward wide clearance plus alignment with desired path
		var score: float = clearance + 0.25 * maxf(0.0, cand_dir.dot(steer_dir))
		if clearance > 0.72 and score > best_clearance:
			best_clearance = score
			best_dir = cand_dir
			if clearance >= probe_len - 0.05:
				break

	if best_clearance > 0.0:
		return best_dir

	# Tangential wall slide fallback
	var nrm: Vector3 = fwd_hit.get("normal", Vector3.ZERO) as Vector3
	nrm.y = 0.0
	if nrm.length_squared() > 0.001:
		nrm = nrm.normalized()
		var tangent: Vector3 = steer_dir - nrm * steer_dir.dot(nrm)
		if tangent.length_squared() > 0.01:
			return tangent.normalized()
	return -steer_dir


func _cast_steer_ray(
	space: PhysicsDirectSpaceState3D,
	origin: Vector3,
	dir: Vector3,
	length: float,
	mask: int,
	excl: Array[RID]
) -> Dictionary:
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + dir * length, mask)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.exclude = excl
	return space.intersect_ray(q)


func _handle_stuck_against_obstacle() -> void:
	_wall_rub_frames = 0
	var escape_pt: Vector3 = _pick_unobstructed_escape_point()
	if not _waypoints_sanitized_in_physics:
		_waypoints_sanitized_in_physics = true
		sanitize_patrol_waypoints()

	match state:
		State.IDLE_PATROL, State.ALERT_PATROL:
			if not _resolved_waypoints.is_empty():
				_resolved_waypoints[_waypoint_index % _resolved_waypoints.size()] = escape_pt
				_waypoint_index = (_waypoint_index + 1) % _resolved_waypoints.size()
		State.INVESTIGATING:
			investigation_target = escape_pt
			investigate_timer = minf(investigate_timer, 1.4)
		State.CALLING_POLICE_5S:
			_panic_target_pos = escape_pt
			_panic_retarget_timer = 0.8


func _pick_unobstructed_escape_point() -> Vector3:
	var origin: Vector3 = _safe_world_pos()
	if not is_inside_tree() or get_world_3d() == null:
		return origin + Vector3(_rng.randf_range(-2.2, 2.2), 0.0, _rng.randf_range(-2.2, 2.2))

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var probe_origin: Vector3 = origin + Vector3(0.0, 0.85, 0.0)
	var mask: int = MASK_VISION_AND_COVER
	var excl: Array[RID] = [get_rid()]

	var best_pt: Vector3 = origin
	var best_dist: float = 0.0
	var base_yaw: float = _rng.randf_range(0.0, TAU)
	for i: int in range(8):
		var yaw: float = base_yaw + float(i) * (TAU / 8.0)
		var dir: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
		var hit: Dictionary = _cast_steer_ray(space, probe_origin, dir, 3.6, mask, excl)
		var free_d: float = 3.6 if hit.is_empty() else maxf(0.0, probe_origin.distance_to(hit["position"] as Vector3) - 0.55)
		if free_d > best_dist:
			best_dist = free_d
			best_pt = origin + dir * minf(free_d, 2.8)
	return best_pt


func _process_patrol(delta: float) -> void:
	if _is_in_hourly_routine and state == State.IDLE_PATROL:
		_process_hourly_household_routine(delta)
		return

	if role in [NPCRole.POLICE, NPCRole.SWAT] and _get_wanted_stars() >= (3 if role == NPCRole.SWAT else 1):
		if has_threat_pos:
			var dist_inc: float = _move_toward_point(last_known_threat_pos, chase_speed * 0.9, delta)
			if dist_inc <= 1.2:
				has_threat_pos = false
			return

	if _resolved_waypoints.is_empty():
		_build_default_waypoints()
	if _resolved_waypoints.is_empty():
		_apply_gravity_and_friction(delta)
		return

	var wp: Vector3 = _resolved_waypoints[_waypoint_index % _resolved_waypoints.size()]
	var dist: float = _move_toward_point(wp, patrol_speed, delta)
	if dist <= 0.60:
		_waypoint_index = (_waypoint_index + 1) % _resolved_waypoints.size()


func _process_investigating(delta: float) -> void:
	investigate_timer -= delta
	if _investigating_open_door != null:
		if not is_instance_valid(_investigating_open_door):
			_investigating_open_door = null
		else:
			var d_pos: Vector3 = _investigating_open_door.global_position
			investigation_target = Vector3(d_pos.x, global_position.y, d_pos.z)
			var flat_door_dist: float = Vector2(global_position.x - d_pos.x, global_position.z - d_pos.z).length()
			if flat_door_dist <= 2.2:
				var checked_door: Node3D = _investigating_open_door
				_investigating_open_door = null
				if checked_door.has_method("mark_checked_and_close_by_npc"):
					checked_door.call("mark_checked_and_close_by_npc")
				open_door_investigated.emit(self, checked_door)
				_set_state(State.ALERT_PATROL)
				return

	var move_mult: float = 1.18
	if _active_smoke_alarm_alert:
		move_mult = 1.35
	elif _active_decoy_lure or _active_clutter_alert:
		move_mult = 1.24

	var dist: float = _move_toward_point(investigation_target, patrol_speed * move_mult, delta)
	if dist <= 0.85:
		if visual_root != null:
			if _active_decoy_lure:
				# Keep back turned on the real entry point while inspecting the ringing decoy clock!
				if not _has_decoy_arrival_yaw:
					_decoy_arrival_yaw = visual_root.rotation.y
					_has_decoy_arrival_yaw = true
				visual_root.rotation.y = _decoy_arrival_yaw + sin(investigate_timer * 3.2) * deg_to_rad(15.0)
			else:
				visual_root.rotation.y += 2.2 * delta
	if investigate_timer <= 0.0:
		_investigating_open_door = null
		_active_decoy_lure = false
		_has_decoy_arrival_yaw = false
		_active_smoke_alarm_alert = false
		_active_clutter_alert = false
		_active_missing_loot_check = false
		_set_state(State.ALERT_PATROL)


func check_for_open_doors() -> Node3D:
	if not is_inside_tree() or get_tree() == null:
		return null
	if is_incapacitated() or state == State.SLEEPING:
		return null
	if role not in [NPCRole.CIVILIAN, NPCRole.GUARD]:
		return null
	if state not in [State.IDLE_PATROL, State.ALERT_PATROL, State.INVESTIGATING]:
		return null

	var self_pos: Vector3 = _safe_world_pos()
	var best_door: Node3D = null
	var best_dist: float = INF

	# Explicitly scan ONLY "breakable_door" (NEVER "cuttable_glass", rewarding silent glass-cutter entry!)
	for node: Node in get_cached_group_nodes(get_tree(), "breakable_door"):
		if not (node is Node3D):
			continue
		if node.is_in_group("cuttable_glass") or node.is_in_group("jail_cell_door"):
			continue
		var door: Node3D = node as Node3D
		if not door.has_method("should_npc_investigate_open_door"):
			continue
		if not bool(door.call("should_npc_investigate_open_door")):
			continue
		if not _can_see_door_node(door):
			continue
		var d: float = self_pos.distance_to(door.global_position)
		if d < best_dist:
			best_dist = d
			best_door = door

	if best_door != null:
		_investigating_open_door = best_door
		suspicion_level = maxf(suspicion_level, 0.42)
		_update_suspicion_billboard()
		investigate_point(best_door.global_position, 8.5)
	return best_door


func _can_see_door_node(door: Node3D) -> bool:
	if door == null or not is_instance_valid(door):
		return false
	if is_incapacitated() or state == State.SLEEPING:
		return false
	var eye_pos: Vector3 = _safe_world_pos() + Vector3(0.0, 1.55, 0.0)
	var door_base: Vector3 = door.global_position if door.is_inside_tree() else door.position
	var door_pos: Vector3 = door_base + Vector3(0.0, 1.05, 0.0)
	var to_door: Vector3 = door_pos - eye_pos
	var dist: float = to_door.length()
	if dist > vision_range:
		return false
	if dist >= 0.95 and visual_root != null:
		var fwd_basis: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
		var forward: Vector3 = -fwd_basis.z
		var flat_to: Vector3 = Vector3(to_door.x, 0.0, to_door.z)
		var flat_fwd: Vector3 = Vector3(forward.x, 0.0, forward.z)
		if flat_to.length_squared() > 0.0004 and flat_fwd.length_squared() > 0.0004:
			var cos_half_fov: float = cos(deg_to_rad(vision_fov_deg * 0.5))
			if flat_fwd.normalized().dot(flat_to.normalized()) < cos_half_fov:
				return false

	if not is_inside_tree() or get_world_3d() == null:
		return true
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return true
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		eye_pos,
		door_pos,
		MASK_VISION_AND_COVER
	)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var excl: Array[RID] = [get_rid()]
	if door is CollisionObject3D:
		excl.append((door as CollisionObject3D).get_rid())
	query.exclude = excl
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return true
	return hit.get("collider") == door


func memorize_nearby_vip_loot(radius: float = 8.5) -> int:
	_memorized_vip_loot.clear()
	_vip_loot_memorized_once = true
	if not is_inside_tree() or get_tree() == null:
		return 0
	if role not in [NPCRole.CIVILIAN, NPCRole.GUARD]:
		return 0

	var self_pos: Vector3 = _safe_world_pos()
	var reg: Node = get_tree().root.get_node_or_null("GameRegistry")
	var seen_nodes: Array[Node] = []

	for g_name: String in ["world_item", "world_items", "loot", "stealable_loot"]:
		for node: Node in get_tree().get_nodes_in_group(g_name):
			if node == null or seen_nodes.has(node) or not (node is Node3D):
				continue
			seen_nodes.append(node)
			var item_3d: Node3D = node as Node3D
			if not item_3d.is_inside_tree() or not item_3d.visible:
				continue
			if "is_being_carried" in item_3d and bool(item_3d.get("is_being_carried")):
				continue
			if "is_sold_or_consumed" in item_3d and bool(item_3d.get("is_sold_or_consumed")):
				continue

			var item_id_str: String = String(item_3d.get("item_id")) if "item_id" in item_3d else ""
			var is_stolen: bool = bool(item_3d.get("is_stolen_loot")) if "is_stolen_loot" in item_3d else false
			var val: int = int(item_3d.get("base_value")) if "base_value" in item_3d else -1
			if (val <= 0 or not ("is_stolen_loot" in item_3d)) and reg != null and not item_id_str.is_empty() and reg.has_method("get_item"):
				var idef: Variant = reg.call("get_item", item_id_str)
				if idef is Object and idef != null:
					if val <= 0:
						val = int((idef as Object).get("base_value"))
					if not ("is_stolen_loot" in item_3d):
						is_stolen = bool((idef as Object).get("is_stolen_loot"))

			if not is_stolen or val < 160:
				continue
			if self_pos.distance_to(item_3d.global_position) > radius:
				continue

			_memorized_vip_loot.append({
				"item_ref": item_3d,
				"item_id": item_id_str,
				"base_value": val,
				"origin_pos": item_3d.global_position,
				"checked": false,
			})
	return _memorized_vip_loot.size()


func check_for_missing_vip_loot() -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	if is_incapacitated() or state == State.SLEEPING or is_lured_by_decoy():
		return false
	if role not in [NPCRole.CIVILIAN, NPCRole.GUARD]:
		return false
	if state not in [State.IDLE_PATROL, State.ALERT_PATROL]:
		return false

	if not _vip_loot_memorized_once:
		memorize_nearby_vip_loot()
	if _memorized_vip_loot.is_empty():
		return false

	var best_idx: int = -1
	var best_dist: float = INF
	var self_pos: Vector3 = _safe_world_pos()

	for i: int in range(_memorized_vip_loot.size()):
		var entry: Dictionary = _memorized_vip_loot[i]
		if bool(entry.get("checked", false)):
			continue
		var origin_pos: Vector3 = entry.get("origin_pos", Vector3.ZERO) as Vector3
		var iref: Variant = entry.get("item_ref", null)
		var still_present: bool = false
		if iref != null and is_instance_valid(iref) and (iref is Node3D):
			var i3d: Node3D = iref as Node3D
			var carried: bool = bool(i3d.get("is_being_carried")) if "is_being_carried" in i3d else false
			var consumed: bool = bool(i3d.get("is_sold_or_consumed")) if "is_sold_or_consumed" in i3d else false
			if i3d.is_inside_tree() and i3d.visible and (not carried) and (not consumed) and i3d.global_position.distance_to(origin_pos) <= 1.35:
				still_present = true
		if still_present:
			continue

		var d: float = self_pos.distance_to(origin_pos)
		if d > 7.0:
			continue
		if not _can_see_pedestal_spot(origin_pos, 7.0):
			continue
		if d < best_dist:
			best_dist = d
			best_idx = i

	if best_idx < 0:
		return false

	var chosen: Dictionary = _memorized_vip_loot[best_idx]
	chosen["checked"] = true
	_memorized_vip_loot[best_idx] = chosen

	var missing_pos: Vector3 = chosen.get("origin_pos", Vector3.ZERO) as Vector3
	var missing_id: String = String(chosen.get("item_id", ""))
	last_missing_loot_spot = missing_pos
	investigate_point(missing_pos, 6.5)
	_active_missing_loot_check = true
	suspicion_level = maxf(suspicion_level, 0.45)
	_update_suspicion_billboard()
	missing_vip_loot_noticed.emit(self, missing_id, missing_pos)
	return true


func _can_see_pedestal_spot(spot_pos: Vector3, max_dist: float = 7.0) -> bool:
	var eye_pos: Vector3 = _safe_world_pos() + Vector3(0.0, 1.55, 0.0)
	var target_pt: Vector3 = spot_pos + Vector3(0.0, 0.32, 0.0)
	var to_spot: Vector3 = target_pt - eye_pos
	var dist: float = to_spot.length()
	if dist > max_dist:
		return false
	if dist >= 0.95 and visual_root != null:
		var fwd_basis: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
		var forward: Vector3 = -fwd_basis.z
		var flat_to: Vector3 = Vector3(to_spot.x, 0.0, to_spot.z)
		var flat_fwd: Vector3 = Vector3(forward.x, 0.0, forward.z)
		if flat_to.length_squared() > 0.0004 and flat_fwd.length_squared() > 0.0004:
			var cos_half_fov: float = cos(deg_to_rad(vision_fov_deg * 0.5))
			if flat_fwd.normalized().dot(flat_to.normalized()) < cos_half_fov:
				return false
	return _ray_unobstructed_by_wall(eye_pos, target_pt)


## Vision Scans, Fair Night Flashlight Cones, Public Sidewalk Innocence & Gradual "?" Suspicion Meter

func get_suspicion_ratio() -> float:
	return clampf(suspicion_level, 0.0, 1.0)


func is_actively_engaging_or_calling() -> bool:
	if is_incapacitated():
		return false
	if state == State.CALLING_POLICE_5S:
		return true
	if state == State.COMBAT_CHASE and current_target_player != null and is_instance_valid(current_target_player):
		if _is_player_jailed(current_target_player) or _is_player_hidden_in_spot(current_target_player):
			return false
		return _has_clear_line_of_fire(current_target_player)
	return false


func _process_vision_checks(delta: float) -> void:
	var dt: float = maxf(delta, 0.0)
	if not is_inside_tree() or is_incapacitated() or state == State.SLEEPING or state == State.CALLING_POLICE_5S:
		if suspicion_level > 0.0:
			suspicion_level = 0.0
			_update_suspicion_billboard()
		return

	# 1. Throttle NPC-to-NPC corpse & open-door scans with per-NPC phase jitter while keeping player suspicion smooth at 60Hz
	vision_scan_timer -= dt
	if vision_scan_timer <= 0.0 or not Engine.is_in_physics_frame() or dt >= 0.12:
		var far_calm: bool = (
			Engine.is_in_physics_frame()
			and state in [State.IDLE_PATROL, State.ALERT_PATROL]
			and _get_min_observer_distance_sq() > _get_far_lod_threshold_sq()
		)
		vision_scan_timer = (0.26 if far_calm else 0.14) + _get_stagger_phase(0.05)
		var npcs: Array[Node] = get_cached_group_nodes(get_tree(), "npc")
		for node: Node in npcs:
			if node == self or not (node is NPCBrain3D):
				continue
			var other: NPCBrain3D = node as NPCBrain3D
			if can_see_unreported_body(other):
				notify_saw_body(other)
				if state == State.CALLING_POLICE_5S:
					suspicion_level = 0.0
					_update_suspicion_billboard()
					return
		if role in [NPCRole.CIVILIAN, NPCRole.GUARD] and state in [State.IDLE_PATROL, State.ALERT_PATROL]:
			check_for_open_doors()
		if role in [NPCRole.CIVILIAN, NPCRole.GUARD] and state in [State.IDLE_PATROL, State.ALERT_PATROL]:
			check_for_missing_vip_loot()

	# During active COMBAT_CHASE, _process_combat_chase manages target tracking & 6.5s give-up
	if state == State.COMBAT_CHASE:
		_update_suspicion_billboard()
		return

	# 2. Staggered LOS raycasts (0.12..0.16s per-NPC phase) + smooth 60Hz "?" suspicion progression
	var best_player: Node3D = null
	var best_dist: float = INF
	var self_pos: Vector3 = _safe_world_pos()
	_player_vision_timer -= dt
	var refresh_los_now: bool = (
		_player_vision_timer <= 0.0
		or not Engine.is_in_physics_frame()
		or dt >= 0.09
		or instant_spot_enabled
	)
	if refresh_los_now:
		_player_vision_timer = 0.12 + _get_stagger_phase(0.04)
		if is_inside_tree() and get_tree() != null:
			for dr_node: Node in get_cached_group_nodes(get_tree(), "recon_drone"):
				if dr_node is Node3D and is_instance_valid(dr_node) and (dr_node as Node3D).visible:
					if "is_active" in dr_node and not bool(dr_node.get("is_active")):
						continue
					if on_drone_spotted(dr_node as Node3D, 3.8):
						break
		var players: Array[Node3D] = _get_all_player_nodes()
		for p: Node3D in players:
			if _is_player_jailed(p) or _is_player_hidden_in_spot(p):
				continue
			if _has_vision_to_node(p):
				var d: float = self_pos.distance_to(p.global_position)
				if d < best_dist:
					best_dist = d
					best_player = p
		_cached_visible_player = best_player
	elif _cached_visible_player != null and is_instance_valid(_cached_visible_player) and _cached_visible_player.is_inside_tree():
		if _is_player_jailed(_cached_visible_player) or _is_player_hidden_in_spot(_cached_visible_player):
			_cached_visible_player = null
		else:
			best_player = _cached_visible_player
			best_dist = self_pos.distance_to(best_player.global_position)
	else:
		_cached_visible_player = null

	if best_player == null:
		if state == State.INVESTIGATING and _investigating_open_door != null and is_instance_valid(_investigating_open_door):
			suspicion_level = maxf(suspicion_level, 0.35)
		elif state == State.INVESTIGATING and _active_missing_loot_check:
			suspicion_level = maxf(suspicion_level, 0.35)
		elif state == State.INVESTIGATING and _active_smoke_alarm_alert:
			suspicion_level = maxf(suspicion_level, 0.50)
		elif state == State.INVESTIGATING and _drone_spot_cooldown > 0.0:
			suspicion_level = maxf(suspicion_level, 0.76)
		elif state == State.INVESTIGATING and _active_decoy_lure:
			suspicion_level = maxf(suspicion_level, 0.28)
		elif _is_in_hourly_routine and _routine_power_cut and _hourly_routine_timer > 4.0:
			suspicion_level = maxf(suspicion_level, 0.24)
		else:
			suspicion_level = move_toward(suspicion_level, 0.0, 0.70 * dt)
		_update_suspicion_billboard()
		return

	var p_pos: Vector3 = best_player.global_position if best_player.is_inside_tree() else best_player.position

	# Public Sidewalk Innocence: 0-star Street Police let empty-handed pedestrians walk along the road (|x| <= 8.2m, dist > 1.8m)
	var is_innocent_pedestrian: bool = (
		role == NPCRole.POLICE
		and _get_wanted_stars() == 0
		and absf(p_pos.x) <= 8.2
		and best_dist > 1.8
		and not _is_player_visibly_suspicious(best_player)
	)
	if is_innocent_pedestrian:
		if suspicion_level < 0.20:
			suspicion_level = minf(0.20, suspicion_level + 0.30 * dt)
		else:
			suspicion_level = move_toward(suspicion_level, 0.20, 0.70 * dt)
		_update_suspicion_billboard()
		return

	var rate: float = 0.45
	if best_dist < 3.5:
		rate = 1.85
	elif best_dist <= 7.5:
		rate = 0.75
	if _is_player_crouching(best_player):
		rate *= 0.65

	if instant_spot_enabled:
		suspicion_level = 1.0
	else:
		suspicion_level = minf(1.0, suspicion_level + rate * dt)

	_update_suspicion_billboard()
	if suspicion_level >= 1.0:
		spot_player(best_player)


func can_see_unreported_body(other: NPCBrain3D) -> bool:
	if other == null or not is_instance_valid(other) or other == self:
		return false
	if not other.is_incapacitated():
		return false
	if other.is_hidden_in_cover:
		return false
	if other.incident_reported_once:
		return false
	if is_incapacitated() or state == State.SLEEPING:
		return false
	return _has_vision_to_node(other)


func notify_saw_body(other: NPCBrain3D) -> bool:
	if other == null or not is_instance_valid(other):
		return false
	if not other.is_incapacitated():
		return false
	if other.is_hidden_in_cover:
		return false
	if other.incident_reported_once:
		return false
	var body_is_lethal: bool = other.state == State.ELIMINATED
	return try_trigger_police_call(body_is_lethal, other)


func spot_player(player: Node3D) -> void:
	if player == null or not is_instance_valid(player) or is_incapacitated():
		return
	if _is_player_jailed(player) or _is_player_hidden_in_spot(player):
		return

	var prev_state: State = state
	_investigating_open_door = null
	_active_decoy_lure = false
	_has_decoy_arrival_yaw = false
	_active_smoke_alarm_alert = false
	_active_clutter_alert = false
	_active_missing_loot_check = false
	suspicion_level = 1.0
	lost_los_timer = 0.0
	current_target_player = player
	last_known_threat_pos = player.global_position
	has_threat_pos = true

	if role == NPCRole.CIVILIAN:
		if not intruder_reported_once:
			try_trigger_police_call(false, null)
	elif role == NPCRole.GUARD:
		if not intruder_reported_once:
			try_trigger_police_call(false, null)
		else:
			_set_state(State.COMBAT_CHASE)
	elif role == NPCRole.POLICE or role == NPCRole.SWAT:
		if _get_wanted_stars() < 1:
			_raise_wanted_stars_non_lethal()
		_set_state(State.COMBAT_CHASE)

	if prev_state not in [State.COMBAT_CHASE, State.CALLING_POLICE_5S] and state in [State.COMBAT_CHASE, State.CALLING_POLICE_5S]:
		_record_game_session_stat("times_spotted", 1.0)
	_update_suspicion_billboard()


func _record_game_session_stat(stat_key: String, delta_amount: float = 1.0) -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	if not is_network_authority():
		return
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs != null and gs.has_method("record_heist_stat"):
		gs.call("record_heist_stat", stat_key, delta_amount)


## 5-Second Police Call & Strict Anti-Infinite-Loop

func try_trigger_police_call(reason_is_lethal: bool, target_body: NPCBrain3D = null) -> bool:
	if state in [State.KNOCKED_OUT, State.ZIP_TIED, State.ELIMINATED]:
		return false
	if target_body != null:
		if target_body.is_hidden_in_cover:
			return false
		if target_body.incident_reported_once:
			return false

	var incoming_is_lethal: bool = reason_is_lethal or (target_body != null and target_body.state == State.ELIMINATED)
	if state == State.CALLING_POLICE_5S:
		if incoming_is_lethal and not pending_report_lethal:
			pending_report_lethal = true
			pending_report_target = target_body
			_update_call_billboard()
			return true
		return false

	cancel_handcuff_windup()
	has_woken_permanently = true
	pending_report_target = target_body
	pending_report_lethal = incoming_is_lethal
	pending_report_self_wakeup = false
	pending_report_intruder = (target_body == null)
	call_timer = 0.0
	_panic_vel_horiz = Vector3.ZERO
	_panic_turn_slow_timer = 0.0
	_panic_hesitate_timer = 0.0
	_pick_next_erratic_panic_point()
	_set_state(State.CALLING_POLICE_5S)
	_update_call_billboard()
	police_call_started.emit(self, pending_report_lethal, target_body)
	return true


func _process_calling_police_5s(delta: float) -> void:
	if pending_report_target != null and is_instance_valid(pending_report_target):
		if pending_report_target.incident_reported_once:
			_cancel_police_call(false)
			_set_state(State.ALERT_PATROL)
			return

	if not pending_report_lethal and is_inside_tree():
		for node: Node in get_cached_group_nodes(get_tree(), "npc"):
			if node != self and node is NPCBrain3D:
				var other_npc: NPCBrain3D = node as NPCBrain3D
				if other_npc.state == State.ELIMINATED and can_see_unreported_body(other_npc):
					try_trigger_police_call(true, other_npc)
					break

	_panic_retarget_timer -= delta
	var dist_to_panic_pt: float = Vector2(_panic_target_pos.x - _safe_world_pos().x, _panic_target_pos.z - _safe_world_pos().z).length()
	if dist_to_panic_pt <= 0.72 or _panic_retarget_timer <= 0.0:
		_pick_next_erratic_panic_point()

	_move_panic_flee_human(delta)
	advance_police_call(delta)


func _move_panic_flee_human(delta: float) -> void:
	var dt: float = maxf(delta, 0.0)
	var self_pos: Vector3 = _safe_world_pos()
	var eff_target: Vector3 = _reroute_target_around_team_van(_panic_target_pos)
	var flat_delta := Vector3(eff_target.x - self_pos.x, 0.0, eff_target.z - self_pos.z)
	var direct_dist: float = flat_delta.length()

	var desired_dir: Vector3 = _panic_move_dir
	if direct_dist > 0.14:
		desired_dir = _compute_nav_and_steered_dir(eff_target, flat_delta / direct_dist, dt)
	if desired_dir.length_squared() > 0.0004:
		desired_dir = desired_dir.normalized()
	else:
		desired_dir = Vector3.FORWARD

	# Detect sharp >75° panic corners -> trigger human deceleration + 0.22s glance-back hesitation!
	if _panic_move_dir.length_squared() > 0.0004 and _panic_move_dir.dot(desired_dir) < cos(deg_to_rad(75.0)):
		_panic_turn_slow_timer = maxf(_panic_turn_slow_timer, 0.36)
		if _panic_glance_cooldown <= 0.0:
			_panic_hesitate_timer = 0.22
			_panic_glance_cooldown = 2.15
	_panic_move_dir = _panic_move_dir.slerp(desired_dir, minf(1.0, 6.2 * dt)).normalized()

	var eff_spd: float = panic_run_speed * get_combat_stagger_speed_multiplier()
	if _hit_stagger_timer > 0.0:
		eff_spd *= 0.38
	if _panic_hesitate_timer > 0.0:
		eff_spd *= 0.24
	elif _panic_turn_slow_timer > 0.0:
		var corner_ratio: float = clampf(_panic_turn_slow_timer / 0.36, 0.0, 1.0)
		eff_spd *= lerpf(1.0, 0.46, corner_ratio)

	var target_vel_h: Vector3 = _panic_move_dir * eff_spd
	var accel_rate: float = 5.6 if target_vel_h.length_squared() >= _panic_vel_horiz.length_squared() else 9.0
	_panic_vel_horiz = _panic_vel_horiz.lerp(target_vel_h, minf(1.0, accel_rate * dt))

	velocity.x = _panic_vel_horiz.x + _hit_stagger_vel.x
	velocity.z = _panic_vel_horiz.z + _hit_stagger_vel.z
	if _combat_stagger_timer > 0.0 or _hit_stagger_timer > 0.0:
		var panic_stag_h := Vector2(velocity.x, velocity.z)
		if panic_stag_h.length() > 1.50:
			panic_stag_h = panic_stag_h.normalized() * 1.50
			velocity.x = panic_stag_h.x
			velocity.z = panic_stag_h.y
	if not is_on_floor():
		velocity.y -= 18.0 * dt
	elif velocity.y < 0.0:
		velocity.y = 0.0

	if visual_root != null and not is_incapacitated() and _panic_move_dir.length_squared() > 0.001:
		var target_yaw: float = atan2(-_panic_move_dir.x, -_panic_move_dir.z) - rotation.y
		var yaw_rate: float = 6.8 if _panic_turn_slow_timer > 0.0 else 8.4
		visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, minf(1.0, yaw_rate * dt))

	if is_inside_tree():
		_probe_and_open_flee_doors_ahead(_panic_move_dir)
		move_and_slide()
		if is_on_wall():
			_wall_rub_frames += 1
		else:
			_wall_rub_frames = 0
		_stuck_check_timer += dt
		if _stuck_check_timer >= 0.38:
			var moved_d: float = Vector2(global_position.x - _stuck_anchor_pos.x, global_position.z - _stuck_anchor_pos.z).length()
			_stuck_anchor_pos = global_position
			_stuck_check_timer = 0.0
			if _panic_hesitate_timer <= 0.0 and _combat_stagger_timer <= 0.0 and (moved_d < 0.14 or _wall_rub_frames >= 4):
				_wall_rub_frames = 0
				_pick_next_erratic_panic_point()


func advance_police_call(delta: float) -> void:
	if state != State.CALLING_POLICE_5S:
		return
	call_timer += maxf(delta, 0.0)
	_update_call_billboard()
	if call_timer >= call_duration_seconds:
		_complete_police_call()


func get_call_progress_ratio() -> float:
	if call_duration_seconds <= 0.001:
		return 1.0
	return clampf(call_timer / call_duration_seconds, 0.0, 1.0)


func _resolve_nearest_panic_threat_pos() -> Vector3:
	if current_target_player != null and is_instance_valid(current_target_player):
		if not _is_player_jailed(current_target_player):
			return current_target_player.global_position if current_target_player.is_inside_tree() else current_target_player.position
	var self_pos: Vector3 = _safe_world_pos()
	var best_pos: Vector3 = Vector3.INF
	var best_d: float = 18.0
	for p: Node3D in _get_all_player_nodes():
		if _is_player_jailed(p):
			continue
		var p_pos: Vector3 = p.global_position if p.is_inside_tree() else p.position
		var d: float = self_pos.distance_to(p_pos)
		if d < best_d:
			best_d = d
			best_pos = p_pos
	if best_pos != Vector3.INF:
		return best_pos
	if has_threat_pos:
		return last_known_threat_pos
	return Vector3.INF


func _pick_next_erratic_panic_point() -> void:
	_panic_retarget_timer = _rng.randf_range(1.40, 2.25)
	var origin: Vector3 = _safe_world_pos()
	var threat_pos: Vector3 = _resolve_nearest_panic_threat_pos()
	var has_threat: bool = (threat_pos != Vector3.INF)
	var to_threat_dir: Vector3 = Vector3.ZERO
	if has_threat:
		var raw_to_t := Vector3(threat_pos.x - origin.x, 0.0, threat_pos.z - origin.z)
		if raw_to_t.length_squared() > 0.001:
			to_threat_dir = raw_to_t.normalized()
		else:
			has_threat = false

	if not is_inside_tree() or get_world_3d() == null or get_world_3d().direct_space_state == null:
		var away_fallback: Vector3 = -to_threat_dir if has_threat else Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)).normalized()
		if away_fallback.length_squared() < 0.001:
			away_fallback = Vector3.FORWARD
		_panic_target_pos = origin + away_fallback * 3.4
		return

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var probe_origin: Vector3 = origin + Vector3(0.0, 0.85, 0.0)
	var excl: Array[RID] = [get_rid()]
	var best_pt: Vector3 = origin
	var best_score: float = -999.0
	var base_yaw: float = _rng.randf_range(0.0, TAU / 12.0)

	var cand_dirs: Array[Vector3] = []
	for i: int in range(12):
		var yaw: float = base_yaw + float(i) * (TAU / 12.0)
		cand_dirs.append(Vector3(sin(yaw), 0.0, cos(yaw)))

	# Inject candidate vectors toward nearby unlocked BreakableDoor3D doorways so indoor callers escape closed rooms!
	if get_tree() != null:
		for d_node: Node in get_cached_group_nodes(get_tree(), "breakable_door"):
			if _is_unlocked_fleeable_door(d_node):
				var d3d: Node3D = d_node as Node3D
				if d3d.is_inside_tree():
					var to_door := Vector3(d3d.global_position.x - origin.x, 0.0, d3d.global_position.z - origin.z)
					var d_len: float = to_door.length()
					if d_len >= 0.45 and d_len <= 7.2:
						cand_dirs.append(to_door / d_len)

	for dir: Vector3 in cand_dirs:
		var hit: Dictionary = _cast_steer_ray(space, probe_origin, dir, 5.6, MASK_VISION_AND_COVER, excl)
		var free_d: float = 5.6
		var doorway_escape_bonus: float = 0.0
		if not hit.is_empty():
			var hit_col: Variant = hit.get("collider")
			if _is_unlocked_fleeable_door(hit_col) and hit_col is CollisionObject3D:
				var excl_past_door: Array[RID] = [get_rid(), (hit_col as CollisionObject3D).get_rid()]
				var beyond_hit: Dictionary = _cast_steer_ray(space, probe_origin, dir, 6.8, MASK_VISION_AND_COVER, excl_past_door)
				var door_dist: float = probe_origin.distance_to(hit["position"] as Vector3)
				free_d = 6.8 if beyond_hit.is_empty() else maxf(0.0, probe_origin.distance_to(beyond_hit["position"] as Vector3) - 0.55)
				if free_d > door_dist + 0.90:
					doorway_escape_bonus = 2.35
			else:
				free_d = maxf(0.0, probe_origin.distance_to(hit["position"] as Vector3) - 0.58)
		if free_d < 1.05:
			continue
		var score: float = minf(free_d, 4.8) + doorway_escape_bonus
		if has_threat:
			var toward_threat_dot: float = dir.dot(to_threat_dir)
			# Never sprint into or orbit through the player's nose; strongly favor away/corridor escape vectors!
			if toward_threat_dot > 0.28:
				score -= 6.5 * toward_threat_dot
			else:
				score += (-toward_threat_dot) * 2.65
		if _panic_move_dir.length_squared() > 0.001:
			score += _panic_move_dir.dot(dir) * 1.10
		if score > best_score:
			best_score = score
			best_pt = origin + dir * clampf(free_d * 0.85, 2.1, 4.8)

	if best_score <= -900.0:
		_panic_target_pos = _pick_unobstructed_escape_point()
		return

	var new_vec := Vector3(best_pt.x - origin.x, 0.0, best_pt.z - origin.z)
	if new_vec.length_squared() > 0.04 and _panic_move_dir.length_squared() > 0.001:
		if _panic_move_dir.dot(new_vec.normalized()) < cos(deg_to_rad(75.0)):
			_panic_turn_slow_timer = maxf(_panic_turn_slow_timer, 0.36)
			if _panic_glance_cooldown <= 0.0:
				_panic_hesitate_timer = 0.22
				_panic_glance_cooldown = 2.15
	_panic_target_pos = best_pt


func _cancel_police_call(emit_cancel_sig: bool = true) -> void:
	var was_calling: bool = (state == State.CALLING_POLICE_5S)
	call_timer = 0.0
	pending_report_target = null
	pending_report_lethal = false
	pending_report_self_wakeup = false
	pending_report_intruder = false
	_update_call_billboard()
	if was_calling and emit_cancel_sig:
		police_call_canceled.emit(self)


func _complete_police_call() -> void:
	var reported_body: NPCBrain3D = pending_report_target
	var was_lethal: bool = pending_report_lethal

	if reported_body != null and is_instance_valid(reported_body):
		reported_body.incident_reported_once = true
		if reported_body.state == State.ELIMINATED:
			reported_body.was_reported_as_corpse = true
	if pending_report_self_wakeup:
		self_wakeup_reported_once = true
		incident_reported_once = true
	if pending_report_intruder:
		intruder_reported_once = true

	var final_stars: int = 1
	if was_lethal:
		final_stars = _set_wanted_stars_to_swat()
	else:
		final_stars = _raise_wanted_stars_non_lethal()

	call_timer = 0.0
	pending_report_target = null
	pending_report_lethal = false
	pending_report_self_wakeup = false
	pending_report_intruder = false
	_update_call_billboard()

	var pos_now: Vector3 = _safe_world_pos()
	_play_sfx_3d("police_siren", pos_now, -2.0)
	_broadcast_police_dispatch(pos_now, final_stars, was_lethal)
	police_call_completed.emit(self, final_stars, was_lethal, reported_body)

	if role in [NPCRole.GUARD, NPCRole.POLICE, NPCRole.SWAT] and current_target_player != null and is_instance_valid(current_target_player):
		_set_state(State.COMBAT_CHASE)
	else:
		_set_state(State.ALERT_PATROL)


func _update_call_billboard() -> void:
	if call_billboard_root == null:
		return
	var show_call: bool = (state == State.CALLING_POLICE_5S)
	var show_cuff: bool = is_handcuffing and not is_incapacitated()
	var show_shout: bool = (_shout_banner_timer > 0.0 and not _shout_banner_text.is_empty() and not is_incapacitated())
	var active: bool = show_call or show_cuff or show_shout
	call_billboard_root.visible = active
	if not active:
		return

	var ratio: float = 0.0
	if show_call:
		ratio = get_call_progress_ratio()
		if call_label_3d != null:
			var remain: float = maxf(0.0, call_duration_seconds - call_timer)
			if _call_fumble_flash_timer > 0.0:
				call_label_3d.modulate = Color(1.0, 0.82, 0.20, 1.0)
				call_label_3d.text = "TUỘT ĐIỆN THOẠI! %.1fs" % remain
			elif show_shout:
				call_label_3d.modulate = Color(1.0, 0.34, 0.14, 1.0)
				call_label_3d.text = "%s GỌI CS %.1fs" % [_shout_banner_text, remain]
			else:
				call_label_3d.modulate = Color(1.0, 0.28, 0.20, 1.0)
				call_label_3d.text = "GỌI CẢNH SÁT %.1fs" % remain
	elif show_cuff:
		ratio = get_handcuff_progress_ratio()
		if call_label_3d != null:
			var cuff_remain: float = maxf(0.0, handcuff_windup_duration - handcuff_windup_timer)
			call_label_3d.modulate = Color(0.35, 0.78, 1.0, 1.0)
			call_label_3d.text = "ĐANG TRA CÒNG %.1fs" % cuff_remain
	elif show_shout:
		ratio = 1.0
		if call_label_3d != null:
			call_label_3d.modulate = Color(1.0, 0.42, 0.14, 1.0)
			call_label_3d.text = _shout_banner_text

	if call_bar_fill_pivot != null:
		call_bar_fill_pivot.scale.x = maxf(ratio, 0.001)
		call_bar_fill_pivot.position.x = -0.5 * (1.0 - ratio)


func _update_suspicion_billboard() -> void:
	if suspicion_billboard_root == null:
		return
	var show_susp: bool = (
		not is_incapacitated()
		and not is_being_carried
		and not is_handcuffing
		and state not in [State.SLEEPING, State.CALLING_POLICE_5S, State.COMBAT_CHASE]
		and suspicion_level > 0.08
		and suspicion_level < 1.0
	)
	suspicion_billboard_root.visible = show_susp
	if not show_susp:
		return

	var r: float = get_suspicion_ratio()
	var col: Color = Color(1.0, 0.90, 0.18, 0.96).lerp(Color(1.0, 0.32, 0.10, 1.0), r)
	if suspicion_qmark_label != null:
		suspicion_qmark_label.modulate = col
	if suspicion_bar_fill_mat != null:
		suspicion_bar_fill_mat.albedo_color = col
	if suspicion_bar_fill_pivot != null:
		suspicion_bar_fill_pivot.scale.x = maxf(r, 0.001)
		suspicion_bar_fill_pivot.position.x = -0.26 * (1.0 - r)


func drop_pursuit_and_return_to_patrol() -> void:
	cancel_handcuff_windup()
	current_target_player = null
	has_threat_pos = false
	lost_los_timer = 0.0
	suspicion_level = 0.0
	_had_swat_los = false
	swat_aim_timer = swat_aim_delay_duration
	if not _resolved_waypoints.is_empty():
		var best_idx: int = 0
		var best_d: float = INF
		for i: int in range(_resolved_waypoints.size()):
			var d: float = _spawn_origin.distance_to(_resolved_waypoints[i])
			if d < best_d:
				best_d = d
				best_idx = i
		_waypoint_index = best_idx
	_set_state(State.ALERT_PATROL)
	_update_suspicion_billboard()


## Combat Chase, 6.5s Lose-Sight Give-Up, Guard Leash, SWAT 0.45s Aim Delay & 1.8s Handcuff Windup

func _process_combat_chase(delta: float) -> void:
	# Guard property leash: Rich House guards drop aggro and walk home if pulled > 26m from spawn!
	if role == NPCRole.GUARD and _safe_world_pos().distance_to(_spawn_origin) > guard_leash_distance:
		drop_pursuit_and_return_to_patrol()
		return

	# Validate current target; re-acquire ONLY visible non-hidden active players!
	if current_target_player == null or not is_instance_valid(current_target_player) or _is_player_jailed(current_target_player):
		cancel_handcuff_windup()
		current_target_player = _find_nearest_visible_active_player(vision_range)

	if current_target_player == null:
		_had_swat_los = false
		swat_aim_timer = swat_aim_delay_duration
		if has_threat_pos:
			lost_los_timer += delta
			if lost_los_timer >= pursuit_give_up_seconds:
				drop_pursuit_and_return_to_patrol()
				return
			var dist_last: float = _move_toward_point(last_known_threat_pos, chase_speed, delta)
			if dist_last <= 1.15 and visual_root != null:
				visual_root.rotation.y += 2.2 * delta
		else:
			drop_pursuit_and_return_to_patrol()
		return

	var target_hidden: bool = _is_player_hidden_in_spot(current_target_player)
	var has_los: bool = (not target_hidden) and _has_clear_line_of_fire(current_target_player)
	if has_los:
		lost_los_timer = 0.0
		suspicion_level = 1.0
		last_known_threat_pos = current_target_player.global_position
		has_threat_pos = true
	else:
		cancel_handcuff_windup()
		_had_swat_los = false
		swat_aim_timer = swat_aim_delay_duration
		lost_los_timer += delta
		# NEVER update last_known_threat_pos while out of sight (zero wallhack tracking)!
		if lost_los_timer >= pursuit_give_up_seconds:
			drop_pursuit_and_return_to_patrol()
			return
		if has_threat_pos:
			var d_last: float = _move_toward_point(last_known_threat_pos, chase_speed, delta)
			if d_last <= 1.15 and visual_root != null:
				visual_root.rotation.y += 2.2 * delta
		else:
			drop_pursuit_and_return_to_patrol()
		return

	var target_pos: Vector3 = current_target_player.global_position
	var dist_to_player: float = global_position.distance_to(target_pos)
	var player_downed: bool = _is_player_downed_crawling(current_target_player)

	# Always smoothly turn visual_root toward visible target (even when move_spd == 0.0!)
	_face_world_point(target_pos, 11.5, delta)

	# Police & SWAT use a 1.8s Handcuff Windup at <= 1.65m so Solo players can Medkit self-revive!
	if player_downed:
		if role in [NPCRole.POLICE, NPCRole.SWAT]:
			if dist_to_player <= arrest_range:
				_move_toward_point(global_position, 0.0, delta)
				_face_world_point(target_pos, 12.0, delta)
				if not is_handcuffing or handcuff_target_player != current_target_player:
					start_handcuff_windup(current_target_player)
				if advance_handcuff_windup(delta):
					current_target_player = null
				return
			else:
				if is_handcuffing and dist_to_player > arrest_range + 0.25:
					cancel_handcuff_windup()
				_move_toward_point(target_pos, chase_speed, delta)
				return
		else:
			cancel_handcuff_windup()
			var next_standing: Node3D = _find_nearest_visible_standing_player(vision_range)
			if next_standing != null:
				current_target_player = next_standing
			else:
				_set_state(State.ALERT_PATROL)
			return

	# Target is standing -> ensure any active handcuff windup is canceled!
	if is_handcuffing:
		cancel_handcuff_windup()

	var aligned_to_fire: bool = is_facing_world_point(target_pos, 22.0)

	match role:
		NPCRole.SWAT:
			if not _had_swat_los:
				_had_swat_los = true
				swat_aim_timer = swat_aim_delay_duration
			if swat_aim_timer > 0.0:
				swat_aim_timer = maxf(0.0, swat_aim_timer - delta)

			if dist_to_player <= 20.0:
				if dist_to_player > 8.5:
					_move_toward_point(target_pos, chase_speed * 0.65, delta)
				else:
					_move_toward_point(global_position, 0.0, delta)
				_face_world_point(target_pos, 12.5, delta)
				if swat_aim_timer <= 0.0 and attack_cooldown_timer <= 0.0 and aligned_to_fire:
					attack_cooldown_timer = 0.72
					_recoil_kick_timer = 0.14
					_play_sfx_3d("shot_ak47", _get_weapon_muzzle_world_pos(), -2.5)
					_fire_npc_projectile(NPCProjectile3D.ProjectileKind.SWAT_RIFLE_BULLET, current_target_player)
			else:
				_move_toward_point(target_pos, chase_speed, delta)
		NPCRole.POLICE:
			if dist_to_player <= 2.10:
				_move_toward_point(target_pos, chase_speed * 0.35, delta)
				_face_world_point(target_pos, 13.5, delta)
				if attack_cooldown_timer <= 0.0 and aligned_to_fire:
					attack_cooldown_timer = 1.10
					_melee_swing_timer = 0.28
					_play_sfx_3d("melee_swing", _safe_world_pos(), -3.0)
					_damage_player(current_target_player, 24.0, "police_baton")
			elif dist_to_player <= 7.2:
				_move_toward_point(target_pos, chase_speed * 0.85, delta)
				_face_world_point(target_pos, 12.5, delta)
				if attack_cooldown_timer <= 0.0 and aligned_to_fire:
					attack_cooldown_timer = 2.20
					_recoil_kick_timer = 0.14
					_play_sfx_3d("taser_zap", _get_weapon_muzzle_world_pos(), -2.0)
					_fire_npc_projectile(NPCProjectile3D.ProjectileKind.TASER_DART, current_target_player)
			else:
				_move_toward_point(target_pos, chase_speed, delta)
		NPCRole.GUARD:
			if dist_to_player <= 2.10:
				_move_toward_point(target_pos, chase_speed * 0.35, delta)
				_face_world_point(target_pos, 13.5, delta)
				if attack_cooldown_timer <= 0.0 and aligned_to_fire:
					attack_cooldown_timer = 1.15
					_melee_swing_timer = 0.28
					_play_sfx_3d("melee_swing", _safe_world_pos(), -3.0)
					_damage_player(current_target_player, 24.0, "guard_baton")
			else:
				_move_toward_point(target_pos, chase_speed, delta)
		_:
			_set_state(State.ALERT_PATROL)


func start_handcuff_windup(player: Node3D) -> bool:
	if player == null or not is_instance_valid(player) or is_incapacitated():
		return false
	if role not in [NPCRole.POLICE, NPCRole.SWAT]:
		return false
	if not _is_player_downed_crawling(player) or _is_player_jailed(player):
		return false
	is_handcuffing = true
	handcuff_target_player = player
	handcuff_windup_timer = 0.0
	_play_sfx_3d("cuff_ratchet", _safe_world_pos(), -2.5)
	_update_call_billboard()
	handcuff_windup_started.emit(self, player)
	return true


func advance_handcuff_windup(delta: float) -> bool:
	if not is_handcuffing:
		return false
	if is_incapacitated() or handcuff_target_player == null or not is_instance_valid(handcuff_target_player):
		cancel_handcuff_windup()
		return false
	# Cancel immediately if player used Medkit to self-revive or escaped range!
	if not _is_player_downed_crawling(handcuff_target_player) or _is_player_jailed(handcuff_target_player):
		cancel_handcuff_windup()
		return false
	if is_inside_tree() and handcuff_target_player.is_inside_tree():
		if global_position.distance_to(handcuff_target_player.global_position) > arrest_range + 0.35:
			cancel_handcuff_windup()
			return false

	handcuff_windup_timer += maxf(delta, 0.0)
	_update_call_billboard()
	if handcuff_windup_timer >= handcuff_windup_duration:
		var target_to_arrest: Node3D = handcuff_target_player
		is_handcuffing = false
		handcuff_windup_timer = 0.0
		handcuff_target_player = null
		_update_call_billboard()
		return try_handcuff_player(target_to_arrest)
	return false


func cancel_handcuff_windup() -> void:
	if not is_handcuffing and handcuff_windup_timer <= 0.0:
		return
	var was_active: bool = is_handcuffing
	is_handcuffing = false
	handcuff_windup_timer = 0.0
	handcuff_target_player = null
	_update_call_billboard()
	if was_active:
		handcuff_windup_canceled.emit(self)


func get_handcuff_progress_ratio() -> float:
	if handcuff_windup_duration <= 0.001:
		return 1.0
	return clampf(handcuff_windup_timer / handcuff_windup_duration, 0.0, 1.0)


func try_handcuff_player(player: Node3D) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if is_incapacitated():
		return false
	if role not in [NPCRole.POLICE, NPCRole.SWAT]:
		return false
	if not _is_player_downed_crawling(player):
		return false
	if _is_player_jailed(player):
		return false

	is_handcuffing = false
	handcuff_windup_timer = 0.0
	handcuff_target_player = null
	_update_call_billboard()
	_play_sfx_3d("cuff_ratchet", _safe_world_pos(), -1.5)

	var station: Node = _find_police_station()
	if station != null and station.has_method("arrest_player"):
		station.call("arrest_player", player)
		player_handcuffed.emit(self, player)
		return true

	var peer_id: int = _extract_player_peer_id(player)
	var pps: Node = get_tree().root.get_node_or_null("PlayerProfileStore") if is_inside_tree() else null
	if pps != null and pps.has_method("confiscate_all_player_gear"):
		pps.call("confiscate_all_player_gear", peer_id)
	if player.has_method("set_cuffed_in_jail"):
		player.call("set_cuffed_in_jail", _safe_world_pos())
	player_handcuffed.emit(self, player)
	return true


## Combat / Damage / KO / Zip-Tie / Carry APIs

func take_weapon_hit(hit_info: Dictionary = {}) -> Dictionary:
	_ensure_structure()
	sync_hitboxes_to_visuals()
	var hit_pos_var: Variant = hit_info.get("position", hit_info.get("hit_pos", null))
	if hit_pos_var is Vector3 and head_hitbox != null:
		var hp_vec: Vector3 = hit_pos_var as Vector3
		var head_wpos: Vector3 = head_hitbox.global_position if head_hitbox.is_inside_tree() else (_safe_world_pos() + head_hitbox.position)
		if hp_vec.distance_to(head_wpos) <= 0.28 or (not is_incapacitated() and hp_vec.y >= _safe_world_pos().y + 1.38):
			return head_hitbox.take_weapon_hit(hit_info)
	if body_hitbox != null:
		return body_hitbox.take_weapon_hit(hit_info)
	return {"handled": false}


func apply_vehicle_impact(
	impulse: Vector3 = Vector3.ZERO,
	damage: float = 85.0,
	by_peer_id: int = 1,
	vehicle_node: Node = null
) -> Dictionary:
	if is_being_carried:
		return {"handled": false, "being_carried": true}
	if _vehicle_impact_cooldown > 0.0:
		return {
			"handled": true,
			"cooldown": true,
			"state": state,
			"knocked_out": is_knocked_out(),
			"eliminated": is_eliminated(),
		}

	_grant_brief_hitting_vehicle_exception(vehicle_node)

	if should_forward_client_action_to_host():
		_vehicle_impact_cooldown = 0.45
		if _can_send_rpc():
			_rpc_request_vehicle_impact.rpc_id(1, impulse, damage, by_peer_id)
		return {
			"handled": true,
			"forwarded_to_host": true,
			"by_peer_id": by_peer_id,
		}

	return _apply_vehicle_impact_authoritative(impulse, damage, by_peer_id)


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


func _apply_vehicle_impact_authoritative(
	impulse: Vector3,
	damage: float,
	by_peer_id: int
) -> Dictionary:
	_ensure_structure()
	_vehicle_impact_cooldown = 0.45
	var pos: Vector3 = _safe_world_pos()
	var horiz := Vector3(impulse.x, 0.0, impulse.z)
	if horiz.length_squared() < 0.04:
		var fb: Basis = global_transform.basis if is_inside_tree() else transform.basis
		var fallback_dir := Vector3(fb.z.x, 0.0, fb.z.z)
		horiz = (fallback_dir.normalized() if fallback_dir.length_squared() > 0.001 else Vector3.BACK) * 5.0
	var up_y: float = maxf(impulse.y, clampf(horiz.length() * 0.35, 1.35, 2.50))
	var launch_impulse := Vector3(horiz.x, up_y, horiz.z)
	var eff_dmg: float = maxf(damage, 0.0)
	var was_conscious: bool = not is_incapacitated()

	_play_vehicle_impact_sfx(pos)
	trigger_hit_flinch(pos + Vector3(0.0, 0.95, 0.0), false, false)

	if is_eliminated():
		apply_ragdoll_impulse(launch_impulse * 0.65)
	elif is_incapacitated_non_lethal():
		if eff_dmg >= 135.0 and horiz.length() >= 10.5:
			eliminate_npc(launch_impulse, by_peer_id, "vehicle_bumper")
		else:
			if state == State.KNOCKED_OUT:
				ko_recovery_timer = maxf(ko_recovery_timer, ko_duration_seconds)
			apply_ragdoll_impulse(launch_impulse * 0.75)
	else:
		_abort_hourly_household_routine()
		if has_riot_helmet:
			var swat_stun: float = maxf(eff_dmg * 1.45, 125.0)
			apply_non_lethal_stun_damage(swat_stun, launch_impulse, by_peer_id, "vehicle_bumper", true)
		elif eff_dmg >= 185.0:
			eliminate_npc(launch_impulse, by_peer_id, "vehicle_bumper")
		elif eff_dmg >= 28.0 or horiz.length() >= 2.6:
			knockout_npc(launch_impulse, ko_duration_seconds, by_peer_id, "vehicle_bumper")
		else:
			apply_non_lethal_stun_damage(maxf(eff_dmg, 45.0), launch_impulse, by_peer_id, "vehicle_bumper", true)

	_emit_vehicle_impact_noise(pos, 18.0, by_peer_id)

	var stars_after: int = _get_wanted_stars()
	if was_conscious:
		_record_game_session_stat("times_spotted", 1.0)
		if is_eliminated() or is_station_officer:
			stars_after = _set_wanted_stars_to_swat()
			_broadcast_police_dispatch(pos, stars_after, true)
		else:
			if stars_after < 2:
				stars_after = _raise_wanted_stars_non_lethal()
			_broadcast_police_dispatch(pos, stars_after, false)
	elif is_eliminated():
		stars_after = _set_wanted_stars_to_swat()
		_broadcast_police_dispatch(pos, stars_after, true)

	sync_hitboxes_to_visuals()
	vehicle_impact_received.emit(self, launch_impulse, eff_dmg, by_peer_id)
	return {
		"handled": true,
		"weapon_id": "vehicle_bumper",
		"by_peer_id": by_peer_id,
		"state": state,
		"hp": hp,
		"ko_hp": ko_hp,
		"knocked_out": is_knocked_out(),
		"eliminated": is_eliminated(),
		"wanted_stars": stars_after,
	}


func _grant_brief_hitting_vehicle_exception(vehicle_node: Node) -> void:
	if vehicle_node == null or not (vehicle_node is PhysicsBody3D) or not is_instance_valid(vehicle_node):
		return
	var v_body: PhysicsBody3D = vehicle_node as PhysicsBody3D
	add_collision_exception_with(v_body)
	if is_inside_tree() and get_tree() != null:
		var weak_self: WeakRef = weakref(self)
		var weak_v: WeakRef = weakref(v_body)
		get_tree().create_timer(0.45).timeout.connect(func() -> void:
			var s_obj: Object = weak_self.get_ref()
			var v_obj: Object = weak_v.get_ref()
			if s_obj is PhysicsBody3D and is_instance_valid(s_obj) and v_obj is PhysicsBody3D and is_instance_valid(v_obj):
				(s_obj as PhysicsBody3D).remove_collision_exception_with(v_obj as PhysicsBody3D)
		)


func _play_vehicle_impact_sfx(pos: Vector3) -> void:
	if is_inside_tree():
		var sfx: Node = get_tree().root.get_node_or_null("SfxManager")
		if sfx != null and "sfx_streams" in sfx and (sfx.get("sfx_streams") as Dictionary).has("vehicle_npc_impact"):
			_play_sfx_3d("vehicle_npc_impact", pos, 0.5)
	_play_sfx_3d("ragdoll_body_thud", pos, -0.5)


func _emit_vehicle_impact_noise(pos: Vector3, radius: float, source_peer_id: int) -> void:
	if not is_inside_tree():
		return
	var nb: Node = get_tree().root.get_node_or_null("NoiseBus")
	if nb != null and nb.has_method("emit_noise"):
		nb.call("emit_noise", pos, radius, "vehicle_impact", source_peer_id)


func is_combat_staggered() -> bool:
	return _combat_stagger_timer > 0.0 and not is_incapacitated()


func get_combat_stagger_speed_multiplier() -> float:
	if _combat_stagger_timer <= 0.0 or is_incapacitated():
		return 1.0
	var fade: float = clampf(_combat_stagger_timer / maxf(_combat_stagger_duration, 0.15), 0.35, 1.0)
	return clampf(1.0 - (_combat_stagger_slow_ratio * fade), 0.20, 1.0)


func is_unaware_for_backstab(attacker_pos: Vector3 = Vector3.INF, weapon_id: String = "") -> bool:
	if is_incapacitated():
		return false
	if immune_to_cheap_melee_ko and (weapon_id.is_empty() or weapon_id in ["fists", "bat", "pan", "crowbar"]):
		return false
	if state in [State.CALLING_POLICE_5S, State.COMBAT_CHASE] or current_target_player != null or suspicion_level >= 0.85:
		return false
	if state == State.SLEEPING:
		return true
	var self_pos: Vector3 = _safe_world_pos()
	var npc_fwd: Vector3 = Vector3.FORWARD
	if visual_root != null:
		var b: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
		var f := Vector3(-b.z.x, 0.0, -b.z.z)
		if f.length_squared() > 0.0004:
			npc_fwd = f.normalized()
	if attacker_pos != Vector3.INF:
		var to_att := Vector3(attacker_pos.x - self_pos.x, 0.0, attacker_pos.z - self_pos.z)
		if to_att.length_squared() > 0.0004:
			var to_att_dir: Vector3 = to_att.normalized()
			if npc_fwd.dot(to_att_dir) <= 0.08:
				return true
			if suspicion_level < 0.65 and npc_fwd.dot(to_att_dir) < cos(deg_to_rad(vision_fov_deg * 0.5)):
				return true
			return false
	return suspicion_level < 0.55


func can_be_backstabbed(attacker_pos: Vector3 = Vector3.INF, weapon_id: String = "") -> bool:
	return is_unaware_for_backstab(attacker_pos, weapon_id)


func apply_combat_stagger(
	duration: float = 0.85,
	slow_ratio: float = 0.60,
	knockback_dir: Vector3 = Vector3.ZERO,
	interrupt_call_sec: float = 1.05
) -> Dictionary:
	if is_incapacitated():
		return {"handled": false, "incapacitated": true}
	_visual_pose_settled = false
	cancel_handcuff_windup()

	var eff_dur: float = clampf(duration, 0.15, 2.50)
	var eff_slow: float = clampf(slow_ratio, 0.25, 0.85)
	_combat_stagger_timer = maxf(_combat_stagger_timer, eff_dur)
	_combat_stagger_duration = maxf(_combat_stagger_duration, eff_dur)
	_combat_stagger_slow_ratio = maxf(_combat_stagger_slow_ratio, eff_slow)
	_hit_flinch_timer = maxf(_hit_flinch_timer, 0.24)

	var flat_kb := Vector3(knockback_dir.x, 0.0, knockback_dir.z)
	if flat_kb.length_squared() > 0.0004:
		_apply_standing_hit_stagger(flat_kb)
		_panic_vel_horiz *= 0.30
		if visual_root != null:
			var b: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
			var fwd := Vector3(-b.z.x, 0.0, -b.z.z).normalized()
			var right := Vector3(b.x.x, 0.0, b.x.z).normalized()
			var kb_n: Vector3 = flat_kb.normalized()
			_stumble_lean_dir_local = Vector2(
				clampf(-kb_n.dot(fwd), -1.0, 1.0),
				clampf(-kb_n.dot(right), -1.0, 1.0)
			)
	else:
		_stumble_lean_dir_local = Vector2(0.85, 0.35 * _hit_flinch_roll_sign)

	var call_interrupted: bool = false
	var applied_pushback: float = 0.0
	var now_msec: int = Time.get_ticks_msec()
	if state == State.CALLING_POLICE_5S and interrupt_call_sec > 0.0:
		if (now_msec - _last_call_interrupt_msec) >= 60:
			_last_call_interrupt_msec = now_msec
			_last_call_interrupt_requested = interrupt_call_sec
			var prev_call_t: float = call_timer
			call_timer = maxf(0.0, call_timer - interrupt_call_sec)
			applied_pushback = maxf(0.0, prev_call_t - call_timer)
			call_interrupted = true
			_call_fumble_flash_timer = 0.42
			_update_call_billboard()
			var fumble_pos: Vector3 = _safe_world_pos() + Vector3(0.0, 1.25, 0.0)
			_play_sfx_3d("phone_fumble", fumble_pos, -1.2)
			var fx_p: Node = _get_projectile_container()
			if fx_p != null and fx_p.is_inside_tree():
				NPCProjectile3D.spawn_impact_spark(fx_p, fumble_pos, Vector3.UP, true)
		else:
			# Same-hit upgrade window (<60ms): top up remaining Heavy/Shove pushback without double-pushing!
			call_interrupted = true
			if interrupt_call_sec > _last_call_interrupt_requested + 0.001:
				var extra_push: float = interrupt_call_sec - _last_call_interrupt_requested
				_last_call_interrupt_requested = interrupt_call_sec
				var prev_call_t2: float = call_timer
				call_timer = maxf(0.0, call_timer - extra_push)
				applied_pushback = maxf(0.0, prev_call_t2 - call_timer)
				_update_call_billboard()

	if _can_send_rpc() and multiplayer.is_server():
		_rpc_sync_combat_stagger.rpc(eff_dur, eff_slow, flat_kb, call_timer, call_interrupted)

	combat_stagger_applied.emit(self, eff_dur, eff_slow, applied_pushback)
	return {
		"handled": true,
		"staggered": true,
		"duration": eff_dur,
		"slow_ratio": eff_slow,
		"call_interrupted": call_interrupted,
		"call_timer": call_timer,
	}


func receive_shove_impact(
	shove_dir: Vector3,
	attacker_peer_id: int = 1,
	from_behind: bool = false
) -> Dictionary:
	if is_being_carried:
		return {"handled": false, "being_carried": true}
	if is_incapacitated():
		apply_ragdoll_impulse(shove_dir * 2.2)
		return {"handled": true, "already_incapacitated": true, "state": state}

	if should_forward_client_action_to_host():
		if _can_send_rpc():
			_rpc_request_shove_impact.rpc_id(1, shove_dir, attacker_peer_id, from_behind)
		return {"handled": true, "forwarded_to_host": true}

	var flat_dir := Vector3(shove_dir.x, 0.0, shove_dir.z)
	if flat_dir.length_squared() < 0.0004:
		flat_dir = Vector3.BACK
	else:
		flat_dir = flat_dir.normalized()

	var eff_behind: bool = from_behind
	if not eff_behind and visual_root != null:
		var b: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
		var npc_fwd := Vector3(-b.z.x, 0.0, -b.z.z)
		if npc_fwd.length_squared() > 0.0004 and npc_fwd.normalized().dot(flat_dir) >= 0.15:
			eff_behind = true

	var pos: Vector3 = _safe_world_pos()
	_abort_hourly_household_routine()
	if state == State.SLEEPING:
		wake_up_permanently(pos, "shove")

	# Armored SWAT shove resistance: 0.40s brief flinch + 2.0s diminished-return stagger immunity!
	if immune_to_cheap_melee_ko:
		_play_sfx_3d("armor_deflect", pos, -2.0)
		_play_sfx_3d("shove_thud", pos, -3.5)
		trigger_hit_flinch(pos + Vector3(0.0, 1.05, 0.0), false, true)
		if state != State.COMBAT_CHASE and not is_incapacitated():
			_react_to_non_fatal_attack(attacker_peer_id)
		if _swat_shove_dr_timer > 0.0:
			shove_impact_received.emit(self, flat_dir, attacker_peer_id, eff_behind)
			return {
				"handled": true,
				"staggered": false,
				"resisted_by_armor": true,
				"diminished_return_immune": true,
				"from_behind": eff_behind,
				"stagger_duration": 0.0,
				"slow_ratio": 0.0,
				"call_interrupted": false,
				"call_timer": call_timer,
				"state": state,
				"knocked_out": false,
			}
		_swat_shove_dr_timer = 2.0
		apply_combat_stagger(0.40, 0.35, flat_dir * 0.70, 0.0)
		shove_impact_received.emit(self, flat_dir, attacker_peer_id, eff_behind)
		return {
			"handled": true,
			"staggered": true,
			"resisted_by_armor": true,
			"diminished_return_immune": false,
			"from_behind": eff_behind,
			"stagger_duration": 0.40,
			"slow_ratio": 0.35,
			"call_interrupted": false,
			"call_timer": call_timer,
			"state": state,
			"knocked_out": false,
		}

	_play_sfx_3d("shove_thud", pos, -1.0)
	trigger_hit_flinch(pos + Vector3(0.0, 1.05, 0.0), false, has_riot_helmet)

	var stag_dur: float = 1.50 if eff_behind else 1.20
	var slow_r: float = 0.75 if eff_behind else 0.70
	var call_push: float = 1.45 if eff_behind else 1.30
	var kb_mag: float = 1.15 if eff_behind else 1.05
	var stag_res: Dictionary = apply_combat_stagger(stag_dur, slow_r, flat_dir * kb_mag, call_push)

	var chip_stun: float = 18.0 if eff_behind else 12.0
	ko_hp = maxf(1.0, ko_hp - chip_stun)
	if state not in [State.CALLING_POLICE_5S, State.COMBAT_CHASE] and not is_incapacitated():
		_react_to_non_fatal_attack(attacker_peer_id)

	shove_impact_received.emit(self, flat_dir, attacker_peer_id, eff_behind)
	return {
		"handled": true,
		"staggered": true,
		"resisted_by_armor": false,
		"from_behind": eff_behind,
		"stagger_duration": stag_dur,
		"slow_ratio": slow_r,
		"call_interrupted": bool(stag_res.get("call_interrupted", false)),
		"call_timer": call_timer,
		"state": state,
		"knocked_out": is_knocked_out(),
	}


func apply_shove_impact(shove_dir: Vector3, attacker_peer_id: int = 1, from_behind: bool = false) -> Dictionary:
	return receive_shove_impact(shove_dir, attacker_peer_id, from_behind)


func on_cheap_melee_deflected(impulse: Vector3, attacker_peer_id: int) -> void:
	_check_station_attack_escalation(false)
	_play_sfx_3d("armor_deflect", _safe_world_pos(), -3.0)
	if _swat_shove_dr_timer <= 0.0:
		_swat_shove_dr_timer = 2.0
		apply_combat_stagger(0.35, 0.30, impulse * 0.18, 0.0)
	if not is_incapacitated():
		_react_to_non_fatal_attack(attacker_peer_id)


func apply_non_lethal_stun_damage(
	stun_amount: float,
	impulse: Vector3 = Vector3.ZERO,
	attacker_peer_id: int = -1,
	weapon_id: String = "",
	bypass_cheap_melee_immunity: bool = false
) -> void:
	if state == State.ELIMINATED:
		return
	if immune_to_cheap_melee_ko and not bypass_cheap_melee_immunity:
		on_cheap_melee_deflected(impulse, attacker_peer_id)
		return

	_check_station_attack_escalation(false)
	_play_sfx_3d("hit_ko_thud", _safe_world_pos(), -2.5)

	if state == State.ZIP_TIED:
		apply_ragdoll_impulse(impulse * 0.5)
		return
	if state == State.KNOCKED_OUT:
		ko_recovery_timer = maxf(ko_recovery_timer, ko_duration_seconds)
		apply_ragdoll_impulse(impulse * 0.55)
		return

	has_woken_permanently = true
	ko_hp = maxf(0.0, ko_hp - maxf(stun_amount, 0.0))
	if ko_hp <= 0.0:
		knockout_npc(impulse, ko_duration_seconds, attacker_peer_id, weapon_id)
	else:
		var heavy_hit: bool = (stun_amount >= 62.0 or weapon_id in ["hammer", "bat", "pan", "crowbar"])
		apply_combat_stagger(
			1.05 if heavy_hit else 0.78,
			0.68 if heavy_hit else 0.55,
			impulse * 0.55,
			1.25 if heavy_hit else 0.95
		)
		_react_to_non_fatal_attack(attacker_peer_id)


func apply_lethal_damage(
	dmg_amount: float,
	impulse: Vector3 = Vector3.ZERO,
	attacker_peer_id: int = -1,
	weapon_id: String = ""
) -> void:
	if state == State.ELIMINATED:
		return
	_check_station_attack_escalation(true)
	_play_sfx_3d("hit_blade", _safe_world_pos(), -2.5)

	has_woken_permanently = true
	hp = maxf(0.0, hp - maxf(dmg_amount, 0.0))
	if hp <= 0.0:
		eliminate_npc(impulse, attacker_peer_id, weapon_id)
	else:
		var heavy_lethal: bool = (dmg_amount >= 65.0 or weapon_id in ["axe", "katana", "ak47", "silenced_pistol"])
		apply_combat_stagger(
			1.10 if heavy_lethal else 0.80,
			0.70 if heavy_lethal else 0.56,
			impulse * 0.58,
			1.35 if heavy_lethal else 1.00
		)
		if not is_incapacitated():
			_react_to_non_fatal_attack(attacker_peer_id)


func knockout_npc(
	impulse: Vector3 = Vector3.ZERO,
	duration: float = 60.0,
	_attacker_peer_id: int = -1,
	weapon_id: String = ""
) -> void:
	if state == State.ELIMINATED:
		return
	_check_station_attack_escalation(false)
	cancel_handcuff_windup()
	if state == State.CALLING_POLICE_5S:
		_cancel_police_call(true)

	has_woken_permanently = true
	_combat_stagger_timer = 0.0
	_combat_stagger_slow_ratio = 0.0
	_call_fumble_flash_timer = 0.0
	_free_ko_dizzy_stars()
	_was_ever_knocked_out = true
	ko_hp = 0.0
	if state == State.ZIP_TIED:
		apply_ragdoll_impulse(impulse * 0.5)
		return

	_play_sfx_3d("hit_ko_thud", _safe_world_pos(), -1.5)
	_investigating_open_door = null
	_ragdoll_wall_bounced = false
	_hit_stagger_timer = 0.0
	_hit_stagger_vel = Vector3.ZERO
	_combat_stagger_timer = 0.0
	_combat_stagger_slow_ratio = 0.0
	_call_fumble_flash_timer = 0.0
	ko_recovery_timer = maxf(duration, 0.1)
	is_heavy_carryable = true
	add_to_group("carryable_corpse")
	_set_state(State.KNOCKED_OUT)
	_set_ragdoll_pose(true, impulse)
	apply_ragdoll_impulse(impulse)
	_spawn_dropped_weapon_props(impulse)
	_ensure_ko_dizzy_stars()
	_update_ko_dizzy_stars(0.0)
	_update_physics_layers_for_state()
	_record_pure_ghost_violence("npc_ko", "npcs_knocked_out")
	_sync_major_state_to_peers(weapon_id)
	npc_knocked_out.emit(self, ko_recovery_timer)


func apply_ac_sleep_gas(duration: float = 60.0) -> bool:
	# Outdoor AC sleep gas affects indoor Civilians & Rich House Guards, NOT outdoor street Police/SWAT!
	if role not in [NPCRole.CIVILIAN, NPCRole.GUARD]:
		return false
	if state == State.ELIMINATED:
		return false

	cancel_handcuff_windup()
	if state == State.CALLING_POLICE_5S:
		_cancel_police_call(true)

	was_gassed_silently = true
	_combat_stagger_timer = 0.0
	_combat_stagger_slow_ratio = 0.0
	_call_fumble_flash_timer = 0.0
	_free_ko_dizzy_stars()
	_was_ever_knocked_out = true
	has_woken_permanently = true
	_investigating_open_door = null
	current_target_player = null
	has_threat_pos = false
	suspicion_level = 0.0
	lost_los_timer = 0.0

	if state == State.ZIP_TIED:
		return true
	if state == State.KNOCKED_OUT:
		ko_recovery_timer = maxf(ko_recovery_timer, maxf(duration, 1.0))
		return true

	ko_hp = 0.0
	ko_recovery_timer = maxf(duration, 1.0)
	is_heavy_carryable = true
	add_to_group("carryable_corpse")
	_play_sfx_3d("gas_hiss", _safe_world_pos(), -6.5)
	_set_state(State.KNOCKED_OUT)
	_set_ragdoll_pose(true, Vector3(0.18, 0.0, 0.35))
	_ensure_ko_dizzy_stars()
	_update_ko_dizzy_stars(0.0)
	_update_physics_layers_for_state()
	_sync_major_state_to_peers("ac_sleep_gas")
	npc_knocked_out.emit(self, ko_recovery_timer)
	return true


func eliminate_npc(
	impulse: Vector3 = Vector3.ZERO,
	_attacker_peer_id: int = -1,
	weapon_id: String = ""
) -> void:
	if state == State.ELIMINATED:
		apply_ragdoll_impulse(impulse * 0.4)
		return

	_check_station_attack_escalation(true)
	cancel_handcuff_windup()
	if state == State.CALLING_POLICE_5S:
		_cancel_police_call(true)

	if incident_reported_once and not was_reported_as_corpse:
		incident_reported_once = false

	_play_sfx_3d("hit_blade", _safe_world_pos(), -1.5)
	_investigating_open_door = null
	_ragdoll_wall_bounced = false
	_hit_stagger_timer = 0.0
	_hit_stagger_vel = Vector3.ZERO
	_combat_stagger_timer = 0.0
	_combat_stagger_slow_ratio = 0.0
	_call_fumble_flash_timer = 0.0
	_free_ko_dizzy_stars()
	_was_ever_knocked_out = true
	hp = 0.0
	ko_hp = 0.0
	ko_recovery_timer = 0.0
	is_heavy_carryable = true
	add_to_group("carryable_corpse")
	_set_state(State.ELIMINATED)
	_set_ragdoll_pose(true, impulse)
	apply_ragdoll_impulse(impulse)
	_spawn_dropped_weapon_props(impulse)
	_update_physics_layers_for_state()
	_record_pure_ghost_violence("npc_killed", "npcs_eliminated")
	_sync_major_state_to_peers(weapon_id)
	npc_eliminated.emit(self, weapon_id)


func _record_pure_ghost_violence(violence_kind: String, fallback_stat_key: String) -> void:
	if not is_inside_tree() or get_tree() == null or not is_network_authority():
		return
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs == null:
		return
	if gs.has_method("record_violence_or_destruction"):
		gs.call("record_violence_or_destruction", violence_kind, 1)
	elif gs.has_method("record_heist_stat"):
		gs.call("record_heist_stat", fallback_stat_key, 1.0)


func _recover_from_knockout() -> void:
	if state != State.KNOCKED_OUT or is_zip_tied:
		return
	if is_being_carried:
		end_carry(Vector3.ZERO)

	ko_hp = max_ko_hp
	is_heavy_carryable = false
	is_hidden_in_cover = false
	_cleanup_dropped_weapon_props()
	remove_from_group("carryable_corpse")
	_set_ragdoll_pose(false)
	_update_physics_layers_for_state()

	if not self_wakeup_reported_once:
		pending_report_target = null
		pending_report_lethal = false
		pending_report_self_wakeup = true
		pending_report_intruder = false
		call_timer = 0.0
		_pick_next_erratic_panic_point()
		_set_state(State.CALLING_POLICE_5S)
		_update_call_billboard()
		police_call_started.emit(self, false, null)
	else:
		_set_state(State.ALERT_PATROL)
	_sync_major_state_to_peers("")


func apply_ziptie(consume_from_peer_id: int = -1) -> bool:
	if state != State.KNOCKED_OUT:
		return false
	if consume_from_peer_id > 0:
		if not _try_consume_player_ziptie(consume_from_peer_id):
			return false

	if should_forward_client_action_to_host():
		_rpc_request_ziptie_on_host.rpc_id(1)

	is_zip_tied = true
	ko_recovery_timer = 0.0
	is_heavy_carryable = true
	_set_state(State.ZIP_TIED)
	if ziptie_visual != null:
		ziptie_visual.visible = true
	_set_ragdoll_pose(true, _last_ragdoll_impulse)
	_play_sfx_3d("cuff_ratchet", _safe_world_pos(), -3.0)
	_update_physics_layers_for_state()
	_sync_major_state_to_peers("")
	npc_zip_tied.emit(self)
	return true


func try_ziptie_by_player(player: Node) -> bool:
	if state != State.KNOCKED_OUT or player == null:
		return false
	var peer_id: int = _extract_player_peer_id(player)
	return apply_ziptie(peer_id)


func use_utility(player: Node = null) -> bool:
	return try_ziptie_by_player(player)


## Carry & Bush/Closet Hiding APIs (Gated by PlayerProfileStore.can_lift_heavy(peer_id))

func can_be_carried() -> bool:
	return is_incapacitated() and not is_being_carried


func can_player_carry(peer_id: int) -> bool:
	if not can_be_carried():
		return false
	return _check_can_lift_heavy(peer_id)


func try_pickup_body(peer_id: int, holder: Node3D = null) -> bool:
	if not can_be_carried():
		return false
	if not _check_can_lift_heavy(peer_id):
		return false
	is_being_carried = true
	carrier_node = holder
	set_hidden_in_cover(false)
	velocity = Vector3.ZERO
	_update_physics_layers_for_state()
	_play_sfx_3d("item_pickup", _safe_world_pos(), -3.0)
	if _can_send_rpc():
		_rpc_sync_carry_and_cover.rpc(true, false, _safe_world_pos())
	return true


func begin_carry(holder: Node3D, peer_id: int = -1) -> bool:
	var resolved_pid: int = peer_id if peer_id > 0 else _extract_player_peer_id(holder)
	return try_pickup_body(resolved_pid, holder)


func on_picked_up(holder: Node3D) -> bool:
	return begin_carry(holder)


func drop_body(drop_pos: Vector3, throw_impulse: Vector3 = Vector3.ZERO, hide_in_cover: bool = false) -> void:
	is_being_carried = false
	carrier_node = null
	if is_inside_tree():
		global_position = drop_pos
	else:
		position = drop_pos
	_update_physics_layers_for_state()
	apply_ragdoll_impulse(throw_impulse)
	if throw_impulse.length() >= 4.5:
		_play_sfx_3d("heavy_thud", drop_pos, -2.0)
		_emit_body_drop_noise(drop_pos, clampf(throw_impulse.length() * 1.15, 5.0, 14.0))
	var now_hidden: bool = hide_in_cover or _is_overlapping_hiding_spot()
	if now_hidden:
		set_hidden_in_cover(true)
	if _can_send_rpc():
		_rpc_sync_carry_and_cover.rpc(false, is_hidden_in_cover, drop_pos)


func end_carry(throw_impulse: Vector3 = Vector3.ZERO) -> void:
	drop_body(_safe_world_pos(), throw_impulse, false)


func on_dropped(throw_impulse: Vector3 = Vector3.ZERO) -> void:
	end_carry(throw_impulse)


func hide_body_in_cover(peer_id: int, cover_pos: Vector3 = Vector3.INF) -> bool:
	if not is_incapacitated():
		return false
	if not _check_can_lift_heavy(peer_id):
		return false
	is_being_carried = false
	carrier_node = null
	if cover_pos != Vector3.INF:
		if is_inside_tree():
			global_position = cover_pos
		else:
			position = cover_pos
	velocity = Vector3.ZERO
	_update_physics_layers_for_state()
	set_hidden_in_cover(true)
	if _can_send_rpc():
		_rpc_sync_carry_and_cover.rpc(false, true, _safe_world_pos())
	return true


func are_ko_dizzy_stars_visible() -> bool:
	return _ko_stars_root != null and is_instance_valid(_ko_stars_root) and _ko_stars_root.visible


func _ensure_ko_dizzy_stars() -> void:
	if _ko_stars_root != null and is_instance_valid(_ko_stars_root):
		return
	_ko_stars_root = Node3D.new()
	_ko_stars_root.name = "KODizzyStars"
	add_child(_ko_stars_root)

	var star_mat := StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	star_mat.albedo_color = Color(1.0, 0.86, 0.22, 0.92)

	var diamond_mesh := BoxMesh.new()
	diamond_mesh.size = Vector3(0.052, 0.052, 0.052)

	for i: int in range(3):
		var ang: float = float(i) * (TAU / 3.0)
		var star_mi := MeshInstance3D.new()
		star_mi.name = "KOStar_%d" % i
		star_mi.mesh = diamond_mesh
		star_mi.material_override = star_mat
		star_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		star_mi.visibility_range_end = 22.0
		star_mi.visibility_range_end_margin = 2.0
		star_mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		star_mi.position = Vector3(cos(ang) * 0.22, (float(i % 2) - 0.5) * 0.03, sin(ang) * 0.22)
		star_mi.rotation = Vector3(deg_to_rad(45.0), ang, deg_to_rad(35.0))
		_ko_stars_root.add_child(star_mi)


func _update_ko_dizzy_stars(delta: float) -> void:
	if _ko_stars_root == null or not is_instance_valid(_ko_stars_root):
		return
	var should_show: bool = (state == State.KNOCKED_OUT and not is_hidden_in_cover and not is_being_carried)
	_ko_stars_root.visible = should_show
	if not should_show:
		return
	if head_hitbox != null and head_hitbox.is_inside_tree() and is_inside_tree():
		_ko_stars_root.global_position = head_hitbox.global_position + Vector3(0.0, 0.27 + sin(_ko_stars_phase * 2.0) * 0.02, 0.0)
	else:
		_ko_stars_root.position = Vector3(0.0, 0.45, -0.85)
	if delta > 0.0 and (not Engine.is_in_physics_frame() or _get_min_observer_distance_sq() <= 529.0):
		_ko_stars_phase = fmod(_ko_stars_phase + delta * 2.8, TAU)
		_ko_stars_root.rotation.y = _ko_stars_phase


func _free_ko_dizzy_stars() -> void:
	if _ko_stars_root != null and is_instance_valid(_ko_stars_root):
		if _ko_stars_root.get_parent() != null:
			_ko_stars_root.get_parent().remove_child(_ko_stars_root)
		_ko_stars_root.free()
	_ko_stars_root = null


func set_hidden_in_cover(hidden: bool) -> void:
	_visual_pose_settled = false
	is_hidden_in_cover = hidden
	if visual_root != null:
		visual_root.scale = Vector3(0.75, 0.75, 0.75) if hidden else Vector3.ONE
	_update_ko_dizzy_stars(0.0)


func interact(player: Node = null) -> bool:
	if player is Node3D and is_incapacitated() and not is_being_carried:
		var pid: int = _extract_player_peer_id(player)
		return try_pickup_body(pid, player as Node3D)
	return false


func get_interaction_prompt(player: Node = null) -> String:
	if not is_incapacitated() or is_being_carried:
		return ""
	var pid: int = _extract_player_peer_id(player) if player != null else 1
	var can_lift: bool = _check_can_lift_heavy(pid)
	var lift_hint: String = "[E] Bế xác đem giấu" if can_lift else "Cần Skill Khuân Nặng Cấp 1 để bế xác"
	if state == State.KNOCKED_OUT and not is_zip_tied:
		return "%s | [F] Trói dây rút" % lift_hint
	return lift_hint


## Ping 5s Through-Wall Red Highlight

func apply_ping_highlight(duration: float = 5.0) -> void:
	ping_highlight_timer = maxf(duration, 0.1)
	is_ping_highlighted = true
	if _ping_overlay_material == null:
		_ping_overlay_material = StandardMaterial3D.new()
		_ping_overlay_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ping_overlay_material.no_depth_test = true
		_ping_overlay_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ping_overlay_material.albedo_color = Color(1.0, 0.14, 0.14, 0.55)
		_ping_overlay_material.grow = true
		_ping_overlay_material.grow_amount = 0.03
	if visual_root != null:
		_apply_material_overlay_recursive(visual_root, _ping_overlay_material)


func set_ping_highlighted(duration: float = 5.0) -> void:
	apply_ping_highlight(duration)


func _clear_ping_overlay() -> void:
	is_ping_highlighted = false
	if visual_root != null:
		_apply_material_overlay_recursive(visual_root, null)


func _apply_material_overlay_recursive(node: Node, mat: Material) -> void:
	if node is MeshInstance3D and node != ziptie_visual and node != laser_sight_beam:
		(node as MeshInstance3D).material_overlay = mat
	for child: Node in node.get_children():
		_apply_material_overlay_recursive(child, mat)


## State, Hitbox Masking & Ragdoll Helpers

func is_knocked_out() -> bool:
	return state == State.KNOCKED_OUT


func is_knocked_out_or_ziptied() -> bool:
	return state == State.KNOCKED_OUT or state == State.ZIP_TIED


func is_incapacitated_non_lethal() -> bool:
	return state == State.KNOCKED_OUT or state == State.ZIP_TIED


func is_eliminated() -> bool:
	return state == State.ELIMINATED


func is_incapacitated() -> bool:
	return state in [State.KNOCKED_OUT, State.ZIP_TIED, State.ELIMINATED]


func was_hit_by_shot_id(shot_id: int) -> bool:
	return _recent_shot_ids.has(shot_id)


func record_shot_id(shot_id: int) -> void:
	_recent_shot_ids.append(shot_id)
	if _recent_shot_ids.size() > 16:
		_recent_shot_ids.pop_front()


func apply_ragdoll_impulse(impulse: Vector3) -> void:
	_visual_pose_settled = false
	if impulse.length_squared() > 0.001:
		_last_ragdoll_impulse = impulse
	var scale_h: float = 0.92 if is_incapacitated() else 1.0
	var horiz: Vector3 = Vector3(impulse.x, 0.0, impulse.z) * scale_h
	if horiz.length() > 7.8:
		horiz = horiz.normalized() * 7.8
	var up_hop: float = clampf(impulse.y * 0.55, 0.0, 2.8)
	if is_incapacitated() and up_hop < 0.85 and horiz.length_squared() > 0.25 and _has_floor_below_point(_safe_world_pos()):
		up_hop = 1.05
	velocity += Vector3(horiz.x, up_hop, horiz.z)


func _apply_standing_hit_stagger(stagger_impulse: Vector3) -> void:
	var flat: Vector3 = Vector3(stagger_impulse.x, 0.0, stagger_impulse.z)
	if flat.length_squared() <= 0.0004:
		return
	if flat.length() > 1.15:
		flat = flat.normalized() * 1.15
	var now_ms: int = Time.get_ticks_msec()
	if (now_ms - _last_stagger_kb_msec) < 65:
		if flat.length_squared() > _hit_stagger_vel.length_squared():
			_hit_stagger_vel = flat
	else:
		_last_stagger_kb_msec = now_ms
		_hit_stagger_vel = flat
	_hit_stagger_timer = 0.22
	_hit_flinch_roll_sign = 1.0 if (flat.x + flat.z) >= 0.0 else -1.0
	var cur_h := Vector3(velocity.x, 0.0, velocity.z)
	var blended_h: Vector3 = cur_h * 0.30 + _hit_stagger_vel
	if blended_h.length() > 1.45:
		blended_h = blended_h.normalized() * 1.45
	velocity.x = blended_h.x
	velocity.z = blended_h.z


func get_dropped_weapon_prop() -> RigidBody3D:
	if _dropped_weapon_prop != null and is_instance_valid(_dropped_weapon_prop):
		return _dropped_weapon_prop
	return null


func _cleanup_dropped_weapon_props() -> void:
	_dropped_weapon_spawned = false
	if _dropped_weapon_prop != null and is_instance_valid(_dropped_weapon_prop):
		_dropped_weapon_prop.queue_free()
	_dropped_weapon_prop = null
	if _dropped_flashlight_prop != null and is_instance_valid(_dropped_flashlight_prop):
		_dropped_flashlight_prop.queue_free()
	_dropped_flashlight_prop = null


func _spawn_dropped_weapon_props(impulse: Vector3) -> void:
	if _dropped_weapon_spawned or role == NPCRole.CIVILIAN:
		return
	if not is_inside_tree():
		return
	var drop_parent: Node = get_parent()
	if drop_parent == null:
		return

	var w_glb: String = ""
	var w_kind: String = ""
	var w_box_size: Vector3 = Vector3(0.08, 0.08, 0.44)
	var w_mass: float = 1.4
	match role:
		NPCRole.GUARD:
			w_glb = NPC_BATON_GLB_PATH
			w_kind = "baton"
			w_box_size = Vector3(0.07, 0.07, 0.50)
			w_mass = 1.1
		NPCRole.POLICE:
			if _should_police_hold_baton():
				w_glb = NPC_BATON_GLB_PATH
				w_kind = "baton"
				w_box_size = Vector3(0.07, 0.07, 0.50)
				w_mass = 1.1
			else:
				w_glb = NPC_TASER_GLB_PATH
				w_kind = "taser"
				w_box_size = Vector3(0.08, 0.11, 0.24)
				w_mass = 0.85
		NPCRole.SWAT:
			w_glb = NPC_SWAT_RIFLE_GLB_PATH
			w_kind = "swat_rifle"
			w_box_size = Vector3(0.08, 0.16, 0.68)
			w_mass = 3.4
		_:
			return

	_dropped_weapon_spawned = true
	var spawn_origin: Vector3 = _safe_world_pos() + Vector3(0.24, 0.96, -0.18)
	if weapon_grip_socket != null and weapon_grip_socket.is_inside_tree():
		spawn_origin = weapon_grip_socket.global_position + Vector3(0.0, 0.08, 0.0)

	var rb := RigidBody3D.new()
	rb.name = "%s_DroppedWeapon" % name
	rb.add_to_group("npc_dropped_weapon")
	rb.collision_layer = 0
	rb.collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	rb.mass = w_mass
	rb.linear_damp = 1.15
	rb.angular_damp = 1.35
	var pmat := PhysicsMaterial.new()
	pmat.friction = 0.72
	pmat.bounce = 0.24
	rb.physics_material_override = pmat

	var cshape := CollisionShape3D.new()
	var box_sh := BoxShape3D.new()
	box_sh.size = w_box_size
	cshape.shape = box_sh
	rb.add_child(cshape)

	var vis_mesh: Node3D = _build_or_load_npc_weapon(w_glb, w_kind)
	vis_mesh.name = "DroppedWeaponMesh"
	rb.add_child(vis_mesh)

	drop_parent.add_child(rb)
	rb.global_position = spawn_origin
	var kb_dir: Vector3 = Vector3(impulse.x, 0.0, impulse.z)
	if kb_dir.length_squared() < 0.04:
		kb_dir = Vector3(0.65, 0.0, -0.55)
	else:
		kb_dir = kb_dir.normalized()
	var side_ortho: Vector3 = Vector3(-kb_dir.z, 0.0, kb_dir.x)
	rb.linear_velocity = kb_dir * clampf(impulse.length() * 0.42, 1.4, 3.8) + side_ortho * 0.85 + Vector3(0.0, 1.75, 0.0)
	rb.angular_velocity = Vector3(7.5, 4.2, -9.0)
	_dropped_weapon_prop = rb
	_play_sfx_3d("metal_clatter", spawn_origin, -3.5)

	var cleanup_timer: SceneTreeTimer = get_tree().create_timer(12.0)
	var weak_rb: WeakRef = weakref(rb)
	cleanup_timer.timeout.connect(func() -> void:
		var obj: Object = weak_rb.get_ref()
		if obj is Node and is_instance_valid(obj):
			(obj as Node).queue_free()
	)


func _set_ragdoll_pose(downed: bool, knockback_dir: Vector3 = Vector3.ZERO) -> void:
	if sleep_indicator_label != null and downed:
		sleep_indicator_label.visible = false
	if visual_root == null:
		return
	if _head_node == null and _left_arm_node == null:
		_cache_rig_nodes()

	if _ragdoll_settle_tween != null and _ragdoll_settle_tween.is_valid():
		_ragdoll_settle_tween.kill()
		_ragdoll_settle_tween = null

	if downed:
		if knockback_dir.length_squared() > 0.001:
			_last_ragdoll_impulse = knockback_dir
		var kb: Vector3 = knockback_dir if knockback_dir.length_squared() > 0.001 else _last_ragdoll_impulse
		var kb_flat: Vector3 = Vector3(kb.x, 0.0, kb.z)
		# Orient body sprawl along strong knockback direction while preserving pre-set yaw when impulse == ZERO!
		if knockback_dir.length_squared() > 0.25 and kb_flat.length_squared() > 0.04:
			visual_root.rotation.y = atan2(-kb_flat.x, -kb_flat.z) - rotation.y

		# Deterministic asymmetric limb sprawl seed per NPC + impact direction
		var seed_hash: int = abs(int(round(_spawn_origin.x * 37.0 + _spawn_origin.z * 73.0)) + int(role) * 19 + get_instance_id())
		var asym_a: float = float(seed_hash % 100) / 100.0
		var asym_b: float = float((seed_hash / 7) % 100) / 100.0
		var side_sign: float = 1.0 if (seed_hash % 2 == 0) else -1.0
		if kb_flat.length_squared() > 0.01 and absf(kb_flat.x) > 0.15:
			side_sign = 1.0 if kb_flat.x >= 0.0 else -1.0

		visual_root.rotation.x = deg_to_rad(-86.0)
		visual_root.rotation.z = deg_to_rad((6.5 + 3.0 * asym_a) * side_sign)
		visual_root.position.y = 0.14
		_clamp_ragdoll_head_clear_of_walls()

		if _torso_node != null:
			_torso_node.rotation = Vector3(
				deg_to_rad(-3.5 * asym_b),
				deg_to_rad((8.0 + 5.0 * asym_a) * side_sign),
				deg_to_rad((6.0 + 3.5 * asym_b) * side_sign)
			)
		if _head_node != null:
			_head_node.rotation = Vector3(
				deg_to_rad(-6.0 - 4.0 * asym_b),
				deg_to_rad((28.0 + 16.0 * asym_a) * side_sign),
				deg_to_rad((9.0 + 4.0 * asym_a) * side_sign)
			)

		if is_zip_tied:
			# Wrists bound behind back right at ZiptieVisual!
			if _left_arm_node != null:
				_left_arm_node.rotation = Vector3(deg_to_rad(-24.0), deg_to_rad(14.0), deg_to_rad(20.0))
			if _right_arm_node != null:
				_right_arm_node.rotation = Vector3(deg_to_rad(-24.0), deg_to_rad(-14.0), deg_to_rad(-20.0))
		else:
			# Splay arms naturally outward in the horizontal floor plane (local Y abduction + minimal X/Z so 0 upward antenna lift!)
			if _left_arm_node != null:
				_left_arm_node.rotation = Vector3(
					deg_to_rad(-6.0 - 8.0 * asym_a),
					deg_to_rad(-34.0 - 38.0 * asym_a),
					deg_to_rad(-8.0 - 10.0 * asym_b)
				)
			if _right_arm_node != null:
				_right_arm_node.rotation = Vector3(
					deg_to_rad(-5.0 - 9.0 * asym_b),
					deg_to_rad(30.0 + 42.0 * asym_b),
					deg_to_rad(7.0 + 11.0 * asym_a)
				)

		if _left_leg_node != null:
			_left_leg_node.rotation = Vector3(
				deg_to_rad(-6.0 - 8.0 * asym_a),
				deg_to_rad(-12.0 - 10.0 * asym_b),
				deg_to_rad(-6.0 - 8.0 * asym_b)
			)
		if _right_leg_node != null:
			_right_leg_node.rotation = Vector3(
				deg_to_rad(5.0 + 7.0 * asym_b),
				deg_to_rad(14.0 + 12.0 * asym_a),
				deg_to_rad(7.0 + 9.0 * asym_a)
			)

		# Crisp 0.18s settle bounce Tween keeping HeadHitbox/BodyHitbox synced on every tick!
		visual_root.position.z = 0.0
		if is_inside_tree() and get_tree() != null:
			_ragdoll_settle_tween = create_tween()
			_ragdoll_settle_tween.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
			_ragdoll_settle_tween.tween_method(_apply_ragdoll_bounce_y, 0.23, 0.14, 0.18)
	else:
		if _torso_node != null:
			_torso_node.rotation = Vector3.ZERO
		if _head_node != null:
			_head_node.rotation = Vector3.ZERO
		if _left_arm_node != null:
			_left_arm_node.rotation = Vector3.ZERO
		if _right_arm_node != null:
			_right_arm_node.rotation = Vector3.ZERO
		if _left_leg_node != null:
			_left_leg_node.rotation = Vector3.ZERO
		if _right_leg_node != null:
			_right_leg_node.rotation = Vector3.ZERO

		if state == State.SLEEPING and not has_woken_permanently:
			_apply_sleeping_mattress_transform()
		else:
			visual_root.rotation.x = 0.0
			visual_root.rotation.z = 0.0
			visual_root.position = Vector3.ZERO
		if ziptie_visual != null:
			ziptie_visual.visible = is_zip_tied
	_update_equipment_visibility()
	sync_hitboxes_to_visuals()


func _clamp_ragdoll_head_clear_of_walls() -> void:
	if visual_root == null or not is_inside_tree() or get_world_3d() == null:
		return
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return

	# Rotating local +Y by rotation.x = -86 deg tips the head forward along local -Z!
	# In world space, a Node3D with yaw = world_yaw has local -Z pointing along (-sin(world_yaw), 0, -cos(world_yaw))!
	var world_yaw: float = rotation.y + visual_root.rotation.y
	var head_dir: Vector3 = Vector3(-sin(world_yaw), 0.0, -cos(world_yaw))
	if head_dir.length_squared() < 0.001:
		head_dir = Vector3.FORWARD
	else:
		head_dir = head_dir.normalized()

	var probe_dist: float = 1.76
	var origin: Vector3 = global_position + Vector3(0.0, 0.35, 0.0)
	var wall_mask: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	var excl: Array[RID] = [get_rid()]

	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origin, origin + head_dir * probe_dist, wall_mask
	)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.exclude = excl
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return

	var hit_pt: Vector3 = hit["position"] as Vector3
	var hit_dist: float = Vector2(hit_pt.x - origin.x, hit_pt.z - origin.z).length()
	var needed_slide: float = probe_dist - hit_dist + 0.14

	# 1. Slide NPC feet inward away from the wall along -head_dir if clear behind feet!
	if needed_slide > 0.01:
		var back_q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			origin, origin - head_dir * (needed_slide + 0.36), wall_mask
		)
		back_q.collide_with_areas = false
		back_q.collide_with_bodies = true
		back_q.exclude = excl
		var back_hit: Dictionary = space.intersect_ray(back_q)
		var max_back: float = needed_slide
		if not back_hit.is_empty():
			var back_pt: Vector3 = back_hit["position"] as Vector3
			max_back = maxf(0.0, Vector2(back_pt.x - origin.x, back_pt.z - origin.z).length() - 0.36)
		if max_back > 0.01:
			var slide_step: float = minf(needed_slide, max_back)
			global_position -= head_dir * slide_step
			needed_slide -= slide_step
		var vel_into_wall: float = Vector3(velocity.x, 0.0, velocity.z).dot(head_dir)
		if vel_into_wall > 0.0:
			var clamped_v: Vector3 = Vector3(velocity.x, 0.0, velocity.z) - head_dir * (vel_into_wall * 1.25)
			velocity.x = clamped_v.x
			velocity.z = clamped_v.z

	# 2. If a tight corridor/alcove still blocks full 1.72m head span, rotate collapse yaw into the room's widest open direction!
	if needed_slide > 0.05:
		var best_yaw: float = world_yaw
		var best_free: float = hit_dist
		var new_origin: Vector3 = global_position + Vector3(0.0, 0.35, 0.0)
		for cand_deg: float in [180.0, 90.0, -90.0, 135.0, -135.0, 45.0, -45.0]:
			var cand_yaw: float = world_yaw + deg_to_rad(cand_deg)
			var cand_dir: Vector3 = Vector3(-sin(cand_yaw), 0.0, -cos(cand_yaw))
			var cq: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				new_origin, new_origin + cand_dir * probe_dist, wall_mask
			)
			cq.collide_with_areas = false
			cq.collide_with_bodies = true
			cq.exclude = excl
			var ch: Dictionary = space.intersect_ray(cq)
			var free_d: float = probe_dist if ch.is_empty() else Vector2((ch["position"] as Vector3).x - new_origin.x, (ch["position"] as Vector3).z - new_origin.z).length()
			if free_d > best_free + 0.08:
				best_free = free_d
				best_yaw = cand_yaw
				if free_d >= probe_dist - 0.02:
					break
		visual_root.rotation.y = wrapf(best_yaw - rotation.y, -PI, PI)


func _apply_ragdoll_bounce_y(y_pos: float) -> void:
	if visual_root == null or not is_incapacitated():
		return
	visual_root.position.y = y_pos
	sync_hitboxes_to_visuals()


func _apply_sleeping_mattress_transform() -> void:
	if visual_root == null:
		return
	visual_root.rotation.x = -PI * 0.5
	visual_root.rotation.z = 0.0
	# Jolt pushes CharacterBody3D onto top of SingleBed (local y ~ 0.567m); keep VisualRoot world y flush on mattress (~0.56m)!
	var elev_above_spawn: float = maxf(0.0, _safe_world_pos().y - _spawn_origin.y)
	visual_root.position.y = clampf(0.56 - elev_above_spawn, -0.08, 0.56)
	# Shift feet to foot of SingleBed (+0.78m South) so head (-1.65m along -Z) rests squarely on pillows (-0.87m) with 0mm headboard/WallNorth clip!
	visual_root.position.z = 0.78


func _update_sleep_visuals() -> void:
	var sleeping_now: bool = (state == State.SLEEPING and not has_woken_permanently and not is_incapacitated())
	if sleep_indicator_label != null:
		sleep_indicator_label.visible = sleeping_now
	if visual_root != null and not is_incapacitated():
		if sleeping_now:
			_apply_sleeping_mattress_transform()
		else:
			visual_root.rotation.x = 0.0
			visual_root.rotation.z = 0.0
			visual_root.position = Vector3.ZERO
	_update_equipment_visibility()
	sync_hitboxes_to_visuals()


func _animate_sleep_glyphs(delta: float) -> void:
	if sleep_indicator_label == null or not sleep_indicator_label.visible:
		return
	_sleep_bob_time += delta
	sleep_indicator_label.position.y = 1.34 + sin(_sleep_bob_time * 2.1) * 0.05
	if _sleep_z_small_1 != null:
		_sleep_z_small_1.position.y = 0.16 + sin(_sleep_bob_time * 2.1 + 1.1) * 0.03
	if _sleep_z_small_2 != null:
		_sleep_z_small_2.position.y = 0.30 + sin(_sleep_bob_time * 2.1 + 2.2) * 0.035


func trigger_hit_flinch(hit_pos: Vector3 = Vector3.INF, is_headshot: bool = false, armor_blocked: bool = false) -> void:
	_hit_flinch_timer = 0.20
	_hit_flinch_head = is_headshot
	var fx_parent: Node = _get_projectile_container()
	var spark_pos: Vector3 = hit_pos
	if spark_pos == Vector3.INF:
		if is_headshot and head_hitbox != null and head_hitbox.is_inside_tree():
			spark_pos = head_hitbox.global_position
		else:
			spark_pos = _safe_world_pos() + Vector3(0.0, 1.05, 0.0)
	if fx_parent != null and fx_parent.is_inside_tree():
		NPCProjectile3D.spawn_impact_spark(fx_parent, spark_pos, Vector3.UP, armor_blocked)


func sync_hitboxes_to_visuals() -> void:
	if visual_root == null:
		return
	if _head_node == null or _torso_node == null:
		_cache_rig_nodes()

	if is_inside_tree() and visual_root.is_inside_tree():
		var vis_xf: Transform3D = visual_root.global_transform
		var ortho_vis_basis: Basis = vis_xf.basis.orthonormalized()

		if head_hitbox != null and head_hitbox.is_inside_tree():
			if _head_node != null and _head_node.is_inside_tree():
				var h_xf: Transform3D = _head_node.global_transform
				var h_basis: Basis = h_xf.basis.orthonormalized()
				var h_origin: Vector3 = h_xf * Vector3(0.0, 0.21, 0.0)
				head_hitbox.global_transform = Transform3D(h_basis, h_origin)
			else:
				head_hitbox.global_transform = Transform3D(ortho_vis_basis, vis_xf * Vector3(0.0, 1.51, 0.0))

		if body_hitbox != null and body_hitbox.is_inside_tree():
			var b_origin: Vector3 = vis_xf * Vector3(0.0, 0.88, 0.0)
			body_hitbox.global_transform = Transform3D(ortho_vis_basis, b_origin)
	else:
		var local_vis_xf: Transform3D = visual_root.transform
		var local_ortho_basis: Basis = local_vis_xf.basis.orthonormalized()
		if head_hitbox != null:
			head_hitbox.transform = Transform3D(local_ortho_basis, local_vis_xf * Vector3(0.0, 1.51, 0.0))
		if body_hitbox != null:
			body_hitbox.transform = Transform3D(local_ortho_basis, local_vis_xf * Vector3(0.0, 0.88, 0.0))


func _update_procedural_limb_poses(delta: float, horiz_spd: float) -> void:
	if _head_node == null and _torso_node == null and _left_arm_node == null:
		_cache_rig_nodes()

	# Preserve articulated multi-limb ragdoll sprawl when incapacitated!
	if is_incapacitated():
		return

	if state == State.SLEEPING:
		if _left_leg_node != null:
			_left_leg_node.rotation = Vector3.ZERO
		if _right_leg_node != null:
			_right_leg_node.rotation = Vector3.ZERO
		if _left_arm_node != null:
			_left_arm_node.rotation = Vector3.ZERO
		if _right_arm_node != null:
			_right_arm_node.rotation = Vector3.ZERO
		if _torso_node != null:
			_torso_node.rotation = Vector3.ZERO
		if _head_node != null:
			_head_node.rotation = Vector3.ZERO
		return

	# 1. Hit-flinch, visible VisualRoot combat stumble lean & panic glance-back hesitation
	var flinch_ratio: float = clampf(_hit_flinch_timer / 0.22, 0.0, 1.0)
	var flinch_curve: float = sin(flinch_ratio * PI)
	var stumble_ratio: float = clampf(_combat_stagger_timer / maxf(_combat_stagger_duration, 0.20), 0.0, 1.0) if _combat_stagger_timer > 0.0 else 0.0
	if visual_root != null:
		if stumble_ratio > 0.001:
			var wobble: float = sin(_combat_stagger_timer * 14.0) * 0.22 * stumble_ratio
			visual_root.rotation.x = deg_to_rad(11.5) * _stumble_lean_dir_local.x * stumble_ratio
			visual_root.rotation.z = deg_to_rad(9.5) * (_stumble_lean_dir_local.y + wobble) * stumble_ratio
		else:
			visual_root.rotation.x = 0.0
			visual_root.rotation.z = 0.0
	if _torso_node != null:
		_torso_node.rotation.x = deg_to_rad(-17.0) * flinch_curve + deg_to_rad(10.0) * stumble_ratio
		_torso_node.rotation.y = deg_to_rad(11.0 * _hit_flinch_roll_sign) * flinch_curve
		_torso_node.rotation.z = deg_to_rad(7.5 * _hit_flinch_roll_sign) * flinch_curve
	if _head_node != null:
		var head_deg: float = -30.0 if _hit_flinch_head else -19.0
		_head_node.rotation.x = deg_to_rad(head_deg) * flinch_curve
		_head_node.rotation.z = deg_to_rad(9.0 * _hit_flinch_roll_sign) * flinch_curve
		if state == State.CALLING_POLICE_5S and _panic_hesitate_timer > 0.0:
			_head_node.rotation.y = deg_to_rad(52.0 * _hit_flinch_roll_sign)
		else:
			_head_node.rotation.y = 0.0

	# 2. Walk / Sprint leg stride cycle
	if horiz_spd > 0.08:
		_walk_cycle_phase = fmod(_walk_cycle_phase + delta * clampf(horiz_spd * 2.6, 0.5, 16.0), TAU)
	var stride_amp: float = clampf(horiz_spd / 3.8, 0.0, 1.0) * deg_to_rad(32.0)
	var leg_wave: float = sin(_walk_cycle_phase) * stride_amp

	if _left_leg_node != null:
		_left_leg_node.rotation.x = leg_wave
	if _right_leg_node != null:
		_right_leg_node.rotation.x = -leg_wave

	# Wall/Vehicle-hull arm tuck: prevent outstretched flashlight/weapon arms from ever poking through 14cm TeamVan3D steel walls!
	var arm_tuck: float = _compute_front_wall_arm_tuck_ratio()

	# 3. LeftArm pose (Guard/Police/Power-Cut Civilian flashlight cone vs SWAT rifle support vs natural swing)
	if _left_arm_node != null:
		if flashlight_socket != null and (role in [NPCRole.GUARD, NPCRole.POLICE] or flashlight_socket.visible):
			var target_la_x: float = deg_to_rad(68.0) - leg_wave * 0.14
			_left_arm_node.rotation.x = lerpf(target_la_x, deg_to_rad(10.0), arm_tuck)
			_left_arm_node.rotation.y = 0.0
			_left_arm_node.rotation.z = 0.0
		elif role == NPCRole.SWAT and state == State.COMBAT_CHASE:
			_left_arm_node.rotation.x = lerpf(deg_to_rad(74.0), deg_to_rad(14.0), arm_tuck)
			_left_arm_node.rotation.y = deg_to_rad(-22.0) * (1.0 - arm_tuck)
			_left_arm_node.rotation.z = 0.0
		else:
			_left_arm_node.rotation.x = -leg_wave * 0.75 * (1.0 - arm_tuck * 0.7)
			_left_arm_node.rotation.y = 0.0
			_left_arm_node.rotation.z = 0.0

	# 4. RightArm pose (Aiming Rifle/Taser, Baton melee slash, Panic phone call, or natural swing)
	if _right_arm_node != null:
		var recoil_pitch: float = deg_to_rad(10.0) * clampf(_recoil_kick_timer / 0.14, 0.0, 1.0)
		_right_arm_node.rotation.y = 0.0
		_right_arm_node.rotation.z = 0.0

		if _melee_swing_timer > 0.0:
			var sw_p: float = 1.0 - clampf(_melee_swing_timer / 0.28, 0.0, 1.0)
			var swing_deg: float = lerpf(118.0, 28.0, sw_p)
			_right_arm_node.rotation.x = lerpf(deg_to_rad(swing_deg), deg_to_rad(18.0), arm_tuck)
			_right_arm_node.rotation.z = deg_to_rad(-14.0 * (1.0 - sw_p))
		elif state == State.CALLING_POLICE_5S:
			_right_arm_node.rotation.x = deg_to_rad(118.0)
			_right_arm_node.rotation.z = deg_to_rad(-18.0)
		elif role == NPCRole.SWAT:
			if state == State.COMBAT_CHASE:
				_right_arm_node.rotation.x = lerpf(deg_to_rad(82.0) + recoil_pitch, deg_to_rad(16.0), arm_tuck)
			else:
				_right_arm_node.rotation.x = lerpf(deg_to_rad(38.0) + leg_wave * 0.20, deg_to_rad(12.0), arm_tuck)
		elif role == NPCRole.POLICE:
			var using_baton: bool = _should_police_hold_baton()
			if state == State.COMBAT_CHASE and not using_baton:
				_right_arm_node.rotation.x = lerpf(deg_to_rad(82.0) + recoil_pitch, deg_to_rad(14.0), arm_tuck)
			else:
				_right_arm_node.rotation.x = lerpf(deg_to_rad(32.0) + leg_wave * 0.35, deg_to_rad(12.0), arm_tuck)
		elif role == NPCRole.GUARD:
			var base_guard_deg: float = 38.0 if state == State.COMBAT_CHASE else 24.0
			_right_arm_node.rotation.x = lerpf(deg_to_rad(base_guard_deg) + leg_wave * 0.42, deg_to_rad(12.0), arm_tuck)
		else:
			_right_arm_node.rotation.x = leg_wave * 0.75 * (1.0 - arm_tuck * 0.7)


func _compute_front_wall_arm_tuck_ratio() -> float:
	if visual_root == null or not is_inside_tree() or get_world_3d() == null:
		return 0.0
	if role == NPCRole.CIVILIAN and not is_on_wall() and (flashlight_socket == null or not flashlight_socket.visible):
		return 0.0
	if Engine.is_in_physics_frame() and not is_on_wall():
		_arm_tuck_ray_timer -= get_physics_process_delta_time()
		if _arm_tuck_ray_timer > 0.0:
			return _cached_arm_tuck_ratio
		_arm_tuck_ray_timer = 0.10 + _get_stagger_phase(0.03)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return 0.0
	var b: Basis = visual_root.global_transform.basis
	var fwd := Vector3(-b.z.x, 0.0, -b.z.z)
	if fwd.length_squared() < 0.0004:
		return 0.0
	fwd = fwd.normalized()
	var chest_pt: Vector3 = global_position + Vector3(0.0, 1.16, 0.0)
	var q := PhysicsRayQueryParameters3D.create(
		chest_pt,
		chest_pt + fwd * 0.66,
		LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.exclude = [get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		_cached_arm_tuck_ratio = 0.0
		return 0.0
	var hit_d: float = chest_pt.distance_to(hit["position"] as Vector3)
	_cached_arm_tuck_ratio = clampf((0.66 - hit_d) / 0.38, 0.0, 1.0)
	return _cached_arm_tuck_ratio


func _should_police_hold_baton() -> bool:
	if _melee_swing_timer > 0.0:
		return true
	if state == State.COMBAT_CHASE and current_target_player != null and is_instance_valid(current_target_player):
		var tgt_p: Vector3 = current_target_player.global_position if current_target_player.is_inside_tree() else current_target_player.position
		if _safe_world_pos().distance_to(tgt_p) <= 2.30:
			return true
	return false


func _update_equipment_visibility() -> void:
	var active_awake: bool = (not is_incapacitated()) and (state != State.SLEEPING) and (not is_being_carried)
	if weapon_grip_socket != null:
		weapon_grip_socket.visible = active_awake
	if role == NPCRole.POLICE:
		var use_baton: bool = _should_police_hold_baton()
		if _held_baton_visual != null:
			_held_baton_visual.visible = use_baton
		if _held_taser_visual != null:
			_held_taser_visual.visible = not use_baton
	var show_fl: bool = active_awake
	if role == NPCRole.CIVILIAN:
		show_fl = active_awake and _is_in_hourly_routine and _routine_power_cut
	if flashlight_socket != null:
		flashlight_socket.visible = show_fl
	if flashlight_spotlight != null:
		flashlight_spotlight.visible = show_fl


func _update_swat_laser_sight() -> void:
	if laser_sight_beam == null:
		return
	if role != NPCRole.SWAT or is_incapacitated() or is_being_carried or state != State.COMBAT_CHASE:
		laser_sight_beam.visible = false
		return
	if current_target_player == null or not is_instance_valid(current_target_player) or _is_player_downed_crawling(current_target_player):
		laser_sight_beam.visible = false
		return
	if not (swat_aim_timer > 0.0 or attack_cooldown_timer > 0.18):
		laser_sight_beam.visible = false
		return
	if not _has_clear_line_of_fire(current_target_player):
		laser_sight_beam.visible = false
		return

	var start_pos: Vector3 = _get_weapon_muzzle_world_pos()
	var tgt_pos: Vector3 = _get_target_aim_world_pos(current_target_player)
	var to_tgt: Vector3 = tgt_pos - start_pos
	var dist: float = to_tgt.length()
	if dist <= 0.12 or dist > 24.5:
		laser_sight_beam.visible = false
		return

	var dir: Vector3 = to_tgt / dist
	var end_pos: Vector3 = start_pos + dir * minf(dist, 24.0)
	if is_inside_tree() and get_world_3d() != null:
		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		if space != null:
			var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				start_pos,
				start_pos + dir * 24.0,
				NPCProjectile3D.MASK_PROJECTILE_SWEEP
			)
			q.collide_with_areas = false
			q.collide_with_bodies = true
			q.exclude = [get_rid()]
			var hit: Dictionary = space.intersect_ray(q)
			if not hit.is_empty():
				end_pos = hit["position"] as Vector3

	var seg: Vector3 = end_pos - start_pos
	var seg_len: float = seg.length()
	if seg_len <= 0.05:
		laser_sight_beam.visible = false
		return

	laser_sight_beam.visible = true
	laser_sight_beam.global_position = (start_pos + end_pos) * 0.5
	if absf((seg / seg_len).dot(Vector3.UP)) < 0.99:
		laser_sight_beam.look_at(end_pos, Vector3.UP)
	laser_sight_beam.scale = Vector3(1.0, 1.0, seg_len)


func _face_world_point(target_pos: Vector3, turn_speed: float, delta: float) -> void:
	if visual_root == null or is_incapacitated():
		return
	var self_pos: Vector3 = _safe_world_pos()
	var dx: float = target_pos.x - self_pos.x
	var dz: float = target_pos.z - self_pos.z
	if dx * dx + dz * dz <= 0.0004:
		return
	var desired_world_yaw: float = atan2(-dx, -dz)
	var desired_local_yaw: float = desired_world_yaw - rotation.y
	visual_root.rotation.y = lerp_angle(visual_root.rotation.y, desired_local_yaw, minf(1.0, turn_speed * delta))


func is_facing_world_point(target_pos: Vector3, max_angle_deg: float = 22.0) -> bool:
	if visual_root == null:
		return true
	var self_pos: Vector3 = _safe_world_pos()
	var flat_to: Vector3 = Vector3(target_pos.x - self_pos.x, 0.0, target_pos.z - self_pos.z)
	if flat_to.length_squared() <= 0.0009:
		return true
	var fwd_basis: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
	var flat_fwd: Vector3 = Vector3(-fwd_basis.z.x, 0.0, -fwd_basis.z.z)
	if flat_fwd.length_squared() <= 0.0004:
		return true
	var cos_limit: float = cos(deg_to_rad(max_angle_deg))
	return flat_fwd.normalized().dot(flat_to.normalized()) >= cos_limit


func _get_weapon_muzzle_world_pos() -> Vector3:
	if weapon_muzzle_marker != null and weapon_muzzle_marker.is_inside_tree():
		return weapon_muzzle_marker.global_position
	var fwd: Vector3 = Vector3.FORWARD
	if visual_root != null:
		var b: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
		var f: Vector3 = Vector3(-b.z.x, 0.0, -b.z.z)
		if f.length_squared() > 0.0004:
			fwd = f.normalized()
	return _safe_world_pos() + Vector3(0.0, 1.26, 0.0) + fwd * 0.55


func _get_target_aim_world_pos(target: Node3D) -> Vector3:
	var base: Vector3 = target.global_position if target.is_inside_tree() else target.position
	var y_off: float = 0.92
	if "is_crouching" in target and bool(target.get("is_crouching")):
		y_off = 0.56
	return base + Vector3(0.0, y_off, 0.0)


func _get_projectile_container() -> Node:
	if get_parent() != null:
		return get_parent()
	if is_inside_tree() and get_tree() != null and get_tree().current_scene != null:
		return get_tree().current_scene
	return self


func _fire_npc_projectile(proj_kind: NPCProjectile3D.ProjectileKind, target_player: Node3D) -> NPCProjectile3D:
	if target_player == null or not is_instance_valid(target_player):
		return null
	if _right_arm_node != null and not is_incapacitated():
		_right_arm_node.rotation.x = deg_to_rad(82.0)
	var muzzle_pos: Vector3 = _get_weapon_muzzle_world_pos()
	var chest_pos: Vector3 = _safe_world_pos() + Vector3(0.0, 1.25, 0.0)
	var target_aim: Vector3 = _get_target_aim_world_pos(target_player)
	var aim_dir: Vector3 = (target_aim - muzzle_pos).normalized()
	if aim_dir.length_squared() < 0.0001:
		aim_dir = Vector3.FORWARD

	var container: Node = _get_projectile_container()
	var proj: NPCProjectile3D = NPCProjectile3D.spawn_projectile(
		container,
		proj_kind,
		muzzle_pos,
		aim_dir,
		self,
		chest_pos,
		false
	)
	if _can_send_rpc() and multiplayer.is_server():
		_rpc_spawn_cosmetic_projectile.rpc(int(proj_kind), muzzle_pos, aim_dir)
	return proj


@rpc("authority", "call_remote", "unreliable")
func _rpc_spawn_cosmetic_projectile(kind_int: int, muzzle_pos: Vector3, aim_dir: Vector3) -> void:
	_recoil_kick_timer = 0.14
	var container: Node = _get_projectile_container()
	var chest_pos: Vector3 = _safe_world_pos() + Vector3(0.0, 1.25, 0.0)
	NPCProjectile3D.spawn_projectile(
		container,
		int(kind_int) as NPCProjectile3D.ProjectileKind,
		muzzle_pos,
		aim_dir,
		self,
		chest_pos,
		true
	)


func _update_physics_layers_for_state() -> void:
	collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	if is_being_carried:
		collision_layer = 0
		# Temporarily unmask Area3D hitboxes while held so player's InteractionRay hits HidingSpot3D / Van!
		if head_hitbox != null:
			head_hitbox.collision_layer = 0
		if body_hitbox != null:
			body_hitbox.collision_layer = 0
	else:
		if head_hitbox != null:
			head_hitbox.collision_layer = LAYER_NPC_HITBOX
		if body_hitbox != null:
			body_hitbox.collision_layer = LAYER_NPC_HITBOX
		if is_incapacitated():
			collision_layer = LAYER_CARRYABLE_HEAVY
		else:
			collision_layer = 0


func _set_state(new_state: State) -> void:
	if _is_in_hourly_routine and new_state not in [State.IDLE_PATROL, State.SLEEPING]:
		_abort_hourly_household_routine()
	if is_incapacitated() or new_state in [State.KNOCKED_OUT, State.ZIP_TIED, State.ELIMINATED]:
		suspicion_level = 0.0
		lost_los_timer = 0.0
		_active_decoy_lure = false
		_has_decoy_arrival_yaw = false
		_active_smoke_alarm_alert = false
		_active_clutter_alert = false
		_active_missing_loot_check = false
	if state == new_state:
		_update_sleep_visuals()
		_update_suspicion_billboard()
		return
	var prev: int = int(state)
	state = new_state
	_visual_pose_settled = false
	_cached_visible_player = null
	if new_state == State.KNOCKED_OUT:
		_ensure_ko_dizzy_stars()
	_update_ko_dizzy_stars(0.0)
	_update_physics_layers_for_state()
	_update_sleep_visuals()
	_update_call_billboard()
	_update_suspicion_billboard()
	state_changed.emit(prev, int(new_state))


func _react_to_non_fatal_attack(attacker_peer_id: int) -> void:
	var attacker_node: Node3D = _find_player_by_peer_id(attacker_peer_id)
	if attacker_node != null and _has_vision_to_node(attacker_node):
		spot_player(attacker_node)
	elif attacker_node != null:
		investigate_point(attacker_node.global_position, 7.0)
	elif state == State.SLEEPING:
		wake_up_permanently(_safe_world_pos(), "attack")


func _check_station_attack_escalation(is_lethal_attack: bool) -> void:
	var station: Node = _find_police_station()
	var near_station: bool = is_station_officer
	if not near_station and role == NPCRole.POLICE and station is Node3D and is_inside_tree():
		if global_position.distance_to((station as Node3D).global_position) <= 26.0:
			near_station = true
	if near_station:
		if station != null and station.has_method("on_station_attacked"):
			station.call("on_station_attacked", _safe_world_pos(), is_lethal_attack)
		else:
			_set_wanted_stars_to_swat()


func _safe_world_pos() -> Vector3:
	return global_position if is_inside_tree() else position


## Co-op Multiplayer Synchronization (Host-Authoritative AI + Client Action RPCs)

func is_network_authority() -> bool:
	if not _can_send_rpc():
		return true
	return multiplayer.is_server()


func should_forward_client_action_to_host() -> bool:
	return _can_send_rpc() and not multiplayer.is_server()


func _can_send_rpc() -> bool:
	if not is_inside_tree() or multiplayer == null or multiplayer.multiplayer_peer == null:
		return false
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	var nm: Node = get_tree().root.get_node_or_null("NetworkManager")
	if nm != null and "is_online_multiplayer" in nm:
		return bool(nm.get("is_online_multiplayer"))
	return false


func request_weapon_hit_on_host(
	weapon_id: String,
	is_headshot: bool,
	attacker_peer_id: int,
	impulse: Vector3,
	shot_id: int,
	is_backstab: bool = false,
	is_heavy_swing: bool = false,
	raw_damage: float = -1.0
) -> void:
	if _can_send_rpc():
		_rpc_apply_client_weapon_hit.rpc_id(
			1,
			weapon_id,
			is_headshot,
			attacker_peer_id,
			impulse,
			shot_id,
			is_backstab,
			is_heavy_swing,
			raw_damage
		)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_apply_client_weapon_hit(
	weapon_id: String,
	is_headshot: bool,
	attacker_peer_id: int,
	impulse: Vector3,
	shot_id: int,
	is_backstab: bool = false,
	is_heavy_swing: bool = false,
	raw_damage: float = -1.0
) -> void:
	if not is_network_authority():
		return
	var box: NPCHitbox3D = head_hitbox if is_headshot else body_hitbox
	if box != null:
		var hinfo: Dictionary = {
			"weapon_id": weapon_id,
			"is_headshot": is_headshot,
			"peer_id": attacker_peer_id,
			"impulse": impulse,
			"shot_id": shot_id,
			"is_backstab": is_backstab,
			"is_heavy_swing": is_heavy_swing,
			"_from_network_rpc": true,
		}
		if raw_damage > 0.0:
			hinfo["damage"] = raw_damage
		box.take_weapon_hit(hinfo)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_shove_impact(
	shove_dir: Vector3,
	requester_peer_id: int,
	from_behind: bool
) -> void:
	if not is_network_authority() or is_incapacitated():
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var ply: Node3D = _find_player_by_peer_id(pid)
	if ply != null and is_inside_tree() and ply.global_position.distance_to(global_position) > 6.5:
		return
	receive_shove_impact(shove_dir, pid, from_behind)


@rpc("authority", "call_remote", "unreliable")
func _rpc_sync_combat_stagger(
	duration: float,
	slow_ratio: float,
	knockback_dir: Vector3,
	synced_call_timer: float,
	was_call_interrupted: bool
) -> void:
	_combat_stagger_timer = maxf(_combat_stagger_timer, clampf(duration, 0.15, 2.50))
	_combat_stagger_duration = maxf(_combat_stagger_duration, _combat_stagger_timer)
	_combat_stagger_slow_ratio = maxf(_combat_stagger_slow_ratio, clampf(slow_ratio, 0.25, 0.85))
	_hit_flinch_timer = maxf(_hit_flinch_timer, 0.22)
	if knockback_dir.length_squared() > 0.0004:
		_stumble_lean_dir_local = Vector2(0.85, 0.35)
	if state == State.CALLING_POLICE_5S:
		call_timer = synced_call_timer
		if was_call_interrupted:
			_call_fumble_flash_timer = 0.42
		_update_call_billboard()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_ziptie_on_host() -> void:
	if is_network_authority() and state == State.KNOCKED_OUT:
		apply_ziptie(-1)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_vehicle_impact(
	impulse: Vector3,
	damage: float,
	requester_peer_id: int
) -> void:
	if not is_network_authority():
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var clamped_imp: Vector3 = impulse.limit_length(18.0)
	var clamped_dmg: float = clampf(damage, 10.0, 260.0)
	_apply_vehicle_impact_authoritative(clamped_imp, clamped_dmg, pid)


func _sync_major_state_to_peers(weapon_id: String) -> void:
	if _can_send_rpc() and multiplayer.is_server():
		_rpc_apply_major_state.rpc(
			int(state),
			hp,
			ko_hp,
			is_zip_tied,
			is_hidden_in_cover,
			incident_reported_once,
			_safe_world_pos(),
			weapon_id
		)


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_major_state(
	new_state_int: int,
	new_hp: float,
	new_ko_hp: float,
	zip_flag: bool,
	hidden_flag: bool,
	reported_flag: bool,
	sync_pos: Vector3,
	_weapon_id: String
) -> void:
	hp = new_hp
	ko_hp = new_ko_hp
	is_zip_tied = zip_flag
	incident_reported_once = reported_flag
	if _weapon_id == "ac_sleep_gas":
		was_gassed_silently = true
	if is_inside_tree():
		global_position = sync_pos
	if ziptie_visual != null:
		ziptie_visual.visible = is_zip_tied
	var target_st: State = int(new_state_int) as State
	_set_state(target_st)
	_set_ragdoll_pose(is_incapacitated())
	set_hidden_in_cover(hidden_flag)
	if is_incapacitated():
		is_heavy_carryable = true
		add_to_group("carryable_corpse")


@rpc("any_peer", "call_remote", "reliable")
func _rpc_sync_carry_and_cover(carried_now: bool, hidden_now: bool, world_pos: Vector3) -> void:
	is_being_carried = carried_now
	if not carried_now and is_inside_tree():
		global_position = world_pos
	set_hidden_in_cover(hidden_now)
	_update_physics_layers_for_state()


## Season 6: Host-Locked Crouch Pickpocketing, Recon Drone Spotting/Chirp, Routine Intel & Flee Door Escape

func _trigger_overhead_shout_banner(text_vi: String, duration: float = 2.0) -> void:
	_shout_banner_text = text_vi
	_shout_banner_timer = maxf(duration, 0.3)
	_update_call_billboard()


func _is_unlocked_fleeable_door(obj: Variant) -> bool:
	if obj == null or not (obj is Node3D) or not is_instance_valid(obj):
		return false
	var n: Node = obj as Node
	if not n.is_in_group("breakable_door"):
		return false
	if n.is_in_group("cuttable_glass") or n.is_in_group("jail_cell_door"):
		return false
	if "is_broken" in n and bool(n.get("is_broken")):
		return false
	if "is_locked" in n and bool(n.get("is_locked")):
		return false
	return true


func _try_open_unlocked_door_while_fleeing(door_node: Node3D) -> bool:
	if not _is_unlocked_fleeable_door(door_node):
		return false
	if "is_open" in door_node and bool(door_node.get("is_open")):
		return false
	if not door_node.has_method("toggle_open"):
		return false
	door_node.call("toggle_open")
	if "was_opened_by_intruder" in door_node:
		door_node.set("was_opened_by_intruder", false)
	doors_opened_while_fleeing += 1
	flee_door_opened.emit(self, door_node)
	return true


func _probe_and_open_flee_doors_ahead(move_dir: Vector3) -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	var self_pos: Vector3 = _safe_world_pos()
	var flat_dir := Vector3(move_dir.x, 0.0, move_dir.z)
	if flat_dir.length_squared() > 0.0004:
		flat_dir = flat_dir.normalized()
	else:
		flat_dir = Vector3.FORWARD

	if get_world_3d() != null and get_world_3d().direct_space_state != null:
		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		var hit: Dictionary = _cast_steer_ray(
			space,
			self_pos + Vector3(0.0, 0.95, 0.0),
			flat_dir,
			1.68,
			LAYER_DOOR_BREAKABLE,
			[get_rid()]
		)
		if not hit.is_empty() and _is_unlocked_fleeable_door(hit.get("collider")):
			_try_open_unlocked_door_while_fleeing(hit["collider"] as Node3D)

	for d_node: Node in get_cached_group_nodes(get_tree(), "breakable_door"):
		if not _is_unlocked_fleeable_door(d_node):
			continue
		var d3d: Node3D = d_node as Node3D
		if not d3d.is_inside_tree() or ("is_open" in d3d and bool(d3d.get("is_open"))):
			continue
		var to_d := Vector3(d3d.global_position.x - self_pos.x, 0.0, d3d.global_position.z - self_pos.z)
		var dist_h: float = to_d.length()
		if dist_h <= 1.65 and (dist_h <= 0.65 or (to_d / dist_h).dot(flat_dir) >= -0.20):
			_try_open_unlocked_door_while_fleeing(d3d)


func can_be_pickpocketed_by(player: Node = null, max_distance: float = 1.90) -> bool:
	if has_been_pickpocketed or is_incapacitated() or is_being_carried:
		return false
	if state in [State.CALLING_POLICE_5S, State.COMBAT_CHASE] or current_target_player != null or suspicion_level >= 0.80:
		return false
	if player != null:
		if not is_instance_valid(player):
			return false
		if "is_crouching" in player and not bool(player.get("is_crouching")):
			return false
		if player is Node3D:
			var p3d: Node3D = player as Node3D
			if _is_player_jailed(p3d) or _is_player_downed_crawling(p3d):
				return false
			var p_pos: Vector3 = p3d.global_position if p3d.is_inside_tree() else p3d.position
			var s_pos: Vector3 = _safe_world_pos()
			if s_pos.distance_to(p_pos) > maxf(max_distance, 0.40):
				return false
			if is_inside_tree() and not _ray_unobstructed_by_wall(s_pos + Vector3(0.0, 0.95, 0.0), p_pos + Vector3(0.0, 0.65, 0.0)):
				return false
			if state != State.SLEEPING and visual_root != null:
				var b: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
				var npc_fwd := Vector3(-b.z.x, 0.0, -b.z.z)
				var to_p := Vector3(p_pos.x - s_pos.x, 0.0, p_pos.z - s_pos.z)
				if npc_fwd.length_squared() > 0.0004 and to_p.length_squared() > 0.0004:
					if npc_fwd.normalized().dot(to_p.normalized()) > 0.30:
						return false
	return true


func can_be_pickpocketed(player: Node = null) -> bool:
	return can_be_pickpocketed_by(player, 1.90)


func get_pickpocket_prompt(player: Node = null) -> String:
	if not can_be_pickpocketed_by(player, 1.90):
		return ""
	return "[F] Móc túi êm (%s)" % npc_display_name_vi


func complete_pickpocket(peer_id: int = 1, thief_node: Node = null) -> Dictionary:
	if should_forward_client_action_to_host():
		if _can_send_rpc():
			_rpc_request_complete_pickpocket.rpc_id(1, peer_id)
		return {"ok": true, "forwarded_to_host": true, "peer_id": peer_id}

	if has_been_pickpocketed:
		return {"ok": false, "already_pickpocketed": true, "reason": "Đã móc túi mục tiêu này rồi!"}
	if is_incapacitated() or is_being_carried or state in [State.CALLING_POLICE_5S, State.COMBAT_CHASE] or current_target_player != null:
		return {"ok": false, "reason": "Mục tiêu đã cảnh giác!"}
	if thief_node != null and not can_be_pickpocketed_by(thief_node, 2.05):
		return {"ok": false, "reason": "Ngoài tầm hoặc bị lộ góc nhìn!"}

	# Host-authoritative 1-loot-per-NPC anti-farming lock!
	has_been_pickpocketed = true

	var eff_peer: int = maxi(peer_id, 1)
	var cash_amt: int = _rng.randi_range(40, 75)
	if role == NPCRole.GUARD or role == NPCRole.POLICE:
		cash_amt = _rng.randi_range(65, 115)
	elif role == NPCRole.SWAT:
		cash_amt = _rng.randi_range(105, 165)

	var pps: Node = get_tree().root.get_node_or_null("PlayerProfileStore") if (is_inside_tree() and get_tree() != null) else null
	var gs: Node = get_tree().root.get_node_or_null("GameSession") if (is_inside_tree() and get_tree() != null) else null
	var reg: Node = get_tree().root.get_node_or_null("GameRegistry") if (is_inside_tree() and get_tree() != null) else null

	var self_pos: Vector3 = _safe_world_pos()
	var nearby_locked_door: Node3D = null
	var nearby_door_d: float = 24.0
	var nearby_car: Node3D = null
	var nearby_car_d: float = 28.0
	if is_inside_tree() and get_tree() != null:
		for dn: Node in get_cached_group_nodes(get_tree(), "breakable_door"):
			if dn is Node3D and is_instance_valid(dn) and not dn.is_in_group("cuttable_glass") and not dn.is_in_group("jail_cell_door"):
				if "is_locked" in dn and bool(dn.get("is_locked")):
					var dd: float = self_pos.distance_to((dn as Node3D).global_position)
					if dd < nearby_door_d:
						nearby_door_d = dd
						nearby_locked_door = dn as Node3D
		for cn: Node in get_cached_group_nodes(get_tree(), "stealable_car"):
			if cn is Node3D and is_instance_valid(cn):
				var already_hw: bool = bool(cn.get("is_hotwired")) if ("is_hotwired" in cn) else false
				var already_sold: bool = bool(cn.get("is_sold")) if ("is_sold" in cn) else false
				if not already_hw and not already_sold:
					var cd: float = self_pos.distance_to((cn as Node3D).global_position)
					if cd < nearby_car_d:
						nearby_car_d = cd
						nearby_car = cn as Node3D

	var reward_kind: String = "vip_card"
	var granted_item_id: String = ""
	var unlocked_door_flag: bool = false
	var unlocked_car_flag: bool = false
	var label_vi: String = ""
	var roll: float = _rng.randf()

	if nearby_locked_door != null and roll < 0.34:
		reward_kind = "house_master_key"
		nearby_locked_door.set("is_locked", false)
		unlocked_door_flag = true
		var inferred_house_id: String = "house_1"
		if "house_id" in nearby_locked_door and not String(nearby_locked_door.get("house_id")).is_empty():
			inferred_house_id = String(nearby_locked_door.get("house_id"))
		elif nearby_locked_door.get_parent() != null:
			inferred_house_id = String(nearby_locked_door.get_parent().name).to_lower()
		if gs != null and gs.has_method("collect_house_spare_key"):
			gs.call("collect_house_spare_key", inferred_house_id, eff_peer)
		label_vi = "Chìa Khóa Chủ Nhà + $%d" % cash_amt
	elif nearby_car != null and roll < 0.62:
		reward_kind = "car_key_fob"
		nearby_car.set("is_hotwired", true)
		nearby_car.set_meta("cloned_by_fob", true)
		unlocked_car_flag = true
		label_vi = "Chìa Từ SmartKey Xe Hơi + $%d" % cash_amt
	else:
		var card_pool: Array[String] = ["debit_card", "bank_card", "cash_bundle"]
		if role == NPCRole.GUARD or role == NPCRole.POLICE:
			card_pool = ["bank_card", "gold_card", "cash_bundle"]
		elif role == NPCRole.SWAT:
			card_pool = ["gold_card", "black_card"]
		var chosen_item: String = card_pool[_rng.randi_range(0, card_pool.size() - 1)]
		if reg != null and reg.has_method("has_item") and not bool(reg.call("has_item", chosen_item)):
			chosen_item = "bank_card"
		reward_kind = "cash_bundle" if chosen_item == "cash_bundle" else "vip_card"
		var added_slot: int = -1
		if pps != null and pps.has_method("add_hotbar_item"):
			added_slot = int(pps.call("add_hotbar_item", eff_peer, chosen_item))
		if added_slot >= 0:
			granted_item_id = chosen_item
		else:
			# Hotbar full: convert into bonus pocket cash so zero loot is ever lost!
			cash_amt += 90
		var item_name_vi: String = chosen_item
		if reg != null and reg.has_method("get_item"):
			var idef: Variant = reg.call("get_item", chosen_item)
			if idef is Object and idef != null and "display_name_vi" in idef:
				item_name_vi = String((idef as Object).get("display_name_vi"))
		label_vi = ("%s + $%d" % [item_name_vi, cash_amt]) if not granted_item_id.is_empty() else ("Ví Tiền Đầy + $%d" % cash_amt)

	if pps != null and pps.has_method("add_wallet_cash"):
		pps.call("add_wallet_cash", eff_peer, cash_amt)

	_play_sfx_3d("pickpocket_zip", self_pos + Vector3(0.0, 0.95, 0.0), -2.0)
	_record_game_session_stat("pickpockets_succeeded", 1.0)
	if gs != null and gs.has_method("record_tactical_counterplay"):
		gs.call("record_tactical_counterplay", "pickpocket")

	last_pickpocket_loot = {
		"ok": true,
		"peer_id": eff_peer,
		"reward_kind": reward_kind,
		"item_id": granted_item_id,
		"cash_added": cash_amt,
		"unlocked_door": unlocked_door_flag,
		"unlocked_car": unlocked_car_flag,
		"display_label_vi": label_vi,
	}
	if _can_send_rpc() and multiplayer.is_server():
		_rpc_sync_pickpocket_state.rpc(true, last_pickpocket_loot)
	pickpocket_completed.emit(self, eff_peer, last_pickpocket_loot)
	return last_pickpocket_loot


func complete_pickpocket_from_minigame(peer_id: int = 1) -> Dictionary:
	return complete_pickpocket(peer_id, null)


func on_pickpocket_failed(
	peer_id: int = 1,
	reason: String = "missed_sweet_spot",
	thief_node: Node = null
) -> Dictionary:
	if should_forward_client_action_to_host():
		if _can_send_rpc():
			_rpc_request_fail_pickpocket.rpc_id(1, peer_id, reason)
		return {"ok": true, "forwarded_to_host": true, "peer_id": peer_id}

	if is_incapacitated():
		return {"ok": false, "incapacitated": true}

	_abort_hourly_household_routine()
	has_woken_permanently = true
	suspicion_level = 1.0
	var pos: Vector3 = _safe_world_pos()
	_trigger_overhead_shout_banner("TRỘM!", 2.2)
	_play_sfx_3d("suspicion_sting", pos + Vector3(0.0, 1.4, 0.0), -1.0)

	if is_inside_tree() and get_tree() != null:
		var nb: Node = get_tree().root.get_node_or_null("NoiseBus")
		if nb != null and nb.has_method("emit_noise"):
			nb.call("emit_noise", pos, 10.5, "pickpocket_shout", maxi(peer_id, 1))

	var culprit: Node3D = null
	if thief_node is Node3D and is_instance_valid(thief_node):
		culprit = thief_node as Node3D
	else:
		culprit = _find_player_by_peer_id(peer_id)

	if culprit != null:
		var c_pos: Vector3 = culprit.global_position if culprit.is_inside_tree() else culprit.position
		_face_world_point(c_pos, 40.0, 1.0)
		spot_player(culprit)
	else:
		if role in [NPCRole.CIVILIAN, NPCRole.GUARD]:
			try_trigger_police_call(false, null)
		else:
			_set_state(State.COMBAT_CHASE)
	_update_call_billboard()

	if _can_send_rpc() and multiplayer.is_server():
		_rpc_sync_pickpocket_failed.rpc(peer_id, reason)
	pickpocket_failed.emit(self, peer_id, reason)
	return {
		"ok": true,
		"alerted": true,
		"shout": "TRỘM!",
		"state": state,
		"peer_id": peer_id,
		"reason": reason,
	}


func fail_pickpocket(peer_id: int = 1, reason: String = "missed_sweet_spot", thief_node: Node = null) -> Dictionary:
	return on_pickpocket_failed(peer_id, reason, thief_node)


func fail_pickpocket_from_minigame(peer_id: int = 1) -> Dictionary:
	return on_pickpocket_failed(peer_id, "minigame_failed", null)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_complete_pickpocket(requester_peer_id: int) -> void:
	if not is_network_authority():
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var ply: Node3D = _find_player_by_peer_id(pid)
	complete_pickpocket(pid, ply)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_pickpocket_state(picked_now: bool, loot_dict: Dictionary) -> void:
	has_been_pickpocketed = picked_now
	last_pickpocket_loot = loot_dict


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_fail_pickpocket(requester_peer_id: int, reason: String) -> void:
	if not is_network_authority():
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var ply: Node3D = _find_player_by_peer_id(pid)
	on_pickpocket_failed(pid, reason, ply)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_pickpocket_failed(_peer_id: int, _reason: String) -> void:
	_trigger_overhead_shout_banner("TRỘM!", 2.2)


func on_drone_spotted(drone_or_pos: Variant = null, max_spot_range: float = 3.8) -> bool:
	if is_incapacitated() or is_being_carried or state == State.SLEEPING or _drone_spot_cooldown > 0.0:
		return false
	var drone_pos: Vector3 = Vector3.INF
	if drone_or_pos is Vector3:
		drone_pos = drone_or_pos as Vector3
	elif drone_or_pos is Node3D and is_instance_valid(drone_or_pos):
		var d3d: Node3D = drone_or_pos as Node3D
		drone_pos = d3d.global_position if d3d.is_inside_tree() else d3d.position
	if drone_pos == Vector3.INF:
		return false

	var eye_pos: Vector3 = _safe_world_pos() + Vector3(0.0, 1.55, 0.0)
	var to_drone: Vector3 = drone_pos - eye_pos
	var dist: float = to_drone.length()
	if dist > maxf(max_spot_range, 0.5):
		return false

	if dist >= 0.85 and visual_root != null:
		var b: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
		var flat_fwd := Vector3(-b.z.x, 0.0, -b.z.z)
		var flat_to := Vector3(to_drone.x, 0.0, to_drone.z)
		if flat_fwd.length_squared() > 0.0004 and flat_to.length_squared() > 0.0004:
			if flat_fwd.normalized().dot(flat_to.normalized()) < cos(deg_to_rad(vision_fov_deg * 0.5)):
				return false

	if is_inside_tree() and not _ray_unobstructed_by_wall(eye_pos, drone_pos):
		return false

	_drone_spot_cooldown = 3.5
	suspicion_level = maxf(suspicion_level, 0.78)
	_trigger_overhead_shout_banner("DRONE?!", 1.6)
	_play_sfx_3d("suspicion_sting", eye_pos, -2.5)
	if state in [State.IDLE_PATROL, State.ALERT_PATROL, State.INVESTIGATING]:
		investigate_point(Vector3(drone_pos.x, _safe_world_pos().y, drone_pos.z), 7.5)
		_face_world_point(drone_pos, 16.0, 0.20)
	_update_suspicion_billboard()
	drone_spotted.emit(self, drone_pos)
	return true


func on_drone_sonic_chirp(chirp_pos: Vector3, radius: float = 14.0, _drone_owner_peer_id: int = 1) -> bool:
	if is_incapacitated() or is_being_carried or radius <= 0.0:
		return false
	if state in [State.CALLING_POLICE_5S, State.COMBAT_CHASE]:
		return false
	var self_pos: Vector3 = _safe_world_pos()
	var occluded: bool = is_noise_occluded_by_wall(chirp_pos)
	var eff_radius: float = radius * (0.65 if occluded else 1.0)
	if self_pos.distance_to(chirp_pos) > eff_radius:
		return false

	if state == State.SLEEPING:
		wake_up_permanently(chirp_pos, "drone_chirp")
	_apply_decoy_lure_investigation(chirp_pos)
	investigate_timer = maxf(investigate_timer, 8.0)
	suspicion_level = maxf(suspicion_level, 0.45)
	_play_sfx_3d("drone_chirp", chirp_pos, -3.0)
	_update_suspicion_billboard()
	drone_sonic_chirp_heard.emit(self, chirp_pos)
	return true


func get_routine_intel_summary() -> Dictionary:
	var role_id_str: String = "civilian"
	var role_lbl: String = "Chủ Nhà"
	var sched_vi: String = "Ngủ 21:00 | Dậy uống nước 01:00 & 03:00 (20s) | Dậy hẳn nếu ồn lớn"
	var pocket_vi: String = "Túi áo: Tiền mặt, Chìa dự phòng / SmartKey xe / Thẻ NH"
	match role:
		NPCRole.GUARD:
			role_id_str = "guard"
			role_lbl = "Bảo Vệ Tuần Tra"
			sched_vi = "Thức tuần tra 21:00-07:00 | Kiểm tra cửa mở, báo cháy & đồ quý bị mất"
			pocket_vi = "Túi áo: Tiền mặt, Chìa cổng / Thẻ Vàng VIP"
		NPCRole.POLICE:
			role_id_str = "police"
			role_lbl = "Cảnh Sát Khu Vực"
			sched_vi = "Tuần tra phố & Đồn Cảnh Sát | Súng điện Taser & còng tay áp giải"
			pocket_vi = "Túi áo: Tiền mặt / Thẻ Vàng VIP"
		NPCRole.SWAT:
			role_id_str = "swat"
			role_lbl = "Đặc Nhiệm SWAT"
			sched_vi = "Đội phản ứng 3 Sao | Giáp chống bạo động kháng đòn tù & kháng xô"
			pocket_vi = "Túi áo: Tiền thưởng nóng / Thẻ Đen VIP"

	if has_been_pickpocketed:
		pocket_vi = "Túi áo: Đã móc sạch"

	var st_lbl: String = "Tuần tra yên tĩnh"
	match state:
		State.SLEEPING:
			st_lbl = "Đang ngủ say (21:00)"
		State.IDLE_PATROL:
			st_lbl = "Đi uống nước đêm (01:00 / 03:00)" if _is_in_hourly_routine else "Đi dạo trong nhà"
		State.ALERT_PATROL:
			st_lbl = "Tuần tra cảnh giác"
		State.INVESTIGATING:
			st_lbl = "Đang kiểm tra tiếng động"
		State.CALLING_POLICE_5S:
			st_lbl = "Đang gọi Cảnh Sát 911!"
		State.COMBAT_CHASE:
			st_lbl = "Đang truy đuổi mục tiêu!"
		State.KNOCKED_OUT:
			st_lbl = "Đang ngất tạm thời"
		State.ZIP_TIED:
			st_lbl = "Đã bị trói dây rút"
		State.ELIMINATED:
			st_lbl = "Đã bị hạ gục"

	var pick_ok: bool = (
		not has_been_pickpocketed
		and not is_incapacitated()
		and not is_being_carried
		and state not in [State.CALLING_POLICE_5S, State.COMBAT_CHASE]
		and current_target_player == null
	)
	var line_vi: String = "%s [%s] — %s | %s | %s" % [npc_display_name_vi, role_lbl, st_lbl, sched_vi, pocket_vi]
	return {
		"npc_name_vi": npc_display_name_vi,
		"role_id": role_id_str,
		"role_label_vi": role_lbl,
		"state_id": int(state),
		"state_label_vi": st_lbl,
		"schedule_vi": sched_vi,
		"pocket_intel_vi": pocket_vi,
		"can_pickpocket": pick_ok,
		"has_been_pickpocketed": has_been_pickpocketed,
		"has_riot_armor": immune_to_cheap_melee_ko,
		"summary_line_vi": line_vi,
		"intel_card_text": line_vi,
		"routine_summary": line_vi,
	}


func get_routine_intel_text() -> String:
	return String(get_routine_intel_summary().get("intel_card_text", ""))


func _broadcast_npc_net_tick(delta: float) -> void:
	if not _can_send_rpc() or not multiplayer.is_server():
		return
	_net_sync_timer -= delta
	if _net_sync_timer > 0.0:
		return
	_net_sync_timer = 0.075
	var yaw: float = visual_root.rotation.y if visual_root != null else 0.0
	_rpc_sync_npc_tick.rpc(
		global_position,
		yaw,
		int(state),
		call_timer,
		is_handcuffing,
		handcuff_windup_timer,
		suspicion_level
	)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_npc_tick(
	sync_pos: Vector3,
	sync_yaw: float,
	sync_state_int: int,
	sync_call_t: float,
	sync_cuff_active: bool,
	sync_cuff_t: float,
	sync_suspicion: float = 0.0
) -> void:
	if not is_being_carried and is_inside_tree():
		global_position = global_position.lerp(sync_pos, 0.5)
	if visual_root != null and not is_incapacitated():
		visual_root.rotation.y = sync_yaw
	call_timer = sync_call_t
	is_handcuffing = sync_cuff_active
	handcuff_windup_timer = sync_cuff_t
	suspicion_level = sync_suspicion
	var st: State = int(sync_state_int) as State
	if state != st:
		_set_state(st)
		_set_ragdoll_pose(is_incapacitated())
	_update_call_billboard()
	_update_suspicion_billboard()


## Autoload, SFX, Taser Slow & Player Integration Bridges

func _play_sfx_3d(sfx_id: String, pos: Vector3, vol_db: float = 0.0) -> void:
	if not is_inside_tree():
		return
	var sfx: Node = get_tree().root.get_node_or_null("SfxManager")
	if sfx != null and sfx.has_method("play_3d"):
		sfx.call("play_3d", sfx_id, pos, vol_db, 0.06, false)


func _apply_taser_slow_to_player(player: Node3D, slow_ratio: float = 0.35, duration: float = 1.5) -> void:
	if player == null or not is_instance_valid(player):
		return
	var clamped_slow: float = clampf(slow_ratio, 0.05, 0.75)
	if player.has_method("apply_movement_slow"):
		player.call("apply_movement_slow", clamped_slow, duration)
		return
	if player.has_method("apply_taser_slow"):
		player.call("apply_taser_slow", clamped_slow, duration)
		return

	var speed_mult: float = 1.0 - clamped_slow
	player.set_meta("taser_slow_multiplier", speed_mult)
	player.set_meta("taser_slow_until_msec", Time.get_ticks_msec() + int(duration * 1000.0))
	if player is CharacterBody3D:
		var cb: CharacterBody3D = player as CharacterBody3D
		cb.velocity.x *= speed_mult
		cb.velocity.z *= speed_mult


func _check_can_lift_heavy(peer_id: int) -> bool:
	if not is_inside_tree():
		return false
	var pps: Node = get_tree().root.get_node_or_null("PlayerProfileStore")
	if pps == null:
		return false
	if pps.has_method("can_lift_heavy"):
		return bool(pps.call("can_lift_heavy", peer_id))
	if pps.has_method("get_skill_level"):
		return int(pps.call("get_skill_level", peer_id, "heavy_lift_lv")) >= 1
	return false


func _try_consume_player_ziptie(peer_id: int) -> bool:
	if not is_inside_tree():
		return true
	var pps: Node = get_tree().root.get_node_or_null("PlayerProfileStore")
	if pps == null:
		return true
	if pps.has_method("consume_ziptie"):
		return bool(pps.call("consume_ziptie", peer_id))
	if pps.has_method("use_ziptie"):
		return bool(pps.call("use_ziptie", peer_id))
	return false


func _get_wanted_stars() -> int:
	if not is_inside_tree():
		return 0
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs == null:
		return 0
	if gs.has_method("get_wanted_stars"):
		return int(gs.call("get_wanted_stars"))
	var ws: Variant = gs.get("wanted_stars")
	if ws != null:
		return int(ws)
	return 0


func _raise_wanted_stars_non_lethal() -> int:
	if not is_inside_tree():
		return 1
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs == null:
		return 1
	var cur: int = _get_wanted_stars()
	if cur >= 2:
		return cur
	if gs.has_method("add_wanted_stars"):
		gs.call("add_wanted_stars", 1)
		return _get_wanted_stars()
	if gs.has_method("set_wanted_stars"):
		gs.call("set_wanted_stars", mini(cur + 1, 2))
		return _get_wanted_stars()
	gs.set("wanted_stars", mini(cur + 1, 2))
	return _get_wanted_stars()


func _set_wanted_stars_to_swat() -> int:
	if not is_inside_tree():
		return 3
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs == null:
		return 3
	if gs.has_method("add_wanted_stars"):
		gs.call("add_wanted_stars", 3)
	elif gs.has_method("set_wanted_stars"):
		gs.call("set_wanted_stars", 3)
	else:
		gs.set("wanted_stars", 3)
	return 3


func _broadcast_police_dispatch(incident_pos: Vector3, wanted_stars: int, is_lethal: bool) -> void:
	if not is_inside_tree():
		return
	for group_name: String in ["police_station", "wanted_spawner", "police_interceptor"]:
		for node: Node in get_tree().get_nodes_in_group(group_name):
			if node.has_method("on_police_incident_reported"):
				node.call("on_police_incident_reported", incident_pos, wanted_stars, is_lethal)
	for node: Node in get_tree().get_nodes_in_group("npc"):
		if node is NPCBrain3D and node != self:
			var officer: NPCBrain3D = node as NPCBrain3D
			if officer.role in [NPCRole.POLICE, NPCRole.SWAT] and not officer.is_incapacitated():
				officer.last_known_threat_pos = incident_pos
				officer.has_threat_pos = true
				if officer.state in [State.IDLE_PATROL, State.ALERT_PATROL]:
					officer.investigate_point(incident_pos, 14.0)


func _emit_body_drop_noise(pos: Vector3, radius: float) -> void:
	if not is_inside_tree():
		return
	var nb: Node = get_tree().root.get_node_or_null("NoiseBus")
	if nb != null and nb.has_method("emit_noise"):
		nb.call("emit_noise", pos, radius, "body_drop", -1)


func _is_overlapping_hiding_spot() -> bool:
	if not is_inside_tree():
		return false
	for spot: Node in get_cached_group_nodes(get_tree(), "hiding_spot"):
		if spot is Area3D:
			var area: Area3D = spot as Area3D
			if global_position.distance_to(area.global_position) <= 2.2:
				return true
	return false


func _find_police_station() -> Node:
	if not is_inside_tree():
		return null
	var stations: Array[Node] = get_cached_group_nodes(get_tree(), "police_station")
	if not stations.is_empty():
		return stations[0]
	return null


func _get_all_player_nodes() -> Array[Node3D]:
	if not is_inside_tree() or get_tree() == null:
		var empty_players: Array[Node3D] = []
		return empty_players
	return get_cached_player_nodes(get_tree())


func _find_player_by_peer_id(peer_id: int) -> Node3D:
	for p: Node3D in _get_all_player_nodes():
		if _extract_player_peer_id(p) == peer_id:
			return p
	return null


func _find_nearest_visible_active_player(max_dist: float) -> Node3D:
	var best: Node3D = null
	var best_d: float = max_dist
	for p: Node3D in _get_all_player_nodes():
		if _is_player_jailed(p):
			continue
		var d: float = _safe_world_pos().distance_to(p.global_position)
		if d <= best_d and _has_vision_to_node(p):
			best_d = d
			best = p
	return best


func _find_nearest_visible_standing_player(max_dist: float) -> Node3D:
	var best: Node3D = null
	var best_d: float = max_dist
	for p: Node3D in _get_all_player_nodes():
		if _is_player_jailed(p) or _is_player_downed_crawling(p):
			continue
		var d: float = _safe_world_pos().distance_to(p.global_position)
		if d <= best_d and _has_vision_to_node(p):
			best_d = d
			best = p
	return best


func _extract_player_peer_id(player: Node) -> int:
	if player == null:
		return 1
	var raw_pid: Variant = player.get("peer_id")
	if raw_pid != null and int(raw_pid) > 0:
		return int(raw_pid)
	if player.name.is_valid_int() and player.name.to_int() > 0:
		return player.name.to_int()
	var auth: int = player.get_multiplayer_authority()
	return auth if auth > 0 else 1


func _is_player_downed_crawling(player: Node3D) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if _is_player_jailed(player):
		return false
	if player.has_method("is_downed_crawling"):
		return bool(player.call("is_downed_crawling"))
	if player.has_method("is_downed"):
		return bool(player.call("is_downed"))
	var downed_flag: Variant = player.get("is_downed")
	if downed_flag is bool and (downed_flag as bool):
		return true
	for prop_name: String in ["current_state", "state"]:
		var st_var: Variant = player.get(prop_name)
		if st_var is String:
			if (st_var as String).to_upper().contains("DOWNED"):
				return true
		elif st_var is int:
			var scr: Variant = player.get_script()
			if scr is Script:
				var consts: Dictionary = (scr as Script).get_script_constant_map()
				for enum_key: String in ["State", "PlayerState"]:
					if consts.has(enum_key) and consts[enum_key] is Dictionary:
						var state_enum: Dictionary = consts[enum_key] as Dictionary
						if state_enum.has("DOWNED_CRAWLING") and int(state_enum["DOWNED_CRAWLING"]) == int(st_var):
							return true
				if consts.has("DOWNED_CRAWLING") and int(consts["DOWNED_CRAWLING"]) == int(st_var):
					return true
			if prop_name == "current_state" and int(st_var) == 3:
				return true
	var hp_var: Variant = player.get("hp")
	if hp_var == null:
		hp_var = player.get("current_hp")
	if hp_var != null and float(hp_var) <= 0.0:
		return true
	return false


func _is_player_jailed(player: Node3D) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if player.has_method("is_cuffed_or_jailed"):
		return bool(player.call("is_cuffed_or_jailed"))
	if player.has_method("is_cuffed_in_jail"):
		return bool(player.call("is_cuffed_in_jail"))
	if player.has_method("is_cuffed"):
		return bool(player.call("is_cuffed"))
	if player.has_method("is_jailed"):
		return bool(player.call("is_jailed"))
	var jailed_flag: Variant = player.get("is_jailed")
	if jailed_flag is bool and (jailed_flag as bool):
		return true
	var cuffed_flag: Variant = player.get("is_cuffed")
	if cuffed_flag is bool and (cuffed_flag as bool):
		return true
	for prop_name: String in ["current_state", "state"]:
		var st_var: Variant = player.get(prop_name)
		if st_var is String:
			var s: String = (st_var as String).to_upper()
			if s.contains("JAIL") or s.contains("CUFF"):
				return true
		elif st_var is int:
			var scr: Variant = player.get_script()
			if scr is Script:
				var consts: Dictionary = (scr as Script).get_script_constant_map()
				for enum_key: String in ["State", "PlayerState"]:
					if consts.has(enum_key) and consts[enum_key] is Dictionary:
						var state_enum: Dictionary = consts[enum_key] as Dictionary
						for k: String in ["CUFFED_JAILED", "JAILED", "ARRESTED"]:
							if state_enum.has(k) and int(state_enum[k]) == int(st_var):
								return true
			if prop_name == "current_state" and int(st_var) == 4:
				return true
	var station: Node = _find_police_station()
	if station != null and station.has_method("is_peer_jailed"):
		var pid: int = _extract_player_peer_id(player)
		if bool(station.call("is_peer_jailed", pid)):
			return true
	return false


func _damage_player(player: Node3D, raw_dmg: float, _attack_id: String) -> void:
	if player == null or not is_instance_valid(player):
		return
	var attacker_origin: Vector3 = _safe_world_pos()
	_play_sfx_3d("player_hurt", player.global_position if player.is_inside_tree() else attacker_origin, -3.0)
	if player.has_method("apply_damage"):
		var argc: int = _get_object_method_arg_count(player, "apply_damage")
		if argc >= 3:
			player.call("apply_damage", raw_dmg, self, attacker_origin)
		elif argc == 2:
			player.call("apply_damage", raw_dmg, self)
		else:
			player.call("apply_damage", raw_dmg)
	elif player.has_method("take_damage"):
		player.call("take_damage", raw_dmg)


func _get_object_method_arg_count(obj: Object, method_name: String) -> int:
	var arity: Vector2i = get_cached_method_arity(obj, method_name)
	return arity.y if arity.y >= 0 else 1


func _is_player_hidden_in_spot(target: Node) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if "is_hidden_in_spot" in target and bool(target.get("is_hidden_in_spot")):
		return true
	if target.has_method("is_hidden_in_hiding_spot") and bool(target.call("is_hidden_in_hiding_spot")):
		return true
	return false


func _is_player_crouching(target: Node) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if "is_crouching" in target:
		return bool(target.get("is_crouching"))
	return false


func _is_player_visibly_suspicious(player: Node3D) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if player.has_method("is_visibly_suspicious"):
		return bool(player.call("is_visibly_suspicious"))
	if "is_carrying_heavy" in player and bool(player.get("is_carrying_heavy")):
		return true
	if "is_carrying_light" in player and bool(player.get("is_carrying_light")):
		return true
	if "equipped_item_id" in player:
		var eq_id: String = String(player.get("equipped_item_id"))
		if not eq_id.is_empty() and eq_id not in ["fists", "walkie_talkie", "medkit"]:
			return true
	return false


func get_dark_room_vision_multiplier_at(world_pos: Vector3) -> float:
	if not is_inside_tree() or get_tree() == null:
		return 1.0
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs != null and gs.has_method("get_vision_light_multiplier_at"):
		var gs_mult: float = float(gs.call("get_vision_light_multiplier_at", world_pos))
		if gs_mult < 0.999:
			return gs_mult
	for ctrl: Node in get_cached_group_nodes(get_tree(), "room_light_controller"):
		if ctrl != null and is_instance_valid(ctrl) and ctrl.has_method("is_point_in_dark_zone"):
			if bool(ctrl.call("is_point_in_dark_zone", world_pos)):
				return 0.70
	return 1.0


func get_effective_vision_range_for(target: Node3D) -> float:
	var eff_range: float = vision_range
	if target != null and is_instance_valid(target):
		if _is_player_crouching(target):
			eff_range *= 0.65
		var tgt_wpos: Vector3 = target.global_position if target.is_inside_tree() else target.position
		var self_wpos: Vector3 = _safe_world_pos()
		var light_mult: float = minf(
			get_dark_room_vision_multiplier_at(tgt_wpos),
			get_dark_room_vision_multiplier_at(self_wpos)
		)
		eff_range *= light_mult
	return eff_range


func _has_vision_to_node(target: Node3D) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if is_incapacitated() or state == State.SLEEPING:
		return false
	if _is_player_hidden_in_spot(target):
		return false
	if "is_hidden_in_cover" in target and bool(target.get("is_hidden_in_cover")):
		return false

	var eye_pos: Vector3 = _safe_world_pos() + Vector3(0.0, 1.55, 0.0)
	var tgt_base: Vector3 = target.global_position if target.is_inside_tree() else target.position
	var crouching: bool = _is_player_crouching(target)
	var target_pos: Vector3 = tgt_base + Vector3(0.0, 0.52 if crouching else 0.75, 0.0)
	var to_target: Vector3 = target_pos - eye_pos
	var dist: float = to_target.length()
	var effective_range: float = get_effective_vision_range_for(target)
	if dist > effective_range:
		return false

	# Enforce vision_fov_deg strictly across ALL NPC roles unless physically bumping (< 0.95m)!
	if dist >= 0.95 and visual_root != null:
		var fwd_basis: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
		var forward: Vector3 = -fwd_basis.z
		var flat_to: Vector3 = Vector3(to_target.x, 0.0, to_target.z)
		var flat_fwd: Vector3 = Vector3(forward.x, 0.0, forward.z)
		if flat_to.length_squared() > 0.0004 and flat_fwd.length_squared() > 0.0004:
			var cos_half_fov: float = cos(deg_to_rad(vision_fov_deg * 0.5))
			if flat_fwd.normalized().dot(flat_to.normalized()) < cos_half_fov:
				return false
	return _ray_unobstructed_by_wall(eye_pos, target_pos)


func _has_clear_line_of_fire(target: Node3D) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if _is_player_hidden_in_spot(target) or _is_player_jailed(target):
		return false
	var muzzle: Vector3 = _safe_world_pos() + Vector3(0.0, 1.40, 0.0)
	var tgt_base: Vector3 = target.global_position if target.is_inside_tree() else target.position
	var max_pursuit_los: float = maxf(vision_range * 1.45, 16.0)
	if muzzle.distance_to(tgt_base) > max_pursuit_los:
		return false
	var chest: Vector3 = tgt_base + Vector3(0.0, 0.58 if _is_player_crouching(target) else 0.85, 0.0)
	return _ray_unobstructed_by_wall(muzzle, chest)


func _ray_unobstructed_by_wall(from_pos: Vector3, to_pos: Vector3) -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return true
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return true
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from_pos,
		to_pos,
		MASK_VISION_AND_COVER
	)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.exclude = [get_rid()]
	var hit: Dictionary = space.intersect_ray(query)
	return hit.is_empty()


## Wave C1: Living Night Household Hourly Schedules (01:00 / 03:00 20s Midnight Kitchen Water Check)

func _connect_night_hour_chime() -> void:
	if not is_inside_tree():
		return
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs != null and gs.has_signal("night_hour_chime"):
		var cb: Callable = Callable(self, "_on_night_hour_chime")
		if not gs.is_connected("night_hour_chime", cb):
			gs.connect("night_hour_chime", cb)


func _on_night_hour_chime(in_game_hour: int) -> void:
	if not is_network_authority():
		return
	trigger_hourly_household_routine(in_game_hour)


func is_performing_hourly_routine() -> bool:
	return _is_in_hourly_routine and state == State.IDLE_PATROL and not is_incapacitated()


func get_hourly_routine_speed() -> float:
	return HOURLY_ROUTINE_WALK_SPEED


func trigger_hourly_household_routine(hour: int) -> bool:
	var norm_hour: int = ((hour % 24) + 24) % 24
	if norm_hour != 1 and norm_hour != 3:
		return false
	if role != NPCRole.CIVILIAN:
		return false
	if state != State.SLEEPING or is_incapacitated():
		return false
	if has_woken_permanently or was_gassed_silently or _was_ever_knocked_out:
		return false

	_routine_bed_pos = _safe_world_pos()
	_routine_bed_yaw = visual_root.rotation.y if visual_root != null else 0.0
	_routine_light_switch = _find_nearby_room_light_switch(11.5)
	_routine_power_cut = _is_house_breaker_cut_for_routine()
	_routine_kitchen_pos = _pick_midnight_routine_target_pos(_routine_bed_pos, HOURLY_ROUTINE_WALK_DISTANCE)

	_is_in_hourly_routine = true
	_hourly_routine_hour = norm_hour
	_hourly_routine_timer = HOURLY_ROUTINE_DURATION_SECONDS

	if _routine_power_cut:
		# Master BreakerBox3D is cut: dry switch click, ZERO lights turned on, pocket flashlight + mild "?" awareness!
		var click_pos: Vector3 = (
			_routine_light_switch.global_position
			if (_routine_light_switch != null and is_instance_valid(_routine_light_switch) and _routine_light_switch.is_inside_tree())
			else _routine_bed_pos
		)
		_play_sfx_3d("light_switch_click", click_pos, -4.0)
		_ensure_civilian_pocket_flashlight()
		suspicion_level = maxf(suspicion_level, 0.25)
	else:
		_set_routine_light_switch_on(true)

	_set_state(State.IDLE_PATROL)
	_set_ragdoll_pose(false)
	_update_equipment_visibility()
	_update_suspicion_billboard()
	hourly_routine_started.emit(self, norm_hour, _routine_kitchen_pos)
	return true


func _process_hourly_household_routine(delta: float) -> void:
	var dt: float = maxf(delta, 0.0)
	_hourly_routine_timer -= dt

	if not _routine_power_cut and _is_house_breaker_cut_for_routine():
		_routine_power_cut = true
		_ensure_civilian_pocket_flashlight()
		_update_equipment_visibility()
		suspicion_level = maxf(suspicion_level, 0.26)
		_update_suspicion_billboard()

	if _hourly_routine_timer > 4.5:
		var walk_spd: float = HOURLY_ROUTINE_WALK_SPEED * (1.06 if _routine_power_cut else 1.0)
		var dist_out: float = _move_toward_point(_routine_kitchen_pos, walk_spd, dt)
		_clamp_floorless_routine_elevation()
		if dist_out <= 0.32 and visual_root != null:
			var sweep_amp: float = 0.92 if _routine_power_cut else 0.45
			var sweep_freq: float = 1.85 if _routine_power_cut else 1.15
			visual_root.rotation.y += sin(_hourly_routine_timer * sweep_freq) * sweep_amp * dt
		return

	if _hourly_routine_timer > 0.0:
		_move_toward_point(_routine_bed_pos, HOURLY_ROUTINE_WALK_SPEED, dt)
		_clamp_floorless_routine_elevation()
		return

	_complete_hourly_household_routine()


func _clamp_floorless_routine_elevation() -> void:
	if is_on_floor() or not is_inside_tree():
		return
	if global_position.y < _routine_bed_pos.y - 0.02 and not _has_floor_below_point(_routine_bed_pos):
		global_position.y = _routine_bed_pos.y
		velocity.y = 0.0


func _has_floor_below_point(origin: Vector3) -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return false
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origin + Vector3(0.0, 0.5, 0.0),
		origin + Vector3(0.0, -3.5, 0.0),
		LAYER_WORLD_WALL
	)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.exclude = [get_rid()]
	return not space.intersect_ray(q).is_empty()


func _complete_hourly_household_routine() -> void:
	var completed_hour: int = _hourly_routine_hour
	if not _routine_power_cut:
		_set_routine_light_switch_on(false)

	_is_in_hourly_routine = false
	_routine_power_cut = false
	_hourly_routine_hour = -1
	_hourly_routine_timer = 0.0
	_routine_light_switch = null
	has_woken_permanently = false
	suspicion_level = 0.0
	velocity = Vector3.ZERO

	if is_inside_tree():
		global_position = _routine_bed_pos
	else:
		position = _routine_bed_pos
	if visual_root != null:
		visual_root.rotation.y = _routine_bed_yaw

	_set_state(State.SLEEPING)
	_set_ragdoll_pose(false)
	_update_equipment_visibility()
	hourly_routine_completed.emit(self, completed_hour)


func _abort_hourly_household_routine() -> void:
	if not _is_in_hourly_routine:
		return
	_is_in_hourly_routine = false
	_routine_power_cut = false
	_hourly_routine_hour = -1
	_hourly_routine_timer = 0.0
	_routine_light_switch = null
	has_woken_permanently = true
	_update_equipment_visibility()


func _pick_midnight_routine_target_pos(bed_pos: Vector3, desired_dist: float = 3.5) -> Vector3:
	var candidate_dirs: Array[Vector3] = []
	if _routine_light_switch != null and is_instance_valid(_routine_light_switch) and _routine_light_switch.is_inside_tree():
		var to_sw_flat := Vector3(
			_routine_light_switch.global_position.x - bed_pos.x,
			0.0,
			_routine_light_switch.global_position.z - bed_pos.z
		)
		if to_sw_flat.length_squared() > 0.25:
			var sw_dir: Vector3 = to_sw_flat.normalized()
			candidate_dirs.append(sw_dir)
			candidate_dirs.append(sw_dir.rotated(Vector3.UP, deg_to_rad(28.0)))
			candidate_dirs.append(sw_dir.rotated(Vector3.UP, deg_to_rad(-28.0)))
	for fallback_d: Vector3 in [
		Vector3(0.0, 0.0, 1.0),
		Vector3(0.34, 0.0, 0.94).normalized(),
		Vector3(-0.34, 0.0, 0.94).normalized(),
		Vector3(1.0, 0.0, 0.0),
		Vector3(-1.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -1.0),
	]:
		candidate_dirs.append(fallback_d)
	if not is_inside_tree() or get_world_3d() == null:
		return bed_pos + Vector3(0.0, 0.0, desired_dist)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return bed_pos + Vector3(0.0, 0.0, desired_dist)

	var probe_origin: Vector3 = bed_pos + Vector3(0.0, 0.85, 0.0)
	var excl: Array[RID] = [get_rid()]
	var best_pt: Vector3 = bed_pos + Vector3(0.0, 0.0, desired_dist)
	var best_free: float = -1.0

	for dir: Vector3 in candidate_dirs:
		var hit: Dictionary = _cast_steer_ray(space, probe_origin, dir, desired_dist + 0.45, MASK_VISION_AND_COVER, excl)
		if hit.is_empty():
			return bed_pos + dir * desired_dist
		var free_d: float = maxf(0.0, probe_origin.distance_to(hit["position"] as Vector3) - 0.45)
		if free_d > best_free:
			best_free = free_d
			best_pt = bed_pos + dir * minf(free_d, desired_dist)
	return best_pt


func _find_nearby_room_light_switch(max_dist: float = 11.5) -> Node3D:
	if not is_inside_tree() or get_tree() == null:
		return null
	var self_pos: Vector3 = _safe_world_pos()
	var sample_pt: Vector3 = self_pos + Vector3(0.0, 0.6, 0.0)

	# Pass 1: Strictly prioritize indoor "light_switch" wall switches (never outdoor "breaker_box"!)
	var switch_match: Node3D = _pick_best_light_controller_from_group("light_switch", self_pos, sample_pt, max_dist, true)
	if switch_match != null:
		return switch_match

	# Pass 2: Fall back to non-breaker "room_light_controller" nodes only if zero "light_switch" nodes exist nearby
	var ctrl_match: Node3D = _pick_best_light_controller_from_group("room_light_controller", self_pos, sample_pt, max_dist, true)
	if ctrl_match != null:
		return ctrl_match

	return _pick_best_light_controller_from_group("room_light_controller", self_pos, sample_pt, max_dist, false)


func _pick_best_light_controller_from_group(
	group_name: String,
	self_pos: Vector3,
	sample_pt: Vector3,
	max_dist: float,
	exclude_breaker_boxes: bool
) -> Node3D:
	var best_zone_match: Node3D = null
	var best_zone_dist: float = INF
	var best_near: Node3D = null
	var best_near_dist: float = max_dist

	for node: Node in get_cached_group_nodes(get_tree(), group_name):
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		if exclude_breaker_boxes and node.is_in_group("breaker_box"):
			continue
		var sw: Node3D = node as Node3D
		if not sw.is_inside_tree():
			continue
		var d: float = self_pos.distance_to(sw.global_position)
		if sw.has_method("get_world_zone_aabb"):
			var aabb_var: Variant = sw.call("get_world_zone_aabb")
			if aabb_var is AABB and (aabb_var as AABB).has_point(sample_pt) and d <= max_dist + 4.0:
				if d < best_zone_dist:
					best_zone_dist = d
					best_zone_match = sw
		if d <= best_near_dist:
			best_near_dist = d
			best_near = sw

	return best_zone_match if best_zone_match != null else best_near


func is_house_breaker_power_cut() -> bool:
	return _is_house_breaker_cut_for_routine()


func _is_house_breaker_cut_for_routine() -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	var self_pos: Vector3 = _safe_world_pos()
	var bed_sample: Vector3 = self_pos + Vector3(0.0, 0.6, 0.0)
	var has_sw: bool = (_routine_light_switch != null and is_instance_valid(_routine_light_switch) and _routine_light_switch.is_inside_tree())
	var sw_pos: Vector3 = _routine_light_switch.global_position if has_sw else bed_sample

	if has_sw and _routine_light_switch.is_in_group("breaker_box"):
		if "lights_on" in _routine_light_switch and _routine_light_switch.get("lights_on") != null:
			if not bool(_routine_light_switch.get("lights_on")):
				return true

	for node: Node in get_cached_group_nodes(get_tree(), "breaker_box"):
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		var brk: Node3D = node as Node3D
		if not brk.is_inside_tree():
			continue
		var brk_on: bool = bool(brk.get("lights_on")) if ("lights_on" in brk and brk.get("lights_on") != null) else true
		if brk_on:
			continue
		if brk.has_method("is_point_in_dark_zone"):
			if bool(brk.call("is_point_in_dark_zone", bed_sample)) or (has_sw and bool(brk.call("is_point_in_dark_zone", sw_pos))):
				return true
		if brk.has_method("get_world_zone_aabb"):
			var aabb_v: Variant = brk.call("get_world_zone_aabb")
			if aabb_v is AABB:
				var grown: AABB = (aabb_v as AABB).grow(0.85)
				if grown.has_point(bed_sample) or (has_sw and grown.has_point(sw_pos)):
					return true
		elif brk.global_position.distance_to(self_pos) <= 11.5:
			return true
	return false


func _ensure_civilian_pocket_flashlight() -> void:
	if _left_arm_node == null:
		_cache_rig_nodes()
	if _left_arm_node == null or flashlight_socket != null:
		return
	var existing_fl: Node = _left_arm_node.get_node_or_null("FlashlightSocket")
	if existing_fl is Node3D:
		flashlight_socket = existing_fl as Node3D
		flashlight_spotlight = flashlight_socket.get_node_or_null("FlashlightCone") as SpotLight3D
	else:
		flashlight_socket = Node3D.new()
		flashlight_socket.name = "FlashlightSocket"
		flashlight_socket.position = Vector3(0.0, -0.43, -0.02)
		flashlight_socket.rotation.x = deg_to_rad(-74.0)
		_left_arm_node.add_child(flashlight_socket)

		var fl_vis: Node3D = _build_or_load_npc_weapon(NPC_FLASHLIGHT_GLB_PATH, "flashlight")
		fl_vis.name = "HeldFlashlight"
		flashlight_socket.add_child(fl_vis)

		flashlight_spotlight = SpotLight3D.new()
		flashlight_spotlight.name = "FlashlightCone"
		flashlight_spotlight.position = Vector3(0.0, 0.0, -0.15)
		flashlight_spotlight.shadow_enabled = false
		flashlight_spotlight.spot_range = 7.8
		flashlight_spotlight.spot_angle = 34.0
		flashlight_spotlight.spot_attenuation = 1.30
		flashlight_spotlight.light_energy = 1.28
		flashlight_spotlight.light_color = Color(1.0, 0.94, 0.80, 1.0)
		flashlight_socket.add_child(flashlight_spotlight)
	if flashlight_spotlight != null:
		flashlight_spotlight.distance_fade_enabled = true
		flashlight_spotlight.distance_fade_begin = 22.0
		flashlight_spotlight.distance_fade_length = 8.0


func _set_routine_light_switch_on(turn_on: bool) -> void:
	if _routine_light_switch == null or not is_instance_valid(_routine_light_switch):
		return
	if turn_on and (_routine_power_cut or _is_house_breaker_cut_for_routine()):
		return
	if _routine_light_switch.has_method("set_lights_state"):
		var arity: Vector2i = get_cached_method_arity(_routine_light_switch, "set_lights_state")
		if arity.y >= 3:
			_routine_light_switch.call("set_lights_state", turn_on, 1, false)
		elif arity.y == 2:
			_routine_light_switch.call("set_lights_state", turn_on, 1)
		elif arity.y == 1:
			_routine_light_switch.call("set_lights_state", turn_on)
		elif arity.x == 0:
			_routine_light_switch.call("set_lights_state")
	elif "lights_on" in _routine_light_switch:
		var cur_on: bool = bool(_routine_light_switch.get("lights_on"))
		if cur_on != turn_on and _routine_light_switch.has_method("toggle_lights"):
			var tog_arity: Vector2i = get_cached_method_arity(_routine_light_switch, "toggle_lights")
			if tog_arity.y >= 1:
				_routine_light_switch.call("toggle_lights", 1)
			else:
				_routine_light_switch.call("toggle_lights")
		else:
			_routine_light_switch.set("lights_on", turn_on)
