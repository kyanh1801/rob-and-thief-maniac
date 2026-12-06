class_name StealableCar3D
extends CharacterBody3D

## Civilian / Rich-house garage car requiring car_theft_lv >= 1 to hotwire & drive.
## Supports 3D arcade driving physics + V 3rd-person camera toggle via PlayerController3D.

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
var current_speed: float = 0.0

var _engine_noise_timer: float = 0.0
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

	if driver != null and is_instance_valid(driver):
		if _is_driver_local_authority():
			throttle_input = Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
			steer_input = Input.get_action_strength("move_left") - Input.get_action_strength("move_right")
		_sync_driver_transform()

	drive_step(throttle_input, steer_input, delta)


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
		car_hotwired.emit(peer_id)
	return true


func interact(player: Node) -> bool:
	return try_enter_car(player)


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

	if not is_hotwired:
		is_hotwired = true
		ModelLoaderHelper.emit_world_noise(self, global_position, 18.0, "car_hotwire", peer_id)
		car_hotwired.emit(peer_id)

	driver = player as Node3D
	if player.has_method("on_entered_vehicle"):
		player.call("on_entered_vehicle", self)
	_sync_driver_transform()
	driver_entered.emit(peer_id)
	return true


func exit_car() -> Node3D:
	if driver == null or not is_instance_valid(driver):
		driver = null
		return null
	var prev_driver: Node3D = driver
	var peer_id: int = int(prev_driver.get("peer_id")) if "peer_id" in prev_driver else 1
	driver = null
	current_speed = 0.0

	var exit_pos: Vector3 = exit_marker.global_position if exit_marker != null else (global_position + global_transform.basis.x * -1.8 + Vector3(0.0, 0.5, 0.0))
	if prev_driver.has_method("on_exited_vehicle"):
		prev_driver.call("on_exited_vehicle", exit_pos)
	else:
		prev_driver.global_position = exit_pos

	driver_exited.emit(peer_id)
	return prev_driver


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
				_engine_noise_timer = 0.65
				var peer_id: int = int(driver.get("peer_id")) if "peer_id" in driver else 1
				ModelLoaderHelper.emit_world_noise(self, global_position, 20.0, "car_engine", peer_id)


func _sync_driver_transform() -> void:
	if driver == null or not is_instance_valid(driver):
		return
	var seat_pos: Vector3 = driver_seat_marker.global_position if driver_seat_marker != null else (global_position + Vector3(0.0, 0.6, 0.0))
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
		driver_seat_marker.position = Vector3(-0.42, 0.55, -0.15)
		add_child(driver_seat_marker)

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
