class_name SecurityCamera3D
extends StaticBody3D

## Sweeping security camera that spots intruding players and unreported bodies,
## can be disabled at Hacker Lv1, emits a Fake Alarm distraction at Hacker Lv2,
## and syncs state & SFX across Co-op peers.

signal camera_disabled(peer_id: int)
signal camera_alarm_triggered(reason: String, world_pos: Vector3)
signal fake_alarm_triggered(peer_id: int, world_pos: Vector3)

const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_WORLD_WALL: int = 1 << 0

@export var sweep_angle_deg: float = 50.0
@export var sweep_speed: float = 0.85
@export var view_distance: float = 14.0
@export var fov_deg: float = 65.0
@export var fake_alarm_noise_radius: float = 30.0
@export var detection_alarm_cooldown_sec: float = 6.0
@export var warning_grace_sec: float = 1.2

var is_disabled: bool = false
var fake_alarm_active: bool = false
var fake_alarm_timer: float = 0.0
var is_pinged: bool = false
var ping_timer: float = 0.0
var detection_charge: float = 0.0
var has_triggered_alarm: bool = false

var _sweep_time: float = 0.0
var _base_yaw: float = 0.0
var _alarm_cooldown: float = 0.0
var _beep_cooldown: float = 0.0
var _ping_mat: StandardMaterial3D = null
var _cone_mat: StandardMaterial3D = null
var _cone_shader_mat: ShaderMaterial = null

const FALLBACK_CONE_SHADER_CODE: String = """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;
uniform vec4 cone_color : source_color = vec4(1.00, 0.14, 0.16, 0.13);
uniform float cone_intensity : hint_range(0.0, 3.0) = 1.0;
uniform float fresnel_power : hint_range(0.5, 6.0) = 1.9;
uniform float near_fade_min : hint_range(0.0, 5.0) = 0.45;
uniform float near_fade_max : hint_range(0.2, 10.0) = 1.85;
uniform float cone_height : hint_range(0.4, 16.0) = 3.8;
uniform float pulse_speed : hint_range(0.0, 8.0) = 2.4;
varying float v_local_y;
void vertex() { v_local_y = VERTEX.y; }
void fragment() {
	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float edge_rolloff = pow(ndotv, fresnel_power);
	float cam_fade = smoothstep(near_fade_min, near_fade_max, length(VERTEX));
	float h01 = clamp((v_local_y / max(cone_height, 0.1)) + 0.5, 0.0, 1.0);
	float axial_atten = smoothstep(0.0, 0.40, h01) * (1.0 - smoothstep(0.93, 1.0, h01)) * mix(0.28, 1.0, h01);
	float scan_ripple = 0.88 + 0.12 * sin(h01 * 18.0 - TIME * pulse_speed);
	ALBEDO = cone_color.rgb;
	ALPHA = clamp(cone_color.a * cone_intensity * edge_rolloff * cam_fade * axial_atten * scan_ripple, 0.0, 1.0);
}
"""

@onready var swivel_head: Node3D = get_node_or_null("SwivelHead") as Node3D
@onready var lens_mesh: MeshInstance3D = get_node_or_null("SwivelHead/LensMesh") as MeshInstance3D
@onready var scan_cone_mesh: MeshInstance3D = get_node_or_null("SwivelHead/ScanConeMesh") as MeshInstance3D


