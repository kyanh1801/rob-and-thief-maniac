class_name ReconDrone3D
extends CharacterBody3D

## Season 6 Pkg 4: Zero-SubViewport Recon Drone & Sonic Chirp Distractor.
## Guardrail #1:
##   - ZERO SubViewport (switches drone_camera.make_current() directly -> 0 extra render pass, 0 leaked D3D12 RIDs).
##   - 0.18m SphereShape3D colliding LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY (1 | 2 | 64)
##     so it CANNOT clip through walls, closed doors, or uncut CuttableGlass3D!
##   - Auto-exits immediately on [ESC], [E]/[B] recall, operator damage/tase/bite/gas/downed/cuffed,
##     07:00 dawn / night_ended, out-of-range (>58m), or 0% battery (45s).

signal drone_launched(operator_peer_id: int, from_van: bool)
signal drone_recalled(operator_peer_id: int, reason: String)
signal drone_sonic_chirp_emitted(world_pos: Vector3, distracted_count: int)
signal drone_target_tagged(target_node: Node, total_tagged: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6

const DRONE_SPHERE_RADIUS_M: float = 0.18
const MAX_RANGE_M: float = 58.0
const MAX_BATTERY_SEC: float = 45.0
const HORIZ_FLY_SPEED: float = 7.4
const VERT_FLY_SPEED: float = 4.8
const FLY_ACCEL: float = 18.0
const SONIC_CHIRP_RADIUS_M: float = 14.0
const SONIC_CHIRP_COOLDOWN_SEC: float = 5.0
const SCAN_TAG_RANGE_M: float = 26.0
const NPC_SPOT_RANGE_M: float = 3.8

var is_active: bool = false
var is_piloting_local: bool = false
var operator_player: Node3D = null
var operator_peer_id: int = 1
var launched_from_van: bool = false
var launch_origin: Vector3 = Vector3.ZERO

var battery_remaining_sec: float = MAX_BATTERY_SEC
var chirp_cooldown_remaining: float = 0.0
var tagged_targets: Dictionary = {}
var latest_intel_card_text: String = ""
var latest_routine_summary: String = ""
var is_spotted_warning: bool = false
var last_exit_reason: String = ""

var drone_camera: Camera3D = null
var _visual_root: Node3D = null
var _camera_gimbal: Node3D = null
var _rotors: Array[Node3D] = []
var _pitch_rad: float = 0.0
var _hum_timer: float = 0.0
var _scan_timer: float = 0.0
var _pose_sync_timer: float = 0.0


func _ready() -> void:
	add_to_group("recon_drone")
	add_to_group("interactable")
	collision_layer = 0
	collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	_ensure_nodes()


func _exit_tree() -> void:
	if is_active:
		_restore_operator_camera_on_exit()
	_disconnect_operator_signals()


func _process(delta: float) -> void:
	if not is_active:
		return
	var spin_step: float = delta * 38.0
	for i: int in range(_rotors.size()):
		var r_node: Node3D = _rotors[i]
		if r_node != null and is_instance_valid(r_node):
			var dir_sign: float = 1.0 if (i % 2 == 0) else -1.0
			r_node.rotation.y = fmod(r_node.rotation.y + spin_step * dir_sign, TAU)

	_hum_timer -= delta
	if _hum_timer <= 0.0:
		_hum_timer = 0.48
		ModelLoaderHelper.play_sfx_3d(self, "drone_hum", global_position, -12.0, 0.04, false)


func _physics_process(delta: float) -> void:
	if not is_active:
		return

	if chirp_cooldown_remaining > 0.0:
		chirp_cooldown_remaining = maxf(0.0, chirp_cooldown_remaining - delta)

	battery_remaining_sec = maxf(0.0, battery_remaining_sec - delta)
	if battery_remaining_sec <= 0.0:
		stop_piloting("battery_depleted")
		return

	if _should_auto_abort_for_operator_state():
		stop_piloting("operator_interrupted")
		return

	if launch_origin != Vector3.ZERO and is_inside_tree():
		var dist_from_origin: float = global_position.distance_to(launch_origin)
		if dist_from_origin > MAX_RANGE_M:
			stop_piloting("out_of_range")
			return

	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = 0.22
		scan_and_tag_environment()
		_check_awake_npc_spotting()

	if is_piloting_local and ModelLoaderHelper.is_online_multiplayer(self) and is_inside_tree():
		_pose_sync_timer -= delta
		if _pose_sync_timer <= 0.0:
			_pose_sync_timer = 0.06
			_rpc_sync_drone_pose.rpc(global_position, rotation.y, _pitch_rad)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_sync_drone_pose(pos: Vector3, yaw: float, pitch: float) -> void:
	if is_piloting_local:
		return
	global_position = global_position.lerp(pos, 0.55)
	rotation.y = lerp_angle(rotation.y, yaw, 0.55)
	_pitch_rad = pitch
	if _camera_gimbal != null:
		_camera_gimbal.rotation.x = _pitch_rad


func get_interaction_prompt(_player: Node = null) -> String:
	if is_active:
		return ""
	return "[E] Thu hồi Drone Trinh Sát"


func interact(player: Node = null) -> bool:
	if is_active:
		return false
	if player != null and player.has_method("try_add_item_id_to_hotbar"):
		if bool(player.call("try_add_item_id_to_hotbar", "recon_drone")):
			queue_free()
			return true
	queue_free()
	return true


func begin_piloting(
	player: Node3D,
	start_pos: Vector3,
	start_yaw: float,
	from_van: bool = false,
	activate_local_camera: bool = true
) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	_ensure_nodes()

	operator_player = player
	operator_peer_id = int(player.get("peer_id")) if ("peer_id" in player) else 1
	launched_from_van = from_van
	launch_origin = start_pos
	battery_remaining_sec = MAX_BATTERY_SEC
	chirp_cooldown_remaining = 0.0
	tagged_targets.clear()
	latest_intel_card_text = "DRONE TRINH SÁT TRỰC TUYẾN — Quét qua cửa kính để đọc Lịch Trình & Dây Hộp Báo Động"
	latest_routine_summary = ""
	is_spotted_warning = false
	last_exit_reason = ""
	_pitch_rad = 0.0
	velocity = Vector3.ZERO

	if is_inside_tree():
		global_position = start_pos
	else:
		position = start_pos
	rotation = Vector3(0.0, start_yaw, 0.0)
	if drone_camera != null:
		drone_camera.rotation = Vector3.ZERO

	is_active = true
	is_piloting_local = activate_local_camera
	_connect_operator_signals()

	if activate_local_camera and drone_camera != null and drone_camera.is_inside_tree():
		drone_camera.make_current()

	ModelLoaderHelper.play_sfx_3d(self, "drone_hum", start_pos, -6.0, 0.04, false)
	scan_and_tag_environment()
	drone_launched.emit(operator_peer_id, from_van)
	return true


func stop_piloting(reason: String = "manual_recall") -> void:
	if not is_active:
		return
	is_active = false
	var was_local: bool = is_piloting_local
	is_piloting_local = false
	last_exit_reason = reason

	if was_local:
		_restore_operator_camera_on_exit()
	_disconnect_operator_signals()

	var op_ref: Node3D = operator_player
	var op_pid: int = operator_peer_id
	if op_ref != null and is_instance_valid(op_ref) and op_ref.has_method("_on_active_recon_drone_stopped"):
		op_ref.call("_on_active_recon_drone_stopped", self, reason)

	drone_recalled.emit(op_pid, reason)
	if is_inside_tree():
		queue_free()


func apply_look_delta(rel_x: float, rel_y: float, sensitivity: float = 0.0024) -> void:
	if not is_active:
		return
	rotate_y(-rel_x * sensitivity)
	_pitch_rad = clampf(_pitch_rad - rel_y * sensitivity, deg_to_rad(-82.0), deg_to_rad(82.0))
	if drone_camera != null:
		drone_camera.rotation.x = _pitch_rad
	if _camera_gimbal != null:
		_camera_gimbal.rotation.x = _pitch_rad


func step_flight_input(wish_input_2d: Vector2, vertical_axis: float, delta: float) -> void:
	if not is_active or delta <= 0.0:
		return
	var basis_yaw: Basis = Basis(Vector3.UP, rotation.y)
	var forward: Vector3 = -basis_yaw.z
	var right: Vector3 = basis_yaw.x
	var wish_horiz: Vector3 = (right * wish_input_2d.x + forward * (-wish_input_2d.y))
	if wish_horiz.length_squared() > 1.0:
		wish_horiz = wish_horiz.normalized()

	var target_vel := Vector3(
		wish_horiz.x * HORIZ_FLY_SPEED,
		clampf(vertical_axis, -1.0, 1.0) * VERT_FLY_SPEED,
		wish_horiz.z * HORIZ_FLY_SPEED
	)
	velocity = velocity.move_toward(target_vel, FLY_ACCEL * delta)

	if _visual_root != null:
		var target_tilt_x: float = wish_input_2d.y * deg_to_rad(10.0)
		var target_tilt_z: float = -wish_input_2d.x * deg_to_rad(12.0)
		_visual_root.rotation.x = lerpf(_visual_root.rotation.x, target_tilt_x, clampf(delta * 10.0, 0.0, 1.0))
		_visual_root.rotation.z = lerpf(_visual_root.rotation.z, target_tilt_z, clampf(delta * 10.0, 0.0, 1.0))

	move_and_slide()

	# Hard leash at MAX_RANGE_M - 0.15m unless exceeded externally
	if launch_origin != Vector3.ZERO and is_inside_tree():
		var offset: Vector3 = global_position - launch_origin
		var dist: float = offset.length()
		if dist > MAX_RANGE_M - 0.05:
			stop_piloting("out_of_range")


func trigger_sonic_chirp() -> int:
	if not is_active or chirp_cooldown_remaining > 0.01:
		return -1
	chirp_cooldown_remaining = SONIC_CHIRP_COOLDOWN_SEC
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "drone_chirp", pos, 0.0, 0.04, true)
	ModelLoaderHelper.emit_world_noise(self, pos, SONIC_CHIRP_RADIUS_M, "drone_chirp", operator_peer_id)

	var distracted_cnt: int = 0
	if is_inside_tree() and get_tree() != null:
		for group_name: String in ["npc", "guard_dog"]:
			for n: Node in get_tree().get_nodes_in_group(group_name):
				if n is Node3D and is_instance_valid(n) and (n as Node3D).is_inside_tree():
					var d: float = pos.distance_to((n as Node3D).global_position)
					if d <= SONIC_CHIRP_RADIUS_M and n.has_method("on_drone_sonic_chirp"):
						if bool(n.call("on_drone_sonic_chirp", pos, SONIC_CHIRP_RADIUS_M, operator_peer_id)):
							distracted_cnt += 1

	latest_intel_card_text = "MỒI ÂM SONIC CHIRP 14M — Đã thu hút %d mục tiêu!" % distracted_cnt
	drone_sonic_chirp_emitted.emit(pos, distracted_cnt)
	return distracted_cnt


