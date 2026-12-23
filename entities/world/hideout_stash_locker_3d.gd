class_name HideoutStashLocker3D
extends StaticBody3D

## Season 6 Pkg 2: 8-Slot Wipe-Safe Hideout Stash Locker.
## Lets thieves hold stolen loot across nights waiting for a 1.75x-2.0x BlackBay order!
## Guardrail #4 (Anti-Laundering):
##   - ONLY accepts stolen loot (is_stolen_loot == true); strictly rejects Shop tools/weapons!
##   - Stamps stashed_from_prior_night = true, prior_night_extracted = true, brought_before_heist = true
##     on deposit & withdrawal so stashed items NEVER inflate a fresh heist night's Pure Ghost / Night Quota!

signal item_stashed(stashed_entry: Dictionary, current_count: int, peer_id: int)
signal item_withdrawn(spawned_item: WorldItem3D, remaining_count: int, peer_id: int)
signal stash_rejected(reason_vi: String, peer_id: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const MAX_STASH_SLOTS: int = 8

var _visual_root: Node3D = null
var _shelf_parcels_root: Node3D = null
var _status_label_3d: Label3D = null
var _local_fallback_stash: Array[Dictionary] = []
static var _withdraw_seq: int = 0


func _ready() -> void:
	add_to_group("hideout_stash_locker")
	add_to_group("interactable")
	collision_layer = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL
	_ensure_nodes()
	_connect_session_signals()
	refresh_stash_visuals()


func _connect_session_signals() -> void:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null:
		if gs.has_signal("hideout_stash_updated"):
			var cb := Callable(self, "_on_session_stash_updated")
			if not gs.is_connected("hideout_stash_updated", cb):
				gs.connect("hideout_stash_updated", cb)
		if gs.has_signal("blackbay_orders_updated"):
			var bcb := Callable(self, "_on_session_blackbay_updated")
			if not gs.is_connected("blackbay_orders_updated", bcb):
				gs.connect("blackbay_orders_updated", bcb)


func _on_session_stash_updated(_items: Array = []) -> void:
	refresh_stash_visuals()


func _on_session_blackbay_updated(_orders: Array = []) -> void:
	refresh_stash_visuals()


func get_stash_items() -> Array[Dictionary]:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("get_hideout_stash_items"):
		var raw: Array = gs.call("get_hideout_stash_items") as Array
		var out: Array[Dictionary] = []
		for e: Variant in raw:
			if e is Dictionary:
				out.append((e as Dictionary).duplicate(true))
		return out
	if gs != null and gs.has_meta("hideout_stash_fallback"):
		var m_raw: Variant = gs.get_meta("hideout_stash_fallback")
		if m_raw is Array:
			var m_out: Array[Dictionary] = []
			for me: Variant in (m_raw as Array):
				if me is Dictionary:
					m_out.append((me as Dictionary).duplicate(true))
			return m_out
	var fb: Array[Dictionary] = []
	for fe: Dictionary in _local_fallback_stash:
		fb.append(fe.duplicate(true))
	return fb


func get_stash_count() -> int:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("get_hideout_stash_count"):
		return int(gs.call("get_hideout_stash_count"))
	return get_stash_items().size()


func get_stash_capacity() -> int:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("get_hideout_stash_capacity"):
		return maxi(1, int(gs.call("get_hideout_stash_capacity")))
	return MAX_STASH_SLOTS


func count_blackbay_matches_in_stash() -> int:
	var matches: int = 0
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs == null:
		return 0
	for entry: Dictionary in get_stash_items():
		var iid: String = str(entry.get("item_id", ""))
		if not iid.is_empty() and gs.has_method("is_blackbay_target_item") and bool(gs.call("is_blackbay_target_item", iid)):
			matches += 1
	return matches


func get_interaction_prompt(player: Node = null) -> String:
	var cnt: int = get_stash_count()
	var cap: int = get_stash_capacity()
	var bb_cnt: int = count_blackbay_matches_in_stash()
	var bb_tag: String = (" [BLACKBAY: %d món khớp đơn!]" % bb_cnt) if bb_cnt > 0 else ""

	var held_info: Dictionary = _inspect_player_held_candidate(player)
	var has_held: bool = not held_info.is_empty()
	var withdraw_hint: String = ("  |  [F] Lấy đồ từ Kho (%d/%d)%s" % [cnt, cap, bb_tag]) if cnt > 0 else ""

	if has_held:
		var is_stolen_held: bool = bool(held_info.get("is_stolen_loot", false))
		var h_name: String = str(held_info.get("display_name_vi", held_info.get("item_id", "Vật phẩm")))
		if not is_stolen_held:
			return "Tủ Kho Bí Mật (%d/%d) — Chỉ cất Chiến Lợi Phẩm ăn trộm (Không cất %s)%s" % [cnt, cap, h_name, withdraw_hint]
		if cnt >= cap:
			return "Tủ Kho Bí Mật ĐÃ ĐẦY (%d/%d)%s" % [cnt, cap, withdraw_hint]
		return "[E] Cất %s vào Tủ Kho Bí Mật (%d/%d ô)%s" % [h_name, cnt, cap, withdraw_hint]

	if cnt > 0:
		return "[F] Lấy Chiến Lợi Phẩm từ Tủ Kho Bí Mật (%d/%d ô)%s" % [cnt, cap, bb_tag]
	return "Tủ Kho Bí Mật An Toàn (%d/%d ô — Cầm Chiến Lợi Phẩm nhấn [E] để cất qua đêm)" % [cnt, cap]


func interact(player: Node = null) -> bool:
	var held_info: Dictionary = _inspect_player_held_candidate(player)
	if not held_info.is_empty():
		return deposit_held_item(player)
	if get_stash_count() > 0:
		return withdraw_item(player, -1, true) != null
	if player != null and player.has_method("notify_message"):
		player.call("notify_message", "Tủ Kho Bí Mật đang trống — Hãy cầm Chiến Lợi Phẩm ăn trộm rồi nhấn [E] để cất!")
	return false


func use_utility(player: Node = null) -> bool:
	return withdraw_item(player, -1, true) != null


func can_accept_slot_dict(slot_data: Dictionary) -> bool:
	var iid: String = str(slot_data.get("item_id", "")).strip_edges()
	if iid.is_empty():
		return false
	if get_stash_count() >= get_stash_capacity():
		return false

	# Guardrail #4: Strictly reject Shop tools / weapons / non-stolen gear!
	if not bool(slot_data.get("is_stolen_loot", false)):
		return false

	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("can_stash_item"):
		if not bool(gs.call("can_stash_item", iid)):
			return false
	else:
		var reg: Node = ModelLoaderHelper.get_autoload(self, "GameRegistry")
		if reg != null and reg.has_method("get_item"):
			var reg_d: Dictionary = reg.call("get_item", iid) as Dictionary
			if not reg_d.is_empty():
				if not bool(reg_d.get("is_stolen_loot", false)) or bool(reg_d.get("can_buy_in_shop", false)):
					return false
		else:
			var meta: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, iid)
			if not bool(meta.get("is_stolen_loot", false)):
				return false
	return true


