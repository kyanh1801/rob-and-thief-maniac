class_name LaserTripwire3D
extends StaticBody3D

## Security Laser Barrier ("laser_emitter.glb" + centered pulsing red beam across [-beam_length/2, +beam_length/2]).
## Cycles ON (3.2s) / OFF (1.8s rhythmic stealth gap — or crouch-under beams >= 0.88m!),
## and disables permanently when house BreakerBox3D is flipped OFF or hacked via Hacker Deck!
## Touching an active beam plays "laser_hum_trip", emits 26m "laser_alarm" noise, and adds +1 Wanted Star (4.0s cooldown).

signal laser_tripped(player: Node, world_pos: Vector3, trip_count: int)
signal laser_disabled(peer_id: int, method: String)
signal laser_cycle_changed(is_beam_on_now: bool)

const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_PLAYER_BODY: int = 1 << 2

@export var beam_length: float = 2.4:
	set(v):
		beam_length = clampf(v, 0.4, 16.0)
		if is_inside_tree() or _beam_core_mesh != null:
			_rebuild_beam_geometry()

@export var span_length: float = 2.4:
	set(v):
		span_length = clampf(v, 0.4, 16.0)
		if absf(beam_length - span_length) > 0.001:
			beam_length = span_length

const DUAL_UPPER_Y_OFFSET: float = 0.22
const DUAL_LOWER_Y_OFFSET: float = -0.42

@export var on_duration_sec: float = 3.2
@export var off_duration_sec: float = 1.8
@export var cycle_phase_offset: float = 0.0
@export var alarm_noise_radius: float = 26.0
@export var alarm_cooldown_sec: float = 4.0
@export var high_crouch_beam: bool = false
@export var dual_beam: bool = false:
	set(v):
		dual_beam = v
		if is_inside_tree() or _beam_core_mesh != null:
			_rebuild_beam_geometry()
@export var is_disabled: bool = false

var house_id: String = ""
var house_interior_aabb_world: AABB = AABB()
var linked_breaker_box: Node = null

var is_beam_on: bool = true
var is_power_cut: bool = false
var disabled_method: String = ""
var trip_cooldown_remaining: float = 0.0
var trip_count: int = 0
var has_tripped_alarm: bool = false

var _cycle_elapsed: float = 0.0
var _pulse_accum: float = 0.0
var _trip_flash_timer: float = 0.0

var _beam_visual_root: Node3D = null
var _beam_core_mesh: MeshInstance3D = null
var _beam_halo_mesh: MeshInstance3D = null
var _beam_core_lower_mesh: MeshInstance3D = null
var _beam_halo_lower_mesh: MeshInstance3D = null
var _receiver_cap: Node3D = null
var _receiver_collision: CollisionShape3D = null
var _lens_led_mesh: MeshInstance3D = null
var _core_mat: StandardMaterial3D = null
var _halo_mat: StandardMaterial3D = null
var _beam_area: Area3D = null
var _beam_area_shape: CollisionShape3D = null

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


