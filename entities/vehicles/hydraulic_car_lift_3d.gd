class_name HydraulicCarLift3D
extends StaticBody3D

## Season 6 Pkg 1: Two-Mode Hydraulic Car Lift & Chop Shop Bay.
## Replaces flat instant-sell ChopShopZone3D with an interactive Thief Simulator 2 style bay:
##   - [E] Quick-Fence (1.0x instant sale of parked StealableCar3D + trunk cargo)
##   - [F] Lift-Strip Mode (raises LiftPlatform + car 1.30m, locks out Quick-Fence & driving,
##     auto-unloads any 3/3 trunk loot onto the bay pad, and exposes 4 host-locked part sockets:
##     engine -> car_v8_engine $380 heavy, turbo -> car_turbo_kit $240, ecu -> car_ecu_module $210,
##     wheels -> car_alloy_wheels $180 = $1,010 total, 2.24x sedan value!).

signal car_sold(car_id: String, sale_value: int, driver_peer_id: int)
signal car_quick_fenced(car_id: String, sale_value: int, peer_id: int)
signal car_lift_strip_started(car: Node3D, unloaded_trunk_count: int, peer_id: int)
signal car_part_stripped(part_key: String, item_id: String, spawned_item: WorldItem3D, stripped_mask: int, peer_id: int)
signal car_fully_stripped(car_id: String, total_parts_value: int, peer_id: int)

enum BayState {
	EMPTY = 0,
	CAR_PARKED = 1,
	LIFT_STRIPPING = 2,
	QUICK_FENCED = 3,
}

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6
const LAYER_ZONE_TRIGGER: int = 1 << 7

const LIFT_RAISED_HEIGHT_M: float = 1.30
const CAR_RUNWAY_DECK_CLEARANCE_M: float = 0.098
const WHEELS_PART_BIT: int = 1 << 3
const ALL_PARTS_MASK: int = 0x0F

const PART_SPECS: Array[Dictionary] = [
	{
		"key": "engine",
		"bit": 1 << 0,
		"item_id": "car_v8_engine",
		"label_vi": "Động Cơ V8 Hạng Nặng",
		"base_value": 380,
		"is_heavy": true,
		"socket_offset": Vector3(0.0, 1.56, -1.42),
		"drop_offset": Vector3(-2.15, 0.45, -1.15),
		"marker_color": Color(0.96, 0.56, 0.16),
	},
	{
		"key": "turbo",
		"bit": 1 << 1,
		"item_id": "car_turbo_kit",
		"label_vi": "Cụm Tăng Áp Turbo",
		"base_value": 240,
		"is_heavy": false,
		"socket_offset": Vector3(0.62, 1.52, -1.08),
		"drop_offset": Vector3(2.15, 0.42, -1.05),
		"marker_color": Color(0.24, 0.88, 0.96),
	},
	{
		"key": "ecu",
		"bit": 1 << 2,
		"item_id": "car_ecu_module",
		"label_vi": "Hộp Đen ECU Độ",
		"base_value": 210,
		"is_heavy": false,
		"socket_offset": Vector3(-0.62, 1.48, -0.36),
		"drop_offset": Vector3(-2.15, 0.42, 0.35),
		"marker_color": Color(0.32, 0.96, 0.58),
	},
	{
		"key": "wheels",
		"bit": 1 << 3,
		"item_id": "car_alloy_wheels",
		"label_vi": "Bộ Mâm Hợp Kim",
		"base_value": 180,
		"is_heavy": false,
		"socket_offset": Vector3(0.86, 1.18, 0.92),
		"drop_offset": Vector3(2.15, 0.42, 0.95),
		"marker_color": Color(0.95, 0.82, 0.26),
	},
]

@export var zone_extents: Vector3 = Vector3(3.8, 3.0, 6.4)
@export var is_practice_bay: bool = false
@export var auto_quick_fence_on_drive_in: bool = false
@export var require_hotwired_or_driver: bool = false

var bay_state: int = BayState.EMPTY
var stripped_mask: int = 0
var active_strip_car: StealableCar3D = null
var current_lift_height: float = 0.0

var _bay_detect_area: Area3D = null
var _visual_root: Node3D = null
var _lift_platform_node: Node3D = null
var _fallback_platform_node: Node3D = null
var _runway_col_l: CollisionShape3D = null
var _runway_col_r: CollisionShape3D = null
var _status_light: OmniLight3D = null
var _part_sockets: Array[StaticBody3D] = []
var _lift_tween: Tween = null
var _strip_car_base_pos: Vector3 = Vector3.ZERO
var _strip_car_base_yaw: float = 0.0
var _spawn_seq_counter: int = 0