func deposit_world_item(wi: WorldItem3D, peer_id: int = 1, player: Node = null) -> bool:
	if wi == null or not is_instance_valid(wi) or wi.is_sold_or_consumed:
		return false
	var snap: Dictionary = wi.to_slot_dict()
	if not can_accept_slot_dict(snap):
		var reason: String = (
			"Tủ Kho Bí Mật đã đầy (%d/%d ô)!" % [get_stash_count(), get_stash_capacity()]
			if get_stash_count() >= get_stash_capacity()
			else "Tủ Kho Bí Mật chỉ nhận Chiến Lợi Phẩm ăn trộm (Không nhận trang bị Shop)!"
		)
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", reason)
		stash_rejected.emit(reason, peer_id)
		return false

	if player != null:
		var cur_heavy: Variant = player.get("carried_heavy_node") if ("carried_heavy_node" in player) else (player.get("carried_heavy_item") if ("carried_heavy_item" in player) else null)
		if cur_heavy == wi:
			if player.has_method("release_carried_heavy_node"):
				player.call("release_carried_heavy_node")
			elif player.has_method("clear_carried_heavy_on_consume"):
				player.call("clear_carried_heavy_on_consume")
		elif "carried_light_item" in player and player.get("carried_light_item") == wi:
			if player.has_method("clear_carried_light_on_consume"):
				player.call("clear_carried_light_on_consume")

	var stored: Dictionary = _commit_stash_entry(snap, peer_id)
	if stored.is_empty():
		return false

	wi.consume_and_despawn_authoritative(peer_id, false)
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "pocket_stash", pos, -0.5, 0.04, true)
	refresh_stash_visuals()

	if player != null and player.has_method("notify_message"):
		var label: String = str(stored.get("display_name_vi", stored.get("item_id", "Chiến lợi phẩm")))
		player.call("notify_message", "Đã cất %s vào Tủ Kho Bí Mật (%d/%d ô — An toàn qua đêm)!" % [label, get_stash_count(), get_stash_capacity()])

	item_stashed.emit(stored, get_stash_count(), peer_id)
	return true


