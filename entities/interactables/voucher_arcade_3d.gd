class_name VoucherArcade3D
extends StaticBody3D

## Hideout Voucher Arcade Cabinet ("voucher_arcade.glb").
## Spins 1 of 3 active daily heist perks ("police_bribe_shield", "ghost_soles", "golden_fence")
## by consuming 1 stolen "arcade_voucher" from Hotbar OR spending $120 cash!

signal arcade_perk_rolled(perk_id: String, peer_id: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1

const PERK_TITLES_VI: Dictionary = {
	"police_bribe_shield": "Lá Chắn Hối Lộ (Tự hủy 1 Sao Truy Nã đầu tiên)",
	"ghost_soles": "Đế Giày Bóng Ma (-50% bán kính tiếng chạy)",
	"golden_fence": "Đầu Nậu Vàng (+$90 Thưởng Ẩn Thân cuối đêm)",
}

@export var cash_spin_cost: int = 120
@export var display_name_vi: String = "Thùng Máy Arcade Đổi Vé Perk"

var _crt_light: OmniLight3D = null
var _crt_mesh: MeshInstance3D = null
var _pulse_phase: float = 0.0

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


func _ready() -> void:
	add_to_group("voucher_arcade")
	add_to_group("interactable")
	collision_layer = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL
	_ensure_nodes_and_visuals()
	_refresh_screen_tint()


func _process(delta: float) -> void:
	_pulse_phase = fmod(_pulse_phase + delta * 2.6, TAU)
	if _crt_light != null:
		var has_perk: bool = not get_active_daily_perk().is_empty()
		_crt_light.light_energy = (0.72 if has_perk else 0.48) + 0.06 * sin(_pulse_phase)


func get_active_daily_perk() -> String:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and "active_daily_perk" in gs:
		return str(gs.get("active_daily_perk"))
	return ""


func get_perk_display_vi(perk_id: String) -> String:
	return str(PERK_TITLES_VI.get(perk_id, perk_id))


func get_interaction_prompt(player: Node = null) -> String:
	var cur_perk: String = get_active_daily_perk()
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	var has_voucher: bool = (
		pps != null
		and pps.has_method("has_hotbar_item")
		and bool(pps.call("has_hotbar_item", peer_id, "arcade_voucher"))
	)
	if not cur_perk.is_empty():
		var cost_tag: String = "Vé Arcade" if has_voucher else ("$%d" % cash_spin_cost)
		return "[E] Đổi Perk Đêm Nay (%s) — Hiện tại: %s" % [cost_tag, get_perk_display_vi(cur_perk)]
	if has_voucher:
		return "[E] Đút Vé Arcade quay Perk Đêm Nay (Miễn phí bằng Vé)"
	return "[E] Quay Thùng Máy Arcade nhận Perk Đêm Nay ($%d hoặc dùng Vé Arcade)" % cash_spin_cost


func interact(player: Node = null) -> bool:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var res: Dictionary = try_spin_arcade(peer_id)
	var ok: bool = bool(res.get("ok", false))
	if player != null and player.has_method("notify_message"):
		var msg: String = str(res.get("message", ""))
		if not msg.is_empty():
			player.call("notify_message", msg)
	return ok


func try_spin_arcade(peer_id: int = 1, forced_perk_id: String = "") -> Dictionary:
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_spin_arcade.rpc_id(1, peer_id)
		return {"ok": true, "perk": "", "perk_id": "", "message": "Đang quay Thùng Máy Arcade..."}

	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	var ok: bool = false
	var rolled_perk: String = ""
	var msg: String = ""

	if gs != null and gs.has_method("roll_voucher_arcade_perk"):
		var ret: Variant = gs.call("roll_voucher_arcade_perk", peer_id, forced_perk_id)
		if ret is Dictionary:
			var rd: Dictionary = ret as Dictionary
			ok = bool(rd.get("ok", rd.get("success", false)))
			rolled_perk = str(rd.get("perk_id", rd.get("perk", get_active_daily_perk())))
			msg = str(rd.get("message", rd.get("reason", "")))
		elif typeof(ret) == TYPE_STRING and not String(ret).is_empty():
			rolled_perk = String(ret)
			ok = true
	elif gs != null:
		var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
		var paid: bool = false
		if pps != null and pps.has_method("has_hotbar_item") and bool(pps.call("has_hotbar_item", peer_id, "arcade_voucher")):
			paid = bool(pps.call("remove_hotbar_item", peer_id, "arcade_voucher"))
		elif pps != null and pps.has_method("spend_wallet_cash"):
			paid = bool(pps.call("spend_wallet_cash", peer_id, cash_spin_cost))
		if paid:
			var pool: Array[String] = ["police_bribe_shield", "ghost_soles", "golden_fence"]
			rolled_perk = forced_perk_id if pool.has(forced_perk_id) else pool[randi() % pool.size()]
			if "active_daily_perk" in gs:
				gs.set("active_daily_perk", rolled_perk)
			ok = true

	if not ok or rolled_perk.is_empty():
		ModelLoaderHelper.play_sfx_ui(self, "pos_denied", -3.0)
		if msg.is_empty() or msg == "insufficient_funds":
			msg = "Cần 1 Vé Arcade trong túi hoặc $%d Ví Riêng để quay Perk!" % cash_spin_cost
		return {"ok": false, "perk": "", "perk_id": "", "message": msg}

	_apply_arcade_rolled_local(rolled_perk, peer_id)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_arcade_perk.rpc(rolled_perk, peer_id)

	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	if ply != null and ply.has_method("refresh_from_profile"):
		ply.call("refresh_from_profile")

	var final_msg: String = "TRÚNG PERK ĐÊM NAY: %s!" % get_perk_display_vi(rolled_perk)
	return {"ok": true, "perk": rolled_perk, "perk_id": rolled_perk, "message": final_msg}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_spin_arcade(requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	try_spin_arcade(sender if sender > 0 else requester_peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_arcade_perk(rolled_perk: String, peer_id: int) -> void:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and "active_daily_perk" in gs:
		gs.set("active_daily_perk", rolled_perk)
	_apply_arcade_rolled_local(rolled_perk, peer_id)


func _apply_arcade_rolled_local(rolled_perk: String, peer_id: int) -> void:
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "arcade_jingle", pos, 0.0, 0.03, true)
	_refresh_screen_tint()
	arcade_perk_rolled.emit(rolled_perk, peer_id)


func _refresh_screen_tint() -> void:
	var cur_perk: String = get_active_daily_perk()
	var col: Color = Color(0.24, 0.90, 0.96)
	if cur_perk == "golden_fence":
		col = Color(1.0, 0.82, 0.24)
	elif cur_perk == "police_bribe_shield":
		col = Color(0.32, 0.98, 0.56)
	elif cur_perk == "ghost_soles":
		col = Color(0.66, 0.46, 1.0)
	if _crt_light != null:
		_crt_light.light_color = col
	if _crt_mesh != null:
		var crt_mat := StandardMaterial3D.new()
		crt_mat.albedo_color = col * 0.78
		crt_mat.metallic = 0.08
		crt_mat.roughness = 0.28
		crt_mat.emission_enabled = true
		crt_mat.emission = col * 0.62
		crt_mat.emission_energy_multiplier = 0.76
		_crt_mesh.material_override = crt_mat


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.86, 1.88, 0.82)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, 0.94, 0.0)
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if visual_root.get_child_count() == 0:
		var glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/voucher_arcade.glb"
		])
		if glb != null:
			glb.name = "ArcadeGLB"
			visual_root.add_child(glb)
		else:
			_build_procedural_fallback()

	_crt_mesh = visual_root.find_child("CRTGlass", true, false) as MeshInstance3D
	_clamp_arcade_emission_recursive(visual_root, 0.80)
	if _crt_light == null:
		_crt_light = get_node_or_null("ArcadeCRTLight") as OmniLight3D
		if _crt_light == null:
			_crt_light = OmniLight3D.new()
			_crt_light.name = "ArcadeCRTLight"
			_crt_light.position = Vector3(0.0, 1.34, 0.48)
			_crt_light.light_color = Color(0.24, 0.90, 0.96)
			_crt_light.light_energy = 0.52
			_crt_light.omni_range = 2.8
			_crt_light.shadow_enabled = false
			_crt_light.distance_fade_enabled = true
			_crt_light.distance_fade_begin = 22.0
			_crt_light.distance_fade_length = 8.0
			add_child(_crt_light)


