class_name PlayerController3D
extends CharacterBody3D

## First-person / conditional Third-person Co-op Heist Player Controller.
## Wave 1 Polished: 1.05m crouch capsule + ceiling uncrouch check, RightHand weapon grip +
## procedural swing/recoil/reload animations, low-framed 2-hand heavy carry + bush/closet corpse
## hiding, cabin-height car camera + 360° 3P orbit, stamina hysteresis, Taser slow, SFX, & Co-op RPCs.

enum State {
	NORMAL = 0,
	CARRYING_HEAVY = 1,
	DRIVING_CAR = 2,
	DOWNED_CRAWLING = 3,
	CUFFED_JAILED = 4,
	CARRYING_LIGHT = 5,
}

signal state_changed(old_state: int, new_state: int)
signal hp_changed(current_hp: float, max_hp: float)
signal damage_taken(amount: float, remaining_hp: float)
signal player_damaged(final_dmg: float, current_hp: float, max_hp: float)
signal player_damaged_directional(final_dmg: float, current_hp: float, max_hp: float, hit_angle_rad: float, has_direction: bool)
signal low_hp_heartbeat_pulsed(current_hp: float, max_hp: float)
signal light_item_carried(item: Node3D)
signal light_item_pocketed(item_id: String, slot_idx: int)
signal duffle_item_packed(item_id: String, count_now: int)
signal duffle_item_unpacked(item_id: String, count_now: int)
signal hiding_state_changed(is_hidden: bool, spot_pos: Vector3, spot_label: String)
signal sleep_gas_collapsed(peer_id: int)
signal sleep_gas_recovered(peer_id: int)
signal player_downed(peer_id: int)
signal player_revived(peer_id: int)
signal player_jailed(peer_id: int, jail_pos: Vector3)
signal player_released_from_jail(peer_id: int)
signal notification_requested(message: String)
signal camera_mode_changed(is_third_person: bool)
signal footstep_stepped(surface_type: String, is_sprinting: bool, pitch_scale: float)
signal recon_drone_state_changed(is_piloting_now: bool, drone: Node3D)
signal pickpocket_started(target_npc: Node)
signal pickpocket_completed(target_npc: Node, reward: Dictionary)
signal pickpocket_failed(target_npc: Node, reason: String)
signal spare_key_door_unlocked(door: Node, house_id: String)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_PLAYER_BODY: int = 1 << 2
const LAYER_NPC_HITBOX: int = 1 << 3
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6
const LAYER_ZONE_TRIGGER: int = 1 << 7

const STANDING_CAPSULE_HEIGHT: float = 1.72
const CROUCH_CAPSULE_HEIGHT: float = 1.05
const CAPSULE_RADIUS: float = 0.34

const BASE_WALK_SPEED: float = 4.8
const BASE_SPRINT_SPEED: float = 7.4
const BASE_CROUCH_SPEED: float = 2.5
const HEAVY_CARRY_WALK_FACTOR: float = 0.78
const DOWNED_CRAWL_SPEED: float = 1.85
const JUMP_VELOCITY: float = 5.4
const MOUSE_SENSITIVITY: float = 0.0024

const SPRINT_STAMINA_DRAIN: float = 20.0
const STAMINA_REGEN_BASE: float = 16.0
const STAMINA_REGEN_MAX_RATIO: float = 0.12
const STAMINA_REGEN_DELAY_NORMAL: float = 0.85
const STAMINA_REGEN_DELAY_EXHAUSTED: float = 1.35
const SPRINT_RECOVERY_HYSTERESIS: float = 15.0
const SPRINT_NOISE_RADIUS: float = 9.0

const FP_HANDS_REST_POS: Vector3 = Vector3(0.0, -0.185, -0.42)
const FP_HANDS_LIGHT_CRADLE_POS: Vector3 = Vector3(0.0, -0.165, -0.48)
const LIGHT_CARRY_CAM_LOCAL: Vector3 = Vector3(0.0, -0.195, -0.68)
const LIGHT_LOOT_HOTBAR_ANCHOR_POS: Vector3 = Vector3(0.0, 0.03, -0.24)
const DAMAGE_PUNCH_DURATION: float = 0.22
const LOW_HP_THRESHOLD: float = 35.0
const LOW_HP_HEARTBEAT_INTERVAL: float = 0.95
const SLEEP_GAS_COLLAPSE_DURATION: float = 4.5
const MAX_DUFFLE_CAPACITY: int = 4
const BASE_FP_FOV: float = 75.0
const SPRINT_FP_FOV: float = 79.5
const CROUCH_FP_FOV: float = 74.0
const HEAVY_CHARGE_DURATION: float = 0.38
const HEAVY_MAX_HOLD_DURATION: float = 1.45
const HEAVY_SWING_STAMINA_COST: float = 18.0
const MELEE_COMBO_RESET_SEC: float = 1.40
const MELEE_LUNGE_MIN_DIST: float = 1.05
const MELEE_LUNGE_MAX_DIST: float = 3.05
const MELEE_LUNGE_MAX_DEG: float = 24.0
const MELEE_LUNGE_TOTAL_DIST: float = 0.65
const MELEE_CROUCH_LUNGE_TOTAL_DIST: float = 0.45
const MELEE_LUNGE_DURATION: float = 0.11
const FP_HANDS_ADS_POS: Vector3 = Vector3(-0.16, -0.068, -0.48)

@export var peer_id: int = 1
@export var max_hp: float = 100.0
@export var hp: float = 100.0
@export var mask_color: Color = Color(0.88, 0.18, 0.22, 1.0)
@export var state: int = State.NORMAL
@export var head_pitch: float = 0.0
@export var armor_tier: int = 0
@export var selected_slot: int = 0
@export var is_crouching: bool = false
@export var is_sprinting: bool = false
@export var is_hidden_in_spot: bool = false

var current_hp: float = 100.0
var max_stamina: float = 100.0
var stamina: float = 100.0
var current_stamina: float = 100.0
var is_third_person: bool = false
var is_carrying_heavy: bool = false
var is_carrying_light: bool = false
var is_jailed: bool = false
var is_ragdolled: bool = false
var active_hiding_spot_pos: Vector3 = Vector3.ZERO
var active_hiding_spot_label: String = ""
var _is_live_input_interaction: bool = false
var gas_exposure_meter: float = 0.0
var is_sleep_gassed: bool = false
var carried_item_condition_pct: float = 100.0

var hotbar_items: Array[String] = ["", "", "", "", ""]
var _slot_item_metadata: Dictionary = {}

# Synced heavy/light/body carry references (aliases for HidingSpot3D, HidingCoverZone3D, & HUD)
var carried_heavy_node: Node3D = null
var carried_heavy_item: Node3D:
	get:
		return carried_heavy_node
var selected_hotbar_index: int:
	get:
		return selected_slot
var carried_light_item: Node3D = null
var carried_light_node: Node3D = null
var carried_object: Node3D = null
var carried_body: Node3D = null
var being_carried_by: Node3D = null
var current_vehicle: Node3D = null

var current_prompt_text: String = ""
var last_notification_message: String = ""
var last_hit_angle_rad: float = 0.0
var last_hit_has_direction: bool = false

var _stamina_regen_delay_timer: float = 0.0
var _sprint_exhausted_lock: bool = false
var _manual_crouch_override: bool = false
var _slow_timer: float = 0.0
var _active_slow_ratio: float = 0.0
var _footstep_noise_timer: float = 0.0
var _walk_sfx_timer: float = 0.0
var _bob_accum: float = 0.0
var _gravity: float = 20.0
var _equipped_viewmodel_id: String = "__none__"
var _equipped_is_light_loot: bool = false
var _vm_tween: Tween = null
var _vm_animating: bool = false

var _carry_sway_offset: Vector3 = Vector3.ZERO
var _carry_sway_vel: Vector3 = Vector3.ZERO
var _heavy_sway_offset: Vector3 = Vector3.ZERO
var _heavy_sway_vel: Vector3 = Vector3.ZERO
var _recoil_spring_pos: Vector3 = Vector3.ZERO
var _recoil_spring_vel: Vector3 = Vector3.ZERO
var _recoil_spring_pitch: float = 0.0
var _recoil_spring_pitch_vel: float = 0.0
var _landing_dip_offset: float = 0.0
var _landing_dip_vel: float = 0.0
var _landing_pitch_offset: float = 0.0
var _landing_pitch_vel: float = 0.0
var _strafe_roll_rad: float = 0.0
var _was_on_floor_prev: bool = true
var _prev_sway_yaw: float = 0.0
var _prev_sway_pitch: float = 0.0
var _sway_initialized: bool = false
var _light_pickup_lerp_t: float = 1.0

var throw_arc_root: Node3D = null
var _throw_arc_beads: Array[MeshInstance3D] = []
var _throw_arc_landing_ring: MeshInstance3D = null
var _throw_arc_mat: StandardMaterial3D = null
var _throw_arc_points_cache: Array[Vector3] = []

var _damage_punch_timer: float = 0.0
var _damage_punch_pitch: float = 0.0
var _damage_punch_roll: float = 0.0
var _low_hp_sway_accum: float = 0.0
var _low_hp_heartbeat_timer: float = 0.0
var _pre_hide_exit_pos: Vector3 = Vector3.INF
var _hide_move_release_grace: float = 0.0
var _sleep_gas_collapse_timer: float = 0.0
var _sleep_gas_exposed_grace: float = 0.0
var _sleep_gas_warned_this_bout: bool = false

# Cached 3rd-person Co-op limb & weapon socket references
var _tp_left_leg: Node3D = null
var _tp_right_leg: Node3D = null
var _tp_left_arm: Node3D = null
var _tp_right_arm: Node3D = null
var _tp_torso: Node3D = null
var _tp_head: Node3D = null
var _tp_weapon_socket: Node3D = null
var _tp_torso_rest_y: float = 0.96
var _tp_head_rest_y: float = 1.50
var _tp_walk_phase: float = 0.0
var _tp_attack_swing_timer: float = 0.0
var _tp_attack_is_ranged: bool = false
var _tp_prev_world_pos: Vector3 = Vector3.INF
var _fp_left_hand: Node3D = null
var _fp_right_hand: Node3D = null
var _fp_right_forearm_cuff: Node3D = null
var _last_footstep_surface: String = "concrete"
var _last_footstep_pitch: float = 1.0
var _footstep_step_toggle: bool = false
var _surface_footstep_player: AudioStreamPlayer3D = null
var _surface_step_streams: Dictionary = {}
var _visual_floor_cache_scene_id: int = 0
var _visual_floor_meshes: Array[MeshInstance3D] = []

# Season 4: Live SettingsManager cache, toggle latches, 20Hz prompt throttle & anti-freeze UI guard
var _cfg_mouse_sens_mult: float = 1.0
var _cfg_invert_y: bool = false
var _cfg_toggle_crouch: bool = false
var _cfg_toggle_sprint: bool = false
var _cfg_base_fov: float = BASE_FP_FOV
var _crouch_toggle_latched: bool = false
var _sprint_toggle_latched: bool = false
var _was_ui_blocking_prev: bool = false
var _prompt_scan_timer: float = 0.0
var _last_prompt_state: int = -1
var _last_prompt_slot: int = -1
var _last_prompt_hidden: bool = false
var _last_prompt_light_id: int = 0
var _last_prompt_heavy_id: int = 0

# Season 5: Melee Lunge, Hold-LMB Heavy Charge, 3-Hit Combo, Visual Hit-Stop, Gun ADS & Reticle Telemetry
var _melee_charging: bool = false
var _melee_charge_manual_test: bool = false
var _melee_charge_ready_ticked: bool = false
var _melee_low_stamina_notified: bool = false
var _melee_charge_timer: float = 0.0
var _melee_charge_weapon_id: String = ""
var _melee_combo_index: int = 0
var _melee_combo_active_step: int = 0
var _melee_combo_window: float = 0.0
var _melee_lunge_vel: Vector3 = Vector3.ZERO
var _melee_lunge_timer: float = 0.0
var _melee_lunge_target: Node3D = null
var _melee_lunge_pending_sweep: bool = false
var _melee_lunge_sweep_weapon: String = ""
var _melee_lunge_sweep_heavy: bool = false
var _melee_lunge_sweep_combo: int = 0
var _hitstop_visual_timer: float = 0.0
var is_ads: bool = false
var _ads_manual_override: bool = false
var _ads_blend: float = 0.0
var _reload_ads_lockout_timer: float = 0.0
var _reticle_probe_timer: float = 0.0
var _reticle_probe_frame: int = -1
var _reticle_probe_origin_cache: Vector3 = Vector3.INF
var _reticle_probe_dir_cache: Vector3 = Vector3.ZERO
var _reticle_probe_weapon_cache: String = ""
var _cached_reticle_probe: Dictionary = {}

# Season 6: Zero-SubViewport Recon Drone Piloting, Crouch Pickpocketing & Spare Keys
var is_piloting_recon_drone: bool = false
var active_recon_drone: Node3D = null
var is_pickpocketing: bool = false
var active_pickpocket_target: Node = null
var _pickpocket_session_resolved: bool = false
var _pickpocket_crouch_action_was_held: bool = false
var _collected_local_spare_keys: Dictionary = {}

static var _drop_seq_counter: int = 0

@onready var body_collision: CollisionShape3D = get_node_or_null("BodyCollision") as CollisionShape3D
@onready var visual_root_3p: Node3D = get_node_or_null("VisualRoot3P") as Node3D
@onready var head_pivot: Node3D = get_node_or_null("HeadPivot") as Node3D
@onready var fp_camera: Camera3D = get_node_or_null("HeadPivot/FPCamera") as Camera3D
@onready var fp_hands_root: Node3D = get_node_or_null("HeadPivot/FPCamera/FPHandsRoot") as Node3D
@onready var equipped_model_anchor: Node3D = get_node_or_null("HeadPivot/FPCamera/FPHandsRoot/EquippedModelAnchor") as Node3D
@onready var light_loot_cradle_anchor: Node3D = get_node_or_null("HeadPivot/FPCamera/FPHandsRoot/LightLootCradleAnchor") as Node3D
@onready var light_carry_anchor: Marker3D = get_node_or_null("HeadPivot/FPCamera/LightCarryAnchor") as Marker3D
@onready var heavy_carry_anchor: Marker3D = get_node_or_null("HeadPivot/FPCamera/HeavyCarryAnchor") as Marker3D
@onready var interaction_ray: RayCast3D = get_node_or_null("HeadPivot/FPCamera/InteractionRay") as RayCast3D
@onready var spring_arm_3p: SpringArm3D = get_node_or_null("SpringArm3P") as SpringArm3D
@onready var tp_camera: Camera3D = get_node_or_null("SpringArm3P/TPCamera") as Camera3D
@onready var weapon_system: WeaponSystem = get_node_or_null("WeaponSystem") as WeaponSystem


func _ready() -> void:
	add_to_group("player")
	add_to_group("players")
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 20.0))

	if name.is_valid_int():
		peer_id = name.to_int()
	elif name.begins_with("Player_"):
		var suffix: String = name.trim_prefix("Player_")
		if suffix.is_valid_int():
			peer_id = suffix.to_int()
	set_multiplayer_authority(peer_id)

	_ensure_hierarchy()
	_setup_character_models()
	_connect_profile_signals()
	_connect_settings_manager()
	sync_from_settings_manager()
	refresh_from_profile()
	current_hp = hp
	stamina = max_stamina
	current_stamina = stamina
	_apply_capsule_dimensions(is_crouching or state == State.DOWNED_CRAWLING)

	# Fix P0.3: Register proximity voice player ONCE in _ready(), NEVER in _physics_process!
	var vrb: Node = ModelLoaderHelper.get_autoload(self, "VoiceRadioBus")
	if vrb != null and vrb.has_method("register_peer_voice_player_3d"):
		vrb.call("register_peer_voice_player_3d", peer_id, self)

	if is_local_player_authority():
		add_to_group("local_player")
		_apply_camera_mode_visuals()
	else:
		if fp_camera != null:
			fp_camera.current = false
		if tp_camera != null:
			tp_camera.current = false
		if fp_hands_root != null:
			fp_hands_root.visible = false
		if visual_root_3p != null:
			visual_root_3p.visible = true


func _exit_tree() -> void:
	if is_piloting_drone():
		exit_recon_drone("player_exit_tree")
	if _surface_footstep_player != null and is_instance_valid(_surface_footstep_player):
		_surface_footstep_player.stop()
		_surface_footstep_player.stream = null
	_surface_step_streams.clear()
	_visual_floor_meshes.clear()
	var vrb: Node = ModelLoaderHelper.get_autoload(self, "VoiceRadioBus")
	if vrb != null and vrb.has_method("unregister_peer_voice_player_3d"):
		vrb.call("unregister_peer_voice_player_3d", peer_id)


func is_local_player_authority() -> bool:
	var nm: Node = ModelLoaderHelper.get_autoload(self, "NetworkManager")
	if nm != null and "is_online_multiplayer" in nm and bool(nm.get("is_online_multiplayer")):
		if multiplayer != null and multiplayer.multiplayer_peer != null:
			return get_multiplayer_authority() == multiplayer.get_unique_id()
	return peer_id == 1


func _unhandled_input(event: InputEvent) -> void:
	if not is_local_player_authority():
		return
	if _is_minigame_overlay_active():
		if (
			(InputMap.has_action("ui_cancel") and event.is_action_pressed("ui_cancel"))
			or (InputMap.has_action("pause_menu") and event.is_action_pressed("pause_menu"))
			or (event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and (event as InputEventKey).keycode == KEY_ESCAPE)
		):
			_close_active_minigame_overlay()
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
		return
	if _is_ui_blocking_gameplay_input():
		return

	if is_piloting_drone():
		if _handle_recon_drone_unhandled_input(event):
			return
		return

	if (
		DisplayServer.get_name() != "headless"
		and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
		and event is InputEventMouseButton
		and (event as InputEventMouseButton).pressed
		and state != State.CUFFED_JAILED
	):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if state != State.CUFFED_JAILED and not is_sleep_gassed:
			apply_mouse_look_delta((event as InputEventMouseMotion).relative)

	if event.is_action_pressed("toggle_camera"):
		try_toggle_camera()
	elif event.is_action_pressed("interact"):
		_is_live_input_interaction = true
		try_interact()
		_is_live_input_interaction = false
	elif is_hidden_in_spot and event.is_action_pressed("jump"):
		exit_hiding_spot()
	elif is_hidden_in_spot and (
		event.is_action_pressed("move_forward")
		or event.is_action_pressed("move_back")
		or event.is_action_pressed("move_left")
		or event.is_action_pressed("move_right")
	):
		exit_hiding_spot()
	elif InputMap.has_action("pocket_item") and event.is_action_pressed("pocket_item"):
		try_pocket_carried_light_item()
	elif event.is_action_pressed("drop_throw"):
		drop_or_throw_active(true)
	elif event.is_action_pressed("use_utility"):
		_is_live_input_interaction = true
		try_use_utility()
		_is_live_input_interaction = false
	elif event.is_action_pressed("ping_mark"):
		try_ping_mark()
	elif (
		(InputMap.has_action("reload_weapon") and event.is_action_pressed("reload_weapon"))
		or (InputMap.has_action("reload") and event.is_action_pressed("reload"))
	):
		_is_live_input_interaction = true
		try_reload()
		_is_live_input_interaction = false
	elif event.is_action_pressed("primary_attack"):
		if can_use_weapons() and _is_equipped_melee_combat_weapon() and weapon_system != null:
			_begin_melee_charge_input()
		else:
			_is_live_input_interaction = true
			try_primary_action()
			_is_live_input_interaction = false
	elif event.is_action_released("primary_attack"):
		if _melee_charging:
			_is_live_input_interaction = true
			_release_melee_charge_attack()
			_is_live_input_interaction = false
	elif (
		event.is_action_pressed("aim_secondary")
		or (InputMap.has_action("secondary_attack") and event.is_action_pressed("secondary_attack"))
	):
		if not _is_equipped_ranged_firearm():
			try_secondary_action()
	else:
		_check_hotbar_slot_hotkeys(event)


func apply_mouse_look_delta(relative_px: Vector2) -> void:
	var ads_sens_scale: float = 1.0
	if _ads_blend > 0.01 and _is_equipped_ranged_firearm():
		var eq_gun: String = get_equipped_item_id()
		ads_sens_scale = lerpf(1.0, 0.48 if eq_gun == "barrett_50cal" else 0.74, _ads_blend)
	var eff_sens: float = MOUSE_SENSITIVITY * clampf(_cfg_mouse_sens_mult, 0.1, 4.0) * ads_sens_scale
	var pitch_sign: float = 1.0 if _cfg_invert_y else -1.0
	if state == State.DRIVING_CAR:
		# Fix P1.2: 360° horizontal orbit in 3rd-person [V], and ±65° windshield look in 1st-person!
		if is_third_person and spring_arm_3p != null:
			spring_arm_3p.rotation.y -= relative_px.x * eff_sens
		elif head_pivot != null:
			head_pivot.rotation.y = clampf(head_pivot.rotation.y - relative_px.x * eff_sens, deg_to_rad(-65.0), deg_to_rad(65.0))
	else:
		rotate_y(-relative_px.x * eff_sens)
	head_pitch = clampf(head_pitch + pitch_sign * relative_px.y * eff_sens, deg_to_rad(-82.0), deg_to_rad(82.0))
	if head_pivot != null:
		head_pivot.rotation.x = head_pitch
	if spring_arm_3p != null:
		spring_arm_3p.rotation.x = clampf(head_pitch * 0.65, deg_to_rad(-45.0), deg_to_rad(35.0))


func _process(delta: float) -> void:
	if _hitstop_visual_timer > 0.0:
		_hitstop_visual_timer = maxf(0.0, _hitstop_visual_timer - delta)
		if _hitstop_visual_timer <= 0.0 and _vm_tween != null and _vm_tween.is_valid():
			_vm_tween.play()
	_update_carried_condition_cache()
	_update_3p_coop_character_pose(delta)
	update_throw_arc_preview()


func _physics_process(delta: float) -> void:
	current_hp = hp
	if _slow_timer > 0.0:
		_slow_timer = maxf(0.0, _slow_timer - delta)
		if _slow_timer <= 0.0:
			_active_slow_ratio = 0.0
	step_sleep_gas_state(delta)
	_update_carried_condition_cache()

	if being_carried_by != null and is_instance_valid(being_carried_by):
		return

	if not is_local_player_authority():
		_apply_capsule_dimensions(is_crouching or is_hidden_in_spot or state == State.DOWNED_CRAWLING)
		_sync_collision_for_state()
		if visual_root_3p != null:
			visual_root_3p.visible = not is_hidden_in_spot
		if carried_light_item != null and is_instance_valid(carried_light_item):
			carried_light_item.visible = not is_hidden_in_spot
		if head_pivot != null:
			head_pivot.rotation.x = head_pitch

	_update_carry_spring_sway(delta)

	if state == State.CARRYING_HEAVY:
		if carried_heavy_node == null or not is_instance_valid(carried_heavy_node):
			_set_carried_refs(null)
			_set_state_internal(State.NORMAL)
		else:
			_sync_carried_object_transform()
	elif state == State.CARRYING_LIGHT or (carried_light_item != null and is_instance_valid(carried_light_item)):
		if carried_light_item == null or not is_instance_valid(carried_light_item):
			_set_carried_light_refs(null)
			if state == State.CARRYING_LIGHT:
				_set_state_internal(State.NORMAL)
		else:
			_sync_carried_light_transform(delta)

	if is_local_player_authority():
		var ui_blocking_now: bool = _is_ui_blocking_gameplay_input()
		_update_ui_focus_and_mouse_capture_guard(ui_blocking_now)
		_step_active_pickpocket_guard()
		if is_piloting_drone():
			_step_recon_drone_piloting_physics(delta, ui_blocking_now)
			_update_visceral_camera_trauma_and_low_hp(delta)
			return
		if (
			state == State.CARRYING_LIGHT
			and not ui_blocking_now
			and InputMap.has_action("pocket_item")
			and Input.is_action_just_pressed("pocket_item")
		):
			try_pocket_carried_light_item()
		_update_voice_speaker_position()
		_step_throttled_prompt_scan(delta)
		_step_combat_charge_combo_and_ads(delta, ui_blocking_now)
		_handle_continuous_auto_fire()
		_physics_move_local(delta)
		_update_visceral_camera_trauma_and_low_hp(delta)
		update_dynamic_camera_fov(delta)
		update_throw_arc_preview()


func _physics_move_local(delta: float) -> void:
	if state == State.DRIVING_CAR:
		if current_vehicle == null or not is_instance_valid(current_vehicle):
			on_exited_vehicle(global_position)
		else:
			_update_head_height(delta)
		return

	if state == State.CUFFED_JAILED:
		velocity = Vector3(0.0, velocity.y - _gravity * delta if not is_on_floor() else 0.0, 0.0)
		move_and_slide()
		return

	if is_sleep_gassed:
		is_sprinting = false
		velocity.x = move_toward(velocity.x, 0.0, 28.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 28.0 * delta)
		if not is_on_floor():
			velocity.y -= _gravity * delta
		move_and_slide()
		_update_head_height(delta)
		_update_viewmodel_walk_bob(delta, false)
		return

	var input_vec: Vector2 = Vector2.ZERO
	var crouch_input: bool = false
	var sprint_input: bool = false
	var jump_input: bool = false
	var ui_blocked: bool = _is_ui_blocking_gameplay_input()
	if not ui_blocked:
		input_vec = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		jump_input = Input.is_action_just_pressed("jump")
		if _cfg_toggle_crouch:
			if Input.is_action_just_pressed("crouch"):
				_crouch_toggle_latched = not (is_crouching or _crouch_toggle_latched)
				_manual_crouch_override = false
			if state not in [State.NORMAL, State.CARRYING_LIGHT]:
				_crouch_toggle_latched = false
			crouch_input = _crouch_toggle_latched
		else:
			_crouch_toggle_latched = false
			crouch_input = Input.is_action_pressed("crouch")

		if _cfg_toggle_sprint:
			if Input.is_action_just_pressed("sprint"):
				_sprint_toggle_latched = not _sprint_toggle_latched
			if input_vec.length_squared() <= 0.01 or is_crouching or crouch_input or _sprint_exhausted_lock or not _can_sprint_now():
				_sprint_toggle_latched = false
			sprint_input = _sprint_toggle_latched
		else:
			_sprint_toggle_latched = false
			sprint_input = Input.is_action_pressed("sprint")
	else:
		_sprint_toggle_latched = false
		if is_pickpocketing and _is_minigame_overlay_active():
			if _cfg_toggle_crouch:
				if Input.is_action_just_pressed("crouch"):
					_crouch_toggle_latched = not (is_crouching or _crouch_toggle_latched)
				crouch_input = _crouch_toggle_latched
			else:
				# Preserve Hold-Crouch during PickpocketMinigameUI unless player releases [Ctrl]!
				if _pickpocket_crouch_action_was_held:
					crouch_input = Input.is_action_pressed("crouch")
				else:
					crouch_input = is_crouching
		else:
			crouch_input = _crouch_toggle_latched if _cfg_toggle_crouch else false
		if _melee_lunge_timer > 0.0 or _melee_lunge_pending_sweep:
			_melee_lunge_timer = 0.0
			_melee_lunge_vel = Vector3.ZERO
			_melee_lunge_target = null
			_melee_lunge_pending_sweep = false

	if is_hidden_in_spot:
		var wants_jump_exit: bool = (not _is_ui_blocking_gameplay_input()) and (jump_input or Input.is_action_pressed("jump"))
		if _hide_move_release_grace > 0.0:
			if input_vec.length_squared() <= 0.04:
				_hide_move_release_grace = 0.0
			else:
				_hide_move_release_grace = maxf(0.0, _hide_move_release_grace - delta)
		if wants_jump_exit or (_hide_move_release_grace <= 0.0 and input_vec.length_squared() > 0.04):
			exit_hiding_spot()
		else:
			velocity = Vector3.ZERO
			is_sprinting = false
			is_crouching = true
			_apply_capsule_dimensions(true)
			var anchor_target: Vector3 = Vector3(active_hiding_spot_pos.x, active_hiding_spot_pos.y + 0.02, active_hiding_spot_pos.z)
			if is_inside_tree():
				global_position = global_position.lerp(anchor_target, minf(1.0, delta * 18.0))
			else:
				position = position.lerp(anchor_target, minf(1.0, delta * 18.0))
			_update_head_height(delta)
			_update_viewmodel_walk_bob(delta, false)
			return

	var wish_dir: Vector3 = (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()

	# Fix P0.1: Crouch capsule shrink (1.72m -> 1.05m) + overhead raycast before standing up!
	if state == State.DOWNED_CRAWLING:
		is_crouching = false
		is_sprinting = false
		_apply_capsule_dimensions(true)
	else:
		if crouch_input:
			_manual_crouch_override = false
		var wants_crouch: bool = (state in [State.NORMAL, State.CARRYING_LIGHT]) and (crouch_input or _manual_crouch_override)
		if wants_crouch:
			is_crouching = true
			_apply_capsule_dimensions(true)
		elif is_crouching:
			if _can_stand_up_safely():
				is_crouching = false
				_apply_capsule_dimensions(false)
			else:
				_apply_capsule_dimensions(true)
		else:
			_apply_capsule_dimensions(false)

	# Fix #21: Stamina drain (20/s), scaled regen (16 + 0.12*max_stamina), delay (0.85s / 1.35s), hysteresis (>=15.0); RMB ADS breaks sprint cleanly!
	var wants_sprint: bool = sprint_input and not is_ads and wish_dir.length_squared() > 0.01 and not is_crouching
	if wants_sprint and _can_sprint_now():
		is_sprinting = true
		stamina = maxf(0.0, stamina - SPRINT_STAMINA_DRAIN * delta)
		if stamina <= 0.55:
			stamina = 0.0
			is_sprinting = false
			_sprint_exhausted_lock = true
			_stamina_regen_delay_timer = STAMINA_REGEN_DELAY_EXHAUSTED
		else:
			_stamina_regen_delay_timer = STAMINA_REGEN_DELAY_NORMAL
	else:
		is_sprinting = false
		if _stamina_regen_delay_timer > 0.0:
			_stamina_regen_delay_timer = maxf(0.0, _stamina_regen_delay_timer - delta)
		else:
			var regen_rate: float = STAMINA_REGEN_BASE + STAMINA_REGEN_MAX_RATIO * max_stamina
			stamina = minf(max_stamina, stamina + regen_rate * delta)
		if _sprint_exhausted_lock and stamina >= SPRINT_RECOVERY_HYSTERESIS:
			_sprint_exhausted_lock = false
	current_stamina = stamina

	# Target speed scaled by move_speed_lv (+12.5%/lv -> up to +50%) and Taser slow
	var speed_mult: float = get_move_speed_multiplier() * (1.0 - clampf(_active_slow_ratio, 0.0, 0.75))
	var target_speed: float = BASE_WALK_SPEED * speed_mult
	if state == State.DOWNED_CRAWLING:
		target_speed = DOWNED_CRAWL_SPEED
	elif is_crouching:
		target_speed = BASE_CROUCH_SPEED * speed_mult
	elif is_sprinting:
		target_speed = BASE_SPRINT_SPEED * speed_mult
		if state == State.CARRYING_HEAVY:
			target_speed *= 0.86
	elif state == State.CARRYING_HEAVY:
		target_speed = BASE_WALK_SPEED * speed_mult * HEAVY_CARRY_WALK_FACTOR
	elif _ads_blend > 0.02 and _is_equipped_ranged_firearm():
		target_speed *= lerpf(1.0, 0.78, _ads_blend)

	if ui_blocked:
		velocity.x = 0.0
		velocity.z = 0.0
	elif wish_dir.length_squared() > 0.001:
		velocity.x = wish_dir.x * target_speed
		velocity.z = wish_dir.z * target_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, 24.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 24.0 * delta)

	# Season 5: Close-Range Jolt-Collided Melee Lunge step-in (standing ~0.65m / crouch stealth ~0.45m, 0 modal slide, stops at striking distance or wall!)
	if _melee_lunge_timer > 0.0 and not ui_blocked and state == State.NORMAL:
		var step_dt: float = minf(delta, _melee_lunge_timer)
		_melee_lunge_timer = maxf(0.0, _melee_lunge_timer - delta)
		var stop_lunge: bool = is_on_wall()
		if not stop_lunge and _melee_lunge_target != null and is_instance_valid(_melee_lunge_target) and _melee_lunge_target.is_inside_tree():
			var d_tgt: float = Vector2(
				_melee_lunge_target.global_position.x - global_position.x,
				_melee_lunge_target.global_position.z - global_position.z
			).length()
			if d_tgt <= MELEE_LUNGE_MIN_DIST:
				stop_lunge = true
		if stop_lunge:
			_melee_lunge_timer = 0.0
			_melee_lunge_vel = Vector3.ZERO
			_melee_lunge_target = null
		else:
			var base_vx: float = wish_dir.x * target_speed if wish_dir.length_squared() > 0.001 else 0.0
			var base_vz: float = wish_dir.z * target_speed if wish_dir.length_squared() > 0.001 else 0.0
			var dt_ratio: float = clampf(step_dt / maxf(delta, 0.001), 0.0, 1.0)
			velocity.x = base_vx + _melee_lunge_vel.x * dt_ratio
			velocity.z = base_vz + _melee_lunge_vel.z * dt_ratio
			if _melee_lunge_timer <= 0.0:
				_melee_lunge_vel = Vector3.ZERO
				_melee_lunge_target = null

	var was_airborne_before_slide: bool = not is_on_floor()
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif state in [State.NORMAL, State.CARRYING_LIGHT] and jump_input:
		velocity.y = JUMP_VELOCITY * (0.85 if is_crouching else 1.0)
	var pre_slide_vy: float = velocity.y

	move_and_slide()
	if _melee_lunge_pending_sweep:
		if ui_blocked or state != State.NORMAL or weapon_system == null:
			_melee_lunge_pending_sweep = false
		else:
			var def_out: Dictionary = weapon_system.try_complete_deferred_lunge_sweep(
				_melee_lunge_sweep_weapon,
				_get_aim_origin(),
				_get_aim_direction(),
				_melee_lunge_sweep_heavy,
				_melee_lunge_sweep_combo
			)
			var def_hits: Array = def_out.get("hits", []) as Array
			if not def_hits.is_empty():
				_melee_lunge_pending_sweep = false
				var def_bs: bool = bool(def_out.get("did_backstab", false))
				trigger_visual_hitstop(0.042 if _melee_lunge_sweep_heavy else 0.038, 1.35 if (_melee_lunge_sweep_heavy or def_bs) else 1.0)
				_refresh_combat_reticle_probe()
			elif _melee_lunge_timer <= 0.0:
				_melee_lunge_pending_sweep = false
	var on_floor_now: bool = is_on_floor()
	if (was_airborne_before_slide or not _was_on_floor_prev) and on_floor_now and pre_slide_vy < -1.35:
		trigger_landing_camera_dip(-pre_slide_vy)
		if not is_crouching and pre_slide_vy < -2.2:
			play_surface_footstep_sfx(false, true)
	_was_on_floor_prev = on_floor_now

	if wish_dir.length_squared() > 0.01 and is_on_wall():
		try_step_up_low_sill(wish_dir)
	_update_head_height(delta)
	_update_viewmodel_walk_bob(delta, wish_dir.length_squared() > 0.04 and on_floor_now)

	# Footstep noise & surface-aware SFX: sprinting emits 9.0m NoiseBus + surface-aware sprint step; walking plays quiet surface step; crouching is silent!
	if on_floor_now and wish_dir.length_squared() > 0.05:
		if is_sprinting and not is_crouching:
			_footstep_noise_timer -= delta
			if _footstep_noise_timer <= 0.0:
				_footstep_noise_timer = 0.33
				ModelLoaderHelper.emit_world_noise(self, global_position, get_effective_sprint_noise_radius(), "footstep_sprint", peer_id)
				play_surface_footstep_sfx(true, false)
		elif not is_crouching and state in [State.NORMAL, State.CARRYING_LIGHT, State.CARRYING_HEAVY]:
			_walk_sfx_timer -= delta
			if _walk_sfx_timer <= 0.0:
				_walk_sfx_timer = 0.48
				play_surface_footstep_sfx(false, false)


func set_crouch_state(enable_crouch: bool) -> bool:
	if not enable_crouch and is_crouching and not _can_stand_up_safely():
		return false
	_manual_crouch_override = enable_crouch
	_crouch_toggle_latched = enable_crouch if _cfg_toggle_crouch else false
	is_crouching = enable_crouch
	_apply_capsule_dimensions(enable_crouch or state == State.DOWNED_CRAWLING)
	if head_pivot != null:
		head_pivot.position.y = 0.88 if is_crouching else 1.52
	return true


func set_crouch(enable_crouch: bool) -> bool:
	return set_crouch_state(enable_crouch)


func get_capsule_height() -> float:
	if body_collision != null and body_collision.shape is CapsuleShape3D:
		return (body_collision.shape as CapsuleShape3D).height
	return STANDING_CAPSULE_HEIGHT