func deposit_held_item(player: Node) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	var peer_id: int = int(player.get("peer_id")) if ("peer_id" in player) else 1

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_deposit_held.rpc_id(1, peer_id)
		return true

	# 1. Physical Heavy Carry WorldItem3D
	var heavy_wi: WorldItem3D = null
	if "carried_heavy_node" in player and player.get("carried_heavy_node") is WorldItem3D:
		heavy_wi = player.get("carried_heavy_node") as WorldItem3D
	elif "carried_heavy_item" in player and player.get("carried_heavy_item") is WorldItem3D:
		heavy_wi = player.get("carried_heavy_item") as WorldItem3D
	if heavy_wi != null and is_instance_valid(heavy_wi) and not heavy_wi.is_sold_or_consumed:
		return deposit_world_item(heavy_wi, peer_id, player)

	# 2. Physical Light Carry WorldItem3D
	if "carried_light_item" in player:
		var light_wi: WorldItem3D = player.get("carried_light_item") as WorldItem3D
		if light_wi != null and is_instance_valid(light_wi) and not light_wi.is_sold_or_consumed:
			return deposit_world_item(light_wi, peer_id, player)

	# 3. Selected Hotbar Slot
	var hb_slot_idx: int = (
		int(player.get("selected_slot"))
		if ("selected_slot" in player)
		else (int(player.get("selected_hotbar_index")) if ("selected_hotbar_index" in player) else 0)
	)
	var slot_dict: Dictionary = _get_player_hotbar_slot_dict(player, peer_id, hb_slot_idx)
	var iid: String = str(slot_dict.get("item_id", "")).strip_edges()
	if iid.is_empty():
		if player.has_method("notify_message"):
			player.call("notify_message", "Tay đang trống — Hãy cầm Chiến Lợi Phẩm ăn trộm để cất vào Tủ Kho!")
		return false

	if not can_accept_slot_dict(slot_dict):
		var reason: String = (
			"Tủ Kho Bí Mật đã đầy (%d/%d ô)!" % [get_stash_count(), get_stash_capacity()]
			if get_stash_count() >= get_stash_capacity()
			else "Tủ Kho Bí Mật chỉ nhận Chiến Lợi Phẩm ăn trộm (Không nhận trang bị Shop)!"
		)
		if player.has_method("notify_message"):
			player.call("notify_message", reason)
		stash_rejected.emit(reason, peer_id)
		return false

	var stored_hb: Dictionary = _commit_stash_entry(slot_dict, peer_id)
	if stored_hb.is_empty():
		return false

	_consume_one_player_hotbar_slot(player, peer_id, hb_slot_idx)
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "pocket_stash", pos, -0.5, 0.04, true)
	refresh_stash_visuals()

	if player.has_method("notify_message"):
		var label: String = str(stored_hb.get("display_name_vi", iid))
		player.call("notify_message", "Đã cất %s vào Tủ Kho Bí Mật (%d/%d ô — An toàn qua đêm)!" % [label, get_stash_count(), get_stash_capacity()])

	item_stashed.emit(stored_hb, get_stash_count(), peer_id)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_deposit_held(requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
	deposit_held_item(ply)


func withdraw_item(player: Node = null, slot_index: int = -1, prefer_blackbay_match: bool = true) -> WorldItem3D:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if get_stash_count() <= 0:
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Tủ Kho Bí Mật đang trống!")
		return null

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_withdraw.rpc_id(1, slot_index, prefer_blackbay_match, peer_id)
		return null

	var popped: Dictionary = _pop_stash_entry(slot_index, prefer_blackbay_match, peer_id)
	if popped.is_empty():
		return null

	# Guardrail #4: Always enforce anti-laundering stamps on withdrawal!
	popped["is_stolen_loot"] = true
	popped["stashed_from_prior_night"] = true
	popped["prior_night_extracted"] = true
	popped["brought_before_heist"] = true

	_withdraw_seq += 1
	var node_name: String = "StashedLoot_%d_%d_%d" % [get_instance_id(), peer_id, _withdraw_seq]
	# Open front of hideout_stash_locker.glb faces -Z (towards +X into Hideout warehouse when mounted on West Wall)!
	var drop_world: Vector3 = to_global(Vector3(0.0, 0.92, -0.84)) if is_inside_tree() else (position + Vector3(0.0, 0.92, -0.84))
	var wi: WorldItem3D = _spawn_withdrawn_item_local(node_name, popped, drop_world)
	if wi != null:
		wi.stashed_from_prior_night = true
		wi.prior_night_extracted = true
		wi.brought_before_heist = true

	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "item_pickup", pos, -0.5, 0.05, true)
	refresh_stash_visuals()

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_client_spawn_withdrawn.rpc(node_name, popped, drop_world)

	if player != null and wi != null:
		var player_busy: bool = (
			("carried_heavy_item" in player and player.get("carried_heavy_item") != null)
			or ("carried_light_item" in player and player.get("carried_light_item") != null)
		)
		if not player_busy:
			wi.try_pickup_or_carry(player)
		if player.has_method("notify_message"):
			var label: String = wi.display_name_vi if not wi.display_name_vi.is_empty() else wi.item_id
			player.call("notify_message", "Đã lấy %s từ Tủ Kho Bí Mật (Còn %d/%d ô)!" % [label, get_stash_count(), get_stash_capacity()])

	item_withdrawn.emit(wi, get_stash_count(), peer_id)
	return wi


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_withdraw(slot_index: int, prefer_bb: bool, requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
	withdraw_item(ply, slot_index, prefer_bb)


@rpc("authority", "call_remote", "reliable")
func _rpc_client_spawn_withdrawn(node_name: String, popped: Dictionary, drop_world: Vector3) -> void:
	var wi: WorldItem3D = _spawn_withdrawn_item_local(node_name, popped, drop_world)
	if wi != null:
		wi.stashed_from_prior_night = true
		wi.prior_night_extracted = true
		wi.brought_before_heist = true
	refresh_stash_visuals()


func _spawn_withdrawn_item_local(node_name: String, slot_dict: Dictionary, drop_world: Vector3) -> WorldItem3D:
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
	wi.configure_from_slot_dict(slot_dict)
	wi.stashed_from_prior_night = true
	wi.prior_night_extracted = true
	wi.brought_before_heist = true
	return wi


func _commit_stash_entry(raw_slot: Dictionary, peer_id: int) -> Dictionary:
	var clean: Dictionary = raw_slot.duplicate(true)
	var iid: String = str(clean.get("item_id", "")).strip_edges()
	var meta: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, iid)
	if str(clean.get("display_name_vi", "")).is_empty():
		clean["display_name_vi"] = str(meta.get("display_name_vi", iid))
	if int(clean.get("base_value", -1)) < 0:
		clean["base_value"] = int(meta.get("base_value", 0))
	clean["is_stolen_loot"] = true
	clean["stashed_from_prior_night"] = true
	clean["prior_night_extracted"] = true
	clean["brought_before_heist"] = true
	clean["count"] = 1
	var cond: float = clampf(float(clean.get("condition_pct", 100.0)), 25.0, 100.0)
	var boosted: bool = bool(clean.get("is_decoded_boosted", false))
	clean["condition_pct"] = cond
	clean["is_decoded_boosted"] = boosted
	clean["effective_value"] = ModelLoaderHelper.compute_slot_dict_effective_value(self, clean)

	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("stash_hideout_item"):
		var res_v: Variant = gs.call("stash_hideout_item", clean, cond, boosted, peer_id)
		if res_v is Dictionary and not (res_v as Dictionary).is_empty():
			var res_d: Dictionary = (res_v as Dictionary).duplicate(true)
			if bool(res_d.get("ok", true)) and not str(res_d.get("item_id", iid)).is_empty():
				res_d["stashed_from_prior_night"] = true
				res_d["prior_night_extracted"] = true
				res_d["brought_before_heist"] = true
				return res_d
			return {}
		if res_v is bool:
			return clean if bool(res_v) else {}

	var fb_list: Array[Dictionary] = get_stash_items()
	if fb_list.size() >= MAX_STASH_SLOTS:
		return {}
	fb_list.append(clean)
	_save_fallback_stash(fb_list)
	return clean