func _ready() -> void:
	add_to_group("laser_tripwire")
	add_to_group("pingable")
	add_to_group("interactable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = 0
	if cycle_phase_offset > 0.0:
		_cycle_elapsed = cycle_phase_offset
	elif name.ends_with("North"):
		# Stagger paired North/South vault hallway lasers while still starting ON at t = 0 (< 3.2s)
		_cycle_elapsed = 1.9
	else:
		_cycle_elapsed = 0.0
	_ensure_nodes_and_visuals()
	_rebuild_beam_geometry()
	_sync_cycle_state_from_elapsed(false)
	call_deferred("_initial_breaker_sync")


func _initial_breaker_sync() -> void:
	_connect_all_breakers()
	refresh_breaker_power_state()


func bind_breaker_box(breaker_node: Node) -> void:
	linked_breaker_box = breaker_node
	if breaker_node != null and is_instance_valid(breaker_node):
		if breaker_node.has_signal("breaker_toggled"):
			var cb := Callable(self, "_on_linked_breaker_toggled")
			if not breaker_node.is_connected("breaker_toggled", cb):
				breaker_node.connect("breaker_toggled", cb)
		if "lights_on" in breaker_node and not bool(breaker_node.get("lights_on")):
			on_house_breaker_cut(1)


func set_breaker_box(breaker_node: Node) -> void:
	bind_breaker_box(breaker_node)


func _on_linked_breaker_toggled(lights_on_now: bool, peer_id: int) -> void:
	if not lights_on_now and not is_disabled:
		on_house_breaker_cut(peer_id)


func _process(delta: float) -> void:
	if _trip_flash_timer > 0.0:
		_trip_flash_timer = maxf(0.0, _trip_flash_timer - delta)
	_pulse_accum += delta * 6.5
	_update_beam_pulse_visuals()


func _physics_process(delta: float) -> void:
	step_tripwire(delta)


func get_interaction_prompt(_player: Node = null) -> String:
	if is_disabled:
		return "Hàng Rào Laser An Ninh (Đã vô hiệu hóa)"
	if not is_beam_on:
		return "Bộ Phát Laser An Ninh (Nhịp Tắt — Lách qua / Dập Cầu Dao / Hack)"
	if dual_beam:
		return "Hàng Rào Laser Kép (Chống cúi gầm — Chờ nhịp tắt 1.8s / Dập Cầu Dao / Hack)"
	return "Bộ Phát Laser An Ninh (Đang bật — Chờ nhịp tắt 1.8s / Cúi gầm / Hack)"


func interact(player: Node = null) -> bool:
	if is_disabled:
		return false
	if player != null and player.has_method("notify_message"):
		if dual_beam:
			player.call("notify_message", "Hàng Rào Laser Kép 2 tầng không thể cúi gầm hay tắt tay không — Hãy canh nhịp tắt 1.8s, dập Cầu Dao Tổng hoặc dùng Máy Tính Hacker!")
		else:
			player.call("notify_message", "Không thể tắt bằng tay không — Hãy canh nhịp tắt 1.8s, cúi thấp, dập Cầu Dao Tổng hoặc dùng Máy Tính Hacker!")
	return false


func is_beam_active() -> bool:
	return (not is_disabled) and is_beam_on


func step_tripwire(delta: float) -> void:
	var dt: float = maxf(delta, 0.0)
	if trip_cooldown_remaining > 0.0:
		trip_cooldown_remaining = maxf(0.0, trip_cooldown_remaining - dt)

	if is_disabled:
		is_beam_on = false
		_apply_beam_visibility()
		return

	if refresh_breaker_power_state():
		return

	if dt > 0.0:
		_cycle_elapsed += dt
	_sync_cycle_state_from_elapsed(true)

	if is_beam_active() and ModelLoaderHelper.is_host_authority(self):
		_evaluate_overlapping_players()


func _sync_cycle_state_from_elapsed(emit_change: bool) -> void:
	if is_disabled:
		if is_beam_on:
			is_beam_on = false
			_apply_beam_visibility()
			if emit_change:
				laser_cycle_changed.emit(false)
		else:
			_apply_beam_visibility()
		return

	var on_t: float = maxf(on_duration_sec, 0.1)
	var off_t: float = maxf(off_duration_sec, 0.0)
	var period: float = on_t + off_t
	var next_on: bool = true
	if off_t > 0.001 and period > 0.001:
		var phase_t: float = fmod(_cycle_elapsed, period)
		if phase_t < 0.0:
			phase_t += period
		next_on = (phase_t < on_t)

	var changed: bool = (next_on != is_beam_on)
	is_beam_on = next_on
	_apply_beam_visibility()
	if changed and emit_change:
		laser_cycle_changed.emit(is_beam_on)


func refresh_breaker_power_state() -> bool:
	if is_disabled:
		return true
	if linked_breaker_box != null and is_instance_valid(linked_breaker_box):
		if "lights_on" in linked_breaker_box and not bool(linked_breaker_box.get("lights_on")):
			return on_house_breaker_cut(1)
	if not is_inside_tree() or get_tree() == null:
		return false
	var pos: Vector3 = global_position
	for b_node: Node in get_tree().get_nodes_in_group("breaker_box"):
		if b_node == null or not is_instance_valid(b_node):
			continue
		if b_node.has_method("is_point_in_dark_zone") and bool(b_node.call("is_point_in_dark_zone", pos)):
			return on_house_breaker_cut(1)
	return false


func _connect_all_breakers() -> void:
	if linked_breaker_box != null and is_instance_valid(linked_breaker_box):
		bind_breaker_box(linked_breaker_box)
	if not is_inside_tree() or get_tree() == null:
		return
	for b_node: Node in get_tree().get_nodes_in_group("breaker_box"):
		if b_node != null and is_instance_valid(b_node) and b_node.has_signal("breaker_toggled"):
			var cb := Callable(self, "_on_any_breaker_toggled").bind(b_node)
			if not b_node.is_connected("breaker_toggled", cb):
				b_node.connect("breaker_toggled", cb)


func _on_any_breaker_toggled(lights_on_now: bool, peer_id: int, breaker_node: Node) -> void:
	if is_disabled or lights_on_now or breaker_node == null or not is_instance_valid(breaker_node):
		return
	if breaker_node == linked_breaker_box:
		on_house_breaker_cut(peer_id)
		return
	var pos: Vector3 = global_position if is_inside_tree() else position
	if breaker_node.has_method("get_world_zone_aabb"):
		var aabb: AABB = breaker_node.call("get_world_zone_aabb") as AABB
		if aabb.has_point(pos):
			on_house_breaker_cut(peer_id)


func on_house_breaker_cut(peer_id: int = 1) -> bool:
	is_power_cut = true
	return disable_tripwire(peer_id, "breaker_box")


func hack_disable(peer_id: int = 1, hacker_lv: int = 1) -> bool:
	if hacker_lv < 1:
		return false
	return disable_tripwire(peer_id, "hacker_deck")


func disable_tripwire(peer_id: int = 1, method: String = "hacker_deck") -> bool:
	if is_disabled:
		return false

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_disable_laser.rpc_id(1, peer_id, method)
		return true

	is_disabled = true
	is_beam_on = false
	disabled_method = method
	if method == "breaker_box":
		is_power_cut = true
	ModelLoaderHelper.record_tactical_counterplay(self, "laser_disable")
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "light_switch_click", pos, -2.0, 0.05, false)
	_apply_beam_visibility()
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_laser_disabled.rpc(peer_id, method)
	laser_disabled.emit(peer_id, method)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_disable_laser(requester_peer_id: int, method: String) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		disable_tripwire(sender if sender > 0 else requester_peer_id, method)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_laser_disabled(peer_id: int, method: String) -> void:
	is_disabled = true
	is_beam_on = false
	disabled_method = method
	if method == "breaker_box":
		is_power_cut = true
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "light_switch_click", pos, -2.0, 0.05, false)
	_apply_beam_visibility()
	laser_disabled.emit(peer_id, method)