## Smoothly steps over <= 0.48m curbs and cut/broken window sills when headroom is clear.
func try_step_up_low_sill(horiz_dir: Vector3) -> bool:
	if not is_inside_tree():
		return false
	var flat_dir: Vector3 = Vector3(horiz_dir.x, 0.0, horiz_dir.z)
	if flat_dir.length_squared() < 0.001:
		return false
	flat_dir = flat_dir.normalized()

	var step_h: float = 0.48
	var pull_back_xf: Transform3D = global_transform.translated(-flat_dir * 0.08)
	if test_move(pull_back_xf, Vector3(0.0, step_h, 0.0)):
		return false
	var raised_xf: Transform3D = pull_back_xf.translated(Vector3(0.0, step_h, 0.0))
	if test_move(raised_xf, flat_dir * 0.36):
		return false

	global_position = raised_xf.origin + flat_dir * 0.22
	return true


func _apply_capsule_dimensions(compact: bool) -> void:
	if body_collision == null or not (body_collision.shape is CapsuleShape3D):
		return
	var cap: CapsuleShape3D = body_collision.shape as CapsuleShape3D
	var target_h: float = CROUCH_CAPSULE_HEIGHT if compact else STANDING_CAPSULE_HEIGHT
	cap.radius = CAPSULE_RADIUS
	if absf(cap.height - target_h) > 0.005:
		cap.height = target_h
		body_collision.position.y = target_h * 0.5


func _can_stand_up_safely() -> bool:
	if not is_inside_tree():
		return true
	var world: World3D = get_world_3d()
	if world == null:
		return true
	var mask: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	var excl: Array[RID] = [get_rid()]
	if carried_heavy_node is CollisionObject3D and is_instance_valid(carried_heavy_node):
		excl.append((carried_heavy_node as CollisionObject3D).get_rid())
	if carried_light_item is CollisionObject3D and is_instance_valid(carried_light_item):
		excl.append((carried_light_item as CollisionObject3D).get_rid())
	var offsets: Array[Vector3] = [
		Vector3.ZERO,
		Vector3(0.18, 0.0, 0.0),
		Vector3(-0.18, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.18),
		Vector3(0.0, 0.0, -0.18),
	]
	for off: Vector3 in offsets:
		var from_pt: Vector3 = global_position + off + Vector3(0.0, CROUCH_CAPSULE_HEIGHT - 0.12, 0.0)
		var to_pt: Vector3 = global_position + off + Vector3(0.0, STANDING_CAPSULE_HEIGHT + 0.05, 0.0)
		var q := PhysicsRayQueryParameters3D.create(from_pt, to_pt, mask)
		q.exclude = excl
		var hit: Dictionary = world.direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			return false
	return true


func _clamp_head_ceiling_clearance(desired_local_y: float) -> float:
	if state == State.DRIVING_CAR or not is_inside_tree() or get_world_3d() == null:
		return desired_local_y
	var excl: Array[RID] = [get_rid()]
	if carried_heavy_node is CollisionObject3D and is_instance_valid(carried_heavy_node):
		excl.append((carried_heavy_node as CollisionObject3D).get_rid())
	if carried_light_item is CollisionObject3D and is_instance_valid(carried_light_item):
		excl.append((carried_light_item as CollisionObject3D).get_rid())
	var base_pos: Vector3 = global_position
	var start_y: float = minf(0.75, desired_local_y - 0.05)
	var q := PhysicsRayQueryParameters3D.create(
		base_pos + Vector3(0.0, start_y, 0.0),
		base_pos + Vector3(0.0, desired_local_y + 0.20, 0.0),
		LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	)
	q.exclude = excl
	q.collide_with_bodies = true
	q.collide_with_areas = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return desired_local_y
	var hit_pt: Vector3 = hit["position"] as Vector3
	var max_safe_y: float = maxf(0.46, (hit_pt.y - base_pos.y) - 0.18)
	return minf(desired_local_y, max_safe_y)


func get_last_footstep_surface() -> String:
	return _last_footstep_surface


func get_last_footstep_pitch() -> float:
	return _last_footstep_pitch


func detect_floor_surface_type() -> String:
	var best_surf: String = "concrete"
	var first_hit_y: float = NAN
	var hit_non_terrain_specific: bool = false

	if is_inside_tree() and get_world_3d() != null:
		var orig: Vector3 = global_position + Vector3(0.0, 0.28, 0.0)
		var dest: Vector3 = global_position + Vector3(0.0, -0.48, 0.0)
		var excl: Array[RID] = [get_rid()]
		for _pass_f: int in range(4):
			var q := PhysicsRayQueryParameters3D.create(
				orig,
				dest,
				LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
			)
			q.exclude = excl
			q.collide_with_bodies = true
			q.collide_with_areas = false
			var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
			if hit.is_empty():
				break
			var hit_pt: Vector3 = hit["position"] as Vector3
			if is_nan(first_hit_y):
				first_hit_y = hit_pt.y
			elif absf(hit_pt.y - first_hit_y) > 0.08:
				break
			var col_obj: Object = hit.get("collider") as Object
			var surf_cand: String = _classify_surface_collider(col_obj)
			var col_nm: String = (col_obj as Node).name.to_lower() if (col_obj is Node) else ""
			var is_base_terrain: bool = col_nm.contains("groundterrain") or col_nm.contains("terrain")
			if surf_cand == "metal" or hit_pt.y > 0.16:
				return surf_cand
			if not is_base_terrain and (surf_cand != "concrete" or col_nm.contains("sidewalk") or col_nm.contains("curb")):
				best_surf = surf_cand
				hit_non_terrain_specific = true
				break
			if not hit_non_terrain_specific:
				best_surf = surf_cand
			if col_obj is CollisionObject3D:
				excl.append((col_obj as CollisionObject3D).get_rid())
			else:
				break

	# Wave Q3 (#336 #4): Check visual floor MeshInstance3D slabs (e.g. non-collidable MainAsphaltRoad, SidewalkWest/East, HouseFloor/VillaFloor resting on GroundTerrain)
	if not hit_non_terrain_specific and is_inside_tree() and absf(global_position.y) <= 0.36:
		var overlay_surf: String = _detect_visual_floor_mesh_overlay_surface(global_position)
		if not overlay_surf.is_empty():
			return overlay_surf

	if not is_nan(first_hit_y):
		return best_surf
	if get_slide_collision_count() > 0:
		for s_idx: int in range(get_slide_collision_count()):
			var sc: KinematicCollision3D = get_slide_collision(s_idx)
			if sc != null and sc.get_normal().y > 0.55:
				var sc_surf: String = _classify_surface_collider(sc.get_collider())
				if sc_surf != "concrete":
					return sc_surf
				best_surf = sc_surf
	return best_surf


func _get_cached_visual_floor_meshes() -> Array[MeshInstance3D]:
	if not is_inside_tree() or get_tree() == null:
		return _visual_floor_meshes
	var scene_root: Node = get_tree().current_scene if get_tree().current_scene != null else get_parent()
	if scene_root == null:
		return _visual_floor_meshes
	var sc_id: int = scene_root.get_instance_id()
	if sc_id != _visual_floor_cache_scene_id or _visual_floor_meshes.is_empty():
		_visual_floor_cache_scene_id = sc_id
		_visual_floor_meshes.clear()
		_collect_visual_floor_meshes_recursive(scene_root)
	return _visual_floor_meshes


func _collect_visual_floor_meshes_recursive(node: Node) -> void:
	if node == null or not is_instance_valid(node) or node == self:
		return
	if node is CharacterBody3D or node is RigidBody3D:
		return
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.visible and mi.mesh != null and mi.is_inside_tree():
			var local_aabb: AABB = mi.get_aabb()
			var sc: Vector3 = mi.global_transform.basis.get_scale().abs()
			var wx: float = local_aabb.size.x * sc.x
			var wy: float = local_aabb.size.y * sc.y
			var wz: float = local_aabb.size.z * sc.z
			if wx >= 1.25 and wz >= 1.25 and wy <= 0.90:
				var top_y: float = mi.global_position.y + (local_aabb.position.y + local_aabb.size.y) * sc.y
				if top_y >= -0.25 and top_y <= 0.42:
					_visual_floor_meshes.append(mi)
	for ch: Node in node.get_children():
		_collect_visual_floor_meshes_recursive(ch)


func _detect_visual_floor_mesh_overlay_surface(feet_pos: Vector3) -> String:
	var candidates: Array[MeshInstance3D] = _get_cached_visual_floor_meshes()
	if candidates.is_empty():
		return ""
	var best_mi: MeshInstance3D = null
	var best_area: float = INF
	var best_top_y: float = -INF

	for mi: MeshInstance3D in candidates:
		if mi == null or not is_instance_valid(mi) or not mi.is_inside_tree() or not mi.visible:
			continue
		var xf: Transform3D = mi.global_transform
		var local_pt: Vector3 = xf.affine_inverse() * feet_pos
		var aabb: AABB = mi.get_aabb()
		if (
			local_pt.x < aabb.position.x - 0.04
			or local_pt.x > aabb.position.x + aabb.size.x + 0.04
			or local_pt.z < aabb.position.z - 0.04
			or local_pt.z > aabb.position.z + aabb.size.z + 0.04
		):
			continue
		var sc: Vector3 = xf.basis.get_scale().abs()
		var top_y: float = xf.origin.y + (aabb.position.y + aabb.size.y) * sc.y
		if absf(top_y - feet_pos.y) > 0.24:
			continue
		var area: float = (aabb.size.x * sc.x) * (aabb.size.z * sc.z)
		# Smaller horizontal overlay slabs (HouseFloor 72m², Sidewalk 240m², Road 1200m²) take priority over 25,000m² GroundTerrain!
		if area < best_area * 0.82 or (absf(area - best_area) <= best_area * 0.18 and top_y > best_top_y):
			best_area = area
			best_top_y = top_y
			best_mi = mi

	if best_mi == null:
		return ""
	var target_node: Node = best_mi.get_parent() if (best_mi.get_parent() is StaticBody3D) else best_mi
	return _classify_surface_collider(target_node)


func _classify_surface_collider(col: Object) -> String:
	if col == null or not (col is Node):
		return "concrete"
	var n: Node = col as Node
	if n.has_meta("footstep_surface"):
		return str(n.get_meta("footstep_surface"))
	if n.has_meta("surface_type"):
		return str(n.get_meta("surface_type"))

	if (
		n is TeamVan3D
		or n.is_in_group("team_van")
		or n.is_in_group("stealable_car")
		or n.is_in_group("armored_truck")
		or n.is_in_group("police_interceptor")
	):
		return "metal"
	if col is CollisionObject3D and (((col as CollisionObject3D).collision_layer & LAYER_VEHICLE_BODY) != 0):
		return "metal"

	var nm_chain: String = n.name.to_lower()
	if n.get_parent() != null:
		nm_chain += " " + n.get_parent().name.to_lower()

	if (
		nm_chain.contains("grass")
		or nm_chain.contains("lawn")
		or nm_chain.contains("turf")
		or nm_chain.contains("verge")
		or nm_chain.contains("garden")
	):
		return "grass"
	if (
		nm_chain.contains("van")
		or nm_chain.contains("ramp")
		or nm_chain.contains("steel")
		or nm_chain.contains("metal")
		or nm_chain.contains("container")
		or nm_chain.contains("grate")
		or nm_chain.contains("catwalk")
		or nm_chain.contains("vaultdoor")
	):
		return "metal"
	if (
		nm_chain.contains("wood")
		or nm_chain.contains("plank")
		or nm_chain.contains("parquet")
		or nm_chain.contains("porch")
		or nm_chain.contains("crate")
		or nm_chain.contains("table")
		or nm_chain.contains("desk")
		or nm_chain.contains("bed")
		or nm_chain.contains("shelf")
		or nm_chain.contains("cabinet")
	):
		return "wood"

	# Inspect MeshInstance3D (self AND children) material texture / shader / metallic cues
	var mesh_list: Array[MeshInstance3D] = []
	if n is MeshInstance3D:
		mesh_list.append(n as MeshInstance3D)
	for ch: Node in n.get_children():
		if ch is MeshInstance3D:
			mesh_list.append(ch as MeshInstance3D)
	for mi: MeshInstance3D in mesh_list:
		var mat: Material = mi.material_override
		if mat == null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
			mat = mi.get_surface_override_material(0)
			if mat == null:
				mat = mi.mesh.surface_get_material(0)
		if mat is ShaderMaterial:
			var sm: ShaderMaterial = mat as ShaderMaterial
			var spath: String = sm.shader.resource_path.to_lower() if (sm.shader != null) else ""
			if spath.contains("asphalt") or spath.contains("road"):
				return "asphalt"
			if spath.contains("grass"):
				return "grass"
		elif mat is StandardMaterial3D:
			var std: StandardMaterial3D = mat as StandardMaterial3D
			var tpath: String = std.albedo_texture.resource_path.to_lower() if (std.albedo_texture != null) else ""
			if tpath.contains("grass"):
				return "grass"
			if tpath.contains("wood"):
				return "wood"
			if tpath.contains("steel") or tpath.contains("metal") or std.metallic >= 0.50:
				return "metal"
			if tpath.contains("asphalt"):
				return "asphalt"
			if tpath.contains("concrete") or tpath.contains("marble") or tpath.contains("brick"):
				return "concrete"
			var c: Color = std.albedo_color
			if c.g > c.r * 1.25 and c.g > c.b * 1.25 and std.roughness >= 0.88:
				return "grass"

	if nm_chain.contains("housefloor"):
		return "wood"
	if nm_chain.contains("road") or nm_chain.contains("asphalt") or nm_chain.contains("street") or nm_chain.contains("courtyard") or nm_chain.contains("lot"):
		return "asphalt"
	return "concrete"


func _get_or_build_surface_step_stream(surface: String, sprinting: bool) -> AudioStreamWAV:
	var key: String = "%s_%s" % [surface, "sprint" if sprinting else "walk"]
	if _surface_step_streams.has(key):
		return _surface_step_streams[key] as AudioStreamWAV

	var mix_rate: int = 22050
	var dur: float = 0.105 if sprinting else 0.088
	var f0: float = 190.0
	var f1: float = 78.0
	var ring_freq: float = 0.0
	var ring_mix: float = 0.0
	var noise_mix: float = 0.36
	var gain: float = 0.40 if sprinting else 0.28

	match surface:
		"metal":
			dur = 0.125 if sprinting else 0.102
			f0 = 225.0 if sprinting else 185.0
			f1 = 86.0
			ring_freq = 945.0
			ring_mix = 0.34
			noise_mix = 0.22
			gain = 0.46 if sprinting else 0.33
		"wood":
			dur = 0.112 if sprinting else 0.094
			f0 = 152.0 if sprinting else 126.0
			f1 = 58.0
			ring_freq = 365.0
			ring_mix = 0.26
			noise_mix = 0.24
			gain = 0.44 if sprinting else 0.31
		"grass":
			dur = 0.118 if sprinting else 0.098
			f0 = 96.0
			f1 = 46.0
			ring_freq = 1650.0
			ring_mix = 0.10
			noise_mix = 0.78
			gain = 0.30 if sprinting else 0.21
		"asphalt":
			dur = 0.095 if sprinting else 0.082
			f0 = 235.0 if sprinting else 185.0
			f1 = 92.0
			ring_freq = 1320.0
			ring_mix = 0.14
			noise_mix = 0.46
			gain = 0.40 if sprinting else 0.28
		_:
			dur = 0.092 if sprinting else 0.080
			f0 = 208.0 if sprinting else 168.0
			f1 = 82.0
			ring_freq = 640.0
			ring_mix = 0.12
			noise_mix = 0.38
			gain = 0.38 if sprinting else 0.27

	var samples: int = maxi(int(dur * float(mix_rate)), 64)
	var pcm := PackedByteArray()
	pcm.resize(samples * 2)
	var ph0: float = 0.0
	var ph_ring: float = 0.0
	var seed_st: int = absi(key.hash()) + 4242
	var prev_noise: float = 0.0
	for i: int in range(samples):
		var t: float = float(i) / float(samples)
		var body_env: float = pow(1.0 - t, 1.85)
		var ring_env: float = pow(1.0 - t, 2.75)
		ph0 += TAU * lerpf(f0, f1, t) / float(mix_rate)
		ph_ring += TAU * ring_freq / float(mix_rate)
		seed_st = int((seed_st * 1103515245 + 12345) & 0x7fffffff)
		var white: float = (float(seed_st % 65536) / 32768.0) - 1.0
		var shaped_noise: float = (white - prev_noise * 0.55) if surface == "grass" else white
		prev_noise = white
		var tone: float = sin(ph0) * (1.0 - ring_mix) + (sin(ph_ring) * ring_mix * ring_env)
		var s_val: float = (tone * (1.0 - noise_mix) + shaped_noise * noise_mix) * body_env * gain
		pcm.encode_s16(i * 2, clampi(int(round(s_val * 32767.0)), -32768, 32767))

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.data = pcm
	_surface_step_streams[key] = wav
	return wav


func play_surface_footstep_sfx(sprinting: bool, is_landing_thud: bool = false) -> String:
	var surf: String = detect_floor_surface_type()
	_footstep_step_toggle = not _footstep_step_toggle
	var alt_bias: float = 0.032 if _footstep_step_toggle else -0.032
	var base_pitch: float = 1.0
	var base_vol_db: float = -3.8 if sprinting else -9.2
	match surf:
		"metal":
			base_pitch = (1.14 if sprinting else 1.06) + alt_bias
			base_vol_db = -2.6 if sprinting else -7.6
		"wood":
			base_pitch = (0.95 if sprinting else 0.89) + alt_bias
			base_vol_db = -3.2 if sprinting else -8.2
		"grass":
			base_pitch = (1.19 if sprinting else 1.13) + alt_bias
			base_vol_db = -6.2 if sprinting else -11.5
		"asphalt":
			base_pitch = (1.06 if sprinting else 1.01) + alt_bias
			base_vol_db = -3.6 if sprinting else -8.8
		_:
			base_pitch = (1.01 if sprinting else 0.97) + alt_bias
			base_vol_db = -3.8 if sprinting else -9.0

	if is_landing_thud:
		base_pitch *= 0.91
		base_vol_db += 2.2

	_last_footstep_surface = surf
	_last_footstep_pitch = base_pitch

	var pos: Vector3 = global_position if is_inside_tree() else position
	var surf_wav_id: String = "step_%s" % ("concrete" if surf == "asphalt" and not ResourceLoader.exists("res://assets/audio/sfx/step_asphalt.wav") else surf)
	var step_sfx_id: String = (
		surf_wav_id
		if (ResourceLoader.exists("res://assets/audio/sfx/%s.wav" % surf_wav_id) or FileAccess.file_exists("res://assets/audio/sfx/%s.wav" % surf_wav_id))
		else ("step_sprint" if (sprinting or is_landing_thud) else "step_walk")
	)
	# Keep SfxManager base step events firing for full telemetry & Co-op/QA compatibility
	ModelLoaderHelper.play_sfx_3d(
		self,
		step_sfx_id,
		pos,
		base_vol_db - 2.0,
		0.05,
		false
	)
	if surf == "metal" and (sprinting or is_landing_thud):
		ModelLoaderHelper.play_sfx_3d(self, "metal_thud", pos, -13.5 if not is_landing_thud else -9.5, 0.07, false)

	if (
		DisplayServer.get_name() != "headless"
		and _surface_footstep_player != null
		and is_instance_valid(_surface_footstep_player)
		and _surface_footstep_player.is_inside_tree()
	):
		var st: AudioStreamWAV = _get_or_build_surface_step_stream(surf, sprinting or is_landing_thud)
		if st != null:
			_surface_footstep_player.stop()
			_surface_footstep_player.stream = st
			_surface_footstep_player.volume_db = base_vol_db
			_surface_footstep_player.pitch_scale = clampf(base_pitch, 0.72, 1.42)
			_surface_footstep_player.play()

	footstep_stepped.emit(surf, sprinting, base_pitch)
	return surf


func _can_sprint_now() -> bool:
	if _sprint_exhausted_lock or stamina <= 0.5:
		return false
	if state in [State.NORMAL, State.CARRYING_LIGHT]:
		return true
	if state == State.CARRYING_HEAVY:
		return can_sprint_while_carrying()
	return false


func _update_head_height(delta: float) -> void:
	if head_pivot == null:
		return
	var target_y: float = 1.52
	if state == State.DRIVING_CAR:
		# Fix P1.2: Cabin eye height 0.88 + DriverSeatMarker 0.24 = 1.12m (< 1.38m car roof!)
		target_y = 0.88
	elif state == State.DOWNED_CRAWLING:
		target_y = 0.48
	elif is_sleep_gassed:
		target_y = 0.52
	elif is_crouching or is_hidden_in_spot:
		target_y = 0.88
	target_y = _clamp_head_ceiling_clearance(target_y)
	head_pivot.position.y = minf(lerpf(head_pivot.position.y, target_y, minf(1.0, delta * 14.0)), target_y + 0.04)


func _get_equipped_weight_inertia_scale() -> float:
	if state == State.CARRYING_HEAVY:
		return 1.95
	if state == State.CARRYING_LIGHT or _equipped_is_light_loot:
		return 0.95
	var eq_id: String = get_equipped_item_id()
	if eq_id in ["barrett_50cal", "hammer", "axe"]:
		return 1.80
	if eq_id in ["ak47", "crowbar", "bat", "blowtorch", "tactical_duffle", "spike_strip"]:
		return 1.35
	if eq_id in ["knife", "silenced_pistol", "fists", ""]:
		return 0.82
	return 1.05


func _update_viewmodel_walk_bob(delta: float, is_moving: bool) -> void:
	if fp_hands_root == null:
		return
	if _hitstop_visual_timer > 0.0:
		return
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt > 0.0:
		_recoil_spring_vel += (-_recoil_spring_pos * 185.0 - _recoil_spring_vel * 18.5) * dt
		_recoil_spring_pos = (_recoil_spring_pos + _recoil_spring_vel * dt).limit_length(0.18)
		_recoil_spring_pitch_vel += (-_recoil_spring_pitch * 195.0 - _recoil_spring_pitch_vel * 19.0) * dt
		_recoil_spring_pitch = clampf(_recoil_spring_pitch + _recoil_spring_pitch_vel * dt, -deg_to_rad(14.0), deg_to_rad(22.0))

	if _vm_animating:
		return

	var base_rest: Vector3 = FP_HANDS_REST_POS
	if state == State.CARRYING_LIGHT or _equipped_is_light_loot:
		base_rest = FP_HANDS_LIGHT_CRADLE_POS
	elif state == State.CARRYING_HEAVY:
		base_rest = FP_HANDS_REST_POS + Vector3(0.0, -0.14, -0.05)
	elif _ads_blend > 0.005 and _is_equipped_ranged_firearm():
		base_rest = FP_HANDS_REST_POS.lerp(get_ads_hands_target_pos(), _ads_blend)
	_sync_ads_forearm_cuff_visibility()

	var charge_ratio: float = get_heavy_charge_ratio()
	var charge_pos_offset := Vector3.ZERO
	var charge_rot_offset := Vector3.ZERO
	if _melee_charging and charge_ratio > 0.01:
		var eased_c: float = 1.0 - pow(1.0 - charge_ratio, 2.0)
		var tremor: float = sin(float(Time.get_ticks_msec()) * 0.045) * 0.0035 if charge_ratio >= 1.0 else 0.0
		charge_pos_offset = Vector3(0.068 * eased_c + tremor, 0.062 * eased_c, 0.088 * eased_c)
		charge_rot_offset = Vector3(deg_to_rad(25.0 * eased_c), deg_to_rad(-14.0 * eased_c), deg_to_rad(-16.0 * eased_c))

	var ads_damp: float = lerpf(1.0, 0.28, _ads_blend)
	var weight_scale: float = _get_equipped_weight_inertia_scale()
	var inertia_pos: Vector3 = (
		_heavy_sway_offset * 0.90
		if state == State.CARRYING_HEAVY
		else (_carry_sway_offset * (0.58 * weight_scale * ads_damp))
	)
	inertia_pos.y += _landing_dip_offset * 0.46 * ads_damp

	if is_moving and state in [State.NORMAL, State.CARRYING_LIGHT, State.CARRYING_HEAVY]:
		var freq: float = (8.4 if state == State.CARRYING_HEAVY else 11.5) if is_sprinting else (5.6 if state == State.CARRYING_HEAVY else 7.2)
		_bob_accum += delta * freq
		var amp_scale: float = (1.28 if state == State.CARRYING_HEAVY else (1.15 if is_sprinting else 1.0)) * ads_damp
		var bob_x: float = sin(_bob_accum * 0.5) * 0.013 * amp_scale
		var bob_y: float = absf(cos(_bob_accum)) * 0.015 * amp_scale
		var target_pos: Vector3 = base_rest + charge_pos_offset + Vector3(bob_x, -bob_y, 0.0) + inertia_pos + _recoil_spring_pos
		fp_hands_root.position = fp_hands_root.position.lerp(target_pos, minf(1.0, delta * 15.0))
	else:
		_bob_accum += delta * 2.2
		var breath_y: float = sin(_bob_accum) * 0.004 * ads_damp
		var target_idle_pos: Vector3 = base_rest + charge_pos_offset + Vector3(0.0, breath_y, 0.0) + inertia_pos + _recoil_spring_pos
		fp_hands_root.position = fp_hands_root.position.lerp(target_idle_pos, minf(1.0, delta * 13.5))

	var target_hands_rot := Vector3(
		_recoil_spring_pitch + _carry_sway_offset.y * (0.85 * weight_scale * ads_damp) + _landing_pitch_offset * 0.55,
		_carry_sway_offset.x * (0.75 * weight_scale * ads_damp),
		-_carry_sway_offset.x * (1.10 * weight_scale * ads_damp) - _strafe_roll_rad * 0.65
	) + charge_rot_offset
	if state == State.CARRYING_HEAVY:
		target_hands_rot.x += deg_to_rad(12.0)
	fp_hands_root.rotation = fp_hands_root.rotation.lerp(target_hands_rot, minf(1.0, delta * 15.0))

	if light_loot_cradle_anchor != null and _equipped_is_light_loot and state == State.NORMAL:
		light_loot_cradle_anchor.position = LIGHT_LOOT_HOTBAR_ANCHOR_POS + _carry_sway_offset * 0.85
		light_loot_cradle_anchor.rotation = Vector3(
			deg_to_rad(14.0) + _carry_sway_offset.y * 1.2,
			deg_to_rad(-18.0) + _carry_sway_offset.x * 1.1,
			-_carry_sway_offset.x * 1.4
		)


func _get_anchor_offset_in_fp_hands() -> Vector3:
	if fp_hands_root == null or equipped_model_anchor == null:
		return Vector3(0.16, -0.04, 0.0)
	var pt := Vector3.ZERO
	var cur: Node = equipped_model_anchor
	var guard: int = 0
	while cur != null and cur != fp_hands_root and guard < 8:
		if cur is Node3D:
			pt = (cur as Node3D).transform * pt
		cur = cur.get_parent()
		guard += 1
	if cur == fp_hands_root:
		return pt
	return Vector3(0.16, -0.04, 0.0)


func get_ads_hands_target_pos() -> Vector3:
	var anchor_off: Vector3 = _get_anchor_offset_in_fp_hands()
	var eq_id: String = get_equipped_item_id()
	var target_anchor := Vector3(0.0, -0.152, -0.50)
	if eq_id == "barrett_50cal":
		target_anchor = Vector3(0.0, -0.238, -0.60)
	elif eq_id == "ak47":
		target_anchor = Vector3(0.0, -0.168, -0.52)
	return target_anchor - anchor_off


func _sync_ads_forearm_cuff_visibility() -> void:
	var ranged_ads_active: bool = (_ads_blend > 0.22 and _is_equipped_ranged_firearm() and state == State.NORMAL)
	if _fp_right_forearm_cuff != null and is_instance_valid(_fp_right_forearm_cuff):
		_fp_right_forearm_cuff.visible = not ranged_ads_active
	if _fp_right_hand != null and is_instance_valid(_fp_right_hand) and equipped_model_anchor != null and equipped_model_anchor.get_parent() != _fp_right_hand:
		var hide_baked_sleeve: bool = (_ads_blend > 0.45 and _is_equipped_ranged_firearm() and state == State.NORMAL)
		_fp_right_hand.visible = not hide_baked_sleeve


func play_viewmodel_pocket_anim() -> void:
	if fp_hands_root == null or not is_inside_tree():
		return
	if _vm_tween != null and _vm_tween.is_valid():
		_vm_tween.kill()
		_sync_fp_left_hand_visibility()
	_vm_animating = true
	_vm_tween = create_tween()
	_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS + Vector3(0.0, -0.15, 0.06), 0.11)
	_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3(deg_to_rad(-24.0), 0.0, deg_to_rad(10.0)), 0.11)
	_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS, 0.14)
	_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3.ZERO, 0.14)
	_vm_tween.finished.connect(func() -> void: _vm_animating = false)


## Procedural Viewmodel Swing, Recoil & Reload Animations (P1.1 & P1.2)

func play_viewmodel_attack_anim(
	weapon_id: String,
	is_ranged: bool,
	is_heavy_swing: bool = false,
	combo_step: int = 0
) -> void:
	_tp_attack_swing_timer = 0.20 if is_ranged else (0.36 if is_heavy_swing else 0.28)
	_tp_attack_is_ranged = is_ranged
	if fp_hands_root == null or not is_inside_tree():
		return
	if _vm_tween != null and _vm_tween.is_valid():
		_vm_tween.kill()
		_sync_fp_left_hand_visibility()

	var rest_pos: Vector3 = FP_HANDS_REST_POS.lerp(get_ads_hands_target_pos(), _ads_blend) if (is_ranged and _ads_blend > 0.01) else FP_HANDS_REST_POS
	_vm_animating = true
	_vm_tween = create_tween()

	if is_ranged:
		var ads_recoil_mult: float = lerpf(1.0, 0.58, _ads_blend)
		var kick_z: float = 0.055 * ads_recoil_mult
		var kick_pitch_deg: float = 6.5 * ads_recoil_mult
		var cam_kick_deg: float = 0.6 * ads_recoil_mult
		if weapon_id == "barrett_50cal":
			kick_z = 0.14 * ads_recoil_mult
			kick_pitch_deg = 16.0 * ads_recoil_mult
			cam_kick_deg = 2.8 * ads_recoil_mult
		elif weapon_id == "ak47":
			kick_z = 0.075 * ads_recoil_mult
			kick_pitch_deg = 8.5 * ads_recoil_mult
			cam_kick_deg = 1.1 * ads_recoil_mult

		if is_local_player_authority():
			head_pitch = clampf(head_pitch + deg_to_rad(cam_kick_deg), deg_to_rad(-82.0), deg_to_rad(82.0))
			if head_pivot != null:
				head_pivot.rotation.x = head_pitch

		_recoil_spring_vel += Vector3(0.0, 0.24, kick_z * 9.5)
		_recoil_spring_pitch_vel += deg_to_rad(kick_pitch_deg * 7.2)

		_vm_tween.tween_property(fp_hands_root, "position", rest_pos + Vector3(0.0, 0.02, kick_z), 0.042).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3(deg_to_rad(kick_pitch_deg), 0.0, 0.0), 0.042).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_vm_tween.tween_property(fp_hands_root, "position", rest_pos, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3.ZERO, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		# Season 5: 3-Hit Alternating Combo (0: R->L Forehand, 1: L->R Backhand, 2 / Heavy: Overhead Cleave!)
		var step_mod: int = posmod(combo_step, 3)
		if is_heavy_swing or step_mod == 2:
			var smash_dur: float = 0.095 if is_heavy_swing else 0.082
			_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS + Vector3(0.02, 0.085, 0.06), 0.055)
			_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3(deg_to_rad(30.0), deg_to_rad(-6.0), deg_to_rad(-8.0)), 0.055)
			_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS + Vector3(-0.015, -0.075, -0.175), smash_dur).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
			_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3(deg_to_rad(-44.0), deg_to_rad(-7.0), deg_to_rad(9.0)), smash_dur).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		elif step_mod == 1:
			# Step 2: Left-to-Right Backhand Slash
			_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS + Vector3(-0.085, 0.02, 0.045), 0.05)
			_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3(deg_to_rad(14.0), deg_to_rad(-20.0), deg_to_rad(18.0)), 0.05)
			_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS + Vector3(0.075, -0.035, -0.15), 0.085).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3(deg_to_rad(-28.0), deg_to_rad(26.0), deg_to_rad(-18.0)), 0.085).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		else:
			# Step 1: Right-to-Left Forehand Slash
			var slash_yaw: float = -26.0 if weapon_id in ["katana", "knife", "bat", "pan"] else -16.0
			_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS + Vector3(0.075, 0.025, 0.045), 0.05)
			_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3(deg_to_rad(18.0), deg_to_rad(16.0), deg_to_rad(-14.0)), 0.05)
			_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS + Vector3(-0.065, -0.035, -0.15), 0.085).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3(deg_to_rad(-32.0), deg_to_rad(slash_yaw), deg_to_rad(16.0)), 0.085).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

		_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3.ZERO, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	_vm_tween.finished.connect(func() -> void: _vm_animating = false)


func play_viewmodel_shove_anim() -> void:
	_tp_attack_swing_timer = 0.24
	_tp_attack_is_ranged = false
	if fp_hands_root == null or not is_inside_tree():
		return
	if _vm_tween != null and _vm_tween.is_valid():
		_vm_tween.kill()
		_sync_fp_left_hand_visibility()
	_vm_animating = true
	_vm_tween = create_tween()
	_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS + Vector3(0.0, -0.015, -0.185), 0.065).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3(deg_to_rad(-16.0), 0.0, deg_to_rad(-5.0)), 0.065).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3.ZERO, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_vm_tween.finished.connect(func() -> void: _vm_animating = false)


func trigger_visual_hitstop(duration_sec: float = 0.040, punch_scale: float = 1.0) -> void:
	_hitstop_visual_timer = clampf(duration_sec, 0.015, 0.075)
	if _vm_tween != null and _vm_tween.is_valid():
		_vm_tween.pause()
	if is_local_player_authority():
		_damage_punch_timer = maxf(_damage_punch_timer, 0.12)
		_damage_punch_pitch = clampf(_damage_punch_pitch - deg_to_rad(1.15 * punch_scale), -deg_to_rad(4.0), deg_to_rad(4.0))
		_damage_punch_roll = clampf(
			_damage_punch_roll + deg_to_rad(0.95 * punch_scale) * (1.0 if (_melee_combo_index % 2 == 0) else -1.0),
			-deg_to_rad(4.0),
			deg_to_rad(4.0)
		)
		_recoil_spring_vel += Vector3(0.0, -0.14 * punch_scale, 0.32 * punch_scale)


func play_viewmodel_reload_anim() -> void:
	_reload_ads_lockout_timer = 0.48
	_ads_manual_override = false
	is_ads = false
	_ads_blend = 0.0
	if fp_hands_root == null or not is_inside_tree():
		return
	if _vm_tween != null and _vm_tween.is_valid():
		_vm_tween.kill()
		_sync_fp_left_hand_visibility()
	_vm_animating = true
	_vm_tween = create_tween()
	_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS + Vector3(0.0, -0.14, 0.04), 0.18)
	_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3(deg_to_rad(-28.0), 0.0, deg_to_rad(-16.0)), 0.18)
	_vm_tween.tween_property(fp_hands_root, "position", FP_HANDS_REST_POS, 0.22)
	_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3.ZERO, 0.22)
	_vm_tween.finished.connect(func() -> void: _vm_animating = false)


func get_muzzle_world_position() -> Vector3:
	if equipped_model_anchor != null and equipped_model_anchor.is_inside_tree():
		return equipped_model_anchor.global_position + _get_aim_direction() * 0.45
	return _get_aim_origin() + _get_aim_direction() * 0.45


## Skill, Profile & Ammo Synchronization