func _pop_stash_entry(slot_index: int, prefer_blackbay_match: bool, peer_id: int) -> Dictionary:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("withdraw_hideout_stash_item"):
		var res_v: Variant = gs.call("withdraw_hideout_stash_item", slot_index, prefer_blackbay_match, peer_id)
		if res_v is Dictionary:
			return (res_v as Dictionary).duplicate(true)
		return {}

	var fb_list: Array[Dictionary] = get_stash_items()
	if fb_list.is_empty():
		return {}
	var pick_idx: int = slot_index
	if pick_idx < 0 or pick_idx >= fb_list.size():
		pick_idx = fb_list.size() - 1
		if prefer_blackbay_match and gs != null and gs.has_method("is_blackbay_target_item"):
			for i: int in range(fb_list.size()):
				var iid: String = str(fb_list[i].get("item_id", ""))
				if bool(gs.call("is_blackbay_target_item", iid)):
					pick_idx = i
					break
	var chosen: Dictionary = fb_list[pick_idx].duplicate(true)
	fb_list.remove_at(pick_idx)
	_save_fallback_stash(fb_list)
	return chosen


func _save_fallback_stash(items: Array[Dictionary]) -> void:
	_local_fallback_stash.clear()
	var meta_copy: Array = []
	for e: Dictionary in items:
		_local_fallback_stash.append(e.duplicate(true))
		meta_copy.append(e.duplicate(true))
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null:
		gs.set_meta("hideout_stash_fallback", meta_copy)


