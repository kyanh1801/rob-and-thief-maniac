class_name GuardDog3D
extends CharacterBody3D

enum State {
	PATROL = 0,
	SNIFFING_BUSH = 1,
	BAIT_APPROACH = 2,
	ASLEEP_BAITED = 3,
	BARK_CHASE = 4,
	KNOCKED_OUT = 5,
	ELIMINATED = 6,
}

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_PLAYER_BODY: int = 1 << 2
const LAYER_NPC_HITBOX: int = 1 << 3
const LAYER_VEHICLE_BODY: int = 1 << 6

const MASK_VISION_AND_COVER: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY

signal state_changed(old_state: int, new_state: int)
signal bush_sniff_started(dog: GuardDog3D, player: Node3D)
signal dog_bark_alerted(dog: GuardDog3D, target_player: Node3D, alert_pos: Vector3)
signal player_bitten(dog: GuardDog3D, player: Node3D, damage: float)
signal sleep_bait_eaten(dog: GuardDog3D, bait: Node3D, sleep_duration: float)
signal dog_knocked_out(dog: GuardDog3D, duration: float)
signal dog_eliminated(dog: GuardDog3D, weapon_id: String)
signal vehicle_impact_received(dog: GuardDog3D, impulse: Vector3, damage: float, by_peer_id: int)
signal combat_stagger_applied(dog: GuardDog3D, duration: float, slow_ratio: float)
signal shove_impact_received(dog: GuardDog3D, shove_dir: Vector3, attacker_peer_id: int, from_behind: bool)
signal drone_spotted(dog: GuardDog3D, drone_pos: Vector3)
signal drone_sonic_chirp_heard(dog: GuardDog3D, chirp_pos: Vector3)

@export var npc_display_name_vi: String = "Chó Nghiệp Vụ Biệt Thự"
@export var model_glb_path: String = "res://assets/models/characters/guard_dog.glb"
@export var max_hp: float = 95.0
@export var max_ko_hp: float = 85.0
@export var ko_duration_seconds: float = 65.0
@export var sleep_bait_duration_seconds: float = 75.0
@export var bush_sniff_range: float = 3.8
@export var bush_sniff_build_seconds: float = 2.2
@export var sleep_bait_detect_range: float = 11.0
@export var bark_noise_radius: float = 24.0
@export var bite_damage: float = 14.0
@export var bite_range: float = 1.65
@export var bite_cooldown_seconds: float = 1.10
@export var vision_range: float = 9.5
@export var vision_fov_deg: float = 86.0
@export var patrol_speed: float = 2.95
@export var bait_trot_speed: float = 4.10
@export var chase_speed: float = 5.45
@export var yard_leash_distance: float = 24.0
@export var pursuit_give_up_seconds: float = 6.0
@export var patrol_waypoints: PackedVector3Array = PackedVector3Array()
@export var patrol_waypoint_nodes: Array[NodePath] = []

var state: State = State.PATROL
var hp: float = 95.0
var ko_hp: float = 85.0
var sniff_suspicion: float = 0.0
var sleep_timer: float = 0.0
var ko_recovery_timer: float = 0.0
var bite_cooldown_timer: float = 0.0
var lost_los_timer: float = 0.0

var current_target_player: Node3D = null
var current_bait_target: Node3D = null
var last_known_threat_pos: Vector3 = Vector3.ZERO
var has_threat_pos: bool = false
var incident_reported_once: bool = true
var is_hidden_in_cover: bool = false
var is_ping_highlighted: bool = false
var ping_highlight_timer: float = 0.0

var body_collider: CollisionShape3D = null
var nav_agent: NavigationAgent3D = null
var head_hitbox: NPCHitbox3D = null
var body_hitbox: NPCHitbox3D = null
var visual_root: Node3D = null
var suspicion_billboard_root: Node3D = null
var suspicion_qmark_label: Label3D = null
var suspicion_bar_fill_pivot: Node3D = null
var suspicion_bar_fill_mat: StandardMaterial3D = null
var sleep_indicator_label: Label3D = null
var _sleep_z_small_1: Label3D = null
var _sleep_z_small_2: Label3D = null

var _model_instance: Node3D = null
var _dog_torso: Node3D = null
var _dog_head: Node3D = null
var _dog_jaw: Node3D = null
var _leg_fl: Node3D = null
var _leg_fr: Node3D = null
var _leg_rl: Node3D = null
var _leg_rr: Node3D = null
var _tail: Node3D = null
var _collar: Node3D = null
var _rest_rotations: Dictionary = {}

var _resolved_waypoints: Array[Vector3] = []
var _waypoint_index: int = 0
var _spawn_origin: Vector3 = Vector3.ZERO
var _investigate_pos: Vector3 = Vector3.INF
var _investigate_timer: float = 0.0

var _trot_phase: float = 0.0
var _tail_phase: float = 0.0
var _sleep_bob_time: float = 0.0
var _growl_sfx_cooldown: float = 0.0
var _rebark_cooldown: float = 0.0
var _jaw_snap_timer: float = 0.0
var _hit_flinch_timer: float = 0.0
var _hit_stagger_timer: float = 0.0
var _hit_stagger_vel: Vector3 = Vector3.ZERO
var _last_downed_impulse: Vector3 = Vector3.ZERO
var _downed_wall_bounced: bool = false
var _downed_settle_tween: Tween = null
var _vehicle_impact_cooldown: float = 0.0
var _recent_shot_ids: Array[int] = []
var _ping_overlay_material: StandardMaterial3D = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _nav_repath_timer: float = 0.0
var _last_nav_target: Vector3 = Vector3.INF
var _stuck_check_timer: float = 0.0
var _stuck_anchor_pos: Vector3 = Vector3.ZERO
var _wall_rub_frames: int = 0
var _waypoints_sanitized_in_physics: bool = false
var _bait_approach_timer: float = 0.0
var _net_sync_timer: float = 0.0
var _client_prev_pos: Vector3 = Vector3.ZERO
var _client_horiz_speed: float = 0.0
var _bait_scan_timer: float = 0.0
var _dog_sense_timer: float = 0.0
var _cached_open_yard_player: Node3D = null
var _far_lod_pose_timer: float = 0.0
var _visual_pose_settled: bool = false
var _last_settled_pos: Vector3 = Vector3.INF
var _combat_stagger_timer: float = 0.0
var _combat_stagger_duration: float = 0.85
var _combat_stagger_slow_ratio: float = 0.0
var _stumble_lean_roll: float = 1.0
var _last_stagger_kb_msec: int = -9999
var _drone_spot_cooldown: float = 0.0
var _ko_stars_root: Node3D = null
var _ko_stars_phase: float = 0.0


func _get_stagger_phase(span: float) -> float:
	if span <= 0.0001:
		return 0.0
	return fmod(float(absi(get_instance_id() % 997)) * 0.0217, span)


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
	_client_prev_pos = _spawn_origin
	collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	add_to_group("guard_dog")
	add_to_group("guard_dogs")
	add_to_group("npc_dog")
	add_to_group("pingable")
	hp = max_hp
	ko_hp = max_ko_hp
	_ensure_structure()
	_build_default_waypoints()
	_connect_noise_bus()
	_update_sleep_visuals()
	_update_suspicion_billboard()
	sync_hitboxes_to_visuals()


func _exit_tree() -> void:
	_free_ko_dizzy_stars()


func set_patrol_waypoints(points: PackedVector3Array) -> void:
	patrol_waypoints = points
	_build_default_waypoints()


func _ensure_structure() -> void:
	# 1. Physics capsule sized for low nimble Doberman/Rottweiler silhouette
	var existing_col: Node = get_node_or_null("BodyCollider")
	if existing_col is CollisionShape3D:
		body_collider = existing_col as CollisionShape3D
	else:
		body_collider = CollisionShape3D.new()
		body_collider.name = "BodyCollider"
		var cap := CapsuleShape3D.new()
		cap.radius = 0.23
		cap.height = 0.76
		body_collider.shape = cap
		body_collider.position = Vector3(0.0, 0.38, 0.0)
		add_child(body_collider)

	# 2. NavigationAgent3D
	var existing_nav: Node = get_node_or_null("NavigationAgent3D")
	if existing_nav is NavigationAgent3D:
		nav_agent = existing_nav as NavigationAgent3D
	else:
		nav_agent = NavigationAgent3D.new()
		nav_agent.name = "NavigationAgent3D"
		nav_agent.path_desired_distance = 0.50
		nav_agent.target_desired_distance = 0.55
		nav_agent.radius = 0.30
		nav_agent.height = 0.90
		add_child(nav_agent)

	# 3. HeadHitbox (Layer 4 NPC_Hitbox — Season 5 0.24m crisp dog head sphere)
	var existing_head: Node = get_node_or_null("HeadHitbox")
	if existing_head is NPCHitbox3D:
		head_hitbox = existing_head as NPCHitbox3D
		var eh_col := head_hitbox.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if eh_col != null and eh_col.shape is SphereShape3D:
			var eh_sph: SphereShape3D = eh_col.shape as SphereShape3D
			if eh_sph.radius < 0.235 or eh_sph.radius > 0.255:
				eh_sph.radius = 0.24
	else:
		head_hitbox = NPCHitbox3D.new()
		head_hitbox.name = "HeadHitbox"
		head_hitbox.position = Vector3(0.0, 0.62, -0.38)
		var h_col := CollisionShape3D.new()
		h_col.name = "CollisionShape3D"
		var h_sphere := SphereShape3D.new()
		h_sphere.radius = 0.24
		h_col.shape = h_sphere
		head_hitbox.add_child(h_col)
		add_child(head_hitbox)
	head_hitbox.is_head = true
	head_hitbox.custom_hit_owner = self

	# 4. BodyHitbox (Layer 4 NPC_Hitbox — Season 5 0.34m x 0.96m horizontal capsule for running-dog combat)
	var existing_body: Node = get_node_or_null("BodyHitbox")
	if existing_body is NPCHitbox3D:
		body_hitbox = existing_body as NPCHitbox3D
		var eb_col := body_hitbox.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if eb_col != null:
			if eb_col.shape is CapsuleShape3D:
				var eb_cap: CapsuleShape3D = eb_col.shape as CapsuleShape3D
				if eb_cap.radius < 0.33 or eb_cap.radius > 0.36:
					eb_cap.radius = 0.34
				if eb_cap.height < 0.94 or eb_cap.height > 1.00:
					eb_cap.height = 0.96
				if absf(absf(eb_col.rotation.x) - PI * 0.5) > 0.05:
					eb_col.rotation.x = PI * 0.5
			else:
				var new_cap := CapsuleShape3D.new()
				new_cap.radius = 0.34
				new_cap.height = 0.96
				eb_col.shape = new_cap
				eb_col.rotation.x = PI * 0.5
	else:
		body_hitbox = NPCHitbox3D.new()
		body_hitbox.name = "BodyHitbox"
		body_hitbox.position = Vector3(0.0, 0.44, 0.02)
		var b_col := CollisionShape3D.new()
		b_col.name = "CollisionShape3D"
		b_col.rotation.x = PI * 0.5
		var b_cap := CapsuleShape3D.new()
		b_cap.radius = 0.34
		b_cap.height = 0.96
		b_col.shape = b_cap
		body_hitbox.add_child(b_col)
		add_child(body_hitbox)
	body_hitbox.is_head = false
	body_hitbox.custom_hit_owner = self

	# 5. VisualRoot (guard_dog.glb if available, else sculpted low-poly Doberman fallback)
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

	# 6. Overhead "?" Sniff / Sight Suspicion Billboard (zero emojis!)
	var existing_susp: Node = get_node_or_null("SuspicionBillboard")
	if existing_susp is Node3D:
		suspicion_billboard_root = existing_susp as Node3D
		suspicion_qmark_label = suspicion_billboard_root.get_node_or_null("SuspicionQMark") as Label3D
		suspicion_bar_fill_pivot = suspicion_billboard_root.get_node_or_null("SuspicionBarFillPivot") as Node3D
		if suspicion_bar_fill_pivot != null:
			var fill_mi: MeshInstance3D = suspicion_bar_fill_pivot.get_node_or_null("SuspicionBarFill") as MeshInstance3D
			if fill_mi != null and fill_mi.material_override is StandardMaterial3D:
				suspicion_bar_fill_mat = fill_mi.material_override as StandardMaterial3D
	else:
		suspicion_billboard_root = Node3D.new()
		suspicion_billboard_root.name = "SuspicionBillboard"
		suspicion_billboard_root.position = Vector3(0.0, 1.18, 0.0)
		suspicion_billboard_root.visible = false
		add_child(suspicion_billboard_root)

		suspicion_qmark_label = Label3D.new()
		suspicion_qmark_label.name = "SuspicionQMark"
		suspicion_qmark_label.position = Vector3(0.0, 0.16, 0.0)
		suspicion_qmark_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		suspicion_qmark_label.font_size = 32
		suspicion_qmark_label.outline_size = 8
		suspicion_qmark_label.modulate = Color(1.0, 0.88, 0.18, 0.96)
		suspicion_qmark_label.text = "?"
		suspicion_billboard_root.add_child(suspicion_qmark_label)

		var s_bg := MeshInstance3D.new()
		s_bg.name = "SuspicionBarBg"
		var s_bg_quad := QuadMesh.new()
		s_bg_quad.size = Vector2(0.52, 0.07)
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
		s_fill_quad.size = Vector2(0.48, 0.045)
		s_fill.mesh = s_fill_quad
		suspicion_bar_fill_mat = StandardMaterial3D.new()
		suspicion_bar_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		suspicion_bar_fill_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		suspicion_bar_fill_mat.albedo_color = Color(1.0, 0.88, 0.18, 1.0)
		s_fill.material_override = suspicion_bar_fill_mat
		suspicion_bar_fill_pivot.add_child(s_fill)

	# 7. Minimal Non-Emoji "Z" "z" "z" Sleep Indicator for State.ASLEEP_BAITED
	var existing_sleep_lbl: Node = get_node_or_null("SleepZzzLabel")
	if existing_sleep_lbl is Label3D:
		sleep_indicator_label = existing_sleep_lbl as Label3D
		sleep_indicator_label.text = "Z"
		_sleep_z_small_1 = sleep_indicator_label.get_node_or_null("SleepZSmall1") as Label3D
		_sleep_z_small_2 = sleep_indicator_label.get_node_or_null("SleepZSmall2") as Label3D
	else:
		sleep_indicator_label = Label3D.new()
		sleep_indicator_label.name = "SleepZzzLabel"
		sleep_indicator_label.position = Vector3(0.0, 0.78, -0.24)
		sleep_indicator_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sleep_indicator_label.font_size = 24
		sleep_indicator_label.outline_size = 5
		sleep_indicator_label.modulate = Color(0.68, 0.92, 0.76, 0.88)
		sleep_indicator_label.text = "Z"
		sleep_indicator_label.visible = false
		add_child(sleep_indicator_label)

		_sleep_z_small_1 = Label3D.new()
		_sleep_z_small_1.name = "SleepZSmall1"
		_sleep_z_small_1.position = Vector3(0.13, 0.15, 0.0)
		_sleep_z_small_1.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_sleep_z_small_1.font_size = 18
		_sleep_z_small_1.outline_size = 4
		_sleep_z_small_1.modulate = Color(0.68, 0.92, 0.76, 0.74)
		_sleep_z_small_1.text = "z"
		sleep_indicator_label.add_child(_sleep_z_small_1)

		_sleep_z_small_2 = Label3D.new()
		_sleep_z_small_2.name = "SleepZSmall2"
		_sleep_z_small_2.position = Vector3(0.24, 0.28, 0.0)
		_sleep_z_small_2.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_sleep_z_small_2.font_size = 13
		_sleep_z_small_2.outline_size = 3
		_sleep_z_small_2.modulate = Color(0.68, 0.92, 0.76, 0.58)
		_sleep_z_small_2.text = "z"
		sleep_indicator_label.add_child(_sleep_z_small_2)