func scan_and_tag_environment() -> int:
	if not is_inside_tree() or get_tree() == null:
		return 0
	var cam_origin: Vector3 = drone_camera.global_position if (drone_camera != null and drone_camera.is_inside_tree()) else global_position
	var cam_fwd: Vector3 = (
		-drone_camera.global_transform.basis.z.normalized()
		if (drone_camera != null and drone_camera.is_inside_tree())
		else -global_transform.basis.z.normalized()
	)
	var newly_tagged: int = 0
	var best_npc_dot: float = 0.45
	var best_npc_summary: Dictionary = {}

	# 1. Scan NPCs & Guard Dogs (can scan through uncut glass windows: LOS checks LAYER_WORLD_WALL only!)
	for grp: String in ["npc", "guard_dog"]:
		for n: Node in get_tree().get_nodes_in_group(grp):
			if not (n is Node3D) or not is_instance_valid(n) or not (n as Node3D).is_inside_tree():
				continue
			var target_pt: Vector3 = (n as Node3D).global_position + Vector3(0.0, 1.05, 0.0)
			var delta_v: Vector3 = target_pt - cam_origin
			var dist: float = delta_v.length()
			if dist > SCAN_TAG_RANGE_M or dist < 0.05:
				continue
			var dot_val: float = cam_fwd.dot(delta_v / dist)
			if dot_val < 0.45:
				continue
			if _is_blocked_by_solid_wall(cam_origin, target_pt, n):
				continue
			if _mark_target_tagged(n):
				newly_tagged += 1
			_ping_highlight_node(n, 22.0)
			if dot_val >= best_npc_dot and n.has_method("get_routine_intel_summary"):
				var sum_v: Variant = n.call("get_routine_intel_summary")
				if sum_v is Dictionary and not (sum_v as Dictionary).is_empty():
					best_npc_dot = dot_val
					best_npc_summary = sum_v as Dictionary

	if not best_npc_summary.is_empty():
		var card_txt: String = str(best_npc_summary.get("intel_card_text", best_npc_summary.get("summary_line_vi", "")))
		var rout_txt: String = str(best_npc_summary.get("routine_summary", best_npc_summary.get("schedule_vi", "")))
		if not card_txt.is_empty():
			latest_intel_card_text = card_txt
		if not rout_txt.is_empty():
			latest_routine_summary = rout_txt

	# 2. Scan SmartAlarmBox3D, SecurityCamera3D, SpareKeyPickup3D, Safes & BlackBay WorldItem3D
	for sec_grp: String in ["smart_alarm_box", "security_camera", "spare_key_pickup", "safe", "world_item"]:
		for sn: Node in get_tree().get_nodes_in_group(sec_grp):
			if not (sn is Node3D) or not is_instance_valid(sn) or not (sn as Node3D).is_inside_tree():
				continue
			if sec_grp == "world_item":
				if not sn.has_method("is_blackbay_target_item") or not bool(sn.call("is_blackbay_target_item")):
					continue
			var s_pt: Vector3 = (sn as Node3D).global_position + Vector3(0.0, 0.25, 0.0)
			var s_delta: Vector3 = s_pt - cam_origin
			var s_dist: float = s_delta.length()
			if s_dist > SCAN_TAG_RANGE_M or s_dist < 0.05:
				continue
			if cam_fwd.dot(s_delta / s_dist) < 0.46:
				continue
			if _is_blocked_by_solid_wall(cam_origin, s_pt, sn):
				continue
			if _mark_target_tagged(sn):
				newly_tagged += 1
			_ping_highlight_node(sn, 22.0)

			if sn.is_in_group("smart_alarm_box") and sn.has_method("reveal_correct_wire"):
				var was_rev: bool = bool(sn.get("is_wire_revealed")) if ("is_wire_revealed" in sn) else false
				sn.call("reveal_correct_wire", operator_peer_id)
				if not was_rev and sn.has_method("get_correct_wire_name_vi"):
					latest_intel_card_text = "PHÁT HIỆN HỘP BÁO ĐỘNG — Dây an toàn: %s!" % str(sn.call("get_correct_wire_name_vi")).strip_edges()
			elif sn.is_in_group("spare_key_pickup") and not bool(sn.get("is_collected")):
				var spot_lbl: String = str(sn.get("hiding_spot_label_vi")) if ("hiding_spot_label_vi" in sn) else "Cửa trước"
				if latest_routine_summary.is_empty():
					latest_routine_summary = "Phát hiện Chìa Khóa Dự Phòng giấu tại: %s" % spot_lbl
			elif sec_grp == "world_item" and sn is WorldItem3D:
				var wi: WorldItem3D = sn as WorldItem3D
				var bb_mult: float = wi.get_blackbay_multiplier()
				latest_routine_summary = "Mục tiêu [BLACKBAY x%.2f]: %s" % [
					bb_mult,
					wi.display_name_vi if not wi.display_name_vi.is_empty() else wi.item_id,
				]

	return newly_tagged