func _inspect_player_held_candidate(player: Node) -> Dictionary:
	if player == null or not is_instance_valid(player):
		return {}
	var h_ref: Variant = player.get("carried_heavy_node") if ("carried_heavy_node" in player) else (player.get("carried_heavy_item") if ("carried_heavy_item" in player) else null)
	if h_ref is WorldItem3D:
		var h_wi: WorldItem3D = h_ref as WorldItem3D
		if is_instance_valid(h_wi) and not h_wi.is_sold_or_consumed:
			return h_wi.to_slot_dict()
	if "carried_light_item" in player:
		var l_wi: WorldItem3D = player.get("carried_light_item") as WorldItem3D
		if l_wi != null and is_instance_valid(l_wi) and not l_wi.is_sold_or_consumed:
			return l_wi.to_slot_dict()
	var pid: int = int(player.get("peer_id")) if ("peer_id" in player) else 1
	var idx: int = (
		int(player.get("selected_slot"))
		if ("selected_slot" in player)
		else (int(player.get("selected_hotbar_index")) if ("selected_hotbar_index" in player) else 0)
	)
	var slot_d: Dictionary = _get_player_hotbar_slot_dict(player, pid, idx)
	if str(slot_d.get("item_id", "")).is_empty():
		return {}
	return slot_d


