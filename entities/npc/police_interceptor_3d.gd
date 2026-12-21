class_name PoliceInterceptor3D
extends CharacterBody3D

enum State {
	PATROL = 0,
	UTURN = 1,
	INTERCEPTING = 2,
	DEPLOYED_HOLD = 3,
}

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_PLAYER_BODY: int = 1 << 2
const LAYER_NPC_HITBOX: int = 1 << 3
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_VEHICLE_BODY: int = 1 << 6

const MASK_OBSTACLE_BRAKE: int = LAYER_PLAYER_BODY | LAYER_NPC_HITBOX | LAYER_VEHICLE_BODY | LAYER_CARRYABLE_HEAVY | LAYER_DOOR_BREAKABLE
const CRUISER_FRONT_EXTENT_M: float = 2.38
const CRUISER_ROOF_TOP_Y: float = 1.50
const TEAM_VAN_CAB_LOCAL_Z: float = -3.75
const TEAM_VAN_RAMP_LOCAL_Z: float = 5.30
const TEAM_VAN_HALF_WIDTH_M: float = 1.72
const TEAM_VAN_MIN_CLEARANCE_M: float = 4.15

signal state_changed(old_state: int, new_state: int)
signal interceptor_siren_toggled(active: bool)
signal officers_deployed(officers: Array[NPCBrain3D], deploy_pos: Vector3)
signal officers_retired(count: int)

@export var display_name_vi: String = "Xe Cảnh Sát Tuần Tra"
@export var model_glb_path: String = "res://assets/models/props/police_interceptor.glb"
@export var police_scene_path: String = "res://entities/npc/npc_police.tscn"
@export var route_min_z: float = -31.0
@export var route_max_z: float = 34.0
@export var route_start_z: float = -31.0
@export var route_end_z: float = 34.0
@export var patrol_min_z: float = -31.0
@export var patrol_max_z: float = 34.0
@export var patrol_lane_x: float = 2.6
@export var lane_x: float = 2.6
@export var patrol_speed: float = 3.8
@export var intercept_speed: float = 8.2
@export var uturn_radius: float = 2.4
@export var uturn_linear_speed: float = 2.5
@export var obstacle_detect_distance: float = 4.6
@export var deploy_stop_distance_z: float = 3.4
@export var deploy_officer_count: int = 2
@export var deploy_lateral_offset: float = 1.55
@export var patrol_waypoints: PackedVector3Array = PackedVector3Array()

var state: State = State.PATROL
var siren_active: bool = false
var lightbar_active: bool = false
var is_braking_for_obstacle: bool = false
var is_executing_uturn: bool = false
var current_speed: float = 0.0
var heading_dir_z: float = -1.0

var last_reported_crime_pos: Vector3 = Vector3.ZERO
var has_reported_crime_pos: bool = false
var is_ping_highlighted: bool = false
var ping_highlight_timer: float = 0.0

var body_collider: CollisionShape3D = null
var roof_collider: CollisionShape3D = null
var visual_root: Node3D = null
var lightbar_pivot: Node3D = null
var red_lightbar_spot: SpotLight3D = null
var blue_lightbar_spot: SpotLight3D = null
var red_road_bounce_light: OmniLight3D = null
var blue_road_bounce_light: OmniLight3D = null
var headlight_left_spot: SpotLight3D = null
var headlight_right_spot: SpotLight3D = null
var cab_interior_light: OmniLight3D = null
var cab_mdt_screen: MeshInstance3D = null
var red_beacon_mesh: MeshInstance3D = null
var blue_beacon_mesh: MeshInstance3D = null
var _red_beacon_mat: StandardMaterial3D = null
var _blue_beacon_mat: StandardMaterial3D = null
var _takedown_beacon_mat: StandardMaterial3D = null
var _taillight_brake_mat: StandardMaterial3D = null
var _braking_dust_root: Node3D = null
var _braking_dust_puffs: Array[MeshInstance3D] = []
var _braking_dust_mat: StandardMaterial3D = null
var _braking_dust_phase: float = 0.0
var _braking_dust_alpha: float = 0.0

var chassis_pitch_rad: float = 0.0
var chassis_roll_rad: float = 0.0
var chassis_heave_y: float = 0.0
var _pitch_vel: float = 0.0
var _roll_vel: float = 0.0
var _heave_vel: float = 0.0
var _prev_speed_for_susp: float = 0.0
var _prev_yaw_for_susp: float = 0.0
var _prev_world_y_for_susp: float = 0.0
var _engine_vibe_phase: float = 0.0
var _susp_initialized: bool = false

var _model_instance: Node3D = null
var _using_glb_model: bool = false
var _wheel_fl: Node3D = null
var _wheel_fr: Node3D = null
var _wheel_rl: Node3D = null
var _wheel_rr: Node3D = null
var _wheel_rest_rot: Dictionary = {}
var _wheel_rest_basis: Dictionary = {}

var _deployed_officers: Array[NPCBrain3D] = []
var _deployed_this_alert: bool = false
var _deployed_hold_anchor_pos: Vector3 = Vector3.ZERO
var _deployed_crime_snapshot_pos: Vector3 = Vector3.ZERO
var _last_seen_open_player_pos: Vector3 = Vector3.ZERO
var _has_last_seen_open_player_pos: bool = false
var _obstacle_blocked_timer: float = 0.0
var _uturn_blocked_timer: float = 0.0
var _is_overtaking_lane: bool = false
var _lane_overtake_timer: float = 0.0
var _eff_min_z: float = -31.0
var _eff_max_z: float = 34.0
var _active_lane_x: float = 2.6
var _spawn_origin: Vector3 = Vector3.ZERO

var _uturn_accum_rad: float = 0.0
var _uturn_start_yaw: float = 0.0
var _uturn_target_heading_z: float = 1.0
var _uturn_turn_sign: float = 1.0
var _wheel_spin_angle: float = 0.0
var _steer_angle_rad: float = 0.0
var _lightbar_phase: float = 0.0
var _siren_sfx_timer: float = 0.0
var _ping_overlay_material: StandardMaterial3D = null
var _police_packed: PackedScene = null
var _net_sync_timer: float = 0.0
var _route_refresh_timer: float = 0.0
var _player_track_timer: float = 0.0
var _obstacle_poll_timer: float = 0.0
var _cached_obstacle_ahead: bool = false


func _init() -> void:
	collision_layer = LAYER_VEHICLE_BODY
	collision_mask = LAYER_WORLD_WALL


func _ready() -> void:
	_spawn_origin = _safe_world_pos()
	add_to_group("police_interceptor")
	add_to_group("police_interceptors")
	add_to_group("pingable")
	collision_layer = LAYER_VEHICLE_BODY
	collision_mask = LAYER_WORLD_WALL

	if ResourceLoader.exists(police_scene_path):
		_police_packed = load(police_scene_path) as PackedScene

	_resolve_route_bounds()
	_initialize_lane_and_heading()
	_ensure_structure()
	_connect_autoload_signals()
	_sync_siren_and_lightbar_with_stars(_get_wanted_stars(), true)
	call_deferred("_post_ready_sync_spawn_and_route")


func _post_ready_sync_spawn_and_route() -> void:
	if current_speed <= 0.01 and state == State.PATROL:
		_spawn_origin = _safe_world_pos()
		_resolve_route_bounds()
		_initialize_lane_and_heading()


func _resolve_route_bounds() -> void:
	if not is_equal_approx(lane_x, 2.6) and is_equal_approx(patrol_lane_x, 2.6):
		patrol_lane_x = lane_x
	var z_a: float = route_min_z
	var z_b: float = route_max_z
	if not is_equal_approx(patrol_min_z, -31.0) or not is_equal_approx(patrol_max_z, 34.0):
		if is_equal_approx(route_min_z, -31.0) and is_equal_approx(route_max_z, 34.0):
			z_a = patrol_min_z
			z_b = patrol_max_z
	if not is_equal_approx(route_start_z, -31.0) or not is_equal_approx(route_end_z, 34.0):
		if is_equal_approx(route_min_z, -31.0) and is_equal_approx(route_max_z, 34.0):
			z_a = route_start_z
			z_b = route_end_z
	if not patrol_waypoints.is_empty():
		var min_wp_z: float = INF
		var max_wp_z: float = -INF
		for wp: Vector3 in patrol_waypoints:
			min_wp_z = minf(min_wp_z, wp.z)
			max_wp_z = maxf(max_wp_z, wp.z)
		if max_wp_z - min_wp_z >= 4.0:
			z_a = min_wp_z
			z_b = max_wp_z
	_eff_min_z = minf(z_a, z_b)
	_eff_max_z = maxf(z_a, z_b)
	if _eff_max_z - _eff_min_z < 6.0:
		_eff_min_z = _spawn_origin.z - 16.0
		_eff_max_z = _spawn_origin.z + 16.0
	_apply_team_van_route_clearance()


func _compute_uturn_outer_sweep_z() -> float:
	var r: float = maxf(uturn_radius, 1.4) + 0.96
	return sqrt(r * r + CRUISER_FRONT_EXTENT_M * CRUISER_FRONT_EXTENT_M)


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
		var van_pos: Vector3 = van3d.global_position
		if absf(van_pos.x) > 7.8:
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


func _initialize_lane_and_heading() -> void:
	var start_x: float = _spawn_origin.x
	if absf(start_x) > 0.25:
		_active_lane_x = start_x
	else:
		_active_lane_x = patrol_lane_x if absf(patrol_lane_x) > 0.25 else 2.6

	# Right-Hand Traffic (matching ArmoredTruck3D):
	# East lane (x >= 0, +2.6) heads North (-Z, yaw = 0.0); West lane (x < 0, -2.6) heads South (+Z, yaw = PI)
	var fwd_z: float = -global_transform.basis.z.z if is_inside_tree() else -transform.basis.z.z
	if absf(rotation.y) > 0.2:
		heading_dir_z = 1.0 if fwd_z >= 0.0 else -1.0
	elif _active_lane_x >= 0.0:
		heading_dir_z = -1.0
		rotation.y = 0.0
	else:
		heading_dir_z = 1.0
		rotation.y = PI