func _populate_visual_model() -> void:
	if not model_glb_path.is_empty() and ResourceLoader.exists(model_glb_path):
		var packed: Resource = load(model_glb_path)
		if packed is PackedScene:
			var inst: Node = (packed as PackedScene).instantiate()
			if inst is Node3D:
				_model_instance = inst as Node3D
				_model_instance.name = "ModelInstance"
				visual_root.add_child(_model_instance)
				return

	# Faceted Muck-style Doberman/Rottweiler fallback with identical named limb hierarchy
	var rig := Node3D.new()
	rig.name = "ModelInstance"
	visual_root.add_child(rig)
	_model_instance = rig

	var coat_mat := StandardMaterial3D.new()
	coat_mat.albedo_color = Color(0.11, 0.10, 0.11, 1.0)
	coat_mat.roughness = 0.84

	var tan_mat := StandardMaterial3D.new()
	tan_mat.albedo_color = Color(0.58, 0.34, 0.15, 1.0)
	tan_mat.roughness = 0.82

	var collar_mat := StandardMaterial3D.new()
	collar_mat.albedo_color = Color(0.64, 0.14, 0.12, 1.0)
	collar_mat.roughness = 0.45
	collar_mat.metallic = 0.35

	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color(1.0, 0.68, 0.14, 1.0)
	eye_mat.emission_enabled = true
	eye_mat.emission = Color(1.0, 0.62, 0.10, 1.0)
	eye_mat.emission_energy_multiplier = 2.4

	var torso := Node3D.new()
	torso.name = "DogTorso"
	torso.position = Vector3(0.0, 0.44, 0.02)
	rig.add_child(torso)
	var torso_mi := MeshInstance3D.new()
	var torso_box := BoxMesh.new()
	torso_box.size = Vector3(0.30, 0.28, 0.68)
	torso_mi.mesh = torso_box
	torso_mi.material_override = coat_mat
	torso.add_child(torso_mi)

	var chest_mi := MeshInstance3D.new()
	var chest_box := BoxMesh.new()
	chest_box.size = Vector3(0.24, 0.18, 0.24)
	chest_mi.mesh = chest_box
	chest_mi.position = Vector3(0.0, -0.06, -0.24)
	chest_mi.material_override = tan_mat
	torso.add_child(chest_mi)

	var collar := Node3D.new()
	collar.name = "Collar"
	collar.position = Vector3(0.0, 0.54, -0.28)
	rig.add_child(collar)
	var collar_mi := MeshInstance3D.new()
	var collar_box := BoxMesh.new()
	collar_box.size = Vector3(0.26, 0.08, 0.12)
	collar_mi.mesh = collar_box
	collar_mi.material_override = collar_mat
	collar.add_child(collar_mi)

	var head := Node3D.new()
	head.name = "DogHead"
	head.position = Vector3(0.0, 0.62, -0.36)
	rig.add_child(head)
	var skull_mi := MeshInstance3D.new()
	var skull_box := BoxMesh.new()
	skull_box.size = Vector3(0.22, 0.21, 0.24)
	skull_mi.mesh = skull_box
	skull_mi.material_override = coat_mat
	head.add_child(skull_mi)

	var snout_mi := MeshInstance3D.new()
	var snout_box := BoxMesh.new()
	snout_box.size = Vector3(0.13, 0.11, 0.20)
	snout_mi.mesh = snout_box
	snout_mi.position = Vector3(0.0, -0.02, -0.19)
	snout_mi.material_override = tan_mat
	head.add_child(snout_mi)

	for side_s: float in [-1.0, 1.0]:
		var ear_mi := MeshInstance3D.new()
		var ear_box := BoxMesh.new()
		ear_box.size = Vector3(0.05, 0.14, 0.07)
		ear_mi.mesh = ear_box
		ear_mi.position = Vector3(side_s * 0.085, 0.15, 0.02)
		ear_mi.material_override = coat_mat
		head.add_child(ear_mi)

		var eye_mi := MeshInstance3D.new()
		var eye_box := BoxMesh.new()
		eye_box.size = Vector3(0.036, 0.028, 0.03)
		eye_mi.mesh = eye_box
		eye_mi.position = Vector3(side_s * 0.068, 0.035, -0.115)
		eye_mi.material_override = eye_mat
		head.add_child(eye_mi)

	var jaw := Node3D.new()
	jaw.name = "Jaw"
	jaw.position = Vector3(0.0, -0.075, -0.10)
	head.add_child(jaw)
	var jaw_mi := MeshInstance3D.new()
	var jaw_box := BoxMesh.new()
	jaw_box.size = Vector3(0.11, 0.05, 0.18)
	jaw_mi.mesh = jaw_box
	jaw_mi.position = Vector3(0.0, 0.0, -0.08)
	jaw_mi.material_override = coat_mat
	jaw.add_child(jaw_mi)

	var leg_specs: Array[Dictionary] = [
		{"name": "LegFL", "pos": Vector3(-0.11, 0.34, -0.22)},
		{"name": "LegFR", "pos": Vector3(0.11, 0.34, -0.22)},
		{"name": "LegRL", "pos": Vector3(-0.11, 0.34, 0.25)},
		{"name": "LegRR", "pos": Vector3(0.11, 0.34, 0.25)},
	]
	for spec: Dictionary in leg_specs:
		var leg_piv := Node3D.new()
		leg_piv.name = String(spec["name"])
		leg_piv.position = spec["pos"] as Vector3
		rig.add_child(leg_piv)
		var leg_mi := MeshInstance3D.new()
		var leg_box := BoxMesh.new()
		leg_box.size = Vector3(0.085, 0.34, 0.095)
		leg_mi.mesh = leg_box
		leg_mi.position = Vector3(0.0, -0.17, 0.0)
		leg_mi.material_override = coat_mat
		leg_piv.add_child(leg_mi)

		var paw_mi := MeshInstance3D.new()
		var paw_box := BoxMesh.new()
		paw_box.size = Vector3(0.09, 0.06, 0.12)
		paw_mi.mesh = paw_box
		paw_mi.position = Vector3(0.0, -0.31, -0.02)
		paw_mi.material_override = tan_mat
		leg_piv.add_child(paw_mi)

	var tail := Node3D.new()
	tail.name = "Tail"
	tail.position = Vector3(0.0, 0.52, 0.36)
	tail.rotation.x = deg_to_rad(32.0)
	rig.add_child(tail)
	var tail_mi := MeshInstance3D.new()
	var tail_box := BoxMesh.new()
	tail_box.size = Vector3(0.055, 0.22, 0.055)
	tail_mi.mesh = tail_box
	tail_mi.position = Vector3(0.0, 0.10, 0.04)
	tail_mi.material_override = coat_mat
	tail.add_child(tail_mi)


func _cache_rig_nodes() -> void:
	if visual_root == null:
		return
	if _model_instance == null:
		_model_instance = visual_root.get_node_or_null("ModelInstance") as Node3D
	_dog_torso = visual_root.find_child("DogTorso", true, false) as Node3D
	_dog_head = visual_root.find_child("DogHead", true, false) as Node3D
	_dog_jaw = visual_root.find_child("Jaw", true, false) as Node3D
	_leg_fl = visual_root.find_child("LegFL", true, false) as Node3D
	_leg_fr = visual_root.find_child("LegFR", true, false) as Node3D
	_leg_rl = visual_root.find_child("LegRL", true, false) as Node3D
	_leg_rr = visual_root.find_child("LegRR", true, false) as Node3D
	_tail = visual_root.find_child("Tail", true, false) as Node3D
	_collar = visual_root.find_child("Collar", true, false) as Node3D

	# Ensure imported GLB faces -Z forward consistently even if authored along +Z
	if _model_instance != null and _dog_head != null and _dog_torso != null:
		if _dog_head.position.z - _dog_torso.position.z > 0.12:
			_model_instance.rotation.y = PI

	_rest_rotations.clear()
	for limb: Node3D in [_dog_torso, _dog_head, _dog_jaw, _leg_fl, _leg_fr, _leg_rl, _leg_rr, _tail]:
		if limb != null:
			_rest_rotations[limb.get_instance_id()] = limb.rotation


func _get_rest_rot(limb: Node3D) -> Vector3:
	if limb == null:
		return Vector3.ZERO
	var iid: int = limb.get_instance_id()
	if _rest_rotations.has(iid):
		return _rest_rotations[iid] as Vector3
	return Vector3.ZERO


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
			o + Vector3(2.8, 0.0, 0.0),
			o + Vector3(2.8, 0.0, 2.8),
			o + Vector3(-2.8, 0.0, 2.8),
			o + Vector3(-2.8, 0.0, -2.4),
		]


func sanitize_patrol_waypoints() -> int:
	if not is_inside_tree() or get_world_3d() == null:
		return 0
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return 0
	var excl: Array[RID] = [get_rid()]
	var probe_sphere := SphereShape3D.new()
	probe_sphere.radius = 0.22
	var relocated_count: int = 0

	if not is_incapacitated():
		if _is_dog_point_obstructed(space, global_position, probe_sphere, excl):
			var clear_spawn: Vector3 = _find_nearest_clear_dog_point(space, global_position, _spawn_origin, probe_sphere, excl)
			if clear_spawn.distance_squared_to(global_position) > 0.001:
				global_position = clear_spawn
				_spawn_origin = clear_spawn

	for idx: int in range(_resolved_waypoints.size()):
		var wp: Vector3 = _resolved_waypoints[idx]
		if _is_dog_point_obstructed(space, wp, probe_sphere, excl):
			var clear_wp: Vector3 = _find_nearest_clear_dog_point(space, wp, _spawn_origin, probe_sphere, excl)
			if clear_wp.distance_squared_to(wp) > 0.001:
				_resolved_waypoints[idx] = clear_wp
				relocated_count += 1
	return relocated_count


func _is_dog_point_obstructed(
	space: PhysicsDirectSpaceState3D,
	pt: Vector3,
	probe_sphere: SphereShape3D,
	excl: Array[RID]
) -> bool:
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = probe_sphere
	sq.transform = Transform3D(Basis.IDENTITY, pt + Vector3(0.0, 0.44, 0.0))
	sq.collision_mask = LAYER_WORLD_WALL | LAYER_VEHICLE_BODY
	sq.collide_with_bodies = true
	sq.collide_with_areas = false
	sq.exclude = excl
	return not space.intersect_shape(sq, 1).is_empty()


func _find_nearest_clear_dog_point(
	space: PhysicsDirectSpaceState3D,
	blocked_pt: Vector3,
	yard_anchor: Vector3,
	probe_sphere: SphereShape3D,
	excl: Array[RID]
) -> Vector3:
	var radii: Array[float] = [0.60, 1.15, 1.75]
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
	var ref_pt: Vector3 = yard_anchor if yard_anchor.distance_to(blocked_pt) <= 12.0 else blocked_pt
	for r: float in radii:
		for d: Vector3 in dirs:
			var cand: Vector3 = blocked_pt + d * r
			if _is_dog_point_obstructed(space, cand, probe_sphere, excl):
				continue
			if not _is_vertical_wall_between(ref_pt + Vector3(0.0, 0.55, 0.0), cand + Vector3(0.0, 0.55, 0.0)):
				return cand
	return blocked_pt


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
	if not is_network_authority() or is_incapacitated():
		return
	if arg0 is Dictionary:
		var d: Dictionary = arg0 as Dictionary
		var d_pos: Vector3 = d.get("position", d.get("pos", Vector3.ZERO)) as Vector3
		var d_rad: float = float(d.get("radius", 0.0))
		var d_src: String = String(d.get("source_type", d.get("type", "")))
		hear_noise(d_pos, d_rad, d_src, int(d.get("peer_id", -1)))
	elif arg0 is Vector3:
		var n_pos: Vector3 = arg0 as Vector3
		var n_rad: float = float(arg1) if arg1 != null else 0.0
		var n_src: String = String(arg2) if arg2 != null else ""
		var n_pid: int = int(arg3) if arg3 != null else -1
		hear_noise(n_pos, n_rad, n_src, n_pid)


func hear_noise(noise_pos: Vector3, radius: float, source_type: String = "", _peer_id: int = -1) -> bool:
	if is_incapacitated() or radius <= 0.0:
		return false
	var src_low: String = source_type.to_lower()
	if src_low.contains("drone_chirp") or src_low.contains("sonic_chirp"):
		return on_drone_sonic_chirp(noise_pos, radius, _peer_id)
	if src_low in ["npc_footstep", "ambient", "dog_bark_alert"]:
		return false
	if state in [State.BAIT_APPROACH, State.BARK_CHASE, State.SNIFFING_BUSH]:
		return false
	var dist: float = _safe_world_pos().distance_to(noise_pos)
	var eff_rad: float = radius * (0.45 if _is_vertical_wall_between(_safe_world_pos() + Vector3(0.0, 0.55, 0.0), noise_pos + Vector3(0.0, 0.55, 0.0)) else 1.15)
	if dist > eff_rad or _spawn_origin.distance_to(noise_pos) > yard_leash_distance:
		return false
	_investigate_pos = Vector3(noise_pos.x, _safe_world_pos().y, noise_pos.z)
	_investigate_timer = 5.0
	return true


func receive_noise_event(noise_pos: Vector3, radius: float, source_type: String = "", peer_id: int = -1) -> bool:
	return hear_noise(noise_pos, radius, source_type, peer_id)


## Main Physics Loop, Anti-Bush Sniff, Sleep Meat Bait & Nimble Bite Chase

