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
var _tag_refresh_timer: float = 0.0
var _glb_lever_arm: Node3D = null
var _glb_lever_rest_rot_x: float = 0.0
var pit_value_tag: Label3D = null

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
		if _glb_lever_arm != null and is_instance_valid(_glb_lever_arm):
			_glb_lever_arm.rotation.x = _glb_lever_rest_rot_x + _lever_anim_angle

	_tag_refresh_timer -= delta
	if _tag_refresh_timer <= 0.0:
		_tag_refresh_timer = 0.20
		_update_pit_value_tag()


func get_interaction_prompt(player: Node = null) -> String:
	if player != null and player.has_method("get_duffle_count") and int(player.call("get_duffle_count")) > 0:
		return "[E] Gạt cần bán toàn bộ đồ ăn trộm (100%%)  |  [F] Xả Túi Duffle (%d món)" % int(player.call("get_duffle_count"))
	return "[E] Gạt cần bán toàn bộ đồ ăn trộm (100% giá trị)"


func use_utility(player: Node = null) -> bool:
	if player != null and player.has_method("get_duffle_count") and int(player.call("get_duffle_count")) > 0:
		if player.has_method("dump_duffle_items"):
			var sp: Array = player.call("dump_duffle_items", self) as Array
			_update_pit_value_tag()
			return not sp.is_empty()
	return false


func spawn_items_into_pit(entries: Array, peer_id: int = 1) -> Array[WorldItem3D]:
	var spawned: Array[WorldItem3D] = []
	var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	if item_ps == null:
		return spawned
	var parent_target: Node = get_parent() if get_parent() != null else self
	var base_pt: Vector3 = global_position + Vector3(0.0, 0.35, 0.0)
	var idx: int = 0
	for raw_e: Variant in entries:
		if not (raw_e is Dictionary):
			continue
		var wi: WorldItem3D = item_ps.instantiate() as WorldItem3D
		if wi == null:
			continue
		wi.name = "PitDuffleItem_%d_%d" % [peer_id, idx]
		parent_target.add_child(wi)
		var col: int = idx % 2
		var row: int = idx / 2
		wi.global_position = base_pt + Vector3(float(col) * 0.44 - 0.22, 0.12 * float(row), float(row) * 0.44 - 0.22)
		wi.configure_from_slot_dict(raw_e as Dictionary)
		register_item_in_zone(wi)
		spawned.append(wi)
		idx += 1
	_update_pit_value_tag()
	return spawned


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
	var fresh_tonight_count: int = 0
	var fresh_tonight_value: int = 0
	var ignored_shop_count: int = 0
	var clues_registered: Array[String] = []

	for item in candidates:
		if item == null or not is_instance_valid(item):
			continue
		if item.is_sold_or_consumed or item.is_being_carried:
			continue

		# Wave C2: Physical thrown TacticalDuffle inside Selling Pit batch-sells all packed loot while preserving the empty bag!
		if ModelLoaderHelper.is_duffle_bag_item(item.item_id) and item.has_method("has_duffle_payload") and bool(item.call("has_duffle_payload")):
			var payload_arr: Array = item.call("get_duffle_payload") as Array
			var kept_non_stolen: Array[Dictionary] = []
			for raw_p: Variant in payload_arr:
				if not (raw_p is Dictionary):
					continue
				var pd: Dictionary = (raw_p as Dictionary).duplicate(true)
				if not bool(pd.get("is_stolen_loot", true)):
					kept_non_stolen.append(pd)
					continue
				var p_val: int = ModelLoaderHelper.compute_slot_dict_effective_value(self, pd)
				total_value += p_val
				sold_count += 1
				var is_prior_p: bool = (
					bool(pd.get("stashed_from_prior_night", false))
					or bool(pd.get("prior_night_extracted", false))
					or bool(pd.get("brought_before_heist", false))
				)
				if not is_prior_p:
					fresh_tonight_value += p_val
					fresh_tonight_count += 1
				ModelLoaderHelper.record_item_condition_sample(self, float(pd.get("condition_pct", 100.0)))
				var p_clue: String = str(pd.get("special_clue_id", ""))
				var p_id: String = str(pd.get("item_id", ""))
				if p_clue.is_empty() and p_id.begins_with("secret_dossier_"):
					p_clue = p_id
				if not p_clue.is_empty():
					ModelLoaderHelper.register_special_clue(self, p_clue)
					clues_registered.append(p_clue)
			item.call("set_duffle_payload", kept_non_stolen)
			item.is_stolen_loot = false
			item.brought_before_heist = true
			continue

		if not item.is_stolen_loot:
			# Anti-duplication rule: Shop items (is_stolen_loot == false) are NEVER sold!
			ignored_shop_count += 1
			continue

		var val: int = item.get_effective_value()
		total_value += val
		sold_count += 1
		var is_prior_item: bool = (
			("stashed_from_prior_night" in item and bool(item.get("stashed_from_prior_night")))
			or ("prior_night_extracted" in item and bool(item.get("prior_night_extracted")))
			or ("brought_before_heist" in item and bool(item.get("brought_before_heist")))
		)
		if not is_prior_item:
			fresh_tonight_value += val
			fresh_tonight_count += 1
		if "condition_pct" in item:
			ModelLoaderHelper.record_item_condition_sample(self, float(item.get("condition_pct")))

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
	if fresh_tonight_value > 0:
		ModelLoaderHelper.record_heist_stat(self, "loot_sold_or_secured_value", float(fresh_tonight_value))
	if fresh_tonight_count > 0:
		ModelLoaderHelper.record_heist_stat(self, "items_stolen_count", float(fresh_tonight_count))
	if sold_count > 0:
		_spawn_cash_rain_fountain()

	_update_pit_value_tag()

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
	if sold_count > 0:
		_spawn_cash_rain_fountain()
	_update_pit_value_tag()
	lever_pulled.emit(sold_count, total_value, ignored_shop_count)


