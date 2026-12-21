class_name RepairWorkbench3D
extends StaticBody3D

## Hideout Fragile Loot Repair Workbench ("repair_workbench.glb").
## Restores dented fragile loot (condition_pct < 100%) back to 100.0% full sale value
## across carried/nearby WorldItem3Ds, thrown TacticalDuffle bags, Hotbar slots, and worn TacticalDuffle slots.
## Charges a damage-proportional parts fee (25% of missing value, strictly < value gained so ROI is ALWAYS positive!)
## and batch-repairs all snapshotted dented items in a single minigame win (exploit-proof against mid-game crate swapping).

signal item_repaired(item: Node3D, peer_id: int)
signal inventory_item_repaired(item_id: String, source_kind: String, fee_paid: int, peer_id: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const REPAIR_MISSING_VALUE_FEE_RATIO: float = 0.25

@export var search_radius: float = 2.35
@export var display_name_vi: String = "Bàn Hàn Phục Hồi Đồ Vỡ"

var last_repaired_item: WorldItem3D = null
var last_repaired_item_id: String = ""
var last_repair_fee_paid: int = 0
var last_batch_repaired_count: int = 0
var total_items_repaired: int = 0
var _pending_minigame_item: WeakRef = null
var _locked_repair_desc: Dictionary = {}
var _locked_repair_batch: Array[Dictionary] = []
var _locked_repair_proxy: RefCounted = null

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D
@onready var cradle_marker: Marker3D = get_node_or_null("CradleMarker") as Marker3D


func _ready() -> void:
	add_to_group("repair_workbench")
	add_to_group("interactable")
	collision_layer = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL
	_ensure_nodes_and_visuals()


func compute_repair_fee(base_value: int, condition_pct: float = 40.0) -> int:
	var safe_base: int = maxi(base_value, 10)
	var clamped_cond: float = clampf(condition_pct, 1.0, 99.5)
	var missing_ratio: float = clampf(1.0 - (clamped_cond / 100.0), 0.005, 0.99)
	var lost_val: float = float(safe_base) * missing_ratio
	# 25% of actual missing value (equals exact $36 on a 40% $240 laptop and $9 on a 94% $540 crate -> +$23 net profit!),
	# strictly capped below lost_val so every repair in the game guarantees positive net ROI!
	var raw_fee: int = maxi(2, ceili(lost_val * REPAIR_MISSING_VALUE_FEE_RATIO))
	var max_profitable_fee: int = maxi(1, floori(lost_val) - 1)
	return mini(raw_fee, max_profitable_fee)


func get_world_item_repair_fee(wi: WorldItem3D) -> int:
	if wi == null or not is_instance_valid(wi):
		return 0
	var base_val: int = _resolve_item_base_value(wi.item_id, wi.base_value)
	return compute_repair_fee(base_val, wi.condition_pct)


func _resolve_item_base_value(item_id: String, fallback_base: int = 0) -> int:
	if fallback_base > 0:
		return fallback_base
	var meta: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, item_id)
	return maxi(10, int(meta.get("base_value", 50)))


func _resolve_item_label(item_id: String, fallback_label: String = "") -> String:
	if not fallback_label.is_empty():
		return fallback_label
	var meta: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, item_id)
	var lbl: String = str(meta.get("display_name_vi", item_id))
	return lbl if not lbl.is_empty() else item_id


func _get_peer_wallet_cash(peer_id: int) -> int:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("get_wallet_cash"):
		return int(pps.call("get_wallet_cash", peer_id))
	return 0


func _spend_peer_wallet_cash(peer_id: int, fee: int) -> bool:
	if fee <= 0:
		return false
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("spend_wallet_cash"):
		return false
	return bool(pps.call("spend_wallet_cash", peer_id, fee))


func find_nearest_damaged_item(player: Node = null) -> WorldItem3D:
	return find_repairable_item(player)


func find_repairable_item(player: Node = null) -> WorldItem3D:
	if player != null and is_instance_valid(player):
		for prop_name: String in ["carried_heavy_node", "carried_object", "carried_light_item", "carried_light_node"]:
			if prop_name in player:
				var candidate: Variant = player.get(prop_name)
				if candidate is WorldItem3D and is_instance_valid(candidate):
					var c_wi: WorldItem3D = candidate as WorldItem3D
					if not c_wi.is_sold_or_consumed:
						if ModelLoaderHelper.is_duffle_bag_item(c_wi.item_id) and c_wi.has_duffle_payload():
							if _find_first_dented_duffle_payload_index(c_wi) >= 0:
								return c_wi
						elif c_wi.condition_pct < 99.95:
							return c_wi

	if not is_inside_tree() or get_tree() == null:
		return null

	var origin: Vector3 = global_position
	var best_item: WorldItem3D = null
	var best_score: float = INF
	for node: Node in get_tree().get_nodes_in_group("world_item"):
		if not (node is WorldItem3D) or not is_instance_valid(node):
			continue
		var wi: WorldItem3D = node as WorldItem3D
		if not wi.is_inside_tree() or wi.is_sold_or_consumed:
			continue
		var dist: float = wi.global_position.distance_to(origin)
		if dist > search_radius:
			continue
		if ModelLoaderHelper.is_duffle_bag_item(wi.item_id) and wi.has_duffle_payload():
			var d_idx: int = _find_first_dented_duffle_payload_index(wi)
			if d_idx >= 0:
				var payload: Array[Dictionary] = wi.get_duffle_payload()
				var p_cond: float = float(payload[d_idx].get("condition_pct", 100.0))
				var d_score: float = dist + (p_cond * 0.01)
				if d_score < best_score:
					best_score = d_score
					best_item = wi
		elif wi.condition_pct < 99.95:
			var score: float = dist + (wi.condition_pct * 0.01)
			if score < best_score:
				best_score = score
				best_item = wi
	return best_item