func _ensure_structure() -> void:
	var existing_col: Node = get_node_or_null("BodyCollider")
	if existing_col is CollisionShape3D:
		body_collider = existing_col as CollisionShape3D
		if body_collider.shape is BoxShape3D:
			(body_collider.shape as BoxShape3D).size = Vector3(1.92, 0.90, 4.64)
		body_collider.position = Vector3(0.0, 0.45, -0.04)
	else:
		body_collider = CollisionShape3D.new()
		body_collider.name = "BodyCollider"
		var box := BoxShape3D.new()
		box.size = Vector3(1.92, 0.90, 4.64)
		body_collider.shape = box
		body_collider.position = Vector3(0.0, 0.45, -0.04)
		add_child(body_collider)

	var existing_roof: Node = get_node_or_null("RoofCollider")
	if existing_roof is CollisionShape3D:
		roof_collider = existing_roof as CollisionShape3D
		if roof_collider.shape is BoxShape3D:
			(roof_collider.shape as BoxShape3D).size = Vector3(1.66, 0.60, 2.16)
		roof_collider.position = Vector3(0.0, 1.20, 0.06)
	else:
		roof_collider = CollisionShape3D.new()
		roof_collider.name = "RoofCollider"
		var roof_box := BoxShape3D.new()
		roof_box.size = Vector3(1.66, 0.60, 2.16)
		roof_collider.shape = roof_box
		roof_collider.position = Vector3(0.0, 1.20, 0.06)
		add_child(roof_collider)

	var existing_vis: Node = get_node_or_null("VisualRoot")
	if existing_vis is Node3D:
		visual_root = existing_vis as Node3D
	else:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if visual_root.get_child_count() == 0:
		_populate_visual_model()
	_cache_wheel_nodes()
	_ensure_lightbar_rig()


func _populate_visual_model() -> void:
	if not model_glb_path.is_empty() and ResourceLoader.exists(model_glb_path):
		var packed: Resource = load(model_glb_path)
		if packed is PackedScene:
			var inst: Node = (packed as PackedScene).instantiate()
			if inst is Node3D:
				_model_instance = inst as Node3D
				_model_instance.name = "ModelInstance"
				_using_glb_model = true
				visual_root.add_child(_model_instance)
				return

	# Sculpted black-and-white Police Interceptor fallback (grounded Y=0.0, front -Z)
	var rig := Node3D.new()
	rig.name = "ModelInstance"
	visual_root.add_child(rig)
	_model_instance = rig

	var black_mat := StandardMaterial3D.new()
	black_mat.albedo_color = Color(0.09, 0.10, 0.13, 1.0)
	black_mat.metallic = 0.45
	black_mat.roughness = 0.36

	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.88, 0.90, 0.93, 1.0)
	white_mat.metallic = 0.25
	white_mat.roughness = 0.38

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.10, 0.16, 0.22, 1.0)
	glass_mat.metallic = 0.65
	glass_mat.roughness = 0.18

	var tire_mat := StandardMaterial3D.new()
	tire_mat.albedo_color = Color(0.08, 0.08, 0.09, 1.0)
	tire_mat.roughness = 0.88

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.20, 0.22, 0.26, 1.0)
	steel_mat.metallic = 0.72
	steel_mat.roughness = 0.34

	var headlight_mat := StandardMaterial3D.new()
	headlight_mat.albedo_color = Color(1.0, 0.95, 0.82, 1.0)
	headlight_mat.emission_enabled = true
	headlight_mat.emission = Color(1.0, 0.92, 0.74, 1.0)
	headlight_mat.emission_energy_multiplier = 1.15

	var body := Node3D.new()
	body.name = "InterceptorBody"
	rig.add_child(body)

	var chassis_front := MeshInstance3D.new()
	var cf_box := BoxMesh.new()
	cf_box.size = Vector3(1.86, 0.56, 1.40)
	chassis_front.mesh = cf_box
	chassis_front.position = Vector3(0.0, 0.54, -1.45)
	chassis_front.material_override = black_mat
	body.add_child(chassis_front)

	var chassis_mid := MeshInstance3D.new()
	var cm_box := BoxMesh.new()
	cm_box.size = Vector3(1.88, 0.58, 1.56)
	chassis_mid.mesh = cm_box
	chassis_mid.position = Vector3(0.0, 0.55, 0.0)
	chassis_mid.material_override = white_mat
	body.add_child(chassis_mid)

	var chassis_rear := MeshInstance3D.new()
	var cr_box := BoxMesh.new()
	cr_box.size = Vector3(1.86, 0.58, 1.32)
	chassis_rear.mesh = cr_box
	chassis_rear.position = Vector3(0.0, 0.56, 1.42)
	chassis_rear.material_override = black_mat
	body.add_child(chassis_rear)

	var cabin := MeshInstance3D.new()
	var cab_box := BoxMesh.new()
	cab_box.size = Vector3(1.62, 0.50, 1.82)
	cabin.mesh = cab_box
	cabin.position = Vector3(0.0, 1.08, 0.08)
	cabin.material_override = white_mat
	body.add_child(cabin)

	var windshield := MeshInstance3D.new()
	var ws_box := BoxMesh.new()
	ws_box.size = Vector3(1.54, 0.40, 1.88)
	windshield.mesh = ws_box
	windshield.position = Vector3(0.0, 1.06, 0.08)
	windshield.material_override = glass_mat
	body.add_child(windshield)

	for side_s: float in [-1.0, 1.0]:
		var hl := MeshInstance3D.new()
		var hl_box := BoxMesh.new()
		hl_box.size = Vector3(0.32, 0.14, 0.06)
		hl.mesh = hl_box
		hl.position = Vector3(side_s * 0.64, 0.58, -2.16)
		hl.material_override = headlight_mat
		body.add_child(hl)

	var push_bar := Node3D.new()
	push_bar.name = "PushBar"
	push_bar.position = Vector3(0.0, 0.48, -2.22)
	rig.add_child(push_bar)
	var pb_mi := MeshInstance3D.new()
	var pb_box := BoxMesh.new()
	pb_box.size = Vector3(1.18, 0.46, 0.14)
	pb_mi.mesh = pb_box
	pb_mi.material_override = steel_mat
	push_bar.add_child(pb_mi)

	var lb := Node3D.new()
	lb.name = "LightbarRedBlue"
	lb.position = Vector3(0.0, 1.38, 0.02)
	rig.add_child(lb)
	var lb_base := MeshInstance3D.new()
	var lb_box := BoxMesh.new()
	lb_box.size = Vector3(1.16, 0.08, 0.24)
	lb_base.mesh = lb_box
	lb_base.material_override = steel_mat
	lb.add_child(lb_base)

	var wheel_specs: Array[Dictionary] = [
		{"name": "WheelFL", "pos": Vector3(-0.88, 0.34, -1.34)},
		{"name": "WheelFR", "pos": Vector3(0.88, 0.34, -1.34)},
		{"name": "WheelRL", "pos": Vector3(-0.88, 0.34, 1.32)},
		{"name": "WheelRR", "pos": Vector3(0.88, 0.34, 1.32)},
	]
	for spec: Dictionary in wheel_specs:
		var wpiv := Node3D.new()
		wpiv.name = String(spec["name"])
		wpiv.position = spec["pos"] as Vector3
		rig.add_child(wpiv)
		var w_mi := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.34
		cyl.bottom_radius = 0.34
		cyl.height = 0.24
		cyl.radial_segments = 12
		w_mi.mesh = cyl
		w_mi.rotation.z = PI * 0.5
		w_mi.material_override = tire_mat
		wpiv.add_child(w_mi)


func _cache_wheel_nodes() -> void:
	if visual_root == null:
		return
	_wheel_fl = visual_root.find_child("WheelFL", true, false) as Node3D
	_wheel_fr = visual_root.find_child("WheelFR", true, false) as Node3D
	_wheel_rl = visual_root.find_child("WheelRL", true, false) as Node3D
	_wheel_rr = visual_root.find_child("WheelRR", true, false) as Node3D
	_wheel_rest_rot.clear()
	_wheel_rest_basis.clear()
	for w: Node3D in [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]:
		if w != null:
			_wheel_rest_rot[w.get_instance_id()] = w.rotation
			_wheel_rest_basis[w.get_instance_id()] = w.transform.basis.orthonormalized()