func _get_player_hotbar_slot_dict(player: Node, peer_id: int, slot_idx: int) -> Dictionary:
	if player != null and player.has_method("get_selected_hotbar_slot_data"):
		var pd: Dictionary = player.call("get_selected_hotbar_slot_data") as Dictionary
		if not str(pd.get("item_id", "")).is_empty():
			return pd
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null:
		var iid_from_hb: String = ""
		if pps.has_method("get_hotbar_items"):
			var arr: Array = pps.call("get_hotbar_items", peer_id) as Array
			if slot_idx >= 0 and slot_idx < arr.size():
				iid_from_hb = str(arr[slot_idx]).strip_edges()
		if not iid_from_hb.is_empty():
			var meta_hb: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, iid_from_hb)
			var out_hb: Dictionary = {
				"item_id": iid_from_hb,
				"display_name_vi": str(meta_hb.get("display_name_vi", iid_from_hb)),
				"base_value": int(meta_hb.get("base_value", 0)),
				"is_stolen_loot": bool(meta_hb.get("is_stolen_loot", false)),
				"condition_pct": 100.0,
				"count": 1,
			}
			if pps.has_method("get_hotbar_slot_meta"):
				var sm: Dictionary = pps.call("get_hotbar_slot_meta", peer_id, slot_idx) as Dictionary
				for k: Variant in sm.keys():
					out_hb[k] = sm[k]
			return out_hb
		if pps.has_method("get_hotbar_slot_dict"):
			var d: Dictionary = pps.call("get_hotbar_slot_dict", peer_id, slot_idx) as Dictionary
			if not str(d.get("item_id", "")).is_empty():
				var iid: String = str(d.get("item_id", ""))
				var out: Dictionary = d.duplicate(true)
				var meta: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, iid)
				if not out.has("is_stolen_loot"):
					out["is_stolen_loot"] = bool(meta.get("is_stolen_loot", false))
				if str(out.get("display_name_vi", "")).is_empty():
					out["display_name_vi"] = str(meta.get("display_name_vi", iid))
				return out
	if player != null and player.has_method("get_equipped_item_id"):
		var iid2: String = str(player.call("get_equipped_item_id")).strip_edges()
		if not iid2.is_empty() and iid2 != "fists":
			var meta2: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, iid2)
			return {
				"item_id": iid2,
				"display_name_vi": str(meta2.get("display_name_vi", iid2)),
				"base_value": int(meta2.get("base_value", 0)),
				"is_stolen_loot": bool(meta2.get("is_stolen_loot", false)),
				"condition_pct": 100.0,
				"count": 1,
			}
	return {}


func _consume_one_player_hotbar_slot(player: Node, peer_id: int, slot_idx: int) -> void:
	if player != null and player.has_method("consume_selected_hotbar_slot"):
		if bool(player.call("consume_selected_hotbar_slot")):
			return
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null:
		if pps.has_method("remove_hotbar_item_at"):
			pps.call("remove_hotbar_item_at", peer_id, slot_idx)
		elif pps.has_method("consume_hotbar_slot"):
			pps.call("consume_hotbar_slot", peer_id, slot_idx, 1)
		elif pps.has_method("clear_hotbar_slot"):
			pps.call("clear_hotbar_slot", peer_id, slot_idx)
	if player != null and player.has_method("refresh_from_profile"):
		player.call("refresh_from_profile")


func refresh_stash_visuals() -> void:
	var items: Array[Dictionary] = get_stash_items()
	var cap: int = get_stash_capacity()
	if _status_label_3d != null and is_instance_valid(_status_label_3d):
		var bb_cnt: int = count_blackbay_matches_in_stash()
		var bb_line: String = ("\nBLACKBAY KHỚP: %d MÓN" % bb_cnt) if bb_cnt > 0 else "\nAN TOÀN QUA ĐÊM"
		_status_label_3d.text = "TỦ KHO BÍ MẬT: %d/%d Ô%s" % [items.size(), cap, bb_line]

	if _shelf_parcels_root == null or not is_instance_valid(_shelf_parcels_root):
		return
	for ch: Node in _shelf_parcels_root.get_children():
		ch.queue_free()

	var slot_positions: Array[Vector3] = [
		Vector3(-0.32, 1.48, -0.06), Vector3(0.32, 1.48, -0.06),
		Vector3(-0.32, 1.14, -0.06), Vector3(0.32, 1.14, -0.06),
		Vector3(-0.32, 0.80, -0.06), Vector3(0.32, 0.80, -0.06),
		Vector3(-0.32, 0.46, -0.06), Vector3(0.32, 0.46, -0.06),
	]
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	for i: int in range(mini(items.size(), slot_positions.size())):
		var entry: Dictionary = items[i]
		var iid: String = str(entry.get("item_id", "gold_ring"))
		var meta: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, iid)
		var is_bb: bool = (gs != null and gs.has_method("is_blackbay_target_item") and bool(gs.call("is_blackbay_target_item", iid)))
		var col: Color = Color(0.20, 0.94, 0.56) if is_bb else (meta.get("color", Color(0.86, 0.70, 0.24)) as Color)
		var is_heavy_entry: bool = bool(meta.get("is_heavy", false))

		var holder := Node3D.new()
		holder.name = "StashParcel_%d" % i
		holder.position = slot_positions[i]
		holder.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null(meta.get("glb_paths", []) as Array)
		if glb_inst != null:
			glb_inst.scale = Vector3.ONE * (0.36 if is_heavy_entry else 0.78)
			holder.add_child(glb_inst)
		else:
			var p_box := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.24, 0.14, 0.22)
			p_box.mesh = bm
			p_box.material_override = ModelLoaderHelper.make_flat_material(
				col, 0.35, 0.42, (Color(0.08, 0.48, 0.26) if is_bb else Color.BLACK)
			)
			holder.add_child(p_box)
		_shelf_parcels_root.add_child(holder)