func _find_first_dented_duffle_payload_index(bag_wi: WorldItem3D) -> int:
	if bag_wi == null or not is_instance_valid(bag_wi) or not bag_wi.has_duffle_payload():
		return -1
	var payload: Array[Dictionary] = bag_wi.get_duffle_payload()
	for idx: int in range(payload.size()):
		var cond: float = float(payload[idx].get("condition_pct", 100.0))
		if cond < 99.95 and not str(payload[idx].get("item_id", "")).is_empty():
			return idx
	return -1


func _append_world_item_descriptors(wi: WorldItem3D, out_list: Array[Dictionary], seen_world_items: Array[WorldItem3D]) -> void:
	if wi == null or not is_instance_valid(wi) or wi.is_sold_or_consumed or seen_world_items.has(wi):
		return
	seen_world_items.append(wi)
	if ModelLoaderHelper.is_duffle_bag_item(wi.item_id) and wi.has_duffle_payload():
		var payload: Array[Dictionary] = wi.get_duffle_payload()
		for d_idx: int in range(payload.size()):
			var entry: Dictionary = payload[d_idx]
			var eid: String = str(entry.get("item_id", ""))
			var e_cond: float = float(entry.get("condition_pct", 100.0))
			if not eid.is_empty() and e_cond < 99.95:
				var e_base: int = _resolve_item_base_value(eid, int(entry.get("base_value", 0)))
				out_list.append({
					"kind": "world_duffle_slot",
					"world_item_weak": weakref(wi),
					"duffle_index": d_idx,
					"item_id": eid,
					"display_name_vi": _resolve_item_label(eid, str(entry.get("display_name_vi", ""))),
					"base_value": e_base,
					"condition_pct": clampf(e_cond, 1.0, 99.9),
					"fee": compute_repair_fee(e_base, e_cond),
				})
		return
	if wi.condition_pct < 99.95:
		var base_val: int = _resolve_item_base_value(wi.item_id, wi.base_value)
		out_list.append({
			"kind": "world_item",
			"world_item_weak": weakref(wi),
			"item_id": wi.item_id,
			"display_name_vi": _resolve_item_label(wi.item_id, wi.display_name_vi),
			"base_value": base_val,
			"condition_pct": wi.condition_pct,
			"fee": compute_repair_fee(base_val, wi.condition_pct),
		})