func get_hud_state() -> Dictionary:
	var dist: float = 0.0
	if is_active and launch_origin != Vector3.ZERO:
		var cur_p: Vector3 = global_position if is_inside_tree() else position
		dist = cur_p.distance_to(launch_origin)
	return {
		"active": is_active,
		"battery_ratio": clampf(battery_remaining_sec / MAX_BATTERY_SEC, 0.0, 1.0),
		"battery_sec": maxf(0.0, battery_remaining_sec),
		"signal_ratio": clampf(1.0 - (dist / MAX_RANGE_M) * 0.85, 0.0, 1.0),
		"distance_m": dist,
		"max_range_m": MAX_RANGE_M,
		"chirp_ready": chirp_cooldown_remaining <= 0.01,
		"chirp_cooldown": maxf(0.0, chirp_cooldown_remaining),
		"tagged_count": tagged_targets.size(),
		"intel_card_text": latest_intel_card_text,
		"routine_summary": latest_routine_summary,
		"spotted_warning": is_spotted_warning,
		"launched_from_van": launched_from_van,
	}


func _check_awake_npc_spotting() -> void:
	is_spotted_warning = false
	if not is_inside_tree() or get_tree() == null:
		return
	var my_pos: Vector3 = global_position
	for grp: String in ["npc", "guard_dog"]:
		for n: Node in get_tree().get_nodes_in_group(grp):
			if not (n is Node3D) or not is_instance_valid(n) or not (n as Node3D).is_inside_tree():
				continue
			if n.has_method("is_incapacitated") and bool(n.call("is_incapacitated")):
				continue
			var d: float = my_pos.distance_to((n as Node3D).global_position + Vector3(0.0, 1.2, 0.0))
			if d <= 5.4:
				if not _is_blocked_by_solid_wall(my_pos, (n as Node3D).global_position + Vector3(0.0, 1.4, 0.0), n):
					is_spotted_warning = true
					if d <= NPC_SPOT_RANGE_M and n.has_method("on_drone_spotted"):
						n.call("on_drone_spotted", self, NPC_SPOT_RANGE_M)