func _ready() -> void:
	add_to_group("security_camera")
	add_to_group("pingable")
	add_to_group("interactable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL
	_base_yaw = rotation.y
	_ensure_visuals()
	_update_lens_color()


func _physics_process(delta: float) -> void:
	if _alarm_cooldown > 0.0:
		_alarm_cooldown = maxf(0.0, _alarm_cooldown - delta)
	if _beep_cooldown > 0.0:
		_beep_cooldown = maxf(0.0, _beep_cooldown - delta)

	if is_pinged:
		ping_timer = maxf(0.0, ping_timer - delta)
		if ping_timer <= 0.0:
			clear_ping_highlight()

	if fake_alarm_active:
		fake_alarm_timer = maxf(0.0, fake_alarm_timer - delta)
		if fake_alarm_timer <= 0.0:
			fake_alarm_active = false
			_update_lens_color()

	if is_disabled:
		detection_charge = 0.0
		if scan_cone_mesh != null:
			scan_cone_mesh.visible = false
		return

	if scan_cone_mesh != null:
		scan_cone_mesh.visible = true

	_sweep_time += delta * sweep_speed
	var yaw_offset: float = deg_to_rad(sweep_angle_deg) * sin(_sweep_time)
	if swivel_head != null:
		swivel_head.rotation.y = yaw_offset

	if _alarm_cooldown <= 0.0 and ModelLoaderHelper.is_host_authority(self):
		step_detection(delta)


func get_interaction_prompt(_player: Node = null) -> String:
	if is_disabled:
		return "Camera an ninh (Đã vô hiệu hóa)"
	return "Camera an ninh (Dùng Máy tính Hacker để tắt / Báo động giả)"


func hack_disable(peer_id: int = 1, hacker_lv_override: int = -1) -> bool:
	var lv: int = hacker_lv_override if hacker_lv_override >= 0 else ModelLoaderHelper.get_skill_level(self, peer_id, "hacker_lv")
	if lv < 1:
		return false
	return disable_by_hacker(peer_id)


func try_hack_disable(peer_id: int = 1) -> bool:
	return hack_disable(peer_id)


func disable_camera(peer_id: int = 1) -> bool:
	return disable_by_hacker(peer_id)


func disable_by_hacker(peer_id: int = 1) -> bool:
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_disable.rpc_id(1, peer_id)
		return true

	is_disabled = true
	fake_alarm_active = false
	_update_lens_color()
	ModelLoaderHelper.play_sfx_3d(self, "ui_click", global_position, -1.0, 0.05, false)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_camera_state.rpc(true, false, peer_id)
	camera_disabled.emit(peer_id)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_disable(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		hack_disable(sender if sender > 0 else requester_peer_id)


func trigger_fake_alarm(peer_id: int = 1) -> bool:
	var lv: int = ModelLoaderHelper.get_skill_level(self, peer_id, "hacker_lv")
	if lv < 2:
		return false

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_fake_alarm.rpc_id(1, peer_id)
		return true

	fake_alarm_active = true
	fake_alarm_timer = 8.0
	_update_lens_color()
	ModelLoaderHelper.emit_world_noise(self, global_position, fake_alarm_noise_radius, "fake_camera_alarm", peer_id)
	ModelLoaderHelper.play_sfx_3d(self, "police_siren", global_position, -2.0, 0.08, false)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_camera_state.rpc(is_disabled, true, peer_id)
	fake_alarm_triggered.emit(peer_id, global_position)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_fake_alarm(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		trigger_fake_alarm(sender if sender > 0 else requester_peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_camera_state(disabled_now: bool, fake_alarm_now: bool, peer_id: int) -> void:
	is_disabled = disabled_now
	fake_alarm_active = fake_alarm_now
	if fake_alarm_now:
		fake_alarm_timer = 8.0
		ModelLoaderHelper.play_sfx_3d(self, "police_siren", global_position, -2.0, 0.08, false)
		fake_alarm_triggered.emit(peer_id, global_position)
	elif disabled_now:
		ModelLoaderHelper.play_sfx_3d(self, "ui_click", global_position, -1.0, 0.05, false)
		camera_disabled.emit(peer_id)
	_update_lens_color()


func apply_ping_highlight(duration: float = 5.0) -> void:
	is_pinged = true
	ping_timer = maxf(duration, 0.1)
	set_meta("ping_highlight_active", true)
	if _ping_mat == null:
		_ping_mat = StandardMaterial3D.new()
		_ping_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ping_mat.no_depth_test = true
		_ping_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ping_mat.albedo_color = Color(1.0, 0.12, 0.12, 0.62)
		_ping_mat.grow = true
		_ping_mat.grow_amount = 0.03
	_set_overlay_recursive(self, _ping_mat)


func clear_ping_highlight() -> void:
	is_pinged = false
	ping_timer = 0.0
	set_meta("ping_highlight_active", false)
	_set_overlay_recursive(self, null)


func _set_overlay_recursive(node: Node, mat: Material) -> void:
	if node == scan_cone_mesh:
		return
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_overlay = mat
	for child in node.get_children():
		_set_overlay_recursive(child, mat)


func take_weapon_hit(hit_info: Dictionary) -> bool:
	var weapon_id: String = str(hit_info.get("weapon_id", ""))
	if weapon_id in ["silenced_pistol", "ak47", "barrett_50cal", "katana", "hammer", "axe"]:
		var peer_id: int = int(hit_info.get("attacker_peer_id", 1))
		is_disabled = true
		_update_lens_color()
		ModelLoaderHelper.emit_world_noise(self, global_position, 14.0, "camera_destroyed", peer_id)
		ModelLoaderHelper.play_sfx_3d(self, "glass_break", global_position, -1.0, 0.08, false)
		if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
			_rpc_sync_camera_state.rpc(true, false, peer_id)
		camera_disabled.emit(peer_id)
		return true
	return false


func get_detection_ratio() -> float:
	return clampf(detection_charge, 0.0, 1.0)


func step_detection(delta: float) -> bool:
	if is_disabled or not is_inside_tree():
		detection_charge = 0.0
		return false

	var hit: Dictionary = _find_visible_target_in_fov()
	if hit.is_empty():
		if detection_charge > 0.0:
			detection_charge = move_toward(detection_charge, 0.0, delta * 1.15)
			_update_cone_visual()
		return false

	var grace: float = maxf(warning_grace_sec, 0.05)
	detection_charge = minf(1.0, detection_charge + (delta / grace))
	_update_cone_visual()

	if detection_charge < 1.0:
		if _beep_cooldown <= 0.0:
			_beep_cooldown = 0.36
			ModelLoaderHelper.play_sfx_3d(self, "camera_beep", global_position, -3.5, 0.04, false)
		return false

	detection_charge = 0.0
	_update_cone_visual()
	var npc_ref: Node3D = hit.get("npc", null) as Node3D
	if npc_ref != null and is_instance_valid(npc_ref) and "incident_reported_once" in npc_ref:
		npc_ref.set("incident_reported_once", true)
	_raise_camera_alarm(str(hit["reason"]), hit["pos"] as Vector3, bool(hit["is_lethal"]))
	return true


func scan_for_intruders_or_bodies(force_instant: bool = false) -> bool:
	if is_disabled or not is_inside_tree():
		return false
	if force_instant:
		var hit: Dictionary = _find_visible_target_in_fov()
		if hit.is_empty():
			return false
		detection_charge = 1.0
		var npc_ref: Node3D = hit.get("npc", null) as Node3D
		if npc_ref != null and is_instance_valid(npc_ref) and "incident_reported_once" in npc_ref:
			npc_ref.set("incident_reported_once", true)
		_raise_camera_alarm(str(hit["reason"]), hit["pos"] as Vector3, bool(hit["is_lethal"]))
		return true
	return step_detection(0.25)


func _find_visible_target_in_fov() -> Dictionary:
	if is_disabled or not is_inside_tree():
		return {}
	var tree: SceneTree = get_tree()
	if tree == null:
		return {}

	for p_node in tree.get_nodes_in_group("player"):
		if not (p_node is Node3D):
			continue
		var p3d: Node3D = p_node as Node3D
		if "state" in p3d and int(p3d.get("state")) == 4:
			continue
		if "is_hidden_in_spot" in p3d and bool(p3d.get("is_hidden_in_spot")):
			continue
		var target_pos: Vector3 = p3d.global_position + Vector3(0.0, 1.0, 0.0)
		if _is_point_visible_in_fov(target_pos, p3d):
			return {"reason": "intruder_player", "pos": p3d.global_position, "is_lethal": false, "npc": null}

	for npc_node in tree.get_nodes_in_group("npc"):
		if not (npc_node is Node3D):
			continue
		var npc: Node3D = npc_node as Node3D
		if "is_hidden_in_cover" in npc and bool(npc.get("is_hidden_in_cover")):
			continue
		if "incident_reported_once" in npc and bool(npc.get("incident_reported_once")):
			continue
		var is_corpse: bool = false
		var is_ko: bool = false
		if npc.has_method("is_eliminated") and bool(npc.call("is_eliminated")):
			is_corpse = true
		elif npc.has_method("is_knocked_out") and bool(npc.call("is_knocked_out")):
			is_ko = true
		if not is_corpse and not is_ko:
			continue

		var body_pos: Vector3 = npc.global_position + Vector3(0.0, 0.4, 0.0)
		if _is_point_visible_in_fov(body_pos, npc):
			return {
				"reason": "eliminated_body" if is_corpse else "ko_body",
				"pos": npc.global_position,
				"is_lethal": is_corpse,
				"npc": npc,
			}

	return {}


func _is_point_visible_in_fov(target_pos: Vector3, ignore_node: Node3D) -> bool:
	var origin: Vector3 = swivel_head.global_position if swivel_head != null else global_position
	var to_target: Vector3 = target_pos - origin
	var dist: float = to_target.length()
	if dist > view_distance or dist < 0.15:
		return false

	var forward: Vector3 = -(swivel_head.global_transform.basis.z if swivel_head != null else global_transform.basis.z)
	var angle_deg: float = rad_to_deg(forward.normalized().angle_to(to_target.normalized()))
	if angle_deg > fov_deg * 0.5:
		return false

	var world: World3D = get_world_3d()
	if world == null:
		return true
	var query := PhysicsRayQueryParameters3D.create(origin, target_pos, LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE)
	var excl: Array[RID] = [get_rid()]
	if ignore_node is CollisionObject3D:
		excl.append((ignore_node as CollisionObject3D).get_rid())
	query.exclude = excl
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	return hit.is_empty()


func _raise_camera_alarm(reason: String, target_pos: Vector3, is_lethal_swat: bool) -> void:
	has_triggered_alarm = true
	_alarm_cooldown = detection_alarm_cooldown_sec
	if is_lethal_swat:
		ModelLoaderHelper.add_wanted_stars(self, 3, true)
	else:
		ModelLoaderHelper.add_wanted_stars(self, 1, false)
	ModelLoaderHelper.emit_world_noise(self, target_pos, 25.0, "camera_alarm", 0)
	ModelLoaderHelper.play_sfx_3d(self, "police_siren", global_position, -1.0, 0.05, true)
	camera_alarm_triggered.emit(reason, target_pos)


func _ensure_visuals() -> void:
	if get_node_or_null("CollisionShape3D") == null:
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.36, 0.28, 0.48)
		cs.shape = box
		add_child(cs)

	if swivel_head == null:
		swivel_head = Node3D.new()
		swivel_head.name = "SwivelHead"
		add_child(swivel_head)

	var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
		"res://assets/models/props/security_camera.glb",
		"res://assets/models/loot_vehicles_props/security_camera.glb",
	])
	if glb_inst != null:
		glb_inst.name = "CameraGLB"
		swivel_head.add_child(glb_inst)
		var fallback_housing: Node = swivel_head.get_node_or_null("HousingMesh")
		if fallback_housing is Node3D:
			(fallback_housing as Node3D).visible = false
	else:
		if swivel_head.get_node_or_null("HousingMesh") == null:
			var housing := MeshInstance3D.new()
			housing.name = "HousingMesh"
			var bm := BoxMesh.new()
			bm.size = Vector3(0.24, 0.18, 0.38)
			housing.mesh = bm
			housing.material_override = ModelLoaderHelper.make_flat_material(Color(0.85, 0.87, 0.90), 0.4, 0.45)
			swivel_head.add_child(housing)

	if lens_mesh == null:
		lens_mesh = MeshInstance3D.new()
		lens_mesh.name = "LensMesh"
		var sm := SphereMesh.new()
		sm.radius = 0.06
		sm.height = 0.12
		lens_mesh.mesh = sm
		lens_mesh.position = Vector3(0.0, 0.0, -0.20)
		swivel_head.add_child(lens_mesh)

	if scan_cone_mesh == null:
		scan_cone_mesh = MeshInstance3D.new()
		scan_cone_mesh.name = "ScanConeMesh"
		var cone_len: float = clampf(view_distance * 0.34, 3.0, 4.2)
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.04
		cyl.bottom_radius = tan(deg_to_rad(fov_deg * 0.28)) * cone_len
		cyl.height = cone_len
		cyl.radial_segments = 24
		cyl.cap_bottom = false
		cyl.cap_top = false
		scan_cone_mesh.mesh = cyl
		scan_cone_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		scan_cone_mesh.rotation = Vector3(deg_to_rad(68.0), 0.0, 0.0)
		scan_cone_mesh.position = Vector3(
			0.0,
			-sin(deg_to_rad(22.0)) * cone_len * 0.5,
			-0.20 - cos(deg_to_rad(22.0)) * cone_len * 0.5
		)
		var sh: Shader = null
		if ResourceLoader.exists("res://assets/shaders/camera_scan_cone.gdshader"):
			sh = load("res://assets/shaders/camera_scan_cone.gdshader") as Shader
		if sh == null:
			sh = Shader.new()
			sh.code = FALLBACK_CONE_SHADER_CODE
		_cone_shader_mat = ShaderMaterial.new()
		_cone_shader_mat.shader = sh
		_cone_shader_mat.set_shader_parameter("cone_height", cone_len)
		_cone_shader_mat.set_shader_parameter("cone_color", Color(1.0, 0.14, 0.16, 0.13))
		_cone_shader_mat.set_shader_parameter("cone_intensity", 1.0)
		scan_cone_mesh.material_override = _cone_shader_mat
		swivel_head.add_child(scan_cone_mesh)
	_update_cone_visual()


func _update_cone_visual() -> void:
	if scan_cone_mesh == null:
		return
	scan_cone_mesh.visible = not is_disabled
	if _cone_shader_mat == null and scan_cone_mesh.material_override is ShaderMaterial:
		_cone_shader_mat = scan_cone_mesh.material_override as ShaderMaterial
	if _cone_shader_mat != null:
		if fake_alarm_active:
			_cone_shader_mat.set_shader_parameter("cone_color", Color(1.0, 0.62, 0.12, 0.20))
			_cone_shader_mat.set_shader_parameter("cone_intensity", 1.25)
		elif detection_charge > 0.05:
			_cone_shader_mat.set_shader_parameter("cone_color", Color(1.0, 0.36, 0.12, 0.14 + 0.16 * detection_charge))
			_cone_shader_mat.set_shader_parameter("cone_intensity", 1.0 + 0.35 * detection_charge)
		else:
			_cone_shader_mat.set_shader_parameter("cone_color", Color(1.0, 0.14, 0.16, 0.13))
			_cone_shader_mat.set_shader_parameter("cone_intensity", 1.0)
		return
	if _cone_mat == null and scan_cone_mesh.material_override is StandardMaterial3D:
		_cone_mat = scan_cone_mesh.material_override as StandardMaterial3D
	if _cone_mat != null:
		if fake_alarm_active:
			_cone_mat.albedo_color = Color(1.0, 0.62, 0.12, 0.26)
		elif detection_charge > 0.05:
			_cone_mat.albedo_color = Color(1.0, 0.36, 0.12, 0.18 + 0.22 * detection_charge)
		else:
			_cone_mat.albedo_color = Color(1.0, 0.14, 0.16, 0.18)


func _update_lens_color() -> void:
	_update_cone_visual()
	if lens_mesh == null:
		return
	if is_disabled:
		lens_mesh.material_override = ModelLoaderHelper.make_flat_material(
			Color(0.15, 0.25, 0.35), 0.2, 0.6, Color(0.0, 0.0, 0.0)
		)
	elif fake_alarm_active:
		lens_mesh.material_override = ModelLoaderHelper.make_flat_material(
			Color(1.0, 0.55, 0.1), 0.1, 0.3, Color(1.4, 0.55, 0.08)
		)
	else:
		lens_mesh.material_override = ModelLoaderHelper.make_flat_material(
			Color(1.0, 0.15, 0.15), 0.1, 0.3, Color(1.2, 0.12, 0.08)
		)
