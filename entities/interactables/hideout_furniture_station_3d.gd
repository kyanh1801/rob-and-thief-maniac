class_name HideoutFurnitureStation3D
extends StaticBody3D

## Physical Hideout Stat-Boosting Furniture Upgrade Station:
## - upgrade_type == "bed" ("hideout_bunk_bed.glb"): Lv1 ($180 -> +20 Max HP), Lv2 ($320 -> +40 Max HP)
## - upgrade_type == "conditioning" ("hideout_ac_trainer.glb"): Lv1 ($190 -> +25 Stamina / +5% Speed), Lv2 ($340 -> +50 Stamina / +10% Speed)

signal furniture_upgraded(upgrade_type: String, new_level: int, peer_id: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1

const BED_COSTS: Array[int] = [180, 320]
const CONDITIONING_COSTS: Array[int] = [190, 340]

@export_enum("bed", "conditioning") var upgrade_type: String = "bed"
@export var station_title_vi: String = ""

var _tier_pips: Array[MeshInstance3D] = []

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


func _ready() -> void:
	add_to_group("hideout_furniture_station")
	add_to_group("interactable")
	collision_layer = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL
	_ensure_nodes_and_visuals()
	_refresh_tier_pip_visuals()


func get_station_label() -> String:
	if not station_title_vi.is_empty():
		return station_title_vi
	return "Giường Tầng Hồi Sức Đội" if upgrade_type == "bed" else "Trạm Thể Lực & Điều Hòa Gió"


func get_current_level() -> int:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null:
		if upgrade_type == "bed" and "hideout_bed_lv" in gs:
			return clampi(int(gs.get("hideout_bed_lv")), 0, 2)
		if upgrade_type == "conditioning" and "hideout_conditioning_lv" in gs:
			return clampi(int(gs.get("hideout_conditioning_lv")), 0, 2)
		if gs.has_method("get_hideout_furniture_level"):
			return clampi(int(gs.call("get_hideout_furniture_level", upgrade_type)), 0, 2)
	return 0


func get_next_upgrade_cost() -> int:
	var lv: int = get_current_level()
	if lv >= 2:
		return 0
	return BED_COSTS[lv] if upgrade_type == "bed" else CONDITIONING_COSTS[lv]


func get_interaction_prompt(_player: Node = null) -> String:
	var lv: int = get_current_level()
	var title: String = get_station_label()
	if lv >= 2:
		if upgrade_type == "bed":
			return "%s [CẤP TỐI ĐA 2/2: +40 Máu Tối Đa Toàn Đội]" % title
		return "%s [CẤP TỐI ĐA 2/2: +50 Thể Lực & +10%% Tốc Chạy]" % title

	var cost: int = get_next_upgrade_cost()
	var next_lv: int = lv + 1
	if upgrade_type == "bed":
		var hp_bonus: int = 20 * next_lv
		return "[E] Nâng cấp %s Cấp %d/2 ($%d — +%d Máu Tối Đa)" % [title, next_lv, cost, hp_bonus]
	var stam_bonus: int = 25 * next_lv
	var spd_bonus: int = 5 * next_lv
	return "[E] Nâng cấp %s Cấp %d/2 ($%d — +%d Thể Lực & +%d%% Tốc Độ)" % [title, next_lv, cost, stam_bonus, spd_bonus]


func interact(player: Node = null) -> bool:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var res: Dictionary = try_purchase_upgrade(peer_id)
	var ok: bool = bool(res.get("ok", false))
	if player != null and player.has_method("notify_message"):
		var msg: String = str(res.get("message", ""))
		if not msg.is_empty():
			player.call("notify_message", msg)
	return ok


func try_purchase_upgrade(peer_id: int = 1) -> Dictionary:
	var cur_lv: int = get_current_level()
	if cur_lv >= 2:
		return {"ok": false, "level": cur_lv, "message": "%s đã đạt Cấp tối đa (2/2)!" % get_station_label()}

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		var pps_cli: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
		var cost_cli: int = get_next_upgrade_cost()
		if pps_cli != null and pps_cli.has_method("get_wallet_cash") and int(pps_cli.call("get_wallet_cash", peer_id)) < cost_cli:
			ModelLoaderHelper.play_sfx_ui(self, "pos_denied", -3.0)
			return {"ok": false, "level": cur_lv, "message": "Không đủ $%d trong Ví Riêng để nâng cấp %s!" % [cost_cli, get_station_label()]}
		_rpc_request_furniture_upgrade.rpc_id(1, peer_id)
		return {"ok": true, "level": cur_lv + 1, "message": "Đang nâng cấp %s..." % get_station_label()}

	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	var ok: bool = false
	var new_lv: int = cur_lv
	var msg: String = ""

	if gs != null and gs.has_method("upgrade_hideout_furniture"):
		var ret: Variant = gs.call("upgrade_hideout_furniture", peer_id, upgrade_type)
		if ret is Dictionary:
			var rd: Dictionary = ret as Dictionary
			ok = bool(rd.get("ok", false))
			new_lv = int(rd.get("level", get_current_level()))
			msg = str(rd.get("message", rd.get("reason", "")))
		elif typeof(ret) == TYPE_BOOL:
			ok = bool(ret)
			new_lv = get_current_level()
	elif gs != null:
		var cost: int = get_next_upgrade_cost()
		var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
		if pps != null and pps.has_method("spend_wallet_cash") and bool(pps.call("spend_wallet_cash", peer_id, cost)):
			new_lv = mini(cur_lv + 1, 2)
			if upgrade_type == "bed" and "hideout_bed_lv" in gs:
				gs.set("hideout_bed_lv", new_lv)
			elif upgrade_type == "conditioning" and "hideout_conditioning_lv" in gs:
				gs.set("hideout_conditioning_lv", new_lv)
			ok = true
		else:
			msg = "Không đủ $%d trong Ví Riêng!" % cost

	if not ok:
		ModelLoaderHelper.play_sfx_ui(self, "pos_denied", -3.0)
		if msg.is_empty():
			msg = "Không đủ tiền mặt trong Ví Riêng để nâng cấp %s!" % get_station_label()
		return {"ok": false, "level": cur_lv, "message": msg}

	_apply_upgraded_feedback_local(new_lv, peer_id)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_furniture_upgraded.rpc(new_lv, peer_id)

	if msg.is_empty():
		msg = "Đã nâng cấp %s lên Cấp %d/2!" % [get_station_label(), new_lv]
	return {"ok": true, "level": new_lv, "message": msg}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_furniture_upgrade(requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	try_purchase_upgrade(sender if sender > 0 else requester_peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_furniture_upgraded(new_lv: int, peer_id: int) -> void:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null:
		if upgrade_type == "bed" and "hideout_bed_lv" in gs:
			gs.set("hideout_bed_lv", new_lv)
		elif upgrade_type == "conditioning" and "hideout_conditioning_lv" in gs:
			gs.set("hideout_conditioning_lv", new_lv)
	_apply_upgraded_feedback_local(new_lv, peer_id)


func _apply_upgraded_feedback_local(new_lv: int, peer_id: int) -> void:
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "wrench_repair", pos, -0.5, 0.05, true)
	ModelLoaderHelper.play_sfx_ui(self, "cash_lever", -2.0)
	_refresh_tier_pip_visuals()
	if is_inside_tree() and get_tree() != null:
		for ply: Node in get_tree().get_nodes_in_group("players"):
			if ply != null and is_instance_valid(ply) and ply.has_method("refresh_from_profile"):
				ply.call("refresh_from_profile")
	furniture_upgraded.emit(upgrade_type, new_lv, peer_id)


func _refresh_tier_pip_visuals() -> void:
	var lv: int = get_current_level()
	for i: int in range(_tier_pips.size()):
		var pip: MeshInstance3D = _tier_pips[i]
		if pip == null or not is_instance_valid(pip):
			continue
		var active: bool = (lv >= i + 1)
		var col: Color = Color(0.28, 0.92, 0.56) if active else Color(0.16, 0.18, 0.23)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = col
		mat.metallic = 0.25
		mat.roughness = 0.35
		if active:
			mat.emission_enabled = true
			mat.emission = Color(0.16, 0.68, 0.38)
			mat.emission_energy_multiplier = 0.72
		pip.material_override = mat


func _ensure_nodes_and_visuals() -> void:
	var is_bed: bool = (upgrade_type == "bed")
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.22, 1.65, 2.08) if is_bed else Vector3(1.46, 1.85, 0.78)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, box.size.y * 0.5, 0.0)
		add_child(collision_shape)
	elif collision_shape.shape is BoxShape3D:
		var dup_box := (collision_shape.shape as BoxShape3D).duplicate() as BoxShape3D
		dup_box.size = Vector3(1.22, 1.65, 2.08) if is_bed else Vector3(1.46, 1.85, 0.78)
		collision_shape.shape = dup_box
		collision_shape.position = Vector3(0.0, dup_box.size.y * 0.5, 0.0)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if visual_root.get_child_count() == 0:
		var glb_path: String = (
			"res://assets/models/props/hideout_bunk_bed.glb"
			if is_bed
			else "res://assets/models/props/hideout_ac_trainer.glb"
		)
		var inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([glb_path])
		if inst != null:
			inst.name = "FurnitureGLB"
			visual_root.add_child(inst)
		else:
			_build_procedural_fallback(is_bed)

	if _tier_pips.is_empty():
		var badge_plate := MeshInstance3D.new()
		badge_plate.name = "TierBadgePlate"
		var bp_mesh := BoxMesh.new()
		bp_mesh.size = Vector3(0.06, 0.26, 0.08) if is_bed else Vector3(0.08, 0.24, 0.03)
		badge_plate.mesh = bp_mesh
		# Bed: welded 0.00m flush onto front-right steel post (+0.54, -1.00) of hideout_bunk_bed.glb!
		# Conditioning: welded 0.00m flush onto -Z front face of right vertical steel upright (+0.68, +0.32, thickness 0.07) of hideout_ac_trainer.glb!
		badge_plate.position = Vector3(0.56, 1.18, -1.00) if is_bed else Vector3(0.68, 1.20, 0.28)
		badge_plate.material_override = ModelLoaderHelper.make_flat_material(Color(0.11, 0.13, 0.16), 0.72, 0.34)
		visual_root.add_child(badge_plate)

		var pip_mesh := BoxMesh.new()
		pip_mesh.size = Vector3(0.072, 0.065, 0.052) if is_bed else Vector3(0.056, 0.064, 0.036)
		for idx: int in range(2):
			var pip := MeshInstance3D.new()
			pip.name = "TierPip_%d" % (idx + 1)
			pip.mesh = pip_mesh
			if is_bed:
				pip.position = Vector3(0.56, 1.12 + float(idx) * 0.12, -1.00)
			else:
				pip.position = Vector3(0.68, 1.14 + float(idx) * 0.11, 0.272)
			visual_root.add_child(pip)
			_tier_pips.append(pip)