func _physics_process(delta: float) -> void:
	if ping_highlight_timer > 0.0:
		ping_highlight_timer = maxf(0.0, ping_highlight_timer - delta)
		if ping_highlight_timer <= 0.0:
			_clear_ping_overlay()

	if bite_cooldown_timer > 0.0:
		bite_cooldown_timer = maxf(0.0, bite_cooldown_timer - delta)
	if _vehicle_impact_cooldown > 0.0:
		_vehicle_impact_cooldown = maxf(0.0, _vehicle_impact_cooldown - delta)
	if _growl_sfx_cooldown > 0.0:
		_growl_sfx_cooldown = maxf(0.0, _growl_sfx_cooldown - delta)
	if _drone_spot_cooldown > 0.0:
		_drone_spot_cooldown = maxf(0.0, _drone_spot_cooldown - delta)
	if _rebark_cooldown > 0.0:
		_rebark_cooldown = maxf(0.0, _rebark_cooldown - delta)
	if _jaw_snap_timer > 0.0:
		_jaw_snap_timer = maxf(0.0, _jaw_snap_timer - delta)
	if _hit_flinch_timer > 0.0:
		_hit_flinch_timer = maxf(0.0, _hit_flinch_timer - delta)
	if _hit_stagger_timer > 0.0:
		_hit_stagger_timer = maxf(0.0, _hit_stagger_timer - delta)
		_hit_stagger_vel = _hit_stagger_vel.move_toward(Vector3.ZERO, 16.0 * delta)
	if _combat_stagger_timer > 0.0:
		_combat_stagger_timer = maxf(0.0, _combat_stagger_timer - delta)
		if _combat_stagger_timer <= 0.0:
			_combat_stagger_slow_ratio = 0.0

	if not is_network_authority():
		var cur_pos: Vector3 = _safe_world_pos()
		if delta > 0.0001:
			var step_h: float = Vector2(cur_pos.x - _client_prev_pos.x, cur_pos.z - _client_prev_pos.z).length() / delta
			_client_horiz_speed = lerpf(_client_horiz_speed, clampf(step_h, 0.0, 8.0), minf(1.0, 12.0 * delta))
		_client_prev_pos = cur_pos
		if state == State.ASLEEP_BAITED:
			_animate_sleep_glyphs(delta)
		_update_procedural_dog_pose(delta, _client_horiz_speed)
		_update_suspicion_billboard()
		_update_ko_dizzy_stars(delta)
		sync_hitboxes_to_visuals()
		return

	if not _waypoints_sanitized_in_physics:
		_waypoints_sanitized_in_physics = true
		sanitize_patrol_waypoints()

	# Priority #1 while awake (except when enraged in active BARK_CHASE across vision_range with lost_los_timer < 3.5s!):
	if not is_incapacitated() and not is_enraged_on_close_thief():
		_bait_scan_timer -= delta
		if _bait_scan_timer <= 0.0 or not Engine.is_in_physics_frame() or delta >= 0.08:
			_bait_scan_timer = 0.14 + _get_stagger_phase(0.04)
			var nearby_bait: Node3D = _find_nearest_sleep_bait()
			if nearby_bait != null and (state != State.BAIT_APPROACH or current_bait_target != nearby_bait):
				_begin_bait_approach(nearby_bait)

	match state:
		State.PATROL:
			_visual_pose_settled = false
			_process_patrol(delta)
			_process_dog_senses(delta)
		State.SNIFFING_BUSH:
			_visual_pose_settled = false
			_process_sniffing_bush(delta)
		State.BAIT_APPROACH:
			_visual_pose_settled = false
			_process_bait_approach(delta)
		State.ASLEEP_BAITED:
			sleep_timer -= delta
			if sleep_timer <= 0.0:
				_wake_from_sleep_bait()
			elif _visual_pose_settled and velocity.length_squared() <= 0.0001:
				if _get_min_observer_distance_sq() <= 1444.0:
					_animate_sleep_glyphs(delta)
				_broadcast_dog_net_tick(delta)
				return
			else:
				_animate_sleep_glyphs(delta)
				_apply_gravity_and_friction(delta)
				var cur_sleep_pos: Vector3 = _safe_world_pos()
				if velocity.length_squared() <= 0.0001 and cur_sleep_pos.distance_squared_to(_last_settled_pos) <= 0.00001:
					_visual_pose_settled = true
				_last_settled_pos = cur_sleep_pos
		State.BARK_CHASE:
			_visual_pose_settled = false
			_process_bark_chase(delta)
		State.KNOCKED_OUT:
			ko_recovery_timer -= delta
			if ko_recovery_timer <= 0.0:
				_recover_from_knockout()
			elif is_incapacitated():
				var tween_busy_ko: bool = (_downed_settle_tween != null and _downed_settle_tween.is_valid() and _downed_settle_tween.is_running())
				if _visual_pose_settled and not tween_busy_ko and velocity.length_squared() <= 0.0001:
					if _get_min_observer_distance_sq() <= 484.0:
						_update_ko_dizzy_stars(delta)
					_broadcast_dog_net_tick(delta)
					return
				_apply_gravity_and_friction(delta)
				var cur_ko_pos: Vector3 = _safe_world_pos()
				if not tween_busy_ko and velocity.length_squared() <= 0.0001 and cur_ko_pos.distance_squared_to(_last_settled_pos) <= 0.00001:
					_visual_pose_settled = true
				_last_settled_pos = cur_ko_pos
		State.ELIMINATED:
			var tween_busy_dead: bool = (_downed_settle_tween != null and _downed_settle_tween.is_valid() and _downed_settle_tween.is_running())
			if _visual_pose_settled and not tween_busy_dead and velocity.length_squared() <= 0.0001:
				_broadcast_dog_net_tick(delta)
				return
			_apply_gravity_and_friction(delta)
			var cur_dead_pos: Vector3 = _safe_world_pos()
			if not tween_busy_dead and velocity.length_squared() <= 0.0001 and cur_dead_pos.distance_squared_to(_last_settled_pos) <= 0.00001:
				_visual_pose_settled = true
			_last_settled_pos = cur_dead_pos

	var horiz_spd: float = Vector2(velocity.x, velocity.z).length()
	var skip_far_pose: bool = false
	if Engine.is_in_physics_frame() and state == State.PATROL and _hit_flinch_timer <= 0.0 and _combat_stagger_timer <= 0.0:
		if _get_min_observer_distance_sq() > _get_far_lod_threshold_sq():
			_far_lod_pose_timer -= delta
			if _far_lod_pose_timer > 0.0:
				skip_far_pose = true
			else:
				_far_lod_pose_timer = 0.16 + _get_stagger_phase(0.04)
		else:
			_far_lod_pose_timer = 0.0

	if not skip_far_pose:
		_update_procedural_dog_pose(delta, horiz_spd)
		sync_hitboxes_to_visuals()
	_update_suspicion_billboard()
	_update_ko_dizzy_stars(delta)
	_broadcast_dog_net_tick(delta)


func _process_patrol(delta: float) -> void:
	if _investigate_timer > 0.0 and _investigate_pos != Vector3.INF:
		_investigate_timer -= delta
		var d_inv: float = _move_toward_point(_investigate_pos, patrol_speed * 1.15, delta)
		if d_inv <= 0.75 or _investigate_timer <= 0.0:
			_investigate_timer = 0.0
			_investigate_pos = Vector3.INF
		return

	if _resolved_waypoints.is_empty():
		_build_default_waypoints()
	if _resolved_waypoints.is_empty():
		_apply_gravity_and_friction(delta)
		return

	var wp: Vector3 = _resolved_waypoints[_waypoint_index % _resolved_waypoints.size()]
	var dist: float = _move_toward_point(wp, patrol_speed, delta)
	if dist <= 0.55:
		_waypoint_index = (_waypoint_index + 1) % _resolved_waypoints.size()


func _process_dog_senses(delta: float) -> void:
	var dt: float = maxf(delta, 0.0)
	if is_incapacitated() or not is_inside_tree():
		return

	_dog_sense_timer -= dt
	var refresh_senses: bool = (_dog_sense_timer <= 0.0 or not Engine.is_in_physics_frame() or dt >= 0.08)
	var open_player: Node3D = null
	if refresh_senses:
		_dog_sense_timer = 0.13 + _get_stagger_phase(0.04)
		for dr_node: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), "recon_drone"):
			if dr_node is Node3D and is_instance_valid(dr_node) and (dr_node as Node3D).visible:
				if "is_active" in dr_node and not bool(dr_node.get("is_active")):
					continue
				if on_drone_spotted(dr_node as Node3D, 3.8):
					break
		# 1. Anti-Bush Sniff Counterplay: sniff out any player hiding in a YardBush within 3.8m!
		var bush_player: Node3D = _find_bush_hidden_player_in_sniff_range()
		if bush_player != null:
			_cached_open_yard_player = null
			current_target_player = bush_player
			_investigate_timer = 0.0
			_play_growl_warning()
			_set_state(State.SNIFFING_BUSH)
			bush_sniff_started.emit(self, bush_player)
			_advance_bush_sniff_meter(bush_player, dt)
			return

		# 2. Open-Yard Intruder Vision Scan (ignores 0-star innocent pedestrians on public street |x| <= 8.2m)
		open_player = _find_visible_open_yard_player()
		_cached_open_yard_player = open_player
	elif _cached_open_yard_player != null and is_instance_valid(_cached_open_yard_player) and _cached_open_yard_player.is_inside_tree():
		if _is_player_jailed(_cached_open_yard_player) or _is_player_downed_crawling(_cached_open_yard_player) or _is_player_hidden_in_spot(_cached_open_yard_player):
			_cached_open_yard_player = null
		else:
			open_player = _cached_open_yard_player
	else:
		_cached_open_yard_player = null

	if open_player != null:
		var d: float = _safe_world_pos().distance_to(open_player.global_position)
		var rate: float = 1.65 if d <= 4.0 else 0.90
		if _is_player_crouching(open_player):
			rate *= 0.65
		if sniff_suspicion <= 0.05:
			_play_growl_warning()
		sniff_suspicion = minf(1.0, sniff_suspicion + rate * dt)
		_face_world_point(open_player.global_position, 11.0, dt)
		if sniff_suspicion >= 1.0:
			_trigger_bark_alert_and_pounce(open_player, false)
		return

	sniff_suspicion = move_toward(sniff_suspicion, 0.0, 0.70 * dt)


func _process_sniffing_bush(delta: float) -> void:
	var dt: float = maxf(delta, 0.0)
	var bush_player: Node3D = _find_bush_hidden_player_in_sniff_range()

	# If player stepped out of the bush right in front of the dog, keep tracking them!
	if bush_player == null and current_target_player != null and is_instance_valid(current_target_player):
		if not _is_player_jailed(current_target_player) and not _is_player_hidden_in_spot(current_target_player):
			var d_open: float = _safe_world_pos().distance_to(current_target_player.global_position)
			if d_open <= bush_sniff_range + 1.5 and not _is_vertical_wall_between(_safe_world_pos() + Vector3(0.0, 0.55, 0.0), current_target_player.global_position + Vector3(0.0, 0.65, 0.0)):
				bush_player = current_target_player

	if bush_player == null:
		_apply_gravity_and_friction(dt)
		sniff_suspicion = move_toward(sniff_suspicion, 0.0, 0.65 * dt)
		if sniff_suspicion <= 0.01:
			sniff_suspicion = 0.0
			current_target_player = null
			_set_state(State.PATROL)
		return

	current_target_player = bush_player
	var p_pos: Vector3 = bush_player.global_position if bush_player.is_inside_tree() else bush_player.position
	var dist: float = _safe_world_pos().distance_to(p_pos)
	if dist > 1.20:
		_move_toward_point(p_pos, 1.30, dt)
	else:
		_apply_gravity_and_friction(dt)
		_face_world_point(p_pos, 12.0, dt)

	if _growl_sfx_cooldown <= 0.0:
		_play_growl_warning()

	_advance_bush_sniff_meter(bush_player, dt)


func _advance_bush_sniff_meter(target_player: Node3D, dt: float) -> void:
	var build_time: float = maxf(bush_sniff_build_seconds, 0.1)
	sniff_suspicion = minf(1.0, sniff_suspicion + (dt / build_time))
	if sniff_suspicion >= 1.0:
		_trigger_bark_alert_and_pounce(target_player, true)


func _play_growl_warning() -> void:
	if _growl_sfx_cooldown > 0.0:
		return
	_growl_sfx_cooldown = 1.35
	_play_sfx_3d("dog_growl", _safe_world_pos(), -1.5)


func _trigger_bark_alert_and_pounce(target_player: Node3D, pounce_bite_immediately: bool) -> void:
	if target_player == null or not is_instance_valid(target_player):
		return
	sniff_suspicion = 1.0
	current_target_player = target_player
	var p_pos: Vector3 = target_player.global_position if target_player.is_inside_tree() else target_player.position
	last_known_threat_pos = p_pos
	has_threat_pos = true
	lost_los_timer = 0.0

	# Flush hidden player out of the YardBush so summoned human guards can engage!
	if _is_player_hidden_in_spot(target_player):
		if target_player.has_method("exit_hiding_spot"):
			target_player.call("exit_hiding_spot")
		elif "is_hidden_in_spot" in target_player:
			target_player.set("is_hidden_in_spot", false)

	var was_chasing: bool = (state == State.BARK_CHASE)
	_emit_bark_alert()
	_set_state(State.BARK_CHASE)
	if not was_chasing and is_inside_tree() and is_network_authority():
		var gs: Node = get_tree().root.get_node_or_null("GameSession")
		if gs != null and gs.has_method("record_heist_stat"):
			gs.call("record_heist_stat", "times_spotted", 1.0)

	var dist_now: float = _safe_world_pos().distance_to(p_pos)
	if pounce_bite_immediately or dist_now <= bite_range:
		_bite_player(target_player)


func _emit_bark_alert() -> void:
	var pos_now: Vector3 = _safe_world_pos()
	_rebark_cooldown = 3.4
	_jaw_snap_timer = 0.26
	_play_sfx_3d("dog_bark", pos_now, 0.5)
	if is_inside_tree():
		var nb: Node = get_tree().root.get_node_or_null("NoiseBus")
		if nb != null and nb.has_method("emit_noise"):
			nb.call("emit_noise", pos_now, bark_noise_radius, "dog_bark_alert", -1)
	dog_bark_alerted.emit(self, current_target_player, pos_now)


