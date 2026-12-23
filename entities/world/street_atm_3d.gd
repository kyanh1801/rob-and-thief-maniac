class_name StreetATM3D
extends StaticBody3D

## Season 6 Pkg 3: Roadside 24H Street ATM Kiosk.
## Two criminal paths:
##   - [E] Silent Pulse-Skim (requires HackerDeck or hacker_lv >= 1): opens 3-pulse waveform minigame ->
##     silent $240-$360 payout (+ auto-cashes held stolen Bank Card balance!). 2nd fail trips 22m siren + +1 Star!
##   - [F] (or [E] holding crowbar/blowtorch) Loud Cassette Pry: rips out physical "atm_cash_cassette"
##     ($280 stolen WorldItem3D) while tripping 22m siren + +1 Wanted Star!
## All lights enforce Frame-0 distance_fade_enabled = true (begin 20m, length 6m).

signal atm_skimmed(payout: int, card_bonus: int, peer_id: int)
signal atm_skim_failed(strikes: int, alarm_tripped: bool, peer_id: int)
signal atm_pried_open(spawned_cassette: WorldItem3D, peer_id: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var atm_id: String = "street_atm_1"
@export var min_skim_payout: int = 240
@export var max_skim_payout: int = 360

var is_depleted: bool = false
var is_pried_open: bool = false
var is_alarm_ringing: bool = false
var skim_fail_strikes: int = 0

var _visual_root: Node3D = null
var _screen_light: OmniLight3D = null
var _cassette_seq: int = 0


func _ready() -> void:
	add_to_group("street_atm")
	add_to_group("interactable")
	add_to_group("pingable")
	collision_layer = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL
	_ensure_nodes()
	_update_screen_light()


func get_interaction_prompt(player: Node = null) -> String:
	if is_depleted:
		if is_pried_open:
			return "Cây ATM Đường Phố (Hộc tiền đã bị cạy tung)"
		return "Cây ATM Đường Phố (Đã rút cạn bộ nhớ giao dịch)"

	var held_tool: String = _get_player_active_item_id(player)
	if held_tool in ["crowbar", "blowtorch"]:
		return "[E] Cạy tung Hộc Tiền ATM ($280 — BÁO ĐỘNG 22M +1 SAO)  |  [F] Cạy nóng"
	return "[E] Gắn Skimmer Rút Tiền Êm ($%d-$%d — Cần Máy Tính Hacker)  |  [F] Cạy Hộc Tiền ($280, Báo động)" % [
		min_skim_payout,
		max_skim_payout,
	]


func interact(player: Node = null) -> bool:
	if is_depleted:
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var held_tool: String = _get_player_active_item_id(player)
	if held_tool in ["crowbar", "blowtorch"]:
		return try_loud_pry_atm(peer_id, player) != null

	if not _can_player_skim_atm(player, peer_id):
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Cần Máy Tính Hacker (hoặc Kỹ năng Hacker Cấp 1) để Skim êm — Hoặc cầm Xà Beng / Đèn Khò nhấn [F] cạy nóng!")
		return false

	var is_live: bool = (player != null and "_is_live_input_interaction" in player and bool(player.get("_is_live_input_interaction")))
	if is_live and is_inside_tree() and get_tree() != null:
		var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
		if mg != null and _open_atm_minigame_on_host(mg, peer_id):
			return true

	return complete_atm_skim_from_minigame(peer_id) > 0


func use_utility(player: Node = null) -> bool:
	if is_depleted:
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	return try_loud_pry_atm(peer_id, player) != null


func _open_atm_minigame_on_host(mg: Node, peer_id: int) -> bool:
	for fn_name: String in ["open_street_atm_minigame", "open_atm_skimmer_minigame", "start_street_atm_minigame"]:
		if mg.has_method(fn_name):
			var argc: int = ModelLoaderHelper.get_cached_method_arg_count(mg, fn_name)
			if argc >= 2:
				mg.call(fn_name, self, peer_id)
			elif argc == 1:
				mg.call(fn_name, self)
			else:
				mg.call(fn_name)
			return true
	return false


func complete_atm_skim(peer_id: int = 1) -> int:
	return complete_atm_skim_from_minigame(peer_id)


func complete_atm_skim_from_minigame(peer_id: int = 1) -> int:
	if is_depleted:
		return 0
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_complete_skim.rpc_id(1, peer_id)
		return min_skim_payout

	is_depleted = true
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	var base_cash: int = randi_range(mini(min_skim_payout, max_skim_payout), maxi(min_skim_payout, max_skim_payout))
	var card_bonus: int = _try_cash_out_player_stolen_card(ply, peer_id)
	var total_payout: int = base_cash + card_bonus

	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "decoder_lock", pos, -1.0, 0.04, true)
	ModelLoaderHelper.play_sfx_3d(self, "cash_lever", pos, -1.5, 0.05, true)
	ModelLoaderHelper.process_loot_sale(self, total_payout)
	ModelLoaderHelper.record_heist_stat(self, "atms_skimmed", 1.0)
	_update_screen_light()

	if ply != null and ply.has_method("notify_message"):
		if card_bonus > 0:
			ply.call("notify_message", "ATM Skimmer thành công (+Rửa Thẻ Ngân Hàng): +$%d êm thấm (0 tiếng ồn)!" % total_payout)
		else:
			ply.call("notify_message", "ATM Skimmer thành công: +$%d tiền mặt êm thấm (0 tiếng ồn)!" % total_payout)

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_atm_state.rpc(true, false, is_alarm_ringing)
	atm_skimmed.emit(total_payout, card_bonus, peer_id)
	return total_payout


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_complete_skim(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		complete_atm_skim_from_minigame(sender if sender > 0 else requester_peer_id)


func on_atm_skim_failed(peer_id: int = 1) -> void:
	fail_atm_skim_from_minigame(peer_id, true)


func fail_atm_skim_from_minigame(peer_id: int = 1, force_alarm: bool = true) -> void:
	if is_depleted:
		return
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_fail_skim.rpc_id(1, peer_id, force_alarm)
		return

	skim_fail_strikes += 1
	var trip_now: bool = force_alarm or (skim_fail_strikes >= 2)
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	if trip_now and not is_alarm_ringing:
		_trigger_atm_tamper_alarm(peer_id, "atm_skimmer_tamper")
		if ply != null and ply.has_method("notify_message"):
			ply.call("notify_message", "ATM PHÁT HIỆN XÂM NHẬP! Còi báo động hú vang (+1 Sao Truy Nã)!")
	elif ply != null and ply.has_method("notify_message"):
		ply.call("notify_message", "Lệch xung Skimmer (%d/2) — Lỗi thêm 1 lần nữa sẽ hú còi báo động!" % skim_fail_strikes)

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_atm_state.rpc(is_depleted, is_pried_open, is_alarm_ringing)
	atm_skim_failed.emit(skim_fail_strikes, trip_now, peer_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_fail_skim(requester_peer_id: int, force_alarm: bool) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		fail_atm_skim_from_minigame(sender if sender > 0 else requester_peer_id, force_alarm)


func try_loud_pry_atm(peer_id: int = 1, player: Node = null) -> WorldItem3D:
	if is_depleted:
		return null
	var ply: Node = player if (player != null and is_instance_valid(player)) else ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	if ply != null and not _player_has_pry_tool(ply, peer_id):
		if ply.has_method("notify_message"):
			ply.call("notify_message", "Cần Xà Beng hoặc Đèn Khò trên thanh Hotbar để cạy tung Hộc Tiền ATM!")
		return null

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_loud_pry.rpc_id(1, peer_id)
		return null

	is_depleted = true
	is_pried_open = true
	_trigger_atm_tamper_alarm(peer_id, "atm_crowbar_pry")

	_cassette_seq += 1
	var node_name: String = "ATMCashCassette_%d_%d" % [peer_id, _cassette_seq]
	var drop_world: Vector3 = to_global(Vector3(0.0, 0.78, -0.68)) if is_inside_tree() else (position + Vector3(0.0, 0.78, -0.68))
	var slot_payload: Dictionary = {
		"item_id": "atm_cash_cassette",
		"base_value": 280,
		"is_stolen_loot": true,
		"brought_before_heist": false,
		"prior_night_extracted": false,
		"condition_pct": 100.0,
		"count": 1,
	}
	var wi: WorldItem3D = _spawn_cassette_local(node_name, slot_payload, drop_world)
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "door_smash", pos, 0.5, 0.05, true)
	_update_screen_light()

	if ply != null and ply.has_method("notify_message"):
		ply.call("notify_message", "Đã cạy tung Hộc Tiền ATM ($280) — Còi báo động vang dội (+1 Sao Truy Nã)!")

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_client_spawn_cassette.rpc(node_name, slot_payload, drop_world)
		_rpc_sync_atm_state.rpc(true, true, true)

	atm_pried_open.emit(wi, peer_id)
	return wi


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_loud_pry(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		var pid: int = sender if sender > 0 else requester_peer_id
		var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
		try_loud_pry_atm(pid, ply)


@rpc("authority", "call_remote", "reliable")
func _rpc_client_spawn_cassette(node_name: String, payload: Dictionary, drop_world: Vector3) -> void:
	_spawn_cassette_local(node_name, payload, drop_world)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_atm_state(depleted_now: bool, pried_now: bool, alarm_now: bool) -> void:
	is_depleted = depleted_now
	is_pried_open = pried_now
	is_alarm_ringing = alarm_now
	_update_screen_light()


func _spawn_cassette_local(node_name: String, payload: Dictionary, drop_world: Vector3) -> WorldItem3D:
	var target_parent: Node = get_parent() if get_parent() != null else self
	var existing: Node = target_parent.get_node_or_null(node_name)
	if existing is WorldItem3D:
		return existing as WorldItem3D
	var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var wi: WorldItem3D = item_ps.instantiate() as WorldItem3D if item_ps != null else WorldItem3D.new()
	wi.name = node_name
	target_parent.add_child(wi)
	if wi.is_inside_tree():
		wi.global_position = drop_world
	else:
		wi.position = drop_world
	wi.configure_from_slot_dict(payload)
	return wi


func _trigger_atm_tamper_alarm(peer_id: int, reason_tag: String) -> void:
	is_alarm_ringing = true
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "security_alarm", pos, 0.5, 0.04, true)
	ModelLoaderHelper.emit_world_noise(self, pos, 22.0, reason_tag, peer_id)
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("add_wanted_stars"):
		gs.call("add_wanted_stars", 1, reason_tag)
	_update_screen_light()


func _try_cash_out_player_stolen_card(player: Node, peer_id: int) -> int:
	if player == null or not is_instance_valid(player):
		return 0
	if "carried_light_item" in player:
		var l_wi: WorldItem3D = player.get("carried_light_item") as WorldItem3D
		if l_wi != null and is_instance_valid(l_wi) and not l_wi.is_sold_or_consumed and ModelLoaderHelper.is_bank_card_item(self, l_wi.item_id):
			var bal: int = l_wi.get_or_roll_card_balance()
			if player.has_method("clear_carried_light_on_consume"):
				player.call("clear_carried_light_on_consume")
			l_wi.consume_and_despawn_authoritative(peer_id, false)
			return maxi(120, bal)

	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null:
		var hb: Array = []
		if pps.has_method("get_hotbar_items"):
			hb = pps.call("get_hotbar_items", peer_id) as Array
		elif pps.has_method("get_hotbar"):
			hb = pps.call("get_hotbar", peer_id) as Array
		for idx: int in range(hb.size()):
			var iid: String = str(hb[idx])
			if not iid.is_empty() and ModelLoaderHelper.is_bank_card_item(self, iid):
				var bal2: int = 220
				if pps.has_method("get_hotbar_slot_meta"):
					var sm: Dictionary = pps.call("get_hotbar_slot_meta", peer_id, idx) as Dictionary
					var hbal0: int = int(sm.get("card_hidden_balance", sm.get("hidden_balance", -1)))
					if hbal0 > 0:
						bal2 = hbal0
				elif pps.has_method("get_hotbar_slot_dict"):
					var sd: Dictionary = pps.call("get_hotbar_slot_dict", peer_id, idx) as Dictionary
					var hbal: int = int(sd.get("card_hidden_balance", -1))
					if hbal > 0:
						bal2 = hbal
				if pps.has_method("remove_hotbar_item_at"):
					pps.call("remove_hotbar_item_at", peer_id, idx)
				elif pps.has_method("consume_hotbar_slot"):
					pps.call("consume_hotbar_slot", peer_id, idx, 1)
				if player.has_method("refresh_from_profile"):
					player.call("refresh_from_profile")
				return maxi(120, bal2)
	return 0


func _can_player_skim_atm(player: Node, peer_id: int) -> bool:
	if ModelLoaderHelper.get_skill_level(self, peer_id, "hacker_lv") >= 1:
		return true
	if _player_has_item_in_hotbar(player, peer_id, ["hacker_deck"]):
		return true
	return false


func _player_has_pry_tool(player: Node, peer_id: int) -> bool:
	return _player_has_item_in_hotbar(player, peer_id, ["crowbar", "blowtorch"])


func _player_has_item_in_hotbar(player: Node, peer_id: int, valid_ids: Array[String]) -> bool:
	var active_id: String = _get_player_active_item_id(player)
	if valid_ids.has(active_id):
		return true
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null:
		if pps.has_method("has_hotbar_item"):
			for vid: String in valid_ids:
				if bool(pps.call("has_hotbar_item", peer_id, vid)):
					return true
		if pps.has_method("get_hotbar_items"):
			var hb_items: Array = pps.call("get_hotbar_items", peer_id) as Array
			for raw_id0: Variant in hb_items:
				if valid_ids.has(str(raw_id0)):
					return true
		elif pps.has_method("get_hotbar"):
			var hb: Array = pps.call("get_hotbar", peer_id) as Array
			for raw_id: Variant in hb:
				if valid_ids.has(str(raw_id)):
					return true
	if player != null and "hotbar_items" in player:
		var p_hb: Variant = player.get("hotbar_items")
		if p_hb is Array:
			for raw_p: Variant in (p_hb as Array):
				if valid_ids.has(str(raw_p)):
					return true
	return false


func _get_player_active_item_id(player: Node) -> String:
	if player == null or not is_instance_valid(player):
		return ""
	if player.has_method("get_equipped_item_id"):
		return str(player.call("get_equipped_item_id")).strip_edges()
	if player.has_method("get_selected_hotbar_item_id"):
		return str(player.call("get_selected_hotbar_item_id")).strip_edges()
	var pid: int = int(player.get("peer_id")) if ("peer_id" in player) else 1
	var idx: int = int(player.get("selected_slot")) if ("selected_slot" in player) else 0
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("get_hotbar_items"):
		var hb: Array = pps.call("get_hotbar_items", pid) as Array
		if idx >= 0 and idx < hb.size():
			return str(hb[idx]).strip_edges()
	return ""


func _update_screen_light() -> void:
	if _screen_light == null or not is_instance_valid(_screen_light):
		return
	if is_alarm_ringing:
		_screen_light.light_color = Color(1.0, 0.20, 0.20)
		_screen_light.light_energy = 0.68
	elif is_depleted:
		_screen_light.light_color = Color(0.26, 0.30, 0.36)
		_screen_light.light_energy = 0.14
	else:
		_screen_light.light_color = Color(0.20, 0.92, 0.72)
		_screen_light.light_energy = 0.48


func _ensure_nodes() -> void:
	var cs: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs == null:
		cs = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		add_child(cs)
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(0.86, 1.74, 0.66)
	cs.shape = bshape
	cs.position = Vector3(0.0, 0.87, 0.0)

	_visual_root = get_node_or_null("VisualRoot") as Node3D
	if _visual_root == null:
		_visual_root = Node3D.new()
		_visual_root.name = "VisualRoot"
		add_child(_visual_root)

	if _visual_root.get_child_count() == 0:
		var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null(["res://assets/models/props/street_atm.glb"])
		if glb_inst != null:
			glb_inst.name = "StreetAtmGLB"
			_visual_root.add_child(glb_inst)
		else:
			_build_procedural_atm(_visual_root)

		# Guardrail #1 / Pillar 1: Frame-0 distance_fade_enabled = true BEFORE add_child!
		_screen_light = OmniLight3D.new()
		_screen_light.name = "AtmScreenGlowLight"
		_screen_light.position = Vector3(0.0, 1.24, -0.44)
		_screen_light.light_color = Color(0.20, 0.92, 0.72)
		_screen_light.light_energy = 0.48
		_screen_light.light_specular = 0.12
		_screen_light.omni_range = 3.2
		_screen_light.shadow_enabled = false
		_screen_light.distance_fade_enabled = true
		_screen_light.distance_fade_begin = 20.0
		_screen_light.distance_fade_length = 6.0
		_visual_root.add_child(_screen_light)


func _build_procedural_atm(parent_node: Node3D) -> void:
	var cabinet_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.14, 0.18, 0.24), 0.58, 0.40)
	var screen_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.18, 0.88, 0.72), 0.12, 0.24, Color(0.08, 0.48, 0.36)
	)
	var body := MeshInstance3D.new()
	body.name = "AtmCabinet"
	var bbm := BoxMesh.new()
	bbm.size = Vector3(0.84, 1.72, 0.62)
	body.mesh = bbm
	body.position = Vector3(0.0, 0.86, 0.0)
	body.material_override = cabinet_mat
	parent_node.add_child(body)

	var scr := MeshInstance3D.new()
	scr.name = "AtmScreen"
	var sbm := BoxMesh.new()
	sbm.size = Vector3(0.46, 0.34, 0.03)
	scr.mesh = sbm
	scr.position = Vector3(0.0, 1.24, -0.315)
	scr.material_override = screen_mat
	parent_node.add_child(scr)