func refresh_from_profile() -> void:
	var prev_max_hp: float = max_hp
	var prev_max_stam: float = max_stamina
	var was_full_hp: bool = (hp >= prev_max_hp - 0.05) and state != State.DOWNED_CRAWLING
	var was_full_stam: bool = (stamina >= prev_max_stam - 0.05)

	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	var bonus_hp: float = 0.0
	var bonus_stam: float = 0.0
	if gs != null:
		if gs.has_method("get_hideout_bonus_max_hp"):
			bonus_hp = maxf(0.0, float(gs.call("get_hideout_bonus_max_hp")))
		elif "hideout_bed_lv" in gs:
			bonus_hp = 20.0 * float(clampi(int(gs.get("hideout_bed_lv")), 0, 2))
		if gs.has_method("get_hideout_bonus_stamina"):
			bonus_stam = maxf(0.0, float(gs.call("get_hideout_bonus_stamina")))
		elif "hideout_conditioning_lv" in gs:
			bonus_stam = 25.0 * float(clampi(int(gs.get("hideout_conditioning_lv")), 0, 2))

	max_hp = 100.0 + bonus_hp
	if was_full_hp:
		hp = max_hp
	elif max_hp > prev_max_hp and hp > 0.0:
		hp = minf(max_hp, hp + (max_hp - prev_max_hp))
	else:
		hp = minf(hp, max_hp)
	current_hp = hp

	var base_skill_stam: float = 100.0 * (1.0 + 0.25 * float(ModelLoaderHelper.get_skill_level(self, peer_id, "stamina_lv")))
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null:
		if pps.has_method("get_armor_tier"):
			armor_tier = int(pps.call("get_armor_tier", peer_id))
		if pps.has_method("get_max_stamina"):
			var raw_max_stam: float = float(pps.call("get_max_stamina", peer_id, 100.0))
			# Guard against double-counting if PlayerProfileStore already added bonus_stam
			if bonus_stam > 0.0 and raw_max_stam <= base_skill_stam + 0.5:
				max_stamina = raw_max_stam + bonus_stam
			else:
				max_stamina = raw_max_stam
		else:
			max_stamina = base_skill_stam + bonus_stam
		if was_full_stam:
			stamina = max_stamina
		elif max_stamina > prev_max_stam:
			stamina = minf(max_stamina, stamina + (max_stamina - prev_max_stam))
		else:
			stamina = minf(stamina, max_stamina)
		current_stamina = stamina
		if pps.has_method("get_hotbar_items"):
			var hb: Variant = pps.call("get_hotbar_items", peer_id)
			if hb is Array:
				hotbar_items.clear()
				for entry in (hb as Array):
					hotbar_items.append(str(entry))
		if pps.has_method("get_selected_hotbar_slot"):
			selected_slot = int(pps.call("get_selected_hotbar_slot", peer_id))
	else:
		max_stamina = base_skill_stam + bonus_stam
		stamina = max_stamina if was_full_stam else minf(stamina, max_stamina)
		current_stamina = stamina

	var nm: Node = ModelLoaderHelper.get_autoload(self, "NetworkManager")
	if nm != null and "player_infos" in nm:
		var infos: Variant = nm.get("player_infos")
		if infos is Dictionary and (infos as Dictionary).has(peer_id):
			var pinfo: Variant = (infos as Dictionary)[peer_id]
			if pinfo is Dictionary and (pinfo as Dictionary).has("mask_color"):
				mask_color = (pinfo as Dictionary)["mask_color"]

	apply_mask_color(mask_color)
	update_armor_visuals(armor_tier)
	_refresh_equipped_viewmodel()


func get_move_speed_multiplier() -> float:
	var lv: int = ModelLoaderHelper.get_skill_level(self, peer_id, "move_speed_lv")
	var base_skill_spd: float = 1.0 + 0.125 * float(clampi(lv, 0, 4))
	var cond_bonus: float = 0.0
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null:
		if gs.has_method("get_hideout_bonus_speed_ratio"):
			cond_bonus = maxf(0.0, float(gs.call("get_hideout_bonus_speed_ratio")))
		elif "hideout_conditioning_lv" in gs:
			cond_bonus = 0.05 * float(clampi(int(gs.get("hideout_conditioning_lv")), 0, 2))
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("get_move_speed_multiplier"):
		var raw_mult: float = float(pps.call("get_move_speed_multiplier", peer_id))
		if cond_bonus > 0.0 and raw_mult <= base_skill_spd + 0.005:
			return raw_mult + cond_bonus
		return raw_mult
	return base_skill_spd + cond_bonus


func get_effective_sprint_noise_radius() -> float:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and "active_daily_perk" in gs and str(gs.get("active_daily_perk")) == "ghost_soles":
		return SPRINT_NOISE_RADIUS * 0.5
	return SPRINT_NOISE_RADIUS


func apply_movement_slow(slow_ratio: float = 0.35, duration: float = 1.5) -> void:
	_apply_movement_slow_local(slow_ratio, duration)
	if ModelLoaderHelper.is_online_multiplayer(self) and not is_local_player_authority():
		_rpc_apply_movement_slow.rpc_id(peer_id, slow_ratio, duration)


@rpc("any_peer", "call_local", "reliable")
func _rpc_apply_movement_slow(slow_ratio: float, duration: float) -> void:
	_apply_movement_slow_local(slow_ratio, duration)


func _apply_movement_slow_local(slow_ratio: float, duration: float) -> void:
	_active_slow_ratio = clampf(maxf(_active_slow_ratio, slow_ratio), 0.0, 0.75)
	_slow_timer = maxf(_slow_timer, duration)


func apply_taser_slow(slow_ratio: float = 0.35, duration: float = 1.5) -> void:
	apply_movement_slow(slow_ratio, duration)


func apply_stun_slow(slow_ratio: float = 0.35, duration: float = 1.5) -> void:
	apply_movement_slow(slow_ratio, duration)


func can_lift_heavy() -> bool:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("can_lift_heavy"):
		return bool(pps.call("can_lift_heavy", peer_id))
	return ModelLoaderHelper.get_skill_level(self, peer_id, "heavy_lift_lv") >= 1


func can_sprint_while_carrying() -> bool:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("can_sprint_while_carrying"):
		return bool(pps.call("can_sprint_while_carrying", peer_id))
	return ModelLoaderHelper.get_skill_level(self, peer_id, "heavy_lift_lv") >= 2


func can_use_weapons() -> bool:
	return state == State.NORMAL and not is_hidden_in_spot and not is_sleep_gassed


## Wave 5: AC Sleep Gas Exposure, Collapse & Fragile Carried Condition Helpers

func apply_sleep_gas_exposure(delta: float, rate_per_sec: float = 0.34) -> void:
	_apply_sleep_gas_exposure_local(delta, rate_per_sec)
	if ModelLoaderHelper.is_online_multiplayer(self) and not is_local_player_authority():
		_rpc_apply_sleep_gas_exposure.rpc_id(peer_id, delta, rate_per_sec)


@rpc("any_peer", "call_local", "reliable")
func _rpc_apply_sleep_gas_exposure(delta: float, rate_per_sec: float = 0.34) -> void:
	_apply_sleep_gas_exposure_local(delta, rate_per_sec)


func _apply_sleep_gas_exposure_local(delta: float, rate_per_sec: float = 0.34) -> void:
	if state == State.CUFFED_JAILED or state == State.DOWNED_CRAWLING or is_sleep_gassed:
		return
	var dt: float = maxf(delta, 0.0)
	if dt <= 0.0:
		return
	_sleep_gas_exposed_grace = 0.30
	gas_exposure_meter = clampf(gas_exposure_meter + dt * maxf(rate_per_sec, 0.01), 0.0, 1.0)
	if gas_exposure_meter >= 0.40 and not _sleep_gas_warned_this_bout and gas_exposure_meter < 1.0:
		_sleep_gas_warned_this_bout = true
		notify_message("CẢNH BÁO: Khí mê điều hòa đang ngấm! Rời khỏi phòng ngay!")
	if gas_exposure_meter >= 1.0:
		_trigger_sleep_gas_collapse()


func _trigger_sleep_gas_collapse() -> void:
	if is_sleep_gassed:
		return
	if is_hidden_in_spot:
		exit_hiding_spot()
	if state == State.CARRYING_HEAVY:
		drop_carried_object(false)
	elif state == State.CARRYING_LIGHT:
		drop_carried_light_item(false)

	is_sleep_gassed = true
	gas_exposure_meter = 1.0
	_sleep_gas_collapse_timer = SLEEP_GAS_COLLAPSE_DURATION
	is_sprinting = false
	velocity.x = 0.0
	velocity.z = 0.0
	var collapse_pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "heavy_thud", collapse_pos, -2.5, 0.06, false)
	notify_message("BẠN BỊ NGẤT TẠM THỜI DO HÍT KHÍ MÊ ĐIỀU HÒA (4.5s)!")
	sleep_gas_collapsed.emit(peer_id)


func step_sleep_gas_state(delta: float) -> void:
	var dt: float = maxf(delta, 0.0)
	if dt <= 0.0:
		return
	if is_sleep_gassed:
		_sleep_gas_collapse_timer = maxf(0.0, _sleep_gas_collapse_timer - dt)
		if _sleep_gas_collapse_timer <= 0.0:
			is_sleep_gassed = false
			gas_exposure_meter = 0.0
			_sleep_gas_warned_this_bout = false
			notify_message("Đã tỉnh lại sau khi ngất vì khí mê!")
			sleep_gas_recovered.emit(peer_id)
		return

	if _sleep_gas_exposed_grace > 0.0:
		_sleep_gas_exposed_grace = maxf(0.0, _sleep_gas_exposed_grace - dt)
	elif gas_exposure_meter > 0.0:
		gas_exposure_meter = maxf(0.0, gas_exposure_meter - dt * 0.28)
		if gas_exposure_meter < 0.15:
			_sleep_gas_warned_this_bout = false


func _update_carried_condition_cache() -> void:
	var active_wi: WorldItem3D = null
	if carried_heavy_node is WorldItem3D and is_instance_valid(carried_heavy_node):
		active_wi = carried_heavy_node as WorldItem3D
	elif carried_light_item is WorldItem3D and is_instance_valid(carried_light_item):
		active_wi = carried_light_item as WorldItem3D
	if active_wi != null:
		carried_item_condition_pct = clampf(active_wi.condition_pct, 0.0, 100.0)
	else:
		carried_item_condition_pct = 100.0


func get_carried_item_condition_pct() -> float:
	_update_carried_condition_cache()
	return carried_item_condition_pct


func is_carrying_fragile_item() -> bool:
	if carried_heavy_node is WorldItem3D and is_instance_valid(carried_heavy_node):
		return (carried_heavy_node as WorldItem3D).is_fragile
	if carried_light_item is WorldItem3D and is_instance_valid(carried_light_item):
		return (carried_light_item as WorldItem3D).is_fragile
	return false


## Wave 4: Live Player Hiding in Bushes & Closets + Public Sidewalk Innocence Check

func is_hidden() -> bool:
	return is_hidden_in_spot


func enter_hiding_spot(spot_world_pos: Vector3, spot_label: String = "") -> bool:
	if state in [State.CARRYING_HEAVY, State.DOWNED_CRAWLING, State.CUFFED_JAILED, State.DRIVING_CAR]:
		return false

	var cur_pos: Vector3 = global_position if is_inside_tree() else position
	var flat_delta: Vector3 = Vector3(cur_pos.x - spot_world_pos.x, 0.0, cur_pos.z - spot_world_pos.z)
	var flat_dist: float = flat_delta.length()
	if flat_dist > 0.12 and flat_dist <= 2.8:
		_pre_hide_exit_pos = spot_world_pos + flat_delta.normalized() * clampf(flat_dist, 0.78, 1.25)
		_pre_hide_exit_pos.y = cur_pos.y
	else:
		var b_ref: Basis = global_transform.basis if is_inside_tree() else transform.basis
		var out_dir: Vector3 = Vector3(-b_ref.z.x, 0.0, -b_ref.z.z)
		if out_dir.length_squared() < 0.001:
			out_dir = Vector3.BACK
		_pre_hide_exit_pos = spot_world_pos + out_dir.normalized() * 0.82
		_pre_hide_exit_pos.y = spot_world_pos.y

	var cur_mv: Vector2 = Vector2.ZERO
	if not _is_ui_blocking_gameplay_input():
		cur_mv = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	_hide_move_release_grace = 0.25 if cur_mv.length_squared() > 0.04 else 0.0

	_apply_hiding_state_local(true, spot_world_pos, spot_label, Vector3.INF)
	if ModelLoaderHelper.is_online_multiplayer(self) and is_inside_tree():
		_rpc_sync_hiding_state.rpc(true, spot_world_pos, spot_label, _pre_hide_exit_pos)
	return true


func exit_hiding_spot() -> void:
	if not is_hidden_in_spot:
		return

	var base_spot: Vector3 = active_hiding_spot_pos
	var exit_pos: Vector3 = base_spot
	if _pre_hide_exit_pos != Vector3.INF and _pre_hide_exit_pos.is_finite():
		exit_pos = _pre_hide_exit_pos
	else:
		var b_ref: Basis = global_transform.basis if is_inside_tree() else transform.basis
		var fwd_flat: Vector3 = Vector3(-b_ref.z.x, 0.0, -b_ref.z.z)
		if fwd_flat.length_squared() < 0.001:
			fwd_flat = Vector3.BACK
		exit_pos = base_spot + fwd_flat.normalized() * 0.78

	# Verify exit_pos does not clip through an adjacent wall or closed door
	if is_inside_tree() and get_world_3d() != null and base_spot.distance_squared_to(exit_pos) > 0.01:
		var q := PhysicsRayQueryParameters3D.create(
			base_spot + Vector3(0.0, 0.65, 0.0),
			exit_pos + Vector3(0.0, 0.65, 0.0),
			LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
		)
		q.exclude = [get_rid()]
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var hit_pt: Vector3 = hit["position"] as Vector3
			exit_pos = Vector3(base_spot.lerp(hit_pt, 0.45).x, base_spot.y, base_spot.lerp(hit_pt, 0.45).z)

	_apply_hiding_state_local(false, Vector3.ZERO, "", exit_pos)
	if ModelLoaderHelper.is_online_multiplayer(self) and is_inside_tree():
		_rpc_sync_hiding_state.rpc(false, Vector3.ZERO, "", exit_pos)


func toggle_hiding_spot(spot_world_pos: Vector3, spot_label: String = "") -> bool:
	if is_hidden_in_spot:
		exit_hiding_spot()
		return true
	return enter_hiding_spot(spot_world_pos, spot_label)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_sync_hiding_state(
	hidden_now: bool,
	spot_pos: Vector3,
	spot_label: String,
	pos_arg: Vector3
) -> void:
	if hidden_now:
		_pre_hide_exit_pos = pos_arg
		_apply_hiding_state_local(true, spot_pos, spot_label, Vector3.INF)
	else:
		_apply_hiding_state_local(false, Vector3.ZERO, "", pos_arg)


func _apply_hiding_state_local(
	hidden_now: bool,
	spot_pos: Vector3,
	spot_label: String,
	exit_world_pos: Vector3
) -> void:
	if hidden_now:
		is_hidden_in_spot = true
		active_hiding_spot_pos = spot_pos
		active_hiding_spot_label = spot_label
		velocity = Vector3.ZERO
		is_sprinting = false
		is_crouching = true
		_manual_crouch_override = false
		var target_origin: Vector3 = Vector3(spot_pos.x, spot_pos.y + 0.02, spot_pos.z)
		if is_inside_tree():
			global_position = target_origin
		else:
			position = target_origin
		_apply_capsule_dimensions(true)
		if head_pivot != null:
			head_pivot.position.y = 0.88
		_sync_collision_for_state()
		if carried_light_item != null and is_instance_valid(carried_light_item):
			carried_light_item.visible = false
		_apply_camera_mode_visuals()
		var is_closet_sfx: bool = spot_label.to_lower().contains("tủ") or spot_label.to_lower().contains("closet")
		ModelLoaderHelper.play_sfx_3d(self, "door_open" if is_closet_sfx else "pocket_stash", target_origin, -4.5, 0.06, false)
		hiding_state_changed.emit(true, spot_pos, spot_label)
	else:
		is_hidden_in_spot = false
		active_hiding_spot_pos = Vector3.ZERO
		active_hiding_spot_label = ""
		_pre_hide_exit_pos = Vector3.INF
		_hide_move_release_grace = 0.0
		if exit_world_pos != Vector3.INF and exit_world_pos.is_finite():
			if is_inside_tree():
				global_position = Vector3(exit_world_pos.x, exit_world_pos.y + 0.02, exit_world_pos.z)
			else:
				position = Vector3(exit_world_pos.x, exit_world_pos.y + 0.02, exit_world_pos.z)
		if _can_stand_up_safely():
			is_crouching = false
			_apply_capsule_dimensions(false)
			if head_pivot != null:
				head_pivot.position.y = 1.52
		else:
			is_crouching = true
			_apply_capsule_dimensions(true)
		_sync_collision_for_state()
		if carried_light_item != null and is_instance_valid(carried_light_item):
			carried_light_item.visible = true
		_apply_camera_mode_visuals()
		var sfx_pt: Vector3 = global_position if is_inside_tree() else position
		ModelLoaderHelper.play_sfx_3d(self, "step_walk", sfx_pt, -5.5, 0.06, false)
		hiding_state_changed.emit(false, sfx_pt, "")


func is_inside_private_property() -> bool:
	var wpos: Vector3 = global_position if is_inside_tree() else position
	if is_inside_tree() and get_tree() != null and get_tree().current_scene != null:
		var cs: Node = get_tree().current_scene
		if "map_preset" in cs and str(cs.get("map_preset")) == "secret_vault":
			if wpos.z <= 16.5:
				return true
	# Public road + sidewalks run along |x| <= 8.2 (south of PoliceStation restricted interior z < -36.5)
	if absf(wpos.x) > 8.2 or wpos.z < -36.5:
		return true
	return false


func is_on_public_sidewalk() -> bool:
	return not is_inside_private_property()


func is_visibly_suspicious() -> bool:
	if is_hidden_in_spot:
		return false
	if state in [State.CARRYING_HEAVY, State.CARRYING_LIGHT, State.DRIVING_CAR]:
		return true
	var eq_id: String = get_equipped_item_id()
	if not eq_id.is_empty() and eq_id != "fists" and eq_id != "walkie_talkie" and eq_id != "medkit":
		return true
	if is_crouching and is_inside_private_property():
		return true
	return false


func get_equipped_item_id() -> String:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	var prefer_local_slot: bool = (
		ModelLoaderHelper.is_online_multiplayer(self)
		and not ModelLoaderHelper.is_host_authority(self)
		and is_local_player_authority()
	)
	if prefer_local_slot and pps != null and pps.has_method("get_hotbar_items"):
		var raw_hb: Variant = pps.call("get_hotbar_items", peer_id)
		if raw_hb is Array and selected_slot >= 0 and selected_slot < (raw_hb as Array).size():
			return str((raw_hb as Array)[selected_slot])
	if pps != null and pps.has_method("get_selected_hotbar_item_id"):
		return str(pps.call("get_selected_hotbar_item_id", peer_id))
	if selected_slot >= 0 and selected_slot < hotbar_items.size():
		return hotbar_items[selected_slot]
	return ""


func get_equipped_ammo_status() -> Dictionary:
	if weapon_system != null:
		return weapon_system.get_ammo_status(get_equipped_item_id())
	return {"is_ranged": false, "mag": 0, "mag_size": 0, "reserve": 0, "ammo_type": ""}


## Camera Mode (1st-person primary; 3rd-person ONLY allowed when driving or downed/ragdolled!)

func can_use_third_person_camera() -> bool:
	return state == State.DRIVING_CAR or state == State.DOWNED_CRAWLING or is_ragdolled


func try_toggle_camera() -> bool:
	if not can_use_third_person_camera():
		set_camera_third_person(false)
		notify_message("Chỉ đổi góc nhìn thứ ba [V] khi đang lái xe hoặc bị ngã bò lết!")
		return false
	set_camera_third_person(not is_third_person)
	return true


func set_camera_third_person(enable_3p: bool) -> void:
	if enable_3p and not can_use_third_person_camera():
		enable_3p = false
	is_third_person = enable_3p
	_apply_camera_mode_visuals()
	camera_mode_changed.emit(is_third_person)


func _apply_camera_mode_visuals() -> void:
	if is_hidden_in_spot:
		if equipped_model_anchor != null:
			equipped_model_anchor.visible = false
		if light_loot_cradle_anchor != null:
			light_loot_cradle_anchor.visible = false
		if fp_hands_root != null:
			fp_hands_root.visible = false
		if visual_root_3p != null:
			visual_root_3p.visible = false
		if is_local_player_authority():
			if fp_camera != null:
				fp_camera.current = not is_third_person
			if tp_camera != null:
				tp_camera.current = is_third_person
		return

	if equipped_model_anchor != null:
		equipped_model_anchor.visible = (state == State.NORMAL and not _equipped_is_light_loot)
	if light_loot_cradle_anchor != null:
		light_loot_cradle_anchor.visible = (state == State.NORMAL and _equipped_is_light_loot)
	_sync_fp_left_hand_visibility()

	if not is_local_player_authority():
		if visual_root_3p != null:
			visual_root_3p.visible = true
		if fp_hands_root != null:
			fp_hands_root.visible = false
		return

	if fp_camera != null:
		fp_camera.current = not is_third_person
	if tp_camera != null:
		tp_camera.current = is_third_person
	if fp_hands_root != null:
		fp_hands_root.visible = (not is_third_person) and (state in [State.NORMAL, State.CARRYING_LIGHT, State.CARRYING_HEAVY])
	if visual_root_3p != null:
		visual_root_3p.visible = is_third_person


## Two-Handed Heavy Carry (Heavy Loot, NPC Corpse/KO, Downed Teammate) & Bush/Closet Hiding

func get_carried_heavy_node() -> Node3D:
	return carried_heavy_node


func _set_carried_refs(node: Node3D) -> void:
	carried_heavy_node = node
	carried_object = node
	carried_body = node
	is_carrying_heavy = (node != null)


func try_start_heavy_carry(target: Node3D) -> bool:
	if target == null or not is_instance_valid(target) or target == self:
		return false
	if state != State.NORMAL:
		return false

	if not can_lift_heavy():
		notify_message("Cần Skill Khuân Nặng Cấp 1")
		return false

	# Case 1: Heavy WorldItem3D
	if target is WorldItem3D:
		var wi: WorldItem3D = target as WorldItem3D
		if not wi.is_heavy_two_handed or wi.is_being_carried or wi.is_sold_or_consumed:
			return false
		wi.set_carried_state(true, peer_id)
		_set_carried_refs(wi)
		_set_state_internal(State.CARRYING_HEAVY)
		_sync_carried_object_transform()
		return true

	# Case 2: NPCBrain3D corpse or knocked-out / zip-tied body
	if target.has_method("try_pickup_body"):
		if not bool(target.call("try_pickup_body", peer_id, self)):
			return false
		ModelLoaderHelper.play_sfx_3d(self, "item_pickup", global_position, -2.0, 0.06, false)
		_set_carried_refs(target)
		_set_state_internal(State.CARRYING_HEAVY)
		_sync_carried_object_transform()
		return true

	# Case 3: Downed crawling teammate PlayerController3D
	if target is PlayerController3D:
		var ally: PlayerController3D = target as PlayerController3D
		if not ally.is_downed_crawling() or ally.being_carried_by != null:
			return false
		ally.being_carried_by = self
		ally.collision_layer = 0
		ModelLoaderHelper.play_sfx_3d(self, "item_pickup", global_position, -2.0, 0.06, false)
		_set_carried_refs(ally)
		_set_state_internal(State.CARRYING_HEAVY)
		_sync_carried_object_transform()
		return true

	return false


func try_lift_heavy(target: Node3D) -> bool:
	return try_start_heavy_carry(target)


## Syncs heavy item attachment on Client when Host authorizes pickup via WorldItem3D._rpc_sync_carried_state.
func attach_synced_heavy_item(item_node: Node3D) -> void:
	if item_node == null or not is_instance_valid(item_node):
		return
	if carried_heavy_node == item_node and state == State.CARRYING_HEAVY:
		return
	if item_node is WorldItem3D:
		(item_node as WorldItem3D).set_carried_state(true, peer_id)
	_set_carried_refs(item_node)
	_set_state_internal(State.CARRYING_HEAVY)
	_sync_carried_object_transform()


## Clears carried reference on remote peers when the carrier drops/throws/pockets the target.
func detach_if_carrying_target(item_node: Node3D) -> void:
	if item_node != null and carried_heavy_node == item_node:
		_set_carried_refs(null)
		if state == State.CARRYING_HEAVY:
			_set_state_internal(State.NORMAL)
	if item_node != null and carried_light_item == item_node:
		_set_carried_light_refs(null)
		if state == State.CARRYING_LIGHT:
			_set_state_internal(State.NORMAL)


## Cleanly detaches the carried heavy object/corpse without throwing impulse (used by HidingSpot3D / closets).
func release_carried_heavy_node() -> Node3D:
	var released: Node3D = carried_heavy_node
	_set_carried_refs(null)
	if released != null and is_instance_valid(released):
		if released is WorldItem3D:
			(released as WorldItem3D).set_carried_state(false, peer_id)
		elif released is PlayerController3D:
			var ally: PlayerController3D = released as PlayerController3D
			ally.being_carried_by = null
			ally._sync_collision_for_state()
	if state == State.CARRYING_HEAVY:
		_set_state_internal(State.NORMAL)
	return released


func clear_carried_object() -> void:
	release_carried_heavy_node()


func drop_carried_heavy() -> Node3D:
	return release_carried_heavy_node()


func release_heavy_carry() -> Node3D:
	return release_carried_heavy_node()


func drop_carried_object(throw_forward: bool = false) -> Node3D:
	if state == State.CARRYING_LIGHT or (carried_light_item != null and is_instance_valid(carried_light_item)):
		return drop_carried_light_item(throw_forward)

	if carried_heavy_node == null or not is_instance_valid(carried_heavy_node):
		_set_carried_refs(null)
		if state == State.CARRYING_HEAVY:
			_set_state_internal(State.NORMAL)
		return null

	var dropped: Node3D = carried_heavy_node
	_set_carried_refs(null)

	var forward_dir: Vector3 = _get_aim_direction()
	var flat_fwd: Vector3 = Vector3(forward_dir.x, 0.0, forward_dir.z)
	if flat_fwd.length_squared() < 0.001:
		flat_fwd = -global_transform.basis.z
	flat_fwd = flat_fwd.normalized()

	var raw_drop_pos: Vector3 = global_position + flat_fwd * 1.15 + Vector3(0.0, 0.60, 0.0)
	var extra_rids: Array[RID] = []
	if dropped is CollisionObject3D:
		extra_rids.append((dropped as CollisionObject3D).get_rid())
	var clamp_info: Dictionary = _clamp_drop_spawn_against_walls(
		global_position + Vector3(0.0, 0.65, 0.0),
		raw_drop_pos,
		0.42,
		extra_rids
	)
	var drop_pos: Vector3 = clamp_info["pos"] as Vector3
	var hit_wall_close: bool = bool(clamp_info["hit_wall"])
	var wall_nrm: Vector3 = clamp_info["normal"] as Vector3
	var impulse: Vector3 = forward_dir * (6.2 if throw_forward else 1.8) + Vector3(0.0, 1.5, 0.0)
	if hit_wall_close and impulse.dot(wall_nrm) < 0.0:
		impulse -= wall_nrm * impulse.dot(wall_nrm)

	if dropped is WorldItem3D:
		var wi: WorldItem3D = dropped as WorldItem3D
		var mass_scale: float = maxf(wi.mass, 1.0)
		var throw_vel: Vector3 = (
			(forward_dir * 6.8 + Vector3(0.0, 2.0, 0.0))
			if throw_forward
			else (forward_dir * 1.4 + Vector3(0.0, 0.35, 0.0))
		)
		if hit_wall_close and throw_vel.dot(wall_nrm) < 0.0:
			throw_vel -= wall_nrm * throw_vel.dot(wall_nrm)
		wi.global_position = drop_pos
		wi.arm_throw_or_drop(peer_id, throw_vel * mass_scale)
	elif dropped.has_method("drop_body"):
		dropped.call("drop_body", drop_pos, impulse, false)
		ModelLoaderHelper.play_sfx_3d(self, "heavy_thud", drop_pos, -1.0, 0.06, false)
	elif dropped is PlayerController3D:
		var ally: PlayerController3D = dropped as PlayerController3D
		ally.being_carried_by = null
		ally.global_position = drop_pos
		ally._sync_collision_for_state()

	if state == State.CARRYING_HEAVY:
		_set_state_internal(State.NORMAL)
	return dropped


func _sync_carried_object_transform() -> void:
	if carried_heavy_node == null or not is_instance_valid(carried_heavy_node):
		return
	# Fix P0.5: Keep carried heavy object low at bottom ~25% of screen so crosshair & center stay clear!
	var top_extent: float = 0.26
	if carried_heavy_node is WorldItem3D:
		top_extent = (carried_heavy_node as WorldItem3D).get_visual_height_above_origin()
	elif carried_heavy_node.is_in_group("npc"):
		top_extent = 0.42

	var cam_local_y: float = minf(-0.48, -0.18 - top_extent)
	var heavy_bob_y: float = -absf(cos(_bob_accum)) * 0.016 if (Vector2(velocity.x, velocity.z).length() > 0.25 and is_on_floor()) else 0.0
	var heavy_local_off: Vector3 = _heavy_sway_offset + Vector3(0.0, heavy_bob_y + _landing_dip_offset * 0.55, 0.0)
	var heavy_tilt := Vector3(_heavy_sway_offset.y * 0.85, global_rotation.y - _heavy_sway_offset.x * 0.95, -_heavy_sway_offset.x * 1.15)
	if fp_camera != null and fp_camera.is_inside_tree():
		var target_world: Vector3 = fp_camera.to_global(Vector3(0.0, cam_local_y, -0.92) + heavy_local_off)
		carried_heavy_node.global_position = target_world
		carried_heavy_node.global_rotation = heavy_tilt
	elif heavy_carry_anchor != null:
		carried_heavy_node.global_position = heavy_carry_anchor.global_position + heavy_local_off
		carried_heavy_node.global_rotation = heavy_tilt
	else:
		var fwd: Vector3 = -global_transform.basis.z
		carried_heavy_node.global_position = global_position + Vector3(0.0, 0.92, 0.0) + fwd * 0.90
		carried_heavy_node.global_rotation = Vector3(0.0, global_rotation.y, 0.0)


## Tactile Full-Speed Light Loot Carry (CARRYING_LIGHT + Spring Sway + [B] Pocket)

func is_carrying_light_loot() -> bool:
	return state == State.CARRYING_LIGHT and carried_light_item != null and is_instance_valid(carried_light_item)


func get_carried_light_item() -> Node3D:
	return carried_light_item


func get_carried_light_node() -> Node3D:
	return carried_light_node


func _set_carried_light_refs(node: Node3D) -> void:
	carried_light_item = node
	carried_light_node = node
	is_carrying_light = (node != null)


func try_start_light_carry(target: Node3D) -> bool:
	if target == null or not is_instance_valid(target) or target == self:
		return false
	if not (target is WorldItem3D):
		return false
	if state != State.NORMAL:
		if state == State.CARRYING_LIGHT:
			notify_message("Đang cầm vật trên tay — Nhấn [B] cất vào túi hoặc [G] ném ra!")
		return false

	var wi: WorldItem3D = target as WorldItem3D
	if wi.is_heavy_two_handed or wi.is_being_carried or wi.is_sold_or_consumed:
		return false
	if not wi.is_light_carryable_loot():
		return false

	wi.set_carried_state(true, peer_id)
	_set_carried_light_refs(wi)
	var pps_carry: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps_carry != null and pps_carry.has_method("set_carried_item_meta"):
		pps_carry.call(
			"set_carried_item_meta",
			peer_id,
			wi.item_id,
			wi.is_decoded_boosted,
			wi.condition_pct,
			maxi(wi.card_hidden_balance, 0),
			wi.brought_before_heist,
			wi.prior_night_extracted
		)
	_carry_sway_offset = Vector3.ZERO
	_carry_sway_vel = Vector3(0.0, -0.28, 0.12)
	_light_pickup_lerp_t = 1.0
	_set_state_internal(State.CARRYING_LIGHT)
	_sync_carried_light_transform(0.0)
	update_throw_arc_preview()
	light_item_carried.emit(wi)
	return true


func try_lift_light(target: Node3D) -> bool:
	return try_start_light_carry(target)


func attach_synced_light_item(item_node: Node3D) -> void:
	if item_node == null or not is_instance_valid(item_node):
		return
	if carried_light_item == item_node and state == State.CARRYING_LIGHT:
		return
	if item_node is WorldItem3D:
		(item_node as WorldItem3D).set_carried_state(true, peer_id)
	_set_carried_light_refs(item_node)
	_carry_sway_offset = Vector3.ZERO
	_carry_sway_vel = Vector3(0.0, -0.22, 0.10)
	_set_state_internal(State.CARRYING_LIGHT)
	_sync_carried_light_transform(0.0)
	light_item_carried.emit(item_node)


