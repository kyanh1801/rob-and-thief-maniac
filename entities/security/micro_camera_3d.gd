class_name MicroCamera3D
extends StaticBody3D

## Season 6 Pkg 4: Plantable / Mailbox-Mounted Spy Micro-Camera.
## Can be pre-placed on a house mailbox/porch with is_planted = false (thief equips or carries
## "micro_camera" and presses [E] to plant), OR spawned dynamically already planted on any wall!
## Passively scans 18m cone every 1.25s to highlight residents/guards, reveal House Routine Intel,
## and reveal nearby SmartAlarmBox3D safe wire colors!

signal micro_camera_planted(house_id: String, peer_id: int)
signal micro_camera_retrieved(house_id: String, peer_id: int)
signal micro_camera_intel_updated(house_id: String, intel_summary: String)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_VEHICLE_BODY: int = 1 << 6

@export var house_id: String = "house_1"
@export var mount_label_vi: String = "Hộp thư trước cổng"
@export var is_planted: bool = false
@export var is_dynamic_wall_plant: bool = false
@export var scan_range_m: float = 18.0
@export var scan_half_angle_deg: float = 58.0

var planted_by_peer_id: int = 0
var latest_house_intel_summary: String = ""
var tagged_npc_count: int = 0

var _visual_root: Node3D = null
var _planted_model_root: Node3D = null
var _mount_bracket_mesh: MeshInstance3D = null
var _scan_timer: float = 0.25


func _ready() -> void:
	add_to_group("micro_camera")
	add_to_group("interactable")
	add_to_group("pingable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = 0
	_ensure_nodes()
	_refresh_visual_state()


func _physics_process(delta: float) -> void:
	if not is_planted:
		return
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = 1.25
		perform_passive_recon_scan()


func get_interaction_prompt(_player: Node = null) -> String:
	if not is_planted:
		return "[E] Gắn Camera Siêu Nhỏ do thám %s (%s)" % [mount_label_vi, house_id]
	var intel_tail: String = (" — " + latest_house_intel_summary) if not latest_house_intel_summary.is_empty() else ""
	return "[E] Xem Tình Báo Camera (%s)%s  |  [F] Thu hồi Camera" % [house_id, intel_tail]


func interact(player: Node = null) -> bool:
	if not is_planted:
		return try_plant_from_player(player)
	perform_passive_recon_scan()
	if player != null and player.has_method("notify_message"):
		var msg: String = (
			"Camera Do Thám [%s]: %s" % [house_id, latest_house_intel_summary]
			if not latest_house_intel_summary.is_empty()
			else "Camera Do Thám [%s] đang trực tuyến — Đã quét %d mục tiêu!" % [house_id, tagged_npc_count]
		)
		player.call("notify_message", msg)
	return true


func use_utility(player: Node = null) -> bool:
	if not is_planted:
		return false
	return try_retrieve_to_player(player)


func try_plant_from_player(player: Node) -> bool:
	if is_planted or player == null or not is_instance_valid(player):
		return false
	var peer_id: int = int(player.get("peer_id")) if ("peer_id" in player) else 1
	if not _consume_player_micro_camera(player, peer_id):
		if player.has_method("notify_message"):
			player.call("notify_message", "Cần trang bị Camera Siêu Nhỏ ($90) trên thanh Hotbar để gắn!")
		return false
	return plant_camera_authoritative(peer_id, player)


func plant_camera_authoritative(peer_id: int = 1, player: Node = null) -> bool:
	if is_planted:
		return true
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_set_planted.rpc_id(1, true, peer_id)
		is_planted = true
		planted_by_peer_id = peer_id
		_refresh_visual_state()
		return true

	is_planted = true
	planted_by_peer_id = peer_id
	_refresh_visual_state()
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "lockpick_tick", pos, -1.5, 0.05, false)
	perform_passive_recon_scan()

	if player != null and player.has_method("notify_message"):
		player.call("notify_message", "Đã gắn Camera Siêu Nhỏ do thám [%s] — Tự động quét lịch trình & dây chuông báo động!" % house_id)

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_planted_state.rpc(true, peer_id)
	micro_camera_planted.emit(house_id, peer_id)
	return true


func try_retrieve_to_player(player: Node) -> bool:
	if not is_planted or player == null or not is_instance_valid(player):
		return false
	var peer_id: int = int(player.get("peer_id")) if ("peer_id" in player) else 1
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_retrieve_camera.rpc_id(1, peer_id)
		return true
	return _retrieve_camera_authoritative(peer_id, player)


