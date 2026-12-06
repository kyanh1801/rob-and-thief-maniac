class_name SellZoneLever3D
extends Node3D

## Physical loot collection zone + interactive Lever in Hideout.
## Pulling the lever sells all WorldItem3D inside where is_stolen_loot == true at 100% value,
## registers secret_dossier_* clues, ignores shop gear (is_stolen_loot == false),
## syncs Host-authoritatively across Co-op peers, and plays cash_lever SFX.

signal lever_pulled(sold_count: int, total_value: int, ignored_shop_count: int)

const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_ZONE_TRIGGER: int = 1 << 7

@export var zone_extents: Vector3 = Vector3(4.0, 2.6, 4.0)

var _tracked_items: Array[WorldItem3D] = []
var _lever_anim_angle: float = 0.0

@onready var collection_area: Area3D = get_node_or_null("CollectionArea") as Area3D
@onready var lever_body: StaticBody3D = get_node_or_null("LeverStandBody") as StaticBody3D
@onready var lever_handle_pivot: Node3D = get_node_or_null("LeverStandBody/HandlePivot") as Node3D


func _ready() -> void:
	add_to_group("sell_zone_lever")
	add_to_group("interactable")
	_ensure_nodes()
	if collection_area != null:
		if not collection_area.body_entered.is_connected(_on_collection_body_entered):
			collection_area.body_entered.connect(_on_collection_body_entered)
		if not collection_area.body_exited.is_connected(_on_collection_body_exited):
			collection_area.body_exited.connect(_on_collection_body_exited)


func _process(delta: float) -> void:
	if absf(_lever_anim_angle) > 0.01:
		_lever_anim_angle = move_toward(_lever_anim_angle, 0.0, delta * 2.2)
		if lever_handle_pivot != null:
			lever_handle_pivot.rotation.x = _lever_anim_angle


func get_interaction_prompt(_player: Node = null) -> String:
	return "[E] Gạt cần bán toàn bộ đồ ăn trộm (100% giá trị)"