func _update_carry_spring_sway(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0:
		return
	var cur_yaw: float = global_rotation.y if is_inside_tree() else rotation.y
	var cur_pitch: float = head_pitch
	if not _sway_initialized:
		_prev_sway_yaw = cur_yaw
		_prev_sway_pitch = cur_pitch
		_sway_initialized = true
		return

	var dyaw: float = wrapf(cur_yaw - _prev_sway_yaw, -PI, PI)
	var dpitch: float = cur_pitch - _prev_sway_pitch
	_prev_sway_yaw = cur_yaw
	_prev_sway_pitch = cur_pitch

	# Mouse turn & pitch inertia + subtle movement sway
	_carry_sway_vel.x += clampf(dyaw * 2.4, -1.5, 1.5)
	_carry_sway_vel.y += clampf(-dpitch * 2.1, -1.3, 1.3)
	_heavy_sway_vel.x += clampf(dyaw * 1.85, -1.15, 1.15)
	_heavy_sway_vel.y += clampf(-dpitch * 1.45, -0.95, 0.95)

	if is_inside_tree():
		var local_vel: Vector3 = global_transform.basis.inverse() * velocity
		_carry_sway_vel.x += clampf(-local_vel.x * 0.035, -0.25, 0.25) * dt * 16.0
		_carry_sway_vel.z += clampf(-local_vel.z * 0.030, -0.20, 0.20) * dt * 16.0
		_heavy_sway_vel.x += clampf(-local_vel.x * 0.042, -0.22, 0.22) * dt * 11.0
		_heavy_sway_vel.z += clampf(-local_vel.z * 0.036, -0.18, 0.18) * dt * 11.0

	var stiffness: float = 135.0
	var damping: float = 17.5
	var spring_acc: Vector3 = -_carry_sway_offset * stiffness - _carry_sway_vel * damping
	_carry_sway_vel += spring_acc * dt
	_carry_sway_offset = (_carry_sway_offset + _carry_sway_vel * dt).limit_length(0.085)

	var heavy_acc: Vector3 = -_heavy_sway_offset * 70.0 - _heavy_sway_vel * 10.8
	_heavy_sway_vel += heavy_acc * dt
	_heavy_sway_offset = (_heavy_sway_offset + _heavy_sway_vel * dt).limit_length(0.062)


func _sync_carried_light_transform(_delta: float = 0.0) -> void:
	if carried_light_item == null or not is_instance_valid(carried_light_item):
		return

	var item_id_str: String = ""
	if carried_light_item is WorldItem3D:
		item_id_str = (carried_light_item as WorldItem3D).item_id

	var base_yaw_deg: float = 165.0 if item_id_str == "gold_watch" else -14.0
	var local_tilt: Basis = Basis.from_euler(Vector3(
		deg_to_rad(24.0) + _carry_sway_offset.y * 1.6,
		deg_to_rad(base_yaw_deg) + _carry_sway_offset.x * 1.4,
		-_carry_sway_offset.x * 1.8
	))

	if fp_camera != null and fp_camera.is_inside_tree():
		var cam_local_pos: Vector3 = LIGHT_CARRY_CAM_LOCAL + _carry_sway_offset
		carried_light_item.global_position = fp_camera.to_global(cam_local_pos)
		carried_light_item.global_transform.basis = (fp_camera.global_transform.basis * local_tilt).orthonormalized()
	elif light_carry_anchor != null and light_carry_anchor.is_inside_tree():
		carried_light_item.global_position = light_carry_anchor.global_position + _carry_sway_offset
		carried_light_item.global_transform.basis = (light_carry_anchor.global_transform.basis * local_tilt).orthonormalized()
	else:
		var basis_ref: Basis = global_transform.basis if is_inside_tree() else transform.basis
		var origin_ref: Vector3 = global_position if is_inside_tree() else position
		var fwd: Vector3 = -basis_ref.z
		carried_light_item.position = origin_ref + Vector3(0.0, 1.28, 0.0) + fwd * 0.68
		carried_light_item.transform.basis = (basis_ref * local_tilt).orthonormalized()


func drop_carried_light_item(throw_forward: bool = true) -> Node3D:
	if carried_light_item == null or not is_instance_valid(carried_light_item):
		_set_carried_light_refs(null)
		if state == State.CARRYING_LIGHT:
			_set_state_internal(State.NORMAL)
		return null

	var dropped: Node3D = carried_light_item
	_set_carried_light_refs(null)
	var pps_clr: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps_clr != null and pps_clr.has_method("set_carried_item_meta"):
		pps_clr.call("set_carried_item_meta", peer_id, "")

	var aim_origin: Vector3 = _get_aim_origin()
	var aim_dir: Vector3 = _get_aim_direction().normalized()
	if aim_dir.length_squared() < 0.001:
		aim_dir = -global_transform.basis.z if is_inside_tree() else Vector3.FORWARD
	var desired_pos: Vector3 = aim_origin + aim_dir * 0.78

	# Prevent dropping/throwing a light item through an adjacent wall or closed door
	if is_inside_tree() and get_world_3d() != null:
		var q := PhysicsRayQueryParameters3D.create(
			aim_origin,
			desired_pos,
			LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
		)
		q.exclude = [get_rid()]
		var wall_hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
		if not wall_hit.is_empty():
			var hit_pt: Vector3 = wall_hit["position"] as Vector3
			desired_pos = aim_origin.lerp(hit_pt, 0.65)

	var base_impulse: Vector3 = aim_dir * (5.8 if throw_forward else 1.6) + Vector3(0.0, 1.35, 0.0)
	if dropped is WorldItem3D:
		var wi: WorldItem3D = dropped as WorldItem3D
		if wi.is_inside_tree():
			wi.global_position = desired_pos
		else:
			wi.position = desired_pos
		wi.arm_throw_or_drop(peer_id, base_impulse * (wi.mass / 1.2))
	else:
		if dropped.is_inside_tree():
			dropped.global_position = desired_pos
		else:
			dropped.position = desired_pos

	if state == State.CARRYING_LIGHT:
		_set_state_internal(State.NORMAL)
	return dropped


func release_carried_light_item() -> Node3D:
	return drop_carried_light_item(false)


func try_pocket_carried_light_item(select_slot_after: int = -1) -> bool:
	if state != State.CARRYING_LIGHT or carried_light_item == null or not is_instance_valid(carried_light_item):
		return false
	if not (carried_light_item is WorldItem3D):
		return false

	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("has_hotbar_free_slot"):
		if not bool(pps.call("has_hotbar_free_slot", peer_id)):
			notify_message("Túi Hotbar đã đầy! Hãy nâng Skill Túi Đồ hoặc [G] ném đồ lên Xe Tải.")
			return false

	var wi: WorldItem3D = carried_light_item as WorldItem3D
	return wi.request_authoritative_pocket(peer_id, select_slot_after, self)


func pocket_carried_light_item(select_slot_after: int = -1) -> bool:
	return try_pocket_carried_light_item(select_slot_after)


func try_pocket_item(select_slot_after: int = -1) -> bool:
	return try_pocket_carried_light_item(select_slot_after)


func pocket_item(select_slot_after: int = -1) -> bool:
	return try_pocket_carried_light_item(select_slot_after)


func on_carried_light_pocketed_locally(
	item_node: Node3D,
	slot_idx: int = -1,
	select_slot_after: int = -1
) -> void:
	var item_id_str: String = ""
	if item_node is WorldItem3D:
		var wi: WorldItem3D = item_node as WorldItem3D
		item_id_str = wi.item_id
		if slot_idx >= 0:
			_slot_item_metadata[slot_idx] = wi.to_slot_dict()

	if carried_light_item == item_node or state == State.CARRYING_LIGHT:
		_set_carried_light_refs(null)
		var pps_pclr: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
		if pps_pclr != null and pps_pclr.has_method("set_carried_item_meta"):
			pps_pclr.call("set_carried_item_meta", peer_id, "")
		_set_state_internal(State.NORMAL)

	if select_slot_after >= 0:
		select_hotbar_slot(select_slot_after)
	else:
		refresh_from_profile()

	if is_local_player_authority():
		ModelLoaderHelper.play_sfx_ui(self, "pocket_stash", -2.5)
		play_viewmodel_pocket_anim()

	if not item_id_str.is_empty():
		light_item_pocketed.emit(item_id_str, slot_idx)


## Hotbar & Co-op Synced Drop / Throw Helpers

func add_world_item_to_hotbar_slot(item: WorldItem3D) -> int:
	if item == null:
		return -1
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("add_hotbar_item"):
		var slot_dict: Dictionary = item.to_slot_dict()
		var slot_idx: int = int(pps.call("add_hotbar_item", peer_id, item.item_id, slot_dict))
		if slot_idx >= 0:
			_slot_item_metadata[slot_idx] = slot_dict
			if pps.has_method("set_hotbar_slot_meta"):
				pps.call("set_hotbar_slot_meta", peer_id, slot_idx, slot_dict)
			refresh_from_profile()
			return slot_idx
		notify_message("Túi Hotbar đã đầy! Hãy nâng Skill Túi Đồ hoặc cất bớt đồ lên Xe Tải.")
		return -1
	return -1


func try_add_world_item_to_hotbar(item: WorldItem3D) -> bool:
	return add_world_item_to_hotbar_slot(item) >= 0


func add_ammo_reserve(ammo_type: String, amount: int) -> void:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("add_ammo"):
		pps.call("add_ammo", peer_id, ammo_type, amount)


func has_tactical_duffle() -> bool:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("has_hotbar_item"):
		if bool(pps.call("has_hotbar_item", peer_id, "tactical_duffle")):
			return true
		if bool(pps.call("has_hotbar_item", peer_id, "duffle_bag")):
			return true
	return hotbar_items.has("tactical_duffle") or hotbar_items.has("duffle_bag")


func has_duffle_bag() -> bool:
	return has_tactical_duffle()


func get_duffle_items() -> Array[Dictionary]:
	return ModelLoaderHelper.get_duffle_items(self, peer_id)


func get_duffle_count() -> int:
	return get_duffle_items().size()


func get_duffle_total_value() -> int:
	return ModelLoaderHelper.get_duffle_total_value(self, peer_id)


func pack_carried_into_duffle() -> bool:
	if state != State.CARRYING_LIGHT or carried_light_item == null or not is_instance_valid(carried_light_item):
		return false
	if not (carried_light_item is WorldItem3D):
		return false
	if not has_tactical_duffle():
		notify_message("Cần mua Túi Duffle Chiến Thuật (4 Ngăn) trong Shop để nhét nhiều đồ nhẹ!")
		return false

	var wi: WorldItem3D = carried_light_item as WorldItem3D
	if not wi.is_stolen_loot or wi.is_heavy_two_handed:
		return false
	if get_duffle_count() >= MAX_DUFFLE_CAPACITY:
		notify_message("Túi Duffle đã đầy (4/4 ngăn)! Nhấn [G] ném túi hoặc xả đồ ra Xe Tải / Khu Bán Đồ.")
		return false

	var snap: Dictionary = wi.to_slot_dict()
	if not ModelLoaderHelper.pack_item_into_duffle(self, peer_id, snap, MAX_DUFFLE_CAPACITY):
		notify_message("Túi Duffle đã đầy (4/4 ngăn)!")
		return false

	var item_id_str: String = wi.item_id
	var item_lbl: String = wi.display_name_vi if not wi.display_name_vi.is_empty() else item_id_str
	if not wi.special_clue_id.is_empty():
		ModelLoaderHelper.register_special_clue(self, wi.special_clue_id)

	_set_carried_light_refs(null)
	var pps_dclr: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps_dclr != null and pps_dclr.has_method("set_carried_item_meta"):
		pps_dclr.call("set_carried_item_meta", peer_id, "")
	_set_state_internal(State.NORMAL)
	wi.consume_and_despawn_authoritative(peer_id, false)

	var cnt_now: int = get_duffle_count()
	ModelLoaderHelper.play_sfx_3d(self, "duffle_zip", global_position, -1.0, 0.05, true)
	if is_local_player_authority():
		play_viewmodel_pocket_anim()
	notify_message("Đã kéo khóa nhét %s vào Túi Duffle (%d/%d ngăn)!" % [item_lbl, cnt_now, MAX_DUFFLE_CAPACITY])
	duffle_item_packed.emit(item_id_str, cnt_now)
	return true


func try_pack_carried_into_duffle() -> bool:
	return pack_carried_into_duffle()


func unpack_one_from_duffle() -> WorldItem3D:
	if state != State.NORMAL or is_sleep_gassed:
		return null
	if get_duffle_count() <= 0:
		notify_message("Túi Duffle đang trống (0/4 ngăn)!")
		return null

	var popped: Dictionary = ModelLoaderHelper.unpack_one_from_duffle(self, peer_id)
	if popped.is_empty():
		return null

	var fwd: Vector3 = _get_aim_direction().normalized()
	if fwd.length_squared() < 0.001:
		fwd = -global_transform.basis.z if is_inside_tree() else Vector3.FORWARD
	var unpack_origin: Vector3 = _get_aim_origin()
	var unpack_clamp: Dictionary = _clamp_drop_spawn_against_walls(unpack_origin, unpack_origin + fwd * 0.78, 0.30)
	var spawn_pos: Vector3 = unpack_clamp["pos"] as Vector3
	# Gentle < 2.5 m/s toss so fragile electronics unpacked from Duffle suffer 0% impact denting!
	var gentle_impulse: Vector3 = fwd * 1.6 + Vector3(0.0, 0.85, 0.0)
	if bool(unpack_clamp["hit_wall"]):
		var un_nrm: Vector3 = unpack_clamp["normal"] as Vector3
		if gentle_impulse.dot(un_nrm) < 0.0:
			gentle_impulse -= un_nrm * gentle_impulse.dot(un_nrm)

	_drop_seq_counter += 1
	var drop_name: String = "DuffleUnpacked_%d_%d" % [peer_id, _drop_seq_counter]
	var spawned_wi: WorldItem3D = null

	if ModelLoaderHelper.is_online_multiplayer(self):
		if ModelLoaderHelper.is_host_authority(self):
			_rpc_spawn_dropped_world_item.rpc(drop_name, popped, spawn_pos, gentle_impulse, peer_id)
			var sc: Node = get_tree().current_scene if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null) else get_parent()
			if sc != null:
				spawned_wi = sc.get_node_or_null(drop_name) as WorldItem3D
		else:
			_rpc_request_spawn_dropped_item.rpc_id(1, drop_name, popped, spawn_pos, gentle_impulse, peer_id, -1)
	else:
		spawned_wi = _spawn_dropped_item_local_return(drop_name, popped, spawn_pos, gentle_impulse, peer_id)

	var rem_cnt: int = get_duffle_count()
	var item_id_str: String = str(popped.get("item_id", ""))
	var lbl: String = str(popped.get("display_name_vi", item_id_str))
	ModelLoaderHelper.play_sfx_3d(self, "duffle_zip", global_position, -1.0, 0.05, true)
	notify_message("Đã lấy %s ra khỏi Túi Duffle (%d/%d còn lại)!" % [lbl, rem_cnt, MAX_DUFFLE_CAPACITY])
	duffle_item_unpacked.emit(item_id_str, rem_cnt)
	return spawned_wi


func unpack_duffle_item() -> WorldItem3D:
	return unpack_one_from_duffle()


func dump_duffle_items(target_zone: Node = null) -> Array[WorldItem3D]:
	var out: Array[WorldItem3D] = []
	var entries: Array[Dictionary] = ModelLoaderHelper.clear_duffle_items(self, peer_id)
	if entries.is_empty():
		return out
	if target_zone != null and is_instance_valid(target_zone):
		if target_zone.has_method("spawn_cargo_from_manifest"):
			var van_spawned: Variant = target_zone.call("spawn_cargo_from_manifest", entries)
			if van_spawned is Array:
				for n: Variant in (van_spawned as Array):
					if n is WorldItem3D:
						out.append(n as WorldItem3D)
			ModelLoaderHelper.play_sfx_3d(self, "duffle_zip", global_position, -0.5, 0.05, true)
			notify_message("Đã xả toàn bộ %d món từ Túi Duffle vào Xe Tải Đội!" % out.size())
			return out
		if target_zone.has_method("spawn_items_into_pit"):
			var pit_spawned: Variant = target_zone.call("spawn_items_into_pit", entries, peer_id)
			if pit_spawned is Array:
				for n2: Variant in (pit_spawned as Array):
					if n2 is WorldItem3D:
						out.append(n2 as WorldItem3D)
			ModelLoaderHelper.play_sfx_3d(self, "duffle_zip", global_position, -0.5, 0.05, true)
			notify_message("Đã xả toàn bộ %d món từ Túi Duffle vào Ô Bán Đồ!" % out.size())
			return out

	var base_pt: Vector3 = _get_aim_origin() + _get_aim_direction().normalized() * 0.85
	for idx: int in range(entries.size()):
		_drop_seq_counter += 1
		var nm: String = "DuffleDump_%d_%d" % [peer_id, _drop_seq_counter]
		var pt: Vector3 = base_pt + Vector3(float(idx - 1) * 0.22, 0.12 * float(idx), 0.0)
		var wi: WorldItem3D = _spawn_dropped_item_local_return(nm, entries[idx], pt, Vector3.ZERO, peer_id)
		if wi != null:
			out.append(wi)
	ModelLoaderHelper.play_sfx_3d(self, "duffle_zip", global_position, -0.5, 0.05, true)
	return out


func dump_duffle_bag(target_zone: Node = null) -> Array[WorldItem3D]:
	return dump_duffle_items(target_zone)


func drop_or_throw_active(throw_forward: bool = true) -> bool:
	_reset_combat_charge_and_ads_on_switch()
	if state == State.CARRYING_HEAVY:
		return drop_carried_object(throw_forward) != null
	if state == State.CARRYING_LIGHT:
		return drop_carried_light_item(throw_forward) != null
	if state != State.NORMAL:
		return false

	# Wave G3 (#263 #1): Pressing [G] while holding throwable gadgets throws the real armed gadget matching ThrowArcRoot!
	if throw_forward and not is_sleep_gassed:
		var active_eq_id: String = get_equipped_item_id()
		if active_eq_id == "decoy_lure" and not is_hidden_in_spot:
			return try_throw_decoy_lure() != null
		if active_eq_id == "sleep_meat":
			return try_throw_sleep_meat() != null

	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("remove_hotbar_item_at"):
		return false

	# Wave C2: Read local selected_slot cleanly on controlling ENet Clients so same-tick slot switch + [G] never drops stale slot!
	var is_remote_client_local: bool = (
		ModelLoaderHelper.is_online_multiplayer(self)
		and not ModelLoaderHelper.is_host_authority(self)
		and is_local_player_authority()
	)
	var slot_idx: int = selected_slot
	if not is_remote_client_local and pps.has_method("get_selected_hotbar_slot"):
		slot_idx = int(pps.call("get_selected_hotbar_slot", peer_id))

	var pre_slot_id: String = ""
	var pre_pps_slot_meta: Dictionary = {}
	if pps.has_method("get_hotbar_items"):
		var hb_arr: Variant = pps.call("get_hotbar_items", peer_id)
		if hb_arr is Array and slot_idx >= 0 and slot_idx < (hb_arr as Array).size():
			pre_slot_id = str((hb_arr as Array)[slot_idx])
	if pps.has_method("get_hotbar_slot_meta"):
		var raw_sm: Variant = pps.call("get_hotbar_slot_meta", peer_id, slot_idx)
		if raw_sm is Dictionary:
			pre_pps_slot_meta = (raw_sm as Dictionary).duplicate(true)

	var removed_id: String = str(pps.call("remove_hotbar_item_at", peer_id, slot_idx))
	if removed_id.is_empty() and is_remote_client_local and not pre_slot_id.is_empty():
		removed_id = pre_slot_id
	if removed_id.is_empty():
		return false

	var saved_meta: Dictionary = {}
	if _slot_item_metadata.has(slot_idx):
		saved_meta = (_slot_item_metadata[slot_idx] as Dictionary).duplicate(true)
		_slot_item_metadata.erase(slot_idx)
	if saved_meta.is_empty() or str(saved_meta.get("item_id", "")) != removed_id:
		var is_shop_gear: bool = not ModelLoaderHelper.is_light_carryable_loot(self, removed_id)
		saved_meta = {
			"item_id": removed_id,
			"brought_before_heist": is_shop_gear,
			"is_stolen_loot": not is_shop_gear,
		}
	if not pre_pps_slot_meta.is_empty():
		if bool(pre_pps_slot_meta.get("is_decoded_boosted", false)):
			saved_meta["is_decoded_boosted"] = true
		if pre_pps_slot_meta.has("condition_pct"):
			saved_meta["condition_pct"] = float(pre_pps_slot_meta["condition_pct"])
		if bool(pre_pps_slot_meta.get("brought_before_heist", false)):
			saved_meta["brought_before_heist"] = true
		if bool(pre_pps_slot_meta.get("prior_night_extracted", false)):
			saved_meta["prior_night_extracted"] = true
			saved_meta["brought_before_heist"] = true
		if bool(pre_pps_slot_meta.get("stashed_from_prior_night", false)):
			saved_meta["stashed_from_prior_night"] = true
			saved_meta["prior_night_extracted"] = true
			saved_meta["brought_before_heist"] = true
		if pre_pps_slot_meta.has("hidden_balance") and int(pre_pps_slot_meta["hidden_balance"]) > 0:
			saved_meta["card_hidden_balance"] = int(pre_pps_slot_meta["hidden_balance"])

	if ModelLoaderHelper.is_duffle_bag_item(removed_id):
		var packed_payload: Array[Dictionary] = ModelLoaderHelper.clear_duffle_items(self, peer_id)
		saved_meta["is_stolen_loot"] = false
		saved_meta["brought_before_heist"] = true
		saved_meta["carried_duffle_payload"] = packed_payload
		ModelLoaderHelper.play_sfx_3d(self, "duffle_zip", global_position, -0.5, 0.05, false)

	var fwd: Vector3 = _get_aim_direction()
	var aim_orig: Vector3 = _get_aim_origin()
	var drop_clamp: Dictionary = _clamp_drop_spawn_against_walls(aim_orig, aim_orig + fwd * 0.85, 0.34)
	var spawn_pos: Vector3 = drop_clamp["pos"] as Vector3
	var impulse: Vector3 = fwd * (5.5 if throw_forward else 1.5) + Vector3(0.0, 1.5, 0.0)
	if bool(drop_clamp["hit_wall"]):
		var dc_nrm: Vector3 = drop_clamp["normal"] as Vector3
		if impulse.dot(dc_nrm) < 0.0:
			impulse -= dc_nrm * impulse.dot(dc_nrm)

	_drop_seq_counter += 1
	var drop_node_name: String = "DroppedItem_%d_%d" % [peer_id, _drop_seq_counter]

	if ModelLoaderHelper.is_online_multiplayer(self):
		if ModelLoaderHelper.is_host_authority(self):
			_rpc_spawn_dropped_world_item.rpc(drop_node_name, saved_meta, spawn_pos, impulse, peer_id)
		else:
			_rpc_request_spawn_dropped_item.rpc_id(1, drop_node_name, saved_meta, spawn_pos, impulse, peer_id, slot_idx)
	else:
		_spawn_dropped_item_local(drop_node_name, saved_meta, spawn_pos, impulse, peer_id)

	refresh_from_profile()
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_spawn_dropped_item(
	drop_node_name: String,
	slot_meta: Dictionary,
	spawn_pos: Vector3,
	impulse: Vector3,
	by_peer_id: int,
	explicit_slot_idx: int = -1
) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
		var dropped_id: String = str(slot_meta.get("item_id", ""))
		if explicit_slot_idx >= 0 and pps != null and pps.has_method("get_hotbar_items") and pps.has_method("remove_hotbar_item_at"):
			var hb: Variant = pps.call("get_hotbar_items", by_peer_id)
			if hb is Array and explicit_slot_idx < (hb as Array).size() and str((hb as Array)[explicit_slot_idx]) == dropped_id:
				if pps.has_method("get_hotbar_slot_meta"):
					var host_sm: Dictionary = pps.call("get_hotbar_slot_meta", by_peer_id, explicit_slot_idx) as Dictionary
					if bool(host_sm.get("brought_before_heist", false)):
						slot_meta["brought_before_heist"] = true
					if bool(host_sm.get("prior_night_extracted", false)):
						slot_meta["prior_night_extracted"] = true
						slot_meta["brought_before_heist"] = true
					if bool(host_sm.get("stashed_from_prior_night", false)):
						slot_meta["stashed_from_prior_night"] = true
						slot_meta["prior_night_extracted"] = true
						slot_meta["brought_before_heist"] = true
				pps.call("remove_hotbar_item_at", by_peer_id, explicit_slot_idx)
		if ModelLoaderHelper.is_duffle_bag_item(dropped_id):
			var host_duffle: Array[Dictionary] = ModelLoaderHelper.clear_duffle_items(self, by_peer_id)
			if not slot_meta.has("carried_duffle_payload") or (slot_meta["carried_duffle_payload"] is Array and (slot_meta["carried_duffle_payload"] as Array).is_empty()):
				if not host_duffle.is_empty():
					slot_meta["carried_duffle_payload"] = host_duffle
		_rpc_spawn_dropped_world_item.rpc(drop_node_name, slot_meta, spawn_pos, impulse, by_peer_id)


@rpc("any_peer", "call_local", "reliable")
func _rpc_spawn_dropped_world_item(
	drop_node_name: String,
	slot_meta: Dictionary,
	spawn_pos: Vector3,
	impulse: Vector3,
	by_peer_id: int
) -> void:
	_spawn_dropped_item_local(drop_node_name, slot_meta, spawn_pos, impulse, by_peer_id)


func _spawn_dropped_item_local(
	drop_node_name: String,
	slot_meta: Dictionary,
	spawn_pos: Vector3,
	impulse: Vector3,
	by_peer_id: int
) -> void:
	_spawn_dropped_item_local_return(drop_node_name, slot_meta, spawn_pos, impulse, by_peer_id)


func _spawn_dropped_item_local_return(
	drop_node_name: String,
	slot_meta: Dictionary,
	spawn_pos: Vector3,
	impulse: Vector3,
	by_peer_id: int
) -> WorldItem3D:
	var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var target_parent: Node = get_tree().current_scene if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null) else get_parent()
	if item_ps == null or target_parent == null:
		return null
	var wi: WorldItem3D = item_ps.instantiate() as WorldItem3D
	wi.name = drop_node_name
	target_parent.add_child(wi)
	wi.global_position = spawn_pos
	wi.configure_from_slot_dict(slot_meta)
	wi.arm_throw_or_drop(by_peer_id, impulse * (wi.mass / 1.2))
	return wi


func try_throw_decoy_lure() -> Node3D:
	if state != State.NORMAL or is_hidden_in_spot or is_sleep_gassed:
		return null
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("has_hotbar_item") or not bool(pps.call("has_hotbar_item", peer_id, "decoy_lure")):
		return null
	if not bool(pps.call("remove_hotbar_item", peer_id, "decoy_lure")):
		return null

	var aim_origin: Vector3 = _get_aim_origin()
	var aim_dir: Vector3 = _get_aim_direction().normalized()
	if aim_dir.length_squared() < 0.001:
		aim_dir = -global_transform.basis.z if is_inside_tree() else Vector3.FORWARD
	var lure_clamp: Dictionary = _clamp_drop_spawn_against_walls(aim_origin, aim_origin + aim_dir * 0.72, 0.28)
	var spawn_pos: Vector3 = lure_clamp["pos"] as Vector3
	var impulse: Vector3 = aim_dir * 7.8 + Vector3(0.0, 2.2, 0.0)
	if bool(lure_clamp["hit_wall"]):
		var ln: Vector3 = lure_clamp["normal"] as Vector3
		if impulse.dot(ln) < 0.0:
			impulse -= ln * impulse.dot(ln)

	_drop_seq_counter += 1
	var lure_name: String = "DecoyLure_%d_%d" % [peer_id, _drop_seq_counter]
	var spawned_lure: Node3D = null

	if ModelLoaderHelper.is_online_multiplayer(self):
		if ModelLoaderHelper.is_host_authority(self):
			_rpc_spawn_decoy_lure.rpc(lure_name, spawn_pos, impulse, peer_id)
			var scene_p: Node = get_tree().current_scene if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null) else get_parent()
			if scene_p != null:
				spawned_lure = scene_p.get_node_or_null(lure_name) as Node3D
		else:
			_rpc_request_spawn_decoy_lure.rpc_id(1, lure_name, spawn_pos, impulse, peer_id)
	else:
		spawned_lure = _spawn_decoy_lure_local(lure_name, spawn_pos, impulse, peer_id)

	ModelLoaderHelper.play_sfx_3d(self, "melee_swing", aim_origin, -2.0, 0.06, false)
	play_viewmodel_attack_anim("decoy_lure", false)
	refresh_from_profile()
	notify_message("Đã ném Đồng Hồ Dụ Cảnh Sát! (Đổ chuông sau 2s, dụ địch trong 6s)")
	return spawned_lure


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_spawn_decoy_lure(
	lure_name: String,
	spawn_pos: Vector3,
	impulse: Vector3,
	by_peer_id: int
) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		_rpc_spawn_decoy_lure.rpc(lure_name, spawn_pos, impulse, by_peer_id)


@rpc("any_peer", "call_local", "reliable")
func _rpc_spawn_decoy_lure(
	lure_name: String,
	spawn_pos: Vector3,
	impulse: Vector3,
	by_peer_id: int
) -> void:
	_spawn_decoy_lure_local(lure_name, spawn_pos, impulse, by_peer_id)


func _spawn_decoy_lure_local(
	lure_name: String,
	spawn_pos: Vector3,
	impulse: Vector3,
	by_peer_id: int
) -> Node3D:
	var lure_ps: PackedScene = load("res://entities/interactables/decoy_lure_3d.tscn") as PackedScene
	var target_parent: Node = get_tree().current_scene if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null) else get_parent()
	if lure_ps == null or target_parent == null:
		return null
	var lure: DecoyLure3D = lure_ps.instantiate() as DecoyLure3D
	lure.name = lure_name
	target_parent.add_child(lure)
	if lure.is_inside_tree():
		lure.global_position = spawn_pos
	else:
		lure.position = spawn_pos
	lure.arm_and_toss(by_peer_id, impulse)
	return lure


func try_throw_sleep_meat() -> Node3D:
	if state != State.NORMAL or is_sleep_gassed:
		return null
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("has_hotbar_item") or not bool(pps.call("has_hotbar_item", peer_id, "sleep_meat")):
		return null
	if not bool(pps.call("remove_hotbar_item", peer_id, "sleep_meat")):
		return null

	var aim_origin: Vector3 = _get_aim_origin()
	var aim_dir: Vector3 = _get_aim_direction().normalized()
	if aim_dir.length_squared() < 0.001:
		aim_dir = -global_transform.basis.z if is_inside_tree() else Vector3.FORWARD
	var bait_clamp: Dictionary = _clamp_drop_spawn_against_walls(aim_origin, aim_origin + aim_dir * 0.72, 0.28)
	var spawn_pos: Vector3 = bait_clamp["pos"] as Vector3
	var impulse: Vector3 = aim_dir * 7.2 + Vector3(0.0, 2.0, 0.0)
	if bool(bait_clamp["hit_wall"]):
		var bn: Vector3 = bait_clamp["normal"] as Vector3
		if impulse.dot(bn) < 0.0:
			impulse -= bn * impulse.dot(bn)

	_drop_seq_counter += 1
	var bait_name: String = "SleepMeatBait_%d_%d" % [peer_id, _drop_seq_counter]
	var spawned_bait: Node3D = null

	if ModelLoaderHelper.is_online_multiplayer(self):
		if ModelLoaderHelper.is_host_authority(self):
			_rpc_spawn_sleep_meat.rpc(bait_name, spawn_pos, impulse, peer_id)
			var scene_p: Node = get_tree().current_scene if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null) else get_parent()
			if scene_p != null:
				spawned_bait = scene_p.get_node_or_null(bait_name) as Node3D
		else:
			_rpc_request_spawn_sleep_meat.rpc_id(1, bait_name, spawn_pos, impulse, peer_id)
	else:
		spawned_bait = _spawn_sleep_meat_local(bait_name, spawn_pos, impulse, peer_id)

	ModelLoaderHelper.play_sfx_3d(self, "melee_swing", aim_origin, -2.5, 0.06, false)
	play_viewmodel_attack_anim("sleep_meat", false)
	refresh_from_profile()
	notify_message("Đã ném Bả Thịt Gây Mê Chó! (Thu hút chó nghiệp vụ trong 11m)")
	return spawned_bait


func throw_sleep_meat() -> Node3D:
	return try_throw_sleep_meat()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_spawn_sleep_meat(
	bait_name: String,
	spawn_pos: Vector3,
	impulse: Vector3,
	by_peer_id: int
) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		_rpc_spawn_sleep_meat.rpc(bait_name, spawn_pos, impulse, by_peer_id)


@rpc("any_peer", "call_local", "reliable")
func _rpc_spawn_sleep_meat(
	bait_name: String,
	spawn_pos: Vector3,
	impulse: Vector3,
	by_peer_id: int
) -> void:
	_spawn_sleep_meat_local(bait_name, spawn_pos, impulse, by_peer_id)


func _spawn_sleep_meat_local(
	bait_name: String,
	spawn_pos: Vector3,
	impulse: Vector3,
	by_peer_id: int
) -> Node3D:
	var bait_ps: PackedScene = load("res://entities/interactables/sleep_meat_bait_3d.tscn") as PackedScene
	var target_parent: Node = get_tree().current_scene if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null) else get_parent()
	if bait_ps == null or target_parent == null:
		return null
	var bait: SleepMeatBait3D = bait_ps.instantiate() as SleepMeatBait3D
	bait.name = bait_name
	target_parent.add_child(bait)
	if bait.is_inside_tree():
		bait.global_position = spawn_pos
	else:
		bait.position = spawn_pos
	bait.arm_and_toss(by_peer_id, impulse)
	return bait


func try_deploy_spike_strip() -> Node3D:
	if state != State.NORMAL or is_hidden_in_spot or is_sleep_gassed:
		return null
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("has_hotbar_item") or not bool(pps.call("has_hotbar_item", peer_id, "spike_strip")):
		return null

	var b_ref: Basis = global_transform.basis if is_inside_tree() else transform.basis
	var flat_fwd := Vector3(-b_ref.z.x, 0.0, -b_ref.z.z)
	if flat_fwd.length_squared() < 0.001:
		flat_fwd = Vector3.FORWARD
	flat_fwd = flat_fwd.normalized()

	var base_pos: Vector3 = global_position if is_inside_tree() else position
	var deploy_pos: Vector3 = base_pos + flat_fwd * 1.45
	deploy_pos.y = base_pos.y
	if is_inside_tree() and get_world_3d() != null:
		var ground_q := PhysicsRayQueryParameters3D.create(
			deploy_pos + Vector3(0.0, 1.25, 0.0),
			deploy_pos - Vector3(0.0, 2.2, 0.0),
			LAYER_WORLD_WALL
		)
		ground_q.exclude = [get_rid()]
		var g_hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ground_q)
		if not g_hit.is_empty() and g_hit.has("position"):
			deploy_pos.y = (g_hit["position"] as Vector3).y

	var deploy_yaw: float = global_rotation.y if is_inside_tree() else rotation.y
	return deploy_spike_strip_at(deploy_pos, deploy_yaw)


func deploy_spike_strip() -> Node3D:
	return try_deploy_spike_strip()


func deploy_spike_strip_at(world_pos: Vector3, yaw_rad: float = NAN) -> Node3D:
	if state != State.NORMAL or is_hidden_in_spot or is_sleep_gassed:
		return null
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("has_hotbar_item") or not bool(pps.call("has_hotbar_item", peer_id, "spike_strip")):
		return null
	if not bool(pps.call("remove_hotbar_item", peer_id, "spike_strip")):
		return null

	var eff_yaw: float = yaw_rad if not is_nan(yaw_rad) else (global_rotation.y if is_inside_tree() else rotation.y)
	_drop_seq_counter += 1
	var strip_name: String = "SpikeStrip_%d_%d" % [peer_id, _drop_seq_counter]
	var spawned_strip: Node3D = null

	if ModelLoaderHelper.is_online_multiplayer(self):
		if ModelLoaderHelper.is_host_authority(self):
			_rpc_spawn_spike_strip.rpc(strip_name, world_pos, eff_yaw, peer_id)
			var scene_p: Node = get_tree().current_scene if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null) else get_parent()
			if scene_p != null:
				spawned_strip = scene_p.get_node_or_null(strip_name) as Node3D
		else:
			_rpc_request_spawn_spike_strip.rpc_id(1, strip_name, world_pos, eff_yaw, peer_id)
	else:
		spawned_strip = _spawn_spike_strip_local(strip_name, world_pos, eff_yaw, peer_id)

	ModelLoaderHelper.play_sfx_3d(self, "light_switch_click", world_pos, -1.0, 0.05, false)
	play_viewmodel_attack_anim("spike_strip", false)
	refresh_from_profile()
	notify_message("Đã rải Bàn Đinh Chặn Xe trên mặt đường! (Chờ Xe Bọc Thép cán qua hoặc [E] thu hồi)")
	return spawned_strip


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_spawn_spike_strip(
	strip_name: String,
	spawn_pos: Vector3,
	yaw_rad: float,
	by_peer_id: int
) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		_rpc_spawn_spike_strip.rpc(strip_name, spawn_pos, yaw_rad, by_peer_id)


@rpc("any_peer", "call_local", "reliable")
func _rpc_spawn_spike_strip(
	strip_name: String,
	spawn_pos: Vector3,
	yaw_rad: float,
	by_peer_id: int
) -> void:
	_spawn_spike_strip_local(strip_name, spawn_pos, yaw_rad, by_peer_id)


func _spawn_spike_strip_local(
	strip_name: String,
	spawn_pos: Vector3,
	yaw_rad: float,
	by_peer_id: int
) -> Node3D:
	var strip_ps: PackedScene = load("res://entities/interactables/spike_strip_3d.tscn") as PackedScene
	var target_parent: Node = get_tree().current_scene if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null) else get_parent()
	if strip_ps == null or target_parent == null:
		return null
	var strip: Node3D = strip_ps.instantiate() as Node3D
	if strip == null:
		return null
	strip.name = strip_name
	if "deployed_by_peer_id" in strip:
		strip.set("deployed_by_peer_id", by_peer_id)
	target_parent.add_child(strip)
	if strip.is_inside_tree():
		strip.global_position = spawn_pos
		strip.global_rotation = Vector3(0.0, yaw_rad, 0.0)
	else:
		strip.position = spawn_pos
		strip.rotation = Vector3(0.0, yaw_rad, 0.0)
	return strip


## Damage, Armor Reduction (15%/30%/45%), Downed Crawling, Medkit Revive, & Jail

func get_armor_damage_reduction() -> float:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("get_armor_tier"):
		armor_tier = int(pps.call("get_armor_tier", peer_id))
	return clampf(float(clampi(armor_tier, 0, 3)) * 0.15, 0.0, 0.45)


func apply_damage(
	raw_dmg: float,
	attacker: Node = null,
	attacker_pos: Vector3 = Vector3.INF
) -> float:
	if raw_dmg <= 0.0 or state == State.CUFFED_JAILED or state == State.DOWNED_CRAWLING:
		return 0.0

	var resolved_pos: Vector3 = attacker_pos
	if (resolved_pos == Vector3.INF or not resolved_pos.is_finite()) and attacker is Node3D and is_instance_valid(attacker):
		var att_3d: Node3D = attacker as Node3D
		resolved_pos = att_3d.global_position if att_3d.is_inside_tree() else att_3d.position

	var final_dmg: float = _apply_damage_local(raw_dmg, resolved_pos)
	if ModelLoaderHelper.is_online_multiplayer(self) and not is_local_player_authority():
		_rpc_apply_damage.rpc_id(peer_id, raw_dmg, resolved_pos)
	return final_dmg


@rpc("any_peer", "call_local", "reliable")
func _rpc_apply_damage(raw_dmg: float, attacker_pos: Vector3 = Vector3.INF) -> void:
	_apply_damage_local(raw_dmg, attacker_pos)


func compute_directional_hit_angle(world_pos: Vector3) -> float:
	if world_pos == Vector3.INF or not world_pos.is_finite():
		return 0.0
	var ref_pos: Vector3 = global_position if is_inside_tree() else position
	var ref_basis: Basis = global_transform.basis if is_inside_tree() else transform.basis
	if fp_camera != null and fp_camera.is_inside_tree():
		ref_pos = fp_camera.global_position
		ref_basis = fp_camera.global_transform.basis

	var fwd: Vector3 = Vector3(-ref_basis.z.x, 0.0, -ref_basis.z.z)
	if fwd.length_squared() < 0.0001:
		var body_b: Basis = global_transform.basis if is_inside_tree() else transform.basis
		fwd = Vector3(-body_b.z.x, 0.0, -body_b.z.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()

	var right: Vector3 = Vector3(ref_basis.x.x, 0.0, ref_basis.x.z)
	if right.length_squared() < 0.0001:
		right = fwd.cross(Vector3.UP)
	right = right.normalized()

	var to_src: Vector3 = Vector3(world_pos.x - ref_pos.x, 0.0, world_pos.z - ref_pos.z)
	if to_src.length_squared() < 0.0001:
		return 0.0
	var dir_to_src: Vector3 = to_src.normalized()
	return atan2(right.dot(dir_to_src), fwd.dot(dir_to_src))


func _apply_damage_local(raw_dmg: float, attacker_pos: Vector3 = Vector3.INF) -> float:
	if raw_dmg <= 0.0 or state == State.CUFFED_JAILED or state == State.DOWNED_CRAWLING:
		return 0.0

	var was_above_low_hp: bool = hp > LOW_HP_THRESHOLD
	var dr: float = get_armor_damage_reduction()
	var final_dmg: float = maxf(0.0, raw_dmg * (1.0 - dr))
	hp = maxf(0.0, hp - final_dmg)
	current_hp = hp

	var has_direction: bool = (attacker_pos != Vector3.INF) and attacker_pos.is_finite()
	var hit_angle_rad: float = compute_directional_hit_angle(attacker_pos) if has_direction else 0.0
	last_hit_angle_rad = hit_angle_rad
	last_hit_has_direction = has_direction

	var hurt_pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "player_hurt", hurt_pos, 0.0, 0.06, false)

	if is_local_player_authority():
		_trigger_camera_damage_punch(final_dmg, hit_angle_rad, has_direction)
		if was_above_low_hp and hp > 0.0 and hp <= LOW_HP_THRESHOLD:
			_low_hp_heartbeat_timer = 0.08

	if is_piloting_drone():
		exit_recon_drone("operator_damaged")
	if is_pickpocketing and active_pickpocket_target != null:
		_close_active_minigame_overlay()
		fail_pickpocket_on_target(active_pickpocket_target, "operator_damaged")

	hp_changed.emit(hp, max_hp)
	damage_taken.emit(final_dmg, hp)
	player_damaged.emit(final_dmg, hp, max_hp)
	player_damaged_directional.emit(final_dmg, hp, max_hp, hit_angle_rad, has_direction)

	if is_inside_tree() and get_tree() != null and is_local_player_authority():
		get_tree().call_group(
			"hud",
			"on_local_player_damaged",
			final_dmg,
			hp,
			max_hp,
			hit_angle_rad,
			has_direction
		)
		var hud: Node = get_tree().get_first_node_in_group("hud")
		if hud != null and not hud.has_method("on_local_player_damaged") and hud.has_method("trigger_damage_flash"):
			hud.call("trigger_damage_flash", final_dmg)

	if hp <= 0.0:
		_enter_downed_crawling()

	return final_dmg