class LiftPartSocketBody3D:
	extends StaticBody3D

	var lift_owner: HydraulicCarLift3D = null
	var part_key: String = "engine"
	var part_bit: int = 1
	var part_label_vi: String = ""
	var part_value: int = 0
	var is_heavy_part: bool = false

	func _ready() -> void:
		add_to_group("interactable")
		add_to_group("car_lift_part_socket")
		collision_layer = 0
		collision_mask = 0

	func set_socket_active(active_now: bool) -> void:
		visible = active_now
		collision_layer = LAYER_DOOR_BREAKABLE if active_now else 0

	func get_interaction_prompt(_player: Node = null) -> String:
		if lift_owner == null or not is_instance_valid(lift_owner):
			return ""
		if lift_owner.bay_state != BayState.LIFT_STRIPPING:
			return ""
		if (lift_owner.stripped_mask & part_bit) != 0:
			return ""
		var weight_tag: String = "Vật nặng 2 tay" if is_heavy_part else "Gọn nhẹ"
		return "[E] Tháo %s ($%d - %s)" % [part_label_vi, part_value, weight_tag]

	func interact(player: Node = null) -> bool:
		if lift_owner == null or not is_instance_valid(lift_owner):
			return false
		var pid: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
		return lift_owner.strip_part(part_key, pid, player) != null