func can_player_trip_beam(player: Node) -> bool:
	if not is_beam_active() or player == null or not is_instance_valid(player):
		return false
	if not (player.is_in_group("player") or player.is_in_group("players") or player is PlayerController3D):
		return false
	if "state" in player and int(player.get("state")) == 4: # State.CUFFED_JAILED
		return false

	var crouching: bool = bool(player.get("is_crouching")) if ("is_crouching" in player) else false
	if not dual_beam and high_crouch_beam and crouching:
		return false

	if player is Node3D:
		var p3d: Node3D = player as Node3D
		var p_feet_y: float = p3d.global_position.y if p3d.is_inside_tree() else p3d.position.y
		var cap_h: float = 1.72
		if player.has_method("get_capsule_height"):
			cap_h = float(player.call("get_capsule_height"))
		if crouching:
			# Crouching burglar ducks head below 0.85m, passing under single high beams (>= 0.88m),
			# whereas dual_beam adds a shin-level lower beam (y - 0.42) that still catches crouched burglars!
			cap_h = minf(cap_h, 0.85)
		var p_top_y: float = p_feet_y + cap_h
		var base_y: float = global_position.y if is_inside_tree() else position.y
		if dual_beam:
			var upper_y: float = base_y + DUAL_UPPER_Y_OFFSET
			var lower_y: float = base_y + DUAL_LOWER_Y_OFFSET
			var hits_upper: bool = (upper_y <= p_top_y + 0.025 and upper_y >= p_feet_y - 0.05)
			var hits_lower: bool = (lower_y <= p_top_y + 0.025 and lower_y >= p_feet_y - 0.05)
			if not hits_upper and not hits_lower:
				return false
		else:
			if base_y > p_top_y + 0.025 or base_y < p_feet_y - 0.05:
				return false

	return true