func _trigger_camera_damage_punch(final_dmg: float, hit_angle_rad: float, has_direction: bool) -> void:
	var strength: float = clampf(final_dmg / 32.0, 0.28, 1.35)
	_damage_punch_timer = DAMAGE_PUNCH_DURATION
	_damage_punch_pitch = deg_to_rad(2.8 * strength)
	var side_sign: float = -sin(hit_angle_rad) if (has_direction and absf(sin(hit_angle_rad)) > 0.15) else (1.0 if int(Time.get_ticks_msec()) % 2 == 0 else -1.0)
	_damage_punch_roll = deg_to_rad(3.5 * strength) * side_sign
	if fp_camera != null:
		fp_camera.rotation.x = _damage_punch_pitch
		fp_camera.rotation.z = _damage_punch_roll


func trigger_landing_camera_dip(downward_speed: float) -> void:
	if downward_speed <= 1.15 or state in [State.DRIVING_CAR, State.CUFFED_JAILED]:
		return
	var weight_mult: float = 1.32 if state == State.CARRYING_HEAVY else 1.0
	var norm_spd: float = clampf((downward_speed - 1.15) / 8.5, 0.12, 1.45) * weight_mult
	_landing_dip_vel -= 0.58 + 1.48 * norm_spd
	_landing_pitch_vel -= deg_to_rad(10.5 + 24.5 * norm_spd)
	_heavy_sway_vel.y -= 0.34 * norm_spd
	_carry_sway_vel.y -= 0.26 * norm_spd
	if is_inside_tree() and downward_speed >= 2.2:
		var thud_vol: float = clampf(lerpf(-8.0, -1.8, norm_spd), -8.5, -1.2)
		ModelLoaderHelper.play_sfx_3d(self, "step_walk", global_position, thud_vol, 0.06, false)


func get_landing_dip_offset() -> float:
	return _landing_dip_offset


func get_target_fp_fov() -> float:
	var base_fov_deg: float = clampf(_cfg_base_fov, 60.0, 110.0)
	if state == State.DRIVING_CAR:
		return base_fov_deg
	var normal_target: float = base_fov_deg
	if is_sprinting and not is_crouching and state in [State.NORMAL, State.CARRYING_LIGHT, State.CARRYING_HEAVY]:
		normal_target = clampf(base_fov_deg + (SPRINT_FP_FOV - BASE_FP_FOV), 65.0, 115.0)
	elif is_crouching:
		normal_target = clampf(base_fov_deg + (CROUCH_FP_FOV - BASE_FP_FOV), 55.0, 110.0)

	if _ads_blend > 0.005 and _is_equipped_ranged_firearm() and state == State.NORMAL:
		var eq_gun: String = get_equipped_item_id()
		var ads_zoom_delta: float = -32.0 if eq_gun == "barrett_50cal" else -12.0
		var ads_fov: float = clampf(base_fov_deg + ads_zoom_delta, 30.0, 102.0)
		return lerpf(normal_target, ads_fov, clampf(_ads_blend, 0.0, 1.0))
	return normal_target


func get_current_fp_fov() -> float:
	return fp_camera.fov if fp_camera != null else BASE_FP_FOV


func update_dynamic_camera_fov(delta: float) -> void:
	if fp_camera == null:
		return
	var dt_fov: float = clampf(delta, 0.0, 0.1)
	if dt_fov <= 0.0:
		return
	var target_fov: float = get_target_fp_fov()
	var ease_rate: float = 9.5 if target_fov > fp_camera.fov else 8.2
	fp_camera.fov = lerpf(fp_camera.fov, target_fov, 1.0 - exp(-ease_rate * dt_fov))


