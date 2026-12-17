class_name SearchableContainer3D
extends StaticBody3D

## Searchable desk drawer ("drawer_desk") or countertop cabinet ("kitchen_cabinet")
## spawning real physical WorldItem3D loot hidden inside until pulled/swung open with [E].

signal container_toggled(is_open_now: bool, peer_id: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export_enum("drawer_desk", "kitchen_cabinet") var container_style: String = "drawer_desk"
@export var contained_item_ids: PackedStringArray = PackedStringArray()
@export var is_open: bool = false
@export var display_name_vi: String = ""

var _spawned_items: Array[WorldItem3D] = []
var _item_closed_offsets: Dictionary = {}
var _anim_tween: Tween = null
var _drawer_top: Node3D = null
var _drawer_bottom: Node3D = null
var _door_left: Node3D = null
var _door_right: Node3D = null
var _drawer_top_rest: Vector3 = Vector3.ZERO
var _drawer_bottom_rest: Vector3 = Vector3.ZERO

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D
@onready var loot_anchor: Node3D = get_node_or_null("LootAnchor") as Node3D


func _ready() -> void:
	add_to_group("searchable_container")
	add_to_group("interactable")
	collision_layer = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL
	_ensure_nodes_and_visuals()
	_spawn_contained_items_if_needed()
	_apply_open_visual_state(false)


func get_interaction_prompt(player: Node = null) -> String:
	var label: String = display_name_vi
	if label.is_empty():
		label = "Bàn Ngăn Kéo" if container_style == "drawer_desk" else "Tủ Bếp"
	if is_open:
		var items: Array[WorldItem3D] = get_spawned_items()
		if not items.is_empty():
			var aimed: WorldItem3D = null
			if player != null and player.has_method("_get_aim_origin") and player.has_method("_get_aim_direction"):
				aimed = find_aimed_contained_item(
					player.call("_get_aim_origin") as Vector3,
					player.call("_get_aim_direction") as Vector3
				)
			if aimed == null:
				aimed = items[0]
			return "%s | [F] Đóng" % aimed.get_interaction_prompt()
		return "[E] Đóng %s" % label
	return "[E] Mở %s lục soát" % label


func interact(player: Node = null) -> bool:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if is_open:
		var items: Array[WorldItem3D] = get_spawned_items()
		if not items.is_empty():
			var target_item: WorldItem3D = null
			if player != null and player.has_method("_get_aim_origin") and player.has_method("_get_aim_direction"):
				target_item = find_aimed_contained_item(
					player.call("_get_aim_origin") as Vector3,
					player.call("_get_aim_direction") as Vector3
				)
			if target_item == null:
				target_item = items[0]
			if player != null and target_item != null:
				return target_item.interact(player)
			return false
		return close_container(peer_id)
	return open_container(peer_id)


func use_utility(player: Node = null) -> bool:
	if not is_open:
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	return close_container(peer_id)


func open_container(peer_id: int = 1) -> bool:
	if is_open:
		return true
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_set_container.rpc_id(1, true, peer_id)
		return true
	return _set_container_open_authoritative(true, peer_id)


func close_container(peer_id: int = 1) -> bool:
	if not is_open:
		return true
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_set_container.rpc_id(1, false, peer_id)
		return true
	return _set_container_open_authoritative(false, peer_id)


func toggle_container(peer_id: int = 1) -> bool:
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_toggle_container.rpc_id(1, peer_id)
		return true
	return _set_container_open_authoritative(not is_open, peer_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_set_container(open_now: bool, requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		var pid: int = sender if sender > 0 else requester_peer_id
		if open_now != is_open:
			_set_container_open_authoritative(open_now, pid)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_toggle_container(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		toggle_container(sender if sender > 0 else requester_peer_id)


func _set_container_open_authoritative(open_now: bool, peer_id: int) -> bool:
	is_open = open_now
	_play_container_sfx()
	_apply_open_visual_state(true)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_container_state.rpc(is_open, peer_id)
	container_toggled.emit(is_open, peer_id)
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_container_state(open_now: bool, peer_id: int) -> void:
	is_open = open_now
	_play_container_sfx()
	_apply_open_visual_state(true)
	container_toggled.emit(is_open, peer_id)


func get_spawned_items() -> Array[WorldItem3D]:
	var valid_list: Array[WorldItem3D] = []
	for wi: WorldItem3D in _spawned_items:
		if (
			wi != null
			and is_instance_valid(wi)
			and not wi.is_sold_or_consumed
			and not wi.is_being_carried
			and not wi.detached_from_container
		):
			valid_list.append(wi)
	return valid_list


func find_aimed_contained_item(ray_origin: Vector3, ray_dir: Vector3, max_perp_dist: float = 0.48) -> WorldItem3D:
	if not is_open:
		return null
	var items: Array[WorldItem3D] = get_spawned_items()
	if items.is_empty():
		return null
	var norm_dir: Vector3 = ray_dir.normalized()
	if norm_dir.length_squared() < 0.0001:
		return items[0]
	var best_item: WorldItem3D = null
	var best_perp: float = max_perp_dist
	for wi: WorldItem3D in items:
		if wi._pickup_locked or not wi.visible:
			continue
		var item_pos: Vector3 = wi.global_position if wi.is_inside_tree() else wi.position
		var to_item: Vector3 = item_pos - ray_origin
		var along: float = to_item.dot(norm_dir)
		if along < -0.15 or along > 4.0:
			continue
		var closest_pt: Vector3 = ray_origin + norm_dir * clampf(along, 0.0, 4.0)
		var perp_base: float = item_pos.distance_to(closest_pt)
		var perp_mid: float = (item_pos + Vector3(0.0, 0.06, 0.0)).distance_to(closest_pt)
		var perp: float = minf(perp_base, perp_mid)
		if perp <= best_perp:
			best_perp = perp
			best_item = wi
	return best_item


func _play_container_sfx() -> void:
	var pos: Vector3 = global_position if is_inside_tree() else position
	var sfx_id: String = "drawer_slide" if container_style == "drawer_desk" else "door_open"
	ModelLoaderHelper.play_sfx_3d(self, sfx_id, pos, -2.5, 0.06, false)


func _spawn_contained_items_if_needed() -> void:
	if not _spawned_items.is_empty() or contained_item_ids.is_empty():
		return
	var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	if item_ps == null or loot_anchor == null:
		return

	var total: int = contained_item_ids.size()
	for idx: int in range(total):
		var raw_id: String = String(contained_item_ids[idx]).strip_edges()
		if raw_id.is_empty():
			continue
		var wi: WorldItem3D = item_ps.instantiate() as WorldItem3D
		if wi == null:
			continue
		wi.name = "ContainerLoot_%d_%s" % [idx, raw_id]
		loot_anchor.add_child(wi)
		wi.setup_from_item_id(raw_id, false)

		var local_rest: Vector3
		if container_style == "drawer_desk":
			# drawer_desk.glb places DrawerTop & DrawerBottom in the right-hand pedestal (x ~ +0.40m, y ~ 0.58m),
			# while the left half is the open kneehole. Place items right inside DrawerTop's hollow wooden tray!
			var tray_center_x: float = _drawer_top_rest.x if _drawer_top != null else 0.40
			var tray_base_y: float = (_drawer_top_rest.y + 0.015) if _drawer_top != null else 0.595
			var tray_base_z: float = (_drawer_top_rest.z + 0.07) if _drawer_top != null else 0.09
			var norm_slot: float = float(idx) - float(maxi(total - 1, 0)) * 0.5
			var dx: float = clampf(norm_slot * 0.11, -0.085, 0.085)
			var dz: float = clampf(((float(idx % 2) - 0.5) * 0.07) if total > 1 else 0.0, -0.065, 0.065)
			local_rest = Vector3(tray_center_x + dx, tray_base_y, tray_base_z + dz)
		else:
			var spread_x: float = (float(idx) - float(maxi(total - 1, 0)) * 0.5) * 0.24
			local_rest = Vector3(clampf(spread_x, -0.36, 0.36), 0.50, 0.04)

		wi.position = local_rest
		wi.freeze = true
		_item_closed_offsets[wi.get_instance_id()] = local_rest
		_spawned_items.append(wi)


func _apply_open_visual_state(animate: bool) -> void:
	if _anim_tween != null and _anim_tween.is_valid():
		_anim_tween.kill()

	var slide_z: float = 0.36 if is_open else 0.0
	var door_ang: float = deg_to_rad(88.0) if is_open else 0.0

	if animate and is_inside_tree():
		_anim_tween = create_tween()
		_anim_tween.set_parallel(true)
		var trans_mode: Tween.TransitionType = Tween.TRANS_BACK if is_open else Tween.TRANS_QUAD
		var dur_main: float = 0.27 if is_open else 0.20
		if container_style == "drawer_desk":
			if _drawer_top != null:
				_anim_tween.tween_property(_drawer_top, "position", _drawer_top_rest + Vector3(0.0, 0.0, slide_z), dur_main).set_trans(trans_mode).set_ease(Tween.EASE_OUT)
			if _drawer_bottom != null:
				_anim_tween.tween_property(_drawer_bottom, "position", _drawer_bottom_rest + Vector3(0.0, 0.0, slide_z * 0.55), dur_main + 0.03).set_trans(trans_mode).set_ease(Tween.EASE_OUT)
		else:
			if _door_left != null:
				_anim_tween.tween_property(_door_left, "rotation:y", -door_ang, dur_main).set_trans(trans_mode).set_ease(Tween.EASE_OUT)
			if _door_right != null:
				_anim_tween.tween_property(_door_right, "rotation:y", door_ang, dur_main).set_trans(trans_mode).set_ease(Tween.EASE_OUT)
	else:
		if container_style == "drawer_desk":
			if _drawer_top != null:
				_drawer_top.position = _drawer_top_rest + Vector3(0.0, 0.0, slide_z)
			if _drawer_bottom != null:
				_drawer_bottom.position = _drawer_bottom_rest + Vector3(0.0, 0.0, slide_z * 0.55)
		else:
			if _door_left != null:
				_door_left.rotation.y = -door_ang
			if _door_right != null:
				_door_right.rotation.y = door_ang

	for wi: WorldItem3D in _spawned_items:
		if (
			wi == null
			or not is_instance_valid(wi)
			or wi.is_sold_or_consumed
			or wi.is_being_carried
			or wi.detached_from_container
		):
			continue
		if wi.get_parent() != loot_anchor:
			continue
		var rest_pos: Vector3 = _item_closed_offsets.get(wi.get_instance_id(), wi.position) as Vector3
		var open_offset: Vector3 = Vector3(0.0, 0.0, 0.36 if container_style == "drawer_desk" else 0.24)
		if is_open:
			wi.visible = true
			wi._pickup_locked = false
			wi.freeze = true
			wi._apply_physics_layers()
			if container_style == "kitchen_cabinet":
				wi.position = Vector3(rest_pos.x, rest_pos.y, 0.24)
			else:
				wi.position = rest_pos + open_offset
		else:
			wi.visible = false
			wi._pickup_locked = true
			wi.freeze = true
			wi.collision_layer = 0
			wi.collision_mask = 0
			wi.position = rest_pos


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.28, 0.78, 0.72) if container_style == "drawer_desk" else Vector3(1.18, 0.90, 0.64)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, box.size.y * 0.5, 0.0)
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if loot_anchor == null:
		loot_anchor = Node3D.new()
		loot_anchor.name = "LootAnchor"
		add_child(loot_anchor)

	if visual_root.get_child_count() == 0:
		var glb_path: String = (
			"res://assets/models/props/drawer_desk.glb"
			if container_style == "drawer_desk"
			else "res://assets/models/props/kitchen_cabinet.glb"
		)
		var inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([glb_path])
		if inst != null:
			inst.name = "ContainerGLB"
			visual_root.add_child(inst)
		else:
			_build_procedural_fallback()

	_drawer_top = visual_root.find_child("DrawerTop", true, false) as Node3D
	_drawer_bottom = visual_root.find_child("DrawerBottom", true, false) as Node3D
	_door_left = visual_root.find_child("DoorLeft", true, false) as Node3D
	_door_right = visual_root.find_child("DoorRight", true, false) as Node3D
	if _drawer_top != null:
		_drawer_top_rest = _drawer_top.position
	if _drawer_bottom != null:
		_drawer_bottom_rest = _drawer_bottom.position


func _build_procedural_fallback() -> void:
	var walnut_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.36, 0.23, 0.14), 0.06, 0.84)
	var tray_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.44, 0.30, 0.18), 0.05, 0.86)
	var brass_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.86, 0.70, 0.26), 0.85, 0.26)

	if container_style == "drawer_desk":
		var body := MeshInstance3D.new()
		body.name = "DeskBody"
		var b_mesh := BoxMesh.new()
		b_mesh.size = Vector3(1.26, 0.76, 0.68)
		body.mesh = b_mesh
		body.position = Vector3(0.0, 0.38, 0.0)
		body.material_override = walnut_mat
		visual_root.add_child(body)

		for i: int in range(2):
			var dr := Node3D.new()
			dr.name = "DrawerTop" if i == 0 else "DrawerBottom"
			dr.position = Vector3(0.40, 0.58 if i == 0 else 0.37, 0.02)
			visual_root.add_child(dr)

			var face := MeshInstance3D.new()
			var fm := BoxMesh.new()
			fm.size = Vector3(1.04, 0.20, 0.58)
			face.mesh = fm
			face.material_override = tray_mat
			dr.add_child(face)

			var handle := MeshInstance3D.new()
			var hm := BoxMesh.new()
			hm.size = Vector3(0.18, 0.03, 0.04)
			handle.mesh = hm
			handle.position = Vector3(0.0, 0.0, 0.31)
			handle.material_override = brass_mat
			dr.add_child(handle)
	else:
		var cab := MeshInstance3D.new()
		cab.name = "CabinetBody"
		var cm := BoxMesh.new()
		cm.size = Vector3(1.16, 0.88, 0.60)
		cab.mesh = cm
		cab.position = Vector3(0.0, 0.44, 0.0)
		cab.material_override = ModelLoaderHelper.make_flat_material(Color(0.76, 0.78, 0.80), 0.12, 0.78)
		visual_root.add_child(cab)

		for side: int in [-1, 1]:
			var hinge := Node3D.new()
			hinge.name = "DoorLeft" if side < 0 else "DoorRight"
			hinge.position = Vector3(float(side) * 0.56, 0.44, 0.31)
			visual_root.add_child(hinge)

			var panel := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(0.55, 0.78, 0.04)
			panel.mesh = pm
			panel.position = Vector3(float(-side) * 0.275, 0.0, 0.0)
			panel.material_override = tray_mat
			hinge.add_child(panel)