func try_trip_beam(player: Node = null) -> bool:
	if not is_beam_active() or trip_cooldown_remaining > 0.0:
		return false
	if player != null and not can_player_trip_beam(player):
		return false

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		var req_pid: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
		_rpc_request_trip_laser.rpc_id(1, req_pid)
		return true

	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 0
	trip_cooldown_remaining = maxf(alarm_cooldown_sec, 0.1)
	trip_count += 1
	has_tripped_alarm = true
	_trip_flash_timer = 0.28

	var pos: Vector3 = _get_beam_midpoint_world()
	ModelLoaderHelper.play_sfx_3d(self, "laser_hum_trip", pos, 1.5, 0.04, true)
	ModelLoaderHelper.emit_world_noise(self, pos, alarm_noise_radius, "laser_alarm", peer_id)
	ModelLoaderHelper.add_wanted_stars(self, 1, false)

	if player != null and player.has_method("notify_message"):
		player.call("notify_message", "Chạm Tia Laser An Ninh! (+1 Sao Truy Nã • Báo động 26m)")

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_laser_tripped.rpc(peer_id, trip_count, trip_cooldown_remaining)

	laser_tripped.emit(player, pos, trip_count)
	return true


func trip_beam(player: Node = null) -> bool:
	return try_trip_beam(player)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_trip_laser(requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, requester_peer_id)
	try_trip_beam(ply)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_laser_tripped(peer_id: int, new_trip_count: int, cooldown_now: float) -> void:
	trip_count = new_trip_count
	trip_cooldown_remaining = cooldown_now
	has_tripped_alarm = true
	_trip_flash_timer = 0.28
	var pos: Vector3 = _get_beam_midpoint_world()
	ModelLoaderHelper.play_sfx_3d(self, "laser_hum_trip", pos, 1.5, 0.04, false)
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	laser_tripped.emit(ply, pos, trip_count)


func _on_beam_body_entered(body: Node) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	if can_player_trip_beam(body):
		# Defer out of Jolt's Area3D in/out physics signal flush so WantedSpawner3D never mutates Area3D.monitorable mid-signal!
		call_deferred("_deferred_trip_from_area", body)


func _deferred_trip_from_area(body: Node) -> void:
	if body != null and is_instance_valid(body) and ModelLoaderHelper.is_host_authority(self):
		if can_player_trip_beam(body):
			try_trip_beam(body)


func _evaluate_overlapping_players() -> void:
	if _beam_area == null or not is_beam_active() or trip_cooldown_remaining > 0.0:
		return
	for body: Node3D in _beam_area.get_overlapping_bodies():
		if can_player_trip_beam(body):
			if try_trip_beam(body):
				return