func _ensure_lightbar_rig() -> void:
	var existing_piv: Node = get_node_or_null("LightbarPivot")
	if existing_piv is Node3D:
		lightbar_pivot = existing_piv as Node3D
	else:
		lightbar_pivot = Node3D.new()
		lightbar_pivot.name = "LightbarPivot"
		lightbar_pivot.position = Vector3(0.0, 1.46, 0.02)
		add_child(lightbar_pivot)

	_red_beacon_mat = StandardMaterial3D.new()
	_red_beacon_mat.albedo_color = Color(0.32, 0.05, 0.07, 1.0)
	_red_beacon_mat.roughness = 0.22
	_red_beacon_mat.emission_enabled = true
	_red_beacon_mat.emission = Color(1.0, 0.10, 0.12, 1.0)
	_red_beacon_mat.emission_energy_multiplier = 0.0

	_blue_beacon_mat = StandardMaterial3D.new()
	_blue_beacon_mat.albedo_color = Color(0.06, 0.14, 0.38, 1.0)
	_blue_beacon_mat.roughness = 0.22
	_blue_beacon_mat.emission_enabled = true
	_blue_beacon_mat.emission = Color(0.12, 0.46, 1.0, 1.0)
	_blue_beacon_mat.emission_energy_multiplier = 0.0

	_takedown_beacon_mat = StandardMaterial3D.new()
	_takedown_beacon_mat.albedo_color = Color(0.24, 0.25, 0.28, 1.0)
	_takedown_beacon_mat.roughness = 0.25
	_takedown_beacon_mat.emission_enabled = true
	_takedown_beacon_mat.emission = Color(1.0, 0.96, 0.86, 1.0)
	_takedown_beacon_mat.emission_energy_multiplier = 0.0

	# Bind dynamic strobe surface overrides directly onto police_interceptor.glb's LightbarRedBlue mesh!
	if visual_root != null:
		var glb_lb: MeshInstance3D = visual_root.find_child("LightbarRedBlue", true, false) as MeshInstance3D
		if glb_lb != null and glb_lb.mesh != null:
			for s_idx: int in range(glb_lb.mesh.get_surface_count()):
				var smat: BaseMaterial3D = glb_lb.mesh.surface_get_material(s_idx) as BaseMaterial3D
				if smat == null:
					continue
				var ac: Color = smat.albedo_color
				var ec: Color = smat.emission if smat.emission_enabled else ac
				if (ec.r > 0.55 and ec.b < 0.35) or (ac.r > 0.55 and ac.b < 0.35):
					glb_lb.set_surface_override_material(s_idx, _red_beacon_mat)
				elif (ec.b > 0.55 and ec.r < 0.35) or (ac.b > 0.55 and ac.r < 0.35):
					glb_lb.set_surface_override_material(s_idx, _blue_beacon_mat)
				elif smat.emission_enabled and ec.r > 0.65 and ec.g > 0.65:
					glb_lb.set_surface_override_material(s_idx, _takedown_beacon_mat)

	# Flush V-angled strobe lenses matching LightbarRedBlue (±7 deg at (±0.38, 1.458, -0.02))
	red_beacon_mesh = lightbar_pivot.get_node_or_null("RedBeaconLens") as MeshInstance3D
	if red_beacon_mesh == null:
		red_beacon_mesh = MeshInstance3D.new()
		red_beacon_mesh.name = "RedBeaconLens"
		var r_box := BoxMesh.new()
		r_box.size = Vector3(0.545, 0.076, 0.195)
		red_beacon_mesh.mesh = r_box
		red_beacon_mesh.position = Vector3(-0.38, -0.002, -0.04)
		red_beacon_mesh.rotation.y = deg_to_rad(7.0)
		lightbar_pivot.add_child(red_beacon_mesh)
	red_beacon_mesh.material_override = _red_beacon_mat

	blue_beacon_mesh = lightbar_pivot.get_node_or_null("BlueBeaconLens") as MeshInstance3D
	if blue_beacon_mesh == null:
		blue_beacon_mesh = MeshInstance3D.new()
		blue_beacon_mesh.name = "BlueBeaconLens"
		var b_box := BoxMesh.new()
		b_box.size = Vector3(0.545, 0.076, 0.195)
		blue_beacon_mesh.mesh = b_box
		blue_beacon_mesh.position = Vector3(0.38, -0.002, -0.04)
		blue_beacon_mesh.rotation.y = deg_to_rad(-7.0)
		lightbar_pivot.add_child(blue_beacon_mesh)
	blue_beacon_mesh.material_override = _blue_beacon_mat

	red_lightbar_spot = lightbar_pivot.get_node_or_null("RedLightbarSpot") as SpotLight3D
	if red_lightbar_spot == null:
		red_lightbar_spot = SpotLight3D.new()
		red_lightbar_spot.name = "RedLightbarSpot"
		red_lightbar_spot.position = Vector3(-0.36, 0.08, 0.0)
		red_lightbar_spot.rotation = Vector3(deg_to_rad(-18.0), deg_to_rad(65.0), 0.0)
		red_lightbar_spot.shadow_enabled = false
		red_lightbar_spot.light_color = Color(1.0, 0.14, 0.16, 1.0)
		red_lightbar_spot.light_energy = 2.15
		red_lightbar_spot.spot_range = 14.0
		red_lightbar_spot.spot_angle = 56.0
		red_lightbar_spot.visible = false
		lightbar_pivot.add_child(red_lightbar_spot)

	blue_lightbar_spot = lightbar_pivot.get_node_or_null("BlueLightbarSpot") as SpotLight3D
	if blue_lightbar_spot == null:
		blue_lightbar_spot = SpotLight3D.new()
		blue_lightbar_spot.name = "BlueLightbarSpot"
		blue_lightbar_spot.position = Vector3(0.36, 0.08, 0.0)
		blue_lightbar_spot.rotation = Vector3(deg_to_rad(-18.0), deg_to_rad(-65.0), 0.0)
		blue_lightbar_spot.shadow_enabled = false
		blue_lightbar_spot.light_color = Color(0.16, 0.48, 1.0, 1.0)
		blue_lightbar_spot.light_energy = 2.15
		blue_lightbar_spot.spot_range = 14.0
		blue_lightbar_spot.spot_angle = 56.0
		blue_lightbar_spot.visible = false
		lightbar_pivot.add_child(blue_lightbar_spot)

	# Wet-Asphalt Volumetric Lightbar Bounce OmniLights (project crisp crimson/cobalt puddle reflections onto wet_asphalt.gdshader!)
	red_road_bounce_light = lightbar_pivot.get_node_or_null("RedRoadBounceOmni") as OmniLight3D
	if red_road_bounce_light == null:
		red_road_bounce_light = OmniLight3D.new()
		red_road_bounce_light.name = "RedRoadBounceOmni"
		red_road_bounce_light.position = Vector3(-1.35, -0.78, -0.25)
		red_road_bounce_light.light_color = Color(1.0, 0.10, 0.16, 1.0)
		red_road_bounce_light.light_energy = 2.45
		red_road_bounce_light.light_specular = 1.65
		red_road_bounce_light.omni_range = 8.5
		red_road_bounce_light.omni_attenuation = 1.35
		red_road_bounce_light.shadow_enabled = false
		red_road_bounce_light.visible = false
		lightbar_pivot.add_child(red_road_bounce_light)

	blue_road_bounce_light = lightbar_pivot.get_node_or_null("BlueRoadBounceOmni") as OmniLight3D
	if blue_road_bounce_light == null:
		blue_road_bounce_light = OmniLight3D.new()
		blue_road_bounce_light.name = "BlueRoadBounceOmni"
		blue_road_bounce_light.position = Vector3(1.35, -0.78, -0.25)
		blue_road_bounce_light.light_color = Color(0.14, 0.50, 1.0, 1.0)
		blue_road_bounce_light.light_energy = 2.45
		blue_road_bounce_light.light_specular = 1.65
		blue_road_bounce_light.omni_range = 8.5
		blue_road_bounce_light.omni_attenuation = 1.35
		blue_road_bounce_light.shadow_enabled = false
		blue_road_bounce_light.visible = false
		lightbar_pivot.add_child(blue_road_bounce_light)

	# Forward Volumetric Headlight Beams sweeping wet asphalt ahead of the cruiser
	if visual_root != null:
		headlight_left_spot = visual_root.get_node_or_null("HeadlightLeftSpot") as SpotLight3D
		if headlight_left_spot == null:
			headlight_left_spot = SpotLight3D.new()
			headlight_left_spot.name = "HeadlightLeftSpot"
			headlight_left_spot.position = Vector3(-0.66, 0.62, -2.20)
			headlight_left_spot.rotation.x = deg_to_rad(-7.2)
			headlight_left_spot.light_color = Color(0.96, 0.95, 0.88, 1.0)
			headlight_left_spot.light_energy = 1.65
			headlight_left_spot.light_specular = 0.38
			headlight_left_spot.spot_range = 15.5
			headlight_left_spot.spot_angle = 34.0
			headlight_left_spot.spot_attenuation = 1.25
			headlight_left_spot.shadow_enabled = false
			visual_root.add_child(headlight_left_spot)
		else:
			headlight_left_spot.position = Vector3(-0.66, 0.62, -2.20)
			headlight_left_spot.light_specular = 0.38

		headlight_right_spot = visual_root.get_node_or_null("HeadlightRightSpot") as SpotLight3D
		if headlight_right_spot == null:
			headlight_right_spot = SpotLight3D.new()
			headlight_right_spot.name = "HeadlightRightSpot"
			headlight_right_spot.position = Vector3(0.66, 0.62, -2.20)
			headlight_right_spot.rotation.x = deg_to_rad(-7.2)
			headlight_right_spot.light_color = Color(0.96, 0.95, 0.88, 1.0)
			headlight_right_spot.light_energy = 1.65
			headlight_right_spot.light_specular = 0.38
			headlight_right_spot.spot_range = 15.5
			headlight_right_spot.spot_angle = 34.0
			headlight_right_spot.spot_attenuation = 1.25
			headlight_right_spot.shadow_enabled = false
			visual_root.add_child(headlight_right_spot)
		else:
			headlight_right_spot.position = Vector3(0.66, 0.62, -2.20)
			headlight_right_spot.light_specular = 0.38

		# Cool Tactical MDT / Dashboard Cab Interior Glow (strictly inside y=0.85..1.38m cabin -> 0 roof clipping!)
		cab_interior_light = visual_root.get_node_or_null("CabInteriorOmni") as OmniLight3D
		if cab_interior_light == null:
			cab_interior_light = OmniLight3D.new()
			cab_interior_light.name = "CabInteriorOmni"
			cab_interior_light.position = Vector3(0.08, 0.98, -0.22)
			cab_interior_light.light_color = Color(0.24, 0.68, 1.0, 1.0)
			cab_interior_light.light_energy = 0.44
			cab_interior_light.light_specular = 0.14
			cab_interior_light.omni_range = 1.65
			cab_interior_light.omni_attenuation = 1.45
			cab_interior_light.shadow_enabled = false
			visual_root.add_child(cab_interior_light)

	for spot_l: SpotLight3D in [red_lightbar_spot, blue_lightbar_spot, headlight_left_spot, headlight_right_spot]:
		if spot_l != null:
			spot_l.distance_fade_enabled = true
			spot_l.distance_fade_begin = 32.0
			spot_l.distance_fade_length = 12.0
	for bounce_l: OmniLight3D in [red_road_bounce_light, blue_road_bounce_light]:
		if bounce_l != null:
			bounce_l.distance_fade_enabled = true
			bounce_l.distance_fade_begin = 26.0
			bounce_l.distance_fade_length = 10.0
	if cab_interior_light != null:
		cab_interior_light.distance_fade_enabled = true
		cab_interior_light.distance_fade_begin = 20.0
		cab_interior_light.distance_fade_length = 8.0

		cab_mdt_screen = visual_root.get_node_or_null("CabMDTScreen") as MeshInstance3D
		if cab_mdt_screen == null:
			cab_mdt_screen = MeshInstance3D.new()
			cab_mdt_screen.name = "CabMDTScreen"
			var mdt_box := BoxMesh.new()
			mdt_box.size = Vector3(0.21, 0.13, 0.018)
			cab_mdt_screen.mesh = mdt_box
			cab_mdt_screen.position = Vector3(0.14, 0.92, -0.34)
			cab_mdt_screen.rotation = Vector3(deg_to_rad(-22.0), deg_to_rad(14.0), 0.0)
			var mdt_mat := StandardMaterial3D.new()
			mdt_mat.albedo_color = Color(0.08, 0.18, 0.28, 1.0)
			mdt_mat.roughness = 0.86
			mdt_mat.emission_enabled = true
			mdt_mat.emission = Color(0.18, 0.62, 0.92, 1.0)
			mdt_mat.emission_energy_multiplier = 0.72
			cab_mdt_screen.material_override = mdt_mat
			visual_root.add_child(cab_mdt_screen)

		if _taillight_brake_mat == null:
			_taillight_brake_mat = StandardMaterial3D.new()
			_taillight_brake_mat.albedo_color = Color(0.75, 0.06, 0.08, 1.0)
			_taillight_brake_mat.roughness = 0.25
			_taillight_brake_mat.emission_enabled = true
			_taillight_brake_mat.emission = Color(1.0, 0.08, 0.10, 1.0)
			_taillight_brake_mat.emission_energy_multiplier = 0.65
		for side_tl: float in [-1.0, 1.0]:
			var tl_name: String = "BrakeFlareL" if side_tl < 0.0 else "BrakeFlareR"
			if visual_root.get_node_or_null(tl_name) == null:
				var tl_mi := MeshInstance3D.new()
				tl_mi.name = tl_name
				var tl_box := BoxMesh.new()
				tl_box.size = Vector3(0.35, 0.13, 0.03)
				tl_mi.mesh = tl_box
				tl_mi.position = Vector3(side_tl * 0.64, 0.64, 2.195)
				tl_mi.material_override = _taillight_brake_mat
				visual_root.add_child(tl_mi)

		_braking_dust_root = visual_root.get_node_or_null("BrakingDustRoot") as Node3D
		if _braking_dust_root == null:
			_braking_dust_root = Node3D.new()
			_braking_dust_root.name = "BrakingDustRoot"
			_braking_dust_root.visible = false
			visual_root.add_child(_braking_dust_root)
			_braking_dust_puffs.clear()
			_braking_dust_mat = StandardMaterial3D.new()
			_braking_dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_braking_dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_braking_dust_mat.albedo_color = Color(0.58, 0.62, 0.68, 0.0)
			var dust_sphere := SphereMesh.new()
			dust_sphere.radius = 0.14
			dust_sphere.height = 0.24
			dust_sphere.radial_segments = 8
			dust_sphere.rings = 4
			for d_idx: int in range(4):
				var d_mi := MeshInstance3D.new()
				d_mi.name = "BrakeDustPuff_%d" % d_idx
				d_mi.mesh = dust_sphere
				d_mi.material_override = _braking_dust_mat
				_braking_dust_root.add_child(d_mi)
				_braking_dust_puffs.append(d_mi)