func _play_lever_anim_and_sfx(play_cash_sfx: bool) -> void:
	_lever_anim_angle = deg_to_rad(55.0)
	if lever_handle_pivot != null:
		lever_handle_pivot.rotation.x = _lever_anim_angle
	if _glb_lever_arm != null and is_instance_valid(_glb_lever_arm):
		_glb_lever_arm.rotation.x = _glb_lever_rest_rot_x + _lever_anim_angle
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

	# Wave G2: Replace flat plastic yellow box with low-profile beveled PBR concrete/steel deck,
	# painted matte hazard-chevron rails, recessed grate seams, and 4 low corner LED bollards!
	var existing_pad: MeshInstance3D = get_node_or_null("ZoneFloorPad") as MeshInstance3D
	if existing_pad == null:
		existing_pad = MeshInstance3D.new()
		existing_pad.name = "ZoneFloorPad"
		add_child(existing_pad)
	var pm := BoxMesh.new()
	pm.size = Vector3(zone_extents.x - 0.16, 0.022, zone_extents.z - 0.16)
	existing_pad.mesh = pm
	existing_pad.position = Vector3(0.0, 0.011, 0.0)
	existing_pad.material_override = _make_industrial_deck_material(
		Color(0.22, 0.24, 0.27),
		"res://assets/textures/concrete_floor.png",
		"res://assets/textures/concrete_floor_normal.png",
		"res://assets/textures/concrete_floor_rough.png"
	)
	_ensure_industrial_pad_trim()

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

	var has_glb_lever: bool = (lever_body.get_node_or_null("LeverGLB") != null)
	if not has_glb_lever:
		var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/sell_lever.glb",
			"res://assets/models/loot_vehicles_props/sell_lever.glb",
		])
		if glb_inst != null:
			glb_inst.name = "LeverGLB"
			lever_body.add_child(glb_inst)
			has_glb_lever = true

	if has_glb_lever:
		var glb_node: Node = lever_body.get_node_or_null("LeverGLB")
		if glb_node != null and _glb_lever_arm == null:
			for cand_nm: String in ["LeverArm", "LeverHandle", "HandlePivot", "Handle"]:
				var found_arm: Node = glb_node.find_child(cand_nm, true, false)
				if found_arm is Node3D:
					_glb_lever_arm = found_arm as Node3D
					_glb_lever_rest_rot_x = _glb_lever_arm.rotation.x
					break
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
	var stick_node: MeshInstance3D = lever_handle_pivot.get_node_or_null("HandleMesh") as MeshInstance3D
	if stick_node == null and not has_glb_lever:
		stick_node = MeshInstance3D.new()
		stick_node.name = "HandleMesh"
		var cm := BoxMesh.new()
		cm.size = Vector3(0.08, 0.45, 0.08)
		stick_node.mesh = cm
		stick_node.position = Vector3(0.0, 0.22, 0.0)
		stick_node.material_override = ModelLoaderHelper.make_flat_material(Color(0.86, 0.20, 0.16), 0.3, 0.45)
		lever_handle_pivot.add_child(stick_node)
	if stick_node != null:
		stick_node.visible = not has_glb_lever

	pit_value_tag = get_node_or_null("PitValueTag") as Label3D
	if pit_value_tag == null:
		pit_value_tag = Label3D.new()
		pit_value_tag.name = "PitValueTag"
		# Strictly non-billboard diegetic projection above pit (0 emojis, passes Wave 3 anti-billboard check!)
		pit_value_tag.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		pit_value_tag.double_sided = true
		pit_value_tag.modulate = Color(0.28, 0.96, 0.52, 0.96)
		pit_value_tag.font_size = 42
		pit_value_tag.outline_size = 10
		pit_value_tag.position = Vector3(0.0, 1.32, 0.0)
		pit_value_tag.rotation = Vector3(deg_to_rad(-18.0), 0.0, 0.0)
		pit_value_tag.visible = false
		add_child(pit_value_tag)