func _update_visceral_camera_trauma_and_low_hp(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt > 0.0:
		_landing_dip_vel += (-_landing_dip_offset * 134.0 - _landing_dip_vel * 17.2) * dt
		_landing_dip_offset = clampf(_landing_dip_offset + _landing_dip_vel * dt, -0.14, 0.025)
		if absf(_landing_dip_offset) < 0.0004 and absf(_landing_dip_vel) < 0.004:
			_landing_dip_offset = 0.0
			_landing_dip_vel = 0.0

		_landing_pitch_vel += (-_landing_pitch_offset * 126.0 - _landing_pitch_vel * 16.4) * dt
		_landing_pitch_offset = clampf(_landing_pitch_offset + _landing_pitch_vel * dt, -deg_to_rad(5.5), deg_to_rad(2.0))
		if absf(_landing_pitch_offset) < 0.0004 and absf(_landing_pitch_vel) < 0.004:
			_landing_pitch_offset = 0.0
			_landing_pitch_vel = 0.0

		var local_vx: float = 0.0
		if state not in [State.DRIVING_CAR, State.CUFFED_JAILED] and not is_hidden_in_spot:
			local_vx = (global_transform.basis.x if is_inside_tree() else transform.basis.x).dot(velocity)
		var desired_strafe_roll: float = clampf(-local_vx / maxf(BASE_SPRINT_SPEED, 1.0), -1.0, 1.0) * deg_to_rad(1.20)
		_strafe_roll_rad = lerpf(_strafe_roll_rad, desired_strafe_roll, 1.0 - exp(-11.5 * dt))
		if absf(_strafe_roll_rad) < 0.0002:
			_strafe_roll_rad = 0.0

		update_dynamic_camera_fov(dt)

	var target_cam_pitch: float = _landing_pitch_offset
	var target_cam_roll: float = _strafe_roll_rad

	if _damage_punch_timer > 0.0:
		_damage_punch_timer = maxf(0.0, _damage_punch_timer - delta)
		var punch_ratio: float = clampf(_damage_punch_timer / DAMAGE_PUNCH_DURATION, 0.0, 1.0)
		var smooth_ease: float = punch_ratio * punch_ratio
		target_cam_pitch += _damage_punch_pitch * smooth_ease
		target_cam_roll += _damage_punch_roll * smooth_ease

	if hp > 0.0 and hp <= LOW_HP_THRESHOLD and state != State.CUFFED_JAILED:
		_low_hp_sway_accum += delta
		var severity: float = clampf(1.0 - (hp / LOW_HP_THRESHOLD), 0.30, 1.0)
		target_cam_pitch += deg_to_rad(0.46 * severity) * sin(_low_hp_sway_accum * 4.2)
		target_cam_roll += deg_to_rad(0.68 * severity) * cos(_low_hp_sway_accum * 2.7)

		_low_hp_heartbeat_timer -= delta
		if _low_hp_heartbeat_timer <= 0.0:
			_low_hp_heartbeat_timer = LOW_HP_HEARTBEAT_INTERVAL
			ModelLoaderHelper.play_sfx_ui(self, "heartbeat_low_hp", -3.0)
			low_hp_heartbeat_pulsed.emit(hp, max_hp)
	else:
		_low_hp_heartbeat_timer = 0.0

	if fp_camera != null:
		var cam_dip_y: float = 0.0 if state == State.DRIVING_CAR else _landing_dip_offset
		if cam_dip_y > 0.0 and head_pivot != null and _clamp_head_ceiling_clearance(head_pivot.position.y + cam_dip_y) < head_pivot.position.y + cam_dip_y:
			cam_dip_y = 0.0
		fp_camera.position.y = cam_dip_y
		if _damage_punch_timer > 0.0 or (hp > 0.0 and hp <= LOW_HP_THRESHOLD) or absf(_landing_pitch_offset) > 0.0005 or absf(_strafe_roll_rad) > 0.0003:
			fp_camera.rotation.x = target_cam_pitch
			fp_camera.rotation.z = target_cam_roll
		else:
			fp_camera.rotation.x = move_toward(fp_camera.rotation.x, 0.0, delta * 3.5)
			fp_camera.rotation.z = move_toward(fp_camera.rotation.z, 0.0, delta * 3.5)


## Wave G1: 1st-Person Parabolic Throw Arc Preview (ThrowArcRoot)

func should_show_throw_arc_preview() -> bool:
	if not is_local_player_authority() or is_third_person or is_hidden_in_spot or is_sleep_gassed:
		return false
	if state == State.CARRYING_HEAVY:
		return carried_heavy_node != null and is_instance_valid(carried_heavy_node)
	if state == State.CARRYING_LIGHT:
		return carried_light_item != null and is_instance_valid(carried_light_item)
	if state == State.NORMAL:
		var eq_id: String = get_equipped_item_id()
		if eq_id in ["sleep_meat", "decoy_lure"]:
			return true
	return false


func is_throw_arc_visible() -> bool:
	return throw_arc_root != null and is_instance_valid(throw_arc_root) and throw_arc_root.visible


func get_throw_arc_preview_points() -> Array[Vector3]:
	return _throw_arc_points_cache.duplicate()


func _clamp_drop_spawn_against_walls(
	from_pt: Vector3,
	desired_pt: Vector3,
	pull_back_margin: float = 0.34,
	extra_excluded: Array[RID] = []
) -> Dictionary:
	if not is_inside_tree() or get_world_3d() == null:
		return {"pos": desired_pt, "hit_wall": false, "wall_pos": desired_pt, "normal": Vector3.UP}
	var excl: Array[RID] = [get_rid()]
	for r: RID in extra_excluded:
		if r.is_valid() and not excl.has(r):
			excl.append(r)
	var q := PhysicsRayQueryParameters3D.create(
		from_pt,
		desired_pt,
		LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	)
	q.exclude = excl
	q.collide_with_bodies = true
	q.collide_with_areas = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {"pos": desired_pt, "hit_wall": false, "wall_pos": desired_pt, "normal": Vector3.UP}
	var hit_pt: Vector3 = hit["position"] as Vector3
	var seg: Vector3 = desired_pt - from_pt
	var seg_len: float = seg.length()
	var nrm: Vector3 = (hit.get("normal", Vector3.ZERO) as Vector3)
	if nrm.length_squared() < 0.001:
		nrm = (-seg / maxf(seg_len, 0.001)) if seg_len > 0.001 else Vector3.UP
	else:
		nrm = nrm.normalized()
	var dist_to_wall: float = from_pt.distance_to(hit_pt)
	var safe_pos: Vector3
	if dist_to_wall > pull_back_margin + 0.04:
		safe_pos = hit_pt + nrm * pull_back_margin
	else:
		safe_pos = from_pt.lerp(hit_pt, 0.25)
	return {
		"pos": safe_pos,
		"hit_wall": true,
		"wall_pos": hit_pt,
		"normal": nrm,
	}


func compute_throw_arc_ballistics(max_steps: int = 36, step_dt: float = 0.055) -> Dictionary:
	var aim_origin: Vector3 = _get_aim_origin()
	var aim_dir: Vector3 = _get_aim_direction().normalized()
	if aim_dir.length_squared() < 0.001:
		aim_dir = -global_transform.basis.z if is_inside_tree() else Vector3.FORWARD

	var ray_from: Vector3 = aim_origin
	var desired_p0: Vector3 = aim_origin + aim_dir * 0.78
	var pull_margin: float = 0.30
	var v0: Vector3 = (aim_dir * 5.8 + Vector3(0.0, 1.35, 0.0)) / 1.2
	var lin_damp_k: float = 0.12
	var arc_color := Color(0.56, 0.90, 1.0, 0.56)

	if state == State.CARRYING_HEAVY:
		var flat_fwd := Vector3(aim_dir.x, 0.0, aim_dir.z)
		if flat_fwd.length_squared() < 0.001:
			flat_fwd = -global_transform.basis.z if is_inside_tree() else Vector3.FORWARD
		flat_fwd = flat_fwd.normalized()
		var base_origin: Vector3 = global_position if is_inside_tree() else position
		ray_from = base_origin + Vector3(0.0, 0.65, 0.0)
		desired_p0 = base_origin + flat_fwd * 1.15 + Vector3(0.0, 0.60, 0.0)
		pull_margin = 0.42
		if carried_heavy_node is WorldItem3D:
			v0 = aim_dir * 6.8 + Vector3(0.0, 2.0, 0.0)
			lin_damp_k = (carried_heavy_node as WorldItem3D).linear_damp
		else:
			v0 = aim_dir * 6.2 + Vector3(0.0, 1.5, 0.0)
	elif state == State.CARRYING_LIGHT:
		desired_p0 = aim_origin + aim_dir * 0.78
		v0 = (aim_dir * 5.8 + Vector3(0.0, 1.35, 0.0)) / 1.2
		if carried_light_item is WorldItem3D:
			lin_damp_k = (carried_light_item as WorldItem3D).linear_damp
	elif state == State.NORMAL:
		var eq_id: String = get_equipped_item_id()
		if ModelLoaderHelper.is_duffle_bag_item(eq_id):
			desired_p0 = aim_origin + aim_dir * 0.85
			pull_margin = 0.34
			v0 = (aim_dir * 5.5 + Vector3(0.0, 1.5, 0.0)) / 1.2
			lin_damp_k = 0.18
		elif eq_id == "decoy_lure":
			desired_p0 = aim_origin + aim_dir * 0.72
			pull_margin = 0.28
			v0 = (aim_dir * 7.8 + Vector3(0.0, 2.2, 0.0)) / 0.85
			lin_damp_k = 0.14
			arc_color = Color(0.36, 0.96, 0.68, 0.60)
		elif eq_id == "sleep_meat":
			desired_p0 = aim_origin + aim_dir * 0.72
			pull_margin = 0.28
			v0 = (aim_dir * 7.2 + Vector3(0.0, 2.0, 0.0)) / 0.65
			lin_damp_k = 1.8
			arc_color = Color(0.36, 0.96, 0.68, 0.60)

	if is_carrying_fragile_item():
		arc_color = Color(1.0, 0.78, 0.28, 0.62)

	var excl: Array[RID] = []
	if is_inside_tree():
		excl.append(get_rid())
	if carried_heavy_node is CollisionObject3D and is_instance_valid(carried_heavy_node):
		excl.append((carried_heavy_node as CollisionObject3D).get_rid())
	if carried_light_item is CollisionObject3D and is_instance_valid(carried_light_item):
		excl.append((carried_light_item as CollisionObject3D).get_rid())

	var p0_clamp: Dictionary = _clamp_drop_spawn_against_walls(ray_from, desired_p0, pull_margin, excl)
	var p0: Vector3 = p0_clamp["pos"] as Vector3
	if bool(p0_clamp["hit_wall"]):
		var w_pos: Vector3 = p0_clamp["wall_pos"] as Vector3
		var w_nrm: Vector3 = p0_clamp["normal"] as Vector3
		return {
			"origin": p0,
			"velocity": v0,
			"points": [p0, w_pos] as Array[Vector3],
			"hit_surface": true,
			"landing_pos": w_pos,
			"landing_normal": w_nrm,
			"color": arc_color,
		}

	var points: Array[Vector3] = []
	var hit_surface: bool = false
	var hit_pos: Vector3 = p0
	var hit_normal: Vector3 = Vector3.UP
	var cur_pt: Vector3 = p0
	var cur_vel: Vector3 = v0
	var space_state: PhysicsDirectSpaceState3D = (
		get_world_3d().direct_space_state
		if (is_inside_tree() and get_world_3d() != null)
		else null
	)

	var steps: int = maxi(max_steps, 2)
	for _idx: int in range(steps):
		cur_vel.y -= _gravity * step_dt
		cur_vel *= maxf(0.0, 1.0 - lin_damp_k * step_dt)
		var next_pt: Vector3 = cur_pt + cur_vel * step_dt
		if space_state != null:
			var rq := PhysicsRayQueryParameters3D.create(
				cur_pt,
				next_pt,
				LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
			)
			rq.exclude = excl
			rq.collide_with_bodies = true
			rq.collide_with_areas = false
			var hit_res: Dictionary = space_state.intersect_ray(rq)
			if not hit_res.is_empty():
				hit_surface = true
				hit_pos = hit_res["position"] as Vector3
				hit_normal = (hit_res.get("normal", Vector3.UP) as Vector3).normalized()
				points.append(hit_pos)
				break
		points.append(next_pt)
		cur_pt = next_pt
		hit_pos = next_pt

	var in_catch_zone: bool = hit_surface and _is_landing_point_in_loot_catch_zone(hit_pos)
	if in_catch_zone:
		arc_color = Color(0.18, 0.98, 0.56, 0.74)

	return {
		"origin": p0,
		"velocity": v0,
		"points": points,
		"hit_surface": hit_surface,
		"in_catch_zone": in_catch_zone,
		"landing_pos": hit_pos,
		"landing_normal": hit_normal,
		"color": arc_color,
	}


func _is_landing_point_in_loot_catch_zone(world_pt: Vector3) -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	for v_node: Node in get_tree().get_nodes_in_group("team_van"):
		if v_node != null and is_instance_valid(v_node):
			if v_node.has_method("_is_point_inside_cargo") and bool(v_node.call("_is_point_inside_cargo", world_pt)):
				return true
	for c_node: Node in get_tree().get_nodes_in_group("stealable_car"):
		if c_node != null and is_instance_valid(c_node) and ("is_trunk_open" in c_node) and bool(c_node.get("is_trunk_open")):
			if c_node.has_method("get_trunk_loot_count") and int(c_node.call("get_trunk_loot_count")) < 3:
				if c_node.has_method("get_trunk_catch_world_position"):
					var t_pt: Vector3 = c_node.call("get_trunk_catch_world_position") as Vector3
					if world_pt.distance_to(t_pt) <= 1.20:
						return true
	for s_node: Node in get_tree().get_nodes_in_group("sell_zone_lever"):
		if s_node is Node3D and is_instance_valid(s_node) and (s_node as Node3D).is_inside_tree():
			var sp: Vector3 = (s_node as Node3D).global_position
			if Vector2(world_pt.x - sp.x, world_pt.z - sp.z).length() <= 2.25 and absf(world_pt.y - sp.y) <= 1.65:
				return true
	return false


func update_throw_arc_preview() -> void:
	if throw_arc_root == null:
		return
	if not should_show_throw_arc_preview():
		throw_arc_root.visible = false
		if _throw_arc_landing_ring != null and is_instance_valid(_throw_arc_landing_ring):
			_throw_arc_landing_ring.visible = false
		_throw_arc_points_cache.clear()
		return

	var arc_data: Dictionary = compute_throw_arc_ballistics(36, 0.055)
	var pts: Array[Vector3] = arc_data["points"] as Array[Vector3]
	_throw_arc_points_cache = pts
	if pts.is_empty():
		throw_arc_root.visible = false
		return

	throw_arc_root.visible = true
	if _throw_arc_mat != null:
		_throw_arc_mat.albedo_color = arc_data["color"] as Color

	var bead_cnt: int = _throw_arc_beads.size()
	var use_cnt: int = mini(bead_cnt, pts.size())
	for i: int in range(bead_cnt):
		var bead: MeshInstance3D = _throw_arc_beads[i]
		if bead == null or not is_instance_valid(bead):
			continue
		if i < use_cnt:
			var pt_idx: int = i
			if pts.size() > bead_cnt and use_cnt > 1:
				pt_idx = clampi(roundi(float(i) * float(pts.size() - 1) / float(use_cnt - 1)), 0, pts.size() - 1)
			bead.visible = true
			if bead.is_inside_tree():
				bead.global_position = pts[pt_idx]
			else:
				bead.position = pts[pt_idx]
			var taper: float = lerpf(1.0, 0.58, float(i) / float(maxi(use_cnt - 1, 1)))
			bead.scale = Vector3.ONE * taper
		else:
			bead.visible = false

	if _throw_arc_landing_ring != null and is_instance_valid(_throw_arc_landing_ring):
		var did_hit_surf: bool = bool(arc_data.get("hit_surface", false))
		_throw_arc_landing_ring.visible = did_hit_surf
		if did_hit_surf:
			var land_pt: Vector3 = arc_data["landing_pos"] as Vector3
			var land_nrm: Vector3 = arc_data["landing_normal"] as Vector3
			var ring_pos: Vector3 = land_pt + land_nrm * 0.02
			if _throw_arc_landing_ring.is_inside_tree():
				_throw_arc_landing_ring.global_position = ring_pos
			else:
				_throw_arc_landing_ring.position = ring_pos
			if land_nrm.length_squared() > 0.01 and absf(land_nrm.dot(Vector3.UP)) < 0.995:
				var ring_x: Vector3 = Vector3.UP.cross(land_nrm).normalized()
				var ring_z: Vector3 = ring_x.cross(land_nrm).normalized()
				_throw_arc_landing_ring.transform.basis = Basis(ring_x, land_nrm, ring_z)
			else:
				_throw_arc_landing_ring.transform.basis = Basis.IDENTITY


func take_damage(raw_dmg: float, attacker: Node = null, attacker_pos: Vector3 = Vector3.INF) -> float:
	return apply_damage(raw_dmg, attacker, attacker_pos)


func _enter_downed_crawling() -> void:
	if is_piloting_drone():
		exit_recon_drone("operator_downed")
	if is_pickpocketing and active_pickpocket_target != null:
		_close_active_minigame_overlay()
		fail_pickpocket_on_target(active_pickpocket_target, "operator_downed")
	if is_hidden_in_spot:
		exit_hiding_spot()
	if state == State.CARRYING_HEAVY:
		drop_carried_object(false)
	elif state == State.CARRYING_LIGHT:
		drop_carried_light_item(false)
	if state == State.DRIVING_CAR and current_vehicle != null and current_vehicle.has_method("exit_car"):
		current_vehicle.call("exit_car")

	hp = 0.0
	current_hp = 0.0
	is_sprinting = false
	is_crouching = false
	_apply_capsule_dimensions(true)
	_set_state_internal(State.DOWNED_CRAWLING)
	notify_message("BẠN ĐÃ GỤC! Bò về Xe Tải hoặc bấm [E] dùng Medkit tự đứng dậy!")
	player_downed.emit(peer_id)


func is_downed() -> bool:
	return state == State.DOWNED_CRAWLING


func is_downed_crawling() -> bool:
	return state == State.DOWNED_CRAWLING


func is_cuffed() -> bool:
	return state == State.CUFFED_JAILED


func try_use_medkit_action() -> bool:
	var target: Node = _get_raycast_interact_target()
	if target is PlayerController3D and target != self:
		var ally: PlayerController3D = target as PlayerController3D
		if ally.is_downed_crawling():
			return try_revive_ally_with_medkit(ally)
	return try_use_medkit_self()


func try_use_medkit_self() -> bool:
	if state == State.CUFFED_JAILED:
		return false
	if state != State.DOWNED_CRAWLING and hp >= max_hp:
		return false

	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("has_hotbar_item") or not bool(pps.call("has_hotbar_item", peer_id, "medkit")):
		return false

	pps.call("remove_hotbar_item", peer_id, "medkit")
	ModelLoaderHelper.play_sfx_3d(self, "item_pickup", global_position, -1.0, 0.05, true)
	refresh_from_profile()

	if state == State.DOWNED_CRAWLING:
		revive_from_downed(65.0)
		notify_message("Đã tự băng bó bằng Medkit và đứng dậy chiến đấu tiếp!")
	else:
		hp = minf(max_hp, hp + 60.0)
		current_hp = hp
		hp_changed.emit(hp, max_hp)
		notify_message("Đã hồi phục máu bằng Medkit!")
	return true


func try_revive_ally_with_medkit(ally: PlayerController3D) -> bool:
	if ally == null or not ally.is_downed_crawling():
		return false
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("has_hotbar_item") or not bool(pps.call("has_hotbar_item", peer_id, "medkit")):
		return false
	pps.call("remove_hotbar_item", peer_id, "medkit")
	ModelLoaderHelper.play_sfx_3d(self, "item_pickup", global_position, -1.0, 0.05, true)
	refresh_from_profile()
	ally.revive_from_downed(65.0)
	notify_message("Đã cứu đồng đội đứng dậy bằng Medkit!")
	return true


func revive_from_downed(restored_hp: float = 65.0) -> void:
	_apply_revive_from_downed_local(restored_hp)
	if ModelLoaderHelper.is_online_multiplayer(self) and not is_local_player_authority():
		_rpc_revive_from_downed.rpc_id(peer_id, restored_hp)


@rpc("any_peer", "call_local", "reliable")
func _rpc_revive_from_downed(restored_hp: float) -> void:
	_apply_revive_from_downed_local(restored_hp)


func _apply_revive_from_downed_local(restored_hp: float) -> void:
	being_carried_by = null
	hp = clampf(restored_hp, 10.0, max_hp)
	current_hp = hp
	is_jailed = false
	_apply_capsule_dimensions(false)
	_set_state_internal(State.NORMAL)
	set_camera_third_person(false)
	hp_changed.emit(hp, max_hp)
	player_revived.emit(peer_id)


func set_cuffed_in_jail(jail_pos: Vector3) -> void:
	_apply_set_cuffed_in_jail_local(jail_pos)
	if ModelLoaderHelper.is_online_multiplayer(self) and not is_local_player_authority():
		_rpc_set_cuffed_in_jail.rpc_id(peer_id, jail_pos)


@rpc("any_peer", "call_local", "reliable")
func _rpc_set_cuffed_in_jail(jail_pos: Vector3) -> void:
	_apply_set_cuffed_in_jail_local(jail_pos)


func _apply_set_cuffed_in_jail_local(jail_pos: Vector3) -> void:
	if is_piloting_drone():
		exit_recon_drone("operator_jailed")
	if is_pickpocketing and active_pickpocket_target != null:
		_close_active_minigame_overlay()
		fail_pickpocket_on_target(active_pickpocket_target, "operator_jailed")
	if is_hidden_in_spot:
		exit_hiding_spot()
	if state == State.CARRYING_HEAVY:
		drop_carried_object(false)
	elif state == State.CARRYING_LIGHT:
		drop_carried_light_item(false)
	if state == State.DRIVING_CAR and current_vehicle != null and current_vehicle.has_method("exit_car"):
		current_vehicle.call("exit_car")

	being_carried_by = null
	is_jailed = true
	hp = maxf(hp, 30.0)
	current_hp = hp
	velocity = Vector3.ZERO
	global_position = jail_pos
	_slot_item_metadata.clear()
	_apply_capsule_dimensions(false)
	_set_state_internal(State.CUFFED_JAILED)
	set_camera_third_person(false)
	refresh_from_profile()
	ModelLoaderHelper.play_sfx_3d(self, "cuff_ratchet", jail_pos, 0.0, 0.04, false)
	notify_message("Bạn đã bị còng tay tống vào Buồng Giam! Đồ đạc nằm ở Bàn Tang Vật bên ngoài.")
	player_jailed.emit(peer_id, jail_pos)


func release_from_jail(release_pos: Vector3 = Vector3.INF) -> void:
	_apply_release_from_jail_local(release_pos)
	if ModelLoaderHelper.is_online_multiplayer(self) and not is_local_player_authority():
		_rpc_release_from_jail.rpc_id(peer_id, release_pos)


@rpc("any_peer", "call_local", "reliable")
func _rpc_release_from_jail(release_pos: Vector3) -> void:
	_apply_release_from_jail_local(release_pos)


func _apply_release_from_jail_local(release_pos: Vector3) -> void:
	is_jailed = false
	if release_pos != Vector3.INF:
		global_position = release_pos
	hp = maxf(hp, 60.0)
	current_hp = hp
	_apply_capsule_dimensions(false)
	_set_state_internal(State.NORMAL)
	set_camera_third_person(false)
	notify_message("Đã thoát khỏi Buồng Giam! Hãy ra Bàn Tang Vật nhặt lại trang bị!")
	player_released_from_jail.emit(peer_id)


func on_rescued_from_jail(release_pos: Vector3 = Vector3.INF) -> void:
	release_from_jail(release_pos)


func free_from_jail(release_pos: Vector3 = Vector3.INF) -> void:
	release_from_jail(release_pos)


## Vehicle Enter / Exit Callbacks

func on_entered_vehicle(vehicle: Node3D) -> void:
	if is_hidden_in_spot:
		exit_hiding_spot()
	if state == State.CARRYING_HEAVY:
		drop_carried_object(false)
	elif state == State.CARRYING_LIGHT:
		drop_carried_light_item(false)
	current_vehicle = vehicle
	collision_layer = 0
	velocity = Vector3.ZERO
	if head_pivot != null:
		head_pivot.position.y = 0.88
		head_pivot.rotation.y = 0.0
	if spring_arm_3p != null:
		spring_arm_3p.rotation.y = 0.0
		spring_arm_3p.clear_excluded_objects()
		if vehicle is CollisionObject3D:
			spring_arm_3p.add_excluded_object((vehicle as CollisionObject3D).get_rid())
	_set_state_internal(State.DRIVING_CAR)


func on_exited_vehicle(exit_pos: Vector3) -> void:
	var safe_exit: Vector3 = exit_pos
	if current_vehicle != null and is_instance_valid(current_vehicle) and is_inside_tree() and get_world_3d() != null:
		var veh_orig: Vector3 = current_vehicle.global_position + Vector3(0.0, 0.82, 0.0)
		var q := PhysicsRayQueryParameters3D.create(veh_orig, exit_pos + Vector3(0.0, 0.82, 0.0), LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE)
		var excl: Array[RID] = [get_rid()]
		if current_vehicle is CollisionObject3D:
			excl.append((current_vehicle as CollisionObject3D).get_rid())
		q.exclude = excl
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			if current_vehicle.has_method("resolve_safe_exit_world_position"):
				safe_exit = current_vehicle.call("resolve_safe_exit_world_position") as Vector3
			else:
				var hp: Vector3 = hit["position"] as Vector3
				var hn: Vector3 = (hit.get("normal", Vector3.UP) as Vector3).normalized()
				safe_exit = Vector3(hp.x + hn.x * 0.44, exit_pos.y, hp.z + hn.z * 0.44)
	current_vehicle = null
	global_position = safe_exit
	if head_pivot != null:
		head_pivot.position.y = 1.52
		head_pivot.rotation.y = 0.0
	if spring_arm_3p != null:
		spring_arm_3p.rotation.y = 0.0
		spring_arm_3p.clear_excluded_objects()
	_apply_capsule_dimensions(false)
	_set_state_internal(State.NORMAL)
	set_camera_third_person(false)


## Interaction, Utility Belt, Reload, Combat & Ping Dispatch

func _is_hiding_cover_target(node: Node) -> bool:
	if node == null:
		return false
	return (
		node.is_in_group("hiding_spot")
		or node.is_in_group("corpse_cover")
		or node.is_in_group("corpse_hide_zone")
	)


func try_interact() -> bool:
	if state == State.CUFFED_JAILED or is_sleep_gassed:
		return false

	if is_hidden_in_spot:
		exit_hiding_spot()
		return true

	if state == State.DRIVING_CAR and current_vehicle != null and is_instance_valid(current_vehicle):
		if current_vehicle.has_method("exit_car"):
			current_vehicle.call("exit_car")
			return true

	if state == State.CARRYING_HEAVY:
		# Fix P0.5 + Wave Q1: Allow [E] while CARRYING_HEAVY to stash corpses into Bushes/Closets,
		# press TeamVan Early Retreat / VanCommandDesk, or pull SellZoneLever3D!
		var carry_target: Node = _get_raycast_interact_target()
		if carry_target != null:
			if (
				_is_hiding_cover_target(carry_target)
				or carry_target is TeamVan3D
				or carry_target is SellZoneLever3D
				or carry_target.is_in_group("van_command_desk")
				or carry_target.is_in_group("hideout_terminal")
				or carry_target.is_in_group("early_retreat_button")
			):
				if carry_target.has_method("interact"):
					return _call_target_interact_safe(carry_target)
		# Also check nearby hiding spots within 2.2m if carrying an NPC body
		if carried_heavy_node != null and carried_heavy_node.is_in_group("npc") and is_inside_tree() and get_tree() != null:
			for hs in get_tree().get_nodes_in_group("hiding_spot"):
				if hs is Node3D and (hs as Node3D).global_position.distance_to(global_position) <= 2.3 and hs.has_method("interact"):
					if ModelLoaderHelper.call_target_bool_safe(hs, "interact", self):
						return true
		return false

	if state == State.DOWNED_CRAWLING:
		var downed_target: Node = _get_raycast_interact_target()
		if downed_target != null and (downed_target is TeamVan3D or downed_target.is_in_group("team_van") or downed_target.is_in_group("early_retreat_button")):
			if downed_target.has_method("interact"):
				return ModelLoaderHelper.call_target_bool_safe(downed_target, "interact", self)
		return try_use_medkit_self()

	var target: Node = _get_raycast_interact_target()
	if target == null:
		if state in [State.NORMAL, State.CARRYING_LIGHT] and is_inside_tree() and get_tree() != null:
			var best_hs: Node3D = _find_nearby_hiding_spot(1.85)
			if best_hs != null and best_hs.has_method("interact"):
				return ModelLoaderHelper.call_target_bool_safe(best_hs, "interact", self)
		return false

	if target is PlayerController3D and target != self:
		var ally: PlayerController3D = target as PlayerController3D
		if ally.is_downed_crawling():
			if try_revive_ally_with_medkit(ally):
				return true
			return try_start_heavy_carry(ally)

	if target.is_in_group("npc") and target is Node3D:
		if target.has_method("can_be_carried") and bool(target.call("can_be_carried")):
			return try_start_heavy_carry(target as Node3D)

	if target is BreakableDoor3D and has_spare_key_for_door(target):
		if try_unlock_door_with_spare_key(target as BreakableDoor3D):
			return true

	if target.has_method("interact"):
		return _call_target_interact_safe(target)
	return false


func _call_target_interact_safe(target: Node) -> bool:
	return ModelLoaderHelper.call_target_bool_safe(target, "interact", self)


func try_use_utility() -> bool:
	if state not in [State.NORMAL, State.CARRYING_LIGHT] or is_sleep_gassed:
		return false
	if state == State.NORMAL and is_crouching:
		var pp_npc: Node = _find_pickpocket_candidate_npc()
		if pp_npc != null:
			return try_start_pickpocket(pp_npc)
	var target: Node = _get_raycast_interact_target()
	if target != null and target.has_method("use_utility"):
		return ModelLoaderHelper.call_target_bool_safe(target, "use_utility", self)
	# If _get_raycast_interact_target pierced an open SearchableContainer3D to target a WorldItem3D inside,
	# allow [F] (use_utility) to still close the enclosing open container cleanly!
	var raw_col: Node = _get_raw_raycast_collider_node()
	if raw_col != null and raw_col != target and raw_col.has_method("use_utility"):
		return ModelLoaderHelper.call_target_bool_safe(raw_col, "use_utility", self)
	if target is WorldItem3D and target.get_parent() != null and target.get_parent().get_parent() != null:
		var parent_cont: Node = target.get_parent().get_parent()
		if not (target as WorldItem3D).detached_from_container and parent_cont.has_method("use_utility"):
			return ModelLoaderHelper.call_target_bool_safe(parent_cont, "use_utility", self)
	# Wave C2: [F] while holding light stolen loot packs into 4-slot TacticalDuffle!
	if state == State.CARRYING_LIGHT and has_tactical_duffle():
		return pack_carried_into_duffle()
	if state == State.NORMAL:
		var eq_id: String = get_equipped_item_id()
		if ModelLoaderHelper.is_duffle_bag_item(eq_id):
			return unpack_one_from_duffle() != null
		if eq_id == "sleep_meat":
			return try_throw_sleep_meat() != null
		if eq_id == "decoy_lure" and not is_hidden_in_spot:
			return try_throw_decoy_lure() != null
		if eq_id == "spike_strip" and not is_hidden_in_spot:
			return try_deploy_spike_strip() != null
	if target == null and not is_hidden_in_spot and is_inside_tree() and get_tree() != null:
		var best_hs: Node3D = _find_nearby_hiding_spot(1.85)
		if best_hs != null and best_hs.has_method("interact"):
			return ModelLoaderHelper.call_target_bool_safe(best_hs, "interact", self)
	return false


func try_reload() -> bool:
	if not can_use_weapons() or weapon_system == null:
		return false
	var eq_id: String = get_equipped_item_id()
	if weapon_system.try_reload_weapon(eq_id):
		_reload_ads_lockout_timer = 0.48
		_ads_manual_override = false
		is_ads = false
		_ads_blend = 0.0
		return true
	if _is_live_input_interaction and not eq_id.is_empty() and eq_id != "fists":
		return play_viewmodel_inspect_flourish()
	return false


func play_viewmodel_inspect_flourish() -> bool:
	if fp_hands_root == null or not is_inside_tree() or state != State.NORMAL or is_hidden_in_spot:
		return false
	var eq_id: String = get_equipped_item_id()
	if eq_id.is_empty() or eq_id == "fists":
		return false
	if _vm_tween != null and _vm_tween.is_valid():
		_vm_tween.kill()
		_sync_fp_left_hand_visibility()
	_vm_animating = true
	var base_rest: Vector3 = FP_HANDS_LIGHT_CRADLE_POS if _equipped_is_light_loot else FP_HANDS_REST_POS
	_vm_tween = create_tween()
	_vm_tween.tween_property(fp_hands_root, "position", base_rest + Vector3(-0.045, 0.036, -0.032), 0.19).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3(deg_to_rad(10.5), deg_to_rad(21.0), deg_to_rad(15.0)), 0.19).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_vm_tween.tween_property(fp_hands_root, "rotation", Vector3(deg_to_rad(6.0), deg_to_rad(-11.0), deg_to_rad(-7.5)), 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_vm_tween.tween_property(fp_hands_root, "position", base_rest, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_vm_tween.parallel().tween_property(fp_hands_root, "rotation", Vector3.ZERO, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_vm_tween.finished.connect(func() -> void: _vm_animating = false)
	ModelLoaderHelper.play_sfx_ui(self, "pocket_stash", -9.5)
	return true


func try_ping_mark() -> Node:
	if state in [State.CUFFED_JAILED, State.DRIVING_CAR] or weapon_system == null:
		return null
	return weapon_system.ping_from_ray(_get_aim_origin(), _get_aim_direction(), 75.0, 5.0)


func consume_combat_stamina(cost: float) -> bool:
	if cost <= 0.0:
		return true
	if stamina < cost:
		return false
	stamina = maxf(0.0, stamina - cost)
	current_stamina = stamina
	_stamina_regen_delay_timer = maxf(_stamina_regen_delay_timer, 0.58)
	if stamina <= 0.55:
		_sprint_exhausted_lock = true
		_stamina_regen_delay_timer = STAMINA_REGEN_DELAY_EXHAUSTED
	return true


func _is_equipped_melee_combat_weapon() -> bool:
	if _equipped_is_light_loot:
		return false
	var eq_id: String = get_equipped_item_id()
	if eq_id in ["hacker_deck", "medkit", "decoy_lure", "sleep_meat", "spike_strip", "blowtorch", "recon_drone", "signal_cloner", "signal_hijacker", "micro_camera"]:
		return false
	if ModelLoaderHelper.is_duffle_bag_item(eq_id):
		return false
	if weapon_system != null:
		return weapon_system.is_melee_weapon_id(eq_id)
	return eq_id.is_empty() or eq_id == "fists"


func _is_equipped_ranged_firearm() -> bool:
	var eq_id: String = get_equipped_item_id()
	if eq_id.is_empty() or weapon_system == null or not weapon_system.is_known_weapon(eq_id):
		return false
	return bool(weapon_system.get_weapon_stats(eq_id).get("is_ranged", false))


func has_stamina_for_heavy_swing() -> bool:
	return stamina >= HEAVY_SWING_STAMINA_COST - 0.01


func _cancel_melee_charge_only() -> void:
	_melee_charging = false
	_melee_charge_manual_test = false
	_melee_charge_ready_ticked = false
	_melee_low_stamina_notified = false
	_melee_charge_timer = 0.0
	_melee_charge_weapon_id = ""


func _reset_combat_charge_and_ads_on_switch() -> void:
	_cancel_melee_charge_only()
	_melee_combo_index = 0
	_melee_combo_active_step = 0
	_melee_combo_window = 0.0
	_melee_lunge_timer = 0.0
	_melee_lunge_vel = Vector3.ZERO
	_melee_lunge_target = null
	_melee_lunge_pending_sweep = false
	_hitstop_visual_timer = 0.0
	if _vm_tween != null and _vm_tween.is_valid():
		_vm_tween.kill()
	_vm_animating = false
	_sync_fp_left_hand_visibility()
	_ads_manual_override = false
	is_ads = false
	_ads_blend = 0.0
	_reload_ads_lockout_timer = 0.0
	_sync_ads_forearm_cuff_visibility()


func get_heavy_charge_ratio() -> float:
	if not _melee_charging:
		return 0.0
	if get_equipped_item_id() != _melee_charge_weapon_id:
		return 0.0
	var raw_r: float = clampf(_melee_charge_timer / HEAVY_CHARGE_DURATION, 0.0, 1.0)
	if not has_stamina_for_heavy_swing():
		return minf(raw_r, 0.45)
	return raw_r


func start_heavy_melee_charge() -> bool:
	if not can_use_weapons() or not _is_equipped_melee_combat_weapon() or weapon_system == null:
		return false
	if weapon_system.cooldown_timer > 0.0:
		return false
	_melee_charging = true
	_melee_charge_manual_test = true
	_melee_charge_ready_ticked = false
	_melee_low_stamina_notified = false
	_melee_charge_timer = 0.0
	_melee_charge_weapon_id = get_equipped_item_id()
	return true


func step_heavy_melee_charge(dt: float) -> float:
	if not _melee_charging:
		return 0.0
	if get_equipped_item_id() != _melee_charge_weapon_id:
		_cancel_melee_charge_only()
		return 0.0
	_melee_charge_timer = minf(_melee_charge_timer + maxf(dt, 0.0), HEAVY_MAX_HOLD_DURATION)
	if _melee_charge_timer >= HEAVY_CHARGE_DURATION:
		if has_stamina_for_heavy_swing():
			if not _melee_charge_ready_ticked:
				_melee_charge_ready_ticked = true
				ModelLoaderHelper.play_sfx_ui(self, "pocket_stash", -10.5)
		elif not _melee_low_stamina_notified:
			_melee_low_stamina_notified = true
			notify_message("Không đủ thể lực để Đòn Nặng (Cần %d Stamina)!" % int(HEAVY_SWING_STAMINA_COST))
	return get_heavy_charge_ratio()


func release_heavy_melee_charge() -> bool:
	return _release_melee_charge_attack()


func _begin_melee_charge_input() -> void:
	if weapon_system == null or weapon_system.cooldown_timer > 0.0 or _melee_charging:
		return
	_melee_charging = true
	_melee_charge_manual_test = false
	_melee_charge_ready_ticked = false
	_melee_low_stamina_notified = false
	_melee_charge_timer = 0.0
	_melee_charge_weapon_id = get_equipped_item_id()
	if _vm_tween != null and _vm_tween.is_valid():
		_vm_tween.kill()
		_sync_fp_left_hand_visibility()
	_vm_animating = false


func _release_melee_charge_attack() -> bool:
	if not _melee_charging:
		return false
	var swapped_mid_charge: bool = (get_equipped_item_id() != _melee_charge_weapon_id)
	var held_sec: float = _melee_charge_timer
	_cancel_melee_charge_only()
	if swapped_mid_charge:
		return false
	var want_heavy: bool = held_sec >= HEAVY_CHARGE_DURATION and has_stamina_for_heavy_swing()
	return _execute_melee_swing_internal(want_heavy)


func set_ads_active(enable: bool) -> void:
	_ads_manual_override = enable
	if enable and _reload_ads_lockout_timer <= 0.0 and can_use_weapons() and _is_equipped_ranged_firearm():
		_sprint_toggle_latched = false
		is_sprinting = false
		is_ads = true
		if _ads_blend < 0.01:
			_ads_blend = 0.02
	else:
		if not enable:
			_ads_manual_override = false
		is_ads = false


func _step_combat_charge_combo_and_ads(delta: float, ui_blocking_now: bool) -> void:
	if _reload_ads_lockout_timer > 0.0:
		_reload_ads_lockout_timer = maxf(0.0, _reload_ads_lockout_timer - delta)
	if _melee_combo_window > 0.0:
		_melee_combo_window = maxf(0.0, _melee_combo_window - delta)
		if _melee_combo_window <= 0.0:
			_melee_combo_index = 0
			_melee_combo_active_step = 0

	if _melee_charging:
		if (
			ui_blocking_now
			or not can_use_weapons()
			or not _is_equipped_melee_combat_weapon()
			or get_equipped_item_id() != _melee_charge_weapon_id
		):
			_cancel_melee_charge_only()
		elif not _melee_charge_manual_test and not Input.is_action_pressed("primary_attack"):
			_is_live_input_interaction = true
			_release_melee_charge_attack()
			_is_live_input_interaction = false
		else:
			step_heavy_melee_charge(delta)
			if not _melee_charge_manual_test and _melee_charge_timer >= HEAVY_MAX_HOLD_DURATION:
				_is_live_input_interaction = true
				_release_melee_charge_attack()
				_is_live_input_interaction = false

	if ui_blocking_now or not can_use_weapons() or not _is_equipped_ranged_firearm() or _reload_ads_lockout_timer > 0.0:
		if ui_blocking_now or not _is_equipped_ranged_firearm() or _reload_ads_lockout_timer > 0.0:
			_ads_manual_override = false
		is_ads = false
	else:
		var rmb_held: bool = (
			Input.is_action_pressed("aim_secondary")
			or (InputMap.has_action("secondary_attack") and Input.is_action_pressed("secondary_attack"))
		)
		var wants_ads: bool = _ads_manual_override or rmb_held
		if wants_ads and is_sprinting:
			_sprint_toggle_latched = false
			is_sprinting = false
		is_ads = wants_ads
	var target_ads: float = 1.0 if is_ads else 0.0
	_ads_blend = lerpf(_ads_blend, target_ads, 1.0 - exp(-14.5 * clampf(delta, 0.0, 0.1)))
	if absf(_ads_blend - target_ads) < 0.003:
		_ads_blend = target_ads

	_reticle_probe_timer -= delta
	if _reticle_probe_timer <= 0.0:
		_reticle_probe_timer = 0.033
		_refresh_combat_reticle_probe()


func _refresh_combat_reticle_probe() -> void:
	_reticle_probe_frame = Engine.get_physics_frames()
	var eq_id: String = get_equipped_item_id()
	var aim_orig: Vector3 = _get_aim_origin()
	var aim_dir: Vector3 = _get_aim_direction()
	_reticle_probe_weapon_cache = eq_id
	_reticle_probe_origin_cache = aim_orig
	_reticle_probe_dir_cache = aim_dir
	if weapon_system == null or not can_use_weapons() or not _is_equipped_melee_combat_weapon():
		_cached_reticle_probe = {
			"in_melee_range": false,
			"target_is_head": false,
			"target_is_backstab": false,
			"target_brain": null,
			"target_distance": INF,
			"target_angle_deg": 180.0,
		}
		return
	_cached_reticle_probe = weapon_system.probe_melee_reticle_target(
		eq_id,
		aim_orig,
		aim_dir
	)


func get_combat_reticle_state() -> Dictionary:
	var eq_id: String = get_equipped_item_id()
	var aim_orig: Vector3 = _get_aim_origin()
	var aim_dir: Vector3 = _get_aim_direction()
	if (
		Engine.get_physics_frames() != _reticle_probe_frame
		or _cached_reticle_probe.is_empty()
		or eq_id != _reticle_probe_weapon_cache
		or aim_orig.distance_squared_to(_reticle_probe_origin_cache) > 0.0001
		or aim_dir.distance_squared_to(_reticle_probe_dir_cache) > 0.0001
	):
		_refresh_combat_reticle_probe()
	var melee_eq: bool = can_use_weapons() and _is_equipped_melee_combat_weapon()
	var ranged_eq: bool = can_use_weapons() and _is_equipped_ranged_firearm()
	var charge_r: float = get_heavy_charge_ratio()
	var shove_cd_rem: float = weapon_system.shove_cooldown_timer if weapon_system != null else 0.0
	var shove_cd_max: float = WeaponSystem.SHOVE_COOLDOWN_SEC
	var shove_cd_ratio: float = clampf(shove_cd_rem / maxf(shove_cd_max, 0.01), 0.0, 1.0)
	return {
		"in_melee_range": melee_eq and bool(_cached_reticle_probe.get("in_melee_range", false)),
		"target_is_head": melee_eq and bool(_cached_reticle_probe.get("target_is_head", false)),
		"target_is_backstab": melee_eq and bool(_cached_reticle_probe.get("target_is_backstab", false)),
		"heavy_charge_ratio": charge_r,
		"is_heavy_ready": has_stamina_for_heavy_swing() and charge_r >= 0.999,
		"shove_cooldown_ratio": shove_cd_ratio,
		"shove_ready_ratio": 1.0 - shove_cd_ratio,
		"shove_cooldown_remaining": shove_cd_rem,
		"combo_step": _melee_combo_active_step if _melee_combo_window > 0.0 else 0,
		"is_ads": is_ads,
		"ads_blend": _ads_blend,
		"is_melee_equipped": melee_eq,
		"is_ranged_equipped": ranged_eq,
		"weapon_id": eq_id if not eq_id.is_empty() else "fists",
	}


## Season 5: Jolt-Collided Close-Range Melee Lunge (~0.65m standing / ~0.45m silent crouch within 1.05..3.05m & <= 24 deg, 0 wall clipping!)
func try_trigger_melee_lunge(is_heavy: bool = false) -> float:
	if not is_inside_tree() or get_tree() == null or weapon_system == null:
		return 0.0
	if state != State.NORMAL or is_hidden_in_spot or is_sleep_gassed or _is_ui_blocking_gameplay_input():
		return 0.0

	var aim_orig: Vector3 = _get_aim_origin()
	var aim_dir: Vector3 = _get_aim_direction()
	var flat_aim := Vector3(aim_dir.x, 0.0, aim_dir.z)
	if flat_aim.length_squared() < 0.0004:
		return 0.0
	flat_aim = flat_aim.normalized()

	var max_ang_rad: float = deg_to_rad(MELEE_LUNGE_MAX_DEG)
	var best_tgt: Node3D = null
	var best_flat_dist: float = INF
	var best_dir := Vector3.ZERO
	var low_clear_y: float = 0.36 if is_crouching else 0.52

	for grp_nm: String in ["npc", "guard_dog"]:
		for n: Node in get_tree().get_nodes_in_group(grp_nm):
			if not (n is Node3D) or not is_instance_valid(n) or n == self or weapon_system._is_npc_brain_incapacitated(n):
				continue
			var n3d: Node3D = n as Node3D
			if not n3d.is_inside_tree():
				continue
			var delta_xz := Vector3(n3d.global_position.x - global_position.x, 0.0, n3d.global_position.z - global_position.z)
			var flat_d: float = delta_xz.length()
			if flat_d < MELEE_LUNGE_MIN_DIST or flat_d > MELEE_LUNGE_MAX_DIST:
				continue
			if absf(n3d.global_position.y - global_position.y) > 1.35:
				continue
			var dir_xz: Vector3 = delta_xz / flat_d
			if flat_aim.angle_to(dir_xz) > max_ang_rad:
				continue
			var los_pt: Vector3 = weapon_system._get_actor_torso_los_point(n3d)
			if not weapon_system.has_unobstructed_combat_los(aim_orig, los_pt, n3d):
				continue
			# Also verify low knee/waist clearance so low tables/fences block lunging through furniture!
			if not weapon_system.has_unobstructed_combat_los(global_position + Vector3(0.0, low_clear_y, 0.0), n3d.global_position + Vector3(0.0, low_clear_y, 0.0), n3d):
				continue
			if flat_d < best_flat_dist:
				best_flat_dist = flat_d
				best_tgt = n3d
				best_dir = dir_xz

	if best_tgt == null:
		return 0.0

	var max_safe_close: float = maxf(0.0, best_flat_dist - MELEE_LUNGE_MIN_DIST)
	var base_lunge_dist: float = MELEE_CROUCH_LUNGE_TOTAL_DIST if is_crouching else MELEE_LUNGE_TOTAL_DIST
	var target_lunge: float = base_lunge_dist * (1.16 if is_heavy else 1.0)
	if best_flat_dist < 2.10:
		target_lunge *= clampf((best_flat_dist - MELEE_LUNGE_MIN_DIST) / 1.05, 0.30, 0.85)
	var total_lunge_m: float = minf(target_lunge, max_safe_close)
	if total_lunge_m <= 0.04:
		return 0.0

	# Immediate Jolt-collided pre-strike micro-step closes ~48% of gap right before melee sweep fires,
	# while remaining momentum glides smoothly across MELEE_LUNGE_DURATION via move_and_slide() with an active follow-up sweep window!
	var pre_step_m: float = minf(total_lunge_m * 0.48, 0.32)
	var pre_pos: Vector3 = global_position
	move_and_collide(best_dir * pre_step_m, false, 0.002)
	var actual_pre: float = Vector2(global_position.x - pre_pos.x, global_position.z - pre_pos.z).length()

	var rem_m: float = maxf(0.0, total_lunge_m - actual_pre)
	if rem_m > 0.02 and actual_pre >= pre_step_m * 0.35:
		_melee_lunge_target = best_tgt
		_melee_lunge_timer = MELEE_LUNGE_DURATION
		_melee_lunge_vel = best_dir * (rem_m / MELEE_LUNGE_DURATION)
	return actual_pre + rem_m


func _execute_melee_swing_internal(want_heavy: bool = false) -> bool:
	if not can_use_weapons() or weapon_system == null:
		return false
	if weapon_system.cooldown_timer > 0.0:
		return false
	var eq_id: String = get_equipped_item_id()
	var use_heavy: bool = false
	if want_heavy and consume_combat_stamina(HEAVY_SWING_STAMINA_COST):
		use_heavy = true

	var step_now: int = _melee_combo_index
	_melee_combo_active_step = (step_now % 3) + 1
	_melee_combo_index = (step_now + 1) % 3
	_melee_combo_window = MELEE_COMBO_RESET_SEC

	var lunged_m: float = try_trigger_melee_lunge(use_heavy)
	var res: Dictionary = weapon_system.execute_primary_action(
		eq_id,
		_get_aim_origin(),
		_get_aim_direction(),
		use_heavy,
		step_now
	)
	var hits_now: Array = res.get("hits", []) as Array
	if lunged_m > 0.05 and _melee_lunge_timer > 0.0 and hits_now.is_empty():
		_melee_lunge_pending_sweep = true
		_melee_lunge_sweep_weapon = eq_id
		_melee_lunge_sweep_heavy = use_heavy
		_melee_lunge_sweep_combo = step_now
	else:
		_melee_lunge_pending_sweep = false
	_refresh_combat_reticle_probe()
	return bool(res.get("ok", false))


func try_primary_action(force_heavy: bool = false) -> bool:
	if state == State.DOWNED_CRAWLING:
		if get_equipped_item_id() == "medkit":
			return try_use_medkit_self()
		return false
	if state == State.CARRYING_LIGHT:
		notify_message("Đang cầm vật nhẹ — Nhấn [B] cất vào túi hoặc [G] ném ra để dùng vũ khí!")
		return false
	# Allow tossing sleep_meat even while crouched inside a YardBush when a GuardDog3D growls nearby!
	if state == State.NORMAL and not is_sleep_gassed and get_equipped_item_id() == "sleep_meat" and weapon_system != null:
		var bait_res: Dictionary = weapon_system.execute_primary_action("sleep_meat", _get_aim_origin(), _get_aim_direction())
		return bool(bait_res.get("ok", false))
	if not can_use_weapons() or weapon_system == null:
		return false
	if _is_equipped_melee_combat_weapon():
		return _execute_melee_swing_internal(force_heavy)
	var res: Dictionary = weapon_system.execute_primary_action(get_equipped_item_id(), _get_aim_origin(), _get_aim_direction())
	return bool(res.get("ok", false))


func try_secondary_action() -> bool:
	if _melee_charging:
		_cancel_melee_charge_only()
	if not can_use_weapons() or weapon_system == null:
		return false
	return weapon_system.execute_secondary_action(get_equipped_item_id(), _get_aim_origin(), _get_aim_direction())


func _handle_continuous_auto_fire() -> void:
	if not can_use_weapons() or weapon_system == null or _is_ui_blocking_gameplay_input():
		return
	var eq: String = get_equipped_item_id()
	if weapon_system.is_weapon_automatic(eq) and Input.is_action_pressed("primary_attack"):
		_is_live_input_interaction = true
		weapon_system.execute_primary_action(eq, _get_aim_origin(), _get_aim_direction())
		_is_live_input_interaction = false
	elif eq == "blowtorch" and (Input.is_action_pressed("primary_attack") or Input.is_action_pressed("interact")):
		_is_live_input_interaction = true
		weapon_system.execute_primary_action("blowtorch", _get_aim_origin(), _get_aim_direction())
		_is_live_input_interaction = false


func get_interaction_prompt() -> String:
	return current_prompt_text


func notify_message(message: String) -> void:
	last_notification_message = message
	notification_requested.emit(message)
	if is_inside_tree() and get_tree() != null:
		var hud: Node = get_tree().get_first_node_in_group("hud")
		if hud != null and hud.has_method("show_notification"):
			hud.call("show_notification", message)


## Visual Customization (Mask Tint, Armor_Lv1..3 Nodes, & RightHand Grip Viewmodel)

func set_mask_color(color: Color) -> void:
	apply_mask_color(color)


func apply_mask_color(color: Color) -> void:
	mask_color = color
	if visual_root_3p == null:
		return
	var mask_node: Node = visual_root_3p.find_child("MaskMesh", true, false)
	if mask_node is MeshInstance3D:
		var mi: MeshInstance3D = mask_node as MeshInstance3D
		mi.material_override = ModelLoaderHelper.make_flat_material(color, 0.05, 0.86)


func update_armor_visuals(tier: int) -> void:
	armor_tier = clampi(tier, 0, 3)
	if visual_root_3p == null:
		return
	for lv_idx: int in [1, 2, 3]:
		var armor_node: Node = visual_root_3p.find_child("Armor_Lv%d" % lv_idx, true, false)
		if armor_node is Node3D:
			(armor_node as Node3D).visible = (armor_tier == lv_idx)


func _sync_fp_left_hand_visibility() -> void:
	if _fp_left_hand == null and fp_hands_root != null:
		_fp_left_hand = fp_hands_root.find_child("LeftHand", true, false) as Node3D
	if _fp_left_hand == null:
		return
	var eq_id: String = get_equipped_item_id()
	var hide_left: bool = (
		state == State.NORMAL
		and not eq_id.is_empty()
		and eq_id != "fists"
		and not _equipped_is_light_loot
	)
	_fp_left_hand.visible = not hide_left


func _refresh_equipped_viewmodel() -> void:
	if equipped_model_anchor == null:
		return
	var eq_id: String = get_equipped_item_id()
	var is_light_loot: bool = (not eq_id.is_empty()) and ModelLoaderHelper.is_light_carryable_loot(self, eq_id)

	if eq_id == _equipped_viewmodel_id and is_light_loot == _equipped_is_light_loot:
		equipped_model_anchor.visible = (state == State.NORMAL and not _equipped_is_light_loot)
		if light_loot_cradle_anchor != null:
			light_loot_cradle_anchor.visible = (state == State.NORMAL and _equipped_is_light_loot)
		if _tp_weapon_socket != null:
			_tp_weapon_socket.visible = (state == State.NORMAL and not _equipped_is_light_loot and not is_hidden_in_spot and not is_sleep_gassed)
		_sync_fp_left_hand_visibility()
		return

	var prev_vm_id: String = _equipped_viewmodel_id
	_equipped_viewmodel_id = eq_id
	_equipped_is_light_loot = is_light_loot
	if prev_vm_id != "__none__" and prev_vm_id != eq_id and not eq_id.is_empty() and eq_id != "fists":
		_recoil_spring_pos = Vector3(0.010, -0.052, 0.028)
		_recoil_spring_pitch = deg_to_rad(-8.5)

	for child in equipped_model_anchor.get_children():
		child.queue_free()
	if light_loot_cradle_anchor != null:
		for child2 in light_loot_cradle_anchor.get_children():
			child2.queue_free()
	if _tp_weapon_socket != null:
		for child3 in _tp_weapon_socket.get_children():
			child3.queue_free()

	equipped_model_anchor.visible = (state == State.NORMAL and not _equipped_is_light_loot)
	if light_loot_cradle_anchor != null:
		light_loot_cradle_anchor.visible = (state == State.NORMAL and _equipped_is_light_loot)
	if _tp_weapon_socket != null:
		_tp_weapon_socket.visible = (state == State.NORMAL and not _equipped_is_light_loot and not is_hidden_in_spot and not is_sleep_gassed)
	_sync_fp_left_hand_visibility()

	if eq_id.is_empty() or eq_id == "fists":
		return

	var meta: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, eq_id)
	var paths: Array = meta.get("glb_paths", [])
	var inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null(paths)

	if _equipped_is_light_loot and light_loot_cradle_anchor != null:
		if inst == null:
			var fb_mesh := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = meta.get("size", Vector3(0.18, 0.08, 0.14))
			fb_mesh.mesh = bm
			var col: Color = meta.get("color", Color(1.0, 0.80, 0.20))
			fb_mesh.material_override = ModelLoaderHelper.make_flat_material(col, 0.75, 0.28)
			inst = fb_mesh
		inst.name = "CradledLootModel"
		inst.position = Vector3.ZERO
		inst.rotation = Vector3(0.0, deg_to_rad(180.0) if eq_id == "gold_watch" else 0.0, 0.0)
		inst.scale = Vector3(0.95, 0.95, 0.95)
		light_loot_cradle_anchor.add_child(inst)
		return

	if inst != null:
		# Fix P1.2 & R2 Polish: Weapon GLBs have grip centered at (0,0,0) pointing forward -Z;
		# scale decoy_lure down to 0.52x with slight lower-right pocket offset so it never blocks viewport!
		if eq_id == "decoy_lure":
			inst.position = Vector3(0.025, -0.045, -0.02)
			inst.rotation = Vector3(0.0, deg_to_rad(-18.0), 0.0)
			inst.scale = Vector3.ONE * 0.52
		elif eq_id == "sleep_meat":
			inst.position = Vector3(0.02, -0.04, -0.02)
			inst.rotation = Vector3(deg_to_rad(14.0), deg_to_rad(-16.0), 0.0)
			inst.scale = Vector3.ONE * 0.58
		elif eq_id == "spike_strip":
			inst.position = Vector3(0.03, -0.05, -0.04)
			inst.rotation = Vector3(deg_to_rad(8.0), deg_to_rad(74.0), 0.0)
			inst.scale = Vector3.ONE * 0.34
		elif eq_id == "blowtorch":
			inst.position = Vector3(0.02, -0.045, -0.02)
			inst.rotation = Vector3.ZERO
			inst.scale = Vector3.ONE * 0.72
		elif eq_id == "recon_drone":
			inst.position = Vector3(0.02, -0.055, -0.03)
			inst.rotation = Vector3(deg_to_rad(8.0), deg_to_rad(-14.0), 0.0)
			inst.scale = Vector3.ONE * 0.58
		elif eq_id in ["signal_cloner", "signal_hijacker"]:
			inst.position = Vector3(0.015, -0.035, -0.02)
			inst.rotation = Vector3(0.0, deg_to_rad(-8.0), 0.0)
			inst.scale = Vector3.ONE * 0.76
		elif eq_id == "micro_camera":
			inst.position = Vector3(0.02, -0.04, -0.02)
			inst.rotation = Vector3(0.0, deg_to_rad(-12.0), 0.0)
			inst.scale = Vector3.ONE * 0.72
		elif ModelLoaderHelper.is_duffle_bag_item(eq_id):
			inst.position = Vector3(0.015, -0.088, -0.045)
			inst.rotation = Vector3(0.0, deg_to_rad(-16.0), 0.0)
			inst.scale = Vector3.ONE * 0.42
		elif eq_id == "silenced_pistol":
			inst.position = Vector3(0.0, 0.022, -0.028)
			inst.rotation = Vector3.ZERO
			inst.scale = Vector3(0.86, 0.86, 0.86)
		else:
			inst.position = Vector3.ZERO
			inst.rotation = Vector3.ZERO
			inst.scale = Vector3(0.88, 0.88, 0.88)
		equipped_model_anchor.add_child(inst)
		if eq_id == "hacker_deck":
			_clamp_viewmodel_emission_recursive(inst, 0.72)

	if _tp_weapon_socket != null and not _equipped_is_light_loot:
		var inst_3p: Node3D = ModelLoaderHelper.instantiate_glb_or_null(paths)
		if inst_3p == null:
			var fb_3p := MeshInstance3D.new()
			var bm_3p := BoxMesh.new()
			bm_3p.size = meta.get("size", Vector3(0.08, 0.12, 0.36))
			fb_3p.mesh = bm_3p
			var col_3p: Color = meta.get("color", Color(0.28, 0.32, 0.38))
			fb_3p.material_override = ModelLoaderHelper.make_flat_material(col_3p, 0.55, 0.42)
			inst_3p = fb_3p
		inst_3p.name = "EquippedWeapon3P"
		inst_3p.position = Vector3.ZERO
		inst_3p.rotation = Vector3.ZERO
		var scale_3p: float = 0.86
		if eq_id == "decoy_lure":
			scale_3p = 0.58
		elif eq_id == "sleep_meat":
			scale_3p = 0.64
		elif eq_id == "spike_strip":
			scale_3p = 0.48
		elif eq_id == "blowtorch":
			scale_3p = 0.76
		elif ModelLoaderHelper.is_duffle_bag_item(eq_id):
			scale_3p = 0.60
		inst_3p.scale = Vector3.ONE * scale_3p
		_tp_weapon_socket.add_child(inst_3p)


func _clamp_viewmodel_emission_recursive(node: Node, max_energy: float = 0.72) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.material_override is StandardMaterial3D:
			var mo: StandardMaterial3D = mi.material_override as StandardMaterial3D
			if mo.emission_enabled and mo.emission_energy_multiplier > max_energy:
				mo.emission_energy_multiplier = max_energy
		elif mi.mesh != null:
			for s_idx: int in range(mi.mesh.get_surface_count()):
				var active_mat: Material = mi.get_surface_override_material(s_idx)
				if active_mat == null:
					active_mat = mi.mesh.surface_get_material(s_idx)
				if active_mat is StandardMaterial3D:
					var smat: StandardMaterial3D = active_mat as StandardMaterial3D
					if smat.emission_enabled and smat.emission_energy_multiplier > max_energy:
						smat.emission_energy_multiplier = max_energy
	for ch: Node in node.get_children():
		_clamp_viewmodel_emission_recursive(ch, max_energy)


## Internal Helpers & Node Construction

func _set_state_internal(new_state: int) -> void:
	var old_state: int = state
	if new_state != State.NORMAL:
		_reset_combat_charge_and_ads_on_switch()
	state = new_state
	is_jailed = (state == State.CUFFED_JAILED)
	is_carrying_heavy = (state == State.CARRYING_HEAVY)
	is_carrying_light = (state == State.CARRYING_LIGHT)
	_sync_collision_for_state()
	if equipped_model_anchor != null:
		equipped_model_anchor.visible = (state == State.NORMAL and not _equipped_is_light_loot)
	if light_loot_cradle_anchor != null:
		light_loot_cradle_anchor.visible = (state == State.NORMAL and _equipped_is_light_loot)
	_sync_fp_left_hand_visibility()
	if visual_root_3p != null:
		visual_root_3p.rotation.x = deg_to_rad(-78.0) if state == State.DOWNED_CRAWLING else 0.0
	if not can_use_third_person_camera() and is_third_person:
		set_camera_third_person(false)
	else:
		_apply_camera_mode_visuals()
	if old_state != new_state:
		state_changed.emit(old_state, new_state)
	update_throw_arc_preview()


func _sync_collision_for_state() -> void:
	if state == State.DRIVING_CAR or being_carried_by != null or is_hidden_in_spot:
		collision_layer = 0
		collision_mask = 0
	elif state == State.DOWNED_CRAWLING:
		collision_layer = LAYER_PLAYER_BODY | LAYER_CARRYABLE_HEAVY
		collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	else:
		collision_layer = LAYER_PLAYER_BODY
		collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY


func _get_aim_origin() -> Vector3:
	if fp_camera != null and fp_camera.is_inside_tree():
		return fp_camera.global_position
	return global_position + Vector3(0.0, 1.5, 0.0)


func _get_aim_direction() -> Vector3:
	if fp_camera != null and fp_camera.is_inside_tree():
		return -fp_camera.global_transform.basis.z
	return -global_transform.basis.z


func _unwrap_forward_interact_owner(n: Node) -> Node:
	if n != null and (n.has_method("interact") or n.has_method("get_interaction_prompt")):
		return n
	if n != null and n.has_meta("forward_interact_owner"):
		var owner_ref: Variant = n.get_meta("forward_interact_owner")
		if owner_ref is Node and is_instance_valid(owner_ref):
			return owner_ref as Node
	return n


func _is_ray_transparent_non_interactable(raw_col: Object, unwrapped_node: Node) -> bool:
	if unwrapped_node == null or not is_instance_valid(unwrapped_node):
		return false
	if unwrapped_node.is_in_group("physics_clutter"):
		return true
	if raw_col is Area3D:
		if (
			not unwrapped_node.is_in_group("interactable")
			and not unwrapped_node.has_method("interact")
			and not unwrapped_node.has_method("get_interaction_prompt")
			and not unwrapped_node.has_method("use_utility")
			and not unwrapped_node.has_method("get_npc_brain")
		):
			return true
	return false


func _get_raw_raycast_collider_node() -> Node:
	if interaction_ray == null:
		return null
	interaction_ray.force_raycast_update()
	if not interaction_ray.is_colliding():
		return null
	var col: Object = interaction_ray.get_collider()
	if not (col is Node):
		return null
	var n: Node = _unwrap_forward_interact_owner(col as Node)
	if not _is_ray_transparent_non_interactable(col, n):
		return n

	# Wave G3 + Wave Q1: Loop up to 6 passes piercing PhysicsClutterProp3Ds AND passive non-interactable trigger Area3Ds (e.g. TeamVan3D/CargoArea)!
	if not is_inside_tree() or get_world_3d() == null:
		return null
	var aim_orig: Vector3 = _get_aim_origin()
	var aim_dir: Vector3 = _get_aim_direction().normalized()
	if aim_dir.length_squared() < 0.0001:
		return null
	var reach: float = maxf(interaction_ray.target_position.length(), 3.45)
	var excl: Array[RID] = [get_rid()]
	if col is CollisionObject3D:
		excl.append((col as CollisionObject3D).get_rid())
	var mask: int = interaction_ray.collision_mask | LAYER_WORLD_WALL
	for _pass_idx: int in range(6):
		var q := PhysicsRayQueryParameters3D.create(aim_orig, aim_orig + aim_dir * reach, mask)
		q.collide_with_areas = true
		q.collide_with_bodies = true
		q.exclude = excl
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			return null
		var h_col: Variant = hit.get("collider")
		if not (h_col is Node):
			return null
		var h_node: Node = _unwrap_forward_interact_owner(h_col as Node)
		if _is_ray_transparent_non_interactable(h_col as Object, h_node):
			if h_col is CollisionObject3D:
				excl.append((h_col as CollisionObject3D).get_rid())
				continue
			return null
		# Stop if a solid non-interactable wall blocks line-of-sight behind clutter/trigger
		if h_col is CollisionObject3D and (((h_col as CollisionObject3D).collision_layer & interaction_ray.collision_mask) == 0):
			return null
		return h_node
	return null


func _is_open_loot_enclosure(n: Node) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	if n is SearchableContainer3D:
		return (n as SearchableContainer3D).is_open
	if n is MountedSafe3D:
		return (n as MountedSafe3D).is_unlocked
	if n.has_method("find_aimed_contained_item"):
		if ("is_open" in n and bool(n.get("is_open"))) or ("is_unlocked" in n and bool(n.get("is_unlocked"))):
			return true
	return false


func _resolve_open_container_inner_item(container_node: Node) -> WorldItem3D:
	if container_node == null or not is_instance_valid(container_node):
		return null
	if container_node.has_method("is_player_at_rear_vault") and not bool(container_node.call("is_player_at_rear_vault", self)):
		return null
	var aim_origin: Vector3 = _get_aim_origin()
	var aim_dir: Vector3 = _get_aim_direction().normalized()
	if aim_dir.length_squared() < 0.0001:
		aim_dir = Vector3.FORWARD

	# 1. Pass-through physics ray excluding self + the outer container/safe StaticBody3D collider!
	if is_inside_tree() and get_world_3d() != null and interaction_ray != null:
		var excl: Array[RID] = [get_rid()]
		if container_node is CollisionObject3D:
			excl.append((container_node as CollisionObject3D).get_rid())
		var reach: float = maxf(interaction_ray.target_position.length(), 3.45)
		for _pass_c: int in range(6):
			var q := PhysicsRayQueryParameters3D.create(
				aim_origin,
				aim_origin + aim_dir * reach,
				interaction_ray.collision_mask | LAYER_WORLD_WALL
			)
			q.collide_with_areas = true
			q.collide_with_bodies = true
			q.exclude = excl
			var pass_hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
			if pass_hit.is_empty():
				break
			var inner_col: Variant = pass_hit.get("collider")
			if inner_col is Node and _is_ray_transparent_non_interactable(inner_col as Object, _unwrap_forward_interact_owner(inner_col as Node)) and inner_col is CollisionObject3D:
				excl.append((inner_col as CollisionObject3D).get_rid())
				continue
			if inner_col is WorldItem3D:
				var wi_hit: WorldItem3D = inner_col as WorldItem3D
				if not wi_hit.is_sold_or_consumed and not wi_hit.is_being_carried and not wi_hit._pickup_locked:
					return wi_hit
			break

	# 2. Perpendicular ray distance match (<= 0.48m) against unpicked items in get_spawned_items()
	if container_node.has_method("find_aimed_contained_item"):
		var aimed_var: Variant = container_node.call("find_aimed_contained_item", aim_origin, aim_dir)
		if aimed_var is WorldItem3D and is_instance_valid(aimed_var):
			return aimed_var as WorldItem3D

	return null


func _is_table_or_command_desk_surface(n: Node) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	if n is SearchableContainer3D or n is MountedSafe3D or n is TeamVan3D or n.is_in_group("team_van"):
		return false
	if n.is_in_group("van_command_desk") or n.is_in_group("hideout_terminal"):
		return true
	var nm: String = n.name.to_lower()
	return nm.contains("commanddesk") or nm.contains("opsdesk") or nm.contains("wartable") or nm.contains("deliverytable")


func _find_enclosing_team_van(n: Node) -> Node3D:
	var cur: Node = n
	while cur != null:
		if cur is TeamVan3D or cur.is_in_group("team_van"):
			return cur as Node3D
		cur = cur.get_parent()
	return null


func _is_point_inside_open_van_bay_or_ramp(van_node: Node3D, world_pt: Vector3) -> bool:
	if van_node == null or not is_instance_valid(van_node) or not van_node.is_inside_tree():
		return true
	var lp: Vector3 = van_node.to_local(world_pt)
	# Strictly inside the 3.12m inner steel walls (|x| <= 1.56), above ground/deck, and aft of cab bulkhead (z >= -1.66..+5.45)
	return absf(lp.x) <= 1.56 and lp.y >= -0.05 and lp.y <= 3.10 and lp.z >= -1.66 and lp.z <= 5.45


func _has_unobstructed_tabletop_los(from_pt: Vector3, to_pt: Vector3, desk_node: Node, wi: WorldItem3D) -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return true
	var excl: Array[RID] = [get_rid()]
	if wi != null and is_instance_valid(wi):
		excl.append(wi.get_rid())
	if desk_node is CollisionObject3D and not (desk_node is TeamVan3D or desk_node.is_in_group("team_van")):
		excl.append((desk_node as CollisionObject3D).get_rid())
	# Wave Q3 (#336 #2): NEVER exclude TeamVan3D steel walls (LAYER_VEHICLE_BODY = 64) or locked doors (LAYER_DOOR_BREAKABLE = 2)!
	var los_mask: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	for _pass_los: int in range(4):
		var los_q := PhysicsRayQueryParameters3D.create(from_pt, to_pt, los_mask)
		los_q.collide_with_bodies = true
		los_q.collide_with_areas = false
		los_q.exclude = excl
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(los_q)
		if hit.is_empty():
			return true
		var h_col: Variant = hit.get("collider")
		if h_col is Node and (h_col as Node).is_in_group("physics_clutter") and h_col is CollisionObject3D:
			excl.append((h_col as CollisionObject3D).get_rid())
			continue
		return false
	return false


func _resolve_desk_surface_world_item(desk_node: Node) -> WorldItem3D:
	if desk_node == null or not is_instance_valid(desk_node) or not is_inside_tree():
		return null
	if desk_node is TeamVan3D or desk_node.is_in_group("team_van"):
		return null
	var aim_origin: Vector3 = _get_aim_origin()
	var enclosing_van: Node3D = _find_enclosing_team_van(desk_node)
	if enclosing_van != null and not _is_point_inside_open_van_bay_or_ramp(enclosing_van, aim_origin):
		return null
	var aim_dir: Vector3 = _get_aim_direction().normalized()
	if aim_dir.length_squared() < 0.0001:
		return null
	var reach: float = maxf(interaction_ray.target_position.length() if interaction_ray != null else 3.45, 3.45)

	# 1. Direct pass-through ray excluding ONLY the desk node (NEVER TeamVan3D steel hull!)
	if get_world_3d() != null and interaction_ray != null:
		var excl: Array[RID] = [get_rid()]
		if desk_node is CollisionObject3D:
			excl.append((desk_node as CollisionObject3D).get_rid())
		for _pass_d: int in range(6):
			var q := PhysicsRayQueryParameters3D.create(
				aim_origin,
				aim_origin + aim_dir * reach,
				interaction_ray.collision_mask | LAYER_WORLD_WALL
			)
			q.collide_with_areas = true
			q.collide_with_bodies = true
			q.exclude = excl
			var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
			if hit.is_empty():
				break
			var col_v: Variant = hit.get("collider")
			if col_v is Node and _is_ray_transparent_non_interactable(col_v as Object, _unwrap_forward_interact_owner(col_v as Node)) and col_v is CollisionObject3D:
				excl.append((col_v as CollisionObject3D).get_rid())
				continue
			if col_v is WorldItem3D:
				var wi_hit: WorldItem3D = col_v as WorldItem3D
				if not wi_hit.is_sold_or_consumed and not wi_hit.is_being_carried and not wi_hit._pickup_locked:
					if _has_unobstructed_tabletop_los(aim_origin, wi_hit.global_position, desk_node, wi_hit):
						return wi_hit
			break

	# 2. Tight crosshair ray proximity (<= 0.17m) for tabletop / SupplyTray items with strict LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY LOS!
	if get_tree() != null:
		var best_wi: WorldItem3D = null
		var best_perp: float = 0.17
		for node: Node in get_tree().get_nodes_in_group("world_item"):
			if not (node is WorldItem3D) or not is_instance_valid(node) or not (node as Node3D).is_inside_tree():
				continue
			var wi: WorldItem3D = node as WorldItem3D
			if wi.is_sold_or_consumed or wi.is_being_carried or wi._pickup_locked:
				continue
			if not wi.detached_from_container and wi.get_parent() != null and wi.get_parent().get_parent() is SearchableContainer3D:
				continue
			var wpos: Vector3 = wi.global_position
			if enclosing_van != null and not _is_point_inside_open_van_bay_or_ramp(enclosing_van, wpos):
				continue
			var along: float = (wpos - aim_origin).dot(aim_dir)
			if along < 0.15 or along > reach:
				continue
			var perp: float = wpos.distance_to(aim_origin + aim_dir * along)
			if perp <= best_perp and _has_unobstructed_tabletop_los(aim_origin, wpos, desk_node, wi):
				best_perp = perp
				best_wi = wi
		if best_wi != null:
			return best_wi
	return null


func _get_raycast_interact_target() -> Node:
	var n: Node = _get_raw_raycast_collider_node()
	if n == null:
		return null
	if _is_open_loot_enclosure(n):
		var inner_item: WorldItem3D = _resolve_open_container_inner_item(n)
		if inner_item != null:
			return inner_item
	elif _is_table_or_command_desk_surface(n):
		var surface_item: WorldItem3D = _resolve_desk_surface_world_item(n)
		if surface_item != null:
			return surface_item
	if n.has_method("get_npc_brain"):
		var brain: Variant = n.call("get_npc_brain")
		if brain is Node and is_instance_valid(brain):
			return brain as Node
	return n


func _find_nearby_hiding_spot(max_horiz_dist: float = 1.85) -> Node3D:
	if not is_inside_tree() or get_tree() == null:
		return null
	var my_pos: Vector3 = global_position
	var best: Node3D = null
	var best_d: float = max_horiz_dist
	for hs in get_tree().get_nodes_in_group("hiding_spot"):
		if not (hs is Node3D) or not is_instance_valid(hs):
			continue
		var hs3d: Node3D = hs as Node3D
		if not hs3d.is_inside_tree():
			continue
		var hs_pos: Vector3 = hs3d.global_position
		if absf(hs_pos.y - my_pos.y) > 1.8:
			continue
		var d_horiz: float = Vector2(hs_pos.x - my_pos.x, hs_pos.z - my_pos.z).length()
		if d_horiz <= best_d:
			best_d = d_horiz
			best = hs3d
	return best


func _step_throttled_prompt_scan(delta: float) -> void:
	_prompt_scan_timer -= delta
	var cur_light_id: int = carried_light_item.get_instance_id() if (carried_light_item != null and is_instance_valid(carried_light_item)) else 0
	var cur_heavy_id: int = carried_heavy_node.get_instance_id() if (carried_heavy_node != null and is_instance_valid(carried_heavy_node)) else 0
	if (
		_prompt_scan_timer <= 0.0
		or state != _last_prompt_state
		or selected_slot != _last_prompt_slot
		or is_hidden_in_spot != _last_prompt_hidden
		or cur_light_id != _last_prompt_light_id
		or cur_heavy_id != _last_prompt_heavy_id
	):
		_prompt_scan_timer = 0.05
		_last_prompt_state = state
		_last_prompt_slot = selected_slot
		_last_prompt_hidden = is_hidden_in_spot
		_last_prompt_light_id = cur_light_id
		_last_prompt_heavy_id = cur_heavy_id
		_update_interaction_prompt_scan()


func _set_localized_prompt(raw_text: String) -> void:
	current_prompt_text = ModelLoaderHelper.localize_prompt_key_badges(self, raw_text)


func _update_interaction_prompt_scan() -> void:
	if state == State.CUFFED_JAILED:
		current_prompt_text = "Đang bị giam — Chờ đồng đội giải cứu!"
		return
	if is_sleep_gassed:
		current_prompt_text = "Đang ngất do Khí Mê Điều Hòa — Chờ hồi tỉnh..."
		return
	if is_hidden_in_spot:
		_set_localized_prompt("[E] / [WASD] Chui ra khỏi chỗ nấp")
		return
	if state == State.DRIVING_CAR:
		_set_localized_prompt("[E] Xuống xe  |  [V] Đổi góc nhìn 1st / 3rd (Xoay chuột 360°)")
		return
	if state == State.CARRYING_HEAVY:
		var carry_tgt: Node = _get_raycast_interact_target()
		if carry_tgt != null and (
			_is_hiding_cover_target(carry_tgt)
			or carry_tgt is TeamVan3D
			or carry_tgt is SellZoneLever3D
			or carry_tgt.is_in_group("van_command_desk")
			or carry_tgt.is_in_group("hideout_terminal")
			or carry_tgt.is_in_group("early_retreat_button")
		):
			if carry_tgt.has_method("get_interaction_prompt"):
				_set_localized_prompt(ModelLoaderHelper.call_target_prompt_safe(carry_tgt, self))
				return
		_set_localized_prompt("[G] Thả / Ném vật nặng đang bê")
		return
	if state == State.CARRYING_LIGHT:
		var duffle_suffix: String = ""
		if has_tactical_duffle():
			duffle_suffix = "  |  [F] Cất Túi Duffle (%d/%d)" % [get_duffle_count(), MAX_DUFFLE_CAPACITY]
		var light_tgt: Node = _get_raycast_interact_target()
		if light_tgt != null:
			if light_tgt is WorldItem3D:
				var wi_tgt: WorldItem3D = light_tgt as WorldItem3D
				if wi_tgt.is_heavy_two_handed or wi_tgt.is_light_carryable_loot():
					_set_localized_prompt("[B] Cất vật đang cầm vào túi  |  [G] Ném / Thả" + duffle_suffix)
					return
			if light_tgt.has_method("get_interaction_prompt"):
				_set_localized_prompt(ModelLoaderHelper.call_target_prompt_safe(light_tgt, self))
				return
		_set_localized_prompt("[G] Ném / Thả  |  [B] Cất vào túi" + duffle_suffix)
		return
	if state == State.DOWNED_CRAWLING:
		var dtgt: Node = _get_raycast_interact_target()
		if dtgt != null and dtgt.has_method("get_interaction_prompt") and (dtgt is TeamVan3D or dtgt.is_in_group("team_van")):
			_set_localized_prompt(ModelLoaderHelper.call_target_prompt_safe(dtgt, self))
		else:
			_set_localized_prompt("ĐANG BÒ LẾT — [E] Dùng Medkit tự cứu hoặc bò về Xe Tải!")
		return

	var target: Node = _get_raycast_interact_target()
	if state == State.NORMAL and is_crouching:
		var pp_cand: Node = _find_pickpocket_candidate_npc()
		if pp_cand != null and (target == null or target == pp_cand or target.is_in_group("npc")):
			if pp_cand.has_method("get_pickpocket_prompt"):
				var custom_pp: String = str(pp_cand.call("get_pickpocket_prompt", self)).strip_edges()
				if not custom_pp.is_empty():
					_set_localized_prompt(custom_pp)
					return
			_set_localized_prompt("[F] Móc túi êm (Giữ ngồi cúi <= 1.7m)")
			return
	if target == null:
		var near_hs: Node3D = _find_nearby_hiding_spot(1.85)
		if near_hs != null and near_hs.has_method("get_interaction_prompt"):
			_set_localized_prompt(ModelLoaderHelper.call_target_prompt_safe(near_hs, self))
			return
		current_prompt_text = ""
		return
	if target is BreakableDoor3D and has_spare_key_for_door(target):
		_set_localized_prompt("[E] Mở khóa êm bằng Chìa Khóa Dự Phòng (0 tiếng ồn)")
		return
	if target is PlayerController3D and target != self and (target as PlayerController3D).is_downed_crawling():
		_set_localized_prompt("[E] Cứu đồng đội (Medkit) / Bê đồng đội (Khuân Nặng Cấp 1)")
		return
	if target.has_method("get_interaction_prompt"):
		var base_prompt: String = ModelLoaderHelper.call_target_prompt_safe(target, self)
		if (
			target is WorldItem3D
			and not (target as WorldItem3D).detached_from_container
			and target.get_parent() != null
			and target.get_parent().get_parent() is SearchableContainer3D
		):
			var enc_cont: SearchableContainer3D = target.get_parent().get_parent() as SearchableContainer3D
			if enc_cont.is_open and not base_prompt.contains("[F] Đóng"):
				base_prompt += " | [F] Đóng"
		_set_localized_prompt(base_prompt)
		return
	current_prompt_text = ""


func _check_hotbar_slot_hotkeys(event: InputEvent) -> void:
	var slot_actions: Array[String] = [
		"slot_1", "slot_2", "slot_3", "slot_4", "slot_5",
		"slot_6", "slot_7", "slot_8", "slot_9", "slot_0",
	]
	for i: int in range(slot_actions.size()):
		if InputMap.has_action(slot_actions[i]) and event.is_action_pressed(slot_actions[i]):
			if state == State.CARRYING_LIGHT:
				try_pocket_carried_light_item(i)
			else:
				select_hotbar_slot(i)
			return


func select_hotbar_slot(slot_index: int) -> void:
	_reset_combat_charge_and_ads_on_switch()
	var max_slots: int = maxi(hotbar_items.size(), 1)
	selected_slot = clampi(slot_index, 0, max_slots - 1)
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("set_selected_hotbar_slot"):
		pps.call("set_selected_hotbar_slot", peer_id, selected_slot)
		if not (ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self)):
			selected_slot = int(pps.call("get_selected_hotbar_slot", peer_id))
	ModelLoaderHelper.play_sfx_ui(self, "ui_click", -7.0)
	_refresh_equipped_viewmodel()
	_refresh_combat_reticle_probe()
	update_throw_arc_preview()


func _update_voice_speaker_position() -> void:
	var vrb: Node = ModelLoaderHelper.get_autoload(self, "VoiceRadioBus")
	if vrb != null and vrb.has_method("set_local_speaker_position"):
		vrb.call("set_local_speaker_position", global_position)


func _is_minigame_overlay_active() -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
	if mg != null and mg.has_method("is_minigame_active") and bool(mg.call("is_minigame_active")):
		return true
	return false


func _close_active_minigame_overlay() -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
	if mg == null:
		return
	for fn_name: String in ["cancel_active_minigame", "close_active_minigame", "close_all_minigames"]:
		if mg.has_method(fn_name):
			mg.call(fn_name)
			return


static func _read_node_bool_flag(node: Node, flag_name: String) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if node.has_method(flag_name) and ModelLoaderHelper.get_cached_method_arg_count(node, flag_name) == 0:
		return ModelLoaderHelper.to_bool_safe(node.call(flag_name), false)
	return ModelLoaderHelper.to_bool_safe(node.get(flag_name), false)


func _is_ui_blocking_gameplay_input() -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	if _is_minigame_overlay_active():
		return true
	var ns: Node = get_tree().get_first_node_in_group("night_summary_ui")
	if _read_node_bool_flag(ns, "is_open"):
		return true
	var term: Node = get_tree().get_first_node_in_group("hideout_terminals_ui")
	if _read_node_bool_flag(term, "is_open"):
		return true
	for pause_ui: Node in get_tree().get_nodes_in_group("pause_menu_ui"):
		if pause_ui == null or not is_instance_valid(pause_ui):
			continue
		if _read_node_bool_flag(pause_ui, "is_open"):
			return true
		if _read_node_bool_flag(pause_ui, "is_settings_open"):
			return true
	for s_ui: Node in get_tree().get_nodes_in_group("settings_ui"):
		if s_ui == null or not is_instance_valid(s_ui):
			continue
		if _read_node_bool_flag(s_ui, "is_open"):
			return true
		if not ("is_open" in s_ui):
			if s_ui is CanvasItem and (s_ui as CanvasItem).is_visible_in_tree():
				return true
			if s_ui is CanvasLayer and (s_ui as CanvasLayer).visible:
				return true
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null:
		if _read_node_bool_flag(hud, "_chat_open"):
			return true
		if _read_node_bool_flag(hud, "is_pause_menu_open"):
			return true
	var vp: Viewport = get_viewport()
	if vp != null:
		var focus_ctrl: Control = vp.gui_get_focus_owner()
		if focus_ctrl is LineEdit or focus_ctrl is TextEdit:
			return true
	return false


func _update_ui_focus_and_mouse_capture_guard(ui_blocking_now: bool) -> void:
	if _was_ui_blocking_prev and not ui_blocking_now:
		# A modal/overlay (SettingsUI, PauseMenuUI, HideoutTerminalsUI, MinigameManagerUI) just closed:
		# restore MOUSE_MODE_CAPTURED on live displays so camera/input can never stay frozen!
		_prompt_scan_timer = 0.0
		if (
			DisplayServer.get_name() != "headless"
			and is_inside_tree()
			and get_tree() != null
			and get_tree().get_first_node_in_group("main_menu_ui") == null
			and state != State.CUFFED_JAILED
		):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif ui_blocking_now:
		if not _was_ui_blocking_prev:
			_sprint_toggle_latched = false
			is_sprinting = false
		if DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_was_ui_blocking_prev = ui_blocking_now


func _connect_settings_manager() -> void:
	var sm: Node = ModelLoaderHelper.get_autoload(self, "SettingsManager")
	if sm == null:
		return
	var cb := Callable(self, "_on_settings_manager_changed")
	if sm.has_signal("settings_changed") and not sm.is_connected("settings_changed", cb):
		sm.connect("settings_changed", cb)
	if sm.has_signal("keybind_changed") and not sm.is_connected("keybind_changed", cb):
		sm.connect("keybind_changed", cb)


func _on_settings_manager_changed(_a: Variant = null, _b: Variant = null, _c: Variant = null, _d: Variant = null) -> void:
	sync_from_settings_manager()
	_prompt_scan_timer = 0.0
	if is_inside_tree() and is_local_player_authority():
		if is_piloting_drone():
			current_prompt_text = _format_drone_pilot_prompt()
		else:
			_update_interaction_prompt_scan()


func sync_from_settings_manager() -> void:
	_cfg_mouse_sens_mult = clampf(
		ModelLoaderHelper.to_float_safe(ModelLoaderHelper.read_setting(self, "controls", "mouse_sensitivity", 1.0), 1.0),
		0.1,
		4.0
	)
	_cfg_invert_y = ModelLoaderHelper.to_bool_safe(ModelLoaderHelper.read_setting(self, "controls", "invert_y", false), false)
	var new_toggle_crouch: bool = ModelLoaderHelper.to_bool_safe(
		ModelLoaderHelper.read_setting(self, "controls", "toggle_crouch", false),
		false
	)
	var new_toggle_sprint: bool = ModelLoaderHelper.to_bool_safe(
		ModelLoaderHelper.read_setting(self, "controls", "toggle_sprint", false),
		false
	)
	if not new_toggle_crouch:
		_crouch_toggle_latched = false
	if not new_toggle_sprint:
		_sprint_toggle_latched = false
	_cfg_toggle_crouch = new_toggle_crouch
	_cfg_toggle_sprint = new_toggle_sprint
	var prev_fov: float = _cfg_base_fov
	_cfg_base_fov = clampf(
		ModelLoaderHelper.to_float_safe(ModelLoaderHelper.read_setting(self, "graphics", "base_fov", BASE_FP_FOV), BASE_FP_FOV),
		60.0,
		110.0
	)
	if fp_camera != null and absf(_cfg_base_fov - prev_fov) > 0.01:
		fp_camera.fov = get_target_fp_fov()
	if tp_camera != null and absf(_cfg_base_fov - prev_fov) > 0.01:
		tp_camera.fov = _cfg_base_fov


func _connect_profile_signals() -> void:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null:
		return
	if pps.has_signal("profile_updated"):
		var cb := Callable(self, "_on_profile_updated")
		if not pps.is_connected("profile_updated", cb):
			pps.connect("profile_updated", cb)


func _on_profile_updated(updated_peer_id: int) -> void:
	if updated_peer_id == peer_id:
		refresh_from_profile()


func _ensure_hierarchy() -> void:
	collision_layer = LAYER_PLAYER_BODY
	collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	floor_max_angle = deg_to_rad(48.0)
	floor_snap_length = 0.30
	floor_stop_on_slope = true
	floor_constant_speed = true
	safe_margin = 0.002

	if body_collision == null:
		body_collision = CollisionShape3D.new()
		body_collision.name = "BodyCollision"
		var cap := CapsuleShape3D.new()
		cap.radius = CAPSULE_RADIUS
		cap.height = STANDING_CAPSULE_HEIGHT
		body_collision.shape = cap
		body_collision.position = Vector3(0.0, STANDING_CAPSULE_HEIGHT * 0.5, 0.0)
		add_child(body_collision)
	elif body_collision.shape is CapsuleShape3D:
		# Duplicate shape per instance so crouching one player never mutates another peer's collider!
		body_collision.shape = (body_collision.shape as CapsuleShape3D).duplicate()

	if visual_root_3p == null:
		visual_root_3p = Node3D.new()
		visual_root_3p.name = "VisualRoot3P"
		add_child(visual_root_3p)

	if head_pivot == null:
		head_pivot = Node3D.new()
		head_pivot.name = "HeadPivot"
		head_pivot.position = Vector3(0.0, 1.52, 0.0)
		add_child(head_pivot)

	if fp_camera == null:
		fp_camera = Camera3D.new()
		fp_camera.name = "FPCamera"
		fp_camera.fov = BASE_FP_FOV
		head_pivot.add_child(fp_camera)
	fp_camera.near = 0.035

	if fp_hands_root == null:
		fp_hands_root = Node3D.new()
		fp_hands_root.name = "FPHandsRoot"
		fp_camera.add_child(fp_hands_root)
	fp_hands_root.position = FP_HANDS_REST_POS

	if equipped_model_anchor == null:
		equipped_model_anchor = Node3D.new()
		equipped_model_anchor.name = "EquippedModelAnchor"
		fp_hands_root.add_child(equipped_model_anchor)
	equipped_model_anchor.position = Vector3(0.16, -0.04, 0.0)

	if light_loot_cradle_anchor == null:
		light_loot_cradle_anchor = Node3D.new()
		light_loot_cradle_anchor.name = "LightLootCradleAnchor"
		fp_hands_root.add_child(light_loot_cradle_anchor)
	light_loot_cradle_anchor.position = LIGHT_LOOT_HOTBAR_ANCHOR_POS

	if light_carry_anchor == null:
		light_carry_anchor = Marker3D.new()
		light_carry_anchor.name = "LightCarryAnchor"
		fp_camera.add_child(light_carry_anchor)
	light_carry_anchor.position = LIGHT_CARRY_CAM_LOCAL

	if heavy_carry_anchor == null:
		heavy_carry_anchor = Marker3D.new()
		heavy_carry_anchor.name = "HeavyCarryAnchor"
		fp_camera.add_child(heavy_carry_anchor)
	heavy_carry_anchor.position = Vector3(0.0, -0.48, -0.92)

	if interaction_ray == null:
		interaction_ray = RayCast3D.new()
		interaction_ray.name = "InteractionRay"
		interaction_ray.target_position = Vector3(0.0, 0.0, -3.45)
		interaction_ray.collide_with_areas = true
		interaction_ray.collide_with_bodies = true
		interaction_ray.collision_mask = (
			LAYER_DOOR_BREAKABLE
			| LAYER_PLAYER_BODY
			| LAYER_NPC_HITBOX
			| LAYER_CARRYABLE_HEAVY
			| LAYER_LOOT_LIGHT
			| LAYER_VEHICLE_BODY
			| LAYER_ZONE_TRIGGER
		)
		fp_camera.add_child(interaction_ray)
	interaction_ray.add_exception(self)

	if spring_arm_3p == null:
		spring_arm_3p = SpringArm3D.new()
		spring_arm_3p.name = "SpringArm3P"
		spring_arm_3p.position = Vector3(0.0, 1.55, 0.0)
		spring_arm_3p.spring_length = 3.8
		spring_arm_3p.collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
		add_child(spring_arm_3p)
	else:
		spring_arm_3p.collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY

	if _surface_footstep_player == null:
		_surface_footstep_player = get_node_or_null("FootstepSurfacePlayer3D") as AudioStreamPlayer3D
		if _surface_footstep_player == null:
			_surface_footstep_player = AudioStreamPlayer3D.new()
			_surface_footstep_player.name = "FootstepSurfacePlayer3D"
			_surface_footstep_player.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
			_surface_footstep_player.max_distance = 18.0
			_surface_footstep_player.unit_size = 4.0
			_surface_footstep_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
			add_child(_surface_footstep_player)

	if tp_camera == null:
		tp_camera = Camera3D.new()
		tp_camera.name = "TPCamera"
		tp_camera.fov = 74.0
		spring_arm_3p.add_child(tp_camera)

	if weapon_system == null:
		weapon_system = WeaponSystem.new()
		weapon_system.name = "WeaponSystem"
		weapon_system.owner_player = self
		add_child(weapon_system)
	else:
		weapon_system.owner_player = self

	_ensure_throw_arc_preview_nodes()


func _ensure_throw_arc_preview_nodes() -> void:
	if throw_arc_root == null:
		throw_arc_root = get_node_or_null("ThrowArcRoot") as Node3D
	if throw_arc_root == null:
		throw_arc_root = Node3D.new()
		throw_arc_root.name = "ThrowArcRoot"
		throw_arc_root.top_level = true
		throw_arc_root.visible = false
		add_child(throw_arc_root)

	if _throw_arc_mat == null:
		_throw_arc_mat = StandardMaterial3D.new()
		_throw_arc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_throw_arc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_throw_arc_mat.no_depth_test = false
		_throw_arc_mat.albedo_color = Color(0.56, 0.90, 1.0, 0.56)

	if _throw_arc_beads.is_empty():
		var bead_mesh := SphereMesh.new()
		bead_mesh.radius = 0.026
		bead_mesh.height = 0.052
		bead_mesh.radial_segments = 8
		bead_mesh.rings = 4
		for idx: int in range(12):
			var bead := MeshInstance3D.new()
			bead.name = "ThrowArcBead_%d" % idx
			bead.mesh = bead_mesh
			bead.material_override = _throw_arc_mat
			bead.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			throw_arc_root.add_child(bead)
			_throw_arc_beads.append(bead)

	if _throw_arc_landing_ring == null:
		_throw_arc_landing_ring = MeshInstance3D.new()
		_throw_arc_landing_ring.name = "ThrowArcLandingRing"
		var ring_mesh := CylinderMesh.new()
		ring_mesh.top_radius = 0.16
		ring_mesh.bottom_radius = 0.16
		ring_mesh.height = 0.012
		ring_mesh.radial_segments = 16
		_throw_arc_landing_ring.mesh = ring_mesh
		_throw_arc_landing_ring.material_override = _throw_arc_mat
		_throw_arc_landing_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		throw_arc_root.add_child(_throw_arc_landing_ring)


func _setup_character_models() -> void:
	if visual_root_3p != null and visual_root_3p.get_child_count() == 0:
		var body_glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/characters/burglar_player.glb"
		])
		if body_glb != null:
			body_glb.name = "BurglarModel"
			visual_root_3p.add_child(body_glb)
		else:
			_build_procedural_burglar_fallback(visual_root_3p)

	if fp_hands_root != null and fp_hands_root.get_node_or_null("HandsModel") == null:
		var hands_glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/characters/fp_hands.glb"
		])
		if hands_glb != null:
			hands_glb.name = "HandsModel"
			fp_hands_root.add_child(hands_glb)
		else:
			var fallback_hands := Node3D.new()
			fallback_hands.name = "HandsModel"
			var glove_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.18, 0.20, 0.23), 0.12, 0.82)
			var sleeve_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.11, 0.13, 0.16), 0.06, 0.88)
			var watch_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.16, 0.82, 0.68), 0.45, 0.32)
			for side_idx: int in [-1, 1]:
				var h := MeshInstance3D.new()
				h.name = "LeftHand" if side_idx < 0 else "RightHand"
				var bm := BoxMesh.new()
				bm.size = Vector3(0.095, 0.068, 0.18)
				h.mesh = bm
				h.position = Vector3(float(side_idx) * 0.16, -0.04, 0.0)
				h.material_override = glove_mat
				var forearm := MeshInstance3D.new()
				forearm.name = "ForearmSleeve"
				var fm := BoxMesh.new()
				fm.size = Vector3(0.088, 0.082, 0.26)
				forearm.mesh = fm
				forearm.position = Vector3(float(side_idx) * 0.02, -0.015, 0.20)
				forearm.material_override = sleeve_mat
				h.add_child(forearm)
				if side_idx < 0:
					var watch := MeshInstance3D.new()
					watch.name = "HeistWristWatch"
					var wm := BoxMesh.new()
					wm.size = Vector3(0.096, 0.022, 0.036)
					watch.mesh = wm
					watch.position = Vector3(0.0, 0.036, 0.085)
					watch.material_override = watch_mat
					h.add_child(watch)
				fallback_hands.add_child(h)
			fp_hands_root.add_child(fallback_hands)

	# Ensure articulated forearm sleeves extend cleanly behind both gloved hands so steep recoil/sway never clips wrists
	if fp_hands_root != null:
		var cuff_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.11, 0.13, 0.16), 0.06, 0.88)
		for hand_nm: String in ["LeftHand", "RightHand"]:
			var hand_n: Node3D = fp_hands_root.find_child(hand_nm, true, false) as Node3D
			if hand_n != null and hand_n.get_node_or_null("TacticalForearmCuff") == null and hand_n.find_child("Forearm*", true, false) == null:
				var cuff := MeshInstance3D.new()
				cuff.name = "TacticalForearmCuff"
				var cm := CylinderMesh.new()
				cm.top_radius = 0.044
				cm.bottom_radius = 0.052
				cm.height = 0.24
				cm.radial_segments = 10
				cuff.mesh = cm
				cuff.rotation.x = deg_to_rad(86.0)
				cuff.position = Vector3(0.0, -0.015, 0.19)
				cuff.material_override = cuff_mat
				hand_n.add_child(cuff)

	# Align EquippedModelAnchor 1:1 with RightHand grip transform while keeping it a sibling under FPHandsRoot
	# so RightHand's baked forearm sleeve can hide cleanly via Node3D.visible during Gun RMB ADS (0 renderer_scene_cull errors)!
	if fp_hands_root != null and equipped_model_anchor != null:
		var right_hand: Node = fp_hands_root.find_child("RightHand", true, false)
		if right_hand is Node3D:
			_fp_right_hand = right_hand as Node3D
			_fp_right_forearm_cuff = _fp_right_hand.get_node_or_null("TacticalForearmCuff") as Node3D
			if _fp_right_forearm_cuff == null:
				_fp_right_forearm_cuff = _fp_right_hand.get_node_or_null("ForearmSleeve") as Node3D
			if equipped_model_anchor.get_parent() != fp_hands_root:
				equipped_model_anchor.reparent(fp_hands_root, false)
			var rh_xf := Transform3D.IDENTITY
			var cur_rh: Node = _fp_right_hand
			var g_cnt: int = 0
			while cur_rh != null and cur_rh != fp_hands_root and g_cnt < 8:
				if cur_rh is Node3D:
					rh_xf = (cur_rh as Node3D).transform * rh_xf
				cur_rh = cur_rh.get_parent()
				g_cnt += 1
			equipped_model_anchor.transform = rh_xf
		_fp_left_hand = fp_hands_root.find_child("LeftHand", true, false) as Node3D

	_cache_3p_limb_nodes()