func collect_all_repair_target_descriptors(peer_id: int = 1, player: Node = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen_wi: Array[WorldItem3D] = []
	var ply: Node = player if (player != null and is_instance_valid(player)) else ModelLoaderHelper.find_player_by_peer_id(self, peer_id)

	if ply != null and is_instance_valid(ply):
		for prop_name: String in ["carried_heavy_node", "carried_object", "carried_light_item", "carried_light_node"]:
			if prop_name in ply:
				var cand: Variant = ply.get(prop_name)
				if cand is WorldItem3D and is_instance_valid(cand):
					_append_world_item_descriptors(cand as WorldItem3D, out, seen_wi)

	if is_inside_tree() and get_tree() != null:
		var origin: Vector3 = global_position
		var nearby_wis: Array[WorldItem3D] = []
		for node: Node in get_tree().get_nodes_in_group("world_item"):
			if node is WorldItem3D and is_instance_valid(node):
				var wi: WorldItem3D = node as WorldItem3D
				if wi.is_inside_tree() and not wi.is_sold_or_consumed and wi.global_position.distance_to(origin) <= search_radius:
					nearby_wis.append(wi)
		nearby_wis.sort_custom(func(a: WorldItem3D, b: WorldItem3D) -> bool:
			return a.global_position.distance_to(origin) < b.global_position.distance_to(origin)
		)
		for n_wi: WorldItem3D in nearby_wis:
			_append_world_item_descriptors(n_wi, out, seen_wi)

	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("get_hotbar_items") and pps.has_method("get_hotbar_slot_meta"):
		var hb_raw: Variant = pps.call("get_hotbar_items", peer_id)
		if hb_raw is Array:
			var hb: Array = hb_raw as Array
			var sel_slot: int = int(pps.call("get_selected_hotbar_slot", peer_id)) if pps.has_method("get_selected_hotbar_slot") else 0
			var order: Array[int] = []
			if sel_slot >= 0 and sel_slot < hb.size():
				order.append(sel_slot)
			for idx: int in range(hb.size()):
				if not order.has(idx):
					order.append(idx)
			for s_idx: int in order:
				var sid: String = str(hb[s_idx])
				if sid.is_empty():
					continue
				var meta: Dictionary = pps.call("get_hotbar_slot_meta", peer_id, s_idx) as Dictionary
				var cond: float = float(meta.get("condition_pct", 100.0))
				if cond >= 99.95 and ply != null and "_slot_item_metadata" in ply:
					var ply_meta_dict: Variant = ply.get("_slot_item_metadata")
					if ply_meta_dict is Dictionary and (ply_meta_dict as Dictionary).has(s_idx):
						var pm: Variant = (ply_meta_dict as Dictionary)[s_idx]
						if pm is Dictionary and str((pm as Dictionary).get("item_id", sid)) == sid:
							cond = float((pm as Dictionary).get("condition_pct", 100.0))
				if cond < 99.95:
					var s_base: int = _resolve_item_base_value(sid, int(meta.get("base_value", 0)))
					out.append({
						"kind": "hotbar_slot",
						"peer_id": peer_id,
						"slot_index": s_idx,
						"item_id": sid,
						"display_name_vi": _resolve_item_label(sid),
						"base_value": s_base,
						"condition_pct": clampf(cond, 1.0, 99.9),
						"fee": compute_repair_fee(s_base, cond),
					})

	var duffle_items: Array[Dictionary] = ModelLoaderHelper.get_duffle_items(self, peer_id)
	for d_idx: int in range(duffle_items.size()):
		var d_entry: Dictionary = duffle_items[d_idx]
		var did: String = str(d_entry.get("item_id", ""))
		var d_cond: float = float(d_entry.get("condition_pct", 100.0))
		if not did.is_empty() and d_cond < 99.95:
			var d_base: int = _resolve_item_base_value(did, int(d_entry.get("base_value", 0)))
			out.append({
				"kind": "worn_duffle_slot",
				"peer_id": peer_id,
				"duffle_index": d_idx,
				"item_id": did,
				"display_name_vi": _resolve_item_label(did, str(d_entry.get("display_name_vi", ""))),
				"base_value": d_base,
				"condition_pct": clampf(d_cond, 1.0, 99.9),
				"fee": compute_repair_fee(d_base, d_cond),
			})

	return out


func find_repair_target_descriptor(peer_id: int = 1, player: Node = null) -> Dictionary:
	var all_descs: Array[Dictionary] = collect_all_repair_target_descriptors(peer_id, player)
	if all_descs.is_empty():
		return {}
	return all_descs[0]


func has_any_repairable_item(peer_id: int = 1, player: Node = null) -> bool:
	return not collect_all_repair_target_descriptors(peer_id, player).is_empty()


func get_repair_fee_for_target(player: Node = null, peer_id: int = 1) -> int:
	var pid: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else peer_id
	var batch: Array[Dictionary] = collect_all_repair_target_descriptors(pid, player)
	var sum_fee: int = 0
	for d: Dictionary in batch:
		sum_fee += int(d.get("fee", 0))
	return sum_fee


func get_interaction_prompt(player: Node = null) -> String:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var batch: Array[Dictionary] = collect_all_repair_target_descriptors(peer_id, player)
	if batch.size() >= 2:
		var total_fee: int = 0
		for entry: Dictionary in batch:
			total_fee += int(entry.get("fee", 0))
		return "[E] Hàn phục hồi toàn bộ %d món móp -> 100%% (Tổng phí linh kiện: $%d)" % [batch.size(), total_fee]
	if batch.size() == 1:
		var desc: Dictionary = batch[0]
		var lbl: String = str(desc.get("display_name_vi", desc.get("item_id", "đồ")))
		var cond_i: int = clampi(roundi(float(desc.get("condition_pct", 75.0))), 1, 99)
		var fee: int = int(desc.get("fee", 2))
		var src_tag: String = ""
		var kind: String = str(desc.get("kind", ""))
		if kind == "hotbar_slot":
			src_tag = " [Hotbar]"
		elif kind == "worn_duffle_slot" or kind == "world_duffle_slot":
			src_tag = " [Túi Duffle]"
		return "[E] Hàn phục hồi %s%s (%d%% -> 100%% • Phí linh kiện: $%d)" % [lbl, src_tag, cond_i, fee]
	return "%s (Bê đồ, giữ trong Hotbar hoặc Túi Duffle để hàn 100%%)" % display_name_vi


func interact(player: Node = null) -> bool:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var batch: Array[Dictionary] = collect_all_repair_target_descriptors(peer_id, player)
	if batch.is_empty():
		ModelLoaderHelper.play_sfx_ui(self, "ui_click", -5.0)
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Không có món đồ bị móp/vỡ nào quanh Bàn Hàn, trong Hotbar hoặc Túi Duffle!")
		return false

	var first_fee: int = int(batch[0].get("fee", 0))
	var wallet_now: int = _get_peer_wallet_cash(peer_id)
	if first_fee <= 0 or wallet_now < first_fee:
		ModelLoaderHelper.play_sfx_ui(self, "ui_click", -4.0)
		if player != null and player.has_method("notify_message"):
			player.call(
				"notify_message",
				"Không đủ tiền linh kiện hàn phục hồi (Cần tối thiểu $%d — Ví hiện có $%d)!" % [first_fee, wallet_now]
			)
		return false

	var is_live: bool = (
		player != null
		and ("_is_live_input_interaction" in player)
		and bool(player.get("_is_live_input_interaction"))
	)
	if is_live and is_inside_tree() and get_tree() != null:
		var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
		if mg != null and _open_repair_minigame_on_host(mg, batch, peer_id):
			return true

	return repair_all_damaged_items(peer_id, player) > 0


func _open_repair_minigame_on_host(mg: Node, batch: Array[Dictionary], peer_id: int) -> bool:
	if batch.is_empty():
		return false
	var locked_batch: Array[Dictionary] = []
	for d: Dictionary in batch:
		var dup: Dictionary = d.duplicate(true)
		dup["peer_id"] = peer_id
		locked_batch.append(dup)
	_locked_repair_batch = locked_batch
	var desc: Dictionary = locked_batch[0]
	_locked_repair_desc = desc

	var wi_target: WorldItem3D = null
	if desc.get("world_item_weak") is WeakRef:
		var w_obj: Object = (desc["world_item_weak"] as WeakRef).get_ref()
		if w_obj is WorldItem3D and is_instance_valid(w_obj):
			wi_target = w_obj as WorldItem3D

	var proxy := _LockedRepairTargetProxy.new(float(desc.get("condition_pct", 75.0)))
	_locked_repair_proxy = proxy
	if wi_target != null and str(desc.get("kind", "")) == "world_item":
		_pending_minigame_item = weakref(wi_target)
	else:
		_pending_minigame_item = weakref(proxy)

	var on_done := func() -> void:
		_locked_repair_desc.clear()
		_locked_repair_batch.clear()
		_execute_repair_batch(locked_batch, peer_id, true)

	for fn_name: String in ["open_repair_minigame", "open_repair_bench_minigame", "start_repair_minigame"]:
		if mg.has_method(fn_name):
			var args_meta: Array = _get_method_args_meta(mg, fn_name)
			var first_obj: Object = wi_target if (wi_target != null and str(desc.get("kind", "")) == "world_item") else self
			if not args_meta.is_empty():
				var a0_name: String = String((args_meta[0] as Dictionary).get("name", "")).to_lower()
				if a0_name.contains("bench") or a0_name.contains("station") or a0_name.contains("workbench"):
					first_obj = self
			if args_meta.size() >= 3:
				var a1_type: int = int((args_meta[1] as Dictionary).get("type", 0))
				var a1_name: String = String((args_meta[1] as Dictionary).get("name", "")).to_lower()
				if a1_type == TYPE_INT or a1_name.contains("peer"):
					mg.call(fn_name, first_obj, peer_id, on_done)
				else:
					mg.call(fn_name, self, first_obj, peer_id)
			elif args_meta.size() == 2:
				mg.call(fn_name, first_obj, peer_id)
			elif args_meta.size() == 1:
				mg.call(fn_name, first_obj)
			else:
				mg.call(fn_name)
			return true
	return false


func complete_repair_from_minigame(peer_id: int = 1, item_override: Object = null) -> bool:
	if not _locked_repair_batch.is_empty():
		var snap_batch: Array[Dictionary] = _locked_repair_batch.duplicate(true)
		_locked_repair_batch.clear()
		_locked_repair_desc.clear()
		return _execute_repair_batch(snap_batch, peer_id, true) > 0
	if not _locked_repair_desc.is_empty():
		var snap: Dictionary = _locked_repair_desc.duplicate(true)
		_locked_repair_desc.clear()
		return _execute_repair_descriptor(snap, peer_id, true)
	if item_override is WorldItem3D and is_instance_valid(item_override):
		return repair_item(item_override as WorldItem3D, peer_id) >= 99.95
	if _pending_minigame_item != null:
		var ref: Object = _pending_minigame_item.get_ref()
		if ref is WorldItem3D and is_instance_valid(ref):
			return repair_item(ref as WorldItem3D, peer_id) >= 99.95
	return repair_all_damaged_items(peer_id) > 0


func repair_all_damaged_items(peer_id: int = 1, player: Node = null) -> int:
	var ply: Node = player if player != null else ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	var batch: Array[Dictionary] = collect_all_repair_target_descriptors(peer_id, ply)
	if batch.is_empty():
		return 0
	return _execute_repair_batch(batch, peer_id, false)


func _execute_repair_batch(batch: Array[Dictionary], peer_id: int, enforce_locked_id: bool) -> int:
	var repaired_cnt: int = 0
	var total_fee_spent: int = 0
	for desc: Dictionary in batch:
		var prev_fee: int = last_repair_fee_paid
		if _execute_repair_descriptor(desc, peer_id, enforce_locked_id):
			repaired_cnt += 1
			total_fee_spent += last_repair_fee_paid
		else:
			last_repair_fee_paid = prev_fee
	last_batch_repaired_count = repaired_cnt
	if repaired_cnt >= 2:
		last_repair_fee_paid = total_fee_spent
		var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
		if ply != null and ply.has_method("notify_message"):
			ply.call("notify_message", "Đã hàn phục hồi toàn bộ %d món lên 100%% Độ Mới! (Tổng phí -$%d)" % [repaired_cnt, total_fee_spent])
	return repaired_cnt


func repair_nearest_damaged_item(peer_id: int = 1, player: Node = null) -> bool:
	var ply: Node = player if player != null else ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	var desc: Dictionary = find_repair_target_descriptor(peer_id, ply)
	if desc.is_empty():
		return false
	return _execute_repair_descriptor(desc, peer_id, false)


func _execute_repair_descriptor(desc: Dictionary, peer_id: int, enforce_locked_id: bool) -> bool:
	if desc.is_empty():
		return false
	var kind: String = str(desc.get("kind", ""))
	var expected_id: String = str(desc.get("item_id", ""))

	if kind == "world_item":
		var w_ref: Variant = desc.get("world_item_weak")
		if not (w_ref is WeakRef):
			return false
		var w_obj: Object = (w_ref as WeakRef).get_ref()
		if not (w_obj is WorldItem3D) or not is_instance_valid(w_obj):
			return false
		var wi: WorldItem3D = w_obj as WorldItem3D
		if wi.is_sold_or_consumed or (enforce_locked_id and not expected_id.is_empty() and wi.item_id != expected_id):
			return false
		if enforce_locked_id and is_inside_tree() and wi.is_inside_tree():
			if not wi.is_being_carried and wi.global_position.distance_to(global_position) > search_radius + 1.25:
				return false
		return repair_item(wi, peer_id) >= 99.95

	if kind == "world_duffle_slot":
		var wd_ref: Variant = desc.get("world_item_weak")
		if not (wd_ref is WeakRef):
			return false
		var wd_obj: Object = (wd_ref as WeakRef).get_ref()
		if not (wd_obj is WorldItem3D) or not is_instance_valid(wd_obj):
			return false
		var bag_wi: WorldItem3D = wd_obj as WorldItem3D
		if enforce_locked_id and is_inside_tree() and bag_wi.is_inside_tree():
			if not bag_wi.is_being_carried and bag_wi.global_position.distance_to(global_position) > search_radius + 1.25:
				return false
		return _repair_world_duffle_slot(bag_wi, int(desc.get("duffle_index", -1)), expected_id, peer_id, enforce_locked_id)

	if kind == "hotbar_slot":
		return _repair_hotbar_slot(peer_id, int(desc.get("slot_index", -1)), expected_id, enforce_locked_id)

	if kind == "worn_duffle_slot":
		return _repair_worn_duffle_slot(peer_id, int(desc.get("duffle_index", -1)), expected_id, enforce_locked_id)

	return false


func _repair_world_duffle_slot(
	bag_wi: WorldItem3D,
	duffle_idx: int,
	expected_id: String,
	peer_id: int,
	enforce_locked_id: bool
) -> bool:
	if bag_wi == null or not is_instance_valid(bag_wi) or bag_wi.is_sold_or_consumed or not bag_wi.has_duffle_payload():
		return false
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_repair_world_duffle_slot.rpc_id(1, bag_wi.get_path(), duffle_idx, expected_id, peer_id)
		return true

	var payload: Array[Dictionary] = bag_wi.get_duffle_payload()
	var target_idx: int = duffle_idx
	if target_idx < 0 or target_idx >= payload.size() or float(payload[target_idx].get("condition_pct", 100.0)) >= 99.95:
		if enforce_locked_id:
			return false
		target_idx = _find_first_dented_duffle_payload_index(bag_wi)
	if target_idx < 0 or target_idx >= payload.size():
		return false

	var entry: Dictionary = payload[target_idx].duplicate(true)
	var actual_id: String = str(entry.get("item_id", ""))
	if actual_id.is_empty() or (enforce_locked_id and not expected_id.is_empty() and actual_id != expected_id):
		return false
	var cond_now: float = float(entry.get("condition_pct", 100.0))
	if cond_now >= 99.95:
		return false

	var base_val: int = _resolve_item_base_value(actual_id, int(entry.get("base_value", 0)))
	var fee: int = compute_repair_fee(base_val, cond_now)
	if not _spend_peer_wallet_cash(peer_id, fee):
		_notify_insufficient_fee(peer_id, fee)
		return false

	entry["condition_pct"] = 100.0
	entry["effective_value"] = ModelLoaderHelper.compute_slot_dict_effective_value(self, entry)
	payload[target_idx] = entry
	bag_wi.set_duffle_payload(payload)

	last_repaired_item = bag_wi
	last_repaired_item_id = actual_id
	last_repair_fee_paid = fee
	total_items_repaired += 1
	_play_repair_fx(bag_wi)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_world_duffle_repair.rpc(bag_wi.get_path(), payload, actual_id, fee, peer_id)

	var lbl: String = _resolve_item_label(actual_id, str(entry.get("display_name_vi", "")))
	_notify_peer_repaired(peer_id, lbl, fee, " trong Túi Duffle")
	item_repaired.emit(bag_wi, peer_id)
	inventory_item_repaired.emit(actual_id, "world_duffle_slot", fee, peer_id)
	return true


func _repair_hotbar_slot(peer_id: int, slot_idx: int, expected_id: String, enforce_locked_id: bool) -> bool:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("get_hotbar_items") or not pps.has_method("get_hotbar_slot_meta"):
		return false

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		var cur_meta_c: Dictionary = pps.call("get_hotbar_slot_meta", peer_id, slot_idx) as Dictionary
		var cid_c: String = str(cur_meta_c.get("item_id", ""))
		if cid_c.is_empty():
			return false
		var cond_c: float = float(cur_meta_c.get("condition_pct", 100.0))
		var fee_c: int = compute_repair_fee(_resolve_item_base_value(cid_c, int(cur_meta_c.get("base_value", 0))), cond_c)
		if _get_peer_wallet_cash(peer_id) < fee_c:
			_notify_insufficient_fee(peer_id, fee_c)
			return false
		_rpc_request_repair_profile_item.rpc_id(1, "hotbar_slot", slot_idx, expected_id, peer_id)
		return true

	var hb: Array = pps.call("get_hotbar_items", peer_id) as Array
	if slot_idx < 0 or slot_idx >= hb.size():
		return false
	var actual_id: String = str(hb[slot_idx])
	if actual_id.is_empty() or (enforce_locked_id and not expected_id.is_empty() and actual_id != expected_id):
		return false

	var meta: Dictionary = (pps.call("get_hotbar_slot_meta", peer_id, slot_idx) as Dictionary).duplicate(true)
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	var cond_now: float = float(meta.get("condition_pct", 100.0))
	if cond_now >= 99.95 and ply != null and "_slot_item_metadata" in ply:
		var p_meta_all: Variant = ply.get("_slot_item_metadata")
		if p_meta_all is Dictionary and (p_meta_all as Dictionary).has(slot_idx):
			var pm: Variant = (p_meta_all as Dictionary)[slot_idx]
			if pm is Dictionary and str((pm as Dictionary).get("item_id", actual_id)) == actual_id:
				cond_now = float((pm as Dictionary).get("condition_pct", 100.0))
	if cond_now >= 99.95:
		return false

	var base_val: int = _resolve_item_base_value(actual_id, int(meta.get("base_value", 0)))
	var fee: int = compute_repair_fee(base_val, cond_now)
	if not _spend_peer_wallet_cash(peer_id, fee):
		_notify_insufficient_fee(peer_id, fee)
		return false

	meta["condition_pct"] = 100.0
	if pps.has_method("set_hotbar_slot_meta"):
		pps.call("set_hotbar_slot_meta", peer_id, slot_idx, meta)
	if ply != null and "_slot_item_metadata" in ply:
		var p_meta_ref: Variant = ply.get("_slot_item_metadata")
		if p_meta_ref is Dictionary and (p_meta_ref as Dictionary).has(slot_idx):
			var slot_d: Variant = (p_meta_ref as Dictionary)[slot_idx]
			if slot_d is Dictionary:
				(slot_d as Dictionary)["condition_pct"] = 100.0

	last_repaired_item_id = actual_id
	last_repair_fee_paid = fee
	total_items_repaired += 1
	_play_repair_fx(ply)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_inventory_repair_fx.rpc(actual_id, "hotbar_slot", fee, peer_id)

	var lbl: String = _resolve_item_label(actual_id)
	_notify_peer_repaired(peer_id, lbl, fee, " trong Hotbar")
	inventory_item_repaired.emit(actual_id, "hotbar_slot", fee, peer_id)
	return true


func _repair_worn_duffle_slot(peer_id: int, duffle_idx: int, expected_id: String, enforce_locked_id: bool) -> bool:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("set_duffle_items"):
		return false

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		var c_items: Array[Dictionary] = ModelLoaderHelper.get_duffle_items(self, peer_id)
		if duffle_idx < 0 or duffle_idx >= c_items.size():
			return false
		var cid_d: String = str(c_items[duffle_idx].get("item_id", ""))
		var cond_d: float = float(c_items[duffle_idx].get("condition_pct", 100.0))
		var fee_d: int = compute_repair_fee(_resolve_item_base_value(cid_d, int(c_items[duffle_idx].get("base_value", 0))), cond_d)
		if _get_peer_wallet_cash(peer_id) < fee_d:
			_notify_insufficient_fee(peer_id, fee_d)
			return false
		_rpc_request_repair_profile_item.rpc_id(1, "worn_duffle_slot", duffle_idx, expected_id, peer_id)
		return true

	var duffle_arr: Array[Dictionary] = ModelLoaderHelper.get_duffle_items(self, peer_id)
	var target_idx: int = duffle_idx
	if target_idx < 0 or target_idx >= duffle_arr.size() or float(duffle_arr[target_idx].get("condition_pct", 100.0)) >= 99.95:
		if enforce_locked_id:
			return false
		target_idx = -1
		for idx: int in range(duffle_arr.size()):
			if float(duffle_arr[idx].get("condition_pct", 100.0)) < 99.95:
				target_idx = idx
				break
	if target_idx < 0 or target_idx >= duffle_arr.size():
		return false

	var entry: Dictionary = duffle_arr[target_idx].duplicate(true)
	var actual_id: String = str(entry.get("item_id", ""))
	if actual_id.is_empty() or (enforce_locked_id and not expected_id.is_empty() and actual_id != expected_id):
		return false
	var cond_now: float = float(entry.get("condition_pct", 100.0))
	if cond_now >= 99.95:
		return false

	var base_val: int = _resolve_item_base_value(actual_id, int(entry.get("base_value", 0)))
	var fee: int = compute_repair_fee(base_val, cond_now)
	if not _spend_peer_wallet_cash(peer_id, fee):
		_notify_insufficient_fee(peer_id, fee)
		return false

	entry["condition_pct"] = 100.0
	entry["effective_value"] = ModelLoaderHelper.compute_slot_dict_effective_value(self, entry)
	duffle_arr[target_idx] = entry
	pps.call("set_duffle_items", peer_id, duffle_arr)

	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	last_repaired_item_id = actual_id
	last_repair_fee_paid = fee
	total_items_repaired += 1
	_play_repair_fx(ply)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_inventory_repair_fx.rpc(actual_id, "worn_duffle_slot", fee, peer_id)

	var lbl: String = _resolve_item_label(actual_id, str(entry.get("display_name_vi", "")))
	_notify_peer_repaired(peer_id, lbl, fee, " trong Túi Duffle")
	inventory_item_repaired.emit(actual_id, "worn_duffle_slot", fee, peer_id)
	return true


func repair_item(target: WorldItem3D, peer_id: int = 1) -> float:
	if target == null or not is_instance_valid(target) or target.is_sold_or_consumed:
		return 0.0

	if ModelLoaderHelper.is_duffle_bag_item(target.item_id) and target.has_duffle_payload():
		var repaired_bag_any: bool = false
		while true:
			var d_idx: int = _find_first_dented_duffle_payload_index(target)
			if d_idx < 0 or not _repair_world_duffle_slot(target, d_idx, "", peer_id, false):
				break
			repaired_bag_any = true
		return 100.0 if repaired_bag_any else target.condition_pct

	if target.condition_pct >= 99.95:
		return target.condition_pct

	var fee: int = get_world_item_repair_fee(target)
	if fee <= 0:
		return target.condition_pct

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		if _get_peer_wallet_cash(peer_id) < fee:
			_notify_insufficient_fee(peer_id, fee)
			return target.condition_pct
		_rpc_request_repair_item.rpc_id(1, target.get_path(), peer_id)
		return 100.0

	if not _spend_peer_wallet_cash(peer_id, fee):
		_notify_insufficient_fee(peer_id, fee)
		return target.condition_pct

	if target.has_method("restore_full_condition"):
		target.call("restore_full_condition", peer_id)
	else:
		target.condition_pct = 100.0

	last_repaired_item = target
	last_repaired_item_id = target.item_id
	last_repair_fee_paid = fee
	total_items_repaired += 1
	_play_repair_fx(target)

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_repair_fx.rpc(target.get_path(), fee, peer_id)

	var lbl: String = _resolve_item_label(target.item_id, target.display_name_vi)
	_notify_peer_repaired(peer_id, lbl, fee, "")

	item_repaired.emit(target, peer_id)
	return target.condition_pct


func _notify_insufficient_fee(peer_id: int, fee: int) -> void:
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	if ply != null and ply.has_method("notify_message"):
		ply.call(
			"notify_message",
			"Không đủ tiền linh kiện hàn phục hồi (Cần $%d — Ví hiện có $%d)!" % [fee, _get_peer_wallet_cash(peer_id)]
		)


func _notify_peer_repaired(peer_id: int, item_label: String, fee: int, location_suffix: String) -> void:
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	if ply != null and ply.has_method("notify_message"):
		ply.call("notify_message", "Đã hàn phục hồi %s%s lên 100%% Độ Mới! (-$%d phí linh kiện)" % [item_label, location_suffix, fee])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_repair_item(item_path: NodePath, requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var node: Node = get_node_or_null(item_path)
	if node is WorldItem3D:
		repair_item(node as WorldItem3D, pid)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_repair_world_duffle_slot(
	bag_path: NodePath,
	duffle_idx: int,
	expected_id: String,
	requester_peer_id: int
) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var node: Node = get_node_or_null(bag_path)
	if node is WorldItem3D:
		_repair_world_duffle_slot(node as WorldItem3D, duffle_idx, expected_id, pid, not expected_id.is_empty())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_repair_profile_item(
	kind: String,
	slot_or_idx: int,
	expected_id: String,
	requester_peer_id: int
) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	if kind == "hotbar_slot":
		_repair_hotbar_slot(pid, slot_or_idx, expected_id, not expected_id.is_empty())
	elif kind == "worn_duffle_slot":
		_repair_worn_duffle_slot(pid, slot_or_idx, expected_id, not expected_id.is_empty())


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_repair_fx(item_path: NodePath, fee_paid: int, peer_id: int) -> void:
	var node: Node = get_node_or_null(item_path)
	if node is WorldItem3D:
		var wi: WorldItem3D = node as WorldItem3D
		wi.condition_pct = 100.0
		last_repaired_item = wi
		last_repaired_item_id = wi.item_id
		last_repair_fee_paid = fee_paid
		total_items_repaired += 1
		_play_repair_fx(wi)
		item_repaired.emit(wi, peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_world_duffle_repair(
	bag_path: NodePath,
	synced_payload: Array,
	repaired_id: String,
	fee_paid: int,
	peer_id: int
) -> void:
	var node: Node = get_node_or_null(bag_path)
	if node is WorldItem3D:
		var bag_wi: WorldItem3D = node as WorldItem3D
		bag_wi.set_duffle_payload(synced_payload)
		last_repaired_item = bag_wi
		last_repaired_item_id = repaired_id
		last_repair_fee_paid = fee_paid
		total_items_repaired += 1
		_play_repair_fx(bag_wi)
		item_repaired.emit(bag_wi, peer_id)
		inventory_item_repaired.emit(repaired_id, "world_duffle_slot", fee_paid, peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_inventory_repair_fx(item_id: String, source_kind: String, fee_paid: int, peer_id: int) -> void:
	last_repaired_item_id = item_id
	last_repair_fee_paid = fee_paid
	total_items_repaired += 1
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	_play_repair_fx(ply)
	inventory_item_repaired.emit(item_id, source_kind, fee_paid, peer_id)


func _play_repair_fx(target: Node3D) -> void:
	var pos: Vector3 = global_position + Vector3(0.0, 0.92, 0.0)
	if target != null and is_instance_valid(target) and target.is_inside_tree():
		pos = target.global_position + Vector3(0.0, 0.18, 0.0)
	elif cradle_marker != null and cradle_marker.is_inside_tree():
		pos = cradle_marker.global_position
	ModelLoaderHelper.play_sfx_3d(self, "wrench_repair", pos, -0.5, 0.05, true)
	if is_inside_tree():
		var burst := _RepairGoldSparkBurst3D.new()
		burst.top_level = true
		add_child(burst)
		burst.global_position = pos


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.48, 0.96, 0.80)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, 0.48, 0.0)
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if cradle_marker == null:
		cradle_marker = Marker3D.new()
		cradle_marker.name = "CradleMarker"
		cradle_marker.position = Vector3(0.0, 0.86, 0.06)
		add_child(cradle_marker)

	if visual_root.get_child_count() == 0:
		var glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/repair_workbench.glb"
		])
		if glb != null:
			glb.name = "WorkbenchGLB"
			visual_root.add_child(glb)
		else:
			_build_procedural_fallback()

	if get_node_or_null("WorkLampLight") == null:
		var lamp := OmniLight3D.new()
		lamp.name = "WorkLampLight"
		lamp.position = Vector3(0.28, 1.38, 0.16)
		lamp.light_color = Color(1.0, 0.84, 0.46)
		lamp.light_energy = 0.85
		lamp.omni_range = 3.6
		lamp.shadow_enabled = false
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 22.0
		lamp.distance_fade_length = 8.0
		add_child(lamp)