func get_beam_endpoints_world() -> Array[Vector3]:
	var xf: Transform3D = global_transform if is_inside_tree() else transform
	var half_span: float = maxf(beam_length * 0.5 - 0.04, 0.15)
	var p0: Vector3 = xf.origin - xf.basis.z * half_span
	var p1: Vector3 = xf.origin + xf.basis.z * half_span
	return [p0, p1]


func _get_beam_midpoint_world() -> Vector3:
	return global_position if is_inside_tree() else position


func get_closest_beam_distance_to_ray(ray_origin: Vector3, ray_dir: Vector3, max_ray_dist: float = 26.0) -> float:
	var norm_dir: Vector3 = ray_dir.normalized()
	if norm_dir.length_squared() < 0.0001:
		return INF
	var pts: Array[Vector3] = get_beam_endpoints_world()
	var a0: Vector3 = ray_origin
	var a1: Vector3 = ray_origin + norm_dir * max_ray_dist
	if not dual_beam:
		var closest_pts: PackedVector3Array = Geometry3D.get_closest_points_between_segments(a0, a1, pts[0], pts[1])
		if closest_pts.size() < 2 or ray_origin.distance_to(closest_pts[0]) > max_ray_dist + 0.05:
			return INF
		return closest_pts[0].distance_to(closest_pts[1])

	var up_vec: Vector3 = (global_transform.basis.y if is_inside_tree() else transform.basis.y).normalized()
	var best_d: float = INF
	for y_off: float in [DUAL_UPPER_Y_OFFSET, DUAL_LOWER_Y_OFFSET]:
		var off_v: Vector3 = up_vec * y_off
		var c_pts: PackedVector3Array = Geometry3D.get_closest_points_between_segments(a0, a1, pts[0] + off_v, pts[1] + off_v)
		if c_pts.size() >= 2 and ray_origin.distance_to(c_pts[0]) <= max_ray_dist + 0.05:
			best_d = minf(best_d, c_pts[0].distance_to(c_pts[1]))
	return best_d


func _apply_beam_visibility() -> void:
	var show_beam: bool = is_beam_active()
	if _beam_visual_root != null:
		_beam_visual_root.visible = show_beam
	if _lens_led_mesh != null:
		if is_disabled:
			_lens_led_mesh.material_override = ModelLoaderHelper.make_flat_material(Color(0.14, 0.16, 0.18), 0.3, 0.5)
		elif show_beam:
			_lens_led_mesh.material_override = ModelLoaderHelper.make_flat_material(
				Color(1.0, 0.18, 0.16), 0.1, 0.25, Color(1.8, 0.16, 0.14)
			)
		else:
			_lens_led_mesh.material_override = ModelLoaderHelper.make_flat_material(
				Color(0.85, 0.45, 0.12), 0.1, 0.35, Color(0.55, 0.24, 0.06)
			)


func _update_beam_pulse_visuals() -> void:
	if _core_mat == null or _halo_mat == null or not is_beam_active():
		return
	var pulse: float = 0.5 + 0.5 * sin(_pulse_accum)
	if _trip_flash_timer > 0.0:
		_core_mat.albedo_color = Color(1.0, 0.92, 0.90, 1.0)
		_halo_mat.albedo_color = Color(1.0, 0.25, 0.22, 0.62)
		if _beam_halo_mesh != null:
			_beam_halo_mesh.scale = Vector3(1.55, 1.0, 1.55)
		if _beam_halo_lower_mesh != null:
			_beam_halo_lower_mesh.scale = Vector3(1.55, 1.0, 1.55)
	else:
		_core_mat.albedo_color = Color(1.0, 0.24 + 0.12 * pulse, 0.22, 0.94)
		_halo_mat.albedo_color = Color(1.0, 0.10, 0.12, 0.24 + 0.11 * pulse)
		var w: float = 0.92 + 0.16 * pulse
		if _beam_halo_mesh != null:
			_beam_halo_mesh.scale = Vector3(w, 1.0, w)
		if _beam_halo_lower_mesh != null:
			_beam_halo_lower_mesh.scale = Vector3(w, 1.0, w)