func _process_bark_chase(delta: float) -> void:
	var dt: float = maxf(delta, 0.0)
	if _safe_world_pos().distance_to(_spawn_origin) > yard_leash_distance:
		drop_pursuit_and_return_to_patrol()
		return

	if current_target_player == null or not is_instance_valid(current_target_player) or _is_player_jailed(current_target_player):
		current_target_player = _find_visible_open_yard_player()
		if current_target_player == null:
			current_target_player = _find_bush_hidden_player_in_sniff_range()

	if current_target_player == null:
		if has_threat_pos:
			lost_los_timer += dt
			if lost_los_timer >= pursuit_give_up_seconds:
				drop_pursuit_and_return_to_patrol()
				return
			_move_toward_point(last_known_threat_pos, chase_speed, dt)
		else:
			drop_pursuit_and_return_to_patrol()
		return

	if _is_player_downed_crawling(current_target_player):
		var next_open: Node3D = _find_visible_open_yard_player()
		if next_open != null and not _is_player_downed_crawling(next_open):
			current_target_player = next_open
		else:
			drop_pursuit_and_return_to_patrol()
			return

	var p_pos: Vector3 = current_target_player.global_position if current_target_player.is_inside_tree() else current_target_player.position
	var dist_to_player: float = _safe_world_pos().distance_to(p_pos)
	var hidden_in_bush_near: bool = _is_player_hiding_in_bush(current_target_player) and dist_to_player <= bush_sniff_range
	var has_los: bool = hidden_in_bush_near or (
		not _is_player_hidden_in_spot(current_target_player)
		and not _is_vertical_wall_between(_safe_world_pos() + Vector3(0.0, 0.55, 0.0), p_pos + Vector3(0.0, 0.65, 0.0))
	)

	if has_los:
		lost_los_timer = 0.0
		last_known_threat_pos = p_pos
		has_threat_pos = true
		if hidden_in_bush_near and _is_player_hidden_in_spot(current_target_player):
			if current_target_player.has_method("exit_hiding_spot"):
				current_target_player.call("exit_hiding_spot")
			elif "is_hidden_in_spot" in current_target_player:
				current_target_player.set("is_hidden_in_spot", false)
	else:
		lost_los_timer += dt
		if lost_los_timer >= pursuit_give_up_seconds:
			drop_pursuit_and_return_to_patrol()
			return
		if has_threat_pos:
			_move_toward_point(last_known_threat_pos, chase_speed, dt)
		return

	if _rebark_cooldown <= 0.0:
		_emit_bark_alert()

	if dist_to_player <= bite_range:
		_move_toward_point(p_pos, chase_speed * 0.30, dt)
		_face_world_point(p_pos, 14.0, dt)
		if bite_cooldown_timer <= 0.0:
			_bite_player(current_target_player)
	else:
		_move_toward_point(p_pos, chase_speed, dt)


func _bite_player(player: Node3D) -> void:
	if player == null or not is_instance_valid(player):
		return
	bite_cooldown_timer = bite_cooldown_seconds
	_jaw_snap_timer = 0.28
	var dog_pos: Vector3 = _safe_world_pos()
	var p_pos: Vector3 = player.global_position if player.is_inside_tree() else dog_pos
	_play_sfx_3d("player_hurt", p_pos, -2.5)
	if player.has_method("apply_damage"):
		var argc: int = _get_object_method_arg_count(player, "apply_damage")
		if argc >= 3:
			player.call("apply_damage", bite_damage, self, dog_pos)
		elif argc == 2:
			player.call("apply_damage", bite_damage, self)
		else:
			player.call("apply_damage", bite_damage)
	elif player.has_method("take_damage"):
		player.call("take_damage", bite_damage)
	player_bitten.emit(self, player, bite_damage)


func drop_pursuit_and_return_to_patrol() -> void:
	current_target_player = null
	has_threat_pos = false
	lost_los_timer = 0.0
	sniff_suspicion = 0.0
	_set_state(State.PATROL)


func is_enraged_on_close_thief() -> bool:
	if state != State.BARK_CHASE:
		return false
	if current_target_player == null or not is_instance_valid(current_target_player):
		return false
	if _is_player_jailed(current_target_player) or _is_player_downed_crawling(current_target_player):
		return false
	if _is_player_hidden_in_spot(current_target_player) and not _is_player_hiding_in_bush(current_target_player):
		return false
	var p_pos: Vector3 = current_target_player.global_position if current_target_player.is_inside_tree() else current_target_player.position
	var rage_range: float = maxf(maxf(vision_range, sleep_bait_detect_range) + 3.5, yard_leash_distance * 0.65)
	if _safe_world_pos().distance_to(p_pos) > rage_range:
		return false
	return lost_los_timer < 3.5


func is_enraged_in_bark_chase() -> bool:
	return is_enraged_on_close_thief()


## Sleep Meat Bait Counterplay ("dog_sleep_bait" within 11.0m -> "meat_chomp_sleep" -> State.ASLEEP_BAITED 75s, 0 noise!)

func _find_nearest_sleep_bait() -> Node3D:
	if not is_inside_tree() or get_tree() == null or is_incapacitated():
		return null
	var self_pos: Vector3 = _safe_world_pos()
	var best_bait: Node3D = null
	var best_dist: float = sleep_bait_detect_range
	for node: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), "dog_sleep_bait"):
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		var bait_3d: Node3D = node as Node3D
		if not bait_3d.is_inside_tree() or not bait_3d.visible:
			continue
		if "is_consumed" in bait_3d and bool(bait_3d.get("is_consumed")):
			continue
		var b_pos: Vector3 = bait_3d.global_position
		var d: float = self_pos.distance_to(b_pos)
		if d > best_dist:
			continue
		if _is_vertical_wall_between(self_pos + Vector3(0.0, 0.50, 0.0), b_pos + Vector3(0.0, 0.45, 0.0)):
			continue
		best_dist = d
		best_bait = bait_3d
	return best_bait


func _begin_bait_approach(bait: Node3D) -> void:
	if bait == null or not is_instance_valid(bait):
		return
	current_bait_target = bait
	current_target_player = null
	has_threat_pos = false
	lost_los_timer = 0.0
	sniff_suspicion = 0.0
	_investigate_timer = 0.0
	_bait_approach_timer = 0.0
	_set_state(State.BAIT_APPROACH)


func _process_bait_approach(delta: float) -> void:
	if current_bait_target == null or not is_instance_valid(current_bait_target) or not current_bait_target.is_inside_tree():
		current_bait_target = _find_nearest_sleep_bait()
		if current_bait_target == null:
			_set_state(State.PATROL)
			return
	if "is_consumed" in current_bait_target and bool(current_bait_target.get("is_consumed")):
		current_bait_target = _find_nearest_sleep_bait()
		if current_bait_target == null:
			_set_state(State.PATROL)
			return

	_bait_approach_timer += maxf(delta, 0.0)
	var self_pos: Vector3 = _safe_world_pos()
	var b_pos: Vector3 = current_bait_target.global_position
	if _bait_approach_timer >= 5.5 or _is_vertical_wall_between(self_pos + Vector3(0.0, 0.50, 0.0), b_pos + Vector3(0.0, 0.45, 0.0)):
		current_bait_target = null
		_bait_approach_timer = 0.0
		_set_state(State.PATROL)
		return

	var dist: float = _move_toward_point(b_pos, bait_trot_speed, delta)
	var dist_3d: float = self_pos.distance_to(b_pos)
	if dist <= 1.05 or dist_3d <= 1.15:
		consume_sleep_bait(current_bait_target)


func consume_sleep_bait(bait: Node3D) -> bool:
	if is_eliminated() or state == State.KNOCKED_OUT:
		return false
	var custom_sleep_dur: float = sleep_bait_duration_seconds
	var bait_played_sfx: bool = false
	if bait != null and is_instance_valid(bait):
		if "is_consumed" in bait and bool(bait.get("is_consumed")):
			return false
		if "sleep_duration_sec" in bait:
			custom_sleep_dur = maxf(float(bait.get("sleep_duration_sec")), 1.0)
		if bait.has_method("consume_bait"):
			var argc: int = _get_object_method_arg_count(bait, "consume_bait")
			if argc >= 1:
				bait.call("consume_bait", self)
			else:
				bait.call("consume_bait")
			bait_played_sfx = true
		elif bait.has_method("consume_by_dog"):
			bait.call("consume_by_dog", self)
		elif bait.has_method("on_eaten_by_dog"):
			bait.call("on_eaten_by_dog", self)
		else:
			if "is_consumed" in bait:
				bait.set("is_consumed", true)
			bait.visible = false
			bait.queue_free()
		if "is_consumed" in bait and not bool(bait.get("is_consumed")):
			bait.set("is_consumed", true)

	current_bait_target = null
	current_target_player = null
	has_threat_pos = false
	lost_los_timer = 0.0
	sniff_suspicion = 0.0
	sleep_timer = maxf(custom_sleep_dur, 1.0)
	_jaw_snap_timer = 0.35
	# Play sedative meat chomp SFX with ZERO NoiseBus emission!
	if not bait_played_sfx:
		_play_sfx_3d("meat_chomp_sleep", _safe_world_pos(), -1.5)
	_set_state(State.ASLEEP_BAITED)
	_record_tactical_counterplay("guard_dog_sleep")
	_sync_major_dog_state("sleep_meat")
	sleep_bait_eaten.emit(self, bait, sleep_timer)
	return true


func _record_tactical_counterplay(kind: String) -> void:
	if not is_inside_tree() or get_tree() == null or not is_network_authority():
		return
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs != null and gs.has_method("record_tactical_counterplay"):
		gs.call("record_tactical_counterplay", kind)


func _wake_from_sleep_bait() -> void:
	if state != State.ASLEEP_BAITED:
		return
	sleep_timer = 0.0
	sniff_suspicion = 0.0
	_set_state(State.PATROL)
	_sync_major_dog_state("")


## Bush & Open-Yard Player Detection Helpers

func _find_bush_hidden_player_in_sniff_range() -> Node3D:
	if not is_inside_tree():
		return null
	var self_pos: Vector3 = _safe_world_pos()
	var best_p: Node3D = null
	var best_d: float = bush_sniff_range
	for p: Node3D in _get_all_player_nodes():
		if _is_player_jailed(p) or _is_player_downed_crawling(p):
			continue
		if not _is_player_hiding_in_bush(p):
			continue
		var p_pos: Vector3 = p.global_position if p.is_inside_tree() else p.position
		var d: float = self_pos.distance_to(p_pos)
		if d <= best_d:
			if not _is_vertical_wall_between(self_pos + Vector3(0.0, 0.50, 0.0), p_pos + Vector3(0.0, 0.55, 0.0)):
				best_d = d
				best_p = p
	return best_p


func _is_player_hiding_in_bush(player: Node3D) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if not _is_player_hidden_in_spot(player):
		return false

	# Reject indoor wooden wardrobes/closets ("Tủ Gỗ", "Tủ Áo", "Closet")
	if "active_hiding_spot_label" in player:
		var lbl: String = String(player.get("active_hiding_spot_label")).to_lower()
		if lbl.contains("tủ") or lbl.contains("closet") or lbl.contains("wardrobe"):
			return false

	if is_inside_tree() and get_tree() != null:
		var p_pos: Vector3 = player.global_position if player.is_inside_tree() else player.position
		var nearest_spot: Node3D = null
		var nearest_d: float = 2.4
		for hs: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), "hiding_spot"):
			if hs is Node3D and is_instance_valid(hs):
				var hs3d: Node3D = hs as Node3D
				var d: float = p_pos.distance_to(hs3d.global_position)
				if d <= nearest_d:
					nearest_d = d
					nearest_spot = hs3d
		if nearest_spot != null:
			if "is_closet" in nearest_spot and bool(nearest_spot.get("is_closet")):
				return false
			if "cover_style" in nearest_spot and String(nearest_spot.get("cover_style")).to_lower() == "closet":
				return false
			var nm_low: String = nearest_spot.name.to_lower()
			if nm_low.contains("closet") or nm_low.contains("wardrobe"):
				return false
	return true


func _find_visible_open_yard_player() -> Node3D:
	if not is_inside_tree():
		return null
	var self_pos: Vector3 = _safe_world_pos()
	var best_p: Node3D = null
	var best_d: float = INF
	var wanted_now: int = _get_wanted_stars()

	for p: Node3D in _get_all_player_nodes():
		if _is_player_jailed(p) or _is_player_downed_crawling(p) or _is_player_hidden_in_spot(p):
			continue
		var p_pos: Vector3 = p.global_position if p.is_inside_tree() else p.position
		# Respect public sidewalk/road innocence at 0 Wanted Stars
		if wanted_now == 0 and absf(p_pos.x) <= 8.2 and self_pos.distance_to(p_pos) > 1.8:
			continue
		if _has_vision_to_open_player(p):
			var d: float = self_pos.distance_to(p_pos)
			if d < best_d:
				best_d = d
				best_p = p
	return best_p


func _has_vision_to_open_player(target: Node3D) -> bool:
	if target == null or not is_instance_valid(target) or is_incapacitated():
		return false
	var eye_pos: Vector3 = _safe_world_pos() + Vector3(0.0, 0.62, 0.0)
	var tgt_base: Vector3 = target.global_position if target.is_inside_tree() else target.position
	var crouching: bool = _is_player_crouching(target)
	var tgt_pt: Vector3 = tgt_base + Vector3(0.0, 0.50 if crouching else 0.72, 0.0)
	var to_tgt: Vector3 = tgt_pt - eye_pos
	var dist: float = to_tgt.length()
	var eff_range: float = vision_range * (0.65 if crouching else 1.0)
	if dist > eff_range:
		return false
	if dist >= 0.95 and visual_root != null:
		var fwd_basis: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
		var flat_fwd: Vector3 = Vector3(-fwd_basis.z.x, 0.0, -fwd_basis.z.z)
		var flat_to: Vector3 = Vector3(to_tgt.x, 0.0, to_tgt.z)
		if flat_fwd.length_squared() > 0.0004 and flat_to.length_squared() > 0.0004:
			if flat_fwd.normalized().dot(flat_to.normalized()) < cos(deg_to_rad(vision_fov_deg * 0.5)):
				return false
	return not _is_ray_blocked_by_cover(eye_pos, tgt_pt)


## Weapon Hitbox Handling (Standing, Asleep-Baited & Knocked-Out GDD Rules)

func take_weapon_hit(hit_info: Dictionary = {}) -> Dictionary:
	_ensure_structure()
	sync_hitboxes_to_visuals()
	var hit_pos_var: Variant = hit_info.get("position", hit_info.get("hit_pos", null))
	if hit_pos_var is Vector3 and head_hitbox != null:
		var hp_vec: Vector3 = hit_pos_var as Vector3
		var head_wpos: Vector3 = head_hitbox.global_position if head_hitbox.is_inside_tree() else (_safe_world_pos() + head_hitbox.position)
		if hp_vec.distance_to(head_wpos) <= 0.30:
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
	if _vehicle_impact_cooldown > 0.0:
		return {
			"handled": true,
			"cooldown": true,
			"state": state,
			"knocked_out": is_knocked_out(),
			"eliminated": is_eliminated(),
		}

	if vehicle_node is PhysicsBody3D and is_instance_valid(vehicle_node):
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

	if should_forward_client_action_to_host():
		_vehicle_impact_cooldown = 0.45
		if _can_send_rpc():
			_rpc_request_dog_vehicle_impact.rpc_id(1, impulse, damage, by_peer_id)
		return {
			"handled": true,
			"forwarded_to_host": true,
			"by_peer_id": by_peer_id,
		}

	return _apply_dog_vehicle_impact_authoritative(impulse, damage, by_peer_id)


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