func _update_pit_value_tag() -> void:
	if pit_value_tag == null or not is_instance_valid(pit_value_tag):
		return
	var total_val: int = 0
	var count_stolen: int = 0
	var avg_pos: Vector3 = Vector3.ZERO
	for item: WorldItem3D in _gather_items_in_zone():
		if item == null or not is_instance_valid(item):
			continue
		if item.is_sold_or_consumed or item.is_being_carried:
			continue
		if ModelLoaderHelper.is_duffle_bag_item(item.item_id) and item.has_method("has_duffle_payload") and bool(item.call("has_duffle_payload")):
			total_val += int(item.call("get_duffle_payload_total_value"))
			avg_pos += item.global_position
			count_stolen += 1
			continue
		if not item.is_stolen_loot:
			continue
		total_val += item.get_effective_value()
		avg_pos += item.global_position
		count_stolen += 1

	if count_stolen <= 0:
		pit_value_tag.visible = false
		pit_value_tag.text = ""
	else:
		pit_value_tag.visible = true
		pit_value_tag.text = "$%d" % total_val
		var local_c: Vector3 = to_local(avg_pos / float(count_stolen))
		pit_value_tag.position = Vector3(
			clampf(local_c.x, -zone_extents.x * 0.4, zone_extents.x * 0.4),
			maxf(local_c.y + 0.55, 0.95),
			clampf(local_c.z, -zone_extents.z * 0.4, zone_extents.z * 0.4)
		)


func _make_industrial_deck_material(
	tint: Color,
	albedo_path: String,
	normal_path: String,
	rough_path: String
) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.metallic = 0.34
	mat.roughness = 0.78
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(0.45, 0.45, 0.45)
	if ResourceLoader.exists(albedo_path):
		var tex: Texture2D = load(albedo_path) as Texture2D
		if tex != null:
			mat.albedo_texture = tex
			mat.albedo_color = tint.lightened(0.25)
	if ResourceLoader.exists(normal_path):
		var ntex: Texture2D = load(normal_path) as Texture2D
		if ntex != null:
			mat.normal_enabled = true
			mat.normal_scale = 0.80
			mat.normal_texture = ntex
	if ResourceLoader.exists(rough_path):
		var rtex: Texture2D = load(rough_path) as Texture2D
		if rtex != null:
			mat.roughness_texture = rtex
			mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	return mat