func _build_procedural_fallback(is_bed: bool) -> void:
	var frame_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.22, 0.25, 0.30), 0.65, 0.42)
	if is_bed:
		var mattress_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.24, 0.42, 0.62), 0.05, 0.85)
		var frame := MeshInstance3D.new()
		frame.name = "BedFrame"
		var fm := BoxMesh.new()
		fm.size = Vector3(1.12, 1.52, 1.98)
		frame.mesh = fm
		frame.position = Vector3(0.0, 0.76, 0.0)
		frame.material_override = frame_mat
		visual_root.add_child(frame)

		var mat_lower := MeshInstance3D.new()
		var mm := BoxMesh.new()
		mm.size = Vector3(1.04, 0.18, 1.88)
		mat_lower.mesh = mm
		mat_lower.position = Vector3(0.0, 0.45, 0.0)
		mat_lower.material_override = mattress_mat
		visual_root.add_child(mat_lower)
	else:
		var accent_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.20, 0.64, 0.78), 0.35, 0.45)
		var rack := MeshInstance3D.new()
		rack.name = "GymRackBody"
		var rm := BoxMesh.new()
		rm.size = Vector3(1.36, 1.75, 0.68)
		rack.mesh = rm
		rack.position = Vector3(0.0, 0.875, 0.0)
		rack.material_override = frame_mat
		visual_root.add_child(rack)

		var fan_unit := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(0.92, 0.34, 0.42)
		fan_unit.mesh = cm
		fan_unit.position = Vector3(0.0, 1.48, 0.14)
		fan_unit.material_override = accent_mat
		visual_root.add_child(fan_unit)