func _apply_dog_vehicle_impact_authoritative(
	impulse: Vector3,
	damage: float,
	by_peer_id: int
) -> Dictionary:
	_ensure_structure()
	_vehicle_impact_cooldown = 0.45
	_hit_flinch_timer = 0.22
	var pos: Vector3 = _safe_world_pos()
	var horiz := Vector3(impulse.x, 0.0, impulse.z)
	if horiz.length_squared() < 0.04:
		var fb: Basis = global_transform.basis if is_inside_tree() else transform.basis
		var fallback_dir := Vector3(fb.z.x, 0.0, fb.z.z)
		horiz = (fallback_dir.normalized() if fallback_dir.length_squared() > 0.001 else Vector3.BACK) * 5.0
	var up_y: float = maxf(impulse.y, clampf(horiz.length() * 0.34, 1.20, 2.25))
	var launch_impulse := Vector3(horiz.x, up_y, horiz.z)
	var eff_dmg: float = maxf(damage, 0.0)
	var was_active: bool = state not in [State.KNOCKED_OUT, State.ELIMINATED]

	if is_inside_tree():
		var sfx: Node = get_tree().root.get_node_or_null("SfxManager")
		if sfx != null and "sfx_streams" in sfx and (sfx.get("sfx_streams") as Dictionary).has("vehicle_npc_impact"):
			_play_sfx_3d("vehicle_npc_impact", pos, 0.5)
	_play_sfx_3d("ragdoll_body_thud", pos, -0.5)

	if is_eliminated():
		_apply_impulse(launch_impulse * 0.65)
	elif state == State.KNOCKED_OUT:
		if eff_dmg >= 135.0 and horiz.length() >= 10.5:
			eliminate_dog(launch_impulse, by_peer_id, "vehicle_bumper")
		else:
			ko_recovery_timer = maxf(ko_recovery_timer, ko_duration_seconds)
			_apply_impulse(launch_impulse * 0.75)
	else:
		_play_sfx_3d("dog_growl", pos, -1.0)
		if eff_dmg >= 165.0:
			eliminate_dog(launch_impulse, by_peer_id, "vehicle_bumper")
		elif eff_dmg >= 25.0 or horiz.length() >= 2.4:
			knockout_dog(launch_impulse, ko_duration_seconds, by_peer_id, "vehicle_bumper")
		else:
			apply_non_lethal_stun_damage(maxf(eff_dmg, 45.0), launch_impulse, by_peer_id, "vehicle_bumper")

	if is_inside_tree():
		var nb: Node = get_tree().root.get_node_or_null("NoiseBus")
		if nb != null and nb.has_method("emit_noise"):
			nb.call("emit_noise", pos, 18.0, "vehicle_impact", by_peer_id)

	var stars_after: int = _get_wanted_stars()
	if was_active and is_inside_tree() and is_network_authority():
		var gs: Node = get_tree().root.get_node_or_null("GameSession")
		if gs != null:
			if gs.has_method("record_heist_stat"):
				gs.call("record_heist_stat", "times_spotted", 1.0)
			if is_eliminated():
				if gs.has_method("add_wanted_stars"):
					gs.call("add_wanted_stars", 3)
				elif gs.has_method("set_wanted_stars"):
					gs.call("set_wanted_stars", 3)
			elif stars_after < 2:
				if gs.has_method("add_wanted_stars"):
					gs.call("add_wanted_stars", 1)
				elif gs.has_method("set_wanted_stars"):
					gs.call("set_wanted_stars", mini(stars_after + 1, 2))
			stars_after = _get_wanted_stars()
		for grp_name: String in ["police_station", "wanted_spawner", "police_interceptor"]:
			for node: Node in get_tree().get_nodes_in_group(grp_name):
				if node.has_method("on_police_incident_reported"):
					node.call("on_police_incident_reported", pos, stars_after, is_eliminated())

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