func _ensure_industrial_pad_trim() -> void:
	if get_node_or_null("IndustrialPadTrimRoot") != null:
		return
	var trim_root := Node3D.new()
	trim_root.name = "IndustrialPadTrimRoot"
	add_child(trim_root)

	var steel_rail_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.16, 0.18, 0.21), 0.62, 0.44)
	var hazard_amber_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.84, 0.60, 0.12), 0.16, 0.68)
	var hazard_black_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.10, 0.11, 0.13), 0.18, 0.78)
	var led_amber_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.98, 0.72, 0.18), 0.15, 0.35, Color(0.55, 0.36, 0.06)
	)

	var hx: float = zone_extents.x * 0.5
	var hz: float = zone_extents.z * 0.5
	var rail_w: float = 0.14
	var rail_h: float = 0.032

	# Beveled perimeter steel rails + alternating painted hazard-chevron blocks
	for side_z: int in [-1, 1]:
		var rail_ns := MeshInstance3D.new()
		rail_ns.name = "PerimeterRailZ_%d" % side_z
		var rbm := BoxMesh.new()
		rbm.size = Vector3(zone_extents.x, rail_h, rail_w)
		rail_ns.mesh = rbm
		rail_ns.position = Vector3(0.0, rail_h * 0.5, float(side_z) * (hz - rail_w * 0.5))
		rail_ns.material_override = steel_rail_mat
		trim_root.add_child(rail_ns)

		var seg_cnt: int = maxi(int(zone_extents.x / 0.38), 4)
		var seg_span: float = (zone_extents.x - 0.36) / float(seg_cnt)
		for s_i: int in range(seg_cnt):
			var chev := MeshInstance3D.new()
			var cbm := BoxMesh.new()
			cbm.size = Vector3(seg_span * 0.88, 0.006, rail_w * 0.74)
			chev.mesh = cbm
			var cx: float = -((zone_extents.x - 0.36) * 0.5) + (float(s_i) + 0.5) * seg_span
			chev.position = Vector3(cx, rail_h + 0.003, float(side_z) * (hz - rail_w * 0.5))
			chev.rotation.y = deg_to_rad(18.0 * float(side_z))
			chev.material_override = hazard_amber_mat if (s_i % 2 == 0) else hazard_black_mat
			trim_root.add_child(chev)

	for side_x: int in [-1, 1]:
		var rail_ew := MeshInstance3D.new()
		rail_ew.name = "PerimeterRailX_%d" % side_x
		var ebm := BoxMesh.new()
		ebm.size = Vector3(rail_w, rail_h, zone_extents.z - rail_w * 2.0)
		rail_ew.mesh = ebm
		rail_ew.position = Vector3(float(side_x) * (hx - rail_w * 0.5), rail_h * 0.5, 0.0)
		rail_ew.material_override = steel_rail_mat
		trim_root.add_child(rail_ew)

		var seg_cnt_z: int = maxi(int(zone_extents.z / 0.38), 4)
		var seg_span_z: float = (zone_extents.z - 0.36) / float(seg_cnt_z)
		for s_j: int in range(seg_cnt_z):
			var chev_z := MeshInstance3D.new()
			var czm := BoxMesh.new()
			czm.size = Vector3(rail_w * 0.74, 0.006, seg_span_z * 0.88)
			chev_z.mesh = czm
			var cz: float = -((zone_extents.z - 0.36) * 0.5) + (float(s_j) + 0.5) * seg_span_z
			chev_z.position = Vector3(float(side_x) * (hx - rail_w * 0.5), rail_h + 0.003, cz)
			chev_z.rotation.y = deg_to_rad(-18.0 * float(side_x))
			chev_z.material_override = hazard_amber_mat if (s_j % 2 == 0) else hazard_black_mat
			trim_root.add_child(chev_z)

	# Recessed steel grate expansion seams
	for axis_i: int in range(2):
		var seam := MeshInstance3D.new()
		var sbm := BoxMesh.new()
		sbm.size = Vector3(zone_extents.x - 0.32, 0.005, 0.045) if axis_i == 0 else Vector3(0.045, 0.005, zone_extents.z - 0.32)
		seam.mesh = sbm
		seam.position = Vector3(0.0, 0.024, 0.0)
		seam.material_override = steel_rail_mat
		trim_root.add_child(seam)

	# 4 Low-profile corner industrial bollards with amber LED collars
	var b_cyl := CylinderMesh.new()
	b_cyl.top_radius = 0.058
	b_cyl.bottom_radius = 0.072
	b_cyl.height = 0.26
	b_cyl.radial_segments = 10
	var b_ring := CylinderMesh.new()
	b_ring.top_radius = 0.062
	b_ring.bottom_radius = 0.062
	b_ring.height = 0.032
	b_ring.radial_segments = 10

	var b_idx: int = 0
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			post.name = "CornerBollard_%d" % b_idx
			post.mesh = b_cyl
			post.position = Vector3(sx * (hx - 0.07), 0.13, sz * (hz - 0.07))
			post.material_override = steel_rail_mat
			trim_root.add_child(post)

			var led := MeshInstance3D.new()
			led.name = "BollardLED_%d" % b_idx
			led.mesh = b_ring
			led.position = Vector3(0.0, 0.095, 0.0)
			led.material_override = led_amber_mat
			post.add_child(led)
			b_idx += 1