func _connect_autoload_signals() -> void:
	if not is_inside_tree():
		return
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs != null and gs.has_signal("wanted_stars_changed"):
		var cb_ws: Callable = Callable(self, "_on_wanted_stars_changed")
		if not gs.is_connected("wanted_stars_changed", cb_ws):
			gs.connect("wanted_stars_changed", cb_ws)

	var nb: Node = get_tree().root.get_node_or_null("NoiseBus")
	if nb != null and nb.has_signal("noise_emitted"):
		var cb_nb: Callable = Callable(self, "_on_noise_bus_emitted")
		if not nb.is_connected("noise_emitted", cb_nb):
			nb.connect("noise_emitted", cb_nb)


func _on_wanted_stars_changed(new_stars: int) -> void:
	if not is_network_authority():
		return
	_sync_siren_and_lightbar_with_stars(new_stars, false)


func _on_noise_bus_emitted(
	arg0: Variant = null,
	arg1: Variant = null,
	arg2: Variant = "",
	_arg3: Variant = -1,
	_arg4: Variant = null
) -> void:
	if not is_network_authority():
		return
	var n_pos: Vector3 = Vector3.ZERO
	var n_rad: float = 0.0
	var n_src: String = ""
	if arg0 is Dictionary:
		var d: Dictionary = arg0 as Dictionary
		n_pos = d.get("position", d.get("pos", Vector3.ZERO)) as Vector3
		n_rad = float(d.get("radius", 0.0))
		n_src = String(d.get("source_type", d.get("type", "")))
	elif arg0 is Vector3:
		n_pos = arg0 as Vector3
		n_rad = float(arg1) if arg1 != null else 0.0
		n_src = String(arg2) if arg2 != null else ""

	var low: String = n_src.to_lower()
	if n_rad >= 14.0 or low.contains("alarm") or low.contains("shot") or low.contains("bark") or low.contains("break"):
		last_reported_crime_pos = n_pos
		has_reported_crime_pos = true
		if state == State.DEPLOYED_HOLD and _get_wanted_stars() >= 2 and n_pos.distance_to(_safe_world_pos()) > 18.0:
			_trigger_redispatch_to(n_pos)


func on_police_incident_reported(incident_pos: Vector3, wanted_stars: int = 2, _is_lethal: bool = false) -> void:
	last_reported_crime_pos = incident_pos
	has_reported_crime_pos = true
	var eff_stars: int = maxi(wanted_stars, _get_wanted_stars())
	_sync_siren_and_lightbar_with_stars(eff_stars, false)
	if state == State.DEPLOYED_HOLD and eff_stars >= 2 and incident_pos.distance_to(_safe_world_pos()) > 18.0:
		_trigger_redispatch_to(incident_pos)


func dispatch_to_crime_pos(crime_pos: Vector3) -> void:
	last_reported_crime_pos = crime_pos
	has_reported_crime_pos = true
	if _get_wanted_stars() >= 2:
		if state == State.DEPLOYED_HOLD and crime_pos.distance_to(_safe_world_pos()) > 18.0:
			_trigger_redispatch_to(crime_pos)
		elif state != State.DEPLOYED_HOLD:
			_set_state(State.INTERCEPTING)


## Main Physics Loop: 0-1 Star Smooth Patrol & U-Turn vs >=2 Star High-Speed Crime Interception

func _physics_process(delta: float) -> void:
	var dt: float = maxf(delta, 0.0)
	if ping_highlight_timer > 0.0:
		ping_highlight_timer = maxf(0.0, ping_highlight_timer - dt)
		if ping_highlight_timer <= 0.0:
			_clear_ping_overlay()

	if not is_network_authority():
		_update_chassis_spring_damper(dt)
		_animate_wheels_and_lightbar(dt)
		return

	_player_track_timer -= dt
	if _player_track_timer <= 0.0 or not Engine.is_in_physics_frame() or dt >= 0.10:
		_player_track_timer = 0.18
		_update_last_seen_open_player_pos()
	var stars: int = _get_wanted_stars()
	_sync_siren_and_lightbar_with_stars(stars, false)

	if siren_active:
		_siren_sfx_timer -= dt
		if _siren_sfx_timer <= 0.0:
			_siren_sfx_timer = 2.8
			_play_sfx_3d("interceptor_siren", _safe_world_pos(), 0.5)

	match state:
		State.PATROL:
			_process_street_patrol(dt)
		State.UTURN:
			_process_smooth_uturn(dt)
		State.INTERCEPTING:
			_process_high_speed_intercept(dt)
		State.DEPLOYED_HOLD:
			_process_deployed_hold(dt)

	_update_chassis_spring_damper(dt)
	_animate_wheels_and_lightbar(dt)
	_broadcast_interceptor_net_tick(dt)


func _sync_siren_and_lightbar_with_stars(stars: int, initial: bool) -> void:
	if stars == 0:
		if siren_active or lightbar_active or _deployed_this_alert or not _deployed_officers.is_empty() or state in [State.INTERCEPTING, State.DEPLOYED_HOLD]:
			retire_interceptor_alert()
		return

	if stars >= 2:
		if not siren_active:
			siren_active = true
			lightbar_active = true
			_siren_sfx_timer = 0.05
			if not initial:
				_play_sfx_3d("interceptor_siren", _safe_world_pos(), 1.0)
			interceptor_siren_toggled.emit(true)
		if state == State.PATROL and not _deployed_this_alert:
			_set_state(State.INTERCEPTING)
	else:
		# 1 Star: lightbar & siren remain silent during routine street patrol
		if siren_active or lightbar_active:
			siren_active = false
			lightbar_active = false
			_set_lightbar_visuals_off()
			interceptor_siren_toggled.emit(false)
		if state in [State.INTERCEPTING, State.DEPLOYED_HOLD] and _get_valid_deployed_officers().is_empty():
			is_executing_uturn = false
			_set_state(State.PATROL)


func get_vehicle_roof_height_m() -> float:
	return CRUISER_ROOF_TOP_Y


func _is_approaching_team_van_turnaround() -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	var cur_pos: Vector3 = _safe_world_pos()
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


func _process_street_patrol(dt: float) -> void:
	_route_refresh_timer -= dt
	if _route_refresh_timer <= 0.0 or not Engine.is_in_physics_frame() or dt >= 0.10:
		_route_refresh_timer = 0.18
		_resolve_route_bounds()
	is_executing_uturn = false
	var cur_pos: Vector3 = _safe_world_pos()

	if heading_dir_z < 0.0 and (cur_pos.z <= _eff_min_z or _is_approaching_team_van_turnaround() or _has_world_wall_ahead(uturn_radius + 2.45)):
		_begin_smooth_uturn(1.0)
		return
	if heading_dir_z > 0.0 and (cur_pos.z >= _eff_max_z or _is_approaching_team_van_turnaround() or _has_world_wall_ahead(uturn_radius + 2.45)):
		_begin_smooth_uturn(-1.0)
		return

	_drive_straight_along_lane(patrol_speed, dt)


func _begin_smooth_uturn(next_heading_z: float) -> void:
	is_executing_uturn = true
	_uturn_target_heading_z = 1.0 if next_heading_z >= 0.0 else -1.0
	_uturn_accum_rad = 0.0
	_uturn_start_yaw = rotation.y
	var cur_x: float = _safe_world_pos().x
	# Always swing inward across road centerline x = 0 (counter-clockwise +1.0 for standard Right-Hand Traffic)
	_uturn_turn_sign = 1.0 if ((cur_x < 0.0 and heading_dir_z > 0.0) or (cur_x >= 0.0 and heading_dir_z < 0.0)) else -1.0
	_set_state(State.UTURN)


func _process_smooth_uturn(dt: float) -> void:
	is_executing_uturn = true
	if has_obstacle_ahead():
		_uturn_blocked_timer += dt
		if _uturn_blocked_timer <= 1.2:
			is_braking_for_obstacle = true
			current_speed = move_toward(current_speed, 0.0, 14.0 * dt)
			_steer_angle_rad = deg_to_rad(26.0 * _uturn_turn_sign)
			_apply_vehicle_velocity(Vector3.ZERO, dt)
			return
		# Escape U-turn deadlock after > 1.2s by completing heading flip into the clear opposite lane!
		_uturn_blocked_timer = 0.0
		_uturn_accum_rad = PI
	else:
		_uturn_blocked_timer = 0.0

	is_braking_for_obstacle = false
	var rad_radius: float = maxf(uturn_radius, 1.4)
	var spd: float = maxf(uturn_linear_speed, 1.5)
	var omega: float = spd / rad_radius
	var step_ang: float = minf(omega * dt, PI - _uturn_accum_rad)

	# Counter-clockwise semicircular turn for Right-Hand Traffic: East (+2.6, -Z) <-> West (-2.6, +Z)!
	rotation.y = wrapf(rotation.y + step_ang * _uturn_turn_sign, -PI, PI)
	_uturn_accum_rad += step_ang
	current_speed = spd
	_steer_angle_rad = deg_to_rad(28.0 * _uturn_turn_sign)

	var fwd: Vector3 = _get_forward_dir()
	_apply_vehicle_velocity(fwd * current_speed, dt)

	if _uturn_accum_rad >= PI - 0.02:
		heading_dir_z = _uturn_target_heading_z
		rotation.y = PI if heading_dir_z > 0.0 else 0.0
		var lane_mag: float = absf(patrol_lane_x) if absf(patrol_lane_x) >= 0.25 else 2.6
		_active_lane_x = -lane_mag if heading_dir_z > 0.0 else lane_mag
		lane_x = _active_lane_x
		_steer_angle_rad = 0.0
		is_executing_uturn = false
		if _get_wanted_stars() >= 2 and not _deployed_this_alert:
			_set_state(State.INTERCEPTING)
		else:
			_set_state(State.PATROL)