func _build_procedural_fallback() -> void:
	var steel_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.20, 0.23, 0.28), 0.65, 0.42)
	var wood_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.46, 0.30, 0.17), 0.05, 0.82)
	var pad_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.14, 0.46, 0.36), 0.10, 0.72)

	var frame := MeshInstance3D.new()
	frame.name = "BenchFrame"
	var fm := BoxMesh.new()
	fm.size = Vector3(1.42, 0.80, 0.74)
	frame.mesh = fm
	frame.position = Vector3(0.0, 0.40, 0.0)
	frame.material_override = steel_mat
	visual_root.add_child(frame)

	var top_plank := MeshInstance3D.new()
	top_plank.name = "BenchTop"
	var tm := BoxMesh.new()
	tm.size = Vector3(1.48, 0.06, 0.78)
	top_plank.mesh = tm
	top_plank.position = Vector3(0.0, 0.83, 0.0)
	top_plank.material_override = wood_mat
	visual_root.add_child(top_plank)

	var pad := MeshInstance3D.new()
	pad.name = "ItemCradlePad"
	var pm := BoxMesh.new()
	pm.size = Vector3(0.68, 0.025, 0.44)
	pad.mesh = pm
	pad.position = Vector3(0.0, 0.87, 0.05)
	pad.material_override = pad_mat
	visual_root.add_child(pad)