func receive_hitbox_weapon_hit(
	hit_info: Dictionary,
	weapon_id: String,
	effective_is_head: bool,
	attacker_peer_id: int,
	impulse: Vector3,
	shot_id: int,
	knockout_on_standing: bool,
	lethal_on_knocked_out: bool,
	is_lethal: bool,
	headshot_oneshot: bool,
	raw_damage: float
) -> Dictionary:
	var is_ranged_hit: bool = (
		bool(hit_info.get("is_ranged", false))
		or weapon_id in ["silenced_pistol", "ak47", "barrett_50cal"]
	)
	var is_heavy_swing: bool = (
		not is_ranged_hit
		and bool(hit_info.get("is_heavy_swing", hit_info.get("heavy_swing", hit_info.get("is_charged_heavy", false))))
	)
	var is_backstab: bool = false
	if not is_ranged_hit:
		if hit_info.has("is_backstab") or hit_info.has("backstab"):
			is_backstab = bool(hit_info.get("is_backstab", hit_info.get("backstab", false)))
		elif hit_info.get("attacker_pos", null) is Vector3:
			is_backstab = is_unaware_for_backstab(hit_info["attacker_pos"] as Vector3)

	if not bool(hit_info.get("_from_network_rpc", false)) and should_forward_client_action_to_host():
		if _can_send_rpc():
			var client_raw_dmg: float = float(hit_info["damage"]) if hit_info.has("damage") else -1.0
			_rpc_apply_client_weapon_hit.rpc_id(
				1,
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

	if shot_id >= 0 and _recent_shot_ids.has(shot_id):
		return {
			"handled": true,
			"duplicate_shot": true,
			"weapon_id": weapon_id,
			"is_head": effective_is_head,
			"state": state,
			"eliminated": is_eliminated(),
			"knocked_out": is_knocked_out(),
		}
	if shot_id >= 0:
		_recent_shot_ids.append(shot_id)
		if _recent_shot_ids.size() > 16:
			_recent_shot_ids.pop_front()

	if is_eliminated():
		_apply_impulse(impulse * 0.4)
		return {
			"handled": true,
			"already_eliminated": true,
			"weapon_id": weapon_id,
			"is_head": effective_is_head,
			"state": state,
			"eliminated": true,
			"knocked_out": false,
		}

	var was_already_ko: bool = (state == State.KNOCKED_OUT)
	if was_already_ko:
		is_backstab = false
	_hit_flinch_timer = 0.18

	var combat_mult: float = 1.0
	if not is_ranged_hit:
		if hit_info.has("damage_multiplier"):
			combat_mult = maxf(float(hit_info["damage_multiplier"]), 0.1)
		else:
			combat_mult = (1.40 if is_heavy_swing else 1.0) * (1.60 if is_backstab else 1.0)

	match weapon_id:
		"hammer":
			if was_already_ko:
				eliminate_dog(impulse, attacker_peer_id, weapon_id)
			else:
				knockout_dog(impulse, ko_duration_seconds, attacker_peer_id, weapon_id)
		"barrett_50cal", "katana":
			eliminate_dog(impulse, attacker_peer_id, weapon_id)
		"silenced_pistol", "ak47":
			if effective_is_head:
				eliminate_dog(impulse, attacker_peer_id, weapon_id)
			else:
				apply_lethal_damage(50.0, impulse, attacker_peer_id, weapon_id)
		"axe":
			apply_lethal_damage(maxf(raw_damage, 75.0 * combat_mult), impulse, attacker_peer_id, weapon_id)
		"knife":
			apply_lethal_damage((68.0 if effective_is_head else 34.0) * combat_mult, impulse, attacker_peer_id, weapon_id)
		"fists":
			apply_non_lethal_stun_damage((34.0 if effective_is_head else 25.0) * combat_mult, impulse, attacker_peer_id, weapon_id)
		"bat", "pan", "crowbar":
			var unspotted_dog: bool = (is_backstab and state != State.BARK_CHASE)
			if knockout_on_standing or state == State.ASLEEP_BAITED or unspotted_dog:
				knockout_dog(impulse, ko_duration_seconds, attacker_peer_id, weapon_id)
			else:
				var base_blunt: float = maxf(raw_damage, 50.0 * combat_mult)
				apply_non_lethal_stun_damage(maxf(base_blunt, 62.5 * combat_mult) if effective_is_head else base_blunt, impulse, attacker_peer_id, weapon_id)
		_:
			if knockout_on_standing and lethal_on_knocked_out:
				if was_already_ko:
					eliminate_dog(impulse, attacker_peer_id, weapon_id)
				else:
					knockout_dog(impulse, ko_duration_seconds, attacker_peer_id, weapon_id)
			elif is_lethal:
				if effective_is_head and headshot_oneshot:
					eliminate_dog(impulse, attacker_peer_id, weapon_id)
				else:
					var scaled_raw: float = raw_damage if hit_info.has("damage") else (raw_damage * combat_mult)
					apply_lethal_damage(scaled_raw, impulse, attacker_peer_id, weapon_id)
			elif knockout_on_standing:
				knockout_dog(impulse, ko_duration_seconds, attacker_peer_id, weapon_id)
			else:
				var stun_base: float = raw_damage if hit_info.has("damage") else (raw_damage * combat_mult)
				apply_non_lethal_stun_damage(stun_base * (1.25 if effective_is_head else 1.0), impulse, attacker_peer_id, weapon_id)

	if not is_incapacitated() and (is_heavy_swing or is_backstab):
		apply_combat_stagger(
			1.18 if is_heavy_swing else 1.00,
			0.72 if is_heavy_swing else 0.65,
			impulse * 0.55,
			0.0
		)

	return {
		"handled": true,
		"weapon_id": weapon_id,
		"is_head": effective_is_head,
		"is_backstab": is_backstab,
		"is_heavy_swing": is_heavy_swing,
		"staggered": is_combat_staggered(),
		"state": state,
		"hp": hp,
		"ko_hp": ko_hp,
		"blocked_by_armor": false,
		"eliminated": is_eliminated(),
		"knocked_out": is_knocked_out(),
	}


func apply_non_lethal_stun_damage(
	stun_amount: float,
	impulse: Vector3 = Vector3.ZERO,
	attacker_peer_id: int = -1,
	weapon_id: String = ""
) -> void:
	if is_eliminated():
		return
	_play_sfx_3d("hit_ko_thud", _safe_world_pos(), -2.5)
	if state == State.KNOCKED_OUT:
		ko_recovery_timer = maxf(ko_recovery_timer, ko_duration_seconds)
		_apply_impulse(impulse * 0.45)
		return
	ko_hp = maxf(0.0, ko_hp - maxf(stun_amount, 0.0))
	if ko_hp <= 0.0:
		knockout_dog(impulse, ko_duration_seconds, attacker_peer_id, weapon_id)
	else:
		if state == State.ASLEEP_BAITED:
			sleep_timer = 0.0
			_set_state(State.PATROL)
		apply_combat_stagger(
			0.95 if stun_amount >= 50.0 else 0.75,
			0.65 if stun_amount >= 50.0 else 0.54,
			impulse * 0.45,
			0.0
		)
		_aggro_attacker_peer(attacker_peer_id)


func apply_lethal_damage(
	dmg_amount: float,
	impulse: Vector3 = Vector3.ZERO,
	attacker_peer_id: int = -1,
	weapon_id: String = ""
) -> void:
	if is_eliminated():
		return
	_play_sfx_3d("hit_blade", _safe_world_pos(), -2.5)
	hp = maxf(0.0, hp - maxf(dmg_amount, 0.0))
	if hp <= 0.0:
		eliminate_dog(impulse, attacker_peer_id, weapon_id)
	else:
		if state == State.ASLEEP_BAITED:
			sleep_timer = 0.0
			_set_state(State.PATROL)
		apply_combat_stagger(
			1.02 if dmg_amount >= 50.0 else 0.78,
			0.68 if dmg_amount >= 50.0 else 0.55,
			impulse * 0.48,
			0.0
		)
		_aggro_attacker_peer(attacker_peer_id)


func knockout_dog(
	impulse: Vector3 = Vector3.ZERO,
	duration: float = 65.0,
	_attacker_peer_id: int = -1,
	weapon_id: String = ""
) -> void:
	if is_eliminated():
		return
	ko_hp = 0.0
	sleep_timer = 0.0
	sniff_suspicion = 0.0
	current_bait_target = null
	current_target_player = null
	ko_recovery_timer = maxf(duration, 0.1)
	_downed_wall_bounced = false
	_hit_stagger_timer = 0.0
	_hit_stagger_vel = Vector3.ZERO
	_combat_stagger_timer = 0.0
	_combat_stagger_slow_ratio = 0.0
	if impulse.length_squared() > 0.001:
		_last_downed_impulse = impulse
	_play_sfx_3d("hit_ko_thud", _safe_world_pos(), -1.5)
	_set_state(State.KNOCKED_OUT)
	_ensure_ko_dizzy_stars()
	_update_ko_dizzy_stars(0.0)
	_apply_impulse(impulse)
	_trigger_dog_downed_settle_bounce()
	_record_dog_violence("npc_ko", "npcs_knocked_out")
	_sync_major_dog_state(weapon_id)
	dog_knocked_out.emit(self, ko_recovery_timer)


func eliminate_dog(
	impulse: Vector3 = Vector3.ZERO,
	_attacker_peer_id: int = -1,
	weapon_id: String = ""
) -> void:
	if is_eliminated():
		return
	hp = 0.0
	ko_hp = 0.0
	sleep_timer = 0.0
	ko_recovery_timer = 0.0
	sniff_suspicion = 0.0
	current_bait_target = null
	current_target_player = null
	_downed_wall_bounced = false
	_hit_stagger_timer = 0.0
	_hit_stagger_vel = Vector3.ZERO
	_combat_stagger_timer = 0.0
	_combat_stagger_slow_ratio = 0.0
	_free_ko_dizzy_stars()
	if impulse.length_squared() > 0.001:
		_last_downed_impulse = impulse
	_play_sfx_3d("hit_blade", _safe_world_pos(), -1.5)
	_set_state(State.ELIMINATED)
	_apply_impulse(impulse)
	_trigger_dog_downed_settle_bounce()
	_record_dog_violence("npc_killed", "npcs_eliminated")
	_sync_major_dog_state(weapon_id)
	dog_eliminated.emit(self, weapon_id)


func _record_dog_violence(violence_kind: String, fallback_stat: String) -> void:
	if not is_inside_tree() or get_tree() == null or not is_network_authority():
		return
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs == null:
		return
	if gs.has_method("record_violence_or_destruction"):
		gs.call("record_violence_or_destruction", violence_kind, 1)
	elif gs.has_method("record_heist_stat"):
		gs.call("record_heist_stat", fallback_stat, 1.0)


func _recover_from_knockout() -> void:
	if state != State.KNOCKED_OUT:
		return
	ko_hp = max_ko_hp
	ko_recovery_timer = 0.0
	_set_state(State.PATROL)
	_sync_major_dog_state("")


func _aggro_attacker_peer(attacker_peer_id: int) -> void:
	if is_incapacitated():
		return
	for p: Node3D in _get_all_player_nodes():
		var pid: int = int(p.get("peer_id")) if ("peer_id" in p and p.get("peer_id") != null) else 1
		if pid == attacker_peer_id and not _is_player_jailed(p):
			_trigger_bark_alert_and_pounce(p, false)
			return
	if state == State.ASLEEP_BAITED:
		_set_state(State.PATROL)


func apply_ac_sleep_gas(_duration: float = 60.0) -> bool:
	# Yard dogs patrol outdoors and are unaffected by indoor AC duct gas
	return false


func is_asleep_baited() -> bool:
	return state == State.ASLEEP_BAITED


func is_knocked_out() -> bool:
	return state == State.KNOCKED_OUT


func is_eliminated() -> bool:
	return state == State.ELIMINATED


func is_incapacitated() -> bool:
	return state in [State.ASLEEP_BAITED, State.KNOCKED_OUT, State.ELIMINATED]


func is_incapacitated_non_lethal() -> bool:
	return state in [State.ASLEEP_BAITED, State.KNOCKED_OUT]


func get_sniff_suspicion_ratio() -> float:
	return clampf(sniff_suspicion, 0.0, 1.0)


func get_suspicion_ratio() -> float:
	return get_sniff_suspicion_ratio()


func is_combat_staggered() -> bool:
	return _combat_stagger_timer > 0.0 and not is_incapacitated()


func get_combat_stagger_speed_multiplier() -> float:
	if _combat_stagger_timer <= 0.0 or is_incapacitated():
		return 1.0
	var fade: float = clampf(_combat_stagger_timer / maxf(_combat_stagger_duration, 0.15), 0.35, 1.0)
	return clampf(1.0 - (_combat_stagger_slow_ratio * fade), 0.22, 1.0)


func is_unaware_for_backstab(attacker_pos: Vector3 = Vector3.INF, _weapon_id: String = "") -> bool:
	if state in [State.BARK_CHASE, State.KNOCKED_OUT, State.ELIMINATED] or current_target_player != null or sniff_suspicion >= 0.85:
		return false
	if state == State.ASLEEP_BAITED:
		return true
	var self_pos: Vector3 = _safe_world_pos()
	var dog_fwd: Vector3 = Vector3.FORWARD
	if visual_root != null:
		var b: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
		var f := Vector3(-b.z.x, 0.0, -b.z.z)
		if f.length_squared() > 0.0004:
			dog_fwd = f.normalized()
	if attacker_pos != Vector3.INF:
		var to_att := Vector3(attacker_pos.x - self_pos.x, 0.0, attacker_pos.z - self_pos.z)
		if to_att.length_squared() > 0.0004:
			var to_att_dir: Vector3 = to_att.normalized()
			if dog_fwd.dot(to_att_dir) <= 0.08:
				return true
			if sniff_suspicion < 0.65 and dog_fwd.dot(to_att_dir) < cos(deg_to_rad(vision_fov_deg * 0.5)):
				return true
			return false
	return sniff_suspicion < 0.55


func can_be_backstabbed(attacker_pos: Vector3 = Vector3.INF, weapon_id: String = "") -> bool:
	return is_unaware_for_backstab(attacker_pos, weapon_id)


func apply_combat_stagger(
	duration: float = 0.85,
	slow_ratio: float = 0.60,
	knockback_dir: Vector3 = Vector3.ZERO,
	_interrupt_call_sec: float = 0.0
) -> Dictionary:
	if state in [State.KNOCKED_OUT, State.ELIMINATED]:
		return {"handled": false, "incapacitated": true}
	if state == State.ASLEEP_BAITED:
		sleep_timer = 0.0
		_set_state(State.PATROL)
	_visual_pose_settled = false
	var eff_dur: float = clampf(duration, 0.15, 2.50)
	var eff_slow: float = clampf(slow_ratio, 0.25, 0.85)
	_combat_stagger_timer = maxf(_combat_stagger_timer, eff_dur)
	_combat_stagger_duration = maxf(_combat_stagger_duration, eff_dur)
	_combat_stagger_slow_ratio = maxf(_combat_stagger_slow_ratio, eff_slow)
	_hit_flinch_timer = maxf(_hit_flinch_timer, 0.24)
	bite_cooldown_timer = maxf(bite_cooldown_timer, minf(eff_dur * 0.55, 0.65))

	var flat_kb := Vector3(knockback_dir.x, 0.0, knockback_dir.z)
	if flat_kb.length_squared() > 0.0004:
		_apply_dog_hit_stagger(flat_kb)
		if visual_root != null:
			var b: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
			var right := Vector3(b.x.x, 0.0, b.x.z)
			_stumble_lean_roll = -1.0 if (right.length_squared() > 0.0004 and right.normalized().dot(flat_kb.normalized()) > 0.0) else 1.0
	else:
		_stumble_lean_roll = -_stumble_lean_roll

	if _can_send_rpc() and multiplayer.is_server():
		_rpc_sync_dog_combat_stagger.rpc(eff_dur, eff_slow, flat_kb)

	combat_stagger_applied.emit(self, eff_dur, eff_slow)
	return {
		"handled": true,
		"staggered": true,
		"duration": eff_dur,
		"slow_ratio": eff_slow,
		"call_interrupted": false,
	}


func receive_shove_impact(
	shove_dir: Vector3,
	attacker_peer_id: int = 1,
	from_behind: bool = false
) -> Dictionary:
	if state in [State.KNOCKED_OUT, State.ELIMINATED]:
		_apply_impulse(shove_dir * 2.0)
		return {"handled": true, "already_incapacitated": true, "state": state}

	if should_forward_client_action_to_host():
		if _can_send_rpc():
			_rpc_request_dog_shove_impact.rpc_id(1, shove_dir, attacker_peer_id, from_behind)
		return {"handled": true, "forwarded_to_host": true}

	var flat_dir := Vector3(shove_dir.x, 0.0, shove_dir.z)
	if flat_dir.length_squared() < 0.0004:
		flat_dir = Vector3.BACK
	else:
		flat_dir = flat_dir.normalized()

	var eff_behind: bool = from_behind
	if not eff_behind and visual_root != null:
		var b: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
		var dog_fwd := Vector3(-b.z.x, 0.0, -b.z.z)
		if dog_fwd.length_squared() > 0.0004 and dog_fwd.normalized().dot(flat_dir) >= 0.15:
			eff_behind = true

	var pos: Vector3 = _safe_world_pos()
	if state == State.ASLEEP_BAITED:
		sleep_timer = 0.0
		_set_state(State.PATROL)

	_play_sfx_3d("shove_thud", pos, -1.0)
	_play_sfx_3d("dog_growl", pos, -2.0)

	var stag_dur: float = 1.45 if eff_behind else 1.15
	var slow_r: float = 0.75 if eff_behind else 0.70
	var kb_mag: float = 1.25 if eff_behind else 1.10
	apply_combat_stagger(stag_dur, slow_r, flat_dir * kb_mag, 0.0)
	ko_hp = maxf(1.0, ko_hp - (16.0 if eff_behind else 11.0))
	_aggro_attacker_peer(attacker_peer_id)

	shove_impact_received.emit(self, flat_dir, attacker_peer_id, eff_behind)
	return {
		"handled": true,
		"staggered": true,
		"from_behind": eff_behind,
		"stagger_duration": stag_dur,
		"slow_ratio": slow_r,
		"call_interrupted": false,
		"state": state,
		"knocked_out": is_knocked_out(),
	}


func apply_shove_impact(
	shove_dir: Vector3,
	attacker_peer_id: int = 1,
	from_behind: bool = false
) -> Dictionary:
	return receive_shove_impact(shove_dir, attacker_peer_id, from_behind)


func can_be_pickpocketed_by(_player: Node = null, _max_distance: float = 1.90) -> bool:
	return false


func can_be_pickpocketed(_player: Node = null) -> bool:
	return false


func on_drone_spotted(drone_or_pos: Variant = null, max_spot_range: float = 3.8) -> bool:
	if is_incapacitated() or _drone_spot_cooldown > 0.0:
		return false
	var drone_pos: Vector3 = Vector3.INF
	if drone_or_pos is Vector3:
		drone_pos = drone_or_pos as Vector3
	elif drone_or_pos is Node3D and is_instance_valid(drone_or_pos):
		var d3d: Node3D = drone_or_pos as Node3D
		drone_pos = d3d.global_position if d3d.is_inside_tree() else d3d.position
	if drone_pos == Vector3.INF:
		return false
	var eye_pos: Vector3 = _safe_world_pos() + Vector3(0.0, 0.62, 0.0)
	var to_d: Vector3 = drone_pos - eye_pos
	var dist: float = to_d.length()
	if dist > maxf(max_spot_range, 0.5):
		return false
	if dist >= 0.85 and visual_root != null:
		var b: Basis = visual_root.global_transform.basis if visual_root.is_inside_tree() else (transform.basis * visual_root.transform.basis)
		var flat_fwd := Vector3(-b.z.x, 0.0, -b.z.z)
		var flat_to := Vector3(to_d.x, 0.0, to_d.z)
		if flat_fwd.length_squared() > 0.0004 and flat_to.length_squared() > 0.0004:
			if flat_fwd.normalized().dot(flat_to.normalized()) < cos(deg_to_rad(vision_fov_deg * 0.5)):
				return false
	if _is_ray_blocked_by_cover(eye_pos, drone_pos):
		return false
	_drone_spot_cooldown = 3.5
	sniff_suspicion = maxf(sniff_suspicion, 0.72)
	_play_growl_warning()
	if state == State.PATROL:
		_investigate_pos = Vector3(drone_pos.x, _safe_world_pos().y, drone_pos.z)
		_investigate_timer = 6.0
		_face_world_point(drone_pos, 14.0, 0.16)
	_update_suspicion_billboard()
	drone_spotted.emit(self, drone_pos)
	return true


func on_drone_sonic_chirp(chirp_pos: Vector3, radius: float = 14.0, _drone_owner_peer_id: int = 1) -> bool:
	if state in [State.KNOCKED_OUT, State.ELIMINATED, State.BARK_CHASE] or radius <= 0.0:
		return false
	var self_pos: Vector3 = _safe_world_pos()
	var dist: float = self_pos.distance_to(chirp_pos)
	var eff_rad: float = radius * (0.60 if _is_vertical_wall_between(self_pos + Vector3(0.0, 0.55, 0.0), chirp_pos + Vector3(0.0, 0.55, 0.0)) else 1.0)
	if dist > eff_rad or _spawn_origin.distance_to(chirp_pos) > yard_leash_distance + 4.0:
		return false
	if state == State.ASLEEP_BAITED:
		sleep_timer = 0.0
		_set_state(State.PATROL)
	_investigate_pos = Vector3(chirp_pos.x, self_pos.y, chirp_pos.z)
	_investigate_timer = 6.5
	sniff_suspicion = maxf(sniff_suspicion, 0.42)
	_play_growl_warning()
	_face_world_point(chirp_pos, 12.0, 0.16)
	_update_suspicion_billboard()
	drone_sonic_chirp_heard.emit(self, chirp_pos)
	return true


func get_routine_intel_summary() -> Dictionary:
	var st_label: String = "Tuần sân cảnh giới"
	match state:
		State.SNIFFING_BUSH:
			st_label = "Đang đánh hơi bụi cây"
		State.BAIT_APPROACH:
			st_label = "Đang tiến tới bả thịt"
		State.ASLEEP_BAITED:
			st_label = "Đang ngủ mê bả thịt"
		State.BARK_CHASE:
			st_label = "Đang sủa báo động & truy đuổi!"
		State.KNOCKED_OUT:
			st_label = "Đã bị đánh ngất"
		State.ELIMINATED:
			st_label = "Đã bị hạ gục"
	var sched: String = "Tuần sân 21:00-07:00 | Đánh hơi bụi cây 3.8m | Mê bả thịt 75s"
	var line: String = "%s [Chó Nghiệp Vụ] — %s | %s" % [npc_display_name_vi, st_label, sched]
	return {
		"npc_name_vi": npc_display_name_vi,
		"role_id": "guard_dog",
		"role_label_vi": "Chó Nghiệp Vụ",
		"state_id": int(state),
		"state_label_vi": st_label,
		"schedule_vi": sched,
		"pocket_intel_vi": "Không có túi đồ (Khắc chế bằng Bả Thịt Gây Mê)",
		"can_pickpocket": false,
		"has_been_pickpocketed": false,
		"has_riot_armor": false,
		"summary_line_vi": line,
		"intel_card_text": line,
		"routine_summary": line,
	}


func get_routine_intel_text() -> String:
	return String(get_routine_intel_summary().get("intel_card_text", ""))


func are_ko_dizzy_stars_visible() -> bool:
	return _ko_stars_root != null and is_instance_valid(_ko_stars_root) and _ko_stars_root.visible


func _ensure_ko_dizzy_stars() -> void:
	if _ko_stars_root != null and is_instance_valid(_ko_stars_root):
		return
	_ko_stars_root = Node3D.new()
	_ko_stars_root.name = "KODizzyStars"
	_ko_stars_root.position = Vector3(0.0, 0.46, 0.0)
	_ko_stars_root.visible = false
	add_child(_ko_stars_root)

	var star_mat := StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.albedo_color = Color(1.0, 0.88, 0.24, 0.92)
	star_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	star_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var star_box := BoxMesh.new()
	star_box.size = Vector3(0.050, 0.050, 0.015)

	for i: int in range(3):
		var star_mi := MeshInstance3D.new()
		star_mi.name = "KOStar%d" % i
		star_mi.mesh = star_box
		star_mi.material_override = star_mat
		star_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		star_mi.visibility_range_end = 22.0
		star_mi.visibility_range_end_margin = 2.0
		star_mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		var ang: float = float(i) * (TAU / 3.0)
		star_mi.position = Vector3(cos(ang) * 0.19, sin(ang * 2.0) * 0.018, sin(ang) * 0.19)
		star_mi.rotation = Vector3(deg_to_rad(25.0), ang, deg_to_rad(45.0))
		_ko_stars_root.add_child(star_mi)


func _update_ko_dizzy_stars(delta: float) -> void:
	var show_stars: bool = (state == State.KNOCKED_OUT and not is_hidden_in_cover)
	if not show_stars:
		if _ko_stars_root != null and is_instance_valid(_ko_stars_root):
			_ko_stars_root.visible = false
		return
	_ensure_ko_dizzy_stars()
	if _ko_stars_root == null or not is_instance_valid(_ko_stars_root):
		return
	_ko_stars_root.visible = true
	if head_hitbox != null and head_hitbox.is_inside_tree() and is_inside_tree():
		var local_hd: Vector3 = to_local(head_hitbox.global_position)
		_ko_stars_root.position = Vector3(local_hd.x, maxf(local_hd.y + 0.24, 0.34), local_hd.z)
	else:
		_ko_stars_root.position = Vector3(0.0, 0.46, 0.0)
	_ko_stars_phase = fmod(_ko_stars_phase + maxf(delta, 0.0) * 3.1, TAU)
	_ko_stars_root.rotation.y = _ko_stars_phase


func _free_ko_dizzy_stars() -> void:
	if _ko_stars_root != null and is_instance_valid(_ko_stars_root):
		if _ko_stars_root.get_parent() != null:
			_ko_stars_root.get_parent().remove_child(_ko_stars_root)
		_ko_stars_root.free()
	_ko_stars_root = null


## Ping Highlight, Procedural 4-Leg Trot + Tail Wag, Curled Sleep & Hitbox Sync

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
		_ping_overlay_material.grow_amount = 0.026
	if visual_root != null:
		_apply_overlay_recursive(visual_root, _ping_overlay_material)


func _clear_ping_overlay() -> void:
	is_ping_highlighted = false
	if visual_root != null:
		_apply_overlay_recursive(visual_root, null)


func _apply_overlay_recursive(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_overlay = mat
	for ch: Node in node.get_children():
		_apply_overlay_recursive(ch, mat)


func _update_sleep_visuals() -> void:
	var asleep_bait: bool = (state == State.ASLEEP_BAITED)
	var downed_weapon: bool = state in [State.KNOCKED_OUT, State.ELIMINATED]
	if sleep_indicator_label != null:
		sleep_indicator_label.visible = asleep_bait
	if visual_root != null:
		if asleep_bait:
			visual_root.position.y = -0.16
			visual_root.rotation.x = deg_to_rad(6.0)
			visual_root.rotation.z = deg_to_rad(68.0)
		elif downed_weapon:
			var side_s: float = -1.0 if _last_downed_impulse.x >= 0.0 else 1.0
			var kb_flat: Vector3 = Vector3(_last_downed_impulse.x, 0.0, _last_downed_impulse.z)
			if kb_flat.length_squared() > 0.04:
				visual_root.rotation.y = atan2(-kb_flat.x, -kb_flat.z) - rotation.y + deg_to_rad(14.0 * side_s)
			visual_root.position.y = -0.18
			visual_root.rotation.x = deg_to_rad(5.0 * side_s)
			visual_root.rotation.z = deg_to_rad(84.0 * side_s)
		else:
			visual_root.position.y = 0.0
			visual_root.rotation.x = 0.0
			visual_root.rotation.z = 0.0


func _trigger_dog_downed_settle_bounce() -> void:
	if _downed_settle_tween != null and _downed_settle_tween.is_valid():
		_downed_settle_tween.kill()
		_downed_settle_tween = null
	if is_inside_tree() and get_tree() != null and visual_root != null:
		_downed_settle_tween = create_tween()
		_downed_settle_tween.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		_downed_settle_tween.tween_method(func(y_val: float) -> void:
			if visual_root != null and state in [State.KNOCKED_OUT, State.ELIMINATED]:
				visual_root.position.y = y_val
				sync_hitboxes_to_visuals()
		, -0.06, -0.18, 0.18)


func _animate_sleep_glyphs(delta: float) -> void:
	if sleep_indicator_label == null or not sleep_indicator_label.visible:
		return
	_sleep_bob_time += delta
	sleep_indicator_label.position.y = 0.78 + sin(_sleep_bob_time * 2.1) * 0.045
	if _sleep_z_small_1 != null:
		_sleep_z_small_1.position.y = 0.15 + sin(_sleep_bob_time * 2.1 + 1.1) * 0.028
	if _sleep_z_small_2 != null:
		_sleep_z_small_2.position.y = 0.28 + sin(_sleep_bob_time * 2.1 + 2.2) * 0.032


func _update_procedural_dog_pose(delta: float, horiz_spd: float) -> void:
	if _dog_torso == null and _leg_fl == null:
		_cache_rig_nodes()

	if state == State.ASLEEP_BAITED:
		if _dog_head != null:
			_dog_head.rotation = _get_rest_rot(_dog_head) + Vector3(deg_to_rad(14.0), deg_to_rad(28.0), 0.0)
		if _dog_jaw != null:
			_dog_jaw.rotation = _get_rest_rot(_dog_jaw)
		for leg: Node3D in [_leg_fl, _leg_fr, _leg_rl, _leg_rr]:
			if leg != null:
				leg.rotation = _get_rest_rot(leg) + Vector3(deg_to_rad(24.0), 0.0, 0.0)
		if _tail != null:
			_tail.rotation = _get_rest_rot(_tail) + Vector3(deg_to_rad(-22.0), 0.0, 0.0)
		return

	if state in [State.KNOCKED_OUT, State.ELIMINATED]:
		var side_s: float = -1.0 if _last_downed_impulse.x >= 0.0 else 1.0
		if _dog_torso != null:
			_dog_torso.rotation = _get_rest_rot(_dog_torso) + Vector3(deg_to_rad(4.0), deg_to_rad(7.5 * side_s), deg_to_rad(5.0 * side_s))
		if _dog_head != null:
			_dog_head.rotation = _get_rest_rot(_dog_head) + Vector3(deg_to_rad(-12.0), deg_to_rad(-22.0 * side_s), deg_to_rad(8.0 * side_s))
		if _dog_jaw != null:
			_dog_jaw.rotation = _get_rest_rot(_dog_jaw) + Vector3(deg_to_rad(-10.0), 0.0, 0.0)
		if _leg_fl != null:
			_leg_fl.rotation = _get_rest_rot(_leg_fl) + Vector3(deg_to_rad(-34.0), 0.0, deg_to_rad(16.0))
		if _leg_fr != null:
			_leg_fr.rotation = _get_rest_rot(_leg_fr) + Vector3(deg_to_rad(26.0), 0.0, deg_to_rad(-18.0))
		if _leg_rl != null:
			_leg_rl.rotation = _get_rest_rot(_leg_rl) + Vector3(deg_to_rad(22.0), 0.0, deg_to_rad(14.0))
		if _leg_rr != null:
			_leg_rr.rotation = _get_rest_rot(_leg_rr) + Vector3(deg_to_rad(-30.0), 0.0, deg_to_rad(-14.0))
		if _tail != null:
			_tail.rotation = _get_rest_rot(_tail) + Vector3(deg_to_rad(-18.0), 0.0, deg_to_rad(20.0 * side_s))
		return

	# 1. Diagonal 4-Leg Trot Cycle (LegFL + LegRR in phase, LegFR + LegRL counter-phase)
	if horiz_spd > 0.08:
		_trot_phase = fmod(_trot_phase + delta * clampf(horiz_spd * 3.6, 1.5, 22.0), TAU)
	var stride_amp: float = clampf(horiz_spd / 4.2, 0.0, 1.25) * deg_to_rad(34.0)
	var diag_a: float = sin(_trot_phase) * stride_amp
	var diag_b: float = -diag_a

	if _leg_fl != null:
		_leg_fl.rotation = _get_rest_rot(_leg_fl) + Vector3(diag_a, 0.0, 0.0)
	if _leg_rr != null:
		_leg_rr.rotation = _get_rest_rot(_leg_rr) + Vector3(diag_a, 0.0, 0.0)
	if _leg_fr != null:
		_leg_fr.rotation = _get_rest_rot(_leg_fr) + Vector3(diag_b, 0.0, 0.0)
	if _leg_rl != null:
		_leg_rl.rotation = _get_rest_rot(_leg_rl) + Vector3(diag_b, 0.0, 0.0)

	# 2. Expressive Tail Wag (eager fast wag for sleep_meat, relaxed patrol wag, stiff alert bristle)
	var wag_rate: float = 8.5
	var wag_amp_deg: float = 16.0
	if state == State.BAIT_APPROACH:
		wag_rate = 17.0
		wag_amp_deg = 30.0
	elif state in [State.SNIFFING_BUSH, State.BARK_CHASE]:
		wag_rate = 5.0
		wag_amp_deg = 6.0
	_tail_phase = fmod(_tail_phase + delta * wag_rate, TAU)
	if _tail != null:
		_tail.rotation = _get_rest_rot(_tail) + Vector3(0.0, 0.0, sin(_tail_phase) * deg_to_rad(wag_amp_deg))

	# 3. Head Sniff Pitch, Hit-Flinch, Combat Stumble Lean & Jaw Bark/Bite/Chomp Snap
	var flinch_pitch: float = deg_to_rad(-18.0) * sin(clampf(_hit_flinch_timer / 0.18, 0.0, 1.0) * PI)
	var stumble_w: float = clampf(_combat_stagger_timer / maxf(_combat_stagger_duration, 0.20), 0.0, 1.0) if _combat_stagger_timer > 0.0 else 0.0
	var stumble_osc: float = sin((1.0 - stumble_w) * PI * 2.4) * 0.35 + 0.65
	var stumble_roll: float = deg_to_rad(13.0) * _stumble_lean_roll * stumble_w * stumble_osc
	var stumble_pitch: float = deg_to_rad(-10.0) * stumble_w * stumble_osc
	if visual_root != null:
		visual_root.rotation.z = stumble_roll * 0.65
	if _dog_torso != null:
		var bob_pitch: float = sin(_trot_phase * 2.0) * deg_to_rad(2.2) * clampf(horiz_spd / 4.5, 0.0, 1.0)
		_dog_torso.rotation = _get_rest_rot(_dog_torso) + Vector3(bob_pitch + flinch_pitch * 0.5 + stumble_pitch, 0.0, stumble_roll)

	if _dog_head != null:
		var head_pitch_deg: float = 0.0
		var head_yaw_deg: float = 0.0
		if state == State.SNIFFING_BUSH:
			head_pitch_deg = -24.0
			head_yaw_deg = sin(_tail_phase * 1.4) * 10.0
		elif state == State.BAIT_APPROACH:
			head_pitch_deg = -14.0
		elif state == State.BARK_CHASE:
			head_pitch_deg = 8.0
		_dog_head.rotation = _get_rest_rot(_dog_head) + Vector3(
			deg_to_rad(head_pitch_deg) + flinch_pitch,
			deg_to_rad(head_yaw_deg),
			0.0
		)

	if _dog_jaw != null:
		var snap_ratio: float = sin(clampf(_jaw_snap_timer / 0.28, 0.0, 1.0) * PI)
		_dog_jaw.rotation = _get_rest_rot(_dog_jaw) + Vector3(deg_to_rad(-28.0) * snap_ratio, 0.0, 0.0)


func _update_suspicion_billboard() -> void:
	if suspicion_billboard_root == null:
		return
	var show_susp: bool = (
		not is_incapacitated()
		and state in [State.PATROL, State.SNIFFING_BUSH]
		and sniff_suspicion > 0.05
		and sniff_suspicion < 1.0
	)
	suspicion_billboard_root.visible = show_susp
	if not show_susp:
		return

	var r: float = get_sniff_suspicion_ratio()
	var col: Color = Color(1.0, 0.90, 0.18, 0.96).lerp(Color(1.0, 0.28, 0.10, 1.0), r)
	if suspicion_qmark_label != null:
		suspicion_qmark_label.modulate = col
	if suspicion_bar_fill_mat != null:
		suspicion_bar_fill_mat.albedo_color = col
	if suspicion_bar_fill_pivot != null:
		suspicion_bar_fill_pivot.scale.x = maxf(r, 0.001)
		suspicion_bar_fill_pivot.position.x = -0.24 * (1.0 - r)


func sync_hitboxes_to_visuals() -> void:
	if visual_root == null:
		return
	if _dog_head == null and _dog_torso == null:
		_cache_rig_nodes()

	if is_inside_tree() and visual_root.is_inside_tree():
		var vis_xf: Transform3D = visual_root.global_transform
		var ortho_vis: Basis = vis_xf.basis.orthonormalized()
		if head_hitbox != null and head_hitbox.is_inside_tree():
			if _dog_head != null and _dog_head.is_inside_tree():
				var h_xf: Transform3D = _dog_head.global_transform
				head_hitbox.global_transform = Transform3D(h_xf.basis.orthonormalized(), h_xf.origin)
			else:
				head_hitbox.global_transform = Transform3D(ortho_vis, vis_xf * Vector3(0.0, 0.62, -0.38))
		if body_hitbox != null and body_hitbox.is_inside_tree():
			if _dog_torso != null and _dog_torso.is_inside_tree():
				var b_xf: Transform3D = _dog_torso.global_transform
				body_hitbox.global_transform = Transform3D(b_xf.basis.orthonormalized(), b_xf.origin)
			else:
				body_hitbox.global_transform = Transform3D(ortho_vis, vis_xf * Vector3(0.0, 0.44, 0.02))


## Locomotion, 5-Ray Obstacle Avoidance & Physics Helpers

func _perform_dog_motion(delta: float) -> void:
	if not is_inside_tree():
		return
	var pre_horiz: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var pre_spd: float = pre_horiz.length()
	if Engine.is_in_physics_frame():
		move_and_slide()
		if state in [State.KNOCKED_OUT, State.ELIMINATED] and is_on_wall() and pre_spd > 1.25:
			var wn: Vector3 = get_wall_normal()
			if absf(wn.y) < 0.55:
				var bv: Vector3 = pre_horiz.bounce(Vector3(wn.x, 0.0, wn.z).normalized()) * 0.44
				velocity.x = bv.x
				velocity.z = bv.z
				if not _downed_wall_bounced:
					_downed_wall_bounced = true
					_play_sfx_3d("ragdoll_body_thud", _safe_world_pos(), -3.5)
	else:
		var h_hit: KinematicCollision3D = move_and_collide(Vector3(velocity.x, 0.0, velocity.z) * delta)
		if h_hit != null and state in [State.KNOCKED_OUT, State.ELIMINATED] and pre_spd > 1.25:
			var wn2: Vector3 = h_hit.get_normal()
			if absf(wn2.y) < 0.55:
				var bv2: Vector3 = pre_horiz.bounce(Vector3(wn2.x, 0.0, wn2.z).normalized()) * 0.44
				velocity.x = bv2.x
				velocity.z = bv2.z
				if not _downed_wall_bounced:
					_downed_wall_bounced = true
					_play_sfx_3d("ragdoll_body_thud", _safe_world_pos(), -3.5)
		if absf(velocity.y) > 0.0001:
			var v_hit: KinematicCollision3D = move_and_collide(Vector3(0.0, velocity.y * delta, 0.0))
			if v_hit != null and velocity.y < 0.0:
				velocity.y = 0.0
	_clamp_floorless_elevation()


func _apply_gravity_and_friction(delta: float) -> void:
	if not is_on_floor():
		if not _has_floor_collider_below():
			velocity.y = 0.0
		else:
			velocity.y -= 18.0 * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0
	var fric: float = 9.5 if state in [State.KNOCKED_OUT, State.ELIMINATED] else 15.0
	velocity.x = move_toward(velocity.x, 0.0, fric * delta)
	velocity.z = move_toward(velocity.z, 0.0, fric * delta)
	if velocity.length_squared() > 0.0004 and is_inside_tree():
		_perform_dog_motion(delta)


func _apply_impulse(impulse: Vector3) -> void:
	if impulse.length_squared() > 0.001:
		_last_downed_impulse = impulse
	var horiz: Vector3 = Vector3(impulse.x, 0.0, impulse.z) * 0.92
	if horiz.length() > 7.4:
		horiz = horiz.normalized() * 7.4
	var up_v: float = clampf(impulse.y * 0.55, 0.0, 2.5)
	if state in [State.KNOCKED_OUT, State.ELIMINATED] and up_v < 0.75 and horiz.length_squared() > 0.25 and _has_floor_collider_below():
		up_v = 0.95
	velocity += Vector3(horiz.x, up_v, horiz.z)


func _apply_dog_hit_stagger(stagger_impulse: Vector3) -> void:
	var flat: Vector3 = Vector3(stagger_impulse.x, 0.0, stagger_impulse.z)
	if flat.length_squared() <= 0.0004:
		return
	if flat.length() > 1.25:
		flat = flat.normalized() * 1.25
	var now_ms: int = Time.get_ticks_msec()
	if (now_ms - _last_stagger_kb_msec) < 65:
		if flat.length_squared() > _hit_stagger_vel.length_squared():
			_hit_stagger_vel = flat
	else:
		_last_stagger_kb_msec = now_ms
		_hit_stagger_vel = flat
	_hit_stagger_timer = 0.22
	var cur_h := Vector3(velocity.x, 0.0, velocity.z)
	var blended_h: Vector3 = cur_h * 0.30 + _hit_stagger_vel
	if blended_h.length() > 1.55:
		blended_h = blended_h.normalized() * 1.55
	velocity.x = blended_h.x
	velocity.z = blended_h.z


func _clamp_floorless_elevation() -> void:
	if is_on_floor() or not is_inside_tree():
		return
	if global_position.y < _spawn_origin.y - 0.02 and not _has_floor_collider_below():
		global_position.y = _spawn_origin.y
		velocity.y = 0.0


func _has_floor_collider_below() -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return false
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		_spawn_origin + Vector3(0.0, 0.5, 0.0),
		_spawn_origin + Vector3(0.0, -3.5, 0.0),
		LAYER_WORLD_WALL
	)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.exclude = [get_rid()]
	return not space.intersect_ray(q).is_empty()


func _reroute_dog_target_around_team_van(target_pos: Vector3) -> Vector3:
	if not is_inside_tree() or get_tree() == null:
		return target_pos
	for v_node: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), "team_van"):
		if not (v_node is Node3D) or not is_instance_valid(v_node):
			continue
		var van3d: Node3D = v_node as Node3D
		if not van3d.is_inside_tree():
			continue
		var tgt_local: Vector3 = van3d.to_local(target_pos)
		if absf(tgt_local.x) > 1.95 or tgt_local.z < -3.95 or tgt_local.z > 3.85:
			continue
		var self_local: Vector3 = van3d.to_local(global_position)
		var already_inside: bool = absf(self_local.x) <= 1.56 and self_local.z >= -1.65 and self_local.z <= 3.75 and self_local.y >= 0.30
		var aligned_at_ramp: bool = absf(self_local.x) <= 1.32 and self_local.z >= 3.60
		if already_inside or aligned_at_ramp:
			return target_pos
		if self_local.z < 4.95:
			var side_s: float = -1.0 if self_local.x < 0.0 else 1.0
			return van3d.to_global(Vector3(side_s * 2.38, 0.0, 5.60))
		return van3d.to_global(Vector3(0.0, 0.0, 5.60))
	return target_pos