func _ready() -> void:
	add_to_group("hydraulic_car_lift")
	add_to_group("chop_shop_zone")
	add_to_group("interactable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL
	_ensure_nodes()


func _physics_process(_delta: float) -> void:
	if bay_state == BayState.LIFT_STRIPPING:
		if active_strip_car != null and is_instance_valid(active_strip_car) and not active_strip_car.is_sold:
			active_strip_car.global_position = _strip_car_base_pos + Vector3(0.0, _compute_car_deck_offset_y(), 0.0)
			active_strip_car.rotation.y = _strip_car_base_yaw
			active_strip_car.current_speed = 0.0
			active_strip_car.velocity = Vector3.ZERO
		else:
			_reset_lift_to_empty()
		return

	var parked: StealableCar3D = get_parked_car()
	if parked != null:
		if bay_state != BayState.CAR_PARKED:
			bay_state = BayState.CAR_PARKED
			_update_status_led_color()
		if auto_quick_fence_on_drive_in and ModelLoaderHelper.is_host_authority(self):
			try_sell_car(parked)
	else:
		if bay_state == BayState.CAR_PARKED or bay_state == BayState.QUICK_FENCED:
			bay_state = BayState.EMPTY
			_update_status_led_color()


func get_interaction_prompt(_player: Node = null) -> String:
	if bay_state == BayState.LIFT_STRIPPING:
		var rem: int = get_remaining_parts_count()
		var next_spec: Dictionary = _get_next_unstripped_spec()
		if not next_spec.is_empty():
			return "[E] Tháo %s ($%d) — Còn %d/4 cụm phụ tùng trên Cầu Nâng" % [
				str(next_spec.get("label_vi", "")),
				int(next_spec.get("base_value", 0)),
				rem,
			]
		return "Cầu Nâng Thủy Lực (Đã tháo xong 4/4 cụm phụ tùng)"

	var parked: StealableCar3D = get_parked_car()
	if parked != null:
		var trunk_val: int = parked.get_trunk_loot_total_value() if parked.has_method("get_trunk_loot_total_value") else 0
		var quick_total: int = maxi(0, parked.car_value) + maxi(0, trunk_val)
		return "[E] Bán Nhanh %s (+$%d)  |  [F] Nâng Cầu Tháo 4 Phụ Tùng ($1,010)" % [
			parked.display_name_vi,
			quick_total,
		]

	if is_practice_bay:
		return "Cầu Nâng Kiểm Tra Xe Căn Cứ (Chỉ rã xe ăn trộm tại Bãi Rã Xe trên bản đồ phi vụ đêm)"
	return "Cầu Nâng Thủy Lực Bãi Rã Xe (Lái xe ăn trộm vào khoang: [E] Bán Nhanh 1.0x | [F] Tháo 4 Phụ Tùng $1,010)"


func interact(player: Node = null) -> bool:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if bay_state == BayState.LIFT_STRIPPING:
		var next_spec: Dictionary = _get_next_unstripped_spec()
		if next_spec.is_empty():
			return false
		return strip_part(str(next_spec.get("key", "")), peer_id, player) != null

	var parked: StealableCar3D = get_parked_car()
	if parked == null:
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Chưa có xe hơi trong khoang Cầu Nâng — Hãy lái xe trộm đậu vào bệ!")
		return false
	return quick_fence_parked_car(peer_id, player) > 0


func use_utility(player: Node = null) -> bool:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if bay_state == BayState.LIFT_STRIPPING:
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Xe đã khóa trên Cầu Nâng — Nhấn [E] vào từng cụm phụ tùng để tháo!")
		return false
	return begin_lift_strip_mode(peer_id, player)


func get_parked_car() -> StealableCar3D:
	if bay_state == BayState.LIFT_STRIPPING and active_strip_car != null and is_instance_valid(active_strip_car):
		return active_strip_car
	if _bay_detect_area != null and _bay_detect_area.monitoring:
		for body: Node3D in _bay_detect_area.get_overlapping_bodies():
			if body is StealableCar3D:
				var sc: StealableCar3D = body as StealableCar3D
				if not sc.is_sold:
					return sc
	if is_inside_tree() and get_tree() != null:
		for node: Node in get_tree().get_nodes_in_group("stealable_car"):
			if node is StealableCar3D and is_instance_valid(node) and (node as Node3D).is_inside_tree():
				var sc2: StealableCar3D = node as StealableCar3D
				if not sc2.is_sold and _is_point_inside_zone(sc2.global_position):
					return sc2
	return null


func quick_fence_parked_car(peer_id: int = 1, player: Node = null) -> int:
	if bay_state == BayState.LIFT_STRIPPING:
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Không thể Bán Nhanh khi xe đã khóa trên Cầu Nâng Tháo Rã!")
		return 0
	var parked: StealableCar3D = get_parked_car()
	if parked == null or parked.is_being_stripped:
		return 0
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_quick_fence.rpc_id(1, peer_id)
		return maxi(0, parked.car_value)
	var sold_val: int = try_sell_car(parked)
	if sold_val > 0 and player != null and player.has_method("notify_message"):
		player.call("notify_message", "Bán Nhanh xe thành công: +$%d Quota!" % sold_val)
	return sold_val


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_quick_fence(requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
	quick_fence_parked_car(pid, ply)


func sell_vehicle(car: StealableCar3D) -> int:
	return try_sell_car(car)


func process_car_sale(car: StealableCar3D) -> int:
	return try_sell_car(car)


func try_sell_car(car: StealableCar3D) -> int:
	# Guardrail #3: Once Lift-Strip begins, Quick-Fence & car sale are permanently disabled for that car!
	if bay_state == BayState.LIFT_STRIPPING:
		return 0
	if car == null or not is_instance_valid(car) or car.is_sold or car.is_being_stripped:
		return 0
	if not ModelLoaderHelper.is_host_authority(self):
		return 0
	if require_hotwired_or_driver and not car.is_hotwired and car.driver == null:
		return 0

	var trunk_val: int = car.get_trunk_loot_total_value() if car.has_method("get_trunk_loot_total_value") else 0
	var trunk_cnt: int = car.get_trunk_loot_count() if car.has_method("get_trunk_loot_count") else 0
	var value: int = maxi(0, car.car_value) + maxi(0, trunk_val)

	var driver_peer_id: int = car.driver_peer_id if car.driver_peer_id > 0 else 1
	if car.driver != null and is_instance_valid(car.driver):
		if "peer_id" in car.driver:
			driver_peer_id = int(car.driver.get("peer_id"))
		if car.driver.has_method("notify_message"):
			if trunk_cnt > 0:
				car.driver.call("notify_message", "Đã bán xe + %d món trong cốp: +$%d Quota!" % [trunk_cnt, value])
			else:
				car.driver.call("notify_message", "Đã bán xe ăn trộm: +$%d Quota!" % value)
		car.exit_car()

	var cid: String = car.car_id
	car.is_sold = true
	bay_state = BayState.QUICK_FENCED
	_update_status_led_color()

	if trunk_cnt > 0:
		ModelLoaderHelper.record_heist_stat(self, "items_stolen_count", float(trunk_cnt))
		ModelLoaderHelper.record_heist_stat(self, "loot_sold_or_secured_value", float(trunk_val))
		if "trunk_loot_manifest" in car:
			var raw_manifest: Variant = car.get("trunk_loot_manifest")
			if raw_manifest is Array:
				for entry_var: Variant in (raw_manifest as Array):
					if entry_var is Dictionary:
						ModelLoaderHelper.record_item_condition_sample(
							self, float((entry_var as Dictionary).get("condition_pct", 100.0))
						)
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "cash_lever", pos, 0.5, 0.04, true)
	if value > 0:
		ModelLoaderHelper.process_loot_sale(self, value)
	car_sold.emit(cid, value, driver_peer_id)
	car_quick_fenced.emit(cid, value, driver_peer_id)
	car.despawn_sold_everywhere()
	return value


func sell_cars_in_zone() -> int:
	if bay_state == BayState.LIFT_STRIPPING:
		return 0
	var parked: StealableCar3D = get_parked_car()
	if parked != null and not parked.is_being_stripped:
		return try_sell_car(parked)
	return 0


func begin_lift_strip_mode(peer_id: int = 1, player: Node = null) -> bool:
	if bay_state == BayState.LIFT_STRIPPING:
		return false
	var parked: StealableCar3D = get_parked_car()
	if parked == null or parked.is_sold or parked.is_being_stripped:
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Chưa có xe hơi trong khoang để nâng Cầu Nâng Thủy Lực!")
		return false

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_begin_lift_strip.rpc_id(1, peer_id)
		return true

	active_strip_car = parked
	bay_state = BayState.LIFT_STRIPPING
	stripped_mask = 0

	# Lock car permanently against Quick-Fence & driving + eject driver safely
	parked.lock_for_hydraulic_strip(peer_id)

	# Snap car centered onto lift rails
	var bay_center: Vector3 = global_position if is_inside_tree() else position
	_strip_car_base_pos = Vector3(bay_center.x, parked.global_position.y if parked.is_inside_tree() else bay_center.y, bay_center.z)
	_strip_car_base_yaw = global_rotation.y if is_inside_tree() else rotation.y
	if parked.is_inside_tree():
		parked.global_position = _strip_car_base_pos
		parked.rotation.y = _strip_car_base_yaw

	# Guardrail #3: Auto-unload any 3/3 trunk loot onto the bay pad so zero cargo is ever lost!
	var unloaded_items: Array[WorldItem3D] = _unload_car_trunk_onto_bay_pad(parked, peer_id)

	_animate_lift_to_height(LIFT_RAISED_HEIGHT_M, true)
	_refresh_part_sockets()
	_update_status_led_color()

	ModelLoaderHelper.play_sfx_3d(self, "impact_wrench", bay_center + Vector3(0.0, 0.8, 0.0), -1.5, 0.04, true)
	if player != null and player.has_method("notify_message"):
		var trunk_note: String = (" (Đã dỡ %d món trong cốp ra bệ)" % unloaded_items.size()) if not unloaded_items.is_empty() else ""
		player.call("notify_message", "Đã nâng Cầu Thủy Lực 1.3m%s — Nhấn [E] tháo 4 cụm phụ tùng ($1,010)!" % trunk_note)

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_lift_strip_state.rpc(parked.get_path(), bay_state, stripped_mask, LIFT_RAISED_HEIGHT_M)
	car_lift_strip_started.emit(parked, unloaded_items.size(), peer_id)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_begin_lift_strip(requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
	begin_lift_strip_mode(pid, ply)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_lift_strip_state(car_path: NodePath, new_state: int, new_mask: int, target_h: float) -> void:
	bay_state = new_state
	stripped_mask = new_mask
	if not car_path.is_empty():
		var c_node: Node = get_node_or_null(car_path)
		if c_node is StealableCar3D:
			active_strip_car = c_node as StealableCar3D
			active_strip_car.is_being_stripped = (bay_state == BayState.LIFT_STRIPPING)
			active_strip_car.is_on_hydraulic_lift = (bay_state == BayState.LIFT_STRIPPING)
			var bay_center: Vector3 = global_position if is_inside_tree() else position
			_strip_car_base_pos = Vector3(bay_center.x, active_strip_car.global_position.y, bay_center.z)
			_strip_car_base_yaw = global_rotation.y if is_inside_tree() else rotation.y
	_animate_lift_to_height(target_h, true)
	_refresh_part_sockets()
	_sync_stripped_wheels_visual()
	_update_status_led_color()


func strip_part(part_key_or_index: Variant, peer_id: int = 1, player: Node = null) -> WorldItem3D:
	if bay_state != BayState.LIFT_STRIPPING:
		return null
	var spec: Dictionary = _resolve_part_spec(part_key_or_index)
	if spec.is_empty():
		return null
	var bit: int = int(spec.get("bit", 0))
	var p_key: String = str(spec.get("key", ""))
	if bit == 0 or (stripped_mask & bit) != 0:
		return null

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_strip_part.rpc_id(1, p_key, peer_id)
		return null

	# Host-authoritative atomic bitmask lock BEFORE spawning WorldItem3D -> 0% duplicate parts!
	if (stripped_mask & bit) != 0:
		return null
	stripped_mask |= bit
	_refresh_part_sockets()
	_sync_stripped_wheels_visual()

	var item_id_str: String = str(spec.get("item_id", "car_turbo_kit"))
	var drop_local: Vector3 = spec.get("drop_offset", Vector3(2.1, 0.45, 0.0)) as Vector3
	var drop_world: Vector3 = to_global(drop_local) if is_inside_tree() else (position + drop_local)
	var socket_local: Vector3 = spec.get("socket_offset", Vector3(0.0, 1.4, 0.0)) as Vector3
	var socket_world: Vector3 = to_global(socket_local) if is_inside_tree() else (position + socket_local)

	_spawn_seq_counter += 1
	var node_name: String = "StrippedCarPart_%s_%d_%d" % [p_key, peer_id, _spawn_seq_counter]
	var slot_payload: Dictionary = {
		"item_id": item_id_str,
		"base_value": int(spec.get("base_value", -1)),
		"is_stolen_loot": true,
		"brought_before_heist": false,
		"prior_night_extracted": false,
		"condition_pct": 100.0,
		"count": 1,
	}
	var wi: WorldItem3D = _spawn_bay_world_item_local(node_name, slot_payload, drop_world)
	ModelLoaderHelper.play_sfx_3d(self, "impact_wrench", socket_world, 0.0, 0.05, true)
	ModelLoaderHelper.emit_world_noise(self, socket_world, 12.5, "impact_wrench", peer_id)
	_spawn_wrench_sparks_burst(socket_world)

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_client_spawn_stripped_part.rpc(node_name, slot_payload, drop_world, socket_world, stripped_mask)

	if player != null and player.has_method("notify_message"):
		player.call(
			"notify_message",
			"Đã tháo %s ($%d) — Còn %d/4 cụm phụ tùng!" % [
				str(spec.get("label_vi", item_id_str)),
				int(spec.get("base_value", 0)),
				get_remaining_parts_count(),
			]
		)

	car_part_stripped.emit(p_key, item_id_str, wi, stripped_mask, peer_id)

	if (stripped_mask & ALL_PARTS_MASK) == ALL_PARTS_MASK:
		_complete_full_car_strip(peer_id, player)

	return wi


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_strip_part(part_key: String, requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
	strip_part(part_key, pid, ply)


@rpc("authority", "call_remote", "reliable")
func _rpc_client_spawn_stripped_part(
	node_name: String,
	slot_payload: Dictionary,
	drop_world: Vector3,
	socket_world: Vector3,
	new_mask: int
) -> void:
	stripped_mask = new_mask
	_refresh_part_sockets()
	_sync_stripped_wheels_visual()
	_spawn_bay_world_item_local(node_name, slot_payload, drop_world)
	ModelLoaderHelper.play_sfx_3d(self, "impact_wrench", socket_world, -0.5, 0.05, false)
	_spawn_wrench_sparks_burst(socket_world)


func get_remaining_parts_count() -> int:
	var rem: int = 0
	for spec: Dictionary in PART_SPECS:
		var bit: int = int(spec.get("bit", 0))
		if (stripped_mask & bit) == 0:
			rem += 1
	return rem


func is_part_stripped(part_key: String) -> bool:
	var spec: Dictionary = _resolve_part_spec(part_key)
	if spec.is_empty():
		return false
	return (stripped_mask & int(spec.get("bit", 0))) != 0


func _complete_full_car_strip(peer_id: int, player: Node = null) -> void:
	var stripped_cid: String = active_strip_car.car_id if (active_strip_car != null and is_instance_valid(active_strip_car)) else "stealable_sedan"
	var total_parts_val: int = 0
	for spec: Dictionary in PART_SPECS:
		total_parts_val += int(spec.get("base_value", 0))

	ModelLoaderHelper.record_heist_stat(self, "cars_stripped", 1.0)

	if active_strip_car != null and is_instance_valid(active_strip_car):
		active_strip_car.is_sold = true
		active_strip_car.despawn_sold_everywhere()
	active_strip_car = null

	if player != null and player.has_method("notify_message"):
		player.call("notify_message", "Đã rã hoàn tất 4/4 phụ tùng xe (+$%d tổng giá trị linh kiện)!" % total_parts_val)

	_reset_lift_to_empty()
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_lift_strip_state.rpc(NodePath(""), BayState.EMPTY, 0, 0.0)
	car_fully_stripped.emit(stripped_cid, total_parts_val, peer_id)


func _reset_lift_to_empty() -> void:
	bay_state = BayState.EMPTY
	stripped_mask = 0
	active_strip_car = null
	_animate_lift_to_height(0.0, true)
	_refresh_part_sockets()
	_update_status_led_color()


func _unload_car_trunk_onto_bay_pad(car: StealableCar3D, peer_id: int) -> Array[WorldItem3D]:
	var out: Array[WorldItem3D] = []
	if car == null or not is_instance_valid(car) or not car.has_method("clear_trunk_loot"):
		return out
	var taken: Array = car.call("clear_trunk_loot", peer_id) as Array
	if taken.is_empty():
		return out
	for idx: int in range(taken.size()):
		if not (taken[idx] is Dictionary):
			continue
		var entry: Dictionary = (taken[idx] as Dictionary).duplicate(true)
		_spawn_seq_counter += 1
		var node_name: String = "LiftTrunkUnloaded_%d_%d" % [peer_id, _spawn_seq_counter]
		var pad_local := Vector3(-0.65 + float(idx) * 0.65, 0.44, 3.25)
		var pad_world: Vector3 = to_global(pad_local) if is_inside_tree() else (position + pad_local)
		var wi: WorldItem3D = _spawn_bay_world_item_local(node_name, entry, pad_world)
		if wi != null:
			out.append(wi)
		if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
			_rpc_client_spawn_trunk_unload.rpc(node_name, entry, pad_world)
	return out


@rpc("authority", "call_remote", "reliable")
func _rpc_client_spawn_trunk_unload(node_name: String, entry: Dictionary, pad_world: Vector3) -> void:
	_spawn_bay_world_item_local(node_name, entry, pad_world)


func _spawn_bay_world_item_local(node_name: String, slot_dict: Dictionary, drop_world: Vector3) -> WorldItem3D:
	var target_parent: Node = get_parent() if get_parent() != null else self
	var existing: Node = target_parent.get_node_or_null(node_name)
	if existing is WorldItem3D:
		return existing as WorldItem3D
	var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var wi: WorldItem3D = null
	if item_ps != null:
		wi = item_ps.instantiate() as WorldItem3D
	else:
		wi = WorldItem3D.new()
	wi.name = node_name
	target_parent.add_child(wi)
	if wi.is_inside_tree():
		wi.global_position = drop_world
	else:
		wi.position = drop_world
	wi.configure_from_slot_dict(slot_dict)
	return wi


func _spawn_wrench_sparks_burst(world_pos: Vector3) -> void:
	if not is_inside_tree() or get_parent() == null:
		return
	var burst_root := Node3D.new()
	burst_root.name = "WrenchSparkBurst_%d" % Time.get_ticks_msec()
	get_parent().add_child(burst_root)
	burst_root.global_position = world_pos
	var spark_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(1.0, 0.78, 0.28), 0.15, 0.22, Color(1.0, 0.56, 0.12)
	)
	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.032, 0.032, 0.095)
	var tw: Tween = burst_root.create_tween()
	tw.set_parallel(true)
	for i: int in range(5):
		var sp := MeshInstance3D.new()
		sp.mesh = spark_mesh
		sp.material_override = spark_mat
		var ang: float = (TAU / 5.0) * float(i)
		var dir := Vector3(cos(ang) * 0.42, 0.24 + float(i % 2) * 0.14, sin(ang) * 0.42)
		sp.look_at_from_position(Vector3.ZERO, dir, Vector3.UP)
		burst_root.add_child(sp)
		tw.tween_property(sp, "position", dir, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(sp, "scale", Vector3.ONE * 0.05, 0.20)
	tw.chain().tween_callback(burst_root.queue_free)


func _animate_lift_to_height(target_h: float, animate: bool) -> void:
	if _lift_tween != null and _lift_tween.is_valid():
		_lift_tween.kill()
	if not animate or not is_inside_tree():
		_set_lift_height_immediate(target_h)
		return
	_lift_tween = create_tween()
	_lift_tween.tween_method(_set_lift_height_immediate, current_lift_height, target_h, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _compute_car_deck_offset_y() -> float:
	var deck_lift: float = CAR_RUNWAY_DECK_CLEARANCE_M * clampf(current_lift_height / 0.25, 0.0, 1.0)
	return current_lift_height + deck_lift


func _sync_stripped_wheels_visual() -> void:
	if active_strip_car != null and is_instance_valid(active_strip_car) and active_strip_car.has_method("set_wheels_stripped_visual"):
		active_strip_car.call("set_wheels_stripped_visual", (stripped_mask & WHEELS_PART_BIT) != 0)


func _set_lift_height_immediate(h: float) -> void:
	current_lift_height = clampf(h, 0.0, LIFT_RAISED_HEIGHT_M + 0.05)
	if _lift_platform_node != null and is_instance_valid(_lift_platform_node):
		var p_pos: Vector3 = _lift_platform_node.position
		p_pos.y = current_lift_height
		_lift_platform_node.position = p_pos
	if _fallback_platform_node != null and is_instance_valid(_fallback_platform_node):
		var f_pos: Vector3 = _fallback_platform_node.position
		f_pos.y = current_lift_height
		_fallback_platform_node.position = f_pos
	var runway_active: bool = (current_lift_height > 0.12)
	for r_cs: CollisionShape3D in [_runway_col_l, _runway_col_r]:
		if r_cs != null and is_instance_valid(r_cs):
			r_cs.disabled = not runway_active
			r_cs.position.y = current_lift_height + 0.06
	if bay_state == BayState.LIFT_STRIPPING and active_strip_car != null and is_instance_valid(active_strip_car) and active_strip_car.is_inside_tree():
		active_strip_car.global_position = _strip_car_base_pos + Vector3(0.0, _compute_car_deck_offset_y(), 0.0)


func _resolve_part_spec(part_key_or_index: Variant) -> Dictionary:
	if part_key_or_index is int:
		var idx: int = int(part_key_or_index)
		if idx >= 0 and idx < PART_SPECS.size():
			return PART_SPECS[idx]
		return {}
	var key_str: String = str(part_key_or_index).strip_edges().to_lower()
	for spec: Dictionary in PART_SPECS:
		if str(spec.get("key", "")) == key_str or str(spec.get("item_id", "")) == key_str:
			return spec
	return {}


func _get_next_unstripped_spec() -> Dictionary:
	for spec: Dictionary in PART_SPECS:
		if (stripped_mask & int(spec.get("bit", 0))) == 0:
			return spec
	return {}


func _is_point_inside_zone(world_pos: Vector3) -> bool:
	var local_pos: Vector3 = to_local(world_pos) if is_inside_tree() else (world_pos - position)
	var half: Vector3 = zone_extents * 0.5 + Vector3(0.35, 0.6, 0.35)
	return (
		absf(local_pos.x) <= half.x
		and absf(local_pos.y) <= half.y + 1.4
		and absf(local_pos.z) <= half.z
	)


func _refresh_part_sockets() -> void:
	var stripping_now: bool = (bay_state == BayState.LIFT_STRIPPING)
	for sock: StaticBody3D in _part_sockets:
		if sock is LiftPartSocketBody3D and is_instance_valid(sock):
			var ls: LiftPartSocketBody3D = sock as LiftPartSocketBody3D
			var active_now: bool = stripping_now and ((stripped_mask & ls.part_bit) == 0)
			ls.set_socket_active(active_now)


func _update_status_led_color() -> void:
	if _status_light == null or not is_instance_valid(_status_light):
		return
	match bay_state:
		BayState.LIFT_STRIPPING:
			_status_light.light_color = Color(1.0, 0.62, 0.18)
			_status_light.light_energy = 0.72
		BayState.CAR_PARKED:
			_status_light.light_color = Color(0.24, 0.96, 0.58)
			_status_light.light_energy = 0.64
		_:
			_status_light.light_color = Color(0.24, 0.84, 0.96)
			_status_light.light_energy = 0.44


func _ensure_nodes() -> void:
	# 1. Control Pillar interactable collider on left column so player can easily aim [E]/[F] at the lift console
	var col_left: CollisionShape3D = get_node_or_null("ConsoleColumnCollisionL") as CollisionShape3D
	if col_left == null:
		col_left = CollisionShape3D.new()
		col_left.name = "ConsoleColumnCollisionL"
		add_child(col_left)
	var b_col_l := BoxShape3D.new()
	b_col_l.size = Vector3(0.42, 2.55, 0.52)
	col_left.shape = b_col_l
	col_left.position = Vector3(-1.68, 1.275, -0.15)

	var col_right: CollisionShape3D = get_node_or_null("ConsoleColumnCollisionR") as CollisionShape3D
	if col_right == null:
		col_right = CollisionShape3D.new()
		col_right.name = "ConsoleColumnCollisionR"
		add_child(col_right)
	var b_col_r := BoxShape3D.new()
	b_col_r.size = Vector3(0.42, 2.55, 0.52)
	col_right.shape = b_col_r
	col_right.position = Vector3(1.68, 1.275, -0.15)

	# Solid runway platform colliders enabled whenever LiftPlatform is raised (> 0.12m) so players never phase through steel beams!
	_runway_col_l = get_node_or_null("LiftRunwayCollisionL") as CollisionShape3D
	if _runway_col_l == null:
		_runway_col_l = CollisionShape3D.new()
		_runway_col_l.name = "LiftRunwayCollisionL"
		var rbox_l := BoxShape3D.new()
		rbox_l.size = Vector3(0.54, 0.10, 4.42)
		_runway_col_l.shape = rbox_l
		_runway_col_l.position = Vector3(-0.88, 0.06, 0.0)
		_runway_col_l.disabled = true
		add_child(_runway_col_l)

	_runway_col_r = get_node_or_null("LiftRunwayCollisionR") as CollisionShape3D
	if _runway_col_r == null:
		_runway_col_r = CollisionShape3D.new()
		_runway_col_r.name = "LiftRunwayCollisionR"
		var rbox_r := BoxShape3D.new()
		rbox_r.size = Vector3(0.54, 0.10, 4.42)
		_runway_col_r.shape = rbox_r
		_runway_col_r.position = Vector3(0.88, 0.06, 0.0)
		_runway_col_r.disabled = true
		add_child(_runway_col_r)

	# 2. Bay vehicle detection Area3D
	_bay_detect_area = get_node_or_null("BayDetectArea") as Area3D
	if _bay_detect_area == null:
		_bay_detect_area = Area3D.new()
		_bay_detect_area.name = "BayDetectArea"
		_bay_detect_area.collision_layer = LAYER_ZONE_TRIGGER
		_bay_detect_area.collision_mask = LAYER_VEHICLE_BODY
		_bay_detect_area.monitoring = true
		_bay_detect_area.monitorable = true
		add_child(_bay_detect_area)
		var area_cs := CollisionShape3D.new()
		area_cs.name = "CollisionShape3D"
		var area_box := BoxShape3D.new()
		area_box.size = zone_extents
		area_cs.shape = area_box
		area_cs.position = Vector3(0.0, zone_extents.y * 0.5, 0.0)
		_bay_detect_area.add_child(area_cs)

	# 3. Visual Root (GLB + fallback twin-post hydraulic frame)
	_visual_root = get_node_or_null("VisualRoot") as Node3D
	if _visual_root == null:
		_visual_root = Node3D.new()
		_visual_root.name = "VisualRoot"
		add_child(_visual_root)

	if _visual_root.get_child_count() == 0:
		var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null(["res://assets/models/props/hydraulic_car_lift.glb"])
		if glb_inst != null:
			glb_inst.name = "HydraulicCarLiftGLB"
			_visual_root.add_child(glb_inst)
			_lift_platform_node = glb_inst.find_child("LiftPlatform", true, false) as Node3D
		else:
			_build_procedural_hydraulic_lift(_visual_root)

		# Frame-0 distance_fade_enabled OmniLight3D before add_child!
		_status_light = OmniLight3D.new()
		_status_light.name = "LiftBayStatusLight"
		_status_light.position = Vector3(-1.55, 2.25, -0.15)
		_status_light.light_color = Color(0.24, 0.84, 0.96)
		_status_light.light_energy = 0.44
		_status_light.light_specular = 0.14
		_status_light.omni_range = 4.6
		_status_light.shadow_enabled = false
		_status_light.distance_fade_enabled = true
		_status_light.distance_fade_begin = 20.0
		_status_light.distance_fade_length = 6.0
		_visual_root.add_child(_status_light)

	# 4. Build 4 Host-locked Part Strip Sockets
	if _part_sockets.is_empty():
		var sockets_root: Node3D = get_node_or_null("PartSocketsRoot") as Node3D
		if sockets_root == null:
			sockets_root = Node3D.new()
			sockets_root.name = "PartSocketsRoot"
			add_child(sockets_root)
		for spec: Dictionary in PART_SPECS:
			var p_key: String = str(spec.get("key", "engine"))
			var sock := LiftPartSocketBody3D.new()
			sock.name = "PartSocket_%s" % p_key
			sock.lift_owner = self
			sock.part_key = p_key
			sock.part_bit = int(spec.get("bit", 1))
			sock.part_label_vi = str(spec.get("label_vi", p_key))
			sock.part_value = int(spec.get("base_value", 180))
			sock.is_heavy_part = bool(spec.get("is_heavy", false))
			sock.position = spec.get("socket_offset", Vector3.ZERO) as Vector3

			var scs := CollisionShape3D.new()
			scs.name = "CollisionShape3D"
			var sbox := BoxShape3D.new()
			sbox.size = Vector3(0.76, 0.62, 0.76)
			scs.shape = sbox
			sock.add_child(scs)

			var beacon := MeshInstance3D.new()
			beacon.name = "SocketBeacon"
			var bm := BoxMesh.new()
			bm.size = Vector3(0.24, 0.24, 0.24)
			beacon.mesh = bm
			var mcol: Color = spec.get("marker_color", Color(0.95, 0.68, 0.20)) as Color
			beacon.material_override = ModelLoaderHelper.make_flat_material(mcol, 0.25, 0.28, mcol * 0.65)
			sock.add_child(beacon)

			sockets_root.add_child(sock)
			sock.set_socket_active(false)
			_part_sockets.append(sock)


func _build_procedural_hydraulic_lift(parent_node: Node3D) -> void:
	var steel_dark: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.15, 0.17, 0.21), 0.68, 0.42)
	var post_yellow: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.84, 0.58, 0.14), 0.42, 0.44)
	var cyan_led: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.24, 0.88, 0.96), 0.18, 0.28, Color(0.10, 0.52, 0.62)
	)

	var deck := MeshInstance3D.new()
	deck.name = "LiftBaseFrame"
	var dbm := BoxMesh.new()
	dbm.size = Vector3(3.52, 0.035, 5.80)
	deck.mesh = dbm
	deck.position = Vector3(0.0, 0.0175, 0.0)
	deck.material_override = steel_dark
	parent_node.add_child(deck)

	for sx: float in [-1.68, 1.68]:
		var post := MeshInstance3D.new()
		post.name = "ColumnLeft" if sx < 0.0 else "ColumnRight"
		var pbm := BoxMesh.new()
		pbm.size = Vector3(0.32, 2.58, 0.36)
		post.mesh = pbm
		post.position = Vector3(sx, 1.29, -0.15)
		post.material_override = post_yellow
		parent_node.add_child(post)

	var console_panel := MeshInstance3D.new()
	console_panel.name = "HydraulicControlBox"
	var cbm := BoxMesh.new()
	cbm.size = Vector3(0.18, 0.48, 0.30)
	console_panel.mesh = cbm
	console_panel.position = Vector3(-1.86, 1.28, -0.15)
	console_panel.material_override = cyan_led
	parent_node.add_child(console_panel)

	_fallback_platform_node = Node3D.new()
	_fallback_platform_node.name = "LiftPlatform"
	parent_node.add_child(_fallback_platform_node)
	for rx: float in [-0.88, 0.88]:
		var rail := MeshInstance3D.new()
		rail.name = "LiftRunway_%s" % ("L" if rx < 0.0 else "R")
		var rbm := BoxMesh.new()
		rbm.size = Vector3(0.52, 0.08, 4.45)
		rail.mesh = rbm
		rail.position = Vector3(rx, 0.06, 0.0)
		rail.material_override = steel_dark
		_fallback_platform_node.add_child(rail)