func _get_method_args_meta(obj: Object, method_name: String) -> Array:
	return ModelLoaderHelper.get_cached_method_args_meta(obj, method_name)


class _LockedRepairTargetProxy extends RefCounted:
	var condition_pct: float = 75.0

	func _init(cond: float = 75.0) -> void:
		condition_pct = clampf(cond, 1.0, 99.0)


class _RepairGoldSparkBurst3D extends Node3D:
	var _elapsed: float = 0.0
	var _cubes: Array[MeshInstance3D] = []
	var _vels: Array[Vector3] = []

	func _ready() -> void:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.86, 0.28, 0.96)
		var bm := BoxMesh.new()
		bm.size = Vector3(0.036, 0.036, 0.036)
		for dir_v: Vector3 in [
			Vector3(0.8, 1.4, 0.6),
			Vector3(-0.8, 1.5, 0.5),
			Vector3(0.5, 1.6, -0.7),
			Vector3(-0.6, 1.3, -0.6),
			Vector3(0.0, 1.8, 0.8),
			Vector3(0.9, 1.2, -0.2),
		]:
			var mi := MeshInstance3D.new()
			mi.mesh = bm
			mi.material_override = mat
			add_child(mi)
			_cubes.append(mi)
			_vels.append(dir_v * 1.9)

	func _process(delta: float) -> void:
		_elapsed += delta
		var fade: float = clampf(1.0 - (_elapsed / 0.34), 0.1, 1.0)
		for i: int in range(_cubes.size()):
			_vels[i].y -= 8.5 * delta
			_cubes[i].position += _vels[i] * delta
			_cubes[i].scale = Vector3.ONE * fade
		if _elapsed >= 0.34:
			queue_free()