func _process_high_speed_intercept(dt: float) -> void:
	_route_refresh_timer -= dt
	if _route_refresh_timer <= 0.0 or not Engine.is_in_physics_frame() or dt >= 0.10:
		_route_refresh_timer = 0.18
		_resolve_route_bounds()
	if _get_wanted_stars() < 2:
		_set_state(State.PATROL)
		return

	var target_crime: Vector3 = _resolve_target_crime_pos()
	var target_z: float = clampf(target_crime.z, _eff_min_z + 1.2, _eff_max_z - 1.2)
	var cur_pos: Vector3 = _safe_world_pos()
	var dz: float = target_z - cur_pos.z

	if absf(dz) <= deploy_stop_distance_z:
		_brake_and_deploy_at_crime_zone(dt)
		return

	var needed_heading_z: float = 1.0 if dz >= 0.0 else -1.0
	if needed_heading_z * heading_dir_z < 0.0:
		_begin_smooth_uturn(needed_heading_z)
		return

	var spd_now: float = intercept_speed * (1.08 if _get_wanted_stars() >= 3 else 1.0)
	_drive_straight_along_lane(spd_now, dt)
	if is_braking_for_obstacle and absf(dz) <= 8.5:
		_brake_and_deploy_at_crime_zone(dt)


func _brake_and_deploy_at_crime_zone(dt: float) -> void:
	current_speed = move_toward(current_speed, 0.0, 22.0 * dt)
	_steer_angle_rad = 0.0
	_is_overtaking_lane = false
	_obstacle_blocked_timer = 0.0
	_apply_vehicle_velocity(_get_forward_dir() * current_speed, dt)
	if current_speed <= 0.35 or not Engine.is_in_physics_frame():
		current_speed = 0.0
		velocity = Vector3.ZERO
		_deployed_hold_anchor_pos = _safe_world_pos()
		_deployed_crime_snapshot_pos = _resolve_target_crime_pos()
		_set_state(State.DEPLOYED_HOLD)
		if not _deployed_this_alert:
			deploy_officers_now()


func _process_deployed_hold(dt: float) -> void:
	current_speed = 0.0
	is_braking_for_obstacle = false
	_steer_angle_rad = 0.0
	_apply_vehicle_velocity(Vector3.ZERO, dt)
	var stars: int = _get_wanted_stars()
	if stars == 0:
		retire_interceptor_alert()
		return
	if stars < 2:
		_set_state(State.PATROL)
		return

	# Wave C3 Dynamic Re-Dispatch:
	# (1) New reported crime or visible unhidden suspect > 18.0m away -> re-dispatch immediately!
	var cur_pos: Vector3 = _safe_world_pos()
	var latest_crime: Vector3 = _resolve_target_crime_pos()
	if has_reported_crime_pos and last_reported_crime_pos.distance_to(cur_pos) > 18.0:
		_trigger_redispatch_to(last_reported_crime_pos)
		return
	if _has_unhidden_player_beyond(18.0):
		_trigger_redispatch_to(latest_crime)
		return

	# (2) All deployed officers were KO'd or eliminated -> detach downed bodies & re-dispatch backup immediately!
	if _deployed_this_alert and _count_standing_deployed_officers() == 0:
		_deployed_officers.clear()
		_deployed_this_alert = false
		var sweep_z: float = latest_crime.z
		if absf(sweep_z - cur_pos.z) <= deploy_stop_distance_z + 2.0:
			var mid_z: float = (_eff_min_z + _eff_max_z) * 0.5
			sweep_z = (_eff_max_z - 3.5) if cur_pos.z < mid_z else (_eff_min_z + 3.5)
		last_reported_crime_pos = Vector3(_active_lane_x, _spawn_origin.y, sweep_z)
		has_reported_crime_pos = true
		_set_state(State.INTERCEPTING)


func _trigger_redispatch_to(new_crime_pos: Vector3) -> void:
	retire_deployed_officers()
	_deployed_this_alert = false
	_is_overtaking_lane = false
	_obstacle_blocked_timer = 0.0
	last_reported_crime_pos = new_crime_pos
	has_reported_crime_pos = true
	_set_state(State.INTERCEPTING)


func _count_standing_deployed_officers() -> int:
	var count: int = 0
	for off: NPCBrain3D in _get_valid_deployed_officers():
		if not off.is_incapacitated():
			count += 1
	return count


func _has_unhidden_player_beyond(min_dist: float) -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	var self_pos: Vector3 = _safe_world_pos()
	for p3d: Node3D in NPCBrain3D.get_cached_player_nodes(get_tree()):
		if _is_player_jailed_or_hidden(p3d):
			continue
		if self_pos.distance_to(p3d.global_position) > min_dist:
			return true
	return false


func _drive_straight_along_lane(target_spd: float, dt: float) -> void:
	var cur_pos: Vector3 = _safe_world_pos()
	if _lane_overtake_timer > 0.0:
		_lane_overtake_timer = maxf(0.0, _lane_overtake_timer - dt)

	# During active lane-change overtake, merge diagonally into the adjacent clear lane (+2.6 / -2.6)!
	if _is_overtaking_lane:
		var x_diff: float = _active_lane_x - cur_pos.x
		if absf(x_diff) <= 0.38 or _lane_overtake_timer <= 0.0:
			_is_overtaking_lane = false
		else:
			var merge_dir: Vector3 = Vector3(signf(x_diff) * 0.80, 0.0, heading_dir_z * 0.60).normalized()
			var merge_yaw: float = atan2(-merge_dir.x, -merge_dir.z)
			rotation.y = lerp_angle(rotation.y, merge_yaw, minf(1.0, 9.0 * dt))
			_steer_angle_rad = clampf(wrapf(merge_yaw - rotation.y, -PI, PI) * 1.4, deg_to_rad(-28.0), deg_to_rad(28.0))
			if _is_diagonal_merge_blocked(merge_dir):
				is_braking_for_obstacle = true
				current_speed = move_toward(current_speed, 0.0, 14.0 * dt)
			else:
				is_braking_for_obstacle = false
				var merge_spd: float = minf(target_spd, 4.6 if target_spd > 5.0 else 3.6)
				current_speed = move_toward(current_speed, merge_spd, 9.5 * dt)
			_apply_vehicle_velocity(_get_forward_dir() * current_speed, dt)
			return

	var x_err: float = _active_lane_x - cur_pos.x
	var desired_dir: Vector3 = Vector3(clampf(x_err * 0.24, -0.36, 0.36), 0.0, heading_dir_z).normalized()
	var desired_yaw: float = atan2(-desired_dir.x, -desired_dir.z)
	rotation.y = lerp_angle(rotation.y, desired_yaw, minf(1.0, 7.0 * dt))
	_steer_angle_rad = clampf(wrapf(desired_yaw - rotation.y, -PI, PI) * 1.4, deg_to_rad(-24.0), deg_to_rad(24.0))

	_obstacle_poll_timer -= dt
	var check_obs_now: bool = (
		is_braking_for_obstacle
		or _obstacle_poll_timer <= 0.0
		or not Engine.is_in_physics_frame()
		or dt >= 0.05
	)
	if check_obs_now:
		_obstacle_poll_timer = 0.065
		_cached_obstacle_ahead = has_obstacle_ahead()

	if _cached_obstacle_ahead:
		is_braking_for_obstacle = true
		current_speed = move_toward(current_speed, 0.0, 16.0 * dt)
		_obstacle_blocked_timer += dt
		if _obstacle_blocked_timer > 1.2:
			_try_lane_change_overtake_or_dismount(dt)
	else:
		is_braking_for_obstacle = false
		_obstacle_blocked_timer = 0.0
		var accel: float = 11.5 if target_spd > 5.0 else 6.5
		current_speed = move_toward(current_speed, target_spd, accel * dt)

	var fwd: Vector3 = _get_forward_dir()
	_apply_vehicle_velocity(fwd * current_speed, dt)


func _try_lane_change_overtake_or_dismount(dt: float) -> void:
	var lane_mag: float = maxf(absf(patrol_lane_x), 2.6)
	var alt_lane_x: float = lane_mag if _active_lane_x < 0.0 else -lane_mag
	if _is_adjacent_lane_clear_for_overtake(alt_lane_x):
		_active_lane_x = alt_lane_x
		_is_overtaking_lane = true
		_lane_overtake_timer = 7.0
		_obstacle_blocked_timer = 0.0
		is_braking_for_obstacle = false
		return

	# Full 2-lane roadblock: at >= 2 stars, dismount officers on foot immediately rather than sitting paralyzed!
	if _get_wanted_stars() >= 2 and _obstacle_blocked_timer > 1.8:
		_brake_and_deploy_at_crime_zone(dt)
	elif _obstacle_blocked_timer > 2.2:
		_obstacle_blocked_timer = 0.0
		_begin_smooth_uturn(-heading_dir_z)


func _is_adjacent_lane_clear_for_overtake(candidate_lane_x: float) -> bool:
	if not is_inside_tree() or get_world_3d() == null or get_world_3d().direct_space_state == null:
		return true
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var cur_pos: Vector3 = _safe_world_pos()
	var probe_start: Vector3 = Vector3(candidate_lane_x, cur_pos.y + 0.68, cur_pos.z - heading_dir_z * 1.0)
	var probe_end: Vector3 = Vector3(candidate_lane_x, cur_pos.y + 0.68, cur_pos.z + heading_dir_z * (obstacle_detect_distance + 3.2))
	var excl: Array[RID] = [get_rid()]
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(probe_start, probe_end, MASK_OBSTACLE_BRAKE)
	q.collide_with_areas = true
	q.collide_with_bodies = true
	q.exclude = excl
	if not space.intersect_ray(q).is_empty():
		return false
	if get_tree() != null:
		for g: String in ["player", "players", "npc", "guard_dog", "stealable_car", "team_van", "armored_truck"]:
			for n: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), g):
				if n != self and n is Node3D and is_instance_valid(n) and (n as Node3D).is_inside_tree():
					var n3d_adj: Node3D = n as Node3D
					if ("is_being_carried" in n3d_adj and bool(n3d_adj.get("is_being_carried"))) or ("is_hidden_in_cover" in n3d_adj and bool(n3d_adj.get("is_hidden_in_cover"))):
						continue
					var p: Vector3 = n3d_adj.global_position
					var lat_adj_lim: float = 2.65 if g == "team_van" else 1.60
					var back_lim: float = -5.4 if g == "team_van" else -2.6
					var fwd_lim: float = obstacle_detect_distance + (7.5 if g == "team_van" else 4.2)
					if absf(p.x - candidate_lane_x) <= lat_adj_lim and (p.z - cur_pos.z) * heading_dir_z > back_lim and (p.z - cur_pos.z) * heading_dir_z < fwd_lim:
						return false
	return true