func _retrieve_camera_authoritative(peer_id: int, player: Node = null) -> bool:
	if not is_planted:
		return false
	var ply: Node = player if (player != null and is_instance_valid(player)) else ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	var added: bool = false
	if ply != null and ply.has_method("try_add_item_id_to_hotbar"):
		added = bool(ply.call("try_add_item_id_to_hotbar", "micro_camera"))
	elif pps != null and pps.has_method("add_hotbar_item"):
		added = int(pps.call("add_hotbar_item", peer_id, "micro_camera")) >= 0
	if not added:
		if ply != null and ply.has_method("notify_message"):
			ply.call("notify_message", "Thanh Hotbar đã đầy — Không thể thu hồi Camera Siêu Nhỏ!")
		return false

	is_planted = false
	_refresh_visual_state()
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "pocket_stash", pos, -1.5, 0.05, false)
	if ply != null and ply.has_method("notify_message"):
		ply.call("notify_message", "Đã thu hồi Camera Siêu Nhỏ về thanh Hotbar!")
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_planted_state.rpc(false, peer_id)
	micro_camera_retrieved.emit(house_id, peer_id)
	if is_dynamic_wall_plant and is_inside_tree():
		queue_free()
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_retrieve_camera(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		var pid: int = sender if sender > 0 else requester_peer_id
		var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
		_retrieve_camera_authoritative(pid, ply)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_set_planted(planted_now: bool, requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		var pid: int = sender if sender > 0 else requester_peer_id
		if planted_now:
			plant_camera_authoritative(pid, null)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_planted_state(planted_now: bool, peer_id: int) -> void:
	is_planted = planted_now
	planted_by_peer_id = peer_id
	_refresh_visual_state()
	if planted_now:
		perform_passive_recon_scan()


func _has_optical_los(from_pt: Vector3, to_pt: Vector3, target_node: Node = null) -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return true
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
			return true
		var col: Variant = hit.get("collider")
		if col is Node and ((col as Node) is CuttableGlass3D or (col as Node).is_in_group("cuttable_glass")) and col is CollisionObject3D:
			excl.append((col as CollisionObject3D).get_rid())
			continue
		return false
	return false


func perform_passive_recon_scan() -> int:
	if not is_planted or not is_inside_tree() or get_tree() == null:
		return 0
	var fwd: Vector3 = -global_transform.basis.z.normalized()
	if fwd.length_squared() < 0.001:
		fwd = Vector3.FORWARD
	var lens_origin: Vector3 = global_position + fwd * 0.08 + Vector3(0.0, 0.04, 0.0)
	var min_dot: float = cos(deg_to_rad(clampf(scan_half_angle_deg, 25.0, 88.0)))
	var count_now: int = 0
	var first_summary: String = ""
	var intel_dict: Dictionary = {"house_id": house_id, "source": "micro_camera"}

	for grp: String in ["npc", "guard_dog"]:
		for n: Node in get_tree().get_nodes_in_group(grp):
			if not (n is Node3D) or not is_instance_valid(n) or not (n as Node3D).is_inside_tree():
				continue
			var n_pos: Vector3 = (n as Node3D).global_position + Vector3(0.0, 1.15, 0.0)
			var delta_v: Vector3 = n_pos - lens_origin
			var dist: float = delta_v.length()
			if dist > scan_range_m or dist < 0.05:
				continue
			if fwd.dot(delta_v / dist) < min_dot:
				continue
			if not _has_optical_los(lens_origin, n_pos, n):
				continue
			count_now += 1
			if n.has_method("apply_ping_highlight"):
				n.call("apply_ping_highlight", 6.0)
			if first_summary.is_empty() and n.has_method("get_routine_intel_summary"):
				var sum_v: Variant = n.call("get_routine_intel_summary")
				if sum_v is Dictionary and not (sum_v as Dictionary).is_empty():
					var sd: Dictionary = sum_v as Dictionary
					first_summary = str(sd.get("routine_summary", sd.get("summary_line_vi", "")))
					intel_dict["resident_routine"] = first_summary
					intel_dict["pocket_intel_vi"] = str(sd.get("pocket_intel_vi", ""))

	# Only reveal SmartAlarmBox3D wire colors within forward optical cone & unobstructed LOS (0 brick-wall X-Ray!)
	for ab: Node in get_tree().get_nodes_in_group("smart_alarm_box"):
		if ab is Node3D and is_instance_valid(ab) and (ab as Node3D).is_inside_tree():
			var ab_pt: Vector3 = (ab as Node3D).global_position + Vector3(0.0, 0.12, 0.0)
			var ab_delta: Vector3 = ab_pt - lens_origin
			var ab_dist: float = ab_delta.length()
			if ab_dist > scan_range_m + 3.0 or ab_dist < 0.05:
				continue
			if fwd.dot(ab_delta / ab_dist) < min_dot:
				continue
			if not _has_optical_los(lens_origin, ab_pt, ab):
				continue
			if ab.has_method("reveal_correct_wire"):
				ab.call("reveal_correct_wire", planted_by_peer_id if planted_by_peer_id > 0 else 1)
			if ab.has_method("get_correct_wire_name_vi"):
				var w_name: String = str(ab.call("get_correct_wire_name_vi"))
				intel_dict["safe_wire_name_vi"] = w_name
				if first_summary.is_empty():
					first_summary = "Dây báo động an toàn: %s" % w_name
				else:
					first_summary += " | Dây an toàn: %s" % w_name

	tagged_npc_count = count_now
	if not first_summary.is_empty():
		latest_house_intel_summary = first_summary
		micro_camera_intel_updated.emit(house_id, latest_house_intel_summary)

	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("reveal_house_intel") and not house_id.is_empty():
		gs.call("reveal_house_intel", house_id, intel_dict)

	return count_now


func _consume_player_micro_camera(player: Node, peer_id: int) -> bool:
	if player != null and player.has_method("consume_hotbar_item_by_id"):
		if bool(player.call("consume_hotbar_item_by_id", "micro_camera")):
			return true
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null:
		if pps.has_method("has_hotbar_item") and bool(pps.call("has_hotbar_item", peer_id, "micro_camera")):
			if pps.has_method("remove_hotbar_item") and bool(pps.call("remove_hotbar_item", peer_id, "micro_camera")):
				if player != null and player.has_method("refresh_from_profile"):
					player.call("refresh_from_profile")
				return true
		if pps.has_method("get_hotbar_items"):
			var hb_items: Array = pps.call("get_hotbar_items", peer_id) as Array
			for idx: int in range(hb_items.size()):
				if str(hb_items[idx]) == "micro_camera" and pps.has_method("remove_hotbar_item_at"):
					pps.call("remove_hotbar_item_at", peer_id, idx)
					if player != null and player.has_method("refresh_from_profile"):
						player.call("refresh_from_profile")
					return true
	return false


func _refresh_visual_state() -> void:
	if _planted_model_root != null:
		_planted_model_root.visible = is_planted
	if _mount_bracket_mesh != null:
		_mount_bracket_mesh.visible = not is_planted


func _ensure_nodes() -> void:
	var cs: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs == null:
		cs = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		add_child(cs)
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(0.28, 0.28, 0.24)
	cs.shape = bshape

	_visual_root = get_node_or_null("VisualRoot") as Node3D
	if _visual_root == null:
		_visual_root = Node3D.new()
		_visual_root.name = "VisualRoot"
		add_child(_visual_root)

	if _mount_bracket_mesh == null:
		_mount_bracket_mesh = MeshInstance3D.new()
		_mount_bracket_mesh.name = "UnplantedMountBracket"
		var mbm := BoxMesh.new()
		mbm.size = Vector3(0.055, 0.018, 0.055)
		_mount_bracket_mesh.mesh = mbm
		_mount_bracket_mesh.material_override = ModelLoaderHelper.make_flat_material(
			Color(0.16, 0.19, 0.23), 0.58, 0.44
		)
		_visual_root.add_child(_mount_bracket_mesh)

	if _planted_model_root == null:
		_planted_model_root = Node3D.new()
		_planted_model_root.name = "PlantedCameraModel"
		_visual_root.add_child(_planted_model_root)
		var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null(["res://assets/models/tools/micro_camera.glb"])
		if glb_inst != null:
			glb_inst.name = "MicroCameraGLB"
			_planted_model_root.add_child(glb_inst)
		else:
			var cam_box := MeshInstance3D.new()
			cam_box.name = "CamHousingFallback"
			var cbm := BoxMesh.new()
			cbm.size = Vector3(0.08, 0.08, 0.10)
			cam_box.mesh = cbm
			cam_box.material_override = ModelLoaderHelper.make_flat_material(
				Color(0.12, 0.15, 0.19), 0.55, 0.34, Color(0.04, 0.28, 0.16)
			)
			_planted_model_root.add_child(cam_box)