func _cache_3p_limb_nodes() -> void:
	if visual_root_3p == null:
		return
	_tp_left_leg = visual_root_3p.find_child("LeftLeg", true, false) as Node3D
	_tp_right_leg = visual_root_3p.find_child("RightLeg", true, false) as Node3D
	_tp_left_arm = visual_root_3p.find_child("LeftArm", true, false) as Node3D
	_tp_right_arm = visual_root_3p.find_child("RightArm", true, false) as Node3D
	_tp_torso = visual_root_3p.find_child("Torso", true, false) as Node3D
	_tp_head = visual_root_3p.find_child("PillHead", true, false) as Node3D
	if _tp_head == null:
		_tp_head = visual_root_3p.find_child("Head", true, false) as Node3D
	if _tp_torso != null:
		_tp_torso_rest_y = _tp_torso.position.y
	if _tp_head != null:
		_tp_head_rest_y = _tp_head.position.y
	if _tp_right_arm != null:
		_tp_weapon_socket = _tp_right_arm.get_node_or_null("ThirdPersonWeaponSocket") as Node3D
		if _tp_weapon_socket == null:
			_tp_weapon_socket = Node3D.new()
			_tp_weapon_socket.name = "ThirdPersonWeaponSocket"
			_tp_weapon_socket.position = Vector3(0.0, -0.45, -0.04)
			_tp_weapon_socket.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
			_tp_right_arm.add_child(_tp_weapon_socket)