func _is_diagonal_merge_blocked(merge_dir: Vector3) -> bool:
	if not is_inside_tree() or get_world_3d() == null or get_world_3d().direct_space_state == null:
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var start_pt: Vector3 = _safe_world_pos() + Vector3(0.0, 0.68, 0.0) + merge_dir * 1.95
	var end_pt: Vector3 = start_pt + merge_dir * 1.55
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(start_pt, end_pt, MASK_OBSTACLE_BRAKE)
	q.collide_with_areas = true
	q.collide_with_bodies = true
	q.exclude = [get_rid()]
	return not space.intersect_ray(q).is_empty()


func has_obstacle_ahead() -> bool:
	if not is_inside_tree():
		return false
	var self_pos: Vector3 = _safe_world_pos()
	var fwd: Vector3 = _get_forward_dir()
	var right: Vector3 = _get_right_dir()

	# 1. Physics raycast sweep from front bumper across left/center/right bumper width
	if get_world_3d() != null and get_world_3d().direct_space_state != null:
		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		var excl: Array[RID] = [get_rid()]
		if state in [State.PATROL, State.UTURN] and get_tree() != null:
			for v_n: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), "team_van"):
				if v_n is CollisionObject3D and is_instance_valid(v_n) and (v_n as Node3D).is_inside_tree():
					var v3d: Node3D = v_n as Node3D
					var pt_c: Vector3 = v3d.to_global(Vector3(0.0, 0.0, TEAM_VAN_CAB_LOCAL_Z))
					var pt_r: Vector3 = v3d.to_global(Vector3(0.0, 0.0, TEAM_VAN_RAMP_LOCAL_Z))
					var gap_v: float = minf(absf(pt_c.z - self_pos.z), absf(pt_r.z - self_pos.z)) - CRUISER_FRONT_EXTENT_M
					if gap_v >= 3.45:
						excl.append((v_n as CollisionObject3D).get_rid())
		for off: NPCBrain3D in _deployed_officers:
			if off != null and is_instance_valid(off):
				excl.append(off.get_rid())
				if off.head_hitbox != null and is_instance_valid(off.head_hitbox):
					excl.append(off.head_hitbox.get_rid())
				if off.body_hitbox != null and is_instance_valid(off.body_hitbox):
					excl.append(off.body_hitbox.get_rid())
		for lat_x: float in [0.0, -0.72, 0.72]:
			# Start ray inside front half of hull (0.65m) so close-range (< 2.15m) standing/downed NPCs or players have ZERO bumper blindspot!
			var ray_start: Vector3 = self_pos + Vector3(0.0, 0.58, 0.0) + right * lat_x + fwd * 0.65
			var ray_end: Vector3 = self_pos + Vector3(0.0, 0.58, 0.0) + right * lat_x + fwd * (2.15 + obstacle_detect_distance)
			var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				ray_start, ray_end, MASK_OBSTACLE_BRAKE
			)
			q.collide_with_areas = true
			q.collide_with_bodies = true
			q.exclude = excl
			var hit: Dictionary = space.intersect_ray(q)
			if not hit.is_empty():
				return true

	# 2. Group proximity guard for players, standing/downed NPCs, guard dogs & vehicles directly in lane ahead
	if get_tree() != null:
		for g: String in ["player", "players", "npc", "guard_dog", "stealable_car", "team_van", "armored_truck"]:
			var extra_half_len: float = 5.35 if g == "team_van" else (2.85 if g == "armored_truck" else (1.85 if g in ["npc", "guard_dog"] else 2.25))
			var min_fwd_proj: float = 0.20 if g in ["npc", "guard_dog", "player", "players"] else 1.15
			var lat_half_lim: float = (TEAM_VAN_HALF_WIDTH_M + 0.96) if g == "team_van" else 1.65
			for n: Node in NPCBrain3D.get_cached_group_nodes(get_tree(), g):
				if n == self or not (n is Node3D) or not is_instance_valid(n):
					continue
				var n3d: Node3D = n as Node3D
				if not n3d.is_inside_tree():
					continue
				if g == "team_van" and state in [State.PATROL, State.UTURN]:
					var pt_c2: Vector3 = n3d.to_global(Vector3(0.0, 0.0, TEAM_VAN_CAB_LOCAL_Z))
					var pt_r2: Vector3 = n3d.to_global(Vector3(0.0, 0.0, TEAM_VAN_RAMP_LOCAL_Z))
					var gap_v2: float = minf(absf(pt_c2.z - self_pos.z), absf(pt_r2.z - self_pos.z)) - CRUISER_FRONT_EXTENT_M
					if gap_v2 >= 3.45:
						continue
				if ("is_being_carried" in n3d and bool(n3d.get("is_being_carried"))) or ("is_hidden_in_cover" in n3d and bool(n3d.get("is_hidden_in_cover"))):
					continue
				if g == "npc" and n3d is NPCBrain3D and _deployed_officers.has(n3d as NPCBrain3D):
					var rel_dep: Vector3 = n3d.global_position - self_pos
					if absf(rel_dep.dot(right)) > 1.25:
						continue
				var rel: Vector3 = n3d.global_position - self_pos
				rel.y = 0.0
				var fwd_proj: float = rel.dot(fwd)
				var lat_proj: float = absf(rel.dot(right))
				if fwd_proj > min_fwd_proj and fwd_proj <= obstacle_detect_distance + extra_half_len and lat_proj <= lat_half_lim:
					return true
				# Check ragdolled NPC head position as well so an outstretched corpse head in the lane triggers braking!
				if g == "npc" and "head_hitbox" in n3d:
					var h_hb: Variant = n3d.get("head_hitbox")
					if h_hb is Node3D and is_instance_valid(h_hb) and (h_hb as Node3D).is_inside_tree():
						var h_rel: Vector3 = (h_hb as Node3D).global_position - self_pos
						h_rel.y = 0.0
						var h_fwd: float = h_rel.dot(fwd)
						var h_lat: float = absf(h_rel.dot(right))
						if h_fwd > 0.20 and h_fwd <= obstacle_detect_distance + 1.65 and h_lat <= 1.65:
							return true
	return false


func _has_world_wall_ahead(clearance_dist: float) -> bool:
	if not is_inside_tree() or get_world_3d() == null or get_world_3d().direct_space_state == null:
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var self_pos: Vector3 = _safe_world_pos()
	var fwd: Vector3 = _get_forward_dir()
	var start_pt: Vector3 = self_pos + Vector3(0.0, 0.85, 0.0)
	var end_pt: Vector3 = start_pt + fwd * maxf(clearance_dist, 2.5)
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(start_pt, end_pt, LAYER_WORLD_WALL)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.exclude = [get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return false
	var hit_normal: Vector3 = hit.get("normal", Vector3.UP) as Vector3
	return absf(hit_normal.y) < 0.5


func _apply_vehicle_velocity(horiz_vel: Vector3, dt: float) -> void:
	velocity.x = horiz_vel.x
	velocity.z = horiz_vel.z
	if not is_on_floor():
		if not _has_floor_below():
			velocity.y = 0.0
		else:
			velocity.y -= 18.0 * dt
	elif velocity.y < 0.0:
		velocity.y = 0.0

	if not is_inside_tree():
		position += Vector3(velocity.x, 0.0, velocity.z) * dt
		return

	if Engine.is_in_physics_frame():
		move_and_slide()
	else:
		var horiz_step: Vector3 = Vector3(velocity.x, 0.0, velocity.z) * dt
		if horiz_step.length_squared() > 0.0000001:
			move_and_collide(horiz_step)
		if absf(velocity.y) > 0.0001:
			var vert_hit: KinematicCollision3D = move_and_collide(Vector3(0.0, velocity.y * dt, 0.0))
			if vert_hit != null and velocity.y < 0.0:
				velocity.y = 0.0

	if not is_on_floor() and global_position.y < _spawn_origin.y - 0.02 and not _has_floor_below():
		global_position.y = _spawn_origin.y
		velocity.y = 0.0


func _has_floor_below() -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return false
	var c: Vector3 = _safe_world_pos()
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		c + Vector3(0.0, 0.6, 0.0), c + Vector3(0.0, -3.5, 0.0), LAYER_WORLD_WALL
	)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.exclude = [get_rid()]
	return not space.intersect_ray(q).is_empty()


## Officer Deployment (±1.55m >= ±1.40m Lateral Flank, Zero Overlap!) & 0-Star Clean Retirement

func deploy_officers_now() -> Array[NPCBrain3D]:
	var valid_existing: Array[NPCBrain3D] = _get_valid_deployed_officers()
	if valid_existing.size() >= deploy_officer_count:
		_deployed_this_alert = true
		return valid_existing

	if _police_packed == null and ResourceLoader.exists(police_scene_path):
		_police_packed = load(police_scene_path) as PackedScene
	if _police_packed == null or not is_inside_tree():
		return valid_existing

	var spawn_parent: Node = get_parent()
	if spawn_parent == null and get_tree() != null:
		spawn_parent = get_tree().current_scene
	if spawn_parent == null:
		return valid_existing

	var base_pos: Vector3 = _safe_world_pos()
	var right_vec: Vector3 = _get_right_dir()
	var fwd_vec: Vector3 = _get_forward_dir()
	var flank_dist: float = maxf(deploy_lateral_offset, 1.45)
	var crime_target: Vector3 = _resolve_target_crime_pos()

	var flank_offsets: Array[Vector3] = [
		-right_vec * flank_dist + fwd_vec * 0.60,
		right_vec * flank_dist - fwd_vec * 0.60,
	]

	var to_spawn: int = maxi(deploy_officer_count - valid_existing.size(), 0)
	var send_client_rpc: bool = _can_send_rpc() and is_multiplayer_authority()
	var next_name_idx: int = 1
	for i: int in range(to_spawn):
		var inst: Node = _police_packed.instantiate()
		if not (inst is NPCBrain3D):
			if inst != null:
				inst.queue_free()
			continue
		var officer: NPCBrain3D = inst as NPCBrain3D
		while spawn_parent.get_node_or_null("%s_Officer_%d" % [name, next_name_idx]) != null:
			next_name_idx += 1
		var exact_node_name: String = "%s_Officer_%d" % [name, next_name_idx]
		next_name_idx += 1
		officer.name = exact_node_name
		officer.npc_display_name_vi = "Cảnh Sát Cơ Động #%d" % (_deployed_officers.size() + 1)
		officer.dispatched_by_spawner = true
		officer._net_sync_timer = 0.16

		var off_vec: Vector3 = flank_offsets[i % flank_offsets.size()]
		if i >= 2:
			off_vec += fwd_vec * float(i) * 1.35
		var spawn_world_pos: Vector3 = _resolve_clear_flank_pos(base_pos, off_vec)
		spawn_parent.add_child(officer)
		officer.global_position = spawn_world_pos
		if send_client_rpc:
			_rpc_client_spawn_deployed_officer.rpc(exact_node_name, spawn_world_pos, officer.rotation.y)
		officer.last_known_threat_pos = crime_target
		officer.has_threat_pos = true
		officer.investigate_point(crime_target, 16.0)
		_deployed_officers.append(officer)

	_deployed_this_alert = true
	var out: Array[NPCBrain3D] = _get_valid_deployed_officers()
	officers_deployed.emit(out, base_pos)
	return out