func interact(player: Node = null) -> bool:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_pull_lever.rpc_id(1, peer_id)
		return true

	var summary: Dictionary = pull_lever(peer_id)
	if player != null and player.has_method("notify_message"):
		var sold_cnt: int = int(summary.get("sold_count", 0))
		var val: int = int(summary.get("total_value", 0))
		var ignored_cnt: int = int(summary.get("ignored_shop_count", 0))
		if sold_cnt > 0:
			player.call("notify_message", "Đã bán %d món đồ trộm: +%d$ Quota!" % [sold_cnt, val])
		elif ignored_cnt > 0:
			player.call("notify_message", "Khu bán đồ không thu mua vũ khí/trang bị từ Shop!")
		else:
			player.call("notify_message", "Chưa có đồ ăn trộm nào trong ô tập kết!")
	return int(summary.get("sold_count", 0)) > 0


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_pull_lever(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		pull_lever(sender if sender > 0 else requester_peer_id)


func register_item_in_zone(item: WorldItem3D) -> void:
	if item != null and not _tracked_items.has(item):
		_tracked_items.append(item)


func pull_lever(peer_id: int = 1) -> Dictionary:
	_play_lever_anim_and_sfx(true)

	var candidates: Array[WorldItem3D] = _gather_items_in_zone()
	var sold_count: int = 0
	var total_value: int = 0
	var ignored_shop_count: int = 0
	var clues_registered: Array[String] = []

	for item in candidates:
		if item == null or not is_instance_valid(item):
			continue
		if item.is_sold_or_consumed or item.is_being_carried:
			continue

		if not item.is_stolen_loot:
			# Anti-duplication rule: Shop items (is_stolen_loot == false) are NEVER sold!
			ignored_shop_count += 1
			continue

		var val: int = item.get_effective_value()
		total_value += val
		sold_count += 1

		var clue_tag: String = item.special_clue_id
		if clue_tag.is_empty() and item.item_id.begins_with("secret_dossier_"):
			clue_tag = item.item_id
		if not clue_tag.is_empty():
			ModelLoaderHelper.register_special_clue(self, clue_tag)
			clues_registered.append(clue_tag)

		_tracked_items.erase(item)
		item.consume_and_despawn_authoritative(peer_id, false)

	if total_value > 0:
		ModelLoaderHelper.process_loot_sale(self, total_value)

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_lever_pulled.rpc(sold_count, total_value, ignored_shop_count)

	lever_pulled.emit(sold_count, total_value, ignored_shop_count)
	return {
		"sold_count": sold_count,
		"total_value": total_value,
		"ignored_shop_count": ignored_shop_count,
		"clues_registered": clues_registered,
	}


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_lever_pulled(sold_count: int, total_value: int, ignored_shop_count: int) -> void:
	_play_lever_anim_and_sfx(sold_count > 0)
	lever_pulled.emit(sold_count, total_value, ignored_shop_count)


func _play_lever_anim_and_sfx(play_cash_sfx: bool) -> void:
	_lever_anim_angle = deg_to_rad(55.0)
	if lever_handle_pivot != null:
		lever_handle_pivot.rotation.x = _lever_anim_angle
	ModelLoaderHelper.play_sfx_3d(
		self,
		"cash_lever" if play_cash_sfx else "ui_click",
		lever_body.global_position if lever_body != null else global_position,
		0.0,
		0.04,
		false
	)


func _gather_items_in_zone() -> Array[WorldItem3D]:
	var found: Array[WorldItem3D] = []

	for t_item in _tracked_items:
		if t_item != null and is_instance_valid(t_item) and not found.has(t_item):
			if _is_point_inside_zone(t_item.global_position):
				found.append(t_item)

	if collection_area != null and collection_area.monitoring:
		for body in collection_area.get_overlapping_bodies():
			if body is WorldItem3D and not found.has(body):
				found.append(body as WorldItem3D)

	if is_inside_tree() and get_tree() != null:
		for node in get_tree().get_nodes_in_group("world_item"):
			if node is WorldItem3D:
				var wi: WorldItem3D = node as WorldItem3D
				if not found.has(wi) and _is_point_inside_zone(wi.global_position):
					found.append(wi)

	return found


func _is_point_inside_zone(world_pos: Vector3) -> bool:
	var center_node: Node3D = collection_area if collection_area != null else self
	var local_pos: Vector3 = center_node.to_local(world_pos)
	var half: Vector3 = zone_extents * 0.5 + Vector3(0.25, 0.5, 0.25)
	return (
		absf(local_pos.x) <= half.x
		and local_pos.y >= -1.6
		and local_pos.y <= zone_extents.y + 0.6
		and absf(local_pos.z) <= half.z
	)


func _on_collection_body_entered(body: Node3D) -> void:
	if body is WorldItem3D:
		var wi: WorldItem3D = body as WorldItem3D
		if not _tracked_items.has(wi):
			_tracked_items.append(wi)


func _on_collection_body_exited(body: Node3D) -> void:
	if body is WorldItem3D:
		_tracked_items.erase(body as WorldItem3D)


func _ensure_nodes() -> void:
	if collection_area == null:
		collection_area = Area3D.new()
		collection_area.name = "CollectionArea"
		collection_area.position = Vector3(0.0, 1.2, 0.0)
		add_child(collection_area)
	collection_area.collision_layer = LAYER_ZONE_TRIGGER
	collection_area.collision_mask = LAYER_CARRYABLE_HEAVY | LAYER_LOOT_LIGHT
	collection_area.monitoring = true
	collection_area.monitorable = true

	if collection_area.get_node_or_null("CollisionShape3D") == null:
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = zone_extents
		cs.shape = box
		collection_area.add_child(cs)

	# Fix P2.1: Matte warm industrial amber pad with ZERO emission so daylight + ACES bloom never blows out white!
	var existing_pad: MeshInstance3D = get_node_or_null("ZoneFloorPad") as MeshInstance3D
	if existing_pad == null:
		existing_pad = MeshInstance3D.new()
		existing_pad.name = "ZoneFloorPad"
		var pm := BoxMesh.new()
		pm.size = Vector3(zone_extents.x, 0.05, zone_extents.z)
		existing_pad.mesh = pm
		existing_pad.position = Vector3(0.0, 0.025, 0.0)
		add_child(existing_pad)
	existing_pad.material_override = ModelLoaderHelper.make_flat_material(
		Color(0.55, 0.41, 0.10), 0.12, 0.88
	)

	if lever_body == null:
		lever_body = StaticBody3D.new()
		lever_body.name = "LeverStandBody"
		lever_body.position = Vector3(zone_extents.x * 0.5 + 0.55, 0.0, 0.0)
		add_child(lever_body)
	lever_body.collision_layer = LAYER_DOOR_BREAKABLE
	lever_body.collision_mask = 1
	lever_body.add_to_group("interactable")
	lever_body.set_meta("forward_interact_owner", self)

	if lever_body.get_node_or_null("CollisionShape3D") == null:
		var lcs := CollisionShape3D.new()
		lcs.name = "CollisionShape3D"
		var lbox := BoxShape3D.new()
		lbox.size = Vector3(0.5, 1.35, 0.5)
		lcs.shape = lbox
		lcs.position = Vector3(0.0, 0.68, 0.0)
		lever_body.add_child(lcs)

	var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
		"res://assets/models/props/sell_lever.glb",
		"res://assets/models/loot_vehicles_props/sell_lever.glb",
	])
	if glb_inst != null:
		glb_inst.name = "LeverGLB"
		lever_body.add_child(glb_inst)
		var pedestal: Node = lever_body.get_node_or_null("PedestalMesh")
		if pedestal is Node3D:
			(pedestal as Node3D).visible = false
	else:
		var ped: MeshInstance3D = lever_body.get_node_or_null("PedestalMesh") as MeshInstance3D
		if ped == null:
			ped = MeshInstance3D.new()
			ped.name = "PedestalMesh"
			var bm := BoxMesh.new()
			bm.size = Vector3(0.36, 0.95, 0.36)
			ped.mesh = bm
			ped.position = Vector3(0.0, 0.475, 0.0)
			lever_body.add_child(ped)
		ped.material_override = ModelLoaderHelper.make_flat_material(Color(0.26, 0.29, 0.33), 0.6, 0.4)

	if lever_handle_pivot == null:
		lever_handle_pivot = Node3D.new()
		lever_handle_pivot.name = "HandlePivot"
		lever_handle_pivot.position = Vector3(0.0, 0.95, 0.0)
		lever_body.add_child(lever_handle_pivot)
	if lever_handle_pivot.get_node_or_null("HandleMesh") == null:
		var stick := MeshInstance3D.new()
		stick.name = "HandleMesh"
		var cm := BoxMesh.new()
		cm.size = Vector3(0.08, 0.45, 0.08)
		stick.mesh = cm
		stick.position = Vector3(0.0, 0.22, 0.0)
		stick.material_override = ModelLoaderHelper.make_flat_material(Color(0.86, 0.20, 0.16), 0.3, 0.45)
		lever_handle_pivot.add_child(stick)
