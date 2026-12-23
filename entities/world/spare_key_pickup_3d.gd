class_name SpareKeyPickup3D
extends StaticBody3D

## Season 6 Hidden Gem: Environmental Spare Key Hiding Spot (Doormat / Mailbox / Planter).
## Collecting a house's hidden spare key registers it crew-wide on GameSession so ANY locked
## BreakableDoor3D linked to that house_id unlocks & opens silently in 0.0s (0 noise, 0 lockpicks)!

signal spare_key_collected(house_id: String, peer_id: int)

const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var house_id: String = "house_1"
@export var hiding_spot_kind: String = "doormat"
@export var hiding_spot_label_vi: String = "Thảm chùi chân"
@export var linked_door_paths: Array[NodePath] = []

var is_collected: bool = false
var _visual_root: Node3D = null
var _key_visual_node: Node3D = null


func _ready() -> void:
	add_to_group("spare_key_pickup")
	add_to_group("interactable")
	add_to_group("pingable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = 0
	_ensure_nodes()
	_tag_linked_doors()


func _tag_linked_doors() -> void:
	for dp: NodePath in linked_door_paths:
		if dp.is_empty():
			continue
		var d_node: Node = get_node_or_null(dp)
		if d_node != null and is_instance_valid(d_node):
			d_node.set_meta("spare_key_house_id", house_id)


func is_door_matched(door_node: Node) -> bool:
	if door_node == null or not is_instance_valid(door_node):
		return false
	if door_node.has_meta("spare_key_house_id") and str(door_node.get_meta("spare_key_house_id")) == house_id:
		return true
	if "house_id" in door_node and str(door_node.get("house_id")) == house_id:
		return true
	for dp: NodePath in linked_door_paths:
		if not dp.is_empty() and get_node_or_null(dp) == door_node:
			return true
	if door_node is Node3D and is_inside_tree() and (door_node as Node3D).is_inside_tree():
		if global_position.distance_to((door_node as Node3D).global_position) <= 9.5:
			return true
	return false


func get_interaction_prompt(_player: Node = null) -> String:
	if is_collected:
		return ""
	return "[E] Lật %s — Nhặt Chìa Khóa Dự Phòng (%s)" % [hiding_spot_label_vi, house_id]


func interact(player: Node = null) -> bool:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	return collect_spare_key(peer_id, player)


func collect_spare_key(peer_id: int = 1, player: Node = null) -> bool:
	if is_collected:
		return false
	_tag_linked_doors()

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_collect_key.rpc_id(1, peer_id)
		_apply_collected_local(peer_id, player)
		return true

	_apply_collected_local(peer_id, player)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_collected_key.rpc(peer_id)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_collect_key(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		var pid: int = sender if sender > 0 else requester_peer_id
		var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
		collect_spare_key(pid, ply)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_collected_key(peer_id: int) -> void:
	_apply_collected_local(peer_id, null)


func _apply_collected_local(peer_id: int, player: Node = null) -> void:
	if is_collected:
		return
	is_collected = true
	collision_layer = 0
	if _key_visual_node != null:
		_key_visual_node.visible = false

	_register_spare_key_in_session(house_id, peer_id)
	if player != null and player.has_method("grant_spare_house_key"):
		player.call("grant_spare_house_key", house_id)

	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "pocket_stash", pos, -0.5, 0.05, false)
	if player != null and player.has_method("notify_message"):
		player.call("notify_message", "Đã nhặt Chìa Khóa Dự Phòng [%s] dưới %s — Mở cửa êm 0.0s không tốn kẹp khóa!" % [house_id, hiding_spot_label_vi])

	spare_key_collected.emit(house_id, peer_id)


static func register_crew_spare_key(context: Node, p_house_id: String, peer_id: int = 1) -> void:
	if p_house_id.is_empty():
		return
	var gs: Node = ModelLoaderHelper.get_autoload(context, "GameSession")
	if gs != null:
		if gs.has_method("collect_house_spare_key"):
			gs.call("collect_house_spare_key", p_house_id, peer_id)
		var keys_d: Dictionary = {}
		if gs.has_meta("collected_spare_house_keys"):
			var raw_v: Variant = gs.get_meta("collected_spare_house_keys")
			if raw_v is Dictionary:
				keys_d = (raw_v as Dictionary).duplicate(true)
		keys_d[p_house_id] = true
		gs.set_meta("collected_spare_house_keys", keys_d)


static func has_crew_spare_key_for_house(context: Node, p_house_id: String) -> bool:
	if p_house_id.is_empty():
		return false
	var gs: Node = ModelLoaderHelper.get_autoload(context, "GameSession")
	if gs != null:
		if gs.has_method("has_house_spare_key") and bool(gs.call("has_house_spare_key", p_house_id)):
			return true
		if gs.has_meta("collected_spare_house_keys"):
			var raw_v: Variant = gs.get_meta("collected_spare_house_keys")
			if raw_v is Dictionary and bool((raw_v as Dictionary).get(p_house_id, false)):
				return true
	return false


func _register_spare_key_in_session(p_house_id: String, peer_id: int) -> void:
	register_crew_spare_key(self, p_house_id, peer_id)


func _ensure_nodes() -> void:
	var cs: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs == null:
		cs = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		add_child(cs)
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(0.56, 0.24, 0.46)
	cs.shape = bshape
	cs.position = Vector3(0.0, 0.06, 0.0)

	_visual_root = get_node_or_null("VisualRoot") as Node3D
	if _visual_root == null:
		_visual_root = Node3D.new()
		_visual_root.name = "VisualRoot"
		add_child(_visual_root)

	if _visual_root.get_child_count() == 0:
		var mounted_elevated: bool = (position.y > 0.14)
		# Only spawn a flat porch doormat when hiding_spot_kind == "doormat" at floor level;
		# elevated "planter" / "mailbox" spots sit directly on the map's existing PottedPlant / StreetMailbox!
		if hiding_spot_kind == "doormat" and not mounted_elevated:
			var cover := MeshInstance3D.new()
			cover.name = "HidingCoverMesh"
			var cbm := BoxMesh.new()
			cbm.size = Vector3(0.68, 0.024, 0.42)
			cover.mesh = cbm
			cover.position = Vector3(0.0, 0.012, 0.0)
			cover.material_override = ModelLoaderHelper.make_flat_material(Color(0.42, 0.29, 0.18), 0.08, 0.88)
			_visual_root.add_child(cover)

		_key_visual_node = Node3D.new()
		_key_visual_node.name = "SpareKeyVisual"
		# Tucked mostly under the doormat corner (only brass tip peeking out) or flush on planter/mailbox rim (0 floating!)
		if hiding_spot_kind == "doormat" and not mounted_elevated:
			_key_visual_node.position = Vector3(0.27, 0.003, 0.16)
			_key_visual_node.rotation_degrees = Vector3(0.0, 28.0, 0.0)
		else:
			_key_visual_node.position = Vector3(0.0, 0.004, 0.0)
		_visual_root.add_child(_key_visual_node)

		var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null(["res://assets/models/loot/spare_key.glb"])
		if glb_inst != null:
			glb_inst.name = "SpareKeyGLB"
			glb_inst.scale = Vector3.ONE * 0.82
			_key_visual_node.add_child(glb_inst)
		else:
			var brass_key := MeshInstance3D.new()
			var kbm := BoxMesh.new()
			kbm.size = Vector3(0.08, 0.014, 0.036)
			brass_key.mesh = kbm
			brass_key.material_override = ModelLoaderHelper.make_flat_material(
				Color(0.92, 0.76, 0.24), 0.75, 0.26, Color(0.28, 0.22, 0.05)
			)
			_key_visual_node.add_child(brass_key)