func _update_3p_coop_character_pose(delta: float) -> void:
	if visual_root_3p == null:
		return
	var dt: float = clampf(delta, 0.0, 0.08)
	if dt <= 0.0:
		return

	if _tp_attack_swing_timer > 0.0:
		_tp_attack_swing_timer = maxf(0.0, _tp_attack_swing_timer - dt)

	var cur_pos: Vector3 = global_position if is_inside_tree() else position
	var horiz_spd: float = Vector2(velocity.x, velocity.z).length()
	if not is_local_player_authority() and _tp_prev_world_pos != Vector3.INF and _tp_prev_world_pos.is_finite():
		var delta_pos_spd: float = Vector2(cur_pos.x - _tp_prev_world_pos.x, cur_pos.z - _tp_prev_world_pos.z).length() / maxf(dt, 0.008)
		horiz_spd = maxf(horiz_spd, delta_pos_spd)
	_tp_prev_world_pos = cur_pos

	if horiz_spd > 0.12:
		var freq_scale: float = 2.45 if is_sprinting else (2.05 if is_crouching else 2.20)
		_tp_walk_phase = fmod(_tp_walk_phase + dt * clampf(horiz_spd * freq_scale, 1.8, 17.5), TAU)

	if _tp_weapon_socket != null:
		_tp_weapon_socket.visible = (state == State.NORMAL and not _equipped_is_light_loot and not is_hidden_in_spot and not is_sleep_gassed)

	# 1. Downed Crawling Dynamic Limb Sprawl
	if state == State.DOWNED_CRAWLING:
		visual_root_3p.rotation.x = lerpf(visual_root_3p.rotation.x, deg_to_rad(-78.0), minf(1.0, dt * 10.0))
		visual_root_3p.position.y = lerpf(visual_root_3p.position.y, 0.08, minf(1.0, dt * 10.0))
		var crawl_amt: float = clampf(horiz_spd / DOWNED_CRAWL_SPEED, 0.0, 1.0)
		var cw: float = sin(_tp_walk_phase) * crawl_amt
		if _tp_left_arm != null:
			_tp_left_arm.rotation = Vector3(deg_to_rad(124.0 + 22.0 * cw), 0.0, deg_to_rad(-22.0))
		if _tp_right_arm != null:
			_tp_right_arm.rotation = Vector3(deg_to_rad(124.0 - 22.0 * cw), 0.0, deg_to_rad(22.0))
		if _tp_left_leg != null:
			_tp_left_leg.rotation = Vector3(deg_to_rad(-14.0 - 16.0 * cw), 0.0, deg_to_rad(-18.0))
		if _tp_right_leg != null:
			_tp_right_leg.rotation = Vector3(deg_to_rad(-14.0 + 16.0 * cw), 0.0, deg_to_rad(18.0))
		if _tp_head != null:
			_tp_head.rotation.x = deg_to_rad(38.0)
		return

	# 2. AC Sleep Gas Collapse Slump
	if is_sleep_gassed:
		visual_root_3p.rotation.x = lerpf(visual_root_3p.rotation.x, deg_to_rad(-74.0), minf(1.0, dt * 8.0))
		visual_root_3p.position.y = lerpf(visual_root_3p.position.y, 0.08, minf(1.0, dt * 8.0))
		if _tp_left_arm != null:
			_tp_left_arm.rotation = Vector3(deg_to_rad(26.0), 0.0, deg_to_rad(-28.0))
		if _tp_right_arm != null:
			_tp_right_arm.rotation = Vector3(deg_to_rad(20.0), 0.0, deg_to_rad(28.0))
		if _tp_left_leg != null:
			_tp_left_leg.rotation = Vector3(deg_to_rad(8.0), 0.0, deg_to_rad(-15.0))
		if _tp_right_leg != null:
			_tp_right_leg.rotation = Vector3(deg_to_rad(-6.0), 0.0, deg_to_rad(15.0))
		return

	# 3. Upright / Crouched / Carrying / Armed Locomotion
	var crouch_blend: float = 1.0 if (is_crouching or is_hidden_in_spot) else 0.0
	var root_target_y: float = -0.22 * crouch_blend
	visual_root_3p.rotation.x = lerpf(visual_root_3p.rotation.x, 0.0, minf(1.0, dt * 11.0))
	visual_root_3p.position.y = lerpf(visual_root_3p.position.y, root_target_y, minf(1.0, dt * 12.0))

	var move_ratio: float = clampf(horiz_spd / 4.6, 0.0, 1.30)
	var stride_deg: float = 40.0 if is_sprinting else (22.0 if crouch_blend > 0.5 else 30.0)
	var stride_rad: float = deg_to_rad(stride_deg) * move_ratio
	var wave: float = sin(_tp_walk_phase) if horiz_spd > 0.12 else 0.0

	if _tp_torso != null:
		var torso_lean_deg: float = -15.0 if crouch_blend > 0.5 else (-8.0 if (is_sprinting and horiz_spd > 0.5) else 0.0)
		_tp_torso.rotation.x = lerpf(_tp_torso.rotation.x, deg_to_rad(torso_lean_deg), minf(1.0, dt * 10.0))
		_tp_torso.rotation.y = lerpf(_tp_torso.rotation.y, -wave * 0.06, minf(1.0, dt * 10.0))

	if _tp_head != null:
		var target_head_x: float = clampf(head_pitch * 0.60, deg_to_rad(-40.0), deg_to_rad(40.0))
		_tp_head.rotation.x = lerpf(_tp_head.rotation.x, target_head_x, minf(1.0, dt * 12.0))

	if _tp_left_leg != null and _tp_right_leg != null:
		var crouch_hip_bias: float = deg_to_rad(18.0) * crouch_blend
		_tp_left_leg.rotation.x = lerpf(_tp_left_leg.rotation.x, crouch_hip_bias + wave * stride_rad, minf(1.0, dt * 14.0))
		_tp_right_leg.rotation.x = lerpf(_tp_right_leg.rotation.x, crouch_hip_bias - wave * stride_rad, minf(1.0, dt * 14.0))
		_tp_left_leg.rotation.z = lerpf(_tp_left_leg.rotation.z, 0.0, minf(1.0, dt * 12.0))
		_tp_right_leg.rotation.z = lerpf(_tp_right_leg.rotation.z, 0.0, minf(1.0, dt * 12.0))

	if _tp_left_arm != null and _tp_right_arm != null:
		var eq_id: String = get_equipped_item_id()
		var target_l_arm := Vector3(-wave * stride_rad * 0.75, 0.0, deg_to_rad(-4.0))
		var target_r_arm := Vector3(wave * stride_rad * 0.75, 0.0, deg_to_rad(4.0))

		if state == State.CARRYING_HEAVY:
			target_l_arm = Vector3(deg_to_rad(68.0), deg_to_rad(-16.0), deg_to_rad(10.0))
			target_r_arm = Vector3(deg_to_rad(68.0), deg_to_rad(16.0), deg_to_rad(-10.0))
		elif state == State.CARRYING_LIGHT or _equipped_is_light_loot:
			target_l_arm = Vector3(deg_to_rad(54.0), deg_to_rad(-18.0), deg_to_rad(8.0))
			target_r_arm = Vector3(deg_to_rad(54.0), deg_to_rad(18.0), deg_to_rad(-8.0))
		elif state == State.NORMAL and not eq_id.is_empty() and eq_id != "fists":
			var is_gun: bool = eq_id in ["silenced_pistol", "ak47", "barrett_50cal"]
			var is_two_hand_rifle: bool = eq_id in ["ak47", "barrett_50cal"]
			var swing_boost: float = 0.0
			if _tp_attack_swing_timer > 0.0:
				swing_boost = deg_to_rad(14.0) if _tp_attack_is_ranged else deg_to_rad(-48.0 * sin((_tp_attack_swing_timer / 0.28) * PI))
			if is_gun:
				var aim_rx: float = deg_to_rad(78.0) + clampf(head_pitch * 0.72, deg_to_rad(-38.0), deg_to_rad(38.0)) + swing_boost
				target_r_arm = Vector3(aim_rx, deg_to_rad(6.0), 0.0)
				if is_two_hand_rifle:
					target_l_arm = Vector3(aim_rx - deg_to_rad(6.0), deg_to_rad(-24.0), deg_to_rad(12.0))
			else:
				target_r_arm = Vector3(deg_to_rad(38.0) + swing_boost + wave * stride_rad * 0.22, deg_to_rad(8.0), deg_to_rad(6.0))

		_tp_left_arm.rotation = _tp_left_arm.rotation.lerp(target_l_arm, minf(1.0, dt * 14.0))
		_tp_right_arm.rotation = _tp_right_arm.rotation.lerp(target_r_arm, minf(1.0, dt * 14.0))


## Season 6: Zero-SubViewport Recon Drone Piloting, Crouch Pickpocketing & Spare Key Helpers

func get_selected_hotbar_item_id() -> String:
	return get_equipped_item_id()


func clear_carried_heavy_on_consume() -> void:
	release_carried_heavy_node()


func clear_carried_light_on_consume() -> void:
	if carried_light_item != null:
		_set_carried_light_refs(null)
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("set_carried_item_meta"):
		pps.call("set_carried_item_meta", peer_id, "")
	if state == State.CARRYING_LIGHT:
		_set_state_internal(State.NORMAL)


func get_selected_hotbar_slot_data() -> Dictionary:
	var eq_id: String = get_equipped_item_id()
	if eq_id.is_empty() or eq_id == "fists":
		return {}
	var meta_def: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, eq_id)
	var out: Dictionary = {
		"item_id": eq_id,
		"display_name_vi": str(meta_def.get("display_name_vi", eq_id)),
		"base_value": int(meta_def.get("base_value", 0)),
		"is_stolen_loot": bool(meta_def.get("is_stolen_loot", false)),
		"condition_pct": 100.0,
		"count": 1,
	}
	if _slot_item_metadata.has(selected_slot) and (_slot_item_metadata[selected_slot] is Dictionary):
		var local_m: Dictionary = _slot_item_metadata[selected_slot] as Dictionary
		if str(local_m.get("item_id", eq_id)) == eq_id:
			for k: Variant in local_m.keys():
				out[k] = local_m[k]
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("get_hotbar_slot_meta"):
		var sm: Dictionary = pps.call("get_hotbar_slot_meta", peer_id, selected_slot) as Dictionary
		for k2: Variant in sm.keys():
			out[k2] = sm[k2]
	return out


func consume_selected_hotbar_slot() -> bool:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("remove_hotbar_item_at"):
		var rem: String = str(pps.call("remove_hotbar_item_at", peer_id, selected_slot))
		_slot_item_metadata.erase(selected_slot)
		refresh_from_profile()
		return not rem.is_empty()
	if selected_slot >= 0 and selected_slot < hotbar_items.size() and not hotbar_items[selected_slot].is_empty():
		hotbar_items[selected_slot] = ""
		_slot_item_metadata.erase(selected_slot)
		_refresh_equipped_viewmodel()
		return true
	return false


func consume_hotbar_item_by_id(p_item_id: String) -> bool:
	if p_item_id.is_empty():
		return false
	if get_equipped_item_id() == p_item_id:
		return consume_selected_hotbar_slot()
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("remove_hotbar_item"):
		var ok: bool = bool(pps.call("remove_hotbar_item", peer_id, p_item_id))
		if ok:
			refresh_from_profile()
		return ok
	for i: int in range(hotbar_items.size()):
		if hotbar_items[i] == p_item_id:
			hotbar_items[i] = ""
			_slot_item_metadata.erase(i)
			_refresh_equipped_viewmodel()
			return true
	return false


func try_add_item_id_to_hotbar(p_item_id: String, extra_meta: Dictionary = {}) -> bool:
	if p_item_id.is_empty():
		return false
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("add_hotbar_item"):
		var slot_idx: int = int(pps.call("add_hotbar_item", peer_id, p_item_id, extra_meta))
		if slot_idx >= 0:
			if not extra_meta.is_empty():
				_slot_item_metadata[slot_idx] = extra_meta.duplicate(true)
			refresh_from_profile()
			return true
		return false
	for i: int in range(hotbar_items.size()):
		if hotbar_items[i].is_empty():
			hotbar_items[i] = p_item_id
			if not extra_meta.is_empty():
				_slot_item_metadata[i] = extra_meta.duplicate(true)
			_refresh_equipped_viewmodel()
			return true
	return false


func is_piloting_drone() -> bool:
	if not is_piloting_recon_drone:
		return false
	if active_recon_drone == null or not is_instance_valid(active_recon_drone):
		is_piloting_recon_drone = false
		active_recon_drone = null
		return false
	if "is_active" in active_recon_drone and not bool(active_recon_drone.get("is_active")):
		is_piloting_recon_drone = false
		active_recon_drone = null
		return false
	return true


func get_active_recon_drone() -> Node3D:
	return active_recon_drone if is_piloting_drone() else null


func get_recon_drone_hud_state() -> Dictionary:
	if is_piloting_drone() and active_recon_drone.has_method("get_hud_state"):
		return active_recon_drone.call("get_hud_state") as Dictionary
	return {
		"active": false,
		"battery_ratio": 0.0,
		"battery_sec": 0.0,
		"signal_ratio": 0.0,
		"distance_m": 0.0,
		"max_range_m": 58.0,
		"chirp_ready": false,
		"chirp_cooldown": 0.0,
		"tagged_count": 0,
		"intel_card_text": "",
		"routine_summary": "",
		"spotted_warning": false,
		"launched_from_van": false,
	}


func get_drone_hud_state() -> Dictionary:
	return get_recon_drone_hud_state()


func _format_drone_pilot_prompt() -> String:
	var k_up: String = ModelLoaderHelper.get_action_key_badge(self, "jump", "SPACE").trim_prefix("[").trim_suffix("]")
	var k_dn: String = ModelLoaderHelper.get_action_key_badge(self, "crouch", "CTRL").trim_prefix("[").trim_suffix("]")
	var k_chirp: String = ModelLoaderHelper.get_action_key_badge(self, "reload_weapon", "R")
	var k_exit: String = ModelLoaderHelper.get_action_key_badge(self, "interact", "E")
	return "[WASD/%s/%s] Bay  |  %s Sonic Chirp 14m  |  %s/[ESC] Thu hồi Drone" % [k_up, k_dn, k_chirp, k_exit]


func launch_recon_drone(from_van: bool = false, custom_origin: Vector3 = Vector3.INF, custom_yaw: float = NAN) -> Node3D:
	if is_piloting_drone():
		exit_recon_drone("manual_recall")
		return null
	if _is_ui_blocking_gameplay_input():
		return null
	if state != State.NORMAL or is_sleep_gassed or is_hidden_in_spot:
		return null

	if not from_van:
		var has_drone_gear: bool = (get_equipped_item_id() == "recon_drone") or hotbar_items.has("recon_drone")
		if not has_drone_gear:
			var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
			if pps != null and pps.has_method("has_hotbar_item"):
				has_drone_gear = bool(pps.call("has_hotbar_item", peer_id, "recon_drone"))
		if not has_drone_gear:
			notify_message("Cần mua Drone Trinh Sát ($195) hoặc phóng từ Bệ Drone trên Xe Tải Chỉ Huy!")
			return null

	var spawn_pos: Vector3 = custom_origin
	var start_yaw: float = custom_yaw
	if spawn_pos == Vector3.INF or not spawn_pos.is_finite():
		var aim_orig: Vector3 = _get_aim_origin()
		var aim_dir: Vector3 = _get_aim_direction().normalized()
		if aim_dir.length_squared() < 0.001:
			aim_dir = -global_transform.basis.z if is_inside_tree() else Vector3.FORWARD
		var cl: Dictionary = _clamp_drop_spawn_against_walls(aim_orig, aim_orig + aim_dir * 0.68, 0.26)
		spawn_pos = cl["pos"] as Vector3
	if is_nan(start_yaw):
		start_yaw = global_rotation.y if is_inside_tree() else rotation.y

	var drone_ps: PackedScene = load("res://entities/security/recon_drone_3d.tscn") as PackedScene
	var target_parent: Node = (
		get_tree().current_scene
		if (is_inside_tree() and get_tree() != null and get_tree().current_scene != null)
		else get_parent()
	)
	if drone_ps == null or target_parent == null:
		return null

	var drone: Node3D = drone_ps.instantiate() as Node3D
	drone.name = "ActiveReconDrone_%d_%d" % [peer_id, Time.get_ticks_msec()]
	target_parent.add_child(drone)

	_reset_combat_charge_and_ads_on_switch()
	is_sprinting = false
	velocity.x = 0.0
	velocity.z = 0.0
	active_recon_drone = drone
	is_piloting_recon_drone = true

	if fp_hands_root != null:
		fp_hands_root.visible = false
	if visual_root_3p != null:
		visual_root_3p.visible = true

	if drone.has_method("begin_piloting"):
		drone.call("begin_piloting", self, spawn_pos, start_yaw, from_van, is_local_player_authority())

	current_prompt_text = _format_drone_pilot_prompt()
	recon_drone_state_changed.emit(true, drone)
	return drone


func exit_recon_drone(reason: String = "manual_recall") -> bool:
	if active_recon_drone == null or not is_instance_valid(active_recon_drone):
		is_piloting_recon_drone = false
		active_recon_drone = null
		_apply_camera_mode_visuals()
		return false
	var d_ref: Node3D = active_recon_drone
	if d_ref.has_method("stop_piloting"):
		d_ref.call("stop_piloting", reason)
	else:
		_on_active_recon_drone_stopped(d_ref, reason)
		d_ref.queue_free()
	return true


func _on_active_recon_drone_stopped(_drone_node: Node, reason: String) -> void:
	is_piloting_recon_drone = false
	active_recon_drone = null
	_prompt_scan_timer = 0.0
	_apply_camera_mode_visuals()
	if fp_camera != null and fp_camera.is_inside_tree() and is_local_player_authority() and not is_third_person:
		fp_camera.make_current()
	match reason:
		"operator_damaged", "operator_interrupted", "operator_downed":
			notify_message("Ngắt kết nối Drone khẩn cấp do nhân vật bị tấn công!")
		"battery_depleted":
			notify_message("Drone Trinh Sát hết pin — Đã tự động thu hồi!")
		"out_of_range":
			notify_message("Drone vượt quá tầm sóng 58m — Đã tự động thu hồi!")
		"manual_recall":
			notify_message("Đã thu hồi Drone Trinh Sát!")
	recon_drone_state_changed.emit(false, null)


func _handle_recon_drone_unhandled_input(event: InputEvent) -> bool:
	if not is_piloting_drone():
		return false
	if (
		(InputMap.has_action("ui_cancel") and event.is_action_pressed("ui_cancel"))
		or (InputMap.has_action("pause_menu") and event.is_action_pressed("pause_menu"))
		or (event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and (event as InputEventKey).keycode == KEY_ESCAPE)
		or event.is_action_pressed("interact")
		or (InputMap.has_action("pocket_item") and event.is_action_pressed("pocket_item"))
	):
		exit_recon_drone("manual_recall")
		if get_viewport() != null:
			get_viewport().set_input_as_handled()
		return true

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var rel: Vector2 = (event as InputEventMouseMotion).relative
		var eff_sens: float = MOUSE_SENSITIVITY * clampf(_cfg_mouse_sens_mult, 0.1, 4.0)
		var y_sign: float = -1.0 if _cfg_invert_y else 1.0
		if active_recon_drone.has_method("apply_look_delta"):
			active_recon_drone.call("apply_look_delta", rel.x, rel.y * y_sign, eff_sens)
		return true

	if (
		(InputMap.has_action("reload_weapon") and event.is_action_pressed("reload_weapon"))
		or (InputMap.has_action("reload") and event.is_action_pressed("reload"))
		or event.is_action_pressed("primary_attack")
	):
		if active_recon_drone.has_method("trigger_sonic_chirp"):
			active_recon_drone.call("trigger_sonic_chirp")
		return true

	if event.is_action_pressed("aim_secondary") or event.is_action_pressed("ping_mark"):
		if active_recon_drone.has_method("scan_and_tag_environment"):
			active_recon_drone.call("scan_and_tag_environment")
		return true

	return false


func _step_recon_drone_piloting_physics(delta: float, ui_blocking_now: bool) -> void:
	if is_sleep_gassed or _slow_timer > 0.01 or state != State.NORMAL:
		exit_recon_drone("operator_interrupted")
		return
	velocity.x = 0.0
	velocity.z = 0.0
	if not is_on_floor():
		velocity.y -= _gravity * delta
	else:
		velocity.y = 0.0
	move_and_slide()

	if not is_piloting_drone():
		return

	var wish_2d := Vector2.ZERO
	var vert_axis: float = 0.0
	if not ui_blocking_now:
		wish_2d = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if Input.is_action_pressed("jump"):
			vert_axis += 1.0
		if Input.is_action_pressed("crouch"):
			vert_axis -= 1.0
	if active_recon_drone.has_method("step_flight_input"):
		active_recon_drone.call("step_flight_input", wish_2d, vert_axis, delta)


## Spare Key Silent Door Unlock (0.0s, 0 noise, 0 lockpicks — without touching breakable_door_3d.gd!)

func grant_spare_house_key(p_house_id: String) -> void:
	if p_house_id.is_empty():
		return
	_collected_local_spare_keys[p_house_id] = true
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null:
		if gs.has_method("collect_house_spare_key"):
			gs.call("collect_house_spare_key", p_house_id, peer_id)
		var keys_d: Dictionary = {}
		if gs.has_meta("collected_spare_house_keys"):
			var raw_v: Variant = gs.get_meta("collected_spare_house_keys")
			if raw_v is Dictionary:
				keys_d = (raw_v as Dictionary).duplicate(true)
		keys_d[p_house_id] = true
		gs.set_meta("collected_spare_house_keys", keys_d)


func _session_has_spare_house_key(p_house_id: String) -> bool:
	if p_house_id.is_empty():
		return false
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null:
		if gs.has_method("has_house_spare_key") and bool(gs.call("has_house_spare_key", p_house_id)):
			return true
		if gs.has_meta("collected_spare_house_keys"):
			var raw_v: Variant = gs.get_meta("collected_spare_house_keys")
			if raw_v is Dictionary and bool((raw_v as Dictionary).get(p_house_id, false)):
				return true
	return false


func has_spare_house_key(p_house_id: String) -> bool:
	if p_house_id.is_empty():
		return false
	if bool(_collected_local_spare_keys.get(p_house_id, false)) or bool(_collected_local_spare_keys.get("master_key", false)):
		return true
	if _session_has_spare_house_key(p_house_id) or _session_has_spare_house_key("master_key"):
		return true
	return false


func resolve_spare_key_house_id_for_door(door_node: Node) -> String:
	if door_node == null or not is_instance_valid(door_node):
		return ""
	if door_node.is_in_group("jail_cell_door"):
		return ""
	if door_node.has_meta("spare_key_house_id"):
		var hid_meta: String = str(door_node.get_meta("spare_key_house_id"))
		if has_spare_house_key(hid_meta):
			return hid_meta
	if "house_id" in door_node:
		var hid_prop: String = str(door_node.get("house_id"))
		if has_spare_house_key(hid_prop):
			return hid_prop
	if is_inside_tree() and get_tree() != null:
		for sk_node: Node in get_tree().get_nodes_in_group("spare_key_pickup"):
			if sk_node != null and is_instance_valid(sk_node) and ("house_id" in sk_node):
				var sk_hid: String = str(sk_node.get("house_id"))
				if has_spare_house_key(sk_hid) and sk_node.has_method("is_door_matched") and bool(sk_node.call("is_door_matched", door_node)):
					return sk_hid
	if has_spare_house_key("master_key"):
		return "master_key"
	return ""


func has_spare_key_for_door(door_node: Node) -> bool:
	if not (door_node is BreakableDoor3D):
		return false
	var bd: BreakableDoor3D = door_node as BreakableDoor3D
	if bd.is_broken or not bd.is_locked or bd.is_in_group("jail_cell_door"):
		return false
	return not resolve_spare_key_house_id_for_door(bd).is_empty()


func try_unlock_door_with_spare_key(door: BreakableDoor3D) -> bool:
	if door == null or not is_instance_valid(door) or door.is_broken or not door.is_locked:
		return false
	var matched_hid: String = resolve_spare_key_house_id_for_door(door)
	if matched_hid.is_empty():
		return false

	door.is_locked = false
	door.is_open = true
	door.was_opened_by_intruder = true
	door.intruder_open_checked_by_npc = false
	door.last_lockpick_duration_used = 0.0
	door.last_lockpick_noise_emitted = 0.0
	door._sync_door_state_visuals(true)
	door._broadcast_door_state("spare_key", peer_id, "")
	door.door_unlocked.emit(peer_id, "spare_key")
	door.door_toggled.emit(door.is_open)

	var d_pos: Vector3 = door.global_position if door.is_inside_tree() else global_position
	ModelLoaderHelper.play_sfx_3d(self, "lockpick_tick", d_pos, -4.5, 0.04, false)
	ModelLoaderHelper.play_sfx_3d(self, "door_open", d_pos, -2.5, 0.04, false)
	notify_message("Đã mở khóa êm bằng Chìa Khóa Dự Phòng [%s] (0.0s, 0 tiếng ồn, không tốn kẹp khóa)!" % matched_hid)
	spare_key_door_unlocked.emit(door, matched_hid)
	return true


## Crouch Pickpocketing (<= 1.75m..1.90m behind unalerted NPC — Guardrail #2 Anti-Exploit Enforced)

func can_npc_be_pickpocketed(npc_node: Node, max_dist: float = 1.75) -> bool:
	if npc_node == null or not is_instance_valid(npc_node) or not (npc_node is Node3D):
		return false
	if state != State.NORMAL or not is_crouching or is_hidden_in_spot or is_sleep_gassed:
		return false
	if npc_node.has_method("can_be_pickpocketed_by"):
		return bool(npc_node.call("can_be_pickpocketed_by", self, max_dist))
	if npc_node.has_method("can_be_pickpocketed"):
		return bool(npc_node.call("can_be_pickpocketed", self))

	if "has_been_pickpocketed" in npc_node and bool(npc_node.get("has_been_pickpocketed")):
		return false
	if npc_node.has_method("is_incapacitated") and bool(npc_node.call("is_incapacitated")):
		return false
	if "current_target_player" in npc_node and npc_node.get("current_target_player") != null:
		return false
	if "state" in npc_node:
		var st_i: int = int(npc_node.get("state"))
		if st_i >= 4:
			return false
	var n3d: Node3D = npc_node as Node3D
	if not is_inside_tree() or not n3d.is_inside_tree():
		return false
	var dist: float = global_position.distance_to(n3d.global_position)
	if dist > max_dist:
		return false
	var npc_fwd: Vector3 = -n3d.global_transform.basis.z
	npc_fwd.y = 0.0
	if npc_fwd.length_squared() > 0.001:
		npc_fwd = npc_fwd.normalized()
		var to_thief: Vector3 = (global_position - n3d.global_position)
		to_thief.y = 0.0
		if to_thief.length_squared() > 0.001 and npc_fwd.dot(to_thief.normalized()) > 0.25:
			return false
	return true


func _find_pickpocket_candidate_npc(max_dist: float = 1.75) -> Node:
	if state != State.NORMAL or not is_crouching or is_hidden_in_spot or is_sleep_gassed:
		return null
	var ray_tgt: Node = _get_raycast_interact_target()
	if ray_tgt != null and ray_tgt.is_in_group("npc") and can_npc_be_pickpocketed(ray_tgt, max_dist):
		return ray_tgt
	if not is_inside_tree() or get_tree() == null:
		return null
	var aim_dir: Vector3 = _get_aim_direction()
	var flat_aim := Vector3(aim_dir.x, 0.0, aim_dir.z)
	if flat_aim.length_squared() > 0.001:
		flat_aim = flat_aim.normalized()
	var best_npc: Node = null
	var best_d: float = max_dist
	for n: Node in get_tree().get_nodes_in_group("npc"):
		if not (n is Node3D) or not is_instance_valid(n) or not (n as Node3D).is_inside_tree():
			continue
		var n3d: Node3D = n as Node3D
		var d: float = global_position.distance_to(n3d.global_position)
		if d > best_d:
			continue
		var delta_xz := Vector3(n3d.global_position.x - global_position.x, 0.0, n3d.global_position.z - global_position.z)
		if delta_xz.length_squared() > 0.001 and flat_aim.length_squared() > 0.001:
			if flat_aim.dot(delta_xz.normalized()) < 0.42:
				continue
		if can_npc_be_pickpocketed(n, max_dist):
			best_d = d
			best_npc = n
	return best_npc


func try_start_pickpocket(target_npc: Node = null) -> bool:
	var npc: Node = target_npc if (target_npc != null and is_instance_valid(target_npc)) else _find_pickpocket_candidate_npc(1.75)
	if npc == null or not can_npc_be_pickpocketed(npc, 1.85):
		return false

	is_pickpocketing = true
	_pickpocket_session_resolved = false
	_pickpocket_crouch_action_was_held = InputMap.has_action("crouch") and Input.is_action_pressed("crouch")
	if _cfg_toggle_crouch:
		_crouch_toggle_latched = true
	active_pickpocket_target = npc
	pickpocket_started.emit(npc)

	if _is_live_input_interaction and is_inside_tree() and get_tree() != null:
		var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
		if mg != null and _open_pickpocket_minigame_on_host(mg, npc):
			return true

	var res: Dictionary = complete_pickpocket_on_target(npc)
	return bool(res.get("ok", false))


func _open_pickpocket_minigame_on_host(mg: Node, npc: Node) -> bool:
	var ok_cb := Callable(self, "_on_pickpocket_minigame_ok").bind(npc)
	var fail_cb := Callable(self, "_on_pickpocket_minigame_fail").bind(npc)
	for fn_name: String in ["open_pickpocket_minigame", "start_pickpocket_minigame", "open_pickpocket"]:
		if mg.has_method(fn_name):
			var argc: int = ModelLoaderHelper.get_cached_method_arg_count(mg, fn_name)
			if argc >= 4:
				mg.call(fn_name, npc, peer_id, ok_cb, fail_cb)
			elif argc == 2:
				mg.call(fn_name, npc, peer_id)
			elif argc == 1:
				mg.call(fn_name, npc)
			else:
				mg.call(fn_name)
			return true
	return false


func _on_pickpocket_minigame_ok(npc: Node) -> void:
	complete_pickpocket_on_target(npc)


func _on_pickpocket_minigame_fail(npc: Node) -> void:
	fail_pickpocket_on_target(npc, "missed_sweet_spot")


func _step_active_pickpocket_guard() -> void:
	if not is_pickpocketing:
		return
	if not _is_minigame_overlay_active():
		is_pickpocketing = false
		active_pickpocket_target = null
		return
	if active_pickpocket_target == null or not is_instance_valid(active_pickpocket_target):
		is_pickpocketing = false
		active_pickpocket_target = null
		_close_active_minigame_overlay()
		return
	var broken_crouch: bool = not is_crouching
	if not _cfg_toggle_crouch and _pickpocket_crouch_action_was_held and not Input.is_action_pressed("crouch"):
		is_crouching = false
		broken_crouch = true
	if broken_crouch or not can_npc_be_pickpocketed(active_pickpocket_target, 1.92):
		var broken_npc: Node = active_pickpocket_target
		is_pickpocketing = false
		active_pickpocket_target = null
		_close_active_minigame_overlay()
		if not _pickpocket_session_resolved:
			fail_pickpocket_on_target(broken_npc, "player_broke_crouch_or_range")


func complete_pickpocket_on_target(npc: Node, _from_peer_id: Variant = null) -> Dictionary:
	if _pickpocket_session_resolved and not is_pickpocketing and active_pickpocket_target == null:
		if npc != null and "has_been_pickpocketed" in npc and bool(npc.get("has_been_pickpocketed")):
			return {"ok": false, "reason": "already_pickpocketed"}
	_pickpocket_session_resolved = true
	is_pickpocketing = false
	active_pickpocket_target = null
	if npc == null or not is_instance_valid(npc):
		return {"ok": false}
	if "has_been_pickpocketed" in npc and bool(npc.get("has_been_pickpocketed")):
		return {"ok": false, "reason": "already_pickpocketed"}

	var res: Dictionary = {}
	if npc.has_method("complete_pickpocket"):
		var argc: int = ModelLoaderHelper.get_cached_method_arg_count(npc, "complete_pickpocket")
		var rv: Variant = npc.call("complete_pickpocket", peer_id, self) if argc >= 2 else npc.call("complete_pickpocket", peer_id)
		if rv is Dictionary:
			res = rv as Dictionary
		else:
			res = {"ok": bool(rv)}
	elif npc.has_method("complete_pickpocket_from_minigame"):
		var rv2: Variant = npc.call("complete_pickpocket_from_minigame", peer_id)
		res = (rv2 as Dictionary) if (rv2 is Dictionary) else {"ok": bool(rv2)}
	else:
		npc.set("has_been_pickpocketed", true)
		var fallback_cash: int = 85
		ModelLoaderHelper.play_sfx_3d(self, "pickpocket_zip", (npc as Node3D).global_position if (npc is Node3D and (npc as Node3D).is_inside_tree()) else global_position, -1.5, 0.04, false)
		ModelLoaderHelper.process_loot_sale(self, fallback_cash)
		ModelLoaderHelper.record_heist_stat(self, "pickpockets_succeeded", 1.0)
		grant_spare_house_key(str(npc.get("house_id")) if ("house_id" in npc and not str(npc.get("house_id")).is_empty()) else "house_1")
		res = {"ok": true, "reward_kind": "spare_key", "cash_added": fallback_cash, "display_label_vi": "Chìa khóa dự phòng + $85"}

	if bool(res.get("ok", false)):
		var lbl: String = str(res.get("display_label_vi", ""))
		if not lbl.is_empty():
			notify_message("Móc túi êm thành công: %s!" % lbl)
		if res.has("house_id") and not str(res["house_id"]).is_empty():
			grant_spare_house_key(str(res["house_id"]))
		pickpocket_completed.emit(npc, res)
	return res


func fail_pickpocket_on_target(npc: Node, reason_or_peer: Variant = "missed_sweet_spot") -> Dictionary:
	if _pickpocket_session_resolved:
		is_pickpocketing = false
		active_pickpocket_target = null
		return {"ok": false, "deduplicated": true}
	_pickpocket_session_resolved = true
	is_pickpocketing = false
	active_pickpocket_target = null
	if npc == null or not is_instance_valid(npc):
		return {"ok": false}
	var reason: String = "missed_sweet_spot"
	if reason_or_peer is String and not (reason_or_peer as String).is_empty() and not (reason_or_peer as String).is_valid_int():
		reason = reason_or_peer as String
	var res: Dictionary = {"ok": false, "reason": reason}
	if npc.has_method("on_pickpocket_failed"):
		var argc: int = ModelLoaderHelper.get_cached_method_arg_count(npc, "on_pickpocket_failed")
		var rv: Variant = null
		if argc >= 3:
			rv = npc.call("on_pickpocket_failed", peer_id, reason, self)
		elif argc == 2:
			rv = npc.call("on_pickpocket_failed", peer_id, reason)
		else:
			rv = npc.call("on_pickpocket_failed", peer_id)
		if rv is Dictionary:
			res = rv as Dictionary
	elif npc.has_method("fail_pickpocket_from_minigame"):
		var rv2: Variant = npc.call("fail_pickpocket_from_minigame", peer_id)
		if rv2 is Dictionary:
			res = rv2 as Dictionary
	else:
		var pos: Vector3 = (npc as Node3D).global_position if (npc is Node3D and (npc as Node3D).is_inside_tree()) else global_position
		ModelLoaderHelper.emit_world_noise(self, pos, 10.5, "pickpocket_shout", peer_id)
	notify_message("BỊ PHÁT HIỆN MÓC TÚI! Nạn nhân hô hoán cảnh sát!")
	pickpocket_failed.emit(npc, reason)
	return res


func _build_procedural_burglar_fallback(parent_root: Node3D) -> void:
	var torso := MeshInstance3D.new()
	torso.name = "Torso"
	var tm := BoxMesh.new()
	tm.size = Vector3(0.52, 0.68, 0.32)
	torso.mesh = tm
	torso.position = Vector3(0.0, 0.98, 0.0)
	torso.material_override = ModelLoaderHelper.make_flat_material(Color(0.16, 0.17, 0.20), 0.0, 0.9)
	parent_root.add_child(torso)

	var armor_colors: Array[Color] = [
		Color(0.32, 0.36, 0.40),
		Color(0.24, 0.40, 0.58),
		Color(0.18, 0.20, 0.24),
	]
	for lv: int in [1, 2, 3]:
		var arm := MeshInstance3D.new()
		arm.name = "Armor_Lv%d" % lv
		var abm := BoxMesh.new()
		abm.size = Vector3(0.56 + float(lv) * 0.02, 0.50 + float(lv) * 0.04, 0.36 + float(lv) * 0.02)
		arm.mesh = abm
		arm.visible = false
		arm.material_override = ModelLoaderHelper.make_flat_material(armor_colors[lv - 1], 0.55, 0.35)
		torso.add_child(arm)

	var pill_head := MeshInstance3D.new()
	pill_head.name = "PillHead"
	var cm := CapsuleMesh.new()
	cm.radius = 0.19
	cm.height = 0.48
	pill_head.mesh = cm
	pill_head.position = Vector3(0.0, 1.54, 0.0)
	parent_root.add_child(pill_head)

	var mask_mesh := MeshInstance3D.new()
	mask_mesh.name = "MaskMesh"
	mask_mesh.mesh = cm
	pill_head.add_child(mask_mesh)

	for eye_idx: int in [-1, 1]:
		var eye := MeshInstance3D.new()
		eye.name = "LeftGooglyEye" if eye_idx < 0 else "RightGooglyEye"
		var sm := SphereMesh.new()
		sm.radius = 0.055 if eye_idx < 0 else 0.045
		sm.height = sm.radius * 2.0
		eye.mesh = sm
		eye.position = Vector3(float(eye_idx) * 0.08, 0.05, -0.17)
		eye.material_override = ModelLoaderHelper.make_flat_material(Color(0.98, 0.98, 0.98), 0.05, 0.2)
		pill_head.add_child(eye)

	var limb_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.15, 0.17, 0.21), 0.0, 0.9)
	for side_arm: int in [-1, 1]:
		var arm_pivot := Node3D.new()
		arm_pivot.name = "LeftArm" if side_arm < 0 else "RightArm"
		arm_pivot.position = Vector3(float(side_arm) * 0.31, 1.24, 0.0)
		var arm_mi := MeshInstance3D.new()
		var arm_bm := BoxMesh.new()
		arm_bm.size = Vector3(0.12, 0.48, 0.12)
		arm_mi.mesh = arm_bm
		arm_mi.position = Vector3(0.0, -0.24, 0.0)
		arm_mi.material_override = limb_mat
		arm_pivot.add_child(arm_mi)
		parent_root.add_child(arm_pivot)

	for side_leg: int in [-1, 1]:
		var leg_pivot := Node3D.new()
		leg_pivot.name = "LeftLeg" if side_leg < 0 else "RightLeg"
		leg_pivot.position = Vector3(float(side_leg) * 0.14, 0.68, 0.0)
		var leg_mi := MeshInstance3D.new()
		var leg_bm := BoxMesh.new()
		leg_bm.size = Vector3(0.15, 0.68, 0.16)
		leg_mi.mesh = leg_bm
		leg_mi.position = Vector3(0.0, -0.34, 0.0)
		leg_mi.material_override = limb_mat
		leg_pivot.add_child(leg_mi)
		parent_root.add_child(leg_pivot)