func _resolve_clear_flank_pos(center_pos: Vector3, desired_offset: Vector3) -> Vector3:
	var candidate: Vector3 = Vector3(center_pos.x + desired_offset.x, center_pos.y, center_pos.z + desired_offset.z)
	if not is_inside_tree() or get_world_3d() == null:
		return candidate
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return candidate
	var ray_from: Vector3 = center_pos + Vector3(0.0, 0.95, 0.0)
	var ray_to: Vector3 = candidate + Vector3(0.0, 0.95, 0.0)
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		ray_from, ray_to, LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.exclude = [get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return candidate
	var hit_pt: Vector3 = hit["position"] as Vector3
	var safe_dir: Vector3 = (hit_pt - ray_from)
	safe_dir.y = 0.0
	if safe_dir.length() > 0.65:
		return Vector3(center_pos.x, center_pos.y, center_pos.z) + safe_dir.normalized() * maxf(safe_dir.length() - 0.45, 1.40)
	return candidate


func get_deployed_officers() -> Array[NPCBrain3D]:
	return _get_valid_deployed_officers()


func get_deployed_officer_count() -> int:
	return _get_valid_deployed_officers().size()


func _get_valid_deployed_officers() -> Array[NPCBrain3D]:
	var clean: Array[NPCBrain3D] = []
	for off: NPCBrain3D in _deployed_officers:
		if off != null and is_instance_valid(off) and off.is_inside_tree():
			clean.append(off)
	_deployed_officers = clean
	return clean.duplicate()


func retire_deployed_officers() -> int:
	if _can_send_rpc() and is_multiplayer_authority():
		_rpc_client_retire_deployed_officers.rpc()
	return _retire_deployed_officers_local()


func _retire_deployed_officers_local() -> int:
	var retired: int = 0
	var remaining_incap: Array[NPCBrain3D] = []
	for off: NPCBrain3D in _deployed_officers:
		if off == null or not is_instance_valid(off):
			continue
		if off.is_incapacitated() or off.is_being_carried:
			remaining_incap.append(off)
			continue
		off.set_physics_process(false)
		retired += 1
		off.queue_free()
	_deployed_officers = remaining_incap
	if retired > 0:
		officers_retired.emit(retired)
	return retired


func retire_interceptor_alert() -> int:
	var was_siren: bool = siren_active
	siren_active = false
	lightbar_active = false
	_deployed_this_alert = false
	has_reported_crime_pos = false
	_has_last_seen_open_player_pos = false
	is_executing_uturn = false
	_is_overtaking_lane = false
	_obstacle_blocked_timer = 0.0
	_set_lightbar_visuals_off()
	var retired_cnt: int = retire_deployed_officers()
	if was_siren:
		interceptor_siren_toggled.emit(false)
	if state != State.PATROL:
		_set_state(State.PATROL)
	return retired_cnt


func _is_player_jailed_or_hidden(p3d: Node3D) -> bool:
	if p3d == null or not is_instance_valid(p3d):
		return true
	if "is_jailed" in p3d and bool(p3d.get("is_jailed")):
		return true
	if p3d.has_method("is_cuffed_or_jailed") and bool(p3d.call("is_cuffed_or_jailed")):
		return true
	if "is_hidden_in_spot" in p3d and bool(p3d.get("is_hidden_in_spot")):
		return true
	if p3d.has_method("is_hidden_in_hiding_spot") and bool(p3d.call("is_hidden_in_hiding_spot")):
		return true
	if p3d.has_method("is_hidden") and bool(p3d.call("is_hidden")):
		return true
	return false


func _update_last_seen_open_player_pos() -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	var best_p: Node3D = null
	var best_d: float = INF
	var self_pos: Vector3 = _safe_world_pos()
	for p3d: Node3D in NPCBrain3D.get_cached_player_nodes(get_tree()):
		if _is_player_jailed_or_hidden(p3d):
			continue
		var d: float = self_pos.distance_to(p3d.global_position)
		if d < best_d:
			best_d = d
			best_p = p3d
	if best_p != null:
		_last_seen_open_player_pos = best_p.global_position
		_has_last_seen_open_player_pos = true


func _resolve_target_crime_pos() -> Vector3:
	if has_reported_crime_pos:
		return last_reported_crime_pos
	# NEVER read best_p.global_position when best_p.is_hidden_in_spot == true (zero closet/bush wallhack GPS!)
	if is_inside_tree() and get_tree() != null:
		var best_p: Node3D = null
		var best_d: float = INF
		var self_pos: Vector3 = _safe_world_pos()
		for p3d: Node3D in NPCBrain3D.get_cached_player_nodes(get_tree()):
			if _is_player_jailed_or_hidden(p3d):
				continue
			var d: float = self_pos.distance_to(p3d.global_position)
			if d < best_d:
				best_d = d
				best_p = p3d
		if best_p != null:
			_last_seen_open_player_pos = best_p.global_position
			_has_last_seen_open_player_pos = true
			return best_p.global_position
	if _has_last_seen_open_player_pos:
		return _last_seen_open_player_pos
	var mid_z: float = (_eff_min_z + _eff_max_z) * 0.5
	var sweep_z: float = (_eff_max_z - 4.5) if _safe_world_pos().z < mid_z else (_eff_min_z + 4.5)
	return Vector3(_active_lane_x, _spawn_origin.y, sweep_z)


## Wheel Spin, Front Steering, Alternating Red/Blue Lightbar & Ping Highlight

func trigger_curb_suspension_jolt(vertical_impulse: float = 0.72) -> void:
	_heave_vel += clampf(vertical_impulse, -1.6, 1.6)
	_pitch_vel += deg_to_rad(-22.0) * signf(vertical_impulse)


func _update_chassis_spring_damper(dt: float) -> void:
	if dt <= 0.0001 or visual_root == null:
		return
	var cur_pos: Vector3 = _safe_world_pos()
	if not _susp_initialized:
		_susp_initialized = true
		_prev_speed_for_susp = current_speed
		_prev_yaw_for_susp = rotation.y
		_prev_world_y_for_susp = cur_pos.y

	var safe_dt: float = clampf(dt, 0.002, 0.12)
	var accel_long: float = clampf((current_speed - _prev_speed_for_susp) / safe_dt, -24.0, 18.0)
	var yaw_rate: float = clampf(wrapf(rotation.y - _prev_yaw_for_susp, -PI, PI) / safe_dt, -3.5, 3.5)
	var dy_world: float = cur_pos.y - _prev_world_y_for_susp
	_prev_speed_for_susp = current_speed
	_prev_yaw_for_susp = rotation.y
	_prev_world_y_for_susp = cur_pos.y

	# Detect curb / elevation step for spring bounce!
	if absf(dy_world) > 0.012 and absf(dy_world) < 0.45 and current_speed > 0.4:
		_heave_vel += clampf(dy_world * 12.5, -0.95, 0.95)

	# Longitudinal pitch: braking nose-dive (negative pitch around +X tilts -Z nose DOWN!) vs acceleration rear-squat (+X)
	var target_pitch: float = clampf(accel_long * deg_to_rad(0.42), deg_to_rad(-6.8), deg_to_rad(4.6))
	if is_braking_for_obstacle and current_speed > 0.25:
		target_pitch = minf(target_pitch, deg_to_rad(-4.8))

	# Lateral chase/U-turn body roll: centrifugal lean outward proportional to v * omega
	var lat_accel: float = current_speed * yaw_rate
	var target_roll: float = clampf(lat_accel * deg_to_rad(1.15), deg_to_rad(-8.5), deg_to_rad(8.5))

	# Second-order Hooke spring-damper integration (omega_n ~ 13 rad/s, underdamped crisp settle)
	var k_rot: float = 165.0
	var c_rot: float = 19.5
	_pitch_vel += ((target_pitch - chassis_pitch_rad) * k_rot - _pitch_vel * c_rot) * safe_dt
	chassis_pitch_rad = clampf(chassis_pitch_rad + _pitch_vel * safe_dt, deg_to_rad(-9.5), deg_to_rad(7.5))

	_roll_vel += ((target_roll - chassis_roll_rad) * k_rot - _roll_vel * c_rot) * safe_dt
	chassis_roll_rad = clampf(chassis_roll_rad + _roll_vel * safe_dt, deg_to_rad(-11.0), deg_to_rad(11.0))

	var k_heave: float = 165.0
	var c_heave: float = 14.5
	_heave_vel += ((-chassis_heave_y) * k_heave - _heave_vel * c_heave) * safe_dt
	chassis_heave_y = clampf(chassis_heave_y + _heave_vel * safe_dt, -0.075, 0.085)

	_engine_vibe_phase = fmod(_engine_vibe_phase + safe_dt * (34.0 + current_speed * 3.2), TAU)
	var idle_vibe_y: float = sin(_engine_vibe_phase) * (0.0022 if current_speed < 0.5 else 0.0038)

	visual_root.position.y = chassis_heave_y + idle_vibe_y
	visual_root.rotation.x = chassis_pitch_rad
	visual_root.rotation.z = chassis_roll_rad

	if lightbar_pivot != null:
		lightbar_pivot.position = Vector3(0.0, 1.46 + chassis_heave_y + idle_vibe_y, 0.02)
		lightbar_pivot.rotation.x = chassis_pitch_rad
		lightbar_pivot.rotation.z = chassis_roll_rad

	if _taillight_brake_mat != null:
		var braking_hard: bool = is_braking_for_obstacle or accel_long < -2.2 or state == State.DEPLOYED_HOLD
		_taillight_brake_mat.emission_energy_multiplier = 2.65 if braking_hard else 0.65
		_taillight_brake_mat.albedo_color = Color(1.0, 0.12, 0.14, 1.0) if braking_hard else Color(0.62, 0.06, 0.08, 1.0)


func _animate_wheels_and_lightbar(dt: float) -> void:
	if absf(current_speed) > 0.02:
		_wheel_spin_angle = fmod(_wheel_spin_angle - (current_speed / 0.34) * dt, TAU)

	var spin_basis := Basis(Vector3.RIGHT, _wheel_spin_angle)
	var steer_spin_basis := Basis(Vector3.UP, _steer_angle_rad) * spin_basis
	for front_w: Node3D in [_wheel_fl, _wheel_fr]:
		if front_w != null:
			var rest_fb: Basis = _wheel_rest_basis.get(front_w.get_instance_id(), Basis.IDENTITY) as Basis
			front_w.transform.basis = (steer_spin_basis * rest_fb).orthonormalized()

	for rear_w: Node3D in [_wheel_rl, _wheel_rr]:
		if rear_w != null:
			var rest_rb: Basis = _wheel_rest_basis.get(rear_w.get_instance_id(), Basis.IDENTITY) as Basis
			rear_w.transform.basis = (spin_basis * rest_rb).orthonormalized()

	if lightbar_active:
		# Authentic Law-Enforcement Double-Strobe Pursuit Rhythm (Red-Red -> Blue-Blue + Takedown pulse)
		_lightbar_phase = fmod(_lightbar_phase + dt * 13.5, TAU)
		var cyc: float = _lightbar_phase / TAU
		var red_side: bool = cyc < 0.5
		var half_t: float = fmod(cyc * 2.0, 1.0)
		var double_pulse: bool = (half_t >= 0.03 and half_t < 0.34) or (half_t >= 0.48 and half_t < 0.86)
		var red_on: bool = red_side and double_pulse
		var blue_on: bool = (not red_side) and double_pulse
		if red_lightbar_spot != null:
			red_lightbar_spot.visible = red_side
			red_lightbar_spot.light_energy = 2.25 if red_on else 0.35
			red_lightbar_spot.rotation.y = deg_to_rad(65.0) + sin(_lightbar_phase * 0.5) * deg_to_rad(28.0)
		if blue_lightbar_spot != null:
			blue_lightbar_spot.visible = not red_side
			blue_lightbar_spot.light_energy = 2.25 if blue_on else 0.35
			blue_lightbar_spot.rotation.y = deg_to_rad(-65.0) - sin(_lightbar_phase * 0.5) * deg_to_rad(28.0)
		if red_road_bounce_light != null:
			red_road_bounce_light.visible = true
			red_road_bounce_light.light_energy = 2.85 if red_on else 0.16
			red_road_bounce_light.position.x = -1.25 - sin(_lightbar_phase * 0.5) * 0.45
		if blue_road_bounce_light != null:
			blue_road_bounce_light.visible = true
			blue_road_bounce_light.light_energy = 2.85 if blue_on else 0.16
			blue_road_bounce_light.position.x = 1.25 + sin(_lightbar_phase * 0.5) * 0.45
		var high_beam_boost: float = 1.95 + 0.25 * (1.0 if double_pulse else 0.0)
		if headlight_left_spot != null:
			headlight_left_spot.light_energy = high_beam_boost if red_side else 1.50
		if headlight_right_spot != null:
			headlight_right_spot.light_energy = high_beam_boost if (not red_side) else 1.50
		if cab_interior_light != null:
			cab_interior_light.light_energy = 0.66
		if _red_beacon_mat != null:
			_red_beacon_mat.albedo_color = Color(1.0, 0.14, 0.18, 1.0) if red_on else Color(0.28, 0.04, 0.06, 1.0)
			_red_beacon_mat.emission_energy_multiplier = 2.65 if red_on else (0.32 if red_side else 0.06)
		if _blue_beacon_mat != null:
			_blue_beacon_mat.albedo_color = Color(0.16, 0.52, 1.0, 1.0) if blue_on else Color(0.05, 0.12, 0.34, 1.0)
			_blue_beacon_mat.emission_energy_multiplier = 2.65 if blue_on else (0.32 if (not red_side) else 0.06)
		if _takedown_beacon_mat != null:
			var td_pulse: bool = (half_t >= 0.36 and half_t < 0.48) or (half_t >= 0.88)
			_takedown_beacon_mat.emission_energy_multiplier = 1.50 if td_pulse else 0.22
	else:
		_set_lightbar_visuals_off()

	_update_braking_dust_visuals(dt)


func _update_braking_dust_visuals(dt: float) -> void:
	if _braking_dust_root == null or _braking_dust_mat == null:
		return
	var scrubbing_now: bool = is_braking_for_obstacle and current_speed > 0.45
	var target_alpha: float = 0.32 if scrubbing_now else 0.0
	_braking_dust_alpha = move_toward(_braking_dust_alpha, target_alpha, dt * (1.8 if scrubbing_now else 1.2))
	if _braking_dust_alpha <= 0.015:
		_braking_dust_root.visible = false
		return
	_braking_dust_root.visible = true
	_braking_dust_mat.albedo_color = Color(0.58, 0.62, 0.68, _braking_dust_alpha)
	_braking_dust_phase = fmod(_braking_dust_phase + dt * 2.6, 1.0)
	for idx: int in range(_braking_dust_puffs.size()):
		var puff: MeshInstance3D = _braking_dust_puffs[idx]
		if puff == null or not is_instance_valid(puff):
			continue
		var side_s: float = -1.0 if (idx % 2 == 0) else 1.0
		var t: float = fmod(_braking_dust_phase + float(idx) * 0.25, 1.0)
		puff.position = Vector3(side_s * (0.86 + t * 0.18), 0.12 + t * 0.26, 1.38 + t * 0.55)
		puff.scale = Vector3.ONE * lerpf(0.55, 1.45, t)


func _set_lightbar_visuals_off() -> void:
	if red_lightbar_spot != null:
		red_lightbar_spot.visible = false
	if blue_lightbar_spot != null:
		blue_lightbar_spot.visible = false
	if red_road_bounce_light != null:
		red_road_bounce_light.visible = false
	if blue_road_bounce_light != null:
		blue_road_bounce_light.visible = false
	if headlight_left_spot != null:
		headlight_left_spot.light_energy = 1.55
	if headlight_right_spot != null:
		headlight_right_spot.light_energy = 1.55
	if cab_interior_light != null:
		cab_interior_light.light_energy = 0.44
	if _red_beacon_mat != null:
		_red_beacon_mat.albedo_color = Color(0.32, 0.05, 0.08, 1.0)
		_red_beacon_mat.emission_energy_multiplier = 0.10
	if _blue_beacon_mat != null:
		_blue_beacon_mat.albedo_color = Color(0.06, 0.14, 0.36, 1.0)
		_blue_beacon_mat.emission_energy_multiplier = 0.10
	if _takedown_beacon_mat != null:
		_takedown_beacon_mat.emission_energy_multiplier = 0.0


func apply_ping_highlight(duration: float = 5.0) -> void:
	ping_highlight_timer = maxf(duration, 0.1)
	is_ping_highlighted = true
	if _ping_overlay_material == null:
		_ping_overlay_material = StandardMaterial3D.new()
		_ping_overlay_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ping_overlay_material.no_depth_test = true
		_ping_overlay_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ping_overlay_material.albedo_color = Color(1.0, 0.16, 0.16, 0.50)
		_ping_overlay_material.grow = true
		_ping_overlay_material.grow_amount = 0.028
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


func is_siren_active() -> bool:
	return siren_active


func is_lightbar_active() -> bool:
	return lightbar_active


func _get_forward_dir() -> Vector3:
	var b: Basis = global_transform.basis if is_inside_tree() else transform.basis
	var f: Vector3 = Vector3(-b.z.x, 0.0, -b.z.z)
	if f.length_squared() < 0.0001:
		return Vector3(0.0, 0.0, heading_dir_z)
	return f.normalized()


func _get_right_dir() -> Vector3:
	var b: Basis = global_transform.basis if is_inside_tree() else transform.basis
	var r: Vector3 = Vector3(b.x.x, 0.0, b.x.z)
	if r.length_squared() < 0.0001:
		return Vector3.RIGHT
	return r.normalized()


func _set_state(new_state: State) -> void:
	if state == new_state:
		return
	var prev: int = int(state)
	state = new_state
	state_changed.emit(prev, int(new_state))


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


func _play_sfx_3d(sfx_id: String, pos: Vector3, vol_db: float = 0.0) -> void:
	if not is_inside_tree():
		return
	var sfx: Node = get_tree().root.get_node_or_null("SfxManager")
	if sfx != null and sfx.has_method("play_3d"):
		sfx.call("play_3d", sfx_id, pos, vol_db, 0.05, false)


func _safe_world_pos() -> Vector3:
	return global_position if is_inside_tree() else position


## Co-op Host-Authoritative Vehicle Synchronization

func is_network_authority() -> bool:
	if not _can_send_rpc():
		return true
	return is_multiplayer_authority()


func _can_send_rpc() -> bool:
	if not is_inside_tree() or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return false
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return false
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_client_spawn_deployed_officer(node_name: String, spawn_pos: Vector3, rot_y: float) -> void:
	if not is_inside_tree():
		return
	var spawn_parent: Node = get_parent()
	if spawn_parent == null and get_tree() != null:
		spawn_parent = get_tree().current_scene
	if spawn_parent == null:
		return

	var existing: Node = spawn_parent.get_node_or_null(node_name)
	if existing is NPCBrain3D:
		var ex_off: NPCBrain3D = existing as NPCBrain3D
		ex_off.global_position = spawn_pos
		ex_off.rotation.y = rot_y
		if not _deployed_officers.has(ex_off):
			_deployed_officers.append(ex_off)
		return

	if _police_packed == null and ResourceLoader.exists(police_scene_path):
		_police_packed = load(police_scene_path) as PackedScene
	if _police_packed == null:
		return

	var inst: Node = _police_packed.instantiate()
	if not (inst is NPCBrain3D):
		if inst != null:
			inst.queue_free()
		return
	var officer: NPCBrain3D = inst as NPCBrain3D
	officer.name = node_name
	officer.npc_display_name_vi = "Cảnh Sát Cơ Động"
	officer.dispatched_by_spawner = true
	spawn_parent.add_child(officer)
	officer.global_position = spawn_pos
	officer.rotation.y = rot_y
	_deployed_officers.append(officer)


@rpc("authority", "call_remote", "reliable")
func _rpc_client_retire_deployed_officers() -> void:
	_retire_deployed_officers_local()


func _broadcast_interceptor_net_tick(dt: float) -> void:
	if not _can_send_rpc() or not is_multiplayer_authority():
		return
	_net_sync_timer -= dt
	if _net_sync_timer > 0.0:
		return
	_net_sync_timer = 0.070
	_rpc_sync_interceptor_tick.rpc(
		global_position,
		rotation.y,
		current_speed,
		int(state),
		siren_active,
		_steer_angle_rad
	)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_interceptor_tick(
	sync_pos: Vector3,
	sync_yaw: float,
	sync_spd: float,
	sync_state_int: int,
	sync_siren: bool,
	sync_steer: float
) -> void:
	if is_inside_tree():
		global_position = global_position.lerp(sync_pos, 0.55)
	rotation.y = lerp_angle(rotation.y, sync_yaw, 0.55)
	current_speed = sync_spd
	_steer_angle_rad = sync_steer
	siren_active = sync_siren
	lightbar_active = sync_siren
	var st: State = int(sync_state_int) as State
	if state != st:
		_set_state(st)