func _rebuild_beam_geometry() -> void:
	var span: float = clampf(beam_length, 0.4, 16.0)
	var half_span: float = span * 0.5
	var eff_len: float = maxf(span - 0.12, 0.25)
	var upper_y: float = DUAL_UPPER_Y_OFFSET if dual_beam else 0.0

	if visual_root != null:
		visual_root.position = Vector3(0.0, upper_y, -half_span)

	if collision_shape != null:
		collision_shape.position = Vector3(0.0, upper_y, -half_span + 0.08)

	if _receiver_collision != null:
		_receiver_collision.position = Vector3(0.0, upper_y, half_span - 0.08)

	if _beam_core_mesh != null and _beam_core_mesh.mesh is CylinderMesh:
		var cm: CylinderMesh = _beam_core_mesh.mesh as CylinderMesh
		cm.height = eff_len
		_beam_core_mesh.position = Vector3(0.0, upper_y, 0.0)

	if _beam_halo_mesh != null and _beam_halo_mesh.mesh is CylinderMesh:
		var hm: CylinderMesh = _beam_halo_mesh.mesh as CylinderMesh
		hm.height = eff_len
		_beam_halo_mesh.position = Vector3(0.0, upper_y, 0.0)

	if _beam_core_lower_mesh != null:
		_beam_core_lower_mesh.visible = dual_beam
		if _beam_core_lower_mesh.mesh is CylinderMesh:
			(_beam_core_lower_mesh.mesh as CylinderMesh).height = eff_len
		_beam_core_lower_mesh.position = Vector3(0.0, DUAL_LOWER_Y_OFFSET, 0.0)

	if _beam_halo_lower_mesh != null:
		_beam_halo_lower_mesh.visible = dual_beam
		if _beam_halo_lower_mesh.mesh is CylinderMesh:
			(_beam_halo_lower_mesh.mesh as CylinderMesh).height = eff_len
		_beam_halo_lower_mesh.position = Vector3(0.0, DUAL_LOWER_Y_OFFSET, 0.0)

	if _receiver_cap != null:
		_receiver_cap.position = Vector3(0.0, upper_y, half_span)

	if _beam_area_shape != null and _beam_area_shape.shape is BoxShape3D:
		var bshape: BoxShape3D = _beam_area_shape.shape as BoxShape3D
		if dual_beam:
			bshape.size = Vector3(0.16, 0.88, eff_len)
			_beam_area_shape.position = Vector3(0.0, -0.10, 0.0)
		else:
			bshape.size = Vector3(0.16, 0.26, eff_len)
			_beam_area_shape.position = Vector3.ZERO