func _move_toward_point(target_pos: Vector3, move_spd: float, delta: float) -> float:
	var cur_pos: Vector3 = _safe_world_pos()
	var raw_direct_dist: float = Vector2(target_pos.x - cur_pos.x, target_pos.z - cur_pos.z).length()
	var eff_target: Vector3 = _reroute_dog_target_around_team_van(target_pos)
	var flat_delta: Vector3 = Vector3(eff_target.x - cur_pos.x, 0.0, eff_target.z - cur_pos.z)
	var direct_dist: float = flat_delta.length()

	if move_spd <= 0.01 or raw_direct_dist <= 0.08 or direct_dist <= 0.08:
		velocity.x = 0.0
		velocity.z = 0.0
		_wall_rub_frames = 0
		if not is_on_floor():
			if not _has_floor_collider_below():
				velocity.y = 0.0
			else:
				velocity.y -= 18.0 * delta
		elif velocity.y < 0.0:
			velocity.y = 0.0
		if is_inside_tree():
			_perform_dog_motion(delta)
		return raw_direct_dist

	var desired_dir: Vector3 = _compute_steered_dir(eff_target, flat_delta / direct_dist, delta)
	var stag_damp: float = (
		get_combat_stagger_speed_multiplier()
		if _combat_stagger_timer > 0.0
		else (0.45 if _hit_stagger_timer > 0.0 else 1.0)
	)
	velocity.x = desired_dir.x * move_spd * stag_damp + _hit_stagger_vel.x
	velocity.z = desired_dir.z * move_spd * stag_damp + _hit_stagger_vel.z
	if _combat_stagger_timer > 0.0 or _hit_stagger_timer > 0.0:
		var dog_stag_h := Vector2(velocity.x, velocity.z)
		if dog_stag_h.length() > 1.55:
			dog_stag_h = dog_stag_h.normalized() * 1.55
			velocity.x = dog_stag_h.x
			velocity.z = dog_stag_h.y

	if visual_root != null and not is_incapacitated() and desired_dir.length_squared() > 0.001:
		var target_yaw: float = atan2(-desired_dir.x, -desired_dir.z) - rotation.y
		visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, minf(1.0, 11.5 * delta))

	if not is_on_floor():
		if not _has_floor_collider_below():
			velocity.y = 0.0
		else:
			velocity.y -= 18.0 * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0

	if is_inside_tree():
		_perform_dog_motion(delta)
		if is_on_wall():
			_wall_rub_frames += 1
		else:
			_wall_rub_frames = 0

		_stuck_check_timer += delta
		if _stuck_check_timer >= 0.40:
			var moved_d: float = Vector2(global_position.x - _stuck_anchor_pos.x, global_position.z - _stuck_anchor_pos.z).length()
			_stuck_anchor_pos = global_position
			_stuck_check_timer = 0.0
			if (moved_d < 0.12 or _wall_rub_frames >= 4) and state == State.PATROL and not _resolved_waypoints.is_empty():
				_wall_rub_frames = 0
				_waypoint_index = (_waypoint_index + 1) % _resolved_waypoints.size()

	return direct_dist