func _is_blocked_by_solid_wall(from_pt: Vector3, to_pt: Vector3, target_node: Node = null) -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var mask: int = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	var excl: Array[RID] = [get_rid()]
	if target_node is CollisionObject3D:
		excl.append((target_node as CollisionObject3D).get_rid())
	for _pass_i: int in range(5):
		var q := PhysicsRayQueryParameters3D.create(from_pt, to_pt, mask)
		q.collide_with_bodies = true
		q.collide_with_areas = false
		q.exclude = excl
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			return false
		var col: Variant = hit.get("collider")
		# Transparent window glass (CuttableGlass3D) lets optical camera rays pass through,
		# whereas closed wooden/steel doors (BreakableDoor3D), walls (1), and vans/cars (64) block LOS!
		if col is Node and (
			(col as Node) is CuttableGlass3D
			or (col as Node).is_in_group("cuttable_glass")
			or (col as Node).is_in_group("micro_camera")
			or (col as Node).is_in_group("spare_key_pickup")
		) and col is CollisionObject3D:
			excl.append((col as CollisionObject3D).get_rid())
			continue
		return true
	return true


func _mark_target_tagged(target: Node) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var iid: int = target.get_instance_id()
	if tagged_targets.has(iid):
		return false
	tagged_targets[iid] = true
	drone_target_tagged.emit(target, tagged_targets.size())
	return true