func _clamp_arcade_emission_recursive(node: Node, max_energy: float) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.material_override is StandardMaterial3D:
			var mo: StandardMaterial3D = mi.material_override as StandardMaterial3D
			if mo.emission_enabled and mo.emission_energy_multiplier > max_energy:
				mo.emission_energy_multiplier = max_energy
		elif mi.mesh != null:
			for s_idx: int in range(mi.mesh.get_surface_count()):
				var sm: Material = mi.get_surface_override_material(s_idx)
				if sm == null:
					sm = mi.mesh.surface_get_material(s_idx)
				if sm is StandardMaterial3D:
					var smat: StandardMaterial3D = sm as StandardMaterial3D
					if smat.emission_enabled and smat.emission_energy_multiplier > max_energy:
						smat.emission_energy_multiplier = max_energy
	for ch: Node in node.get_children():
		_clamp_arcade_emission_recursive(ch, max_energy)


func _build_procedural_fallback() -> void:
	var cab_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.14, 0.16, 0.24), 0.35, 0.55)
	var trim_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.92, 0.68, 0.18), 0.65, 0.32)

	var body := MeshInstance3D.new()
	body.name = "ArcadeCabinet"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.80, 1.82, 0.74)
	body.mesh = bm
	body.position = Vector3(0.0, 0.91, 0.0)
	body.material_override = cab_mat
	visual_root.add_child(body)

	var crt := MeshInstance3D.new()
	crt.name = "CRTGlass"
	var sm := BoxMesh.new()
	sm.size = Vector3(0.58, 0.44, 0.04)
	crt.mesh = sm
	crt.position = Vector3(0.0, 1.32, 0.37)
	crt.rotation_degrees.x = -12.0
	visual_root.add_child(crt)

	var marquee := MeshInstance3D.new()
	var mm := BoxMesh.new()
	mm.size = Vector3(0.76, 0.16, 0.06)
	marquee.mesh = mm
	marquee.position = Vector3(0.0, 1.72, 0.37)
	marquee.material_override = trim_mat
	visual_root.add_child(marquee)