func _ensure_nodes() -> void:
	var cs: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs == null:
		cs = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		add_child(cs)
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(1.26, 2.05, 0.68)
	cs.shape = bshape
	cs.position = Vector3(0.0, 1.025, 0.0)

	_visual_root = get_node_or_null("VisualRoot") as Node3D
	if _visual_root == null:
		_visual_root = Node3D.new()
		_visual_root.name = "VisualRoot"
		add_child(_visual_root)

	if _visual_root.get_child_count() == 0:
		var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null(["res://assets/models/props/hideout_stash_locker.glb"])
		if glb_inst != null:
			glb_inst.name = "HideoutStashLockerGLB"
			_visual_root.add_child(glb_inst)
		else:
			_build_procedural_locker(_visual_root)

	_shelf_parcels_root = get_node_or_null("ShelfParcelsRoot") as Node3D
	if _shelf_parcels_root == null:
		_shelf_parcels_root = Node3D.new()
		_shelf_parcels_root.name = "ShelfParcelsRoot"
		add_child(_shelf_parcels_root)

	_status_label_3d = get_node_or_null("StashStatusLabel3D") as Label3D
	if _status_label_3d == null:
		_status_label_3d = Label3D.new()
		_status_label_3d.name = "StashStatusLabel3D"
		_status_label_3d.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		_status_label_3d.shaded = false
		_status_label_3d.double_sided = true
		_status_label_3d.pixel_size = 0.0014
		_status_label_3d.font_size = 28
		_status_label_3d.modulate = Color(0.46, 0.96, 0.72)
		_status_label_3d.outline_size = 5
		_status_label_3d.outline_modulate = Color(0.03, 0.08, 0.05)
		_status_label_3d.position = Vector3(0.0, 1.84, -0.315)
		_status_label_3d.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		add_child(_status_label_3d)


func _build_procedural_locker(parent_node: Node3D) -> void:
	var cabinet_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.14, 0.17, 0.21), 0.65, 0.38)
	var shelf_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.22, 0.26, 0.31), 0.52, 0.44)
	var emerald_trim: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.20, 0.88, 0.58), 0.22, 0.30, Color(0.06, 0.42, 0.24)
	)

	var body := MeshInstance3D.new()
	body.name = "LockerCabinet"
	var bbm := BoxMesh.new()
	bbm.size = Vector3(1.22, 2.02, 0.64)
	body.mesh = bbm
	body.position = Vector3(0.0, 1.01, 0.0)
	body.material_override = cabinet_mat
	parent_node.add_child(body)

	var header := MeshInstance3D.new()
	header.name = "SecurityGrilleDoor"
	var hbm := BoxMesh.new()
	hbm.size = Vector3(1.16, 0.04, 0.04)
	header.mesh = hbm
	header.position = Vector3(0.0, 1.96, 0.32)
	header.material_override = emerald_trim
	parent_node.add_child(header)

	for sy: float in [0.36, 0.70, 1.04, 1.38]:
		var sh := MeshInstance3D.new()
		sh.name = "StashShelf_%d" % int(sy * 100.0)
		var sbm := BoxMesh.new()
		sbm.size = Vector3(1.12, 0.03, 0.56)
		sh.mesh = sbm
		sh.position = Vector3(0.0, sy, 0.02)
		sh.material_override = shelf_mat
		parent_node.add_child(sh)