func _ensure_nodes_and_visuals() -> void:
	var half_span: float = clampf(beam_length, 0.4, 16.0) * 0.5

	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.24, 0.26, 0.16)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, 0.0, -half_span + 0.08)
		add_child(collision_shape)
	elif collision_shape.shape is BoxShape3D:
		collision_shape.shape = (collision_shape.shape as BoxShape3D).duplicate()

	_receiver_collision = get_node_or_null("ReceiverCollisionShape") as CollisionShape3D
	if _receiver_collision == null:
		_receiver_collision = CollisionShape3D.new()
		_receiver_collision.name = "ReceiverCollisionShape"
		var rbox := BoxShape3D.new()
		rbox.size = Vector3(0.22, 0.24, 0.14)
		_receiver_collision.shape = rbox
		_receiver_collision.position = Vector3(0.0, 0.0, half_span - 0.08)
		add_child(_receiver_collision)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)
	visual_root.position = Vector3(0.0, 0.0, -half_span)

	if visual_root.get_child_count() == 0:
		var glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/laser_emitter.glb"
		])
		if glb != null:
			glb.name = "LaserEmitterGLB"
			glb.rotation_degrees.y = 180.0
			visual_root.add_child(glb)
		else:
			_build_procedural_emitter_fallback()

	_lens_led_mesh = visual_root.find_child("RedLens", true, false) as MeshInstance3D
	if _lens_led_mesh == null:
		_lens_led_mesh = MeshInstance3D.new()
		_lens_led_mesh.name = "RedLens"
		var sm := SphereMesh.new()
		sm.radius = 0.024
		sm.height = 0.048
		_lens_led_mesh.mesh = sm
		_lens_led_mesh.position = Vector3(0.0, 0.0, 0.065)
		visual_root.add_child(_lens_led_mesh)

	_beam_visual_root = get_node_or_null("BeamVisualRoot") as Node3D
	if _beam_visual_root == null:
		_beam_visual_root = Node3D.new()
		_beam_visual_root.name = "BeamVisualRoot"
		add_child(_beam_visual_root)

	if _core_mat == null:
		_core_mat = StandardMaterial3D.new()
		_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_core_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_core_mat.albedo_color = Color(1.0, 0.28, 0.22, 0.95)

	if _halo_mat == null:
		_halo_mat = StandardMaterial3D.new()
		_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_halo_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_halo_mat.albedo_color = Color(1.0, 0.10, 0.12, 0.30)

	var eff_len: float = maxf(beam_length - 0.12, 0.25)

	_beam_core_mesh = _beam_visual_root.get_node_or_null("BeamCoreMesh") as MeshInstance3D
	if _beam_core_mesh == null:
		_beam_core_mesh = MeshInstance3D.new()
		_beam_core_mesh.name = "BeamCoreMesh"
		var core_cyl := CylinderMesh.new()
		core_cyl.top_radius = 0.011
		core_cyl.bottom_radius = 0.011
		core_cyl.height = eff_len
		core_cyl.radial_segments = 8
		_beam_core_mesh.mesh = core_cyl
		_beam_core_mesh.rotation_degrees.x = 90.0
		_beam_core_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beam_core_mesh.material_override = _core_mat
		_beam_visual_root.add_child(_beam_core_mesh)

	_beam_halo_mesh = _beam_visual_root.get_node_or_null("BeamHaloMesh") as MeshInstance3D
	if _beam_halo_mesh == null:
		_beam_halo_mesh = MeshInstance3D.new()
		_beam_halo_mesh.name = "BeamHaloMesh"
		var halo_cyl := CylinderMesh.new()
		halo_cyl.top_radius = 0.032
		halo_cyl.bottom_radius = 0.032
		halo_cyl.height = eff_len
		halo_cyl.radial_segments = 10
		_beam_halo_mesh.mesh = halo_cyl
		_beam_halo_mesh.rotation_degrees.x = 90.0
		_beam_halo_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beam_halo_mesh.material_override = _halo_mat
		_beam_visual_root.add_child(_beam_halo_mesh)

	_beam_core_lower_mesh = _beam_visual_root.get_node_or_null("BeamCoreLowerMesh") as MeshInstance3D
	if _beam_core_lower_mesh == null:
		_beam_core_lower_mesh = MeshInstance3D.new()
		_beam_core_lower_mesh.name = "BeamCoreLowerMesh"
		var core_low_cyl := CylinderMesh.new()
		core_low_cyl.top_radius = 0.011
		core_low_cyl.bottom_radius = 0.011
		core_low_cyl.height = eff_len
		core_low_cyl.radial_segments = 8
		_beam_core_lower_mesh.mesh = core_low_cyl
		_beam_core_lower_mesh.rotation_degrees.x = 90.0
		_beam_core_lower_mesh.position = Vector3(0.0, DUAL_LOWER_Y_OFFSET, 0.0)
		_beam_core_lower_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beam_core_lower_mesh.material_override = _core_mat
		_beam_core_lower_mesh.visible = dual_beam
		_beam_visual_root.add_child(_beam_core_lower_mesh)

	_beam_halo_lower_mesh = _beam_visual_root.get_node_or_null("BeamHaloLowerMesh") as MeshInstance3D
	if _beam_halo_lower_mesh == null:
		_beam_halo_lower_mesh = MeshInstance3D.new()
		_beam_halo_lower_mesh.name = "BeamHaloLowerMesh"
		var halo_low_cyl := CylinderMesh.new()
		halo_low_cyl.top_radius = 0.032
		halo_low_cyl.bottom_radius = 0.032
		halo_low_cyl.height = eff_len
		halo_low_cyl.radial_segments = 10
		_beam_halo_lower_mesh.mesh = halo_low_cyl
		_beam_halo_lower_mesh.rotation_degrees.x = 90.0
		_beam_halo_lower_mesh.position = Vector3(0.0, DUAL_LOWER_Y_OFFSET, 0.0)
		_beam_halo_lower_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beam_halo_lower_mesh.material_override = _halo_mat
		_beam_halo_lower_mesh.visible = dual_beam
		_beam_visual_root.add_child(_beam_halo_lower_mesh)

	_receiver_cap = get_node_or_null("ReceiverCap") as Node3D
	if _receiver_cap == null:
		_receiver_cap = Node3D.new()
		_receiver_cap.name = "ReceiverCap"
		_receiver_cap.position = Vector3(0.0, 0.0, half_span)
		add_child(_receiver_cap)
		var r_glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/laser_emitter.glb"
		])
		if r_glb != null:
			r_glb.name = "ReceiverGLB"
			r_glb.rotation_degrees.y = 0.0
			_receiver_cap.add_child(r_glb)
		else:
			var r_mesh := MeshInstance3D.new()
			var rm := BoxMesh.new()
			rm.size = Vector3(0.14, 0.18, 0.06)
			r_mesh.mesh = rm
			r_mesh.position = Vector3(0.0, 0.0, -0.03)
			r_mesh.material_override = ModelLoaderHelper.make_flat_material(Color(0.20, 0.23, 0.27), 0.72, 0.36)
			_receiver_cap.add_child(r_mesh)

	_beam_area = get_node_or_null("BeamTriggerArea") as Area3D
	if _beam_area == null:
		_beam_area = Area3D.new()
		_beam_area.name = "BeamTriggerArea"
		_beam_area.collision_layer = 0
		_beam_area.collision_mask = LAYER_PLAYER_BODY
		_beam_area.monitorable = false
		_beam_area.monitoring = true
		add_child(_beam_area)
	if not _beam_area.body_entered.is_connected(_on_beam_body_entered):
		_beam_area.body_entered.connect(_on_beam_body_entered)

	_beam_area_shape = _beam_area.get_node_or_null("BeamTriggerShape") as CollisionShape3D
	if _beam_area_shape == null:
		_beam_area_shape = CollisionShape3D.new()
		_beam_area_shape.name = "BeamTriggerShape"
		var b_box := BoxShape3D.new()
		b_box.size = Vector3(0.16, 0.26, eff_len)
		_beam_area_shape.shape = b_box
		_beam_area.add_child(_beam_area_shape)
	elif _beam_area_shape.shape is BoxShape3D:
		_beam_area_shape.shape = (_beam_area_shape.shape as BoxShape3D).duplicate()


func _build_procedural_emitter_fallback() -> void:
	var housing := MeshInstance3D.new()
	housing.name = "EmitterHousing"
	var hm := BoxMesh.new()
	hm.size = Vector3(0.16, 0.20, 0.08)
	housing.mesh = hm
	housing.position = Vector3(0.0, 0.0, 0.04)
	housing.material_override = ModelLoaderHelper.make_flat_material(Color(0.22, 0.25, 0.30), 0.76, 0.34)
	visual_root.add_child(housing)
