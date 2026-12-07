class_name StealableCar3D
extends CharacterBody3D

## Civilian / Rich-house garage car requiring car_theft_lv >= 1 to hotwire & drive.
## Cabin-height DriverSeatMarker (FPCamera at ~1.12m < 1.38m roof), 360° 3rd-person [V] camera,
## Co-op RPC sync, and car_engine SFX.

signal car_hotwired(peer_id: int)
signal driver_entered(peer_id: int)
signal driver_exited(peer_id: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_VEHICLE_BODY: int = 1 << 6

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
var driver: Node3D = null
var driver_peer_id: int = 0
var current_speed: float = 0.0

var _engine_noise_timer: float = 0.0
var _pose_sync_timer: float = 0.0
var _gravity: float = 20.0

@onready var driver_seat_marker: Marker3D = get_node_or_null("DriverSeatMarker") as Marker3D
@onready var exit_marker: Marker3D = get_node_or_null("ExitMarker") as Marker3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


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
	global_position = global_position.lerp(pos, 0.55)
	rotation.y = lerp_angle(rotation.y, yaw, 0.55)
	current_speed = spd
	_sync_driver_transform()


func get_interaction_prompt(player: Node = null) -> String:
	if is_sold:
		return ""
	if driver != null:
		return "Xe đang có người lái"
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if can_player_steal(peer_id):
		return "[E] Nối điện & Lái trộm %s (%d$)" % [display_name_vi, car_value]
	return "Xe hơi khóa điện (Cần Skill Trộm Xe Cấp 1)"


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
	if driver != null and is_instance_valid(driver):
		return false

	var peer_id: int = int(player.get("peer_id")) if "peer_id" in player else 1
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
	if absf(throttle) > 0.01:
		var target_spd: float = max_forward_speed * throttle if throttle > 0.0 else max_reverse_speed * throttle
		current_speed = move_toward(current_speed, target_spd, acceleration * delta)
	else:
		current_speed = move_toward(current_speed, 0.0, brake_deceleration * delta)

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

	if driver != null and is_instance_valid(driver):
		_sync_driver_transform()
		if absf(current_speed) > 2.0:
			_engine_noise_timer -= delta
			if _engine_noise_timer <= 0.0:
				_engine_noise_timer = 0.70
				ModelLoaderHelper.emit_world_noise(self, global_position, 18.0, "car_engine", driver_peer_id)
				ModelLoaderHelper.play_sfx_3d(self, "car_engine", global_position, -4.0, 0.08, false)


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