func _compute_steered_dir(target_pos: Vector3, fallback_dir: Vector3, delta: float) -> Vector3:
	var steer_dir: Vector3 = fallback_dir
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

	if not is_inside_tree() or get_world_3d() == null:
		return steer_dir
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return steer_dir

	var ray_origin: Vector3 = global_position + Vector3(0.0, 0.45, 0.0)
	var low_origin: Vector3 = global_position + Vector3(0.0, 0.28, 0.0)
	var excl: Array[RID] = [get_rid()]
	var q_fwd: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		ray_origin, ray_origin + steer_dir * 1.15, MASK_VISION_AND_COVER
	)
	q_fwd.collide_with_areas = false
	q_fwd.collide_with_bodies = true
	q_fwd.exclude = excl
	var fwd_hit: Dictionary = space.intersect_ray(q_fwd)
	if fwd_hit.is_empty():
		var q_low: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			low_origin, low_origin + steer_dir * 0.98, MASK_VISION_AND_COVER
		)
		q_low.collide_with_areas = false
		q_low.collide_with_bodies = true
		q_low.exclude = excl
		var low_hit: Dictionary = space.intersect_ray(q_low)
		if not low_hit.is_empty() and absf((low_hit.get("normal", Vector3.UP) as Vector3).y) < 0.65:
			fwd_hit = low_hit
	if fwd_hit.is_empty():
		return steer_dir

	var angles_deg: Array[float] = [34.0, -34.0, 72.0, -72.0, 108.0, -108.0]
	var best_dir: Vector3 = steer_dir
	var best_score: float = -1.0
	for ang: float in angles_deg:
		var cand: Vector3 = steer_dir.rotated(Vector3.UP, deg_to_rad(ang)).normalized()
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			ray_origin, ray_origin + cand * 1.35, MASK_VISION_AND_COVER
		)
		q.collide_with_areas = false
		q.collide_with_bodies = true
		q.exclude = excl
		var h: Dictionary = space.intersect_ray(q)
		var clr: float = 1.35 if h.is_empty() else ray_origin.distance_to(h["position"] as Vector3)
		var sc: float = clr + 0.25 * maxf(0.0, cand.dot(steer_dir))
		if clr > 0.65 and sc > best_score:
			best_score = sc
			best_dir = cand
			if clr >= 1.30:
				break
	return best_dir


func _face_world_point(target_pos: Vector3, turn_speed: float, delta: float) -> void:
	if visual_root == null or is_incapacitated():
		return
	var self_pos: Vector3 = _safe_world_pos()
	var dx: float = target_pos.x - self_pos.x
	var dz: float = target_pos.z - self_pos.z
	if dx * dx + dz * dz <= 0.0004:
		return
	var desired_local_yaw: float = atan2(-dx, -dz) - rotation.y
	visual_root.rotation.y = lerp_angle(visual_root.rotation.y, desired_local_yaw, minf(1.0, turn_speed * delta))


func _is_vertical_wall_between(from_pos: Vector3, to_pos: Vector3) -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null or from_pos.distance_squared_to(to_pos) < 0.01:
		return false
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from_pos, to_pos, LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.exclude = [get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return false
	var nrm: Vector3 = hit.get("normal", Vector3.ZERO) as Vector3
	return absf(nrm.y) < 0.75


func _is_ray_blocked_by_cover(from_pos: Vector3, to_pos: Vector3) -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null or from_pos.distance_squared_to(to_pos) < 0.01:
		return false
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from_pos, to_pos, MASK_VISION_AND_COVER
	)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.exclude = [get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	return not hit.is_empty()


func _set_state(new_state: State) -> void:
	if new_state in [State.ASLEEP_BAITED, State.KNOCKED_OUT, State.ELIMINATED]:
		sniff_suspicion = 0.0
	if state == new_state:
		_update_sleep_visuals()
		_update_suspicion_billboard()
		return
	var prev: int = int(state)
	state = new_state
	_visual_pose_settled = false
	_cached_open_yard_player = null
	if new_state == State.KNOCKED_OUT:
		_ensure_ko_dizzy_stars()
	_update_ko_dizzy_stars(0.0)
	_update_sleep_visuals()
	_update_suspicion_billboard()
	state_changed.emit(prev, int(new_state))


## Player, SFX & Co-op Synchronization Helpers

func _play_sfx_3d(sfx_id: String, pos: Vector3, vol_db: float = 0.0) -> void:
	if not is_inside_tree():
		return
	var sfx: Node = get_tree().root.get_node_or_null("SfxManager")
	if sfx != null and sfx.has_method("play_3d"):
		sfx.call("play_3d", sfx_id, pos, vol_db, 0.06, false)


func _get_wanted_stars() -> int:
	if not is_inside_tree():
		return 0
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs == null:
		return 0
	if gs.has_method("get_wanted_stars"):
		return int(gs.call("get_wanted_stars"))
	var ws: Variant = gs.get("wanted_stars")
	return int(ws) if ws != null else 0


func _get_all_player_nodes() -> Array[Node3D]:
	if not is_inside_tree() or get_tree() == null:
		var empty_players: Array[Node3D] = []
		return empty_players
	return NPCBrain3D.get_cached_player_nodes(get_tree())


func _is_player_hidden_in_spot(target: Node) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if "is_hidden_in_spot" in target and bool(target.get("is_hidden_in_spot")):
		return true
	if target.has_method("is_hidden_in_hiding_spot") and bool(target.call("is_hidden_in_hiding_spot")):
		return true
	if target.has_method("is_hidden") and bool(target.call("is_hidden")):
		return true
	if target.has_meta("hidden_in_bush") and bool(target.get_meta("hidden_in_bush")):
		return true
	return false


func _is_player_crouching(target: Node) -> bool:
	if target != null and is_instance_valid(target) and "is_crouching" in target:
		return bool(target.get("is_crouching"))
	return false


func _is_player_jailed(player: Node3D) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if player.has_method("is_cuffed_or_jailed"):
		return bool(player.call("is_cuffed_or_jailed"))
	if "is_jailed" in player and bool(player.get("is_jailed")):
		return true
	return false


func _is_player_downed_crawling(player: Node3D) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if player.has_method("is_downed_crawling"):
		return bool(player.call("is_downed_crawling"))
	if player.has_method("is_downed"):
		return bool(player.call("is_downed"))
	if "is_downed" in player and bool(player.get("is_downed")):
		return true
	var hp_var: Variant = player.get("current_hp")
	if hp_var == null:
		hp_var = player.get("hp")
	if hp_var != null and float(hp_var) <= 0.0:
		return true
	return false


func _get_object_method_arg_count(obj: Object, method_name: String) -> int:
	var arity: Vector2i = NPCBrain3D.get_cached_method_arity(obj, method_name)
	return arity.y if arity.y >= 0 else 1


func _safe_world_pos() -> Vector3:
	return global_position if is_inside_tree() else position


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
func _rpc_request_dog_shove_impact(
	shove_dir: Vector3,
	requester_peer_id: int,
	from_behind: bool
) -> void:
	if not is_network_authority() or state in [State.KNOCKED_OUT, State.ELIMINATED]:
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	for p: Node3D in _get_all_player_nodes():
		var p_pid: int = int(p.get("peer_id")) if ("peer_id" in p and p.get("peer_id") != null) else 1
		if p_pid == pid and is_inside_tree() and p.global_position.distance_to(global_position) > 6.5:
			return
	receive_shove_impact(shove_dir, pid, from_behind)


@rpc("authority", "call_remote", "unreliable")
func _rpc_sync_dog_combat_stagger(
	duration: float,
	slow_ratio: float,
	knockback_dir: Vector3
) -> void:
	_combat_stagger_timer = maxf(_combat_stagger_timer, clampf(duration, 0.15, 2.50))
	_combat_stagger_duration = maxf(_combat_stagger_duration, _combat_stagger_timer)
	_combat_stagger_slow_ratio = maxf(_combat_stagger_slow_ratio, clampf(slow_ratio, 0.25, 0.85))
	_hit_flinch_timer = maxf(_hit_flinch_timer, 0.22)
	if knockback_dir.length_squared() > 0.0004:
		_stumble_lean_roll = -_stumble_lean_roll


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_dog_vehicle_impact(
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
	_apply_dog_vehicle_impact_authoritative(clamped_imp, clamped_dmg, pid)


func _sync_major_dog_state(reason_id: String) -> void:
	if _can_send_rpc() and multiplayer.is_server():
		_rpc_apply_major_dog_state.rpc(int(state), hp, ko_hp, sleep_timer, _safe_world_pos(), reason_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_major_dog_state(
	new_state_int: int,
	new_hp: float,
	new_ko_hp: float,
	new_sleep_t: float,
	sync_pos: Vector3,
	_reason_id: String
) -> void:
	hp = new_hp
	ko_hp = new_ko_hp
	sleep_timer = new_sleep_t
	if is_inside_tree():
		global_position = sync_pos
	_set_state(int(new_state_int) as State)


func _broadcast_dog_net_tick(delta: float) -> void:
	if not _can_send_rpc() or not multiplayer.is_server():
		return
	_net_sync_timer -= delta
	if _net_sync_timer > 0.0:
		return
	_net_sync_timer = 0.075
	var yaw: float = visual_root.rotation.y if visual_root != null else 0.0
	_rpc_sync_dog_tick.rpc(global_position, yaw, int(state), sniff_suspicion)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_dog_tick(
	sync_pos: Vector3,
	sync_yaw: float,
	sync_state_int: int,
	sync_susp: float
) -> void:
	if is_inside_tree():
		global_position = global_position.lerp(sync_pos, 0.5)
	if visual_root != null and not is_incapacitated():
		visual_root.rotation.y = sync_yaw
	sniff_suspicion = sync_susp
	var st: State = int(sync_state_int) as State
	if state != st:
		_set_state(st)
	_update_suspicion_billboard()