func _ping_highlight_node(target: Node, duration_sec: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	if target.has_method("apply_ping_highlight"):
		target.call("apply_ping_highlight", duration_sec)
	elif target.has_method("set_scanner_highlighted"):
		target.call("set_scanner_highlighted", true, duration_sec)
	var pb: Node = ModelLoaderHelper.get_autoload(self, "PingBus")
	if pb != null and pb.has_method("highlight_target_silent") and target is Node3D:
		pb.call("highlight_target_silent", target, duration_sec)


func _should_auto_abort_for_operator_state() -> bool:
	if operator_player == null or not is_instance_valid(operator_player) or not operator_player.is_inside_tree():
		return true
	if "state" in operator_player:
		var st: int = int(operator_player.get("state"))
		# PlayerController3D.State: DRIVING_CAR (2), DOWNED_CRAWLING (3), CUFFED_JAILED (4)
		# Note: CARRYING_LIGHT (5) does NOT abort if checked standalone!
		if st in [2, 3, 4]:
			return true
	if "hp" in operator_player and float(operator_player.get("hp")) <= 0.0:
		return true
	if "is_sleep_gassed" in operator_player and bool(operator_player.get("is_sleep_gassed")):
		return true
	if "_slow_timer" in operator_player and float(operator_player.get("_slow_timer")) > 0.01:
		return true
	if "_sleep_gas_remaining" in operator_player and float(operator_player.get("_sleep_gas_remaining")) > 0.01:
		return true
	if "_taser_slow_remaining" in operator_player and float(operator_player.get("_taser_slow_remaining")) > 0.01:
		return true
	return false


func _connect_operator_signals() -> void:
	_disconnect_operator_signals()
	if operator_player != null and is_instance_valid(operator_player):
		if operator_player.has_signal("player_damaged"):
			var cb_dmg := Callable(self, "_on_operator_damaged")
			if not operator_player.is_connected("player_damaged", cb_dmg):
				operator_player.connect("player_damaged", cb_dmg)
		if operator_player.has_signal("player_downed"):
			var cb_down := Callable(self, "_on_operator_downed")
			if not operator_player.is_connected("player_downed", cb_down):
				operator_player.connect("player_downed", cb_down)
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null:
		if gs.has_signal("night_ended"):
			var cb_night := Callable(self, "_on_session_night_ended")
			if not gs.is_connected("night_ended", cb_night):
				gs.connect("night_ended", cb_night)
		if gs.has_signal("team_wiped"):
			var cb_wipe := Callable(self, "_on_session_team_wiped")
			if not gs.is_connected("team_wiped", cb_wipe):
				gs.connect("team_wiped", cb_wipe)


func _disconnect_operator_signals() -> void:
	if operator_player != null and is_instance_valid(operator_player):
		var cb_dmg := Callable(self, "_on_operator_damaged")
		if operator_player.has_signal("player_damaged") and operator_player.is_connected("player_damaged", cb_dmg):
			operator_player.disconnect("player_damaged", cb_dmg)
		var cb_down := Callable(self, "_on_operator_downed")
		if operator_player.has_signal("player_downed") and operator_player.is_connected("player_downed", cb_down):
			operator_player.disconnect("player_downed", cb_down)
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null:
		var cb_night := Callable(self, "_on_session_night_ended")
		if gs.has_signal("night_ended") and gs.is_connected("night_ended", cb_night):
			gs.disconnect("night_ended", cb_night)
		var cb_wipe := Callable(self, "_on_session_team_wiped")
		if gs.has_signal("team_wiped") and gs.is_connected("team_wiped", cb_wipe):
			gs.disconnect("team_wiped", cb_wipe)


func _on_operator_damaged(_final_dmg: float, _cur_hp: float, _max_hp: float) -> void:
	stop_piloting("operator_damaged")


func _on_operator_downed(_peer_id: int) -> void:
	stop_piloting("operator_downed")


func _on_session_night_ended(_arg1: Variant = null, _arg2: Variant = null, _arg3: Variant = null) -> void:
	stop_piloting("night_ended")


func _on_session_team_wiped() -> void:
	stop_piloting("team_wiped")


func _restore_operator_camera_on_exit() -> void:
	if operator_player != null and is_instance_valid(operator_player):
		if "fp_camera" in operator_player:
			var fp_cam: Camera3D = operator_player.get("fp_camera") as Camera3D
			if fp_cam != null and is_instance_valid(fp_cam) and fp_cam.is_inside_tree():
				fp_cam.make_current()


func _ensure_nodes() -> void:
	var cs: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs == null:
		cs = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		add_child(cs)
	var sph: SphereShape3D = cs.shape as SphereShape3D
	if sph == null:
		sph = SphereShape3D.new()
		cs.shape = sph
	sph.radius = DRONE_SPHERE_RADIUS_M

	drone_camera = get_node_or_null("DroneCamera3D") as Camera3D
	if drone_camera == null:
		drone_camera = Camera3D.new()
		drone_camera.name = "DroneCamera3D"
		drone_camera.fov = 82.0
		drone_camera.near = 0.05
		drone_camera.position = Vector3(0.0, -0.02, -0.10)
		add_child(drone_camera)

	_visual_root = get_node_or_null("VisualRoot") as Node3D
	if _visual_root == null:
		_visual_root = Node3D.new()
		_visual_root.name = "VisualRoot"
		add_child(_visual_root)

	if _visual_root.get_child_count() == 0:
		_rotors.clear()
		var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null(["res://assets/models/tools/recon_drone.glb"])
		if glb_inst != null:
			glb_inst.name = "ReconDroneGLB"
			_visual_root.add_child(glb_inst)
			_camera_gimbal = glb_inst.find_child("CameraGimbal", true, false) as Node3D
			for r_name: String in ["RotorFL", "RotorFR", "RotorRL", "RotorRR"]:
				var rn: Node3D = glb_inst.find_child(r_name, true, false) as Node3D
				if rn != null:
					_rotors.append(rn)
		else:
			_build_procedural_drone(_visual_root)


func _build_procedural_drone(parent_node: Node3D) -> void:
	var body_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.14, 0.17, 0.22), 0.55, 0.35)
	var rotor_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.22, 0.90, 0.96), 0.25, 0.30, Color(0.08, 0.48, 0.56)
	)
	var body := MeshInstance3D.new()
	body.name = "DroneBody"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.18, 0.06, 0.22)
	body.mesh = bm
	body.material_override = body_mat
	parent_node.add_child(body)

	_camera_gimbal = Node3D.new()
	_camera_gimbal.name = "CameraGimbal"
	_camera_gimbal.position = Vector3(0.0, -0.03, -0.09)
	parent_node.add_child(_camera_gimbal)

	var offsets: Array[Vector3] = [
		Vector3(-0.12, 0.03, -0.12),
		Vector3(0.12, 0.03, -0.12),
		Vector3(-0.12, 0.03, 0.12),
		Vector3(0.12, 0.03, 0.12),
	]
	var r_names: Array[String] = ["RotorFL", "RotorFR", "RotorRL", "RotorRR"]
	for i: int in range(4):
		var r_pivot := Node3D.new()
		r_pivot.name = r_names[i]
		r_pivot.position = offsets[i]
		var blade := MeshInstance3D.new()
		var bbm := BoxMesh.new()
		bbm.size = Vector3(0.14, 0.008, 0.024)
		blade.mesh = bbm
		blade.material_override = rotor_mat
		r_pivot.add_child(blade)
		parent_node.add_child(r_pivot)
		_rotors.append(r_pivot)
