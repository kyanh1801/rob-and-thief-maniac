class_name TeamVan3D
extends StaticBody3D

## Team getaway & cargo van with Rear Cargo Area3D tracking pre-heist vs night stolen items,
## wipe protection (on_team_wipe deletes ONLY stolen night loot where not brought_before_heist),
## interactive Early Retreat Special Button, Co-op RPC sync, and SFX.

signal early_retreat_pressed(peer_id: int)
signal team_wipe_cargo_processed(deleted_stolen_count: int, preserved_count: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6
const LAYER_ZONE_TRIGGER: int = 1 << 7

@export var cargo_extents: Vector3 = Vector3(2.4, 2.0, 3.6)
@export var is_in_hideout: bool = false

var _tracked_cargo_items: Array[WorldItem3D] = []
var _van_cargo_spawn_seq: int = 0
var _susp_heave: float = 0.0
var _susp_heave_vel: float = 0.0
var _susp_pitch: float = 0.0
var _susp_pitch_vel: float = 0.0
var _susp_roll: float = 0.0
var _susp_roll_vel: float = 0.0
var _idle_phase: float = 0.0

@onready var cargo_area: Area3D = get_node_or_null("CargoArea") as Area3D
@onready var retreat_button_body: StaticBody3D = get_node_or_null("EarlyRetreatButton") as StaticBody3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


func _ready() -> void:
	add_to_group("team_van")
	collision_layer = LAYER_VEHICLE_BODY
	collision_mask = LAYER_WORLD_WALL | LAYER_CARRYABLE_HEAVY | LAYER_LOOT_LIGHT
	_ensure_nodes()
	if cargo_area != null:
		if not cargo_area.body_entered.is_connected(_on_cargo_body_entered):
			cargo_area.body_entered.connect(_on_cargo_body_entered)
		if not cargo_area.body_exited.is_connected(_on_cargo_body_exited):
			cargo_area.body_exited.connect(_on_cargo_body_exited)
	_connect_session_signals()


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001 or visual_root == null:
		return
	_susp_heave_vel += ((-_susp_heave) * 96.0 - _susp_heave_vel * 13.5) * dt
	_susp_heave = clampf(_susp_heave + _susp_heave_vel * dt, -0.09, 0.05)

	_susp_pitch_vel += ((-_susp_pitch) * 88.0 - _susp_pitch_vel * 12.8) * dt
	_susp_pitch = clampf(_susp_pitch + _susp_pitch_vel * dt, -deg_to_rad(3.5), deg_to_rad(4.5))

	_susp_roll_vel += ((-_susp_roll) * 88.0 - _susp_roll_vel * 12.8) * dt
	_susp_roll = clampf(_susp_roll + _susp_roll_vel * dt, -deg_to_rad(3.5), deg_to_rad(3.5))

	var idle_y: float = 0.0
	var idle_roll: float = 0.0
	if not is_in_hideout:
		_idle_phase = fmod(_idle_phase + dt * 34.0, TAU)
		idle_y = sin(_idle_phase) * 0.0018
		idle_roll = cos(_idle_phase * 0.5) * deg_to_rad(0.08)

	visual_root.position.y = _susp_heave + idle_y
	visual_root.rotation = Vector3(_susp_pitch, 0.0, _susp_roll + idle_roll)


func trigger_cargo_load_jolt(item_mass: float = 12.0, lateral_x: float = 0.0) -> void:
	var weight_t: float = clampf(item_mass / 36.0, 0.08, 1.35)
	_susp_heave_vel -= 0.16 + 0.42 * weight_t
	_susp_pitch_vel += 0.20 + 0.52 * weight_t
	_susp_roll_vel -= clampf(lateral_x, -1.0, 1.0) * 0.28 * weight_t


func get_suspension_state() -> Dictionary:
	return {
		"pitch_rad": _susp_pitch,
		"roll_rad": _susp_roll,
		"heave_m": _susp_heave,
	}


func get_interaction_prompt(player: Node = null) -> String:
	var extra_f: String = ""
	if player != null and player.has_method("get_duffle_count") and int(player.call("get_duffle_count")) > 0:
		extra_f = "  |  [F] Xả Túi Duffle (%d món)" % int(player.call("get_duffle_count"))
	elif _has_nearby_loaded_car_trunk(6.5):
		extra_f = "  |  [F] Chuyển đồ cốp xe hơi sang Xe Tải"
	if is_in_hideout:
		return "Xe Tải Đội (Chất sẵn vũ khí / Medkit vào thùng sau trước khi đi trộm)" + extra_f
	return "[E] Bấm Nút Đặc Biệt: Rút lui sớm về Căn cứ ngay lập tức!" + extra_f


func interact(player: Node = null) -> bool:
	return press_early_retreat(player)


func use_utility(player: Node = null) -> bool:
	var did_any: bool = false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if player != null and player.has_method("get_duffle_count") and int(player.call("get_duffle_count")) > 0:
		if player.has_method("dump_duffle_items"):
			var dumped: Array = player.call("dump_duffle_items", self) as Array
			if not dumped.is_empty():
				did_any = true
	var unloaded_cnt: int = unload_nearby_car_trunks(6.5, peer_id)
	if unloaded_cnt > 0:
		did_any = true
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Đã chuyển %d món đồ từ cốp xe hơi sang thùng Xe Tải Đội!" % unloaded_cnt)
	return did_any


func press_early_retreat_button(player: Node = null) -> bool:
	return press_early_retreat(player)


func trigger_early_retreat() -> bool:
	return press_early_retreat(null)


func interact_retreat_button(player: Node = null) -> bool:
	return press_early_retreat(player)


func press_early_retreat(player: Node = null) -> bool:
	if is_in_hideout:
		return false
	if player != null and "state" in player:
		if int(player.get("state")) == 4:
			return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_early_retreat.rpc_id(1, peer_id)
		return true

	# Auto-transfer any nearby (<= 6.5m) StealableCar3D trunk loot into the getaway van before retreating!
	unload_nearby_car_trunks(6.5, peer_id)

	ModelLoaderHelper.play_sfx_3d(self, "ui_click", global_position, 0.0, 0.04, true)
	ModelLoaderHelper.play_sfx_3d(self, "car_engine", global_position, -1.5, 0.05, true)
	early_retreat_pressed.emit(peer_id)
	ModelLoaderHelper.trigger_early_retreat(self)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_early_retreat(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, sender if sender > 0 else requester_peer_id)
		press_early_retreat(ply)


func register_cargo_item(item: WorldItem3D) -> void:
	if item != null and not _tracked_cargo_items.has(item):
		_tracked_cargo_items.append(item)


func mark_current_cargo_as_pre_heist() -> int:
	var items: Array[WorldItem3D] = get_cargo_items()
	var count: int = 0
	for item in items:
		if item != null and is_instance_valid(item):
			item.brought_before_heist = true
			count += 1
	return count


func get_cargo_items() -> Array[WorldItem3D]:
	var found: Array[WorldItem3D] = []

	for t_item in _tracked_cargo_items:
		if t_item != null and is_instance_valid(t_item) and not t_item.is_sold_or_consumed:
			if not found.has(t_item):
				found.append(t_item)

	if cargo_area != null and cargo_area.monitoring:
		for body in cargo_area.get_overlapping_bodies():
			if body is WorldItem3D:
				var wi: WorldItem3D = body as WorldItem3D
				if not wi.is_sold_or_consumed and not found.has(wi):
					found.append(wi)

	if is_inside_tree() and get_tree() != null:
		for node in get_tree().get_nodes_in_group("world_item"):
			if node is WorldItem3D:
				var wi2: WorldItem3D = node as WorldItem3D
				if not wi2.is_sold_or_consumed and not found.has(wi2) and _is_point_inside_cargo(wi2.global_position):
					found.append(wi2)

	return found


func on_team_wipe() -> Dictionary:
	var cargo_items: Array[WorldItem3D] = get_cargo_items()
	var deleted_stolen_count: int = 0
	var preserved_count: int = 0

	for item in cargo_items:
		if item == null or not is_instance_valid(item) or item.is_sold_or_consumed:
			continue

		if item.is_stolen_loot and not item.brought_before_heist:
			_tracked_cargo_items.erase(item)
			item.consume_and_despawn_authoritative(1, false)
			deleted_stolen_count += 1
		else:
			preserved_count += 1

	team_wipe_cargo_processed.emit(deleted_stolen_count, preserved_count)
	return {
		"deleted_stolen_count": deleted_stolen_count,
		"preserved_count": preserved_count,
	}


func export_cargo_manifest(mark_brought_before_heist: bool = false) -> Array[Dictionary]:
	var manifest: Array[Dictionary] = []
	for item in get_cargo_items():
		if item == null or not is_instance_valid(item) or item.is_sold_or_consumed:
			continue
		if mark_brought_before_heist:
			item.brought_before_heist = true
		manifest.append(item.to_slot_dict())
	return manifest


func spawn_cargo_from_manifest(manifest: Array, sync_to_clients: bool = false) -> Array[WorldItem3D]:
	var spawned: Array[WorldItem3D] = []
	var item_scene: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	if item_scene == null:
		return spawned
	var parent_target: Node = get_parent() if get_parent() != null else self
	var base_pos: Vector3 = cargo_area.global_position if cargo_area != null else (global_position + Vector3(0.0, 1.0, 0.0))

	var idx: int = 0
	for entry in manifest:
		if not (entry is Dictionary):
			continue
		var wi: WorldItem3D = item_scene.instantiate() as WorldItem3D
		if wi == null:
			continue
		_van_cargo_spawn_seq += 1
		wi.name = "VanCargoItem_%d" % _van_cargo_spawn_seq
		parent_target.add_child(wi)
		var col: int = idx % 3
		var row: int = idx / 3
		var wpos: Vector3 = base_pos + Vector3(float(col - 1) * 0.45, 0.1 + float(row) * 0.25, float(row % 2) * 0.45 - 0.2)
		wi.global_position = wpos
		wi.configure_from_slot_dict(entry as Dictionary)
		register_cargo_item(wi)
		spawned.append(wi)
		trigger_cargo_load_jolt(wi.mass, float(col - 1) * 0.45)
		if sync_to_clients and ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
			_rpc_client_spawn_van_cargo_item.rpc(wi.name, entry as Dictionary, wpos)
		idx += 1
	return spawned


@rpc("authority", "call_remote", "reliable")
func _rpc_client_spawn_van_cargo_item(node_name: String, entry_dict: Dictionary, world_pos: Vector3) -> void:
	var parent_target: Node = get_parent() if get_parent() != null else self
	if parent_target == null or parent_target.get_node_or_null(node_name) != null:
		return
	var item_scene: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	if item_scene == null:
		return
	var wi: WorldItem3D = item_scene.instantiate() as WorldItem3D
	if wi == null:
		return
	wi.name = node_name
	parent_target.add_child(wi)
	wi.global_position = world_pos
	wi.configure_from_slot_dict(entry_dict)
	register_cargo_item(wi)


func _is_point_inside_cargo(world_pos: Vector3) -> bool:
	var center_node: Node3D = cargo_area if cargo_area != null else self
	var local_pos: Vector3 = center_node.to_local(world_pos)
	var half: Vector3 = cargo_extents * 0.5 + Vector3(0.3, 0.4, 0.3)
	return (
		absf(local_pos.x) <= half.x
		and absf(local_pos.y) <= half.y
		and absf(local_pos.z) <= half.z
	)


func _on_cargo_body_entered(body: Node3D) -> void:
	if body is WorldItem3D:
		var wi: WorldItem3D = body as WorldItem3D
		if ModelLoaderHelper.is_host_authority(self) and ModelLoaderHelper.is_duffle_bag_item(wi.item_id):
			if wi.has_method("has_duffle_payload") and bool(wi.call("has_duffle_payload")):
				unpack_duffle_world_item_into_cargo(wi)
		if not _tracked_cargo_items.has(wi):
			_tracked_cargo_items.append(wi)
			var lat_x: float = to_local(wi.global_position).x if (is_inside_tree() and wi.is_inside_tree()) else 0.0
			trigger_cargo_load_jolt(wi.mass, lat_x)


func unpack_duffle_world_item_into_cargo(bag_wi: WorldItem3D) -> Array[WorldItem3D]:
	var spawned: Array[WorldItem3D] = []
	if bag_wi == null or not is_instance_valid(bag_wi):
		return spawned
	if not bag_wi.has_method("has_duffle_payload") or not bool(bag_wi.call("has_duffle_payload")):
		return spawned
	var payload: Array = bag_wi.call("get_duffle_payload") as Array
	if payload.is_empty():
		return spawned
	# Unpack all packed stolen items into van cargo while keeping the empty shop bag intact inside the van!
	bag_wi.call("set_duffle_payload", [])
	bag_wi.brought_before_heist = true
	bag_wi.is_stolen_loot = false
	spawned = spawn_cargo_from_manifest(payload, true)
	ModelLoaderHelper.play_sfx_3d(self, "duffle_zip", global_position, 0.0, 0.05, true)
	return spawned


func _has_nearby_loaded_car_trunk(max_dist: float = 6.5) -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	for c_node: Node in get_tree().get_nodes_in_group("stealable_car"):
		if c_node is Node3D and is_instance_valid(c_node) and (c_node as Node3D).is_inside_tree():
			if global_position.distance_to((c_node as Node3D).global_position) <= max_dist:
				if c_node.has_method("get_trunk_loot_count") and int(c_node.call("get_trunk_loot_count")) > 0:
					return true
	return false


func unload_car_trunk(car: Node, peer_id: int = 1) -> Array[WorldItem3D]:
	var spawned: Array[WorldItem3D] = []
	if car == null or not is_instance_valid(car) or not car.has_method("clear_trunk_loot"):
		return spawned
	if car is Node3D and is_inside_tree() and (car as Node3D).is_inside_tree():
		if global_position.distance_to((car as Node3D).global_position) > 6.55:
			return spawned
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_unload_car_trunk.rpc_id(1, car.get_path(), peer_id)
		return spawned
	var taken: Array = car.call("clear_trunk_loot", peer_id) as Array
	if taken.is_empty():
		return spawned
	spawned = spawn_cargo_from_manifest(taken, true)
	ModelLoaderHelper.play_sfx_3d(self, "item_pickup", global_position, 0.0, 0.05, true)
	return spawned


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_unload_car_trunk(car_path: NodePath, requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var car_node: Node = get_node_or_null(car_path)
	if car_node != null:
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		unload_car_trunk(car_node, sender if sender > 0 else requester_peer_id)


func unload_nearby_car_trunks(max_dist: float = 6.5, peer_id: int = 1) -> int:
	if not is_inside_tree() or get_tree() == null:
		return 0
	var total_unloaded: int = 0
	for c_node: Node in get_tree().get_nodes_in_group("stealable_car"):
		if c_node is Node3D and is_instance_valid(c_node) and (c_node as Node3D).is_inside_tree():
			if global_position.distance_to((c_node as Node3D).global_position) <= max_dist:
				if c_node.has_method("get_trunk_loot_count") and int(c_node.call("get_trunk_loot_count")) > 0:
					var sp: Array[WorldItem3D] = unload_car_trunk(c_node, peer_id)
					total_unloaded += sp.size()
	return total_unloaded


func _on_cargo_body_exited(body: Node3D) -> void:
	if body is WorldItem3D:
		_tracked_cargo_items.erase(body as WorldItem3D)


func _connect_session_signals() -> void:
	var session: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if session == null:
		return
	if session.has_signal("team_wiped"):
		var cb := Callable(self, "_on_session_team_wiped")
		if not session.is_connected("team_wiped", cb):
			session.connect("team_wiped", cb)


func _on_session_team_wiped() -> void:
	on_team_wipe()


func _ensure_nodes() -> void:
	if get_node_or_null("FloorCollision") == null:
		var floor_cs := CollisionShape3D.new()
		floor_cs.name = "FloorCollision"
		var fbox := BoxShape3D.new()
		fbox.size = Vector3(2.4, 0.45, 5.2)
		floor_cs.shape = fbox
		floor_cs.position = Vector3(0.0, 0.45, 0.0)
		add_child(floor_cs)

	if get_node_or_null("CabCollision") == null:
		var cab_cs := CollisionShape3D.new()
		cab_cs.name = "CabCollision"
		var cbox := BoxShape3D.new()
		cbox.size = Vector3(2.35, 1.8, 1.6)
		cab_cs.shape = cbox
		cab_cs.position = Vector3(0.0, 1.45, -1.75)
		add_child(cab_cs)

	if cargo_area == null:
		cargo_area = Area3D.new()
		cargo_area.name = "CargoArea"
		cargo_area.position = Vector3(0.0, 1.45, 0.75)
		add_child(cargo_area)
	cargo_area.collision_layer = LAYER_ZONE_TRIGGER
	cargo_area.collision_mask = LAYER_CARRYABLE_HEAVY | LAYER_LOOT_LIGHT
	cargo_area.monitoring = true
	cargo_area.monitorable = true

	if cargo_area.get_node_or_null("CollisionShape3D") == null:
		var ccs := CollisionShape3D.new()
		ccs.name = "CollisionShape3D"
		var cbox2 := BoxShape3D.new()
		cbox2.size = cargo_extents
		ccs.shape = cbox2
		cargo_area.add_child(ccs)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
		"res://assets/models/props/team_van.glb",
		"res://assets/models/loot_vehicles_props/team_van.glb",
	])
	if glb_inst != null:
		glb_inst.name = "TeamVanGLB"
		visual_root.add_child(glb_inst)
		var fallback_van: Node = visual_root.get_node_or_null("FallbackVanBody")
		if fallback_van is Node3D:
			(fallback_van as Node3D).visible = false
	else:
		if visual_root.get_node_or_null("FallbackVanBody") == null:
			var fb := MeshInstance3D.new()
			fb.name = "FallbackVanBody"
			var bm := BoxMesh.new()
			bm.size = Vector3(2.35, 1.9, 5.0)
			fb.mesh = bm
			fb.position = Vector3(0.0, 1.25, 0.0)
			fb.material_override = ModelLoaderHelper.make_flat_material(Color(0.16, 0.22, 0.30), 0.35, 0.65)
			visual_root.add_child(fb)

	if retreat_button_body == null:
		retreat_button_body = StaticBody3D.new()
		retreat_button_body.name = "EarlyRetreatButton"
		retreat_button_body.position = Vector3(1.28, 1.35, 2.25)
		add_child(retreat_button_body)
	retreat_button_body.collision_layer = LAYER_DOOR_BREAKABLE
	retreat_button_body.collision_mask = 1
	retreat_button_body.add_to_group("interactable")
	retreat_button_body.add_to_group("early_retreat_button")
	retreat_button_body.set_meta("forward_interact_owner", self)

	if retreat_button_body.get_node_or_null("CollisionShape3D") == null:
		var bcs := CollisionShape3D.new()
		bcs.name = "CollisionShape3D"
		var bbox := BoxShape3D.new()
		bbox.size = Vector3(0.32, 0.45, 0.45)
		bcs.shape = bbox
		retreat_button_body.add_child(bcs)

	if retreat_button_body.get_node_or_null("ButtonMesh") == null:
		var bmesh := MeshInstance3D.new()
		bmesh.name = "ButtonMesh"
		var bbm := BoxMesh.new()
		bbm.size = Vector3(0.18, 0.32, 0.32)
		bmesh.mesh = bbm
		bmesh.material_override = ModelLoaderHelper.make_flat_material(
			Color(0.18, 0.86, 0.40), 0.2, 0.5, Color(0.12, 0.55, 0.22)
		)
		retreat_button_body.add_child(bmesh)