func _spawn_cash_rain_fountain() -> void:
	if not is_inside_tree():
		return
	var pos: Vector3 = global_position + Vector3(0.0, 0.65, 0.0)
	ModelLoaderHelper.play_sfx_3d(self, "cash_rain", pos, 0.0, 0.05, false)
	var burst := _CashRainBurst3D.new()
	burst.name = "CashRainBurst"
	burst.top_level = true
	add_child(burst)
	burst.global_position = pos


class _CashRainBurst3D extends Node3D:
	var lifetime: float = 1.65
	var _elapsed: float = 0.0
	var _bills: Array[Node3D] = []
	var _vels: Array[Vector3] = []
	var _spins: Array[Vector3] = []
	var _flutter_bills: Array[MeshInstance3D] = []
	var _flutter_vels: Array[Vector3] = []
	var _flutter_phases: Array[float] = []
	var _gold_sparkles: Array[MeshInstance3D] = []
	var _sparkle_vels: Array[Vector3] = []

	func _ready() -> void:
		add_to_group("cash_rain_fx")
		var cash_ps: PackedScene = null
		if ResourceLoader.exists("res://assets/models/loot/cash_bundle.glb"):
			cash_ps = load("res://assets/models/loot/cash_bundle.glb") as PackedScene
		var fallback_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
			Color(0.22, 0.78, 0.36), 0.08, 0.72, Color(0.06, 0.25, 0.10)
		)
		var fallback_mesh := BoxMesh.new()
		fallback_mesh.size = Vector3(0.16, 0.035, 0.085)

		for i: int in range(14):
			var bill_node: Node3D = null
			if cash_ps != null:
				bill_node = cash_ps.instantiate() as Node3D
			if bill_node == null:
				var mi := MeshInstance3D.new()
				mi.mesh = fallback_mesh
				mi.material_override = fallback_mat
				bill_node = mi
			var ang: float = float(i) * (TAU / 14.0)
			var r_spd: float = 1.4 + float(i % 4) * 0.45
			bill_node.position = Vector3(cos(ang) * 0.22, float(i % 3) * 0.08, sin(ang) * 0.22)
			bill_node.rotation = Vector3(ang * 0.5, ang, ang * 0.3)
			add_child(bill_node)
			_bills.append(bill_node)
			_vels.append(Vector3(cos(ang) * r_spd, 4.4 + float(i % 3) * 0.85, sin(ang) * r_spd))
			_spins.append(Vector3(4.2 + float(i % 3), 5.5 - float(i % 4), 3.6))

		# Fluttering individual paper dollar bills swaying down through the air
		var note_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
			Color(0.30, 0.84, 0.44), 0.04, 0.68, Color(0.05, 0.20, 0.08)
		)
		var note_mesh := BoxMesh.new()
		note_mesh.size = Vector3(0.145, 0.004, 0.068)
		for f_idx: int in range(18):
			var note_mi := MeshInstance3D.new()
			note_mi.mesh = note_mesh
			note_mi.material_override = note_mat
			var f_ang: float = float(f_idx) * (TAU / 18.0) + 0.18
			var f_rad: float = 0.16 + float(f_idx % 3) * 0.14
			note_mi.position = Vector3(cos(f_ang) * f_rad, 0.15 + float(f_idx % 4) * 0.12, sin(f_ang) * f_rad)
			note_mi.rotation = Vector3(f_ang * 0.3, f_ang, deg_to_rad(18.0))
			add_child(note_mi)
			_flutter_bills.append(note_mi)
			var out_spd: float = 1.15 + float(f_idx % 5) * 0.34
			_flutter_vels.append(Vector3(cos(f_ang) * out_spd, 3.8 + float(f_idx % 4) * 0.65, sin(f_ang) * out_spd))
			_flutter_phases.append(float(f_idx) * 0.72)

		# Sparkling 24k gold motes
		var gold_mat := StandardMaterial3D.new()
		gold_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gold_mat.albedo_color = Color(1.0, 0.88, 0.32, 0.96)
		var spark_mesh := BoxMesh.new()
		spark_mesh.size = Vector3(0.028, 0.028, 0.028)
		for g_idx: int in range(16):
			var sp_mi := MeshInstance3D.new()
			sp_mi.mesh = spark_mesh
			sp_mi.material_override = gold_mat
			var g_ang: float = float(g_idx) * (TAU / 16.0)
			sp_mi.position = Vector3(cos(g_ang) * 0.18, 0.12, sin(g_ang) * 0.18)
			add_child(sp_mi)
			_gold_sparkles.append(sp_mi)
			var g_spd: float = 1.85 + float(g_idx % 4) * 0.48
			_sparkle_vels.append(Vector3(cos(g_ang) * g_spd, 4.9 + float(g_idx % 3) * 0.75, sin(g_ang) * g_spd))

	func _process(delta: float) -> void:
		_elapsed += delta
		var fade: float = clampf((lifetime - _elapsed) / 0.38, 0.06, 1.0)
		for i: int in range(_bills.size()):
			var b: Node3D = _bills[i]
			if b == null or not is_instance_valid(b):
				continue
			_vels[i].y -= 7.8 * delta
			b.position += _vels[i] * delta
			if b.position.y < -0.55:
				b.position.y = -0.55
				_vels[i].x *= 0.85
				_vels[i].z *= 0.85
				_vels[i].y = 0.0
			else:
				b.rotation += _spins[i] * delta
			b.scale = Vector3.ONE * fade

		for j: int in range(_flutter_bills.size()):
			var nb: MeshInstance3D = _flutter_bills[j]
			if nb == null or not is_instance_valid(nb):
				continue
			var ph: float = _flutter_phases[j]
			_flutter_vels[j].y = maxf(_flutter_vels[j].y - 5.2 * delta, -1.65)
			_flutter_vels[j].x = move_toward(_flutter_vels[j].x, 0.0, 1.4 * delta)
			_flutter_vels[j].z = move_toward(_flutter_vels[j].z, 0.0, 1.4 * delta)
			var sway_vec := Vector3(sin(_elapsed * 8.5 + ph) * 0.75, 0.0, cos(_elapsed * 7.2 + ph) * 0.75)
			nb.position += (_flutter_vels[j] + sway_vec) * delta
			if nb.position.y < -0.58:
				nb.position.y = -0.58
			else:
				nb.rotation.x = deg_to_rad(28.0) * sin(_elapsed * 9.0 + ph)
				nb.rotation.z = deg_to_rad(34.0) * cos(_elapsed * 8.2 + ph)
				nb.rotation.y += 2.6 * delta
			nb.scale = Vector3.ONE * fade

		for k: int in range(_gold_sparkles.size()):
			var gs: MeshInstance3D = _gold_sparkles[k]
			if gs == null or not is_instance_valid(gs):
				continue
			_sparkle_vels[k].y -= 8.4 * delta
			gs.position += _sparkle_vels[k] * delta
			gs.rotate_y(8.0 * delta)
			gs.rotate_x(6.5 * delta)
			var twinkle: float = 0.65 + 0.35 * absf(sin(_elapsed * 18.0 + float(k)))
			gs.scale = Vector3.ONE * (fade * twinkle)

		if _elapsed >= lifetime:
			queue_free()
